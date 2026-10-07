import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import '../../mode_switch.dart' show rootNavigatorKey;
import '../auth/push_notification_service.dart' show familyInvitePush, openFamilyInvites;

class MedicationTasks {
  static final _notifications = FlutterLocalNotificationsPlugin();
  static SupabaseClient get _db => Supabase.instance.client;
  static const _offlineKey = 'offline_rx_actions';
  static const _lowStockThreshold = 5;
  static const _channelId = 'drfamilyoi_alarm_channel_v1';

  // MethodChannel to MainActivity — which proxies to AlarmForegroundService and native AlarmManager.
  static const _audioChannel = MethodChannel('drfamilyoi/alarm_audio');

  static bool isS25Open = false;

  static void _setupAlarmChannel() {
    _audioChannel.setMethodCallHandler((call) async {
      if (call.method == 'onAlarmTriggered') {
        final map = call.arguments is Map ? Map<String, dynamic>.from(call.arguments as Map) : <String, dynamic>{};
        final drugName = map['drug_name']?.toString() ?? 'Thuốc uống';
        final payload = map['payload']?.toString() ?? '';
        openS25Screen(drugName, payload);
      }
    });
  }

  static void openS25Screen(String drugName, String payload) {
    if (isS25Open) return;
    isS25Open = true;

    final now = DateTime.now();
    final currentTime =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    // 🐴 ponytail: extract planId & stock from payload "dose_{id}__{encodedDrug}__{planId}__{stock}"
    String planId = '';
    int stock = 10;
    if (payload.contains('__')) {
      final parts = payload.split('__');
      if (parts.length > 2) planId = parts[2];
      if (parts.length > 3) stock = int.tryParse(parts[3]) ?? 10;
    }

    rootNavigatorKey.currentState?.pushNamed('s25', arguments: {
      'time': currentTime,
      'drug_name': drugName,
      'dose_info': '1 viên · Sau ăn',
      'payload': payload,
      'plan_id': planId,
      'stock_quantity': stock,
    }).then((_) {
      isS25Open = false;
    });
  }

  static int _safeNotificationId(String key, int index) =>
      (key.hashCode.abs() + index) % 2147483647;

  // ── Audio (via AlarmForegroundService) ──────────────────────────────────────

  /// Start alarm audio by launching AlarmForegroundService.
  /// drugName / payload are forwarded so the FGS can display the correct
  /// notification and the S25 screen receives the right arguments on tap.
  static Future<void> startAlarmAudio({
    String drugName = 'Thuốc uống',
    String payload = '',
  }) async {
    try {
      await _audioChannel.invokeMethod('startAlarm', {
        'drug_name': drugName,
        'payload': payload,
      });
    } catch (_) {}
  }

  /// Stop alarm audio and dismiss AlarmForegroundService.
  static Future<void> stopAlarmAudio() async {
    try {
      await _audioChannel.invokeMethod('stopAlarm');
    } catch (_) {}
    // Also cancel any residual flutter_local_notifications banner
    try {
      await _notifications.cancelAll();
    } catch (_) {}
  }

  // ── Permissions ─────────────────────────────────────────────────────────────

  static Future<void> requestPermissions() async {
    final android = _notifications
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) {
      await android.requestNotificationsPermission();
      try { await android.requestExactAlarmsPermission(); } catch (_) {}
      try { await android.requestFullScreenIntentPermission(); } catch (_) {}
    }
  }

  // ── Init ────────────────────────────────────────────────────────────────────

  static Future<void> init() async {
    _setupAlarmChannel();
    tz.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation('Asia/Ho_Chi_Minh'));
    } catch (_) {
      try { tz.setLocalLocation(tz.UTC); } catch (_) {}
    }

    const initSettings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      ),
    );

    await _notifications.initialize(
      initSettings,
      onDidReceiveNotificationResponse: _onNotificationTap,
    );

    // Create channel via flutter_local_notifications with drfamilyoi_alarm_v1
    const sound = RawResourceAndroidNotificationSound('drfamilyoi_alarm_v1');
    const channel = AndroidNotificationChannel(
      _channelId,
      'Báo thức uống thuốc',
      description: 'Thông báo báo thức uống thuốc đúng giờ',
      importance: Importance.max,
      playSound: true,
      sound: sound,
      enableVibration: true,
      audioAttributesUsage: AudioAttributesUsage.alarm,
    );
    final android = _notifications
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) {
      try {
        await android.deleteNotificationChannel('drfamilyoi_alarm_channel_v5');
        await android.deleteNotificationChannel('drfamilyoi_alarm_channel_v6');
        await android.deleteNotificationChannel('drfamilyoi_alarm_channel_v7');
      } catch (_) {}
      await android.createNotificationChannel(channel);
    }
    await requestPermissions();

    // Check if app was opened by an alarm before Flutter engine finished booting
    try {
      final pending = await _audioChannel.invokeMethod<dynamic>('getPendingAlarm');
      if (pending != null && pending is Map) {
        final map = Map<String, dynamic>.from(pending);
        final drugName = map['drug_name']?.toString() ?? 'Thuốc uống';
        final payload = map['payload']?.toString() ?? '';
        WidgetsBinding.instance.addPostFrameCallback((_) {
          openS25Screen(drugName, payload);
        });
      }
    } catch (_) {}
    // 🐴 ponytail: auto-flush offline logs on initialization
    syncOfflineData().ignore();
  }

  // ── Notification tap handler ─────────────────────────────────────────────────

  /// Called when the user taps the banner notification (fallback path).
  /// The FGS fullScreenIntent path shows S25 directly via MainActivity.
  static void _onNotificationTap(NotificationResponse response) {
    // Cùng một plugin cho mọi thông báo cục bộ: lời mời gia đình không phải chuông thuốc.
    if (response.payload == familyInvitePush) return openFamilyInvites();
    final payload = response.payload ?? '';
    var drugName = 'Thuốc uống';
    if (payload.contains('__')) {
      final parts = payload.split('__');
      if (parts.length > 1 && parts[1].isNotEmpty) {
        drugName = Uri.decodeComponent(parts[1]);
      }
    } else if (payload.startsWith('dose_')) {
      final rest = payload.replaceFirst('dose_', '');
      if (rest.isNotEmpty && int.tryParse(rest) == null) drugName = rest;
    }
    stopAlarmAudio();
    openS25Screen(drugName, payload);
  }

  // ── Instant alarm (used by "Thử chuông ngay" button in S18/S19) ─────────────

  /// Shows alarm immediately: starts FGS (audio + fullScreenIntent + persistent notification).
  static Future<void> showInstantAlarm({
    int? id,
    required String drugName,
    String doseInfo = '1 viên · Sau ăn',
  }) async {
    final notifId = id ?? (DateTime.now().millisecondsSinceEpoch % 2147483647);
    final encodedDrug = Uri.encodeComponent(drugName);
    final payload = 'dose_${notifId}__$encodedDrug';

    // 🐴 ponytail: AlarmForegroundService handles both looping audio and high-priority notification banner
    await startAlarmAudio(drugName: drugName, payload: payload);
  }

  // ── Scheduled alarm ──────────────────────────────────────────────────────────

  /// Schedules a dose alarm at [hour]:[minute] using native Android AlarmManager.setAlarmClock()
  /// via _audioChannel. When it fires, AlarmReceiver starts AlarmForegroundService
  /// which plays drfamilyoi_alarm_v1 looping and launches S25 full-screen.
  static Future<void> scheduleDoseAlarm(
    int id,
    String drugName,
    int hour,
    int minute, {
    String planId = '',
    int remainingStock = 10,
  }) async {
    await requestPermissions();
    final now = DateTime.now();
    var target = DateTime(now.year, now.month, now.day, hour, minute);

    if (target.isBefore(now)) {
      if (target.hour == now.hour && target.minute == now.minute) {
        target = now.add(const Duration(seconds: 5));
      } else {
        target = target.add(const Duration(days: 1));
      }
    }

    var delayMs = target.difference(now).inMilliseconds;
    if (delayMs < 1000) delayMs = 1000;
    final encodedDrug = Uri.encodeComponent(drugName);
    final payload = 'dose_${id}__${encodedDrug}__${planId}__$remainingStock';

    try {
      await _audioChannel.invokeMethod('scheduleAlarm', {
        'id': id,
        'drug_name': drugName,
        'payload': payload,
        'delay_ms': delayMs,
      });
    } catch (_) {}
  }

  /// Schedule a test alarm after [delaySeconds] for lock-screen testing.
  /// Uses native AlarmManager.setAlarmClock() for guaranteed lock-screen wake up and looping audio.
  static Future<void> scheduleTestAlarm(
    String drugName, {
    int delaySeconds = 5,
  }) async {
    await requestPermissions();
    final encodedDrug = Uri.encodeComponent(drugName);
    final id = DateTime.now().millisecondsSinceEpoch % 2147483647;
    final payload = 'dose_${id}__$encodedDrug';

    try {
      await _audioChannel.invokeMethod('scheduleAlarm', {
        'id': id,
        'drug_name': drugName,
        'payload': payload,
        'delay_ms': delaySeconds * 1000,
      });
    } catch (e) {
      debugPrint('scheduleTestAlarm error: $e');
    }
  }

  // ── Refill check ─────────────────────────────────────────────────────────────

  static Future<void> checkRefill(
    int drugId,
    String drugName,
    int stockQuantity,
  ) async {
    if (stockQuantity <= _lowStockThreshold) {
      final notifId = ((drugId.abs() % 100000) + 100000) % 2147483647;
      await _notifications.show(
        notifId,
        'Sắp hết thuốc!',
        'Thuốc $drugName chỉ còn $stockQuantity đơn vị. Vui lòng mua thêm.',
        const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId, 'Báo thức uống thuốc',
            channelDescription: 'Thông báo báo thức uống thuốc đúng giờ',
            importance: Importance.high,
            priority: Priority.high,
            playSound: true,
          ),
          iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
        ),
      );
    }
  }

  // ── Dose lifecycle ───────────────────────────────────────────────────────────

  static Future<void> markDoseTaken(
    String doseId,
    String planId,
    String drugName,
    int remainingStock, {
    int doseQuantity = 1,
  }) async {
    final now = DateTime.now();
    final nowIso = now.toIso8601String();
    final todayDate = nowIso.split('T')[0];
    final nowTime = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:00';
    final qty = doseQuantity > 0 ? doseQuantity : 1;
    final newStock = remainingStock >= qty ? remainingStock - qty : 0;

    try {
      if (doseId.isNotEmpty) {
        await _db
            .from('medication_logs')
            .update({'status': 'taken', 'taken_at': nowIso})
            .eq('id', doseId);
      } else if (planId.isNotEmpty) {
        // 🐴 ponytail: if doseId is missing (e.g. from local alarm or S25), upsert log record
        final schedules = await _db
            .from('medication_schedules')
            .select('id, reminder_time')
            .eq('plan_id', planId)
            .limit(1);

        if (schedules.isNotEmpty) {
          final schedId = schedules[0]['id'];
          final schedTime = schedules[0]['reminder_time'] ?? nowTime;
          await _db.from('medication_logs').upsert({
            'schedule_id': schedId,
            'scheduled_date': todayDate,
            'scheduled_time': schedTime,
            'status': 'taken',
            'taken_at': nowIso,
          }, onConflict: 'schedule_id,scheduled_date,scheduled_time');
        }
      }

      if (planId.isNotEmpty && remainingStock > 0) {
        await _db
            .from('medication_plans')
            .update({'stock_quantity': newStock})
            .eq('id', planId);
        await checkRefill(planId.hashCode, drugName, newStock);
      }
    } catch (_) {
      // 🐴 ponytail: persist full context + taken_at timestamp for LWW offline sync
      final prefs = await SharedPreferences.getInstance();
      final actions = prefs.getStringList(_offlineKey) ?? [];
      actions.add(jsonEncode({
        'doseId': doseId,
        'planId': planId,
        'drugName': drugName,
        'remainingStock': newStock,
        'action': 'taken',
        'taken_at': nowIso,
      }));
      await prefs.setStringList(_offlineKey, actions);
    }
  }

  // 🐴 ponytail: LWW sync - replay offline taken_at timestamps directly into medication_logs
  static Future<void> syncOfflineData() async {
    final prefs = await SharedPreferences.getInstance();
    final actions = prefs.getStringList(_offlineKey) ?? [];
    if (actions.isEmpty) return;

    final remaining = <String>[];
    for (final act in actions) {
      try {
        final data = jsonDecode(act) as Map<String, dynamic>;
        final updatePayload = <String, dynamic>{'status': data['action'] ?? 'taken'};
        if (data['taken_at'] != null) {
          updatePayload['taken_at'] = data['taken_at'];
        }
        await _db
            .from('medication_logs')
            .update(updatePayload)
            .eq('id', data['doseId']);

        if (data['planId'] != null) {
          final stock = data['remainingStock'] as int? ?? 0;
          await _db
              .from('medication_plans')
              .update({'stock_quantity': stock})
              .eq('id', data['planId']);
          await checkRefill(
            data['planId'].hashCode,
            data['drugName'] ?? '',
            stock,
          );
        }
      } catch (_) {
        remaining.add(act);
      }
    }
    await prefs.setStringList(_offlineKey, remaining);
  }

  // ── CRUD ─────────────────────────────────────────────────────────────────────

  static Future<List<Map<String, dynamic>>> fetchMedications() async {
    syncOfflineData().ignore();
    final rows = await _db
        .from('medication_plans')
        .select('*, medication_schedules(reminder_time)')
        .order('created_at', ascending: false);
    return rows.map((r) {
      final dosageFull = r['dosage'] as String? ?? '';
      var dosage = dosageFull;
      var form = 'Viên nén';
      if (dosageFull.contains('(')) {
        final parts = dosageFull.split('(');
        dosage = parts[0].trim();
        form = parts[1].replaceAll(')', '').trim();
      }

      int durationDays = 30;
      if (r['start_date'] != null && r['end_date'] != null) {
        try {
          final s = DateTime.parse(r['start_date']);
          final e = DateTime.parse(r['end_date']);
          durationDays = e.difference(s).inDays;
          if (durationDays <= 0) durationDays = 30;
        } catch (_) {}
      }

      final inst = r['instructions'] as String? ?? '';
      var mealTiming = 'Sau ăn';
      if (inst.startsWith('Bữa ăn: ')) mealTiming = inst.replaceFirst('Bữa ăn: ', '');

      final schedules = r['medication_schedules'] as List? ?? [];
      final alarmTimes = schedules.map((s) => s['reminder_time'] as String).toList();
      final stock = r['stock_quantity'] as int? ?? 0;
      final dosesPerDay = schedules.isNotEmpty
          ? schedules.length
          : (durationDays > 0 ? (stock / durationDays).round() : 1);

      return {
        'id': r['id'],
        'name': r['custom_medicine_name'] ?? 'Thuốc',
        'dosage_per_time': dosage,
        'form': form,
        'doses_per_day': dosesPerDay,
        'duration_days': durationDays,
        'meal_timing': mealTiming,
        'offline_alarm': true,
        'alarm_times': alarmTimes,
        'stock_quantity': stock,
      };
    }).toList();
  }

  static Future<List<Map<String, dynamic>>> fetchDoseLog({int limit = 50}) async {
    final rows = await _db
        .from('medication_logs')
        .select('*, medication_schedules(medication_plans(custom_medicine_name))')
        .order('scheduled_date', ascending: false)
        .limit(limit);
    return rows.map((r) {
      final plans =
          (r['medication_schedules'] as Map?)?['medication_plans'] as Map?;
      return {
        'id': r['id'],
        'status': r['status'],
        'scheduled_at': '${r['scheduled_date']} ${r['scheduled_time']}',
        'medications': {'name': plans?['custom_medicine_name'] ?? 'Thuốc'},
      };
    }).toList();
  }

  static Future<Map<String, dynamic>> saveMedication({
    required String name,
    required String form,
    required String dosagePerTime,
    required int dosesPerDay,
    required List<String> alarmTimes,
    required int durationDays,
    required String mealTiming,
    required bool remindBefore,
    required bool offlineAlarm,
  }) async {
    final user = _db.auth.currentUser;
    final now = DateTime.now();
    var planId = 'plan_${DateTime.now().millisecondsSinceEpoch}';

    try {
      final row = await _db.from('medication_plans').insert({
        'patient_id': user?.id,
        'custom_medicine_name': name,
        'dosage': '$dosagePerTime ($form)',
        'instructions': 'Bữa ăn: $mealTiming',
        'frequency_type': 'daily',
        'stock_quantity': dosesPerDay * durationDays,
        'start_date': now.toIso8601String(),
        'end_date': now.add(Duration(days: durationDays)).toIso8601String(),
        'status': 'ACTIVE',
      }).select().single();

      planId = row['id'] as String;

      for (var i = 0; i < alarmTimes.length; i++) {
        try {
          await _db.from('medication_schedules').insert({
            'plan_id': planId,
            'reminder_time': alarmTimes[i],
          });
        } catch (_) {}
      }
    } catch (_) {
      // Offline fallback: schedule alarm regardless
    }

    if (offlineAlarm) {
      for (var i = 0; i < alarmTimes.length; i++) {
        final parts = alarmTimes[i].split(':');
        final h = int.tryParse(parts[0]) ?? 7;
        final m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
        await scheduleDoseAlarm(
          _safeNotificationId(planId, i),
          name,
          h,
          m,
          planId: planId,
          remainingStock: dosesPerDay * durationDays,
        );

        if (remindBefore) {
          var preH = h;
          var preM = m - 5;
          if (preM < 0) {
            preM += 60;
            preH = (preH - 1 + 24) % 24;
          }
          await scheduleDoseAlarm(
            _safeNotificationId('${planId}_pre', i),
            '$name (uống sau 5 phút)',
            preH,
            preM,
            planId: planId,
            remainingStock: dosesPerDay * durationDays,
          );
        }
      }
    }

    return {'id': planId, 'name': name, 'dosage_per_time': dosagePerTime};
  }

  static Future<void> updateMedication({
    required String id,
    required String name,
    required String form,
    required String dosagePerTime,
    required int dosesPerDay,
    required List<String> alarmTimes,
    required int durationDays,
    required String mealTiming,
    required bool remindBefore,
    required bool offlineAlarm,
  }) async {
    final now = DateTime.now();
    try {
      await _db.from('medication_plans').update({
        'custom_medicine_name': name,
        'dosage': '$dosagePerTime ($form)',
        'instructions': 'Bữa ăn: $mealTiming',
        'stock_quantity': dosesPerDay * durationDays,
        'end_date': now.add(Duration(days: durationDays)).toIso8601String(),
        'status': 'ACTIVE',
      }).eq('id', id);

      try { await _db.from('medication_schedules').delete().eq('plan_id', id); } catch (_) {}

      for (var i = 0; i < alarmTimes.length; i++) {
        try {
          await _db.from('medication_schedules').insert({
            'plan_id': id,
            'reminder_time': alarmTimes[i],
          });
        } catch (_) {}
      }
    } catch (_) {}

    for (var i = 0; i < 10; i++) {
      final nid = _safeNotificationId(id, i);
      final nidPre = _safeNotificationId('${id}_pre', i);
      try { await _audioChannel.invokeMethod('cancelAlarm', {'id': nid}); } catch (_) {}
      try { await _audioChannel.invokeMethod('cancelAlarm', {'id': nidPre}); } catch (_) {}
      try { await _notifications.cancel(nid); } catch (_) {}
      try { await _notifications.cancel(nidPre); } catch (_) {}
    }

    if (offlineAlarm) {
      for (var i = 0; i < alarmTimes.length; i++) {
        final parts = alarmTimes[i].split(':');
        final h = int.tryParse(parts[0]) ?? 7;
        final m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
        await scheduleDoseAlarm(
          _safeNotificationId(id, i),
          name,
          h,
          m,
          planId: id,
          remainingStock: dosesPerDay * durationDays,
        );

        if (remindBefore) {
          var preH = h;
          var preM = m - 5;
          if (preM < 0) {
            preM += 60;
            preH = (preH - 1 + 24) % 24;
          }
          await scheduleDoseAlarm(
            _safeNotificationId('${id}_pre', i),
            '$name (uống sau 5 phút)',
            preH,
            preM,
            planId: id,
            remainingStock: dosesPerDay * durationDays,
          );
        }
      }
    }
  }

  static Future<void> deleteMedication(String planId) async {
    for (var i = 0; i < 10; i++) {
      final nid = _safeNotificationId(planId, i);
      final nidPre = _safeNotificationId('${planId}_pre', i);
      try { await _audioChannel.invokeMethod('cancelAlarm', {'id': nid}); } catch (_) {}
      try { await _audioChannel.invokeMethod('cancelAlarm', {'id': nidPre}); } catch (_) {}
      try { await _notifications.cancel(nid); } catch (_) {}
      try { await _notifications.cancel(nidPre); } catch (_) {}
    }
    try {
      await _db.from('medication_plans').delete().eq('id', planId);
    } catch (_) {
      await _db.from('medication_plans').update({'status': 'INACTIVE'}).eq('id', planId);
    }
  }

  static Future<void> updateStockQuantity(String planId, int newStock) async {
    await _db.from('medication_plans').update({'stock_quantity': newStock}).eq('id', planId);
    // 🐴 ponytail: cancel low-stock notification when replenished above threshold
    if (newStock > _lowStockThreshold) {
      final notifId = ((planId.hashCode.abs() % 100000) + 100000) % 2147483647;
      await _notifications.cancel(notifId);
    }
  }

  static Future<List<Map<String, dynamic>>> fetchRefillStatus() async {
    syncOfflineData().ignore();
    final rows = await _db
        .from('medication_plans')
        .select('id, custom_medicine_name, stock_quantity, instructions, medication_schedules(reminder_time)')
        .neq('status', 'INACTIVE')
        .order('stock_quantity');
    return rows.map((r) {
      final schedules = r['medication_schedules'] as List? ?? [];
      final perDay = schedules.isNotEmpty ? schedules.length : 1;
      return {
        'id': r['id'],
        'name': r['custom_medicine_name'] ?? 'Thuốc',
        'stock_quantity': r['stock_quantity'] ?? 0,
        'doses_per_day': perDay,
      };
    }).toList();
  }
}
