package com.drfamilyoi.drfamilyoi_mobile_pharmacist;

import android.app.KeyguardManager;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.os.PowerManager;

import androidx.core.app.NotificationCompat;
import androidx.core.content.ContextCompat;

/**
 * DFOI-486: a due dose is shown one way only.
 * <ul>
 *   <li>App in front, or phone in use (unlocked, screen on): this plain notification — one sound, no looping
 *       alarm, no full-screen. Tapping it opens Today (S14).</li>
 *   <li>App not in front and phone locked (or screen off): the alarm — {@link AlarmPlayer} rings and the
 *       full-screen {@link AlarmRingActivity}, unchanged.</li>
 * </ul>
 * The server's MEDICATION_REMINDER push is no longer sent for these doses (migration 165), so a dose never
 * gets both.
 */
final class DoseNotice {
    static final String CHANNEL_ID = "drfamilyoi_dose_notice";
    static final String ACTION_OPEN_TODAY = "com.drfamilyoi.ACTION_OPEN_TODAY";

    private DoseNotice() {}

    /** Ring (full-screen alarm) only when nobody is looking at the phone. */
    static boolean shouldRing(Context context) {
        if (MainActivity.inFront()) return false;
        KeyguardManager km = (KeyguardManager) context.getSystemService(Context.KEYGUARD_SERVICE);
        PowerManager pm = (PowerManager) context.getSystemService(Context.POWER_SERVICE);
        // Screen off but not locked yet (the "lock after N minutes" delay) counts as locked: nobody sees a banner.
        boolean locked = km != null && km.isKeyguardLocked();
        boolean screenOn = pm == null || pm.isInteractive();
        return locked || !screenOn;
    }

    static void post(Context context, String drugName, String payload) {
        NotificationManager nm = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
        if (nm == null) return;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // HIGH: a heads-up banner, with the channel's default sound once.
            NotificationChannel channel = new NotificationChannel(
                    CHANNEL_ID, "Nhắc uống thuốc", NotificationManager.IMPORTANCE_HIGH);
            channel.setDescription("Đến giờ uống thuốc khi bạn đang dùng điện thoại. Máy khoá thì chuông báo thức reo.");
            channel.setLockscreenVisibility(android.app.Notification.VISIBILITY_PUBLIC);
            nm.createNotificationChannel(channel);
        }

        Intent open = new Intent(context, MainActivity.class)
                .setAction(ACTION_OPEN_TODAY)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        int flags = PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE;
        int id = payload != null ? payload.hashCode() : (drugName != null ? drugName.hashCode() : 0);
        PendingIntent tap = PendingIntent.getActivity(context, id, open, flags);

        String name = drugName != null ? drugName : "thuốc";
        nm.notify(id, new NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_notification)
                .setColor(ContextCompat.getColor(context, R.color.notification_accent))
                .setContentTitle("Đến giờ uống thuốc")
                .setContentText("Đã đến giờ uống " + name + ". Chạm để mở Hôm nay.")
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setCategory(NotificationCompat.CATEGORY_REMINDER)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setContentIntent(tap)
                .setAutoCancel(true)
                .build());
    }
}
