# MarsBar — Kit-Kat's dashboard (an app since 2026-12-10)

**Module:** `Modules/Server/marsbar.nix` · imported by `Hosts/Asgard/system.nix`
**Server:** `Resources/Asgard-App/asgard-app.py` — **rock's app's server, the same file** · unit
`marsbar-app` · `127.0.0.1:8890` (loopback only)
**Page:** `Resources/MarsBar-App/` — `index.html`, `app.js`, `app.css`, `garden/` (a sky, a
frame and a blossom per colour), `icon.svg`, `manifest.webmanifest`
**Shared with rock's app, loaded unchanged:** `Resources/Glance/{dash.js,lights.js,eclipse.js,
shopping.js,requests.js,messages.js,cards.css}` + `Resources/Asgard-App/mux.js`; **hers alone:** `net.js`
**Plugs:** `Modules/Server/_plugs.nix` (the one inventory — see Safety)
**URL:** `http://marsbar:1111/` (tailnet only, her own node)
**Built:** 2026-09-19 as a Glance · rebuilt as an app 2026-12-10, after four design rounds with
rock and her notes (*Night garden*, on a claude.ai design canvas)

A phone-first web app for Kit-Kat (added to her home screen; it works in any browser): five
tabs along the bottom (**Home · Lights · Shopping · Eclipse · Requests**) and a cog for
**Settings**, as glass cards over a night garden: a sky, a vine along the top, fireflies and a
butterfly. She is the one in front of the TV when it locks up, so the **whole** Eclipse panel is
here, the same as rock's.

> ⚠ **Not yet seen on Asgard (2026-12-10).** It was tested against stand-in backends (below),
> and the module was evaluated and built on its own against nixos-26.05; the whole flake could
> not be evaluated in that session (its GitHub inputs were unreachable). The first deploy is the
> first real run: check the five tabs on her phone.

---

## The tabs

| Tab | What is on it | Drawn by |
|---|---|---|
| **Home** | the day, then time · date, in handwriting (always Dancing Script); **Lights** (her picks, **Edit**, **All off**; tap a group to open its lamps, a bulb to open its colours); **On the TV** (poster, progress, time left, a link to Eclipse); **Watch** (Jellyfin, Jellyseerr, Shelfarr) | `app.js` |
| **Lights** | **Lounge room** (the group switch, then each of its lights), **Bedroom** (one switch for both lamps, then kit-kat's and rock's), **Colour and brightness** (lamp picker, nine swatches, brightness, *Mix your own*) | `app.js` against `lights.js` |
| **Shopping** | the shared list, pantry and recipes | `shopping.js` (`data-who="Kit-Kat"`) |
| **Eclipse** | `ec-main · ec-tv · ec-wolf · ec-ctl · ec-net · ec-log`, then **Asgard's network** (read-only) | `eclipse.js`, `net.js` |
| **Requests** | her list of changes for rock | `requests.js` (`data-who="Kit-Kat"`) |
| **Messages** (a bar in the **top bar**, on every tab; 2026-12-16, in place of what's on the TV) | little messages, hearts and emoji to and from rock: hold the bar for the circle in the middle (her design: ✕ on top), tap it for the box; on a narrow phone *MarsBar* in the top bar gives way so its name fits whole (`.topbar.ms-tight`, `Claude/messages.md`) | `messages.js` (`data-who="Kit-Kat"`, `data-them="Rock"`, `data-into="tb-msg"`) |
| **Settings** (the cog) | Text size · Headings · Your colours · Home (which lights) · The garden · Clock (12/24 h) · **MarsBar as an app** (in an Android browser only, or inside the app when a newer build is out) · About | `app.js` |

The bar on top: **MarsBar**, the **messages bar** (*My Honey ❤️*), the cog, the clock. The
messages bar took the place of a now-playing chip on 2026-12-16 (rock: the round button was to
go into the top bar, hers as well as his); what's on the TV is Home's *On the TV* card. Tabs are `#home`, `#lights`, …; Settings is
pushed as its own history entry, so *Back* leaves it.

## How it is built

```
her browser ──► marsbar:1111 ──► tailscaled-marsbar (userspace netstack, own node)
                                   ├── /              → 127.0.0.1:8890  marsbar-app
                                   ├── /ha/*          → 127.0.0.1:9556  ha-bridge
                                   ├── /eclipse-api/* → 127.0.0.1:9554  eclipse-control
                                   ├── /net-api/*     → 127.0.0.1:9555  network-panel
                                   ├── /shop-api/*    → 127.0.0.1:9558  shopping-list
                                   ├── /req-api/*     → 127.0.0.1:9561  requests-list
                                   └── /msg-api/*     → 127.0.0.1:9562  messages
```

- **One server for both apps.** `marsbar-app` runs `asgard-app.py` with its own env:
  `APP_PORT=8890`, `APP_HOST=127.0.0.1`, `APP_CLIENTS` loopback only (serve connects from
  127.0.0.1), `APP_DIR` = her files, `APP_PROXY` = her six mounts, and **no `APP_SERVICES`** —
  so `/app-api/services` answers 404 here and the names of Asgard's containers never reach her
  page. ⚠ **A change to `asgard-app.py` is a change to both dashboards.**
- **Taps go down the serve mounts** straight to the backends. **Streams go through the app**:
  `mux.js` (with `data-mounts="/ha /eclipse-api /net-api /shop-api /req-api /msg-api"`) stands in for
  `EventSource`, and the server opens each stream on loopback and carries them all down one
  connection (`/app-api/mux`). A browser keeps six connections to an origin; six
  streams opened one by one would starve her taps.
- **`config.json`** is written by `marsbar.nix` from `_plugs.nix`: `links` (Jellyfin,
  Jellyseerr, Shelfarr), `group`, `lights`, `bulbs`, `presets`, `customChannels`,
  `customName`, `restoreState`, `defaultBrightness`, and `home` (the lights on Home until she
  picks her own). **Lamp names reach the page only from there** — nothing in
  `Resources/MarsBar-App/` names a lamp. Her names come from an optional `her` on a plug or
  bulb in `_plugs.nix`: `{ name; short; home; }` (`home = true` puts it on Home to start with;
  the group's is `name = "Lounge room"`, as both apps label it).
- **The files** are a `linkFarm`: her own, `garden/`, the shared scripts, `mux.js`,
  `config.json`, PNG icons made from `icon.svg`, and `fonts/` (Dancing Script, Quicksand,
  Fraunces from nixpkgs). The fonts are found **by name** in a `runCommand` that fails the
  build if one is missing — the packages don't agree on a folder (Quicksand is under
  `share/fonts/quicksand/` on 26.05, `truetype/` on unstable), and a linkFarm entry to a missing
  file builds fine and serves a 404. The server sends everything with an ETag and `no-cache`,
  so a deploy reaches her phone at once.
- **Every URL in the page is relative.**

### The shared scripts

Each takes its API from `data-api` on its script tag (`ha`, `eclipse-api`, `net-api`,
`shop-api`, `req-api`); `app.js` adds them with `loadScript()`. `cards.css` is written against
`--ag-*` tokens and `app.css` maps every one of them onto her colours (`--ag-alt` is `--ter`).
**A change to a shared script shows on both dashboards**: check rock's app too.

- ⚠ **The Lights tab is the same set of controls as rock's House tab**, against the one
  `data-ha-*` contract in `lights.js` (`Resources/MarsBar-App/app.js` → `buildLights`,
  `Resources/Asgard-App/app.js` → `buildHouse`). Add a control to one, add it to the other.
- ⚠ **The Eclipse cards are listed twice, by design**: `Resources/MarsBar-App/index.html` and
  `Resources/Asgard-App/index.html` (their `#ec-*` cards). A new card goes in BOTH, plus the
  `D.ready` selector and the `.ags-skel` height list in `cards.css`, or one dashboard gets a
  collapsing card. That is how the two drifted before `2a831da`.
- `net.js` is loaded with `data-readonly`: no **Run now** for her (a speed test pauses SABnzbd).
- `lights.js` sets `<html data-ha-link>`; while it reads `reconnecting` or `offline` her
  switches go grey, so stale lights never look sure of themselves.

### The look — *Night garden*

- **Seven pictures beside the gardens** (2026-12-27, rock: get hers "a bit closer" to his app):
  Aurora, Meadow, Sunset, Starry, Jellyfish, Snow and Clouds, the same files as rock's
  (`Resources/Asgard-App/walls`, linked whole; *Meadow* is his *Lavender*, a name her garden
  already had). ⚠ **Changing or removing a picture there changes hers.** Each still has her vine
  and blossom in its colours. Settings shows them all as tiles like his, *Gardens* then
  *Pictures*, with his **Glass** slider under them (`--glass`; 55% is the look from before it). Her default is still the Lavender garden. No rain on the glass: that is his.
- **Five gardens** (Settings → Your colours): **Lavender** (hers,
  `#ca99f5` with the vine's green — the default), **Cherry blossom**, **Cotton candy**,
  **Lagoon**, **Moonlight**. *Cotton candy* (`#ffadd2` + `#9fd0ff`, pink and sky blue) came
  back from her old colour picker on 2026-12-16 (her request: *"bring back the pink and blue
  colour scheme from the previous MarsBar"*). Its pictures are Cherry blossom's with the
  leaves and vines turned sky blue and the stars blue-white: every garden is the same drawing
  recoloured, leaves in the `--ter` hue and blossoms in the `--pri` hue, so a new one is a
  colour swap of an existing set (don't hand-draw one) plus a `.g-<name>` block and a `THEMES`
  entry in `app.js`. A pick is one class on `<html>` (`g-lavender` …) setting `--h` (the hue
  everything else is derived from), `--pri`, `--sec`, `--ter`, `--ok`, and its three pictures
  in `garden/`. ⚠ **A new colour in `app.css` is written against those**, never a literal —
  except a lamp swatch, which shows what the lamp will look like.
- **Headings** (Settings → Headings): Plain (the default — she didn't like a heading font on
  every card), Rounded (Quicksand), Serif (Fraunces), Handwritten (Dancing Script). Home's date
  stays handwritten whichever she picks.
- **Her own photo** (Settings → Your colours → *Your photo*, 2026-12-27): kept on her phone only, in
  `localStorage["marsbar-photo"]` as a JPEG no taller than 2000 px, never sent to Asgard; clearing
  the app's data loses it. It **borrows a theme's colours, vine and blossom** (`tint`: the nearest
  to the photo's main colour) until its own colours have been read (next point), a bright photo is dimmed (`photoDim`), and
  *Position* slides it. Picking a garden or picture keeps the photo for later; *Remove* deletes
  it. ⚠ In the phone app it needs **1.6** (`Claude/phone-apps.md`), and says so on an older one.
- **Colours, apart from the background** (Settings → Your colours → *Colours*, 2026-12-28, rock's
  ask; `P.col`): match the background (the default, and what picking a background goes back to), any
  theme's, twelve more (`COLOURS` in `app.js`: a line each, nothing to draw), or **From a picture**
  (the dropper): the background she has on or any picture from her phone, where she taps a spot for
  *Main*, *Second* and *Leaves*. A new background photo has its colours taken at once. Colours that
  aren't a theme's have no pictures of their own: `recolour()` turns the Lavender vine and blossom
  into them on the phone, by hue (petals, leaves), and leaves gold, bark and near-greys alone.
  `bright()` keeps the text colours light enough to read whatever she picks. `P.look` is what
  `index.html` puts up before the first paint.
- **The vine** (Settings → The garden → *Vine*, 2026-12-28): Classic (each theme's `frame-`),
  Wisteria, Roses, Moonflower, Blossom, Bells, or None. The fancy ones are drawn by
  **`vines.py`** as `marsbar.nix` builds, in every theme's colours, so they aren't in the repo. A new
  one is a function there in `STYLES`, plus a line in `VINES` in `app.js`. ⚠ rock turned down the
  first drafts as *"repetitive and not at all natural"*: uneven gaps, flowers seen from different
  sides, fullest in the top right corner and thinning out from there.
- **Text size** (Settings → Text size, 2026-12-27, rock's ask): Small, Normal, Large, Largest,
  which is the root's font size (`html[data-text]`: 9, 10, 11.5, 13 px), so everything in rem
  grows, the shared cards too. Her phone is 360 px wide, and at Largest that is about 277 px
  worth of Normal: the `[data-text="xl"]` block in `app.css` is what gives way (swatches in two
  rows, themes two across, names wrapping instead of cut, the messages bar as its icon).
  ⚠ **Look at a new card at Largest and 360 px.** Rock's app has three sizes of its own.
- **The garden:** the sky (fixed, behind everything), the frame (the vine along the top; it
  sways, with a *Breeze* switch), fireflies and a butterfly — each its own switch in Settings → The garden. Reduced
  motion stills them all. They sit in `.air`, `pointer-events: none`.
- Her settings live in `localStorage["marsbar-app"]`, **per phone**; a small script in
  `index.html` sets the classes before the first paint, and the address bar's colour follows.

### Home's lights

- **Edit** opens a sheet listing the group, every light and both bulbs; what she ticks is on
  Home (kept in her settings) — so the Christmas lights can go on Home for December and come
  off after. Until she has picked, Home shows `config.json`'s `home` (`her.home`).
- **All off** (Home and Lights) switches off everything on her Lights tab that is on, bulbs
  included. The group switch turns the three lounge lights on or off together; the bedroom
  bulbs are **not** in that group, deliberately — that tap must not light the bedroom at 11pm.
- **On the TV** has **Pause/Play** (2026-12-27): `tv-pause` and `tv-play` in eclipse-control, two
  verbs rather than a toggle, so a tap on a page that is behind can't do the opposite. The server
  looks at Jellyfin first, sends Kodi its toggle, then waits for Jellyfin to see the change; if it
  doesn't within a few seconds the card says *The TV didn't answer*.
- **On the TV** reads eclipse-control's `tv` event; the poster comes from Jellyfin
  (`links.jellyfin`, in her grant).

## Her phone app

MarsBar is also an **Android app** (`home.asgard.marsbar`): this page in its own full-screen
window with her blossom as the icon, downloaded from her own dashboard
(`marsbar:1111/marsbar.apk`, so her grant needs nothing new) through Settings → *MarsBar as an
app*. It loads the page live, keeps its own settings, and shows a *Can't reach MarsBar* screen
that keeps retrying when Tailscale is off. Everything about it — the build, the signing on
Asgard, updates — is in `Claude/phone-apps.md`.

⚠ **Settings can paint before `config.json` has arrived** (a reload on `#settings`, which is
how the app or a browser comes back to it): anything Settings calls must cope with `CFG` being
null. `homeChoices()`/`homePicks()` once didn't, and the throw stopped the whole page before it
asked for the config — a blank app (fixed 2026-12-10, found testing the phone app's card).

## Left out, on purpose (for now)

- **Her old colour picker and the fun themes** — eighteen two-tones and *Your own*, **Cats**,
  Snow, Sakura, Starry night, Spooky, Ocean, and the living crowns (`theme.js`, `cats.*`,
  `fx.*`, `garden.js`, all deleted). The gardens are the colour choice now (Cotton candy came
  back as one). They are in
  git history (*Retired: the Glance*, below) if she misses one.
- **Notifications** — as on rock's app, a page can't send them without a push service. For
  messages, the phone app could hold the stream itself (`Claude/messages.md` → *Phone
  notifications*).

---

## Shopping and Requests

**Shopping** is the list she shares with rock — ONE card with three tabs across its top (**List ·
Pantry · Recipes**; swipe between them, editors open as sheets), the SAME card as his (`shopping.js`
through her `/shop-api` mount), so a tick on either is on the other at once. `Claude/shopping.md`.

**Requests** (its own tab since the app; it was at the foot of her Home column): she writes down
what she would like changed or fixed, one thing per entry. The same list as rock's (`requests.js`
through `/req-api`), where he copies them into a Claude Code session and takes them off. Tap an
entry to change its words, × to take it off (Undo). `Claude/requests.md`.

**Messages** (2026-12-11, her request; made fleeting the same day, rock: the chat was *"too
formal"*): a bar in the top bar on every tab (her round button bottom-left moved up there on
2026-12-16, like rock's). **Hold it**: a circle opens in the middle of the screen (her design,
2026-12-16, and rock's too), ✕ on top, *I love you* left, *Boop!* right, ❤️ at the bottom;
slide onto one and let go, or let go and tap one (✕ or anywhere else closes). **Tap it** for
the last two days and to type one. What rock sends pops up under the bar for a few seconds and
floats away, hearts floating up for a heart, the bar wobbling for a boop. Two days is all the history there is.
With the app shut, the phone app puts it in her notifications.
The same as his (`messages.js` through `/msg-api`). `Claude/messages.md`.

## Shelfarr on her dashboard (added 2026-11-14)

A **Shelfarr** link (`asgard:5056`) sits beside Jellyfin and Jellyseerr in Home's **Watch** card —
the Jellyseerr-for-books, so she can request a title and have it land in Audiobookshelf.

⚠️⚠️ **Adding the row is NOT what grants access.** Her reachability is a Tailscale **ACL grant**,
which does not live in this repo. Jellyfin (`:8096`) and Jellyseerr (`:5055`) are in her grant;
**`:5056` has to be added in the Tailscale admin console**, and the ACL's `tests` block updated
to match. Until that happens the link dead-ends, with nothing anywhere in
the config to explain why — the config is complete and the gate is elsewhere.

⚠️ **She also needs her own Shelfarr account.** `books-setup.service` writes `Setting` rows only
and never creates a `User`, so accounts are made by hand at `http://asgard:5056/session/new`.
See `Claude/server-info.md` → *The Shelfarr login is not declarative*.

⚠️ **`auto_approve_requests` is `false`.** Upstream only auto-searches on creation for
`immediate_search_enabled || (!user_admin? && auto_approve_requests?)` — so a **non-admin**
account like hers will have requests **park awaiting approval**. Either give her an admin role,
or set `auto_approve_requests` to true in `books-setup.service`. Otherwise her requests sit there
silently and look identical to every other "stuck on pending" fault.


## Music on her dashboard (added 2026-12-30)

**Music** in the same card opens **Aurral** (`asgard:3001`), with her own login, `kitkat` (`Claude/music.md`).
In the phone app (1.7) everything in this card opens inside MarsBar, with **← MarsBar** on top.
⚠️ As with Shelfarr the button isn't the gate: **`tcp:3001` has to be in her grant**.

## Why a second tailnet node, not a page or a path on Asgard

(This is why `marsbar` shows up in the tailnet as a device of its own.)

- **Isolation.** Tailscale ACLs filter by *machine and port* — they cannot see a URL
  path. Neither app has logins. So a page or path on `asgard:8888`
  (`asgard:8888/her`) would need her granted `asgard:8888`, and then all of rock's dashboard
  — the power relays, the Minecraft console, all of it — is one URL edit away. A separate node lets her
  grant be `marsbar:1111` (+ Jellyfin, Jellyseerr, Shelfarr and the music): she cannot open a single
  other Asgard port, and the ACL's `tests` block asserts that on every policy edit.
- **The name.** MagicDNS names come from **machines**, not services, so a URL like
  `marsbar:1111` needs a machine called `marsbar`.
- **Everything she uses is proxied onto her origin** by that node's `tailscale serve`
  (`/ha`, `/eclipse-api`, `/net-api`, `/shop-api`, `/req-api` below), so her browser never
  talks to an Asgard port at all — the Eclipse, network, shopping and requests cards work for
  her without any grant on :9554 / :9555 / :9558 / :9561.

(A port-only grant like `asgard:1111` would also isolate her, but needs the same
per-API grants or proxying, shows her Asgard in her device list, and loses the name.)

**Units:** `marsbar-app`, `tailscaled-marsbar`, `marsbar-tailscale-up` (which waits for both,
then sets the serve mounts).

---

## Traps (all of these cost real time)

### `--statedir`, not `--state`

With only `--state=<file>` tailscaled has no var root to store TLS certs in:
`tailscale cert` fails `500 no TailscaleVarRoot` and every HTTPS handshake dies
`tlsv1 alert internal error`. Node identity survives the switch because tailscaled
looks for `tailscaled.state` *inside* the statedir, which is where it already was.

### `--accept-dns=false` is load-bearing

Without it the second daemon fights the host's primary tailscaled over
`/etc/resolv.conf` and can break DNS for every service on Asgard. `--port=0`
likewise, so its WireGuard port cannot collide with 41641.

### ⚠ Her phone cannot run `--accept-dns=false` either — for a different reason

Not the trap above (that one is the *marsbar daemon* on Asgard). This one is the
**phones**. `tailscale serve` routes on the **Host header**, not the address:

```
curl http://100.103.109.4:1111/                           → 404
curl -H 'Host: marsbar:1111' http://100.103.109.4:1111/    → 200
```

`serve status` keys the handler as `marsbar:1111` and `marsbar.<tailnet>.ts.net:1111`
only — no IP-keyed handler, no wildcard — and `marsbar-app` binds **127.0.0.1:8890**
inside a `--tun=userspace-networking` daemon, so nothing can bind that node's tailnet IP.
Serve is the only ingress, which makes **MagicDNS load-bearing for the dashboard**.

That matters because turning off *Use Tailscale DNS* is the standard fix for an Android
phone losing DNS across a network handover — the live issue in
`Claude/next-up-notes.md` → *Opened 2026-11-11*. Applying it to her phone silently kills the dashboard.

The FQDN does not rescue it: `marsbar.<tailnet>.ts.net` was **NXDOMAIN in public DNS**
when checked against 8.8.8.8 on 2026-11-11 (so were `sisyphus` and `asgard`), i.e. the
tailnet HTTPS setting is off. Enabling it is *expected* to publish public A records so the
FQDN resolves without MagicDNS — **unverified**; re-run `host marsbar.<tailnet>.ts.net
8.8.8.8` after toggling instead of assuming. That is a separate question from the
Certificate Transparency note in *HTTPS was tried and reverted* below (certs vs A records)
— and read that section first regardless: HTTPS on this node has broken Brave before.

### ⚠ A serve mount hides whatever the app has at that path

When this was a Glance, the Eclipse API was mounted at `/eclipse` while a Glance page
also had slug `eclipse`. **Serve won**: `marsbar:1111/eclipse` returned the raw (green, unthemed)
control panel instead of her dashboard page — and that panel, loaded without its
trailing slash, resolved its relative `fetch('status')` to `/status` and reported
"cannot reach eclipse-control". Two bugs from one name clash.

The app's views are `#hash`es, so a page can't clash any more — but its files can: a
mount named like one of them (`/garden`, `/fonts`, `/config.json`) would hide it. Keep new
API mounts on an **`-api` suffix** no file will ever take.

Removing a mount needs an explicit `tailscale serve --http=1111 --set-path=/x off`
— serve config is **persisted in node state**, so deleting the Nix lines does not
remove a published endpoint.

### HTTPS was tried and reverted

An HTTPS endpoint (for a secure context, so Chrome would drop the address strip it
pins on PWAs served over HTTP) **broke Brave outright**: Brave upgrades `http://`
to `https://` but **keeps the port**, so `http://marsbar:1111` became
`https://marsbar:1111` — a port with no TLS listener — while Chrome, which does not
upgrade, kept working. Serving TLS on 1111 would not fix it either: the cert is
issued for `marsbar.<tailnet>.ts.net`, so a short-name HTTPS URL fails name
validation. The only working HTTPS URL is the **FQDN on 443 with no port**.

One cert was provisioned before the revert, so `marsbar.<tailnet>.ts.net` is now
permanently in the public Certificate Transparency log. Audit any time with
`crt.sh/?q=%.<tailnet>.ts.net` — only `marsbar` should ever appear. Enabling the
tailnet HTTPS setting publishes **nothing** on its own; only nodes that actually
provision a cert are logged, which is why the phones (whose names contain real
first names) can never leak this way — the Android client has no `tailscale cert`.


## Safety

Her lights (`config.json`), ha-bridge's `ALLOWED` set and the Living Room Lights group are
all generated from **`Modules/Server/_plugs.nix`**, so her switches can never
drift out of the allowlist. A plug marked `light = false` (Asgard's and Eclipse's
relays) is never drawn here and never toggleable anywhere. `ALLOWED` — not this UI
— is what stops `switch.server_power_switch` and `switch.eclipse_switch` being
toggled. Verified through the proxy: `POST /ha/toggle/switch.server_power_switch`
→ **403 `not toggleable`**, relay left `on`.

Four independent layers protect the server relay: the ACL, the bridge allowlist,
the `X-Dash` header (below), and the HA token never leaving the server — it is now
root-only too, not world-readable (`Claude/home-assistant.md`). Even a
misconfigured ACL cannot cut power to Asgard.

**Cross-site POSTs.** ha-bridge (`/toggle/*`), eclipse-control (`/act/*`) and
network-panel (`/run`) refuse a POST without an `X-Dash: 1` header, and answer CORS
only for the dashboard origins in `Modules/Server/_origins.nix` (never `*`). A
custom header forces a CORS preflight, which only those origins pass, so a random
web page open in a tailnet browser can no longer fire them with a one-line
`fetch()`. Same-origin callers (MarsBar via serve, the eclipse panel's own page)
just send the header.

**Her Eclipse controls are rock's, all of them** (`eclipse.js`, shared with his app's Eclipse tab):
Restart Kodi, Sync library, Test link, the Jellyfin LAN/Tailscale switch, Reboot, and
ending a Wolf stream on Sisyphus. The two that interrupt what is on screen (Reboot, the
path switch) and ending a stream need a second tap within 3 s. Ending a stream goes
`her browser → /eclipse-api → eclipse-control → wolf-bridge` — wolf-bridge only answers
Asgard, so she never needs (or gets) anything on Sisyphus. Not hers: the network card's
**Run now** (a speed test pauses SABnzbd — an admin call; `data-readonly` on net.js).

---

## ⚠ Isolation lives in the Tailscale console, NOT this repo

`system-rebuild` cannot recreate it. See `Claude/next-up-notes.md`, item 6.

- Caitlin is a **separate Tailscale user**, `gamerf1169@gmail.com`; device
  `caitlins-s25-1`. Her original phone had been added under the owner's login and
  was deleted — a device under the owner's login bypasses any ACL written for her.
- This tailnet uses the newer **`grants`** syntax (`src`/`dst`/`ip`), not legacy
  `acls`; `ip` is the port field (`["tcp:8096"]`).
- **Never use `autogroup:member` for the admin rule** — she is a member too, so it
  grants her everything and silently defeats the design. The policy uses the literal
  login `JimmyTheSquirrel@github`, because Owner and Admin are distinct roles and it
  was not worth betting admin access on whether Owner counts as `autogroup:admin`.
- Her grant needs `marsbar:1111` **plus `asgard:8096` + `asgard:5055` + `asgard:3001`** (music, 2026-12-30). A dashboard
  *link* is just a URL the browser opens — it does **not** route through marsbar.
- Use a **`tests` block**. Tailscale runs it on every save and refuses to save on
  failure, which keeps the isolation asserted on every future policy edit.


## The Eclipse tab

- **`ec-net` — Eclipse's network** (added 2026-10-09): Wired ⇄ Wi-Fi, search, join with a
  password, forget — every control, same as rock's, since she's the one who'd take
  the box to a friend's. See `Claude/eclipse.md` → *Network · `#ec-net`*.
- **`ec-subs` — Subtitles, its own card under *On the TV*** (2026-12-11, Kit-Kat:
  subtitles aren't a controller thing). The same two rows that used to sit at the
  bottom of the Controllers card — *On by default* and *Subtitles stopped working? →
  Repair* — drawn by `renderSubs()` from the same `ctl` event. Both apps have the card.
- **`ec-ctl` — the Bluetooth manager** (added
  2026-10-05; its network rows moved to `ec-net`, its subtitle rows to `ec-subs`). She gets every control he does — pair, rename, auto-connect, forget, search —
  and `eclipse.js` deliberately has **no** `data-readonly` split (unlike `net.js`, where she
  has no "Run now" because a speed test pauses SABnzbd). **It stays in sync with rock's
  app because nothing is kept in the browser:** device names, a running search and a pair
  in progress all live in eclipse-control and arrive on both pages as `ctl` / `scan` /
  `ctlbusy` events, through her `/eclipse-api` serve path (which forwards every `/ctl/…`
  route — nothing to add there for a new one). See `Claude/eclipse.md` → *Bluetooth*. Things
  worth knowing about it:
  - ⚠️ A controller showing BlueZ `Connected: yes` can still be producing **no input
    at all** — the DualSense here fails to bind its driver with `-5` often enough to
    matter. The card tests for a real input node and flags that state as `stale`
    rather than showing a green dot for a dead pad.
  - ⚠️ **Subtitles are a Jellyfin *user* setting, not a Kodi one**, because the addon
    overwrites Kodi's on every playback. The toggle writes `SubtitleMode` on the
    account Eclipse logs in as — so pressing it from *either* dashboard changes the
    same (her) account.
  - ⚠️⚠️ **The toggle only reaches the screen because the addon is patched**
    (`Resources/Eclipse-Box/patches/patch_subs.py`, 2026-11-21). Unpatched, jellyfin-kodi
    throws away the index the server picked and calls `showSubtitles(False)` ~2 s into
    every play, so *Subtitles on* looks ignored however it is set. **An addon update
    clobbers the patch** — if she reports having to pick subtitles by hand again, re-run
    it before touching anything else. See `Claude/eclipse.md` → *Subtitles never came on
    by themselves*.
  - ✅ **She can put the patch back herself.** In the Subtitles card, under the toggle, *"Subtitles stopped
    working?"* → **Repair** (`/act/subs-fix`): it pipes the repo's `patch_subs.py` to the
    Pi and runs it there, restarting Kodi **only if the patch had actually gone**. Armed
    like *Reboot*, so a mis-tap can't interrupt a film. Idempotent — pressing it when
    nothing is wrong answers *"the fix is already in place"*. This is the answer to "an
    addon update clobbers the patch" above: **tell her to press Repair**, don't SSH.
  - ⛔ **Leave the subtitle language on *No preference*.** Empty is Jellyfin's
    match-anything wildcard; `eng` is *stricter* and turns subtitles off entirely on any
    release whose track carries no language tag.
- ⚠️ When adding a click handler to a new card, widen the `onClick` selector.
  It scopes to specific card ids (`#ec-main [data-act], #ec-ctl [data-act]`, and the
  `#ec-ctl [data-bt-*]` list for the Bluetooth buttons), so a
  button in a card that is not listed renders enabled and is simply never matched —
  presenting exactly like the 2026-09 dead-button bug and taking just as long to find.

## No "live" pills (2026-12-11)

She asked for the green **live** pill on Shopping to go. In her app, every `.ags-live`
(Shopping, Requests, Eclipse, Asgard's network) is hidden unless it says
**reconnecting** — `app.css`: `.ags-live:not(.off) { display: none; }`. So nothing shows
while it works, or while it is first connecting, and the warning still appears when a
stream drops (when a tick might not have reached the other phone). `dash.js` still sets
the pill's class and text as before; rock's app keeps his pills.

## Live lights (no polling)

`Resources/Glance/lights.js` — shared with rock's app — holds one
`EventSource` on `ha-bridge`'s `/events` (here `/ha/events`, through serve). The
bridge keeps an in-memory snapshot from HA's websocket and pushes every change, so a
lamp flipped from her phone, the HA app, an automation or the plug's own button
shows on every open dashboard within a few hundred ms (measured ~2ms bridge →
browser locally). Details in `Claude/home-assistant.md`.

- **Tap** → the tile flips immediately (optimistic, a pulsing knob while
  unconfirmed); the group tile flips its members too. A failed toggle rolls back and
  shows "Failed".
- **The link** is set on `<html data-ha-link>`: `connecting` · `live` · `delayed` (the
  bridge is polling HA because HA's websocket is down) · `reconnecting` (stream down) ·
  `offline` (Home Assistant). Her app shows no badge for it; while it reads `reconnecting`
  or `offline` her switches go grey, so stale state never looks confident.
- Works through `tailscale serve` unchanged: serve is a Go `httputil.ReverseProxy`,
  which flushes `text/event-stream` immediately, and the bridge sends a `ping` event
  every 15s (an event, not a `:` comment, so the page can detect a half-open stream
  and reconnect).
- A hidden tab parks its stream after 60s and re-syncs on return; a page without a
  light tile never opens one.

## Home's lights open up, and a Bedroom switch (2026-12-11)

Two of her requests:
- *"The Bedroom group of lights needs an on switch."* The Bedroom header (Lights tab, and Home
  if she picks it in Edit) now has a switch for both lamps: `light.bedroom_lamps`, an HA light
  group (`bedGroup` in `_plugs.nix`, `Claude/home-assistant.md` → *Bedroom Lamps group*), the
  same kind of entity as the Lounge room's switch. A lamp switched off at its base stays off,
  which the note under it says. rock's House tab has the same switch.
- *"From the Home screen, tapping a group of lights should drop down the lights in the group.
  For the bedroom lamps, touching the light should bring up the colour options."* On Home a
  group's icon and name are one button (a chevron beside the name) that opens its lamps under
  it, set in by a line. A bulb's opens its nine swatches and brightness, the same controls as
  *Colour and brightness* (`lights.js` paints every copy, so a swatch picked on Home lights up
  on the Lights tab too). Inside a group the swatches go in two rows. The switch beside each
  stays a switch. What's open is remembered while the page is open (`st.drops`), so Edit
  doesn't shut it. Drawn by `groupBox()`, `lampRow(c, k, drop)` and `bulbBlock()` in `app.js`.

## Bedroom bulb colour (added 2026-10-31, live 2026-11-01)

On the **Lights** tab: the **Bedroom** card (a switch for both lamps, then a row per bedside
bulb — see *Home's lights open up*, below), then **Colour and
brightness** — a lamp picker, a row of colour **swatches** (Candle · Ember · Amber · Honey · Gold · Warm · Neutral · Cool ·
**Custom**) and a **brightness** slider, plus a shared **Mix your own** panel — five
0-255 channel sliders behind the Custom swatch, sitting once at the foot of the section
and driving **both** lamps. She is the one who actually uses these, which is why the
colour control exists here and not only in rock's app.

⚠ The mix panel is mirrored in rock's app (House → *Colour and brightness* → *Mix your own*,
`.mix` in both apps' `app.js`); change one, change the other. Dragging a slider posts to the bridge's `/mix` and
**never switches a lamp on** — the flow is: tap *Custom* on a lamp that is already lit,
then dial it in and watch it move.

⚠ **The SAME controls as rock's app** (House tab, `Resources/Asgard-App/app.js` →
`buildHouse`; here `Resources/MarsBar-App/app.js` → `buildLights`).
Separate markup, one shared `data-ha-*` contract in `lights.js` — **add a control to one
and it must go in the other**, exactly like the Eclipse cards.

- A swatch is a tap, not a slider: these bulbs bottom out at 3000 K, which is a *white*,
  so a warmth slider physically cannot reach amber — the colour dies can, and the
  swatches are that choice pre-made. Full reasoning in `Claude/home-assistant.md`.
- Each preset is **five channel values** (`rgbww` in `_plugs.nix`), not a hue or a
  kelvin. The bulbs were reflashed 2026-10-31 to drop Athom's `color_interlock`, which
  had forbidden the colour dies and the white dies being lit together — that is why the
  oranges used to be dark and why `Honey` could not exist. ⚠ A replacement bulb must be
  reflashed or its amber goes dark again.
- The active swatch and the slider position are painted from HA
  (`input_select.<slug>_preset` / `input_number.<slug>_brightness`), not from local
  state, so both dashboards and the HA app always agree.
- ⚠ Each swatch's colour is a **literal** (`presets[].css`) — the one exception to
  app.css's "every colour comes from the garden's tokens". A swatch shows what the lamp
  will look like, so it must not follow her colour.
- The bedroom bulbs are **not** in the Lounge room group, deliberately — that tap must not
  come on in the bedroom at 11pm.

---

## Testing it without Asgard

The four stdlib backends (network-panel, shopping-list, requests-list, messages) run anywhere;
ha-bridge and eclipse-control need Asgard (Home Assistant, the Pi), so stand in for those
with something that sends the same events (shapes in each backend's source; `eclipse.js` reads
them field by field, and Home's TV card reads `tv`: `{ok, playing: [{title, sub, poster,
progress, remaining_s, paused, …}]}`).

```bash
W=$(mktemp -d); R=$PWD/Resources
for f in index.html app.js app.css manifest.webmanifest icon.svg garden; do ln -s $R/MarsBar-App/$f $W/$f; done
for f in dash.js lights.js eclipse.js net.js shopping.js requests.js messages.js cards.css; do ln -s $R/Glance/$f $W/$f; done
ln -s $R/Asgard-App/mux.js $W/mux.js
# config.json and fonts/: copy them out of a build of the module (the linkFarm), or write a
# config.json by hand. ⚠ Rename the lamps in a test copy — screenshots get passed around.

SHOP_PORT=19558 SHOP_STATE=/tmp/shop.json python3 $R/Shopping-List/shopping-list.py &
REQ_PORT=19561 REQ_STATE=/tmp/req.json python3 $R/Requests-List/requests-list.py &
MSG_PORT=19562 MSG_STATE=/tmp/msg.json python3 $R/Messages/messages.py &
NETPANEL_PORT=19555 NETPANEL_IFACE=eth0 NETPANEL_RESULT=/tmp/latest.json \
  NETPANEL_HISTORY=/tmp/history.jsonl python3 $R/Network-Panel/network-panel.py &
# + stand-ins for ha-bridge on 19556 and eclipse-control on 19554
APP_PORT=18890 APP_HOST=127.0.0.1 APP_CLIENTS=127.0.0.0/8 APP_DIR=$W \
  APP_PROXY='{"/ha":19556,"/eclipse-api":19554,"/net-api":19555,"/shop-api":19558,"/req-api":19561,"/msg-api":19562}' \
  python3 $R/Asgard-App/asgard-app.py
```

`asgard-app.py` proxies every path in `APP_PROXY`, not only streams, so locally the app's port
does the serve mounts' job too. Then Playwright at a phone's size, a viewport as tall as the
page rather than `fullPage` (the bars are fixed), and 360 px wide with the handwritten
headings — that is where things crowd first.

Checked 2026-12-10 this way: every tab and Settings at 390 and 360 px with no console errors;
a Home switch flipping and the Lights tab following; Edit adding a light to Home and the pick
surviving a reload; All off; a swatch reaching Home's line; the lamp picker; a colour, a
heading font, the butterfly switch and the 24 h clock applying and surviving a reload; the
now-playing chip opening Eclipse; an add on Shopping and on Requests (stored as by Kit-Kat).

---

## Retired: the Glance (2026-09-19 to 2026-12-10)

Until the app, MarsBar was a second Glance (`glance-marsbar`, on the same 8890): one page of
three columns (Home · Shopping · Eclipse), a dot per column on a phone, painted by the same
shared scripts through `html` widgets (`_livecard.nix`). Its look was hers: purple glass,
`marsbar.css` written against two hues (`--mb-h`, `--mb-h2`) so her **colour picker**
(`theme.js`: eighteen two-tones, *Your own*, Reset) could move them; a climbing **vine** down
each card (`vine.svg`, one seamless tile) crowned by a blossom (`bloom.svg`); a living
**garden** (`garden.js` + `garden.css`: blossoms that opened and closed and stayed shut
20:00–06:00, butterflies landing on the vines, fireflies when every light was off); and the
fun themes — **Cats** (living cats that blinked, groomed, hid behind cards and napped on the
Lights card), Snow, Sakura, Starry night, Spooky, Ocean (`cats.*`, `fx.*`).

- **What went:** `Resources/MarsBar/` (all of it), `Resources/Glance/{theme.js,cats.*,fx.*}`,
  `Modules/Server/_livecard.nix`, the colour picker's rules in `cards.css`.
- **To look at it again:** `c51ff19` is the last commit with all of it. Per file:
  ```
  f=Resources/MarsBar/garden.js      # or marsbar.css, Resources/Glance/cats.js, …
  c=$(git log --diff-filter=D --format=%h -1 -- "$f")
  git show "$c^:$f"
  ```
- **Glance-only traps that went with it** (they matter again only if a Glance comes back; the
  full list is in `Claude/server-info.md` → *Retired: the admin Glance*): Glance sets `rem` to
  10px; it serves `/assets/` with a 2 h cache, so scripts were linked with `?v=<hash>`; entity
  ids in its templates need an escaped dot (`switch\\.colour_lamp_switch`, gjson); Nix `''`
  strings interpolated into a YAML block scalar end the scalar; and it replaces
  `HTMLElement.prototype.animate` (use `Element.prototype.animate`).
