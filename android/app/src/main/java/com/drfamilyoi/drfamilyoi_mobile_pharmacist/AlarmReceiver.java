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
            final String payload  = intent.getStringExtra("payload");
            final String drugName = intent.getStringExtra("drug_name");

            // Tell MainActivity to dismiss S25 screen and record dose taken
            try {
                Intent dismissActivityIntent = new Intent(context, MainActivity.class);
                dismissActivityIntent.setAction(ACTION_ALARM_DISMISS);
                dismissActivityIntent.addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK |
                        Intent.FLAG_ACTIVITY_SINGLE_TOP |
                        Intent.FLAG_ACTIVITY_CLEAR_TOP
                );
                if (payload != null) dismissActivityIntent.putExtra("payload", payload);
                if (drugName != null) dismissActivityIntent.putExtra("drug_name", drugName);
                context.startActivity(dismissActivityIntent);
            } catch (Exception e) {
                Log.w(TAG, "Dismiss activity launch note: " + e.getMessage());
            }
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

        // Keep process alive during cold start from terminated state
        final PendingResult pendingResult = goAsync();

        new Thread(() -> {
            try {
                // 1. Acquire partial wake lock to ensure process stays awake
                try {
                    PowerManager pm = (PowerManager) context.getSystemService(Context.POWER_SERVICE);
                    if (pm != null) {
                        PowerManager.WakeLock partialLock = pm.newWakeLock(
                                PowerManager.PARTIAL_WAKE_LOCK,
                                "drfamilyoi:alarm_partial_wake"
                        );
                        partialLock.acquire(15000); // 15 seconds to keep CPU awake while service starts
                    }
                } catch (Exception e) {
                    Log.w(TAG, "Partial WakeLock error: " + e.getMessage());
                }

                // 2. Play audio + post notification (works completely offline and when app is closed)
                AlarmPlayer.play(context, drugName, payload);

                // 3. (Removed startActivity directly, relying on setFullScreenIntent in AlarmPlayer)
                Log.i(TAG, "AlarmReceiver posted fullScreenIntent notification");
            } finally {
                // Keep receiver active for 2.5 seconds so AlarmService can complete startForeground
                try {
                    Thread.sleep(2500);
                } catch (InterruptedException ignored) {}
                pendingResult.finish();
            }
        }).start();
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
        showIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_REORDER_TO_FRONT | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        showIntent.putExtra("from_alarm", true);
        if (payload != null) showIntent.putExtra("payload", payload);
        if (drugName != null) showIntent.putExtra("drug_name", drugName);
        PendingIntent showPi = PendingIntent.getActivity(context, snoozeId, showIntent, piFlags);

        boolean scheduled = false;
        try {
            boolean canExact = true;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                canExact = am.canScheduleExactAlarms();
            }
            if (canExact) {
                AlarmManager.AlarmClockInfo clockInfo = new AlarmManager.AlarmClockInfo(triggerAt, showPi);
                am.setAlarmClock(clockInfo, firePi);
                scheduled = true;
            }
        } catch (Exception ignored) {}

        if (!scheduled) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, firePi);
                } else {
                    am.setExact(AlarmManager.RTC_WAKEUP, triggerAt, firePi);
                }
                scheduled = true;
            } catch (Exception ignored) {}
        }

        if (!scheduled) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, firePi);
                } else {
                    am.set(AlarmManager.RTC_WAKEUP, triggerAt, firePi);
                }
            } catch (Exception ignored) {}
        }
        Log.i(TAG, "Snoozed alarm 5 minutes for " + drugName);
    }
}
