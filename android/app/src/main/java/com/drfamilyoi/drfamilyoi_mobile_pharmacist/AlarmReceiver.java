package com.drfamilyoi.drfamilyoi_mobile_pharmacist;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.os.PowerManager;
import android.util.Log;

/**
 * Catches AlarmManager.setAlarmClock() broadcasts.
 * Runs whether app is open, in background, or completely terminated.
 * 1. Plays looping alarm audio via USAGE_ALARM (AlarmPlayer).
 * 2. Posts fullScreenIntent notification with high priority.
 * 3. Wakes screen and launches AlarmRingActivity (never MainActivity: see there), or hands
 *    the dose to the app's S25 when the app is already in front.
 */
public class AlarmReceiver extends BroadcastReceiver {
    private static final String TAG = "DrFamilyOiAlarm";
    public static final String ACTION_ALARM_FIRE    = "com.drfamilyoi.ACTION_ALARM_FIRE";
    public static final String ACTION_ALARM_DISMISS = "com.drfamilyoi.ACTION_ALARM_DISMISS";
    public static final String ACTION_ALARM_SNOOZE  = "com.drfamilyoi.ACTION_ALARM_SNOOZE";

    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null) return;
        final String action = intent.getAction();
        Log.i(TAG, "AlarmReceiver.onReceive: " + action);

        if (ACTION_ALARM_DISMISS.equals(action) || "com.drfamilyoi.ACTION_DISMISS_ALARM".equals(action)) {
            AlarmPlayer.stop(context);
            return;
        }

        if (ACTION_ALARM_SNOOZE.equals(action)) {
            AlarmPlayer.snooze(context, intent.getStringExtra("payload"));
            return;
        }

        final String payload  = intent.getStringExtra("payload");
        final String drugName = intent.getStringExtra("drug_name");

        // 0. setAlarmClock() là một lần: liều hằng ngày tự hẹn lại cho ngày mai trước khi reo.
        final long endAt = intent.getLongExtra("end_at", 0);
        if (endAt > 0) {
            AlarmPlayer.resetSnoozeCount(context, payload);
            AlarmScheduler.rearmNextDay(context, intent.getIntExtra("id", 0), drugName, payload,
                    intent.getLongExtra("trigger_at", System.currentTimeMillis()), endAt);
        }

        // 1. Wake screen up immediately
        try {
            PowerManager pm = (PowerManager) context.getSystemService(Context.POWER_SERVICE);
            if (pm != null) {
                @SuppressWarnings("deprecation")
                PowerManager.WakeLock screenLock = pm.newWakeLock(
                        PowerManager.SCREEN_BRIGHT_WAKE_LOCK | PowerManager.ACQUIRE_CAUSES_WAKEUP | PowerManager.ON_AFTER_RELEASE,
                        "drfamilyoi:screen_wake"
                );
                screenLock.acquire(5000);
            }
        } catch (Exception e) {
            Log.w(TAG, "Screen WakeLock error: " + e.getMessage());
        }

        // 2. Play audio + post notification (works completely offline and when app is closed).
        //    A dose due while another still rings joins that alarm instead (DFOI-278).
        final String[] merged = AlarmPlayer.play(context, drugName, payload);

        // 3. App đang mở trước mặt (đã mở khoá): đưa liều vào S25 của app, S25 đang mở thì
        //    gộp vào đó. Không mở thêm màn chuông đè lên app: hai màn chồng nhau là bấm
        //    "đã uống" ở màn này mà chuông của màn kia vẫn kêu.
        if (MainActivity.deliverAlarm(merged[0], merged[1])) {
            Log.i(TAG, "AlarmReceiver delivered alarm to the open app");
            return;
        }

        // 4. Ring screen over the lock screen. From the background Android 10+ blocks this
        //    (BAL_BLOCK) unless "display over other apps" is on; the real path is the
        //    notification's full-screen intent, which needs USE_FULL_SCREEN_INTENT (S44).
        try {
            context.startActivity(AlarmPlayer.ringIntent(context, merged[0], merged[1]));
            Log.i(TAG, "AlarmReceiver started AlarmRingActivity");
        } catch (Exception e) {
            Log.e(TAG, "AlarmReceiver startActivity error: " + e.getMessage());
        }
    }
}
