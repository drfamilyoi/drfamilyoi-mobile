// S67 · Sổ địa chỉ (DFOI-479): danh sách, thêm, sửa, xoá, đặt mặc định — ở "Tôi", và chế độ chọn
// ([pick]) cho S65 "Giao tận nơi". Địa chỉ 2 cấp tỉnh/thành → xã/phường/đặc khu (từ 01/07/2025).
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../core/network/page_connection.dart';
import '../../features/address/address_book.dart';
import '../../features/auth/auth_service.dart' show currentUser;
import '../../features/profile/profile_service.dart' show loadProfile;
import '../../prototype/design.dart';

/// Tên, SĐT và địa chỉ chữ tự do cũ (`users.address`) của người đang đăng nhập.
typedef AddressOwner = ({String name, String? phone, String? legacyAddress});

Future<AddressOwner> _owner() async {
  final u = (await loadProfile()).$1;
  return (name: u.fullName, phone: u.phone, legacyAddress: u.address);
}

class S67AddressBook extends StatefulWidget {
  /// true: chạm một địa chỉ là chọn và trả về ([UserAddress]); thêm xong cũng trả về luôn.
  final bool pick;
  final String? selectedId;
  final AddressBook? book;
  final Future<AddressOwner> Function()? owner;
  const S67AddressBook({
    super.key,
    this.pick = false,
    this.selectedId,
    this.book,
    this.owner,
  });
  @override
  State<S67AddressBook> createState() => _BookState();
}

class _BookState extends State<S67AddressBook> {
  late final AddressBook _book = widget.book ?? addressBook;
  late final Future<AddressOwner> _me = (widget.owner ?? _owner)();
  List<UserAddress>? _items;
  bool _failed = false;
  String? _legacy;

  @override
  void initState() {
    super.initState();
    _load();
    _me.then((o) {
      final a = o.legacyAddress?.trim();
      if (mounted && a != null && a.isNotEmpty) setState(() => _legacy = a);
    }, onError: (_) {});
  }

  Future<void> _load() async {
    try {
      final items = await _book.list();
      if (mounted) {
        setState(() {
          _items = items;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _edit({UserAddress? initial, String? draftStreet}) async {
    final saved = await Navigator.of(context).push<UserAddress>(
      MaterialPageRoute(
        builder: (_) => AddressFormScreen(
          initial: initial,
          draftStreet: draftStreet,
          makeDefault: initial == null && (_items?.isEmpty ?? true),
          book: _book,
          owner: () => _me,
        ),
      ),
    );
    if (saved == null || !mounted) return;
    if (widget.pick && initial == null) {
      Navigator.of(
        context,
      ).pop(saved); // thêm mới ở chế độ chọn: quay lại giỏ, đã chọn sẵn
      return;
    }
    await _load();
  }

  Future<void> _setDefault(UserAddress a) async {
    try {
      await _book.setDefault(a.id!);
      await _load();
    } catch (_) {
      toast('Chưa đặt được địa chỉ mặc định. Thử lại sau.', error: true);
    }
  }

  Future<void> _delete(UserAddress a) async {
    final ok = await showClinicalConfirmation(
      context,
      ClinicalConfirmation(
        title: 'Xoá địa chỉ "${a.label}"?',
        message: 'Đơn thuốc đã đặt vẫn giữ địa chỉ cũ.',
        confirmLabel: 'Xoá',
        cancelLabel: 'Huỷ',
        destructive: true,
        confirmKey: const ValueKey('s67-delete-confirm'),
      ),
    );
    if (ok != true) return;
    try {
      await _book.delete(a.id!);
      await _load();
    } catch (_) {
      toast('Chưa xoá được. Thử lại sau.', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final full = (items?.length ?? 0) >= AddressBook.max;
    return Screen(
      onRefresh: _load,
      bottomSafeArea: true,
      masthead: Masthead(
        kicker: '',
        title: widget.pick ? 'Chọn địa chỉ giao hàng' : 'Sổ địa chỉ',
        back: true,
      ),
      footer: items == null || full
          ? null
          : Padding(
              padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 12),
              child: SizedBox(
                width: double.infinity,
                child: PrimaryButton(
                  'Thêm địa chỉ mới',
                  key: const ValueKey('s67-add'),
                  icon: PhosphorIconsRegular.plus,
                  onTap: () => _edit(),
                ),
              ),
            ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (items == null && !_failed)
            const LinearProgressIndicator(
              semanticsLabel: 'Đang tải sổ địa chỉ',
            ),
          if (_failed)
            ConnectionRetry(
              key: const ValueKey('s67-error'),
              message:
                  'Chưa tải được sổ địa chỉ. Hãy kiểm tra kết nối Internet và thử lại.',
              onRetry: _load,
            ),
          if (items != null && (!widget.pick || items.isEmpty)) ...[
            _AddressBookIntro(
              key: items.isEmpty ? const ValueKey('s67-empty') : null,
              empty: items.isEmpty,
            ),
            const SizedBox(height: 14),
          ],
          if (items?.isEmpty == true) ...[
            // users.address cũ là chữ tự do, có thể còn cấp huyện: chỉ gợi ý làm nháp, bắt chọn lại tỉnh/xã.
            if (_legacy case final legacy?) ...[
              ShellCard(
                key: const ValueKey('s67-legacy'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Địa chỉ trong hồ sơ',
                      style: serif(14, color: T.n700),
                    ),
                    const SizedBox(height: 4),
                    Text(legacy, style: serif(15)),
                    const SizedBox(height: 6),
                    Text(
                      'Dùng địa chỉ này làm nháp rồi chọn lại tỉnh/thành và xã/phường.',
                      style: serif(13, color: T.n700, height: 1.4),
                    ),
                    const SizedBox(height: 8),
                    GhostButton(
                      'Chép làm nháp',
                      key: const ValueKey('s67-legacy-copy'),
                      onTap: () => _edit(draftStreet: legacy),
                    ),
                  ],
                ),
              ),
            ],
          ],
          for (final a in items ?? const <UserAddress>[])
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _AddressCard(
                address: a,
                selected: widget.pick ? a.id == widget.selectedId : null,
                onTap: () => widget.pick
                    ? Navigator.of(context).pop(a)
                    : _edit(initial: a),
                onEdit: () => _edit(initial: a),
                onDefault: a.isDefault ? null : () => _setDefault(a),
                onDelete: () => _delete(a),
              ),
            ),
          if (full)
            Text(
              'Sổ đã đủ ${AddressBook.max} địa chỉ. Xoá bớt để thêm mới.',
              style: serif(13.5, color: T.n700),
            ),
        ],
      ),
    );
  }
}

class _AddressBookIntro extends StatelessWidget {
  const _AddressBookIntro({super.key, required this.empty});

  final bool empty;

  @override
  Widget build(BuildContext context) {
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 19;
    return ClinicalSpotlight(
      tint: T.greenTint2,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  empty ? 'Chưa có địa chỉ nào' : 'Giao thuốc tận nơi',
                  style: serif(18, weight: FontWeight.w700, height: 1.25),
                ),
                const SizedBox(height: 6),
                Text(
                  empty
                      ? 'Lưu địa chỉ nhận thuốc để dùng cho lần đặt hàng sau.'
                      : 'Địa chỉ mặc định được chọn sẵn khi đặt giao hàng.',
                  style: serif(14, color: T.n700, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ClinicalIllustration(ClinicalArt.address, size: largeText ? 56 : 84),
        ],
      ),
    );
  }
}

class _AddressCard extends StatelessWidget {
  final UserAddress address;
  final bool? selected;
  final VoidCallback onTap, onEdit, onDelete;
  final VoidCallback? onDefault;
  const _AddressCard({
    required this.address,
    required this.selected,
    required this.onTap,
    required this.onEdit,
    required this.onDefault,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) => ShellCard(
    color: selected == true ? T.greenTint : T.shell,
    padding: EdgeInsets.zero,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Semantics(
            selected: selected,
            child: InkWell(
              key: ValueKey('s67-address-${address.id}'),
              borderRadius: BorderRadius.circular(T.cardRadius),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 4, 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: ClinicalGlyph(
                        selected == true
                            ? PhosphorIconsFill.checkCircle
                            : PhosphorIconsRegular.mapPin,
                        size: 34,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                address.label,
                                style: serif(16, weight: FontWeight.w700),
                              ),
                              if (address.isDefault)
                                const Tag(
                                  'Mặc định',
                                  fg: T.greenHover,
                                  bg: T.greenTint,
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(address.line, style: serif(14, height: 1.4)),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 2,
                            children: [
                              Text(
                                address.recipientName,
                                style: serif(13, color: T.n700),
                              ),
                              Text(
                                address.recipientPhone,
                                style: serif(13, color: T.n700),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 7, right: 2),
          child: PopupMenuButton<String>(
            key: ValueKey('s67-menu-${address.id}'),
            tooltip: 'Tuỳ chọn',
            icon: const Icon(PhosphorIconsRegular.dotsThreeVertical, size: 22),
            onSelected: (v) => switch (v) {
              'edit' => onEdit(),
              'default' => onDefault?.call(),
              _ => onDelete(),
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'edit', child: Text('Sửa')),
              if (onDefault != null)
                const PopupMenuItem(
                  value: 'default',
                  child: Text('Đặt làm mặc định'),
                ),
              PopupMenuItem(
                value: 'delete',
                child: Text('Xoá', style: TextStyle(color: T.red)),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Thêm / sửa một địa chỉ. Trả về [UserAddress] đã lưu.
class AddressFormScreen extends StatefulWidget {
  final UserAddress? initial;
  /// Nháp từ `users.address` cũ: chỉ điền ô số nhà/đường, tỉnh/xã phải chọn lại.
  final String? draftStreet;
  final bool makeDefault;
  final AddressBook? book;
  final Future<AddressOwner> Function()? owner;
  const AddressFormScreen({super.key, this.initial, this.draftStreet, this.makeDefault = false, this.book, this.owner});
  @override
  State<AddressFormScreen> createState() => _FormState();
}

class _FormState extends State<AddressFormScreen> {
  late final AddressBook _book = widget.book ?? addressBook;
  static const _labels = ['Nhà', 'Cơ quan'];
  late String _label = widget.initial?.label ?? 'Nhà';
  late final _customLabel = TextEditingController(text: _labels.contains(_label) ? '' : _label);
  late bool _custom = !_labels.contains(_label);
  late final _name = TextEditingController(text: widget.initial?.recipientName);
  late final _phone = TextEditingController(
    text: widget.initial?.recipientPhone ?? localPhone(currentUser?.phone),
  );
  bool _phoneEdited = false;
  late final _street = TextEditingController(text: widget.initial?.street ?? widget.draftStreet);
  late AdminUnit? _province = widget.initial == null
      ? null
      : AdminUnit(widget.initial!.provinceCode, widget.initial!.provinceName, widget.initial!.provinceName);
  late AdminUnit? _ward = widget.initial == null
      ? null
      : AdminUnit(widget.initial!.wardCode, widget.initial!.wardName, widget.initial!.wardName);
  late bool _default = widget.initial?.isDefault ?? widget.makeDefault;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initial == null) {
      final accountId = currentUser?.id;
      (widget.owner ?? _owner)().then((o) {
        if (!mounted || currentUser?.id != accountId) return;
        if (_name.text.isEmpty) _name.text = o.name;
        final phone = localPhone(o.phone);
        if (!_phoneEdited && phone != null) _phone.text = phone;
      }, onError: (_) {});
    }
  }

  @override
  void dispose() {
    for (final c in [_customLabel, _name, _phone, _street]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickProvince() async {
    final p = await pickAdminUnit(context, title: 'Chọn tỉnh/thành', load: _book.provinces, keyPrefix: 'province');
    if (p != null && mounted && p.code != _province?.code) setState(() { _province = p; _ward = null; });
  }

  Future<void> _pickWard() async {
    final province = _province;
    if (province == null) return;
    final w = await pickAdminUnit(context,
        title: 'Chọn xã/phường', load: () => _book.wards(province.code), keyPrefix: 'ward');
    if (w != null && mounted) setState(() => _ward = w);
  }

  Future<void> _save() async {
    final label = (_custom ? _customLabel.text : _label).trim();
    final phone = localPhone(_phone.text);
    String? error;
    if (label.isEmpty) {
      error = 'Đặt tên cho địa chỉ (ví dụ Nhà, Cơ quan).';
    } else if (_name.text.trim().isEmpty) {
      error = 'Nhập tên người nhận.';
    } else if (phone == null) {
      error = 'Số điện thoại người nhận cần 10 số, bắt đầu bằng 0.';
    } else if (_province == null) {
      error = 'Chọn tỉnh/thành.';
    } else if (_ward == null) {
      error = 'Chọn xã/phường.';
    } else if (_street.text.trim().isEmpty) {
      error = 'Nhập số nhà, tên đường.';
    }
    setState(() => _error = error);
    if (error != null || _saving) return;
    setState(() => _saving = true);
    try {
      final saved = await _book.save(UserAddress(
        id: widget.initial?.id,
        label: label,
        recipientName: _name.text,
        recipientPhone: phone!,
        provinceCode: _province!.code,
        provinceName: _province!.name,
        wardCode: _ward!.code,
        wardName: _ward!.name,
        street: _street.text,
        isDefault: _default,
      ));
      if (mounted) Navigator.of(context).pop(saved);
    } catch (e) {
      if (mounted) {
        setState(() => _error = '$e'.contains('address book full')
            ? 'Sổ đã đủ ${AddressBook.max} địa chỉ.'
            : 'Chưa lưu được địa chỉ. Thử lại sau.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _picker(String label, AdminUnit? value, VoidCallback? onTap, Key key) => InkWell(
    key: key,
    onTap: onTap,
    child: InputDecorator(
      decoration: InputDecoration(labelText: label, enabled: onTap != null,
          suffixIcon: const Icon(PhosphorIconsRegular.caretDown, size: 18)),
      isEmpty: value == null,
      child: value == null ? null : Text(value.name, style: serif(15)),
    ),
  );

  @override
  Widget build(BuildContext context) => Screen(
    bottomSafeArea: true,
    masthead: Masthead(kicker: '', title: widget.initial == null ? 'Thêm địa chỉ' : 'Sửa địa chỉ', back: true),
    footer: Padding(
      padding: const EdgeInsets.fromLTRB(T.pageH, 10, T.pageH, 12),
      child: PrimaryButton(_saving ? 'Đang lưu…' : 'Lưu địa chỉ',
          key: const ValueKey('s67-save'), onTap: _saving ? null : _save),
    ),
    body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionLabel('Tên địa chỉ'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final l in _labels)
          Chip2(l, selected: !_custom && _label == l, onTap: () => setState(() { _custom = false; _label = l; })),
        Chip2('Khác', selected: _custom, onTap: () => setState(() => _custom = true)),
      ]),
      if (_custom)
        TextField(key: const ValueKey('s67-label'), controller: _customLabel, maxLength: 40,
            decoration: const InputDecoration(labelText: 'Tên địa chỉ')),
      const SectionLabel('Người nhận'),
      TextField(key: const ValueKey('s67-name'), controller: _name, maxLength: 100,
          decoration: const InputDecoration(labelText: 'Họ và tên')),
      TextField(key: const ValueKey('s67-phone'), controller: _phone, keyboardType: TextInputType.phone,
          onChanged: (_) => _phoneEdited = true,
          decoration: const InputDecoration(labelText: 'Số điện thoại')),
      const SectionLabel('Địa chỉ'),
      _picker('Tỉnh/thành phố', _province, _pickProvince, const ValueKey('s67-province')),
      const SizedBox(height: 12),
      _picker('Xã/phường/đặc khu', _ward, _province == null ? null : _pickWard, const ValueKey('s67-ward')),
      const SizedBox(height: 4),
      TextField(key: const ValueKey('s67-street'), controller: _street, maxLength: 200,
          decoration: const InputDecoration(labelText: 'Số nhà, tên đường, toà nhà')),
      CheckboxListTile(
        key: const ValueKey('s67-default'),
        contentPadding: EdgeInsets.zero,
        value: _default,
        // Địa chỉ đang mặc định không bỏ mặc định được (luôn có một mặc định); đặt cái khác thay vào.
        onChanged: widget.initial?.isDefault == true ? null : (v) => setState(() => _default = v ?? false),
        title: Text('Đặt làm địa chỉ mặc định', style: serif(15)),
      ),
      if (_error case final e?)
        Padding(padding: const EdgeInsets.only(top: 4), child: Text(e, style: serif(14, color: T.red))),
    ]),
  );
}

/// Bảng chọn có ô tìm (gõ không dấu vẫn ra). Lỗi tải thì báo và cho thử lại.
Future<AdminUnit?> pickAdminUnit(BuildContext context,
        {required String title, required Future<List<AdminUnit>> Function() load, String keyPrefix = 'unit'}) =>
    showModalBottomSheet<AdminUnit>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.85,
        child: _UnitPicker(title: title, load: load, keyPrefix: keyPrefix),
      ),
    );

class _UnitPicker extends StatefulWidget {
  final String title, keyPrefix;
  final Future<List<AdminUnit>> Function() load;
  const _UnitPicker({required this.title, required this.load, required this.keyPrefix});
  @override
  State<_UnitPicker> createState() => _UnitPickerState();
}

class _UnitPickerState extends State<_UnitPicker> {
  List<AdminUnit>? _all;
  bool _failed = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final all = await widget.load();
      if (mounted) setState(() => _all = all);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = _all == null ? const <AdminUnit>[] : searchUnits(_all!, _query);
    return Padding(
      padding: EdgeInsets.fromLTRB(T.pageH, 16, T.pageH, MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(widget.title, style: serif(18, weight: FontWeight.w600)),
        TextField(
          key: ValueKey('${widget.keyPrefix}-search'),
          autofocus: true,
          onChanged: (v) => setState(() => _query = v),
          decoration: const InputDecoration(hintText: 'Tìm (gõ không dấu cũng được)',
              prefixIcon: Icon(PhosphorIconsRegular.magnifyingGlass, size: 20)),
        ),
        const SizedBox(height: 8),
        if (_failed)
          ConnectionRetry(message: 'Chưa tải được danh sách.', onRetry: _load)
        else if (_all == null)
          const LinearProgressIndicator()
        else if (shown.isEmpty)
          Padding(padding: const EdgeInsets.only(top: 16), child: Text('Không thấy kết quả.', style: serif(14, color: T.n700)))
        else
          Expanded(
            child: ListView.builder(
              itemCount: shown.length,
              itemBuilder: (_, i) => ListTile(
                key: ValueKey('${widget.keyPrefix}-${shown[i].code}'),
                contentPadding: EdgeInsets.zero,
                title: Text(shown[i].name, style: serif(15)),
                onTap: () => Navigator.of(context).pop(shown[i]),
              ),
            ),
          ),
      ]),
    );
  }
}
