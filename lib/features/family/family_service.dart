import 'dart:math';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../data/models/family_relationships_model.dart';
import '../../data/models/family_invites_model.dart';
import '../../data/models/users_model.dart';

SupabaseClient get _db => Supabase.instance.client;
String get _uid => _db.auth.currentUser!.id;

/// DFOI-38: Family Group CRUD.
/// ponytail: minimum viable implementation leveraging RLS.

/// Kiểm tra xem user có phải là chủ nhóm không (dù nhóm không có thành viên nào khác)
Future<bool> hasHostedGroup() async {
  if (_db.auth.currentUser == null) return false;
  // Chủ nhóm nếu có người khác trong nhóm
  final countRel = await _db.from('family_relationships').select('id').eq('caregiver_id', _uid).limit(1);
  if (countRel.isNotEmpty) return true;
  // Hoặc nếu đã từng tạo lời mời (có nghĩa là đã tạo nhóm)
  final countInv = await _db.from('family_invites').select('id').eq('caregiver_id', _uid).limit(1);
  return countInv.isNotEmpty;
}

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
    final user = UsersModel.fromJson({
      'id': m['patient_id'],
      'email': m['patient_email'],
      'full_name': m['patient_full_name'],
      'avatar_url': m['patient_avatar_url'],
    });
    return (rel, user);
  }).toList();
}

/// Lấy thông tin nhóm mà mình đang tham gia dưới tư cách thành viên (BR-17: tối đa 1 nhóm).
Future<Map<String, dynamic>?> loadJoinedGroup() async {
  if (_db.auth.currentUser == null) return null;
  // Lấy thông tin caregiver (chủ nhóm)
  final rows = await _db
      .from('family_relationships')
      .select('*, caregiver:caregiver_id(*)')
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
  };
}

/// Thêm thành viên vào nhóm.
Future<void> addFamilyMember({
  required String patientId,
  required String relationship,
  bool canEdit = false,
}) async {
  // Bỏ qua RLS "chỉ patient được insert" bằng RPC.
  await _db.rpc('force_add_family_member', params: {
    'caregiver_uuid': _uid,
    'patient_uuid': patientId,
    'rel': relationship.trim(),
  });
}

/// Sửa quan hệ hoặc quyền của thành viên.
Future<void> updateFamilyMember(
  String relationshipId, {
  required String relationship,
  required bool canEdit,
}) async {
  await _db
      .from('family_relationships')
      .update({
        'relationship': relationship.trim(),
        'can_edit': canEdit,
      })
      .eq('id', relationshipId)
      .eq('caregiver_id', _uid);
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

/// Tìm người dùng theo email để mời (minimum viable for ponytail).
Future<UsersModel?> findUserByEmail(String email) async {
  // Bỏ qua RLS bằng RPC để chỉ lấy ID mà không lộ thông tin khác.
  final res = await _db.rpc('get_user_id_by_email', params: {'email_address': email});
  if (res == null) return null;
  
  return UsersModel(id: res as String, email: email, fullName: '');
}

/// Lấy lời mời đang active (nếu có)
Future<FamilyInvitesModel?> getActiveInvite() async {
  if (_db.auth.currentUser == null) return null;
  final row = await _db
      .from('family_invites')
      .select()
      .eq('caregiver_id', _uid)
      .eq('status', 'pending')
      .gt('expires_at', DateTime.now().toUtc().toIso8601String())
      .order('created_at', ascending: false)
      .limit(1)
      .maybeSingle();
  return row == null ? null : FamilyInvitesModel.fromJson(row);
}

/// Tạo lời mời mới bằng link/QR
Future<FamilyInvitesModel> createInvite() async {
  final chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  final rnd = Random();
  final token = 'DFOI-${List.generate(6, (i) => chars[rnd.nextInt(chars.length)]).join()}';
  
  final row = await _db.from('family_invites').insert({
    'caregiver_id': _uid,
    'token': token,
    'expires_at': DateTime.now().add(const Duration(hours: 24)).toUtc().toIso8601String(),
  }).select().single();
  
  return FamilyInvitesModel.fromJson(row);
}

/// Thu hồi lời mời
Future<void> revokeInvite(String id) async {
  await _db.from('family_invites').update({'status': 'revoked'}).eq('id', id);
}

/// Chấp nhận lời mời tham gia nhóm
Future<void> acceptInvite(String token, String relationship) async {
  await _db.rpc('accept_family_invite', params: {
    'invite_token': token,
    'patient_relationship': relationship.trim(),
  });
}
