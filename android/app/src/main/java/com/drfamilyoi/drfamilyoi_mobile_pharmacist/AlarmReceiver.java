package com.drfamilyoi.drfamilyoi_mobile_pharmacist;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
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
            scheduleSnoozeAlarm(context, drugName, payload, 5 * 60 * 1000L);
            return;
        }

        final String payload  = intent.getStringExtra("payload");
        final String drugName = intent.getStringExtra("drug_name");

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

        // 2. Play audio + post notification (works completely offline and when app is closed)
        AlarmPlayer.play(context, drugName, payload);

        // 3. Ring screen over the lock screen (Android 10+ may block this from the
        //    background; the notification's full-screen intent opens the same screen).
        try {
            context.startActivity(AlarmPlayer.ringIntent(context, drugName, payload));
            Log.i(TAG, "AlarmReceiver started AlarmRingActivity");
        } catch (Exception e) {
            Log.e(TAG, "AlarmReceiver startActivity error: " + e.getMessage());
        }
    }

    private void scheduleSnoozeAlarm(Context context, String drugName, String payload, long delayMs) {
        AlarmManager am = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
        if (am == null) return;
        int snoozeId = (int) (System.currentTimeMillis() % Integer.MAX_VALUE);
        long triggerAt = System.currentTimeMillis() + delayMs;

        Intent fireIntent = new Intent(context, AlarmReceiver.class);
        fireIntent.setAction(AlarmReceiver.ACTION_ALARM_FIRE);
        fireIntent.putExtra("id", snoozeId);
        fireIntent.putExtra("drug_name", drugName);
        fireIntent.putExtra("payload", payload);
        fireIntent.addFlags(Intent.FLAG_RECEIVER_FOREGROUND);

        int piFlags = Build.VERSION.SDK_INT >= Build.VERSION_CODES.M
                ? PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
                : PendingIntent.FLAG_UPDATE_CURRENT;

        PendingIntent firePi = PendingIntent.getBroadcast(context, snoozeId, fireIntent, piFlags);

        Intent showIntent = new Intent(context, MainActivity.class);
        showIntent.setAction(Intent.ACTION_MAIN);
        showIntent.addCategory(Intent.CATEGORY_LAUNCHER);
        showIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        PendingIntent showPi = PendingIntent.getActivity(context, snoozeId, showIntent, piFlags);

        AlarmManager.AlarmClockInfo clockInfo = new AlarmManager.AlarmClockInfo(triggerAt, showPi);
        am.setAlarmClock(clockInfo, firePi);
        Log.i(TAG, "Snoozed alarm 5 minutes for " + drugName);
    }
}
