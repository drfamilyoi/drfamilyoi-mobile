// DFOI-330 · Trang của cổng thanh toán mở ngay trong app (WebView), không cần trình duyệt ngoài.
// Dùng chung cho S38 và màn trả trước tư vấn (DFOI-308). Cổng quay về `<BE>/payments/return` thì
// đóng màn — đó vẫn chưa phải bằng chứng đã trả, màn gọi tự hỏi `GET /payments/{id}`.
import 'package:flutter/material.dart';
import '../../core/network/page_connection.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../prototype/design.dart';
import '../ai/ai_chat_api.dart' show aiBackendUrl;

/// Đẩy trang thanh toán lên và chờ người dùng đóng (hoặc cổng quay về). Luôn true: trang mở được
/// mà không cần trình duyệt nào.
Future<bool> showPaymentPage(BuildContext context, Uri url) async {
  await Navigator.of(context).push(ConnectedMaterialPageRoute<void>(
    requiresConnection: true,
    title: 'Thanh toán',
    offlineMessage: 'Kết nối Internet để mở trang thanh toán.',
      settings: const RouteSettings(name: PaymentWebView.routeName), builder: (_) => PaymentWebView(url: url)));
  return true;
}

/// BE xác nhận khi trang còn mở: gỡ trang đi trước khi màn gọi đổi trạng thái hay pop.
void closePaymentPage(BuildContext context) =>
    Navigator.of(context).popUntil((r) => r.settings.name != PaymentWebView.routeName);

/// VNPay `vnp_ReturnUrl`, MoMo `redirectUrl`, PayOS `returnUrl` và `cancelUrl` (`?cancel=1`) đều trỏ về đây.
bool isPaymentReturn(Uri u, {String backend = aiBackendUrl}) =>
    (u.scheme == 'http' || u.scheme == 'https') &&
    u.host == Uri.parse(backend).host &&
    u.path.replaceAll(RegExp(r'/+$'), '').endsWith('/payments/return');

/// `intent://pay#Intent;scheme=momo;package=…;S.browser_fallback_url=…;end` → (link mở app, trang dự phòng).
(Uri?, Uri?) parseIntentUrl(String url) {
  final hash = url.indexOf('#Intent;');
  if (!url.startsWith('intent:') || hash < 0) return (null, null);
  final params = <String, String>{
    for (final p in url.substring(hash + '#Intent;'.length).split(';'))
      if (p.contains('=')) p.substring(0, p.indexOf('=')): p.substring(p.indexOf('=') + 1),
  };
  final scheme = params['scheme'];
  final fallback = params['S.browser_fallback_url'];
  return (
    scheme == null ? null : Uri.tryParse('$scheme:${url.substring('intent:'.length, hash)}'),
    fallback == null ? null : Uri.tryParse(Uri.decodeComponent(fallback)),
  );
}

class PaymentWebView extends StatefulWidget {
  static const routeName = 'payment-webview';
  final Uri url;
  const PaymentWebView({super.key, required this.url});
  @override
  State<PaymentWebView> createState() => _PaymentWebViewState();
}

class _PaymentWebViewState extends State<PaymentWebView> {
  late final WebViewController _web;
  int _progress = 0;
  bool _failed = false, _done = false;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: _route,
        // Redirect 302 phía máy chủ không phải lúc nào cũng qua onNavigationRequest.
        onPageStarted: (url) {
          final u = Uri.tryParse(url);
          if (u != null && isPaymentReturn(u)) _finish();
        },
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        onWebResourceError: (e) {
          if (e.isForMainFrame ?? true) {
            if (mounted) setState(() => _failed = true);
          }
        },
      ))
      ..loadRequest(widget.url);
  }

  void _finish() {
    if (_done || !mounted) return;
    _done = true;
    Navigator.of(context).maybePop();
  }

  Future<NavigationDecision> _route(NavigationRequest req) async {
    final u = Uri.tryParse(req.url);
    if (u == null) return NavigationDecision.prevent;
    if (isPaymentReturn(u)) {
      _finish();
      return NavigationDecision.prevent;
    }
    if (u.scheme == 'http' || u.scheme == 'https' || u.scheme == 'about' || u.scheme == 'data') {
      return NavigationDecision.navigate;
    }
    // Ví MoMo, app ngân hàng: giao cho hệ điều hành. Không có app thì ở lại trang của cổng.
    final (app, fallback) = u.scheme == 'intent' ? parseIntentUrl(req.url) : (u, null);
    var opened = false;
    if (app != null) {
      try {
        opened = await launchUrl(app, mode: LaunchMode.externalNonBrowserApplication);
      } catch (_) {}
    }
    if (!opened && fallback != null && (fallback.scheme == 'http' || fallback.scheme == 'https')) {
      await _web.loadRequest(fallback);
    }
    return NavigationDecision.prevent;
  }

  void _retry() {
    setState(() => _failed = false);
    _web.reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: T.ground,
        body: SafeArea(
          child: Column(children: [
            const Masthead(kicker: 'THANH TOÁN', title: 'Cổng thanh toán', back: true),
            if (_progress < 100 && !_failed)
              LinearProgressIndicator(value: _progress / 100, minHeight: 2, color: T.green, backgroundColor: T.n200),
            Expanded(
              child: _failed
                  ? Padding(
                      padding: const EdgeInsets.all(T.pageH),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Không tải được trang thanh toán', style: serif(17, weight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        Text('Kiểm tra kết nối mạng rồi thử lại. Nếu đã trả xong, đóng trang này để kiểm tra.',
                            style: serif(13, color: T.n700, height: 1.5)),
                        const SizedBox(height: 18),
                        PrimaryButton('Thử lại', onTap: _retry),
                      ]),
                    )
                  : WebViewWidget(controller: _web),
            ),
          ]),
        ),
      );
}
