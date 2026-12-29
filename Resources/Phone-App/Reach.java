package home.asgard.shell;

import android.content.Context;
import android.content.SharedPreferences;
import android.net.ConnectivityManager;
import android.net.LinkProperties;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.Uri;
import android.os.Build;

import java.io.IOException;
import java.net.HttpURLConnection;
import java.net.InetAddress;
import java.net.SocketTimeoutException;
import java.net.URL;
import java.net.UnknownHostException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Properties;
import java.util.Set;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

/**
 * The way to Asgard, and the reason when there isn't one.
 *
 * The dashboard's own address is a short tailnet name (http://asgard:8888/),
 * and on rock's phone (2026-12-24) the app could not look that name up although
 * Tailscale was on and the browser opened the same address. So a failed load
 * asks here, and here tries, in turn:
 *
 *   1. the way that worked last time
 *   2. the address as it is: `url` in app.properties
 *   3. its full tailnet name (`name`), and the short one with whatever ending
 *      Tailscale tells the phone to add
 *   4. on a VPN, and only where app.properties has an `address`: that, then
 *      whatever Tailscale's DNS server says when asked directly (Dns.java),
 *      for the day the address has changed
 *
 * and remembers what answered, for Main and Notify both. MarsBar has no
 * `address`: her dashboard is `tailscale serve`, which goes by the name in the
 * request, so an address would get her nothing.
 *
 * The ways in 4 are only taken when this app is on a VPN: away from Tailscale,
 * 100.x is the phone company's own range and could be anyone.
 *
 * A page opened another way is another origin to WebView, so what the page
 * keeps on the phone (picture, Home's cards) starts again there. That is why
 * the way that worked is tried first from then on: it only happens once.
 */
final class Reach {
    private static final String TAILSCALE_DNS = "100.100.100.100";
    private static final int ANSWER_MS = 6000, LOOKUP_MS = 4000, ASK_MS = 2500;

    // The phone's own lookups can't be hurried: with a DNS server that says
    // nothing each one hangs for half a minute, so they are waited for only so long.
    private static final ExecutorService lookups = Executors.newCachedThreadPool(r -> {
        Thread t = new Thread(r, "lookup");
        t.setDaemon(true);
        return t;
    });

    /** Where to load from, or (base null) why nowhere, in words for the
     *  offline screen, with the facts behind them on a line of their own. */
    static final class Way {
        final String base, why, facts;
        Way(String base, String why, String facts) { this.base = base; this.why = why; this.facts = facts; }
    }

    private Reach() { }

    /** The address to use now, without asking the network. */
    static String base(Context c, Properties cfg) {
        String kept = prefs(c).getString("base", "");
        if (kept.isEmpty() || isAddress(host(kept)) && !new Net(c).vpn) return url(cfg);
        return kept;
    }

    static String url(Properties cfg) {
        String u = cfg.getProperty("url", "");
        return u.endsWith("/") ? u : u + "/";
    }

    private static SharedPreferences prefs(Context c) {
        return c.getSharedPreferences("reach", Context.MODE_PRIVATE);
    }

    /**
     * Ask each way in turn until one answers. Takes a few seconds, up to
     * twenty or so when nothing does, so never on the main thread. `avoid`: ways that answered here a moment ago
     * but would not load in the WebView.
     */
    static Way find(Context c, Properties cfg, Set<String> avoid) {
        Net net = new Net(c);
        String url = url(cfg), place = cfg.getProperty("place", host(url)), full = cfg.getProperty("name", "");
        Search s = new Search(place, avoid);

        Set<String> names = new LinkedHashSet<>();          // the full names, best first
        if (!full.isEmpty()) names.add(full);
        if (net.vpn) for (String d : net.domains) names.add(host(url) + "." + d);

        List<String> bases = new ArrayList<>();
        bases.add(base(c, cfg));
        bases.add(url);
        for (String n : names) bases.add(at(url, n));
        for (String b : bases) if (s.stop(b)) return s.done(c, url, net);

        String address = cfg.getProperty("address", "");
        if (net.vpn && !address.isEmpty()) {
            if (s.stop(at(url, address))) return s.done(c, url, net);
            s.known = true;     // asked where it should be, so no name is to blame
            Set<InetAddress> servers = new LinkedHashSet<>(net.dns);
            servers.add(ip(TAILSCALE_DNS));
            for (InetAddress server : servers) {
                for (String n : names) {
                    try {
                        InetAddress a = Dns.ask(server, Dns.PORT, n, ASK_MS);
                        if (a != null && s.stop(at(url, a.getHostAddress()))) return s.done(c, url, net);
                    } catch (IOException e) {
                        break;      // this server isn't answering: the next one
                    }
                }
            }
        }
        return new Way(null, why(cfg, net, s), net.facts());
    }

    /** One look round: what has been asked, and what came back. */
    private static final class Search {
        final String place;
        final Set<String> avoid;
        final Set<String> asked = new HashSet<>();
        final Set<InetAddress> silent = new HashSet<>();
        boolean known;          // we had an address to ask
        boolean mute;           // the phone's lookups are hanging: no use trying more names
        boolean refused;        // answered here, but not in the WebView
        String base, trouble, error;

        Search(String place, Set<String> avoid) { this.place = place; this.avoid = avoid; }

        /** Ask one way. True when the looking is over: it answered, or Asgard
         *  did and the app behind it isn't running. */
        boolean stop(String b) {
            if (!asked.add(b)) return false;
            if (avoid.contains(b)) { refused = true; return false; }
            HttpURLConnection h = null;
            List<InetAddress> at = null;
            try {
                at = isAddress(host(b)) ? Arrays.asList(ip(host(b))) : lookUp(host(b));
                if (silent.containsAll(at)) return false;   // the same machine by another name
                h = (HttpURLConnection) new URL(b).openConnection();
                h.setConnectTimeout(ANSWER_MS);
                h.setReadTimeout(ANSWER_MS);
                h.setInstanceFollowRedirects(false);
                int status = h.getResponseCode();
                if (status >= 500) trouble = place + " answered, but the app isn't running (" + status + ").";
                else base = b;
                return true;
            } catch (UnknownHostException e) {
                return false;
            } catch (SocketTimeoutException | java.net.SocketException e) {
                if (at != null) silent.addAll(at);
                return false;
            } catch (IOException | RuntimeException e) {
                // RuntimeException: a phone that lets you take an app's network
                // permission away says so with a SecurityException
                error = String.valueOf(e.getMessage());
                return false;
            } finally {
                if (h != null) h.disconnect();
            }
        }

        private List<InetAddress> lookUp(String name) throws IOException {
            if (mute) throw new UnknownHostException(name);
            Future<InetAddress[]> f = lookups.submit(() -> InetAddress.getAllByName(name));
            try {
                List<InetAddress> at = Arrays.asList(f.get(LOOKUP_MS, TimeUnit.MILLISECONDS));
                known = true;
                return at;
            } catch (TimeoutException e) {
                mute = true;
                throw new UnknownHostException(name);
            } catch (ExecutionException e) {
                if (e.getCause() instanceof IOException) throw (IOException) e.getCause();
                throw new IllegalStateException(e.getCause());
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();     // the app is closing
                throw new UnknownHostException(name);
            }
        }

        Way done(Context c, String url, Net net) {
            if (base == null) return new Way(null, trouble, net.facts());
            // The plain address needs no remembering.
            if (base.equals(url)) prefs(c).edit().remove("base").apply();
            else prefs(c).edit().putString("base", base).apply();
            return new Way(base, null, null);
        }
    }

    static String facts(Context c) {
        return new Net(c).facts();
    }

    private static String why(Properties cfg, Net net, Search s) {
        String host = host(url(cfg));
        if (s.refused) return s.place + " answered, but its page wouldn't open.";
        if (net.blocked) {
            return "Android is keeping this app off the internet. In Settings, Apps, " + s.place
                + ", allow it mobile data and Wi-Fi.";
        }
        if (!net.any) return "Your phone isn't connected to the internet.";
        if (!net.vpn) {
            if (net.vpnElsewhere) {
                // Its list works either way round, and rock's is an Include one
                // with only this app in it (2026-12-25).
                return "Tailscale is on, but not for this app. In Tailscale, tap your picture, then App-based "
                    + "split tunneling. If it includes apps, tick " + s.place + ". If it excludes them, untick it.";
            }
            return "Tailscale is off, or still connecting.";
        }
        if (s.known) return "Tailscale is on, but nothing answered at " + host + ".";
        if (net.privateDns != null) {
            return "Tailscale is on, but Android's Private DNS (" + net.privateDns + ") hides its names. "
                + "In Settings, set Private DNS to Automatic.";
        }
        if (s.error != null) return s.error;
        return "Tailscale is on, but this app can't find " + host + " through it.";
    }

    /** What Android says about the connection this app gets. Not always the
     *  phone's: Tailscale can leave an app out, and Android can block one. */
    private static final class Net {
        boolean any, blocked, vpn, vpnElsewhere;
        final List<InetAddress> dns = new ArrayList<>();
        final List<String> domains = new ArrayList<>();
        String privateDns;      // the provider it is set to, if it is

        @SuppressWarnings("deprecation") // no other call says "blocked", or lists a VPN that isn't ours, there and then
        Net(Context c) {
            ConnectivityManager cm = c.getSystemService(ConnectivityManager.class);
            try {
                Network n = cm.getActiveNetwork();
                android.net.NetworkInfo i = cm.getActiveNetworkInfo();
                blocked = i != null && i.getDetailedState() == android.net.NetworkInfo.DetailedState.BLOCKED;
                any = n != null;
                vpn = isVpn(cm, n);
                for (Network o : cm.getAllNetworks()) if (isVpn(cm, o)) vpnElsewhere = true;
                LinkProperties lp = n == null ? null : cm.getLinkProperties(n);
                if (lp == null) return;
                dns.addAll(lp.getDnsServers());
                if (lp.getDomains() != null) {
                    for (String d : lp.getDomains().split("[ ,]+")) if (!d.isEmpty()) domains.add(d);
                }
                if (Build.VERSION.SDK_INT >= 28) privateDns = lp.getPrivateDnsServerName();
            } catch (RuntimeException e) {
                // a phone that won't say: go by what answers
            }
        }

        private static boolean isVpn(ConnectivityManager cm, Network n) {
            NetworkCapabilities nc = n == null ? null : cm.getNetworkCapabilities(n);
            return nc != null && nc.hasTransport(NetworkCapabilities.TRANSPORT_VPN);
        }

        String facts() {
            StringBuilder s = new StringBuilder("Tailscale for this app: ");
            s.append(vpn ? "on" : vpnElsewhere ? "left out" : "off");
            if (blocked) s.append(" · blocked by Android");
            else if (!any) s.append(" · no connection");
            s.append(" · DNS:");
            if (dns.isEmpty()) s.append(" none");
            for (InetAddress a : dns) s.append(' ').append(a.getHostAddress());
            s.append(" · Private DNS: ").append(privateDns == null ? "not set" : privateDns);
            return s.toString();
        }
    }

    // ── small parts ──────────────────────────────────────────────────────────

    static String host(String url) {
        return String.valueOf(Uri.parse(url).getHost());
    }

    /** The same address at another host. */
    private static String at(String url, String host) {
        return Uri.parse(url).buildUpon().encodedAuthority(host + ":" + port(Uri.parse(url))).build().toString();
    }

    static int port(Uri u) {
        int p = u.getPort();
        return p != -1 ? p : "https".equalsIgnoreCase(u.getScheme()) ? 443 : 80;
    }

    private static boolean isAddress(String host) {
        return host.matches("[0-9.]+");
    }

    private static InetAddress ip(String a) {
        try {
            return InetAddress.getByName(a);    // digits: nothing is looked up
        } catch (UnknownHostException e) {
            throw new IllegalArgumentException(a, e);
        }
    }
}
