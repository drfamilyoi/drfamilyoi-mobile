package com.drfamilyoi.drfamilyoi_mobile_pharmacist;

import android.app.Notification;
import android.app.Service;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.Build;
import android.os.IBinder;
import android.util.Log;
import androidx.core.app.ServiceCompat;

/**
 * Foreground Service for alarm audio playback.
 * Ensures the process is not killed by Android Low Memory Killer or Doze mode
 * when the app is completely closed/terminated.
 */
public class AlarmService extends Service {
    private static final String TAG = "DrFamilyOiAlarm";

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        String drugName = intent != null ? intent.getStringExtra("drug_name") : null;
        String payload  = intent != null ? intent.getStringExtra("payload") : null;

        Log.i(TAG, "AlarmService onStartCommand for " + drugName);

        try {
            Notification notif = AlarmPlayer.buildNotification(this, drugName, payload);
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ServiceCompat.startForeground(this, AlarmPlayer.NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK);
            } else {
                startForeground(AlarmPlayer.NOTIF_ID, notif);
            }
        } catch (Exception e) {
            Log.e(TAG, "startForeground error: " + e.getMessage());
        }

        AlarmPlayer.startAudio(this);

        return START_STICKY;
    }

    @Override
    public void onDestroy() {
        AlarmPlayer.stop(this);
        super.onDestroy();
    }
}
