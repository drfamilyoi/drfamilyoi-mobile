package com.drfamilyoi.drfamilyoi_mobile_pharmacist;

import android.app.Activity;
import android.app.KeyguardManager;
import android.content.Context;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.Typeface;
import android.os.Build;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.lang.ref.WeakReference;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

/**
 * Màn chuông báo thức hiện đè màn khoá. Chỉ có tên thuốc, giờ và ba nút — không có dữ
 * liệu sức khoẻ nào khác, nên được phép hiện khi máy còn khoá.
 *
 * MainActivity (exported, ai cũng mở được) không bao giờ hiện đè màn khoá nữa: trước đây
 * nó bật showWhenLocked và tin extra "from_alarm", nên một app khác gửi intent là cả app
 * hiện ra mà không cần mở khoá. Màn này exported="false": chỉ PendingIntent của chính
 * app (AlarmReceiver, thông báo full-screen) mở được.
 *
 * "Mở app" đòi mở khoá trước (requestDismissKeyguard), mở khoá xong mới vào S25 để
 * ghi nhận đã uống.
 */
public class AlarmRingActivity extends Activity {
    static final String EXTRA_DRUG_NAME = "drug_name";
    static final String EXTRA_PAYLOAD   = "payload";

    private static WeakReference<AlarmRingActivity> showing = new WeakReference<>(null);

    /** Chuông đã tắt ở chỗ khác (nút trên thông báo, S25): đóng màn này cho khỏi treo. */
    static void finishIfShowing() {
        AlarmRingActivity a = showing.get();
        if (a != null) a.runOnUiThread(a::finish);
    }

    private String drugName;
    private String payload;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        showing = new WeakReference<>(this);
        showOverLockScreen();
        render(getIntent());
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        render(intent);
    }

    @Override
    protected void onDestroy() {
        if (showing.get() == this) showing.clear();
        super.onDestroy();
    }

    private void showOverLockScreen() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true);
            setTurnScreenOn(true);
        } else {
            getWindow().addFlags(
                    WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED |
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON);
        }
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
    }

    private void render(Intent intent) {
        drugName = intent.getStringExtra(EXTRA_DRUG_NAME);
        payload  = intent.getStringExtra(EXTRA_PAYLOAD);
        if (drugName == null || drugName.isEmpty()) drugName = "Thuốc uống";

        final int green = Color.rgb(0x1F, 0x4D, 0x3A);
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setGravity(Gravity.CENTER_VERTICAL);
        root.setBackgroundColor(green);
        final int pad = dp(28);
        root.setPadding(pad, pad, pad, pad);

        root.addView(text("BÁO THỨC UỐNG THUỐC", 13, Color.argb(0xB0, 0xFF, 0xFF, 0xFF), false));
        root.addView(text(new SimpleDateFormat("HH:mm", Locale.US).format(new Date()), 64, Color.WHITE, true));
        root.addView(text("Đã đến giờ uống", 16, Color.argb(0xB0, 0xFF, 0xFF, 0xFF), false));
        root.addView(text(drugName, 30, Color.WHITE, true));

        root.addView(space(dp(40)));
        root.addView(button("Mở app để xác nhận đã uống", Color.WHITE, green, v -> openApp()));
        root.addView(space(dp(12)));
        final int translucent = Color.argb(0x33, 0xFF, 0xFF, 0xFF);
        root.addView(button("Nhắc lại sau 5 phút", translucent, Color.WHITE, v -> snooze()));
        root.addView(space(dp(12)));
        root.addView(button("Tắt chuông", translucent, Color.WHITE, v -> stopRinging()));
        setContentView(root);
    }

    /** Mở khoá rồi mới vào app; huỷ mở khoá thì vẫn ở màn này, chuông vẫn kêu. */
    private void openApp() {
        KeyguardManager km = (KeyguardManager) getSystemService(Context.KEYGUARD_SERVICE);
        if (km == null || !km.isKeyguardLocked()) {
            launchMain();
            return;
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            km.requestDismissKeyguard(this, new KeyguardManager.KeyguardDismissCallback() {
                @Override
                public void onDismissSucceeded() {
                    launchMain();
                }
            });
        } else {
            // Trước Android 8 không có callback: FLAG_DISMISS_KEYGUARD bắt nhập mã khoá
            // (khoá có bảo mật) trước khi màn kế tiếp hiện ra.
            getWindow().addFlags(WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD);
            launchMain();
        }
    }

    private void launchMain() {
        Intent main = new Intent(this, MainActivity.class);
        main.setAction(Intent.ACTION_MAIN);
        main.addCategory(Intent.CATEGORY_LAUNCHER);
        main.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_REORDER_TO_FRONT | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        main.putExtra("from_alarm", true);
        main.putExtra("drug_name", drugName);
        if (payload != null) main.putExtra("payload", payload);
        startActivity(main);
        finish();
    }

    private void snooze() {
        Intent snooze = new Intent(this, AlarmReceiver.class);
        snooze.setAction(AlarmReceiver.ACTION_ALARM_SNOOZE);
        snooze.putExtra("drug_name", drugName);
        if (payload != null) snooze.putExtra("payload", payload);
        sendBroadcast(snooze);
        finish();
    }

    private void stopRinging() {
        AlarmPlayer.stop(this);
        finish();
    }

    private TextView text(String s, int sp, int color, boolean bold) {
        TextView t = new TextView(this);
        t.setText(s);
        t.setTextSize(sp);
        t.setTextColor(color);
        t.setTypeface(Typeface.SERIF, bold ? Typeface.BOLD : Typeface.NORMAL);
        t.setPadding(0, dp(4), 0, dp(4));
        return t;
    }

    private Button button(String s, int bg, int fg, View.OnClickListener onClick) {
        Button b = new Button(this);
        b.setText(s);
        b.setAllCaps(false);
        b.setTextSize(16);
        b.setTextColor(fg);
        b.setBackgroundColor(bg);
        b.setOnClickListener(onClick);
        b.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(52)));
        return b;
    }

    private View space(int h) {
        View v = new View(this);
        v.setLayoutParams(new LinearLayout.LayoutParams(1, h));
        return v;
    }

    private int dp(int v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }
}
