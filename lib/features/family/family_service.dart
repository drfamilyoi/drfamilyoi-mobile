import 'dart:async';
import 'dart:math';
import 'package:http/http.dart' as http;
import '../auth/session_guard.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../ai/ai_chat_api.dart' show aiBackendUrl;
import '../rx/medication_tasks.dart';
import '../../data/models/family_relationships_model.dart';
import '../../data/models/family_invites_model.dart';
import '../../data/models/users_model.dart';

SupabaseClient get _db => Supabase.instance.client;
String get _uid => _db.auth.currentUser!.id;

/// One hosted group. Capacity and total people (including host) come from the server.
class FamilyGroup {
  final String id, name;
  final bool frozen;
  final int capacity, memberCount;
  const FamilyGroup(this.id, this.name, this.frozen, this.capacity, this.memberCount);
}

/// ponytail: nhóm đang chọn ở S11; S12/S52 đọc lại thay vì truyền qua route. Null = nhóm đầu
/// (máy chủ tự chọn nhóm đầu khi lời mời không kèm nhóm).
String? _selectedGroupId, _selectedAccount;
bool get familyClientAvailable {
  try { Supabase.instance.client; return true; } catch (_) { return false; }
}
String? get familyAccountId => familyClientAvailable ? _db.auth.currentUser?.id : null;
String? get selectedGroupId => _selectedAccount == familyAccountId ? _selectedGroupId : null;
set selectedGroupId(String? id) { _selectedAccount = familyAccountId; _selectedGroupId = id; }
final _familyChanges = StreamController<void>.broadcast(sync: true);
Stream<void> get familyChanges => _familyChanges.stream;
void resetFamilyContext() { selectedGroupId = null; }
void _membershipChanged() { resetFamilyContext(); _familyChanges.add(null); }

const inviteForbiddenText = 'Chỉ chủ nhóm hoặc phó nhóm mới có thể mời thành viên.';
const alreadyInGroupText = 'Bạn đang ở trong một nhóm. Hãy rời nhóm hiện tại trước khi tham gia nhóm mới.';
const groupFullText = 'Nhóm đã đủ 6 thành viên.';
const disbandWarningText = 'Giải tán nhóm sẽ gỡ toàn bộ thành viên và kết thúc quyền lợi dùng chung của họ. '
    'Gói đăng ký vẫn thuộc chủ nhóm. Nếu gói có lượt gọi dùng chung, số lượt còn lại vẫn thuộc chủ nhóm. '
    'Tài khoản và dữ liệu sức khỏe của mọi người vẫn được giữ.';

/// Invite expiry as shown next to the code: device-local time, `dd-MM-yyyy HH:mm` (Fu 18/11).
/// `expires_at` arrives in UTC; printing it raw showed `yyyy-MM-dd` and a time 7 hours behind.
String inviteExpiryText(DateTime t) {
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.day)}-${two(l.month)}-${l.year} ${two(l.hour)}:${two(l.minute)}';
}

class FamilyContext {
  final String id, name, hostId, role;
  final int capacity, memberCount;
  /// Migration 130 (DFOI-439): a member the host made "phó nhóm". False before 130 runs.
  final bool isDeputy;
  const FamilyContext(this.id, this.name, this.hostId, this.role, this.capacity, this.memberCount,
      {this.isDeputy = false});
  bool get isHost => role == 'HOST';
  /// Host or deputy: may invite and look after the other members' medication.
  bool get canManage => isHost || isDeputy;
  bool get full => memberCount >= capacity;
  factory FamilyContext.fromJson(Map<String, dynamic> r) => FamilyContext(
    r['id'] as String, r['name'] as String, r['host_id'] as String, r['role'] as String,
    (r['capacity'] as num).toInt(), (r['member_count'] as num).toInt(),
    isDeputy: r['role'] != 'HOST' && r['is_deputy'] == true);
}

/// What a deputy may and may not do, shown on S52 to the host and to the deputy.
const deputyPowersText = 'Phó nhóm được mời thành viên, thu hồi lời mời, xem thuốc và lịch uống của các thành viên khác, '
    'thêm và sửa thuốc cho người cho phép chỉnh sửa. Chỉ chủ nhóm mới xoá thành viên, chia nhóm nhỏ, '
    'đổi quyền dùng gói, đặt phó nhóm và giải tán nhóm.';

void ensureFamilyAccount(String? account) {
  if (account != familyAccountId) throw StateError('Tài khoản đã thay đổi. Vui lòng tải lại.');
}

Future<FamilyContext?> loadFamilyContext() async {
  final account = familyAccountId;
  if (account == null) return null;
  final row = await _db.rpc('my_family_context');
  ensureFamilyAccount(account);
  return row == null ? null : FamilyContext.fromJson(Map<String, dynamic>.from(row as Map));
}

Future<FamilyContext> requireInviteContext() async {
  final group = await loadFamilyContext();
  if (group == null || !group.canManage) throw Exception(inviteForbiddenText);
  if (group.full) throw const PostgrestException(message: 'GROUP_FULL');
  selectedGroupId = group.id;
  return group;
}

/// Gắn vào từng FamilyRelationshipsModel do loadMyFamily/loadJoinedGroup trả về (model sinh từ schema).
final memberLocked = Expando<bool>('memberLocked');
final memberGroup = Expando<String>('memberGroup');
final memberSection = Expando<String>('memberSection');
final memberDeputy = Expando<bool>('memberDeputy');

/// Relationship ids of the deputies in the caller's group (130). Empty before 130 or on any error.
Future<Set<String>> loadDeputies() async {
  try {
    final rows = await _db.rpc('family_deputies') as List;
    return {for (final r in rows) '${r['rel_id']}'};
  } catch (_) {
    return const {};
  }
}

/// Host only (server checks, 403 otherwise).
Future<void> setMemberDeputy(String relationshipId, bool deputy) async {
  final account = familyAccountId;
  await _db.rpc('set_family_deputy', params: {'p_rel': relationshipId, 'p_deputy': deputy});
  ensureFamilyAccount(account);
  _familyChanges.add(null);
}

/// Suggested sections for grouping members (migration 125). Free text; null = "Chung".
const memberSectionPresets = ['Nhà nội', 'Nhà ngoại', 'Người lớn', 'Trẻ em'];
const memberSectionDefault = 'Chung';
const memberSectionMaxLength = 40;

/// Section of every member in the caller's group. Before migration 125 (or on any error) this is
/// empty and the app shows one flat list, so sections never block reading the family.
Future<Map<String, String>> loadMemberSections() async {
  try {
    final rows = await _db.rpc('family_member_sections') as List;
    return {
      for (final r in rows)
        if ((r['section'] as String?)?.trim().isNotEmpty == true) '${r['rel_id']}': (r['section'] as String).trim(),
    };
  } catch (_) {
    return const {};
  }
}

Future<List<(FamilyRelationshipsModel, UsersModel)>> _withSections(
    List<(FamilyRelationshipsModel, UsersModel)> members) async {
  if (members.isEmpty) return members;
  final (sections, deputies) = await (loadMemberSections(), loadDeputies()).wait;
  for (final m in members) {
    memberSection[m.$1] = sections[m.$1.id];
    memberDeputy[m.$1] = deputies.contains(m.$1.id);
  }
  return members;
}

/// Host only (server checks, 403 otherwise). Blank clears the section.
Future<void> setMemberSection(String relationshipId, String? section) async {
  final account = familyAccountId;
  await _db.rpc('set_family_member_section', params: {'p_rel': relationshipId, 'p_section': section?.trim() ?? ''});
  ensureFamilyAccount(account);
  _familyChanges.add(null);
}

/// Members grouped by section, in first-seen order of [memberSectionPresets] then custom names, with
/// unsectioned members last under [memberSectionDefault]. One entry when nobody has a section.
List<(String, List<T>)> groupBySection<T>(List<T> members, String? Function(T) sectionOf) {
  final buckets = <String, List<T>>{};
  for (final m in members) {
    buckets.putIfAbsent(sectionOf(m) ?? memberSectionDefault, () => []).add(m);
  }
  int rank(String s) {
    if (s == memberSectionDefault) return 1 << 20;
    final i = memberSectionPresets.indexOf(s);
    return i >= 0 ? i : memberSectionPresets.length;
  }
  final keys = buckets.keys.toList()..sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    return r != 0 ? r : a.compareTo(b);
  });
  return [for (final k in keys) (k, buckets[k]!)];
}

Future<List<FamilyGroup>> loadMyGroups() async {
  final group = await loadFamilyContext();
  return group == null || !group.isHost ? [] : [
    FamilyGroup(group.id, group.name, false, group.capacity, group.memberCount),
  ];
}

/// Reject a mixed snapshot if membership changes between Data API requests.
Future<List<dynamic>> loadFamilySnapshot() async {
  final account = familyAccountId;
  final before = await loadFamilyContext();
  final data = await Future.wait<dynamic>([
    before?.isHost == true ? loadMyFamily() : Future.value(<(FamilyRelationshipsModel, UsersModel)>[]),
    before != null && !before.isHost ? loadJoinedGroup() : Future.value(null),
    Future<FamilyInvitesModel?>.value(null),
    before?.isHost == true && account != null ? _loadOwnAvatar(account) : Future<String?>.value(null),
  ]);
  ensureFamilyAccount(account);
  final after = await loadFamilyContext();
  ensureFamilyAccount(account);
  if (before?.id != after?.id || before?.role != after?.role) {
    throw StateError('Nhóm đã thay đổi. Vui lòng tải lại.');
  }
  final rows = before?.isHost == true
      ? data[0] as List
      : (data[1] as Map<String, dynamic>?)?['members'] as List?;
  if (after != null && (rows == null || rows.length + 1 != after.memberCount)) {
    throw StateError('Thành viên đã thay đổi. Vui lòng tải lại.');
  }
  final groups = <FamilyGroup>[
    if (after?.isHost == true) FamilyGroup(after!.id, after.name, false, after.capacity, after.memberCount),
  ];
  return [data[0], data[1], data[2], groups, data[3]];
}

Future<String?> _loadOwnAvatar(String account) async {
  try {
    final row = await _db.from('users').select('avatar_url').eq('id', account).maybeSingle();
    return row?['avatar_url'] as String?;
  } catch (_) {
    return null;
  }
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

/// Server enforces cross-role account occupancy on every plan.
Future<String> createFamilyGroup(String name) async {
  final account = familyAccountId;
  final id = '${await _db.rpc('create_family_group', params: {'p_name': name})}';
  ensureFamilyAccount(account);
  _membershipChanged();
  return id;
}

/// DFOI-38: Family Group CRUD.
/// ponytail: minimum viable implementation leveraging RLS.

/// Lấy danh sách thành viên trong nhóm do mình làm chủ (host).
Future<List<(FamilyRelationshipsModel, UsersModel)>> loadMyFamily() async {
  if (_db.auth.currentUser == null) return [];
  final account = familyAccountId;
  
  final membersData = await _db.rpc('get_family_group_members', params: {'cg_id': _uid}) as List;
  ensureFamilyAccount(account);
  
  return _withSections(membersData.map((m) {
    final rel = FamilyRelationshipsModel.fromJson({
      'id': m['rel_id'],
      'caregiver_id': m['caregiver_id'],
      'patient_id': m['patient_id'],
      'relationship': m['relationship'],
      'can_edit': m['can_edit'],
      'created_at': m['created_at'],
      'leave_requested': false, // 342/206: no host-approval state in the current flow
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
  }).toList());
}

/// Người chủ nhóm (hoặc phó nhóm, 130) được thêm và sửa thuốc hộ (S13, S19). Thành viên thường thì rỗng.
typedef MedicationOwner = ({String id, String name});

Future<List<MedicationOwner>> loadEditableMembers() async {
  final group = await loadFamilyContext();
  if (group == null || !group.canManage) return const [];
  return [
    for (final (rel, user) in await _managedMembers(group))
      if (rel.canEdit == true && memberLocked[rel] != true) (id: user.id, name: user.fullName),
  ];
}

/// The members a host or deputy looks after: every member for the host; for a deputy everyone but
/// themself (the host has no member row, so the host's own data stays private).
Future<List<(FamilyRelationshipsModel, UsersModel)>> _managedMembers(FamilyContext group) async {
  if (group.isHost) return loadMyFamily();
  if (!group.isDeputy) return const [];
  final joined = await loadJoinedGroup();
  final me = familyAccountId;
  final members = (joined?['members'] as List<(FamilyRelationshipsModel, UsersModel)>?) ?? const [];
  return [for (final m in members) if (m.$2.id != me) m];
}

/// Hôm nay của một thành viên cho S16. [doses] null = bị khoá hoặc không tải được.
typedef MemberToday = ({String id, String name, String relationship, bool locked, List<TodayDose>? doses, String? avatarUrl});

/// S16 (DFOI-311): liều hôm nay của mọi thành viên trong nhóm mình làm chủ, hoặc (phó nhóm, 130) của
/// các thành viên khác. Thành viên bị khoá vẫn có dòng (không gọi RPC: can_access_patient từ chối họ).
Future<List<MemberToday>> loadFamilyToday() async {
  final group = await loadFamilyContext();
  final members = group == null ? const <(FamilyRelationshipsModel, UsersModel)>[] : await _managedMembers(group);
  return Future.wait(members.map((m) async {
    final locked = memberLocked[m.$1] == true;
    List<TodayDose>? doses;
    if (!locked) {
      try {
        doses = await MedicationTasks.fetchToday(patientId: m.$2.id);
      } catch (_) {} // một người lỗi không làm hỏng cả màn
    }
    return (id: m.$2.id, name: m.$2.fullName, relationship: m.$1.relationship ?? 'Thành viên', locked: locked, doses: doses, avatarUrl: m.$2.avatarUrl);
  }));
}

/// S13: tuân thủ [days] ngày gần nhất (058). RPC chạy quyền người gọi, RLS chặn người ngoài nhóm.
Future<Map<String, dynamic>> loadMemberAdherence(String memberId, int days) async =>
    Map<String, dynamic>.from(
        await _db.rpc('get_member_adherence', params: {'p_member_id': memberId, 'p_days': days}) as Map);

/// Lấy thông tin nhóm mà mình đang tham gia dưới tư cách thành viên (BR-17: tối đa 1 nhóm).
Future<Map<String, dynamic>?> loadJoinedGroup() async {
  if (_db.auth.currentUser == null) return null;
  final account = familyAccountId;
  final context = await loadFamilyContext();
  if (context == null || context.isHost) return null;
  // Lấy thông tin caregiver (chủ nhóm)
  final rows = await _db
      .from('family_relationships')
      // Not `caregiver_id(*)`: 051 hides users.fcm_token, and `*` asks for it → "permission denied for table users".
      .select('*, caregiver:caregiver_id(id, email, full_name, role, avatar_url, created_at, updated_at, '
          'phone, address, deleted_at, rating_avg, rating_count), group:group_id(name)')
      .eq('patient_id', account!)
      .limit(1);
      
  if (rows.isEmpty) return null;
  final r = rows.first;
  final caregiver = UsersModel.fromJson(r['caregiver'] as Map<String, dynamic>);
  final caregiverId = r['caregiver_id'] as String;

  // Lấy toàn bộ thành viên trong nhóm (bỏ qua RLS)
  final membersData = await _db.rpc('get_family_group_members', params: {'cg_id': caregiverId}) as List;
  ensureFamilyAccount(account);
  
  final members = membersData.map((m) {
    final rel = FamilyRelationshipsModel.fromJson({
      'id': m['rel_id'],
      'caregiver_id': m['caregiver_id'],
      'patient_id': m['patient_id'],
      'relationship': m['relationship'],
      'can_edit': m['can_edit'],
      'created_at': m['created_at'],
      'leave_requested': false, // 342/206: no host-approval state in the current flow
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
  await _withSections(members);

  return {
    'caregiver': caregiver,
    'members': members,
    'groupName': (r['group'] as Map<String, dynamic>?)?['name'] as String?,
    'capacity': context.capacity,
    'groupId': context.id,
    'isDeputy': context.isDeputy,
  };
}

/// Đuổi thành viên hoặc tự rời nhóm (tuỳ vào ai đang đăng nhập).
Future<void> removeFamilyMember(String relationshipId) async {
  final account = familyAccountId;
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
  ensureFamilyAccount(account);
  _membershipChanged();
}

/// Gửi yêu cầu xin rời nhóm (dành cho thành viên)
Future<void> requestLeaveFamilyMember(String relationshipId) async {
  await removeFamilyMember(relationshipId);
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
  final gid = groupId ?? selectedGroupId;
  var q = _db
      .from('family_invites')
      .select()
      .isFilter('invitee_id', null) // mã/QR chung, không phải lời mời email
      .eq('status', 'pending')
      .gt('expires_at', DateTime.now().toUtc().toIso8601String());
  // A group's invites are the host's rows; RLS shows them to the host and (130) its deputies.
  q = gid != null ? q.eq('group_id', gid) : q.eq('caregiver_id', _uid);
  final row = await q.order('created_at', ascending: false).limit(1).maybeSingle();
  return row == null ? null : FamilyInvitesModel.fromJson(row);
}

/// Tạo lời mời mới bằng link/QR
Future<FamilyInvitesModel> createInvite() async {
  final account = familyAccountId;
  final group = await requireInviteContext();
  ensureFamilyAccount(account);
  final chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  // Token mời = quyền vào nhóm, dùng lại được trong 24 giờ, accept_family_invite không
  // giới hạn số lần thử: 10 ký tự (36^10) để không dò được, 6 ký tự (36^6) thì dò được.
  final rnd = Random.secure();
  final token = 'DFOI-${List.generate(10, (i) => chars[rnd.nextInt(chars.length)]).join()}';

  // A deputy cannot insert invite rows (they belong to the host): 130's RPC does it for them.
  if (!group.isHost) {
    final row = await _db.rpc('create_family_invite_code', params: {'p_token': token, 'p_group': group.id});
    ensureFamilyAccount(account);
    return FamilyInvitesModel.fromJson(Map<String, dynamic>.from(row as Map));
  }
  final row = await _db.from('family_invites').insert({
    'caregiver_id': _uid,
    'token': token,
    'expires_at': DateTime.now().add(const Duration(hours: 24)).toUtc().toIso8601String(),
    'group_id': group.id,
  }).select().single();
  ensureFamilyAccount(account);
  
  return FamilyInvitesModel.fromJson(row);
}

/// Revokes a pending invite (code/QR or email). RLS lets only the host do it; an update
/// that matches no pending row (already used, expired or someone else's) returns no row,
/// so throw instead of reporting success (C1.6).
Future<void> revokeInvite(String id) async {
  final row = await _db
      .from('family_invites')
      .update({'status': 'revoked'})
      .eq('id', id)
      .eq('status', 'pending')
      .select('id')
      .maybeSingle();
  if (row == null) throw const PostgrestException(message: 'INVITE_INVALID');
}

typedef SentEmailInvite = ({String id, String email, DateTime? createdAt, DateTime? expiresAt});

Future<List<SentEmailInvite>> loadSentEmailInvites({String? groupId}) async {
  if (_db.auth.currentUser == null) return [];
  final gid = groupId ?? selectedGroupId;
  final List rows;
  try {
    rows = await _db.rpc('sent_family_email_invites', params: {'p_group': gid}) as List;
  } on PostgrestException catch (e) {
    if (e.code != 'PGRST202') rethrow;
    // DB without 196: the invites still load, only without the address typed when sending.
    var q = _db.from('family_invites').select('id, created_at, expires_at').not('invitee_id', 'is', null)
        .eq('status', 'pending').gt('expires_at', DateTime.now().toUtc().toIso8601String());
    q = gid != null ? q.eq('group_id', gid) : q.eq('caregiver_id', _uid);
    final old = await q.order('created_at', ascending: false);
    return [
      for (final row in old)
        (id: row['id'] as String, email: '', createdAt: DateTime.tryParse('${row['created_at']}'),
          expiresAt: DateTime.tryParse('${row['expires_at']}')),
    ];
  }
  return [
    for (final row in rows)
      (
        id: row['id'] as String,
        email: row['email'] as String? ?? '',
        createdAt: DateTime.tryParse('${row['createdAt']}'),
        expiresAt: DateTime.tryParse('${row['expiresAt']}'),
      ),
  ];
}

/// Mời một người bằng email (043). Chỉ tạo lời mời chờ: người đó phải mở app và chấp
/// nhận (S11) thì mới vào nhóm. Email chưa có tài khoản thì ném lỗi có câu tiếng Việt.
Future<void> inviteByEmail(String email) async {
  final account = familyAccountId;
  final group = await requireInviteContext();
  ensureFamilyAccount(account);
  final id = await _db.rpc('invite_family_member_by_email', params: {'p_email': email.trim(), 'p_group': group.id});
  // Push cho người được mời. Không chờ, lỗi bỏ qua: lời mời đã nằm ở S11 của họ.
  if (id is String) unawaited(notifyInvitee(id, token: _db.auth.currentSession?.accessToken));
}

/// POST /family/invites/{id}/notify trên BE (giữ key FCM): báo cho người được mời. BE chỉ
/// nhận lời mời chờ của chính người gọi và tối đa một push mỗi 10 phút cho một lời mời.
/// Không bao giờ ném — đây chỉ là lời nhắc thêm.
Future<void> notifyInvitee(String inviteId, {String? token, http.Client? client, String baseUrl = aiBackendUrl}) async {
  if (token == null || token.isEmpty) return;
  final c = client ?? SessionGuardClient();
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
  final account = familyAccountId;
  await _db.rpc('accept_family_invite', params: {
    'invite_token': token,
    'patient_relationship': relationship.trim(),
  });
  ensureFamilyAccount(account);
  _membershipChanged();
}

/// DFOI-421: lời mời nhìn từ phía người được mời, trước khi bấm "Tham gia" (migration 126).
class InvitePreview {
  final String status; // OK | INVITE_INVALID | ALREADY_IN_GROUP | GROUP_FULL
  final String? groupName, hostName;
  final int? memberCount, capacity;
  const InvitePreview({required this.status, this.groupName, this.hostName, this.memberCount, this.capacity});

  bool get ok => status == 'OK';

  factory InvitePreview.fromJson(Map<String, dynamic> j) => InvitePreview(
        status: j['status'] as String,
        groupName: j['groupName'] as String?,
        hostName: j['hostName'] as String?,
        memberCount: (j['memberCount'] as num?)?.toInt(),
        capacity: (j['capacity'] as num?)?.toInt(),
      );
}

Future<InvitePreview> previewInvite(String token) async {
  final row = await _db.rpc('family_invite_preview', params: {'p_token': token});
  return InvitePreview.fromJson(Map<String, dynamic>.from(row as Map));
}

Future<void> disbandFamilyGroup(String groupId) async {
  final account = familyAccountId;
  await _db.rpc('disband_family_group', params: {'p_group': groupId});
  ensureFamilyAccount(account);
  _membershipChanged();
}

/// Người được mua hộ: thành viên nhóm mình làm chủ, chưa bị tạm khoá, chủ nhóm được sửa thuốc của họ — cùng luật
/// order_create / prescription_purchase_submit (187), vì thuốc nhận được vào lịch uống của họ.
Future<List<({String id, String name})>> hostMembers() async {
  final group = await loadFamilyContext();
  if (group == null || !group.isHost) return const [];
  return [
    for (final (rel, user) in await loadMyFamily())
      if (rel.canEdit == true && memberLocked[rel] != true) (id: user.id, name: user.fullName),
  ];
}
