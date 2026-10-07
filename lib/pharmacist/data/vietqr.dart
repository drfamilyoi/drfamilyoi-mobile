// VietQR — chuẩn QR chuyển khoản của NAPAS, là EMVCo QR với tag 38 mang mã
// ngân hàng (BIN) và số tài khoản. Mọi app ngân hàng Việt Nam in ra đúng dạng
// này, nên chỉ cần lưu (BIN, số tài khoản): đọc QR ra hai giá trị đó, và khi
// cần QR thì dựng lại từ chúng. Không lưu ảnh QR nào.
//
// Tham khảo: EMVCo QRCPS Merchant-Presented Mode, NAPAS "VietQR" spec.
import 'dart:convert';

class Bank {
  final String bin;
  final String shortName;
  final String name;
  const Bank(this.bin, this.shortName, this.name);
}

/// Lấy từ https://api.vietqr.io/v2/banks ngày 26/09/2026.
/// ponytail: danh sách cứng — ngân hàng mới ít khi xuất hiện; thêm tay khi có.
const banks = [
  Bank('970415', 'VietinBank', 'Ngân hàng TMCP Công thương Việt Nam'),
  Bank('970436', 'Vietcombank', 'Ngân hàng TMCP Ngoại Thương Việt Nam'),
  Bank('970418', 'BIDV', 'Ngân hàng TMCP Đầu tư và Phát triển Việt Nam'),
  Bank('970405', 'Agribank', 'Ngân hàng Nông nghiệp và Phát triển Nông thôn Việt Nam'),
  Bank('970448', 'OCB', 'Ngân hàng TMCP Phương Đông'),
  Bank('970422', 'MBBank', 'Ngân hàng TMCP Quân đội'),
  Bank('970407', 'Techcombank', 'Ngân hàng TMCP Kỹ thương Việt Nam'),
  Bank('970416', 'ACB', 'Ngân hàng TMCP Á Châu'),
  Bank('970432', 'VPBank', 'Ngân hàng TMCP Việt Nam Thịnh Vượng'),
  Bank('970423', 'TPBank', 'Ngân hàng TMCP Tiên Phong'),
  Bank('970403', 'Sacombank', 'Ngân hàng TMCP Sài Gòn Thương Tín'),
  Bank('970437', 'HDBank', 'Ngân hàng TMCP Phát triển Thành phố Hồ Chí Minh'),
  Bank('970454', 'VietCapitalBank', 'Ngân hàng TMCP Bản Việt'),
  Bank('970429', 'SCB', 'Ngân hàng TMCP Sài Gòn'),
  Bank('970441', 'VIB', 'Ngân hàng TMCP Quốc tế Việt Nam'),
  Bank('970443', 'SHB', 'Ngân hàng TMCP Sài Gòn - Hà Nội'),
  Bank('970431', 'Eximbank', 'Ngân hàng TMCP Xuất Nhập khẩu Việt Nam'),
  Bank('970426', 'MSB', 'Ngân hàng TMCP Hàng Hải Việt Nam'),
  Bank('546034', 'CAKE', 'TMCP Việt Nam Thịnh Vượng - Ngân hàng số CAKE by VPBank'),
  Bank('546035', 'Ubank', 'TMCP Việt Nam Thịnh Vượng - Ngân hàng số Ubank by VPBank'),
  Bank('971005', 'ViettelMoney', 'Tổng Công ty Dịch vụ số Viettel - Chi nhánh tập đoàn công nghiệp viễn thông Quân Đội'),
  Bank('963388', 'Timo', 'Ngân hàng số Timo by Ban Viet Bank (Timo by Ban Viet Bank)'),
  Bank('971011', 'VNPTMoney', 'VNPT Money'),
  Bank('970400', 'SaigonBank', 'Ngân hàng TMCP Sài Gòn Công Thương'),
  Bank('970409', 'BacABank', 'Ngân hàng TMCP Bắc Á'),
  Bank('971025', 'MoMo', 'CTCP Dịch Vụ Di Động Trực Tuyến'),
  Bank('971133', 'PVcomBank Pay', 'Ngân hàng TMCP Đại Chúng Việt Nam Ngân hàng số'),
  Bank('970412', 'PVcomBank', 'Ngân hàng TMCP Đại Chúng Việt Nam'),
  Bank('970414', 'MBV', 'Ngân hàng TNHH MTV Việt Nam Hiện Đại'),
  Bank('970419', 'NCB', 'Ngân hàng TMCP Quốc Dân'),
  Bank('970424', 'ShinhanBank', 'Ngân hàng TNHH MTV Shinhan Việt Nam'),
  Bank('970425', 'ABBANK', 'Ngân hàng TMCP An Bình'),
  Bank('970427', 'VietABank', 'Ngân hàng TMCP Việt Á'),
  Bank('970428', 'NamABank', 'Ngân hàng TMCP Nam Á'),
  Bank('970430', 'PGBank', 'Ngân hàng TMCP Thịnh vượng và Phát triển'),
  Bank('970433', 'VietBank', 'Ngân hàng TMCP Việt Nam Thương Tín'),
  Bank('970438', 'BaoVietBank', 'Ngân hàng TMCP Bảo Việt'),
  Bank('970440', 'SeABank', 'Ngân hàng TMCP Đông Nam Á'),
  Bank('970446', 'COOPBANK', 'Ngân hàng Hợp tác xã Việt Nam'),
  Bank('970449', 'LPBank', 'Ngân hàng TMCP Lộc Phát Việt Nam'),
  Bank('970452', 'KienLongBank', 'Ngân hàng TMCP Kiên Long'),
  Bank('668888', 'KBank', 'Ngân hàng Đại chúng TNHH Kasikornbank'),
  Bank('977777', 'MAFC', 'Công ty Tài chính TNHH MTV Mirae Asset (Việt Nam)'),
  Bank('970442', 'HongLeong', 'Ngân hàng TNHH MTV Hong Leong Việt Nam'),
  Bank('970467', 'KEBHANAHN', 'Ngân hàng KEB Hana – Chi nhánh Hà Nội'),
  Bank('970466', 'KEBHanaHCM', 'Ngân hàng KEB Hana – Chi nhánh Thành phố Hồ Chí Minh'),
  Bank('533948', 'Citibank', 'Ngân hàng Citibank, N.A. - Chi nhánh Hà Nội'),
  Bank('970444', 'CBBank', 'Ngân hàng Thương mại TNHH MTV Xây dựng Việt Nam'),
  Bank('422589', 'CIMB', 'Ngân hàng TNHH MTV CIMB Việt Nam'),
  Bank('796500', 'DBSBank', 'DBS Bank Ltd - Chi nhánh Thành phố Hồ Chí Minh'),
  Bank('970406', 'Vikki', 'Ngân hàng TNHH MTV Số Vikki'),
  Bank('999888', 'VBSP', 'Ngân hàng Chính sách Xã hội'),
  Bank('970408', 'GPBank', 'Ngân hàng Thương mại TNHH MTV Dầu Khí Toàn Cầu'),
  Bank('970463', 'KookminHCM', 'Ngân hàng Kookmin - Chi nhánh Thành phố Hồ Chí Minh'),
  Bank('970462', 'KookminHN', 'Ngân hàng Kookmin - Chi nhánh Hà Nội'),
  Bank('970457', 'Woori', 'Ngân hàng TNHH MTV Woori Việt Nam'),
  Bank('970421', 'VRB', 'Ngân hàng Liên doanh Việt - Nga'),
  Bank('458761', 'HSBC', 'Ngân hàng TNHH MTV HSBC (Việt Nam)'),
  Bank('970455', 'IBKHN', 'Ngân hàng Công nghiệp Hàn Quốc - Chi nhánh Hà Nội'),
  Bank('970456', 'IBKHCM', 'Ngân hàng Công nghiệp Hàn Quốc - Chi nhánh TP. Hồ Chí Minh'),
  Bank('970434', 'IndovinaBank', 'Ngân hàng TNHH Indovina'),
  Bank('970458', 'UnitedOverseas', 'Ngân hàng United Overseas - Chi nhánh TP. Hồ Chí Minh'),
  Bank('801011', 'Nonghyup', 'Ngân hàng Nonghyup - Chi nhánh Hà Nội'),
  Bank('970410', 'StandardChartered', 'Ngân hàng TNHH MTV Standard Chartered Bank Việt Nam'),
  Bank('970439', 'PublicBank', 'Ngân hàng TNHH MTV Public Việt Nam'),
];

Bank? bankByBin(String bin) => banks.where((b) => b.bin == bin).firstOrNull;

/// Số tài khoản VietQR: chữ và số, tối đa 19 ký tự (tag 01 của NAPAS).
bool isValidAccountNumber(String s) => RegExp(r'^[0-9A-Za-z]{4,19}$').hasMatch(s);

String compactAccount(String s) => s.replaceAll(RegExp(r'[\s.-]'), '');

/// Thông tin nhận tiền như dược sĩ nhập (hoặc đọc từ QR).
class PayoutInput {
  final String bin;
  final String account;
  final String holder;
  const PayoutInput({this.bin = '', this.account = '', this.holder = ''});

  Bank? get bank => bankByBin(bin);
  String get accountNumber => compactAccount(account);

  bool get complete =>
      bank != null && isValidAccountNumber(accountNumber) && holder.trim().isNotEmpty;

  PayoutInput copyWith({String? bin, String? account, String? holder}) => PayoutInput(
      bin: bin ?? this.bin, account: account ?? this.account, holder: holder ?? this.holder);
}

const _napasGuid = 'A000000727';
const _toAccount = 'QRIBFTTA';

/// Đọc chuỗi QR. Trả `null` nếu không phải VietQR chuyển tới **tài khoản**
/// (QR thẻ, QR merchant, sai CRC, hay chuỗi bất kỳ).
///
/// [holder] là tag 59 (Merchant Name) — tuỳ chọn trong chuẩn, nên chỉ một số
/// app ngân hàng in tên vào QR; không có thì `null`. App ngân hàng hiện tên cho
/// mọi QR là nhờ tra NAPAS, không phải đọc từ QR.
({String bin, String account, String? holder})? parseVietQr(String payload) {
  final p = payload.trim();
  if (p.length < 8 || !p.substring(p.length - 8, p.length - 4).startsWith('6304')) {
    return null;
  }
  final crc = p.substring(p.length - 4).toUpperCase();
  if (_crcHex(p.substring(0, p.length - 4)) != crc) return null;

  final top = _tlv(p);
  final merchant = top?['38'];
  if (merchant == null) return null;
  final m = _tlv(merchant);
  if (m == null || m['00']?.toUpperCase() != _napasGuid || m['02'] != _toAccount) {
    return null;
  }
  final beneficiary = _tlv(m['01'] ?? '');
  final bin = beneficiary?['00'], account = beneficiary?['01'];
  if (bin == null || account == null || !isValidAccountNumber(account)) return null;
  final holder = top!['59']?.trim();
  return (bin: bin, account: account, holder: holder == null || holder.isEmpty ? null : holder);
}

/// Dựng chuỗi VietQR tĩnh (không số tiền) — quét bằng app ngân hàng nào cũng ra
/// đúng người nhận. Truyền [amount] (VND) để khoá số tiền.
String buildVietQr(String bin, String account, {int? amount}) {
  final beneficiary = _f('00', bin) + _f('01', compactAccount(account));
  final merchant = _f('00', _napasGuid) + _f('01', beneficiary) + _f('02', _toAccount);
  final body = _f('00', '01') +
      _f('01', amount == null ? '11' : '12') +
      _f('38', merchant) +
      _f('53', '704') +
      (amount == null ? '' : _f('54', '$amount')) +
      _f('58', 'VN') +
      '6304';
  return '$body${_crcHex(body)}';
}

String _f(String id, String value) =>
    '$id${value.length.toString().padLeft(2, '0')}$value';

Map<String, String>? _tlv(String s) {
  final out = <String, String>{};
  var i = 0;
  while (i < s.length) {
    if (i + 4 > s.length) return null;
    final len = int.tryParse(s.substring(i + 2, i + 4));
    if (len == null || i + 4 + len > s.length) return null;
    out[s.substring(i, i + 2)] = s.substring(i + 4, i + 4 + len);
    i += 4 + len;
  }
  return out;
}

/// CRC-16/CCITT-FALSE, như EMVCo quy định cho tag 63.
String _crcHex(String s) {
  var crc = 0xFFFF;
  for (final b in utf8.encode(s)) {
    crc ^= b << 8;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 0x8000) != 0 ? ((crc << 1) ^ 0x1021) & 0xFFFF : (crc << 1) & 0xFFFF;
    }
  }
  return crc.toRadixString(16).toUpperCase().padLeft(4, '0');
}

