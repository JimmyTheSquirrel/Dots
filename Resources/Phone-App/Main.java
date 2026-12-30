package home.asgard.shell;

import android.app.Activity;
import android.app.DownloadManager;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Insets;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.webkit.CookieManager;
import android.webkit.DownloadListener;
import android.webkit.JavascriptInterface;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.URLUtil;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.TextView;
import android.widget.Toast;

import org.json.JSONObject;

import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.HashSet;
import java.util.Properties;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * The phone app: one full-screen WebView on the dashboard's own address
 * (Asgard's or MarsBar's — assets/app.properties says which; Nix writes it).
 *
 * The page itself is loaded live from Asgard, so a deploy reaches the phone
 * with no new APK. What this adds over a browser tab:
 *  - its own icon, name and window: no address bar, no tabs
 *  - Asgard's other services (Aurral, Sonarr, …) open over it, in here
 *    (Side.java); links to anywhere else open in the phone's browser
 *  - downloads (the mods zip, a CSV, a new copy of this app) go to Downloads
 *  - no status bar (clock, signal, battery): the page runs to the top edge,
 *    under the camera, and pads itself by the camera's height (--app-top);
 *    a swipe down from the top shows the bar for a moment
 *  - the navigation bar takes the page's colour, which follows the theme she
 *    or rock picks
 *  - other ways to Asgard when the phone can't look its name up (Reach.java)
 *  - a proper "can't reach it" screen (Tailscale off, Asgard down) that keeps
 *    trying by itself and says what is wrong, instead of Chrome's dinosaur
 *  - message notifications while it is closed (Notify.java); a tap on one
 *    opens the last two days unless messages are popping up
 *
 * Built without Gradle or AndroidX (Modules/Server/_phone-app.nix): javac, d8,
 * aapt2. Write plain Android API, nothing from a library.
 */
public class Main extends Activity {
    private static final String ASSET = "file:///android_asset/";
    private static final String TAILSCALE = "com.tailscale.ipn";
    private static final long SLOW_MS = 1200;      // show "Connecting to …" after this
    private static final long LOOK_MS = 3000;      // still nothing: see whether there is a better way in
    private static final long GIVE_UP_MS = 25000;  // a load that hasn't drawn by now has failed
    private static final long RETRY_MS = 8000;     // the offline screen tries again this often
    private static final int ASK_NOTIFY = 1;
    private static final int PICK_FILE = 2;

    // Tells the page it is in the app (and which build), so Settings can offer
    // a newer one: "AsgardPhoneApp/<versionCode>".
    private static final String UA = " AsgardPhoneApp/";

    // Run on each of our pages once it has loaded: report the theme colour
    // (meta theme-color, which both apps update when a theme is picked).
    private static final String HOOK =
        "(function(){var m=document.querySelector('meta[name=\"theme-color\"]');"
        + "if(!m||m.__ap||!window.AsgardPhone)return;m.__ap=1;"
        + "function s(){AsgardPhone.themeColor(m.getAttribute('content')||'')}s();"
        + "new MutationObserver(s).observe(m,{attributes:true,attributeFilter:['content']})})()";

    private final Handler ui = new Handler(Looper.getMainLooper());
    private final ExecutorService ask = Executors.newSingleThreadExecutor();
    private final Properties cfg = new Properties();

    private FrameLayout root;
    private WebView web;
    private TextView connecting;
    private Uri home;             // where the page is loaded from: the address, or another way to it (Reach.java)
    private String place;
    private int code;

    private boolean shown;        // something has been drawn at least once
    private boolean loading;      // the page is on its way
    private boolean failed;       // the current main-frame load failed
    private boolean offline;      // the offline screen is up
    private boolean clearHistory; // drop the offline screen from Back once the page is back
    private boolean probing;
    private boolean answered;     // the current load follows an answer from there
    private final Set<String> avoid = new HashSet<>();  // answered, but WebView couldn't load it
    private boolean dead;         // the renderer died: this WebView may only be destroyed
    private boolean chat;         // opened from a message notification: show it once the page is up
    private volatile float top;   // the camera's height in CSS px: the page pads itself by it (--app-top)
    private Side side;            // one of Asgard's other services, over the page or waiting behind it (Side.java)
    private int bg;               // the page's colour
    private int topPx;            // the camera's height in real px
    private ConnectivityManager.NetworkCallback net;
    private ValueCallback<Uri[]> picking;  // the page is waiting for a file (MarsBar's own photo)

    private final Runnable slow = new Runnable() {
        @Override public void run() { if (!shown) connecting.setVisibility(View.VISIBLE); }
    };
    private final Runnable look = new Runnable() {
        @Override public void run() { if (loading) probe(); }
    };
    private final Runnable giveUp = new Runnable() {
        @Override public void run() {
            // From the offline screen too: a load that hangs there once had
            // nothing left to try again.
            web.stopLoading();
            failed = true;
            if (answered) avoid.add(home.toString());
            showOffline("Nothing answered at " + home.getHost() + " for " + (GIVE_UP_MS / 1000) + " seconds.", Reach.facts(Main.this));
        }
    };
    private final Runnable retry = new Runnable() {
        @Override public void run() { if (offline) probe(); }
    };

    // ── start ────────────────────────────────────────────────────────────────

    @Override
    protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        try (InputStream in = getAssets().open("app.properties")) {
            cfg.load(new InputStreamReader(in, StandardCharsets.UTF_8));   // Nix writes it as UTF-8
        } catch (IOException e) {
            throw new IllegalStateException("assets/app.properties is missing", e);
        }
        home = Uri.parse(Reach.base(this, cfg));
        place = cfg.getProperty("place", Reach.host(Reach.url(cfg)));
        code = Integer.parseInt(cfg.getProperty("code", "1"));
        int bgColour = bg = colour(cfg.getProperty("bg"), Color.BLACK);

        root = new FrameLayout(this);
        root.setBackgroundColor(bgColour);
        web = new WebView(this);
        web.setBackgroundColor(bgColour);
        root.addView(web, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        connecting = new TextView(this);
        connecting.setText("Connecting to " + place);
        connecting.setTextColor(0xA6FFFFFF);
        connecting.setBackgroundColor(bgColour);
        connecting.setTextSize(15);
        connecting.setGravity(Gravity.CENTER);
        connecting.setVisibility(View.GONE);
        root.addView(connecting, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        setContentView(root);
        bars(bgColour);

        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);            // the apps keep their settings in localStorage
        s.setSupportMultipleWindows(false);      // target=_blank comes through shouldOverrideUrlLoading
        s.setUserAgentString(s.getUserAgentString() + UA + code);
        web.addJavascriptInterface(new Bridge(), "AsgardPhone");
        web.setWebViewClient(new Client());
        web.setWebChromeClient(new Chrome());
        web.setDownloadListener(new DownloadListener() {
            @Override public void onDownloadStart(String url, String agent, String disposition, String mime, long length) {
                download(url, agent, disposition, mime);
            }
        });

        chat = getIntent().getBooleanExtra(Notify.EXTRA_CHAT, false);
        load();
        firstRun();
    }

    /** From a message notification while the app was already open somewhere. */
    @Override protected void onNewIntent(Intent i) {
        super.onNewIntent(i);
        setIntent(i);
        if (i.getBooleanExtra(Notify.EXTRA_CHAT, false)) {
            chat = true;
            leaveSide();
            if (shown && !offline && !failed) openChat();
        }
    }

    // ── message notifications (Notify.java) ──────────────────────────────────

    /** The first open of an app that can get messages: ask Android once. */
    private void firstRun() {
        if (!Notify.configured(this)) return;
        if (Build.VERSION.SDK_INT >= 33 && !Notify.prefs(this).getBoolean("asked", false)
                && checkSelfPermission("android.permission.POST_NOTIFICATIONS") != PackageManager.PERMISSION_GRANTED) {
            Notify.prefs(this).edit().putBoolean("asked", true).apply();
            requestPermissions(new String[] { "android.permission.POST_NOTIFICATIONS" }, ASK_NOTIFY);
        }
    }

    @Override public void onRequestPermissionsResult(int req, String[] perms, int[] results) {
        super.onRequestPermissionsResult(req, perms, results);
        if (req != ASK_NOTIFY) return;
        Notify.sync(this);
        pageNotifyChanged();
    }

    /** Turn them on from the message box: Android's own question while it will still
     *  ask, its settings page once it won't (she said no before). */
    private void allowNotifications() {
        if (Build.VERSION.SDK_INT >= 33
                && checkSelfPermission("android.permission.POST_NOTIFICATIONS") != PackageManager.PERMISSION_GRANTED
                && (!Notify.prefs(this).getBoolean("asked", false) || shouldShowRequestPermissionRationale("android.permission.POST_NOTIFICATIONS"))) {
            Notify.prefs(this).edit().putBoolean("asked", true).apply();
            requestPermissions(new String[] { "android.permission.POST_NOTIFICATIONS" }, ASK_NOTIFY);
            return;
        }
        settings(new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, getPackageName()));
    }

    /** "Unrestricted": the one thing that keeps a Samsung from putting the listener to sleep. */
    private void allowBackground() {
        if (Notify.unrestricted(this)) return;
        settings(new Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:" + getPackageName())));
    }

    /** "Ready for messages" off, from the message box's "Hide it": its own
     *  page in Android's Settings, one switch (Notify.linkSettings). */
    private void hideLink() {
        settings(Notify.linkSettings(this));
    }

    private void settings(Intent i) {
        try {
            startActivity(i);
        } catch (ActivityNotFoundException e) {
            settingsFallback();
        }
    }

    private void settingsFallback() {
        try {
            startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + getPackageName())));
        } catch (ActivityNotFoundException e) {
            Toast.makeText(this, "Open this app's page in Android's Settings", Toast.LENGTH_LONG).show();
        }
    }

    private String notifyState() {
        try {
            return new JSONObject()
                .put("able", Notify.configured(this))
                .put("on", Notify.wanted(this))
                .put("allowed", Notify.allowed(this))
                .put("unrestricted", Notify.unrestricted(this))
                .put("link", Notify.linkShown(this))
                .toString();
        } catch (org.json.JSONException e) {
            return "{}";
        }
    }

    /** Tell the message box to look again (it asks notifyState). */
    private void pageNotifyChanged() {
        if (!shown || offline || dead) return;
        web.evaluateJavascript("window.AsgardMessages&&AsgardMessages.phone&&AsgardMessages.phone()", null);
    }

    private void openChat() {
        chat = false;
        web.evaluateJavascript("window.AsgardMessages?AsgardMessages.open():(window.__asgardOpenChat=1)", null);
    }

    /**
     * Android 11 and later: no status bar, and the page runs up under the
     * camera, which it clears itself (--app-top, below). The navigation bar
     * and the keyboard pad the root, whose colour shows through the bar.
     * Older phones keep the status bar, in the page's colour.
     */
    @SuppressWarnings("deprecation") // the bar colours still matter below Android 15
    private void bars(int colour) {
        Window w = getWindow();
        if (Build.VERSION.SDK_INT >= 30) {
            // Edge to edge (Android 15 insists on it anyway), into the cutout
            // whether or not a bar is showing there.
            w.setDecorFitsSystemWindows(false);
            WindowManager.LayoutParams lp = w.getAttributes();
            lp.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS;
            w.setAttributes(lp);
            w.setStatusBarColor(Color.TRANSPARENT);
            w.setNavigationBarColor(Color.TRANSPARENT);
            w.setNavigationBarContrastEnforced(false);
            hideStatusBar();
            root.setOnApplyWindowInsetsListener((v, insets) -> {
                Insets b = insets.getInsets(WindowInsets.Type.systemBars());
                Insets c = insets.getInsets(WindowInsets.Type.displayCutout());
                Insets k = insets.getInsets(WindowInsets.Type.ime());
                // b.top is 0 while the status bar is hidden. Where it can't be
                // (split screen, a freeform window) the bar pads the root, and
                // the page has only what the bar doesn't already cover to clear.
                v.setPadding(Math.max(b.left, c.left), b.top, Math.max(b.right, c.right),
                    Math.max(Math.max(b.bottom, c.bottom), k.bottom));
                setTop(Math.max(0, c.top - b.top));
                return WindowInsets.CONSUMED;
            });
        } else {
            w.setStatusBarColor(colour);
            w.setNavigationBarColor(colour);
        }
    }

    /** Hidden until a swipe down from the top, which shows it for a moment. */
    private void hideStatusBar() {
        if (Build.VERSION.SDK_INT < 30) return;
        WindowInsetsController ic = getWindow().getInsetsController();
        if (ic == null) return;
        ic.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
        ic.hide(WindowInsets.Type.statusBars());
    }

    // Some phones bring the bar back after a dialog or another app; hide it again.
    @Override public void onWindowFocusChanged(boolean focused) {
        super.onWindowFocusChanged(focused);
        if (focused) hideStatusBar();
    }

    /**
     * How far the page must keep its top bar down to clear the camera, in CSS
     * px. Both apps' CSS take the larger of this (--app-top) and
     * env(safe-area-inset-top) as their --top: the page reads it before its
     * first paint (AsgardPhone.insetTop) and is told again whenever it changes.
     */
    private void setTop(int px) {
        topPx = px;
        if (side != null) side.top(px);
        float css = px / getResources().getDisplayMetrics().density;
        if (css == top) return;
        top = css;
        pushTop();
    }

    private void pushTop() {
        if (dead) return;
        web.evaluateJavascript("document.documentElement.style.setProperty('--app-top','" + top + "px')", null);
    }

    @SuppressWarnings("deprecation")
    private void setColour(int c) {
        bg = c;
        if (side != null) side.colour(c);
        root.setBackgroundColor(c);
        web.setBackgroundColor(c);
        connecting.setBackgroundColor(c);
        if (Build.VERSION.SDK_INT < 30) {
            getWindow().setStatusBarColor(c);
            getWindow().setNavigationBarColor(c);
        }
    }

    // ── loading, and the offline screen ──────────────────────────────────────

    private void load() {
        failed = false;
        settle();
        loading = true;
        if (!shown) ui.postDelayed(slow, SLOW_MS);
        if (!answered) ui.postDelayed(look, LOOK_MS);
        ui.postDelayed(giveUp, GIVE_UP_MS);
        web.loadUrl(home.toString());
    }

    /** This load is over, one way or the other. */
    private void settle() {
        loading = false;
        ui.removeCallbacks(retry);
        ui.removeCallbacks(slow);
        ui.removeCallbacks(look);
        ui.removeCallbacks(giveUp);
    }

    /** The page wouldn't load. Look for another way before saying so: WebView
     *  has put its own error page up, so "Connecting to" covers it meanwhile
     *  (covers: a hidden WebView draws nothing, and never says it has). */
    private void lost() {
        failed = true;
        if (answered) avoid.add(home.toString());
        settle();
        offline = false;
        connecting.setVisibility(View.VISIBLE);
        probe();
    }

    private void showOffline(String why, String facts) {
        settle();
        connecting.setVisibility(View.GONE);
        shown = true;
        offline = true;
        // Always a fresh load: a failed navigation has put WebView's own error
        // page in its place, even when it started from this screen.
        web.loadUrl(ASSET + "offline.html?why=" + Uri.encode(why) + "&facts=" + Uri.encode(facts)
            + "&ts=" + (hasTailscale() ? 1 : 0));
        ui.postDelayed(retry, RETRY_MS);
    }

    /** Ask quietly, each way there is, and only load the page once one answers. */
    private void probe() {
        ui.removeCallbacks(retry);
        if (probing) return;
        probing = true;
        say("trying", null, null);
        final Set<String> not = new HashSet<>(avoid);
        ask.execute(() -> {
            final Reach.Way way = Reach.find(Main.this, cfg, not);
            ui.post(() -> {
                probing = false;
                if (dead || isDestroyed()) return;
                if (!loading && !offline && !failed) return;                // the page came by itself
                if (way.base != null) {
                    if (loading && way.base.equals(home.toString())) return;  // and this one will
                    answered = true;
                    home = Uri.parse(way.base);
                    load();
                    return;
                }
                answered = false;
                avoid.clear();
                if (offline && !loading) {
                    say("failed", way.why, way.facts);
                    ui.postDelayed(retry, RETRY_MS);
                } else {
                    web.stopLoading();
                    showOffline(way.why, way.facts);
                }
            });
        });
    }

    /** Call a function the offline page defines, if it is the page showing. */
    private void say(String fn, String a, String b) {
        String url = web.getUrl();
        if (url == null || !url.startsWith(ASSET)) return;
        web.evaluateJavascript("window." + fn + "&&" + fn + "(" + (a == null ? "" : JSONObject.quote(a) + "," + JSONObject.quote(b)) + ")", null);
    }

    // ── what the page may ask of the app ─────────────────────────────────────

    private final class Bridge {
        @JavascriptInterface public void themeColor(String c) {
            ui.post(() -> { int v = colour(c, 0); if (v != 0) setColour(v); });
        }
        @JavascriptInterface public float insetTop() { return top; }
        @JavascriptInterface public void retry() { ui.post(Main.this::probe); }
        @JavascriptInterface public void openTailscale() { ui.post(Main.this::launchTailscale); }
        // The message box's bell and its "so messages reach you" line (messages.js).
        @JavascriptInterface public String notifyState() { return Main.this.notifyState(); }
        @JavascriptInterface public void setNotify(boolean on) {
            ui.post(() -> {
                Notify.setWanted(Main.this, on);
                Notify.sync(Main.this);
                if (on && !Notify.allowed(Main.this)) allowNotifications();
                pageNotifyChanged();
            });
        }
        @JavascriptInterface public void allowNotify() { ui.post(Main.this::allowNotifications); }
        @JavascriptInterface public void allowBackground() { ui.post(Main.this::allowBackground); }
        @JavascriptInterface public void hideLink() { ui.post(Main.this::hideLink); }
    }

    private boolean ours(Uri u) {
        if (u == null) return false;
        if (u.toString().startsWith(ASSET)) return true;
        return home.getScheme().equalsIgnoreCase(String.valueOf(u.getScheme()))
            && home.getHost().equalsIgnoreCase(String.valueOf(u.getHost()))
            && Reach.port(home) == Reach.port(u);
    }

    private final class Client extends WebViewClient {
        @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
            if (ours(r.getUrl())) return false;
            if (service(r.getUrl())) showSide(r.getUrl());
            else open(r.getUrl());
            return true;
        }

        @Override public void onPageCommitVisible(WebView v, String url) {
            // Not ours: the error page of a way just given up, drawn late.
            if (url.startsWith(ASSET) || failed || !ours(Uri.parse(url))) return;
            pushTop();      // in case it changed while the page was loading
            settle();
            connecting.setVisibility(View.GONE);
            shown = true;
            answered = false;
            avoid.clear();
            if (offline) {
                offline = false;
                clearHistory = true;
            }
        }

        @Override public void onPageFinished(WebView v, String url) {
            if (url.startsWith(ASSET) || failed || !ours(Uri.parse(url))) return;
            if (clearHistory) {
                clearHistory = false;
                v.clearHistory();
            }
            v.evaluateJavascript(HOOK, null);
            if (chat) openChat();
        }

        @Override public void onReceivedError(WebView v, WebResourceRequest r, WebResourceError e) {
            if (!r.isForMainFrame() || r.getUrl().toString().startsWith(ASSET) || offline && !loading) return;
            lost();
        }

        @Override public void onReceivedHttpError(WebView v, WebResourceRequest r, WebResourceResponse res) {
            if (!r.isForMainFrame() || res.getStatusCode() < 500) return;
            failed = true;
            showOffline(place + " answered, but the app isn't running (" + res.getStatusCode() + ").", Reach.facts(Main.this));
        }

        @Override public boolean onRenderProcessGone(WebView v, RenderProcessGoneDetail d) {
            // The page's renderer died (often the phone reclaiming memory). This
            // WebView can't be used again; start over with a fresh one.
            dead = true;
            ui.removeCallbacksAndMessages(null);
            if (side != null) dropSide(side);
            recreate();
            return true;
        }
    }

    // ── Asgard's other services, in here (Side.java) ─────────────────────────

    /** The same machine at another port, or the one beside it: MarsBar is a
     *  machine of its own on Tailscale, and what it links to is on Asgard. */
    private boolean service(Uri u) {
        if (u == null || u.getHost() == null || !home.getScheme().equalsIgnoreCase(String.valueOf(u.getScheme()))) return false;
        return beside(u) || Reach.port(u) != Reach.port(home)
            && is(u, home.getHost(), Reach.host(Reach.url(cfg)), cfg.getProperty("name"), cfg.getProperty("address"));
    }

    private boolean beside(Uri u) { return is(u, cfg.getProperty("beside"), cfg.getProperty("besideName")); }

    private static boolean is(Uri u, String... names) {
        for (String n : names) if (n != null && !n.isEmpty() && u.getHost().equalsIgnoreCase(n)) return true;
        return false;
    }

    /** By the kind of name that got this page here: the phone may not know the
     *  others (Reach.java). */
    private Uri sameWay(Uri u) {
        String h = home.getHost();
        if (beside(u)) h = cfg.getProperty(h.equalsIgnoreCase(cfg.getProperty("name")) ? "besideName" : "beside");
        return u.buildUpon().encodedAuthority(h + ":" + Reach.port(u)).build();
    }

    private void showSide(Uri u) {
        Uri to = sameWay(u);
        if (side != null && side.port != Reach.port(to)) dropSide(side);
        if (side == null) {
            side = new Side(this, place, bg, topPx, to);
            root.addView(side, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        }
        side.setVisibility(View.VISIBLE);       // still playing behind the page: as it was left
    }

    /** Where a link on a service's page goes, when it isn't that page's own affair. */
    boolean elsewhere(Uri u) {
        if (ours(u)) { leaveSide(); return true; }
        if (!service(u)) { open(u); return true; }
        Uri to = sameWay(u);
        if (is(u, to.getHost())) return false;
        ui.post(() -> { if (side != null) side.go(to); });
        return true;
    }

    /** Back to the dashboard. Music plays on behind it. */
    void leaveSide() {
        if (side == null) return;
        if (side.playing()) side.setVisibility(View.GONE);
        else dropSide(side);
    }

    void dropSide(Side s) {
        root.removeView(s);
        s.destroy();
        if (side == s) side = null;
    }

    // ── a file for the page: Kit-Kat's own photo as MarsBar's background ─────
    // WebView does nothing with <input type="file"> unless the app opens the
    // picker. The picked file is readable by this app alone, so no permission.

    private final class Chrome extends WebChromeClient {
        @Override public boolean onShowFileChooser(WebView v, ValueCallback<Uri[]> cb, FileChooserParams p) {
            return pick(cb, p);
        }
    }

    boolean pick(ValueCallback<Uri[]> cb, WebChromeClient.FileChooserParams p) {
        picked(null);               // one at a time: the page must hear about each
        try {
            startActivityForResult(p.createIntent(), PICK_FILE);
        } catch (ActivityNotFoundException e) {
            Toast.makeText(this, "Nothing on this phone can pick a file", Toast.LENGTH_SHORT).show();
            return false;
        }
        picking = cb;
        return true;
    }

    private void picked(Uri[] files) {
        ValueCallback<Uri[]> cb = picking;
        picking = null;
        if (cb != null) cb.onReceiveValue(files);
    }

    @Override protected void onActivityResult(int req, int result, Intent data) {
        super.onActivityResult(req, result, data);
        if (req == PICK_FILE) picked(WebChromeClient.FileChooserParams.parseResult(result, data));
    }

    // ── leaving the app: other sites, downloads, Tailscale ───────────────────

    private void open(Uri u) {
        String scheme = String.valueOf(u.getScheme()).toLowerCase();
        if (scheme.equals("javascript") || scheme.equals("file") || scheme.equals("content") || scheme.equals("intent")) return;
        try {
            startActivity(new Intent(Intent.ACTION_VIEW, u).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
        } catch (ActivityNotFoundException e) {
            Toast.makeText(this, "Nothing on this phone can open that link", Toast.LENGTH_SHORT).show();
        }
    }

    void download(String url, String agent, String disposition, String mime) {
        Uri u = Uri.parse(url);
        String scheme = String.valueOf(u.getScheme());
        if (!scheme.equals("http") && !scheme.equals("https")) return; // blob:/data: — nothing to hand on
        if (Build.VERSION.SDK_INT < 29) { open(u); return; }            // older phones: let the browser save it
        String name = URLUtil.guessFileName(url, disposition, mime);
        DownloadManager.Request r = new DownloadManager.Request(u)
            .setMimeType(mime)
            .addRequestHeader("User-Agent", agent)
            .setTitle(name)
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
            .setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, name);
        String cookie = CookieManager.getInstance().getCookie(url);
        if (cookie != null) r.addRequestHeader("Cookie", cookie);
        ((DownloadManager) getSystemService(DOWNLOAD_SERVICE)).enqueue(r);
        Toast.makeText(this, "Downloading " + name, Toast.LENGTH_SHORT).show();
    }

    private boolean hasTailscale() {
        return getPackageManager().getLaunchIntentForPackage(TAILSCALE) != null;
    }

    private void launchTailscale() {
        Intent i = getPackageManager().getLaunchIntentForPackage(TAILSCALE);
        if (i != null) startActivity(i);
    }

    private static int colour(String s, int otherwise) {
        try { return s == null || s.isEmpty() ? otherwise : Color.parseColor(s.trim()); }
        catch (IllegalArgumentException e) { return otherwise; }
    }

    // ── the rest of its life ─────────────────────────────────────────────────

    @SuppressWarnings("deprecation") // still delivered: predictive Back is not opted into
    @Override public void onBackPressed() {
        if (side != null && side.getVisibility() == View.VISIBLE) side.back();
        else if (!dead && !offline && web.canGoBack()) web.goBack();
        else super.onBackPressed();
    }

    @Override protected void onResume() {
        super.onResume();
        Notify.onScreen(this, true);
        Notify.sync(this);          // started (or stopped) to match, now that it may be
        pageNotifyChanged();        // back from Android's settings: the message box looks again
        if (dead) return;
        web.onResume();
        if (side != null) side.resume();
        if (Build.VERSION.SDK_INT >= 24) {
            ConnectivityManager cm = getSystemService(ConnectivityManager.class);
            net = new ConnectivityManager.NetworkCallback() {
                // Tailscale coming up is a new network: try again at once.
                @Override public void onAvailable(Network n) { ui.post(() -> { if (offline) probe(); }); }
            };
            try { cm.registerDefaultNetworkCallback(net); } catch (RuntimeException e) { net = null; }
        }
        if (offline) probe();
    }

    @Override protected void onPause() {
        Notify.onScreen(this, false);
        if (!dead) web.onPause();
        if (side != null) side.pause();         // not while music plays
        ui.removeCallbacks(retry);
        if (net != null) {
            try { getSystemService(ConnectivityManager.class).unregisterNetworkCallback(net); } catch (RuntimeException e) { /* gone */ }
            net = null;
        }
        super.onPause();
    }

    @Override protected void onDestroy() {
        ui.removeCallbacksAndMessages(null);
        ask.shutdownNow();
        if (side != null) dropSide(side);
        root.removeView(web);
        web.destroy();
        super.onDestroy();
    }
}
