import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import '../../mode_switch.dart' show rootNavigatorKey;

class MedicationTasks {
  static final _notifications = FlutterLocalNotificationsPlugin();
  static SupabaseClient get _db => Supabase.instance.client;
  static const _offlineKey = 'offline_rx_actions';
  static const _lowStockThreshold = 5;
  static const _channelId = 'drfamilyoi_medication_alarm_v11';

  // MethodChannel to MainActivity — proxies to native AlarmManager.setAlarmClock and AlarmService
  static const _audioChannel = MethodChannel('drfamilyoi/alarm_audio');

  static bool isS25Open = false;

  static void _setupAlarmChannel() {
    _audioChannel.setMethodCallHandler((call) async {
      if (call.method == 'onAlarmTriggered') {
        final map = call.arguments is Map ? Map<String, dynamic>.from(call.arguments as Map) : <String, dynamic>{};
        final drugName = map['drug_name']?.toString() ?? 'Thuốc uống';
        final payload = map['payload']?.toString() ?? '';
        openS25Screen(drugName, payload);
      } else if (call.method == 'onAlarmDismissed') {
        final map = call.arguments is Map ? Map<String, dynamic>.from(call.arguments as Map) : <String, dynamic>{};
        final drugName = map['drug_name']?.toString() ?? '';
        final payload = map['payload']?.toString() ?? '';
        await handleBannerDismiss(drugName: drugName, payload: payload);
      }
    });
  }

  static Future<void> handleBannerDismiss({String drugName = '', String payload = ''}) async {
    await stopAlarmAudio();
    String planId = '';
    String doseId = '';
    int stock = 10;
    if (payload.contains('__')) {
      final parts = payload.split('__');
      if (parts.isNotEmpty) {
        doseId = parts[0].replaceFirst('dose_', '');
      }
      if (parts.length > 2) planId = parts[2];
      if (parts.length > 3) stock = int.tryParse(parts[3]) ?? 10;
    }
    if (doseId.isNotEmpty || planId.isNotEmpty) {
      await markDoseTaken(doseId, planId, drugName, stock, doseQuantity: 1);
    }
    closeS25Screen();
  }

  static Future<void> handleBannerSnooze() async {
    await stopAlarmAudio();
    closeS25Screen();
  }

  static void closeS25Screen() {
    stopAlarmAudio();
    isS25Open = false;
    final nav = rootNavigatorKey.currentState;
    if (nav != null) {
      if (nav.canPop()) {
        nav.pop();
      } else {
        nav.pushReplacementNamed('s14');
      }
    }
  }

  static void openS25Screen(String drugName, String payload) {
    void doPush() {
      if (rootNavigatorKey.currentState == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => doPush());
        return;
      }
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

      rootNavigatorKey.currentState?.pushNamed('s25', arguments: <String, dynamic>{
        'time': currentTime,
        'drug_name': drugName,
        'dose_info': '1 viên · Sau ăn',
        'payload': payload,
        'plan_id': planId,
        'stock_quantity': stock,
      }).then((_) {
        isS25Open = false;
      }).catchError((_) {
        isS25Open = false;
      });
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => doPush());
  }

  static int _safeNotificationId(String key, int index) =>
      (key.hashCode.abs() + index) % 2147483647;

  // ── Audio (via native AlarmService) ────────────────────────────────────────

  /// Start alarm audio by launching native AlarmService.
  /// drugName / payload are forwarded so the FGS displays the notification
  /// and the S25 screen receives arguments on tap.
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

  /// Stop alarm audio and dismiss native AlarmService.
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
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final canExact = await canScheduleExactAlarms();
        if (!canExact) {
          await requestExactAlarmPermission();
        }
      } catch (_) {}
      try {
        final isIgnored = await isBatteryOptimizationIgnored();
        if (!isIgnored) {
          await requestIgnoreBatteryOptimization();
        }
      } catch (_) {}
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
        await android.deleteNotificationChannel('drfamilyoi_alarm_channel_v1');
        await android.deleteNotificationChannel('drfamilyoi_alarm_channel_v5');
        await android.deleteNotificationChannel('drfamilyoi_alarm_channel_v6');
        await android.deleteNotificationChannel('drfamilyoi_alarm_channel_v7');
        await android.deleteNotificationChannel('drfamilyoi_alarm_channel_v8');
        await android.deleteNotificationChannel('drfamilyoi_alarm_channel_v9');
        await android.deleteNotificationChannel('drfamilyoi_alarm_channel_v10');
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
    if (response.actionId == 'dismiss') {
      handleBannerDismiss(payload: response.payload ?? '');
      return;
    }
    if (response.actionId == 'snooze') {
      handleBannerSnooze();
      return;
    }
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

    // 🐴 ponytail: AlarmForegroundService handles looping audio and high-priority notification banner, openS25Screen displays S25
    await startAlarmAudio(drugName: drugName, payload: payload);
    openS25Screen(drugName, payload);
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
      final diffSeconds = now.difference(target).inSeconds;
      if (diffSeconds <= 120) {
        // Scheduled for right now or clock just ticked over while saving to database:
        // Trigger within 3 seconds so the user can test/hear it immediately.
        target = now.add(const Duration(seconds: 3));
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
    } catch (e) {
      debugPrint('scheduleDoseAlarm error: $e');
    }
  }

  /// Schedule a test alarm after [delaySeconds] for lock-screen testing.
  /// Uses native AlarmManager.setAlarmClock() for guaranteed lock-screen wake up and looping audio.
  static Future<void> scheduleTestAlarm(
    String drugName, {
    int delaySeconds = 5,
    String planId = '',
    int remainingStock = 10,
  }) async {
    await requestPermissions();
    final encodedDrug = Uri.encodeComponent(drugName);
    final id = DateTime.now().millisecondsSinceEpoch % 2147483647;
    final payload = 'dose_${id}__${encodedDrug}__${planId}__$remainingStock';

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

  // ── Exact Alarm & Battery Optimization ──────────────────────────────────────

  static Future<bool> canScheduleExactAlarms() async {
    try {
      final res = await _audioChannel.invokeMethod<bool>('canScheduleExactAlarms');
      return res ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> requestExactAlarmPermission() async {
    try {
      await _audioChannel.invokeMethod('requestExactAlarmPermission');
    } catch (_) {}
  }

  static Future<bool> isBatteryOptimizationIgnored() async {
    try {
      final res = await _audioChannel.invokeMethod<bool>('isBatteryOptimizationIgnored');
      return res ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> requestIgnoreBatteryOptimization() async {
    try {
      await _audioChannel.invokeMethod('requestIgnoreBatteryOptimization');
    } catch (_) {}
  }

  static Future<void> openAutoLaunchSettings() async {
    try {
      await _audioChannel.invokeMethod('openAutoLaunchSettings');
    } catch (_) {}
  }

  /// Backward-compatible alias for scheduling medication alarms.
  static Future<void> scheduleMedicationAlarm(
    int id,
    String drugName,
    int hour,
    int minute, {
    String planId = '',
    int remainingStock = 10,
  }) => scheduleDoseAlarm(
    id,
    drugName,
    hour,
    minute,
    planId: planId,
    remainingStock: remainingStock,
  );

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

  static bool _isUuid(String s) =>
      RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(s);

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

    // 🐴 ponytail: update local cache immediately so offline UI is always accurate
    final local = await _getLocalMedications();
    for (var i = 0; i < local.length; i++) {
      if (local[i]['id'] == planId) {
        local[i]['stock_quantity'] = newStock;
        await _saveLocalMedication(local[i]);
        break;
      }
    }

    final isRealLogUuid = _isUuid(doseId);
    final isRealPlanUuid = _isUuid(planId);

    try {
      if (isRealLogUuid) {
        await _db
            .from('medication_logs')
            .update({'status': 'taken', 'taken_at': nowIso})
            .eq('id', doseId);
      } else if (isRealPlanUuid) {
        // 🐴 ponytail: if doseId is not a log UUID (e.g. from local alarm notification), upsert log record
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
      } else {
        // planId is empty or not a valid UUID: this is a test alarm.
        // Insert a log directly without schedule_id.
        await _db.from('medication_logs').insert({
          'scheduled_date': todayDate,
          'scheduled_time': nowTime,
          'status': 'taken',
          'taken_at': nowIso,
          'notes': drugName,
        });
      }

      if (isRealPlanUuid && remainingStock > 0) {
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

    // 1. Sync any medication plans created while offline
    final local = await _getLocalMedications();
    for (var i = 0; i < local.length; i++) {
      final med = local[i];
      final id = med['id']?.toString() ?? '';
      if (id.startsWith('plan_')) {
        try {
          final user = _db.auth.currentUser;
          final insertData = <String, dynamic>{
            'custom_medicine_name': med['name'],
            'dosage': '${med['dosage_per_time']} (${med['form'] ?? 'Viên nén'})',
            'instructions': 'Bữa ăn: ${med['meal_timing'] ?? 'Sau ăn'}',
            'frequency_type': 'DAILY',
            'stock_quantity': med['stock_quantity'] ?? 30,
            'start_date': DateTime.now().toIso8601String().split('T')[0],
            'end_date': DateTime.now().add(Duration(days: med['duration_days'] is int ? med['duration_days'] : 30)).toIso8601String().split('T')[0],
            'status': 'ACTIVE',
          };
          if (user?.id != null) insertData['patient_id'] = user!.id;
          final row = await _db.from('medication_plans').insert(insertData).select().single();
          final newPlanUuid = row['id'] as String;

          final alarmTimes = (med['alarm_times'] as List?)?.map((e) => e.toString()).toList() ?? [];
          for (final t in alarmTimes) {
            final formatted = t.trim().length == 5 ? '${t.trim()}:00' : t.trim();
            try {
              await _db.from('medication_schedules').insert({
                'plan_id': newPlanUuid,
                'reminder_time': formatted,
              });
            } catch (_) {}
          }

          // Update local cache with real UUID
          local[i]['id'] = newPlanUuid;
          await _saveLocalMedication(local[i]);
          await _removeLocalMedication(id);

          // Update any queued offline actions referencing old temporary planId
          final actions = prefs.getStringList(_offlineKey) ?? [];
          final updatedActions = actions.map((a) => a.replaceAll(id, newPlanUuid)).toList();
          await prefs.setStringList(_offlineKey, updatedActions);
        } catch (_) {}
      }
    }

    // 2. Sync queued offline actions
    final actions = prefs.getStringList(_offlineKey) ?? [];
    if (actions.isEmpty) return;

    final remaining = <String>[];
    for (final act in actions) {
      try {
        final data = jsonDecode(act) as Map<String, dynamic>;
        final doseId = data['doseId']?.toString() ?? '';
        final planId = data['planId']?.toString() ?? '';
        final isRealLogUuid = _isUuid(doseId);
        final isRealPlanUuid = _isUuid(planId);

        if (isRealLogUuid) {
          final updatePayload = <String, dynamic>{'status': data['action'] ?? 'taken'};
          if (data['taken_at'] != null) {
            updatePayload['taken_at'] = data['taken_at'];
          }
          await _db
              .from('medication_logs')
              .update(updatePayload)
              .eq('id', doseId);
        } else if (isRealPlanUuid) {
          final schedules = await _db
              .from('medication_schedules')
              .select('id, reminder_time')
              .eq('plan_id', planId)
              .limit(1);

          if (schedules.isNotEmpty) {
            final schedId = schedules[0]['id'];
            final schedTime = schedules[0]['reminder_time'] ?? '08:00:00';
            final takenAt = data['taken_at'] ?? DateTime.now().toIso8601String();
            final todayDate = takenAt.toString().split('T')[0];
            await _db.from('medication_logs').upsert({
              'schedule_id': schedId,
              'scheduled_date': todayDate,
              'scheduled_time': schedTime,
              'status': data['action'] ?? 'taken',
              'taken_at': takenAt,
            }, onConflict: 'schedule_id,scheduled_date,scheduled_time');
          }
        }

        if (isRealPlanUuid) {
          final stock = data['remainingStock'] as int? ?? 0;
          await _db
              .from('medication_plans')
              .update({'stock_quantity': stock})
              .eq('id', planId);
          await checkRefill(
            planId.hashCode,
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

  // ── Local Offline Medication Cache ─────────────────────────────────────────
  static const _localMedsKey = 'offline_cached_medications_v1';

  static Future<List<Map<String, dynamic>>> _getLocalMedications() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_localMedsKey) ?? [];
      return raw.map((s) {
        try {
          return Map<String, dynamic>.from(jsonDecode(s) as Map);
        } catch (_) {
          return <String, dynamic>{};
        }
      }).where((m) => m.isNotEmpty).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _saveLocalMedication(Map<String, dynamic> med) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = await _getLocalMedications();
      list.removeWhere((m) => m['id'] == med['id']);
      list.insert(0, med);
      await prefs.setStringList(_localMedsKey, list.map((m) => jsonEncode(m)).toList());
    } catch (_) {}
  }

  static Future<void> _removeLocalMedication(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = await _getLocalMedications();
      list.removeWhere((m) => m['id'] == id);
      await prefs.setStringList(_localMedsKey, list.map((m) => jsonEncode(m)).toList());
    } catch (_) {}
  }

  // ── CRUD ─────────────────────────────────────────────────────────────────────

  static Future<List<Map<String, dynamic>>> fetchMedications() async {
    syncOfflineData().ignore();
    try {
      final rows = await _db
          .from('medication_plans')
          .select('*, medication_schedules(reminder_time)')
          .neq('status', 'INACTIVE')
          .order('created_at', ascending: false);

      final remoteMeds = rows.map((r) {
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
            final s = DateTime.parse(r['start_date'].toString());
            final e = DateTime.parse(r['end_date'].toString());
            durationDays = e.difference(s).inDays;
            if (durationDays <= 0) durationDays = 30;
          } catch (_) {}
        }

        final inst = r['instructions'] as String? ?? '';
        var mealTiming = 'Sau ăn';
        if (inst.startsWith('Bữa ăn: ')) mealTiming = inst.replaceFirst('Bữa ăn: ', '');

        final schedules = r['medication_schedules'] as List? ?? [];
        final alarmTimes = schedules.map((s) {
          final t = s['reminder_time']?.toString() ?? '08:00';
          return t.length >= 5 ? t.substring(0, 5) : t;
        }).toList();
        final stock = r['stock_quantity'] as int? ?? 0;
        final dosesPerDay = schedules.isNotEmpty
            ? schedules.length
            : (durationDays > 0 ? (stock / durationDays).round() : 1);

        return {
          'id': r['id']?.toString() ?? '',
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

      final local = await _getLocalMedications();
      final offlineOnly = local.where((m) => m['id']?.toString().startsWith('plan_') ?? false);
      final merged = [...remoteMeds, ...offlineOnly];

      // Update local cache
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_localMedsKey, merged.map((m) => jsonEncode(m)).toList());

      return merged;
    } catch (_) {
      // 🐴 ponytail: fallback to local cached medications when offline
      return _getLocalMedications();
    }
  }

  static Future<List<Map<String, dynamic>>> fetchDoseLog({int limit = 50}) async {
    try {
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
          'medications': {'name': plans?['custom_medicine_name'] ?? r['notes'] ?? 'Thuốc'},
        };
      }).toList();
    } catch (_) {
      return [];
    }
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
    final todayDate = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final endDateTime = now.add(Duration(days: durationDays));
    final endDate = '${endDateTime.year}-${endDateTime.month.toString().padLeft(2, '0')}-${endDateTime.day.toString().padLeft(2, '0')}';
    var planId = 'plan_${DateTime.now().millisecondsSinceEpoch}';

    try {
      final insertData = <String, dynamic>{
        'custom_medicine_name': name,
        'dosage': '$dosagePerTime ($form)',
        'instructions': 'Bữa ăn: $mealTiming',
        'frequency_type': 'DAILY',
        'stock_quantity': dosesPerDay * durationDays,
        'start_date': todayDate,
        'end_date': endDate,
        'status': 'ACTIVE',
      };
      if (user?.id != null) {
        insertData['patient_id'] = user!.id;
      }

      final row = await _db.from('medication_plans').insert(insertData).select().single();
      planId = row['id'] as String;

      for (var i = 0; i < alarmTimes.length; i++) {
        final t = alarmTimes[i].trim();
        final formattedTime = t.length == 5 ? '$t:00' : t;
        try {
          await _db.from('medication_schedules').insert({
            'plan_id': planId,
            'reminder_time': formattedTime,
          });
        } catch (_) {}
      }
    } catch (_) {
      // Offline fallback: save locally and schedule native alarm
    }

    final localMed = {
      'id': planId,
      'name': name,
      'dosage_per_time': dosagePerTime,
      'form': form,
      'doses_per_day': dosesPerDay,
      'duration_days': durationDays,
      'meal_timing': mealTiming,
      'offline_alarm': offlineAlarm,
      'alarm_times': alarmTimes,
      'stock_quantity': dosesPerDay * durationDays,
    };
    await _saveLocalMedication(localMed);

    await rescheduleAllAlarms();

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
    final endDateTime = now.add(Duration(days: durationDays));
    final endDate = '${endDateTime.year}-${endDateTime.month.toString().padLeft(2, '0')}-${endDateTime.day.toString().padLeft(2, '0')}';

    try {
      if (!id.startsWith('plan_')) {
        await _db.from('medication_plans').update({
          'custom_medicine_name': name,
          'dosage': '$dosagePerTime ($form)',
          'instructions': 'Bữa ăn: $mealTiming',
          'stock_quantity': dosesPerDay * durationDays,
          'end_date': endDate,
          'status': 'ACTIVE',
        }).eq('id', id);

        try { await _db.from('medication_schedules').delete().eq('plan_id', id); } catch (_) {}

        for (var i = 0; i < alarmTimes.length; i++) {
          final t = alarmTimes[i].trim();
          final formattedTime = t.length == 5 ? '$t:00' : t;
          try {
            await _db.from('medication_schedules').insert({
              'plan_id': id,
              'reminder_time': formattedTime,
            });
          } catch (_) {}
        }
      }
    } catch (_) {}

    await _saveLocalMedication({
      'id': id,
      'name': name,
      'dosage_per_time': dosagePerTime,
      'form': form,
      'doses_per_day': dosesPerDay,
      'duration_days': durationDays,
      'meal_timing': mealTiming,
      'offline_alarm': offlineAlarm,
      'alarm_times': alarmTimes,
      'stock_quantity': dosesPerDay * durationDays,
    });

    await rescheduleAllAlarms();
  }

  static Future<void> deleteMedication(String planId) async {
    await rescheduleAllAlarms();
    await _removeLocalMedication(planId);
    try {
      if (!planId.startsWith('plan_')) {
        await _db.from('medication_plans').delete().eq('id', planId);
      }
    } catch (_) {
      try {
        if (!planId.startsWith('plan_')) {
          await _db.from('medication_plans').update({'status': 'INACTIVE'}).eq('id', planId);
        }
      } catch (_) {}
    }
  }

  static Future<void> updateStockQuantity(String planId, int newStock) async {
    try {
      if (!planId.startsWith('plan_')) {
        await _db.from('medication_plans').update({'stock_quantity': newStock}).eq('id', planId);
      }
    } catch (_) {}
    // 🐴 ponytail: cancel low-stock notification when replenished above threshold
    if (newStock > _lowStockThreshold) {
      final notifId = ((planId.hashCode.abs() % 100000) + 100000) % 2147483647;
      await _notifications.cancel(notifId);
    }
  }

  static Future<List<Map<String, dynamic>>> fetchRefillStatus() async {
    syncOfflineData().ignore();
    try {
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
    } catch (_) {
      final local = await _getLocalMedications();
      return local.map((m) => {
        'id': m['id'],
        'name': m['name'] ?? 'Thuốc',
        'stock_quantity': m['stock_quantity'] ?? 0,
        'doses_per_day': m['doses_per_day'] ?? 1,
      }).toList();
    }
  }

  static Future<void> rescheduleAllAlarms() async {
    final prefs = await SharedPreferences.getInstance();
    final oldIds = prefs.getStringList('active_alarm_ids') ?? [];
    for (var idStr in oldIds) {
      final id = int.tryParse(idStr);
      if (id != null) {
        try { await _audioChannel.invokeMethod('cancelAlarm', {'id': id}); } catch (_) {}
      }
    }

    final meds = await fetchMedications();
    Map<String, List<Map<String, dynamic>>> timeGroups = {};
    
    for (final med in meds) {
      if (med['offline_alarm'] == false) continue;
      final alarmTimes = med['alarm_times'] as List? ?? [];
      for (final time in alarmTimes) {
        final t = time.toString().trim();
        if (t.isNotEmpty) {
          timeGroups.putIfAbsent(t, () => []).add(med);
        }
      }
    }

    List<String> newIds = [];
    
    for (final entry in timeGroups.entries) {
      final timeStr = entry.key;
      final parts = timeStr.split(':');
      final h = int.tryParse(parts[0]) ?? 7;
      final m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
      
      final names = entry.value.map((m) => m['name']?.toString() ?? 'Thuốc').toSet().toList();
      final groupedName = names.join(', ');
      
      final alarmId = (h * 60 + m) % 2147483647;
      newIds.add(alarmId.toString());
      
      await scheduleDoseAlarm(
        alarmId,
        groupedName,
        h,
        m,
        planId: entry.value.first['id']?.toString() ?? '',
        remainingStock: 10,
      );
    }
    
    await prefs.setStringList('active_alarm_ids', newIds);
  }
}
