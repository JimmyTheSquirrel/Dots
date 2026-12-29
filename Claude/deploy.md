# Deploying — the Apollo USB

A full NixOS **installed on a USB stick**: boot any computer from it to fix the system on
its disk, or to install one from Sisyphus. It comes up in the usual niri + noctalia
desktop, signed in from the repo's secrets, on the tailnet, with this repo in `~/Dots` —
and **forgets everything at shutdown**.

Built from `Hosts/Apollo/`: `system.nix` (what's on it), `_disko.nix` (the layout),
`_hardware.nix` (every machine's hardware). Until 2026-12-26 it was an ISO on a Ventoy
stick; rock asked for *"a full system just ready to go … returns to its boot state every
time I shut down"* and for the ISO route to go.

## The whole workflow

```bash
apollo-install                    # put Apollo on the USB stick, or update the one it's on
# boot the stick on the target machine, then either fix it there:
apollo-rescue                     # (on the stick) open the NixOS on its disk
# or install it from Sisyphus:
apollo-connect                    # waits for it to appear, then SSHes in
apollo-deploy --vm-test kitkat-Elektra    # prove the disk layout, touch nothing
apollo-deploy kitkat-Elektra              # install (ERASES the target's disks)
```

Afterwards, ongoing rebuilds go over the tailnet:

```bash
system-rebuild kitkat Elektra     # from Sisyphus: nixos-rebuild --target-host kitkat@elektra
                                  # on Elektra itself: the same command rebuilds in place
```

## How it wipes itself

**`/` is a tmpfs** (`_disko.nix`): it lives in RAM, so it is empty at every boot and gone
at every shutdown. This is what people call *impermanence*, or "erase your darlings". NixOS
needs only `/nix` and `/boot` to start and makes the rest again: `/etc`, the users, and the
home folder through Home Manager. There is no list of things to clean, and no
`impermanence` flake input, because there is nothing to persist by path.

| Stays on the stick | |
|---|---|
| `/boot` | the boot menu and its kernels |
| `/nix/store`, `/nix/var` | the system and the version before it. A rebuild made on the stick is kept |
| `/nix/keys/age-keys.txt` | the age key that opens `Secrets/secrets.yaml` |
| `/mnt/storage` | **Apollo - Storage**: all of the stick past the first 33 GiB (1 for `/boot`, 32 for `/nix`), an ordinary exFAT USB drive that Windows and macOS open too. About 220 GB on a 256 GB stick |

**The two parts by name** (rock, 2026-12-28): *Apollo - System* and *Apollo - Storage*, in the panel
and in our file managers. The file manager's come from a udev rule (`UDISKS_NAME`,
`Modules/Core/polkit.nix`), so any stick has them without being touched. On other computers the
label on the stick shows, and exFAT's holds only 11 characters, so Storage is *Apollo Data* there. An
update sets both labels on an older stick.

**Why 32 GiB for a system of about 11**: none of it is for temporary files, which are in RAM. It's
two versions, and most of a third while an update copies in: after a big `nix flake update` they
share almost nothing. `apollo-install` clears out all but the newest version before it updates, and
`apollo-tidy` all but two when the stick boots. The size can only change with a wipe.

- ⚠️ **`~/Dots` goes too.** It is cloned fresh from GitHub at boot (`apollo-dots.service`),
  so a change made on the stick is lost unless it is pushed before the shutdown.
  `apollo-status` says so every time.
- What a session built or `nix shell`ed is still in the store afterwards, with nothing
  pointing at it. `apollo-tidy.service` sweeps it **as the stick next boots**. ⛔ Don't turn
  `nix.gc.automatic` back on there: a sweep in the middle of an install could take a system
  that is only half copied.
- ⚠️ **Every boot is a first run.** Anything that greets a new user greets this one every time,
  so what does is answered in `Hosts/Apollo/system.nix`: noctalia's welcome window
  (`shell.setup_wizard_enabled`), Claude Code's first questions, and gnome-keyring's
  "choose a password for the new keyring" (a keyring with no password is laid down at boot).
  A new app on the stick may need the same.
- The home folder can use half the RAM at most (`size=50%`). Builds don't count: Nix does
  them in `/nix/var/nix/builds`, on the stick.

## Signed in from the secrets

The stick opens `Secrets/secrets.yaml` with **its own age key** (`&apollo` in `.sops.yaml`),
which `apollo-install` carries over from the old stick's `keys/` folder, and gets:

| From the secrets | For |
|---|---|
| `tailscale-installer-key` | joining the tailnet by itself (`tailscaled-autoconnect`) |
| `wifi-ssid`, `wifi-password` | the house Wi-Fi |
| `user-password-hash` | rock's password, for the lock screen |
| `anthropic-api-key` | Claude Code, until there is a `claude-oauth-token`. ⚠️ This bills the API account, and Claude asks before using it |
| `claude-oauth-token` (optional) | Claude Code on the subscription. From `claude setup-token`, good for a year |
| `apollo-ssh-key` (optional) | a private key the other machines and GitHub accept: to deploy to them **from** the stick, and for `git-sync` to push. `~/Dots` is cloned over https and pushed over ssh |

The two optional ones are looked for by name (`hasSecret` in `system.nix`), so the stick
builds without them and picks them up at the next `apollo-install` once they are there.

⚠️ **Whoever holds the stick can open every one of rock's secrets.** That was already true of
the Ventoy stick, which carried the same key: possession of the stick is the control. The
key is a file on it, mode 0600, and never in the Nix store.

⚠️ **The tailnet key lasts 90 days at most.** A stick older than that boots fine but doesn't
join by itself; `apollo-status` says *NOT CONNECTED*, and `sudo tailscale up` signs it in by
hand. To renew: mint one **ephemeral + reusable + pre-approved + tagged `tag:installer`**,
`sops set` it as `tailscale-installer-key`, then `apollo-install`.

## Getting it online

It joins the house Wi-Fi by itself, and any cable. Anywhere else:

- **On the desktop:** click the network icon by the clock. It lists the networks in range;
  pick one, type its password. A wrong password brings the box back.
- **On a text console:** `nmtui`, *Activate a connection*, arrow down to
  the network, Enter.

Once it is online it joins the tailnet by itself (it keeps trying), so `apollo-connect` works
from there on. A network typed in by hand is forgotten at shutdown like everything else; one
that should stay belongs in `Hosts/Apollo/system.nix`, next to `home`.

Both ways were tried in a VM with a simulated Wi-Fi card and access point (2026-12-26). The
firmware for Intel, Realtek, MediaTek, Broadcom and Qualcomm cards is on the stick.

## `apollo-install`

Finds the USB drive, and:

- **Apollo is on it already** → updates it in place (`disko-install --mode mount`). Nothing is
  wiped, Storage included, and the version it had stays in its boot menu. (Tried 2026-12-28: a
  file in Storage came through an update unchanged. A stick from before Storage updates as well,
  and gets one only when it's wiped.)
- **Anything else, or `--wipe`** → shows what's on it, copies its `keys/` folder to
  `~/.local/share/apollo/Apollo/keys`, checks that a key there really opens the secrets, and
  only then asks you to type `apollo` before it erases the drive. ⚠️ That erases Storage as well.

It refuses anything that isn't a USB drive, one too small for the layout (the sizes are read out
of `_disko.nix`, here and in `stick.py`: keep them as `size = "32G";` on a line of their own),
the drive the machine is running from, and to run
with **two Apollo sticks plugged in**: disko finds partitions by name, theirs are the same, and
it could write to the wrong one. On the stick itself, `system-rebuild rock Apollo` rebuilds it in place like any other machine.

⛔ **The disk is called `apollo` in `_disko.nix`, not `main`.** disko labels partitions
`disk-<name>-<partition>` and Elektra's disk is `main`: with the stick in her machine there
would be two `disk-main-ESP`, and each system could mount the other's as its `/boot`.

Two flags are for whoever already chose the drive (the panel): **`--update`** refuses to do
anything else, so a stick that lost its Apollo is never wiped by an update, and **`--is ID`** (its
serial, size, vendor and model) refuses a drive that isn't the one that was picked, looked at again
after `apollo` is typed, since `/dev/sda` can be another drive a minute later. The password is
asked for before anything is looked at. With `APOLLO_STEPS=1` it prints `::step` and `::found`
lines for the panel.

## `apollo-rescue` — fixing a machine that won't boot

On the stick. It looks through the machine's own disks for a NixOS, mounts it at `/mnt` with
its `/boot`, and offers a **shell inside it** or a **rebuild from `~/Dots`**
(`nixos-install`, so its files stay and its old version is still in its boot menu). Then
`apollo-rescue close` and reboot. It never formats anything.

- The system it opens is the one the machine **last switched to**, whichever profile that is
  in. `profiles/system` alone would be wrong for Sisyphus, whose builds go in
  `system-profiles/sisyphus`.
- A rebuild lands in the default profile, so on Sisyphus it shows as a low version number in
  the menu until the next `system-rebuild` there.
- An encrypted disk has to be opened first (`cryptsetup open`). None of ours are.

## Why deploying from Sisyphus works

`nixos-anywhere` checks the target's `/etc/os-release` for `VARIANT_ID=installer`
and, when it finds it, **skips the kexec phase**. Apollo sets that marker
(`system.nixos.variant_id`), so nothing re-boots mid-install and the SSH session — along
with the tailnet link carrying it — survives from start to finish. Without that, kexec would
drop the connection the moment the install began.

Tried end to end on the installed stick (2026-12-26, in a VM): the real `apollo-deploy`, with
Elektra's disk layout, onto an empty NVMe disk. It then started on its own, with the planted
ssh host key.

`nixos-anywhere` is already in `Modules/Desktop/desktop.nix` (Sisyphus, Elektra) and on
Apollo, so it needs no flake input.

## Things that will bite

- **Secure Boot must be off** on the machine you boot. The stick's boot loader isn't signed.
- **UEFI only.** Every machine here is; a BIOS-only one won't see the stick.
- **The stick makes a new SSH host key on every boot** (it starts empty). A plain
  `ssh rock@apollo` therefore trips `REMOTE HOST IDENTIFICATION HAS CHANGED` every
  single time. `apollo-connect` and `apollo-deploy` pass
  `StrictHostKeyChecking=no` + `UserKnownHostsFile=/dev/null` for exactly this
  reason — a new identity each boot is expected, and the tailnet already
  authenticates the node.
- **`nix.settings.trusted-users` must include `rock` on the stick**, or `--build-on local`
  (build on Sisyphus, `nix copy` over) fails on the copy.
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
- **No password in the config, by design.** `users.users.*.password` is written verbatim into
  `/nix/store/*-users-groups.json` (mode 0444). The stick's comes from sops, as on the other
  machines, and SSH takes keys only.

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

Remote → *(machine)* → **Garbage collect** runs `nix-gc` on that machine and reports what
it freed there. **Asgard has no deploy-tools** (only Sisyphus and Elektra import that
module), so the app sends the packaged script's own text over ssh (`remote_gc()` in
`Resources/Rebuild/rebuild/jobs.py`) rather than calling it there. ⚠️ So
`Resources/Scripts/nix-gc.sh` may need nothing but bash, coreutils, nix and sudo. Until
2026-12-25 the steps lived twice, the second time as a string in `jobs.py`.

It is **one** ssh, because sudo caches its timestamp per tty and separate ones would each
ask; and a step that fails sets `rc` and lets the rest run.

### What Clean up deletes, and what it leaves

rock noticed old versions still there after a garbage collect (2026-12-25). It was
`nix-collect-garbage -d`, which leaves more than it sounds like:

| Left behind | Why | Now |
|---|---|---|
| Home Manager's old versions (Sisyphus, from before 25.11) | root's `-d` never looks in a home directory | deleted |
| The boot menu's lines for deleted versions, and their kernels on `/boot` | only the bootloader's installer clears those, so the menu offered versions that couldn't start until the next rebuild | the menu is written again before the store is collected. The weekly collection does it too, right after (`Modules/Core/base.nix`) |
| The newest version of **every** profile, used or not | `-d` keeps each profile's current one | listed at the end, with the line that lets go of it |
| Builds waiting at their review, `./result` links | they are GC roots | listed, the same way |

It keeps the newest version and, if that's another, the one the machine was **started
from**: after a *Next boot* that is the last one known to start.

- ⚠️ The menu is written from the profile that was set **last**, never from
  `/run/current-system`, which would undo a *Next boot*.
- ⚠️ GRUB's installer copies new kernels to `/boot` before it deletes old ones, so on a full
  `/boot` it fails, and so does every rebuild. The script then clears the kernels whose
  store path is gone and writes the menu again.

### A retired **named profile** is invisible to GC — and it owns boot entries

Asgard still carries `/nix/var/nix/profiles/system-profiles/asgard → asgard-21-link`, a **17.8 GiB**
closure from **2026-07-27**, left over from the retired self-managed mode (`H_MODE=managed`, dropped
2026-09-12). Found during the 2026-11-13 audit.

⚠️ **No garbage collection will ever remove it.** Each profile keeps its **current** generation, and
generation 21 is that profile's current one. So the closure is pinned forever by a profile nothing
writes to any more. *Clean up* lists it at the end (since 2026-12-25); only deleting the profile links
lets go of it:

```bash
sudo rm /nix/var/nix/profiles/system-profiles/asgard \
        /nix/var/nix/profiles/system-profiles/asgard-21-link
```

**And it has boot entries, which fixes the order.** systemd-boot's builder discovers named profiles
on its own — `get_profiles()` iterates `/nix/var/nix/profiles/system-profiles/` and returns every
name that doesn't end in `-link`, and `generation_dir()` resolves `{profile}-{generation}-link` — so
it writes `… [asgard] - Configuration 21` entries just like the default profile's. Therefore:

> **delete the profile → write the boot menu → *then* GC.**

The installer's `remove_old_entries()` drops the `[asgard]` entries once `get_profiles()` stops
returning that name. **GC first and you get a menu entry pointing at a deleted store path** — an
option that fails to boot. *Clean up* goes in that order by itself, so it needs no rebuild in between
(tried 2026-12-25 with Asgard's own installer on a pretend Asgard).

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
the first way in. Apollo runs a plain `tailscale up`, and access is OpenSSH plus the
authorized key from `Modules/Core/base.nix`.

## Console first, then the desktop

The ISO used to greetd-autologin straight into niri. On unknown hardware a graphical
session is the most fragile thing you can autostart, and when it fails you get black
screens and no way to tell whether the machine is alive, still booting, or wedged —
which is exactly what happened on the first real boot.

So there is still no greeter. tty1 logs in by itself, and its login shell starts niri **only
if `apollo-gpu` finds a screen niri can draw on**: a graphics card with a render node and a
monitor on it. Quit niri, or have no such screen, and you are at a console showing
`apollo-status`: tailnet state and IP, the command for Sisyphus, the disk list (which is what
`installDisk` in `Hosts/<Host>/_disko.nix` needs), the GPU (which is what
`hardware.nvidia.open` needs) and RAM. It prints on ssh login too.

- **Ctrl+Alt+F2 is always a logged-in console**, whatever the desktop is doing.
- ⚠️ niri doesn't exit on a card it can't draw with. It runs on with the last text frozen on
  the monitor, which looks like a crash. `desktop` (what tty1 runs, and what you type to
  start niri by hand) gives it 30 tries to get a picture out, then stops it and says so.
- **AMD, Intel and NVIDIA** (since 2026-12-26). NVIDIA's own driver is on the stick, the same
  version as Elektra's, and loads only when there is an NVIDIA card in the machine
  (`_hardware.nix`: a udev rule, because NixOS loads `nvidia-drm` by itself only with X on).
  - ⛔ Don't import `Modules/Core/nvidia.nix` for it: its environment variables (`GBM_BACKEND`,
    `__GLX_VENDOR_LIBRARY_NAME`, …) send every program to NVIDIA, on an AMD machine too.
  - ⛔ And don't let nouveau back in: it blacked out her card.
  - It covers RTX 20 / GTX 16 and newer. An older NVIDIA card gets the console.
  - ⚠️ **Not yet seen on a real NVIDIA card.**
- **`text-only` in the boot menu** loads no graphics driver at all. For a card that shows a
  black screen with its own.
- ⚠️ `niri-session` starts itself again through a login shell, which reads the same lines.
  `APOLLO_DESKTOP` is what stops that going round for ever.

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
  Apollo      Deploy (host → Dry run / VM test / INSTALL) · SSH · Put it on the stick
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
and kernel, failed units, a kernel waiting for a reboot; *needs* — a rebuild, a
reboot or nothing (below), with the commits since it was last switched under it
(known once it has been deployed from here: each deploy writes the commit it was
built from to `deployed/<Host>.json`); *usually* — how long its builds take, with
a sparkline. Other machines are looked at over ssh
(batch mode) every 3 min, this one every 30 s. Buttons: ⏎ **Build & review**
(*Review the changes* when a build is kept) · g **Generations** (⏎ on an older
one makes it the one the next boot starts — the way back from a bad deploy; asks
the password) · x **Clean up** · s **SSH** (other machines).

**Does a machine need a rebuild?** Both front ends say so in a word, and it is
**worked out, never counted** (2026-12-26). They used to put the number of commits
since the last switch beside the machine, bare and amber. rock couldn't tell what
it counted, and it wasn't worth telling: most commits are notes or another
machine's, so it asked for rebuilds that change nothing, and it showed one for a
change that had been switched to first and committed after.

- `deploy.py`'s **`check()`** asks Nix which system the checkout makes for that
  machine, uncommitted changes included: `nix eval --raw --read-only
  --no-eval-cache .#nixosConfigurations.<attr>.config.system.build.toplevel`. The
  path it names is the one a build would make, so if the machine runs it, a rebuild
  would change nothing. `--read-only` means nothing is built **and nothing is
  written to the store**, not even the `.drv` files.
- **A pull or a commit is noticed within a few seconds** (2026-12-27): both front
  ends read the checkout's commit straight from `.git` every 2 s (`repo_ref()` in
  `deploy.py`, `repoRef()` in `service.luau`, keep them in step). An edit that
  isn't committed waits for the regular look (30 s in the terminal, a minute with the
  panel open, ten with it closed).
- It takes ten seconds or so a machine, so it runs behind the screen, **all of them
  at once** (2026-12-27; one after another, Asgard always came last). The answer is kept in `target/<Host>.json` under the checkout's
  `tree_key()` (the commit, plus a hash of whatever isn't committed) and is only
  worked out again when that moves. A finished build writes it too. It runs at
  `nice 5`; ⚠ at 19, a build on every core starved it past its limit. The limit is
  4 minutes, for the inputs Nix downloads first after an update; ⚠ the panel runs it
  with `runStream`, since noctalia stops a `runAsync` after 60 s whatever it's told.
- ⛔ **Never `builtins.readFile "${src}/x"` in a module**, where `src` is a folder of
  this repo: it needs the folder in the store, and `--read-only` puts nothing there, so
  the check fails (*path … is not valid*) after any change in that folder. Write
  `src + "/x"`. Rainglass did this until 2026-12-27.
- **`verdict()`** turns it into the word: `rebuild`, `reboot` (what it boots next
  is the new build, or its new kernel waits), `fine`, `checking`, `unsure` (the
  checkout doesn't evaluate: it shows Nix's reason, and tries again when the
  checkout changes or after half an hour; if it only ran out of time, after five
  minutes), or nothing for a machine nobody could look at. It's decided there and
  nowhere else, so the two can't disagree.
- ⛔ **Don't put a bare number beside a machine again.** The commits themselves are
  on its own page, under *New since its last switch*. Every number in the panel
  says what it counts: *3 files not committed*, *2 to rebuild*, *6 packages, 2
  rebuilt*.

**Deploying happens in the box, in three steps** — `deploy.py`, the one pipeline
both front ends drive:

1. **Build** — `nix build …toplevel --out-link ~/.local/state/system-rebuild/kept/<Host>`,
   here, as you. No password, and nothing changes anywhere. Drawn live by
   `nixmon.py` (every running derivation, every download). esc stops it.
   When it fails, both front ends name the package that broke and show the end of
   its log. Nix says *1 dependency failed* again for everything above that package,
   up to the system itself, so the first errors are the ones that count, not the
   last: `NixLog.root_errors()`.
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
   `user-units`, `dbus-1`, `sw` — `PLUMBING`) sorted last, and whatever moved
   version left out, since dix has it already (`linux` used to be in both lists).
   The app shows them as *Rebuilt with no version change*; the panel has them in
   the one list with the rest, marked *rebuilt*, with a filter of their own, and
   says both counts wherever it counts: *6 packages, 2 rebuilt*. After an input
   update that's thousands of things, so the panel is sent how many (`config_n`)
   and the first 300 by name. ⚠ In **three** places — `deploy.py`/`home.py` (the
   app), `panel.luau`'s `changeRows` and `model.luau`'s `M.changed` (the panel);
   keep them in step.
   When the two systems can't be compared at all (the machine is asleep, or what it
   runs isn't on this disk), it says that, never *nothing* or *0*.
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
  opens skwd's picker. **Streaming**: Wolf and Sunshine, each its
  own switch — T for Wolf (asks the password, a system unit), t for Sunshine (a
  user unit, no password). Off lasts until the next boot. **No lights and no Eclipse/Kodi**, on purpose (2026-12-03): those belong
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
  SSH into it (`apollo-connect`), i put it on the stick (`apollo-install`). Its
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
`--local` skips the ssh looks), `needs <Host>` (whether it needs a rebuild,
worked out if `status` had to say `checking`), `build | review | discard | generations <Host>`,
`activate <Host> switch|boot` (the only one that asks for a password), `bootgen
<Host> <N>`, `reboot <Host>`, `stream wolf|sunshine on|off`, `gc [Host]`, `sync`,
`update`, `check`, `books`, `reset`, `stick update|wipe <drive id>` (Apollo onto a USB drive),
`link <file>` (watches the PC booted from it, until the file goes), and `stop` (refused
mid-activation, and once a stick is being written).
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

### The panel (noctalia — Sisyphus, 2026-12-03, redrawn 2026-12-26)

The same jobs in a window: `Resources/Noctalia-Plugins/rebuild/` (Luau, plugin
`rock/rebuild`, `plugin_api = 52`), packaged and turned on by
`Modules/Desktop/rebuild-panel.nix`, Sisyphus only. **Mod+R** toggles it
(`Modules/Desktop/niri.nix`; Reset Height moved from Mod+R to Mod+Ctrl+R, niri's
own default for it). 1240×820, floating, mid-screen, with the keyboard (exclusive
focus), so a password can be typed the moment it's asked for. Esc, ✕ or a click
outside shuts it, and nothing that runs stops with it.

**Every machine is a constellation**, and its lines travel from star to star.
rock picked this one ("The machines are the menu") from three layouts, 2026-12-26,
after asking for the look of one and the information of the panel before it. What
he asked for, to keep to: no information lost against the old panel, a side panel
to swap between menus, a Home that shows what every machine is doing, everything
about one machine on its own page, and **no sentences explaining the screen**.

- **The side panel is the machines**: Home, then a card each with its figure, online
  or not, and what it's doing in a word or two (`doing()`). Repo, History and Help
  are at the foot, under the repo's state and when everything was last looked at.
  While a job runs that isn't any machine's (new inputs, a sync), the foot says so
  instead.
- **Home**: whatever wants doing, drawn large. A build that runs: its figure with the
  lines travelling through it, the percent, the time, what it's building, *Stop* and
  *Open*. Else the machines that need something, each with its button. Else all
  three. Under it a table of every machine (version, switched, kernel, up, services,
  disk), the last things done, and the repo with *Git sync* and *Update inputs*.
- **A machine**: its name, its figure and its facts along the top; then what can be
  done with it on the left (*Rebuild* · *Older versions* · *SSH* · *Clean up* ·
  *Reboot* · *Books* on Asgard · *Desktop* on this one · *History*), and the one
  picked beside it. The first is where a build shows: its stages and log, then **What
  changes** with *Switch now* / *Switch at next boot* / *Build again* / *Forget it*
  (*at next boot* is the filled one, under an amber box, when that's safer), then what
  the switch did. *In this build* is its commits.
- **Apollo**'s page is the stick, and the PC booted from it (below).
- **Repo**: the branch, the inputs one by one with their dates, and *Git sync*, *Update
  inputs*, *Check every machine*, *Reset to GitHub*.

**Apollo's page** (`lib/apollo.luau`, 2026-12-27: *"it just felt like having to open a termainl
outside to do everytthing"*). Behind it is `stick.py`.

- **USB stick**: a card for each USB drive plugged in, with what's on it, *Update Apollo* or *Put
  Apollo on it*, its two parts and how full they are.
  How full the system is was read as it was written, and Storage says only while it's mounted. One plugged in while the page is open shows up by itself. Writing is a job like a
  build (`stick update|wipe <drive id>`): build, check the drive, erase or open it, copy, boot menu,
  finish writing, with how much is copied, how fast and how long is left. The panel can be shut at
  any point: the job goes on, the bar says *Apollo 62%*, and the page picks it up where it is.
- ⛔ **`apollo-install` still does the writing, and every check in it stands** (above): USB only,
  not the running drive, not with two sticks in, the keys saved and tried first, and `apollo` typed
  after seeing what's on the drive. The panel only draws its question, and names the drive by its id.
  From the moment it starts on the drive it **can't be stopped**, since half a system doesn't boot.
- How much is copied is `statvfs` of the stick's `/nix` against the size of what's missing.
  *Finish writing* is what is still in memory (`Dirty` + `Writeback`): a slow stick spends minutes
  there with nothing printed.
- **Connected PC**: which PC it is, its processor, graphics, memory, network, battery and disks with
  what's on them, asked over ssh (`ASK` in `stick.py`); files changed in its `~/Dots`, which are gone
  at shutdown; and the **connection**: a ping a second for the last minute, one bar each, a lost one
  red, with one word for it (`Trace`: *Steady*, *Uneven*, *Slow*, *Dropping out*, *Not answering*) and
  whether it's direct or through a Tailscale relay. The service runs that (`link <file>`) only while
  the page is open.
- *Install a machine* and *Terminal on it* open a terminal.
- noctalia measures wrapped text inside nested columns as one line, and draws the next row over it: long
  values go in one plain list, only short ones in two columns.
- **To try it without a stick**: a loop device, with an `lsblk` first on PATH that calls it `usb`.
  ⚠ `lsblk -J` nests partitions under their disk only when `NAME` is among the columns.

**The figures** are points and paths in `stars/figures.py`. `stars/draw.py` makes pictures of
them while the panel is built (`rebuild-panel.nix` runs it; none is in the repo), along with
`lib/figures.luau`, which tells `lib/stars.luau` where the lines go. White: nothing to do.
Amber: it needs something. Hollow: it's off. From numbered drawings on 2026-12-26 rock picked
**Elektra** as a cat that has nearly caught a star (Kit-Kat wanted a more detailed cat) and
**Apollo** as a key with a sun for its bow.

**Sisyphus** is a stag with a star between its antlers (*"Ok love the dear lock it in"*).
It was the boot splash's seven stars until rock wanted something cooler, and not the man
with his rock: *"more fantasy constalation I like the Egypt theme"*. Of the first six, all
Egyptian, rock hated the winged scarab (no beetles) and asked for *"a few random options"*,
and the stag was one of those. The others (a dragon, a nine-tailed fox, an endless snake, an
anglerfish, a d20, and five of the Egyptian ones) are in git at `59c85f9`,
`stars/sisyphus.py`. The boot menu and the boot splash have the seven stars; the splash
was a stag too, for a day (`Claude/architecture.md` → Plymouth boot splash).

**Asgard** is a tree that holds a star in its crown, 23 stars and 20 lines (2026-12-27). The one
before it was a picture of a tree, a trunk of six lines side by side and 51 loose stars for
leaves, and rock: *"need it to be more costalation like … not multiple connections … its missing
the charm of the original Plymouth"*. Of about twenty drawn after that, this was the one that is
a tree at any size and still only stars and the lines between them.

**In the bar and beside the panel's name** it's the same stag drawn again with fewer lines,
24 × 24 (`ICON` in `figures.py`): the real one would be a smudge there. It's all in boxes
(`S.icon`), its dots too, because noctalia can't tint a picture, and it has to turn amber. Each
runs a little over its ends, or the lines come apart at the bends. ⛔ The antlers alone,
34 × 16, read as a squiggle.

- **Bold, simple, and the same drawing at every size.** The first detailed ones had thin
  lines and many faint dots once they were large, and rock liked the small ones in the
  menu better. So each is one drawing made to work 76 px high, scaled up as it is: a star
  on every corner, and no dot that isn't one of its stars. Only the lines get relatively
  thinner as a figure grows, to about what they are on the boot splash.
- **The stars stay put and the lines travel**, out of one star and on to the next, from left to
  right, on a loop (2026-12-27: *"really just want the lines of the constellations to literally
  travel along the path connecting the stars like the original Plymouth img. And same thing for
  the imgs in the rebuild menu"*). A line that has got where it's going stays, and later they fade
  the way they came. While something is being done to a machine it's quick and never rests, 3.6 s
  a round, and only the percent counts up; on a machine's own page it's slow, 10 s, with a rest
  while the figure is whole (`PACE` in `stars.luau`). In the bar they run over faint lines, or at
  that size there would be too little left to know it by.
- What rock turned down on the way there, so don't go back to it: a band that sweeps across
  ("looked wrong"); a figure joined up piece by piece as far as its build was (*"i dont think it
  should like load in segments just a steady left to right trigger on a loop"*); and stars that
  flare one after another as a light gets to them.
- **When a line sets off** follows from the paths (`travel()` in `figures.py`): one steady speed,
  out from the first star. A branch that only joins the way starts so that both get to the joint
  together. So a path is written from left to right, and nothing is timed by hand.
- A figure that keeps still is one picture. One that moves is a picture of its stars over a box for
  every line, turned the line's way and stretched with `scaleX` to as much of it as is there. The
  page is built once, when something changes; between those, `S.frame()` only writes how long and
  how bright each box is into the tree that's already there. `S.every()` says how often: 13 ms for
  quick ones, 20 for slow.
- **To change one**, move its points in `figures.py`: a star is `name: (x, y, size)`. To look
  at it without building: `mkdir -p /tmp/p/stars /tmp/p/lib`, `python3 -B draw.py /tmp/p`,
  and open `/tmp/p/stars/Elektra-fine.svg`.
- The stars behind a page are drawn there too, a sky for each page, and keep clear of the
  figure and the words on it. They know where those are: move a figure in `panel.luau` and
  move its room in `skies()`.
- ⚠ **Every step of the lines lays the whole panel out again** (`panel.render` takes the
  tree entire, and noctalia remembers nothing between two layouts). Measured on
  2026-12-27: 1.0 to 1.4 ms a step for an ordinary page, and 0.5 to 0.8 for the script; 6.7 with
  a hundred rows in the list (2026-12-26). So the changes go **50 to a page** (*Back* / *More*),
  and nothing moves on a page without a figure. Don't put a long list on a page with one.
- A script gets 25 ms a callback before noctalia stops it (100 while it loads).

The three parts:

- **bar** (`bar.luau`) — first in the bar's end section, ahead of volume: Sisyphus's
  constellation. Plain when all is quiet; amber with words when something wants doing
  (*Rebuild Asgard*, *2 to rebuild*, *Reboot Sisyphus*, *Sisyphus built*, *Password*);
  its lines travelling while a machine builds (*Sisyphus 44%*); red for
  *Sisyphus failed*; green for five minutes after a job went well. A build you stop
  yourself hasn't failed (`M.stopped`): no red, and the bar goes back to what else is
  waiting. A click opens the window, a right click looks at everything again.
- **panel** (`panel.luau`) — the window.
- **service** (`service.luau`) — follows the running job's log (`tail -F --pid`)
  even with the window shut, keeps the status fresh, asks (`needs <Host>`) about
  whichever machines the look couldn't settle, one at a time, sends a notification when a
  job wants you, and picks a running job up again after a shell reload
  (`current.json`) or a sleep (`onResume`).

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

⚠ **A kept build's changes are read once** (`reviewTried` in `panel.luau`). Whatever uses
the build lets go of them with `drop()`, which forgets that they were read as well. Without
that, a switch that failed left *The changes couldn't be read* on the page when you closed
it, and nobody had tried (2026-12-26).

**To open it on a page:** `noctalia msg panel-open rock/rebuild:panel <page>`,
where the page is `home`, a machine (`Asgard`, or one of its tabs: `Asgard/gc`,
`Asgard/versions`), `repo`, `history` or `help`. With none it's where it was left if
that was under a minute ago, else Home; a job that runs or waits for an answer is
shown first.

**Passwords.** A question arrives as `{"ev":"ask", …, "answer": <path>}`. The
panel writes `{"answer": …}` (or `{"cancel": true}`) to `<path>.tmp` and renames
it over `<path>`, and the job takes it at once and deletes it. It all lives in
`$XDG_RUNTIME_DIR/system-rebuild` (0700, tmpfs): a password is on disk for at
most a tenth of a second, readable only by you, never in a log, and never in
noctalia's state.

**How it gets in.** A `path` plugin source: noctalia scans a read-only directory
for subdirectories named after the id (`rock/rebuild` → `rebuild/`).
`rebuild-panel.nix` builds that directory, `noctalia-plugins-dots`: a copy of
the plugin, its pictures (above), and a generated `config.luau` holding the store
paths of `system-rebuild-tui` (which isn't on PATH) and `tail`. It then adds the
directory through `my.noctalia.plugins.sources`, enables the id through
`my.noctalia.plugins.enabled`, and puts the widget first via
`my.noctalia.barEndFirst` + `lockedSettingsExtra.widget.rebuild.type =
"rock/rebuild:bar"`. All of these add to the shared lock rather than restate it
(`Claude/noctalia.md`). A rebuild changes the store path, and noctalia reloads
the plugin. The GUI can disable it or move the button; the next rebuild puts
both back. The manifest's `dependencies` is display-only.

⚠⚠ **noctalia keeps some of the props you stop passing.** Its reconciler
(`src/scripting/ui/ui_tree_reconciler.cpp` in noctalia's source) applies only what a
render gives it. Since 5.6, a fill, a border, a gap, padding and sizes go back to their
defaults by themselves when they're left out; `opacity`, `flexGrow`, `visible`,
`enabled`, `translateX/Y`, `rotation`, a label's limits and a button's look don't, and
**keep the old value**. On top of that, a child pairs with the first unused old sibling
of the same type (and key), so unkeyed nodes pair in order, and a card from one page is
reused for the next page's card. When this bit, the sidebar's old page stayed lit after
moving, and cards inherited each other's borders.

**The fix is `U.settle(tree)`** (`lib/ui.luau`), run on the whole tree right
before `panel.render`. It writes noctalia's own default for each of those into every
node that leaves one out. So write `nil` freely (`fill = sel and … or nil`). A new kind
of node, or a prop that can come and go, needs its default in `DEFAULTS` there.
`settle` never touches `visible`, because a glyph's `suppress()` uses it.

More about a panel's UI, learned drawing the constellations (5.6.0; every page was tried
again in 5.8.0, and nothing had moved):

- `ui.box`'s `softness` is for shadows only: a fill's edge is always sharp. Anything soft
  is a picture.
- An image in a row is squeezed to the row's height. To lay one over a page, give it a
  row of its own with its real size, and move that (`under()` in `panel.luau`).
- An image at opacity 0 is still drawn. Move one that's dark most of the time outside the
  window as well.
- An image is kept on whole pixels, which shows when a small one moves slowly. A turned one
  isn't, and nor is a box.
- `scaleX` stretches a piece along its own length first, then `rotation` turns it, both round its
  middle. So a line that grows from one end also has to move by half of what is missing (`run()`
  in `lib/stars.luau`).
- Pictures are kept by path and size. A file that changes under the same path isn't read
  again (in the store the path changes with it).
- `ui.scroll` keeps 4 px at the sides and 8 above and below; `pane()` makes up for it.
- **`update()` in a panel runs only after `panel.setWantsSecondTicks(true)`**, once a
  second. `noctalia.setUpdateInterval` is for the bar and the service: in a panel it
  does nothing, which is why the old panel's clocks only moved when the job spoke.
- `panel.setNeedsFrameTick(true)` calls the global `onFrameTick(ms)`, with ms as text. A
  bar widget has no such thing: `bar.luau` draws its icon again every 50 ms.
- A panel can't choose its own glass: noctalia's `shell.panel.transparency_mode` sets it
  for all of them (`soft` here, 0.80 solid, with niri blurring the wallpaper behind).

**Testing it:**
- `noctalia plugins lint <dir>` on the built package should report 0 errors.
- Drive the JSON mode by hand (above).
- To see it in the real shell, headless (how it was checked on 2026-12-03):
  - Run sway with `WLR_BACKENDS=headless WLR_RENDERER=pixman
    WLR_LIBINPUT_NO_DEVICES=1` and a **short `XDG_RUNTIME_DIR`**: sway's IPC
    socket path has to fit in 108 bytes, or sway segfaults.
  - Start `dbus-daemon --config-file=<dbus>/share/dbus-1/session.conf` (⚠ without
    `--session`: with both it stops at once, "configuration file already requested").
  - Start noctalia on Mesa's software EGL (`__EGL_VENDOR_LIBRARY_DIRS=<mesa>/share/glvnd/egl_vendor.d`,
    `LD_LIBRARY_PATH=<mesa>/lib`, `LIBGL_ALWAYS_SOFTWARE=1`), with Sisyphus's
    `noctalia-settings-lock.toml` copied to `$XDG_STATE_HOME/noctalia/settings.toml`.
    Blank its `[location]` first, or noctalia looks the address up over the network.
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
    disable rock/rebuild`, then `enable` it again. A copy of the repo's folder has no
    pictures: run `stars/draw.py` into it, and give `stars/` a new name each time.
  - The headless seat has no pointer and no keyboard. A client that keeps one plugged in
    through `zwlr_virtual_pointer_manager_v1` and `zwp_virtual_keyboard_manager_v1` gives
    it both, so clicks, hover and passwords can be tried (2026-12-26). `wlrctl` unplugs
    its pointer after each command and the click is lost.
  - Better still, run niri inside that sway and noctalia inside niri, with skwd's palette
    and a wallpaper: that's the real glass. A bigger sway output with `niri msg output
    winit scale 2` gives pictures at double size.
  - For a real build without building a system: point `DOTS_DIR` at a small flake with the
    same `nixosConfigurations.<attr>.config.system.build.toplevel`, made of a few
    `runCommand`s that sleep and print. The app, the service and the panel all run for
    real, review included.
  - Look over every page for a "…" (above). noctalia draws it only when a label
    runs out of lines, so a test of the tree won't find it: the screenshot will.

## The blank screen on a booted stick — two separate causes

Both hit on her RTX 3070 the first time the stick was used on real hardware, and
both looked identical from the outside: monitors dark, machine apparently dead.

**1. The ISO autostarted a graphical session.** Fixed by booting to a text console first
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
services.greetd.enable             = lib.mkForce false;
services.getty.autologinUser       = activeUser;
```

With those, NixOS wires tty1 itself, through a drop-in (checked 2026-12-26; the ISO needed
it done by hand):

```bash
cat $(nix eval --raw .#nixosConfigurations.rock-Apollo.config.system.build.toplevel)/etc/systemd/system/getty.target.d/*
# must say Wants=autovt@tty1.service
```

Check that, not the option value, when the console is dead.
