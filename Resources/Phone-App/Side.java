package home.asgard.shell;

import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.media.AudioManager;
import android.net.Uri;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.webkit.DownloadListener;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

/**
 * One of Asgard's other services (Aurral, Sonarr, …), opened over the dashboard
 * instead of in the phone's browser: on rock's phone only this app is on
 * Tailscale, so the browser can't reach them (Claude/phone-apps.md).
 *
 * A strip with the button back, and the service's own page under it. The page gets
 * nothing of ours: no AsgardPhone, no theme.
 *
 * Music plays on. Going back while something plays only hides this, and leaving
 * the app doesn't pause it; otherwise both stop it, as a tab would be.
 */
final class Side extends LinearLayout {
    private final Main main;
    private final LinearLayout strip;
    private final TextView title;
    private final WebView web;
    final int port;
    private boolean dead;
    private View film;                                  // a video gone full screen
    private WebChromeClient.CustomViewCallback filmDone;

    Side(Main main, String place, int bg, int top, Uri u) {
        super(main);
        this.main = main;
        port = Reach.port(u);
        setOrientation(VERTICAL);
        setClickable(true);                             // or taps fall through to the dashboard

        strip = new LinearLayout(main);
        strip.setGravity(Gravity.CENTER_VERTICAL);
        TextView back = label("←  " + place, Color.WHITE);
        back.setContentDescription("Back to " + place);
        back.setOnClickListener(v -> main.leaveSide());
        GradientDrawable pill = new GradientDrawable();
        pill.setColor(0x26FFFFFF);
        pill.setCornerRadius(px(20));
        back.setBackground(new RippleDrawable(ColorStateList.valueOf(0x40FFFFFF), pill, null));
        LayoutParams at = new LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, px(40));
        at.setMargins(px(10), px(7), 0, px(7));
        strip.addView(back, at);
        title = label("", 0x99FFFFFF);
        title.setGravity(Gravity.CENTER_VERTICAL | Gravity.END);
        title.setEllipsize(TextUtils.TruncateAt.END);
        strip.addView(title, new LayoutParams(0, px(40), 1));
        addView(strip, new LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        web = new WebView(main);
        addView(web, new LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1));
        colour(bg);
        top(top);

        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setMediaPlaybackRequiresUserGesture(false);   // the next song starts by itself
        // As a browser shows them: some of these pages were only made for a desk.
        s.setUseWideViewPort(true);
        s.setLoadWithOverviewMode(true);
        s.setBuiltInZoomControls(true);
        s.setDisplayZoomControls(false);
        web.setWebViewClient(new Client());
        web.setWebChromeClient(new Chrome());
        web.setDownloadListener(new DownloadListener() {
            @Override public void onDownloadStart(String url, String agent, String disposition, String mime, long length) {
                main.download(url, agent, disposition, mime);
            }
        });
        web.loadUrl(u.toString());
    }

    private TextView label(String text, int colour) {
        TextView t = new TextView(main);
        t.setText(text);
        t.setTextColor(colour);
        t.setTextSize(15);
        t.setGravity(Gravity.CENTER_VERTICAL);
        t.setSingleLine();
        t.setPadding(px(16), 0, px(16), 0);
        return t;
    }

    private int px(int dp) { return Math.round(dp * getResources().getDisplayMetrics().density); }

    /** The strip clears the camera, as the dashboard's own top bar does. */
    void top(int px) { strip.setPadding(0, px, 0, 0); }

    void colour(int c) {
        // Its words are white, and both dashboards' colours are dark; a page's
        // own white must not show through before it has drawn.
        setBackgroundColor(c);
        web.setBackgroundColor(Color.BLACK);
    }

    void go(Uri u) { if (!dead) web.loadUrl(u.toString()); }

    /** Back: out of a full-screen video, then a page, then to the dashboard. */
    void back() {
        if (film != null) filmOff();
        else if (!dead && web.canGoBack()) web.goBack();
        else main.leaveSide();
    }

    boolean playing() {
        return !dead && ((AudioManager) main.getSystemService(Context.AUDIO_SERVICE)).isMusicActive();
    }

    void pause() { if (!dead && !playing()) web.onPause(); }

    void resume() { if (!dead) web.onResume(); }

    void destroy() {
        filmOff();
        dead = true;
        removeView(web);
        web.destroy();
    }

    private void filmOff() {
        if (film == null) return;
        ((ViewGroup) film.getParent()).removeView(film);
        film = null;
        filmDone.onCustomViewHidden();
    }

    private final class Client extends WebViewClient {
        @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
            return r.isForMainFrame() && main.elsewhere(r.getUrl());
        }

        @Override public void onPageStarted(WebView v, String url, Bitmap icon) {
            title.setText("");
        }

        @Override public boolean onRenderProcessGone(WebView v, RenderProcessGoneDetail d) {
            dead = true;
            main.dropSide(Side.this);
            return true;
        }
    }

    private final class Chrome extends WebChromeClient {
        @Override public void onReceivedTitle(WebView v, String t) {
            // "Discover - Aurral": the page changes, whose it is is what counts
            title.setText(t == null || t.contains("://") ? "" : t.substring(t.lastIndexOf(" - ") < 0 ? 0 : t.lastIndexOf(" - ") + 3));
        }

        @Override public boolean onShowFileChooser(WebView v, ValueCallback<Uri[]> cb, FileChooserParams p) {
            return main.pick(cb, p);
        }

        @Override public void onShowCustomView(View v, CustomViewCallback done) {
            if (film != null) { done.onCustomViewHidden(); return; }
            film = v;
            filmDone = done;
            v.setBackgroundColor(Color.BLACK);
            ((FrameLayout) getParent()).addView(v, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        }

        @Override public void onHideCustomView() { filmOff(); }
    }
}
