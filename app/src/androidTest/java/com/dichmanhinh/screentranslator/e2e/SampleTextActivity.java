package com.dichmanhinh.screentranslator.e2e;

import android.app.Activity;
import android.graphics.Color;
import android.graphics.Typeface;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.widget.LinearLayout;
import android.widget.TextView;

/**
 * The "other app" the user wants translated. It is declared in the androidTest manifest, so it belongs
 * to the TEST package (com.dichmanhinh.screentranslator.test): its own process, its own task, its own
 * application label -> it appears as a separate entry in the MediaProjection app selector.
 *
 * Java + framework classes ONLY: this activity runs in the test package's own process, where the
 * tested app's APK is not on the classpath, and AGP does not package dependencies shared with the
 * app (kotlin-stdlib, AppCompat, ...) into the test APK. Kotlin code here could crash with
 * NoClassDefFoundError (kotlin.jvm.internal.Intrinsics, kotlin.collections.CollectionsKt, ...).
 *
 * Content is static by default (the real-world failing case: in single-app mode a static app
 * produces no new frames). Extra "tick"=true toggles a tiny swatch every 500 ms to force frames.
 */
public class SampleTextActivity extends Activity {

    /** Keep in sync with ScreenTranslateE2ETest.SAMPLE_LINES. */
    public static final String[] LINES = {
            "Hello world",
            "Good morning",
            "The weather is beautiful today",
            "Please open the door",
            "Thank you very much",
    };

    private final Handler handler = new Handler(Looper.getMainLooper());
    private View swatch;
    private boolean flip;

    private final Runnable tick = new Runnable() {
        @Override
        public void run() {
            flip = !flip;
            swatch.setBackgroundColor(flip ? 0xFFF4F4F4 : 0xFFFFFFFF);
            handler.postDelayed(this, 500);
        }
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);

        if ("paragraph".equals(getIntent().getStringExtra("mode"))) {
            setContentView(buildParagraph());
            return;
        }
        if ("image".equals(getIntent().getStringExtra("mode"))) {
            setContentView(buildImage(getIntent().getStringExtra("asset")));
            return;
        }
        if ("navbar".equals(getIntent().getStringExtra("mode"))) {
            setContentView(buildNavBar());
            return;
        }
        if (isFullscreen()) {
            setContentView(buildFullscreen());
            enterFullscreen();
            return;
        }

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setGravity(Gravity.CENTER_HORIZONTAL);
        root.setBackgroundColor(Color.WHITE);
        // Leave the left 72dp free: the floating bubble sits at x=0, y=35% of the screen height.
        root.setPadding(dp(72), dp(120), dp(24), dp(24));

        for (String line : LINES) {
            TextView tv = new TextView(this);
            tv.setText(line);
            tv.setTextColor(Color.BLACK);
            tv.setTypeface(Typeface.DEFAULT_BOLD);
            tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 28);
            tv.setGravity(Gravity.CENTER);
            tv.setPadding(0, dp(16), 0, dp(16));
            root.addView(tv, new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        }

        swatch = new View(this);
        swatch.setBackgroundColor(Color.WHITE);
        root.addView(swatch, new LinearLayout.LayoutParams(dp(6), dp(6)));

        setContentView(root);
    }

    /** Chú thích Instagram tiếng Pháp (ảnh người dùng gửi): xuống dòng giữa câu, nền tối. */
    public static final String PARAGRAPH =
            "zosterday \u201cNom complet: Gazo\n"
            + "En m\u00e9langeant une drill sombre, des\nproductions puissantes et\n"
            + "une mani\u00e8re de rapper imm\u00e9diatement\nreconnaissable, Gazo\n"
            + "s\u2019est impos\u00e9 comme l\u2019une des figures\nmajeures de la sc\u00e8ne\n"
            + "urbaine francophone. Ses morceaux\naccumulent r\u00e9guli\u00e8rement\n"
            + "des millions d\u2019\u00e9coutes sur les plateformes\nde streaming, tandis\n"
            + "que son univers visuel et son identit\u00e9\nmusicale continuent\n"
            + "d\u2019attirer un public toujours plus large.\n"
            + "Situation en 2026 : Au milieu de l\u2019ann\u00e9e\n2026, Gazo poursuit\n"
            + "son \u00e9volution avec de nouveaux projets et\nplusieurs\n"
            + "collaborations remarqu\u00e9es. Ses sorties\nfigurent r\u00e9guli\u00e8rement\n"
            + "parmi les plus \u00e9cout\u00e9es, alors que sa\npopularit\u00e9 sur les r\u00e9seaux\n"
            + "sociaux ne cesse de grandir. Gr\u00e2ce \u00e0 sa\nconstance et \u00e0 son\n"
            + "influence dans la drill moderne, il reste\nconsid\u00e9r\u00e9 comme l\u2019un\n"
            + "des artistes les plus importants de sa\ng\u00e9n\u00e9ration. \u201c\u2014";

    /** Ảnh chụp màn hình thật (từ người dùng) hiển thị toàn chiều ngang, nền đen như video. */
    private View buildImage(String asset) {
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(Color.BLACK);
        root.setGravity(Gravity.CENTER);
        android.widget.ImageView iv = new android.widget.ImageView(this);
        iv.setContentDescription("sample-image");
        iv.setAdjustViewBounds(true);
        iv.setScaleType(android.widget.ImageView.ScaleType.FIT_CENTER);
        try (java.io.InputStream in = getAssets().open(asset)) {
            iv.setImageBitmap(android.graphics.BitmapFactory.decodeStream(in));
        } catch (java.io.IOException e) {
            throw new RuntimeException("missing asset " + asset, e);
        }
        root.addView(iv, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        swatch = new View(this);
        swatch.setBackgroundColor(Color.BLACK);
        root.addView(swatch, new LinearLayout.LayoutParams(dp(6), dp(6)));
        return root;
    }

    /** Keep in sync with ScreenTranslateE2ETest.uiLabelsKept. */
    public static final String NAV_SENTENCE = "This video explains how to cook rice at home";
    public static final String[] NAV_LABELS = {"Trang ch\u1ee7", "Shorts", "K\u00eanh \u0111\u0103ng k\u00fd", "B\u1ea1n"};

    /**
     * Ứng dụng video đã Việt hoá (ảnh người dùng gửi): nội dung tiếng Anh, thanh điều hướng dưới đáy
     * "Trang chủ | Shorts | Kênh đăng ký | Bạn". "Shorts" là tên mục, không được dịch thành "quần short".
     */
    private View buildNavBar() {
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xFF0F0F0F);
        root.setPadding(dp(72), dp(96), dp(12), dp(40));
        TextView tv = new TextView(this);
        tv.setText(NAV_SENTENCE);
        tv.setTextColor(Color.WHITE);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 22);
        root.addView(tv, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        root.addView(new View(this), new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        LinearLayout bar = new LinearLayout(this);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        for (String label : NAV_LABELS) {
            TextView b = new TextView(this);
            b.setText(label);
            b.setTextColor(Color.WHITE);
            b.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
            b.setGravity(Gravity.CENTER);
            bar.addView(b, new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        }
        root.addView(bar, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        swatch = new View(this);
        swatch.setBackgroundColor(0xFF0F0F0F);
        root.addView(swatch, new LinearLayout.LayoutParams(dp(6), dp(6)));
        return root;
    }

    public static final String TOP_SENTENCE = "Good morning my friend";
    public static final String FULLSCREEN_SENTENCE = "The old town market opens every Sunday";

    private boolean isFullscreen() {
        return "fullscreen".equals(getIntent().getStringExtra("mode"));
    }

    /**
     * Ứng dụng toàn màn hình (trình phát video, trò chơi): thanh trạng thái bị ẩn và có một dòng chữ
     * nằm sát mép trên, gọn trong dải mà bình thường là thanh trạng thái. Lỗi cũ: dòng đó bị coi là
     * đồng hồ/biểu tượng của hệ thống nên bị bỏ, không được dịch.
     */
    private View buildFullscreen() {
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xFF101418);
        root.setPadding(dp(72), 0, dp(12), dp(24));
        TextView top = new TextView(this);
        top.setText(TOP_SENTENCE);
        top.setTextColor(Color.WHITE);
        top.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 13);
        top.setIncludeFontPadding(false);
        root.addView(top, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        root.addView(new View(this), new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(160)));
        TextView tv = new TextView(this);
        tv.setText(FULLSCREEN_SENTENCE);
        tv.setTextColor(Color.WHITE);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 22);
        root.addView(tv, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        swatch = new View(this);
        swatch.setBackgroundColor(0xFF101418);
        root.addView(swatch, new LinearLayout.LayoutParams(dp(6), dp(6)));
        return root;
    }

    /** Ẩn thanh trạng thái và thanh điều hướng; nội dung vẽ tới sát mép màn hình (cả vùng tai thỏ). */
    @SuppressWarnings("deprecation")
    private void enterFullscreen() {
        Window w = getWindow();
        if (Build.VERSION.SDK_INT >= 28) {
            WindowManager.LayoutParams lp = w.getAttributes();
            lp.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
            w.setAttributes(lp);
        }
        if (Build.VERSION.SDK_INT >= 30) {
            w.setDecorFitsSystemWindows(false);
            WindowInsetsController c = w.getInsetsController();
            if (c != null) {
                c.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
                c.hide(WindowInsets.Type.systemBars());
            }
        } else {
            w.getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_FULLSCREEN
                    | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                    | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                    | View.SYSTEM_UI_FLAG_LAYOUT_STABLE);
        }
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus && isFullscreen()) enterFullscreen();
    }

    private View buildParagraph() {
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xFF0E1116);
        root.setPadding(dp(72), dp(48), dp(12), dp(24));
        TextView tv = new TextView(this);
        tv.setText(PARAGRAPH);
        tv.setTextColor(Color.WHITE);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        tv.setLineSpacing(0f, 1.15f);
        root.addView(tv, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        swatch = new View(this);
        swatch.setBackgroundColor(0xFF0E1116);
        root.addView(swatch, new LinearLayout.LayoutParams(dp(6), dp(6)));
        return root;
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (getIntent().getBooleanExtra("tick", false)) {
            handler.removeCallbacks(tick);
            handler.post(tick);
        }
    }

    @Override
    protected void onPause() {
        handler.removeCallbacks(tick);
        super.onPause();
    }

    private int dp(int v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics()));
    }
}
