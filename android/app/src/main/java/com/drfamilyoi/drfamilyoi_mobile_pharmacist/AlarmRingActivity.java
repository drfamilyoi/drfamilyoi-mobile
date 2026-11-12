package com.drfamilyoi.drfamilyoi_mobile_pharmacist;

import android.app.Activity;
import android.app.KeyguardManager;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Bundle;
import android.os.SystemClock;
import android.text.TextUtils;
import android.view.KeyEvent;
import android.view.View;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.lang.ref.WeakReference;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Locale;

/**
 * Màn chuông báo thức hiện đè màn khoá: giờ, danh sách thuốc của cữ (tên, liều, ghi chú
 * bữa ăn — DFOI-312) và hai nút. Không có dữ liệu sức khoẻ nào khác, nên được phép hiện
 * khi máy còn khoá.
 *
 * singleInstance (manifest): liều đến sau trong lúc màn này đang mở thì gộp vào đây qua
 * onNewIntent (DFOI-278), không bao giờ mở thêm màn thứ hai.
 *
 * MainActivity (exported, ai cũng mở được) không bao giờ hiện đè màn khoá nữa: trước đây
 * nó bật showWhenLocked và tin extra "from_alarm", nên một app khác gửi intent là cả app
 * hiện ra mà không cần mở khoá. Màn này exported="false": chỉ PendingIntent của chính
 * app (AlarmReceiver, thông báo full-screen) mở được.
 *
 * Màn này không ghi "đã uống" (extra của intent tới MainActivity thì app nào cũng gửi
 * được): nút xác nhận đòi mở khoá trước (requestDismissKeyguard), mở khoá xong mới vào S25,
 * nơi từng thuốc có nút đã uống / bỏ qua.
 *
 * Volume and power buttons snooze the alarm while this screen is up (DFOI-395), like the
 * system clock app. They do nothing once snooze is off or used up, the same as the hidden
 * snooze button: the alarm keeps ringing until the doses are handled in the app.
 */
public class AlarmRingActivity extends Activity {
    static final String EXTRA_DRUG_NAME = "drug_name";
    static final String EXTRA_PAYLOAD   = "payload";

    // Màu của S25 (lib/prototype/design.dart): T.green, T.ground, T.greenMid3.
    private static final int GREEN = 0xFF1A391A, GROUND = 0xFFF3F2F2, GREEN_MID3 = 0xFFADC0A7;

    private static WeakReference<AlarmRingActivity> showing = new WeakReference<>(null);

    /** Chuông đã tắt ở chỗ khác (nút trên thông báo, S25): đóng màn này cho khỏi treo. */
    static void finishIfShowing() {
        AlarmRingActivity a = showing.get();
        if (a != null) a.runOnUiThread(a::finish);
    }

    /** Một số liều đã được xử lý ở chỗ khác, chuông còn reo cho các liều còn lại. */
    static void refreshIfShowing(String drugName, String payload) {
        AlarmRingActivity a = showing.get();
        if (a == null) return;
        a.runOnUiThread(() -> a.render(AlarmPlayer.ringIntent(a, drugName, payload)));
    }

    private String drugName;
    private String payload;
    private boolean resumed;
    private long pausedAt;

    /** The power key turns the screen off; see AlarmPlayer.screenOffWasPowerKey. */
    private final BroadcastReceiver screenOff = new BroadcastReceiver() {
        @Override
        public void onReceive(Context context, Intent intent) {
            if (AlarmPlayer.screenOffWasPowerKey(resumed, pausedAt)) snoozeFromHardwareKey();
        }
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        showing = new WeakReference<>(this);
        showOverLockScreen();
        render(getIntent());
        // Not exported: ACTION_SCREEN_OFF is a protected broadcast, only the system sends it.
        IntentFilter filter = new IntentFilter(Intent.ACTION_SCREEN_OFF);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(screenOff, filter, Context.RECEIVER_NOT_EXPORTED);
        } else {
            registerReceiver(screenOff, filter);
        }
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        render(intent);
    }

    @Override
    protected void onResume() {
        super.onResume();
        resumed = true;
        // Bấm thông báo khi máy đã mở khoá và S25 đang mở: về S25, không chồng hai màn chuông.
        KeyguardManager km = (KeyguardManager) getSystemService(Context.KEYGUARD_SERVICE);
        if (MainActivity.alarmScreenOpen && km != null && !km.isKeyguardLocked()) launchMain();
    }

    @Override
    protected void onPause() {
        resumed = false;
        pausedAt = SystemClock.elapsedRealtime();
        super.onPause();
    }

    @Override
    protected void onDestroy() {
        try {
            unregisterReceiver(screenOff);
        } catch (IllegalArgumentException ignored) {
        }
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

    /** Một dòng thuốc của màn chuông, đọc từ payload (MedicationTasks._payload). */
    private static final class Dose {
        final String name, meta, time;

        Dose(String payload, String fallbackName) {
            String n = AlarmPlayer.nameOf(payload);
            name = n != null ? n : fallbackName;
            List<String> m = new ArrayList<>();
            String dose = AlarmPlayer.field(payload, 6), note = AlarmPlayer.field(payload, 7);
            if (dose != null) m.add(dose);
            if (note != null) m.add(note.toLowerCase(new Locale("vi")));
            meta = TextUtils.join(" · ", m);
            time = AlarmPlayer.field(payload, 5);
        }
    }

    private void render(Intent intent) {
        drugName = intent.getStringExtra(EXTRA_DRUG_NAME);
        payload  = intent.getStringExtra(EXTRA_PAYLOAD);
        if (drugName == null || drugName.isEmpty()) drugName = "Thuốc uống";

        // Cùng thứ tự với S25: theo tên thuốc, không theo thứ tự chuông reo.
        List<Dose> doses = new ArrayList<>();
        for (String p : (payload != null ? payload : "").split("\n")) doses.add(new Dose(p, drugName));
        doses.sort((a, b) -> a.name.compareToIgnoreCase(b.name));
        String note = null;
        for (String p : (payload != null ? payload : "").split("\n")) {
            String n = AlarmPlayer.field(p, 7);
            note = note == null || note.equals(n) ? n : "";
        }

        getWindow().setStatusBarColor(GREEN);
        getWindow().setNavigationBarColor(GREEN);
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(GREEN);
        root.setPadding(dp(28), dp(32), dp(28), dp(24));

        TextView label = text("NHẮC UỐNG THUỐC", 11, GREEN_MID3, false);
        label.setLetterSpacing(0.16f);
        root.addView(label);
        root.addView(space(dp(12)));
        String time = doses.get(0).time;
        TextView clock = text(time != null ? time : new SimpleDateFormat("HH:mm", Locale.US).format(new Date()), 64, GROUND, true);
        clock.setLetterSpacing(-0.03f);
        root.addView(clock);
        root.addView(space(dp(16)));
        root.addView(rule());
        root.addView(space(dp(16)));
        root.addView(text("Đã đến giờ uống thuốc", 15, GREEN_MID3, false));
        root.addView(space(dp(6)));
        String count = doses.size() + " thuốc";
        root.addView(text(note != null && !note.isEmpty() ? note + " · " + count : count, 26, GROUND, true));
        root.addView(space(dp(12)));

        LinearLayout list = new LinearLayout(this);
        list.setOrientation(LinearLayout.VERTICAL);
        list.addView(rule());
        for (Dose d : doses) {
            list.addView(row(d));
            list.addView(rule());
        }
        ScrollView scroll = new ScrollView(this);
        scroll.addView(list);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1));
        root.addView(scroll);
        root.addView(space(dp(16)));

        root.addView(button("Mở khoá để xác nhận đã uống", GROUND, GREEN, 0, v -> openApp()));
        if (AlarmPlayer.canSnooze(this, payload)) {
            root.addView(space(dp(12)));
            root.addView(button(AlarmPlayer.snoozeLabel(this), Color.TRANSPARENT, GROUND, 0x55FFFFFF, v -> snooze()));
        }
        root.addView(space(dp(14)));
        TextView foot = text("Đánh dấu từng thuốc trong app. Người nhà sẽ được báo nếu bạn không uống sau 30 phút.",
                12, GREEN_MID3, false);
        foot.setLineSpacing(0, 1.3f);
        root.addView(foot);
        setContentView(root);
    }

    /** "•" cột riêng, chữ cột bên cạnh: tên dài xuống dòng vẫn thẳng hàng sau dấu chấm. */
    private View row(Dose d) {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setPadding(0, dp(12), 0, dp(12));
        TextView bullet = text("•", 20, GROUND, true);
        bullet.setLayoutParams(new LinearLayout.LayoutParams(dp(22), LinearLayout.LayoutParams.WRAP_CONTENT));
        row.addView(bullet);
        LinearLayout col = new LinearLayout(this);
        col.setOrientation(LinearLayout.VERTICAL);
        col.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1));
        col.addView(text(d.name, 19, GROUND, true));
        if (!d.meta.isEmpty()) {
            col.addView(space(dp(4)));
            col.addView(text(d.meta, 14, GREEN_MID3, false));
        }
        row.addView(col);
        return row;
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

    /** Sang S25 (chuông vẫn kêu tới khi S25 xử lý xong mọi liều). */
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

    /** Volume keys: snooze on release, swallow the press and its auto-repeats. */
    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {
        if (AlarmPlayer.isSnoozeKey(event.getKeyCode())) {
            if (event.getAction() == KeyEvent.ACTION_UP && !event.isCanceled()) snoozeFromHardwareKey();
            return true;
        }
        return super.dispatchKeyEvent(event);
    }

    private void snoozeFromHardwareKey() {
        if (isFinishing() || !AlarmPlayer.canSnooze(this, payload)) return;
        snooze();
    }

    private void snooze() {
        Intent snooze = new Intent(this, AlarmReceiver.class);
        snooze.setAction(AlarmReceiver.ACTION_ALARM_SNOOZE);
        snooze.putExtra("drug_name", drugName);
        if (payload != null) snooze.putExtra("payload", payload);
        sendBroadcast(snooze);
        finish();
    }

    private TextView text(String s, float sp, int color, boolean bold) {
        TextView t = new TextView(this);
        t.setText(s);
        t.setTextSize(sp);
        t.setTextColor(color);
        t.setTypeface(Typeface.SERIF, bold ? Typeface.BOLD : Typeface.NORMAL);
        return t;
    }

    /** PrimaryButton / SecondaryButton của prototype: chữ nhật bo 2dp, viền 1dp khi [border] != 0. */
    private Button button(String s, int bg, int fg, int border, View.OnClickListener onClick) {
        Button b = new Button(this);
        b.setText(s);
        b.setAllCaps(false);
        b.setTextSize(16);
        b.setTextColor(fg);
        b.setTypeface(Typeface.SERIF, Typeface.BOLD);
        b.setStateListAnimator(null);
        GradientDrawable shape = new GradientDrawable();
        shape.setColor(bg);
        shape.setCornerRadius(dp(2));
        if (border != 0) shape.setStroke(Math.max(1, dp(1)), border);
        b.setBackground(shape);
        b.setOnClickListener(onClick);
        b.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(52)));
        return b;
    }

    private View rule() {
        View v = new View(this);
        v.setBackgroundColor(0x33FFFFFF);
        v.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, Math.max(1, dp(1))));
        return v;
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
