// Cuộc gọi thoại/video trong phiên tư vấn (DFOI-56/256, BE DFOI-255, migration 072).
//
// Máy chủ cấp token ZegoCloud cho đúng một phòng (= id cuộc gọi); app không bao giờ giữ AppSign
// hay server secret. Thời lượng tính tiền chỉ lấy từ callback phía máy chủ của ZegoCloud — đồng hồ
// trên màn chỉ để xem, không gửi đi đâu.

/// Câu báo lỗi kết nối của AC5.
const callFailedMessage = 'Không thể kết nối cuộc gọi. Vui lòng thử lại sau. (CONS_013)';

/// Dải cảnh báo mạng yếu của AC4 — không chặn, không kết thúc cuộc gọi.
const weakNetworkMessage = 'Kết nối mạng yếu — chất lượng cuộc gọi có thể giảm. (CONS_014)';

const callOverMessage = 'Cuộc gọi đã kết thúc.';

/// Máy khác của cùng tài khoản đã nghe trước (DFOI-362): push `CALL_ANSWERED`, hoặc `join` trả 409.
const answeredElsewhereMessage = 'Cuộc gọi đã được nghe trên thiết bị khác.';

/// DFOI-370: người được gọi đang bận / không có máy nào reo được.
String calleeBusyMessage({required bool calleeIsPatient}) =>
    '${calleeIsPatient ? 'Bệnh nhân' : 'Dược sĩ'} đang bận hoặc không khả dụng, vui lòng gọi lại sau.';

const callPermissionMessage = 'Cần quyền micro (và camera với cuộc gọi video) để gọi. Bật trong Cài đặt rồi thử lại.';

/// Thân trả về của `POST …/calls` và `POST /calls/{id}/join`.
class CallInfo {
  final String callId, sessionId, type, roomId, userId, token;
  final int appId;
  const CallInfo({
    required this.callId,
    required this.sessionId,
    required this.type,
    required this.roomId,
    required this.appId,
    required this.userId,
    required this.token,
  });

  bool get video => type == 'VIDEO';

  factory CallInfo.fromJson(Map<String, dynamic> j) => CallInfo(
        callId: '${j['callId']}',
        sessionId: '${j['sessionId']}',
        type: '${j['type']}',
        roomId: '${j['roomId']}',
        appId: j['appId'] is num ? (j['appId'] as num).toInt() : int.parse('${j['appId']}'),
        userId: '${j['userId']}',
        token: '${j['token']}',
      );
}

/// Đủ để mở màn cuộc gọi: token đã có trong tay, bên kia là ai.
class CallLaunch {
  final CallInfo info;
  final String peerName;
  final String? peerAvatarUrl;

  /// Người bấm gọi: hiện "Đang gọi…" tới khi bên kia vào. Người nghe vào sau người gọi nên thấy
  /// luồng của người gọi gần như ngay.
  final bool outgoing;
  const CallLaunch(this.info, this.peerName, {this.outgoing = true, this.peerAvatarUrl});
}

/// Push `INCOMING_CALL` của máy chủ (BE `CallService.start`).
class IncomingCall {
  final String callId, sessionId, callType, callerName;
  const IncomingCall(this.callId, this.sessionId, this.callType, this.callerName);
  bool get video => callType == 'VIDEO';

  static IncomingCall? fromData(Map<String, dynamic> d) {
    final id = d['callId'];
    if (id is! String || id.isEmpty) return null;
    return IncomingCall(id, '${d['sessionId'] ?? ''}', '${d['callType'] ?? 'VOICE'}',
        '${d['callerName'] ?? ''}'.isEmpty ? 'Bên kia' : '${d['callerName']}');
  }

  /// Payload của thông báo: `INCOMING_CALL:callId:sessionId:callType:callerName` — tên có thể chứa
  /// dấu `:` nên đứng cuối.
  String toPayload(String type) => '$type:$callId:$sessionId:$callType:$callerName';

  static IncomingCall? fromPayload(String payload) {
    final p = payload.split(':');
    if (p.length < 5 || p[1].isEmpty) return null;
    return IncomingCall(p[1], p[2], p[3], p.sublist(4).join(':'));
  }
}

/// Ba endpoint của BE `CallController`. `ConsultationApi` là bản thật; test truyền bản giả.
abstract interface class CallBackend {
  /// `type`: VOICE | VIDEO. Lỗi là `ConsultationException` với câu đã dịch.
  Future<CallInfo> startCall(String sessionId, String type);
  Future<CallInfo> joinCall(String callId);

  /// Gác máy và từ chối đều là cái này; gọi lại vô hại.
  Future<void> endCall(String callId);
}

/// Một cuộc gọi trong phiên (DFOI-367). Thời lượng chỉ lấy từ máy chủ (`connected_seconds`).
class CallLogEntry {
  final String callId, type, outcome, initiatedBy; // outcome: COMPLETED | MISSED | CANCELLED | ONGOING
  final DateTime startedAt;
  final DateTime? connectedAt, endedAt;
  final int connectedSeconds;
  const CallLogEntry({
    required this.callId,
    required this.type,
    required this.startedAt,
    required this.outcome,
    required this.connectedSeconds,
    required this.initiatedBy,
    this.connectedAt,
    this.endedAt,
  });

  bool get video => type == 'VIDEO';

  factory CallLogEntry.fromJson(Map<String, dynamic> j) {
    DateTime? t(Object? v) => v is String ? DateTime.parse(v).toLocal() : null;
    return CallLogEntry(
      callId: '${j['callId']}',
      type: '${j['type']}',
      startedAt: t(j['startedAt']) ?? DateTime.now(),
      connectedAt: t(j['connectedAt']),
      endedAt: t(j['endedAt']),
      connectedSeconds: (j['connectedSeconds'] as num?)?.toInt() ?? 0,
      initiatedBy: '${j['initiatedBy'] ?? ''}',
      outcome: '${j['outcome'] ?? 'MISSED'}',
    );
  }
}

class CallLog {
  final List<CallLogEntry> calls;
  final int totalConnectedSeconds, count;
  final PlanAllowance? plan; // DFOI-377: phiên dùng lượt; phiên trả phí: null
  const CallLog(this.calls, this.totalConnectedSeconds, this.count, [this.plan]);
  static const empty = CallLog([], 0, 0);

  factory CallLog.fromJson(Map<String, dynamic> j) => CallLog(
        [for (final c in (j['calls'] as List? ?? const [])) CallLogEntry.fromJson(c as Map<String, dynamic>)],
        (j['totalConnectedSeconds'] as num?)?.toInt() ?? 0,
        (j['count'] as num?)?.toInt() ?? 0,
        PlanAllowance.fromJson(j['plan']),
      );
}

/// DFOI-377: quỹ thời gian của phiên dùng lượt, theo máy chủ (099). Phiên trả phí: null.
class PlanAllowance {
  final String source; // TRIAL | GROUP_QUOTA
  final int callMinutes, units, limitSeconds, usedSeconds;
  final bool canExtend;
  const PlanAllowance({
    required this.source,
    required this.callMinutes,
    required this.units,
    required this.limitSeconds,
    required this.usedSeconds,
    required this.canExtend,
  });

  static PlanAllowance? fromJson(Object? v) {
    if (v is! Map) return null;
    int n(String k) => (v[k] as num?)?.toInt() ?? 0;
    return PlanAllowance(
      source: '${v['source']}',
      callMinutes: n('callMinutes'),
      units: n('units'),
      limitSeconds: n('limitSeconds'),
      usedSeconds: n('usedSeconds'),
      canExtend: v['canExtend'] == true,
    );
  }
}

/// Đồng hồ trên màn chỉ để xem: chạy xuống từ lần đọc máy chủ gần nhất, không bao giờ được lưu.
int planRemainingSeconds(PlanAllowance p, DateTime readAt, DateTime now) {
  final left = p.limitSeconds - p.usedSeconds - now.difference(readAt).inSeconds;
  return left < 0 ? 0 : left;
}

/// Đếm ngược từ 1:30 trước khi hết quỹ thời gian của phiên (về 0 thì màn gọi tự gác máy).
String? planWarning(int remaining) =>
    remaining <= 90 ? 'Cuộc gọi sẽ kết thúc sau ${formatCallDuration(remaining)}' : null;

/// mm:ss dưới 1 giờ, h:mm:ss từ 1 giờ.
String formatCallDuration(int seconds) {
  String two(int v) => v.toString().padLeft(2, '0');
  return seconds >= 3600
      ? '${seconds ~/ 3600}:${two(seconds ~/ 60 % 60)}:${two(seconds % 60)}'
      : '${two(seconds ~/ 60)}:${two(seconds % 60)}';
}

String callLogLabel(CallLogEntry e) {
  final kind = e.video ? 'Cuộc gọi video' : 'Cuộc gọi thoại';
  return switch (e.outcome) {
    'COMPLETED' => '$kind · ${formatCallDuration(e.connectedSeconds)}',
    'ONGOING' => '$kind · đang diễn ra',
    'CANCELLED' => '$kind đã huỷ',
    _ => '$kind nhỡ',
  };
}
