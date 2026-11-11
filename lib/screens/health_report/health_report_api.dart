import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import '../../features/auth/session_guard.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const backendBaseUrl = String.fromEnvironment('BACKEND_BASE_URL');
const healthReportQrMaxBytes = 5 * 1024 * 1024;
const healthReportOversizeMessage =
    'Báo cáo đầy đủ vượt giới hạn QR 5 MiB. Bạn vẫn có thể xem và chia sẻ tệp PDF.';

class TemporaryHealthReport {
  final Uri downloadUrl;
  final DateTime expiresAt;
  final int expiresInSeconds;

  const TemporaryHealthReport({
    required this.downloadUrl,
    required this.expiresAt,
    required this.expiresInSeconds,
  });
}

class HealthReportApiException implements Exception {
  final String message;

  const HealthReportApiException(this.message);

  @override
  String toString() => message;
}

class HealthReportApiClient {
  final http.Client _client;
  final String _baseUrl;
  final FutureOr<String?> Function() _accessToken;
  final Duration timeout;
  final bool _ownsClient;

  HealthReportApiClient({
    http.Client? client,
    String baseUrl = backendBaseUrl,
    FutureOr<String?> Function()? accessToken,
    this.timeout = const Duration(seconds: 20),
  }) : _client = client ?? SessionGuardClient(),
       _ownsClient = client == null,
       _baseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
       _accessToken =
           accessToken ??
           (() => Supabase.instance.client.auth.currentSession?.accessToken);

  Future<TemporaryHealthReport> upload(
    Uint8List pdfBytes,
    String filename,
  ) async {
    if (pdfBytes.length > healthReportQrMaxBytes) {
      throw const HealthReportApiException(healthReportOversizeMessage);
    }
    if (_baseUrl.isEmpty) {
      throw const HealthReportApiException(
        'Chưa cấu hình máy chủ chia sẻ báo cáo.',
      );
    }
    final base = Uri.tryParse(_baseUrl);
    if (base == null || !base.hasScheme || !base.hasAuthority) {
      throw const HealthReportApiException(
        'Địa chỉ máy chủ chia sẻ báo cáo không hợp lệ.',
      );
    }
    final token = await _accessToken();
    if (token == null || token.isEmpty) {
      throw const HealthReportApiException(
        'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
      );
    }

    final request = http.MultipartRequest(
      'POST',
      base.resolve('/health-reports/temporary'),
    )..headers['Authorization'] = 'Bearer $token';
    request.files.add(
      http.MultipartFile.fromBytes('file', pdfBytes, filename: filename),
    );

    try {
      final streamed = await _client.send(request).timeout(timeout);
      final body = await streamed.stream.bytesToString().timeout(timeout);
      if (streamed.statusCode != 201) {
        throw HealthReportApiException(_messageForStatus(streamed.statusCode));
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) throw const FormatException();
      final url = Uri.tryParse(decoded['downloadUrl'] as String? ?? '');
      final expiresAt = DateTime.tryParse(
        decoded['expiresAt'] as String? ?? '',
      );
      final seconds = decoded['expiresInSeconds'];
      if (url == null ||
          url.scheme != 'https' ||
          !url.hasAuthority ||
          expiresAt == null ||
          seconds is! int ||
          seconds != 600) {
        throw const FormatException();
      }
      return TemporaryHealthReport(
        downloadUrl: url,
        expiresAt: expiresAt,
        expiresInSeconds: seconds,
      );
    } on HealthReportApiException {
      rethrow;
    } on TimeoutException {
      throw const HealthReportApiException(
        'Máy chủ phản hồi quá lâu. Vui lòng thử lại.',
      );
    } on FormatException {
      throw const HealthReportApiException(
        'Máy chủ trả về dữ liệu không hợp lệ.',
      );
    } catch (_) {
      throw const HealthReportApiException(
        'Không thể kết nối máy chủ. Bạn vẫn có thể chia sẻ tệp PDF.',
      );
    }
  }

  void close() {
    if (_ownsClient) _client.close();
  }

  static String _messageForStatus(int status) {
    if (status == 401 || status == 403) {
      return 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
    }
    if (status == 400 || status == 413) {
      return 'Tệp PDF không hợp lệ hoặc vượt quá giới hạn cho phép.';
    }
    return 'Máy chủ tạm thời không khả dụng. Bạn vẫn có thể chia sẻ tệp PDF.';
  }
}
