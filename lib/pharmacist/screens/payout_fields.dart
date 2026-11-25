// Phần nhập thông tin nhận tiền, dùng chung cho p44 (hồ sơ) và p32 (đề nghị
// đổi). Hai cách, một kết quả: đọc ảnh VietQR, hoặc chọn ngân hàng rồi gõ số
// tài khoản. Cả hai chỉ ra (BIN, số tài khoản), QR có tên thì kèm tên — không ảnh nào được lưu.
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../prototype/design.dart' show ClinicalChoiceRow, ClinicalChoiceSheet;
import '../data/rules.dart';
import '../data/vietqr.dart';
import '../design.dart';

class PayoutFields extends StatefulWidget {
  final PayoutInput value;

  /// Tên trên CCHN, để kiểm BR-14 ngay dưới ô chủ tài khoản.
  final String certificateName;
  final ValueChanged<PayoutInput> onChanged;

  const PayoutFields(
      {super.key,
      required this.value,
      required this.certificateName,
      required this.onChanged});

  @override
  State<PayoutFields> createState() => _PayoutFieldsState();
}

class _PayoutFieldsState extends State<PayoutFields> {
  late final _account = TextEditingController(text: widget.value.account);
  late final _holder = TextEditingController(text: widget.value.holder);
  bool _reading = false;

  PayoutInput get _v => widget.value;

  @override
  void dispose() {
    _account.dispose();
    _holder.dispose();
    super.dispose();
  }

  /// Ảnh gốc từ thư viện, không nén — nén làm mờ module QR nhỏ. Thường là ảnh
  /// chụp màn hình "QR của tôi" trong app ngân hàng.
  Future<void> _readQr() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null || !mounted) return;
    setState(() => _reading = true);
    final scanner = MobileScannerController(autoStart: false);
    try {
      final capture = await scanner
          .analyzeImage(file.path, formats: const [BarcodeFormat.qrCode]);
      final parsed = capture?.barcodes
          .map((b) => b.rawValue)
          .nonNulls
          .map(parseVietQr)
          .nonNulls
          .firstOrNull;
      if (!mounted) return;
      final bank = parsed == null ? null : bankByBin(parsed.bin);
      if (parsed == null || bank == null) {
        notify(context,
            'Ảnh này không có mã VietQR chuyển khoản. Nhập tay bên dưới.',
            bad: true);
        return;
      }
      _account.text = parsed.account;
      if (parsed.holder != null) _holder.text = parsed.holder!;
      widget.onChanged(_v.copyWith(
          bin: parsed.bin, account: parsed.account, holder: parsed.holder));
      notify(context, 'Đã đọc: ${bank.shortName} ${parsed.account}'
          '${parsed.holder == null ? '. QR không kèm tên, nhập chủ tài khoản bên dưới.' : ' — ${parsed.holder}.'}');
    } catch (_) {
      // MobileScannerBarcodeException, hoặc thiết bị không đọc được ảnh.
      if (mounted) {
        notify(context, 'Không đọc được ảnh này. Nhập tay bên dưới.', bad: true);
      }
    } finally {
      await scanner.dispose();
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _pickBank() async {
    final bin = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _BankSheet(selectedBin: _v.bin),
    );
    if (mounted && bin != null) widget.onChanged(_v.copyWith(bin: bin));
  }

  @override
  Widget build(BuildContext context) {
    final v = _v;
    final bank = v.bank;
    final cert = widget.certificateName;
    final holderTyped = v.holder.trim().isNotEmpty;
    final matches = payoutNameMatchesCertificate(v.holder, cert);
    final accountBad =
        v.account.trim().isNotEmpty && !isValidAccountNumber(v.accountNumber);

    return gap(14, [
      Btn.outline(_reading ? 'Đang đọc mã QR…' : 'Đọc từ ảnh mã VietQR',
          icon: PhosphorIconsDuotone.qrCode, onTap: _reading ? null : _readQr),
      Text('hoặc nhập tay', textAlign: TextAlign.center,
          style: serif(11.5, color: T.n700)),
      Semantics(
        button: true,
        child: Material(
          color: T.shell,
          child: InkWell(
            onTap: _pickBank,
            borderRadius: BorderRadius.circular(12),
            child: InputDecorator(
              isEmpty: bank == null,
              decoration: const InputDecoration(
                labelText: 'Ngân hàng',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                suffixIcon: ExcludeSemantics(
                  child: Icon(PhosphorIconsRegular.caretDown, size: 16, color: T.n700),
                ),
              ),
              child: Text(bank?.shortName ?? 'Chọn ngân hàng',
                  style: serif(16, color: bank == null ? T.n700 : T.ink)),
            ),
          ),
        ),
      ),
      Field.input('Số tài khoản',
          controller: _account,
          hint: 'Nhập số tài khoản',
          keyboardType: TextInputType.text,
          onChanged: (s) => widget.onChanged(_v.copyWith(account: s)),
          error: accountBad ? 'Chỉ gồm chữ và số, 4–19 ký tự.' : null),
      Field.input('Chủ tài khoản',
          controller: _holder,
          hint: 'Nhập tên theo chứng chỉ hành nghề',
          onChanged: (s) => widget.onChanged(_v.copyWith(holder: s)),
          error: holderTyped && !matches
              ? 'Không trùng tên trên chứng chỉ hành nghề'
                  '${cert.isEmpty ? '.' : ' ($cert).'}'
              : null,
          suffix: holderTyped && matches
              ? const PhosphorIcon(PhosphorIconsDuotone.sealCheck,
                  size: 17, color: T.primary)
              : null),
      if (v.complete)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            VietQrImage(buildVietQr(v.bin, v.accountNumber), size: 104),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                  'Mã QR dựng từ thông tin trên. Quét thử bằng app ngân hàng: '
                  'hiện đúng tên bạn là số tài khoản đã đúng.',
                  style: serif(11.5, color: T.n700, height: 1.5)),
            ),
          ],
        ),
    ]);
  }
}

/// QR trên nền trắng — app ngân hàng đọc kém khi nền không đủ tương phản.
class VietQrImage extends StatelessWidget {
  final String payload;
  final double size;
  const VietQrImage(this.payload, {super.key, this.size = 120});

  @override
  Widget build(BuildContext context) => Container(
        color: Colors.white,
        padding: EdgeInsets.all(size / 9),
        child: QrImageView(
          data: payload,
          size: size,
          padding: EdgeInsets.zero,
          semanticsLabel: 'Mã VietQR nhận thanh toán',
        ),
      );
}

class _BankSheet extends StatefulWidget {
  final String selectedBin;
  const _BankSheet({required this.selectedBin});

  @override
  State<_BankSheet> createState() => _BankSheetState();
}

class _BankSheetState extends State<_BankSheet> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = normalizeName(_query.text);
    final shown = banks.where(
      (bank) =>
          normalizeName('${bank.shortName} ${bank.name}').contains(query) ||
          bank.bin.contains(query),
    );
    return ClinicalChoiceSheet(
      title: 'Chọn ngân hàng',
      children: [
        const SizedBox(height: 8),
        TextField(
          controller: _query,
          onChanged: (_) => setState(() {}),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: 'Tìm ngân hàng',
            hintText: 'Tên hoặc mã ngân hàng',
            prefixIcon: const ExcludeSemantics(
              child: Icon(PhosphorIconsRegular.magnifyingGlass, size: 20),
            ),
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Xóa tìm kiếm',
                    onPressed: () => setState(_query.clear),
                    icon: const Icon(PhosphorIconsRegular.x, size: 20),
                  ),
          ),
        ),
        const SizedBox(height: 12),
        if (shown.isEmpty)
          Semantics(
            liveRegion: true,
            child: Text(
              'Không tìm thấy ngân hàng. Hãy thử tên khác.',
              style: serif(14, color: T.n700),
            ),
          )
        else
          for (final bank in shown)
            ClinicalChoiceRow(
              icon: PhosphorIconsRegular.bank,
              title: bank.shortName,
              description: bank.shortName == bank.name ? null : bank.name,
              selected: bank.bin == widget.selectedBin,
              onTap: () => Navigator.pop(context, bank.bin),
            ),
      ],
    );
  }
}
