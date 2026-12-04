# Minecraft servers on Asgard

Added 2026-12-04. Any number of Minecraft servers, each its own container on Asgard.

| File | What |
|------|------|
| `Modules/Server/minecraft-servers.nix` | **the server list — the file you edit** |
| `Modules/Server/minecraft.nix` | the machinery: `my.minecraft.instances` options, containers, backups, the `minecraft` command, the `minecraft-panel` service |
| `Resources/Minecraft-Panel/minecraft-panel.py` | the dashboard's backend (:9559) — live state + the buttons |
| `Resources/Glance/minecraft.js` + `minecraft.css` | the **Minecraft** page on Asgard's Glance |

Both are part of `nixosModules.server`, so nothing in `Hosts/Asgard/` changes. Deploy with
`system-rebuild rock Asgard`.

## The image — a community project, not ours

Every server is **[itzg/minecraft-server](https://github.com/itzg/docker-minecraft-server)**,
the standard community Minecraft image. It does the hard parts itself at start-up:

- installs Vanilla / Paper / Purpur / Fabric / Quilt / Forge / **NeoForge** (`TYPE`, `VERSION`);
- downloads mods by name from **Modrinth** (`MODRINTH_PROJECTS`, dependencies resolved) and
  **CurseForge** (`CURSEFORGE_FILES`, dependencies *not* resolved). A CurseForge API key is
  **baked into its Java 17+ images**, so no key or sops secret is needed;
- installs whole **modpacks** from either site (`TYPE=MODRINTH` / `AUTO_CURSEFORGE`);
- shuts the server down cleanly and gives a console (`rcon-cli`, password generated inside).

Our options are a thin, typed layer over its environment variables; `extraEnv` reaches
everything else in its `docs/variables.md`.

**Pinned by multi-arch INDEX digest**, release **2026.11.1**, one pin per Java version
(`images` in `minecraft.nix`). The Java a server needs follows its game version:

| Game version | `java` |
|---|---|
| 26.x | `"25"` |
| 1.20.5 – 1.21.x (**NeoForge 1.21.1**) | `"21"` |
| 1.17 – 1.20.4 | `"17"` |
| Forge older than 1.18 | `"8"` |

The bump command is in the comment above `images`. ⚠ The `java8` image has **no** baked-in
CurseForge key — CurseForge mods/packs on it need `CF_API_KEY` in `extraEnv` (via a file).

## The `dragons` server

NeoForge **1.21.1**, Java 21, 6 GB heap, port **25565**, **public**, **no whitelist** (rock's
call, 2026-12-04), `allowFlight` on (riding dragons is "flying").

| Mod | From | NeoForge 1.21.1 build (as found 2026-12-04) |
|---|---|---|
| Create | CurseForge `create` | 6.0.x (6.0.9 Jan 2026; 6.0.10 newer) |
| Book of Dragons | CurseForge `book-of-dragons` (project 1413424) | `bookofdragons-1.4.1-1.21.1.jar` (file 9501968, 2026-11-07); a 1.4.2 may exist |
| Immersive Portals (NeoForge port) | Modrinth `immersive-portals-neoforge` | 6.0.6 — a **beta**, hence `:beta` in the list |

⚠ **Found by web search, not by the APIs** — the session that wrote this could not reach
Modrinth or CurseForge directly. Unverified until the first start:

- **Dependencies.** Modrinth fetches Immersive Portals' itself. CurseForge does not: if Book
  of Dragons needs a library (GeckoLib is the usual one), the start **stops and names it** in
  `minecraft logs dragons`. Add its slug to `mods.curseforge` and deploy.
- **"Not allowed to be downloaded by third parties."** A CurseForge author can forbid API
  downloads. If one does, the log says so; drop that jar into `/var/lib/minecraft/dragons/mods/`
  by hand and take it out of the list (hand-placed jars are left alone).
- **Immersive Portals + Create.** No report of base Create clashing with the port; the reports
  are about Create *add-ons* (Aeronautics/Simulated) and Iris. A clash would crash the FIRST
  start, before anyone plays. Fallback: the [community edition](https://www.curseforge.com/minecraft/mc-mods/neoportals),
  tested with Create 6.0.10 on NeoForge 21.1.228. Cosmetic risk only: Create's moving parts
  (Flywheel) may not draw when seen *through* a portal.

**Versions float**: with no pin, each start takes the newest file for 1.21.1 + NeoForge, so a
restart can update a mod. Once it works, freeze it: `minecraft mods dragons` names the jars;
pin with `create:<fileId>` / `book-of-dragons@1.4.1` (CurseForge) or
`immersive-portals-neoforge:6.0.6` (Modrinth), and `loaderVersion = "21.1.x"`.

### What each player needs

The **same** mods on their own Minecraft: a NeoForge **1.21.1** instance (Prism Launcher, the
CurseForge app, or the Modrinth app) with Create, Book of Dragons and Immersive Portals —
versions as `minecraft mods dragons` lists them — plus whatever libraries those pulled in.
A missing or mismatched mod shows on joining as a "mod rejections" / missing-mods screen.

## Letting friends in — the router port forward

`public = true` makes the server listen on every interface. The rest is the router (TP-Link
HomeShield), **not in this repo**:

1. **Port forward**: TCP **25565** → Asgard's LAN address, port 25565. (Asgard's LAN IP: the
   router's client list, or `ip -4 addr show enp3s0` on Asgard. Give Asgard a DHCP
   reservation so the forward never points at the wrong box.)
2. **Is there a public IP at all?** Compare the router's WAN IP with what
   `curl -4 ifconfig.me` says. Different, or a WAN IP in `100.64–100.127.x.x` or `10.x` =
   **CGNAT**, and no forward can work; the way round is a relay such as playit.gg.
3. **The address friends type** is the home's public IP. It can change when the router
   reconnects. For a name that follows it: a DNS-only (grey cloud) `A` record such as
   `mc.bifrost-vault.com` — Cloudflare's proxy does not carry Minecraft — kept current by a
   DDNS updater (not built yet). Tailnet devices can always use `asgard:25565`.

**Testing from inside the house** with the public IP needs the router to support NAT
loopback; `asgard:25565` (tailnet) or the LAN IP always works.

⚠ **No whitelist + an open port.** Online mode is on (only real Minecraft accounts), but
scanners find open servers within days, and anyone can join and grief. One line closes it:
`whitelist = [ "Name1" "Name2" ];` (then ONLY those, kept in sync each start). Making someone
an admin: `minecraft cmd dragons op <name>`, or `ops = [ … ];`.

## The `minecraft` command (on Asgard)

```
minecraft                          the servers: running?, address, who's on
minecraft start|stop|restart NAME
minecraft console NAME             server commands (op, say, whitelist…); Ctrl-D leaves
minecraft cmd NAME COMMAND…        one command:  minecraft cmd dragons op Steve
minecraft logs NAME                follow the log (journalctl -u podman-minecraft-NAME)
minecraft mods NAME                the mod jars installed — what players need too
minecraft backup [NAME]            back up now
minecraft restore NAME [latest|FILE]
```

From Sisyphus: `ssh -t asgard minecraft …`. It re-runs itself under sudo (containers are root's).

## The dashboard — the Minecraft page (Asgard's Glance only)

Added 2026-12-04. A **Minecraft** page on the admin Glance (`asgard:8888`, between Eclipse and
Power), **not** on MarsBar (rock's call). The page exists only while some server has
`enable = true` (`glance.nix`: `minecraft = lib.any …`), and so does its script.

One block per server, live over SSE:

- **What it is** — the phase (*Running · Starting · Running, not answering · Crashed —
  restarting · Stopped — backing up · Stopping · Off · Failed*), uptime, MOTD, the server icon
  if the world has one, players on and their names. ⚠ "Running" is the **ping**, not the unit:
  podman's unit is *active* the moment the container starts, long before the world loads. Only
  the Server List Ping (the one the game's multiplayer list sends) says players can join — so a
  server whose unit is up but that doesn't answer reads *Starting*, and *Running, not answering*
  once its log has said `Done`. *Stopped — backing up* is the stop backup (`ExecStopPost`).
- **The addresses** — *Friends type* (the home's public IP, from the last speed test: Ookla
  records the address the internet sees — `/var/lib/speedtest/latest.json`) with **Copy** and
  **Test**, and the tailnet address. **Test** pings the server *through the public IP*: it only
  answers if the router forwards the port, and from inside the house only if the router does
  NAT loopback, so a fail from home is not proof the forward is broken.
- **Players · Memory · CPU · Ping** tiles — memory is the container cgroup's working set against
  its cap (heap +25% +1 GB), CPU is a share of the whole machine.
- **Start · Stop · Restart · Back up now**. With anyone online, Stop and Restart want a **second
  tap** within 4 s. *Back up now* runs `minecraft-backup@NAME.service` — the same script as the
  nightly one, behind a `flock` so it can't collide with it.
- **Console** — one command, sent through `rcon-cli` (`op Steve`, `say hi`, `time set day`; a
  leading `/` is dropped). The answer shows under it.
- Folds: **Log** (the last 40 lines of the container's journal; it opens by itself while the
  server starts, crash-loops or fails, unless you closed it this visit), **Mods** (the
  Modrinth/CurseForge lists and the installed jars, plus **a zip of every jar** to hand to
  players — `/mods/NAME.zip`), **Backups** (the newest six, with the `minecraft restore`
  line). **Restore is deliberately not a button** — it replaces a world.

**The backend: `minecraft-panel`**, :9559, stdlib Python, root (it starts units, execs into
containers, and reads the 0750 worlds — like network-panel). Its server list is the same
catalogue JSON the `minecraft` command reads. `GET /events` (SSE: `init`, then `state` at most
~once a second, `ping` every 15 s), `GET /api`, `GET /mods/NAME.zip`, and the POSTs
`/start|stop|restart|backup|probe|cmd/NAME` (all need `X-Dash: 1`; CORS only for the
**`:8888`** origins in `_origins.nix`). It polls unit state + load every 3 s and pings every
6 s **only while a page is connected**; the log followers (`journalctl -f`, one per server) run
always, so a page opened mid-start shows how far it got.

⚠ It **refuses any client outside the tailnet (100.64.0.0/10) and loopback**, on top of 9559
being in no `allowedTCPPorts`: `podman0` is a **trusted** firewall interface on Asgard
(`Modules/Server/default.nix`), so without that check any container — the public, modded
Minecraft server included — could drive it. See the gotcha below.

## Worlds and backups

- **Live**: `/var/lib/minecraft/<name>` on the NVMe (fast; the data drives may sleep), owned by
  the `minecraft` user, **uid/gid 25565** (fixed: the image is told the numbers).
- **Backups**: `/data/.state/backups/minecraft/<name>/<name>-<when>.tar.zst` + `latest.tar.zst`,
  on the 8TB, which a reinstall never formats. **14** kept per server. Taken **nightly at 04:41**
  (`minecraft-backup.timer`) and on **every stop** (`ExecStopPost`) — so each deploy that
  changes a server leaves a snapshot from just before, the one to go back to if a new mod
  version breaks the world. A stopped, unchanged world makes no new copy. A running one is
  `save-off` + `save-all flush` first; if it will not answer yet it is skipped, not copied torn.
- Left out of a backup: `libraries/`, `versions/`, caches, logs — the image re-downloads them.
- **A fresh install restores itself**: an empty server folder is refilled from `latest` before
  the server starts.
- `minecraft restore NAME latest` stops it, moves the current world aside to
  `NAME.replaced-<when>`, unpacks, and starts it.
- Turning a server off (`enable = false`) or deleting its entry **never** deletes its world.

## Adding a server

Copy an entry in `minecraft-servers.nix` and give it its **own port** (an assertion catches
duplicates). The commented examples there cover a vanilla server and a CurseForge modpack. A
modpack picks its own loader — leave `loader` unset with `modpack.*`. Non-default ports need
`:port` in the address, and their own router forward if public. `autoStart = false` keeps a
server off until `minecraft start NAME`. Watch RAM: each running server holds its heap
(`memory`) plus overhead, and the container is capped at heap +25% +1 GB.

## Gotchas

- ⛔ **A podman-published port is NOT gated by the NixOS firewall.** Podman forwards it with a
  DNAT rule in `PREROUTING`, which the firewall's `INPUT` rules never see. So a private server
  is **bound to the tailnet address** (`100.126.205.100:<port>`), and that bind is the gate;
  for public servers the `allowedTCPPorts` entry on the LAN NIC only documents the intent.
  ⚠ The same applies to the **other containers** published as `"<port>:<port>"` (Audiobookshelf
  13378, Shelfarr 5056, FileBrowser 8081): they are very likely reachable from the **LAN**
  despite being listed "Tailscale only". Not changed here; check from a LAN-only device.
- **Private servers wait for Tailscale** at start (`minecraft-wait-for-tailnet`, up to 2 min):
  binding an address that is not up yet fails, and systemd's quick retries give up.
- **Stop timing.** Podman's default is 10 s before SIGKILL — a world mid-save. Here: the image
  waits `STOP_DURATION` 120 s, `--stop-timeout` 150 s, unit `TimeoutStopSec` 300 s (the stop
  backup runs inside that too).
- An **empty** `MODRINTH_PROJECTS`/`CURSEFORGE_FILES` tells the image to remove every mod it
  installed; the module only sets them when the list has something in it. Removing the LAST
  mod from a list therefore leaves its jar — delete it from `mods/` by hand.
- `version = "LATEST"` (the default) upgrades the world on the next restart after every
  release, and worlds never go back — pin a version.
- **First start is slow** (loader install + every mod download); `minecraft logs NAME` shows it.
- ⚠ **A container can reach every service on Asgard.** `podman0` is in
  `networking.firewall.trustedInterfaces`, so anything inside a container — and a public,
  modded Minecraft server runs code from a dozen mod authors and faces the internet — can open
  ha-bridge, eclipse-control, network-panel, shopping-list, … at the bridge's gateway address,
  exactly as the tailnet can. minecraft-panel checks the client address itself; the others
  don't. The real fix (not done): give the Minecraft containers **their own podman network**
  that is not a trusted interface, with only its published port let in.
- **Logs**: the container's output is in the journal under the container's own identifiers, not
  only the unit, so both the panel and `minecraft logs` match `_SYSTEMD_UNIT`, `UNIT` **and**
  `CONTAINER_NAME=minecraft-NAME`.

## Not done yet

- No DDNS for the public address (the dashboard shows the current IP, from the speed test).
- The Minecraft containers still sit on the trusted `podman0` bridge (see Gotchas).
- Untested on the real Asgard: everything above was built and evaluated, and the panel run
  against a fake server, but not deployed.
