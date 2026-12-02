import 'package:sentry_flutter/sentry_flutter.dart';

/// Redacts PII, PHI, credentials, and financial identifiers before telemetry leaves the device.
final class SentryPiiScrubber {
  SentryPiiScrubber._();

  static final _jwtRe = RegExp(
    r'eyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}',
  );
  static final _bearerRe = RegExp(r'Bearer\s+[A-Za-z0-9._~+/=-]+', caseSensitive: false);
  static final _emailRe = RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}');
  static final _vnPhoneRe = RegExp(r'(?<!\d)(?:\+?84|0)[35789]\d{8}(?!\d)');

  static const _sensitiveKeys = <String>{
    'authorization',
    'cookie',
    'set-cookie',
    'x-cron-secret',
    'apikey',
    'token',
    'access_token',
    'refresh_token',
    'fcm_token',
    'password',
    'secret',
    'email',
    'phone',
    'recipient_phone',
    'account_number',
    'bank_account',
    'medical_data',
    'drug_name',
    'drugname',
    'payload',
    'ocr_raw_text',
    'content',
    'note',
  };

  static String scrubText(String input) {
    if (input.isEmpty) return input;
    return input
        .replaceAll(_jwtRe, '[REDACTED_JWT]')
        .replaceAll(_bearerRe, 'Bearer [REDACTED]')
        .replaceAll(_emailRe, '[REDACTED_EMAIL]')
        .replaceAll(_vnPhoneRe, '[REDACTED_PHONE]');
  }

  /// Strips query parameter values from PostgREST/BE URLs so filters never leak emails/phones/drugs.
  static String scrubUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || !uri.hasQuery) return scrubText(rawUrl);
    final sanitized = <String, String>{
      for (final key in uri.queryParameters.keys) key: '[REDACTED]',
    };
    return uri.replace(queryParameters: sanitized).toString();
  }

  static dynamic scrubValue(dynamic value, {String? key}) {
    final lowerKey = key?.toLowerCase();
    if (lowerKey != null && _sensitiveKeys.contains(lowerKey)) {
      return '[REDACTED]';
    }
    if (value is String) {
      if (lowerKey == 'url' || value.startsWith('http://') || value.startsWith('https://')) {
        return scrubUrl(value);
      }
      return scrubText(value);
    }
    if (value is Map) {
      return <String, dynamic>{
        for (final entry in value.entries)
          '${entry.key}': scrubValue(entry.value, key: '${entry.key}'),
      };
    }
    if (value is List) {
      return [for (final item in value) scrubValue(item)];
    }
    return value;
  }

  static SentryEvent? beforeSend(SentryEvent event, Hint hint) {
    final message = event.message;
    if (message != null) {
      event.message = SentryMessage(
        scrubText(message.formatted),
        template: message.template == null ? null : scrubText(message.template!),
      );
    }

    final exceptions = event.exceptions;
    if (exceptions != null) {
      for (final ex in exceptions) {
        if (ex.value != null) {
          ex.value = scrubText(ex.value!);
        }
      }
    }

    final req = event.request;
    if (req != null) {
      event.request = SentryRequest(
        url: req.url == null ? null : scrubUrl(req.url!),
        method: req.method,
        queryString: req.queryString == null ? null : '[REDACTED]',
        cookies: null,
        fragment: req.fragment,
        data: null,
        headers: {
          for (final e in req.headers.entries)
            e.key: _sensitiveKeys.contains(e.key.toLowerCase())
                ? '[REDACTED]'
                : scrubText(e.value),
        },
        env: null,
      );
    }

    // ignore: deprecated_member_use
    final extra = event.extra;
    if (extra != null) {
      // ignore: deprecated_member_use
      event.extra = scrubValue(extra) as Map<String, dynamic>;
    }

    if (event.user != null) {
      event.user = SentryUser(id: event.user!.id);
    }

    return event;
  }

  static Breadcrumb? beforeBreadcrumb(Breadcrumb? breadcrumb, Hint hint) {
    if (breadcrumb == null) return null;
    if (breadcrumb.message != null) {
      breadcrumb.message = scrubText(breadcrumb.message!);
    }
    if (breadcrumb.data != null) {
      breadcrumb.data = scrubValue(breadcrumb.data) as Map<String, dynamic>;
    }
    return breadcrumb;
  }
}
