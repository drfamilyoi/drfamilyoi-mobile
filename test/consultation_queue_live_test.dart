import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_queue_controller.dart';

void main() {
  final env = Platform.environment;
  final enabled = env['DFOI238_LIVE'] == 'AUTHORIZED_SYNTHETIC_FIXTURES';
  test(
    'authorized actual mobile queue transport/controller against local Spring and hosted Auth',
    () async {
      final client = http.Client();
      addTearDown(client.close);
      HttpConsultationRepository repo(String role) =>
          HttpConsultationRepository(
            client: client,
            baseUrl: Uri.parse('http://127.0.0.1:18083'),
            identity: () => ConsultationIdentity(
              env['DFOI238_$role']!,
              env['DFOI238_${role}_JWT']!,
            ),
          );
      final pharmacist = repo('PHARMACIST');
      final patient = repo('PATIENT');
      final ids = env['DFOI238_SESSIONS']!.split(',');
      final c = ConsultationQueueController(pharmacist);
      addTearDown(c.dispose);
      final phase = env['DFOI238_PHASE'];
      if (phase == 'suspended') {
        await c.refresh();
        expect(c.error?.status, 403);
        expect(c.error?.code, 4009);
        expect(c.items, isEmpty);
        expect(c.canAct, isFalse);
        return;
      }
      await c.refresh();
      expect(c.error, isNull);
      if (phase == 'off-duty') {
        expect(c.items.length, 22);
        expect(c.items.map((i) => i.id), orderedEquals(ids));
        expect(c.items.first.requestNote, 'DFOI238 SYNTHETIC NOTE');
        expect(c.items.first.waitingSeconds, greaterThanOrEqualTo(60));
        await c.decide(ids[0], accept: true);
        expect(c.error?.code, 4011);
        expect(c.items.length, 22);
        await c.decide(ids[1], accept: false);
        expect(c.items.length, 21);
        expect(
          (await pharmacist.detail(ids[1])).session.status,
          ConsultationStatus.rejected,
        );
        await expectLater(
          repo('OUTSIDER').pending(),
          throwsA(
            isA<ConsultationFailure>().having((e) => e.code, 'code', 4009),
          ),
        );
      } else {
        expect(c.items.length, 21);
        final first = c.decide(ids[0], accept: true);
        expect(await c.decide(ids[0], accept: true), isNull);
        final accepted = await first;
        expect(accepted?.session.status, ConsultationStatus.active);
        expect(accepted?.session.pharmacistId, pharmacist.accountId);
        expect(c.accepted[ids[0]], isNotNull);
        expect(c.items.length, 20);
        await patient.cancel(ids[2]);
        await c.decide(ids[2], accept: true);
        expect(c.error?.code, 4010);
        expect(c.items.length, 19);
        await expectLater(
          pharmacist.accept(ids[0]),
          throwsA(
            isA<ConsultationFailure>().having((e) => e.code, 'code', 4010),
          ),
        );
        await expectLater(
          pharmacist.accept(env['DFOI238_EXPIRED']!),
          throwsA(
            isA<ConsultationFailure>().having((e) => e.code, 'code', 4010),
          ),
        );
        final detail = await pharmacist.detail(env['DFOI238_EXPIRED']!);
        expect(detail.session.status, ConsultationStatus.expired);
      }
    },
    skip: !enabled,
  );
}
