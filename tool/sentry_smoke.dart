// ignore_for_file: depend_on_referenced_packages, avoid_print
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:sentry/sentry.dart';

String _readDsn() {
  final file = File('env.json');
  if (!file.existsSync()) {
    stderr.writeln('Khong tim thay env.json o thu muc goc.');
    exit(1);
  }
  final env = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final dsn = (env['SENTRY_DSN'] as String?)?.trim() ?? '';
  if (dsn.isEmpty) {
    stderr.writeln('Thieu SENTRY_DSN trong env.json.');
    exit(1);
  }
  return dsn;
}

final List<void Function(int)> _faultGenerators = [
  (i) => throw FormatException('Smoke #$i: JSON prescription dosage invalid'),
  (i) => throw TimeoutException('Smoke #$i: Supabase RPC timeout after 10s'),
  (i) => throw StateError('Smoke #$i: MedicationTasks not initialized'),
  (i) => throw HttpException('Smoke #$i: Spring consultation API 502'),
  (i) => throw SocketException('Smoke #$i: Realtime chat socket reset'),
  (i) => throw ArgumentError.value(-1, 'dosageMg', 'Smoke #$i: negative dose'),
  (i) => throw RangeError.index(99, const [1, 2], 'scheduleSlot', 'Smoke #$i'),
  (i) => throw UnsupportedError('Smoke #$i: Offline alarm unsupported'),
  (i) => throw FileSystemException('Smoke #$i: Attachment cache missing'),
  (i) => throw AssertionError('Smoke #$i: Clinical monograph guard failed'),
];

Future<void> main(List<String> args) async {
  final environment = args.isNotEmpty && args.first.trim().isNotEmpty
      ? args.first.trim()
      : 'local';
  final dsn = _readDsn();

  await Sentry.init((options) {
    options
      ..dsn = dsn
      ..environment = environment
      ..tracesSampleRate = 1.0
      ..sendDefaultPii = false;
  });

  Sentry.configureScope(
    (s) => s
      ..setTag('smoke_test', 'true')
      ..setUser(SentryUser(id: '00000000-0000-0000-0000-smoke0000001')),
  );

  final tx = Sentry.startTransaction('dfoi.smoke.consultation_flow', 'task');
  final dbSpan = tx.startChild(
    'db.supabase.rpc',
    description: 'accept_consultation',
  );
  await Future<void>.delayed(const Duration(milliseconds: 25));
  await dbSpan.finish();

  final aiSpan = tx.startChild(
    'ai.rag.pgvector',
    description: 'search_clinical_monographs',
  );
  await Future<void>.delayed(const Duration(milliseconds: 35));
  await aiSpan.finish();

  Sentry.logger.info('Smoke test started in $environment');
  Sentry.logger.warn('Smoke test simulated cache miss');
  Sentry.logger.error('Smoke test batch triggering 50 synthetic errors');

  var sent = 0;
  for (var i = 0; i < 50; i++) {
    try {
      _faultGenerators[i % _faultGenerators.length](i);
    } catch (e, st) {
      final id = await Sentry.captureException(e, stackTrace: st);
      if (id != SentryId.empty()) sent++;
    }
  }

  await tx.finish();
  await Sentry.close();
  print(
    'Sentry smoke done: $sent/50 errors, environment=$environment, tag=smoke_test:true',
  );
}
