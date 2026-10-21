package com.drfamilyoi.drfamilyoi_mobile_pharmacist;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.res.AssetFileDescriptor;
import android.media.AudioAttributes;
import android.media.AudioManager;
import android.media.MediaPlayer;
import android.media.RingtoneManager;
import android.net.Uri;
import android.os.Build;
import android.os.PowerManager;
import android.text.TextUtils;
import android.util.Log;
import androidx.core.app.NotificationCompat;
import java.util.ArrayList;
import java.util.List;

/**
 * Owns the alarm playback and notification lifecycle independent of whether
 * the app is open, in the background, or cold-booting from a terminated state.
 */
public class AlarmPlayer {
    private static final String TAG = "DrFamilyOiAlarm";
    public static final String CHANNEL_ID = "drfamilyoi_alarm_channel_v1";
    public static final int NOTIF_ID = 9001;

    private static MediaPlayer sMediaPlayer;
    private static PowerManager.WakeLock sWakeLock;
    // Các liều đang reo chung một chuông (DFOI-278); stop() xoá.
    private static final List<String> sNames = new ArrayList<>();
    private static final List<String> sPayloads = new ArrayList<>();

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
     * màn chuông liệt kê mọi thuốc. Trước đây chuông sau ghi đè NOTIF_ID, mất tên thuốc trước.
     * Trả về {tên gộp, payload gộp}; payload nối bằng '\n' (payload một liều không có '\n').
     */
    public static synchronized String[] play(Context context, String drugName, String payload) {
        final String p = payload != null ? payload : "";
        if (!sPayloads.contains(p)) {
            sNames.add(drugName != null ? drugName : "Thuốc uống");
            sPayloads.add(p);
        }
        drugName = TextUtils.join(", ", sNames);
        payload = TextUtils.join("\n", sPayloads);

        acquireWakeLock(context);

        // 1. Immediately play audio & post notification right here so it rings reliably in background/foreground
        startAudio(context);
        postNotification(context, drugName, payload);

        // 2. Also start AlarmService to protect against process death
        try {
            Intent serviceIntent = new Intent(context, AlarmService.class);
            serviceIntent.putExtra("drug_name", drugName);
            serviceIntent.putExtra("payload", payload);
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(serviceIntent);
            } else {
                context.startService(serviceIntent);
            }
            Log.i(TAG, "AlarmPlayer: started AlarmService");
        } catch (Exception e) {
            Log.w(TAG, "AlarmService start note: " + e.getMessage());
        }
        return new String[] {drugName, payload};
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
        sNames.clear();
        sPayloads.clear();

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
            int resId = context.getResources().getIdentifier("drfamilyoi_alarm_v1", "raw", context.getPackageName());
            final Uri soundUri = resId != 0
                    ? Uri.parse("android.resource://" + context.getPackageName() + "/" + resId)
                    : RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM);

            final AudioAttributes attrs = new AudioAttributes.Builder()
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .build();

            NotificationChannel channel = new NotificationChannel(
                    CHANNEL_ID, "Báo thức uống thuốc", NotificationManager.IMPORTANCE_HIGH);
            channel.setDescription("Báo thức nhắc giờ uống thuốc đúng giờ");
            channel.setSound(soundUri, attrs);
            channel.enableVibration(true);
            channel.setBypassDnd(true);
            channel.setLockscreenVisibility(Notification.VISIBILITY_PUBLIC);
            nm.createNotificationChannel(channel);
        }

        final String title = "⏰ ĐẾN GIỜ UỐNG THUỐC";
        final String body  = drugName != null
                ? "Đã đến giờ uống " + drugName
                : "Đã đến giờ uống thuốc của bạn";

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

        return new NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
                .setContentTitle(title)
                .setContentText(body)
                .setPriority(NotificationCompat.PRIORITY_MAX)
                .setCategory(NotificationCompat.CATEGORY_ALARM)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setContentIntent(tapPi)
                .setFullScreenIntent(fullScreenPi, true)
                .setOngoing(true)
                .setAutoCancel(false)
                .addAction(android.R.drawable.ic_menu_close_clear_cancel, "Đã uống", dismissPi)
                .addAction(android.R.drawable.ic_lock_idle_alarm, "Nhắc lại sau 5 phút", snoozePi)
                .build();
    }

    private static void postNotification(Context context, String drugName, String payload) {
        NotificationManager nm = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
        if (nm == null) return;
        Notification notif = buildNotification(context, drugName, payload);
        nm.notify(NOTIF_ID, notif);
        Log.i(TAG, "AlarmPlayer: notification posted");
    }
}
