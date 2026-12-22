import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import '../../core/constant/strings.dart' show notificationAccent, notificationIcon;
import '../../core/request_id.dart';
import '../../mode_switch.dart' show canOpenUserScreen, rootNavigatorKey;
import '../auth/auth_service.dart' as auth;
import '../auth/push_notification_service.dart' show openInbox, openServerPush, pharmacistAccountActive;
import '../consultation/consultation_routing.dart';
import '../consultation/consultation_runtime.dart';
import 'meal_schedule.dart';

/// Giá trị `medication_logs.status` — chữ hoa, như job 008/039 và các RPC
/// `mark_medication_taken`, `get_member_adherence` đang ghi và đọc.
abstract final class DoseStatus {
  static const pending = 'PENDING';
  static const taken = 'TAKEN';
  static const missed = 'MISSED';
  static const skipped = 'SKIPPED';
}

enum MedicationCloseAction { finish, remove }

class MedicationHasHistory implements Exception {
  const MedicationHasHistory();
}

/// Một liều trong nhật ký, nhìn từ phía người dùng.
enum DoseOutcome { onTime, late, missed, skipped, upcoming }

typedef DoseLogSummary = ({int onTime, int late, int notTaken, int totalRows});
/// S49 (DFOI-467): một dòng mỗi ngày. [date] là `yyyy-MM-dd` giờ Việt Nam.
typedef DoseDay = ({String date, int total, int onTime, int late, int notTaken});
/// [next] là `before` của trang sau; null = hết.
typedef DoseDayPage = ({List<DoseDay> days, String? next});

/// Trễ = uống sau giờ hẹn quá 30 phút: cùng ngưỡng `get_member_adherence` dùng và
/// cùng lúc job 039 báo người nhà.
const doseLateAfter = Duration(minutes: 30);

/// [scheduledDate] + [scheduledTime] là giờ Việt Nam (cột không có múi giờ),
/// [takenAt] là timestamptz — so sánh trên cùng một mốc UTC, không theo múi giờ máy.
DoseOutcome classifyDose({
  required String? status,
  required String scheduledDate,
  required String scheduledTime,
  String? takenAt,
  DateTime? now,
}) {
  final d = DateTime.tryParse(scheduledDate);
  final t = scheduledTime.split(':');
  final due = d == null
      ? null
      : DateTime.utc(d.year, d.month, d.day, int.tryParse(t[0]) ?? 0,
              t.length > 1 ? int.tryParse(t[1]) ?? 0 : 0)
          .subtract(const Duration(hours: 7));
  switch (status?.toUpperCase()) {
    case DoseStatus.taken:
      final taken = DateTime.tryParse(takenAt ?? '');
      if (due == null || taken == null) return DoseOutcome.onTime;
      return taken.toUtc().isAfter(due.add(doseLateAfter)) ? DoseOutcome.late : DoseOutcome.onTime;
    case DoseStatus.missed:
      return DoseOutcome.missed;
    case DoseStatus.skipped:
      return DoseOutcome.skipped;
    default:
      // PENDING quá hạn mà job 039 chưa kịp chuyển MISSED thì vẫn là bỏ liều.
      final at = (now ?? DateTime.now()).toUtc();
      return due != null && at.isAfter(due.add(doseLateAfter)) ? DoseOutcome.missed : DoseOutcome.upcoming;
  }
}

/// Số lượng kiểu Việt: 2 → "2", 0.5 → "0,5", 1.25 → "1,25".
String fmtQty(num v) {
  if (v == v.roundToDouble()) return v.toInt().toString();
  var t = v.toStringAsFixed(2);
  t = t.replaceFirst(RegExp(r'0+$'), '');
  return t.replaceAll('.', ',');
}

/// "1,5" / "1.5" / " 2 " → số; không đọc được thì null.
num? parseQty(String s) => num.tryParse(s.trim().replaceAll(',', '.'));

/// Đơn vị liều theo dạng thuốc; phần tử đầu là mặc định.
const unitsByForm = <String, List<String>>{
  'Viên nén': ['viên'],
  'Viên nang': ['viên'],
  'Gói bột': ['gói'],
  'Siro / Dung dịch': ['ml'],
  'Thuốc tiêm': ['UI', 'ml'],
  'Thuốc bôi / nhỏ giọt': ['giọt', 'lần'],
};

/// Dạng thuốc của S19 suy từ `commercial_drugs.dang_bao_che` ("Viên nén bao phim",
/// "Dung dịch tiêm", "Kem bôi da"…). Không nhận ra (null, "--", nguyên liệu) thì null:
/// S19 giữ dạng người dùng đang chọn.
String? formFromDosageForm(String? dangBaoChe) {
  final d = (dangBaoChe ?? '').toLowerCase().trim();
  if (d.isEmpty || d == '--') return null;
  if (d.contains('tiêm')) return 'Thuốc tiêm';
  if (RegExp(r'nhỏ|kem|gel|mỡ|bôi|dùng ngoài|xịt|đặt|dán').hasMatch(d)) return 'Thuốc bôi / nhỏ giọt';
  if (d.startsWith('bột') || d.startsWith('thuốc bột') || d.contains('cốm')) return 'Gói bột';
  if (RegExp(r'siro|sirô|dung dịch|hỗn dịch|nhũ dịch|cao lỏng').hasMatch(d)) return 'Siro / Dung dịch';
  if (d.contains('nang')) return 'Viên nang';
  if (d.contains('viên')) return 'Viên nén';
  return null;
}

/// Liều lưu trong `medication_plans.dosage`: "1,5 viên (Viên nén)", "10 UI (Thuốc tiêm)".
/// Bản cũ chỉ có "2 viên (…)"; trợ lý AI gửi "1 viên" không kèm dạng.
class Dosage {
  final num amount;
  final String unit;
  final String form;
  const Dosage(this.amount, this.unit, this.form);

  factory Dosage.parse(String raw, {String fallbackForm = 'Viên nén'}) {
    var text = raw.trim();
    var form = fallbackForm;
    final open = text.indexOf('(');
    if (open >= 0) {
      form = text.substring(open + 1).replaceAll(')', '').trim();
      text = text.substring(0, open).trim();
    }
    final m = RegExp(r'^([\d.,]+)\s*(.*)$').firstMatch(text);
    final amount = m == null ? null : parseQty(m.group(1)!);
    var unit = (m?.group(2) ?? '').trim();
    final units = unitsByForm[form] ?? const ['viên'];
    if (unit.isEmpty) unit = units.first;
    return Dosage(amount != null && amount > 0 ? amount : 1, unit, form);
  }

  /// "1,5 viên"
  String get perTime => '${fmtQty(amount)} $unit';

  String encode() => '$perTime ($form)';
}

/// Một thuốc trong chuông đang reo (S25), đọc từ payload — có cả khi không có mạng.
class AlarmDose {
  final String payload;
  final String name;
  final String dose; // "1 viên", rỗng với chuông hẹn trước DFOI-312
  final String note; // "Sau ăn"
  final String planId;
  final int stock;
  final String scheduleId;
  final String time; // HH:mm của cữ

  const AlarmDose({
    required this.payload,
    required this.name,
    this.dose = '',
    this.note = '',
    this.planId = '',
    this.stock = 0,
    this.scheduleId = '',
    this.time = '',
  });

  /// Dòng phụ dưới tên: "1 viên · sau ăn". Thiếu gì thì bỏ phần đó, không bao giờ "null".
  String get meta => [dose, note.toLowerCase()].where((e) => e.isNotEmpty).join(' · ');
}

/// "Sau ăn · 3 thuốc" khi mọi thuốc cùng một ghi chú bữa ăn, không thì "3 thuốc".
String alarmHeadline(List<AlarmDose> doses) {
  final notes = doses.map((d) => d.note).toSet();
  final count = '${doses.length} thuốc';
  return notes.length == 1 && notes.first.isNotEmpty ? '${notes.first} · $count' : count;
}

/// Nhắc lại khi chuông reo: một cài đặt chung cho mọi thuốc (S56).
class SnoozeSettings {
  final bool enabled;
  final int minutes;
  final int repeat; // 0 = không giới hạn
  final bool canSnooze; // nhóm liều đang reo còn lượt nhắc lại

  const SnoozeSettings({this.enabled = true, this.minutes = 5, this.repeat = 3, this.canSnooze = true});

  String get label => 'Nhắc lại sau $minutes phút';

  /// Lần reo cuối cùng cách giờ hẹn bao lâu; null = không giới hạn.
  int? get lastRingAfterMinutes => repeat == 0 ? null : minutes * repeat;
}

/// Một cữ trong timeline hôm nay (S14), từ RPC `get_daily_medication_timeline`.
class TodayDose {
  final String scheduleId;
  final String date; // yyyy-MM-dd, giờ VN
  final String time; // HH:mm
  final String name;
  final String dosage; // "2 viên (Viên nén)"
  final String instructions; // "Bữa ăn: Sau ăn"
  final String? logId;
  final String? status;
  final String? takenAt;

  const TodayDose({
    required this.scheduleId,
    required this.date,
    required this.time,
    required this.name,
    this.dosage = '',
    this.instructions = '',
    this.logId,
    this.status,
    this.takenAt,
  });

  factory TodayDose.fromRow(Map<String, dynamic> r) {
    final t = r['scheduled_time']?.toString() ?? '';
    return TodayDose(
      scheduleId: r['schedule_id'].toString(),
      date: r['scheduled_date']?.toString() ?? '',
      time: t.length >= 5 ? t.substring(0, 5) : t,
      name: r['medicine_name']?.toString() ?? 'Thuốc',
      dosage: r['dosage']?.toString() ?? '',
      instructions: r['instructions']?.toString() ?? '',
      logId: r['log_id']?.toString(),
      status: r['log_status']?.toString(),
      takenAt: r['taken_at']?.toString(),
    );
  }

  DoseOutcome outcomeAt(DateTime now) => classifyDose(
      status: status, scheduledDate: date, scheduledTime: time, takenAt: takenAt, now: now);

  bool get isTaken => status?.toUpperCase() == DoseStatus.taken;
  bool get isSkipped => status?.toUpperCase() == DoseStatus.skipped;

  /// "1,5 viên (Viên nén)" → 1.5. Không đọc được thì 1.
  num get quantity => Dosage.parse(dosage).amount;

  /// "2 viên · Sau ăn"
  String get meta {
    final amount = dosage.split('(').first.trim();
    final meal = instructions.replaceFirst('Bữa ăn: ', '').trim();
    return [amount, meal].where((e) => e.isNotEmpty).join(' · ');
  }

  /// Còn đánh dấu được: chưa uống/bỏ qua, và đã tới giờ hoặc còn dưới 60 phút.
  bool canMarkAt(DateTime now) {
    if (isTaken || isSkipped) return false;
    final d = DateTime.tryParse(date);
    if (d == null) return true;
    final m = MedicationTasks._minutesOf(time);
    final slot = DateTime(d.year, d.month, d.day, m ~/ 60, m % 60);
    return slot.difference(now) <= const Duration(minutes: 60);
  }
}

/// DFOI-487 (MED_017): the person already has an ongoing medicine with this name. Raised by the
/// server (migration 164, trigger on `medication_plans`) whatever screen saves; nothing was saved.
class DuplicateMedication implements Exception {
  final String name;
  const DuplicateMedication(this.name);

  String get message => 'Thuốc "$name" đã có trong tủ thuốc đang dùng. Hãy sửa thuốc cũ thay vì thêm mới. (MED_017)';

  /// The trigger's error: hint MED_017 (409 from PostgREST).
  static bool matches(Object e) => e is PostgrestException && e.hint == 'MED_017';

  @override
  String toString() => message;
}

class MedicationScheduleChanged implements Exception {
  const MedicationScheduleChanged();
}

class PrescriptionMedicationLocked implements Exception {
  const PrescriptionMedicationLocked();
}

class MedicationTasks {
  static final _notifications = FlutterLocalNotificationsPlugin();
  @visibleForTesting
  static SupabaseClient? testClient;
  static SupabaseClient get _db => testClient ?? Supabase.instance.client;

  // S14 may still be mounted underneath the confirmation sheet or the alarm.
  static final doseRefresh = ValueNotifier<int>(0);
  static const _offlineKey = 'offline_rx_actions';
  static const _lowStockThreshold = 5;
  static const _channelId = 'drfamilyoi_alarm_channel_v1';

  // MethodChannel to MainActivity — which proxies to AlarmForegroundService and native AlarmManager.
  static const _audioChannel = MethodChannel('drfamilyoi/alarm_audio');

  static bool isS25Open = false;

  /// The S25 state on screen, so an S25 that is being disposed after a newer one opened does not
  /// clear [isS25Open] under it.
  static Object? s25Instance;
  static int _s25Gen = 0;

  /// S25 routes taken off the stack by a navigation that replaced every route (see [S25Keeper]).
  static final _removedS25 = Expando<bool>('removedS25');
  static bool wasS25Removed(Route? route) => route != null && _removedS25[route] == true;

  /// Keeps S25 on screen while its alarm rings. Opening the app from the ring screen when the app
  /// was not running starts it on S01, and S01 then replaces every route with S14 (goHome). That
  /// took S25 away right after it opened, and S25's dispose silenced the alarm as if the user had
  /// left it: after unlocking there was nothing to confirm the dose on.
  static final s25Keeper = S25Keeper._();

  static void _onS25Removed(Route route) {
    _removedS25[route] = true;
    isS25Open = false;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (isS25Open) return;
      try {
        // Whatever still rings (the doses of the removed S25 and any that came after it).
        final ringing = await _audioChannel.invokeMethod<dynamic>('getPendingAlarm');
        if (ringing is! Map) return;
        final payload = ringing['payload']?.toString() ?? '';
        if (payload.isEmpty) return;
        openS25Screen(ringing['drug_name']?.toString() ?? 'Thuốc uống', payload);
      } catch (e) {
        debugPrint('reopen S25: $e');
      }
    });
  }

  /// Liều vừa reo trong lúc S25 đang mở: S25 nghe và gộp vào danh sách của nó, không mở
  /// thêm S25 thứ hai (hai màn chồng nhau là "đã uống" ở màn trên còn chuông màn dưới kêu).
  static final incomingAlarm = ValueNotifier<String>('');

  /// Volume or power button pressed while S25 is ringing (DFOI-395): S25 snoozes, the same
  /// as its snooze button. Bumped on every press so repeated presses still notify.
  static final hardwareSnooze = ValueNotifier<int>(0);

  static void _setupAlarmChannel() {
    _audioChannel.setMethodCallHandler((call) async {
      if (call.method == 'onAlarmTriggered') {
        final map = call.arguments is Map ? Map<String, dynamic>.from(call.arguments as Map) : <String, dynamic>{};
        final drugName = map['drug_name']?.toString() ?? 'Thuốc uống';
        final payload = map['payload']?.toString() ?? '';
        openS25Screen(drugName, payload);
      } else if (call.method == 'onAlarmHardwareSnooze') {
        hardwareSnooze.value++;
      } else if (call.method == 'openToday') {
        openToday();
      }
    });
  }

  /// DFOI-486: the dose notification (phone in use, DoseNotice.java) was tapped while the app runs: go to Today.
  /// Waits for the splash / sign-in door like [openInbox]. Never over the pharmacist mode.
  static void openToday({int attempt = 0}) {
    if (pharmacistAccountActive) return;
    if (canOpenUserScreen()) {
      rootNavigatorKey.currentState?.pushNamedAndRemoveUntil('s14', (_) => false);
    } else if (attempt < 20) {
      Timer(const Duration(milliseconds: 500), () => openToday(attempt: attempt + 1));
    }
  }

  /// Một S25 cho mọi liều đang reo (DFOI-278/312): [payload] là một liều hoặc nhiều liều
  /// nối bằng '\n'. S25 đang mở thì gộp vào đó.
  static void openS25Screen(String drugName, String payload) {
    // Prevent stale medication alarms from opening over S02 after the user has signed out.
    if (auth.supabaseReady && !auth.isSignedIn) return;
    if (isS25Open) {
      incomingAlarm.value = payload;
      return;
    }
    isS25Open = true;
    final gen = ++_s25Gen;
    rootNavigatorKey.currentState?.pushNamed('s25', arguments: {
      'drug_name': drugName,
      'payload': payload,
    }).then((_) {
      if (gen == _s25Gen) isS25Open = false;
    });
  }

  /// Wipes scheduled native alarms, snooze counters, and offline dose queue on sign-out / account switch.
  static Future<void> clearLocalData() async {
    try {
      await _audioChannel.invokeMethod('clearAllAlarms');
    } catch (_) {
      try {
        await _audioChannel.invokeMethod('stopAlarm');
      } catch (_) {}
    }
    try {
      await _notifications.cancelAll();
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_offlineKey);
    } catch (_) {}
  }

  /// S25 mở/đóng: màn chuông native biết để không chồng lên S25 khi máy đã mở khoá.
  static Future<void> setAlarmScreenOpen(bool open) async {
    try {
      await _audioChannel.invokeMethod('setAlarmScreenOpen', {'open': open});
    } catch (_) {}
  }

  /// S25 đã xử lý xong các liều [payloads]: chuông chỉ tắt khi không còn liều nào khác reo.
  /// Trả về payload các liều vẫn còn reo (đến sau, S25 chưa thấy) — rỗng nếu chuông đã tắt.
  static Future<List<String>> resolveAlarm(Iterable<String> payloads) async {
    try {
      final rest = await _audioChannel.invokeMethod<String>('resolveAlarm', {'payload': payloads.join('\n')});
      return [for (final p in (rest ?? '').split('\n')) if (p.isNotEmpty) p];
    } catch (_) {
      return const [];
    }
  }

  /// Nhắc lại cả nhóm liều [payloads] theo cài đặt S56. False khi đã tắt hoặc hết lượt.
  static Future<bool> snoozeAlarm(Iterable<String> payloads) async {
    try {
      return await _audioChannel.invokeMethod<bool>('snoozeAlarm', {'payload': payloads.join('\n')}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Cài đặt nhắc lại (một cho mọi thuốc, lưu ở native để màn chuông đọc được khi app
  /// đã tắt). [payloads] cho biết nhóm liều đó còn lượt nhắc lại không.
  static Future<SnoozeSettings> snoozeSettings([Iterable<String> payloads = const []]) async {
    try {
      final m = await _audioChannel.invokeMapMethod<String, dynamic>('getSnooze', {'payload': payloads.join('\n')});
      if (m != null) {
        return SnoozeSettings(
          enabled: m['enabled'] != false,
          minutes: (m['minutes'] as num?)?.toInt() ?? 5,
          repeat: (m['repeat'] as num?)?.toInt() ?? 3,
          canSnooze: m['can_snooze'] != false,
        );
      }
    } catch (_) {}
    return const SnoozeSettings();
  }

  static Future<void> setSnoozeSettings(SnoozeSettings s) async {
    try {
      await _audioChannel.invokeMethod('setSnooze', {'enabled': s.enabled, 'minutes': s.minutes, 'repeat': s.repeat});
    } catch (_) {}
  }

  /// Những gì còn thiếu để màn chuông hiện trên màn hình khoá (DFOI-314). `popup` null khi
  /// máy không phải ColorOS. Lỗi kênh thì coi như đủ, để S44 không báo nhầm.
  static Future<({bool fullScreen, bool? popup})> lockScreenAlarm() async {
    try {
      final m = await _audioChannel.invokeMapMethod<String, dynamic>('lockScreenAlarm');
      if (m != null) return (fullScreen: m['full_screen'] != false, popup: m['popup'] as bool?);
    } catch (_) {}
    return (fullScreen: true, popup: null);
  }

  /// [page]: 'full_screen', 'popup' (ColorOS) hoặc 'notifications'.
  static Future<void> openAlarmSettings(String page) async {
    try {
      await _audioChannel.invokeMethod('openAlarmSettings', {'page': page});
    } catch (_) {}
  }

  /// Payload cho nút thử chuông: không gắn thuốc nào, không ghi nhật ký.
  static String testPayload(String drugName, {String dose = '', String note = ''}) =>
      _payload(DateTime.now().millisecondsSinceEpoch % 2147483647, drugName, '', 0,
          time: _hhmm(DateTime.now().hour, DateTime.now().minute), dose: dose, note: note);

  static int _safeNotificationId(String key, int index) =>
      (key.hashCode.abs() + index) % 2147483647;

  static final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', caseSensitive: false);
  static bool _isUuid(String s) => _uuid.hasMatch(s);

  /// Payload của chuông: `dose_{id}__{tên}__{planId}__{tồn}__{scheduleId}__{HH:mm}__{liều}__{ghi chú}`.
  /// scheduleId + giờ hẹn cho biết đúng cữ nào để ghi "đã uống" — thiếu hai thứ này
  /// (chuông hẹn trước bản này, chuông thử) thì [markDoseTaken] tự đoán theo giờ.
  /// Liều ("1 viên") và ghi chú bữa ăn ("Sau ăn") để màn chuông hiện khi không có mạng
  /// (DFOI-312); chuông hẹn trước bản này không có, màn chuông chỉ hiện tên.
  /// AlarmPlayer.field() (native) đọc cùng định dạng này.
  static String _payload(int id, String drugName, String planId, int stock,
          {String scheduleId = '', String time = '', String dose = '', String note = ''}) =>
      'dose_${id}__${Uri.encodeComponent(drugName)}__${planId}__${stock}__${scheduleId}__$time'
      '__${Uri.encodeComponent(dose)}__${Uri.encodeComponent(note)}';

  @visibleForTesting
  static String payloadForTest(int id, String drugName,
          {String planId = '', String scheduleId = '', String time = '', String dose = '', String note = ''}) =>
      _payload(id, drugName, planId, 0, scheduleId: scheduleId, time: time, dose: dose, note: note);

  static ({String planId, int stock, String scheduleId, String time, String name, String dose, String note})
      parsePayload(String payload) {
    final parts = payload.split('__');
    String at(int i) => parts.length > i ? parts[i] : '';
    String decoded(int i) {
      try {
        return Uri.decodeComponent(at(i)).trim();
      } catch (_) {
        return at(i).trim();
      }
    }
    return (
      planId: at(2),
      stock: int.tryParse(at(3)) ?? 10,
      scheduleId: at(4),
      time: at(5),
      name: payload.startsWith('dose_') ? decoded(1) : '',
      dose: decoded(6),
      note: decoded(7),
    );
  }

  /// Các liều trong một chuông (một payload hoặc nhiều payload nối '\n'): bỏ trùng, xếp
  /// theo tên thuốc để thứ tự không phụ thuộc chuông nào reo trước (DFOI-312).
  static List<AlarmDose> alarmDoses(String payloads, {String fallbackName = 'Thuốc uống'}) {
    final seen = <String>{};
    final out = <AlarmDose>[];
    for (final p in payloads.split('\n')) {
      if (p.isEmpty || !seen.add(p)) continue;
      final d = parsePayload(p);
      out.add(AlarmDose(
        payload: p,
        name: d.name.isNotEmpty ? d.name : fallbackName,
        dose: d.dose,
        note: d.note,
        planId: d.planId,
        stock: d.stock,
        scheduleId: d.scheduleId,
        time: d.time,
      ));
    }
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  static String _hhmm(int h, int m) =>
      '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';

  static String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static int _minutesOf(String time) {
    final p = time.split(':');
    return (int.tryParse(p[0]) ?? 0) * 60 + (p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0);
  }

  /// Ngày của cữ [time] mà người dùng đang xác nhận lúc [at]: cữ 23:58 nhắc lại sang
  /// 00:03 vẫn là cữ của hôm qua.
  @visibleForTesting
  static String doseDate(String time, DateTime at) {
    final slot = DateTime(at.year, at.month, at.day).add(Duration(minutes: _minutesOf(time)));
    return _date(slot.difference(at).inHours >= 12 ? slot.subtract(const Duration(days: 1)) : slot);
  }

  // ── Audio (via AlarmForegroundService) ──────────────────────────────────────

  /// Start alarm audio by launching AlarmForegroundService.
  /// drugName / payload are forwarded so the FGS can display the correct
  /// notification and the S25 screen receives the right arguments on tap.
  static Future<void> startAlarmAudio({
    String drugName = 'Thuốc uống',
    String payload = '',
  }) async {
    try {
      await _audioChannel.invokeMethod('startAlarm', {
        'drug_name': drugName,
        'payload': payload,
      });
    } catch (_) {}
  }

  /// Stop alarm audio and dismiss AlarmForegroundService.
  static Future<void> stopAlarmAudio() async {
    try {
      await _audioChannel.invokeMethod('stopAlarm');
    } catch (_) {}
    // Also cancel any residual flutter_local_notifications banner
    try {
      await _notifications.cancelAll();
    } catch (_) {}
  }

  // ── Permissions ─────────────────────────────────────────────────────────────

  static Future<void> requestPermissions() async {
    final android = _notifications
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) {
      await android.requestNotificationsPermission();
      try { await android.requestExactAlarmsPermission(); } catch (_) {}
      // Quyền hiện chuông trên màn hình khoá: không bật lặng lẽ ở đây, S44 giải thích rồi mới
      // mở cài đặt (lockScreenAlarm / openAlarmSettings).
    }
  }

  // ── Init ────────────────────────────────────────────────────────────────────

  static Future<void> init() async {
    _setupAlarmChannel();
    tz.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation('Asia/Ho_Chi_Minh'));
    } catch (_) {
      try { tz.setLocalLocation(tz.UTC); } catch (_) {}
    }

    const initSettings = InitializationSettings(
      android: AndroidInitializationSettings(notificationIcon),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      ),
    );

    await _notifications.initialize(
      initSettings,
      onDidReceiveNotificationResponse: _onNotificationTap,
    );

    // Create channel via flutter_local_notifications with drfamilyoi_alarm_v1
    const sound = RawResourceAndroidNotificationSound('drfamilyoi_alarm_v1');
    const channel = AndroidNotificationChannel(
      _channelId,
      'Báo thức uống thuốc',
      description: 'Thông báo báo thức uống thuốc đúng giờ',
      importance: Importance.max,
      playSound: true,
      sound: sound,
      enableVibration: true,
      audioAttributesUsage: AudioAttributesUsage.alarm,
    );
    final android = _notifications
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) {
      try {
        await android.deleteNotificationChannel('drfamilyoi_alarm_channel_v5');
        await android.deleteNotificationChannel('drfamilyoi_alarm_channel_v6');
        await android.deleteNotificationChannel('drfamilyoi_alarm_channel_v7');
      } catch (_) {}
      await android.createNotificationChannel(channel);
    }
    await requestPermissions();

    // Check if app was opened by an alarm before Flutter engine finished booting
    try {
      final pending = await _audioChannel.invokeMethod<dynamic>('getPendingAlarm');
      if (pending != null && pending is Map) {
        final map = Map<String, dynamic>.from(pending);
        final drugName = map['drug_name']?.toString() ?? 'Thuốc uống';
        final payload = map['payload']?.toString() ?? '';
        WidgetsBinding.instance.addPostFrameCallback((_) {
          openS25Screen(drugName, payload);
        });
      }
    } catch (_) {}
    // 🐴 ponytail: auto-flush offline logs on initialization
    syncOfflineData().ignore();
  }

  // ── Notification tap handler ─────────────────────────────────────────────────

  /// Called when the user taps the banner notification (fallback path).
  /// The FGS fullScreenIntent path shows S25 directly via MainActivity.
  static void _onNotificationTap(NotificationResponse response) {
    if (response.payload?.startsWith(consultationPayloadPrefix) == true) {
      final data = decodeConsultationPayload(response.payload);
      if (data != null) consultationRouter.receive(data, open: true);
      return;
    }
    // Cùng một plugin cho mọi thông báo cục bộ: lời mời gia đình không phải chuông thuốc. Any non-medication
    // payload is routed by type (unknown types open the notification center), never S25.
    if (openServerPush(response.payload)) return;
    // Medication reminders are patient-only: a pharmacist account tapping one (stale tray item, shared phone)
    // lands on its notification center, not on the patient alarm screen.
    if (pharmacistAccountActive) {
      openInbox();
      return;
    }
    final payload = response.payload ?? '';
    var drugName = 'Thuốc uống';
    if (payload.contains('__')) {
      final parts = payload.split('__');
      if (parts.length > 1 && parts[1].isNotEmpty) {
        drugName = Uri.decodeComponent(parts[1]);
      }
    } else if (payload.startsWith('dose_')) {
      final rest = payload.replaceFirst('dose_', '');
      if (rest.isNotEmpty && int.tryParse(rest) == null) drugName = rest;
    }
    stopAlarmAudio();
    openS25Screen(drugName, payload);
  }

  // ── Instant alarm (used by "Thử chuông ngay" button in S18/S19) ─────────────

  /// Shows alarm immediately: starts FGS (audio + fullScreenIntent + persistent notification).
  static Future<void> showInstantAlarm({
    int? id,
    required String drugName,
    String doseInfo = '1 viên · Sau ăn',
  }) async {
    final notifId = id ?? (DateTime.now().millisecondsSinceEpoch % 2147483647);
    final payload = _payload(notifId, drugName, '', 0);

    // 🐴 ponytail: AlarmForegroundService handles both looping audio and high-priority notification banner
    await startAlarmAudio(drugName: drugName, payload: payload);
  }

  // ── Scheduled alarm ──────────────────────────────────────────────────────────

  /// Schedules a dose alarm at [hour]:[minute] using native Android AlarmManager.setAlarmClock()
  /// via _audioChannel. When it fires, AlarmReceiver starts AlarmForegroundService
  /// which plays drfamilyoi_alarm_v1 looping and launches S25 full-screen.
  ///
  /// Có [endDate] là liều hằng ngày: AlarmReceiver tự hẹn lại +24h mỗi lần reo tới hết
  /// ngày [endDate], BootReceiver hẹn lại sau khi khởi động máy. Không có là chuông một lần
  /// (nhắc lại sau 5 phút). [doseTime] là giờ của cữ khi chuông reo sớm hơn (nhắc trước 5 phút).
  static Future<void> scheduleDoseAlarm(
    int id,
    String drugName,
    int hour,
    int minute, {
    String planId = '',
    int remainingStock = 10,
    String scheduleId = '',
    String? doseTime,
    DateTime? endDate,
  }) async {
    await requestPermissions();
    await _armDose(id, drugName, hour, minute,
        planId: planId,
        remainingStock: remainingStock,
        scheduleId: scheduleId,
        doseTime: doseTime,
        endDate: endDate);
  }

  static Future<void> _armDose(
    int id,
    String drugName,
    int hour,
    int minute, {
    String planId = '',
    int remainingStock = 10,
    String scheduleId = '',
    String? doseTime,
    DateTime? endDate,
    DateTime? startDate,
    String dose = '',
    String note = '',
  }) async {
    final now = DateTime.now();
    var target = DateTime(now.year, now.month, now.day, hour, minute);
    // Liệu trình bắt đầu sau hôm nay: cữ đầu tiên là ngày bắt đầu.
    if (startDate != null) {
      final first = DateTime(startDate.year, startDate.month, startDate.day, hour, minute);
      if (first.isAfter(target)) target = first;
    }

    if (target.isBefore(now)) {
      if (target.hour == now.hour && target.minute == now.minute) {
        target = now.add(const Duration(seconds: 5));
      } else {
        target = target.add(const Duration(days: 1));
      }
    }

    final endAt = endDate == null
        ? null
        : DateTime(endDate.year, endDate.month, endDate.day, 23, 59, 59);
    // Hết liệu trình rồi thì không hẹn nữa (và gỡ chuông cũ cùng id nếu còn).
    if (endAt != null && target.isAfter(endAt)) {
      await _cancelNative(id);
      return;
    }

    var delayMs = target.difference(now).inMilliseconds;
    if (delayMs < 1000) delayMs = 1000;
    final payload = _payload(id, drugName, planId, remainingStock,
        scheduleId: scheduleId, time: doseTime ?? _hhmm(hour, minute), dose: dose, note: note);

    try {
      await _audioChannel.invokeMethod('scheduleAlarm', {
        'id': id,
        'drug_name': drugName,
        'payload': payload,
        'delay_ms': delayMs,
        if (endAt != null) 'trigger_at': target.millisecondsSinceEpoch,
        if (endAt != null) 'end_at': endAt.millisecondsSinceEpoch,
      });
    } catch (_) {}
  }

  static Future<void> _cancelNative(int id) async {
    try { await _audioChannel.invokeMethod('cancelAlarm', {'id': id}); } catch (_) {}
    try { await _notifications.cancel(id); } catch (_) {}
  }

  static const _dayMs = 24 * 60 * 60 * 1000;

  /// Which armed daily alarms belong to one dose ([scheduleId] at [doseAt]) and where they move.
  /// [forward]: the dose was handled before it rang (taken / skipped on S14), so its alarm and its
  /// "5 minutes before" alarm still due today move to tomorrow. Otherwise (undo) an alarm moved
  /// that way comes back to today, as long as the dose time has not passed yet.
  /// [armed] is what native `listAlarms` returns: {id, payload, trigger_at, end_at}.
  @visibleForTesting
  static List<({int id, String payload, int triggerAt, int endAt})> alarmsToShift(
    List<Map> armed, {
    required String scheduleId,
    required DateTime doseAt,
    required DateTime now,
    required bool forward,
  }) {
    final out = <({int id, String payload, int triggerAt, int endAt})>[];
    if (scheduleId.isEmpty) return out;
    final due = doseAt.millisecondsSinceEpoch;
    for (final a in armed) {
      final payload = a['payload']?.toString() ?? '';
      if (parsePayload(payload).scheduleId != scheduleId) continue;
      final t = (a['trigger_at'] as num?)?.toInt();
      final end = (a['end_at'] as num?)?.toInt();
      if (t == null || end == null) continue;
      // The occurrence that belongs to this dose: today's ring, or (undo) the one moved off it.
      final occurrence = forward ? t : t - _dayMs;
      final belongs = occurrence > due - 12 * 60 * 60 * 1000 && occurrence <= due + 60 * 1000;
      if (!belongs || occurrence <= now.millisecondsSinceEpoch) continue;
      out.add((id: (a['id'] as num).toInt(), payload: payload, triggerAt: forward ? t + _dayMs : occurrence, endAt: end));
    }
    return out;
  }

  /// Moves today's native alarm of one dose to tomorrow ([forward]) or back (undo). Works offline:
  /// it only reads the alarms stored on the phone. Before this, a dose marked taken on S14 ahead
  /// of time still rang at its time (DFOI-387 BUG-4).
  static Future<void> _shiftTodaysAlarm(String scheduleId, String date, String time, {required bool forward}) async {
    if (scheduleId.isEmpty || time.isEmpty) return;
    final day = DateTime.tryParse(date);
    if (day == null) return;
    try {
      final doseAt = DateTime(day.year, day.month, day.day).add(Duration(minutes: _minutesOf(time)));
      final armed = await _audioChannel.invokeListMethod<Map>('listAlarms') ?? const [];
      for (final a in alarmsToShift(armed, scheduleId: scheduleId, doseAt: doseAt, now: DateTime.now(), forward: forward)) {
        if (a.triggerAt > a.endAt) {
          await _cancelNative(a.id);
          continue;
        }
        await _audioChannel.invokeMethod('scheduleAlarm', {
          'id': a.id,
          'drug_name': parsePayload(a.payload).name,
          'payload': a.payload,
          'delay_ms': a.triggerAt - DateTime.now().millisecondsSinceEpoch,
          'trigger_at': a.triggerAt,
          'end_at': a.endAt,
        });
      }
    } catch (e) {
      debugPrint('shiftTodaysAlarm: $e');
    }
  }

  /// Hẹn chuông hằng ngày cho mọi cữ của một thuốc. [slots] theo thứ tự cố định
  /// (giờ hẹn tăng dần) để id chuông của cữ thứ i lần nào cũng như nhau.
  static Future<void> _armPlan({
    required String planId,
    required String name,
    required List<({String id, String time})> slots,
    required DateTime endDate,
    required num stock,
    DateTime? startDate,
    bool remindBefore = false,
    String dose = '',
    String note = '',
    Set<String> handledToday = const {},
  }) async {
    // Số tồn trong payload chỉ để tham khảo — markDoseTaken đọc tồn kho từ DB.
    final payloadStock = stock.round();
    final now = DateTime.now();
    for (var i = 0; i < slots.length; i++) {
      final m = _minutesOf(slots[i].time);
      final time = _hhmm(m ~/ 60, m % 60);
      final start = slotStart(startDate, now, handledToday: handledToday.contains(slots[i].id));
      await _armDose(_safeNotificationId(planId, i), name, m ~/ 60, m % 60,
          planId: planId, remainingStock: payloadStock, scheduleId: slots[i].id, endDate: endDate, startDate: start,
          dose: dose, note: note);
      final preId = _safeNotificationId('${planId}_pre', i);
      if (remindBefore) {
        final pre = (m - 5 + 24 * 60) % (24 * 60);
        // Cữ 00:02 nhắc trước lúc 23:57 hôm trước: ngày bắt đầu của chuông nhắc lùi theo.
        final preStart = start == null || pre <= m ? start : start.subtract(const Duration(days: 1));
        await _armDose(preId, '$name (uống sau 5 phút)', pre ~/ 60, pre % 60,
            planId: planId, remainingStock: payloadStock, scheduleId: slots[i].id, doseTime: time,
            endDate: endDate, startDate: preStart, dose: dose, note: note);
      } else {
        // Tắt "nhắc trước" khi sửa: gỡ chuông nhắc cũ của cữ này.
        await _cancelNative(preId);
      }
    }
  }

  /// Ngày bắt đầu hẹn chuông của một cữ. Cữ hôm nay đã uống / bỏ qua thì hẹn từ ngày mai: dời giờ
  /// ăn về sau (081) hoặc mở lại app không làm chuông reo lại cho liều đã xử lý.
  static DateTime? slotStart(DateTime? planStart, DateTime now, {required bool handledToday}) {
    if (!handledToday) return planStart;
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    return planStart != null && planStart.isAfter(tomorrow) ? planStart : tomorrow;
  }

  static Future<void> _cancelPlan(String planId) async {
    for (var i = 0; i < 10; i++) {
      await _cancelNative(_safeNotificationId(planId, i));
      await _cancelNative(_safeNotificationId('${planId}_pre', i));
    }
  }

  /// Chuông nằm trên máy, lịch nằm trên Supabase. Mở app (đã đăng nhập) thì đối chiếu:
  /// hẹn lại mọi cữ của thuốc đang dùng (cũng là cách nâng chuông hẹn trước bản này lên
  /// chuông hằng ngày), gỡ chuông của thuốc đã xoá/đã hết hạn/của tài khoản khác.
  static Future<void> resyncAlarms({String? onlyPlanId}) async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return;
    try {
      final query = _db
          .from('medication_plans')
          .select('id, custom_medicine_name, dosage, instructions, stock_quantity, start_date, end_date, remind_before, alarm_enabled, '
              'medication_schedules(id, reminder_time)')
          .eq('patient_id', uid)
          .eq('status', 'ACTIVE')
          .gte('end_date', _date(DateTime.now()));
      final rows = await (onlyPlanId == null ? query : query.eq('id', onlyPlanId));

      // Cữ hôm nay đã uống / bỏ qua đúng ở giờ đang hẹn: hẹn từ ngày mai (dời giờ ăn về sau ở S57
      // không làm chuông reo lại cho liều đã uống).
      final timeOf = {
        for (final r in rows)
          for (final s in r['medication_schedules'] as List? ?? const [])
            s['id'].toString(): _minutesOf(s['reminder_time'].toString()),
      };
      final handled = await _handledToday(timeOf);

      final keep = <int>{};
      for (final r in rows) {
        // Tắt chuông ở S19 (059): không giữ id nào, vòng dưới gỡ chuông còn sót.
        if (r['alarm_enabled'] == false) continue;
        final planId = r['id'] as String;
        final slots = _slotsOf(r['medication_schedules'] as List? ?? const []);
        final remindBefore = r['remind_before'] == true;
        for (var i = 0; i < slots.length; i++) {
          keep.add(_safeNotificationId(planId, i));
          if (remindBefore) keep.add(_safeNotificationId('${planId}_pre', i));
        }
        final end = DateTime.tryParse(r['end_date']?.toString() ?? '');
        if (end == null) continue;
        await _armPlan(
          planId: planId,
          name: r['custom_medicine_name'] as String? ?? 'Thuốc uống',
          slots: slots,
          endDate: end,
          startDate: DateTime.tryParse(r['start_date']?.toString() ?? ''),
          stock: (r['stock_quantity'] as num?) ?? 0,
          remindBefore: remindBefore,
          // Cùng cách tách của TodayDose.meta: "2 viên (Viên nén)" → "2 viên", "Bữa ăn: Sau ăn" → "Sau ăn".
          dose: (r['dosage'] as String? ?? '').split('(').first.trim(),
          note: (r['instructions'] as String? ?? '').replaceFirst('Bữa ăn: ', '').trim(),
          handledToday: handled,
        );
      }

      final armed = await _audioChannel.invokeListMethod<Map>('listAlarms') ?? const [];
      for (final a in armed) {
        final id = (a['id'] as num).toInt();
        final planId = parsePayload(a['payload']?.toString() ?? '').planId;
        if (onlyPlanId != null && planId != onlyPlanId) continue;
        // Thuốc tạo lúc offline (planId không phải uuid) chưa có trên server: để nguyên.
        if (_isUuid(planId) && !keep.contains(id)) await _cancelNative(id);
      }
    } catch (e) {
      debugPrint('resyncAlarms: $e');
    }
  }

  /// Schedules (id → minute of its current time) whose dose today is already taken / skipped
  /// at that time: their alarm is armed from tomorrow.
  static Future<Set<String>> _handledToday(Map<String, int> timeOf) async {
    final handled = <String>{};
    if (timeOf.isEmpty) return handled;
    final logs = await _db
        .from('medication_logs')
        .select('schedule_id, scheduled_time')
        .inFilter('schedule_id', timeOf.keys.toList())
        .eq('scheduled_date', _date(DateTime.now()))
        .inFilter('status', [DoseStatus.taken, DoseStatus.skipped]);
    for (final l in logs) {
      final id = l['schedule_id'].toString();
      if (timeOf[id] == _minutesOf(l['scheduled_time'].toString())) handled.add(id);
    }
    return handled;
  }

  static List<({String id, String time})> _slotsOf(List schedules) {
    final slots = [
      for (final s in schedules)
        (id: s['id']?.toString() ?? '', time: s['reminder_time']?.toString() ?? '00:00'),
    ];
    return _sorted(slots);
  }

  /// Schedule a test alarm after [delaySeconds] for lock-screen testing.
  /// Uses native AlarmManager.setAlarmClock() for guaranteed lock-screen wake up and looping audio.
  static Future<void> scheduleTestAlarm(
    String drugName, {
    int delaySeconds = 5,
    String dose = '',
    String note = '',
  }) async {
    await requestPermissions();
    final id = DateTime.now().millisecondsSinceEpoch % 2147483647;
    final payload = _payload(id, drugName, '', 0, dose: dose, note: note);

    try {
      await _audioChannel.invokeMethod('scheduleAlarm', {
        'id': id,
        'drug_name': drugName,
        'payload': payload,
        'delay_ms': delaySeconds * 1000,
      });
    } catch (e) {
      debugPrint('scheduleTestAlarm error: $e');
    }
  }

  // ── Refill check ─────────────────────────────────────────────────────────────

  /// Id thông báo "Sắp hết thuốc" của một thuốc; checkRefill và lúc gỡ dùng chung để không lệch.
  static int refillNotifId(int drugId) => ((drugId.abs() % 100000) + 100000) % 2147483647;

  /// Nạp thêm thuốc vượt ngưỡng thì gỡ thông báo sắp hết; còn ≤ ngưỡng thì giữ nguyên.
  static bool isRestocked(num stock) => stock > _lowStockThreshold;

  static Future<void> _clearRefillIfRestocked(String planId, num stock) async {
    if (!isRestocked(stock)) return;
    try { await _notifications.cancel(refillNotifId(planId.hashCode)); } catch (_) {}
  }

  static Future<void> checkRefill(
    int drugId,
    String drugName,
    num stockQuantity,
  ) async {
    if (stockQuantity <= _lowStockThreshold) {
      final notifId = refillNotifId(drugId);
      await _notifications.show(
        notifId,
        'Sắp hết thuốc!',
        'Thuốc $drugName chỉ còn ${fmtQty(stockQuantity)} đơn vị. Vui lòng mua thêm.',
        const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId, 'Báo thức uống thuốc',
            channelDescription: 'Thông báo báo thức uống thuốc đúng giờ',
            importance: Importance.high,
            priority: Priority.high,
            playSound: true,
            color: notificationAccent,
          ),
          iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
        ),
      );
    }
  }

  // ── Dose lifecycle ───────────────────────────────────────────────────────────

  /// Dùng mã nhật ký nếu đã có. Với chuông cũ chỉ có mã thuốc, chỉ ghi khi
  /// xác định được đúng một cữ, tránh đoán giờ sau khi người dùng đổi lịch.
  static Future<bool> markDoseTaken(
    String doseId,
    String planId,
    String drugName,
    int remainingStock, {
    num doseQuantity = 1,
    String scheduleId = '',
    String scheduledTime = '',
    String? scheduledDate,
  }) async {
    final now = DateTime.now();
    final currentUid = auth.supabaseReady ? _db.auth.currentUser?.id : null;
    final entry = <String, dynamic>{
      'userId': ?currentUid,
      'doseId': doseId,
      'planId': planId,
      'scheduleId': scheduleId,
      'scheduledTime': scheduledTime,
      // Ngày của cữ chốt lúc bấm, không phải lúc đồng bộ.
      'scheduledDate': scheduledDate ?? (scheduledTime.isNotEmpty ? doseDate(scheduledTime, now) : ''),
      'qty': doseQuantity > 0 ? doseQuantity : 1,
      'drugName': drugName,
      'action': 'taken',
      // Có hậu tố Z: chuỗi không múi giờ bị Postgres (session UTC) đọc là UTC, lệch 7 tiếng.
      'taken_at': now.toUtc().toIso8601String(),
    };
    final synced = await _serializeDoseAction(() async {
      try {
        await _recordTaken(entry, live: true);
        return true;
      } on DoseNotApplied {
        // Refusal is final. Neither queue this tap nor move the alarm below.
        rethrow;
      } catch (_) {
        final prefs = await SharedPreferences.getInstance();
        final actions = prefs.getStringList(_offlineKey) ?? [];
        await prefs.setStringList(_offlineKey, [...actions, jsonEncode(entry)]);
        return false;
      }
    });
    // Taken ahead of time (S14): today's alarm for this dose must not ring any more, online or not.
    await _shiftTodaysAlarm(scheduleId, entry['scheduledDate'] as String, scheduledTime, forward: true);
    return synced;
  }

  /// Lỗi kết nối được xếp hàng. Cữ không xác định được trả về DoseNotApplied.
  /// [live] = the tap itself, not a queued replay: the server clock orders it.
  static Future<void> _recordTaken(Map<String, dynamic> e, {bool live = false}) async {
    // Giờ máy (Việt Nam) để chọn cữ và ngày; dòng hàng đợi cũ không có múi giờ là giờ máy sẵn.
    final takenAt = (DateTime.tryParse(e['taken_at']?.toString() ?? '') ?? DateTime.now()).toLocal();
    final planId = e['planId']?.toString() ?? '';
    final doseId = e['doseId']?.toString() ?? '';
    var scheduleId = e['scheduleId']?.toString() ?? '';
    var time = e['scheduledTime']?.toString() ?? '';
    var date = e['scheduledDate']?.toString() ?? '';
    final qty = (e['qty'] as num?) ?? 1;

    if (!_isUuid(doseId) && !_isUuid(scheduleId)) {
      if (!_isUuid(planId)) throw const DoseNotApplied('UNAVAILABLE');
      final schedules = await _db
          .from('medication_schedules')
          .select('id, reminder_time')
          .eq('plan_id', planId);
      final matches = schedules.where((s) =>
          time.isEmpty || hhmm(s['reminder_time'].toString()) == hhmm(time));
      if (matches.length != 1) throw const DoseNotApplied('UNAVAILABLE');
      scheduleId = matches.single['id'].toString();
      time = matches.single['reminder_time'].toString();
    }
    if (!_isUuid(doseId) && date.isEmpty) date = doseDate(time, takenAt);

    final status = e['action'] == 'undo' ? DoseStatus.pending : DoseStatus.taken;
    await _recordDose(doseId, scheduleId, date, time, status, qty, live ? null : takenAt, e['drugName']?.toString() ?? '');
  }

  static Future<void> _recordDose(
    String id, String schedule, String date, String time, String status, num quantity, DateTime? at, String name,
  ) async {
    final result = await _db.rpc('record_medication_dose', params: {
      'p_log': _isUuid(id) ? id : null,
      'p_schedule': _isUuid(schedule) ? schedule : null,
      'p_date': date.isEmpty ? null : date,
      'p_time': time.isEmpty ? null : time,
      'p_action': status,
      'p_quantity': quantity > 0 ? quantity : 1,
      'p_action_at': at?.toUtc().toIso8601String(),
    }) as Map<String, dynamic>?;
    if (result == null || result['applied'] != true) {
      throw DoseNotApplied(result?['reason'] as String? ?? 'UNAVAILABLE');
    }
    if (result['stockChanged'] != true) return;
    final planId = result['planId'] as String;
    final stock = result['stock'] as num;
    try {
      if (status == DoseStatus.taken) {
        await checkRefill(planId.hashCode, name, stock);
      } else {
        await _clearRefillIfRestocked(planId, stock);
      }
    } catch (e) {
      debugPrint('Dose saved. Could not update refill reminder: $e');
    }
  }

  static Future<void> _doseQueue = Future<void>.value();

  /// Widget tests run each test in its own fake-async zone; a queue left by the previous test never
  /// completes in the next one. The app has one zone, so only tests reset it.
  @visibleForTesting
  static void resetDoseQueue() => _doseQueue = Future<void>.value();

  static Future<T> _serializeDoseAction<T>(Future<T> Function() action) {
    final result = _doseQueue.then((_) => action());
    _doseQueue = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  /// Bỏ thao tác hết hiệu lực khi đồng bộ để hàng đợi không bị kẹt.
  static bool _syncing = false;

  static Future<void> syncOfflineData() async {
    // init, S18 và S26 cùng gọi: chạy song song thì một liều bị trừ kho hai lần.
    if (_syncing) return;
    _syncing = true;
    try {
      await _serializeDoseAction(() async {
        final prefs = await SharedPreferences.getInstance();
        final actions = prefs.getStringList(_offlineKey) ?? [];
        if (actions.isEmpty) return;

        final currentUid = auth.supabaseReady ? _db.auth.currentUser?.id : null;
        final remaining = <String>[];
        for (final act in actions) {
          Map<String, dynamic> entry;
          try {
            entry = jsonDecode(act) as Map<String, dynamic>;
          } catch (_) {
            continue; // hỏng thì bỏ, đừng giữ lại mãi
          }
          // Drop queued entries belonging to a previous account on shared devices.
          final owner = entry['userId']?.toString();
          if (owner != null && currentUid != null && owner != currentUid) {
            continue;
          }
          try {
            await _recordTaken(entry);
          } on DoseNotApplied {
            // Superseded by a later action, or the dose is gone: drop it.
          } catch (_) {
            remaining.add(act);
          }
        }
        await prefs.setStringList(_offlineKey, remaining);
      });
    } finally {
      _syncing = false;
    }
  }

  /// Timeline hôm nay của chính người dùng (S14), hoặc của thành viên [patientId] (S16).
  /// RPC kiểm quyền (thành viên bị khoá thì lỗi 42501) và chỉ trả thuốc đang dùng
  /// trong khoảng start_date..end_date.
  static Future<List<TodayDose>> fetchToday({String? patientId}) async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return [];
    syncOfflineData().ignore();
    final today = _date(DateTime.now());
    final rows = await _db.rpc('get_daily_medication_timeline', params: {
      'p_patient_id': patientId ?? uid,
      'p_date': today,
    }) as List;
    if (rows.isEmpty && (patientId == null || patientId == uid)) {
      return _readOwnScheduledDoses(uid, today);
    }
    return rows.map((r) => TodayDose.fromRow(Map<String, dynamic>.from(r as Map))).toList();
  }

  // A schedule is enough to show a dose. A log supplies the status once one exists.
  // The family timeline continues to use the RPC's access rules.
  static Future<List<TodayDose>> _readOwnScheduledDoses(String uid, String date) async {
    final plans = await _db
        .from('medication_plans')
        .select('custom_medicine_name, dosage, instructions, '
            'medication_schedules(id, reminder_time, '
            'medication_logs(id, scheduled_time, status, taken_at))')
        .eq('patient_id', uid)
        .eq('status', 'ACTIVE')
        .lte('start_date', date)
        .gte('end_date', date)
        .eq('medication_schedules.medication_logs.scheduled_date', date);

    final doses = <TodayDose>[];
    for (final plan in plans) {
      for (final schedule in plan['medication_schedules'] as List) {
        final time = hhmm(schedule['reminder_time'].toString());
        final log = (schedule['medication_logs'] as List)
            .where((row) => hhmm(row['scheduled_time'].toString()) == time)
            .firstOrNull;
        doses.add(TodayDose.fromRow({
          'schedule_id': schedule['id'],
          'scheduled_date': date,
          'scheduled_time': time,
          'medicine_name': plan['custom_medicine_name'],
          'dosage': plan['dosage'],
          'instructions': plan['instructions'],
          'log_id': log?['id'],
          'log_status': log?['status'],
          'taken_at': log?['taken_at'],
        }));
      }
    }
    return doses..sort((a, b) => _minutesOf(a.time).compareTo(_minutesOf(b.time)));
  }

  static Future<void> _changeDose(TodayDose dose, String action) async {
    final at = DateTime.now();
    await _serializeDoseAction(() async {
      final prefs = await SharedPreferences.getInstance();
      final actions = prefs.getStringList(_offlineKey) ?? [];
      final logId = dose.logId ?? '';
      final kept = actions.where((act) {
        try {
          final e = jsonDecode(act) as Map<String, dynamic>;
          return !((_isUuid(logId) && e['doseId'] == logId) ||
              (e['scheduleId'] == dose.scheduleId &&
                  _minutesOf(e['scheduledTime']?.toString() ?? '') == _minutesOf(dose.time) &&
                  (e['scheduledDate'] ?? dose.date) == dose.date));
        } catch (_) {
          return true;
        }
      }).toList();
      final wasQueued = kept.length != actions.length;
      try {
        // The original write could already have committed before the phone lost its response.
        await _recordDose(logId, dose.scheduleId, dose.date, dose.time, action, dose.quantity, null, dose.name);
      } on DoseNotApplied {
        // Discard superseded offline entries but still report this live refusal.
        if (wasQueued) await prefs.setStringList(_offlineKey, kept);
        rethrow;
      } catch (_) {
        if (!wasQueued || action != DoseStatus.pending) rethrow;
        final uid = auth.supabaseReady ? _db.auth.currentUser?.id : null;
        kept.add(jsonEncode({
          'userId': ?uid,
          'doseId': logId,
          'scheduleId': dose.scheduleId,
          'scheduledTime': dose.time,
          'scheduledDate': dose.date,
          'qty': dose.quantity,
          'drugName': dose.name,
          'action': 'undo',
          'taken_at': at.toUtc().toIso8601String(),
        }));
      }
      if (wasQueued) await prefs.setStringList(_offlineKey, kept);
    });
    await _shiftTodaysAlarm(dose.scheduleId, dose.date, dose.time, forward: action != DoseStatus.pending);
  }

  static Future<void> markDoseSkipped(TodayDose dose) => _changeDose(dose, DoseStatus.skipped);

  /// "Đã uống" một thuốc của chuông (S25). Không có mạng thì xếp hàng, vẫn coi là xong.
  static Future<bool> takeAlarmDose(AlarmDose d) => markDoseTaken('', d.planId, d.name, d.stock,
      doseQuantity: d.dose.isEmpty ? 1 : Dosage.parse(d.dose).amount,
      scheduleId: d.scheduleId,
      scheduledTime: d.time);

  /// "Bỏ qua" một thuốc của chuông (S25). Cần mạng (ném lỗi). Chuông thử, chuông hẹn trước
  /// khi có scheduleId: không ghi được nếu thiếu thông tin cữ.
  static Future<void> skipAlarmDose(AlarmDose d) async {
    if (!_isUuid(d.scheduleId) || d.time.isEmpty) throw const DoseNotApplied('UNAVAILABLE');
    await markDoseSkipped(TodayDose(
        scheduleId: d.scheduleId, date: doseDate(d.time, DateTime.now()), time: d.time, name: d.name, dosage: d.dose));
  }

  static Future<void> undoDoseTaken(TodayDose dose) => _changeDose(dose, DoseStatus.pending);

  // ── CRUD ─────────────────────────────────────────────────────────────────────

  static bool trackingEnded(Map<String, dynamic> medication, {DateTime? now}) {
    final status = medication['status'];
    if (status == 'COMPLETED' ||
        status == 'INACTIVE' ||
        medication['tracking_ended_at'] != null) {
      return true;
    }
    final end = medication['end_date'] as DateTime?;
    if (medication['long_term'] == true || end == null) return false;
    final today = now ?? DateTime.now();
    return end.isBefore(DateTime(today.year, today.month, today.day));
  }

  /// Thuốc của chính người dùng, hoặc của thành viên [patientId] (S13). Lọc theo patient_id: RLS cho
  /// chủ nhóm đọc cả thuốc của thành viên, trước đây lẫn vào tủ thuốc của chủ nhóm.
  static Future<List<Map<String, dynamic>>> fetchMedications({String? patientId}) async {
    final patient = patientId ?? _db.auth.currentUser?.id;
    if (patient == null) return [];
    syncOfflineData().ignore();
    final rows = await _db
        .from('medication_plans')
        .select('*, medication_schedules(id, reminder_time, meal)')
        .eq('patient_id', patient)
        .neq('status', 'INACTIVE')
        .order('created_at', ascending: false);
    return rows.map((r) {
      final dosage = Dosage.parse(r['dosage'] as String? ?? '');
      final start = DateTime.tryParse(r['start_date']?.toString() ?? '');
      final end = DateTime.tryParse(r['end_date']?.toString() ?? '');
      final longTerm = end != null && isLongTerm(end);
      // Không suy ra được (dài hạn, ngày hỏng) thì để trống: S19 bắt nhập lại, không đoán 30.
      int? durationDays;
      if (start != null && end != null && !longTerm) {
        final d = durationDaysOf(start, end);
        if (d >= 1 && d <= maxDurationDays) durationDays = d;
      }

      final inst = r['instructions'] as String? ?? '';
      var mealTiming = 'Sau ăn';
      if (inst.startsWith('Bữa ăn: ')) mealTiming = inst.replaceFirst('Bữa ăn: ', '');

      final schedules = r['medication_schedules'] as List? ?? [];
      final slots = planSlots(schedules);
      final stock = (r['stock_quantity'] as num?) ?? 0;

      return {
        'id': r['id'],
        'patient_id': r['patient_id'],
        'status': r['status'],
        'tracking_ended_at': DateTime.tryParse(r['tracking_ended_at']?.toString() ?? '')?.toLocal(),
        'name': r['custom_medicine_name'] ?? 'Thuốc',
        'commercial_drug_id': r['commercial_drug_id'],
        'dosage_per_time': dosage.perTime,
        'amount': dosage.amount,
        'unit': dosage.unit,
        'form': dosage.form,
        'doses_per_day': schedules.isNotEmpty ? schedules.length : 1,
        'duration_days': durationDays,
        'long_term': longTerm,
        'start_date': start,
        'end_date': end,
        'meal_timing': mealTiming,
        'offline_alarm': r['alarm_enabled'] != false,
        'remind_before': r['remind_before'] == true,
        'alarm_times': slots.times,
        'schedule_slots': {for (final s in schedules) s['id'] as String: s['reminder_time'] as String},
        'schedule_mode': r['schedule_mode'] ?? 'CUSTOM',
        'alarm_meals': slots.meals,
        'stock_quantity': stock,
        // 184: thuốc theo toa dược sĩ đã xác nhận — S19 chỉ cho đổi giờ, chuông, tồn kho.
        'dose_locked': r['dose_locked'] == true,
        // 201: thuốc xác nhận từ đơn quét (S22) thêm vào tủ thì không thể sửa được.
        'prescription_locked': r['prescription_locked'] == true,
      };
    }).toList();
  }

  /// Giờ và bữa (081) của các cữ, sắp theo giờ mà vẫn đi cặp: S19 sửa thuốc theo bữa cần biết
  /// cữ nào là bữa nào.
  static ({List<String> times, List<String?> meals}) planSlots(List schedules) {
    // Postgres `time` comes back as HH:MM:SS; every screen shows HH:MM (Fu 18/11, "Giờ đã chọn" on S19).
    final rows = [for (final s in schedules) (time: hhmm('${s['reminder_time']}'), meal: s['meal'] as String?)]
      ..sort((a, b) => _minutesOf(a.time).compareTo(_minutesOf(b.time)));
    return (times: [for (final r in rows) r.time], meals: [for (final r in rows) r.meal]);
  }

  /// `08:00:00` → `08:00`. Anything without a seconds part is returned as is.
  static String hhmm(String time) {
    final t = time.trim();
    return RegExp(r'^\d{1,2}:\d{2}:\d{2}').hasMatch(t) ? t.substring(0, t.lastIndexOf(':')) : t;
  }

  /// Thuốc dài hạn (huyết áp, tiểu đường): end_date = 9999-12-31 — xem migration 059.
  static final longTermEnd = DateTime(9999, 12, 31);
  static bool isLongTerm(DateTime end) => end.year >= 9999;

  /// S19 nhận 1–365 ngày, hoặc "Dài hạn".
  static const maxDurationDays = 365;

  /// Ngày uống cuối cùng, hoặc [longTermEnd]. end_date gồm cả ngày đó (059, job 008 lọc
  /// `between`), nên 7 ngày từ 08/10 là tới hết 14/10. Trước DFOI-280 là bắt đầu + số ngày:
  /// "7 ngày" reo 8 ngày, và thuốc lưu khi đó giờ mở ra thấy đúng số ngày thật (8).
  static DateTime endDateFor(DateTime start, int durationDays, {bool longTerm = false}) =>
      longTerm ? longTermEnd : DateTime(start.year, start.month, start.day + durationDays - 1);

  /// Ngược lại của [endDateFor]: số ngày uống, tính cả ngày bắt đầu và ngày cuối.
  static int durationDaysOf(DateTime start, DateTime end) =>
      DateTime.utc(end.year, end.month, end.day).difference(DateTime.utc(start.year, start.month, start.day)).inDays + 1;

  static String? _doseLogStartDate(int? days) {
    if (days == null) return null;
    final today = DateTime.now().toUtc().add(const Duration(hours: 7));
    return _date(DateTime.utc(today.year, today.month, today.day - days + 1));
  }

  /// Thống kê toàn bộ nhật ký trong khoảng đã chọn, kể cả các dòng ngoài
  /// giới hạn tải danh sách.
  static Future<DoseLogSummary> fetchDoseLogSummary({int? days}) async {
    if (_db.auth.currentUser == null) {
      return (onTime: 0, late: 0, notTaken: 0, totalRows: 0);
    }
    final data = await _db.rpc<Map<String, dynamic>>(
      'get_my_dose_log_summary',
      params: {'p_from_date': _doseLogStartDate(days)},
    );
    return (
      onTime: data['on_time'] as int,
      late: data['late'] as int,
      notTaken: data['not_taken'] as int,
      totalRows: data['total_rows'] as int,
    );
  }

  /// S49 (DFOI-467): mỗi ngày một dòng, mới nhất trước, 30 ngày mỗi trang (158).
  /// [problemsOnly] chỉ giữ ngày có liều trễ hoặc không uống.
  static Future<DoseDayPage> fetchDoseLogDays({
    int? days,
    String? before,
    bool problemsOnly = false,
  }) async {
    if (_db.auth.currentUser == null) return (days: <DoseDay>[], next: null);
    final data = await _db.rpc<Map<String, dynamic>>(
      'get_my_dose_log_days',
      params: {
        'p_from_date': _doseLogStartDate(days),
        'p_before': before,
        'p_limit': 30,
        'p_problems_only': problemsOnly,
      },
    );
    return (
      days: [
        for (final d in data['days'] as List)
          (
            date: d['date'] as String,
            total: d['total'] as int,
            onTime: d['on_time'] as int,
            late: d['late'] as int,
            notTaken: d['not_taken'] as int,
          ),
      ],
      next: data['next'] as String?,
    );
  }

  /// Các liều của chính người dùng trong một ngày ([date] `yyyy-MM-dd`), mới nhất trước.
  /// Lọc theo patient_id: RLS cho đọc cả liều của người trong nhóm gia đình, trước đây
  /// lẫn vào nhật ký và tỉ lệ tuân thủ của mình.
  static Future<List<Map<String, dynamic>>> fetchDoseLogDay(String date) async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return [];
    final rows = await _db
        .from('medication_logs')
        .select(
          'id, status, scheduled_date, scheduled_time, taken_at, '
          'medication_schedules!inner(medication_plans!inner(patient_id, custom_medicine_name))',
        )
        .eq('medication_schedules.medication_plans.patient_id', uid)
        .eq('scheduled_date', date)
        .order('scheduled_time', ascending: false)
        .order('id', ascending: false);
    return [
      for (final r in rows)
        {
          'id': r['id'],
          'status': r['status'],
          'outcome': classifyDose(
            status: r['status']?.toString(),
            scheduledDate: date,
            scheduledTime: r['scheduled_time']?.toString() ?? '',
            takenAt: r['taken_at']?.toString(),
          ),
          'scheduled_at': '$date ${hhmm(r['scheduled_time']?.toString() ?? '')}',
          'taken_at': r['taken_at'],
          'medications': {
            'name': ((r['medication_schedules'] as Map?)?['medication_plans'] as Map?)?['custom_medicine_name'] ?? 'Thuốc',
          },
        },
    ];
  }

  static Future<Map<String, dynamic>> saveMedication({
    required String name,
    required String form,
    required String dosagePerTime,
    required int dosesPerDay,
    required List<String> alarmTimes,
    required int durationDays,
    required String mealTiming,
    required bool remindBefore,
    required bool offlineAlarm,
    num? stockQuantity,
    DateTime? startDate,
    bool longTerm = false,
    String? commercialDrugId,
    String? requestId,
    String? patientId, // chủ nhóm thêm cho thành viên; null = của chính mình
    // 081: MEAL = giờ suy từ giờ ăn, đổi giờ ăn là cữ dời theo; [slotMeals] đi cặp với [alarmTimes].
    String scheduleMode = 'CUSTOM',
    int? mealOffsetMinutes,
    List<Meal?>? slotMeals,
    bool prescriptionLocked = false,
  }) async {
    final user = _db.auth.currentUser;
    final now = DateTime.now();
    final start = startDate ?? DateTime(now.year, now.month, now.day);

    final endDate = endDateFor(start, durationDays, longTerm: longTerm);
    // Không nhập số còn lại (S22 OCR): đủ cho cả liệu trình, dài hạn tính 30 ngày.
    final stock = stockQuantity ??
        Dosage.parse(dosagePerTime, fallbackForm: form).amount * dosesPerDay * (longTerm ? 30 : durationDays);
    // Không mạng thì ném lỗi cho S19 báo — trước đây nuốt lỗi, hẹn chuông với id giả
    // và báo "đã lưu" cho một thuốc không có trên server (không S14, không nhật ký).
    final planId = requestId ?? newRequestId();
    final saved = await _saveSchedule(planId, name, {
      'patient_id': patientId ?? user?.id,
      'custom_medicine_name': name,
      // Chọn từ dược thư ở S19: gắn biệt dược thật, không chỉ chuỗi tên gõ tay.
      'commercial_drug_id': commercialDrugId,
      'dosage': '$dosagePerTime ($form)',
      'instructions': 'Bữa ăn: $mealTiming',
      'frequency_type': 'daily',
      'stock_quantity': stock,
      'start_date': _date(start),
      'end_date': _date(endDate),
      'status': 'ACTIVE',
      'remind_before': remindBefore,
      'alarm_enabled': offlineAlarm,
      'schedule_mode': scheduleMode,
      'meal_offset_minutes': scheduleMode == 'MEAL' ? mealOffsetMinutes : null,
      'prescription_locked': prescriptionLocked,
    }, [
      for (var i = 0; i < alarmTimes.length; i++)
        {
          'time': alarmTimes[i],
          'meal': scheduleMode == 'MEAL' && slotMeals != null && i < slotMeals.length ? slotMeals[i]?.code : null,
        },
    ]);

    if (offlineAlarm && armsHere(patientId, user?.id)) {
      await _armPlan(
        planId: planId,
        name: name,
        slots: _sorted(saved.slots),
        endDate: endDate,
        startDate: start,
        stock: saved.stock,
        remindBefore: remindBefore,
        dose: dosagePerTime,
        note: mealTiming,
      );
    }

    return {
      'id': planId, 'name': name, 'dosage_per_time': dosagePerTime,
      'schedule_slots': {for (final s in saved.slots) s.id: s.time},
    };
  }

  /// Chuông chỉ reo trên máy của người uống. Thuốc của thành viên được máy họ hẹn ở [resyncAlarms].
  static bool armsHere(String? patientId, String? uid) => patientId == null || patientId == uid;

  static Future<({List<({String id, String time})> slots, num stock})> _saveSchedule(
    String id, String name, Map<String, dynamic> plan, List<Map<String, dynamic>> slots, {
    Map<String, String>? previousSlots, num? previousStock,
  }) async {
    try {
      final result = await _db.rpc('save_medication_schedule', params: {
        'p_id': id,
        'p_plan': plan,
        'p_slots': slots,
        'p_previous_slots': previousSlots,
        'p_previous_stock': previousStock,
      }) as Map<String, dynamic>;
      return (
        slots: [for (final row in result['slots'] as List) (id: row['id'] as String, time: row['time'] as String)],
        stock: (result['stock'] as num?) ?? 0,
      );
    } catch (e) {
      if (e is PostgrestException &&
          (e.message == 'MEDICATION_SCHEDULE_CHANGED' || e.message == 'MEAL_SLOT_CONFLICT')) {
        throw const MedicationScheduleChanged();
      }
      if (e is PostgrestException && e.hint == 'PRESCRIPTION_LOCKED') {
        throw const PrescriptionMedicationLocked();
      }
      if (DuplicateMedication.matches(e)) throw DuplicateMedication(name);
      rethrow;
    }
  }

  /// How editing a plan's times maps onto its existing schedule rows (DFOI-387 BUG-5).
  /// A time kept as is keeps its row. A changed time moves an existing row in place (earliest
  /// old time to earliest new time), so the schedule id and its dose history survive: a
  /// medication_logs row is ON DELETE CASCADE from its schedule. Only when there are fewer
  /// times than before is a row removed, and only then is a new time inserted when there are more.
  @visibleForTesting
  static ({
    List<String> keep,
    List<({String id, int from, int to})> move,
    List<String> remove,
    List<int> add,
  }) planScheduleEdit(List<({String id, int minute})> existing, List<int> wanted) {
    final want = wanted.toSet();
    final keep = <String>[];
    final kept = <int>{};
    final spare = <({String id, int minute})>[];
    for (final r in existing) {
      if (want.contains(r.minute) && kept.add(r.minute)) {
        keep.add(r.id);
      } else {
        spare.add(r);
      }
    }
    spare.sort((a, b) => a.minute.compareTo(b.minute));
    final open = [for (final m in want) if (!kept.contains(m)) m]..sort();
    final n = spare.length < open.length ? spare.length : open.length;
    return (
      keep: keep,
      move: [for (var i = 0; i < n; i++) (id: spare[i].id, from: spare[i].minute, to: open[i])],
      remove: [for (final r in spare.skip(n)) r.id],
      add: open.sublist(n),
    );
  }

  static List<({String id, String time})> _sorted(List<({String id, String time})> slots) =>
      [...slots]..sort((a, b) => _minutesOf(a.time).compareTo(_minutesOf(b.time)));

  static Future<Map<String, String>> updateMedication({
    required String id,
    required Map<String, String> previousSlots,
    required String name,
    required String form,
    required String dosagePerTime,
    required int dosesPerDay,
    required List<String> alarmTimes,
    required int durationDays,
    required String mealTiming,
    required bool remindBefore,
    required bool offlineAlarm,
    required num stockQuantity,
    num? previousStock,
    required DateTime startDate,
    bool longTerm = false,
    String? commercialDrugId,
    String scheduleMode = 'CUSTOM',
    int? mealOffsetMinutes,
    List<Meal?>? slotMeals,
    bool locked = false,
    String? patientId, // chủ nhóm sửa thuốc của thành viên; null = của chính mình
  }) async {
    final meal = scheduleMode == 'MEAL';
    // Sửa không còn đặt lại tồn kho và ngày kết thúc tính từ hôm nay: S19 gửi lại số còn
    // lại và ngày bắt đầu đang có, ngày kết thúc tính từ ngày bắt đầu.
    final endDate = endDateFor(startDate, durationDays, longTerm: longTerm);
    final wanted = {
      for (var i = 0; i < alarmTimes.length; i++)
        _minutesOf(alarmTimes[i]): meal && slotMeals != null && i < slotMeals.length ? slotMeals[i] : null,
    };
    final edit = planScheduleEdit(
      [for (final entry in previousSlots.entries) (id: entry.key, minute: _minutesOf(entry.value))],
      wanted.keys.toList(),
    );
    Map<String, dynamic> slot(int minute, [String? id]) => {
      'id': id,
      'time': _hhmm(minute ~/ 60, minute % 60),
      'meal': wanted[minute]?.code,
    };
    final saved = await _saveSchedule(id, name, {
      'schedule_mode': scheduleMode,
      'meal_offset_minutes': meal ? mealOffsetMinutes : null,
      'custom_medicine_name': name,
      'commercial_drug_id': commercialDrugId,
      'dosage': '$dosagePerTime ($form)',
      'instructions': 'Bữa ăn: $mealTiming',
      'stock_quantity': stockQuantity,
      'start_date': _date(startDate),
      'end_date': _date(endDate),
      'remind_before': remindBefore,
      'alarm_enabled': offlineAlarm,
    }, [
      for (final sid in edit.keep) slot(_minutesOf(previousSlots[sid]!), sid),
      for (final move in edit.move) slot(move.to, move.id),
      for (final minute in edit.add) slot(minute),
    ], previousSlots: previousSlots, previousStock: previousStock);
    await _clearRefillIfRestocked(id, saved.stock);
    final slots = saved.slots;
    if (locked && offlineAlarm && armsHere(patientId, _db.auth.currentUser?.id)) {
      // Trigger có thể giữ liều và ngày khác với bản nháp. Chỉ hẹn theo bản đã lưu.
      await resyncAlarms(onlyPlanId: id);
      return {for (final s in slots) s.id: s.time};
    }
    await _cancelPlan(id);

    if (offlineAlarm && armsHere(patientId, _db.auth.currentUser?.id)) {
      // A dose already taken / skipped today at its (possibly moved) time does not ring again.
      final handled = await _handledToday({for (final s in slots) s.id: _minutesOf(s.time)});
      await _armPlan(
        planId: id,
        name: name,
        slots: _sorted(slots),
        endDate: endDate,
        startDate: startDate,
        stock: saved.stock,
        remindBefore: remindBefore,
        dose: dosagePerTime,
        note: mealTiming,
        handledToday: handled,
      );
    }
    return {for (final s in slots) s.id: s.time};
  }

  /// Cập nhật riêng cài đặt chuông báo thức cho thuốc từ đơn quét đã khoá chỉnh sửa (201).
  static Future<void> updatePrescriptionAlarm({
    required String id,
    required String name,
    required String dosagePerTime,
    required String mealTiming,
    required DateTime startDate,
    required DateTime endDate,
    required num stockQuantity,
    required Map<String, String> previousSlots,
    required bool offlineAlarm,
    required bool remindBefore,
    String? patientId,
  }) async {
    await _db.from('medication_plans').update({
      'alarm_enabled': offlineAlarm,
      'remind_before': remindBefore,
    }).eq('id', id);
    await _cancelPlan(id);
    if (offlineAlarm && armsHere(patientId, _db.auth.currentUser?.id)) {
      final slots = [
        for (final entry in previousSlots.entries)
          (id: entry.key, time: entry.value),
      ];
      final handled = await _handledToday({
        for (final s in slots) s.id: _minutesOf(s.time),
      });
      await _armPlan(
        planId: id,
        name: name,
        slots: _sorted(slots),
        endDate: endDate,
        startDate: startDate,
        stock: stockQuantity,
        remindBefore: remindBefore,
        dose: dosagePerTime,
        note: mealTiming,
        handledToday: handled,
      );
    }
  }

  static Future<bool> _hasQueuedDose(String planId) async {
    final prefs = await SharedPreferences.getInstance();
    final unknownSchedules = <String>{};
    for (final value in prefs.getStringList(_offlineKey) ?? const <String>[]) {
      Object? decoded;
      try {
        decoded = jsonDecode(value);
      } on FormatException {
        continue;
      }
      if (decoded is! Map) continue;
      final queuedPlan = decoded['planId']?.toString() ?? '';
      if (queuedPlan == planId) return true;
      final schedule = decoded['scheduleId']?.toString() ?? '';
      if (queuedPlan.isEmpty && _isUuid(schedule)) unknownSchedules.add(schedule);
    }
    if (unknownSchedules.isEmpty) return false;
    final rows = await _db.from('medication_schedules').select('id')
        .eq('plan_id', planId).inFilter('id', unknownSchedules.toList());
    return rows.isNotEmpty;
  }

  static Future<bool> canRemoveMedication(String planId) async {
    if (await _hasQueuedDose(planId)) return false;
    return await _db.rpc<bool>(
      'medication_plan_can_remove',
      params: {'p_plan_id': planId},
    );
  }

  static Future<void> closeMedication(String planId, MedicationCloseAction action) async {
    final remove = action == MedicationCloseAction.remove;
    if (remove && await _hasQueuedDose(planId)) throw const MedicationHasHistory();
    try {
      await _db.rpc<void>(
        'close_medication_plan',
        params: {'p_plan_id': planId, 'p_remove': remove},
      );
    } on PostgrestException catch (error) {
      if (error.message == 'MEDICATION_HAS_HISTORY') throw const MedicationHasHistory();
      rethrow;
    }
    await _cancelPlan(planId);
    try { await _notifications.cancel(refillNotifId(planId.hashCode)); } catch (_) {}
  }

  /// Legacy assistant action. Hide its plan while leaving the dose history intact.
  static Future<void> deleteMedication(String planId) async {
    await _db.from('medication_plans').update({'status': 'INACTIVE'}).eq('id', planId);
    await _cancelPlan(planId);
  }

  static Future<void> updateStockQuantity(String planId, num newStock) async {
    await _db.from('medication_plans').update({'stock_quantity': newStock}).eq('id', planId);
    await _clearRefillIfRestocked(planId, newStock);
  }

  /// Refill list (S26): the caller's own plans only, same reason as [fetchMedications].
  static Future<List<Map<String, dynamic>>> fetchRefillStatus() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return [];
    syncOfflineData().ignore();
    final rows = await _db
        .from('medication_plans')
        .select('id, custom_medicine_name, stock_quantity, dosage, instructions, medication_schedules(reminder_time)')
        .eq('patient_id', uid)
        .eq('status', 'ACTIVE')
        .gte('end_date', _date(DateTime.now()))
        .order('stock_quantity');
    return rows.map((r) {
      final schedules = r['medication_schedules'] as List? ?? [];
      final perDay = schedules.isNotEmpty ? schedules.length : 1;
      final dosage = Dosage.parse(r['dosage'] as String? ?? '');
      return {
        'id': r['id'],
        'name': r['custom_medicine_name'] ?? 'Thuốc',
        'stock_quantity': (r['stock_quantity'] as num?) ?? 0,
        'doses_per_day': perDay,
        'amount': dosage.amount,
        'unit': dosage.unit,
      };
    }).toList();
  }
}

/// Root navigator observer for [MedicationTasks.s25Keeper].
class S25Keeper extends NavigatorObserver {
  S25Keeper._();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route.settings.name == 's25') MedicationTasks._onS25Removed(route);
  }
}

/// record_medication_dose changed nothing: [reason] STALE (a later action already won) or UNAVAILABLE
/// (the dose is gone, or the caller may no longer edit it).
class DoseNotApplied implements Exception {
  final String reason;
  const DoseNotApplied(this.reason);
  String get message => reason == 'STALE'
      ? 'Lịch hoặc trạng thái liều đã thay đổi. Hãy kiểm tra lại trong Hôm nay.'
      : 'Không còn sửa được liều này.';
  @override
  String toString() => 'DoseNotApplied($reason)';
}
