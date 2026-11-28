import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../core/network/page_connection.dart';
import '../../features/consultation/consultation_account_scope.dart';
import '../../features/consultation/consultation_models.dart';
import '../../features/consultation/consultation_profile_models.dart';
import '../../features/consultation/consultation_repository.dart';
import '../../features/consultation/consultation_runtime.dart';
import '../../prototype/design.dart';
import '../../features/subscription/subscription_api.dart' show vnd;
import '../../features/profile/profile_service.dart' show initials;
import '../../widgets/modal_sheet_drag_handle.dart';

String pharmacistInitials(String name) =>
    initials(name.replaceFirst(RegExp(r'^DS\.?\s*', caseSensitive: false), ''));

Future<bool?> showCustomerPharmacistProfile(
  BuildContext context,
  String pharmacistId, {
  ConsultationProfileRepository? repository,
  bool canBook = false,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  showDragHandle: false,
  useSafeArea: true,
  backgroundColor: T.ground,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (_) => SizedBox(
    height: MediaQuery.sizeOf(context).height * .9,
    child: CustomerPharmacistProfile(
      pharmacistId: pharmacistId,
      canBook: canBook,
      repository: repository ?? consultationRepository,
    ),
  ),
);

class CustomerPharmacistProfile extends StatefulWidget {
  final String pharmacistId;
  final ConsultationProfileRepository repository;
  final bool canBook;
  const CustomerPharmacistProfile({
    super.key,
    required this.pharmacistId,
    required this.repository,
    this.canBook = false,
  });
  @override
  State<CustomerPharmacistProfile> createState() => _ProfileState();
}

class _ProfileState extends State<CustomerPharmacistProfile>
    with ConsultationAccountScope<CustomerPharmacistProfile> {
  @override
  String? get currentAccountId => widget.repository.accountId;
  PublicPharmacistProfile? _profile;
  final List<PublicPharmacistReview> _reviews = [];
  int? _next;
  int _generation = 0;
  bool _loading = true, _more = false;
  String? _error, _moreError;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void accountChanged() {
    _generation++;
    setState(() {
      _profile = null;
      _reviews.clear();
      _next = null;
      _loading = false;
      _more = false;
      _error = 'Phiên đăng nhập đã thay đổi. Đóng hồ sơ và mở lại.';
    });
  }

  Future<void> _load({bool more = false}) async {
    if (more && (_more || _loading || _next == null)) return;
    final ticket = accountTicket, generation = ++_generation;
    final offset = more ? _next! : 0;
    setState(() {
      if (more) {
        _more = true;
        _moreError = null;
      } else {
        _loading = true;
        _error = null;
      }
    });
    try {
      final data = await widget.repository.profile(
        widget.pharmacistId,
        offset: offset,
      );
      if (!ownsTicket(ticket) || generation != _generation) return;
      if (data.id != widget.pharmacistId) {
        throw const ConsultationFailure(502, 4008);
      }
      setState(() {
        _profile = data;
        if (!more) _reviews.clear();
        _reviews.addAll(data.reviews);
        _next = data.nextOffset;
      });
    } catch (e) {
      if (!ownsTicket(ticket) || generation != _generation) return;
      setState(() {
        final text = e is ConsultationFailure && e.status == 404
            ? 'Hồ sơ dược sĩ hiện không khả dụng.'
            : 'Không thể kết nối máy chủ. Kiểm tra Internet và thử lại.';
        if (more) {
          _moreError = text;
        } else {
          _profile = null;
          _reviews.clear();
          _error = text;
        }
      });
    } finally {
      if (ownsTicket(ticket) && generation == _generation) {
        setState(() {
          _loading = false;
          _more = false;
        });
      }
    }
  }

  Widget _section(String text) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 12),
    child: Text(text, style: serif(18, weight: FontWeight.w600)),
  );
  Widget _stars(int value) => Semantics(
    label: '$value trên 5 sao',
    child: ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 5; i++)
            Padding(
              padding: const EdgeInsets.only(right: 3),
              child: PhosphorIcon(
                i < value ? PhosphorIconsFill.star : PhosphorIconsDuotone.star,
                size: 18,
                color: T.green,
              ),
            ),
        ],
      ),
    ),
  );
  Widget _line(String title, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: serif(12, color: T.n600)),
        const SizedBox(height: 4),
        Text(value, style: serif(15)),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => Column(
    children: [
      ModalSheetDragHandle(
        key: const ValueKey('profile-sheet-drag-handle'),
        color: T.n400,
        onDismiss: () => Navigator.of(context).maybePop(),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 8, 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Hồ sơ dược sĩ',
                style: serif(22, weight: FontWeight.w600),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              style: TextButton.styleFrom(foregroundColor: T.green),
              child: Text('Đóng', style: serif(14, color: T.green)),
            ),
          ],
        ),
      ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: () => _load(),
          color: T.green,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              if (_loading)
                _skeleton()
              else if (_error != null)
                ConnectionRetry(
                  message: _error!,
                  retryKey: const ValueKey('profile-retry'),
                  onRetry: _load,
                )
              else if (_profile != null)
                ..._content(_profile!),
            ],
          ),
        ),
      ),
      if (widget.canBook && _profile != null && !_loading && _error == null)
        SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 12),
          child: PrimaryButton(
            'Đặt lịch',
            key: const ValueKey('profile-book'),
            icon: PhosphorIconsRegular.calendarBlank,
            onTap: () => Navigator.of(context).pop(true),
          ),
        ),
    ],
  );
  Widget _metric(String value, String label) => Column(children: [
    Text(value, textAlign: TextAlign.center, style: serif(22, weight: FontWeight.w700)),
    Text(label, textAlign: TextAlign.center, style: serif(12, color: T.n700)),
  ]);

  List<Widget> _content(PublicPharmacistProfile p) {
    return [
      Stack(
        children: [
          Positioned.fill(
            bottom: 112,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(T.dialogRadius),
              child: const ClinicalBackdrop(dark: true, child: SizedBox.expand()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 108),
            child: ShellCard(
              radius: 22,
              padding: const EdgeInsets.fromLTRB(16, 86, 16, 16),
              child: Column(children: [
                Text(p.name, textAlign: TextAlign.center,
                    style: serif(23, weight: FontWeight.w700, height: 1.25)),
                if (p.specialties.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(p.specialties.join(', '), textAlign: TextAlign.center,
                      style: serif(14, color: T.n700)),
                ],
                const SizedBox(height: 10),
                Tag(p.onDuty ? 'Đang trực' : 'Ngoài ca',
                    bg: p.onDuty ? T.greenTint : T.ground, fg: p.onDuty ? T.greenHover : T.n700),
                const SizedBox(height: 12),
                Text('Dược sĩ đã được phê duyệt',
                    textAlign: TextAlign.center, style: serif(13, color: T.greenHover)),
                const Divider(height: 24, color: T.n200),
                Row(children: [
                  Expanded(child: _metric(p.ratingCount == 0 ? '—' : p.rating.toStringAsFixed(1), 'Điểm / 5')),
                  Expanded(child: _metric('${p.ratingCount}', 'Đánh giá')),
                ]),
              ]),
            ),
          ),
          Positioned(
            top: 22,
            left: 0,
            right: 0,
            child: Center(
              child: DecoratedBox(
                decoration: const BoxDecoration(shape: BoxShape.circle, color: T.shell),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Avatar(pharmacistInitials(p.name), size: 148, url: p.avatarUrl),
                ),
              ),
            ),
          ),
        ],
      ),
      _section('Giới thiệu'),
      Text(
        p.bio?.trim().isNotEmpty == true
            ? p.bio!
            : 'Dược sĩ chưa cập nhật phần giới thiệu.',
        style: serif(15, height: 1.5),
      ),
      _section('Thông tin nghề nghiệp'),
      ShellCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _line(
            'KINH NGHIỆM',
            p.yearsExperience == null
                ? 'Chưa cập nhật'
                : p.yearsExperience == 0
                ? 'Dưới 1 năm'
                : '${p.yearsExperience} năm',
          ),
          _line(
            'NHÀ THUỐC',
            p.pharmacyName ?? p.workplace ?? 'Chưa cập nhật',
          ),
          _line('ĐỊA CHỈ', p.pharmacyAddress ?? 'Chưa cập nhật'),
          if (p.fee case final fee?)
            _line('PHÍ TƯ VẤN', fee.feeVnd == 0 ? 'Miễn phí' : '${vnd(fee.feeVnd)} / phiên'),
          _line(
            'NGÔN NGỮ',
            p.languages.isEmpty ? 'Chưa cập nhật' : p.languages.join(', '),
          ),
      ])),
      _section('Đánh giá từ khách hàng'),
      if (p.ratingCount == 0)
        Text(
          'Chưa có đánh giá. Các đánh giá sẽ hiển thị sau khi khách hàng hoàn tất tư vấn.',
          style: serif(14, color: T.n700, height: 1.5),
        )
      else ...[
        for (var star = 5; star >= 1; star--)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 42,
                  child: Row(
                    children: [
                      Text('$star', style: serif(13, color: T.green)),
                      const SizedBox(width: 3),
                      const PhosphorIcon(
                        PhosphorIconsFill.star,
                        size: 12,
                        color: T.green,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: LinearProgressIndicator(
                    value: (p.histogram['$star'] ?? 0) / p.ratingCount,
                    minHeight: 6,
                    color: T.green,
                    backgroundColor: T.n300,
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 40,
                  child: Text(
                    '${p.histogram['$star'] ?? 0}',
                    textAlign: TextAlign.right,
                    style: serif(13),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        for (final r in _reviews)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: T.n300),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Avatar('', size: 32),
                    const SizedBox(width: 10),
                    Expanded(child: Text(
                      'Khách hàng ẩn danh',
                      style: serif(14, weight: FontWeight.w600),
                    )),
                  ],
                ),
                const SizedBox(height: 6),
                _stars(r.rating.clamp(1, 5)),
                if (r.feedback?.trim().isNotEmpty == true) ...[
                  const SizedBox(height: 8),
                  Text(r.feedback!, style: serif(15, height: 1.5)),
                ],
                if (r.ratedAt != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    DateFormat('dd/MM/yyyy').format(r.ratedAt!.toLocal()),
                    style: serif(12, color: T.n600),
                  ),
                ],
              ],
            ),
          ),
        if (_moreError != null)
          Text(_moreError!, style: serif(13, color: T.red)),
        if (_more)
          _reviewSkeleton()
        else if (_next != null)
          TextButton(
            key: const ValueKey('profile-more'),
            onPressed: () => _load(more: true),
            child: Text(
              _moreError == null ? 'Xem thêm đánh giá' : 'Thử lại đánh giá',
            ),
          ),
      ],
    ];
  }

  Widget _block(double width, double height, {bool circle = false}) =>
      Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: T.n300,
          borderRadius: BorderRadius.circular(circle ? height / 2 : 3),
        ),
      );
  Widget _reviewSkeleton() => Column(
    children: [
      for (var i = 0; i < 2; i++)
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _block(150, 14),
              const SizedBox(height: 10),
              _block(100, 14),
              const SizedBox(height: 12),
              _block(double.infinity, 36),
            ],
          ),
        ),
    ],
  );
  Widget _skeleton() => Semantics(
    key: const ValueKey('profile-loading'),
    label: 'Đang tải hồ sơ dược sĩ',
    child: ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(child: _block(72, 72, circle: true)),
          const SizedBox(height: 14),
          Center(child: _block(220, 24)),
          const SizedBox(height: 12),
          Center(child: _block(90, 20)),
          const SizedBox(height: 20),
          _block(double.infinity, 92),
          for (var i = 0; i < 3; i++) ...[
            const SizedBox(height: 24),
            _block(120, 16),
            const SizedBox(height: 12),
            _block(double.infinity, i == 0 ? 64 : 38),
          ],
          const SizedBox(height: 24),
          _reviewSkeleton(),
        ],
      ),
    ),
  );
}
