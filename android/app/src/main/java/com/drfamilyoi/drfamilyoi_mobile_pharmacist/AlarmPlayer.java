package com.drfamilyoi.drfamilyoi_mobile_pharmacist;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.res.AssetFileDescriptor;
import android.media.AudioAttributes;
import android.media.AudioManager;
import android.media.MediaPlayer;
import android.media.RingtoneManager;
import android.net.Uri;
import android.os.Build;
import android.os.PowerManager;
import android.os.SystemClock;
import android.text.TextUtils;
import android.util.Log;
import android.view.KeyEvent;
import androidx.core.app.NotificationCompat;
import androidx.core.content.ContextCompat;
import java.net.URLDecoder;
import java.util.ArrayList;
import java.util.Collection;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Owns the alarm playback and notification lifecycle independent of whether
 * the app is open, in the background, or cold-booting from a terminated state.
 */
public class AlarmPlayer {
    private static final String TAG = "DrFamilyOiAlarm";
    // Kênh im lặng: tiếng chuông chỉ do sMediaPlayer phát. Kênh v1 (Dart vẫn dùng cho "sắp hết thuốc")
    // mang chính file chuông, nên mỗi lần đăng lại thông báo (play, AlarmService, liều gộp vào) hệ
    // thống phát thêm một lượt chồng lên tiếng đang lặp. Âm thanh của kênh không đổi được sau khi
    // tạo, vì vậy phải là id mới.
    public static final String CHANNEL_ID = "drfamilyoi_alarm_ring_v2";
    public static final int NOTIF_ID = 9001;

    private static MediaPlayer sMediaPlayer;
    private static PowerManager.WakeLock sWakeLock;
    // Các liều đang reo chung một chuông (DFOI-278): payload một liều → tên thuốc. stop() xoá.
    private static final Map<String, String> sRinging = new LinkedHashMap<>();

    public static synchronized void acquireWakeLock(Context context) {
        try {
            PowerManager pm = (PowerManager) context.getSystemService(Context.POWER_SERVICE);
            if (pm != null) {
                if (sWakeLock != null && sWakeLock.isHeld()) {
                    sWakeLock.release();
                }
                sWakeLock = pm.newWakeLock(
                        PowerManager.PARTIAL_WAKE_LOCK | PowerManager.ACQUIRE_CAUSES_WAKEUP,
                        "drfamilyoi:alarm_player_wake"
                );
                sWakeLock.acquire(10 * 60 * 1000L); // 10 minutes max
            }
        } catch (Exception e) {
            Log.w(TAG, "WakeLock error: " + e.getMessage());
        }
    }

    /**
     * Liều đến giờ trong lúc chuông khác còn reo thì gộp vào chuông đó: một thông báo, một
     * màn chuông liệt kê mọi thuốc. [payload] có thể là nhiều liều nối bằng '\n' (chuông nhắc
     * lại của cả nhóm): tách ra từng liều, không thì nhóm đó thành một dòng tên lặp lại.
     * Trả về {tên gộp, payload gộp}.
     */
    public static synchronized String[] play(Context context, String drugName, String payload) {
        final String[] parts = (payload != null ? payload : "").split("\n");
        for (String p : parts) {
            if (sRinging.containsKey(p)) continue;
            String name = nameOf(p);
            if (name == null) name = drugName != null && parts.length == 1 ? drugName : "Thuốc uống";
            sRinging.put(p, name);
        }
        final String[] merged = merged();

        acquireWakeLock(context);

        // 1. Immediately play audio & post notification right here so it rings reliably in background/foreground
        startAudio(context);
        postNotification(context, merged[0], merged[1]);

        // 2. Also start AlarmService to protect against process death
        try {
            Intent serviceIntent = new Intent(context, AlarmService.class);
            serviceIntent.putExtra("drug_name", merged[0]);
            serviceIntent.putExtra("payload", merged[1]);
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(serviceIntent);
            } else {
                context.startService(serviceIntent);
            }
            Log.i(TAG, "AlarmPlayer: started AlarmService");
        } catch (Exception e) {
            Log.w(TAG, "AlarmService start note: " + e.getMessage());
        }
        return merged;
    }

    /** {tên gộp, payload gộp} của các liều đang reo; payload "" khi không còn liều nào. */
    static synchronized String[] merged() {
        return new String[] {TextUtils.join(", ", sRinging.values()), TextUtils.join("\n", sRinging.keySet())};
    }

    /**
     * Đã xử lý (uống, bỏ qua, nhắc lại) đúng các liều [payloads]: bỏ chúng khỏi chuông. Chuông
     * chỉ tắt khi không còn liều nào khác đang reo. Trước đây "đã uống" ở bất kỳ đâu tắt cả
     * chuông, kể cả liều vừa đến mà màn đang mở chưa có.
     * Trả về payload gộp của các liều còn reo ("" nếu chuông đã tắt).
     */
    public static synchronized String resolve(Context context, Collection<String> payloads) {
        SharedPreferences.Editor counts = snoozeCounts(context).edit();
        for (String p : payloads) {
            sRinging.remove(p);
            counts.remove(p);
        }
        counts.apply();
        if (sRinging.isEmpty()) {
            stop(context);
            return "";
        }
        final String[] merged = merged();
        postNotification(context, merged[0], merged[1]);
        AlarmRingActivity.refreshIfShowing(merged[0], merged[1]);
        return merged[1];
    }

    // ── Nhắc lại (snooze): một cài đặt chung cho mọi thuốc, sửa ở S56 ───────────────

    private static SharedPreferences snoozeSettings(Context context) {
        return context.getSharedPreferences("drfamilyoi_snooze_settings", Context.MODE_PRIVATE);
    }

    /** Số lần đã nhắc lại của từng liều; xoá khi liều được uống hoặc bỏ qua. */
    private static SharedPreferences snoozeCounts(Context context) {
        return context.getSharedPreferences("drfamilyoi_snooze_counts", Context.MODE_PRIVATE);
    }

    static boolean snoozeEnabled(Context context) {
        return snoozeSettings(context).getBoolean("enabled", true);
    }

    static int snoozeMinutes(Context context) {
        return snoozeSettings(context).getInt("minutes", 5);
    }

    /** Số lần nhắc lại tối đa; 0 = không giới hạn. */
    static int snoozeRepeat(Context context) {
        return snoozeSettings(context).getInt("repeat", 3);
    }

    static void setSnooze(Context context, boolean enabled, int minutes, int repeat) {
        snoozeSettings(context).edit()
                .putBoolean("enabled", enabled)
                .putInt("minutes", Math.max(1, Math.min(minutes, 60)))
                .putInt("repeat", Math.max(0, repeat))
                .apply();
    }

    /** Còn nhắc lại được nhóm liều [payload] không: đang bật và chưa liều nào hết lượt. */
    static boolean canSnooze(Context context, String payload) {
        if (!snoozeEnabled(context)) return false;
        final int repeat = snoozeRepeat(context);
        if (repeat == 0) return true;
        for (String p : (payload != null ? payload : "").split("\n")) {
            if (snoozeCounts(context).getInt(p, 0) >= repeat) return false;
        }
        return true;
    }

    /** Cữ hằng ngày reo lần đầu trong ngày: payload ngày nào cũng như nhau, đếm lại từ 0. */
    static void resetSnoozeCount(Context context, String payload) {
        snoozeCounts(context).edit().remove(payload != null ? payload : "").apply();
    }

    /** Stops ringing alarms and clears per-dose snooze counters containing medication payloads on logout. */
    static void clearAll(Context context) {
        stop(context);
        snoozeCounts(context).edit().clear().apply();
    }

    static String snoozeLabel(Context context) {
        return "Nhắc lại sau " + snoozeMinutes(context) + " phút";
    }

    /**
     * Nhắc lại cả nhóm liều [payload] (nối '\n'): một chuông một lần sau N phút, rồi bỏ nhóm
     * khỏi chuông đang reo. Màn chuông, nút trên thông báo và S25 đều đi qua đây.
     * Trả về false, không hẹn gì, khi nhắc lại đang tắt hoặc đã hết lượt.
     */
    static synchronized boolean snooze(Context context, String payload) {
        if (payload == null || !canSnooze(context, payload)) return false;
        final List<String> payloads = new ArrayList<>();
        final List<String> names = new ArrayList<>();
        final Map<String, Integer> counts = new LinkedHashMap<>();
        for (String p : payload.split("\n")) {
            payloads.add(p);
            String n = sRinging.get(p);
            if (n == null) n = nameOf(p);
            names.add(n != null ? n : "Thuốc uống");
            counts.put(p, snoozeCounts(context).getInt(p, 0) + 1);
        }
        int snoozeId = (int) (System.currentTimeMillis() % Integer.MAX_VALUE);
        AlarmScheduler.schedule(context, snoozeId, TextUtils.join(", ", names), payload,
                System.currentTimeMillis() + snoozeMinutes(context) * 60 * 1000L, 0);
        resolve(context, payloads);
        // resolve() xoá số lần nhắc; liều được nhắc lại thì giữ cho lần reo tới.
        SharedPreferences.Editor edit = snoozeCounts(context).edit();
        for (Map.Entry<String, Integer> e : counts.entrySet()) edit.putInt(e.getKey(), e.getValue());
        edit.apply();
        return true;
    }

    // ── Hardware keys (DFOI-395) ─────────────────────────────────────────────────

    /**
     * Volume keys snooze a ringing alarm, like the system clock app. They are consumed while
     * an alarm screen is in front, so they never just change the alarm volume.
     */
    static boolean isSnoozeKey(int keyCode) {
        return keyCode == KeyEvent.KEYCODE_VOLUME_UP
                || keyCode == KeyEvent.KEYCODE_VOLUME_DOWN
                || keyCode == KeyEvent.KEYCODE_VOLUME_MUTE;
    }

    /**
     * An Activity never sees the power key; it only sees the screen turning off. Both alarm
     * screens keep the screen on (FLAG_KEEP_SCREEN_ON), so a screen-off while one of them is
     * in front, or was paused a moment ago (the broadcast can arrive after onPause), is the
     * power button, not the screen timeout.
     */
    static boolean screenOffWasPowerKey(boolean resumed, long pausedAtElapsed) {
        return resumed || SystemClock.elapsedRealtime() - pausedAtElapsed < 2000;
    }

    /** Trường thứ [i] của payload một liều, đã giải mã (xem MedicationTasks._payload). */
    static String field(String payload, int i) {
        if (payload == null || !payload.startsWith("dose_")) return null;
        String[] parts = payload.split("__", -1);
        if (parts.length <= i || parts[i].isEmpty()) return null;
        try {
            return URLDecoder.decode(parts[i], "UTF-8");
        } catch (Exception e) {
            return parts[i];
        }
    }

    static String nameOf(String payload) {
        return field(payload, 1);
    }

    public static synchronized void startAudio(Context context) {
        try {
            if (sMediaPlayer != null && sMediaPlayer.isPlaying()) {
                Log.i(TAG, "AlarmPlayer: audio is already playing, keeping existing playback");
                return;
            }
            stopAudioOnly();

            int resId = context.getResources().getIdentifier("drfamilyoi_alarm_v1", "raw", context.getPackageName());
            if (resId == 0) {
                resId = context.getResources().getIdentifier("special_ringtone", "raw", context.getPackageName());
            }

            final AudioAttributes attrs = new AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build();

            if (resId != 0) {
                sMediaPlayer = new MediaPlayer();
                sMediaPlayer.setAudioAttributes(attrs);
                AssetFileDescriptor afd = context.getResources().openRawResourceFd(resId);
                if (afd != null) {
                    sMediaPlayer.setDataSource(afd.getFileDescriptor(), afd.getStartOffset(), afd.getLength());
                    afd.close();
                    sMediaPlayer.setLooping(true);
                    sMediaPlayer.prepare();
                } else {
                    sMediaPlayer.release();
                    sMediaPlayer = null;
                }
            }

            if (sMediaPlayer == null) {
                Uri uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM);
                if (uri == null) uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION);
                if (uri != null) {
                    sMediaPlayer = new MediaPlayer();
                    sMediaPlayer.setAudioAttributes(attrs);
                    sMediaPlayer.setDataSource(context, uri);
                    sMediaPlayer.setLooping(true);
                    sMediaPlayer.prepare();
                }
            }

            if (sMediaPlayer != null) {
                AudioManager am = (AudioManager) context.getSystemService(Context.AUDIO_SERVICE);
                if (am != null) {
                    int max = am.getStreamMaxVolume(AudioManager.STREAM_ALARM);
                    int current = am.getStreamVolume(AudioManager.STREAM_ALARM);
                    if (current == 0) {
                        am.setStreamVolume(AudioManager.STREAM_ALARM, (int) (max * 0.7), 0);
                    }
                }
                sMediaPlayer.setLooping(true);
                sMediaPlayer.start();
                Log.i(TAG, "AlarmPlayer: audio started looping (drfamilyoi_alarm_v1)");
            }
        } catch (Exception e) {
            Log.e(TAG, "AlarmPlayer audio error: " + e.getMessage(), e);
        }
    }

    public static synchronized void stop(Context context) {
        stopAudioOnly();
        sRinging.clear();

        try {
            if (sWakeLock != null && sWakeLock.isHeld()) {
                sWakeLock.release();
                sWakeLock = null;
            }
        } catch (Exception ignored) {}

        try {
            NotificationManager nm = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
            if (nm != null) nm.cancel(NOTIF_ID);
        } catch (Exception ignored) {}

        try {
            context.stopService(new Intent(context, AlarmService.class));
        } catch (Exception ignored) {}

        AlarmRingActivity.finishIfShowing();
        MainActivity.releaseKeepScreenOn();
        Log.i(TAG, "AlarmPlayer: stopped");
    }

    private static synchronized void stopAudioOnly() {
        if (sMediaPlayer != null) {
            try {
                if (sMediaPlayer.isPlaying()) sMediaPlayer.stop();
                sMediaPlayer.release();
            } catch (Exception ignored) {}
            sMediaPlayer = null;
            Log.i(TAG, "AlarmPlayer: audio released");
        }
    }

    static Intent ringIntent(Context context, String drugName, String payload) {
        Intent ring = new Intent(context, AlarmRingActivity.class);
        ring.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_NO_USER_ACTION);
        if (drugName != null) ring.putExtra(AlarmRingActivity.EXTRA_DRUG_NAME, drugName);
        if (payload != null) ring.putExtra(AlarmRingActivity.EXTRA_PAYLOAD, payload);
        return ring;
    }

    public static Notification buildNotification(Context context, String drugName, String payload) {
        NotificationManager nm = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
        if (nm != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // IMPORTANCE_HIGH vẫn cần cho full-screen intent (màn chuông); chỉ bỏ âm thanh.
            NotificationChannel channel = new NotificationChannel(
                    CHANNEL_ID, "Chuông uống thuốc", NotificationManager.IMPORTANCE_HIGH);
            channel.setDescription("Màn chuông khi đến giờ uống thuốc. Tiếng chuông do ứng dụng phát.");
            channel.setSound(null, null);
            channel.enableVibration(true);
            channel.setBypassDnd(true);
            channel.setLockscreenVisibility(Notification.VISIBILITY_PUBLIC);
            nm.createNotificationChannel(channel);
        }

        final String title = "⏰ ĐẾN GIỜ UỐNG THUỐC";
        final String body  = drugName != null
                ? "Đã đến giờ sử dụng " + drugName
                : "Đã đến giờ sử dụng thuốc của bạn";

        // Màn chuông riêng (không exported), không phải MainActivity: xem AlarmRingActivity.
        Intent tapIntent = ringIntent(context, drugName, payload);

        int piFlags = Build.VERSION.SDK_INT >= Build.VERSION_CODES.M
                ? PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
                : PendingIntent.FLAG_UPDATE_CURRENT;

        PendingIntent tapPi = PendingIntent.getActivity(context, 0, tapIntent, piFlags);
        PendingIntent fullScreenPi = PendingIntent.getActivity(context, 1, tapIntent, piFlags);

        Intent dismissIntent = new Intent(context, AlarmReceiver.class);
        dismissIntent.setAction(AlarmReceiver.ACTION_ALARM_DISMISS);
        PendingIntent dismissPi = PendingIntent.getBroadcast(context, 2, dismissIntent, piFlags);

        Intent snoozeIntent = new Intent(context, AlarmReceiver.class);
        snoozeIntent.setAction(AlarmReceiver.ACTION_ALARM_SNOOZE);
        if (payload != null) snoozeIntent.putExtra("payload", payload);
        if (drugName != null) snoozeIntent.putExtra("drug_name", drugName);
        PendingIntent snoozePi = PendingIntent.getBroadcast(context, 3, snoozeIntent, piFlags);

        NotificationCompat.Builder b = new NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_notification)
                .setColor(ContextCompat.getColor(context, R.color.notification_accent))
                .setContentTitle(title)
                .setContentText(body)
                .setPriority(NotificationCompat.PRIORITY_MAX)
                .setCategory(NotificationCompat.CATEGORY_ALARM)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setContentIntent(tapPi)
                .setFullScreenIntent(fullScreenPi, true)
                // Cập nhật danh sách liều (liều gộp vào, AlarmService đăng lại) không rung lại.
                .setOnlyAlertOnce(true)
                .setOngoing(true)
                .setAutoCancel(false)
                .addAction(android.R.drawable.ic_menu_close_clear_cancel, "Đã uống", dismissPi);
        if (canSnooze(context, payload)) b.addAction(R.drawable.ic_notification, snoozeLabel(context), snoozePi);
        return b.build();
    }

    private static void postNotification(Context context, String drugName, String payload) {
        NotificationManager nm = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
        if (nm == null) return;
        Notification notif = buildNotification(context, drugName, payload);
        nm.notify(NOTIF_ID, notif);
        Log.i(TAG, "AlarmPlayer: notification posted");
    }
}
