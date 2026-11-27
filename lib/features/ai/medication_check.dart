// POST /ai/medication-check trên BE (DFOI-42, DFOI-60): thuốc sắp lưu (S19) —
// hoặc không có, khi chỉ xem các thuốc đang dùng (S24) — đối chiếu với dị ứng,
// bệnh nền và các thuốc đang dùng. BE không gọi AI ở đây: mỗi cảnh báo là một
// câu tìm thấy trong chuyên luận, kèm nguyên câu đó.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import '../auth/session_guard.dart';

import '../../pharmacist/data/backend.dart';
import '../../prototype/design.dart' show toast;
import 'ai_chat_api.dart' show AiChatApi, AiChatException, aiBackendUrl;

class MedicationConflict {
  final String type; // ALLERGY | CONDITION | INTERACTION | DUPLICATE (cùng hoạt chất, DFOI-343) | FOOD
  final String risk; // HIGH | CAUTION
  final List<String> drugs; // một thuốc, hoặc hai thuốc với INTERACTION
  final String? about; // dị ứng / bệnh nền như hồ sơ ghi; tag thực phẩm với FOOD
  final String evidence; // câu trong chuyên luận đã khớp; rỗng với cặp tuyển chọn (044)
  final String message; // dòng cảnh báo, giống hệt dòng trợ lý chat thêm vào
  final String source; // cặp tuyển chọn (044): tờ HDSD làm nguồn; rỗng khi khớp chuyên luận

  const MedicationConflict({
    required this.type,
    required this.risk,
    required this.drugs,
    this.about,
    this.evidence = '',
    required this.message,
    this.source = '',
  });

  factory MedicationConflict.fromJson(Map<String, dynamic> j) => MedicationConflict(
        type: '${j['type'] ?? ''}',
        // Như AiReply: không hiểu thì coi là cần thận trọng.
        risk: j['risk'] == 'HIGH' ? 'HIGH' : 'CAUTION',
        drugs: [for (final d in (j['drugs'] is List ? j['drugs'] as List : const [])) '$d'],
        about: j['about'] is String ? j['about'] as String : null,
        evidence: j['evidence'] is String ? j['evidence'] as String : '',
        message: j['message'] is String ? j['message'] as String : '',
        source: j['source'] is String ? j['source'] as String : '',
      );
}

class MedicationCheck {
  final String risk; // NONE | CAUTION | HIGH
  final List<MedicationConflict> conflicts;
  final List<String> checked; // thuốc mới trước, rồi các thuốc đang dùng
  final List<String> unverified; // không tra được — chưa kiểm gì cho những thuốc này
  final Map<String, List<String>> ingredients; // tên đã kiểm → hoạt chất tra được
  final List<String> uncheckedProfile; // dị ứng/bệnh nền quá ngắn để khớp an toàn — chưa kiểm gì
  final List<MedicationConflict> foods; // lưu ý thực phẩm (044) — không bao giờ chặn lưu, không tính vào risk

  const MedicationCheck({
    this.risk = 'NONE',
    this.conflicts = const [],
    this.checked = const [],
    this.unverified = const [],
    this.ingredients = const {},
    this.uncheckedProfile = const [],
    this.foods = const [],
  });

  factory MedicationCheck.fromJson(Map<String, dynamic> j) {
    List<dynamic> list(Object? v) => v is List ? v : const [];
    List<MedicationConflict> conflictsOf(Object? v) => [
          for (final c in list(v))
            if (c is Map<String, dynamic>) MedicationConflict.fromJson(c),
        ];
    final conflicts = conflictsOf(j['conflicts']);
    final risk = j['risk'];
    final raw = j['ingredients'];
    return MedicationCheck(
      risk: const {'NONE', 'CAUTION', 'HIGH'}.contains(risk) ? risk as String : 'CAUTION',
      conflicts: conflicts,
      checked: [for (final c in list(j['checked'])) '$c'],
      unverified: [for (final u in list(j['unverified'])) '$u'],
      ingredients: {
        if (raw is Map)
          for (final e in raw.entries) '${e.key}': [for (final i in list(e.value)) '$i'],
      },
      uncheckedProfile: [for (final u in list(j['uncheckedProfile'])) '$u'],
      foods: conflictsOf(j['foods']),
    );
  }

  /// Tên thuốc trong lịch kèm hoạt chất: "Augmentin 625mg (Amoxicilin)". Không
  /// tìm thấy, hoặc tên chính là hoạt chất, thì chỉ trả hoạt chất.
  String label(String ingredient) {
    for (final name in checked) {
      if (!(ingredients[name] ?? const []).contains(ingredient)) continue;
      return name.toLowerCase() == ingredient.toLowerCase() ? ingredient : '$name ($ingredient)';
    }
    return ingredient;
  }

  /// [c] có dính tới thuốc [name] đã gửi kiểm không: qua hoạt chất của nó, hoặc qua tên biệt dược
  /// (dị ứng theo thành phần ghi `ten_thuoc`, vd. "Augmentin 625mg" cho "Augmentin").
  bool involves(MedicationConflict c, String name) {
    final mine = ingredients[name] ?? const [];
    final n = name.trim().toLowerCase();
    return c.drugs.any((d) => mine.contains(d) || (n.isNotEmpty && d.toLowerCase().contains(n)));
  }
}

/// Một mục ở S23/S24 (DFOI-287). BE có thể trả cùng một cảnh báo nhiều lần: A–B từ chuyên luận
/// A, B–A từ chuyên luận B, và cặp tuyển chọn (044) cho cùng cặp. Gộp theo loại + cặp thuốc
/// không thứ tự + dị ứng/bệnh nền; [first] là cảnh báo nặng nhất (lấy câu cảnh báo của nó).
/// Nhóm đã gộp chỉ giữ câu `message` của cảnh báo nặng nhất; câu của các cảnh báo kia bị bỏ.
class ConflictGroup {
  final MedicationConflict first;
  final List<String> evidence, sources;
  const ConflictGroup(this.first, this.evidence, this.sources);
  String get risk => first.risk;
}

List<ConflictGroup> groupConflicts(List<MedicationConflict> conflicts) {
  String key(MedicationConflict c) {
    final drugs = [for (final d in c.drugs) d.trim().toLowerCase()]..sort();
    final about = (c.about ?? '').trim().toLowerCase();
    // Không có thuốc nào (lẽ ra không xảy ra): đừng gộp các cảnh báo khác câu vào nhau.
    return '${c.type}|${drugs.join('+')}|$about${drugs.isEmpty ? '|${c.message}' : ''}';
  }

  int high(MedicationConflict c) => c.risk == 'HIGH' ? 0 : 1;
  final byKey = <String, List<MedicationConflict>>{}; // giữ thứ tự gặp lần đầu
  for (final c in conflicts) {
    (byKey[key(c)] ??= []).add(c);
  }
  const typeOrder = {'ALLERGY': 0, 'CONDITION': 1, 'INTERACTION': 2};
  final groups = <(int, ConflictGroup)>[];
  var i = 0;
  for (final list in byKey.values) {
    final worst = list.firstWhere((c) => c.risk == 'HIGH', orElse: () => list.first);
    groups.add((i++, ConflictGroup(
      worst,
      {for (final c in list) if (c.evidence.isNotEmpty) c.evidence}.toList(),
      {for (final c in list) if (c.source.isNotEmpty) c.source}.toList(),
    )));
  }
  // List.sort không ổn định: hoà thì giữ thứ tự gặp (chỉ số i).
  groups.sort((a, b) {
    final r = high(a.$2.first) - high(b.$2.first);
    if (r != 0) return r;
    final t = (typeOrder[a.$2.first.type] ?? 3) - (typeOrder[b.$2.first.type] ?? 3);
    return t != 0 ? t : a.$1 - b.$1;
  });
  return [for (final g in groups) g.$2];
}

class MedicationCheckApi {
  final http.Client _client;
  final String _baseUrl;
  final FutureOr<String?> Function() _accessToken;

  /// Render ngủ dậy mất ~30 s; không có lượt gọi AI nào nên không cần hơn.
  final Duration timeout;

  MedicationCheckApi({
    http.Client? client,
    String baseUrl = aiBackendUrl,
    FutureOr<String?> Function()? accessToken,
    this.timeout = const Duration(seconds: 45),
  })  : _client = client ?? SessionGuardClient(),
        _baseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
        _accessToken = accessToken ??
            (() => Backend.ready ? Backend.auth.currentSession?.accessToken : null);

  /// [name] null = chỉ các thuốc đang dùng (S24). [patientId]: đối chiếu với hồ sơ và thuốc của
  /// thành viên khi chủ nhóm thêm thuốc hộ, không phải của người gọi.
  Future<MedicationCheck> check([String? name, String? patientId]) =>
      _post({'name': ?name, 'patientId': ?patientId});

  /// Cả đơn thuốc S22 sắp lưu (DFOI-343): các thuốc này với nhau và với các thuốc đang dùng.
  Future<MedicationCheck> checkAll(List<String> names, {String? patientId}) =>
      _post({'names': names, 'patientId': ?patientId});

  Future<MedicationCheck> _post(Map<String, Object> body) async {
    final token = await _accessToken();
    if (token == null || token.isEmpty) throw const AiChatException(AiChatApi.expired);
    try {
      final res = await _client
          .post(
            Uri.parse('$_baseUrl/ai/medication-check'),
            headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(timeout);
      if (res.statusCode == 401) throw const AiChatException(AiChatApi.expired);
      if (res.statusCode != 200) throw const AiChatException(checkBusy);
      // bodyBytes chứ không phải body: không có charset thì `http` đọc latin1.
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map<String, dynamic>) throw const FormatException();
      return MedicationCheck.fromJson(decoded);
    } on AiChatException {
      rethrow;
    } catch (_) {
      throw const AiChatException(checkBusy);
    }
  }
}

/// Lỗi của endpoint này, không phải của trợ lý chat.
const checkBusy = 'Chưa kiểm tra được lúc này. Vui lòng thử lại.';

/// Dòng báo các mục hồ sơ BE bỏ qua vì quá ngắn — S19 (toast), S23, S24 dùng chung.
String uncheckedNote(List<String> entries) =>
    'Chưa kiểm được với: ${entries.join(', ')} — hãy ghi rõ hơn trong hồ sơ (ví dụ "Bệnh gan", "Sữa bò").';

/// Hai câu cộng một danh sách: 2,5 s không kịp đọc, mà S19 đóng ngay sau khi lưu.
const _longNote = Duration(seconds: 6);

const notCheckedNote =
    'Chưa kiểm tra được dị ứng và tương tác. Thuốc vẫn được lưu — mở "Tương tác đa thuốc" để kiểm lại sau.';

/// S19 gọi ngay trước khi lưu; khác null = lưu tiếp. Có xung đột thì mở S23 cho
/// người dùng chọn (DFOI-42 AC2, DFOI-60 AC2), không có thì lưu luôn (AC3). Máy chủ
/// bận thì vẫn cho lưu — một lịch nhắc không phải là uống thuốc — nhưng nói rõ là
/// chưa kiểm được — lưu xong S19 gọi [toastSaved], hàm này không toast gì.
///
/// Trả kết quả kiểm (rỗng, `checked` trống, khi máy chủ bận) để S19 lưu xong còn hiện
/// lưu ý thực phẩm (`foods`, 044) — xem [notesAfterSave].
///
/// Người gọi (S19) phải hiện tiến trình và khoá nút Lưu trong lúc hàm chạy: Render
/// ngủ dậy có thể mất ~30–45 s.
Future<MedicationCheck?> checkBeforeSaving(BuildContext context, String name,
    {MedicationCheckApi? api, String? patientId}) async {
  final MedicationCheck check;
  try {
    check = await (api ?? MedicationCheckApi()).check(name, patientId);
  } on AiChatException {
    return const MedicationCheck();
  }
  if (check.conflicts.isEmpty) return check;
  if (!context.mounted) return null;
  final save = await Navigator.of(context).pushNamed('s23', arguments: check);
  return save == true ? check : null;
}

/// Toast sau khi S19 lưu, kèm điều chưa kiểm được. Một toast chứ không hai: toast sau
/// xoá toast trước, nên báo riêng lúc kiểm thì "Đã lưu" che mất ngay — máy chủ bận mà
/// người dùng chỉ thấy "Đã lưu" (DFOI-226). Có xung đột thì S23 đã nói hết.
void toastSaved(MedicationCheck check, String name) {
  // BE luôn trả tên vừa hỏi ở đầu `checked`: trống = không kiểm được.
  if (check.checked.isEmpty) return toast(notCheckedNote, error: true, duration: _longNote);
  final notes = [
    if (check.conflicts.isEmpty) ...[
      // BE trả tên đã cắt khoảng trắng: so với tên đó, không so với chữ gõ vào.
      if (check.unverified.contains(check.checked.first))
        'Chưa đối chiếu được $name với dữ liệu thuốc — chưa kiểm dị ứng và tương tác cho thuốc này.',
      if (check.uncheckedProfile.isNotEmpty) uncheckedNote(check.uncheckedProfile),
    ],
  ];
  if (notes.isEmpty) return toast('Đã lưu lịch nhắc thuốc');
  toast('Đã lưu lịch nhắc thuốc. ${notes.join(' ')}', error: true, duration: _longNote);
}

/// Lịch đã lưu, còn lưu ý thực phẩm chưa ai thấy: S19 mở S23 với cái này. Khi có
/// xung đột, S23 trước khi lưu đã liệt kê thực phẩm rồi nên không mở lại.
class SavedWithNotes {
  final MedicationCheck check;
  /// Đã lưu gì, cho câu "Đã lưu lịch nhắc …": S22 lưu nhiều thuốc một lần. Null = thuốc đầu của [check].
  final String? what;
  const SavedWithNotes(this.check, {this.what});
}

/// Cái S19 mở sau khi lưu: [SavedWithNotes] khi có lưu ý thực phẩm chưa hiện, không thì null (về S18).
SavedWithNotes? notesAfterSave(MedicationCheck check) =>
    check.foods.isNotEmpty && check.conflicts.isEmpty ? SavedWithNotes(check) : null;

/// S22 mở S23 với cả đơn (DFOI-343), trước khi lưu thuốc nào. [names] là các thuốc đã gửi kiểm.
class BatchConflicts {
  final MedicationCheck check;
  final List<String> names;
  const BatchConflicts(this.check, this.names);

  /// Các thuốc trong lô dính ít nhất một xung đột.
  List<String> get involved => [
        for (final n in names)
          if (check.conflicts.any((c) => check.involves(c, n))) n,
      ];
}

/// S23 trả gì cho S22. Đóng màn = [edit]. [saveAnyway] chỉ có khi không xung đột nào HIGH.
enum BatchDecision { untick, edit, saveAnyway }
