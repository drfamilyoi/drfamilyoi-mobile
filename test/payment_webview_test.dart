import 'package:drfamilyoi_mobile_pharmacist/features/subscription/payment_webview.dart';
import 'package:flutter_test/flutter_test.dart';

const _be = 'https://drfamilyoi-backend.onrender.com';

void main() {
  group('isPaymentReturn', () {
    test('VNPay, MoMo, PayOS và huỷ ở PayOS đều về /payments/return', () {
      for (final url in [
        '$_be/payments/return?vnp_ResponseCode=00&vnp_TxnRef=DFOI42',
        '$_be/payments/return?partnerCode=MOMO&resultCode=0',
        '$_be/payments/return?code=00&orderCode=42',
        '$_be/payments/return?cancel=1&orderCode=42',
        '$_be/payments/return/',
      ]) {
        expect(isPaymentReturn(Uri.parse(url), backend: _be), isTrue, reason: url);
      }
    });

    test('trang của cổng và máy chủ khác không bị coi là quay về', () {
      for (final url in [
        'https://sandbox.vnpayment.vn/paymentv2/vpcpay.html?vnp_ReturnUrl=$_be/payments/return',
        'https://evil.example/payments/return',
        '$_be/payments/webhook/payos',
        'momo://app?action=payWithApp',
      ]) {
        expect(isPaymentReturn(Uri.parse(url), backend: _be), isFalse, reason: url);
      }
    });
  });

  group('parseIntentUrl', () {
    test('tách link mở app và trang dự phòng', () {
      final (app, fallback) = parseIntentUrl('intent://pay?id=1#Intent;scheme=momo;package=com.mservice.momotransfer;'
          'S.browser_fallback_url=https%3A%2F%2Fpayment.momo.vn%2Fpay%3Fid%3D1;end');
      expect(app.toString(), 'momo://pay?id=1');
      expect(fallback.toString(), 'https://payment.momo.vn/pay?id=1');
    });

    test('không có scheme hay dự phòng thì trả null', () {
      expect(parseIntentUrl('intent://x#Intent;package=a.b;end'), (null, null));
      expect(parseIntentUrl('momo://x'), (null, null));
    });
  });
}
