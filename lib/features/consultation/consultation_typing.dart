import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'consultation_routing.dart';

/// "Đang nhập…" của phiên chat tư vấn: broadcast Supabase Realtime, không ghi DB, không qua BE.
/// ponytail: kênh công khai đặt theo uuid phiên — ai biết uuid nghe được tín hiệu gõ (không có nội
/// dung). Cần kín hơn thì đổi sang kênh private + policy trên `realtime.messages`.
class TypingLink {
  final void Function() send;
  final Stream<void> peer;
  final void Function() close;
  const TypingLink(this.send, this.peer, this.close);

  factory TypingLink.supabase(String sessionId, ConsultationRole me) {
    final db = Supabase.instance.client;
    final peer = StreamController<void>.broadcast();
    final channel = db.channel('consultation-typing:$sessionId')
      ..onBroadcast(
        event: 'typing',
        callback: (p) {
          if (p['role'] != me.name && !peer.isClosed) peer.add(null);
        },
      )
      ..subscribe();
    return TypingLink(
      () => channel.sendBroadcastMessage(event: 'typing', payload: {'role': me.name}).ignore(),
      peer.stream,
      () {
        db.removeChannel(channel).ignore();
        peer.close();
      },
    );
  }
}
