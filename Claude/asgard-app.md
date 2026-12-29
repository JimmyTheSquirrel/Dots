# The Asgard app — rock's dashboard at `asgard:8888`

**Module:** `Modules/Server/asgard-app.nix` (part of `nixosModules.server`)
**Server:** `Resources/Asgard-App/asgard-app.py` · unit `asgard-app` · **:8888**, tailnet only
**Page:** `Resources/Asgard-App/` — `index.html`, `app.js`, `app.css`, `mux.js`, `rain.js` +
`rain.fs`, `minecraft.js` + `minecraft.css`, `walls/*.jpg`, `yggdrasil.png`,
`icon.svg`, `manifest.webmanifest`
**Shared with MarsBar, loaded unchanged:** `Resources/Glance/{dash.js,lights.js,eclipse.js,
shopping.js,requests.js,messages.js,cards.css}` — and **the server itself**: MarsBar runs this same
`asgard-app.py` as its own unit (`Claude/marsbar.md`)
**URL:** `http://asgard:8888/` · for rock only (Kit-Kat's dashboard is MarsBar)
**Built:** 2026-12-10 — designed on a claude.ai design canvas over seven rounds (the last one
*Asgard in the rain*), then built here. It **replaced the admin Glance** that was on this port;
that Glance's record is in `Claude/server-info.md` → *Retired: the admin Glance*.

A phone-first web app (Android, added to the home screen; it works in any browser). Five tabs
along the bottom and a cog for Settings, drawn on the picture rock picks, with rain on the
glass. **Notifications are left out on purpose** (rock, 2026-12-10: "leave the notifications
for now") — a page can't send any without a push service, which would be a new container.

## The tabs

| Tab | What | Drawn by |
|---|---|---|
| **Home** | day and time · the Asgard card (CPU, CPU temp, memory, **Room temp** rings; "N of N up"; opens Server) · **Watching** (Jellyfin streams with posters, Wolf streams; each row leads with **who** is watching in a pill — the Jellyfin user, or Wolf's client — then *on* the device and direct/transcode (**not started** while it is still at 0, 2026-12-26: until something plays, Jellyfin calls a stuck stream "direct"), then the title and series **in full, wrapping**: rock, 2026-12-11, the name at the end of the line was swallowed by a long series name) · **Network** (live ↓/↑, the last speed test). Then, **only if turned on** in Settings → *Home page* (all off, 2026-12-11 — rock: "give asgard the choice to add more to the home page if wanted off but keep it final like this for now"), in this order: **Lights** (the lounge room and bedroom group switches + All off; a name opens House), **Services** (the logos, without the containers), **Downloads**, **Drives**, **Power**, **Tailnet** — the same cards as Server and House. ⚠ Lights sit in a box of their own, `#home-lights`, built once (`buildHomeLights`): `#home` is morphed on every reading, and a repaint from `st.ha` would flick a just-tapped switch back before Home Assistant answers. The rest go in `#home-more`. Home's Power chart has its own gradient key (`home-power`): one inside the hidden House view doesn't paint | `app.js` |
| **Server → System** | Right now (three big rings, fans) · CPU (the history since the page opened, per-thread bars) · Memory · Drives (the pool, each disk, SMART, asleep/spinning) · **Services** (two to a row, each with its logo and an up/down dot on it, a link to the service; the podman containers below) · **Downloads** (SABnzbd queue, today/week) · **Minecraft** drop-down, last | `app.js`; the drop-down's inside is `minecraft.js` |
| **Server → Network** | Traffic (LAN ↓/↑ since the page opened, Tailscale, latency) · Speed tests (Run now; *Past results*: per-day chart, 7 d / 30 d / All, ↓/↑/ping, each day opens into its tests in full: time, scheduled or by hand, the three figures and everything else recorded, Export CSV, Clear) · Tailnet (the Yggdrasil banner, every node) | `app.js` |
| **House** | All off · Lounge room (the group switch, each lamp) · Bedroom (one switch for both bulbs — the `light.bedroom_lamps` group — then each) · Colour and brightness (a bulb picker, nine swatches, brightness, *Mix your own*) · Power (now, today, the 24 h chart, per plug, **Cost outlook**) · Plugs (each opens into V, A, Wi-Fi, today, a year at this draw) · the room sensor | `app.js` writes the markup with `lights.js`'s `data-ha-*` contract; `lights.js` owns every control |
| **Eclipse** | the whole Eclipse panel, the same as MarsBar's | `eclipse.js` |
| **Lists → Shopping / Requests** | the shared shopping list; *Kit-Kat's requests* with Copy | `shopping.js` (`data-who="Rock"`), `requests.js` (`data-who="Rock"`, `data-admin`) |
| **Messages** (a bar in the **top bar**, on every view; 2026-12-16, in place of what's playing) | little messages, hearts and emoji to and from Kit-Kat: hold the bar for the circle in the middle (Kit-Kat's design: ✕ on top), tap it for the box; on a narrow phone *Asgard* in the top bar gives way so its name fits whole (`.topbar.ms-tight`, `Claude/messages.md`) (hers is the same since 2026-12-16) | `messages.js` (`data-who="Rock"`, `data-them="Kit-Kat"`, `data-into="tb-msg"`) |
| **Settings** | picture (twelve, each brings its colours: *The look* below), glass, text size S/M/L, **rain on/off**, Home's cards on/off (Watching and Network on; Lights, Services, Downloads, Drives, Power and Tailnet off until wanted), °C/°F, Mb/s or MB/s, 12/24 h | `app.js`; kept per phone in `localStorage["asgard-app"]` |

The Minecraft drop-down is there **only while a server has `enable = true`**
(`asgard-app.nix`: `minecraft = lib.any …` decides the `/mc-api` mount, whether
`minecraft.js` is served, and `config.json`'s `minecraft`). Folded it says how the server is;
open, it is the old Minecraft page — `Claude/minecraft.md` → The dashboard.

## Needs attention (2026-12-27)

A card at the top of Home, **there only while something is wrong**, worst first; a tap opens the
page that has it (`attention()` in `app.js`). It lists: a drive failing its SMART check, with
unreadable sectors or not mounted; the pool or the system drive over 90 %; drive health not read
for 30 minutes; a service that doesn't answer; any systemd unit that has **failed** (backups
among them: `failed` in `/app-api/services`); speed tests that failed or are over 13 hours old; a
Tailscale sign-in that runs out within 14 days, or did in the last 14 (older ones are dead
devices, left alone); Tailscale not answering. It only shows: no phone alerts (see the top).

- ⛔ In `stats.nix`'s jq, never write `.passed // null`: jq's `//` replaces **false** too, so a
  failed drive read as unknown and the card said *SMART ok*. *SMART ok* now needs every drive to
  have said so.
- "Nothing" and "no answer" are different: `streams: null` with `media: true` is Jellyfin not
  answering. A failed fetch counts against a backend only when Asgard itself replied with an
  error (`poll()`), so a phone with no signal raises nothing.
- The nightly shopping, requests and messages backups end cleanly when the data drive is missing
  or the file doesn't parse, so those don't show as failed (the missing drive itself does).
- **The mux carries at most 8 streams** (`MUX_MAX`) and the app uses all 8 with Minecraft on.

## How it is built

**`asgard-app.py`** (stdlib Python, DynamicUser) does four things — its docstring has the
detail. ⚠ **It is MarsBar's server too** (unit `marsbar-app`, loopback :8890, its own
`APP_DIR`/`APP_PROXY`), so a change here is a change to both dashboards: test both.


1. **Serves the page** from `APP_DIR`, a `pkgs.linkFarm` of the files above, `config.json`,
   the two PNG icons (rendered from `icon.svg` by `rsvg-convert` at build time) and two fonts
   from nixpkgs (`fonts/orbitron-medium.ttf`, `fonts/dancing-script-bold.ttf` — the shopping
   headings' font, which `cards.css` finds next to itself). ETag + `Cache-Control: no-cache`,
   so a deploy shows on the next load.
2. **One origin for every backend.** A request under a mount in `APP_PROXY` is passed to that
   backend on loopback:

   | Mount | Backend | Port |
   |---|---|---|
   | `/stats-api` | asgard-stats | 9552 |
   | `/ts-api` | tailscale-status | 9553 |
   | `/eclipse-api` | eclipse-control | 9554 |
   | `/net-api` | network-panel | 9555 |
   | `/ha` | ha-bridge | 9556 |
   | `/shop-api` | shopping-list | 9558 |
   | `/req-api` | requests-list | 9561 |
   | `/msg-api` | messages | 9562 |
   | `/mc-api` | minecraft-panel (only while a server is enabled) | 9559 |

   So no backend needs a CORS entry for the app — `_origins.nix` lists MarsBar's two origins
   only, and minecraft-panel's `DASH_ORIGINS` is empty.
3. **`/app-api/mux`** — every stream down **one** connection. A browser keeps at most six
   HTTP/1.1 connections to an origin and the page holds six or seven streams, so opened one by
   one they would take them all and a tap's POST would wait for ever. `mux.js` replaces
   `window.EventSource` before anything else runs: each script still opens "its own"
   EventSource, and `mux.js` feeds them all from one real one. The server reads each backend
   stream on its own thread, retries one that drops, and tells the page (`_down`).
4. **`/app-api/services`** — probes every entry of the `services` list in `asgard-app.nix`
   (any answer below 500 is up) and lists `podman-*.service`, cached 30 s. With
   `APP_SERVICES` empty (MarsBar) the route answers 404.
   - Each entry's **`icon`** is a file in `Resources/Asgard-App/services/`, served at
     `/services/` (the folder is linked whole). They are the **selfh.st** logos the old
     Glance used (`sh:jellyfin` …), kept in the repo so the card needs no internet;
     FileBrowser's is from dashboard-icons and Terminal's was drawn here. Sources,
     commits and licences: that folder's `README.md`. **A new service needs an icon
     there too**; without one (or with a name that isn't `name.svg`/`name.png`) it
     gets the globe.
   - rock (2026-12-11): *"I hate how there's no icon for the services and also that
     they're stacked all over each other"*. So they're a grid, two to a row, like the
     containers. ⚠ The tile is sized so **"Audiobookshelf" fits whole on a 360 px
     phone** (it needs ~92 px at 1.2rem): a bigger logo or more padding breaks it
     mid-word.

**`asgard-app.nix`** writes `config.json` from `_plugs.nix` (plugs, the group, bulbs, presets,
the custom channels, the room sensor), the Jellyfin URL, SABnzbd's port, the tariff (`rate`,
`supplyDaily` — the GloBird numbers, with their comment), the CPU name and the NixOS release.
**The lamp and bulb names reach the page only from there** — nothing in `Resources/Asgard-App/`
names them.

**Every URL in the page is relative** (`stats-api/stream`, `config.json`, `walls/cove.jpg`), and
`mux.js` works out the page's folder, so the app would work under a path as well as at `/`.

### The shared scripts

They are shared with MarsBar, unchanged. Each takes its API from `data-api` on its script tag (`ha`,
`eclipse-api`, `shop-api`, `req-api`, `mc-api` — relative, through the app's mounts). `app.js`
adds them with `loadScript()`; `document.currentScript` works for an inserted script, which is
what they read. `cards.css` is written against tokens (`--ag-*`, `--s1…`, `--acc`,
`--color-primary`), and `app.css` defines every one of them from the picked picture's colours —
`--ag-alt` (the Recipes colour) is `--ter`. **A change to a shared script shows on both
dashboards**: check MarsBar too.

### Rendering

Every view is a string of HTML morphed into place by `Dash.paint` (dash.js), batched to one
pass a frame and only for the screen that is showing. House is built once, because its
controls belong to lights.js; after that only its text and the parts without controls are
repainted (`updateHouse`).

### The look

- **Twelve pictures** in `walls/`: `cove.jpg` (the default), `autumn.jpg`, `jungle.jpg`, and since
  2026-12-27 (rock: "some more themes or like background combos") Aurora, Lavender, Sunset,
  Starry, Neon, Jellyfish, Snow, Pines and Clouds, cropped from his own `Resources/Wallpapers`.
  Each brings its colours. ⚠ The repo is public, and so are these pictures.
- **Adding one** takes three things under one name: `walls/<name>.jpg` (780×1440, upright; darken
  a bright one until its mean brightness is about 115 of 255 or less, since the headings sit right
  on it), a line in `THEMES` in `app.js` (what the Settings tile shows, and `pos`, where the tile
  crops) and a `.th-<name>` block in `app.css` (the colours the page uses). The nix module links
  the folder whole.
- The rain loads a picture only when it is picked. It used to load all three at the start, but
  twelve is about 50 MB of a phone's memory; the Settings tiles have already fetched the files.
- **Rain on the glass** — `rain.js` runs Rainglass's shader (`rain.fs`, a WebGL2 port of
  `Resources/Rainglass/rain.frag`) over the picture on one canvas behind the cards, with
  Rainglass's defaults and no lightning; one switch, on or off. Off dries the glass and stops
  the loop. No WebGL2: the plain picture.
- **Glass** (the cards' see-through) and **text size** scale everything through `--glass` and
  the root font size (`html[data-text]`).

## Safety

- Tailnet only: 8888 is in no `allowedTCPPorts`, so only the **trusted** interfaces reach it —
  `tailscale0`, and also `podman0` and `veth-vpn-br` (`default.nix`), which is why the next
  point exists.
- **`APP_CLIENTS`** (default: the tailnet's 100.64.0.0/10 and fd7a:115c:a1e0::/48, and
  loopback) — anything else gets 403. Not for privacy, for the backends: the app reaches them
  from 127.0.0.1, and **minecraft-panel trusts loopback**. So without this a container (the
  public modded Minecraft server among them) could drive the panel through
  `asgard:8888/mc-api/…`, round its own tailnet check.
- No new verbs: a write must still carry `X-Dash: 1`, which each backend checks, and the app
  **never answers a CORS preflight** (405), so no other origin's page can add that header.
  Origin and Referer are not passed on.
- The HA token never reaches the page: ha-bridge holds it (`Claude/home-assistant.md`).

## The phone app

The app is also an **Android app** (`home.asgard.app`, 2026-12-10): this page in its own
full-screen window with no address bar, downloaded from `asgard:8888/asgard.apk` through
Settings → *Asgard as an app* (shown only in an Android browser, or inside the app when a newer
build is out). It loads the page live — a deploy needs no new APK — and keeps its own settings.
The build, the signing on Asgard and updates: `Claude/phone-apps.md`.

## Left out, on purpose

- **Notifications** ("Tell me when") — see the top.
- **The admin Glance's extras** — the HUD, the colour picker and skins, the ravens and the
  garden skin, the fun themes; the app's look is its pictures.
- **The Terminal page** — ttyd in an iframe; now a tile on Services that opens `:7681`.
- **What no backend can give it yet**: following Sisyphus's wallpaper, starting/stopping
  containers, the LAN device list, HA automations, range chips (1 h / 24 h / 7 d) and a long
  CPU history (asgard-stats keeps 3 minutes; the page keeps 30 while it is open).

## Gotchas

- ⛔ **Never name a layer `.glass`.** The rain canvas was `class="glass"`, the same name as the
  `.btn.glass` button style, so every glass button (Done, All off, Export CSV, Clear, Show all
  days) became a full-screen fixed, invisible, untappable layer. It is `.rain` / `#rain`.
  Before adding a class, grep `app.css`, `cards.css` and `minecraft.css` for it.
- A slider is a `<label class="slide">` — a label is inline, so it needs `display: block` or it
  has no height.
- **Both bars are fixed**; `html { scroll-padding }` keeps a focused or scrolled-to control
  clear of them.
- **No "…" in the app's own text** (`app.js`, `minecraft.js`). The shared scripts keep theirs.
- `lights.js` opens its stream only once it sees `data-ha-*` markup — that is why `buildHouse`
  runs before it is loaded.
- It is **http**, so there is no `navigator.clipboard`: the requests list's Copy falls back by
  itself (`Claude/requests.md`).

## Testing it without Asgard

The four stdlib backends run anywhere; the other four need Asgard (aiohttp + Home Assistant,
the Pi, tailscaled, podman), so for those use stand-ins that send the same events (shapes in
each backend's source; `eclipse.js` and `minecraft.js` read them field by field).

```bash
# the page's files, as the linkFarm lays them out (symlinks to the working tree)
W=$(mktemp -d); R=$PWD/Resources
for f in index.html app.js app.css mux.js rain.js rain.fs manifest.webmanifest icon.svg \
         yggdrasil.png minecraft.css minecraft.js walls; do ln -s $R/Asgard-App/$f $W/$f; done
for f in dash.js lights.js eclipse.js shopping.js requests.js messages.js cards.css; do ln -s $R/Glance/$f $W/$f; done
# config.json: take it from a build of the module, or write one by hand

SHOP_PORT=19558 SHOP_STATE=/tmp/shop.json python3 $R/Shopping-List/shopping-list.py &
REQ_PORT=19561 REQ_STATE=/tmp/req.json python3 $R/Requests-List/requests-list.py &
MSG_PORT=19562 MSG_STATE=/tmp/msg.json python3 $R/Messages/messages.py &
ASGARD_STATS_PORT=19552 LAN_IFACE=eth0 python3 $R/Asgard-Stats/asgard-stats.py &
NETPANEL_PORT=19555 NETPANEL_IFACE=eth0 NETPANEL_RESULT=/tmp/latest.json \
  NETPANEL_HISTORY=/tmp/history.jsonl python3 $R/Network-Panel/network-panel.py &
APP_PORT=18888 APP_HOST=127.0.0.1 APP_DIR=$W \
  APP_PROXY='{"/stats-api":19552,"/net-api":19555,"/shop-api":19558,"/req-api":19561,"/msg-api":19562}' \
  python3 $R/Asgard-App/asgard-app.py
```

Then Playwright at a phone's size. Shoot a view **in a viewport as tall as the page**, not with
`fullPage`: a full-page capture leaves the fixed bars mid-page and the picture short. Test the
clipboard on a non-localhost http origin — `127.0.0.1` is a secure context. Try 360 px wide
with large text: that is where things crowd first.

Checked 2026-12-10 this way, against stand-ins for ha-bridge, eclipse-control,
tailscale-status and minecraft-panel: every tab, the Minecraft drop-down, a lamp switch, a
swatch, the cost outlook, a plug, the mix panel, a theme and text-size change surviving a
reload, and 360 px with large text — no console errors. **Not yet seen on Asgard itself**; the
whole flake could not be evaluated in that session (its inputs were unreachable), only this
module on its own.

## Next

- ✅ **MarsBar got the same treatment** (2026-12-10) — a phone app of her own on this server,
  `Claude/marsbar.md`. `theme.js`, `garden.js` and the fun themes went with her Glance, so
  `Resources/Glance/` holds only what the two apps share (plus `net.js`, hers, and
  `tailscale-status.py`, this app's).
