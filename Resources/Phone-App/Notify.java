package home.asgard.shell;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.RemoteInput;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.ServiceInfo;
import android.graphics.Color;
import android.graphics.drawable.Icon;
import android.net.ConnectivityManager;
import android.net.Network;
import android.os.Build;
import android.os.Bundle;
import android.os.IBinder;
import android.os.PowerManager;
import android.provider.Settings;
import android.service.notification.StatusBarNotification;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.List;
import java.util.Properties;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Message notifications (2026-12-11, rock: "do the push notifications").
 *
 * A foreground service that keeps the messages stream open on the app's own
 * address (<url>msg-api/events, the same backend the page's messages use) and
 * puts a message from the other person in the notifications while the app
 * isn't on screen, with a heart, I love you and Reply right there. No Google, no
 * Firebase: the phone talks to Asgard over Tailscale and nothing else.
 *
 * What it costs, and why it is still the way (Claude/messages.md):
 *  - Android shows a "Ready for messages" notification while it runs, and no
 *    app can start it hidden: Android raises a foreground service's channel
 *    to LOW the first time it posts, MIN or NONE alike. So it sits in its own
 *    channel, and one switch hides it for good with messages still coming
 *    through: a tap on it opens that switch, and so does the message box's
 *    "Hide it" (linkShown, Main.hideLink). It is posted once per run, never
 *    again on an app open or a tapped button, so a swipe keeps it gone
 *    (2026-12-16, Kit-Kat: it was "permanent").
 *  - The stream asks the server for a ping only every PING_S seconds: each
 *    one wakes the phone, and every 15 s (what an open page gets) would cost
 *    real battery.
 *  - A phone that puts apps to sleep (Samsung) needs the app "Unrestricted";
 *    the page's message box offers that (Main.askBackground).
 *
 * The other person, and who this phone is, come from assets/app.properties
 * (`who`, `them`; Modules/Server/_phone-app.nix). Without them it does nothing.
 * `call` is what the notifications call the other person (the page's own
 * name for them: "My Honey ❤️"); `them` stays the name messages are stored
 * under, and is what tells theirs from ours.
 *
 * Plain Android API and Java 8, like Main.java: there is no Gradle here.
 */
public final class Notify extends Service {
    static final String EXTRA_CHAT = "home.asgard.shell.CHAT";
    private static final String ACTION_REPLY = "home.asgard.shell.REPLY";
    private static final String ACTION_HEART = "home.asgard.shell.HEART";
    private static final String ACTION_LOVE = "home.asgard.shell.LOVE";
    private static final String KEY_TEXT = "text";
    private static final String HEART = "❤️";
    private static final String LOVE = "I love you";   // the app's drag left (messages.js WAYS)

    private static final String CH_MSG = "messages";
    private static final String CH_LINK = "link";
    private static final int ID_LINK = 1;
    private static final int ID_MSG = 2;

    private static final int PING_S = 270;                            // messages.py ?ping=
    private static final int READ_TIMEOUT_MS = (2 * PING_S + 60) * 1000; // two missed pings = dead
    private static final long RETRY_MIN_MS = 5000, RETRY_MAX_MS = 300000;
    private static final int SHOW_LINES = 6;

    /** The app is on screen: its page shows messages itself. */
    private static volatile boolean visible;

    private final Object wake = new Object();
    private final SecureRandom random = new SecureRandom();
    private Properties cfg;
    private String base, who, them, call;
    private int accent;
    private SharedPreferences prefs;
    private NotificationManager nm;
    private ExecutorService sender;
    private ConnectivityManager.NetworkCallback net;
    private Thread reader;
    private volatile boolean running;
    private volatile HttpURLConnection conn;
    private boolean inForeground;   // posted "Ready for messages" in this run

    // The conversation as last seen, and what the message notification shows.
    private JSONObject last;
    private String shownSig = "";

    // ── what Main and Boot ask ───────────────────────────────────────────────

    static Properties config(Context c) {
        Properties p = new Properties();
        try (InputStream in = c.getAssets().open("app.properties")) {
            // UTF-8, not load(InputStream)'s Latin-1: `call` has an emoji in it.
            p.load(new InputStreamReader(in, StandardCharsets.UTF_8));
        } catch (IOException e) {
            return p;
        }
        return p;
    }

    static SharedPreferences prefs(Context c) {
        return c.getSharedPreferences("notify", Context.MODE_PRIVATE);
    }

    /** Built with a `who` and a `them`: an app whose messages can come in. */
    static boolean configured(Context c) {
        Properties p = config(c);
        return !p.getProperty("who", "").isEmpty() && !p.getProperty("them", "").isEmpty();
    }

    /** On unless turned off with the bell in the page's message box. */
    static boolean wanted(Context c) {
        return prefs(c).getBoolean("on", true);
    }

    static void setWanted(Context c, boolean on) {
        prefs(c).edit().putBoolean("on", on).apply();
        if (!on) c.getSystemService(NotificationManager.class).cancel(ID_MSG);
    }

    /** Android lets this app show its message notifications. */
    static boolean allowed(Context c) {
        NotificationManager m = c.getSystemService(NotificationManager.class);
        if (!m.areNotificationsEnabled()) return false;
        NotificationChannel ch = m.getNotificationChannel(CH_MSG);
        return ch == null || ch.getImportance() != NotificationManager.IMPORTANCE_NONE;
    }

    /** "Ready for messages" is showing, or will: the service runs and its
     *  channel isn't switched off. Not before it first ran (no channel yet). */
    static boolean linkShown(Context c) {
        if (!configured(c) || !wanted(c) || !allowed(c)) return false;
        NotificationChannel ch = c.getSystemService(NotificationManager.class).getNotificationChannel(CH_LINK);
        return ch != null && ch.getImportance() != NotificationManager.IMPORTANCE_NONE;
    }

    /** Android's page for that one notification: one switch, "Show notifications". */
    static Intent linkSettings(Context c) {
        return new Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
            .putExtra(Settings.EXTRA_APP_PACKAGE, c.getPackageName())
            .putExtra(Settings.EXTRA_CHANNEL_ID, CH_LINK);
    }

    /** Out of battery optimisation: "Unrestricted" on a Samsung. */
    static boolean unrestricted(Context c) {
        PowerManager pm = c.getSystemService(PowerManager.class);
        return pm != null && pm.isIgnoringBatteryOptimizations(c.getPackageName());
    }

    /**
     * The app came on screen (or went). On screen the page shows the messages
     * itself, with the count on its button, so the notification goes; it is
     * not put back for the same messages when the app goes, only for new ones.
     */
    static void onScreen(Context c, boolean on) {
        visible = on;
        if (on) c.getSystemService(NotificationManager.class).cancel(ID_MSG);
    }

    /** Running exactly when it is wanted, allowed and possible. */
    static void sync(Context c) {
        Intent i = new Intent(c, Notify.class);
        try {
            if (configured(c) && wanted(c) && allowed(c)) c.startForegroundService(i);
            else c.stopService(i);
        } catch (RuntimeException e) {
            // Android 12+ refuses a foreground start from the background now
            // and then; the next launch, boot or update starts it.
        }
    }

    // ── its life ─────────────────────────────────────────────────────────────

    @Override public void onCreate() {
        super.onCreate();
        cfg = config(this);
        String url = cfg.getProperty("url", "");
        base = url.endsWith("/") ? url : url + "/";
        who = cfg.getProperty("who", "");
        them = cfg.getProperty("them", "");
        call = cfg.getProperty("call", "");
        if (call.isEmpty()) call = them;
        accent = colour(cfg.getProperty("accent"));
        prefs = prefs(this);
        nm = getSystemService(NotificationManager.class);
        sender = Executors.newSingleThreadExecutor();
        channels();
    }

    @Override public int onStartCommand(Intent i, int flags, int startId) {
        try {
            // Once per run. A start while it is already in the foreground needs
            // no startForeground (Android only asks one that isn't), and posting
            // again would bring back a "Ready for messages" she swiped away on
            // every app open and every tap of Reply.
            if (!inForeground) foreground();
            inForeground = true;
        } catch (RuntimeException e) {
            // Android 12+ may refuse a foreground service started from the
            // background (a restart after the system killed it, say). Stop
            // rather than crash; opening the app or a restart brings it back.
            stopSelf();
            return START_NOT_STICKY;
        }
        if (who.isEmpty() || them.isEmpty()) {
            stopSelf();
            return START_NOT_STICKY;
        }
        String a = i == null ? null : i.getAction();
        if (ACTION_REPLY.equals(a)) {
            Bundle r = RemoteInput.getResultsFromIntent(i);
            CharSequence t = r == null ? null : r.getCharSequence(KEY_TEXT);
            if (t != null && t.toString().trim().length() > 0) reply(t.toString().trim());
        } else if (ACTION_HEART.equals(a)) {
            reply(HEART);
        } else if (ACTION_LOVE.equals(a)) {
            reply(LOVE);
        }
        if (!running) {
            running = true;
            reader = new Thread(this::readLoop, "messages-stream");
            reader.start();
            listenForNetwork();
        }
        return START_STICKY;
    }

    @Override public void onDestroy() {
        running = false;
        kick();
        if (net != null) {
            try { getSystemService(ConnectivityManager.class).unregisterNetworkCallback(net); } catch (RuntimeException e) { /* gone */ }
            net = null;
        }
        sender.shutdown();
        super.onDestroy();
    }

    @Override public IBinder onBind(Intent i) { return null; }

    private void channels() {
        NotificationChannel m = new NotificationChannel(CH_MSG, "Messages", NotificationManager.IMPORTANCE_HIGH);
        m.setDescription("Messages from " + call);
        m.setShowBadge(true);
        NotificationChannel l = new NotificationChannel(CH_LINK, "Staying connected", NotificationManager.IMPORTANCE_MIN);
        l.setDescription("Shown while the app listens for messages. Turn it off to hide it; messages still come through.");
        l.setShowBadge(false);
        nm.createNotificationChannel(m);
        nm.createNotificationChannel(l);
    }

    private void foreground() {
        Notification n = new Notification.Builder(this, CH_LINK)
            .setSmallIcon(icon())
            .setColor(accent)
            .setContentTitle(call.isEmpty() ? "Messages" : "Ready for messages from " + call)
            .setContentText("Tap to hide this. Messages still come through.")
            .setContentIntent(hide())
            .setCategory(Notification.CATEGORY_SERVICE)
            .setShowWhen(false)
            .build();
        if (Build.VERSION.SDK_INT >= 34) startForeground(ID_LINK, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE);
        else startForeground(ID_LINK, n);
    }

    // ── the stream ───────────────────────────────────────────────────────────

    private void readLoop() {
        long delay = RETRY_MIN_MS;
        while (running) {
            boolean heard = false;
            try {
                heard = stream();
            } catch (IOException | RuntimeException e) {
                // no network, Tailscale off, Asgard restarting: try again below
            }
            if (!running) break;
            delay = heard ? RETRY_MIN_MS : Math.min(delay * 2, RETRY_MAX_MS);
            synchronized (wake) {
                try { wake.wait(heard ? RETRY_MIN_MS : delay); } catch (InterruptedException e) { return; }
            }
        }
    }

    /** One connection, read until it ends. True if it carried the conversation. */
    private boolean stream() throws IOException {
        HttpURLConnection c = (HttpURLConnection) new URL(base + "msg-api/events?ping=" + PING_S).openConnection();
        c.setConnectTimeout(15000);
        c.setReadTimeout(READ_TIMEOUT_MS);
        c.setUseCaches(false);
        c.setRequestProperty("Accept", "text/event-stream");
        conn = c;
        boolean heard = false;
        try {
            if (c.getResponseCode() != 200) return false;
            BufferedReader in = new BufferedReader(new InputStreamReader(c.getInputStream(), StandardCharsets.UTF_8));
            String event = null;
            StringBuilder data = new StringBuilder();
            String line;
            while (running && (line = in.readLine()) != null) {
                if (line.isEmpty()) {
                    if ("state".equals(event) && data.length() > 0) {
                        try {
                            onState(new JSONObject(data.toString()));
                            heard = true;
                        } catch (JSONException e) { /* a torn event: the next one is whole */ }
                    }
                    event = null;
                    data.setLength(0);
                } else if (line.startsWith("event:")) {
                    event = line.substring(6).trim();
                } else if (line.startsWith("data:")) {
                    if (data.length() > 0) data.append('\n');
                    data.append(line.startsWith("data: ") ? line.substring(6) : line.substring(5));
                }
            }
        } finally {
            conn = null;
            c.disconnect();
        }
        return heard;
    }

    /** Drop the connection and try again now (a new network, or stopping). */
    private void kick() {
        HttpURLConnection c = conn;
        if (c != null) c.disconnect();
        synchronized (wake) { wake.notifyAll(); }
    }

    private void listenForNetwork() {
        net = new ConnectivityManager.NetworkCallback() {
            private Network now;
            private boolean lost;
            // Tailscale coming back (a new VPN network) or Wi-Fi after none: a
            // connection opened before is likely dead, and waiting for two
            // missed pings would be ten minutes.
            @Override public void onAvailable(Network n) {
                if (now != null && (lost || !n.equals(now))) kick();
                now = n;
                lost = false;
            }
            @Override public void onLost(Network n) { lost = true; }
        };
        try {
            getSystemService(ConnectivityManager.class).registerDefaultNetworkCallback(net);
        } catch (RuntimeException e) {
            net = null;
        }
    }

    // ── what comes in ────────────────────────────────────────────────────────

    private synchronized void onState(JSONObject s) {
        last = s;
        JSONArray msgs = s.optJSONArray("msgs");
        JSONObject read = s.optJSONObject("read");
        int seen = read == null ? 0 : read.optInt(who, 0);
        int top = 0;
        List<JSONObject> unread = new ArrayList<>();
        for (int i = 0; msgs != null && i < msgs.length(); i++) {
            JSONObject m = msgs.optJSONObject(i);
            if (m == null) continue;
            int n = m.optInt("n", 0);
            top = Math.max(top, n);
            if (them.equals(m.optString("by")) && n > seen) unread.add(m);
        }
        // The first time ever, everything already there counts as old news;
        // so does all of a conversation started afresh (a new sid: its
        // numbers start again at 1, under what was notified before).
        String sid = s.optString("sid");
        int notified = prefs.getInt("notified", -1);
        if (notified < 0 || !sid.equals(prefs.getString("sid", sid))) {
            notified = top;
            prefs.edit().putInt("notified", top).putString("sid", sid).apply();
        }
        int newest = 0;
        for (JSONObject m : unread) newest = Math.max(newest, m.optInt("n", 0));
        boolean fresh = newest > notified;
        if (fresh) prefs.edit().putInt("notified", newest).apply();

        StringBuilder b = new StringBuilder();
        for (JSONObject m : unread) b.append(m.optString("id")).append(' ');
        String sig = b.toString();
        if (unread.isEmpty() || visible) {
            // Read, or on screen where the page shows them: nothing to show.
            if (showing()) nm.cancel(ID_MSG);
            shownSig = sig;
            return;
        }
        // Nothing new: only keep a notification that is still up in step
        // (one taken back, say). One swiped away, or cleared by opening the
        // app, stays gone until something new comes.
        if (!fresh && (sig.equals(shownSig) || !showing())) return;
        shownSig = sig;
        show(unread, fresh);
    }

    private boolean showing() {
        for (StatusBarNotification n : nm.getActiveNotifications()) if (n.getId() == ID_MSG) return true;
        return false;
    }

    private void show(List<JSONObject> unread, boolean fresh) {
        JSONObject latest = unread.get(unread.size() - 1);
        String text = latest.optString("text");
        Notification.Builder b = new Notification.Builder(this, CH_MSG)
            .setSmallIcon(icon())
            .setColor(accent)
            .setContentTitle(call)
            .setContentText(text)
            .setWhen(latest.optLong("at", System.currentTimeMillis() / 1000) * 1000L)
            .setShowWhen(true)
            .setCategory(Notification.CATEGORY_MESSAGE)
            .setAutoCancel(true)
            .setNumber(unread.size())
            .setContentIntent(open(true));
        // Only ever kept in step when nothing is new (it is up already, so
        // only-alert-once keeps it quiet): one taken back, say.
        if (!fresh) b.setOnlyAlertOnce(true);
        if (unread.size() > 1) {
            Notification.InboxStyle st = new Notification.InboxStyle()
                .setBigContentTitle(call)
                .setSummaryText(unread.size() + " new messages");
            for (int i = Math.max(0, unread.size() - SHOW_LINES); i < unread.size(); i++) st.addLine(unread.get(i).optString("text"));
            b.setStyle(st);
        } else {
            b.setStyle(new Notification.BigTextStyle().bigText(text));
        }
        b.addAction(new Notification.Action.Builder(Icon.createWithResource(this, icon()), "Send " + HEART,
            action(ACTION_HEART, 2, PendingIntent.FLAG_IMMUTABLE)).build());
        b.addAction(new Notification.Action.Builder(Icon.createWithResource(this, icon()), LOVE,
            action(ACTION_LOVE, 4, PendingIntent.FLAG_IMMUTABLE)).build());
        RemoteInput input = new RemoteInput.Builder(KEY_TEXT).setLabel("Message " + call).build();
        b.addAction(new Notification.Action.Builder(Icon.createWithResource(this, icon()), "Reply",
            action(ACTION_REPLY, 3, Build.VERSION.SDK_INT >= 31 ? PendingIntent.FLAG_MUTABLE : 0)).addRemoteInput(input).build());
        nm.notify(ID_MSG, b.build());
    }

    // ── what goes out: a reply, a heart or an I love you from the notification

    private void reply(final String text) {
        final int upTo;
        synchronized (this) { upTo = topFromThem(); }
        sender.execute(() -> {
            boolean ok = false;
            try {
                JSONObject m = new JSONObject().put("id", newId()).put("by", who).put("text", text);
                ok = post("send", m);
                // Replying is reading: the count on the button, and this notification, gone.
                if (ok && upTo > 0) post("read", new JSONObject().put("by", who).put("n", upTo));
            } catch (JSONException e) {
                ok = false;
            }
            if (ok) {
                nm.cancel(ID_MSG);
            } else {
                nm.notify(ID_MSG, new Notification.Builder(this, CH_MSG)
                    .setSmallIcon(icon())
                    .setColor(accent)
                    .setContentTitle("Not sent")
                    .setContentText("“" + text + "” didn't reach " + call + ". Open the app to send it again.")
                    .setContentIntent(open(true))
                    .setAutoCancel(true)
                    .setOnlyAlertOnce(true)
                    .build());
            }
        });
    }

    private int topFromThem() {
        JSONArray msgs = last == null ? null : last.optJSONArray("msgs");
        int top = 0;
        for (int i = 0; msgs != null && i < msgs.length(); i++) {
            JSONObject m = msgs.optJSONObject(i);
            if (m != null && them.equals(m.optString("by"))) top = Math.max(top, m.optInt("n", 0));
        }
        return top;
    }

    private boolean post(String op, JSONObject body) {
        HttpURLConnection c = null;
        try {
            c = (HttpURLConnection) new URL(base + "msg-api/" + op).openConnection();
            c.setConnectTimeout(15000);
            c.setReadTimeout(15000);
            c.setRequestMethod("POST");
            c.setDoOutput(true);
            c.setRequestProperty("Content-Type", "application/json");
            c.setRequestProperty("X-Dash", "1");
            byte[] out = body.toString().getBytes(StandardCharsets.UTF_8);
            c.setFixedLengthStreamingMode(out.length);
            try (OutputStream o = c.getOutputStream()) {
                o.write(out);
            }
            int code = c.getResponseCode();
            return code >= 200 && code < 300;
        } catch (IOException e) {
            return false;
        } finally {
            if (c != null) c.disconnect();
        }
    }

    /** The same kind of id the page makes: messages.py takes [a-z0-9]{6,16}. */
    private String newId() {
        StringBuilder s = new StringBuilder();
        for (int i = 0; i < 12; i++) s.append(Character.forDigit(random.nextInt(36), 36));
        return s.toString();
    }

    // ── small parts ──────────────────────────────────────────────────────────

    /** The white bubble-and-heart (res/drawable/ic_note.xml). By name: there is no R class here. */
    private int icon() {
        int id = getResources().getIdentifier("ic_note", "drawable", getPackageName());
        return id != 0 ? id : android.R.drawable.stat_notify_chat;
    }

    private PendingIntent open(boolean chat) {
        Intent i = new Intent(this, Main.class)
            .setAction(chat ? EXTRA_CHAT : Intent.ACTION_MAIN)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        if (chat) i.putExtra(EXTRA_CHAT, true);
        return PendingIntent.getActivity(this, chat ? 1 : 0, i, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
    }

    /** "Ready for messages" tapped: Android's page with the switch that hides
     *  it (Android 8+, which is minSdk; no resolveActivity check, which
     *  Android 11's package visibility can answer null for Settings). */
    private PendingIntent hide() {
        Intent i = linkSettings(this).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        return PendingIntent.getActivity(this, 5, i, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
    }

    /** A button on the notification. A foreground start, in case the system
     *  has stopped this service since: a tap on a notification may do that. */
    private PendingIntent action(String action, int code, int flags) {
        return PendingIntent.getForegroundService(this, code, new Intent(this, Notify.class).setAction(action), flags | PendingIntent.FLAG_UPDATE_CURRENT);
    }

    private static int colour(String s) {
        try { return s == null || s.isEmpty() ? Color.GRAY : Color.parseColor(s.trim()); }
        catch (IllegalArgumentException e) { return Color.GRAY; }
    }
}
