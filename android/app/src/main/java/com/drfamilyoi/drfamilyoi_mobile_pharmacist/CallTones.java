package com.drfamilyoi.drfamilyoi_mobile_pharmacist;

import android.content.Context;
import android.content.res.AssetFileDescriptor;
import android.media.AudioAttributes;
import android.media.AudioManager;
import android.media.MediaPlayer;
import android.media.RingtoneManager;
import android.net.Uri;
import android.os.Build;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.util.Log;

/**
 * Âm báo cuộc gọi tư vấn (DFOI-303). Một âm một lúc; mọi lần bắt đầu đều dừng âm cũ trước,
 * và stop() gọi bao nhiêu lần cũng được.
 *  - ringtone: chuông mặc định của máy khi đang bật tiếng; máy đang rung, im lặng hoặc âm lượng
 *    chuông bằng 0 thì chỉ rung.
 *  - ringback: tút chờ (res/raw/call_ringback.wav) ở luồng tín hiệu cuộc gọi.
 */
final class CallTones {
    private static final String TAG = "DrFamilyOiCall";
    private static final long[] PATTERN = {0, 800, 1200};
    private static MediaPlayer player;
    private static Vibrator vibrator;

    private CallTones() {}

    static synchronized void ringtone(Context context) {
        stop();
        context = context.getApplicationContext(); // không giữ Activity trong biến static
        AudioManager am = (AudioManager) context.getSystemService(Context.AUDIO_SERVICE);
        int mode = am == null ? AudioManager.RINGER_MODE_NORMAL : am.getRingerMode();
        // Rung/im lặng, hoặc âm lượng chuông bằng 0: chỉ rung, kẻo cuộc gọi đến hoàn toàn im.
        if (mode != AudioManager.RINGER_MODE_NORMAL
                || (am != null && am.getStreamVolume(AudioManager.STREAM_RING) == 0)) {
            vibrate(context);
            return;
        }
        // getDefaultUri do settings provider phục vụ, không cần quyền; URI content:// thật của
        // getActualDefaultRingtoneUri hay ném SecurityException nên chỉ là phương án dự phòng.
        if (play(context, RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE), 0,
                AudioAttributes.USAGE_NOTIFICATION_RINGTONE)) return;
        Uri actual = RingtoneManager.getActualDefaultRingtoneUri(context, RingtoneManager.TYPE_RINGTONE);
        if (actual == null || !play(context, actual, 0, AudioAttributes.USAGE_NOTIFICATION_RINGTONE)) vibrate(context);
    }

    static synchronized void ringback(Context context) {
        stop();
        context = context.getApplicationContext();
        int res = context.getResources().getIdentifier("call_ringback", "raw", context.getPackageName());
        if (res != 0) play(context, null, res, AudioAttributes.USAGE_VOICE_COMMUNICATION_SIGNALLING);
    }

    static synchronized void stop() {
        if (player != null) {
            try {
                player.stop();
            } catch (Exception ignored) {
            }
            player.release();
            player = null;
        }
        if (vibrator != null) {
            vibrator.cancel();
            vibrator = null;
        }
    }

    private static boolean play(Context context, Uri uri, int res, int usage) {
        MediaPlayer p = new MediaPlayer();
        try {
            p.setAudioAttributes(new AudioAttributes.Builder()
                    .setUsage(usage)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build());
            if (uri != null) {
                p.setDataSource(context, uri);
            } else {
                try (AssetFileDescriptor afd = context.getResources().openRawResourceFd(res)) {
                    p.setDataSource(afd.getFileDescriptor(), afd.getStartOffset(), afd.getLength());
                }
            }
            p.setLooping(true);
            p.prepare();
            p.start();
            player = p;
            return true;
        } catch (Exception e) {
            Log.w(TAG, "tone failed: " + e.getMessage());
            p.release();
            return false;
        }
    }

    private static void vibrate(Context context) {
        Vibrator v = (Vibrator) context.getSystemService(Context.VIBRATOR_SERVICE);
        if (v == null || !v.hasVibrator()) return;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            v.vibrate(VibrationEffect.createWaveform(PATTERN, 0), new AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build());
        } else {
            v.vibrate(PATTERN, 0);
        }
        vibrator = v;
    }
}
