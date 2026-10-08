package com.drfamilyoi.drfamilyoi_mobile_pharmacist;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/**
 * AlarmManager quên mọi báo thức khi khởi động lại máy hoặc khi app được cập nhật.
 * Hẹn lại các liều hằng ngày đã lưu trong AlarmScheduler, không cần mở app.
 */
public class BootReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null) return;
        final String action = intent.getAction();
        if (Intent.ACTION_BOOT_COMPLETED.equals(action)
                || Intent.ACTION_MY_PACKAGE_REPLACED.equals(action)
                || "android.intent.action.QUICKBOOT_POWERON".equals(action)) {
            AlarmScheduler.restoreAll(context);
        }
    }
}
