import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_routing.dart';

// Explicit opt-in only. Disposable credentials supplied in the child environment,
// never dart-defines, logs or files. See docs/dfoi-240-verification.md.
class DropFirstSendResponse extends http.BaseClient {
  final http.Client inner;
  bool drop = true;
  DropFirstSendResponse(this.inner);
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await inner.send(request);
    if (drop && request.method == 'POST') {
      drop = false;
      await response.stream.drain<void>();
      throw http.ClientException('Synthetic lost response');
    }
    return response;
  }

  @override
  void close() => inner.close();
}

Future<void> until(bool Function() done) async {
  final end = DateTime.now().add(const Duration(seconds: 60));
  while (!done()) {
    if (DateTime.now().isAfter(end)) {
      throw StateError('Live fixture test timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }
}

void main() {
  final env = Platform.environment;
  final enabled = env['DFOI240_LIVE'] == 'AUTHORIZED_SYNTHETIC_FIXTURES';
  test(
    'actual mobile HTTP/store with hosted fixtures',
    () async {
      final sid = env['DFOI240_SESSION']!;
      final identity = ConsultationIdentity(
        env['DFOI240_PATIENT']!,
        env['DFOI240_PATIENT_JWT']!,
      );
      final client = DropFirstSendResponse(http.Client());
      final repo = HttpConsultationRepository(
        client: client,
        baseUrl: Uri.parse('http://127.0.0.1:18082'),
        identity: () => identity,
      );
      final c = ConsultationChatController(
        repo,
        sessionId: sid,
        role: ConsultationRole.patient,
      );
      try {
        if (env['DFOI240_PHASE'] == 'completed') {
          client.drop = false;
          await c.refresh(); // First page readable even completed.
          expect(c.current!.session.status, ConsultationStatus.completed);
          expect(c.canCompose, false);
          expect(c.items.length, 50);
          final page = await repo.messages(sid, after: c.cursor);
          expect(page.items.length, 3);
          expect(page.hasMore, false);
          expect(page.nextAfter, '53');
          final replay = await repo.sendMessage(
            sid,
            env['DFOI240_REPLAY']!,
            '  DFOI240 synthetic exact 😀\n ',
          );
          expect(replay.duplicate, true);
          expect(replay.detail.session.status, ConsultationStatus.completed);
          await expectLater(
            repo.sendMessage(
              sid,
              '24000000-0000-4000-8000-000000000099',
              'Synthetic blocked',
            ),
            throwsA(
              isA<ConsultationFailure>().having(
                (e) => e.code,
                'inactive',
                4013,
              ),
            ),
          );
        } else {
          c.setVisible(true);
          await until(() => c.items.length == 52 && c.canSend);
          expect(c.cursor, '52');
          expect(c.items.map((e) => e.id).toSet().length, 52);
          c.setDraft('  DFOI240 synthetic exact 😀\n ');
          await c.send();
          expect(c.items.length, 53);
          expect(c.items.last.delivery, ConsultationDelivery.saved);
          expect(c.cursor, '53');
          final saved = c.items.last.message!;
          final replay = await repo.sendMessage(sid, saved.id, saved.content);
          expect(replay.duplicate, true);
          expect(replay.message.id, saved.id);
          await c.refresh();
          expect(c.items.length, 53);
          final outsider = HttpConsultationRepository(
            client: http.Client(),
            baseUrl: repo.baseUrl,
            identity: () => ConsultationIdentity(
              env['DFOI240_OUTSIDER']!,
              env['DFOI240_OUTSIDER_JWT']!,
            ),
          );
          try {
            await expectLater(
              outsider.messages(sid),
              throwsA(
                isA<ConsultationFailure>().having(
                  (e) => e.code,
                  'foreign',
                  4012,
                ),
              ),
            );
            final denied = ConsultationChatController(
              outsider,
              sessionId: sid,
              role: ConsultationRole.patient,
            );
            await denied.refresh();
            expect(denied.items, isEmpty);
            expect(denied.canSend, false);
            denied.dispose();
          } finally {
            outsider.client.close();
          }
          final pharmacist = HttpConsultationRepository(
            client: http.Client(),
            baseUrl: repo.baseUrl,
            identity: () => ConsultationIdentity(
              env['DFOI240_PHARMACIST']!,
              env['DFOI240_PHARMACIST_JWT']!,
            ),
          );
          try {
            final history = await pharmacist.messages(sid, after: '52');
            expect(history.items.single.id, saved.id);
          } finally {
            pharmacist.client.close();
          }
        }
      } finally {
        c.dispose();
        client.close();
      }
    },
    skip: !enabled,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
