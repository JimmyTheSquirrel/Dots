# The phone apps — Asgard and MarsBar as real Android apps

**Source:** `Resources/Phone-App/` — `Main.java` (the app), `Notify.java` + `Boot.java` (message
notifications), `AndroidManifest.xml`, `res/` (theme, adaptive icon, the notification icon),
`offline.html`, `icon-fg.py`, `signing-cert.pem`
**Build:** `Modules/Server/_phone-app.nix` (javac → d8 → aapt2 → zipalign; no Gradle, no AndroidX)
**Sign + serve:** `Modules/Server/phone-apps.nix` — unit `phone-apps` on Asgard signs each into
`/var/lib/phone-apps/<name>.apk`; `asgard-app.nix` and `marsbar.nix` declare their app
(`my.phoneApps.<name>`) and serve it as `/<name>.apk`
**Key:** `Secrets/phone-apps.yaml` → `signing-key` (sops); the certificate is public
**Built:** 2026-12-10 — rock: "can we make actual apps so I can download this on my phone and
her phone and it's not just a web link … one for each"
**Status:** ⚠ **not yet installed on a phone.** Built, signed and verified here (`aapt2 dump
badging`, `apksigner verify`), the download and the Settings card tested in Chromium; the app
itself has never run on Android — this session had no emulator (no KVM).
**Version 1.1 (code 2, 2026-12-11):** message notifications. A foreground service holds the
messages stream open and posts what the other person sends, with Reply and ❤️ on the
notification. Untested on a phone too. The whole design is in `Claude/messages.md` → *Phone
notifications*.
**Version 1.2 (code 3, 2026-12-11):** an **I love you** button on the notification beside ❤️
and Reply (the page's drag left sends the same), and the `VIBRATE` permission for the little
buzz when the messages ring opens and picks (a WebView ignores `navigator.vibrate` without it).
**Version 1.3 (code 4, 2026-12-11):** **no status bar** (rock: "make sure the app doesn't show
our top bars from our phones … all the 5g and everything"). The page runs up to the top edge,
under the camera, and keeps its own top bar clear of it (*No status bar*, below).
**Version 1.4 (code 5, 2026-12-16):** the *Ready for messages* notification **hides** (Kit-Kat
found it permanent). A tap on it opens the switch that turns it off, the message box offers
**Hide it**, and a swipe now stays gone because it is no longer re-posted on every open.
`Claude/messages.md` → *Phone notifications*.

| App | For | Package id | Opens | Download |
|---|---|---|---|---|
| **Asgard** | rock | `home.asgard.app` | `http://asgard:8888/` | `http://asgard:8888/asgard.apk` |
| **MarsBar** | Kit-Kat | `home.asgard.marsbar` | `http://marsbar:1111/` | `http://marsbar:1111/marsbar.apk` |

Each is a full-screen WebView on its dashboard's own address: its own icon and name in the
launcher and recents, no address bar, no tabs. **The pages still come live from Asgard**, so a
deploy reaches both phones with no new APK — the APK changes only when `Resources/Phone-App`
does. Her app is downloaded from her own dashboard, so her ACL grant (`marsbar:1111`) needs
nothing new.

## Putting it on a phone

1. On the phone, open the dashboard in Chrome → the cog → **Asgard as an app** / **MarsBar as
   an app** → **Download**. (The card shows only in an Android browser.)
2. Open the download. Android asks to **allow Chrome to install apps** once; then *Install*.
   Play Protect may warn about an app it hasn't seen — *Install anyway* (or *More details →
   Install anyway*). That is every sideloaded app; it is not a fault.
3. The app keeps **its own settings** (its own WebView storage, not Chrome's), so pick the
   picture / colours again inside it. The home-screen shortcut from the browser can go.

**Updates:** bump `code` (and `version`) in `_phone-app.nix` with any change to
`Resources/Phone-App`, deploy, and each app's Settings shows **A new version of the app** —
it compares the installed build (the app ends its user agent with `AsgardPhoneApp/<code>`)
with `phoneApp.code` in `config.json`. Download, tap the notification, *Update*; settings stay.

## What the app does (Main.java)

- **One WebView**, JavaScript and localStorage on, user agent + ` AsgardPhoneApp/<code>`.
- **Links off its own host and port open in the phone's browser** (Jellyfin, Seerr, Shelfarr,
  SABnzbd, ttyd…) — `shouldOverrideUrlLoading`, with multiple windows off so `target=_blank`
  comes through there too. `intent:`/`javascript:`/`file:`/`content:` links are dropped.
- **Downloads** (the Minecraft mods zip, a CSV, a new copy of itself) go to *Downloads*
  through `DownloadManager` with a notification; below Android 10 they go to the browser.
  `blob:` downloads can't be handed on — nothing in either app makes one today.
- **No status bar** (1.3, Android 11+; older phones keep it, in the page's colour). It is
  hidden with `WindowInsetsController` and comes back for a moment on a swipe down from the
  top (`BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE`), so the notification shade is two swipes;
  `onWindowFocusChanged` hides it again after a dialog or another app. The window goes into
  the cutout always (`LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS`; Android 11–14 would otherwise
  leave a black strip where the bar was), and the root is **not** padded at the top for it:
  the WebView runs under the camera, so the picture and the rain reach the top edge, and the
  page keeps its top bar clear by itself. The app tells it how far, in CSS px, as
  **`--app-top`**: the page's head script reads `AsgardPhone.insetTop()` before the first
  paint, and the app sets the variable again (`evaluateJavascript`) whenever the insets change
  and on each page commit. Both apps' `app.css` make `--top` the larger of that and
  `env(safe-area-inset-top)` (`cards.css`'s top toast uses `--top` too), so a browser tab,
  and an older app, are unchanged. Where the bar can't hide (split screen), it pads the root
  and the page has only what the bar doesn't already cover to clear.
- **The navigation bar takes the page's colour.** Edge to edge on Android 11+: the root view is
  padded by the navigation bar, the cutout's sides and the keyboard (so a text box is never
  under the keyboard), and its background shows through the transparent bar. After each page load it runs a small
  hook that reports `meta[name=theme-color]` — which both apps update when a theme is picked —
  and watches it, through the one bridge (`window.AsgardPhone.themeColor`).
- **The offline screen** (`offline.html`, in the APK): when the page can't load — Tailscale
  off (*can't find asgard*), Asgard down (*nothing answered*), the app not running (a 5xx from
  serve), or nothing drawn after 25 s — it shows *Can't reach Asgard/MarsBar*, why, **Try
  again**, and **Open Tailscale** when it is installed. It **keeps trying by itself**: every
  8 s, on returning to the app, and the moment a network appears (Tailscale coming up is a new
  network). Retries are a quiet HTTP probe first, so the page is only loaded once it answers
  and the screen doesn't flicker. Back from it leaves the app; once the page is back the
  offline screen is cleared from Back.
- **"Connecting to …"** shows only on a first launch that takes over 1.2 s.
- A crashed or reclaimed page renderer restarts the activity instead of crashing the app.
- Back walks the page's own history, then leaves.
- No clipboard bridge: the requests list's Copy uses its `execCommand` fallback (the pages are
  http, so not a secure context), which WebView supports inside a tap.
- **Message notifications** (`Notify.java`, 1.1). On the first open of an app with a `who` it
  asks for notification permission (Android 13+) and starts the listener. Each resume re-syncs
  it, marks the app *on screen* (no notifications while it is) and clears the message
  notification. A tap on one arrives as an intent with `EXTRA_CHAT`: `onCreate` or
  `onNewIntent`, then once the page has loaded it runs `AsgardMessages.open()` (the box opens
  on the last two days, unless unread ones are already popping up).
  - The bridge also answers the page's message box (tap the button): `notifyState()` (JSON `{able, on, allowed,
    unrestricted}`), `setNotify(on)`, `allowNotify()` (Android's question, or its settings once
    it won't ask) and `allowBackground()` (the *Unrestricted* dialog).
  - `Boot.java` starts the listener after a restart or an update.
  - Permissions: `POST_NOTIFICATIONS`, `FOREGROUND_SERVICE(_SPECIAL_USE)`,
    `RECEIVE_BOOT_COMPLETED`, `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, and (1.2) `VIBRATE`. Service type
    `specialUse` with its `PROPERTY_SPECIAL_USE_FGS_SUBTYPE`.
  - The notification icon is found **by name** (`getIdentifier("ic_note", "drawable", …)`):
    there is no `R` class, since the dex is shared by both package ids.

**Cleartext:** `usesCleartextTraffic="true"` — the dashboards are http on the tailnet (HTTPS on
marsbar was tried and reverted, `Claude/marsbar.md`), and WebView reads only that app-wide
switch, not per-host rules.

⚠ **MagicDNS is load-bearing here too**: the app opens `asgard` / `marsbar` by name, and
marsbar's serve routes on the Host header. With *Use Tailscale DNS* off the app shows *can't
find marsbar* — which is at least an honest answer.

## The build

`_phone-app.nix`, inside the Nix sandbox, nothing fetched but the SDK:

1. `javac -source 8 -target 8 -bootclasspath android.jar:core-lambda-stubs.jar` on every
   `*.java` — the stubs because android.jar has no `LambdaMetafactory`; `-Xlint:all -Werror`,
   so a **deprecated call fails the build** (and so does an `androidx`-only method:
   `Notification.Builder.setSilent` is NotificationCompat's, not the framework's). Then
   `d8 --min-api 26` → one `classes.dex` (39 KB), shared by both apps.
2. Per app: the manifest and theme with the id, label and colour filled in; `assets/` holds
   `app.properties` (url, place, bg, accent, who, them, call, code; read as UTF-8), `offline.html` (place, hint,
   colours), `icon.svg`.
3. The **adaptive icon**: `icon-fg.py` draws the app's `icon.svg` 77 dp wide in the middle of
   the 108 dp layer (a launcher's mask shows about the middle 72 dp, so the icon's own square
   edge never shows), rendered per density by `rsvg-convert`; the background layer is the
   page colour.
4. `aapt2 compile` + `link` (min SDK 26 = Android 8, target 35 = Android 15), the dex zipped
   in with a fixed date, `zipalign -p 4`.

The APKs are ~80–100 KB and reference no store path — the SDK never reaches Asgard.

⚠ **The Android SDK is unfree and its licence is accepted in `_phone-app.nix`**
(`androidenv.override { licenseAccepted = true; }`). It is fetched from **dl.google.com** on the
machine that builds — Sisyphus, on a deploy. In a cloud session that host is blocked by default;
the **Dots** cloud environment (made 2026-12-10) allows it.

## Signing

Android installs an **update** only if it is signed by the **same key** as the installed app,
so the key must be stable — and secret, so nobody else can make an "update". A Nix build can't
read a secret, so the signing happens on Asgard:

- `phone-apps.service` (oneshot, `RemainAfterExit`, root, sandboxed, no network) gets the key
  as a systemd credential, signs each APK with **v2 + v3** (`apksigner` from nixpkgs — the free
  one, not the SDK's), verifies it, and writes `/var/lib/phone-apps/<name>.apk` (0644, dir
  0755 — not DynamicUser, whose StateDirectory would sit under the 0700 `/var/lib/private` the
  dashboards can't read). It re-signs only when the unsigned build changed (`<name>.apk.from`),
  and removes an app taken off the list. The unit's script names every APK, so a new build
  changes the unit and a switch runs it again.
- The dashboards serve it through a symlink in their file tree (`asgard.apk →
  /var/lib/phone-apps/asgard.apk`) — a 404 until the unit has run once. `asgard-app.py` sends
  `.apk` as `application/vnd.android.package-archive`, which is what makes a phone offer to
  install it.
- **Key:** RSA 4096, self-signed, `CN=Asgard phone apps`, valid to 2126. The private key is
  base64 PKCS#8 DER in `Secrets/phone-apps.yaml` (recipients as `secrets.yaml`: the PC key,
  which Asgard also uses, and the Apollo backup). The certificate is
  `Resources/Phone-App/signing-cert.pem`, SHA-256
  `7f:ea:62:b8:5a:f7:f2:d4:fa:99:ec:08:a8:2d:aa:64:a5:73:c9:15:ce:a5:cb:8f:af:c2:3c:e7:e0:b7:26:bd`.
  It was generated in a cloud session on 2026-12-10 and encrypted straight away; the plaintext
  was deleted with that session's scratch files.
- ⛔ **A lost or changed key** means uninstalling both apps (losing their settings) before the
  new one will install. Never rotate it for tidiness.

## Changing it

- **A change to the pages** (Resources/Asgard-App, Resources/MarsBar-App): nothing to do here.
- **A change to `Resources/Phone-App`:** bump `code` + `version`, deploy, update from Settings.
- **A new app:** set `my.phoneApps.<name>` (fields in `_phone-app.nix` → `build`), add the
  `<name>.apk` symlink and `phoneApp` to that dashboard's `config.json`, and copy `phoneCard()`.
  ⚠ **Never change a package id** — a new id is a new app beside the old one.
- The Java must stay plain Android API (no AndroidX: there is no Gradle to fetch it), and
  Java 8 language level. A new `.java` file in `Resources/Phone-App` is compiled with no change
  to the build.

## Testing it without a phone

```bash
# build both through the real builder (needs dl.google.com)
nix-build -E 'let pkgs = import <nixpkgs> { config.allowUnfree = true; };
  p = import ./Modules/Server/_phone-app.nix { inherit pkgs; inherit (pkgs) lib; };
  in p.build { name = "asgard"; id = "home.asgard.app"; label = "Asgard";
    url = "http://asgard:8888/"; place = "Asgard"; hint = "Check Tailscale is on."; bg = "#0e1719";
    accent = "#a9c7c1"; onAccent = "#14302c"; icon = ./Resources/Asgard-App/icon.svg;
    who = "Rock"; them = "Kit-Kat"; }'
aapt2 dump badging result                       # id, version, SDK levels, label
apksigner sign --key key.pk8 --cert Resources/Phone-App/signing-cert.pem \
  --v1-signing-enabled false --out signed.apk result   # with a throwaway key
apksigner verify --print-certs signed.apk
```

The Settings card: open each dashboard with an Android user agent (card), a desktop one (none),
`… AsgardPhoneApp/<code>` (none) and `… AsgardPhoneApp/<code-1>` (*A new version*). The
offline screen is plain HTML: open `assets/offline.html?why=…&ts=1` from the built APK in a
browser. Checked 2026-12-10 this way, all eight card cases and both downloads.

**On a real phone, check first:** it opens full screen in the right colour; a tab and a theme
change recolour the bars; no status bar (1.3), the picture runs up behind the camera and the
top bar sits just below it, and a swipe down from the top shows the bar for a moment; the keyboard doesn't cover the shopping box; Jellyfin opens in the
browser; Tailscale off → the offline screen, and turning it back on brings the page back by
itself; the requests list's Copy works.

**Then the notifications (1.1):**
- The first open asks to allow notifications. The *Ready for messages from …* notification
  appears and can be hidden through its channel.
- ⚠ On a build before 1.4 (*Hold this to hide it*), *Ready for messages* comes back on every
  app open; that was rock's phone on 2026-12-16. Hold it and switch off *Staying connected*,
  or update to 1.4.
- **1.4:** tapping *Ready for messages* opens one switch; turning it off hides it, and a message
  still notifies. The message box's **Hide it** opens the same page, and its line goes when
  you come back with it off. A swipe (Android 13+) stays gone after reopening the app and
  after tapping Reply on a message.
- A message from the other phone while the app is shut: the notification sounds and shows
  the text. **Reply** sends; **❤️** sends a heart; **I love you** (1.2) sends that; each clears
  it, and the message pops up on the other phone.
- Tapping a notification opens the app and the message pops up by the button, both from cold
  and while the app sits in recents.
- With the app open: no notification, just the page's pop.
- The bell in the message box (tap the bar) turns it off and on.
- Holding the bar (1.2): a tiny buzz as the circle opens and as each part is picked.
- After a restart, a message still arrives without opening the app first.
- Left an hour with the screen off, a message still arrives. If not, set the app's battery to
  *Unrestricted* (the message box's **Allow**) and try again.
- Turn Tailscale off, then on: a message arrives within seconds of it coming back.
