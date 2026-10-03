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
 * 3. Wakes screen and launches MainActivity.
 */
public class AlarmReceiver extends BroadcastReceiver {
    private static final String TAG = "DrFamilyOiAlarm";
    public static final String ACTION_ALARM_FIRE    = "com.drfamilyoi.ACTION_ALARM_FIRE";
    public static final String ACTION_ALARM_DISMISS = "com.drfamilyoi.ACTION_ALARM_DISMISS";

    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null) return;
        final String action = intent.getAction();
        Log.i(TAG, "AlarmReceiver.onReceive: " + action);

        if (ACTION_ALARM_DISMISS.equals(action) || "com.drfamilyoi.ACTION_DISMISS_ALARM".equals(action)) {
            AlarmPlayer.stop(context);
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

        // 3. Launch MainActivity over lock screen
        try {
            Intent activityIntent = new Intent(context, MainActivity.class);
            activityIntent.setAction(Intent.ACTION_MAIN);
            activityIntent.addCategory(Intent.CATEGORY_LAUNCHER);
            activityIntent.addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK |
                    Intent.FLAG_ACTIVITY_REORDER_TO_FRONT |
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            );
            activityIntent.putExtra("from_alarm", true);
            if (payload != null) activityIntent.putExtra("payload", payload);
            if (drugName != null) activityIntent.putExtra("drug_name", drugName);
            context.startActivity(activityIntent);
            Log.i(TAG, "AlarmReceiver started MainActivity");
        } catch (Exception e) {
            Log.e(TAG, "AlarmReceiver startActivity error: " + e.getMessage());
        }
    }
}
