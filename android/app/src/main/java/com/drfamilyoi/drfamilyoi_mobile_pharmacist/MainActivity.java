package com.drfamilyoi.drfamilyoi_mobile_pharmacist;

import android.app.AlarmManager;
import android.app.KeyguardManager;
import android.app.PendingIntent;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.PowerManager;
import android.provider.Settings;
import android.util.Log;
import androidx.annotation.NonNull;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;
import java.util.HashMap;
import java.util.Map;

/**
 * Entry point. Handles:
 *  1. Show-when-locked / turn-screen-on / dismiss-keyguard flags.
 *  2. Native AlarmManager.setAlarmClock() scheduling and cancellation.
 *  3. MethodChannel 'drfamilyoi/alarm_audio' to control FGS and pass alarm events to Flutter.
 */
public class MainActivity extends FlutterActivity {
    private static final String TAG     = "DrFamilyOiAlarm";
    private static final String CHANNEL = "drfamilyoi/alarm_audio";

    private MethodChannel methodChannel;
    private Map<String, Object> pendingAlarmData = null;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        applyLockScreenFlags();
        Intent intent = getIntent();
        if (intent != null && AlarmReceiver.ACTION_ALARM_DISMISS.equals(intent.getAction())) {
            handleAlarmDismissIntent(intent);
        } else {
            handleAlarmIntent(intent);
        }
    }

    @Override
    protected void onNewIntent(@NonNull Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        applyLockScreenFlags();
        if (AlarmReceiver.ACTION_ALARM_DISMISS.equals(intent.getAction())) {
            handleAlarmDismissIntent(intent);
            return;
        }
        handleAlarmIntent(intent);
    }

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        methodChannel = new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), CHANNEL);
        methodChannel.setMethodCallHandler((call, result) -> {
            switch (call.method) {
                case "scheduleAlarm": {
                    int id = call.argument("id");
                    String drugName = call.argument("drug_name");
                    String payload = call.argument("payload");
                    long delayMs = ((Number) call.argument("delay_ms")).longValue();
                    scheduleNativeAlarm(id, drugName, payload, delayMs);
                    result.success(null);
                    break;
                }
                case "cancelAlarm": {
                    int id = call.argument("id");
                    cancelNativeAlarm(id);
                    result.success(null);
                    break;
                }
                case "startAlarm": {
                    final String drugName = call.argument("drug_name");
                    final String payload  = call.argument("payload");
                    AlarmPlayer.play(this, drugName, payload);
                    result.success(null);
                    break;
                }
                case "stopAlarm": {
                    AlarmPlayer.stop(this);
                    result.success(null);
                    break;
                }
                case "getPendingAlarm": {
                    if (pendingAlarmData != null) {
                        Map<String, Object> copy = new HashMap<>(pendingAlarmData);
                        pendingAlarmData = null;
                        result.success(copy);
                    } else {
                        result.success(null);
                    }
                    break;
                }
                case "canScheduleExactAlarms": {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        AlarmManager am = (AlarmManager) getSystemService(Context.ALARM_SERVICE);
                        result.success(am != null && am.canScheduleExactAlarms());
                    } else {
                        result.success(true);
                    }
                    break;
                }
                case "requestExactAlarmPermission": {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        try {
                            Intent reqIntent = new Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM);
                            reqIntent.setData(Uri.parse("package:" + getPackageName()));
                            reqIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                            startActivity(reqIntent);
                        } catch (Exception e) {
                            Log.w(TAG, "requestExactAlarmPermission error: " + e.getMessage());
                        }
                    }
                    result.success(null);
                    break;
                }
                case "isBatteryOptimizationIgnored": {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        PowerManager pm = (PowerManager) getSystemService(Context.POWER_SERVICE);
                        result.success(pm != null && pm.isIgnoringBatteryOptimizations(getPackageName()));
                    } else {
                        result.success(true);
                    }
                    break;
                }
                case "requestIgnoreBatteryOptimization": {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        try {
                            Intent reqIntent = new Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS);
                            reqIntent.setData(Uri.parse("package:" + getPackageName()));
                            reqIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                            startActivity(reqIntent);
                        } catch (Exception e) {
                            Log.w(TAG, "requestIgnoreBatteryOptimization error: " + e.getMessage());
                        }
                    }
                    result.success(null);
                    break;
                }
                case "openAutoLaunchSettings": {
                    boolean opened = false;
                    Intent[] autoLaunchIntents = new Intent[]{
                        new Intent().setComponent(new ComponentName("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity")),
                        new Intent().setComponent(new ComponentName("com.coloros.safecenter", "com.coloros.safecenter.startupapp.StartupAppListActivity")),
                        new Intent().setComponent(new ComponentName("com.oppo.safe", "com.oppo.safe.permission.startup.StartupAppListActivity")),
                        new Intent().setComponent(new ComponentName("com.coloros.safecenter", "com.coloros.safecenter.permission.startupapp.StartupAppListActivity")),
                        new Intent().setComponent(new ComponentName("com.oplus.battery", "com.oplus.battery.AppBatteryDetailActivity")),
                    };

                    for (Intent it : autoLaunchIntents) {
                        try {
                            it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                            startActivity(it);
                            opened = true;
                            break;
                        } catch (Exception ignored) {}
                    }

                    if (!opened) {
                        try {
                            Intent appDetails = new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS);
                            appDetails.setData(Uri.parse("package:" + getPackageName()));
                            appDetails.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                            startActivity(appDetails);
                        } catch (Exception ignored) {}
                    }
                    result.success(null);
                    break;
                }
                default:
                    result.notImplemented();
            }
        });

        if (pendingAlarmData != null) {
            Map<String, Object> copy = new HashMap<>(pendingAlarmData);
            pendingAlarmData = null;
            runOnUiThread(() -> methodChannel.invokeMethod("onAlarmTriggered", copy));
        }
    }

    // ── Helpers ────────────────────────────────────────────────────────────────

    private void applyLockScreenFlags() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true);
            setTurnScreenOn(true);
            KeyguardManager km = (KeyguardManager) getSystemService(Context.KEYGUARD_SERVICE);
            if (km != null) {
                km.requestDismissKeyguard(this, null);
            }
        } else {
            getWindow().addFlags(
                android.view.WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED |
                android.view.WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON   |
                android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON   |
                android.view.WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD
            );
        }
    }

    private void handleAlarmIntent(Intent intent) {
        if (intent == null) return;
        final String payload  = intent.getStringExtra("payload");
        final String drugName = intent.getStringExtra("drug_name");
        final boolean fromAlarm = intent.getBooleanExtra("from_alarm", false) || (payload != null && !payload.isEmpty());

        Log.i(TAG, "handleAlarmIntent action=" + intent.getAction() + " fromAlarm=" + fromAlarm + " payload=" + payload);
        if (!fromAlarm) return;

        intent.removeExtra("from_alarm");
        intent.removeExtra("payload");

        AlarmPlayer.play(this, drugName, payload);

        final Map<String, Object> data = new HashMap<>();
        data.put("drug_name", drugName != null ? drugName : "Thuốc uống");
        data.put("payload", payload != null ? payload : "");

        if (methodChannel != null) {
            runOnUiThread(() -> methodChannel.invokeMethod("onAlarmTriggered", data));
        } else {
            pendingAlarmData = data;
        }
    }

    private void handleAlarmDismissIntent(Intent intent) {
        if (intent == null) return;
        final String payload  = intent.getStringExtra("payload");
        final String drugName = intent.getStringExtra("drug_name");
        Log.i(TAG, "handleAlarmDismissIntent action=" + intent.getAction() + " payload=" + payload);

        AlarmPlayer.stop(this);
        pendingAlarmData = null;

        final Map<String, Object> data = new HashMap<>();
        data.put("drug_name", drugName != null ? drugName : "Thuốc uống");
        data.put("payload", payload != null ? payload : "");

        if (methodChannel != null) {
            runOnUiThread(() -> methodChannel.invokeMethod("onAlarmDismissed", data));
        }
    }

    private void scheduleNativeAlarm(int id, String drugName, String payload, long delayMs) {
        AlarmManager am = (AlarmManager) getSystemService(Context.ALARM_SERVICE);
        if (am == null) return;

        if (delayMs < 1000) delayMs = 1000;
        long triggerAt = System.currentTimeMillis() + delayMs;

        Intent fireIntent = new Intent(this, AlarmReceiver.class);
        fireIntent.setAction(AlarmReceiver.ACTION_ALARM_FIRE);
        fireIntent.putExtra("id", id);
        fireIntent.putExtra("drug_name", drugName);
        fireIntent.putExtra("payload", payload);
        fireIntent.addFlags(Intent.FLAG_RECEIVER_FOREGROUND);

        int piFlags = Build.VERSION.SDK_INT >= Build.VERSION_CODES.M
                ? PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
                : PendingIntent.FLAG_UPDATE_CURRENT;

        PendingIntent firePi = PendingIntent.getBroadcast(this, id, fireIntent, piFlags);

        Intent showIntent = new Intent(this, MainActivity.class);
        showIntent.setAction(Intent.ACTION_MAIN);
        showIntent.addCategory(Intent.CATEGORY_LAUNCHER);
        showIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        PendingIntent showPi = PendingIntent.getActivity(this, id, showIntent, piFlags);

        boolean scheduled = false;
        // Priority 1: setAlarmClock (guarantees wakeup from deep Doze, shows on lock screen clock, bypasses aggressive OEM battery killer)
        try {
            boolean canExact = true;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                canExact = am.canScheduleExactAlarms();
            }
            if (canExact) {
                AlarmManager.AlarmClockInfo clockInfo = new AlarmManager.AlarmClockInfo(triggerAt, showPi);
                am.setAlarmClock(clockInfo, firePi);
                scheduled = true;
                Log.i(TAG, "Scheduled native setAlarmClock id=" + id + " in " + (delayMs / 1000) + "s for " + drugName);
            }
        } catch (SecurityException se) {
            Log.w(TAG, "setAlarmClock SecurityException: " + se.getMessage());
        } catch (Exception e) {
            Log.w(TAG, "setAlarmClock error: " + e.getMessage());
        }

        // Priority 2: setExactAndAllowWhileIdle fallback
        if (!scheduled) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, firePi);
                } else {
                    am.setExact(AlarmManager.RTC_WAKEUP, triggerAt, firePi);
                }
                scheduled = true;
                Log.i(TAG, "Scheduled fallback setExactAndAllowWhileIdle id=" + id);
            } catch (SecurityException se) {
                Log.w(TAG, "setExactAndAllowWhileIdle SecurityException: " + se.getMessage());
            } catch (Exception e) {
                Log.w(TAG, "setExactAndAllowWhileIdle error: " + e.getMessage());
            }
        }

        // Priority 3: setAndAllowWhileIdle fallback (guaranteed to execute even if exact alarms disabled)
        if (!scheduled) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, firePi);
                } else {
                    am.set(AlarmManager.RTC_WAKEUP, triggerAt, firePi);
                }
                Log.i(TAG, "Scheduled fallback setAndAllowWhileIdle id=" + id);
            } catch (Exception e) {
                Log.e(TAG, "Failed all alarm scheduling attempts for id=" + id, e);
            }
        }
    }

    private void cancelNativeAlarm(int id) {
        AlarmManager am = (AlarmManager) getSystemService(Context.ALARM_SERVICE);
        if (am == null) return;

        Intent fireIntent = new Intent(this, AlarmReceiver.class);
        fireIntent.setAction(AlarmReceiver.ACTION_ALARM_FIRE);
        int piFlags = Build.VERSION.SDK_INT >= Build.VERSION_CODES.M
                ? PendingIntent.FLAG_NO_CREATE | PendingIntent.FLAG_IMMUTABLE
                : PendingIntent.FLAG_NO_CREATE;
        PendingIntent firePi = PendingIntent.getBroadcast(this, id, fireIntent, piFlags);
        if (firePi != null) {
            am.cancel(firePi);
            firePi.cancel();
            Log.i(TAG, "Canceled native alarm id=" + id);
        }
    }
}
