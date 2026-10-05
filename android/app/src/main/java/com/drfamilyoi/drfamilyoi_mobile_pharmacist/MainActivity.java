package com.drfamilyoi.drfamilyoi_mobile_pharmacist;

import android.app.AlarmManager;
import android.app.KeyguardManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.os.Bundle;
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
        handleAlarmIntent(getIntent());
    }

    @Override
    protected void onNewIntent(@NonNull Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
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
                    applyLockScreenFlags(false);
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

    // Chỉ bật khi báo thức đang kêu, tắt lại ở stopAlarm: bật thường trực thì cả app
    // (hồ sơ sức khoẻ) hiện đè màn khoá mà không cần mở khoá.
    private void applyLockScreenFlags(boolean on) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(on);
            setTurnScreenOn(on);
            KeyguardManager km = (KeyguardManager) getSystemService(Context.KEYGUARD_SERVICE);
            if (on && km != null) {
                km.requestDismissKeyguard(this, null);
            }
        } else {
            final int flags =
                android.view.WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED |
                android.view.WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON   |
                android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON   |
                android.view.WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD;
            if (on) getWindow().addFlags(flags); else getWindow().clearFlags(flags);
        }
    }

    private void handleAlarmIntent(Intent intent) {
        if (intent == null) return;
        final String payload  = intent.getStringExtra("payload");
        final String drugName = intent.getStringExtra("drug_name");
        final boolean fromAlarm = intent.getBooleanExtra("from_alarm", false) || (payload != null && !payload.isEmpty());

        Log.i(TAG, "handleAlarmIntent action=" + intent.getAction() + " fromAlarm=" + fromAlarm + " payload=" + payload);
        if (!fromAlarm) return;
        applyLockScreenFlags(true);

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
        showIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        PendingIntent showPi = PendingIntent.getActivity(this, id, showIntent, piFlags);

        AlarmManager.AlarmClockInfo clockInfo = new AlarmManager.AlarmClockInfo(triggerAt, showPi);
        am.setAlarmClock(clockInfo, firePi);
        Log.i(TAG, "Scheduled native setAlarmClock id=" + id + " in " + (delayMs / 1000) + "s for " + drugName);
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
