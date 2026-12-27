# Deploying — the Apollo stick

**Apollo is NixOS installed straight onto a USB drive** (rebuilt 2026-12-27; it was
a live ISO on a Ventoy stick until then). It boots any UEFI PC from the firmware's
one-time boot menu — even one whose own drives are dead — and **forgets everything
at every reboot**. It boots straight into **niri + noctalia**, with:

1. **The tailnet in the bar** — noctalia's community Tailscale drop-down: connected
   or not, the stick's address, the machines, Connect / Disconnect (below).
2. **Sisyphus's real desktop** — *Sisyphus desktop* in the launcher (Moonlight →
   Sunshine over the tailnet; Sunshine wakes on Sisyphus when it is looked for).
3. **A terminal with everything** — the dots, git + `gh`, **Claude Code**, the disk,
   boot and network tools. There are **no fix-it commands of our own** (rock,
   2026-12-27: *"I can ask a Claude session"*) — `rescue`, `netcheck` and `capture`
   were written that day and dropped the same day; the tools they drove are all
   still on the stick for a Claude session to use (below).
4. **The deployment target** — it joins the tailnet by itself and waits;
   everything is initiated from Sisyphus, exactly as with the ISO.

Built from `Hosts/Apollo/system.nix` (the host) + `Hosts/Apollo/_stick.nix` (the
layout, the boot loader, the RAM root). The stick's own scripts (`apollo-status`,
`dots`) are plain bash in `Resources/Apollo/`.

## The whole workflow

```bash
apollo-stick                      # write the stick (or refresh it — keeps its drive part)
apollo-key                        # put the tailnet auth key on it
# boot the stick on the target machine (F8 / F11 / F12; Secure Boot off)
apollo-connect                    # waits for it to appear, then SSHes in
apollo-deploy --vm-test kitkat-Elektra    # prove the disk layout, touch nothing
apollo-deploy kitkat-Elektra              # install (ERASES the target's disks)
```

Afterwards, ongoing rebuilds go over the tailnet:

```bash
system-rebuild kitkat Elektra     # from Sisyphus: nixos-rebuild --target-host kitkat@elektra
                                  # on Elektra itself: the same command rebuilds in place
```

## The stick

### The layout

| # | partlabel | fs label | size | what |
|---|-----------|----------|------|------|
| 1 | `apollo-efi` | `APOLLO-EFI` | 1G | FAT32 ESP: systemd-boot + kernels |
| 2 | `apollo-system` | `apollo-nix` | 50G | ext4, mounted as **`/nix`** — the system, nothing else |
| 3 | `apollo-data` | **`Apollo`** | the rest | exFAT: an ordinary drive for any PC, and `~/Stick` on the stick |

One definition, `stick` in `Hosts/Apollo/system.nix`, exported as
**`flake.lib.apolloStick`**: `_stick.nix` mounts by those partlabels and
`apollo-stick` partitions from them (deploy-tools puts them in front of its text as
`APOLLO_*`). Partition 3 is type `0700` (Microsoft basic data) so Windows and macOS
show it as a normal drive, and its fs label is `Apollo` — the Ventoy stick's name —
so on Sisyphus it still mounts at `/run/media/rock/Apollo` and `apollo-key` finds it
unchanged. The partlabels are `apollo-*`, never disko's `disk-main-*`, so booting
the stick on Elektra can't pick up her partitions by mistake.

### Wiped at every boot

`/` is a **tmpfs** (`size=50%` — a ceiling, not a reservation): home, `/etc`,
`/var`, the logs, the tailnet node, every login. Only `/nix` is on the drive, so a
reboot is a clean stick. What does persist:

- **the Nix store** — something fetched with `nix shell` stays cached until the next
  refresh reformats partition 2;
- **`/stick` (`~/Stick`)** — what you save there on purpose, plus `keys/` (the
  tailnet key, the age backup) and `moonlight/` (Moonlight's PCs and its pairing).

`users.mutableUsers = false` (a RAM root would rerun the uid allocator every boot),
rock is **uid 1000** (the exFAT part is mounted `uid=1000`), `zramSwap` for low-RAM
PCs. Logins — `gh auth login`, `claude`, Wi-Fi in `nmtui` — last until the reboot.

### Booting on anything

- **systemd-boot**, `canTouchEfiVariables = false`: `bootctl` also writes the
  fallback `EFI/BOOT/BOOTX64.EFI`, which is what a firmware boot menu boots, so the
  stick needs **no NVRAM entry** — and writing it from Sisyphus adds none to
  Sisyphus. Entries: the system, **console** (a specialisation: `nomodeset`, the
  firmware framebuffer only, and no desktop — for a GPU nothing else lights) and
  **memtest86+**.
- **systemd initrd**, USB/storage modules for any controller,
  `hardware.enableAllHardware`, redistributable firmware. Default kernel — the one
  Sisyphus runs, so its RX 9060 XT is known to work.
- nouveau stays blacklisted (the RTX 3070 black screen, in the host file);
  `system.nixos.variant_id = "installer"` is the nixos-anywhere marker (below).
- **Secure Boot must be off** — the stick isn't signed. ⚠ On a **Windows 11 PC with
  BitLocker** (most of them), turning Secure Boot off can make Windows ask for the
  BitLocker **recovery key** on its next start: have it first (the owner's Microsoft
  account), or boot the stick on a laptop you brought.

### `apollo-stick` — writing it

`Resources/Scripts/apollo-stick.sh`, packaged in `Modules/Shell/deploy-tools.nix`.

1. **Builds `rock-Apollo` first** — no drive is touched if that fails.
2. **Picks the drive: USB only** (`lsblk` TRAN `usb`), never a disk this machine
   runs from; one is used, several are offered. `apollo-stick /dev/sdX` names it.
3. **A drive that is already an Apollo stick is refreshed**: partitions 1 and 2 are
   reformatted and the system written fresh (nothing piles up); **partition 3 is not
   touched**. Asks y/N.
4. **Any other drive is started over** (also `--new`): every partition is looked
   into first, what's on them is listed, and a **`keys/` folder is copied off** to
   `~/.local/share/apollo/stick-keys-<date>/` and put back on the new drive part —
   that is the age key backup and the tailnet key, if this is the old Ventoy stick.
   You type `erase` to go on.
5. `nixos-install --root <tmpfs> --system <built>`, with partition 2 at `<root>/nix`
   and 1 at `<root>/boot`. The rest of what nixos-install writes lands in the
   throwaway tmpfs — exactly what the stick's RAM root will be.

A drive under ~56 G gets a smaller system partition (never under 16 G).
`APOLLO_STICK_ALLOW=/dev/loopN` lets exactly one non-USB device through: how the
whole write was tested, on a loop device.

**Why not disko** (`_stick.nix` header): `disko-install` forces
`boot.loader.grub.devices` to the raw device — a BIOS GRUB install on a stick with no
BIOS boot partition — and a refresh must reformat 1 and 2 while keeping 3, which
disko's format step can't do.

### On the stick: what you get

**The desktop starts by itself.** rock logs in on tty1 with no password, and the
login shell runs `desktop` (`niri-session`) once — only on tty1, never under the
**console** boot entry (`apollo.console` on the kernel command line), and only the
first time (a marker in `$XDG_RUNTIME_DIR`), so leaving niri drops to the console
instead of starting it again. `desktop` starts it again; **Ctrl-Alt-F2** is a
console behind it, and the status page (`apollo-status`) prints at every login:
tailnet (connected / joining / no key / logged out), this network, the drive
part's free space, where `~/Dots` came from, GPU and RAM.

| | what |
|---|---|
| the **Tailscale dot** first in the bar's end | drops down the tailnet (below) |
| **Sisyphus desktop** in the launcher | Moonlight into Sisyphus's own desktop (below) |
| `claude` | Claude Code, in `~/Dots` — the way to fix or check anything |
| `dots` / `dots sync` | where `~/Dots` came from; make it a clone of GitHub's main |
| `desktop` | the niri desktop again, after leaving it |

What a Claude session finds there: `smartctl`, `nvme`, `parted`/`gparted`, `ddrescue`,
`testdisk`, `efibootmgr`, `nixos-enter`/`nixos-install`, `nixos-anywhere`; and for a
network `nmap`, `arp-scan`, `mtr`, `iperf3`, `tshark`/`termshark` (the wireshark
group: no sudo), `soco-cli` (Sonos), `miniupnpc` (`upnpc -l`: the router's
forwards), `speedtest` (Ookla), `ethtool`, `lldpd`, avahi. rock has passwordless
sudo. The RAM root means anything a Claude session saves is gone at the reboot —
**`~/Stick`** is the place for what should outlive it.

⚠ **Fixing a machine from the stick** (what `rescue` did): Nix refuses a git repo
owned by another user, so build a copy of the machine's tracked files with
`path:`; build into its store with `--store /mnt --eval-store auto`; give
`nixos-enter --system` a generation that still exists (Sisyphus's `system` profile
is stale — its profile is `system-profiles/sisyphus`); and finish with
`NIXOS_INSTALL_BOOTLOADER=1 <system>/bin/switch-to-configuration boot` inside
`nixos-enter`. The whole script is in git at `323b0c3` (`Resources/Apollo/rescue.sh`),
as are `netcheck.sh` and `capture.sh`.

### The tailnet drop-down

noctalia's community plugin **`davemhammer/tailscale`** (1.1.3, MIT), pinned to a
commit of `noctalia-dev/community-plugins` in `Hosts/Apollo/system.nix`
(`tailscalePlugin`, a sparse `fetchFromGitHub` of its folder — in the store, so it
is there offline) and wired as a `path` source the way the rebuild panel is
(`my.noctalia.plugins`, `barEndFirst = [ "tailscale" ]`,
`lockedSettingsExtra.widget.tailscale.type = "davemhammer/tailscale:status"`).
Read before it was pinned: it runs only `tailscale`, `jq` and `xdg-open`, every
argument shell-quoted. noctalia keeps the **last** source's copy of an id, so the
pinned one wins over the community repo's (which the shared lock lists for the
keybind cheatsheet).

The dot is green when connected; the drop-down has the address, every machine
(online, ping, copy an address), Connect / Disconnect and exit nodes. Connect and
Disconnect are a plain `tailscale up` / `down` run as rock, so **rock is the
daemon's operator** (`services.tailscale.extraSetFlags = [ "--operator=rock" ]`).
A bare `tailscale up` from the operator, once logged in, changes nothing else
(`cmd/tailscale/cli/up.go`), so it never trips *"requires mentioning all
non-default flags"* against the boot unit's `--hostname=apollo`. ⚠ A `tailscale up`
**with** flags replaces every setting, the operator too, unless it names it: that is
why the boot unit passes `--operator=rock` as well — it and `tailscale set` aren't
ordered. And after a long Disconnect the ephemeral node may have been removed, so
Connect has nothing to log in with: `sudo systemctl restart apollo-tailscale-up`
joins again with the key.

### Moonlight into Sisyphus's desktop

*Sisyphus desktop* in the launcher (`sisyphus-desktop`) is
`moonlight stream 100.70.29.3:48989 Desktop`: the address Sisyphus has on the
tailnet (`flake.lib.tailnet.sisyphus`), and **Sunshine's** port — Sisyphus's own
desktop, not Wolf (Wolf streams its own sessions; `Claude/streaming.md`). Sunshine
is asleep on Sisyphus until something knocks on that port, starts in a few seconds
and stops itself 10 minutes after the stream ends (`Modules/Gaming/sunshine.nix`).
⚠ Give Moonlight an **address**, never a bare name: its `stream` matches a saved PC
by name, UUID or address and *adds* one it doesn't know, so the address+port has to
be exactly what the PC was saved as.

**Pair once, at home** — the pairing is a client certificate, kept on the drive
part: `apollo-moonlight` (a boot unit) links `~/.config/Moonlight Game Streaming
Project` to `~/Stick/moonlight/`, so it survives reboots and refreshes.

1. On the stick, open Moonlight, add a PC by hand: `100.70.29.3:48989`.
2. It shows a PIN. On Sisyphus open **https://localhost:48990** (Sunshine's web UI;
   it is awake — the knock woke it), the first visit sets its admin login, then
   *PIN* → type it in.
3. *Desktop* streams DP-2, the 2560x1080 screen. Ctrl+Alt+Shift+Q leaves the stream.

⚠ **The tailnet's policy decides whether the stick may reach Sisyphus at all** — it
joins as `tag:installer`, and the policy lives in the Tailscale admin console, not in
this repo. The grant set up for deploying is the other way round (rock's devices →
`tag:installer`, `Claude/next-up.md`); a stream is the stick connecting to Sisyphus, so
unless the policy allows everything it needs a grant **from `tag:installer` to
Sisyphus** on TCP 48984, 48989, 48990, 49010 and UDP 48998–49010.

### `~/Dots` on the stick

The repo's tracked files as they were when the stick was written are baked in
(`/etc/apollo/dots`, with `dots.json` for the rev). At boot `apollo-dots` lays them
down as `~/Dots`, a git repo on a branch called **`snapshot`**; once the network is
up `apollo-dots-sync` makes it **a clone of GitHub's main** — only if the snapshot is
untouched. `dots sync` does it by hand and carries changes over (a stash whose base is
the snapshot commit, so it applies onto main despite the unrelated histories). The
`snapshot` branch is never deleted: a stick written from unpushed work keeps it.
`git push` works after `gh auth login` (the credential helper is set in
`/etc/gitconfig`).

## Why this works at all

`nixos-anywhere` checks the target's `/etc/os-release` for `VARIANT_ID=installer`
(`src/get-facts.sh`) and, when it finds it, **skips the kexec phase**. The stick sets
it with **`system.nixos.variant_id = "installer"`** (the ISO had it from the
installer profile), so nothing re-boots mid-install and the SSH session — along with
the tailnet link carrying it — survives from start to finish. Without that, kexec
would drop the connection the moment the install began.

`nixos-anywhere` is already in `Modules/Desktop/desktop.nix` (Sisyphus, Elektra) and on the
stick, so it needs no flake input.

## The auth key lives on the stick, not in the system

The key file lives at **`<stick>/keys/ts-authkey`** on the drive part (next to the age
backup), and the boot unit also accepts it at that partition's root.

`apollo-tailscale-up` (in `Hosts/Apollo/system.nix`, modelled on
`marsbar-tailscale-up` in `Modules/Server/marsbar.nix`) reads it from `/stick` —
**skipping comment lines, and requiring at least 8 characters after `tskey-`** — and
runs `tailscale up --authkey=file:… --hostname=apollo --operator=rock` (never `--ssh`, below).

Both of those guards are load-bearing, and the second was found the hard way. The
placeholder template shipped on the stick *explains the key format*, so it contains
the literal string `tskey-` in its own comments. A plain `grep -m1 -o tskey-…`
matched that comment instead of the pasted key and produced a 6-character "key",
which would have failed at `tailscale up` with a thoroughly unhelpful error. Skipping
`^#` lines also means a **commented placeholder is safe**: until the template is
filled in the unit finds nothing, logs, and exits 0.

Three reasons it is not baked into the system:

1. The Nix store is world-readable and **this repo is public** — a key in the
   store is a key on GitHub's doorstep.
2. It keeps the repo's eval pure. There is no `builtins.getEnv` anywhere in this
   tree and no `--impure` build.
3. Auth keys expire at 90 days max. Rotating means re-running `apollo-key`, not
   rewriting the stick.

exFAT has no Unix permissions, so **physical possession of the stick is the
control** — the same trust model as the age key already kept on it.

If the key is missing the unit logs and exits 0. It never fails the boot; you can
always `sudo tailscale up --operator=rock` at the console (without `--operator` the
bar's Connect / Disconnect are refused). The root is RAM, so the node is new every
boot — which is what an ephemeral key expects.

Source of record: sops `tailscale-installer-key`. Mint it
**ephemeral + reusable + pre-approved + tagged `tag:installer`** so each boot is a
throwaway node that self-removes when it goes offline.

## Things that will bite

- **The stick regenerates its SSH host key on every boot** (RAM root). A plain
  `ssh rock@apollo` therefore trips `REMOTE HOST IDENTIFICATION HAS CHANGED` every
  single time. `apollo-connect` and `apollo-deploy` pass
  `StrictHostKeyChecking=no` + `UserKnownHostsFile=/dev/null` for exactly this
  reason — a new identity each boot is expected, and the tailnet already
  authenticates the node.
- **`nix.settings.trusted-users` must include `rock` on the stick**, or
  `--build-on local` (build on Sisyphus, `nix copy` over) fails on the copy with
  *"cannot add path … untrusted user"*.
- **`nixos-rebuild --store-path` dies on `<nixpkgs/nixos>` — ✅ FIXED 2026-10-04 (`--no-reexec`).**
  A remote switch to Elektra, and then a local one on Sisyphus, failed during
  *activation*, after a clean build, with
  `error: file 'nixos-config' was not found in the Nix search path`, from
  `nix-build '<nixpkgs/nixos>' --attr config.system.build.nixos-rebuild`. Nothing was
  wrong with the config. Before switch/boot, `nixos-rebuild-ng` **re-execs itself** into
  the new system's copy (`reexec()` in `nixos_rebuild/services.py`, called unless
  `args.no_reexec`): given `--flake` it builds that copy through the flake, but with only
  `--store-path` it falls back to `<nixpkgs/nixos>` and needs `nixos-config` on
  `NIX_PATH`, which a flake system doesn't have. `system-rebuild` now passes
  **`--no-reexec`** on every activation, local and `--target-host` (see "One command,
  not six" below). Reproduced against the real nixos-rebuild-ng 26.05: without the flag,
  this exact error; with it, it goes straight on to activating the store path.
  Don't drop the flag.

  Should it ever bite again, the manual route — what `nixos-rebuild` does internally —
  activates an already-copied closure directly:

  ```bash
  ssh -t <user>@<host> 'sudo nix-env -p /nix/var/nix/profiles/system --set <storepath> \
      && sudo <storepath>/bin/switch-to-configuration switch'
  ```

  `ssh -t` so sudo has a TTY to prompt on; the second `sudo` reuses the cached
  timestamp, so it is one password entry. (Sisyphus's profile is
  `/nix/var/nix/profiles/system-profiles/sisyphus`, not `system`.)
- **No password on the stick, by design.** `users.users.*.password` is written
  verbatim into `/nix/store/*-users-groups.json` (mode 0444), so it is readable off the
  drive without booting it. Combined with sshd, passwordless sudo, and a tailnet join,
  a baked password hands root to every tailnet node. Console access does not need
  one: getty autologins rock on tty1.
- **The Ventoy stick, retired.** NixOS-ISO-under-Ventoy is a known-flaky combination
  (nixpkgs#245101, still open; "Find NixOS closure" stage-1 failures) — the reason
  the stick is an installed system now. If an ISO is ever wanted again it is in git
  (`installation-cd-minimal.nix`, before 2026-12-27); `dd` it to a stick of its own
  rather than going back to Ventoy.

## `--build-on local` vs `remote`

`apollo-deploy` uses `local`: Sisyphus builds the closure and copies it over. Good
on a LAN, several GB over a slow link. `--build-on remote` makes the target fetch
from `cache.nixos.org` and build there instead — cheaper on bandwidth, and it works
because the flake is public, so the target needs no credentials.

## Every machine is deployed from here (changed 2026-10-05)

**Sisyphus is the only place deploys happen.** Asgard used to be `H_MODE=managed`:
`system-rebuild` refused to push to it, and the Remote menu instead offered
*Pull & switch* / *Switch there* / *Push ours…*, all running on Asgard from its
own `~/Dots`.

That is gone. Asgard is now an ordinary push target like Elektra — Remote → Asgard
gives *Switch · Boot · Build · SSH*, and `system-rebuild rock Asgard` just works.
The `managed` mode, `on_host()` and `push_managed()` were deleted with it; no host
used them any more.

**Why it changed.** Two sources of truth meant a change deployed from Sisyphus could
be silently reverted the next time anyone ran *Pull & switch* on Asgard, because
Asgard's checkout had not seen it. One deploy path removes the whole class of
problem.

**Asgard's `~/Dots` was deleted on 2026-10-05**, along with `~/dots-backups` (the
spent safety net from the September reconciliation). There is no second checkout on
any machine now — this repo is the only copy, which is the point. Before removing it
the clone was verified clean: HEAD identical to Sisyphus's, **zero** commits ahead of
`origin/main`, and the untracked leftovers checked individually (two uncommitted
`server.nix.bak-*` snapshots held only 14 and 11 unique non-comment lines, all
superseded dashboard CSS; the `secrets.yaml` backup was a strict subset of the
repo's, 25 keys against 27). Nothing on Asgard referenced `/home/rock/Dots` at
runtime, and all services stayed up.

### Remote activation and sudo

`--ask-sudo-password` used to be passed unconditionally for every push. Asgard then had
**passwordless sudo**, so that prompted for a password it did not want, and made any
non-interactive push impossible — it blocks on a terminal that isn't there. The
activate step now probes `ssh <target> sudo -n true` first and only asks when the
target actually requires it.

**Asgard wants a sudo password again (2026-11-12.)** `security.sudo.wheelNeedsPassword
= false` is gone from `Hosts/Asgard/system.nix`, so every host is now the NixOS default.
Nothing about deploying changed, because of the probe above: the app says which way it
went ("Asgard will ask for rock's sudo password") and catches the prompt in a box. The
password is the sops `user-password-hash` — **the same one as Sisyphus**, not a separate
server password. Nothing on Asgard shells out to `sudo` non-interactively, so there was
nothing else to fix; the web terminal (ttyd, `asgard:7681` — a link on the app's Services card since the
Glance *Terminal* page went, 2026-12-10) logs in as rock and will ask.

### "Activation failed" when the switch actually worked (2026-11-12)

A push to Asgard ended in a red **Activation failed** box carrying
`error: while running command with remote sudo, did you forget to use
--ask-sudo-password?`. Nothing had failed. The new system was live, the generation
had been created, and the only casualty was one unit. **Three separate layers each
made it look worse than it was:**

1. `switch-to-configuration` exits **4** when the system switched cleanly but some
   unit failed to *start*. That is not an activation failure — the exit code just
   doesn't distinguish them.
2. `nixos-rebuild` passes that straight out, and for a remote host it *also* logs
   the `--ask-sudo-password?` hint for **any** non-zero remote sudo command. Read
   `nixos_rebuild/process.py`: it raises that line off `CalledProcessError` without
   ever checking whether sudo had anything to do with the failure. A unit that
   wouldn't start therefore reads as a permissions failure on a deploy that never ran.
3. Our own card then said "built but did not activate cleanly".

**Both halves of `system-rebuild` now ask the machine instead of believing the exit
code.** On a non-zero switch they read `/run/current-system` on the target; if it is
the system we just built, it switched, and the card says so — then names the failed
units and, when `/run/booted-system/kernel` differs from `/run/current-system/kernel`,
says a reboot is needed and **that rebuilding again will not help**. Only a genuine
failure still gets the red box. Kept in step in `Resources/Scripts/system-rebuild.sh`
and `Resources/Rebuild/rebuild/jobs.py` — change both.

The unit in this case was `it87.service` (Asgard's out-of-tree fan driver): the new
generation carried kernel 6.18.60 while Asgard was still booted on 6.18.55, so the
module's version magic didn't match. That is the normal state of any out-of-tree
module between a kernel bump and the next reboot.

### `ssh -n` on anything wrapped in `timeout`

The same session, the classic CLI hung forever at **Changes** with no output. The
probe was `timeout 8 ssh … readlink -f /run/current-system`. `timeout` puts its child
in a **new process group** and never makes it the terminal's foreground group, so when
ssh reached for the tty to forward stdin the kernel stopped it with **SIGTTIN** — and a
stopped process can't act on the SIGTERM `timeout` sends at the deadline, so timeout
waited on a child that could never exit and the script waited on timeout. It is racy
(ssh only reads stdin if the remote command hasn't already closed the connection),
which is what made it look like an occasional mystery stall rather than a bug.

Every non-interactive ssh in the script now passes **`-n`**. The app was never
affected — `probe.run()` already gives every subprocess `stdin=DEVNULL` — and the one
ssh that must keep its stdin is the interactive *SSH* menu row (`ssh -t`).

#### …but **never** `-n` when you are feeding the remote shell a script

The mirror-image trap, hit on 2026-11-13 while auditing Asgard. `-n` redirects stdin from
`/dev/null`, so for

```bash
ssh -n asgard 'bash -s' < script.sh      # ⛔ runs an EMPTY script, exits 0, prints nothing
```

the script is thrown away and the command **succeeds silently** — the most expensive possible
failure, because "no output, rc=0" reads as "nothing to report". Use plain `ssh` there: a heredoc
or redirected file means stdin is not a tty, so SIGTTIN cannot happen and `-n` buys nothing. The
rule is about *tty* stdin, not ssh in general.

#### And a remote pager will eat the rest of that script

Same session, a loop over `systemctl cat` printed one record and stopped. `systemctl` pipes through
a pager, and the pager read **the remainder of the script** off the shared stdin and discarded it,
so the loop ended after its first iteration — again rc=0. Any remote script that calls a
pager-using tool (`systemctl`, `journalctl`, `git`, `bootctl`) must disable it:

```bash
ssh asgard 'bash -s' <<'EOF'
export SYSTEMD_PAGER=cat PAGER=cat     # or pass --no-pager at every call site
...
EOF
```

### Sync books — the FLAT ebook mirror (added 2026-11-14)

Utilities → **Sync books**, **Sisyphus only**. Keeps `~/Server/Books` as a second copy of Asgard's
ebook library, so books can be dragged straight onto a Kindle without the server in the way.
Asgard is the source of truth (Shelfarr and Audiobookshelf write `/data/media/books`), so this
only ever pulls — nothing done locally can reach Asgard.

⭐ **The copy here is FLAT.** Every book is one file directly in `~/Server/Books`, no author or
title folders: open it, select all, drag. Asgard keeps its nesting, which Audiobookshelf needs.
The filenames already read `Author - Title.epub`, so flattening loses nothing. It was built nested
first, which meant opening two folders per book — exactly the thing it was supposed to avoid.

⭐ **How the flattening works:** `--files-from` normally implies `--relative`, which faithfully
recreates `Author/Title/book.epub` at the destination. **`--no-relative` turns that off**, so each
listed file is written under its basename alone. The file list comes from
`find … -printf '%P\n'` over ssh, filtered to `.epub/.azw3/.mobi/.pdf` — Audiobookshelf may drop
`cover.jpg` and `metadata.json` beside a book and those are noise on an e-reader.

⚠️ **`--delete` cannot be used in this mode**, because with `--files-from` rsync only knows about
the files it was told to fetch and cannot see a local book that is no longer in the library. So
removals are computed explicitly: local basenames minus the expected set, plus everything still
sitting below the top level (left over from the old nested layout), then empty directories are
pruned. The plan counts those as *remove*.

⚠️ **Flattening can collide.** Two books at different paths sharing a filename would silently
become one file, so the job checks for duplicate basenames and names them before doing anything.

**It always shows a plan first.** A `--dry-run --itemize-changes` pass gives add/update (file
names, capped at 12 each), the computed removals are added, and the question names the counts.
Anything to be deleted makes the default answer **no**.

⚠️⚠️ **The empty-source guard is the important part.** `/data/media` is a mergerfs mountpoint; if
it fails to mount, the directory still exists and is simply *empty*, and a mirror would then
faithfully delete the only other copy of the library. So the job lists the source over ssh first
and **refuses outright on zero files** — an empty source is always a fault, never an instruction.
Do not remove that check.

**Flags — `-t --no-relative --chmod=…`, deliberately not `-a`:**
- `-t` is load-bearing: rsync skips on **mtime + size**, so dropping it re-copies the whole
  library every run.
- No `-a` and no `-p`. Asgard's book files are owned by the `media` group and some of those dirs
  are `0777` (`server-info.md`); preserving owner/group/perms would need root locally and import
  that looseness, so `--chmod` normalises them instead, and without `-p` permissions are never
  compared and never show up as a spurious "changed".
- ⚠️ `--chmod=Du=rwx,Dgo=rx,Fu=rw,Fgo=r` **must be quoted** in a bash array, or shellcheck raises
  SC2054 ("use spaces, not commas") and `writeShellApplication` fails the build.

**Parsing `--itemize-changes`:** `>f+++++++++` is a new file and `>f` with any non-`+` is an
update. Directory rows (`cd+++++++++`, `.d..t......`) are dropped.

**Kept in both halves**, like every other menu row: `BOOKS_HOST`/`BOOKS_SRC`/`BOOKS_DST`/
`BOOKS_RSYNC` + `sync_books()`/`books_plan_list()` in `Resources/Scripts/system-rebuild.sh`, and
`H.BOOKS_*` + `J.RSYNC_OPTS`/`J.EBOOK_FIND`/`J.sync_books` + `PN.pv_books`/`PN.books_here` in the
app. The Sisyphus gate is `THIS_HOST == "Sisyphus"` / `H.THIS and H.THIS.name == "Sisyphus"` — it
would be meaningless on Elektra, and on Asgard source and destination would be the same machine.

⚠️⚠️ **`sec.mount()` takes Textual WIDGETS, never a bare `rich.Text`.** Passing one raises
`AttributeError: 'Text' object has no attribute 'id'` when Textual iterates the widgets. Wrap
custom lines in `Line(...)`; `info()`/`warn()`/`ok()`/`bad()` already do. `compileall` at build
time does not catch it — only running the job does.

### Garbage collect on another machine

Remote → *(machine)* → **Garbage collect** runs the same three steps as `nix-gc` on that
machine and reports what it freed there. It is sent over ssh rather than calling `nix-gc`
remotely, because `nix-gc` is a deploy-tools command and **Asgard has no deploy-tools**
(only Sisyphus and Elektra import that module). So the steps live twice — in
`Resources/Scripts/nix-gc.sh` and as `REMOTE_GC` in `Resources/Rebuild/rebuild/jobs.py`
— and must be changed together.

Two details that are load-bearing: it is **one** ssh carrying all three steps, because
sudo caches its timestamp per tty and three separate ssh calls would ask three times;
and the steps are joined with `;` with each setting `rc` on failure, never `&&`, which
would stop at the first failure and silently skip the rest.

### A retired **named profile** is invisible to GC — and it owns boot entries

Asgard still carries `/nix/var/nix/profiles/system-profiles/asgard → asgard-21-link`, a **17.8 GiB**
closure from **2026-07-27**, left over from the retired self-managed mode (`H_MODE=managed`, dropped
2026-09-12). Found during the 2026-11-13 audit.

⚠️ **`nix-collect-garbage -d` will never remove it.** `-d` deletes *old* generations but keeps the
**current** generation of **every** profile, and generation 21 is that profile's current one. So the
closure is pinned forever by a profile nothing writes to any more, and no amount of GC touches it.
Only deleting the profile links does:

```bash
sudo rm /nix/var/nix/profiles/system-profiles/asgard \
        /nix/var/nix/profiles/system-profiles/asgard-21-link
```

**And it has boot entries, which fixes the order.** systemd-boot's builder discovers named profiles
on its own — `get_profiles()` iterates `/nix/var/nix/profiles/system-profiles/` and returns every
name that doesn't end in `-link`, and `generation_dir()` resolves `{profile}-{generation}-link` — so
it writes `… [asgard] - Configuration 21` entries just like the default profile's. Therefore:

> **delete the profile → rebuild → *then* GC.**

The rebuild's `remove_old_entries()` drops the `[asgard]` entries once `get_profiles()` stops
returning that name. **GC first and you get a menu entry pointing at a deleted store path** — an
option that fails to boot.

Read the builder rather than guessing; it is world-readable, and this was got wrong twice before
checking it:

```bash
# /boot is 0700, so `bootctl list` just says Permission denied as a normal user —
# that is NOT evidence that no entry exists.
sed -n '/def get_profiles/,/^def /p' \
  "$(grep -ohE '/nix/store/[a-z0-9]{32}-systemd-boot' \
     /nix/store/*-install-systemd-boot.sh | head -1)/bin/systemd-boot"
```

Sisyphus is the machine that *uses* named profiles deliberately (`-p sisyphus`, see
`Claude/architecture.md` → GRUB). Asgard's is purely residue.

## Checking a disk layout before you wipe anything

Two commands, and the useful one is probably not the one you'd reach for.

### `apollo-deploy --dry-run <attr>` — works for any layout

Builds the host's `system.build.diskoScript` and prints it. Nothing is executed. You
see the literal `sgdisk --clear /dev/nvme0n1`, every `--change-name=` partlabel, and
every `mkfs`. **Read the device name in that output before installing** — it is the
single value most likely to be wrong.

### `apollo-deploy --vm-test <attr>` — limited, and it lies

It boots a throwaway VM and actually applies the layout, which is a stronger check —
but two traps:

1. **It exits 0 even when the test fails.** A failure appears only as text:
   ```
   !!! RequestedAssertionFailed: command `…/disko-format` failed (exit code 4)
   machine # Error encountered; not saving changes.
   ```
   `apollo-deploy --vm-test` therefore greps the output and fails loudly itself.
   Never read a bare exit 0 from `nixos-anywhere --vm-test` as a pass.
2. **The test disk is a hardcoded 4 GiB.** disko's harness sets
   `emptyDiskImages = builtins.genList (_: 4096) num-disks` in `lib/tests.nix`, with no
   option to change it. So any layout with more than ~4 GiB of **fixed-size** partitions
   can never pass — Elektra's 16 G swap puts it over, and the failure looks like bad
   partitioning when it is purely the harness.

   `disko.devices.disk.<n>.imageSize` does **not** help here: that only sizes
   `make-disk-image` output (building a raw/qcow image), not the test VM.

So: `--dry-run` for a layout like Elektra's, `--vm-test` only for layouts that fit in
4 GiB of fixed partitions.

## Never pass `--ssh` to `tailscale up` on a node you SSH into

**Tailscale SSH takes over port 22 on the Tailscale IP.** With `--ssh` enabled,
`tailscaled` — not OpenSSH — answers `ssh rock@apollo`. A normal SSH client gets a
TCP accept and then **nothing at all**: no banner, no error, it just hangs until it
times out. `apollo-connect` and `nixos-anywhere` both break.

The node looks perfectly healthy while this is happening, which is what makes it
expensive to diagnose:

```
$ tailscale ping apollo
pong from apollo (100.104.23.7) via 192.168.0.147:41641 in 0s     # fine
$ </dev/tcp/100.104.23.7/22                                        # "port 22 OPEN"
$ ssh rock@apollo                                                  # hangs forever
```

The giveaway is **a TCP connect that succeeds with no SSH banner**. Grab the banner
explicitly when diagnosing:

```bash
exec 3<>/dev/tcp/<ip>/22; timeout 5 head -c 80 <&3     # silence => not OpenSSH
tailscale ssh rock@apollo                              # "requires an additional check" => Tailscale SSH is on
```

It was added here as a belt-and-braces "second way in" and was precisely what removed
the first way in. The stick runs plain
`tailscale up --authkey=file:… --hostname=apollo`, and access is OpenSSH plus the
authorized key from `Modules/Core/base.nix`.

## The console is text, deliberately

The ISO once greetd-autologged straight into niri. On unknown hardware a graphical
session is the most fragile thing you can autostart, and when it fails you get black
screens and no way to tell whether the machine is alive, still booting, or wedged —
which is exactly what happened on the first real boot.

The stick autologins and prints `apollo-status` (`Resources/Apollo/apollo-status.sh`)
before the desktop starts — so it is what the console shows behind niri, and what an
ssh login shows: tailnet state and IP, this network, the drive part, `~/Dots`, the
disk list (which is what `installDisk` in `Hosts/<Host>/_disko.nix` needs — the
stick's own disk is marked), the GPU (which is what `hardware.nvidia.open` needs),
RAM, and the commands. If the tailnet is down it says so in red along with the
`journalctl` command and the fix. Plain ANSI colours only: a bare Linux console has
no Nerd Font and no gum.

Since 2026-12-27 the stick goes on into the desktop by itself (*On the stick: what
you get*, above); the **console** boot entry is the old text-only stick.

## Ventoy scans the whole partition, including the trash (retired)

Only while Apollo was an ISO on Ventoy (until 2026-12-27): deleting an old ISO in a
file manager moved it to `.Trash-1000/files/` on the same stick, and Ventoy listed
it still — two `apollo-deployer.iso` entries and no telling them apart. Irrelevant
to the installed stick; kept in case Ventoy is ever used again.

## One command, not six

`system-rebuild` is the single entry point. **Run with no arguments it opens a
full-screen app** (2026-10-06, redesigned 2026-12-03 — see "The app" below: one
list and one box, and a deploy stops at a review before anything asks for a
password). On Sisyphus the same jobs are also a **noctalia panel** ("The panel"
below). The command line, `help` and the old inline menus (`system-rebuild
--classic`) stay in the bash script, and the rest of this section is about them —
the app no longer shares their layout. The classic home screen is the DOTS
wordmark (branch, dirty state, ahead/behind, nixpkgs lock age beside it) and a
MACHINES panel: this machine's generation, every other machine's tailnet state
(online / direct or relay / last seen). Below it, four sections:

```
  Rebuild     this machine: Switch · Boot · Build, or build any Other host here
  Remote      every other machine, live status; per machine its generation,
              uptime and its checkout, probed over ssh, then
                every machine         Switch · Boot · Build · Garbage collect · SSH
  Utilities   Git sync · Reset to GitHub · Update inputs (changelog, then offers a
              rebuild) · Garbage collect · Check hosts (the four-host drvPath eval)
  Apollo      Deploy (host → Dry run / VM test / INSTALL) · SSH · Write stick · Tailnet key
  Help        a page per section — what every row does — plus Getting around (the
              home screen, keys, colours), The machines, Command line and Words
```

**Git sync vs Reset to GitHub** (2026-10-09). *Git sync* keeps your changes and brings
GitHub's in (commit, `pull --rebase`, push) — it is the "merge" one. *Reset to GitHub* is
the "just overwrite it" pull: `git fetch`, then `~/Dots` becomes exactly `origin/main`
(`checkout -B main origin/main`, upstream set). Before it touches anything it lists what
would go — changed files, files git doesn't track, and commits that are on **no** branch
on GitHub (`HEAD --not --remotes`) — and asks; when any of that would be lost it asks a
second time, and both questions default to *no* (in the app the safe answer comes first,
so a stray ⏎ cancels). What would go is kept first: the files in a stash ("before reset
<when>", `git stash list`), the commits on a `backup/reset-<when>` branch. Ignored files
(`result` links, `.direnv`) are left alone. Already on main with nothing local: it says so
and does nothing. Afterwards it offers to rebuild this machine. It lives twice, like
every job — `reset_repo` in `system-rebuild.sh` and in `Resources/Rebuild/rebuild/jobs.py`
— so a change to one is a change to both.

Keys: ↑↓ or j/k, ⏎ (or →/l) to pick, the digit picks directly, esc/←/h goes back,
q quits. **Every section menu ends with Help** (its page: what each row does) and
Back — `help_and_back` — and `?` opens the same page from anywhere in the menu. After a job, ⏎ returns to
the same menu with the home screen refreshed. `system-rebuild help` prints every
help page (plain text when piped).

**The help pages are `help_*` functions** in `system-rebuild.sh` (the Help section,
above the menus), written with `hp_head` / `hp_item` / `hp_text` / `hp_note` /
`hp_cmd` and drawn as a panel in the scrollback, so the page stays readable above
the menu that comes back after it. **A new menu row needs a line on its section's
page** — the page is what Help and `?` show. A new section menu ends with
`help_and_back` and a `help) help_show <topic> ;;` arm. `?` is the menu engine's (`ui.sh`): a menu
opts in with `UI_MENU_HELP=1` before `ui_menu`, then gets `UI_CHOICE=help`; the
`ui_choose` prompts inside jobs don't, so `?` there is just a key.

**Host-aware.** It matches the hostname against its machine list (`DOTS_HOST`
overrides), so "local" is wherever it runs. On Sisyphus, `system-rebuild kitkat
Elektra` pushes to her; on Elektra the same command — and Rebuild in the menu —
rebuilds Elektra in place, never trying to reach itself over the tailnet. Elektra
imports `deploy-tools` with `my.deploy-tools.admin = false`: system-rebuild,
git-sync and nix-gc, none of the Apollo commands (rock's sops key), so its menu has
no Apollo section. Without a `~/Dots` it builds `github:JimmyTheSquirrel/Dots`
(main), and Utilities offers *Get the repo* in place of sync/update.

Every rebuild is build → diff → activate: `nom build` of the toplevel, `dix`
against what's running (over ssh for a remote machine), then
`nixos-rebuild <switch|boot> --no-reexec --store-path <built>` (`-p sisyphus` for
Sisyphus's own profile, `--target-host` for a remote) — so the flake is evaluated
once and activation is still nixos-rebuild's own. **`--no-reexec` is load-bearing:**
before switch/boot, nixos-rebuild-ng rebuilds *itself* from the new config — from
`--flake` if given, else from `<nixpkgs/nixos>` + `nixos-config` on NIX_PATH, which a
flake system doesn't have — and it does so even with `--store-path`. Without the flag
every activation fails with `file 'nixos-config' was not found in the Nix search path`. Ends in a summary box (time, closure size
and delta, generation) or a red box saying nothing was activated.

**Where things live.** `Resources/Scripts/lib/ui.sh` is the look and the engine:
palette (Gruvbox brights to match kitty), the gradient wordmark, framed panels,
pills, and the keyboard menu (`ui_menu_new` / `ui_item` / `ui_menu`). It is
prepended to each tool by `Modules/Shell/deploy-tools.nix`; plain text when piped
or with `NO_COLOR`. `Resources/Scripts/system-rebuild.sh` holds the machine list
(`host_info` — a new machine is one line), the jobs, and one `menu_*` function per
section: a new job is one `ui_item` line plus one case arm calling `job <fn>`.
Block glyphs, box drawing and the round pill caps are drawn by kitty itself; the
icons are Nerd Font (FantasqueSansM Nerd Font Mono).

The `apollo-*` commands still exist and still work standalone — `apollo-connect` in
particular is worth keeping in muscle memory — they just don't all need to be
remembered. The navi cheatsheet (`dots.cheat`, shipped by `Modules/Shell/deploy-tools.nix`) is down to `system-rebuild`, `nix-gc`, `git-sync`,
and, with admin, `sops` and three SSH targets.

CLI form is unchanged: `system-rebuild USER SYSTEM [--boot|--build] [--target HOST]` —
no menus, same build → diff → activate output.

### The app (`system-rebuild` with no arguments)

A full-screen terminal app — `Resources/Rebuild/rebuild/`, Python + Textual 8,
packaged as `system-rebuild-tui` by `Modules/Shell/deploy-tools.nix` and exec'd by
`system-rebuild.sh` when it gets no arguments in a terminal (`--classic` skips it,
so the inline menus are the fallback if the app ever breaks). **Redesigned
2026-12-03** ("cluttered, all over the place"): the machine cards, the preview
beside every menu and the section menus are gone. The home screen (`home.py`) is
one list and one box:

```
  top    the logo (a shine sweeps it now and then) · this machine · one sentence
         about what matters right now
  list   machines — Sisyphus, Elektra, Asgard, Apollo — then tools — Control,
         Maintain, History, Help.  ↑↓ / j k, 1-4 for the machines, or a click
  box    whatever the list has selected. The keys it takes are drawn along its
         bottom as bordered buttons (they click too); the hint line under it is
         only the keys that work everywhere: ctrl+p or / jumps to anything,
         ? help, q quits
```

**The dots** (both front ends, 2026-12-03): a machine that answers, or the one
you're on, is a green ●; one that doesn't is red; ◌ means it hasn't been looked
at yet. Apollo is green when it's there to use either way: plugged in here, or
booted somewhere and on the tailnet. The panel adds amber for *Online · no ssh*
(on the tailnet, but ssh didn't get in); the terminal's dot goes by the tailnet
alone.

**A machine's box:** online/asleep, its generation and when it was made, NixOS
and kernel, failed units, a kernel waiting for a reboot; *waiting* — the commits
on top of what it runs (known once it has been deployed from here: each deploy
writes the commit it was built from to `deployed/<Host>.json`); *usually* — how
long its builds take, with a sparkline. Other machines are looked at over ssh
(batch mode) every 3 min, this one every 30 s. Buttons: ⏎ **Build & review**
(*Review the changes* when a build is kept) · g **Generations** (⏎ on an older
one makes it the one the next boot starts — the way back from a bad deploy; asks
the password) · x **Clean up** · s **SSH** (other machines).

**Deploying happens in the box, in three steps** — `deploy.py`, the one pipeline
both front ends drive:

1. **Build** — `nix build …toplevel --out-link ~/.local/state/system-rebuild/kept/<Host>`,
   here, as you. No password, and nothing changes anywhere. Drawn live by
   `nixmon.py` (every running derivation, every download). esc stops it.
2. **Review** — `dix <what it runs> <the build>`: every package that changes,
   whether **Next boot is safer this time** (below), the closure's size and how
   much it moved, and the commits it was built from (or "+ N uncommitted
   changes"). ↑↓ / pgup pgdn scroll it.
   **Up or in is green** (↑ a newer version, + added), **down or out is red** (↓
   an older version, − removed), and a rebuild of the same version is grey (~).
   That's `KIND` in `home.py` and `U.kindColor` in the panel; keep them the same.
   ⛔ **dix is only half the story, and on this repo the smaller half.** It
   compares package **names and versions**, so a change that only rewrites a
   *config* derivation — a systemd unit, a unit's start script, `/etc`, a
   generated JSON — is invisible to it: the name is unchanged and there is no
   version. The review then read **"0 packages · nothing of that kind"** for a
   deploy that moved a Minecraft server's memory, its world and its whole mod
   list; the only hint was the closure's "72 bytes different" (2026-12-05).
   So the review also runs **`rebuilt()`** (`deploy.py`): the store paths the
   build has that the running system doesn't, by name, the toplevel dropped and
   the always-changes plumbing (`etc`, `system-path`, `system-units`,
   `user-units`, `dbus-1`, `sw` — `PLUMBING`) sorted last. They show as
   **Rebuilt, no version moved**, and when no package moved at all they are
   what the *Changes* tile counts and what "N changes to read" means. ⚠ In
   **three** places — `deploy.py`/`home.py` (the app), `panel.luau` and
   `model.luau`'s `M.changes` (the panel); keep them in step.
3. **Switch now** (⏎ or s) or **Next boot** (b) — only now does sudo ask, in a
   password box of its own: yours here, the machine's own user's over ssh
   (`--ask-sudo-password`). The password goes from the box into that one
   command and is never kept. An activation can't be stopped halfway. When
   Next boot is safer, ⏎ is Next boot and s switches anyway.

⭐ **Next boot is safer this time** (2026-12-04, after a live switch that brought
a new kernel left Sisyphus half crashed). A switch changes the system under
programs that are already running: they keep what they started with, whatever
starts afterwards gets the new versions, and the kernel doesn't change at all
until a restart. When the build changes something that leaves a running desktop
half old and half new, the review says so at the top (one headline and one
sentence per reason), its rows read *safer at boot*, and **Next boot becomes
the default**: ⏎ in the terminal, the filled button in the panel. *Switch now*
stays one key away. It's `live_risks` and the `_LIVE` table in `deploy.py`,
sent to the panel as the review's `risks`. What counts:
- **a new kernel**, by store path: the build's against the one it **booted**
  and the one its system has (`look()` reads both). A same-version rebuild
  counts. A kernel an earlier switch already left waiting doesn't, since this
  deploy changes nothing there and the home screen already says a reboot is
  due. Nor does going back to the running kernel.
- **mesa / the NVIDIA driver**: `/run/opengl-driver` moves under open windows,
  and NVIDIA's userspace outruns its kernel module, so programs started after
  the switch lose the GPU. Only a different *driver* version counts: the
  nvidia-x11/nvidia-open version carries the kernel's, so a kernel bump alone
  moves it.
- **glibc / linux-pam**: the running lock screen loads the new PAM modules
  (`/etc/pam.d`) into an old process.
- **systemd**: re-executed under the session, while logind never restarts.
- **niri / Hyprland / noctalia**: the running one stays old until you log out,
  while `niri msg`, `hyprctl` and the `noctalia msg` keybinds are the new one.

Not on it, on purpose: dbus (a switch only reloads it), firmware (read at boot),
and ordinary libraries (a Nix program carries its own; only what's reached
through a shared path can mix). ⚠ Missing modules are **not** the kernel's
risk: nixpkgs' kmod searches `/run/booted-system/kernel-modules` first, so the
running kernel's modules still load after a switch. Matching is on dix's names
(everything before the first `-<digit>`): a package renamed upstream silently
drops off the list.

⭐ **The build is kept.** The out-link is a GC root, so *Not now* (esc at the
review) — or cancelling the password box — loses nothing: the machine shows
*built · not switched yet*, and ⏎ on it later, from here or from the panel, goes
straight back to the review without building again. A switch or boot drops it
(the new generation roots the system from then on). A failed activation keeps it,
so ⏎ goes back to the review and trying again is one key. A build identical to
what runs is dropped on the spot (nothing to switch, nothing asked), and a new
build replaces the old one. The panel's *Forget it* throws one away (`--json
discard <Host>`).

After it works the box shows took · built · changes · closure · generation and
what restarted, and **r reboots** — it always asks first ("anything unsaved is
lost" here, "whatever it's doing stops" for another machine). After *Next boot*
it says plainly that nothing has changed yet.

⚠ The command line (`system-rebuild USER SYSTEM`) and the classic menus have **no
review stop**: they diff and activate in one go, as before.

**The tools.**
- **Control** (`control.py`) — this desktop's own switches. Each part shows only
  where its command or unit exists, which today means Sisyphus. **Rain**: r on/off,
  1–4 the presets (drizzle · rain · downpour · storm — on Control the digits pick
  presets, not machines), l lightning, d drift (the slow wander behind the glass),
  f flash (`rainglass …`). **Wallpaper**: w
  opens skwd's picker. **Streaming**: t swaps Wolf ⇄ Sunshine — it asks the
  password (Wolf is a system unit) and lasts until the next boot, when Wolf is
  back. **No lights and no Eclipse/Kodi**, on purpose (2026-12-03): those belong
  to the Asgard dashboards, and rock doesn't want them here.
- **Maintain** — g Git sync · u Update inputs · x Clean up (this machine) · c
  Check hosts · k Sync books (Sisyphus) · R Reset to GitHub; with no `~/Dots`, c
  is *Get the repo* and C is Check hosts. Clean up and Reset ask first. These —
  and Apollo's tools — still run on the full job screen (live log, stage chips,
  nixmon, tiles, confetti).

  **Update inputs is drawn live** (`flakemon.py`, 2026-12-03). Plain `nix flake
  update` prints nothing until it has finished: its progress bar is in no log,
  so a slow GitHub or a big tarball looked exactly like a hang. It runs with
  nix's JSON log now, and the screen shows what it's on this second, a bar of
  inputs checked, and a row per input: asking GitHub, fetching a new commit
  (bytes so far, and the rate), moved (old date → new, in green), or failed.
  When nix is done it reads `flake.lock` again, so the final rows are right even
  where nix's activities said too little. The input names come from the lock's
  root, and the activities are matched by GitHub owner/repo (the docstring at
  the top of `flakemon.py` shows what nix 2.34 emits for one input).
- **History** — the jobs from `~/.local/state/system-rebuild/history.jsonl`
  (a log, not config: delete it and the app just forgets), newest first. The panel
  reads and writes the same file; the bash command line doesn't.
- **Help** (`help.py`) — a page each: Getting around, Deploying, Control,
  Maintain, Apollo, The panel, The machines, Command line, Words. `?` opens it
  from anywhere. **A new key or button needs a line on its page.**
- **Apollo** (last in the machine list) — d deploy a machine from the stick, s
  SSH into it (`apollo-connect`), w write or refresh the stick, k a fresh tailnet key. Its
  deploy menus keep a preview beside them (`panels.py`, the only previews left).

**Questions are boxes** (`ui.ChoiceModal`). One that could hurt — reboot, clean
up, reset — **starts on the safe answer**, and only the dangerous answer is red
(the safe keys are `no · cancel · keep · skip`), so a stray ⏎ never deletes or
reboots anything. Before 2026-12-03 the clean-up question put *Yes* first and a
reboot of another machine didn't ask at all.

**Kept from before:** every command runs in a pty the app owns (`runner.py`), so
sudo's prompt, nixos-rebuild's `--ask-sudo-password` and ssh's "trust this
host?" all land in the app as pop-up boxes; the terminal's title follows the job,
and a job of 15 s+ that ends — or wants a password — while you're in another
window rings the bell and sends a `notify-send`; every status lookup is async, so
nothing freezes; commands that need the real terminal (SSH, the apollo-* tools)
run with the app stepped aside.

**JSON mode** (`jsonmode.py`) is the app with no screen, for the panel:
`system-rebuild-tui --json VERB …` prints one JSON object per line, its `"ev"`
saying what it is. Verbs: `status [--local]` (everything the panel shows;
`--local` skips the ssh looks), `build | review | discard | generations <Host>`,
`activate <Host> switch|boot` (the only one that asks for a password), `bootgen
<Host> <N>`, `reboot <Host>`, `stream wolf|sunshine`, `gc [Host]`, `sync`,
`update`, `check`, `books`, `reset`, and `stop` (refused mid-activation).
`--detach` runs the job in a session of its own and returns at once with
`{"ev":"detached","pid":…,"log":…}`; `current.json` names the running job, and
there is one at a time (a second gets `{"ev":"busy"}`). Handy by hand too:
`system-rebuild-tui --json status --local | jq`.

A maintenance job also sends `{"ev":"progress","kind":"maint",…}` every half
second while something moves, and every two seconds while nothing does, so its
clock keeps ticking. It carries `elapsed`, `quiet` (seconds since it last
printed a line), `last` (that line), and for an update `now`, `frac` and
`flake`, the per-input rows (`FlakeLog.as_dict()`). The panel draws those rows.
For any other job it shows the clock and, after 10 s of silence, says the job
is still going: some steps, such as optimising the store, print nothing until
they finish.

⚠ The app keeps its own copy of the host table (`hosts.py`) and of the rebuild
pipeline (`deploy.py` for deploys, `jobs.py` for everything else) — the bash
script is still the command line. A new machine, or a change to how a rebuild
runs, goes in both. The help pages are in `help.py` (the app) and the `help_*`
functions (the command line's `system-rebuild help`).

⚠ **Glance-style trap, Textual edition:** Textual won't tween a CSS `offset` (it
only animates plain numbers and colours), so slides step the offset themselves
(`ui.slide`). And `offset`, `size`, `region`, `name` are Widget attributes — a
widget's own field with one of those names breaks it. Test headless with
`App.run_test()` + `save_screenshot()`, with stand-ins for `nix`, `dix`,
`nixos-rebuild`, `ssh` and `sudo` first on PATH. To read what the box says, parse
the `<text>` runs out of `export_screenshot()`'s SVG: the box draws with the line
API, so there are no widgets in it to query.

### The panel (noctalia — Sisyphus, 2026-12-03)

The same jobs in a window: `Resources/Noctalia-Plugins/rebuild/` (Luau, plugin
`rock/rebuild`, `plugin_api = 48`), packaged and turned on by
`Modules/Desktop/rebuild-panel.nix`, Sisyphus only. It has three parts:

- **bar** (`bar.luau`) — first in the bar's end section, ahead of volume: a
  hammer that turns into the job's progress, a lock when a password is wanted,
  an eye when a build waits for review. A click opens the window.
- **panel** (`panel.luau`) — 1240×820, floating, mid-screen, with the keyboard
  (exclusive focus), so a password can be typed the moment it's asked for.
  **Mod+R** toggles it (`Modules/Desktop/niri.nix`; Reset Height moved from Mod+R
  to Mod+Ctrl+R, niri's own default for it). It was 1080×720 until the real
  font, wider than the one it was drawn with, pushed buttons out of their cards.
  The sidebar is Overview · the machines · Control · Maintenance · History, and
  Help is the ? at the top. A machine's page is the terminal's three steps, with
  *Switch now* / *At next boot* / *Not now* at the review (*At next boot* is the
  filled one, under a warning box, when it's the safer choice: `U.risks`), and
  *Forget it* for a kept build. Esc, ✕ or a click outside shuts it, and nothing that runs stops
  with it. While a job runs, the card at the bottom of the sidebar and the
  Overview's banner both say what it's doing this second (`jobNow`): a flake
  update's input or download, else the step it is on and its clock, else the
  last line it printed.
- **service** (`service.luau`) — follows the running job's log (`tail -F --pid`)
  even with the window shut, keeps the status fresh, sends a notification when a
  job wants you, and picks a running job up again after a shell reload
  (`current.json`) or a sleep (`onResume`).

A machine's **Housekeeping** card is a list of chores, beside *Generations*. Each
row says what the chore does and has its own button: *A shell on it* (`ssh` in a
terminal), *Clean up* (old generations, then the store) and *Reboot*. They used
to be one row of buttons, and the last ones fell off the card's right edge.

**Nothing in it ends in "…"** (2026-12-04): not a button (*Reboot*, *Sync*,
*Clean up*), not a status word, not a line cut to a length. rock reads an
ellipsis as text that didn't fit, so long text wraps instead: a commit subject,
a key/value row, a job's log line, the branch in the sidebar. The terminal app
dropped its "…" status words too, lists the review's commits one to a line,
and its flake view wraps the *unchanged* list. What it still cuts is a fixed
column (a package name longer than its slot) or a row wider than the window.

It does nothing itself: every action is `system-rebuild-tui --json --detach VERB …`
(JSON mode, above). Kept builds, the history and `deployed/<Host>.json` are
shared with the terminal, so a build made in one is reviewed in the other.

**To open it on a page:** `noctalia msg panel-open rock/rebuild:panel <page>`,
where the page is a host name (`Asgard`), `control`, `maint`, `history` or
`help`. With no page it keeps the last one.

**Passwords.** A question arrives as `{"ev":"ask", …, "answer": <path>}`. The
panel writes `{"answer": …}` (or `{"cancel": true}`) to `<path>.tmp` and renames
it over `<path>`, and the job takes it at once and deletes it. It all lives in
`$XDG_RUNTIME_DIR/system-rebuild` (0700, tmpfs): a password is on disk for at
most a tenth of a second, readable only by you, never in a log, and never in
noctalia's state.

**How it gets in.** A `path` plugin source: noctalia scans a read-only directory
for subdirectories named after the id (`rock/rebuild` → `rebuild/`).
`rebuild-panel.nix` builds that directory, `noctalia-plugins-dots`: a copy of
the plugin plus a generated `config.luau` holding the store paths of
`system-rebuild-tui` (which isn't on PATH) and `tail`. It then adds the
directory through `my.noctalia.plugins.sources`, enables the id through
`my.noctalia.plugins.enabled`, and puts the widget first via
`my.noctalia.barEndFirst` + `lockedSettingsExtra.widget.rebuild.type =
"rock/rebuild:bar"`. All of these add to the shared lock rather than restate it
(`Claude/noctalia.md`). A rebuild changes the store path, and noctalia reloads
the plugin. The GUI can disable it or move the button; the next rebuild puts
both back. The manifest's `dependencies` is display-only.

⚠⚠ **noctalia keeps props you stop passing.** Its reconciler
(`src/scripting/ui/ui_tree_reconciler.cpp` in noctalia's source) applies only
the props present in a render. A prop that was set once and is then left out
**keeps its old value**. That holds for `visible`, `opacity`, `flexGrow`, every
frame prop of a row, column, scroll or box (fill, radius, border, gap, padding,
align, justify, min sizes), and a button's glyph, variant, enabled and selected.
Label colour, size and weight, glyph colour, tooltips and callbacks do reset.
On top of that, a child pairs with the first unused old sibling of the same type
(and key), so unkeyed nodes pair in order, and a card from one page is reused
for the next page's card. When this bit, the sidebar's old page stayed lit after
moving, and cards inherited each other's borders.

**The fix is `U.settle(tree)`** (`lib/ui.luau`), run on the whole tree right
before `panel.render`. It fills every absent prop with what noctalia gives a
fresh node, so every render states everything. So write `nil` freely
(`fill = sel and … or nil`). A new kind of node, or a prop that can come and go,
needs its default in `DEFAULTS` there. `settle` never touches `visible`, because
a glyph's `suppress()` uses it. There is no "none" colour token: `U.CLEAR` is
`#00000000`.

**Testing it:**
- `noctalia plugins lint <dir>` on the built package should report 0 errors.
- Drive the JSON mode by hand (above).
- To see it in the real shell, headless (how it was checked on 2026-12-03):
  - Run sway with `WLR_BACKENDS=headless WLR_RENDERER=pixman
    WLR_LIBINPUT_NO_DEVICES=1` and a **short `XDG_RUNTIME_DIR`**: sway's IPC
    socket path has to fit in 108 bytes, or sway segfaults.
  - Start `dbus-daemon --session --config-file=<dbus>/share/dbus-1/session.conf`.
  - Start noctalia on Mesa's software EGL (`__EGL_VENDOR_LIBRARY_DIRS=<mesa>/share/glvnd/egl_vendor.d`,
    `LD_LIBRARY_PATH=<mesa>/lib`, `LIBGL_ALWAYS_SOFTWARE=1`), with Sisyphus's
    `noctalia-settings-lock.toml` copied to `$XDG_STATE_HOME/noctalia/settings.toml`.
  - Open pages with `panel-open … <page>` and grab them with
    `grim -g "660,130 1240x820"` (the window, on a 2560×1080 output).
  - **Use Sisyphus's font.** noctalia's own UI asks fontconfig for `sans-serif`
    (the lock's `font_family` is only the network widget's). On NixOS that is
    DejaVu Sans, which is wider than what a bare headless box picks. Point
    `FONTCONFIG_FILE` at a `fonts.conf` that includes the system one and maps
    `sans-serif` to DejaVu Sans, or the panel looks roomier than it is. That is
    how the clipping of 2026-12-03 slipped through.
  - The packaged `system-rebuild-tui` uses the real ssh. To show a machine as
    online, load a copy of the plugin whose `config.luau` points `tui` at a
    wrapper with stand-ins first on PATH.
  - There is no hot reload. To pick up an edited copy, run `noctalia msg plugins
    disable rock/rebuild`, then `enable` it again.
  - The headless seat has no pointer, so clicks can't be tested this way. Drive
    the jobs from the command line instead (`--json --detach build <Host>`, then
    open the page).
  - Look over every page for a "…" (above). noctalia draws it only when a label
    runs out of lines, so a test of the tree won't find it: the screenshot will.

## The blank screen on a booted stick — two separate causes

Both hit on her RTX 3070 the first time the stick (then the ISO) was used on real
hardware, and both looked identical from the outside: monitors dark, machine
apparently dead. The installed stick keeps both fixes.

**1. The ISO autostarted a graphical session.** Fixed by booting to a text console
(see above). But fixing that alone was not enough.

**2. The display-manager framework claimed tty1 and then had nothing to run.**
`Modules/Desktop/niri.nix` sets `services.xserver.enable = true`, which switches on
`services.displayManager`. That framework reserves tty1 for a display manager. Force
`sddm` and `greetd` off but leave the framework on, and you get the worst case:
`display-manager.service` **fails** (nothing to launch) *and* `getty@tty1` is never
started, so nothing paints. The machine is booted, networked and SSH-able the whole
time.

The fix needs all of:

```nix
services.xserver.enable            = lib.mkForce false;
services.displayManager.enable     = lib.mkForce false;
services.displayManager.sddm.enable = lib.mkForce false;
services.greetd.enable             = lib.mkForce false;
services.getty.autologinUser       = lib.mkForce activeUser;
systemd.services."getty@tty1" = { enable = true; wantedBy = [ "getty.target" ]; };
```

That last block is not redundant. `services.getty` only adds `autovt@tty1` to
`getty.target.wants` when `displayManager.enable` is false — and on the ISO that
want **still did not materialise**: `getty.target` came out as a bare symlink to
systemd's upstream unit with nothing wanting a getty on it. Verified by checking for
the symlink in the built system:

```bash
ls $(nix eval --raw .#nixosConfigurations.rock-Apollo.config.system.build.toplevel)/etc/systemd/system/getty.target.wants/
# must list getty@tty1.service
```

Check that, not the option value, when the console is dead.
