// DFOI-449 · Sentry cho app (người dùng + dược sĩ). Không có SENTRY_DSN thì không bật gì (test, chạy cục bộ).
// Quyền riêng tư (DFOI-447 AC3): không gửi thân request/response, header, query, cookie, nội dung chat/AI/ảnh toa,
// không ảnh chụp màn hình, không replay. Người dùng chỉ là uuid + vai.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../../pharmacist/data/backend.dart';
import '../../pharmacist/data/session.dart' show currentSession, PharmStageX;

const sentryDsn = String.fromEnvironment('SENTRY_DSN');
const sentryEnvironment = String.fromEnvironment('SENTRY_ENV', defaultValue: 'dev');

void configureSentry(SentryFlutterOptions o) {
  o.dsn = sentryDsn;
  o.environment = sentryEnvironment;
  o.tracesSampleRate = sentryEnvironment == 'prod' ? 0.2 : 1.0;
  o.sendDefaultPii = false;
  o.attachScreenshot = false;
  o.maxRequestBodySize = MaxRequestBodySize.never;
  o.beforeSend = scrubEvent;
  o.beforeBreadcrumb = scrubBreadcrumb;
}

String? scrubUrl(String? url) {
  if (url == null) return null;
  final u = Uri.tryParse(url);
  return u?.replace(query: '', fragment: '').toString().replaceAll(RegExp(r'[?#]+$'), '');
}

FutureOr<SentryEvent?> scrubEvent(SentryEvent event, Hint hint) {
  final r = event.request;
  if (r != null) event.request = SentryRequest(url: scrubUrl(r.url), method: r.method);
  return event;
}

/// Chỉ giữ breadcrumb điều hướng / vòng đời / http (đã lọc). Mọi message tự do (console, log) bị bỏ chữ:
/// đó là chỗ tin nhắn tư vấn, câu hỏi AI, tên thuốc có thể lọt ra.
Breadcrumb? scrubBreadcrumb(Breadcrumb? b, Hint hint) {
  if (b == null) return null;
  if (b.type == 'http' || b.category == 'http') {
    return Breadcrumb(
      type: 'http',
      category: 'http',
      level: b.level,
      timestamp: b.timestamp,
      data: {
        if (b.data?['method'] != null) 'method': b.data!['method'],
        if (b.data?['url'] != null) 'url': scrubUrl('${b.data!['url']}'),
        if (b.data?['status_code'] != null) 'status_code': b.data!['status_code'],
      },
    );
  }
  if (b.category == 'navigation' || b.category == 'ui.lifecycle' || b.category == 'app.lifecycle') {
    // Route name only; arguments can be ids, never content, but drop them anyway.
    return Breadcrumb(type: b.type, category: b.category, level: b.level, timestamp: b.timestamp,
        data: {if (b.data?['to'] != null) 'to': b.data!['to'], if (b.data?['from'] != null) 'from': b.data!['from']});
  }
  return Breadcrumb(type: b.type, category: b.category, level: b.level, timestamp: b.timestamp);
}

/// uuid + vai, đổi mỗi khi đăng nhập / đổi chế độ. Không tên, email, số điện thoại.
void bindSentryUser() {
  void apply() {
    final uid = Backend.uid;
    final role = currentSession.value.stage.isPharmacist ? 'PHARMACIST' : 'PATIENT';
    Sentry.configureScope((s) => s.setUser(uid == null ? null : SentryUser(id: uid, data: {'role': role})));
  }

  currentSession.addListener(apply);
  if (Backend.ready) Backend.auth.onAuthStateChange.listen((_) => apply());
  apply();
}

@visibleForTesting
bool get sentryEnabled => sentryDsn.isNotEmpty;
