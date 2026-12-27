# Minecraft servers on Asgard

Added 2026-12-04. Any number of Minecraft servers, each its own container on Asgard.

| File | What |
|------|------|
| `Modules/Server/minecraft-servers.nix` | **the server list — the file you edit** |
| `Modules/Server/minecraft.nix` | the machinery: `my.minecraft.instances` options, containers, backups, the `minecraft` command, the `minecraft-panel` service |
| `Resources/Minecraft-Panel/minecraft-panel.py` | the dashboard's backend (:9559) — live state + the buttons |
| `Resources/Asgard-App/minecraft.js` + `minecraft.css` | the **Minecraft** drop-down at the foot of the Asgard app's *Server → System* (`Claude/asgard-app.md`) |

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

NeoForge **1.21.1**, Java 21, **10 GB** heap (container capped at 13 GB; Asgard has 31 GB and
~19 GB free, so it fits but leaves less room for a Jellyfin transcode), port **25565**,
**public**, **no whitelist** (rock's call, 2026-12-04), `allowFlight` on (riding dragons is
"flying").

**Started by hand** (`autoStart = false`, rock, 2026-12-27): neither a reboot nor a deploy brings it
up. Start it with *Server → System → Minecraft → Start* in the Asgard app, or
`ssh -t asgard minecraft start dragons`. It then runs until it is stopped or Asgard restarts; a
deploy leaves a running one running, or restarts it if its own settings changed. While it is off the
app says *Off* and nothing goes under *Needs attention*, which lists failed units only; the nightly
backup finds the world unchanged and passes.

⛔ **Terralith means a new world.** It rewrites overworld generation and applies only to chunks
generated from then on, so adding it to a world with terrain already in it leaves a hard seam —
and **Terralith cannot be removed again**. So `dragons` was given a world of its own,
`extraEnv.LEVEL = "terralith"`; the original `world/` folder is still there, untouched, and
dropping that line goes back to it. Terralith 2.6+ **hard-depends on Lithostitched**, which is
listed beside it (Modrinth would resolve it anyway). ⚠ Terralith's Modrinth project is typed
*datapack* even though it publishes a NeoForge jar — if the image fetches a `.zip` datapack
instead, take Terralith from **CurseForge `terralith`** (a mod there) and leave `lithostitched`
on Modrinth. **Terratonic is not needed**: it is only for the *datapack* versions of
Terralith + Tectonic; the **mod** versions are directly compatible.

| Mod | From | What the first start actually fetched (2026-12-04) |
|---|---|---|
| Create | CurseForge `create` | `create-1.21.1-6.0.10.jar` (brings Flywheel, Ponder, Registrate inside it) |
| Book of Dragons | CurseForge `book-of-dragons` | `bookofdragons-1.4.2-1.21.1.jar` |
| **FAUNA Engine** | CurseForge `fauna-engine` | Book of Dragons' library — **see below** |
| Immersive Portals (NeoForge port) | Modrinth `immersive-portals-neoforge:beta` | `immersive_portals-6.0.7-all.jar` + `cloth-config-15.0.140-neoforge.jar`, which Modrinth pulled in by itself |

Loader: **NeoForge 21.1.268** on Minecraft 1.21.1. Create + Immersive Portals loaded together
with no clash, so the `neoportals` fallback was not needed.

### ⛔ The first start died: FAUNA Engine

Exactly the predicted CurseForge-dependency miss, but it is **FAUNA Engine**, not GeckoLib:

```
- Mod bookofdragons requires faunaengine 1.3 or above
  Currently, faunaengine is not installed
```

The image had already warned, 48 s earlier and in the same log, with the slug to use:

```
WARN : The mod file 'bookofdragons-1.4.2-1.21.1.jar' depends on mod project 'FAUNA Engine'
       at https://www.curseforge.com/minecraft/mc-mods/fauna-engine, but it is not listed
```

So **when a CurseForge mod is missing a dependency, `minecraft logs NAME` names it twice** —
once as a `WARN` from mc-image-helper with the project slug (grep for `depends on mod project`),
and once as the crash. The slug from the WARN is the one to paste into `mods.curseforge`.
Fixed by adding `"fauna-engine"` (it has no dependencies of its own).

⚠ Still unproven: **"not allowed to be downloaded by third parties."** A CurseForge author can
forbid API downloads; all four of ours allow it. If one ever does not, the log says so — drop
that jar into `/var/lib/minecraft/dragons/mods/` by hand and take it out of the list
(hand-placed jars are left alone).

**Versions float**: with no pin, each start takes the newest file for 1.21.1 + NeoForge, so a
restart can update a mod. Once it works, freeze it: `minecraft mods dragons` names the jars;
pin with `create:<fileId>` / `book-of-dragons@1.4.1` (CurseForge) or
`immersive-portals-neoforge:6.0.6` (Modrinth), and `loaderVersion = "21.1.x"`.

### What each player needs

The **same** mods on their own Minecraft: a NeoForge **1.21.1** instance (Prism Launcher, the
CurseForge app, or the Modrinth app) with Create, Book of Dragons + FAUNA Engine, Immersive
Portals and Terralith + Lithostitched — versions as `minecraft mods dragons` lists them — plus
whatever libraries those pulled in. The dashboard's **Mods** fold has **a zip of every jar**
(`/mods/dragons.zip`) to hand over, which is easier than matching versions by hand.

⚠ On rock's own Sisyphus that means a **separate Prism instance** — the `Create+` one there is
Minecraft **1.16.5 + Forge**, a different game version entirely, and cannot join. Prism needs
one JDK per era and cannot download its own on NixOS (an unpatched JRE will not run), so
`Modules/Desktop/desktop.nix` lists `jdk25 jdk21 jdk17 jdk8` — 1.21.1 → 21, before 1.17 → 8.
The instance **`Dragons (Asgard)`** was made for it on 2026-12-04: NeoForge 21.1.268 on 1.21.1,
6 GB, in `~/.local/share/PrismLauncher/instances/Dragons`.

### `minecraft-mods` — keeping the client in step

```
minecraft-mods                   # the dragons server -> the Dragons instance
minecraft-mods SERVER INSTANCE   # any other pair
minecraft-mods --list            # the Prism instances this machine has
```

`Resources/Scripts/minecraft-mods.sh`, an admin `deploy-tools` command (Sisyphus only). It
pulls the panel's `/mods/<server>.zip` — exactly what the container has in `/data/mods` — and
makes the instance match. **Run it after every deploy that changes the mod list**, because the
server's versions **float**: with nothing pinned each start takes the newest file for 1.21.1,
so a restart can move Create on and a client one version behind is refused with a "mod
rejections" screen. It **deletes nothing** and **never touches a client-only mod**: it only
replaces a jar the server has a different version of (the old one goes to
`mods.replaced-<when>/`) and adds ones the server has that the instance lacks. ⚠ An earlier
draft moved everything the server didn't have into `mods.yours/`, which would have silently
switched off Sodium, Iris, JEI and the rest — a mods folder is the client's, not a mirror.
Tailnet only; the panel refuses everything else.

### ⛔ Immersive Portals vs Sodium 0.8 — crash on joining

2026-12-05. The client reached the title screen, then **crashed the moment it joined**:

```
Mixin apply for mod immersive_portals_core failed
  imm_ptl_compat.mixins.json:sodium.MixinSodiumOcclusionCuller
Caused by: ClassMetadataNotFoundException:
  net.caffeinemc.mods.sodium.client.render.chunk.occlusion.OcclusionCuller$Visitor
```

Immersive Portals **6.0.7**'s Sodium-compat mixin targets `OcclusionCuller$Visitor`, an inner
class **Sodium 0.8.x promoted to a top-level interface**. The mixin only applies when
`RenderSectionManager` is constructed — i.e. on world load — so **the launch looks perfectly
healthy and it dies at the join**. [Known upstream, unfixed](https://github.com/iPortalTeam/ImmersivePortalsMod/issues/1757);
[the same crash in another pack](https://github.com/cybersicilian/friendsgiving-mc-27/issues/425).

✅ **Fixed with the compat fork** (2026-12-05) — rock wanted portals *and* shaders, and
dropping Sodium would have cost both Iris and the frame rate. The Dragons instance now runs
[**Immersive Portals — Sodium/Iris/DH Compat Fork**](https://www.curseforge.com/minecraft/mc-mods/immersive-portals-sodium-iris-dh-compat-fork)
(`immersive-portals-neoforge-compat-fork-6.0.7.jar`, CurseForge project 1611989 file 8441189,
Apache-2.0) in place of the stock jar, with Sodium and Iris back on.

**Why it is safe to mix with the server's stock jar**: the fork declares the *same three mod
ids at the same version* — `immersive_portals_core`, `q_misc_util`, `imm_ptl`, all `6.0.7` —
so the handshake (`ImmPtl config packet. Server mod version: 1.0.0`) matches. ⭐ And the fix
is verifiable without running anything: decompile-free, just compare which Sodium classes each
jar's `MixinSodiumOcclusionCuller.class` names —

```
stock:  …occlusion/OcclusionCuller   …occlusion/OcclusionCuller$Visitor   ← the dead one
fork:   …occlusion/OcclusionCuller
```

⚠ The fork lives **only on CurseForge** — upstream has had no commits in over a year, and its
changes are an unmerged PR ([ImmersivePortalsModForNeo#71](https://github.com/iPortalTeam/ImmersivePortalsModForNeo/pull/71)).
Nobody has audited the jar beyond that metadata check.

The stock jar is kept beside it as `immersive_portals-6.0.7-all.jar.disabled`. ⛔ **That is
load-bearing**: `minecraft-mods` skips any server jar it finds a `.disabled` twin of, because
re-adding the stock one would give two mods with the same id and a crash. Delete the
`.disabled` file and the next sync quietly reinstates the clash.

### What Immersive Portals then says in chat

Once it loads, IP warns about the rest of the mod list **in chat, not the log** — none of
these is a crash, and the first is the only one that matters:

- ⚠ **Bobby** — *"incompatible with mod Bobby. Major issues will occur. You should uninstall
  one of the two mods."* ⭐⭐ **Read the issue before believing the wording.**
  [#953](https://github.com/iPortalTeam/ImmersivePortalsMod/issues/953) was opened by qouteall
  in **Jan 2022** with a body that is just a link to Bobby's CurseForge page; the only concrete
  symptom anyone ever reported is *"render distance reverts from 64 to 32"*, plus two "me too"
  comments in 2024. **No crash, no corruption, nothing server-side** — and the repo was
  archived Apr 2026, so the warning is a hardcoded 2022 blocklist entry that will never be
  revisited. Bobby's own README doesn't mention Immersive Portals at all.
  **Bobby is purely client-side** (it caches chunks in `.minecraft/.bobby` and draws them past
  the server's view distance) — it cannot write to the world or affect other players. Worst
  realistic case is a visual oddity near a portal or a client crash, plus a junk local cache
  that `rm -rf .minecraft/.bobby` clears. ✅ So on Sisyphus it is **left ON** (2026-12-05,
  rock's call) — the honest answer was "try it", not "uninstall one".
  ⭐ It is actually earning its place here: we set no `VIEW_DISTANCE`, so the server runs the
  image default of **10** while the client renders **12** — Bobby fills the gap. The
  conflict-free alternative, if it ever does misbehave, is `extraEnv.VIEW_DISTANCE` on the
  server, which helps every player instead of just the one with the mod.
- ⚠ **The shaderpack** — *"The current shaderpack is incompatible … portal rendering may be
  very broken"*, alongside the generic *"portal rendering mostly works with most shaders …
  if there is blurring when looking at a portal, turn off TAA and Motion Blur"*. Shaders and
  portals are an inherent trade; the TAA/Motion Blur switches are in the shaderpack's own
  options, not Iris's.
- ⚠ **Create** — *"sometimes some contraptions will be invisible"*. Cosmetic, and only through
  a portal: Flywheel's instanced rendering, exactly the risk the first draft of this doc
  predicted.
A missing or mismatched mod shows on joining as a "mod rejections" / missing-mods screen.

## Letting friends in — the router port forward

`public = true` makes the server listen on every interface. The rest is the router (TP-Link
HomeShield), **not in this repo**:

1. **Port forward**: TCP **25565** → Asgard's LAN address, port 25565. (Asgard's LAN IP: the
   router's client list, or `ip -4 addr show enp3s0` on Asgard. Give Asgard a DHCP
   reservation so the forward never points at the wrong box.)
2. ⛔⛔ **Is there a public IP at all? There is NOT — this house is behind CGNAT**
   (2026-12-05). The forward was entered correctly (Minecraft → 192.168.0.226 : 25565, TCP,
   enabled) and a public port check still says **closed**:
   `{"host":"163.53.146.96","check":[{"port":25565,"status":false}]}` — with 80 and 443 closed
   too, while Asgard sits there on `0.0.0.0:25565`. The ISP is **Exetel / Superloop**, whose
   residential NBN plans are **CGNAT by default**.
   ⭐⭐ **`curl -4 ifconfig.me` CANNOT detect CGNAT, and reading it as proof was the mistake
   that sent us down this path.** Behind CGNAT that command still returns an ordinary public
   address — the carrier's, shared between customers. The `100.64–100.127.x.x` address lives
   on **the router's own WAN interface**, which is the only place worth looking. ⚠ UPnP is off
   here, so the usual `GetExternalIPAddress` SSDP trick gets no answer; it has to be read off
   the router's status page by hand.
   **The fix is with the ISP, not the router**: Exetel → My Exetel → *Services* → *Manage
   Service* → *Manage IP* tab → request **CG-NAT opt-out** (or ask on their chat). It is free
   and gives a **dynamic** public IP — Exetel's residential CIS says static is unavailable —
   after which the existing forward starts working untouched. Dynamic is exactly why the DDNS
   entry below matters. Failing that, a relay such as playit.gg.
3. **The address friends type** is the home's public IP. It can change when the router
   reconnects. For a name that follows it: a DNS-only (grey cloud) `A` record such as
   `mc.bifrost-vault.com` — Cloudflare's proxy does not carry Minecraft — kept current by a
   DDNS updater (not built yet). Tailnet devices can always use `asgard:25565`.

**Testing from inside the house** with the public IP needs the router to support NAT
loopback; `asgard:25565` (tailnet) or the LAN IP always works.

### ✅ The way in that works: IPv6 (2026-12-05)

IPv4 is CGNAT'd and can never be forwarded, but **IPv6 is not NATted at all** — every machine
here has a globally routable address. (v6 itself was "broken" for months for an unrelated
reason: see `Hosts/Asgard/system.nix` → the IPv6 block.) ✅ **Verified working 2026-12-05.**

**The address to give people:**

```
mc.bifrost-vault.com
```

A Cloudflare **AAAA** record on rock's own domain → Asgard's v6 address. ⛔ **Proxy status must
be "DNS only" (grey cloud)** — Cloudflare's proxy carries HTTP(S) only and silently drops
Minecraft. A bracketed literal works too (`[2401:…]:25565`) but the name is what friends get,
and it means a prefix change is one DNS edit instead of telling everybody.
⚠ `hs.bifrost-vault.com` in the same zone still points at `2400:a844:…`, the **Leaptel**
prefix — dead since the October ISP change. Nothing here depends on it; fix or delete it.

Three parts, all verified working:

1. **Asgard is dual-stack again** — the `enableIPv6 = false` in its host file is gone; it was
   only ever treating the symptom of the router's stale PPPoE credentials.
2. **A v6 relay per public server** — `minecraft-v6-<name>.socket` on `[::]:25565`, proxying
   to the container's v4 port, because ⛔ **podman publishes IPv4 ONLY** and a v4-only podman
   network cannot be DNAT'd to from v6 (no v6→v4 NAT exists in the kernel). Measured before
   the fix: v4 OPEN, v6 `ConnectionRefusedError`. Long comment beside the firewall rules in
   `minecraft.nix`. ⚠ The server sees every IPv6 player as `127.0.0.1`, so `/ban-ip` cannot
   separate them — name bans are unaffected (online mode).
3. **A router rule** — *Advanced → Security → IPv6 Firewall → Firewall Rules*: Custom,
   `Minecraft V6`, Internal IP = Asgard's v6 address, port 25565, TCP. ⭐ It is an **allow**,
   not a forward: with no NAT there is no external/internal port pair.

⛔⛔ **The client is the last trap, and it looks exactly like a server fault.** Minecraft
reported *"connect(..) failed: Address family not supported by protocol"* against a perfectly
working server, because **PrismLauncher launches the game with `java.net.preferIPv4Stack=true`**
— the JVM then physically cannot open an IPv6 socket. ⚠ The string is **not** in Prism's jars
or its binary, so grepping for it finds nothing; the evidence is in the game's own
`debug.log`: `[io.netty.util.NetUtil]: -Djava.net.preferIPv4Stack: true`.
✅ Fixed per-instance — *Edit → Settings → Java → Java arguments*:
`-Djava.net.preferIPv4Stack=false`. (`preferIPv6Addresses=true` was also set but does nothing
while the name has only an AAAA; it would start to matter if an A record is ever added.)
⚠⚠ **Any friend on Prism/MultiMC needs the same argument.** The official Mojang launcher does
not set the flag and is unaffected.

⭐ **Prove the plumbing without the game.** A bare JVM settles server-vs-client in seconds and
was what isolated this:
```
jdk/bin/java -e  // InetAddress.getAllByName + new Socket().connect(…, 25565)
  preferIPv4Stack = null      ← the JDK does not set it; Prism does
  connect mc.bifrost-vault.com:25565 -> OK
```

⭐⭐ **Testing this from the LAN proves nothing about the router rule** — two hosts on the same
/64 talk directly and never traverse the WAN firewall. The only honest tests are a phone on
mobile data (Australian carriers are v6-native) or somebody else's connection.
⚠ The address depends on Exetel's delegated prefix: if that changes, the address changes **and
the router rule stops matching**. Same class of problem as the missing DDNS below.
⚠ It only reaches friends who **have** IPv6. The Exetel CGNAT opt-out remains the fix that
covers everyone.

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

## The dashboard — the Minecraft drop-down (rock's app only)

Added 2026-12-04 as a page on the admin Glance; since **2026-12-10** it is a **drop-down at the
foot of the Asgard app's *Server → System*** (`asgard:8888`, `Claude/asgard-app.md`), the Glance
being gone. **Not** on MarsBar (rock's call). It exists only while some server has
`enable = true` (`asgard-app.nix`: `minecraft = lib.any …` — that also decides the `/mc-api`
mount and whether `minecraft.js` is served at all). Folded, its summary line says how the
server is (*dragons · Running · 2 of 10 on*; with several, how many run and how many are in
trouble); open, it is the block below, unchanged from the old page.

One block per server, live over SSE:

- **What it is** — the phase (*Running · Starting · Running, not answering · Crashed · Crashed —
  restarting · Stopped — backing up · Stopping · Off · Failed*), uptime, MOTD, the server icon
  if the world has one, players on and their names. ⚠ "Running" is the **ping**, not the unit:
  podman's unit is *active* the moment the container starts, long before the world loads. Only
  the Server List Ping (the one the game's multiplayer list sends) says players can join — so a
  server whose unit is up but that doesn't answer reads *Starting*, and *Running, not answering*
  once its log has said `Done`. *Stopped — backing up* is the stop backup (`ExecStopPost`).
  ⛔ *Crashed* is **read off the log, not the unit** — see the gotcha below: a server that
  cannot load its mods exits **0**, so systemd and the dashboard both saw a clean stop and the
  block read *Off*, exactly like `minecraft stop` (2026-12-04, the FAUNA Engine miss). The
  panel now takes the **last** of `Done (…s)!` / a crash marker in the log, gated to the run
  systemd last started (`ActiveEnterTimestampMonotonic`, which survives the stop), and
  `minecraft` does the same for its `crashed` column. ⚠ The markers are in **two files** —
  `minecraft-panel.py` (`READY`/`CRASHED`) and `minecraft.nix` (`crashed()`) — keep them in step.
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
`/start|stop|restart|backup|probe|cmd/NAME` (all need `X-Dash: 1`; **no CORS at all** — the app
reaches it same-origin through its `/mc-api` mount, so `DASH_ORIGINS` is empty). It polls unit state + load every 3 s and pings every
6 s **only while a page is connected**; the log followers (`journalctl -f`, one per server) run
always, so a page opened mid-start shows how far it got.

⚠ It **refuses any client outside the tailnet (100.64.0.0/10) and loopback**, on top of 9559
being in no `allowedTCPPorts`: `podman0` is a **trusted** firewall interface on Asgard
(`Modules/Server/default.nix`), so without that check any container — the public, modded
Minecraft server included — could drive it. See the gotcha below.

⚠ The app's proxy (`asgard-app.py`) calls it **from loopback**, which this check lets through —
so the app has the **same allowlist** of its own (`APP_CLIENTS`: the tailnet and loopback), or
a container could reach the panel through `asgard:8888/mc-api/…` instead.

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
- ⛔ **A crash looks like a clean stop.** Minecraft's `Main` catches a mod-loading failure,
  logs `Failed to start the minecraft server`, and the container exits **0** — mc-server-runner
  then prints its own `Done` and podman reports success. So `Restart=on-failure` never fires
  (`NRestarts=0`), `systemctl status` says *Deactivated successfully*, and the unit alone cannot
  tell a crash from `minecraft stop`. **Only the log knows.** Both readers of state check it
  (above). ⚠ mc-server-runner's bare `Done` is **not** the server's `Done (31.482s)!` — the
  ready regex needs the parenthesised seconds or every crash reads as a healthy start.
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
- **Deployed 2026-12-04.** The image, the loader install, all four mods, the stop backup and
  the panel all work on the real Asgard. ⚠ Still not confirmed with a real client: that a
  friend can **join from outside** (the router forward), and that the mod set plays — the
  world has never loaded past mod init. `minecraft mods dragons` lists what players need.
