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
 * 3. Wakes screen and launches AlarmRingActivity (never MainActivity: see there).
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
            AlarmPlayer.stop(context);
            final String payload  = intent.getStringExtra("payload");
            final String drugName = intent.getStringExtra("drug_name");
            int snoozeId = (int) (System.currentTimeMillis() % Integer.MAX_VALUE);
            AlarmScheduler.schedule(context, snoozeId, drugName, payload,
                    System.currentTimeMillis() + 5 * 60 * 1000L, 0);
            return;
        }

        final String payload  = intent.getStringExtra("payload");
        final String drugName = intent.getStringExtra("drug_name");

        // 0. setAlarmClock() là một lần: liều hằng ngày tự hẹn lại cho ngày mai trước khi reo.
        final long endAt = intent.getLongExtra("end_at", 0);
        if (endAt > 0) {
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

        // 3. Ring screen over the lock screen (Android 10+ may block this from the
        //    background; the notification's full-screen intent opens the same screen).
        try {
            context.startActivity(AlarmPlayer.ringIntent(context, merged[0], merged[1]));
            Log.i(TAG, "AlarmReceiver started AlarmRingActivity");
        } catch (Exception e) {
            Log.e(TAG, "AlarmReceiver startActivity error: " + e.getMessage());
        }
    }
}
