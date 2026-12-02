package com.drfamilyoi.drfamilyoi_mobile_pharmacist;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;
import android.util.Log;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONObject;

/**
 * One place that arms AlarmManager.setAlarmClock(), shared by MainActivity (Dart calls),
 * AlarmReceiver (re-arm tomorrow's dose) and BootReceiver (re-arm after reboot).
 *
 * setAlarmClock() is one-shot and is wiped on reboot, so every daily alarm is also kept in
 * SharedPreferences: id → {drug_name, payload, trigger_at, end_at}. A daily alarm re-arms
 * itself +24h each time it fires, until end_at (end of the plan's last day).
 */
public final class AlarmScheduler {
    private static final String TAG   = "DrFamilyOiAlarm";
    private static final String PREFS = "drfamilyoi_daily_alarms";
    static final long DAY_MS = 24L * 60 * 60 * 1000;

    private AlarmScheduler() {}

    /** Arms one alarm at [triggerAt]. [endAt] > 0 makes it daily and remembers it. */
    static void schedule(Context context, int id, String drugName, String payload,
                         long triggerAt, long endAt) {
        AlarmManager am = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
        if (am == null) return;

        Intent fireIntent = new Intent(context, AlarmReceiver.class);
        fireIntent.setAction(AlarmReceiver.ACTION_ALARM_FIRE);
        fireIntent.putExtra("id", id);
        fireIntent.putExtra("drug_name", drugName);
        fireIntent.putExtra("payload", payload);
        fireIntent.putExtra("trigger_at", triggerAt);
        fireIntent.putExtra("end_at", endAt);
        fireIntent.addFlags(Intent.FLAG_RECEIVER_FOREGROUND);

        PendingIntent firePi = PendingIntent.getBroadcast(context, id, fireIntent, flags(PendingIntent.FLAG_UPDATE_CURRENT));

        Intent showIntent = new Intent(context, MainActivity.class);
        showIntent.setAction(Intent.ACTION_MAIN);
        showIntent.addCategory(Intent.CATEGORY_LAUNCHER);
        showIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        PendingIntent showPi = PendingIntent.getActivity(context, id, showIntent, flags(PendingIntent.FLAG_UPDATE_CURRENT));

        am.setAlarmClock(new AlarmManager.AlarmClockInfo(triggerAt, showPi), firePi);

        if (endAt > 0) {
            try {
                JSONObject o = new JSONObject();
                o.put("drug_name", drugName);
                o.put("payload", payload);
                o.put("trigger_at", triggerAt);
                o.put("end_at", endAt);
                prefs(context).edit().putString(String.valueOf(id), o.toString()).apply();
            } catch (Exception e) {
                Log.w(TAG, "store alarm " + id + ": " + e.getMessage());
            }
        }
        Log.i(TAG, "Scheduled id=" + id + " at " + triggerAt + (endAt > 0 ? " daily until " + endAt : " once"));
    }

    static void cancel(Context context, int id) {
        prefs(context).edit().remove(String.valueOf(id)).apply();
        AlarmManager am = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
        if (am == null) return;
        Intent fireIntent = new Intent(context, AlarmReceiver.class);
        fireIntent.setAction(AlarmReceiver.ACTION_ALARM_FIRE);
        PendingIntent firePi = PendingIntent.getBroadcast(context, id, fireIntent, flags(PendingIntent.FLAG_NO_CREATE));
        if (firePi != null) {
            am.cancel(firePi);
            firePi.cancel();
            Log.i(TAG, "Canceled native alarm id=" + id);
        }
    }

    /** Cancels every stored daily alarm and wipes local alarm metadata on logout / account switch. */
    static void clearAll(Context context) {
        SharedPreferences p = prefs(context);
        List<Integer> ids = new ArrayList<>();
        for (String key : p.getAll().keySet()) {
            try {
                ids.add(Integer.parseInt(key));
            } catch (NumberFormatException ignored) {}
        }
        for (int id : ids) {
            cancel(context, id);
        }
        p.edit().clear().apply();
    }

    /** Called when a daily alarm fires: arm the same dose tomorrow, or forget it after end_at. */
    static void rearmNextDay(Context context, int id, String drugName, String payload,
                             long firedTriggerAt, long endAt) {
        long next = nextOccurrence(firedTriggerAt, System.currentTimeMillis());
        if (next > endAt) {
            prefs(context).edit().remove(String.valueOf(id)).apply();
            Log.i(TAG, "Plan ended, alarm id=" + id + " not re-armed");
            return;
        }
        schedule(context, id, drugName, payload, next, endAt);
    }

    /** After reboot / app update: every stored daily alarm comes back at its next due time. */
    static void restoreAll(Context context) {
        long now = System.currentTimeMillis();
        for (Map.Entry<String, ?> e : prefs(context).getAll().entrySet()) {
            try {
                int id = Integer.parseInt(e.getKey());
                JSONObject o = new JSONObject(String.valueOf(e.getValue()));
                long endAt = o.getLong("end_at");
                long next = o.getLong("trigger_at");
                if (next <= now) next = nextOccurrence(next, now);
                if (next > endAt) {
                    prefs(context).edit().remove(e.getKey()).apply();
                    continue;
                }
                schedule(context, id, o.optString("drug_name", "Thuốc uống"), o.optString("payload", ""), next, endAt);
            } catch (Exception ex) {
                Log.w(TAG, "restore alarm " + e.getKey() + ": " + ex.getMessage());
            }
        }
    }

    /** Daily alarms currently armed, for Dart to reconcile against the database. */
    static List<Map<String, Object>> list(Context context) {
        List<Map<String, Object>> out = new ArrayList<>();
        for (Map.Entry<String, ?> e : prefs(context).getAll().entrySet()) {
            try {
                JSONObject o = new JSONObject(String.valueOf(e.getValue()));
                Map<String, Object> m = new HashMap<>();
                m.put("id", Integer.parseInt(e.getKey()));
                m.put("payload", o.optString("payload", ""));
                m.put("trigger_at", o.getLong("trigger_at"));
                m.put("end_at", o.getLong("end_at"));
                out.add(m);
            } catch (Exception ignored) {}
        }
        return out;
    }

    /** First firedAt + k·24h strictly after now (k ≥ 1). Keeps the wall-clock time; VN has no DST. */
    private static long nextOccurrence(long firedAt, long now) {
        long next = firedAt + DAY_MS;
        if (next <= now) next += ((now - next) / DAY_MS + 1) * DAY_MS;
        return next;
    }

    private static SharedPreferences prefs(Context context) {
        return context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    private static int flags(int base) {
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.M ? base | PendingIntent.FLAG_IMMUTABLE : base;
    }
}
