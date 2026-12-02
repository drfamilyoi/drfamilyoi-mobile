package com.drfamilyoi.drfamilyoi_mobile_pharmacist;

import android.app.AppOpsManager;
import android.app.NotificationManager;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Process;
import android.os.SystemClock;
import android.provider.Settings;
import android.util.Log;
import android.view.KeyEvent;
import android.view.WindowManager;
import androidx.annotation.NonNull;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;
import java.lang.ref.WeakReference;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;

/**
 * Entry point. Handles:
 *  1. Alarm intents from AlarmRingActivity → S25 (after the user unlocked). Never shown
 *     over the lock screen: this activity is exported, so its extras are untrusted.
 *  2. Native AlarmManager.setAlarmClock() scheduling and cancellation.
 *  3. MethodChannel 'drfamilyoi/alarm_audio' to control FGS and pass alarm events to Flutter.
 *  4. MethodChannel 'drfamilyoi/call_tones' for consultation call tones (DFOI-303).
 *  5. MethodChannel 'drfamilyoi/attachment_downloads' to save consultation attachments (DFOI-335).
 */
public class MainActivity extends FlutterActivity {
    private static final String TAG     = "DrFamilyOiAlarm";
    private static final String CHANNEL = "drfamilyoi/alarm_audio";

    private MethodChannel methodChannel;
    private Map<String, Object> pendingAlarmData = null;

    // Activity đang ở trước mặt (resumed). Không bao giờ hiện đè màn khoá, nên resumed
    // cũng có nghĩa là máy đã mở khoá.
    private static WeakReference<MainActivity> resumed = new WeakReference<>(null);
    /** S25 của Flutter đang mở (Dart báo qua setAlarmScreenOpen). */
    static volatile boolean alarmScreenOpen = false;

    private boolean isResumed;
    private long pausedAt;
    private static WeakReference<MainActivity> created = new WeakReference<>(null);

    /** Alarm fully stopped: S25 may stay open, but the screen may time out again. */
    static void releaseKeepScreenOn() {
        MainActivity a = created.get();
        if (a != null) a.runOnUiThread(() ->
                a.getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON));
    }

    /**
     * Power key while S25 is in front (DFOI-395): Android only reports the screen turning off.
     * S25 keeps the screen on, so that is the power button (AlarmPlayer.screenOffWasPowerKey).
     */
    private final BroadcastReceiver screenOff = new BroadcastReceiver() {
        @Override
        public void onReceive(Context context, Intent intent) {
            if (AlarmPlayer.screenOffWasPowerKey(isResumed, pausedAt)) hardwareSnooze();
        }
    };

    /**
     * Chuông vừa reo trong lúc app đang ở trước mặt: đưa thẳng vào S25 (mở mới hoặc gộp vào
     * S25 đang mở) thay vì mở màn chuông đè lên. Trả về false khi app không ở trước mặt.
     */
    /** The app is on screen (resumed, so also unlocked). DFOI-486: a due dose is then a plain notification. */
    static boolean inFront() {
        return resumed.get() != null;
    }

    static boolean deliverAlarm(String drugName, String payload) {
        MainActivity a = resumed.get();
        if (a == null || a.methodChannel == null) return false;
        final Map<String, Object> data = new HashMap<>();
        data.put("drug_name", drugName != null ? drugName : "Thuốc uống");
        data.put("payload", payload != null ? payload : "");
        a.runOnUiThread(() -> a.methodChannel.invokeMethod("onAlarmTriggered", data));
        return true;
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        created = new WeakReference<>(this);
        handleAlarmIntent(getIntent());
        // Not exported: ACTION_SCREEN_OFF is a protected broadcast, only the system sends it.
        IntentFilter filter = new IntentFilter(Intent.ACTION_SCREEN_OFF);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(screenOff, filter, Context.RECEIVER_NOT_EXPORTED);
        } else {
            registerReceiver(screenOff, filter);
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        resumed = new WeakReference<>(this);
        isResumed = true;
        // Chuông reo lúc máy khoá mà màn chuông không mở được (Android 14+ chặn mở activity
        // từ nền khi app chưa có quyền thông báo toàn màn hình): mở khoá vào app là thấy S25,
        // không phải nghe chuông mà không có chỗ tắt. S25 đang mở thì chỉ gộp, không mở thêm.
        final String[] ringing = AlarmPlayer.merged();
        if (!ringing[1].isEmpty()) deliverAlarm(ringing[0], ringing[1]);
    }

    @Override
    protected void onPause() {
        if (resumed.get() == this) resumed.clear();
        isResumed = false;
        pausedAt = SystemClock.elapsedRealtime();
        super.onPause();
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
        try {
            unregisterReceiver(screenOff);
        } catch (IllegalArgumentException ignored) {
        }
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
                case "clearAllAlarms": {
                    AlarmScheduler.clearAll(this);
                    AlarmPlayer.clearAll(this);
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
                case "resolveAlarm": {
                    // Liều S25 đã xử lý; trả về các liều còn reo (S25 gộp chúng vào).
                    String payload = call.argument("payload");
                    result.success(AlarmPlayer.resolve(this,
                            Arrays.asList((payload != null ? payload : "").split("\n"))));
                    break;
                }
                case "snoozeAlarm": {
                    result.success(AlarmPlayer.snooze(this, call.argument("payload")));
                    break;
                }
                case "getSnooze": {
                    Map<String, Object> s = new HashMap<>();
                    s.put("enabled", AlarmPlayer.snoozeEnabled(this));
                    s.put("minutes", AlarmPlayer.snoozeMinutes(this));
                    s.put("repeat", AlarmPlayer.snoozeRepeat(this));
                    String payload = call.argument("payload");
                    s.put("can_snooze", AlarmPlayer.canSnooze(this, payload != null ? payload : ""));
                    result.success(s);
                    break;
                }
                case "setSnooze": {
                    Boolean enabled = call.argument("enabled");
                    Number minutes = call.argument("minutes");
                    Number repeat = call.argument("repeat");
                    AlarmPlayer.setSnooze(this, !Boolean.FALSE.equals(enabled),
                            minutes != null ? minutes.intValue() : 5, repeat != null ? repeat.intValue() : 3);
                    result.success(null);
                    break;
                }
                case "setAlarmScreenOpen": {
                    alarmScreenOpen = Boolean.TRUE.equals(call.argument("open"));
                    // Like AlarmRingActivity: the alarm screen never times out, which is also
                    // what lets a screen-off mean "power key" (DFOI-395).
                    if (alarmScreenOpen && !AlarmPlayer.merged()[1].isEmpty()) {
                        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                    } else {
                        getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                    }
                    result.success(null);
                    break;
                }
                case "lockScreenAlarm": {
                    // Màn chuông chỉ hiện trên màn hình khoá qua full-screen intent (DFOI-314).
                    // Android 14+: quyền đó người dùng tự bật.
                    Map<String, Object> s = new HashMap<>();
                    s.put("full_screen", Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE
                            || getSystemService(NotificationManager.class).canUseFullScreenIntent());
                    // ColorOS (OPPO/OnePlus/realme) còn giấu màn chuông sau màn khoá khi tắt "Hiển thị
                    // ứng dụng bật lên trong khi ở dưới nền". Máy khác không có op này: null.
                    s.put("popup", null);
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) try {
                        s.put("popup", getSystemService(AppOpsManager.class).unsafeCheckOpNoThrow(
                                "android:background_start_activity", Process.myUid(), getPackageName())
                                == AppOpsManager.MODE_ALLOWED);
                    } catch (IllegalArgumentException ignored) {
                    }
                    result.success(s);
                    break;
                }
                case "openAlarmSettings": {
                    Uri pkg = Uri.parse("package:" + getPackageName());
                    String page = call.argument("page");
                    Intent intent;
                    if ("full_screen".equals(page)) {
                        intent = new Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, pkg);
                    } else if ("notifications".equals(page)) {
                        intent = new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, getPackageName());
                    } else {
                        // "popup": trang riêng của ColorOS cần quyền hệ thống, nên mở Thông tin ứng dụng.
                        intent = new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg);
                    }
                    try {
                        startActivity(intent);
                    } catch (Exception e) {
                        startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg));
                    }
                    result.success(null);
                    break;
                }
                case "getPendingAlarm": {
                    if (pendingAlarmData != null) {
                        Map<String, Object> copy = new HashMap<>(pendingAlarmData);
                        pendingAlarmData = null;
                        result.success(copy);
                    } else if (!AlarmPlayer.merged()[1].isEmpty()) {
                        // Mở app lần đầu (Dart chưa nghe kịp lúc onResume) trong lúc chuông đang reo.
                        final String[] ringing = AlarmPlayer.merged();
                        Map<String, Object> data = new HashMap<>();
                        data.put("drug_name", ringing[0]);
                        data.put("payload", ringing[1]);
                        result.success(data);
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

        // DFOI-335: lưu tệp đính kèm tư vấn (lib/features/consultation/attachment_downloads.dart).
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), "drfamilyoi/attachment_downloads")
                .setMethodCallHandler((call, result) -> {
                    try {
                        switch (call.method) {
                            case "needsStoragePermission":
                                result.success(AttachmentDownloads.needsStoragePermission(this));
                                break;
                            case "enqueue":
                                result.success(AttachmentDownloads.enqueue(this, call.argument("url"),
                                        call.argument("name"), call.argument("mime"), call.argument("kind")));
                                break;
                            case "query":
                                result.success(AttachmentDownloads.query(this, call.argument("ids")));
                                break;
                            case "cancel": {
                                Number id = call.argument("id");
                                AttachmentDownloads.cancel(this, id.longValue());
                                result.success(null);
                                break;
                            }
                            default: result.notImplemented();
                        }
                    } catch (Exception e) {
                        Log.w(TAG, "attachment_downloads " + call.method + " failed", e);
                        result.error("download", e.getMessage(), null);
                    }
                });
    }

    // ── Hardware keys on S25 (DFOI-395) ──────────────────────────────────────────

    /** S25 is open and an alarm is really ringing (not just S25 left open after it stopped). */
    private boolean alarmRinging() {
        return alarmScreenOpen && !AlarmPlayer.merged()[1].isEmpty();
    }

    /** Volume keys on S25 snooze instead of changing the volume. */
    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {
        if (AlarmPlayer.isSnoozeKey(event.getKeyCode()) && alarmRinging()) {
            if (event.getAction() == KeyEvent.ACTION_UP && !event.isCanceled()) hardwareSnooze();
            return true;
        }
        return super.dispatchKeyEvent(event);
    }

    /**
     * S25 owns the list of doses (some may already be ticked), so it does the snooze itself,
     * exactly as its snooze button would.
     */
    private void hardwareSnooze() {
        if (!alarmRinging() || methodChannel == null) return;
        runOnUiThread(() -> methodChannel.invokeMethod("onAlarmHardwareSnooze", null));
    }

    // ── Helpers ────────────────────────────────────────────────────────────────

    private void handleAlarmIntent(Intent intent) {
        if (intent == null) return;
        // DFOI-486: the dose notification was tapped. A cold start lands on Today anyway (S01 → goHome);
        // a running app is told to go there. Harmless for anyone to send: it only opens Today.
        if (DoseNotice.ACTION_OPEN_TODAY.equals(intent.getAction())) {
            intent.setAction(null);
            if (methodChannel != null) runOnUiThread(() -> methodChannel.invokeMethod("openToday", null));
            return;
        }
        final String payload  = intent.getStringExtra("payload");
        final String drugName = intent.getStringExtra("drug_name");
        // Chỉ chuông thuốc (AlarmRingActivity, AlarmScheduler) đặt from_alarm. Không suy từ "payload":
        // flutter_local_notifications cũng gắn extra đó vào mọi thông báo, kể cả push tư vấn/lịch hẹn.
        final boolean fromAlarm = intent.getBooleanExtra("from_alarm", false);

        Log.i(TAG, "handleAlarmIntent action=" + intent.getAction() + " fromAlarm=" + fromAlarm);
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
