// DFOI-330 · Trang của cổng thanh toán mở ngay trong app (WebView), không cần trình duyệt ngoài.
// Dùng chung cho S38 và màn trả trước tư vấn (DFOI-308). Cổng quay về `<BE>/payments/return` thì
// đóng màn — đó vẫn chưa phải bằng chứng đã trả, màn gọi tự hỏi `GET /payments/{id}`.
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import '../../core/network/page_connection.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../prototype/design.dart';
import '../ai/ai_chat_api.dart' show aiBackendUrl;

const _ownAndroidPackage = 'com.drfamilyoi.drfamilyoi_mobile_pharmacist';
const _blockedExternalSchemes = {'javascript', 'file', 'data', 'content', 'blob', 'about'};

/// Allows only HTTPS web URLs (plus local loopback HTTP in debug mode) and `about:blank`.
bool isAllowedPaymentWebUrl(Uri u, {bool allowLocalHttp = kDebugMode}) {
  final scheme = u.scheme.toLowerCase();
  if (scheme == 'https') return u.host.isNotEmpty;
  if (scheme == 'about' && u.path == 'blank') return true;
  if (allowLocalHttp && scheme == 'http') {
    final host = u.host.toLowerCase();
    return host == 'localhost' || host == '127.0.0.1' || host == '10.0.2.2';
  }
  return false;
}

/// Đẩy trang thanh toán lên và chờ người dùng đóng (hoặc cổng quay về). Luôn true: trang mở được
/// mà không cần trình duyệt nào.
Future<bool> showPaymentPage(BuildContext context, Uri url) async {
  if (!isAllowedPaymentWebUrl(url)) {
    toast('Liên kết cổng thanh toán không hợp lệ.', error: true);
    return false;
  }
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

/// VNPay `vnp_ReturnUrl`, PayOS `returnUrl` và `cancelUrl` (`?cancel=1`) đều trỏ về đây.
bool isPaymentReturn(Uri u, {String backend = aiBackendUrl, bool allowLocalHttp = kDebugMode}) =>
    isAllowedPaymentWebUrl(u, allowLocalHttp: allowLocalHttp) &&
    u.host == Uri.parse(backend).host &&
    u.path.replaceAll(RegExp(r'/+$'), '').endsWith('/payments/return');

/// `intent://pay#Intent;scheme=vcbdigibank;package=…;S.browser_fallback_url=…;end` → (link mở app, trang dự phòng).
/// Blocks self-targeting package intents and unsafe schemes while preserving VNPay/PayOS bank app handoff.
(Uri?, Uri?) parseIntentUrl(
  String url, {
  String ownPackage = _ownAndroidPackage,
  bool allowLocalHttp = kDebugMode,
}) {
  final hash = url.indexOf('#Intent;');
  if (!url.startsWith('intent:') || hash < 0) return (null, null);
  final params = <String, String>{
    for (final p in url.substring(hash + '#Intent;'.length).split(';'))
      if (p.contains('=')) p.substring(0, p.indexOf('=')): p.substring(p.indexOf('=') + 1),
  };
  final targetPkg = params['package']?.toLowerCase();
  if (targetPkg != null && targetPkg == ownPackage.toLowerCase()) {
    return (null, null);
  }
  final scheme = params['scheme']?.toLowerCase();
  final rawFallback = params['S.browser_fallback_url'];
  final parsedApp = (scheme == null || _blockedExternalSchemes.contains(scheme))
      ? null
      : Uri.tryParse('$scheme:${url.substring('intent:'.length, hash)}');
  Uri? parsedFallback;
  if (rawFallback != null) {
    try {
      final candidate = Uri.tryParse(Uri.decodeComponent(rawFallback));
      if (candidate != null && isAllowedPaymentWebUrl(candidate, allowLocalHttp: allowLocalHttp)) {
        parsedFallback = candidate;
      }
    } catch (_) {}
  }
  return (parsedApp, parsedFallback);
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
    if (isAllowedPaymentWebUrl(u)) {
      return NavigationDecision.navigate;
    }
    final scheme = u.scheme.toLowerCase();
    if (_blockedExternalSchemes.contains(scheme) || scheme == 'http') {
      return NavigationDecision.prevent;
    }
    // App ngân hàng: giao cho hệ điều hành. Không có app thì ở lại trang của cổng.
    final (app, fallback) = scheme == 'intent' ? parseIntentUrl(req.url) : (u, null);
    var opened = false;
    if (app != null && !_blockedExternalSchemes.contains(app.scheme.toLowerCase())) {
      try {
        opened = await launchUrl(app, mode: LaunchMode.externalNonBrowserApplication);
      } catch (_) {}
    }
    if (!opened && fallback != null && isAllowedPaymentWebUrl(fallback)) {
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
                  ? Center(
                      child: SingleChildScrollView(
                        child: ConnectionRetry(
                          message: 'Chưa tải được trang thanh toán. Nếu đã trả xong, '
                              'đóng trang này để kiểm tra.',
                          onRetry: _retry,
                        ),
                      ),
                    )
                  : WebViewWidget(controller: _web),
            ),
          ]),
        ),
      );
}
