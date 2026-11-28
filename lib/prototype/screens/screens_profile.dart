import '../../features/family/family_refresh.dart';
// Groups B & C — Hồ sơ, Sức khỏe, Gia đình (screens 07–13).
//
// Route s07/s08/s09 giờ trỏ sang TabShell(5), PersonalProfileEditView và
// HealthProfileView (prototype/app.dart). Các class S07/S08/S09 bên dưới không
// còn route nào dùng — xoá được khi chắc không ai cần. S10 ghi được dị ứng/bệnh
// mãn tính; S11–S13 vẫn là mockup.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/network/page_connection.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../design.dart';
import '../customer_tab_activity.dart';
import '../../features/auth/auth_service.dart' show authErrorText;
import '../../features/profile/profile_service.dart';
import '../../data/models/health_profiles_model.dart';
import '../../data/models/users_model.dart';
import '../../data/models/family_invites_model.dart';
import '../../data/models/family_relationships_model.dart';
import '../../features/family/family_service.dart';
import '../../features/family/invite_link.dart';
import '../../features/rx/medication_tasks.dart' show MedicationTasks, TodayDose;
import '../../prototype_v2/family.dart';
import '../../features/rx/meal_schedule.dart';

typedef _Row = (UsersModel, HealthProfilesModel?);

/// One FutureBuilder shape for all three account screens: spinner, a retryable
/// error, or the content. ponytail: three call sites share this — a state
/// management package would be more machinery than it saves.
class _Load extends StatelessWidget {
  final Future<_Row> future;
  final Widget Function(BuildContext, UsersModel, HealthProfilesModel?) builder;
  final VoidCallback onRetry;
  const _Load({required this.future, required this.builder, required this.onRetry});

  @override
  Widget build(BuildContext context) => FutureBuilder<_Row>(
        future: future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 56),
              child: Center(child: CircularProgressIndicator(color: T.green)),
            );
          }
          if (snap.hasError) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(children: [
                Text(authErrorText(snap.error!),
                    textAlign: TextAlign.center,
                    style: serif(13.5, color: T.red, height: 1.45)),
                const SizedBox(height: 18),
                SecondaryButton('Thử lại', onTap: onRetry),
              ]),
            );
          }
          final (u, h) = snap.data!;
          return builder(context, u, h);
        },
      );
}

/// Real photo when users.avatar_url is set, initials otherwise.
Widget _avatar(String name, String? url, {double size = 74}) =>
    url == null || url.isEmpty
        ? Avatar(initials(name), size: size)
        : ClipOval(
            child: Image.network(url,
                width: size,
                height: size,
                fit: BoxFit.cover,
                // A dead URL must not blank the screen — fall back to initials.
                errorBuilder: (_, _, _) => Avatar(initials(name), size: size)),
          );

// 07 · Hồ sơ của tôi (Profile). Tab: Tôi. (Vitals link removed per requirement.)
class S07 extends StatefulWidget {
  const S07({super.key});
  @override
  State<S07> createState() => _S07State();
}

class _S07State extends State<S07> {
  late Future<_Row> _future;
  MealTimes _meals = MealTimes.defaults;

  @override
  void initState() {
    super.initState();
    if (profileLive) _future = loadProfile();
    _loadMeals();
  }

  /// Giờ ăn (081) đọc riêng: lỗi thì dòng vẫn hiện giờ mặc định, hồ sơ không hỏng theo.
  void _loadMeals() {
    if (!profileLive) return;
    loadMealTimes().then((t) {
      if (mounted) setState(() => _meals = t);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) => Screen(
        tab: 's07',
        masthead: const Masthead(kicker: 'HỒ SƠ · UC-13', title: 'Hồ sơ của tôi'),
        body: profileLive
            ? _Load(
                future: _future,
                onRetry: () => setState(() => _future = loadProfile()),
                builder: (context, u, h) => _body(
                  context,
                  name: u.fullName,
                  caption: u.email,
                  avatarUrl: u.avatarUrl,
                  phone: text(u.phone) ?? '—',
                  birthday: dmy(h?.dateOfBirth),
                  gender: genderLabels[h?.gender] ?? '—',
                  address: text(u.address) ?? '—',
                ),
              )
            : _body(context,
                name: 'Nguyễn Thị Lan',
                caption: 'ID #AD-10482',
                phone: '+84 912 345 678',
                birthday: '12/05/1957',
                gender: 'Nữ',
                address: 'Quận 3, TP.HCM'),
      );

  Widget _body(
    BuildContext context, {
    required String name,
    required String caption,
    String? avatarUrl,
    required String phone,
    required String birthday,
    required String gender,
    required String address,
  }) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _avatar(name, avatarUrl),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: serif(21, weight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    microLabel(caption, color: T.green, size: 10),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SecondaryButton('Chỉnh sửa hồ sơ', onTap: () => go(context, 's08')),
          const SectionLabel('THÔNG TIN CÁ NHÂN'),
          _kv('Số điện thoại', phone),
          _kv('Ngày sinh', birthday),
          _kv('Giới tính', gender),
          _kv('Địa chỉ', address),
          const SectionLabel('SỨC KHỎE'),
          HairlineRow(title: 'Hồ sơ sức khỏe', chevron: true, onTap: () => go(context, 's09')),
          HairlineRow(title: 'Chỉ số sức khỏe', subtitle: 'Huyết áp, đường huyết · UC-30', chevron: true, onTap: () => go(context, 's40')),
          HairlineRow(title: 'Nhật ký uống thuốc', subtitle: '86% tuân thủ 7 ngày qua · UC-36', chevron: true, onTap: () => go(context, 's49')),
          HairlineRow(
            title: 'Giờ ăn',
            subtitle: '$_meals — lịch theo bữa tự đổi theo',
            chevron: true,
            onTap: () async {
              await Navigator.of(context).pushNamed('s57');
              _loadMeals();
            },
          ),
          const SectionLabel('KHÁC'),
          HairlineRow(title: 'Tư vấn của tôi', subtitle: 'Lịch hẹn sắp tới và các phiên đã kết thúc', chevron: true, onTap: () => go(context, 's51')),
          HairlineRow(title: 'Gói dịch vụ', subtitle: 'Gold Health · còn 18 ngày · UC-51/53', chevron: true, onTap: () => go(context, 's39')),
          HairlineRow(title: 'Cài đặt', chevron: true, onTap: () => go(context, 's44')),
        ],
      );

  Widget _kv(String k, String v) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: T.n300, width: 1))),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(k, style: serif(13.5, color: T.n700)),
            Flexible(
              child: Text(v,
                  textAlign: TextAlign.right,
                  style: serif(14.5, weight: FontWeight.w600)),
            ),
          ],
        ),
      );
}

// 08 · Sửa hồ sơ & avatar.
class S08 extends StatefulWidget {
  const S08({super.key});
  @override
  State<S08> createState() => _S08State();
}

class _S08State extends State<S08> {
  late Future<_Row> _future;
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _blood = TextEditingController();
  final _height = TextEditingController();
  final _weight = TextEditingController();
  DateTime? _birthday;
  /// Set after an upload so the new photo shows without reloading the row.
  String? _avatarUrl;
  bool _uploading = false;
  // -1 = never chosen. The signup screen can default to a chip because it asks
  // outright; here a silent default would stamp a gender on every profile whose
  // owner only came in to fix their phone number.
  int _gender = -1;
  bool _seeded = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (profileLive) _future = loadProfile();
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    _blood.dispose();
    _height.dispose();
    _weight.dispose();
    super.dispose();
  }

  /// Fills the controllers from the loaded row exactly once. FutureBuilder
  /// rebuilds on every setState, and re-seeding there would wipe out whatever
  /// the user is halfway through typing.
  void _seed(UsersModel u, HealthProfilesModel? h) {
    if (_seeded) return;
    _seeded = true;
    _name.text = u.fullName;
    _phone.text = u.phone ?? '';
    _address.text = u.address ?? '';
    _blood.text = h?.bloodType ?? '';
    // Whole numbers: nobody types 158.0 cm, and toString() on a num would.
    _height.text = h?.heightCm?.toStringAsFixed(0) ?? '';
    _weight.text = h?.weightKg?.toStringAsFixed(0) ?? '';
    _birthday = h?.dateOfBirth;
    final i = genderCodes.indexOf(h?.gender ?? '');
    if (i >= 0) _gender = i;
  }

  /// UC-14. Gallery only — a camera path would need its own runtime permission
  /// and this screen is "sửa hồ sơ", not a camera.
  Future<void> _pickAvatar() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 800, // an avatar renders at 88px; anything bigger is upload time
      imageQuality: 85,
    );
    if (file == null) return; // user backed out of the picker
    setState(() {
      _uploading = true;
      _error = null;
    });
    try {
      final url = await uploadAvatar(file.path);
      toast('Đã cập nhật ảnh đại diện.');
      if (mounted) setState(() => _avatarUrl = url);
    } catch (e) {
      if (mounted) setState(() => _error = authErrorText(e));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _pickBirthday() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthday ?? DateTime(now.year - 40),
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: 'Chọn ngày sinh',
    );
    if (picked != null) setState(() => _birthday = picked);
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    // users.full_name is NOT NULL — catch it here so the user sees Vietnamese
    // instead of a Postgres constraint message.
    if (name.isEmpty) {
      setState(() => _error = 'Vui lòng nhập họ và tên.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await saveProfile(
        fullName: name,
        address: _address.text,
        dateOfBirth: isoDate(_birthday),
        gender: _gender < 0 ? null : genderCodes[_gender],
        bloodType: _blood.text,
        // tryParse, not parse: a blank field and a typo both mean "leave it
        // unset", and neither should throw on the way to Postgres.
        heightCm: num.tryParse(_height.text.trim()),
        weightKg: num.tryParse(_weight.text.trim()),
      );
      toast('Đã lưu hồ sơ.');
      if (mounted) go(context, 's07');
    } catch (e) {
      if (mounted) setState(() => _error = authErrorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Screen(
        masthead: Masthead(
            kicker: 'CHỈNH SỬA · UC-14',
            title: 'Sửa hồ sơ',
            back: true,
            onBack: () => go(context, 's07')),
        body: profileLive
            ? _Load(
                future: _future,
                onRetry: () => setState(() => _future = loadProfile()),
                builder: (context, u, h) {
                  _seed(u, h);
                  return _form(context, u.fullName, u.avatarUrl);
                },
              )
            : _form(context, 'Nguyễn Thị Lan', null),
      );

  Widget _form(BuildContext context, String name, String? avatarUrl) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: GestureDetector(
              onTap: profileLive && !_uploading ? _pickAvatar : null,
              behavior: HitTestBehavior.opaque,
              child: Column(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      _avatar(name, _avatarUrl ?? avatarUrl, size: 88),
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: const BoxDecoration(
                              color: T.green, shape: BoxShape.circle),
                          child: PhosphorIcon(PhosphorIconsDuotone.camera,
                              size: 16, color: T.ground),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  microLabel(
                      _uploading ? 'ĐANG TẢI LÊN…' : 'TẢI LÊN CLOUD STORAGE',
                      color: T.n600,
                      size: 10),
                ],
              ),
            ),
          ),
          const SizedBox(height: 28),
          UnderlineField('Họ và tên', 'Nguyễn Thị Lan',
              focused: true, controller: profileLive ? _name : null),
          const SizedBox(height: 20),
          HairlineRow(
            title: 'Số điện thoại',
            trailing: Text(
              profileLive
                  ? (_phone.text.isEmpty ? 'Chưa có' : _phone.text)
                  : '+84 912 345 678',
              style: serif(14.5, weight: FontWeight.w600),
            ),
            chevron: true,
            onTap: () => Navigator.of(context)
                .pushNamed('s61', arguments: _phone.text.isEmpty ? 'add' : null)
                .then((_) {
              if (profileLive && mounted) {
                setState(() {
                  _seeded = false;
                  _future = loadProfile();
                });
              }
            }),
          ),
          const SizedBox(height: 20),
          UnderlineField('Địa chỉ', 'Quận 3, TP.HCM',
              controller: profileLive ? _address : null),
          const SizedBox(height: 20),
          GestureDetector(
            onTap: profileLive ? _pickBirthday : null,
            child: UnderlineField(
              'Ngày sinh',
              profileLive ? dmy(_birthday) : '12/05/1957',
              suffix: PhosphorIcon(PhosphorIconsDuotone.calendarBlank,
                  size: 18, color: T.n600),
            ),
          ),
          const SizedBox(height: 20),
          microLabel('GIỚI TÍNH', color: T.n600, size: 10),
          const SizedBox(height: 10),
          Row(children: [
            for (final (i, g) in ['Nam', 'Nữ', 'Khác'].indexed) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                child: Chip2(g,
                    // The mockup keeps a chip lit for looks; the live form
                    // shows nothing selected until the user picks.
                    selected: profileLive ? _gender == i : i == 1,
                    onTap: profileLive
                        ? () => setState(() => _gender = i)
                        : null),
              ),
            ],
          ]),
          // S09 chỉ hiển thị ba chỉ số này; chỗ sửa chúng là đây, dùng chung
          // một lần lưu với phần còn lại của hồ sơ.
          const SizedBox(height: 20),
          UnderlineField('Nhóm máu', 'O+',
              controller: profileLive ? _blood : null),
          const SizedBox(height: 20),
          Row(children: [
            Expanded(
              child: UnderlineField('Chiều cao (cm)', '158',
                  controller: profileLive ? _height : null,
                  keyboardType: TextInputType.number),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: UnderlineField('Cân nặng (kg)', '54',
                  controller: profileLive ? _weight : null,
                  keyboardType: TextInputType.number),
            ),
          ]),
          if (_error != null) ...[
            const SizedBox(height: 18),
            Text(_error!, style: serif(13, color: T.red, height: 1.45)),
          ],
          const SizedBox(height: 28),
          PrimaryButton(_saving ? 'Đang lưu…' : 'Lưu thay đổi',
              color: _saving ? T.n400 : T.green,
              onTap: _saving
                  ? null
                  : (profileLive ? _save : () => go(context, 's07'))),
        ],
      );
}

// 09 · Hồ sơ sức khỏe (Health record).
class S09 extends StatefulWidget {
  const S09({super.key});
  @override
  State<S09> createState() => _S09State();
}

class _S09State extends State<S09> {
  late Future<_Row> _future;

  @override
  void initState() {
    super.initState();
    if (profileLive) _future = loadProfile();
  }

  @override
  Widget build(BuildContext context) => Screen(
        masthead: Masthead(
            kicker: 'SỨC KHỎE · UC-28',
            title: 'Hồ sơ sức khỏe',
            back: true,
            onBack: () => go(context, 's07'),
            trailing: 'JSON'),
        body: profileLive
            ? _Load(
                future: _future,
                onRetry: () => setState(() => _future = loadProfile()),
                builder: (context, u, h) => _body(
                  context,
                  bloodType: text(h?.bloodType) ?? '—',
                  heightCm: h?.heightCm,
                  weightKg: h?.weightKg,
                  // medical_data is free-form jsonb. These two keys are the
                  // shape the app reads; anything else in there is left alone.
                  allergies: healthList(h?.medicalData, 'allergies'),
                  chronic: healthList(h?.medicalData, 'chronic'),
                ),
              )
            : _body(context,
                bloodType: 'O+',
                heightCm: 158,
                weightKg: 54,
                allergies: const [
                  'Penicillin · Cao',
                  'Aspirin · Trung bình',
                  'Tôm cua · Cao'
                ],
                chronic: const ['Đái tháo đường type 2', 'Tăng huyết áp']),
      );

  Widget _body(
    BuildContext context, {
    required String bloodType,
    num? heightCm,
    num? weightKg,
    required List<String> allergies,
    required List<String> chronic,
  }) {
    Widget stat(String label, String value, String unit,
            {Color color = T.ink}) =>
        Container(
          color: T.ground,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              microLabel(label, color: T.n600, size: 10),
              const SizedBox(height: 8),
              RichText(
                text: TextSpan(children: [
                  TextSpan(
                      text: value,
                      style: serif(25, weight: FontWeight.w600, color: color)),
                  TextSpan(text: ' $unit', style: serif(12, color: T.n600)),
                ]),
              ),
            ],
          ),
        );
    Widget tag(String t) {
      final severe = t.toLowerCase().contains('cao');
      return Tag(t,
          bg: severe ? T.redTint2 : T.redTint,
          fg: severe ? T.redDeeper : T.redDeep);
    }

    final b = bmi(weightKg, heightCm);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          color: T.n300,
          child: Column(children: [
            Row(children: [
              Expanded(child: stat('NHÓM MÁU', bloodType, '', color: T.green)),
              Container(width: 1, height: 76, color: T.n300),
              Expanded(
                  child: stat('CHIỀU CAO', heightCm?.toStringAsFixed(0) ?? '—',
                      heightCm == null ? '' : 'cm')),
            ]),
            Container(height: 1, color: T.n300),
            Row(children: [
              Expanded(
                  child: stat('CÂN NẶNG', weightKg?.toStringAsFixed(0) ?? '—',
                      weightKg == null ? '' : 'kg')),
              Container(width: 1, height: 76, color: T.n300),
              Expanded(child: stat('BMI', b?.toStringAsFixed(1) ?? '—', '')),
            ]),
          ]),
        ),
        SectionLabel('TIỀN SỬ DỊ ỨNG · ${allergies.length}', color: T.red),
        if (allergies.isEmpty)
          Text('Chưa có ghi nhận dị ứng.', style: serif(12.5, color: T.n600))
        else
          Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final a in allergies) tag(a)]),
        const SectionLabel('BỆNH MÃN TÍNH', color: T.green),
        if (chronic.isEmpty)
          Text('Chưa có ghi nhận bệnh mãn tính.',
              style: serif(12.5, color: T.n600))
        else
          Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final c in chronic) Tag(c)]),
        const SectionLabel('LƯU TRỮ'),
        Text(
            'Hồ sơ lưu dạng JSON linh hoạt (health_profile.allergies[]) và là nguồn cho kiểm tra xung đột RAG (UC-46).',
            style: serif(12.5, color: T.n700, height: 1.5)),
        const SizedBox(height: 24),
        PrimaryButton('Thêm bản ghi sức khỏe', onTap: () => go(context, 's10')),
      ],
    );
  }
}

// 10 · Thêm dị ứng (Add record).
class S10 extends StatefulWidget {
  const S10({super.key});
  @override
  State<S10> createState() => _S10State();
}

class _S10State extends State<S10> {
  int seg = 0;
  int sev = 2;
  final _agent = TextEditingController();
  bool _saving = false;
  String? _error;

  static const _severities = ['Nhẹ', 'Trung bình', 'Cao'];

  @override
  void dispose() {
    _agent.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _agent.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Vui lòng nhập hoạt chất hoặc tác nhân.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await addHealthRecord(
        key: seg == 0 ? 'allergies' : 'chronic',
        name: name,
        // Severity is an allergy field. A chronic condition carries none, and
        // storing one would show up as "Tăng huyết áp · Cao" on S09.
        severity: seg == 0 ? _severities[sev] : null,
      );
      if (mounted) go(context, 's09');
    } catch (e) {
      if (mounted) setState(() => _error = authErrorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget suggestion(String bold, String rest, String cls) => Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              RichText(
                text: TextSpan(children: [
                  TextSpan(text: bold, style: serif(15, weight: FontWeight.w700)),
                  TextSpan(text: rest, style: serif(15, color: T.n800)),
                ]),
              ),
              Text(cls, style: serif(11.5, color: T.n600)),
            ],
          ),
        );
    Widget severity(int i, String label) => GestureDetector(
          onTap: () => setState(() => sev = i),
          behavior: HitTestBehavior.opaque,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 13),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.ink, width: 1))),
            child: Row(children: [
              PhosphorIcon(sev == i ? PhosphorIconsDuotone.radioButton : PhosphorIconsDuotone.circle,
                  size: 20, color: sev == i ? T.red : T.n400),
              const SizedBox(width: 10),
              Text(label, style: serif(15, weight: sev == i ? FontWeight.w700 : FontWeight.w400, color: sev == i ? T.red : T.ink)),
            ]),
          ),
        );
    return Screen(
      masthead: Masthead(kicker: 'BẢN GHI · UC-29', title: 'Thêm bản ghi', back: true, onBack: () => go(context, 's09')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Segmented(const ['Dị ứng', 'Bệnh mãn tính'], selected: seg, onTap: (i) => setState(() => seg = i)),
          const SizedBox(height: 22),
          UnderlineField('Hoạt chất / tác nhân', 'Ceph|',
              focused: true,
              controller: profileLive ? _agent : null,
              suffix: PhosphorIcon(PhosphorIconsDuotone.magnifyingGlass, size: 18, color: T.n500)),
          const SizedBox(height: 12),
          // ponytail: gợi ý vẫn là hai dòng cứng. Nối vào commercial_drugs khi
          // bảng tra cứu đó có policy đọc công khai (migrations/005).
          suggestion('Ceph', 'alexin', 'Cephalosporin'),
          suggestion('Ceph', 'triaxone', 'Cephalosporin'),
          const SizedBox(height: 10),
          Text('Chọn đúng hoạt chất — nhập tự do sẽ làm sai kiểm tra xung đột.', style: serif(11.5, color: T.red, height: 1.45)),
          // Mức độ chỉ áp dụng cho dị ứng.
          if (seg == 0) ...[
            const SectionLabel('MỨC ĐỘ'),
            for (final (i, s) in _severities.indexed) severity(i, s),
          ],
          if (_error != null) ...[
            const SizedBox(height: 18),
            Text(_error!, style: serif(13, color: T.red, height: 1.45)),
          ],
          const SizedBox(height: 24),
          PrimaryButton(_saving ? 'Đang lưu…' : 'Lưu vào hồ sơ',
              color: _saving ? T.n400 : T.green,
              onTap: _saving
                  ? null
                  : (profileLive ? _save : () => go(context, 's09'))),
        ],
      ),
    );
  }
}

// 11 · Nhóm gia đình (UC-20 xem thành viên & tình trạng tuân thủ). Tab: Gia đình.
// Each person is in exactly one family group, as host or member (095), at most 6 people including the host.
// Only the host sees the invite button; the host may sort members into optional sections (125).
class S11 extends StatefulWidget {
  final Future<List<dynamic>> Function()? load;
  final Future<List<MemberToday>> Function()? loadToday; // chỉ test truyền vào
  const S11({super.key, this.load, this.loadToday});
  @override
  State<S11> createState() => _S11State();
}

class _S11State extends State<S11> with CustomerTabRefresh<S11>, FamilyRefresh<S11> {
  final _invitesKey = GlobalKey<_PendingInvitesState>();
  List<dynamic>? _cachedFamily;
  bool get _familyLive => widget.load != null || profileLive;
  int _familyRead = 0;
  @override
  void familyChanged() {
    if (!_familyLive) return;
    ++_familyRead;
    resetFamilyContext();
    setState(() { _cachedFamily = null; _future = _readFamily(); _today = null; });
  }
  Future<List<dynamic>> _readFamily() async {
    final account = familyAccountId;
    final data = await (widget.load?.call() ?? loadFamilySnapshot());
    ensureFamilyAccount(account);
    return data;
  }
  // Huy 13/11: tab Gia đình đọc lại máy chủ mỗi 5 giây khi đang mở, như S31. Làm mới êm (giữ nội dung đang có tới
  // khi bản mới về); kéo để làm mới vẫn ẩn nội dung cũ như trước.
  @override
  Duration? get tabRefreshEvery => null;
  // Nhịp 5 giây của FamilyRefresh đọc êm thay vì familyChanged() (xoá cache → vòng chờ → nháy mỗi 5 giây).
  @override
  void familyPolled() => _quietRefresh();
  @override
  bool get familyPollingEnabled => _familyLive;
  bool _quietReading = false;

  Future<void> _quietRefresh() async {
    if (!_familyLive || !mounted || !tabVisible || _quietReading || ModalRoute.of(context)?.isCurrent == false) return;
    _quietReading = true;
    final read = ++_familyRead;
    try {
      final data = await _readFamily();
      if (!mounted || read != _familyRead) return;
      List<MemberToday>? today;
      if (_today != null) {
        try { today = await _readToday(); } catch (_) {}
      }
      if (!mounted || read != _familyRead) return;
      setState(() {
        _cachedFamily = data;
        _future = Future.value(data);
        if (today != null) _today = Future.value(today);
      });
      await _invitesKey.currentState?._load();
    } catch (_) {
      // Giữ nội dung đang có.
    } finally {
      _quietReading = false;
    }
  }

  @override
  Future<void> refreshTab() async {
    if (!_familyLive) return;
    final read = ++_familyRead;
    final pending = _readFamily();
    setState(() { _cachedFamily = null; _future = pending; _today = null; });
    try {
      final data = await pending;
      if (!mounted || read != _familyRead) return;
      setState(() { _cachedFamily = data; });
      await _invitesKey.currentState?._load();
    } catch (_) { /* FutureBuilder displays the error; never infer an empty group. */ }
  }
  int group = 0;
  
  late Future<List<dynamic>> _future;

  // (tên nhóm, vai trò chủ nhóm?, hạn mức, số người, trạng thái)
  static const _groups = [
    ('Gia đình bà Lan', true, 6, 4, 'active'),
  ];

  @override
  void initState() {
    super.initState();
    if (_familyLive) _future = _readFamily();
  }

  Future<void> _createGroup(BuildContext context) async {
    final account = familyAccountId;
    final name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text('Tạo nhóm mới', style: serif(18, weight: FontWeight.w700)),
        content: TextField(controller: name, maxLength: 60, autofocus: true, decoration: const InputDecoration(labelText: 'Tên nhóm')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Huỷ', style: serif(15, color: T.n600))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text('Tạo', style: serif(15, color: T.green, weight: FontWeight.w700))),
        ],
      ),
    );
    final groupName = name.text; // ponytail: no dispose - the dialog TextField still listens during its exit animation
    if (ok != true) return;
    String? newId;
    try {
      ensureFamilyAccount(account);
      newId = await createFamilyGroup(groupName);
      toast('Đã tạo nhóm ${groupName.trim()}.');
    } catch (e) {
      toast(authErrorText(e), error: true);
    }
    if (!mounted) return;
    setState(() {
      _future = _readFamily();
    });
    // Chọn chip của nhóm vừa tạo để màn hình không tự nhảy sang nhóm khác.
    if (newId != null) {
      final id = newId;
      try {
        final groups = (await _future)[3] as List<FamilyGroup>;
        final i = groups.indexWhere((g) => g.id == id);
        if (mounted && i >= 0) setState(() => group = i);
      } catch (_) {}
    }
  }

  /// Liều hôm nay của mình + của thành viên trong các nhóm mình làm chủ (DFOI-311).
  Future<List<MemberToday>>? _today;
  Future<List<MemberToday>> _readToday() async {
    if (widget.loadToday != null) return widget.loadToday!();
    final user = Supabase.instance.client.auth.currentUser;
    if (myFullName.value == null) await refreshMyFullName(); // S14 keeps it fresh afterwards
    final name = myDisplayName();
    final results = await Future.wait([
      MedicationTasks.fetchToday().then<List<TodayDose>?>((d) => d, onError: (_) => null),
      loadFamilyToday(),
    ]);
    final mine = results[0] as List<TodayDose>?;
    return [
      (id: user?.id ?? '', name: name.isEmpty ? 'Bạn' : name, relationship: 'Bạn', locked: false, doses: mine, avatarUrl: null),
      ...results[1] as List<MemberToday>,
    ];
  }

  Widget _status(Widget body) => Screen(
        tab: 's11',
        onRefresh: refreshPage,
        masthead: const Masthead(
          kicker: '',
          title: 'Gia đình',
          actions: [ClinicalIllustration(ClinicalArt.family, size: 44)],
        ),
        body: body,
      );

  @override
  Widget build(BuildContext context) {
    if (_familyLive) {
      return FutureBuilder<List<dynamic>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.done && snap.hasData) _cachedFamily = snap.data;
          if (_cachedFamily == null && PageConnection.of(context)?.offline == true) {
            return Screen(
              tab: 's11',
              masthead: const Masthead(kicker: 'NHÓM · UC-20', title: 'Gia đình'),
              body: ConnectionRetry(message: 'Chưa tải được nhóm gia đình.', onRetry: refreshPage),
            );
          }
          if (snap.connectionState != ConnectionState.done && _cachedFamily == null) {
            return _status(const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 56),
                child: CircularProgressIndicator(color: T.green),
              ),
            ));
          }
          if (snap.hasError && _cachedFamily == null) {
            return _status(Panel(
              bg: T.shell,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(authErrorText(snap.error!), style: serif(16, color: T.n700, height: 1.5)),
                const SizedBox(height: 12),
                SecondaryButton('Thử lại', onTap: () => setState(() {
                  _future = _readFamily();
                })),
              ]),
            ));
          }

          selectedGroupId = null;
          final data = _cachedFamily ?? snap.data!;
          final hosted = data[0] as List<(FamilyRelationshipsModel, UsersModel)>;
          final joined = data[1] as Map<String, dynamic>?;
          final groups = data[3] as List<FamilyGroup>;

          final liveGroups = <(String, bool, int, int, String, UsersModel, List<(FamilyRelationshipsModel, UsersModel)>)>[];
          final groupIds = <String?>[];
          final deputy = joined?['isDeputy'] == true; // 130: phó nhóm manages like the host, minus host-only actions
          final myUser = UsersModel(
            id: '',
            email: '',
            fullName: 'Bạn',
            avatarUrl: data.length > 4 ? data[4] as String? : null,
          );
          for (final g in groups) {
            final members = hosted.where((m) => memberGroup[m.$1] == g.id).toList();
            liveGroups.add((g.name, true, g.capacity, g.memberCount, g.frozen ? 'frozen' : 'active', myUser, members));
            groupIds.add(g.id);
          }
          if (joined != null) {
            final cg = joined['caregiver'] as UsersModel;
            final members = joined['members'] as List<(FamilyRelationshipsModel, UsersModel)>;
            liveGroups.add((joined['groupName'] as String? ?? 'Nhà ${cg.fullName}', false, joined['capacity'] as int, members.length + 1, 'member', cg, members));
            groupIds.add(joined['groupId'] as String?);
          }

          if (liveGroups.isEmpty) {
            return _status(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _PendingInvites(key: _invitesKey),
              Panel(
                bg: T.shell,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Bạn chưa ở nhóm gia đình nào.', style: serif(17, weight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text('Tạo nhóm để theo dõi lịch uống thuốc của người thân hoặc tham gia bằng mã mời.',
                      style: serif(15, color: T.n700, height: 1.45)),
                  const SizedBox(height: 16),
                  PrimaryButton('Tạo nhóm mới', onTap: () => _createGroup(context)),
                  const SizedBox(height: 8),
                  SecondaryButton('Nhập mã mời', onTap: () => go(context, 's99')),
                ]),
              ),
            ]));
          }

          final selectedIdx = group < liveGroups.length ? group : 0;
          final (name, host, cap, count, state, hostUser, members) = liveGroups[selectedIdx];
          selectedGroupId = groupIds[selectedIdx];
          final manage = host || deputy;
          if (manage) _today ??= _readToday();

          return _body(
            context,
            name: name,
            host: host,
            deputy: deputy && !host,
            cap: cap,
            count: count,
            state: state,
            isLive: true,
            hostUser: hostUser,
            membersList: members,
          );
        }
      );
    }

    final (name, host, cap, count, state) = _groups[group];
    return _body(
      context,
      name: name,
      host: host,
      cap: cap,
      count: count,
      state: state,
      isLive: false,
      hostUser: UsersModel(id: '', email: '', fullName: 'Mock Host'),
      membersList: const [],
    );
  }

  void _invite(BuildContext context, bool frozen, bool full) {
    if (frozen) {
      toast('Nhóm đang đóng băng nên chưa mời thêm được.', error: true);
    } else if (full) {
      toast(groupFullText, error: true);
    } else {
      go(context, 's12');
    }
  }

  Widget _familyMemberRow({
    required String name,
    required String? avatarUrl,
    required String relationship,
    MemberToday? today,
    required DateTime now,
    bool deputy = false,
    bool locked = false,
    bool leaving = false,
    bool showEmptySchedule = true,
    VoidCallback? onTap,
  }) {
    final doses = today?.doses;
    final counts = doses == null ? null : familyDoseCounts(doses, now);
    final progress = switch ((locked, leaving, doses, counts)) {
      (_, true, _, _) => 'Đang xin rời nhóm',
      (true, _, _, _) => 'Đang tạm khóa',
      (_, _, null, _) => today == null ? null : 'Chưa tải được lịch',
      (_, _, [], _) => showEmptySchedule ? 'Hôm nay không có liều' : null,
      (_, _, _, final count?) => 'Đã uống ${count.taken}/${count.total} liều',
      _ => null,
    };
    final missed = locked || leaving ? 0 : counts?.missed ?? 0;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Avatar(initials(name), size: 42, url: avatarUrl),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: serif(16, weight: FontWeight.w600, height: 1.35),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(relationship, style: serif(13, color: T.n700)),
                      if (deputy)
                        const Tag('Phó nhóm', bg: T.infoTint, fg: T.infoInk),
                    ],
                  ),
                  if (progress != null) ...[
                    const SizedBox(height: 7),
                    Text(
                      progress,
                      style: serif(
                        14,
                        color: leaving || locked ? T.amber : T.n800,
                      ),
                    ),
                  ],
                  if (missed > 0) ...[
                    const SizedBox(height: 3),
                    Text(
                      'Bỏ lỡ $missed liều',
                      style: serif(13, color: T.red, weight: FontWeight.w600),
                    ),
                  ],
                ],
              ),
            ),
            if (locked || onTap != null) ...[
              const SizedBox(width: 8),
              ExcludeSemantics(
                child: Icon(
                  locked
                      ? PhosphorIconsRegular.lock
                      : PhosphorIconsRegular.caretRight,
                  size: 18,
                  color: T.n700,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sectionedMembers(
    List<(FamilyRelationshipsModel, UsersModel)> members, {
    required UsersModel hostUser,
    required Map<String, MemberToday> today,
    required DateTime now,
    required bool host,
    bool deputy = false,
    required BuildContext context,
    MemberToday? ownToday,
    bool showEmptySchedule = true,
  }) {
    final me = familyAccountId;
    final sectioned = members.any((m) => memberSection[m.$1] != null);
    final hostRow = _familyMemberRow(
      name: hostUser.fullName.trim().isEmpty ? 'Chủ nhóm' : hostUser.fullName,
      avatarUrl: hostUser.avatarUrl,
      relationship: 'Chủ nhóm',
      today: ownToday,
      showEmptySchedule: showEmptySchedule,
      now: now,
      onTap: host ? () => goRoot(context, 's14') : null,
    );
    final rows = <Widget>[hostRow];

    for (final (section, people) in groupBySection(
      members,
      (m) => memberSection[m.$1],
    )) {
      if (sectioned) {
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 2),
            child: Semantics(
              header: true,
              child: Text(
                section,
                style: serif(13, weight: FontWeight.w600, color: T.n700),
              ),
            ),
          ),
        );
      }
      for (final (index, (relationship, user)) in people.indexed) {
        final status = today[user.id];
        final locked =
            memberLocked[relationship] == true || status?.locked == true;
        final canOpen = (host || deputy) && !locked;
        if (index > 0 || !sectioned) {
          rows.add(
            const Divider(height: 1, indent: 14, endIndent: 14, color: T.n200),
          );
        }
        rows.add(
          _familyMemberRow(
            name: user.id == me ? 'Bạn' : user.fullName,
            avatarUrl: user.avatarUrl,
            relationship: relationship.relationship ?? 'Thành viên',
            deputy: memberDeputy[relationship] == true,
            locked: locked,
            leaving: relationship.leaveRequested == true,
            today: status,
            showEmptySchedule: showEmptySchedule,
            now: now,
            onTap: !canOpen
                ? null
                : user.id == me
                ? () => goRoot(context, 's14')
                : () => go(context, 's13', {
                    'id': user.id,
                    'name': user.fullName,
                    'relationship': ?relationship.relationship,
                    if (user.avatarUrl != null) 'avatarUrl': user.avatarUrl!,
                  }),
          ),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Thành viên'),
        ShellCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows,
          ),
        ),
      ],
    );
  }

  Widget _dailySummary(List<MemberToday> people, DateTime now, {required bool partial}) {
    final counts = people.map((member) => familyDoseCounts(member.doses, now)).toList();
    final taken = counts.fold(0, (total, count) => total + count.taken);
    final missed = counts.fold(0, (total, count) => total + count.missed);
    final scheduled = counts.fold(0, (total, count) => total + count.total);
    return ClinicalSpotlight(
      tint: T.infoTint,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const ClinicalGlyph(PhosphorIconsRegular.usersThree, tint: T.infoTint, ink: T.infoInk, size: 36),
          const SizedBox(width: 10),
          Expanded(child: Text('Hôm nay của cả nhà', style: serif(18, weight: FontWeight.w600))),
        ]),
        const SizedBox(height: 10),
        if (scheduled == 0)
          Text(partial ? 'Chưa đủ dữ liệu về lịch hôm nay.' : 'Hôm nay không có liều nào.',
              style: serif(15, color: T.n700))
        else ...[
          Text('$taken/$scheduled liều đã uống', style: serif(24, weight: FontWeight.w700)),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: taken / scheduled,
            minHeight: 5,
            borderRadius: BorderRadius.circular(3),
            color: T.green,
            backgroundColor: T.n200,
            semanticsLabel: 'Tiến độ uống thuốc hôm nay',
          ),
          if (missed > 0) ...[
            const SizedBox(height: 10),
            Text('$missed liều bỏ lỡ', style: serif(14, weight: FontWeight.w600, color: T.red)),
          ],
          if (partial) ...[
            const SizedBox(height: 8),
            Text('Một số lịch chưa tải được.', style: serif(14, color: T.n700)),
          ],
        ],
      ]),
    );
  }

  Widget _body(BuildContext context, {
    required String name,
    required bool host,
    bool deputy = false,
    required int cap,
    required int count,
    required String state,
    required bool isLive,
    required UsersModel hostUser,
    required List<(FamilyRelationshipsModel, UsersModel)> membersList,
  }) {
    final frozen = state == 'frozen';
    final now = DateTime.now();
    final unlockedIds = {
      for (final (relationship, user) in membersList)
        if (memberLocked[relationship] != true) user.id,
    };

    return Screen(
      tab: 's11',
      onRefresh: refreshPage,
      masthead: Masthead(
        kicker: '',
        title: 'Gia đình',
        actions: [
          const ClinicalIllustration(ClinicalArt.family, size: 44),
          if (host || deputy)
            RoundIconButton(PhosphorIconsRegular.userPlus,
                tooltip: 'Mời thành viên', onTap: () => _invite(context, frozen, count >= cap)),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isLive) _PendingInvites(key: _invitesKey),
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: serif(24, weight: FontWeight.w600, height: 1.2)),
              const SizedBox(height: 5),
              Text('$count/$cap thành viên', style: serif(14, color: T.n700)),
            ])),
            const SizedBox(width: 12),
            RoundIconButton(PhosphorIconsRegular.gearSix,
                tooltip: 'Quản lý nhóm', onTap: () => go(context, 's52')),
          ]),
          if (deputy) ...[
            const SizedBox(height: 8),
            Text('Bạn là phó nhóm: mời thành viên và chăm sóc thuốc cho cả nhà.',
                style: serif(14, color: T.green)),
          ],
          if (frozen || ((host || deputy) && count >= cap)) ...[
            const SizedBox(height: 10),
            Text(frozen ? 'Nhóm đang tạm khoá.' : groupFullText,
                style: serif(14, color: T.n700)),
          ],
          if (isLive && (host || deputy)) ...[
            const SizedBox(height: 20),
            FutureBuilder<List<MemberToday>>(
              future: _today,
              builder: (context, snap) {
                final data = snap.data;
                final ownToday = data?.where((member) => member.relationship == 'Bạn').firstOrNull;
                final byMember = {for (final member in data ?? const <MemberToday>[]) member.id: member};
                final expectedIds = {...unlockedIds};
                if (ownToday != null) expectedIds.remove(ownToday.id);
                final known = [
                  if (ownToday case final member? when member.doses != null) member,
                  for (final id in expectedIds)
                    if (byMember[id] case final member? when !member.locked && member.doses != null) member,
                ];
                final expected = 1 + expectedIds.where((id) => byMember[id]?.locked != true).length;
                final summaryCoversEmptySchedules =
                    known.length == expected && known.every((member) => member.doses!.isEmpty);
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (data != null)
                    _dailySummary(known, now, partial: known.length < expected)
                  else
                    ShellCard(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Hôm nay của cả nhà', style: serif(18, weight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        if (snap.hasError) ...[
                          Text('Chưa tải được lịch hôm nay.', style: serif(14, color: T.n700)),
                          TextButton(
                            onPressed: () => setState(() => _today = _readToday()),
                            child: const Text('Thử lại'),
                          ),
                        ] else
                          const LinearProgressIndicator(color: T.green, backgroundColor: T.n200),
                      ]),
                    ),
                  _sectionedMembers(membersList,
                      context: context, hostUser: hostUser,
                      today: byMember,
                      ownToday: host ? ownToday : null, now: now, host: host, deputy: deputy,
                      showEmptySchedule: !summaryCoversEmptySchedules),
                ]);
              },
            ),
          ] else if (isLive)
            _sectionedMembers(membersList,
                context: context, hostUser: hostUser, today: const {}, now: now, host: false),
        ],
      ),
    );
  }
}

/// Lời mời bằng email đang chờ mình (migrations/043). Không có thì không hiện gì.
/// Chấp nhận đi qua S99 (chọn quan hệ, cùng accept_family_invite với mã/QR).
class _PendingInvites extends StatefulWidget {
  const _PendingInvites({super.key});
  @override
  State<_PendingInvites> createState() => _PendingInvitesState();
}

class _PendingInvitesState extends State<_PendingInvites> {
  List<Map<String, dynamic>> _invites = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await loadMyInvites();
      if (mounted) setState(() => _invites = rows);
    } catch (_) {
      // ponytail: lỗi tải lời mời thì ẩn khối này, S11 vẫn dùng được; mở lại S11 là tải lại.
    }
  }

  Future<void> _decline(Map<String, dynamic> inv) async {
    try {
      await declineInvite('${inv['invite_id']}');
      toast('Đã từ chối lời mời.');
      _load();
    } catch (e) {
      toast(authErrorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_invites.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SectionLabel('LỜI MỜI ĐANG CHỜ'),
      for (final inv in _invites)
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${inv['caregiver_name'] ?? ''} mời bạn vào nhóm gia đình',
                style: serif(14.5, weight: FontWeight.w600)),
            Text('${inv['caregiver_email'] ?? ''}', style: serif(12, color: T.n600)),
            const SizedBox(height: 6),
            Text('Chấp nhận thì người này sẽ xem, thêm và sửa được thuốc của bạn, và thấy cảnh báo khi thuốc xung đột với dị ứng hay bệnh nền của bạn.',
                style: serif(12.5, color: T.n800, height: 1.45)),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: SecondaryButton('Từ chối', onTap: () => _decline(inv))),
              const SizedBox(width: 10),
              Expanded(
                  child: PrimaryButton('Chấp nhận',
                      onTap: () => Navigator.of(context).pushNamed('/join/${inv['token']}'))),
            ]),
          ]),
        ),
      const SizedBox(height: 16),
    ]);
  }
}

// 12 · Mời vào nhóm bằng link / QR / email (UC-21), thu hồi ở UC-22.
class S12 extends StatefulWidget {
  const S12({super.key});
  @override
  State<S12> createState() => _S12State();
}

class _S12State extends State<S12> with FamilyRefresh<S12> {
  FamilyContext? _inviteContext;
  int _inviteRead = 0;
  @override
  void familyChanged() {
    if (profileLive) {
      setState(() { _inviteContext = null; _future = _loadOrCreateInvite(); });
      _future!.then((_) => _loadEmailInvites(), onError: (_) {});
    }
  }
  // Nhịp 5 giây: mã mời vẫn còn hạn, chỉ đọc lại danh sách lời mời email (không dựng lại QR, không nháy).
  @override
  void familyPolled() {
    if (profileLive) _loadEmailInvites();
  }
  Future<FamilyInvitesModel>? _future;
  final _email = TextEditingController();
  Timer? _poll;
  bool _sending = false;
  bool _revoking = false;
  List<FamilyInvitesModel> _emailInvites = const [];

  /// Pending email invites of this group, each with its own "Thu hồi" (C1.6).
  Future<void> _loadEmailInvites() async {
    try {
      final rows = await loadSentEmailInvites(groupId: _inviteContext?.id);
      if (mounted) setState(() => _emailInvites = rows);
    } catch (_) {
      // ponytail: hide the block on a load error; S12 still works and reopening reloads.
    }
  }

  Future<void> _revoke(FamilyInvitesModel invite, {bool leave = false}) async {
    if (_revoking) return;
    setState(() => _revoking = true);
    try {
      await revokeInvite(invite.id);
      toast('Đã thu hồi lời mời.');
      if (leave) {
        if (mounted) go(context, 's11');
      } else {
        await _loadEmailInvites();
      }
    } catch (e) {
      toast(authErrorText(e), error: true);
      _loadEmailInvites();
    } finally {
      if (mounted) setState(() => _revoking = false);
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _email.dispose();
    super.dispose();
  }

  // Huy 13/11: đọc lại máy chủ mỗi 5 giây khi màn đang mở — số thành viên và lời mời email cập nhật êm, không
  // dựng lại mã QR / liên kết.
  Future<void> _quietRefresh() async {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    try {
      resetFamilyContext();
      final group = await loadFamilyContext();
      if (mounted && group != null) setState(() => _inviteContext = group);
      await _loadEmailInvites();
    } catch (_) {
      // Giữ nội dung đang có.
    }
  }

  Future<void> _copyLink(String link) async {
    await Clipboard.setData(ClipboardData(text: link));
    toast('Đã sao chép liên kết mời.');
  }

  Future<void> _share(BuildContext buttonContext, String token, String link) async {
    final box = buttonContext.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(ShareParams(
      sharePositionOrigin: box != null && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null,
      subject: 'Lời mời vào nhóm gia đình DrFamilyOi',
      text: 'Mời bạn vào nhóm gia đình "${_inviteContext?.name ?? 'của tôi'}" trên DrFamilyOi.\n'
          'Mở liên kết: $link\n'
          'Hoặc mở DrFamilyOi → Gia đình → "Tham gia bằng mã mời" và nhập mã: $token',
    ));
  }

  Future<void> _inviteByEmail() async {
    if (_sending) return;
    final email = _email.text.trim();
    if (!email.contains('@')) return toast('Nhập email của người cần mời.', error: true);
    setState(() => _sending = true);
    try {
      await inviteByEmail(email);
      if (!mounted) return;
      _email.clear();
      toast('Đã gửi lời mời tới $email. Họ sẽ nhận thông báo và chấp nhận trong tab Gia đình.');
      _loadEmailInvites();
    } catch (e) {
      toast(authErrorText(e), error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  void initState() {
    super.initState();
    if (profileLive) {
      _future = _loadOrCreateInvite();
      _future!.then((_) => _loadEmailInvites(), onError: (_) {});
      _poll = Timer.periodic(const Duration(seconds: 5), (_) => _quietRefresh());
    }
  }

  Future<FamilyInvitesModel> _loadOrCreateInvite() async {
    final read = ++_inviteRead;
    final account = familyAccountId;
    final group = await loadFamilyContext();
    if (group == null || !group.canManage) throw Exception(inviteForbiddenText);
    if (read == _inviteRead) _inviteContext = group;
    if (group.full) throw const PostgrestException(message: 'GROUP_FULL');
    final active = await getActiveInvite(groupId: group.id);
    final invite = active ?? await createInvite();
    ensureFamilyAccount(account);
    if (read == _inviteRead) _inviteContext = group;
    return invite;
  }

  @override
  Widget build(BuildContext context) {
    if (profileLive) {
      return FutureBuilder<FamilyInvitesModel>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Screen(
              masthead: Masthead(kicker: '', title: 'Mời thành viên', back: true),
              body: Center(child: CircularProgressIndicator(color: T.green)),
            );
          }
          if (snap.hasError) {
            return Screen(
              masthead: const Masthead(kicker: '', title: 'Mời thành viên', back: true),
              body: Column(children: [
                if (_inviteContext != null)
                  Text('${_inviteContext!.memberCount}/${_inviteContext!.capacity} thành viên'),
                Text(authErrorText(snap.error!)),
                SecondaryButton('Tải lại', onTap: familyChanged),
              ]),
            );
          }
          final invite = snap.data!;
          final link = inviteUrl(invite.token);
          return _body(context, invite.token, link, expiry: invite.expiresAt);
        }
      );
    }

    return _body(context, 'DFOI-AD10482', inviteUrl('DFOI-AD10482'));
  }

  Future<void> _confirmRevokeCode() async {
    final pending = _future;
    final confirm = await showClinicalConfirmation(
      context,
      ClinicalConfirmation(
        title: 'Thu hồi mã mời?',
        message: 'Mã QR, mã nhập tay và liên kết hiện tại sẽ hết hiệu lực. Lời mời qua email được quản lý riêng.',
        confirmLabel: 'Thu hồi mã',
        destructive: true,
      ),
    );
    if (confirm != true || !mounted || pending != _future) return;
    if (!profileLive) return go(context, 's11');
    try {
      final invite = await pending;
      if (mounted && invite != null) await _revoke(invite, leave: true);
    } catch (e) {
      if (mounted) toast(authErrorText(e), error: true);
    }
  }

  Widget _body(BuildContext context, String token, String link, {DateTime? expiry}) {
    final group = _inviteContext;
    final expired = expiry != null && !expiry.isAfter(DateTime.now());
    final detail = serif(13, color: T.n700, height: 1.45);
    return Screen(
      masthead: Masthead(
        kicker: '',
        title: 'Mời thành viên',
        back: true,
        onBack: () => Navigator.of(context).canPop() ? back(context) : go(context, 's11'),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClinicalSpotlight(
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(group?.name ?? 'Gia đình của tôi', style: serif(19, weight: FontWeight.w700, height: 1.3)),
                  const SizedBox(height: 6),
                  Text('${group?.memberCount ?? 1} / ${group?.capacity ?? 6} thành viên', style: detail),
                  Text('Tính cả chủ nhóm', style: detail),
                ]),
              ),
              const SizedBox(width: 12),
              const ClinicalIllustration(ClinicalArt.familyInvite, size: 88),
            ]),
          ),
          const SectionLabel('Chia sẻ lời mời'),
          ShellCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Mã mời', style: detail),
              const SizedBox(height: 4),
              SelectableText(token, style: serif(20, weight: FontWeight.w700)),
              const SizedBox(height: 6),
              if (expiry != null)
                Text(expired ? 'Mã mời đã hết hạn' : 'Hết hạn lúc ${_hhmmDdmm(expiry)}', style: detail),
              const SizedBox(height: 12),
              if (expired)
                PrimaryButton('Tạo mã mới', onTap: familyChanged)
              else ...[
                Builder(
                  builder: (buttonContext) => PrimaryButton(
                    'Chia sẻ liên kết',
                    key: const ValueKey('s12-share'),
                    icon: PhosphorIconsRegular.shareNetwork,
                    onTap: () => _share(buttonContext, token, link),
                  ),
                ),
                const SizedBox(height: 8),
                SecondaryButton(
                  'Sao chép liên kết',
                  key: const ValueKey('s12-copy-link'),
                  icon: PhosphorIconsRegular.copy,
                  onTap: () => _copyLink(link),
                ),
                const SizedBox(height: 8),
                const Divider(height: 1, color: T.n200),
                ExpansionTile(
                  key: const PageStorageKey('s12-qr'),
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 4),
                  shape: const Border(),
                  collapsedShape: const Border(),
                  leading: const Icon(PhosphorIconsRegular.qrCode, size: 20, color: T.green),
                  title: Text('Quét mã QR', style: serif(15, weight: FontWeight.w600)),
                  children: [
                    Text('Mở camera trên máy người nhận để quét.', textAlign: TextAlign.center, style: detail),
                    const SizedBox(height: 8),
                    Semantics(
                      label: 'Mã QR mời thành viên',
                      image: true,
                      child: QrImageView(data: link, version: QrVersions.auto, size: 178, gapless: false),
                    ),
                  ],
                ),
              ],
            ]),
          ),
          if (profileLive) ...[
            const SectionLabel('Mời bằng email'),
            ShellCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                TextField(
                  controller: _email,
                  enabled: !_sending,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _inviteByEmail(),
                  style: serif(15),
                  decoration: const InputDecoration(
                    labelText: 'Email người nhận',
                    hintText: 'Email tài khoản DrFamilyOi',
                  ),
                ),
                const SizedBox(height: 12),
                SecondaryButton(
                  _sending ? 'Đang gửi…' : 'Gửi lời mời',
                  icon: PhosphorIconsRegular.paperPlaneRight,
                  onTap: _sending ? null : _inviteByEmail,
                ),
              ]),
            ),
            if (_emailInvites.isNotEmpty) ...[
              const SectionLabel('Lời mời đang chờ'),
              ShellCard(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(children: [
                  for (final (i, inv) in _emailInvites.indexed) ...[
                    if (i > 0) const Divider(height: 1, color: T.n200),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text(sentInviteEmails[inv.id] ?? 'Lời mời qua email',
                            style: serif(15, weight: FontWeight.w600)),
                        if (inv.createdAt != null) Text('Đã gửi lúc ${_hhmmDdmm(inv.createdAt)}', style: detail),
                        Text('Hết hạn lúc ${_hhmmDdmm(inv.expiresAt)}', style: detail),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: TextButton(
                            style: TextButton.styleFrom(foregroundColor: T.red),
                            onPressed: _revoking ? null : () => _revoke(inv),
                            child: const Text('Thu hồi lời mời'),
                          ),
                        ),
                      ]),
                    ),
                  ],
                ]),
              ),
            ],
          ],
          const SizedBox(height: 16),
          Text('Người nhận cần chấp nhận lời mời để vào nhóm. Lời mời không giữ chỗ.',
              style: detail),
          if (!expired)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                style: TextButton.styleFrom(foregroundColor: T.red),
                onPressed: _revoking ? null : _confirmRevokeCode,
                child: const Text('Thu hồi mã mời'),
              ),
            ),
        ],
      ),
    );
  }
}

/// Local "HH:mm dd/MM"; empty when unknown.
String _hhmmDdmm(DateTime? t) {
  if (t == null) return '';
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.hour)}:${two(l.minute)} ${two(l.day)}/${two(l.month)}';
}

/// "2026-10-21" → "21/10".
String _ddmm(String date) => date.length >= 10 ? '${date.substring(8, 10)}/${date.substring(5, 7)}' : date;

// 13 · Tuân thủ của thành viên (UC-27) — tỉ lệ, xu hướng, đúng giờ / trễ / bỏ / bỏ qua.
// DFOI-311: mở kèm {'id', 'name'} (từ S16/S11) thì đọc get_member_adherence; không kèm thì số mẫu.
class S13 extends StatefulWidget {
  const S13({super.key, this.loadAdherence, this.loadMeds, this.loadOwners});

  /// Chỉ test truyền vào; app đọc [loadMemberAdherence].
  final Future<Map<String, dynamic>> Function(String memberId, int days)? loadAdherence;

  /// Chỉ test truyền vào; app đọc thuốc của thành viên và quyền sửa của người đang xem.
  final Future<List<Map<String, dynamic>>> Function(String memberId)? loadMeds;
  final Future<List<MedicationOwner>> Function()? loadOwners;

  @override
  State<S13> createState() => _S13State();
}

class _S13State extends State<S13> {
  int period = 1; // 0 = 7 ngày, 1 = 30 ngày, 2 = 90 ngày
  Map? _member; // {'id', 'name', 'avatarUrl' (optional)}
  Map<String, dynamic>? _live;
  bool _failed = false;
  List<Map<String, dynamic>>? _meds;
  bool _medsFailed = false;
  bool _canEdit = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final args = ModalRoute.of(context)?.settings.arguments;
    if (_member == null && args is Map && args['id'] != null) {
      _member = args;
      _load();
      _loadMeds();
    }
  }

  Future<void> _loadMeds() async {
    final id = '${_member!['id']}';
    try {
      final meds = await (widget.loadMeds ?? (m) => MedicationTasks.fetchMedications(patientId: m))(id);
      final owners = await (widget.loadOwners ?? loadEditableMembers)();
      if (!mounted) return;
      setState(() {
        _meds = meds;
        _medsFailed = false;
        _canEdit = owners.any((o) => o.id == id);
      });
    } catch (_) {
      if (mounted) setState(() => _medsFailed = true);
    }
  }

  /// S19 của thành viên: [med] null = thêm thuốc mới, không thì sửa thuốc đó.
  Future<void> _openMed([Map<String, dynamic>? med]) async {
    await Navigator.of(context).pushNamed('s19', arguments: <String, dynamic>{
      ...?med,
      'patient_id': '${_member!['id']}',
      'patient_name': '${_member!['name']}',
      if (_member!['avatarUrl'] case final String url) 'patient_avatar_url': url,
      if (_member!['relationship'] case final String relation) 'patient_relationship': relation,
    });
    if (mounted) _loadMeds();
  }

  static String _shortTime(Object? value) =>
      (value?.toString() ?? '').trim().split(':').take(2).join(':');

  Widget _medicineRow(Map<String, dynamic> medicine) {
    final name = (medicine['name']?.toString() ?? '').trim();
    final amount = (medicine['dosage_per_time']?.toString() ?? '').trim();
    final times = [
      for (final time in medicine['alarm_times'] as List? ?? const [])
        if (_shortTime(time) case final label when label.isNotEmpty) label,
    ];
    return InkWell(
      onTap: _canEdit ? () => _openMed(medicine) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      if (amount.isNotEmpty) amount,
                      name.isEmpty ? 'Thuốc' : name,
                    ].join(' '),
                    style: serif(16, weight: FontWeight.w600, height: 1.35),
                  ),
                  if (times.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const ExcludeSemantics(
                          child: Icon(
                            PhosphorIconsRegular.clock,
                            size: 16,
                            color: T.n700,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            times.join(', '),
                            style: serif(14, color: T.n700, height: 1.35),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (_canEdit) ...[
              const SizedBox(width: 8),
              const ExcludeSemantics(
                child: Icon(
                  PhosphorIconsRegular.caretRight,
                  size: 17,
                  color: T.n700,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _recentDoses(List<dynamic> recent) {
    final byDay = <String, List<Map>>{};
    for (final row in recent.whereType<Map>()) {
      final date = row['scheduled_date']?.toString() ?? '';
      byDay.putIfAbsent(date, () => []).add(row);
    }

    if (byDay.isEmpty) {
      return ShellCard(
        child: Text(
          'Không có liều bỏ lỡ trong kỳ này.',
          style: serif(14, color: T.n700),
        ),
      );
    }

    return ShellCard(
      key: const ValueKey('member-recent-doses'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, day) in byDay.entries.indexed) ...[
            if (index > 0) const Divider(height: 1, color: T.n200),
            Padding(
              padding: const EdgeInsets.only(top: 9, bottom: 2),
              child: Semantics(
                header: true,
                child: Text(
                  day.key.isEmpty ? 'Chưa rõ ngày' : _ddmm(day.key),
                  style: serif(13, color: T.n700, weight: FontWeight.w600),
                ),
              ),
            ),
            for (final (rowIndex, dose) in day.value.indexed) ...[
              if (rowIndex > 0) const Divider(height: 1, color: T.n200),
              _recentDose(dose),
            ],
          ],
        ],
      ),
    );
  }

  Widget _recentDose(Map dose) {
    final name = (dose['drug_name']?.toString() ?? '').trim();
    final time = _shortTime(dose['scheduled_time']);
    final skipped = dose['status'] == 'SKIPPED';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Semantics(
            label: skipped ? null : 'Chưa ghi nhận đã uống',
            excludeSemantics: true,
            child: ClinicalGlyph(
              skipped
                  ? PhosphorIconsRegular.minusCircle
                  : PhosphorIconsRegular.clockCountdown,
              tint: skipped ? T.surface : T.redTint,
              ink: skipped ? T.n700 : T.redDeep,
              size: 32,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? 'Thuốc' : name,
                  style: serif(16, weight: FontWeight.w600, height: 1.35),
                ),
                if (time.isNotEmpty || skipped) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 3,
                    children: [
                      if (time.isNotEmpty)
                        Text(time, style: serif(13, color: T.n700)),
                      if (skipped)
                        Text(
                          'Đã bỏ qua',
                          style: serif(
                            13,
                            color: T.n700,
                            weight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _medsSection(String name) => [
    const SectionLabel('Thuốc đang dùng'),
    if (_medsFailed)
      Panel(
        bg: T.redTint,
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Chưa tải được thuốc của $name.',
                style: serif(15, color: T.redDeep),
              ),
            ),
            TextButton(onPressed: _loadMeds, child: const Text('Thử lại')),
          ],
        ),
      )
    else if (_meds == null)
      const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator(color: T.green)),
      )
    else if (_meds!.isEmpty)
      Panel(child: Text('$name chưa có thuốc nào.', style: serif(16)))
    else
      ShellCard(
        key: const ValueKey('member-active-medications'),
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (final (index, medicine) in _meds!.indexed) ...[
              if (index > 0)
                const Divider(
                  height: 1,
                  indent: 14,
                  endIndent: 14,
                  color: T.n200,
                ),
              _medicineRow(medicine),
            ],
          ],
        ),
      ),
    if (_canEdit) ...[
      const SizedBox(height: 12),
      SecondaryButton(
        'Thêm thuốc cho $name',
        icon: PhosphorIconsRegular.plus,
        onTap: _openMed,
      ),
    ],
  ];

  Future<void> _load() async {
    final days = const [7, 30, 90][period];
    // Gọi từ didChangeDependencies / ngay sau setState: lần build kế tiếp đã thấy trạng thái chờ.
    _live = null;
    _failed = false;
    try {
      final data = await (widget.loadAdherence ?? loadMemberAdherence)('${_member!['id']}', days);
      if (mounted && days == const [7, 30, 90][period]) setState(() => _live = data);
    } catch (_) {
      // Lỗi của kỳ cũ (đã đổi kỳ khác) không đè lên số của kỳ đang xem.
      if (mounted && days == const [7, 30, 90][period]) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final live = _live;
    final n = [for (final k in const ['on_time', 'late', 'missed', 'skipped']) (live?[k] as num?)?.toInt() ?? 0];
    final total = n.fold(0, (a, b) => a + b);
    final ratio = _member == null
        ? const [.91, .88, .84][period]
        : (live == null || total == 0 ? null : n[0] / total);
    final pct = ratio == null ? '—' : '${(ratio * 100).round()}%';
    final counts = _member == null
        ? [
            ['19', '2', '1', '0'],
            ['79', '6', '4', '1'],
            ['232', '19', '14', '5'],
          ][period]
        : [for (final v in n) live == null ? '—' : '$v'];
    // weekly_trend: % đúng giờ của 5 tuần, cũ → mới. RPC trả 0 cho tuần không có liều nên 0
    // (và lúc đang tải) tô xám, không phải đỏ; dưới 80% mới đỏ. (chiều cao cột, màu)
    final trend = _member == null
        ? const [(44.0, T.green), (58.0, T.green), (36.0, T.red), (64.0, T.green), (70.0, T.green)]
        : [
            for (final v in (live?['weekly_trend'] as List?) ?? const [0, 0, 0, 0, 0])
              (8 + (v as num) * 0.62, v == 0 ? T.n300 : (v < 80 ? T.red : T.green)),
          ];
    final recent = (live?['recent_missed'] as List?) ?? const [];
    final name = _member == null ? 'Trần Văn Hùng' : '${_member!['name']}';
    final days = const [7, 30, 90][period];
    Widget tile(String label, String value, Color fg, Color bg) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: serif(13, weight: FontWeight.w600, color: fg)),
              const SizedBox(height: 4),
              Text(value, style: serif(22, weight: FontWeight.w700, color: fg, height: 1.1)),
            ]),
          ),
        );
    return Screen(
      masthead: Masthead(kicker: '', title: name, back: true, onBack: () => back(context)),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShellCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                SizedBox(
                  width: 64,
                  height: 64,
                  child: Stack(alignment: Alignment.center, children: [
                    SizedBox.expand(
                      child: CircularProgressIndicator(
                        value: ratio ?? 0,
                        strokeWidth: 5,
                        color: (ratio ?? 1) < .8 ? T.red : T.green,
                        backgroundColor: T.n200,
                      ),
                    ),
                    Text(initials(name), style: serif(20, weight: FontWeight.w700)),
                  ]),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, style: serif(18, weight: FontWeight.w600)),
                    Text(_member == null ? 'Gia đình bà Lan' : 'Thành viên nhóm gia đình',
                        style: serif(14, color: T.n700)),
                  ]),
                ),
              ]),
              const Divider(height: 28),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(pct, style: serif(40, weight: FontWeight.w700, height: 1, spacing: -1)),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text('liều uống đúng giờ trong $days ngày', style: serif(15, color: T.n700)),
                  ),
                ),
              ]),
            ]),
          ),
          const SizedBox(height: 16),
          Segmented(const ['7 ngày', '30 ngày', '90 ngày'], selected: period, onTap: (i) {
            setState(() => period = i);
            if (_member != null) _load();
          }),
          if (_failed) ...[
            const SizedBox(height: 12),
            Panel(
              bg: T.redTint,
              child: Row(children: [
                Expanded(child: Text('Chưa tải được số liệu tuân thủ.', style: serif(15, color: T.redDeep))),
                TextButton(onPressed: () => setState(() { _load(); }), child: const Text('Thử lại')),
              ]),
            ),
          ],
          const SizedBox(height: 16),
          Row(children: [
            tile('Đúng giờ', counts[0], T.green, T.greenTint),
            const SizedBox(width: 8),
            tile('Uống trễ', counts[1], T.amber, T.amberTint),
            const SizedBox(width: 8),
            tile('Bỏ lỡ', counts[2], T.red, T.redTint),
            const SizedBox(width: 8),
            tile('Bỏ qua', counts[3], T.n700, T.shell),
          ]),
          const SizedBox(height: 16),
          ShellCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Xu hướng theo tuần', style: serif(18, weight: FontWeight.w600)),
              Text('Tỉ lệ uống đúng giờ của 5 tuần gần nhất', style: serif(14, color: T.n700)),
              const SizedBox(height: 12),
              SizedBox(
                height: 78 + MediaQuery.textScalerOf(context).scale(13) * 1.4,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final (i, (h, color)) in trend.indexed)
                      Expanded(
                        child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                          Container(
                            height: h.toDouble(),
                            margin: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
                          ),
                          const SizedBox(height: 6),
                          Text('T${i + 1}', style: serif(13, color: T.n700, height: 1.35)),
                        ]),
                      ),
                  ],
                ),
              ),
            ]),
          ),
          const SectionLabel('Liều bỏ lỡ gần đây'),
          if (_member == null)
            _recentDoses(const [
              {'drug_name': 'Insulin Mixtard', 'scheduled_time': '12:00', 'scheduled_date': '22/08'},
              {'drug_name': 'Metformin 500mg', 'scheduled_time': '19:00', 'scheduled_date': '18/08'},
            ])
          else if (live != null)
            _recentDoses(recent),
          if (_member != null) ..._medsSection(name),
          const SizedBox(height: 12),
          SecondaryButton('Xem cả nhà hôm nay', icon: PhosphorIconsRegular.usersThree, onTap: () => go(context, 's16')),
        ],
      ),
    );
  }
}

// 54 · Đăng ký làm dược sĩ (UC-15) — chứng chỉ + thông tin nhận tiền, chờ Admin duyệt (BR-14/15).
class S54 extends StatefulWidget {
  const S54({super.key});
  @override
  State<S54> createState() => _S54State();
}

class _S54State extends State<S54> {
  bool agree = false;

  @override
  Widget build(BuildContext context) {
    Widget upload(String title, String sub, dynamic icon, {bool done = false}) => HairlineRow(
          leading: PhosphorIcon(icon, size: 22, color: done ? T.green : T.n500),
          title: title,
          subtitle: sub,
          trailing: done
              ? const Tag('Đã tải lên')
              : PhosphorIcon(PhosphorIconsDuotone.uploadSimple, size: 20, color: T.green),
        );
    return Screen(
      masthead: Masthead(
          kicker: 'DƯỢC SĨ · UC-15', title: 'Đăng ký làm dược sĩ', back: true, onBack: () => go(context, 's07')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Panel(
            bg: T.greenTint,
            border: T.green,
            child: Text('Trong khi hồ sơ ở trạng thái Chờ duyệt, bạn vẫn là Người dùng và chưa dùng được các '
                'tính năng dược sĩ. Admin duyệt cả chứng chỉ hành nghề lẫn thông tin nhận tiền.',
                style: serif(12.5, color: T.n800, height: 1.45)),
          ),
          const SectionLabel('CHỨNG CHỈ HÀNH NGHỀ'),
          const InkRule(bottom: 4),
          upload('Chứng chỉ hành nghề dược', 'CCHN-2019-04412.pdf · 1.2 MB', PhosphorIconsDuotone.certificate,
              done: true),
          upload('Bằng cấp / văn bằng chuyên môn', 'Ảnh chụp rõ nét, JPG hoặc PNG', PhosphorIconsDuotone.graduationCap),
          const SizedBox(height: 14),
          const UnderlineField('Chuyên môn', 'Dược lâm sàng'),
          const SizedBox(height: 18),
          const UnderlineField('Số năm kinh nghiệm', '6'),
          const SectionLabel('THÔNG TIN NHẬN TIỀN'),
          const InkRule(bottom: 12),
          const UnderlineField('Ngân hàng', 'Vietcombank'),
          const SizedBox(height: 18),
          const UnderlineField('Số tài khoản', '0071 0004 12345'),
          const SizedBox(height: 18),
          const UnderlineField('Chủ tài khoản', 'NGUYEN THI LAN'),
          const SizedBox(height: 18),
          upload('Ảnh mã QR nhận tiền', 'qr-vietcombank.png · 320 KB', PhosphorIconsDuotone.qrCode, done: true),
          const SizedBox(height: 18),
          Panel(
            bg: T.greenTint,
            border: T.green,
            child: Text('Thù lao dược sĩ tính 500₫ cho mỗi phút kết nối trọn vẹn của cuộc gọi thoại/video. '
                'Phần giây lẻ và hoạt động nhắn tin không được tính. Admin chuyển khoản thủ công vào ngày 5 '
                'hằng tháng cho các cuộc gọi của tháng trước.',
                style: serif(12.5, color: T.n800, height: 1.45)),
          ),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: () => setState(() => agree = !agree),
            behavior: HitTestBehavior.opaque,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              PhosphorIcon(agree ? PhosphorIconsDuotone.checkSquare : PhosphorIconsDuotone.square,
                  size: 20, color: T.green),
              const SizedBox(width: 9),
              Expanded(
                  child: Text('Tôi cam kết thông tin và giấy tờ nộp lên là chính xác.',
                      style: serif(13, color: T.n800, height: 1.45))),
            ]),
          ),
          const SizedBox(height: 16),
          PrimaryButton('Gửi hồ sơ đăng ký',
              color: agree ? T.green : T.n400, onTap: agree ? () => go(context, 's07') : null),
          const SizedBox(height: 12),
          Text('Hồ sơ bị từ chối vẫn giữ nguyên tài khoản Người dùng và bạn sẽ nhận được thông báo lý do.',
              style: serif(11.5, color: T.n600, height: 1.45)),
        ],
      ),
    );
  }
}

// 99 · Tham gia nhóm bằng mã mời (Deep Link / Nhập tay) (UC-22)
class S99 extends StatefulWidget {
  final String? initialToken;
  const S99({super.key, this.initialToken});
  @override
  State<S99> createState() => _S99State();
}

class _S99State extends State<S99> {
  final _token = TextEditingController();
  bool _loading = false;
  String? _tokenErr;   // Lỗi inline dưới field mã mời
  String? _submitErr;  // Lỗi từ server (mã không tồn tại / hết hạn)
  String? _selectedRel;
  InvitePreview? _preview; // kết quả đã có, của mã [_previewToken]
  String? _previewToken;
  String? _previewFor; // mã đang hỏi; câu trả lời của mã khác tới muộn thì bỏ

  // Danh sách mối quan hệ có sẵn để chọn
  static const _relationships = [
    'Con trai',
    'Con gái',
    'Vợ',
    'Chồng',
    'Bố',
    'Mẹ',
    'Anh',
    'Chị',
    'Em',
    'Ông',
    'Bà',
    'Cháu',
    'Con dâu',
    'Con rể',
    'Khác',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.initialToken != null) {
      _token.text = widget.initialToken!;
      final t = inviteTokenFrom(widget.initialToken!);
      if (t != null) _loadPreview(t);
    }
    _token.addListener(_onTokenChanged);
    _checkMembership();
  }

  @override
  void dispose() {
    _token.removeListener(_onTokenChanged);
    _token.dispose();
    super.dispose();
  }

  /// Validate format realtime khi người dùng gõ
  void _onTokenChanged() {
    final t = _token.text.trim();
    if (t.isEmpty) {
      if (_tokenErr != null || _submitErr != null) setState(() { _tokenErr = null; _submitErr = null; });
      return;
    }
    final parsed = inviteTokenFrom(t);
    final valid = parsed != null;
    setState(() {
      _tokenErr = valid ? null : 'Mã mời không hợp lệ.';
      _submitErr = null; // Xoá lỗi server khi người dùng sửa input
      if (parsed != null && parsed == _previewToken && !_preview!.ok) {
        _submitErr = authErrorText(PostgrestException(message: _preview!.status));
      }
    });
    if (parsed != null) _loadPreview(parsed);
  }

  /// DFOI-421: tên nhóm + chủ nhóm cho mã đang nhập (link mời mở S99 với mã sẵn). Lỗi mạng
  /// hay chưa chạy 126 thì im lặng — "Tham gia" vẫn kiểm lại ở máy chủ.
  Future<void> _loadPreview(String token) async {
    if (!profileLive || token == _previewFor || token == _previewToken) return;
    _previewFor = token;
    try {
      final p = await previewInvite(token);
      if (!mounted || _previewFor != token) return;
      setState(() {
        _preview = p;
        _previewToken = token;
        // ??=: giữ câu cụ thể hơn của _checkMembership (đang là chủ nhóm).
        if (!p.ok) _submitErr ??= authErrorText(PostgrestException(message: p.status));
      });
    } catch (_) {
      // Lỗi thì lần gõ lại cùng mã hỏi lại.
    } finally {
      if (_previewFor == token) _previewFor = null;
    }
  }

  bool get _canSubmit =>
      _token.text.trim().isNotEmpty &&
      _selectedRel != null &&
      _tokenErr == null &&
      !_loading;

  void _checkMembership() async {
    if (!profileLive) return;
    try {
      final group = await loadFamilyContext();
      if (group != null && mounted) {
        setState(() => _submitErr = group.isHost
          ? 'Bạn đang là chủ nhóm. Hãy giải tán nhóm hiện tại trước khi tham gia nhóm mới.'
          : alreadyInGroupText);
      }
    } catch (_) {}
  }

  void _submit() async {
    if (!_canSubmit) return;
    final t = _token.text.trim();
    final r = _selectedRel!;

    final cleanToken = inviteTokenFrom(t);
    if (cleanToken == null) {
      setState(() => _tokenErr = 'Mã mời không hợp lệ.');
      return;
    }

    if (!profileLive) {
      goRoot(context, 's11');
      return;
    }

    setState(() { _loading = true; _submitErr = null; });
    try {
      await acceptInvite(cleanToken, r);
      if (mounted) goRoot(context, 's11');
    } catch (ex) {
      if (!mounted) return;
      setState(() => _submitErr = authErrorText(ex));
      if (ex is PostgrestException && ex.message == 'ALREADY_IN_GROUP') _checkMembership();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(kicker: 'THAM GIA · UC-22', title: 'Nhập mã mời', back: true, onBack: () => goRoot(context, 's11')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ClinicalPageIntro(
            title: 'Tham gia nhóm gia đình',
            description: 'Dùng mã mời hoặc liên kết do chủ nhóm gửi.',
            art: ClinicalArt.familyInvite,
          ),
          const SizedBox(height: 14),
          // migrations/043: vào nhóm là đồng ý cho chủ nhóm sửa thuốc — nói trước khi bấm.
          ShellCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Quyền của chủ nhóm', style: serif(14, weight: FontWeight.w700)),
                const SizedBox(height: 5),
                Text('Chủ nhóm có thể xem, thêm và sửa thuốc của bạn, đồng thời nhận cảnh báo xung đột với dị ứng hoặc bệnh nền.',
                    style: serif(14, color: T.n700, height: 1.45)),
              ],
            ),
          ),
          const SizedBox(height: 22),
          if (_preview?.ok == true && _previewToken == inviteTokenFrom(_token.text)) ...[
            ShellCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Lời mời vào nhóm "${_preview!.groupName}"', style: serif(17, weight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text('Chủ nhóm: ${_preview!.hostName}',
                    style: serif(14, color: T.n700)),
                const SizedBox(height: 4),
                Text('${_preview!.memberCount}/${_preview!.capacity} thành viên',
                    style: serif(14, color: T.n700)),
              ]),
            ),
            const SizedBox(height: 16),
          ],
          // --- Field mã mời với inline validation ---
          // Fu 18/11: no in-app QR scan here. A QR from S12 opens S99 through the phone camera
          // (invite link, DFOI-421) with the code already filled in.
          TextField(
            controller: _token,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
              labelText: 'Mã mời',
              hintText: 'DFOI-XXXXXXXXXX',
              border: const OutlineInputBorder(),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              // Hiện lỗi format ngay bên dưới field
              errorText: _tokenErr,
              errorStyle: serif(12, color: T.red),
            ),
          ),
          const SizedBox(height: 16),
          // --- Dropdown mối quan hệ ---
          DropdownButtonFormField<String>(
            isExpanded: true,
            value: _selectedRel,
            decoration: const InputDecoration(
              labelText: 'Mối quan hệ của bạn với chủ nhóm',
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
            items: _relationships.map((r) => DropdownMenuItem(value: r, child: Text(r))).toList(),
            onChanged: (v) => setState(() => _selectedRel = v),
          ),
          // --- Lỗi server (mã không tồn tại / hết hạn) hiển thị inline giống auth error ---
          if (_submitErr != null) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: PhosphorIcon(PhosphorIconsDuotone.warningCircle, color: T.red, size: 16),
                ),
                const SizedBox(width: 6),
                Expanded(child: Text(_submitErr!, style: serif(12.5, color: T.red, height: 1.4))),
              ],
            ),
          ],
          const SizedBox(height: 24),
          // --- Nút Tham gia: mờ khi chưa nhập đủ ---
          _loading
            ? const Center(child: CircularProgressIndicator(color: T.green))
            : PrimaryButton('Tham gia',
                color: _canSubmit ? T.green : T.n400,
                onTap: _canSubmit ? _submit : null),
        ],
      ),
    );
  }
}

class QRScannerScreen extends StatefulWidget {
  const QRScannerScreen({super.key, this.scannerForTest});

  /// Tests only: replaces the camera view; call `onCode` to simulate a detection.
  final Widget Function(void Function(String code) onCode)? scannerForTest;

  @override
  State<QRScannerScreen> createState() => _QRScannerScreenState();
}

class _QRScannerScreenState extends State<QRScannerScreen> {
  // noDuplicates: the camera reports the same code once, not every ~250 ms.
  late final MobileScannerController? _camera = widget.scannerForTest == null
      ? MobileScannerController(detectionSpeed: DetectionSpeed.noDuplicates)
      : null;
  MobileScannerController get _controller => _camera!;
  bool _done = false;

  @override
  void dispose() {
    _camera?.dispose();
    super.dispose();
  }

  DateTime? _lastRejected;

  /// Pops exactly once, with the invite code only (`DFOI-XXXXXXXXXX`), never the
  /// scanned link. `mounted` stays true during the exit transition and
  /// Navigator.pop always removes the top route, so a second detection used to
  /// pop S99 as well and drop the invitee on S11 (C1.3).
  /// A QR that is not a DrFamilyOi invite keeps the camera open with a hint.
  void _finish(String value) {
    if (_done || !mounted) return;
    final token = inviteTokenFrom(value);
    if (token == null) {
      _rejectCode();
      return;
    }
    _done = true;
    _camera?.stop().ignore();
    Navigator.of(context).pop(token);
  }

  void _rejectCode() {
    final now = DateTime.now();
    if (_lastRejected != null && now.difference(_lastRejected!) < const Duration(seconds: 3)) return;
    _lastRejected = now;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
          content: Text('Mã QR này không phải lời mời vào nhóm DrFamilyOi.'), backgroundColor: T.red));
  }

  /// Every text a barcode carries: ML Kit may put a link in `url` or `displayValue` only.
  static Iterable<String> _values(Barcode b) =>
      [b.rawValue, b.displayValue, b.url?.url].whereType<String>().where((v) => v.trim().isNotEmpty);

  void _detected(BarcodeCapture capture) {
    final values = capture.barcodes.expand(_values).toList();
    if (values.isEmpty) return;
    _finish(values.firstWhere((v) => inviteTokenFrom(v) != null, orElse: () => values.first));
  }

  Future<void> _scanFromGallery() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(source: ImageSource.gallery);
    if (file == null) return;

    final barcodeCapture = await _controller.analyzeImage(file.path);
    if (barcodeCapture != null && barcodeCapture.barcodes.isNotEmpty) {
      _detected(barcodeCapture);
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Không tìm thấy mã QR trong ảnh này.'), backgroundColor: T.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Quét mã QR', style: serif(18, weight: FontWeight.w600, color: T.ink)),
        backgroundColor: Colors.white,
        iconTheme: const IconThemeData(color: T.ink),
        elevation: 1,
        actions: [
          IconButton(
            icon: const PhosphorIcon(PhosphorIconsDuotone.image, color: T.green),
            onPressed: _scanFromGallery,
            tooltip: 'Chọn ảnh từ thư viện',
          ),
        ],
      ),
      body: widget.scannerForTest?.call(_finish) ?? MobileScanner(
        controller: _controller,
        onDetect: _detected,
      ),
    );
  }
}
