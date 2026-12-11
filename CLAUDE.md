# CLAUDE.md

This file provides guidance to Claude Code when working with this repository.
Detailed topic docs live in `Claude/` — read the relevant file before working on that area.

## Topic Docs (read before working on that area)

| Topic | File | Covers |
|-------|------|--------|
| **Architecture** | `Claude/architecture.md` | Folder layout, the module pattern, **the `/_` rule**, `mkHost`, per-host hardware/disko files, GRUB profiles, Plymouth |
| **Next up / backlog** | `Claude/next-up.md` | Open work. **Read before a fresh install or wipe** |
| **Deploying / installer USB** | `Claude/deploy.md` | `system-rebuild` — a **full-screen app** (Resources/Rebuild, Textual) with no args: **one list (the machines, then Control · Maintain · History · Help) and one box** (redesigned 2026-12-03). A deploy there is **build → review → switch**: the build is **kept** (a GC root under `~/.local/state/system-rebuild/kept/`), and nothing asks for a password until *Switch now* / *Next boot* at the review. The review **says when Next boot is safer** (2026-12-04) — a new kernel (by store path, against the one it *booted*), mesa/NVIDIA, glibc/linux-pam, systemd, niri/Hyprland/noctalia: what a live switch leaves half old, half new (`deploy.py`'s `_LIVE`) — and then *Next boot* is the default (⏎, the filled button) with *Switch now* one key away. On Sisyphus the same jobs are also a **noctalia panel** (`Resources/Noctalia-Plugins/rebuild`, the hammer in the bar or **Mod+R**) driving the app's `--json` mode. ⚠ noctalia **keeps a prop you stop passing**, hence `U.settle`. ⛔ **dix only knows names and versions**, so a config-only change (a unit, a start script, `/etc`, a generated JSON) shows as *0 packages* — which on this repo is most changes; `deploy.py`'s **`rebuilt()`** supplies the other half as **Rebuilt, no version moved** (in **three** files — `deploy.py`/`home.py`, `panel.luau`, `model.luau`). In both, the review is **green for up or in, red for down or out**, a machine's dot is green online / red offline, and *Update inputs* is drawn **live, per input** (`flakemon.py`) — plain `nix flake update` says nothing until it's done. Control is rain, wallpaper and Wolf⇄Sunshine — **no lights, no Eclipse**, on purpose. The bash CLI with args (and `--classic`'s menus: Rebuild · Remote · Utilities · Apollo · Help, each ending in a Help row) has no review stop. The Apollo stick: `apollo-iso` / `apollo-key` / `apollo-connect` / `apollo-deploy`. **nixos-anywhere skips kexec on our ISO, so an SSH-over-tailnet install survives.** Ventoy + Secure Boot caveats |
| **Elektra** (her machine — she is Kit-Kat) | `Claude/elektra.md` | Separate NVIDIA hardware running Hyprland. **Her own sops file**, disko + facter, what was left out |
| **Luciole** (file manager) | `Claude/luciole.md` | **Sisyphus only** — noctalia-dev's Wayland file manager, **replaced Thunar 2026-11-20**; Elektra kept Thunar. **v0.1.0**, a from-source build with no cache. Nix owns `config.toml`, the **GUI keeps its own `settings.toml` and wins** — the opposite seam to noctalia, so a GUI tweak is not reverted by a rebuild. niri's Mod+E spawns a bare **`file-manager`** because the binds are baked into one package shared with the Apollo ISO — every niri host must define it. **Colours come from the existing pipeline for free**: its `colors.toml` IS a noctalia template, wired via `my.noctalia.lockedSettingsExtra` (NOT noctalia.nix's shared lock — `input_path` is a store path). Folder SHAPE is `my.luciole.iconTheme`, an enum ranked by measured corner radius — ⛔ `numix-icon-theme-square` squares only APP icons and its folders are softer than Adwaita. We ship **our own** colour template (upstream's tints the whole window), and `my.luciole.chromeOpacity` is the alpha on `surface_container_high` — the search field and breadcrumb pill, ⚠️ and also CONTEXT MENUS |
| Niri compositor | `Claude/niri.md` | Layout, keybinds, window rules, startup, Spotify/Steam launchers |
| Noctalia shell | `Claude/noctalia.md` | Bar, IPC, font packaging, **idle/monitor power-save**. **Nix owns `settings.toml`** — the bar/lockscreen/widget layout lives in `lockedSettings` and a rebuild forces it back over any GUI change, so edit Nix, not the GUI. Templates fan the skwd palette out to other apps; `builtin_ids`/`community_ids` are deliberately empty, and a per-host one (Luciole's) goes in `my.noctalia.lockedSettingsExtra`, never the shared lock. Plugins of our own are a **`path` source in the store**: `my.noctalia.plugins.enabled`/`.sources` append to the shared lists, and `my.noctalia.barEndFirst` puts a widget first in the bar's end. ⚠ In a plugin's UI a row **never shrinks a child that doesn't grow, and ignores a label's `width`** — so buttons run out of their card; test in DejaVu Sans, NixOS's real `sans-serif`. And **no "…"** on a label, a status word or a cut-short line: rock reads it as text that didn't fit, so text wraps |
| SKWD wallpaper | `Claude/skwd-wall.md` | skwd v2 (Rust) on Sisyphus + Elektra: matugen flow, integrations, troubleshooting |
| **Rainglass** (rain on the glass) | `Claude/rainglass.md` | **Sisyphus only**, `Mod+Shift+R` → `rainglass toggle`. A Quickshell program (`Resources/Rainglass/shell.qml`) running `rain.frag` on one **bottom-layer** surface per monitor, behind the windows. ⛔ Not a niri shader: niri's `custom-shader` exists only for window open/close/resize animations. It **draws the wallpaper itself** (a client can't read skwd's surface), so while it rains it IS the wallpaper, and video/WE wallpapers show a still frame. Follows skwd via `skwd-helm watch` (`skwd.wall.applied`), no skwd integration. ⚠️ **Bottom, not Background**: skwd starts a new surface per wallpaper change and the newest surface in a layer draws on top, so on Background each change covered the rain and the remap back flicked new → old → fade. noctalia's desktop widgets share Bottom; there are none (`widget_order = [ ]`), and any added later will sit under the rain. **Starts with the session** (`my.rainglass.atLogin`, 2026-12-04); `off` dries the glass and the program exits, and Mod+Shift+R brings it back. **Drift** (2026-12-08, `my.rainglass.drift`): the view through the glass **wanders slowly on its own** (10 px, a 20 s swing, every monitor on one path) — the glass never moves, so the wallpaper slides, the rain outside slides `drift.depth` as far, a drop's interior 1.5×, and the drops/trails/condensation not at all. One `vec2 uShift` added at the top of `scene()` does the lot. It **holds still on a monitor whose workspace has windows** (`drift.desktopOnly`; most windows here are see-through) — read from `niri msg --json event-stream` — easing home on a spring, and waits for the fade-in so the seam over `skwd-paper` stays exact; ⛔ don't zoom the picture to hide the edge smear. `rainglass set drift off`, `d` on the app's Control tab and the panel's Drift switch turn it off until the rain next stops. ⭐ It **replaced a mouse-following parallax the same day**, which read as sloppy (a 60 Hz timer on 144 Hz, a view bolted to the hand behind see-through windows, a cursor dead-reckoned from `/dev/input/mice` that could rest crooked); rock picked the drift over four mouse-driven styles on a workshop page. **Nothing tells a Wayland client where the cursor is** — `rainglass.md` keeps the findings in case it comes back. Rainlock drifts the same way. **Lightning is off by default** (rock, 2026-12-08). The CLI reaches the running copy **by its pid** (`qs ipc --pid`), because a switch doesn't restart user units and a by-path lookup finds nothing once the store path moves. Look tuned on `preview.html` with rock over nine drafts: defaults in `my.rainglass`, presets never touch `dropSize`/`lightning`. **Rainlock** (2026-12-04, `lock.qml`, `my.rainglass.lock`) is the **lock screen** made of the same rain: its own Quickshell **session lock** (while locked niri shows nothing else, so it draws wallpaper + rain itself), Anurati day name + **Orbitron Light** time/date (⚠ Anurati has **no digits**), PAM service `rainlock`, now playing + cava bars only while something plays. Started by **Mod+L**, noctalia's idle (270 s, `[idle.behavior.rainlock]`) and the power menu's Lock (Mod+Shift+Delete, `my.noctalia.lockCommand`), all via `rainlock` → `rainlock.service`. ⛔ never quit while locked: `lock.locked = false` first. A crash leaves niri locked + blank and the unit restarts it; repeated crashes fall back to **noctalia's lock screen**, which also still does lock-before-suspend |
| Spicetify | `Claude/spicetify.md` | Text theme, CDP color injection, CSS fixes |
| Helium browser | `Claude/helium.md` | Extensions, policies, dark theme, Bitwarden |
| Game streaming | `Claude/streaming.md` | Moonlight clients, Sunshine (installed, not autostarted), Tailscale |
| **Wolf** (Moonlight server) | `Claude/wolf.md` | The live streaming host on Sisyphus. **True 4K**, seat9 input isolation, Steam library sharing, and the **`fake-udev` gamepad fix** without which pads work in Steam but are invisible to games |
| Steam theming | `Claude/steam.md` | Millennium injector, SpaceTheme/Zehn, matugen colours, why opacity comes from Niri |
| Eclipse TV box | `Claude/eclipse.md` | Pi 5 LibreELEC/Kodi, Jellyfin addon, **HEVC-only decode (no H.264 HW)**, **no HDR output**, Dolby Vision, skin menu, CEC, headless workflow. **Subtitles** needed an addon patch of their own (`Resources/Eclipse-Box/patches/patch_subs.py`, 2026-11-21): jellyfin-kodi discarded the index the server picked and called `showSubtitles(False)` ~2 s into every play, so no Jellyfin or Kodi setting could turn them on — and, like the DV patch, **an addon update clobbers it** — so both dashboards carry a **Repair subtitles** button (`/act/subs-fix`) that pipes the repo's copy of the patch to the Pi and re-applies it, restarting Kodi only if it had really gone. ⛔ the subtitle language stays on *No preference*: empty is Jellyfin's match-anything wildcard, `eng` is stricter and hides untagged tracks. **Not a Nix host** — `Resources/Eclipse-Skin/` + `Resources/Eclipse-Box/` mirror its hand-made state; DR is an SD card image, not a config push. Its **Bluetooth manager** (both dashboards' `#ec-ctl`: pair, rename, auto-connect, live search) and **Network card** (`#ec-net`: **wired-only** by default — Wired ⇄ Wi-Fi switch, search + join with a password, forget; every switch runs **on the Pi, detached and self-reverting** — `eclipse-net.sh`) live in eclipse-control so the two dashboards stay in sync. The **next-episode button** near the end of an episode is `service.upnext` (2026-11-30), installed from the official repo and **nothing else** — jellyfin-kodi had been broadcasting the next episode all along (`enableUpNext`) with no receiver to draw it; Bingie themes the popup itself. ⛔ its `includeWatched` default **hides the popup whenever the next episode is already watched**, so a test on watched episodes looks like a dead install; ⚠️ it does **not** autoplay (`autoPlayMode = 1`) — that was rock's call, not a default. ⛔⛔ **Dolby Vision P5 has a second, invisible form** (2026-11-30, *Lucky* S01E06 "pink"): muxed with **no DV record in the container** it probes as plain **SDR**, so the addon patch keyed on `VideoRangeType == DOVI` never fires **and a forced transcode stays pink** (Jellyfin tone-maps on the range it detected). `-show_frames`, not `-show_streams`, is what reveals the RPU; prove it is the file with `ffmpeg -frames:v 1` on the server. The only defence is the release NAME — Sonarr now scores *DV (w/o HDR fallback)* at -10000 like Radarr (⚠️ needs a deploy). Re-runnable sweep: `Resources/Eclipse-Box/diagnostics/dv-sweep.py` |
| Emulators | `Claude/emulators.md` | RPCS3, Ryubing, PS3 game prep |
| **Battle.net** | `Claude/battlenet.md` | The Blizzard launcher under Proton with **no Steam client** — `umu-run`, `Modules/Gaming/battlenet.nix` + `Resources/Scripts/battlenet.sh`, **Sisyphus only**. ⚠️ Two things here are deliberately **not** declarative (the Wine prefix, and the Steam Linux Runtime container umu downloads itself) — the module header says why neither can be. ⭐ `PROTONPATH` needs **`proton-ge-bin.steamcompattool`**, not the package: its default output is a 112-byte marker file. The prefix (`~/Games/Battle.net`) is **where the games install** — treat it like `compatdata` and never sweep it. Its font-registry sweep is the `nix-gc` wedge fix, and it **refuses to run while any `wineserver` is up**. The logo is extracted from the pinned installer at **build time** (⚠️ `icotool` exits 1 on Blizzard's corrupt icon entry — ignore it, don't loop per size). ⚠️ The window's app-id is **`steam_app_battlenet`**, so it matches niri's generic `^steam_app_` fullscreen **games** rule. ⛔ The blank white window is the **pre-login** screen, not a fault |
| Secrets | `Claude/secrets.md` | sops-nix, adding secrets, key locations |
| Shell/misc | `Claude/misc.md` | Starship, Fastfetch, btop, Navi, Discord, media viewers, Thunar, audio (PipeWire fixes) |
| Asgard server | `Claude/server-info.md` | Ports, nixflix quirks, Seerr API, recyclarr. Code is `Modules/Server/`. ⛔ A tailnet `--hostname` belongs in **`extraUpFlags`, never `extraSetFlags`** — the latter runs `tailscale set` on every boot and activation against an already-registered node, and a hostname differing from the registered one **even only in case** is a rename that collides with the node's own name and takes a `-1` suffix: that is how Asgard became `asgard-1` on 2026-11-23 and every by-name URL died at once while `ssh asgard` (pinned to the IP) kept working. The admin **Glance** that was rock's dashboard on `:8888` (its HUD, colour picker and skins, the fun themes, the ravens) was **retired 2026-12-10** for the Asgard app (row below); what went, what MarsBar kept, and how to see it again are in `server-info.md` → *Retired: the admin Glance*. The **Overview** page (a top-down map of how everything connects, with step-by-step stories and a live Living tree) was **retired 2026-12-04** — rock's call, a good project but taking up space; the record, and how to see it again, is in `server-info.md` → *Retired: the Overview page* |
| **Asgard app** (rock's dashboard) | `Claude/asgard-app.md` | **`http://asgard:8888`**, rock only — a **phone-first web app** that **replaced the admin Glance 2026-12-10**: Home · Server (System, Network) · House · Eclipse · Lists, and Settings, on one of **three pictures** (Cove, Autumn, Jungle — `walls/` in the public repo; each brings its colours) with **rain on the glass** (Rainglass's shader in WebGL2, one on/off switch). `Resources/Asgard-App/` + `Modules/Server/asgard-app.nix`. `asgard-app.py` (stdlib) serves it and **proxies every backend same-origin** (`/stats-api`, `/ha`, `/eclipse-api`, `/net-api`, `/ts-api`, `/shop-api`, `/req-api`, `/mc-api`) — so **no CORS entry for it anywhere**; `_origins.nix` is MarsBar's only — and carries **every stream down ONE connection** (`/app-api/mux`; `mux.js` stands in for `EventSource`), since a browser keeps six connections to an origin. The **Minecraft** drop-down is the last thing on *Server → System*, there only while a server is enabled. It shares `dash.js`, `lights.js`, `eclipse.js`, `shopping.js`, `requests.js`, `cards.css` with MarsBar **unchanged** (`data-api` relative; `app.css` defines `cards.css`'s tokens) — **a change to one shows on both**. `config.json` is generated from `_plugs.nix`, so lamp names never sit in the page's files. ⚠ **`APP_CLIENTS`** (tailnet + loopback): the app reaches backends from loopback, which minecraft-panel trusts, and `podman0` is a trusted interface — don't drop it. ⛔ **Never name a class `.glass`** — the rain layer once was, and it turned every `.btn.glass` button into an invisible full-screen layer. **No notifications** (rock: later). **MarsBar got the same treatment** the same day, on this same server (`asgard-app.py` serves both, so a change to it is a change to both) |
| Home Assistant | `Claude/home-assistant.md` | Smart plugs on Asgard `:8123`. `extraComponents` gates which integrations exist at all; device pairings are **not** declarative. Also the **bedside bulbs**: they sit in TOUCH LAMPS, so mains is cut at the base and the bulb reboots — `select.<slug>_power_on_state` ships as *Always Off*, which is the whole "won't keep its settings" complaint, and an unavailable light has no attributes, so the chosen colour lives in HA (`input_select`/`input_number`) and an automation puts it back. Their colour-temp range bottoms out at **3000 K, which is a white**, so no warmth slider can reach amber. And Athom shipped them with **`color_interlock: true`**, which forbids the colour dies and the white dies being lit together — that, not saturation, is why the oranges were dark with nothing in between. **Reflashed 2026-10-31** (`Resources/ESPHome/bedside-bulb.yaml` + `flash.sh`, one substitution, OTA over the house LAN, pinned to Athom v3.2.2) so all five channels run at once; they have their own **light group**, `light.bedroom_lamps` (`bedGroup` in `_plugs.nix`, the Bedroom switch on both apps, never part of Living Room Lights); presets are `rgbww` five-channel values, defined once in `_plugs.nix`'s `presets` — a ladder of eight from Candle to Cool, plus **Custom**, a ninth swatch backed by five `input_number` channel sliders (`customChannels`, **in rgbww order — red, green, blue, cold, warm**, since everything zips against it positionally) and `POST /mix`. ⚠⚠ Match the firmware package to the **hardware**, i.e. the device's own `comment` string, **never the filename**: these are `athom-rgbcw-light.yaml`, and `-bulb.yaml` flashes cleanly with a scrambled GPIO→die map (pure red lights WHITE). ⚠ The channel numbers were **tuned on the lamps and cannot be derived** — `gamma_correct: 2.8` plus a green die several times more luminous than the red; change one channel, set it on a real bulb, look at it. Also the **room temp/humidity sensor**: declared as `room` there, drawn by `stats.js` as a fourth ring beside the CPU temp (room temp + humidity only — no derived figures) — a sensor absent from `watched` cannot appear on any dashboard, which is why it was invisible |
| **MarsBar** (Kit-Kat's app) | `Claude/marsbar.md` | **`http://marsbar:1111`**, Kit-Kat's — a **phone-first web app** like rock's that **replaced her Glance 2026-12-10** (⚠ **not yet seen on Asgard**): Home (the date in handwriting, her own pick of lights with **Edit** + **All off** — a group opens into its lamps, a bulb into its colours — On the TV, Watch) · Lights · Shopping · Eclipse · Requests, and Settings, in the **Night garden** look — four colours, each with its own sky, vine and blossom (`garden/`), a heading font she picks (plain by default), fireflies and a butterfly, each its own switch; kept per phone in `localStorage["marsbar-app"]`. `Resources/MarsBar-App/` + `Modules/Server/marsbar.nix`, served by **rock's `asgard-app.py`** (its own unit `marsbar-app`, loopback :8890, no `APP_SERVICES`) — **a change to that server is a change to both apps**. On its **own tailnet node** — why a node, not a path; isolation is a Tailscale **ACL**, not in this repo. Her taps go down that node's `tailscale serve` mounts, her streams down the app's one-connection mux. ⚠️ **MagicDNS is load-bearing** — `tailscale serve` routes on the **Host header**, so turning off *Use Tailscale DNS* on her phone (the standard fix for the Android handover bug) silently kills the dashboard. The Lights tab is the **same controls as rock's House tab** (one `data-ha-*` contract) and the Eclipse tab the **same cards** as his — a new Eclipse card goes in BOTH apps' `index.html`. Lamp names come only from `_plugs.nix` (`her = { name; short; home; }` → `config.json`). Her old colour picker, **Cats** and the other fun themes and the living vine were **retired** with the Glance (all in git at `c51ff19`). A round **Messages** button bottom-left on every tab (`Claude/messages.md`). Not yet: play/pause on the TV card (needs an eclipse-control verb) |
| **Phone apps** (Asgard + MarsBar as Android apps) | `Claude/phone-apps.md` | **One APK each** (2026-12-10, rock: "actual apps … one for each"): **Asgard** (`home.asgard.app`) for rock, **MarsBar** (`home.asgard.marsbar`) for Kit-Kat — a full-screen WebView on the dashboard's own address with its own icon, no address bar; **the pages still load live**, so a deploy needs no new APK. ⚠ **Not yet run on a phone.** Downloaded from the dashboard itself (`/asgard.apk`, `/marsbar.apk` — her grant needs nothing new) via a card in **Settings** that shows only in an Android browser, or inside the app once a newer build is out (the app ends its user agent with `AsgardPhoneApp/<code>`; `config.json` carries `phoneApp.code`). Source `Resources/Phone-App/` (one `Main.java`, plain Android API, **no Gradle, no AndroidX**), built by `Modules/Server/_phone-app.nix` (javac → d8 → aapt2 → zipalign; ⚠ the **unfree Android SDK's licence is accepted there** and it is fetched from **dl.google.com** at build time — the APK itself is ~100 KB and references nothing). Links off its host open in the browser, downloads go to Downloads, the bars follow the page's `theme-color`, and an **offline screen** (Tailscale off, Asgard down) keeps retrying and offers *Open Tailscale*. **Signed on Asgard** by `phone-apps.service` (`Modules/Server/phone-apps.nix`, `my.phoneApps.<name>`) into `/var/lib/phone-apps/`, with the key in **`Secrets/phone-apps.yaml`** — ⛔ **never change the key or a package id**: Android only updates an app signed by the same key, so either means uninstalling. ⚠ **Bump `code`/`version` in `_phone-app.nix`** with any change to `Resources/Phone-App` |
| **Shopping list** | `Claude/shopping.md` | The **shared list + recipe book** on BOTH dashboards — rock's app (**Lists → Shopping**) and her MarsBar's **Shopping** tab. **One card** on purpose (you run down it in the shop), with **three tabs — List · Pantry · Recipes** (a swipe moves between them on a phone; a fresh visit always starts on List). **Pantry** = things you keep in, each with its usual amount — *Thickened cream 300mL* — in **groups you make**, as tiles (+ adds, tap to pick how many; deliberately NOT a tracker; stored server-side as `staples` + `groups` — the code still says usual/staple). **Recipes** = tiles in the colour of their food; an ingredient can be unticked as **"usually have"** (spices — `skip: true`) so shopping for the recipe leaves it off. **Recipe-site text pastes in** (`parse(line, true)`): fractions, `(300 ml)` beats cups, lb/oz → g, and **a spoon/pinch of anything or a long-life thing (`longLife()`: oils, spices, sauces) arrives "usually have" with no amount** — a do-we-have-it, not a quantity; headings/links/times skipped, the text kept as the note (line breaks kept, links tappable). Starter recipes added after a list exists carry **`since = N`** and are offered **once** (`state.seeded`) — Kit-Kat's three came in as `since = 2`; the next batch needs `since = 3`. Every tab opens with a **handwritten heading (Dancing Script, from nixpkgs, served by both dashboards) and an animated line drawing** — a trolley (List, whose subtitle is the trolley progress bar), a basket, a pot — coloured only through tokens; Recipes wear the pick's second colour, `--ag-alt`, which each theme file defines. ⚠ The list's aisle once called *Pantry* is labelled *Tins & dry goods* now. Every editor is **a sheet** (bottom sheet on a phone, dialog on desktop) sharing one **Amount control** (− amount + and unit chips); the recipe editor is ingredient rows + a composer, not a text box. **Every add of something already on the list is another request** (`parts`: who, how much, which recipe): it adds up and is **flagged ⚑**, and tapping its name drops down who asked, so the shopper picks *Just one* or *Get both*, or **voids** a request (`items/unpart`, with Undo) — setting the amount by hand settles it. The pantry's **+ always asks how much** (a sheet with units); typing ONE thing in the add box opens its **amount and aisle**. Pictures emoji lacks (chips, cordial, tissues, kitchen roll, washing powder, dishwasher tablets…) are **drawn SVGs stored as `@name`** and every picture goes through `pic()`. `shopping-list` (:9558, stdlib Python, SSE) + **one client, `Resources/Glance/shopping.js`**, styled in `cards.css`. **Only the circle ticks a row** (2026-12-11 — the name never does), and the Pantry and Recipes grids are **two to a row on any phone**. Taps are **optimistic** (server state + a queue of unconfirmed changes replayed on top) and **queued and retried offline** — so every server write must stay **idempotent**. Same-name adds **merge** (quantities add up, metric across sizes: 600mL + 1L = 1.6L); tap a quantity for **− / +**, ⋯ for unit chips (g · kg · mL · L · pack…), and steps send **absolute** values; aisles are guessed client-side and a manual move is remembered per name; the **aisle order** is hers to set (*⇅ Aisle order*, one order for both phones, `state.aisles`). ⚠ It's **user data** (`/var/lib/private/shopping-list/state.json`), so it's **backed up** nightly + on every stop to `/data/.state/backups/shopping-list/` (the 8TB, which a reinstall never formats) and **restores itself** on a fresh install; `sudo shopping-list-restore` lists/rolls back. ⚠ `key()` lives in both the .py and the .js — keep them in step |
| **Requests** (her list of changes) | `Claude/requests.md` | Kit-Kat writes down what she'd like changed or fixed, **one thing per entry**, on her MarsBar's **Requests** tab; rock sees the same list in his app (**Lists → Requests**), ticks what he's taking on, **Copy** puts it on the clipboard as numbered text with who asked and when (shown in the *What gets copied* card), then *Copied 2. Take them off the list?* Keep / Remove. ⭐ **Asked for "the requests"** (list them, what's on her list, work through them): run **`requests`** — the same numbered text, straight from Asgard — and once rock says they're handled, **`requests done N`** (numbers from that listing; it clears her card too; `requests undo` puts them back). It's on Sisyphus only and the backend is **tailnet-only**, so ⛔ a **cloud session can't reach it** — there, ask rock to paste the Copy text from his app's Requests list. **Deliberately just a list** — rock's call: no statuses, no threads, entries come off as he sends them to Claude Code; don't add tracking back without asking. `requests-list` (:9561, stdlib Python, SSE) + **one client, `Resources/Glance/requests.js`**, built from the shopping card's `.sh-*` parts (its own rules are `.rq-*`). ⚠ Both dashboards are **http, so there is no `navigator.clipboard`**: Copy falls back to a hidden textarea + `execCommand("copy")` inside the click — test on a non-localhost origin, `127.0.0.1` is a secure context. Writes are **idempotent** and removed ids are remembered (`gone`), so a late retry of an add can't bring back an entry he already took off. User data, backed up like the shopping list (`/data/.state/backups/requests-list/`, `sudo requests-list-restore`). |
| **Messages** (rock ⇄ Kit-Kat) | `Claude/messages.md` | Little messages between the two apps (2026-12-11, her request): a **round button bottom-left on every view** of both, above the navbar, opens a chat sheet — bubbles (yours right, in the accent), a row of quick emoji (❤️ 😘 🥰…), Enter sends, tap your own for *Take it back*, **Seen** once the other has opened it, and a heart sends hearts floating up on both phones. A message that arrives **while an app is open** pops up by the button for 7 s; missed ones are a count on it. ⛔ **No phone notifications** — rock asked; the doc says what they'd take (a foreground service in the phone app, or Firebase through Google). `messages` (:9562, stdlib Python, SSE) + **one client, `Resources/Glance/messages.js`**, `.ms-*` in `cards.css`; `who`/`them` come from each app's `loadScript` (*Rock* / *Kit-Kat* — the same spellings on both, or *mine* and *unread* go wrong). Reached at `/msg-api` on both (rock's app proxies it; MarsBar has a serve mount). Writes **idempotent** with taken-back ids remembered, the last 300 kept, `read` only moves forward. Opening the chat pushes a history entry so the phone's back button closes it. User data, backed up like the shopping list (`/data/.state/backups/messages/`, `sudo messages-restore`) |
| **Minecraft** (Asgard) | `Claude/minecraft.md` | Any number of servers, each a container of the community image **itzg/minecraft-server** (pinned by digest, one pin per Java version) — it installs NeoForge/Fabric/Paper/…, pulls mods from Modrinth and CurseForge **by name** and whole modpacks. **`Modules/Server/minecraft-servers.nix` is the list to edit**; `minecraft.nix` is the machinery (`my.minecraft.instances`). The first is **`dragons`**: NeoForge 1.21.1 + Create, Book of Dragons, Immersive Portals (`:beta`), on 25565, **public via a router port forward, no whitelist** (rock's call). Worlds on the NVMe, backed up nightly **and on every stop** to `/data/.state/backups/minecraft/` and restored into an empty folder on start. `minecraft` on Asgard: list/start/stop/console/cmd/logs/mods/backup/restore. ⛔ A podman-published port is **not** gated by the NixOS firewall (DNAT in PREROUTING) — a private server is bound to the tailnet IP instead, and the other `"<port>:<port>"` containers are likely LAN-reachable. ⚠ CurseForge mods' dependencies are NOT fetched — a missing one names itself **twice** in `minecraft logs NAME`, first as an mc-image-helper `WARN … depends on mod project` carrying the slug to paste into `mods.curseforge` (that is how Book of Dragons' **FAUNA Engine** was found, 2026-12-04). ⛔⛔ And a mod-load crash **exits 0**, so `Restart=on-failure` never fires and both the unit and `systemctl status` report a clean stop — the dashboard read *Off*, indistinguishable from `minecraft stop`. **Only the log knows**, so phase is read off it (`READY`/`CRASHED` in `minecraft-panel.py`, `crashed()` in `minecraft.nix` — **two files, keep in step**). **rock's Asgard app has a Minecraft drop-down**, the last thing on *Server → System* (not MarsBar; there only while a server is enabled): phase from the game's own **status ping** (the unit is *active* long before the world loads), players, memory/CPU, the public IP from the speed test with a **Test** through it, Start/Stop/Restart/Back up now, a console, the log, a zip of the mods — backed by **`minecraft-panel` :9559** (`Resources/Minecraft-Panel/`). Restore stays CLI-only. ⚠ `podman0` is a **trusted** firewall interface, so any container can reach Asgard's backends — the panel refuses non-tailnet clients itself; the others don't |
| Dolphin (rejected) | `Claude/dolphin.md` | Decision record: Dolphin was trialled and rejected. Don't re-propose it. ⚠️ Its "**Thunar stays**" conclusion is **superseded on Sisyphus** by Luciole (2026-11-20); the reasoning against Dolphin still stands |

## Core Principles

**Everything must be declarative and fully reproducible.** A fresh NixOS install should be fully configured by cloning this repo and running a single rebuild command.

- **No manual configuration** — if it's not in Nix, it doesn't exist
- **No imperative state** — avoid runtime config files not generated by Nix; when unavoidable (e.g., `outOfStoreConfig`), use home-manager activation scripts
- **Reproducible builds** — `system-rebuild` on a fresh system produces an identical environment
- **Self-contained modules** — each module includes NixOS + Home Manager config in one file

When making changes, always ask: "Will this work on a fresh install without manual steps?"

## Build Commands

```bash
system-rebuild                          # Interactive menu (recommended)
system-rebuild rock Sisyphus            # Build and switch immediately
system-rebuild rock Sisyphus --boot     # Build for GRUB, don't switch
system-rebuild kitkat Elektra           # Push to her machine (on Elektra: rebuilds in place)
nix build .#apollo-iso                  # The Apollo ISO (or: apollo-iso)
nix flake update                        # Update flake inputs
```

`system-rebuild`, `git-sync`, `nix-gc` and the `apollo-*` helpers are
`writeShellApplication`s (shellchecked at build time) from
`Modules/Shell/deploy-tools.nix`, script bodies in `Resources/Scripts/*.sh`, the
shared look + menu engine in `Resources/Scripts/lib/ui.sh`. **`system-rebuild` with
no arguments opens a full-screen app** — `Resources/Rebuild/` (Python + Textual):
one list and one box, the build drawn live, sudo/ssh prompts as pop-ups; `--classic`
gives the old inline menus. A deploy stops at a **review** of every package that
changes, with the build kept, and only *Switch now* / *Next boot* asks for the
password; ctrl+p jumps to any action; a run history (`~/.local/state/system-rebuild/`).
It keeps its own host table + rebuild pipeline (`hosts.py`, `deploy.py`, `jobs.py`) —
change both. On Sisyphus the noctalia panel (`Modules/Desktop/rebuild-panel.nix`)
drives the same jobs through `system-rebuild-tui --json`. See `Claude/deploy.md` →
The app / The panel. Sisyphus gets all of them;
Elektra gets `system-rebuild`/`git-sync`/`nix-gc` (`my.deploy-tools.admin = false`).
`system-rebuild` is **host-aware**: the machine it runs on rebuilds in place, any other
is pushed over the tailnet. Sisyphus builds into the named profile `-p sisyphus` (see
`Claude/architecture.md` → GRUB); the others use the default profile.
**Every machine is deployed from Sisyphus (2026-10-05).** Asgard used to be
self-managed (`H_MODE=managed`, *Pull & switch* from its own `~/Dots`) and
`system-rebuild` refused to push to it; that mode is gone and Asgard is now an
ordinary push target. **Asgard's `~/Dots` has been deleted** — there is no second
checkout anywhere, so this repo is the only copy. See `Claude/deploy.md`.

**Check a change evaluates** (all four hosts, no build):
`nix eval --raw .#nixosConfigurations.<attr>.config.system.build.toplevel.drvPath`
for `rock-Sisyphus`, `kitkat-Elektra`, `rock-Asgard`, `rock-Apollo`.

## Directory Structure

```
flake.nix                 # inputs + flake-parts; import-tree loads Hosts/ and Modules/
.sops.yaml                # sops creation rules — MUST live at the repo root
Hosts/
  Sisyphus/               # system.nix, _hardware.nix
  Elektra/                # system.nix, _hardware.nix (facter), _disko.nix, facter.json
  Asgard/                 # system.nix, _hardware.nix (+ it87 fans), _disko.nix
  Apollo/                 # system.nix — the deployer/rescue ISO
Modules/
  Core/                   # base (every host incl. the server), locale, audio, polkit,
                          #   sops (+ sops-kitkat), nvidia, tailscale, flake-lib (mkHost)
  Boot/                   # grub (Sisyphus profiles), grub-celeste (Elektra), plymouth,
                          #   sddm (qylock theme picked by my.sddm.theme)
  Desktop/                # desktop (GUI packages + bits both compositors share), niri,
                          #   hyprland, noctalia, skwd (v2), luciole (Sisyphus),
                          #   rainglass (Sisyphus), rebuild-panel (Sisyphus),
                          #   thunar (Elektra), screenshot
  Shell/                  # zsh, starship, kitty, fastfetch, btop, git, navi,
                          #   deploy-tools (rock's admin scripts), sleepy-cat
  Apps/                   # helium, brave, vscodium, discord (Vesktop), spicetify
  Gaming/                 # steam (+ Millennium), rpcs3, sunshine, wolf, battlenet
  Server/                 # Asgard. default.nix (nixflix import, shared constants),
                          #   storage, arr, recyclarr, jellyfin, downloads, books, manga,
                          #   photos, files, network, eclipse, asgard-app, stats, ttyd, shopping,
                          #   requests, messages, minecraft (+ minecraft-servers, the list), phone-apps
                          #   (signs the Android apps) — all one nixosModules.server — plus
                          #   home-assistant, marsbar, and the _lib.nix / _plugs.nix (the one
                          #   smart-plug list) / _origins.nix / _phone-app.nix (the APK build)
                          #   helpers
Resources/                # static files the modules reference:
                          #   Asgard-App/ (rock's dashboard: asgard-app.py — which serves
                          #     MarsBar too — the page, mux.js, rain.js + rain.fs,
                          #     minecraft.js/.css, walls/, yggdrasil.png),
                          #   MarsBar-App/ (Kit-Kat's app: the page, garden/ pictures, icon),
                          #   Phone-App/ (both dashboards as Android apps: Main.java, manifest,
                          #     theme, adaptive icon, the offline screen, the signing cert),
                          #   Glance/ (the scripts BOTH apps share: cards.css, dash.js,
                          #   lights.js, eclipse.js, shopping.js, requests.js, messages.js; MarsBar only:
                          #   net.js; rock's only: tailscale-status.py),
                          #   HA-Bridge/, Asgard-Stats/, Eclipse-Control/, Network-Panel/,
                          #   Shopping-List/ (the shared list's backend),
                          #   Requests-List/ (her requests list's backend),
                          #   Messages/ (the two apps' messages backend),
                          #   Minecraft-Panel/ (the Minecraft drop-down's backend),
                          #   ESPHome/ (the bedside bulbs' firmware override + flash.sh —
                          #     run by hand from a workstation, NOT part of any rebuild),
                          #   Wolf-Bridge/ (Sisyphus), Rainglass/ (rain shader + its Quickshell
                          #     program + Rainlock's lock.qml + the WebGL preview page
                          #     it was tuned on),
                          #   Scripts/ (deploy-tools + lib/ui.sh),
                          #   Rebuild/ (system-rebuild's full-screen app, Python + Textual,
                          #     and its --json mode for the panel),
                          #   Noctalia-Plugins/rebuild/ (the system-rebuild panel, Luau —
                          #     Sisyphus; packaged by Modules/Desktop/rebuild-panel.nix),
                          #   Eclipse-Skin/ (Bingie layout overlay + eclipse-skin-push.sh —
                          #     re-run after any skin update or her layout reverts),
                          #   Eclipse-Box/ (the Pi's hand-made state: units, addon patches,
                          #     the Moonlight fork, keymaps; NOT applied automatically),
                          #   Fonts/, Spicetify-Text-Theme/, Steam-Glass-Theme/, Terminal-Images/
Secrets/                  # secrets.yaml (rock's hosts), kit-kat.yaml (her machine only),
                          #   phone-apps.yaml (the Android apps' signing key)
Claude/                   # topic docs
```

## The Machines

| System | Desktop | Entry Point | Where | Key Modules |
|--------|---------|-------------|-------|-------------|
| **Sisyphus** | Niri | `Hosts/Sisyphus/system.nix` | rock's desktop, AMD | niri, noctalia, skwd, luciole, rainglass, rebuild-panel, spicetify, wolf, sunshine, rpcs3, battlenet, deploy-tools, grub, sddm (nier-automata) |
| **Elektra** | Hyprland | `Hosts/Elektra/system.nix` | her machine, **NVIDIA** | hyprland, noctalia, skwd, nvidia, grub-celeste, sddm (women-umbrella), sops-kitkat, brave, sleepy-cat, deploy-tools (no admin); disko + facter |
| **Asgard** | headless | `Hosts/Asgard/system.nix` | media server | server (incl. rock's dashboard — the Asgard app on :8888 — the shared shopping list, her requests list, the messages and the Minecraft servers), home-assistant, marsbar; disko; systemd-boot |
| **Apollo** | Niri (live, not autostarted) | `Hosts/Apollo/system.nix` | USB stick | the deployer/rescue ISO — `Claude/deploy.md` |

Flake attributes are `<user>-<Host>`: `rock-Sisyphus`, `kitkat-Elektra`,
`rock-Asgard`, `rock-Apollo`. Sisyphus is the only machine on this disk; Elektra
and Asgard are separate hardware on the tailnet, pushed to with `--target-host`.

- **Every host:** locale, zsh, starship, git, fastfetch, btop.
- **Every installed host (not Apollo):** base.
- **Both desktops:** desktop, polkit, plymouth, sddm, audio, steam, kitty,
  helium, vscodium, noctalia, skwd, navi, spicetify, discord, tailscale.
- **File manager — they differ:** Sisyphus has **luciole**, Elektra has **thunar**
  (`Claude/luciole.md`). niri's Mod+E spawns a bare `file-manager` rather than a
  store path, because the binds are baked into one wrapped package shared with
  the Apollo ISO; **every niri host must define a `file-manager`** (Sisyphus in
  `Modules/Desktop/luciole.nix`, Apollo in its own host file) or Mod+E is dead.

**Displays (Sisyphus):** DP-2 (2560x1080 @ 144Hz primary, 8-bit) + HDMI-A-1
(1920x1080 @ 60Hz secondary). DP-2's 144Hz needs an explicit `mode` line — its
EDID advertises 60Hz as *preferred*. See `Claude/niri.md`. Elektra's monitors
(one pivoted) are in her host file under `my.hyprland.monitors`.

## Module Patterns

**Dendritic:** every `.nix` under `Hosts/` and `Modules/` is a flake-parts module,
auto-imported by import-tree. A module defines `flake.nixosModules.<name>` holding
both the NixOS and the Home Manager config for one feature. Hosts list modules by
**name**, so the folder a file sits in doesn't matter to Nix.

- **CRITICAL: new `.nix` files need `git add`** — import-tree only sees git-tracked files.
- **`_`-prefixed paths are skipped by import-tree** (`Hosts/*/_hardware.nix`,
  `_disko.nix`, `Modules/Server/_lib.nix`) — use them for plain NixOS modules and
  helpers you import by path.
- **Several files may define the same `nixosModules.<name>`; they merge** (that's how
  `Modules/Server/*.nix` all form `nixosModules.server`).
- **Hosts are built with `self.lib.mkHost`** (`Modules/Core/flake-lib.nix`), which
  wires Home Manager and hands every module `inputs`, `activeUser`, `hostName` and a
  single shared `pkgs-unstable`. Don't `import inputs.nixpkgs-unstable` in a module.
- Per-host knobs are `my.*` options declared by the module they configure
  (`my.hyprland.*`, `my.noctalia.*`, `my.sddm.theme`, `my.steam.millennium`, …).

**wrapper-modules:** used for Niri only — a wrapped package with its config baked in
via `perSystem`. See `Claude/architecture.md`.

## Flake Inputs

- `nixpkgs@nixos-26.05` (stable) + `nixpkgs-unstable`
- `home-manager@release-26.05`
- `flake-parts` + `import-tree` — modular flake organization
- `wrapper-modules` — wraps niri with its settings baked in
- `noctalia` — desktop shell (follows nixpkgs-unstable)
- `skwd-wall-v2` — wallpaper selector v2/Rust (`github:liixini/skwd-wall/nix`), Sisyphus + Elektra. **Never add `nixpkgs.follows`** — the binaries are autoPatchelf'd against upstream's pinned nixpkgs, and matching it keeps our derivations hash-identical to upstream's published store paths
- `luciole` — noctalia-dev's native Wayland file manager, **Sisyphus only** (`Claude/luciole.md`). Not in nixpkgs, so it is a **from-source build with no cache**, and it rebuilds gdk-pixbuf + librsvg on the way. **Never add `nixpkgs.follows`** — upstream pins gdk-pixbuf to 2.44.6 for the Glycin 2.1 API, and that override is only correct against the glycin in the nixpkgs it pins
- `qylock` — SDDM greeter themes (only the one picked by `my.sddm.theme` is copied)
- `helium` — browser (github:amaanq/helium-flake, not in nixpkgs)
- `spicetify-nix` — declarative Spotify theming
- `millennium` — Steam client CSS/JS injector (`?dir=packages/nix`). **Never add `nixpkgs.follows`** — upstream's pinned nixpkgs is load-bearing for a Bun FOD hash
- `sops-nix` — encrypted secrets with age keys
- `disko` — declarative disk partitioning (Elektra, Asgard)
- `nixflix` — declarative media server (arr stack + Jellyfin + Seerr), Asgard only
