// DFOI-23 · Nộp hồ sơ hành nghề, và toàn bộ phần đọc/ghi của module hồ sơ
// (p07–p10, p32, p42, p43).
//
// Không có Supabase thì mọi hàm đọc trả dữ liệu mẫu và mọi hàm ghi là no-op —
// prototype vẫn bấm xuyên được và widget test vẫn dựng được cả 49 route.
import 'dart:typed_data';

import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;

import '../../features/address/address_book.dart' show AdminUnit;
import '../../features/ai/ai_chat_api.dart' show aiBackendUrl;
import '../../features/auth/session_guard.dart';
import '../../features/consultation/consultation_api.dart' as api;
import 'backend.dart';
import '../../features/auth/device_id.dart';
import 'rules.dart';
import 'session.dart' show currentSession;
import 'vietqr.dart';

// ---------------------------------------------------------------------------
// Tệp người dùng chọn, giữ trong bộ nhớ cho tới lúc nộp.

class PickedDoc {
  final String name;
  final Uint8List bytes;
  const PickedDoc(this.name, this.bytes);

  /// Trần 5 MB mỗi ảnh hồ sơ (bucket `pharmacist-docs`).
  static const maxBytes = 5 * 1024 * 1024;
  static const _maxBytes = maxBytes;

  String get sizeLabel {
    final kb = bytes.length / 1024;
    return kb < 1024
        ? '${kb.toStringAsFixed(0)} KB'
        : '${(kb / 1024).toStringAsFixed(1)} MB';
  }

  /// Loại tệp theo mấy byte đầu, rồi mới tới tên. image_picker nén HEIC
  /// thành JPEG nhưng giữ tên `IMG_1234.heic` — đọc theo tên thì ảnh đó bị
  /// chặn oan.
  String get extension => _sniffed ?? _nameExtension;

  String get _nameExtension {
    final dot = name.lastIndexOf('.');
    return dot == -1 ? 'jpg' : name.substring(dot + 1).toLowerCase();
  }

  String? get _sniffed {
    bool at(int i, List<int> sig) {
      if (bytes.length < i + sig.length) return false;
      for (var k = 0; k < sig.length; k++) {
        if (bytes[i + k] != sig[k]) return false;
      }
      return true;
    }

    if (at(0, [0xFF, 0xD8, 0xFF])) return 'jpg';
    if (at(0, [0x89, 0x50, 0x4E, 0x47])) return 'png';
    if (at(0, 'RIFF'.codeUnits) && at(8, 'WEBP'.codeUnits)) return 'webp';
    if (at(0, '%PDF'.codeUnits)) return 'pdf';
    return null;
  }

  String get contentType => switch (extension) {
        'png' => 'image/png',
        'webp' => 'image/webp',
        'pdf' => 'application/pdf',
        _ => 'image/jpeg',
      };

  bool get tooLarge => bytes.length > _maxBytes;

  /// Bucket chỉ nhận jpg/png/webp/pdf. Chặn ở đây để báo được câu rõ ràng thay
  /// vì để Storage trả 400 trống. Lời báo chỉ nói ảnh: app chưa có đường chọn
  /// PDF (chỉ image_picker), PDF tạm hoãn tới khi nhóm quyết.
  ///
  /// Tên không có đuôi thì **không** chặn: máy ảnh trên vài thiết bị trả về tên
  /// trống đuôi, và ảnh chụp thật bị chặn thì tệ hơn nhiều so với việc đẩy nó
  /// lên như jpeg. Nội dung nhận ra được thì không bao giờ chặn; không nhận ra
  /// thì mới xét đuôi, và chỉ chặn khi có đuôi nằm ngoài danh sách.
  bool get unsupported =>
      _sniffed == null &&
      name.contains('.') &&
      !supportedDocExtensions.contains(_nameExtension);

  /// Lý do ảnh hồ sơ (giấy tờ, logo) không dùng được, hoặc `null`. Giới hạn 5 MB mỗi ảnh — trần của bucket.
  String? get imageProblem {
    if (tooLarge) return 'Ảnh $sizeLabel vượt quá giới hạn 5 MB. Vui lòng chọn ảnh nhỏ hơn.';
    if (unsupported || extension == 'pdf') return 'Chỉ nhận ảnh JPG, PNG hoặc WEBP.';
    return null;
  }

  /// Lý do không dùng được làm ảnh đại diện, hoặc `null` nếu dùng được.
  String? get avatarProblem {
    if (tooLarge) return 'Ảnh vượt quá 5 MB.';
    if (unsupported || extension == 'pdf') {
      return 'Ảnh đại diện chỉ nhận JPG, PNG hoặc WEBP.';
    }
    return null;
  }
}

// ---------------------------------------------------------------------------
// Bản nháp hồ sơ, sống xuyên p03 → p04 → p44.
// ponytail: một singleton thay cho state management — luồng tuyến tính, một
// lần dùng, và bị xoá ngay khi nộp xong.

class ApplicationDraft {
  static final ApplicationDraft current = ApplicationDraft._();
  ApplicationDraft._();

  // Bước 1 · thông tin hành nghề
  String certificateName = '';
  String licenceNumber = '';
  String licenceIssuer = '';
  /// Ngày ghi ở dòng "có hiệu lực từ ngày" trên CCHN (DFOI-384). CCHN không có hạn.
  DateTime? licenceIssuedOn;
  List<String> specialties = [];
  String pharmacyName = '';
  /// Chuỗi gửi lên BE: "số nhà/đường, xã/phường, tỉnh/thành" — ghép từ ba ô dưới ([composePharmacyAddress]).
  String pharmacyAddress = '';
  String pharmacyStreet = '';
  /// Chọn từ danh mục hành chính 2 cấp (156/157). `code` rỗng = tên đọc lại từ hồ sơ cũ, chưa khớp danh mục.
  AdminUnit? pharmacyProvince;
  AdminUnit? pharmacyWard;
  String pharmacyPhone = '';
  String pharmacyGppNumber = '';
  PickedDoc? pharmacyLogo;
  int? yearsExperience;

  // Bước 2 · giấy tờ
  PickedDoc? certificate;
  /// fix #6: CCCD hai mặt, hai ô riêng. Gửi lên theo thứ tự [mặt trước, mặt sau] — Admin và kiểm trước (DFOI-336)
  /// đọc theo đúng thứ tự này.
  PickedDoc? idFront;
  PickedDoc? idBack;
  List<PickedDoc> get idDocuments => [?idFront, ?idBack];
  set idDocuments(List<PickedDoc> docs) {
    idFront = docs.isNotEmpty ? docs[0] : null;
    idBack = docs.length > 1 ? docs[1] : null;
  }
  PickedDoc? portrait;
  List<PickedDoc> extraCertificates = [];
  bool termsAccepted = false;

  // Bước 3 · thông tin nhận thanh toán — nhập tay hoặc đọc từ VietQR.
  PayoutInput payout = const PayoutInput();

  bool get step1Complete =>
      certificateName.trim().isNotEmpty &&
      isValidLicenceNumber(licenceNumber) &&
      licenceIssuer.trim().isNotEmpty &&
      isValidLicenceIssuedOn(licenceIssuedOn, DateTime.now()) &&
      yearsExperienceError(yearsExperience, licenceIssuedOn, DateTime.now()) == null &&
      specialties.isNotEmpty;

  /// Ảnh chân dung và CCHN là bắt buộc; chứng chỉ chuyên môn thì không. Điều khoản là bước riêng (P41) sau
  /// p04, không còn nằm trong màn giấy tờ — chặn ở [PharmacistRepo.submitApplication].
  bool get step2Complete =>
      certificate != null &&
      idFront != null &&
      idBack != null &&
      portrait != null;

  bool get step3Complete => payout.complete;

  void composePharmacyAddress() => pharmacyAddress = [
        pharmacyStreet.trim(),
        if (pharmacyWard case final w?) w.name,
        if (pharmacyProvince case final p?) p.name,
      ].where((s) => s.isNotEmpty).join(', ');

  /// Địa chỉ đọc lại từ hồ sơ cũ: tách "đường, xã, tỉnh" về ba ô (tên xã/tỉnh chờ khớp danh mục ở màn Nhà thuốc).
  void splitPharmacyAddress(String address) {
    pharmacyAddress = address;
    final parts = address.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (parts.length >= 3) {
      pharmacyStreet = parts.sublist(0, parts.length - 2).join(', ');
      pharmacyWard = AdminUnit('', parts[parts.length - 2], parts[parts.length - 2]);
      pharmacyProvince = AdminUnit('', parts.last, parts.last);
    } else {
      pharmacyStreet = address;
      pharmacyWard = null;
      pharmacyProvince = null;
    }
  }

  bool get pharmacyComplete =>
      pharmacyNameError(pharmacyName) == null &&
      pharmacyAddress.trim().isNotEmpty &&
      isValidPharmacyPhone(pharmacyPhone) &&
      isValidGppNumber(pharmacyGppNumber) &&
      pharmacyLogo != null &&
      !pharmacyLogo!.tooLarge &&
      !pharmacyLogo!.unsupported &&
      pharmacyLogo!.extension != 'pdf';

  /// BR-14 · chặn trước khi bất kỳ tệp nào được ghi lên Storage.
  bool get payoutNameMatches =>
      payoutNameMatchesCertificate(payout.holder, certificateName);

  void clear() {
    certificateName = '';
    licenceNumber = '';
    licenceIssuer = '';
    licenceIssuedOn = null;
    specialties = [];
    pharmacyName = '';
    pharmacyAddress = '';
    pharmacyStreet = '';
    pharmacyProvince = null;
    pharmacyWard = null;
    pharmacyPhone = '';
    pharmacyGppNumber = '';
    pharmacyLogo = null;
    yearsExperience = null;
    certificate = null;
    idFront = null;
    idBack = null;
    portrait = null;
    extraCertificates = [];
    termsAccepted = false;
    payout = const PayoutInput();
  }
}

// ---------------------------------------------------------------------------

class PharmacistRepo {
  PharmacistRepo._();

  /// DFOI-23 · Nộp hồ sơ. Thứ tự cố ý: kiểm BR-14 trước, rồi mới tải tệp, rồi
  /// mới tạo bản ghi — hồ sơ sai tên không bao giờ để lại rác trong Storage.
  static Future<String> submitApplication(ApplicationDraft draft,
      {String termsVersion = 'v2.2', http.Client? client}) async {
    if (!draft.step1Complete ||
        !draft.pharmacyComplete ||
        !draft.step2Complete ||
        !draft.termsAccepted ||
        !draft.step3Complete) {
      throw const PharmError('Hồ sơ còn thiếu thông tin bắt buộc.');
    }
    if (!draft.payoutNameMatches) {
      throw const PharmError(
          'Tên chủ tài khoản không trùng tên trên chứng chỉ hành nghề. '
          'Sửa lại trước khi gửi hồ sơ.');
    }
    final files = [
      draft.certificate!,
      ...draft.idDocuments,
      draft.portrait!,
      ...draft.extraCertificates,
    ];
    final oversize = files.where((d) => d.tooLarge);
    if (oversize.isNotEmpty) {
      throw PharmError('${oversize.first.name} vượt quá 5 MB.');
    }
    final badType = files.where((d) => d.unsupported);
    if (badType.isNotEmpty) {
      throw PharmError('${badType.first.name} có định dạng không được hỗ trợ. '
          'Chỉ nhận ảnh JPG, PNG hoặc WEBP.');
    }

    if (!Backend.ready) return 'sample-application';
    final token = Backend.auth.currentSession?.accessToken;
    if (token == null) throw const PharmError('Phiên đăng nhập đã hết hạn.');

    // DFOI-384: qua BE (POST /api/v1/pharmacist-applications) để luật số CCHN, ngày cấp, giá và BR-14 chỉ ở một
    // chỗ. BE tải tệp lên pharmacist-docs/<uid>/ rồi mới tạo hồ sơ, lỗi thì tự xoá tệp đã tải.
    final request = applicationRequest(draft, Uri.parse('$aiBackendUrl/api/v1/pharmacist-applications'),
        termsVersion: termsVersion)
      ..headers['Authorization'] = 'Bearer $token';
    final http.Response res;
    try {
      res = await (client ?? SessionGuardClient())
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 60)); // Render ngủ dậy ~30 s, cộng thời gian tải ảnh
    } catch (_) {
      throw const PharmError('Không gửi được hồ sơ. Kiểm tra kết nối rồi thử lại.');
    }
    final id = applicationResult(res);
    draft.clear();
    return id;
  }

  /// Form multipart đúng `PharmacistApplicationForm` của BE. Chuyên môn là nhiều phần cùng tên `specialties` không
  /// có tên tệp (Spring coi là tham số lặp, ra `List<String>`): `fields` của `http` không lặp được khoá.
  @visibleForTesting
  static http.MultipartRequest applicationRequest(ApplicationDraft draft, Uri uri, {String termsVersion = 'v2.2'}) {
    final issued = draft.licenceIssuedOn!;
    String two(int n) => n.toString().padLeft(2, '0');
    final p = draft.payout;
    // Không gửi Content-Type: BE nhận diện loại tệp theo nội dung (magic bytes), không theo lời client.
    http.MultipartFile file(String field, PickedDoc d) =>
        http.MultipartFile.fromBytes(field, d.bytes, filename: '$field.${d.extension}');
    return http.MultipartRequest('POST', uri)
      ..fields.addAll({
        'certificateName': draft.certificateName.trim(),
        'licenceNumber': normalizeLicenceNumber(draft.licenceNumber),
        'licenceIssuer': draft.licenceIssuer.trim(),
        'licenceIssuedOn': '${issued.year}-${two(issued.month)}-${two(issued.day)}',
        'pharmacyName': draft.pharmacyName.trim(),
        'pharmacyAddress': draft.pharmacyAddress.trim(),
        'pharmacyPhone': draft.pharmacyPhone.trim(),
        'pharmacyGppNumber': draft.pharmacyGppNumber.trim(),
        if (draft.yearsExperience != null) 'yearsExperience': '${draft.yearsExperience}',
        // 106: một giá cho mọi dược sĩ; BE vẫn đòi trường này (≥ 50.000, bội 1.000).
        'proposedFeeVnd': '50000',
        'termsVersion': termsVersion,
        'bankBin': p.bin,
        'bankName': p.bank!.shortName,
        'accountNumber': p.accountNumber,
        'accountHolderName': p.holder.trim(),
      })
      ..files.addAll([
        for (final s in draft.specialties) http.MultipartFile.fromString('specialties', s),
        file('certificateFile', draft.certificate!),
        for (final d in draft.idDocuments) file('idDocumentFiles', d),
        file('portraitPhoto', draft.portrait!),
        if (draft.pharmacyLogo case final logo?) file('pharmacyLogo', logo),
        for (final d in draft.extraCertificates) file('extraCertificateFiles', d),
      ]);
  }

  /// 201 → id hồ sơ. Lỗi của BE (`{error}`) hiện trên form; vài câu tiếng Anh hay gặp được dịch.
  @visibleForTesting
  static String applicationResult(http.Response res) {
    Map<String, dynamic>? body;
    try {
      final j = jsonDecode(utf8.decode(res.bodyBytes));
      if (j is Map<String, dynamic>) body = j;
    } catch (_) {}
    if (res.statusCode == 201 && body?['applicationId'] is String) return body!['applicationId'] as String;
    final error = '${body?['error'] ?? ''}';
    throw PharmError(switch (res.statusCode) {
      401 => 'Phiên đăng nhập đã hết hạn.',
      409 => 'Tài khoản này đã có hồ sơ dược sĩ đang xử lý.',
      413 => 'Tệp vượt quá dung lượng cho phép. Chụp lại ở độ phân giải thấp hơn.',
      400 when error.startsWith('licenceNumber') => 'Định dạng số CCHN chưa đúng, ví dụ 257/CCHN-D-SYT-ĐNA.',
      400 when error.startsWith('licenceIssuedOn') => 'Ngày cấp CCHN phải là một ngày từ 01/01/1990 tới hôm nay.',
      400 when error.startsWith('Account holder name') =>
        'Tên chủ tài khoản không trùng tên trên chứng chỉ hành nghề. Sửa lại trước khi gửi hồ sơ.',
      400 when error.isNotEmpty => 'Hồ sơ chưa hợp lệ: $error',
      _ => 'Máy chủ đang bận. Thử lại sau ít phút.',
    });
  }

  /// Đường dẫn luôn bắt đầu bằng uid — chính sách Storage dựa vào đó (BR-13).
  static Future<String> _upload(String uid, String slug, PickedDoc doc) async {
    final path = '$uid/$slug-${DateTime.now().millisecondsSinceEpoch}.${doc.extension}';
    await guard(() => Backend.db.storage.from(Backend.docsBucket).uploadBinary(
        path, doc.bytes,
        fileOptions: FileOptions(contentType: doc.contentType)));
    return path;
  }

  /// p05 · trạng thái thẩm định, để màn chờ làm mới được.
  static Future<ApplicationStatus> applicationStatus() async {
    if (!Backend.ready || Backend.uid == null) return ApplicationStatus.sample;
    final row = await guard(() => Backend.db
        .from('pharmacist_applications')
        .select('status, rejection_reason, created_at, reviewed_at')
        .eq('user_id', Backend.uid!)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle());
    if (row == null) return ApplicationStatus.none;
    return ApplicationStatus(
      status: row['status'] as String,
      reason: row['rejection_reason'] as String?,
      submittedAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
      reviewedAt: DateTime.tryParse(row['reviewed_at'] as String? ?? ''),
    );
  }

  // -------------------------------------------------------------------------
  // p07/p08 · hồ sơ dược sĩ

  static Future<PharmProfile> profile() async {
    if (!Backend.ready || Backend.uid == null) return PharmProfile.sample;
    final row = await guard(() => Backend.db
        .from('pharmacist_profiles')
        // Không `*`: 020 không cấp SELECT cột suspension_reason, và `*` gồm
        // cột đó thì cả câu bị từ chối.
        .select('licence_number, licence_issuer, workplace, bio, specialties, '
            'languages, years_experience, on_duty, suspended, booking_slot_minutes, '
            'consultation_fee_vnd, consultation_setup_completed_at, '
            'users(full_name, avatar_url, rating_avg, rating_count), '
            'pharmacist_applications(certificate_name), '
            'pharmacies(name,address,phone,gpp_number,logo_path,needs_admin_details)')
        .eq('user_id', Backend.uid!)
        .maybeSingle());
    // DFOI-420: tài khoản thật không có hàng thì báo lỗi, không trả hồ sơ mẫu.
    if (row == null) throw const PharmError('Không tìm thấy hồ sơ dược sĩ.');
    return PharmProfile.fromRow(row);
  }

  /// p49 · lý do tạm ngưng, đọc lại mỗi lần mở màn (020: chỉ qua hàm này).
  static Future<String?> suspensionReason() async {
    if (!Backend.ready || Backend.uid == null) return currentSession.value.reason;
    return guard(() => Backend.db.rpc<String?>('my_suspension_reason'));
  }

  static Future<void> saveProfile(
      {String? bio,
      List<String>? specialties,
      List<String>? languages}) async {
    if (!Backend.ready || Backend.uid == null) return;
    await guard(() => Backend.db.from('pharmacist_profiles').update({
          if (bio != null) 'bio': bio.trim(),
          'specialties': ?specialties,
          'languages': ?languages,
        }).eq('user_id', Backend.uid!));
  }

  static Future<void> setConsultationFee(int fee, {bool finishSetup = false}) async {
    if (!Backend.ready || Backend.uid == null) return;
    await guard(() => Backend.db.rpc('self_set_consultation_fee', params: {
      'p_fee': fee,
      'p_finish_setup': finishSetup,
    }));
  }

  /// P03 · số CCHN chưa thuộc người khác (migration 124; số TEST… luôn được nhận). Không kiểm được (thiếu hàm,
  /// mất mạng) thì coi như được — BE kiểm lại lúc nộp.
  static Future<bool> licenceNumberAvailable(String number) async {
    if (!Backend.ready || isTestLicenceNumber(number)) return true;
    try {
      final r = await Backend.db.rpc('licence_number_available', params: {'p_number': normalizeLicenceNumber(number)});
      return r != false;
    } catch (e) {
      debugPrint('licence_number_available lỗi, bỏ qua ($e)');
      return true;
    }
  }

  /// fix #4 · Admin yêu cầu bổ sung: điền sẵn bản nháp từ hồ sơ đang CHANGES_REQUESTED để người dùng sửa và chọn lại
  /// giấy tờ (p03 → p04 → p44). Nộp ở p44 cập nhật đúng hồ sơ đó về PENDING (BE). Tệp không điền sẵn được — chọn lại.
  static Future<void> loadDraftForResubmit() async {
    final d = ApplicationDraft.current..clear();
    d.termsAccepted = true; // đã đồng ý ở lần nộp trước
    if (!Backend.ready || Backend.uid == null) return;
    Map<String, dynamic>? row;
    try {
      final rpcRow = await guard(() => Backend.db.rpc('my_resubmit_application_draft'));
      if (rpcRow is Map) row = Map<String, dynamic>.from(rpcRow);
    } on PharmError {
      // Fallback for older environments without migration 160.
      row = await guard(() => Backend.db
          .from('pharmacist_applications')
          .select('certificate_name, licence_number, licence_issuer, licence_issued_on, specialties, workplace, '
              'pharmacy_name, pharmacy_address, pharmacy_phone, pharmacy_gpp_number, '
              'years_experience, bank_bin, account_number, account_holder_name')
          .eq('user_id', Backend.uid!)
          .eq('status', 'CHANGES_REQUESTED')
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle());
    }
    if (row == null) return;
    d
      ..certificateName = row['certificate_name'] as String? ?? ''
      ..licenceNumber = row['licence_number'] as String? ?? ''
      ..licenceIssuer = row['licence_issuer'] as String? ?? ''
      ..licenceIssuedOn = DateTime.tryParse(row['licence_issued_on'] as String? ?? '')
      ..specialties = [for (final s in (row['specialties'] as List? ?? const [])) '$s']
      ..pharmacyName = (row['pharmacy_name'] ?? row['workplace']) as String? ?? ''
      ..splitPharmacyAddress(row['pharmacy_address'] as String? ?? '')
      ..pharmacyPhone = row['pharmacy_phone'] as String? ?? ''
      ..pharmacyGppNumber = row['pharmacy_gpp_number'] as String? ?? ''
      ..yearsExperience = (row['years_experience'] as num?)?.toInt()
      ..payout = PayoutInput(
          bin: row['bank_bin'] as String? ?? '',
          account: row['account_number'] as String? ?? '',
          holder: row['account_holder_name'] as String? ?? '');
  }

  /// p05 · gửi lại hồ sơ đang CHANGES_REQUESTED (chỉ đổi trạng thái, không đổi giấy tờ — không còn dùng ở p05).
  static Future<void> resubmitApplication() async {
    if (!Backend.ready) return;
    await guard(() => Backend.db.rpc('resubmit_pharmacist_application'));
  }

  /// Ca trực được máy chủ cấp cho phiên đăng nhập trên thiết bị này.
  static Future<void> setDuty(bool onDuty) async {
    await duty(onDuty ? 'START' : 'STOP');
  }

  static Future<PharmacistDutyState> duty([String action = 'STATUS']) async {
    if (!Backend.ready || Backend.uid == null) return PharmacistDutyState.off;
    final id = await deviceId();
    final row = await guard(() => Backend.db.rpc<Map<String, dynamic>>(
      'pharmacist_duty', params: {'p_device': id, 'p_action': action},
    ));
    return switch (row['state']) {
      'ON' => PharmacistDutyState.on,
      'CONFIRM' => PharmacistDutyState.confirm,
      'OTHER_DEVICE' => PharmacistDutyState.otherDevice,
      _ => PharmacistDutyState.off,
    };
  }

  /// DFOI-445 · "Nhận khách hàng mới": nhận phiên tư vấn miễn phí (nhắn tin + gọi thoại, không được trả tiền).
  /// null = chưa đọc được (offline / chưa có hồ sơ): p36 ẩn hàng.
  static Future<bool?> acceptsFreeSessions() async {
    if (!Backend.ready || Backend.uid == null) return null;
    final row = await Backend.db
        .from('pharmacist_profiles')
        .select('accepts_free_sessions')
        .eq('user_id', Backend.uid!)
        .maybeSingle();
    return row?['accepts_free_sessions'] as bool?;
  }

  static Future<void> setAcceptsFreeSessions(bool value) async {
    if (!Backend.ready || Backend.uid == null) return;
    await guard(() => Backend.db
        .from('pharmacist_profiles')
        .update({'accepts_free_sessions': value}).eq('user_id', Backend.uid!));
  }

  // -------------------------------------------------------------------------
  // p09 · chứng chỉ & giấy phép

  static Future<List<Credential>> credentials() async {
    if (!Backend.ready || Backend.uid == null) return Credential.byKind(Credential.sample);
    final rows = await guard(() => Backend.db
        .from('pharmacist_credentials')
        .select()
        .eq('user_id', Backend.uid!)
        .order('created_at'));
    return Credential.byKind(rows.map(Credential.fromRow).toList());
  }

  static Future<void> addCredential(
      {required String kind, required String title, required PickedDoc file,
      String? reference, String? issuer, DateTime? issuedOn, DateTime? expiresOn}) async {
    if (file.tooLarge) throw PharmError('${file.name} vượt quá 5 MB.');
    if (file.unsupported) {
      throw PharmError('${file.name} có định dạng không được hỗ trợ. '
          'Chỉ nhận ảnh JPG, PNG hoặc WEBP.');
    }
    if (!Backend.ready || Backend.uid == null) return;
    final path = await _upload(Backend.uid!, kind.toLowerCase(), file);
    await guard(() => Backend.db.from('pharmacist_credentials').insert({
          'user_id': Backend.uid,
          'kind': kind,
          'title': title,
          'reference': reference,
          'issuer': issuer,
          'issued_on': issuedOn?.toIso8601String().split('T').first,
          // DFOI-384: CCHN không có hạn — sau ràng buộc của DFOI-337, một CCHN kèm expires_on bị từ chối.
          'expires_on': kind == 'CCHN' ? null : expiresOn?.toIso8601String().split('T').first,
          'file_path': path,
          'verified': false,
        }));
  }

  // -------------------------------------------------------------------------
  // p10 · khung giờ nhận đặt lịch (BR-58)

  static Future<List<Period>> periods() async {
    if (!Backend.ready || Backend.uid == null) return Period.sample;
    final rows = await guard(() => Backend.db
        .from('availability_periods')
        .select()
        .eq('user_id', Backend.uid!)
        .order('weekday')
        .order('starts_at'));
    return rows.map(Period.fromRow).toList();
  }

  /// Ghi đè toàn bộ khung giờ trong một lần lưu — màn p10 sửa cả tuần cùng lúc.
  static Future<void> savePeriods(List<Period> periods, int slotMinutes) async {
    // DFOI-192 AC2 · khung rỗng hoặc chồng nhau đều bị chặn trước khi ghi.
    final bad = firstBadPeriod([
      for (final p in periods)
        (weekday: p.weekday, startsAt: p.startsAt, endsAt: p.endsAt)
    ]);
    if (bad != null) {
      final p = periods[bad];
      throw PharmError(!p.endsAfterStart
          ? 'Khung ${p.label} có giờ kết thúc không sau giờ bắt đầu.'
          : 'Khung ${p.label} chồng lên một khung khác trong cùng ngày.');
    }
    if (!Backend.ready || Backend.uid == null) return;
    final uid = Backend.uid!;
    await guard(() async {
      await Backend.db.from('availability_periods').delete().eq('user_id', uid);
      if (periods.isNotEmpty) {
        await Backend.db.from('availability_periods').insert([
          for (final p in periods)
            {
              'user_id': uid,
              'weekday': p.weekday,
              'starts_at': p.startsAt,
              'ends_at': p.endsAt,
            }
        ]);
      }
      await Backend.db
          .from('pharmacist_profiles')
          .update({'booking_slot_minutes': slotMinutes}).eq('user_id', uid);
    });
  }

  // -------------------------------------------------------------------------
  // p32 · thông tin nhận thanh toán (UC 19, BR-74)

  /// Bản đang dùng để trả tiền, bản đang chờ Admin xác minh, và bản bị từ
  /// chối gần nhất (nếu có).
  static Future<({PayoutAccount? verified, PayoutAccount? pending, PayoutAccount? rejected})>
      payoutAccounts() async {
    if (!Backend.ready || Backend.uid == null) {
      return PayoutAccount.split([PayoutAccount.sampleVerified]);
    }
    List<dynamic> rows;
    try {
      // Migration 160 encrypts account_number at rest; my_payout_accounts decrypts strictly for auth.uid().
      rows = await guard(() => Backend.db.rpc('my_payout_accounts')) as List<dynamic>;
    } on PharmError {
      rows = await guard(() => Backend.db
          .from('payout_accounts')
          .select()
          .eq('user_id', Backend.uid!)
          .order('created_at', ascending: false));
    }
    return PayoutAccount.split(
      rows.map((r) => PayoutAccount.fromRow(Map<String, dynamic>.from(r as Map))).toList(),
    );
  }

  /// BR-74 · đề nghị thay đổi; bản mới không được dùng cho tới khi Admin duyệt.
  /// BR-14 vẫn áp dụng: tên chủ tài khoản phải trùng tên trên CCHN.
  static Future<void> proposePayoutChange(PayoutInput input,
      {required String certificateName}) async {
    if (!input.complete) {
      throw const PharmError('Chọn ngân hàng và nhập đúng số tài khoản.');
    }
    if (!payoutNameMatchesCertificate(input.holder, certificateName)) {
      throw const PharmError(
          'Tên chủ tài khoản không trùng tên trên chứng chỉ hành nghề.');
    }
    if (!Backend.ready || Backend.uid == null) return;
    // DFOI-193 AC4 · mỗi lần chỉ một đề nghị chờ Admin. Báo sớm bằng câu rõ
    // ràng; chốt chặn thật là partial unique index `one_pending_payout_per_user`.
    final pending = (await payoutAccounts()).pending;
    if (pending != null) {
      throw const PharmError(
          'Bạn đang có một đề nghị đổi thông tin nhận tiền chờ Admin xác minh. '
          'Đợi kết quả rồi mới gửi đề nghị mới.');
    }
    await guard(() => Backend.db.from('payout_accounts').insert({
          'user_id': Backend.uid,
          ..._payoutColumns(input),
          'status': 'PENDING',
        }));
  }

  /// Lưu dạng thô (BIN + số tài khoản), không lưu ảnh QR — QR dựng lại bằng
  /// [buildVietQr] khi cần. `bank_name` giữ cho Admin đọc trong SQL editor.
  static Map<String, dynamic> _payoutColumns(PayoutInput p) => {
        'bank_bin': p.bin,
        'bank_name': p.bank!.shortName,
        'account_number': p.accountNumber,
        'account_holder_name': p.holder.trim(),
      };

  // -------------------------------------------------------------------------
  // p43 · khiếu nại (UC 50)

  static Future<List<Complaint>> complaints() async {
    if (!Backend.ready || Backend.uid == null) return Complaint.sample;
    try {
      final rows = await api.ConsultationApi().myReports();
      return [
        for (final r in rows)
          Complaint(
              id: r.id,
              topic: complaintTopicLabel(r.topic),
              reference: r.reference,
              status: r.status,
              createdAt: r.createdAt)
      ];
    } on api.ConsultationException catch (e) {
      throw PharmError(e.message);
    }
  }

  static Future<void> fileComplaint(
      {required String topic, required String reason, String? reference}) async {
    final ref = reference?.trim() ?? '';
    final text = ref.isEmpty ? reason.trim() : '[$ref] ${reason.trim()}';
    if (reason.trim().length < 20) {
      throw const PharmError('Mô tả cần ít nhất 20 ký tự để Admin xử lý được.');
    }
    if (text.length > 2000) {
      throw const PharmError(
          'Mô tả tối đa 2000 ký tự. Rút gọn lại hoặc đính kèm ở phần trao đổi sau.');
    }
    if (!Backend.ready || Backend.uid == null) return;
    try {
      await api.ConsultationApi()
          .submitReport(topic: complaintTopicCode(topic), reason: text);
    } on api.ConsultationException catch (e) {
      throw PharmError(e.message);
    }
  }
}

enum PharmacistDutyState { off, on, confirm, otherDevice }

// ---------------------------------------------------------------------------
// Kiểu dữ liệu đọc ra. Dữ liệu mẫu trùng với số liệu prototype đang hiển thị.

class ApplicationStatus {
  final String status;
  final String? reason;
  final DateTime? submittedAt;
  final DateTime? reviewedAt;
  const ApplicationStatus(
      {required this.status, this.reason, this.submittedAt, this.reviewedAt});

  static const none = ApplicationStatus(status: 'NONE');
  static const sample = ApplicationStatus(status: 'PENDING');

  bool get isPending => status == 'PENDING';
  bool get isApproved => status == 'APPROVED';
  bool get isRejected => status == 'REJECTED';
  bool get isChangesRequested => status == 'CHANGES_REQUESTED';
}

class PharmProfile {
  final String fullName;

  /// Tên đúng như trên CCHN đã thẩm định. BR-14 đối chiếu với **cái này**, chứ
  /// không phải `fullName` (người dùng sửa được tên hiển thị).
  final String certificateName;
  final String licenceNumber;
  final String? licenceIssuer;
  final String workplace;
  final String? pharmacyAddress;
  final String? pharmacyPhone;
  final String? pharmacyGppNumber;
  final String? pharmacyLogoPath;
  final int? consultationFee;
  final bool consultationSetupComplete;
  final String bio;
  final List<String> specialties;
  final List<String> languages;
  final int? yearsExperience;
  final bool onDuty;
  final bool suspended;
  final int slotMinutes;
  final double ratingAvg;
  final int ratingCount;

  const PharmProfile({
    required this.fullName,
    String? certificateName,
    required this.licenceNumber,
    this.licenceIssuer,
    this.workplace = '',
    this.pharmacyAddress,
    this.pharmacyPhone,
    this.pharmacyGppNumber,
    this.pharmacyLogoPath,
    this.consultationFee,
    this.consultationSetupComplete = true,
    this.bio = '',
    this.specialties = const [],
    this.languages = const ['Tiếng Việt'],
    this.yearsExperience,
    this.onDuty = false,
    this.suspended = false,
    this.slotMinutes = 30,
    this.ratingAvg = 0,
    this.ratingCount = 0,
  }) : certificateName = certificateName ?? fullName;

  static const sample = PharmProfile(
    fullName: 'DS. Trần Minh Khoa',
    certificateName: 'Trần Minh Khoa',
    licenceNumber: '257/CCHN-D-SYT-HCM',
    licenceIssuer: 'Sở Y tế TP.HCM',
    workplace: 'Long Châu · Q.3',
    consultationFee: 50000,
    bio: '6 năm dược lâm sàng, tập trung vào bệnh nhân mãn tính dùng nhiều '
        'thuốc cùng lúc (đa trị liệu).',
    specialties: ['Dược lâm sàng', 'Tim mạch', 'Nội tiết · ĐTĐ'],
    languages: ['Tiếng Việt', 'English'],
    yearsExperience: 6,
    onDuty: true,
    slotMinutes: 30,
    ratingAvg: 4.9,
    ratingCount: 213,
  );

  factory PharmProfile.fromRow(Map<String, dynamic> row) {
    final user = (row['users'] as Map?)?.cast<String, dynamic>() ?? const {};
    final application = _firstRow(row['pharmacist_applications']);
    final pharmacy = _firstRow(row['pharmacies']);
    return PharmProfile(
      fullName: (user['full_name'] as String?) ?? '',
      certificateName: application?['certificate_name'] as String?,
      licenceNumber: (row['licence_number'] as String?) ?? '',
      licenceIssuer: row['licence_issuer'] as String?,
      workplace: (pharmacy?['name'] ?? row['workplace']) as String? ?? '',
      pharmacyAddress: pharmacy?['address'] as String?,
      pharmacyPhone: pharmacy?['phone'] as String?,
      pharmacyGppNumber: pharmacy?['gpp_number'] as String?,
      pharmacyLogoPath: pharmacy?['logo_path'] as String?,
      consultationFee: (row['consultation_fee_vnd'] as num?)?.toInt(),
      consultationSetupComplete: row['consultation_setup_completed_at'] != null,
      bio: (row['bio'] as String?) ?? '',
      specialties: _strings(row['specialties']),
      languages: _strings(row['languages']),
      yearsExperience: row['years_experience'] as int?,
      onDuty: row['on_duty'] == true,
      suspended: row['suspended'] == true,
      slotMinutes: (row['booking_slot_minutes'] as int?) ?? 30,
      ratingAvg: ((user['rating_avg'] as num?) ?? 0).toDouble(),
      ratingCount: (user['rating_count'] as int?) ?? 0,
    );
  }
}

class Credential {
  final String id;
  final String kind;
  final String title;
  final String? reference;
  final String? issuer;
  final DateTime? issuedOn;
  final DateTime? expiresOn;
  final bool verified;

  const Credential(
      {required this.id,
      required this.kind,
      required this.title,
      this.reference,
      this.issuer,
      this.issuedOn,
      this.expiresOn,
      this.verified = false});

  factory Credential.fromRow(Map<String, dynamic> row) => Credential(
        id: row['id'] as String,
        kind: row['kind'] as String,
        title: row['title'] as String,
        reference: row['reference'] as String?,
        issuer: row['issuer'] as String?,
        issuedOn: DateTime.tryParse(row['issued_on'] as String? ?? ''),
        expiresOn: DateTime.tryParse(row['expires_on'] as String? ?? ''),
        verified: row['verified'] == true,
      );

  static const kindOrder = ['CCHN', 'CME', 'CCCD', 'OTHER'];

  /// AC1 · sắp theo loại. `List.sort` của Dart không ổn định, nên kéo theo
  /// vị trí gốc để giữ thứ tự tải lên trong cùng một loại.
  static List<Credential> byKind(List<Credential> items) {
    final indexed = items.indexed.toList()
      ..sort((a, b) {
        final k = kindOrder.indexOf(a.$2.kind).compareTo(kindOrder.indexOf(b.$2.kind));
        return k != 0 ? k : a.$1.compareTo(b.$1);
      });
    return [for (final (_, c) in indexed) c];
  }

  /// Số ngày còn hiệu lực; âm là đã hết hạn. CCHN không có hạn (DFOI-337/384): luôn null, kể cả khi dữ liệu cũ
  /// còn ghi expires_on.
  int? get daysLeft => kind == 'CCHN' ? null : expiresOn?.difference(DateTime.now()).inDays;

  /// BR: CME hết hiệu lực thì tài khoản chuyển sang chỉ đọc.
  bool get expiringSoon {
    final d = daysLeft;
    return d != null && d <= 60;
  }

  bool get expired => (daysLeft ?? 1) < 0;

  static final sample = [
    Credential(
        id: '1',
        kind: 'CCHN',
        title: 'Chứng chỉ hành nghề',
        reference: '257/CCHN-D-SYT-HCM',
        issuer: 'Sở Y tế TP.HCM',
        expiresOn: DateTime(2029, 8, 31),
        verified: true),
    Credential(
        id: '2',
        kind: 'CME',
        title: 'Chứng nhận đào tạo liên tục (CME)',
        reference: '24 tiết',
        issuer: 'Hội Dược học TP.HCM',
        expiresOn: DateTime.now().add(const Duration(days: 41)),
        verified: true),
    const Credential(
        id: '3',
        kind: 'CCCD',
        title: 'CCCD',
        reference: '079xxxxxx412 · hai mặt',
        verified: true),
  ];
}

class Period {
  final String? id;
  final int weekday; // 1 = T2 … 7 = CN
  final String startsAt; // 'HH:mm'
  final String endsAt;
  const Period(
      {this.id, required this.weekday, required this.startsAt, required this.endsAt});

  factory Period.fromRow(Map<String, dynamic> row) => Period(
        id: row['id'] as String?,
        weekday: row['weekday'] as int,
        startsAt: _hhmm(row['starts_at'] as String),
        endsAt: _hhmm(row['ends_at'] as String),
      );

  static String _hhmm(String time) => time.length >= 5 ? time.substring(0, 5) : time;

  bool get endsAfterStart => endsAt.compareTo(startsAt) > 0;
  String get label => '$startsAt — $endsAt';

  /// BR-58 · số slot đặt lịch mà khung này sinh ra.
  int slots(int minutes) {
    final from = _minutes(startsAt), to = _minutes(endsAt);
    return minutes <= 0 ? 0 : ((to - from) ~/ minutes).clamp(0, 999);
  }

  static int _minutes(String hhmm) {
    final parts = hhmm.split(':');
    return int.parse(parts[0]) * 60 + int.parse(parts[1]);
  }

  static const sample = [
    Period(weekday: 4, startsAt: '08:00', endsAt: '12:00'),
    Period(weekday: 4, startsAt: '14:00', endsAt: '18:00'),
    Period(weekday: 1, startsAt: '08:00', endsAt: '12:00'),
    Period(weekday: 1, startsAt: '14:00', endsAt: '18:00'),
    Period(weekday: 2, startsAt: '08:00', endsAt: '12:00'),
    Period(weekday: 2, startsAt: '14:00', endsAt: '18:00'),
    Period(weekday: 3, startsAt: '08:00', endsAt: '12:00'),
    Period(weekday: 5, startsAt: '08:00', endsAt: '12:00'),
    Period(weekday: 5, startsAt: '14:00', endsAt: '18:00'),
    Period(weekday: 6, startsAt: '09:00', endsAt: '12:00'),
  ];
}

class PayoutAccount {
  final String id;
  final String? bankBin;
  final String bankName;
  final String accountNumber;
  final String accountHolderName;
  final String status;
  final DateTime? verifiedAt;
  final String? rejectionReason;

  const PayoutAccount({
    required this.id,
    this.bankBin,
    required this.bankName,
    required this.accountNumber,
    required this.accountHolderName,
    required this.status,
    this.verifiedAt,
    this.rejectionReason,
  });

  factory PayoutAccount.fromRow(Map<String, dynamic> row) => PayoutAccount(
        id: row['id'] as String,
        bankBin: row['bank_bin'] as String?,
        bankName: row['bank_name'] as String,
        accountNumber: row['account_number'] as String,
        accountHolderName: row['account_holder_name'] as String,
        status: row['status'] as String,
        verifiedAt: DateTime.tryParse(row['verified_at'] as String? ?? ''),
        rejectionReason: row['rejection_reason'] as String?,
      );

  /// Chuỗi VietQR dựng từ dữ liệu đã lưu. `null` với bản ghi cũ trước 019,
  /// khi chưa có BIN.
  String? get qrPayload => bankBin == null ? null : buildVietQr(bankBin!, accountNumber);

  /// Số tài khoản che bớt — màn chỉ hiện 4 số cuối.
  String get masked {
    final digits = accountNumber.replaceAll(RegExp(r'\s'), '');
    return digits.length <= 4 ? digits : '••••${digits.substring(digits.length - 4)}';
  }

  static final sampleVerified = PayoutAccount(
      id: 'v',
      bankBin: '970436',
      bankName: 'Vietcombank',
      accountNumber: '0071000412',
      accountHolderName: 'TRAN MINH KHOA',
      status: 'VERIFIED',
      verifiedAt: DateTime(2026, 3, 12));

  /// Bản đang dùng, bản chờ duyệt, và bản bị từ chối — bản cuối chỉ khi nó là
  /// đề nghị mới nhất, tức dược sĩ chưa gửi lại. [rows] mới nhất đứng đầu.
  static ({PayoutAccount? verified, PayoutAccount? pending, PayoutAccount? rejected})
      split(List<PayoutAccount> rows) => (
            verified: rows.where((a) => a.status == 'VERIFIED').firstOrNull,
            pending: rows.where((a) => a.status == 'PENDING').firstOrNull,
            rejected: rows.firstOrNull?.status == 'REJECTED' ? rows.first : null,
          );
}

/// Nhãn chủ đề của p43 -> mã máy chủ (065 `submit_report`).
String complaintTopicCode(String label) => switch (label) {
      'Thanh toán' => 'PAYMENT',
      'Kỹ thuật' => 'TECHNICAL',
      'Lịch hẹn' || 'Bệnh nhân' || 'Đánh giá' => 'CONSULTATION',
      _ => 'OTHER',
    };

String complaintTopicLabel(String code) => switch (code) {
      'CONSULTATION' => 'Tư vấn',
      'PAYMENT' => 'Thanh toán',
      'TECHNICAL' => 'Kỹ thuật',
      _ => 'Khác',
    };

class Complaint {
  final String id;
  final String topic;
  final String? reference;
  final String status;
  final DateTime? createdAt;
  const Complaint(
      {required this.id,
      required this.topic,
      this.reference,
      required this.status,
      this.createdAt});

  String get shortId => '#R-${id.length >= 4 ? id.substring(0, 4).toUpperCase() : id}';

  static final sample = [
    Complaint(
        id: '0084',
        topic: 'Thanh toán',
        reference: 'KN000084',
        status: 'OPEN',
        createdAt: DateTime(2026, 7, 8)),
    Complaint(
        id: '0071',
        topic: 'Bệnh nhân',
        reference: 'KN000071',
        status: 'RESOLVED',
        createdAt: DateTime(2026, 6, 19)),
    Complaint(
        id: '0058',
        topic: 'Kỹ thuật',
        reference: 'KN000058',
        status: 'IN_PROGRESS',
        createdAt: DateTime(2026, 5, 2)),
  ];
}

List<String> _strings(dynamic value) =>
    value is List ? value.map((e) => e.toString()).toList() : const [];

/// Supabase trả quan hệ 1-n về dạng list, 1-1 về dạng map — chịu cả hai.
Map<String, dynamic>? _firstRow(dynamic value) => switch (value) {
      final List l => l.isEmpty ? null : l.first as Map<String, dynamic>,
      final Map m => m.cast<String, dynamic>(),
      _ => null,
    };
