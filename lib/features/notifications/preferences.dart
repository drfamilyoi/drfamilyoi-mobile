// DFOI-361 phần 2 · tuỳ chọn push. Chỉ ba loại tắt được; không có hàng = bật hết (089).
import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class NotificationPrefs {
  final bool medicationReminders, consultationMessages, promotions;
  const NotificationPrefs({this.medicationReminders = true, this.consultationMessages = true, this.promotions = true});

  static SupabaseClient get _db => Supabase.instance.client;

  static Future<NotificationPrefs> load() async {
    final r = await _db.from('notification_preferences')
        .select('medication_reminders, consultation_messages, promotions').maybeSingle();
    if (r == null) return const NotificationPrefs();
    return NotificationPrefs(medicationReminders: r['medication_reminders'] as bool,
        consultationMessages: r['consultation_messages'] as bool, promotions: r['promotions'] as bool);
  }

  Future<void> save() => _db.from('notification_preferences').upsert({
        'user_id': _db.auth.currentUser!.id,
        'medication_reminders': medicationReminders,
        'consultation_messages': consultationMessages,
        'promotions': promotions,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });

  NotificationPrefs copyWith({bool? medicationReminders, bool? consultationMessages, bool? promotions}) =>
      NotificationPrefs(medicationReminders: medicationReminders ?? this.medicationReminders,
          consultationMessages: consultationMessages ?? this.consultationMessages,
          promotions: promotions ?? this.promotions);
}

/// Dùng chung cho S44 và P36: tải khi mở, lưu ngay khi gạt, lỗi thì trả lại giá trị cũ.
mixin NotificationPrefsState<W extends StatefulWidget> on State<W> {
  NotificationPrefs prefs = const NotificationPrefs();

  /// Màn tự báo kết quả bằng toast của nó.
  void prefsToast(String message, {bool error = false});

  @override
  void initState() {
    super.initState();
    // Lỗi (mất mạng, chưa đăng nhập) thì giữ mặc định: bật hết, đúng như không có hàng.
    NotificationPrefs.load().then((p) { if (mounted) setState(() => prefs = p); }, onError: (_) {});
  }

  Future<void> setPrefs(NotificationPrefs p) async {
    final old = prefs;
    setState(() => prefs = p);
    try {
      await p.save();
      if (mounted) prefsToast('Tùy chọn thông báo đã được lưu.');   // NOTI_002
    } catch (_) {
      if (mounted) { setState(() => prefs = old); prefsToast('Không lưu được, thử lại sau.', error: true); }
    }
  }
}
