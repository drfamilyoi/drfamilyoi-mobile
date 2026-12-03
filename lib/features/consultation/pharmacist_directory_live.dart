import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'consultation_models.dart';

Future<List<ConsultationPharmacist>> readOnDutyPharmacists() async {
  final cards = await Supabase.instance.client
      .rpc<List<dynamic>>('consultation_on_duty')
      .timeout(const Duration(seconds: 3));
  return [
    for (final card in cards)
      ConsultationPharmacist.fromJson(card as Map<String, dynamic>),
  ];
}

/// Một thẻ dược sĩ trên S31 vừa đổi: vào/ra ca, bị tạm ngưng, đổi giá hoặc "Nhận khách hàng mới".
class PharmacistDirectoryChange {
  final String pharmacistId;
  final bool onDuty;
  const PharmacistDirectoryChange(this.pharmacistId, this.onDuty);

  static PharmacistDirectoryChange? tryParse(Map<String, dynamic> payload) {
    final id = payload['pharmacistId'], onDuty = payload['onDuty'];
    return id is String && onDuty is bool ? PharmacistDirectoryChange(id, onDuty) : null;
  }
}

/// DFOI-491: broadcast của trigger `zz_broadcast_pharmacist_directory` (migration 167) trên kênh công khai
/// `pharmacist-directory`. Mở kênh khi có người nghe, đóng khi người nghe cuối huỷ.
Stream<PharmacistDirectoryChange> pharmacistDirectoryChanges() {
  RealtimeChannel? channel;
  late final StreamController<PharmacistDirectoryChange> out;
  out = StreamController<PharmacistDirectoryChange>.broadcast(
    onListen: () {
      final db = Supabase.instance.client;
      channel = db.channel('pharmacist-directory')
        ..onBroadcast(
          event: 'changed',
          callback: (payload) {
            final change = PharmacistDirectoryChange.tryParse(payload);
            if (change != null && !out.isClosed) out.add(change);
          },
        )
        ..subscribe();
    },
    onCancel: () {
      final open = channel;
      channel = null;
      if (open != null) Supabase.instance.client.removeChannel(open).ignore();
    },
  );
  return out.stream;
}
