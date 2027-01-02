# Next up: what's left, one step at a time

**rock, start here.** On Sisyphus, open a terminal, type `claude`, and say:

> Pull main, then read Claude/next-up.md and go through it with me one step at a time.

It has to be on Sisyphus itself: a session in the cloud can't reach your machines.

| Part | | Steps |
|---|---|---|
| 1 | Three quick ones, **the first two before 1 January** | 1 to 3 |
| 2 | Sisyphus | 4 to 11 |
| 3 | Asgard, and the move to **NixOS 26.11** | 12, 44, 13, 45, 46, 14 to 16 |
| 4 | The phones | 17, 18 |
| 5 | The TV | 19 to 28 |
| 6 | Elektra, with Kit-Kat there | 29 to 31 |
| 7 | The Apollo stick | 32 to 35 |
| 8 | When you feel like deciding | 36 to 38 |
| 9 | Bigger jobs, one sitting each | 41 to 43 |

## For Claude: how to go through it

- First `git switch main && git pull`. If there are changes in Dots that were never pushed, show rock
  before doing anything with them.
- Begin at the first step that isn't ticked. For each one: say in a line or two what it is, do
  Claude's part, give rock **one thing to do at a time**, wait for the answer, tick it (`[x]`, with a
  few words on how it went), then the next. rock can say *skip*, *stop* or a step's number at any
  time. A skipped step stays unticked.
- **Claude does** what needs no password: looking things up, changing the repo, `ssh asgard`,
  `ssh root@100.80.62.3` (the TV box), `ssh kitkat@elektra`. **rock does** the rest: every rebuild and
  anything with `sudo` (give the command, for a terminal of their own, or say what to press in the
  panel, Mod+R), websites, and looking at or trying things.
- In the steps, *you* is rock. Where one has questions: numbered choices, Claude's pick first, a few at
  a time.
- Short and in plain words. Say *version*, not *generation*.
- Ask before deleting anything, and before the first push, because this repo is public. After that,
  push with `git-sync "next-up: what's done"` before every restart and whenever rock stops.
  ⚠️ It adds every changed file, so not while Dots holds wallpapers rock hasn't OK'd (step 6).
- *Background* says where the story behind a step is. Open only that part, and only if it's needed:
  `Claude/next-up-notes.md` is long.
- Don't renumber the steps, other notes name them. Once a whole part is ticked, take it out (git keeps
  it), and put right any line in the other docs that still calls it open.

⛔ **Never:**

- **`apollo-deploy` for Asgard.** It erases every disk in the machine's layout, and Asgard's includes
  both media drives. Sisyphus can't be installed from the stick either: its disks aren't described
  in this repo.
- **Delete `~/Games/Battle.net`** on Sisyphus to make room. That folder *is* the Blizzard games.
- **Ask rock to let more apps through Tailscale on their phone.** Only the Asgard app goes through
  it, on purpose.
- **Get *Doctor Who* seasons 11, 12 or 13.** rock doesn't want them (2027-01-02). Sonarr has all
  three **unmonitored with 0 of 26 episodes** and that is how they stay — leave them unmonitored,
  don't search them, don't "fix the gap". The library ends at season 10 on purpose. ⚠️ Two specials
  are placed at the head of seasons that therefore don't exist (*Resolution* before S12E1,
  *Revolution of the Daleks* before S13E1): they sit in Specials, which is correct, **not a fault
  to chase**.

---

## Part 1 · Three quick ones *(the first two before 1 January)*

- [ ] **1. Is Asgard still signed in to Tailscale?** *(Claude looks, rock clicks if needed)*

  Its sign-in was due to run out on **22 December 2026**, and nothing says it was renewed. When it
  does run out, the phone apps and every rebuild of Asgard stop working. On Sisyphus:

  ```bash
  tailscale status --json | nix run nixpkgs#jq -- -r '(.Self, .Peer[]) | [(.DNSName | split(".")[0]), (if .Online then "online" else "offline" end), (if .Expired then "RAN OUT" else (.KeyExpiry // "never")[:10] end)] | @tsv'
  ```

  The last column is the day each sign-in runs out. **asgard**, **marsbar** (Kit-Kat's app, on the
  same machine) and **eclipse** (the TV box) should say *never*. **elektra** too: once that one
  runs out, no rebuild reaches it. For each that doesn't, rock:
  [login.tailscale.com/admin/machines](https://login.tailscale.com/admin/machines) → that machine →
  **⋯** → **Disable key expiry**. If it has already run out, pick **⋯ → Temporarily extend key**
  first: that gives half an hour to do the other. Then run it again.

  Asgard still not there? It answers on the house network, `ssh rock@192.168.0.226`, and a restart
  should sign it in again by itself, as long as the key in the repo is good (step 2).

- [ ] **2. Two new Tailscale keys.** *(rock clicks, Claude puts them in)*

  Asgard and the Apollo stick sign in with keys that last 90 days at most. Both were made around
  2 October, so they stop working **around 1 January**. On the same website, under **Settings →
  Keys**, see when they end, and make two new ones:
  - **the stick's:** reusable, ephemeral, pre-approved, tagged `tag:installer`
  - **the other one**, for Asgard, marsbar and Elektra: reusable, nothing else

  rock copies the first one on the website and says so, and Claude puts it in straight from the
  clipboard, so it never shows up in this chat. The stick's:

  ```bash
  cd ~/Dots
  put() { k=$(wl-paste -n); case $k in "$3"*) sops set "$1" "[\"$2\"]" "\"$k\"" && echo "$2 is in" ;; *) echo "that's not a key that starts with $3" ;; esac; }
  put Secrets/secrets.yaml tailscale-installer-key tskey-auth-
  ```

  Then the other one, with these two in place of the last line:

  ```bash
  put Secrets/secrets.yaml tailscale-auth-key tskey-auth-
  put Secrets/kit-kat.yaml tailscale-auth-key tskey-auth-
  ```

  Then push. They reach the machines with the rebuilds further down (13 and 30) and the stick (34).

- [ ] **3. Delete the 19 old branches on GitHub.** *(Claude)*

  rock asked for this on 26 December, and the cloud session that checked them isn't allowed to
  delete. Everything on them is in `main`. This leaves a branch alone if something new was put on it
  since:

  ```bash
  cd ~/Dots && git fetch
  for x in ccr-1f9674ca-l938db:687f3a8 ccr-10d53a2a-j5273s:7ebfd1e ccr-44e2f10e-c1u1qz:c477a0d \
    ccr-959051cf-m69uad:9a116a1 ccr-ae61cb10-h14iqs:f48d019 claude/awesome-cray-9rna4m:e66facb \
    claude/blissful-hamilton-82jyr5:2f60b87 claude/cool-cray-4iri52:9d38e23 \
    claude/cool-gates-rvictn:3a1b187 claude/cool-knuth-1fwr75:6fe2ee2 \
    claude/determined-hamilton-dioxbh:d369a40 claude/lock-drift-sync:da328f8 \
    claude/nifty-archimedes-gwk3xs:4b610c3 claude/project-thread-6ricyn:11cd129 \
    claude/project-thread-gzljqd:8e2943e claude/project-thread-k8lwzj:852a82d \
    claude/sddm-handoff-revert:c3d7e8a claude/stoic-lovelace-0ji76z:0b813aa \
    claude/zen-tesla-loumtp:4a45fa4; do
    git push --force-with-lease="$x" origin ":${x%:*}"
  done
  git ls-remote --heads origin
  ```

  What's left should be `main` and `claude/epic-goodall-e0tndi`, the one this list was written on.

---

## Part 2 · Sisyphus

- [ ] **4. Rebuild and restart.** *(rock)*

  In a terminal of your own:

  ```bash
  system-rebuild rock Sisyphus --boot
  ```

  This is the move to **NixOS 26.11** (2026-12-29), so nearly everything is downloaded again, and
  noctalia gets compiled here: give it time, and check there's room first (`df -h /nix /boot`). ⚠️ Keep
  the `--boot`: too much changes at once to swap it under a running desktop. Then let Claude push the
  ticks, and restart. The restart closes this chat; `claude --continue` opens it again. Skwd looks empty
  after it, until step 6.

- [ ] **5. Look at what's new.** *(rock looks, Claude asks about them one at a time)*

  All of it has only been seen on a copy so far.
  1. **Boot menu:** the stars aren't squashed or stretched. If they are, take a photo.
  2. **Boot screen:** seven stars over a peach and violet nebula. The stars stay put, the lines
     between them go across left to right, and the nebula slowly drifts as one soft cloud, without
     jerks, and stays lit the whole time.
  3. **The rebuild panel (Mod+R):** every machine's stars stay put and the lines travel through them,
     left to right, smoothly: slowly on its own page, fast while it builds, and in the bar too.
     Asgard is a new tree, holding a star. Open Apollo's page once as well.
  4. **Steam:** its dark look is back, and its pop-ups come as notifications. Neither was loading:
     Steam moved to 64-bit in November and what adds them sat in the old place (fixed 2026-12-29).
     Plug in a controller, or wait for a friend to come online: one notification with the Steam logo,
     and nothing from Steam itself. If Steam's own still shows: `Claude/steam.md` → *Notifications*.
  5. **Mod+H:** the clipboard, as a small popup. `1` to `9` paste.
  6. **Mod+Shift+S:** drag a region, and a notification with a preview shows up.
  7. *(Claude)* With a window open on one screen, `rainglass status` names that screen under
     `"covered"`.

- [ ] **6. Wallpapers.** *(Claude moves them, rock picks)*

  The pictures move into this repo, each with a number in front, so a fresh install has them. Videos
  stay out of git, in `~/Pictures/Wallpapers/Videos`. Skwd shows both.
  1. Look first: `ls ~/Pictures/Wallpapers ~/Dots/Resources/Wallpapers`. If Dots already has pictures
     in it from an earlier try, sort out the doubles with rock before moving anything.
  2. ⚠️ **This repo is public, and git keeps a picture for good, even one you delete later.** Ask rock
     which ones they wouldn't post, and move those into `~/Pictures/Wallpapers/Videos`.
  3. Move the rest:

     ```bash
     mkdir -p ~/Pictures/Wallpapers/Videos && cd ~/Pictures/Wallpapers
     n=0; for f in *.*; do case "$f" in
       *.mp4|*.webm|*.mkv|*.mov) mv -n "$f" Videos/ ;;
       *) n=$((n+1)); mv -n "$f" ~/Dots/Resources/Wallpapers/"$n-$f" ;;
     esac; done
     ls -lh Videos ~/Dots/Resources/Wallpapers
     ```
  4. rock: pick a wallpaper again on both screens, and heart your favourites again. Skwd knew them by
     where they were.
  5. Show rock the list one last time, then `git-sync "wallpapers"`.
  6. Ask which number is **Apollo's** wallpaper and set it in `Hosts/Apollo/system.nix`. The stick has
     no skwd, so it shows noctalia's own picture until then.

- [ ] **7. Sisyphus's screen on your phone.** *(rock, in Moonlight)*

  Never tried yet. It shows the 1080p screen, and runs beside the TV's games.
  1. Claude: `ip -4 -br addr` gives Sisyphus's address on the house network. In Moonlight, add a PC by
     hand: that address with **`:48989`** behind it. (Away from home it would need Moonlight let
     through Tailscale, and rock decided against that.)
  2. Moonlight shows a PIN. Type it in on Sisyphus at `https://localhost:48990`, under *PIN*. The
     first visit asks for a name and a password of your own, and the browser warns about the
     certificate: that's expected.
  3. Look: the picture shows up; the mouse on Sisyphus still goes everywhere (if it sticks, Mod+A
     frees it); and once after the screens have switched off by themselves, the lock screen shows up
     on the phone and takes your password.

  Background: `Claude/streaming.md`.

- [ ] **8. A few questions about Sisyphus.** *(Claude asks)*
  1. **Battle.net** opens fullscreen on the big screen, because the rule for games catches the
     launcher too. Leave the launcher out of it, or keep it like this? (`Modules/Desktop/niri.nix`.
     ⚠️ Its games most likely share its app-id, `steam_app_battlenet`, so go by the launcher's
     title, and don't remove the rule: `Claude/battlenet.md`.)
  2. **Luciole**, the file manager: put your look in the repo? Otherwise a fresh install starts with
     the standard one. (`~/.config/luciole/settings.toml` → `settings` in
     `Modules/Desktop/luciole.nix`.)
  3. **Its folder icons:** fine, or squarer? *Flat Remix* is sharper and follows the wallpaper's
     colours, *Zafiro* is square but keeps its own colour. (`my.luciole.iconTheme`.)
  4. **Two quick tries:** *Show in folder* on a download in the browser opens Luciole there, and
     right-clicking a zip offers to unpack it. If not: `Claude/luciole.md`.

- [ ] **9. Small fixes, then one more rebuild.** *(Claude, then rock)*

  Together with what step 8 changed:
  - noctalia renamed the colour `surface_variant` to `surface_container`: twice in
    `Modules/Desktop/noctalia.nix`, once in `Hosts/Elektra/elektra-noctalia.nix`.
  - `lm_sensors` for both desktops, in `Modules/Desktop/desktop.nix`. Only Asgard has it, so nobody
    can read the others' temperatures.
  - Wolf never uses ports 47998 and 48000: out of `allowedUDPPorts` in `Modules/Gaming/wolf.nix`.
  - Have rock put a **video** wallpaper on, then `playerctl --list-all`. If `skwd-music` isn't in it,
    its workarounds can go: `niri.nix`, `hyprland.nix` and `noctalia.nix` in `Modules/Desktop/`.
  - Ask first: `tailscale-api-key` in the secrets is dead, and nothing uses it.
    `sops unset Secrets/secrets.yaml '["tailscale-api-key"]'`, and the comments that name it.
  - Lines that are out of date: the top of `Modules/Boot/sddm.nix` (Sisyphus has *rainglass* now);
    `Claude/elektra-handover.md` (the machine is called `elektra` now, not `kit-kat`);
    `Claude/noctalia.md` and `Modules/Desktop/noctalia.nix` on `config-reload` (noctalia picks up a
    changed `settings.toml` by itself, by watching the file); *generation* in the notification when a
    rebuild is done (`Resources/Rebuild/rebuild/deploy.py`, two titles), where the panel says
    *version*; and each *not yet seen* or *not yet run* that rock's answers settle.

  Check that all four machines still evaluate (`CLAUDE.md` → *Build Commands*), commit, then rock:
  `system-rebuild rock Sisyphus`.

- [ ] **10. Clear out what's left behind.** *(Claude looks and asks, rock runs the `sudo` lines)*
  1. The AI trial's models: `sudo du -sh /var/lib/odysseus`. Not coming back?
     `sudo rm -r /var/lib/odysseus`.
  2. RPCS3: `du -sh ~/.config/rpcs3 ~/.cache/rpcs3`. ⚠️ The first one holds installed games and saves.
  3. The old skwd and a few files nothing writes any more: `~/.cache/skwd-wall`,
     `~/.config/skwd-wall`, `~/.config/skwd-wall-v2/data`, `~/.config/noctalia/colors.json`,
     `~/.config/btop/themes/noctalia.theme`, and `noctalia*.css` and `discord-system24.css` in
     `~/.config/vesktop/themes`. ⚠️ Look at the dates first: leave anything written since October.
  4. Recoloured copies of the old wallpapers: `~/Pictures/Wallpapers/effects`.
  5. Mod+R → Sisyphus → **Clean up Sisyphus**. It ends with what still holds old versions, Elektra's
     among them, each with the line that lets go of it. Run the ones rock OKs, then clean up again.
  6. `df -h /boot`. It was never measured, and a full one stops every rebuild. Clean up frees it.

- [ ] **11. How fast does it start?** *(rock, only if you still want it faster)*

  The next time it has been switched off properly: not a restart, and not the first start after a
  rebuild. Time it from the power button to the lock screen, then paste what these say:

  ```bash
  systemd-analyze
  systemd-analyze critical-chain display-manager.service
  systemd-analyze blame | head -20
  journalctl -b -o short-monotonic | grep -iE "amdgpu|hm-activate|sddm|niri|rainlock" | head -80
  ```

  Claude: what the numbers mean, and what can be done, is in `next-up-notes.md` → *Sisyphus boot
  time*. ⛔ Change nothing until rock has picked.

---

## Part 3 · Asgard

- [ ] **12. Questions first, so it's rebuilt once.** *(Claude asks)*
  1. **The room ring in your app** goes amber at 30 °C and red at 35. The cupboard sits at 27 by
     itself, so any warm evening is amber. 34 and 39 fit what was measured. (`warn` and `bad` in
     `Modules/Server/_plugs.nix`.)
  2. **What Sonarr deletes** is gone for good. Keep it in a bin for two weeks first?
     (`mediaManagement.recycleBin` and `recycleBinCleanupDays` under `nixflix.sonarr.config`, in
     `Modules/Server/arr.nix`; a folder under `/data/media`, which was 86% full in November.) Radarr
     can do the same.
  3. **Immich**, for photos, has been empty since it was set up and takes about 730 MB of memory. Use
     it, or turn it off? (`Modules/Server/photos.nix`.)
  4. ~~Music~~: answered. rock wants music, in Aurral and not in Jellyfin (step 46).
  5. ***Anchorman 2*:** 5 GB in the downloads folder, and not in the library. Add it, or delete it?
  6. **The books' setup script:** a stray quote mark in it broke a rebuild on 23 November. Add a check
     that catches that while building? (`next-up-notes.md` →
     *Books: fixed and live*, 2.)

- [ ] **44. The new logins, before that rebuild.** *(rock types them, on Sisyphus)*

  ```bash
  cd ~/Dots && sops Secrets/logins.yaml
  ```

  It opens in VSCodium with empty quotes to fill in. Save and close the file, and it's locked again.
  Whatever stays empty is skipped, and all of it can be done later (then rebuild Asgard).
  - **free-games:** the shops' own email and password (Steam's is the account name). `otp-key` only if
    the shop asks for a six-digit code from an app: it's the long *secret key* the shop shows when you
    set that app up, not the six digits.
  - **opensubtitles:** a free account at opensubtitles.com. Subtitles work without it, just fewer.

  Claude never opens this file. `git-sync "logins"` afterwards.

- [ ] **13. Make those changes and rebuild. ⚠️ This is the big one.** *(Claude, then rock)*

  It moves Asgard to **NixOS 26.11** (2026-12-29): Jellyfin 12, Sonarr 5, Radarr 7, Home Assistant
  2026.11, and Bazarr, Aurral and the free games claimer are new. Tested on a copy, fresh and as an
  upgrade. Pick an evening nobody is watching.

  1. **Was anything added by hand?** Whatever Nix doesn't know in Jellyfin's *libraries*, or in Sonarr's
     and Radarr's *notifications, import lists, release profiles and folders*, gets **removed** by this
     one (the media files stay). rock, in `ssh asgard`:

     ```bash
     jq() { nix run nixpkgs#jq -- "$@"; }
     key() { sudo cat /run/secrets/$1-api-key; }
     curl -s -H "Authorization: MediaBrowser Token=$(key jellyfin)" localhost:8096/Library/VirtualFolders | jq -c '[.[].Name]'
     for a in sonarr:8989 radarr:7878; do for w in notification importlist releaseprofile rootfolder downloadclient; do
       echo "${a%:*} $w $(curl -s -H "X-Api-Key: $(key ${a%:*})" localhost:${a#*:}/api/v3/$w | jq -c '[.[] | .name // .path]')"
     done; done
     ```

     Expected: *Movies, Shows, Music* (Music goes on purpose: it's Aurral's now, and the files stay) · *Emby / Jellyfin* for both · Sonarr's three *Asgard - …* release
     profiles · `/data/media/tv`, `/data/media/movies` · *SABnzbd*. **Anything else goes into the repo
     first**, or it's gone.
  2. Two small things go in with it:
     - The folders for books and audiobooks can be written to by anything on the machine. rock, on
       Asgard: `sudo chgrp -R media /data/media/books /data/media/audiobooks`. Then `0775` for both in
       `Modules/Server/storage.nix`, in place of `0777`.
     - *Test link* on the Eclipse page can run in the middle of a game stream, and then measures only
       what's left over. Make it say no while Moonlight runs on the TV box
       (`Resources/Eclipse-Control/eclipse-control.py`).
  3. Commit, then rock: `system-rebuild rock Asgard --boot`, and then `ssh -t asgard sudo reboot`. ⚠️ Not
     *Switch now*: podman and the network parts want the restart.
  4. **Leave it alone for a while.** Each app first makes a copy of its data, then rewrites it for the new
     version. ⚠️ Never switch it off or restart Jellyfin meanwhile. Claude follows along:
     `ssh asgard journalctl -fu jellyfin`.
  5. `ssh asgard systemctl --failed` should list nothing.
  6. rock: Jellyfin → Dashboard → **Scan All Libraries**, once. Jellyfin 12 needs it, and the first one is
     long.
  7. Look: a film on the TV, and that it still knows what you had watched. The lights from the app. A new
     episode in Sonarr.

  Something broken? The old version is still in its boot menu, and how to put the apps' data back with it
  is in `Claude/server-info.md` → *Going back after an upgrade*. The rebuild also brings what has been
  waiting on `main`: version 1.7 of the phone apps, *not started* on the Watching card, the weekly
  clean-up, and at most ten lines in its boot menu.

- [ ] **45. The free games claimer's first sign-in.** *(rock, on Sisyphus)*

  `http://asgard:7080`, or *Free games* in your app; the password is the usual one. Sign in to each shop
  once there: it shows the browser it uses, so a captcha or a mailed code goes in by hand. After that it
  goes by itself, every evening around 18:30. Never run with the real shops yet, so look at it again the
  next day: `ssh asgard systemctl status podman-free-games`, and the page shows what it claimed.

- [ ] **46. Music and subtitles.** *(rock)*
  1. **Open Aurral:** `http://asgard:3001` on Sisyphus, with the same login as Sonarr and Radarr
     (`Claude/music.md` says how to look it up).
  2. **Ask for a song:** search, add, and play it there once it's in. A real download has never been
     tried yet.
  3. **Your Spotify playlists:** *Create playlist → Import → Spotify → Connect Spotify*, then pick them.
     Start with a short one: never tried with a real account.
  4. **Feishin**, if you'd rather have a program than a page: server type *OpenSubsonic*,
     `http://asgard:3001`, the same login.
  5. **Kit-Kat's music.** Two things, once:
     - [Tailscale's website](https://login.tailscale.com/admin/acls) → **Access controls**. In Kit-Kat's
       grant, the one with `tcp:8096` and `tcp:5055` in it, add `"tcp:3001"` beside them. In `tests`, add
       `asgard:3001` beside `asgard:8096`. **Save**; it refuses by itself if something is off.
     - The login is `kitkat`, and this shows the password, in `~/Dots`:
       `sops -d --extract '["kit-kat"]' Secrets/music.yaml; echo`

     Then **Music** on MarsBar's Home opens it.
  6. **Subtitles:** `http://asgard:6767`. The list of missing ones should be getting shorter.

  `Claude/music.md`, and `Claude/server-info.md` → *Subtitles*, *Free games*.

- [ ] **14. Clear out Asgard.** *(rock, in `ssh asgard`, in this order)*

  ```bash
  sudo ls -la /var/lib/qBittorrent /tmp/sonarr_backup /var/lib/arr-policy-backup-20260823-184908
  sudo rm -rf /var/lib/qBittorrent /tmp/sonarr_backup
  sudo rm /nix/var/nix/profiles/system-profiles/asgard{,-21-link}
  ```

  Read what the first line shows before running the rest. `qBittorrent` is from an app that's long gone,
  `sonarr_backup` is an old copy, and the last line lets go of **17.8 GiB**. `arr-policy-backup-…` (2 MB)
  is the only copy of Sonarr's settings from before 23 August: keep it or delete it.

  Then Mod+R → Asgard → **Clean up Asgard**, and last the old container images: `sudo podman images`,
  and `sudo podman rmi <image id>` for each one nothing uses. ⚠️ Not `prune -a`: it also takes the
  image of a Minecraft server that happens to be stopped.

- [ ] **15. Cloudflare: stop it caching Jellyfin.** *(rock, on the website)*

  Away from home, Cloudflare answers the first request for a piece of a video with the **whole
  file**, which can make a player stall or fail to skip.
  1. [dash.cloudflare.com](https://dash.cloudflare.com) → `bifrost-vault.com` → **Caching** →
     **Cache Rules** → **Create rule**
  2. Rule name: `Jellyfin: don't cache`
  3. *When incoming requests match* → **Custom filter expression** → Hostname · equals ·
     `jellyfin.bifrost-vault.com`
  4. *Then* → *Cache eligibility* → **Bypass cache**
  5. **Deploy**

  To see that it worked, in `ssh asgard`:

  ```bash
  K=$(sudo cat /run/secrets/jellyfin-api-key)
  ID=$(curl -s -H "Authorization: MediaBrowser Token=$K" 'http://localhost:8096/Items?recursive=true&includeItemTypes=Episode&limit=1' \
    | grep -oP '"Id":"\K[0-9a-f]{32}' | head -1)
  curl -s -o /dev/null --max-filesize 1000 -w '%{http_code}\n' -r 0-99 -H "Authorization: MediaBrowser Token=$K" \
    "https://jellyfin.bifrost-vault.com/Videos/$ID/stream.mkv?static=true&mediaSourceId=$ID&t=$RANDOM$RANDOM"
  ```

  **`206`** is fixed, **`200`** is not. ⚠️ Keep the random `t=` at the end, or a second run says `206`
  either way. While you're there: under **DNS**, `hs.bifrost-vault.com` points at an old address and
  nothing uses it. Delete it.

  Background: `next-up-notes.md` → *Cloudflare*.

- [ ] **16. Two clicks for the books.** *(rock)*
  1. Shelfarr, `http://asgard:5056`: ask for ***The Dungeon Anarchist's Cookbook*** again. It says
     completed, but all it got was an `.azw3`, and nothing looks again by itself.
  2. Audiobookshelf, `http://asgard:13378`: the library → **⋯** → **Match All**. That finds the
     missing covers.

---

## Part 4 · The phones *(after step 13)*

- [ ] **17. Version 1.7 of both apps.** *(rock and Kit-Kat, each on their own phone)*

  In the app: Settings → **A new version of the app** → download, tap the notification, **Update**.
  Then look for:
  - *Ready for messages* can go for good: tap it, and turn off the one switch that opens.
  - A message from the other phone arrives while the app is shut, and *Reply* on it works.
  - **Both:** *Aurral* (Server → System) or *Music* (MarsBar) opens inside the app, and so do the others, with
    a button back at the top. Each asks for its login once more there. Play a song and
    lock the phone: it should play on, and the next one should start by itself. Only tried on a pretend
    phone so far.
  - **Kit-Kat's only:** Settings → *Your colours* → **Choose a photo** opens her photos, and the one
    she picks becomes the background.

  Background: `Claude/phone-apps.md` → *On a real phone, check first*.

- [ ] **18. Kit-Kat's phone losing its internet when it changes network.** *(on Kit-Kat's phone)*

  Android puts Tailscale to sleep just then. Settings → Apps → Tailscale → Battery →
  **Unrestricted**, then switch Tailscale off and on once. (rock's phone only lets the Asgard app
  through it, so the rest of it isn't affected.) If it happens again, open `http://1.1.1.1` in the
  browser **before** switching Tailscale off, and see if it loads.

  Background: `next-up-notes.md` → *Tailscale kills phone internet*.

---

## Part 5 · The TV

- [x] **19. The next-episode button at 30 seconds.** *(done 2027-01-02 — the box only had `autoPlayMode` and `includeWatched`; `autoPlaySeasonTime` 30 + `customAutoPlayTime` false are on it now, written with Kodi stopped so it could not put its old copy back. Kodi came back up.)*

  Kit-Kat's request. It's in the repo, not on the TV box yet. Kodi has to be stopped while it's
  copied, or it writes its old settings back:

  ```bash
  cd ~/Dots
  ssh root@100.80.62.3 'systemctl stop kodi'
  ssh root@100.80.62.3 'cat > /storage/.kodi/userdata/addon_data/service.upnext/settings.xml' < Resources/Eclipse-Box/addon-settings/service.upnext.settings.xml
  ssh root@100.80.62.3 'systemctl start kodi'
  ```

- [x] **20. Two safety nets for the TV box.** *(done 2027-01-02. 1: both patches were still in place (DV and subs), but the box's `patch_subs.py` was the OLD one, missing the `RESULT=` lines the dashboards' Repair button reads — refreshed from the repo. New unit `Resources/Eclipse-Box/system.d/eclipse-addon-patches.service`, `Before=` + `WantedBy=kodi.service` and never `After=`, runs both scripts before every Kodi start; ran it once live, both said ALREADY PATCHED, exit 0. 2: there is NO systemd unit for Moonlight — it is a Kodi add-on whose hook restarts Kodi from a bare `trap ... EXIT`, and its companion `stop.sh` does an explicit `systemctl stop kodi`, which defeats kodi.service's own `Restart=always`. So a signal death left the TV black with nothing to recover it. The trap now also catches HUP INT TERM, runs once, and checks Kodi really came up. Repo mirror and box are identical.)*
  1. **The green and pink picture.** The fix for it is a change to Kodi's Jellyfin add-on, and an
     update of the add-on throws it out without a word: it was gone for six weeks once. See if it's
     there now:

     ```bash
     ssh root@100.80.62.3 'grep -c VideoRangeType /storage/.kodi/addons/plugin.video.jellyfin/jellyfin_kodi/helper/playutils.py'
     ```

     `0` means it's gone: `ssh root@100.80.62.3 python3 - < Resources/Eclipse-Box/patches/patch_dv.py`,
     then restart Kodi. After that, have the box put it back by itself: a small unit in
     `Resources/Eclipse-Box/system.d/`, copied to `/storage/.config/system.d/`, that runs
     `patch_dv.py` and `patch_subs.py` before every start of Kodi (`Before=` and `WantedBy=`
     `kodi.service`). Both leave the file alone when it's already right. The box has its own copies in
     `/storage`: compare them with the repo's first. ⚠️ Never `After=kodi.service`: that made the box
     skip a unit at every start once (`Resources/Eclipse-Box/README.md`).
  2. **Kodi always comes back after a game.** One time it didn't. Add
     `ExecStopPost=systemctl start kodi` to the unit Moonlight runs in, whatever way it ends.
     Background: `next-up-notes.md` → *8. Eclipse / streaming loose ends*.

- [ ] **21. Try these on the TV.** *(rock)*
  1. ***Ted Lasso*, S02E12:** the colours are right, not green and pink. ⚠️ The first start can take
     minutes, it has 42 subtitle tracks.
  2. Any episode, 45 seconds before the end: the next-episode button shows up at 30 seconds.
  3. A film in HDR, a dark scene: does it look rich, or washed out and grainy? If it's washed out, so
     are about 450 others. Claude: `Claude/eclipse.md` → *HDR output does not work* has the two ways
     out.

- [ ] **22. Games on the TV.** *(rock)*
  1. In Moonlight's settings on the TV: **2560×1440, 60 fps, about 40 Mbps**. In each game, from inside
     the stream, 2560×1440 as well. That's the plan against choppy 4K.
  2. Steam open in one place at a time, the TV or the desktop: they share one library.
  3. The *Gaming* tile opens Steam, signed in and full screen? Then `~/fix-steam-home.sh` on Sisyphus
     can go.
  4. Play something, then go back to Steam's menu. Claude, on Sisyphus:
     `journalctl -u wolf-gpu-perf -b | tail` says `auto -> high`, then `high -> auto`.
  5. Back out of Moonlight with **B** on the controller, past the list of PCs: does it close?
  6. Claude: put the settings lines of the TV's `Moonlight.conf` in `Resources/Eclipse-Box/moonlight/`,
     so a new SD card gets them too. ⚠️ Not the whole file: it holds a private key.
     ⚠️ **Checked 2027-01-02: there is nothing to copy yet.** The file holds `certificate` and
     `key` and *no settings at all* — every setting is still at its default, so 6 can only be
     done after 1 above has been set on the TV.

  Background: `Claude/wolf.md`.

- [x] **23. Doctor Who: *Voyage of the Damned* won't play.** *(fixed 2027-01-02. NOT a codec problem: the file was TWO complete copies of the programme muxed into one — 8 streams, two 1080p h264 + two AAC + four subtitle tracks — with every stream starting at 2595.84 s instead of 0, and no DTS on the opening video packets. 7.33 GiB for a 72-min special was the tell. Re-grabbing the same release gave byte-identical faults at the same offsets, so the RELEASE is bad, not the download; both iP WEB-DL AndreMor posts are now blocklisted. Replaced with Bluray-1080p x264-SHORTBREHD: 2 streams, start 0.000000, 75.1 min. Its audio is DTS where the old one was AAC 2.0 — if the TV has trouble with that, Kodi can be told to decode rather than pass through.)*

  Kit-Kat's request, not looked at yet. In this order:
  1. Does Sonarr have a file for it?
  2. What's in the file, on Asgard: `nix shell nixpkgs#ffmpeg -c ffprobe <file>`. 10-bit H.264 is the
     usual thing the TV box can't play.
  3. Jellyfin's log and `kodi.log` around a try.

  Background: `next-up-notes.md` → *Her requests*, 4.

- [x] **24. Doctor Who: five missing specials.** *(done 2027-01-02 — all five were in Sonarr but UNMONITORED with no file, which is why nothing ever looked for them. Monitored, interactive-searched, grabbed and all five imported and probed clean. *The Night of the Doctor* does exist on its own (6.8 min). *Widow and the Wardrobe* needed a manual import: the file inside the release has no SxxExx in its name, so Sonarr answered "Invalid season or episode".)*

  Kit-Kat's request. *The Day of the Doctor*, *The Night of the Doctor*, *The Doctor, the Widow and the
  Wardrobe*, *The Waters of Mars* and *Planet of the Dead*. In Sonarr → Doctor Who (2005) → Specials:
  each one there and monitored, then an interactive search for each. Read the release's name before
  taking it. *The Night of the Doctor* is seven minutes long and may not exist on its own.

- [x] **25. Doctor Who: the specials inside their seasons.** *(done 2027-01-02 — all 20 set and locked; seasons 4 and 7 verified, including The Snowmen mid-season. ⚠️ Asgard is already on Jellyfin 12.4.0 and the write is a trap there: the full object 500s, and a minimal one returns 204 while silently wiping Overview/PremiereDate/CommunityRating. The field set that works, and the sixth item Jellyfin had mislabelled, are in `next-up-notes.md`.)*

  It's 19 entries set by hand in Jellyfin, through its API. How, and where each one goes, is in
  `next-up-notes.md` → *Her requests*, 2. Do one, look at it on the TV, then the rest.

  Five of them also have the wrong title. Put those right in the same go, and lock them.
  Background: `next-up-notes.md` → *Media stack*, 4.

- [ ] **26. Three wrong files.** *(Claude, asking before each)*
  1. ✅ **Done 2027-01-02.** ***Jujutsu Kaisen* S1E10** played the film *Jujutsu Kaisen 0* (1 h 45 m).
     Radarr had no such movie at all, so it was **added** (id 300, tmdb 810693) and Radarr itself
     **moved** the file to `/data/media/movies/Jujutsu Kaisen 0 (2021)/` — its own manual import, so
     the permissions are right. Sonarr rescanned, dropped the stale record, and the real episode was
     grabbed from the same DSNP dub source as E01/E02: 24 min, 3 streams, English AAC. ⚠️ A dead
     `…-thumb.jpg` is still in `Season 1/` — Jellyfin made it for the film; harmless, left alone.
  2. ✅ **Done 2027-01-02.** ***Sword Art Online* S4E2 and E3** were called "Ripped by KaiDubs";
     renamed through Sonarr to `S04E02 - Raids` and `S04E03 - The Final Load Test`. ⚠️ Sonarr
     offered to rename **96** files in that series, not two — only the two were done.
  3. **`Doctor.Who.2005-2022.S04E00….mkv.DUPLICATE-of-E17`**, about 5.6 GB: a spare copy of the wrong
     half of *The End of Time*. See that both parts play, then delete it.
     ✅ **Both parts checked 2027-01-02** and they are fine: clean BluRay-1080p, 3 streams each,
     start 0, 59.7 min and 72.7 min. So only the delete is left, and it is waiting on rock.

  Background: `next-up-notes.md` → *Media stack*, 5 to 7.

- [ ] **27. The bedside lamps.** *(rock or Kit-Kat, in the evening)*

  Two colours were never judged. **Ember**: warm enough, or too red? **Gold**: does it look green? If it
  does, its green goes from 152 to about 145, and Warm's (168) down with it (`presets` in
  `Modules/Server/_plugs.nix`, then a rebuild of Asgard). ⚠️ Change one number at a time and look at
  the lamp: they can't be worked out.

- [ ] **28. Kit-Kat's list.** *(Claude)*

  `requests` shows it, maybe with new ones. Go through what's there with rock, then
  `requests done 1 3` with the numbers that are finished. It clears Kit-Kat's list too.

---

## Part 6 · Elektra *(with Kit-Kat, and Elektra switched on)*

- [ ] **29. Three questions first.** *(Claude asks, Kit-Kat answers)*
  1. A few **wallpapers** to start with after a fresh install? Hers starts empty now.
  2. The **boxes on the lock screen** are the last see-through thing besides the terminal. Make them
     solid? (In `Hosts/Elektra/elektra-noctalia.nix`. ⚠️ Not in the shared file, or Sisyphus's change
     too.)
  3. Is the **copy of this repo on Elektra** (`~/Dots`, with a Claude of its own) still used? It went
     its own way long ago, and rebuilds come from Sisyphus. If not: look in its `Handover/` folder
     first, then delete it.

- [ ] **30. Sign in by itself, rebuild, clean up.** *(Claude, then rock)*
  1. Elektra was signed in to Tailscale by hand, so after a fresh install nothing signs it in. The key
     from step 2 is in `Secrets/kit-kat.yaml`: declare it there as a secret and point
     `services.tailscale.authKeyFile` at it, in `Hosts/Elektra/system.nix` only.
  2. rock: `system-rebuild kitkat Elektra --boot`, then a restart. This is the move to **NixOS 26.11**
     with a new NVIDIA driver, so not live. That also brings the boot menu with version names and at
     most ten lines, and the weekly clean-up.
  3. Mod+R → Elektra → **Clean up Elektra**, then `ssh kitkat@elektra df -h /boot`.

- [ ] **31. Two faults to catch in the act.** *(Claude and Kit-Kat)*
  1. **Play/pause does nothing in Spotify.** Does the key press arrive at all? Record it while Kit-Kat
     presses it, maybe with Fn held too.
  2. **The headset switches itself off** in the middle of listening. Leave `btmon` writing to a file
     until it happens once: the reason is in there.

  Background, with the commands: `next-up-notes.md` → *Elektra: reconnected*, 1 and 2.

---

## Part 7 · The Apollo stick

A full system on a USB stick now, to fix or install the others. Its keys come first, so it's written
once. 32 and 33 can be left out: it works without them.

- [ ] **32. Claude on the stick, on your subscription.** *(rock)*

  Without this it uses the API key, which **costs money per use** (Claude asks before it does).

  In a terminal of your own, `claude setup-token`: it opens the browser, then shows a key that's good
  for a year. Copy it, and Claude puts it in the way step 2 does, with this as the last line:
  `put Secrets/secrets.yaml claude-oauth-token sk-ant-oat01-`

- [ ] **33. Rebuilding the others *from* the stick.** *(rock)*

  It needs a key that the other machines and GitHub accept: the one you `ssh asgard` with. Claude finds
  out which file that is (`~/.ssh/id_ed25519` is a guess). `ssh -T git@github.com` should say *Hi
  JimmyTheSquirrel!*; if not, add its `.pub` at github.com/settings/keys. Then:

  ```bash
  cd ~/Dots
  sops set Secrets/secrets.yaml '["apollo-ssh-key"]' "$(nix run nixpkgs#jq -- -Rs . < ~/.ssh/id_ed25519)"
  ```

  And in the Tailscale console, under **Access controls**, `tag:installer` has to be allowed to reach
  Asgard, Elektra and Sisyphus on port 22.

- [ ] **34. Write the stick.** *(rock)*

  Commit and push first (`git-sync "keys for the stick"`), so that what goes on it is the newest.
  ⚠️ **This wipes the whole stick, Ventoy and its ISOs included**, so copy off what you still want. Its
  `keys/` folder is saved for you, it shows what's on the stick, and nothing is erased until you type
  `apollo`.

  Plug it in, press **Mod+R**, then *Apollo* → *USB stick* → **Put Apollo on it**. (Needs Sisyphus
  rebuilt first, or `apollo-install` in a terminal does the same.) This is the panel's first go at a
  real stick, so look for: the steps moving along, the copied amount going up, and the panel picking
  it up again after you shut it halfway.

  Everything past the first 33 GiB becomes **Apollo - Storage** (*Apollo Data* on other computers), a normal USB drive (about 220 GB on a 256 GB
  stick). Check it opens on another computer. Updating keeps what's in it, wiping doesn't.

  After any later change to its keys or wallpaper, *Update Apollo* on the same page: that wipes
  nothing.

- [ ] **35. Start a real machine from it.** *(rock)*

  Secure Boot off, and pick the USB drive in the machine's boot menu. It has only run in a virtual
  machine so far. Look for:
  - the desktop comes up, and `apollo-status` says **connected**
  - Wi-Fi joins by itself, and the network icon by the clock lists others (`nmtui` on a text screen)
  - `claude` opens without asking anything (after 32)
  - `apollo-connect` on Sisyphus gets in
  - the panel's *Apollo* → *Connected PC* names the machine, lists its disks, and calls the connection
    *Steady*
  - on Elektra as well: the desktop, because no NVIDIA card has run it yet. If the screens stay black,
    start again and pick the **text-only** line; everything works from there

  Still untried with real internet: *rebuild* in `apollo-rescue`. Background: `Claude/deploy.md`.

---

## Part 8 · When you feel like deciding

- [x] **36. The boot menu:** nothing left to decide, it and the boot screen have the same seven stars
  again (2026-12-27).
- [ ] **37. This repo is public.** No passwords are in it, but the names and addresses of your machines
  are, and an email address. Private is possible, but the stick fetches the repo when it starts and
  would need a way to sign in. A middle way is taking those lines out, though git keeps the old ones.
- [ ] **38. Sounds for the desktop:** you were choosing between *Mist*, *Drizzle* and *Showers* in the
  chat about the sound theme. It's waiting for your pick.

---

## Part 9 · Bigger jobs, one sitting each

- [x] **39. Jellyfin 12** and **40. Home Assistant 2026.11:** both come with NixOS 26.11 now, step 13
  (2026-12-29).
- [ ] **41. Four images that never update by themselves:** Audiobookshelf, FileBrowser, Decluttarr and
  Wolf. The first three are fixed at builds from May and June: one at a time, with a backup (Decluttarr
  needs none). Wolf's isn't fixed at all, it's whatever was fetched first. On Sisyphus:
  `sudo docker image inspect ghcr.io/games-on-whales/wolf:stable --format '{{.Created}} {{.RepoDigests}}'`.
- [ ] **42. Wolf's settings into the repo.** All of it lives in `/etc/wolf` on Sisyphus and nowhere else,
  so a wipe loses it. Background: `next-up-notes.md` → *Wolf: make `/etc/wolf` declarative*.
- [ ] **43. A hot day in the cupboard.** When it's 35 °C or more outside, look at the temperatures of the
  room and the drives. Only then decide if Asgard should slow down or switch off by itself.
  Background: `next-up-notes.md` → *Asgard into a cupboard*.

Things nobody is waiting for are in `next-up-notes.md` → *Ideas*. ⚠️ **Before a fresh install or a
wipe, read *Before any fresh wipe* there.**
