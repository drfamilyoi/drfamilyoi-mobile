import 'dart:async';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../ai/ai_chat_api.dart' show aiBackendUrl;
import '../rx/medication_tasks.dart';
import '../../data/models/family_relationships_model.dart';
import '../../data/models/family_invites_model.dart';
import '../../data/models/users_model.dart';

SupabaseClient get _db => Supabase.instance.client;
String get _uid => _db.auth.currentUser!.id;

/// Nhóm do mình làm chủ (073): một chủ nhóm có nhiều nhóm. [frozen] và [capacity] suy từ gói
/// đang hiệu lực của chủ nhóm — gia hạn là mở lại, app không tự tính.
class FamilyGroup {
  final String id, name;
  final bool frozen;
  final int capacity, memberCount;
  const FamilyGroup(this.id, this.name, this.frozen, this.capacity, this.memberCount);
}

/// ponytail: nhóm đang chọn ở S11; S12/S52 đọc lại thay vì truyền qua route. Null = nhóm đầu
/// (máy chủ tự chọn nhóm đầu khi lời mời không kèm nhóm).
String? selectedGroupId;

/// Gắn vào từng FamilyRelationshipsModel do loadMyFamily/loadJoinedGroup trả về (model sinh từ schema).
final memberLocked = Expando<bool>('memberLocked');
final memberGroup = Expando<String>('memberGroup');

Future<List<FamilyGroup>> loadMyGroups() async {
  if (_db.auth.currentUser == null) return [];
  final rows = await _db.rpc('get_my_family_groups') as List;
  return [
    for (final r in rows)
      FamilyGroup('${r['id']}', '${r['name']}', r['frozen'] == true, (r['capacity'] as num).toInt(),
          (r['member_count'] as num).toInt()),
  ];
}

/// 080: sau bao nhiêu phút một thành viên chưa uống thì chủ nhóm được báo bỏ liều.
const alertMinutePresets = [15, 30, 60, 90];

/// Số phút nhập tay: 10–119, đúng check của 080. Không hợp lệ thì null.
int? parseAlertMinutes(String text) {
  final n = int.tryParse(text.trim());
  return n != null && n >= 10 && n <= 119 ? n : null;
}

Future<int> loadAlertMinutes(String groupId) async {
  final row = await _db.from('family_groups').select('missed_dose_alert_minutes').eq('id', groupId).single();
  return (row['missed_dose_alert_minutes'] as num).toInt();
}

/// Chỉ chủ nhóm sửa được (policy "groups host"); người khác thì RLS lọc mất dòng, không báo lỗi.
Future<void> setAlertMinutes(String groupId, int minutes) async {
  final rows = await _db
      .from('family_groups')
      .update({'missed_dose_alert_minutes': minutes})
      .eq('id', groupId)
      .select('id');
  if (rows.isEmpty) throw Exception('Không lưu được. (Bạn không phải chủ nhóm này)');
}

/// Gói Miễn phí chỉ một nhóm: máy chủ báo lỗi tiếng Việt, hiện nguyên văn.
Future<String> createFamilyGroup(String name) async => '${await _db.rpc('create_family_group', params: {'p_name': name})}';

/// DFOI-38: Family Group CRUD.
/// ponytail: minimum viable implementation leveraging RLS.

/// Lấy danh sách thành viên trong nhóm do mình làm chủ (host).
Future<List<(FamilyRelationshipsModel, UsersModel)>> loadMyFamily() async {
  if (_db.auth.currentUser == null) return [];
  
  final membersData = await _db.rpc('get_family_group_members', params: {'cg_id': _uid}) as List;
  
  return membersData.map((m) {
    final rel = FamilyRelationshipsModel.fromJson({
      'id': m['rel_id'],
      'caregiver_id': m['caregiver_id'],
      'patient_id': m['patient_id'],
      'relationship': m['relationship'],
      'can_edit': m['can_edit'],
      'created_at': m['created_at'],
      'leave_requested': m['leave_requested'],
    });
    memberLocked[rel] = m['locked'] == true;
    memberGroup[rel] = m['group_id'] as String?;
    final user = UsersModel.fromJson({
      'id': m['patient_id'],
      'email': m['patient_email'],
      'full_name': m['patient_full_name'],
      'avatar_url': m['patient_avatar_url'],
    });
    return (rel, user);
  }).toList();
}

/// Hôm nay của một thành viên cho S16. [doses] null = bị khoá hoặc không tải được.
typedef MemberToday = ({String id, String name, String relationship, bool locked, List<TodayDose>? doses});

/// S16 (DFOI-311): liều hôm nay của mọi thành viên trong các nhóm mình làm chủ. Thành viên
/// bị khoá vẫn có dòng (không gọi RPC: can_access_patient từ chối họ).
Future<List<MemberToday>> loadFamilyToday() async {
  final members = await loadMyFamily();
  return Future.wait(members.map((m) async {
    final locked = memberLocked[m.$1] == true;
    List<TodayDose>? doses;
    if (!locked) {
      try {
        doses = await MedicationTasks.fetchToday(patientId: m.$2.id);
      } catch (_) {} // một người lỗi không làm hỏng cả màn
    }
    return (id: m.$2.id, name: m.$2.fullName, relationship: m.$1.relationship ?? 'Thành viên', locked: locked, doses: doses);
  }));
}

/// S13: tuân thủ [days] ngày gần nhất (058). RPC chạy quyền người gọi, RLS chặn người ngoài nhóm.
Future<Map<String, dynamic>> loadMemberAdherence(String memberId, int days) async =>
    Map<String, dynamic>.from(
        await _db.rpc('get_member_adherence', params: {'p_member_id': memberId, 'p_days': days}) as Map);

/// Lấy thông tin nhóm mà mình đang tham gia dưới tư cách thành viên (BR-17: tối đa 1 nhóm).
Future<Map<String, dynamic>?> loadJoinedGroup() async {
  if (_db.auth.currentUser == null) return null;
  // Lấy thông tin caregiver (chủ nhóm)
  final rows = await _db
      .from('family_relationships')
      .select('*, caregiver:caregiver_id(*), group:group_id(name)')
      .eq('patient_id', _uid)
      .limit(1);
      
  if (rows.isEmpty) return null;
  final r = rows.first;
  final caregiver = UsersModel.fromJson(r['caregiver'] as Map<String, dynamic>);
  final caregiverId = r['caregiver_id'] as String;

  // Lấy toàn bộ thành viên trong nhóm (bỏ qua RLS)
  final membersData = await _db.rpc('get_family_group_members', params: {'cg_id': caregiverId}) as List;
  
  final members = membersData.map((m) {
    final rel = FamilyRelationshipsModel.fromJson({
      'id': m['rel_id'],
      'caregiver_id': m['caregiver_id'],
      'patient_id': m['patient_id'],
      'relationship': m['relationship'],
      'can_edit': m['can_edit'],
      'created_at': m['created_at'],
      'leave_requested': m['leave_requested'],
    });
    memberLocked[rel] = m['locked'] == true;
    memberGroup[rel] = m['group_id'] as String?;
    final user = UsersModel.fromJson({
      'id': m['patient_id'],
      'email': m['patient_email'],
      'full_name': m['patient_full_name'],
      'avatar_url': m['patient_avatar_url'],
    });
    return (rel, user);
  }).toList();

  return {
    'caregiver': caregiver,
    'members': members,
    'groupName': (r['group'] as Map<String, dynamic>?)?['name'] as String?,
  };
}

/// Đuổi thành viên hoặc tự rời nhóm (tuỳ vào ai đang đăng nhập).
Future<void> removeFamilyMember(String relationshipId) async {
  // RLS (nếu cấu hình đúng) sẽ chặn delete nếu không phải caregiver hoặc patient.
  // Gửi ID lên để xoá.
  final response = await _db
      .from('family_relationships')
      .delete()
      .eq('id', relationshipId)
      .select();
      
  if (response.isEmpty) {
    throw Exception('Không thể xóa thành viên. (Bạn không có quyền hoặc dữ liệu đã bị xóa)');
  }
}

/// Gửi yêu cầu xin rời nhóm (dành cho thành viên)
Future<void> requestLeaveFamilyMember(String relationshipId) async {
  await _db
      .from('family_relationships')
      .update({'leave_requested': true})
      .eq('id', relationshipId);
}

/// Chủ nhóm từ chối yêu cầu rời nhóm
Future<void> rejectLeaveRequest(String relationshipId) async {
  await _db
      .from('family_relationships')
      .update({'leave_requested': false})
      .eq('id', relationshipId);
}

/// Lấy lời mời đang active (nếu có)
Future<FamilyInvitesModel?> getActiveInvite({String? groupId}) async {
  if (_db.auth.currentUser == null) return null;
  var q = _db
      .from('family_invites')
      .select()
      .eq('caregiver_id', _uid)
      .isFilter('invitee_id', null) // mã/QR chung, không phải lời mời email
      .eq('status', 'pending')
      .gt('expires_at', DateTime.now().toUtc().toIso8601String());
  final gid = groupId ?? selectedGroupId;
  if (gid != null) q = q.eq('group_id', gid);
  final row = await q.order('created_at', ascending: false).limit(1).maybeSingle();
  return row == null ? null : FamilyInvitesModel.fromJson(row);
}

/// Tạo lời mời mới bằng link/QR
Future<FamilyInvitesModel> createInvite() async {
  final chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  // Token mời = quyền vào nhóm, dùng lại được trong 24 giờ, accept_family_invite không
  // giới hạn số lần thử: 10 ký tự (36^10) để không dò được, 6 ký tự (36^6) thì dò được.
  final rnd = Random.secure();
  final token = 'DFOI-${List.generate(10, (i) => chars[rnd.nextInt(chars.length)]).join()}';
  
  final row = await _db.from('family_invites').insert({
    'caregiver_id': _uid,
    'token': token,
    'expires_at': DateTime.now().add(const Duration(hours: 24)).toUtc().toIso8601String(),
    if (selectedGroupId != null) 'group_id': selectedGroupId,
  }).select().single();
  
  return FamilyInvitesModel.fromJson(row);
}

/// Thu hồi lời mời
Future<void> revokeInvite(String id) async {
  await _db.from('family_invites').update({'status': 'revoked'}).eq('id', id);
}

/// Mời một người bằng email (043). Chỉ tạo lời mời chờ: người đó phải mở app và chấp
/// nhận (S11) thì mới vào nhóm. Email chưa có tài khoản thì ném lỗi có câu tiếng Việt.
Future<void> inviteByEmail(String email) async {
  final id = await _db.rpc('invite_family_member_by_email', params: {'p_email': email.trim(), if (selectedGroupId != null) 'p_group': selectedGroupId});
  // Push cho người được mời. Không chờ, lỗi bỏ qua: lời mời đã nằm ở S11 của họ.
  if (id is String) unawaited(notifyInvitee(id, token: _db.auth.currentSession?.accessToken));
}

/// POST /family/invites/{id}/notify trên BE (giữ key FCM): báo cho người được mời. BE chỉ
/// nhận lời mời chờ của chính người gọi và tối đa một push mỗi 10 phút cho một lời mời.
/// Không bao giờ ném — đây chỉ là lời nhắc thêm.
Future<void> notifyInvitee(String inviteId, {String? token, http.Client? client, String baseUrl = aiBackendUrl}) async {
  if (token == null || token.isEmpty) return;
  final c = client ?? http.Client();
  try {
    await c.post(
      Uri.parse('${baseUrl.trim().replaceAll(RegExp(r'/+$'), '')}/family/invites/$inviteId/notify'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 45)); // Render ngủ dậy ~30 s
  } catch (_) {
    // ponytail: không thử lại — người nhận vẫn thấy lời mời khi mở tab Gia đình.
  } finally {
    if (client == null) c.close();
  }
}

/// Lời mời đang chờ gửi tới mình: (invite_id, token, caregiver_name, caregiver_email).
Future<List<Map<String, dynamic>>> loadMyInvites() async {
  if (_db.auth.currentUser == null) return [];
  final rows = await _db.rpc('my_family_invites') as List;
  return rows.cast<Map<String, dynamic>>();
}

Future<void> declineInvite(String inviteId) async {
  await _db.rpc('decline_family_invite', params: {'p_invite': inviteId});
}

/// Chấp nhận lời mời tham gia nhóm
Future<void> acceptInvite(String token, String relationship) async {
  await _db.rpc('accept_family_invite', params: {
    'invite_token': token,
    'patient_relationship': relationship.trim(),
  });
}
