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
import android.util.Log;
import androidx.core.app.NotificationCompat;

/**
 * Owns the alarm playback and notification lifecycle independent of whether
 * the app is open, in the background, or cold-booting from a terminated state.
 */
public class AlarmPlayer {
    private static final String TAG = "DrFamilyOiAlarm";
    public static final String CHANNEL_ID = "drfamilyoi_medication_alarm_v11";
    public static final int NOTIF_ID = 9001;

    private static MediaPlayer sMediaPlayer;
    private static PowerManager.WakeLock sWakeLock;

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

    public static synchronized void play(Context context, String drugName, String payload) {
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
                try {
                    sMediaPlayer = new MediaPlayer();
                    sMediaPlayer.setAudioAttributes(attrs);
                    Uri rawUri = Uri.parse("android.resource://" + context.getPackageName() + "/" + resId);
                    sMediaPlayer.setDataSource(context, rawUri);
                    sMediaPlayer.setLooping(true);
                    sMediaPlayer.prepare();
                } catch (Exception e) {
                    Log.w(TAG, "MediaPlayer.create error: " + e.getMessage());
                    sMediaPlayer = null;
                }
            }

            if (sMediaPlayer == null) {
                Uri uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM);
                if (uri == null) uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION);
                if (uri != null) {
                    try {
                        sMediaPlayer = new MediaPlayer();
                        sMediaPlayer.setAudioAttributes(attrs);
                        sMediaPlayer.setDataSource(context, uri);
                        sMediaPlayer.setLooping(true);
                        sMediaPlayer.prepare();
                    } catch (Exception e) {
                        Log.w(TAG, "Fallback ringtone error: " + e.getMessage());
                        sMediaPlayer = null;
                    }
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
        
        int resId = context.getResources().getIdentifier("drfamilyoi_alarm_v1", "raw", context.getPackageName());
        if (resId == 0) {
            resId = context.getResources().getIdentifier("special_ringtone", "raw", context.getPackageName());
        }
        final Uri soundUri = resId != 0
                ? Uri.parse("android.resource://" + context.getPackageName() + "/" + resId)
                : RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM);

        final AudioAttributes attrs = new AudioAttributes.Builder()
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .setUsage(AudioAttributes.USAGE_ALARM)
                .build();

        if (nm != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            NotificationChannel channel = new NotificationChannel(
                    CHANNEL_ID, "Nhắc nhở uống thuốc", NotificationManager.IMPORTANCE_HIGH);
            channel.setDescription("Báo thức và thông báo nhắc giờ uống thuốc");
            channel.setSound(soundUri, attrs);
            channel.enableVibration(true);
            channel.setVibrationPattern(new long[]{0, 500, 250, 500, 250, 500});
            channel.enableLights(true);
            channel.setLightColor(0xFF10B981);
            try {
                channel.setBypassDnd(true);
            } catch (Exception ignored) {}
            channel.setLockscreenVisibility(Notification.VISIBILITY_PUBLIC);
            nm.createNotificationChannel(channel);
        }

        final String title = "⏰ ĐẾN GIỜ UỐNG THUỐC";
        final String body  = (drugName != null && !drugName.trim().isEmpty())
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
        if (payload != null) dismissIntent.putExtra("payload", payload);
        if (drugName != null) dismissIntent.putExtra("drug_name", drugName);
        PendingIntent dismissPi = PendingIntent.getBroadcast(context, 2, dismissIntent, piFlags);

        Intent snoozeIntent = new Intent(context, AlarmReceiver.class);
        snoozeIntent.setAction(AlarmReceiver.ACTION_ALARM_SNOOZE);
        if (payload != null) snoozeIntent.putExtra("payload", payload);
        if (drugName != null) snoozeIntent.putExtra("drug_name", drugName);
        PendingIntent snoozePi = PendingIntent.getBroadcast(context, 3, snoozeIntent, piFlags);

        int icon = context.getApplicationInfo().icon;
        if (icon == 0) {
            icon = context.getResources().getIdentifier("ic_launcher", "mipmap", context.getPackageName());
        }
        if (icon == 0) {
            icon = android.R.drawable.ic_dialog_alert;
        }

        return new NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(icon)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(new NotificationCompat.BigTextStyle().bigText(body))
                .setPriority(NotificationCompat.PRIORITY_MAX)
                .setCategory(NotificationCompat.CATEGORY_ALARM)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setContentIntent(tapPi)
                .setFullScreenIntent(fullScreenPi, true)
                .setOngoing(true)
                .setAutoCancel(false)
                .setSound(soundUri, AudioManager.STREAM_ALARM)
                .setVibrate(new long[]{0, 500, 250, 500, 250, 500})
                .setDefaults(NotificationCompat.DEFAULT_LIGHTS)
                .addAction(icon, "Đã uống", dismissPi)
                .addAction(icon, "Nhắc lại sau 5 phút", snoozePi)
                .build();
    }

    private static void postNotification(Context context, String drugName, String payload) {
        NotificationManager nm = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
        if (nm == null) return;

        // Clean up duplicate FCM background notifications if any
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            try {
                for (android.service.notification.StatusBarNotification sbn : nm.getActiveNotifications()) {
                    if ("medication_reminders".equals(sbn.getNotification().getChannelId())) {
                        nm.cancel(sbn.getId());
                    }
                }
            } catch (Exception e) {
                Log.w(TAG, "Failed to cancel duplicate FCM notifications: " + e.getMessage());
            }
        }

        Notification notif = buildNotification(context, drugName, payload);
        nm.notify(NOTIF_ID, notif);
        Log.i(TAG, "AlarmPlayer: notification posted");
    }
}
