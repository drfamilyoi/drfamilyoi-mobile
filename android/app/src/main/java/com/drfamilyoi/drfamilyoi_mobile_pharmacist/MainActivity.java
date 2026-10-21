package com.drfamilyoi.drfamilyoi_mobile_pharmacist;

import android.content.Intent;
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
 *  1. Alarm intents from AlarmRingActivity → S25 (after the user unlocked). Never shown
 *     over the lock screen: this activity is exported, so its extras are untrusted.
 *  2. Native AlarmManager.setAlarmClock() scheduling and cancellation.
 *  3. MethodChannel 'drfamilyoi/alarm_audio' to control FGS and pass alarm events to Flutter.
 *  4. MethodChannel 'drfamilyoi/call_tones' for consultation call tones (DFOI-303).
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
    protected void onDestroy() {
        CallTones.stop();
        super.onDestroy();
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
                    // trigger_at/end_at chỉ có ở liều hằng ngày; thiếu thì là chuông một lần.
                    Number triggerAt = call.argument("trigger_at");
                    Number endAt = call.argument("end_at");
                    long at = triggerAt != null
                            ? triggerAt.longValue()
                            : System.currentTimeMillis() + Math.max(delayMs, 1000);
                    AlarmScheduler.schedule(this, id, drugName, payload, at,
                            endAt != null ? endAt.longValue() : 0);
                    result.success(null);
                    break;
                }
                case "cancelAlarm": {
                    int id = call.argument("id");
                    AlarmScheduler.cancel(this, id);
                    result.success(null);
                    break;
                }
                case "listAlarms": {
                    result.success(AlarmScheduler.list(this));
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
                default:
                    result.notImplemented();
            }
        });

        if (pendingAlarmData != null) {
            Map<String, Object> copy = new HashMap<>(pendingAlarmData);
            pendingAlarmData = null;
            runOnUiThread(() -> methodChannel.invokeMethod("onAlarmTriggered", copy));
        }

        // DFOI-303: âm báo cuộc gọi tư vấn (lib/features/consultation/call/call_tones.dart).
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), "drfamilyoi/call_tones")
                .setMethodCallHandler((call, result) -> {
                    switch (call.method) {
                        case "ringtone": CallTones.ringtone(this); break;
                        case "ringback": CallTones.ringback(this); break;
                        case "stop": CallTones.stop(); break;
                        default: result.notImplemented(); return;
                    }
                    result.success(null);
                });
    }

    // ── Helpers ────────────────────────────────────────────────────────────────

    private void handleAlarmIntent(Intent intent) {
        if (intent == null) return;
        final String payload  = intent.getStringExtra("payload");
        final String drugName = intent.getStringExtra("drug_name");
        // Chỉ chuông thuốc (AlarmRingActivity, AlarmScheduler) đặt from_alarm. Không suy từ "payload":
        // flutter_local_notifications cũng gắn extra đó vào mọi thông báo, kể cả push tư vấn/lịch hẹn.
        final boolean fromAlarm = intent.getBooleanExtra("from_alarm", false);

        Log.i(TAG, "handleAlarmIntent action=" + intent.getAction() + " fromAlarm=" + fromAlarm + " payload=" + payload);
        if (!fromAlarm) return;

        intent.removeExtra("from_alarm");
        intent.removeExtra("payload");

        // Không phát chuông ở đây: extra này ai cũng gửi được. S25 tự phát lại chuông.
        final Map<String, Object> data = new HashMap<>();
        data.put("drug_name", drugName != null ? drugName : "Thuốc uống");
        data.put("payload", payload != null ? payload : "");

        if (methodChannel != null) {
            runOnUiThread(() -> methodChannel.invokeMethod("onAlarmTriggered", data));
        } else {
            pendingAlarmData = data;
        }
    }
}
