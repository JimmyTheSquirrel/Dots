# Architecture — layout, module pattern, hosts, boot

## Repository layout

```
flake.nix            inputs + flake-parts; import-tree loads Hosts/ and Modules/
Hosts/<Host>/
  system.nix         flake.nixosConfigurations.<user>-<Host> = self.lib.mkHost { … }
  _hardware.nix      plain NixOS module (kernel modules, filesystems / facter)
  _disko.nix         plain NixOS module (disk layout), only on disko hosts
  facter.json        nixos-facter hardware report (Elektra)
Modules/
  Core/              base, locale, audio, polkit, sops, nvidia, tailscale, flake-lib
  Boot/              grub, grub-celeste, plymouth, sddm
  Desktop/           desktop (shared GUI bits), niri, hyprland, noctalia, skwd,
                     luciole (Sisyphus), thunar (Elektra), screenshot
  Shell/             zsh, starship, kitty, fastfetch, btop, git, navi, deploy-tools, sleepy-cat
  Apps/              helium, brave, vscodium, discord, spicetify
  Gaming/            steam, ryubing, sunshine, wolf, battlenet
  Server/            Asgard: the media stack split by service, home-assistant, marsbar
Resources/           static files the modules reference (fonts, themes, scripts, images)
Secrets/             sops-encrypted YAML (rules in the root .sops.yaml)
Claude/              topic docs
```

The folder a module lives in is only for humans. Every module is addressed by
the name it defines (`self.nixosModules.<name>`), never by its path, so moving a
file between folders changes nothing a host sees.

## The module pattern (dendritic)

Every `.nix` under `Modules/` and `Hosts/` is a **flake-parts module**, loaded
automatically by import-tree. A module defines `flake.nixosModules.<name>`, and
that one NixOS module carries both the system config and the Home Manager config
for the feature:

```nix
{ ... }: {
  flake.nixosModules.kitty = { activeUser, pkgs, ... }: {
    # system config, if any

    home-manager.users.${activeUser} = {
      programs.kitty.enable = true;
    };
  };
}
```

Rules that follow from that:

- **New files need `git add`.** import-tree reads the flake source, and a git
  flake only contains tracked files — an untracked module is silently ignored.
- **`_`-prefixed paths are skipped.** import-tree ignores any path containing
  `/_` (its filter is `hasInfix "/_"`). That is how a host gets plain NixOS
  modules next to its `system.nix` (`_hardware.nix`, `_disko.nix`) and how a
  folder gets private helpers (`Modules/Server/_lib.nix`), imported by path.
  Before this was used, every extra `.nix` in a host folder was read as a
  flake-parts module, which is why hardware config used to be inlined into
  `system.nix` behind a no-op `hardware.nix` stub.
- **One feature can span several files.** `flake.nixosModules.<name>` is a
  `deferredModule`, so several files may each define the same name and they
  merge — `Modules/Server/*.nix` all contribute to `nixosModules.server`.
- **`flake.lib.<name>`** is declared mergeable in `Modules/Core/flake-lib.nix`,
  so modules can export shared values there (matugen templates from btop / steam
  / discord, `sshKeys`, `mkHost`).

## Hosts and `mkHost`

```nix
{ self, ... }: {
  flake.nixosConfigurations.rock-Sisyphus = self.lib.mkHost {
    activeUser = "rock";
    hostName = "Sisyphus";
    stateVersion = "25.05";        # homeStateVersion defaults to the same
    modules = [ ./_hardware.nix self.nixosModules.base … ];
  };
}
```

`mkHost` (`Modules/Core/flake-lib.nix`) does what every host used to copy-paste:
`nixosSystem`, the Home Manager wiring, `networking.hostName` (as `mkDefault`, so
Apollo can use its tailnet name) and `system.stateVersion`. It also instantiates
**one** `pkgs-unstable` per host and passes it, with `inputs`, `activeUser` and
`hostName`, as a module argument to NixOS and Home Manager modules alike —
`import nixpkgs { … }` is not memoised, so modules importing it themselves cost a
full nixpkgs evaluation each.

| Host | Hardware | Disks | Boot |
|------|----------|-------|------|
| Sisyphus | `_hardware.nix` (hand-written, by UUID) | `_hardware.nix` | GRUB named profile `sisyphus` |
| Elektra | `_hardware.nix` → nixos-facter `facter.json` | `_disko.nix` | GRUB (Celeste theme), default profile |
| Asgard | `_hardware.nix` (+ it87 fan driver) | `_disko.nix` (never run the format script) | systemd-boot, default profile |
| Apollo | `_hardware.nix` (any machine's) | `_disko.nix`, a USB stick, `/` in RAM | systemd-boot, default profile |

nixos-facter + disko is the path for any new machine (see `Claude/deploy.md`).

## The GRUB menu — version and machine on every line

```
Version 512 - Sisyphus
Older versions
  Version 511 - Sisyphus
  Version 12 - Elektra
```

rock, 2026-12-25: *"remove the grub extra menus for each system"*, then *"i cant tell
from that if that rebuild switch was for Sisyphus or if I locally built elektra or
asgard"*. NixOS calls the first line `NixOS` whatever it boots, then writes one submenu
for the default profile and one for **every** profile in `system-profiles/`, with no
option for either. So `Modules/Boot/_name-menu.nix` runs right after its installer
(`extraInstallCommands`) and rewrites the `grub.cfg` it has just written:

- **The first line is whatever was last built**, by Switch or by Next boot: the installer
  is handed that exact system, so nothing has to be picked after a Next boot.
- ⭐ **The name is read off the system each entry boots** (`init=/nix/store/…-nixos-system-<name>-26.05…`),
  never from the profile or the machine, so it is right for any system in any profile.
- *Older versions* is every profile in **one list**, newest first, ten at most. ⛔ Keep it:
  it is how a build that won't start is undone without the USB stick.
- Entries from os-prober are left alone, and if the result doesn't pass
  `grub-script-check`, NixOS's own menu stays.
- ⚠ **Both** GRUB modules use it (`grub.nix`, `grub-celeste.nix`), because the menu is
  written by the system being switched **to**: Elektra built on Sisyphus's disk writes
  the menu there, in her theme.
- ⚠ **Asgard is on systemd-boot and never writes this menu.** Built on Sisyphus,
  its installer stops (*"Could not find any previously installed systemd-boot"*) and it
  doesn't appear until the next Sisyphus or Elektra build there, and then it is listed
  by name under *Older versions*.
- ⚠ Elektra and Asgard look for their own disks (`by-partlabel/disk-main-root`,
  `disk-nvme-root`). Sisyphus's are mounted by UUID and were not made by disko, so
  expect either of them to be *listed* there but not to start.
- The Celeste theme cut every line at the length of "Typical OS" until it was given a
  `width`; `grub-celeste.nix` says how the ticket's room is worked out.

`system-rebuild` builds Sisyphus into the named profile
`/nix/var/nix/profiles/system-profiles/sisyphus` (`nixos-rebuild -p sisyphus`), left
from when three desktops shared this disk; everything else uses the default profile.
Each profile counts its own versions, so *Version 230 - Elektra* can be newer than
*Version 512 - Sisyphus*: the order says which came last. Dates were on the lines for an
hour and rock had them off (*"Just the version number and the system"*).

- **Choosing an older generation in `system-rebuild`** runs *that* generation's
  installer, so one from before 2026-12-25 writes the old menu again until the next build.
- **What was here before:** an activation script wrote `/boot/grub/custom-profiles.cfg`
  with a *System Select* submenu, and the tools said to pick Sisyphus there after a Next
  boot. GRUB couldn't show it: `/boot` is its own FAT partition, so GRUB knows that file
  as `/grub/custom-profiles.cfg` and the `[ -f /boot/grub/… ]` around it was always false.

⚠️ Old `odysseus` / `elektra` profiles may still sit in `system-profiles/`. They are
listed by name under *Older versions* and hold GC roots. Nothing builds them any more.
*Clean up* ends by listing each one with the line that lets go of it
(`sudo rm /nix/var/nix/profiles/system-profiles/<name>{,-N-link}`); run that, then clean up
again. ⛔ Not `--delete-generations old` and then removing the symlink, as this used to say:
that leaves the newest `-N-link` behind, still holding the store and in no menu.

## GRUB themes on Sisyphus

`my.grub.theme` in `Modules/Boot/grub.nix`:

| Value | What it is |
|-------|------------|
| `"constellation"` | **What Sisyphus boots (2026-12-25).** Seven stars joined by hairlines, large on the right in a sky of small ones, and the contents page's column on the left with its list drawn as stars on a thread. `Modules/Boot/_grub-constellation.nix` draws it, `Resources/Rainglass/grub/constellation/theme.txt` lays it out |
| `"contents"` | What it booted 2026-12-15 to 12-25. Black and left-aligned like a book's contents page: the name in Anurati, a hairline, the entries large in Orbitron Light, `BOOTING IN 5` at the foot. No picture, so nothing to re-render when the wallpaper changes. `Resources/Rainglass/grub/contents/theme.txt` |
| `"rainglass"` | One still frame of the rain behind a centred menu (`Claude/rainglass.md` → The GRUB menu) |
| `"yorha"` | The NieR: Automata theme this machine booted with before |

rock picked the contents page from **real GRUB screenshots** of six new layouts
and nine published themes (YoRHa, Elegant, Poly Dark, Dark Matter, Lain, CRT
Amber, Fallout, VirtuaVerse; the colourful ones were dropped first).
`gfxmodeEfi = "2560x1080,auto"` asks for DP-2's own size, which every theme here
is laid out at, and falls back to GRUB's own pick if the firmware lacks it.

**The constellation menu** was the last of four looks built closer to the splash of the
time (*"The last one with just some more stars"*). Its seven stars are in
`Modules/Boot/_constellation.nix`, and nothing else has them any more: the splash and
Sisyphus in the rebuild panel had the same seven until both became the stag (2026-12-26).
rock named the splash and the bar, not the menu, so it was left. The small stars come from
a fixed sequence, so every
build draws the same sky; `fieldStars` is how many. ⭐ **`splashImage` is the same
`sky.png`**: it is what GRUB shows from Enter until the kernel draws, and NixOS's default
there is a grey picture with its logo, which cut in between the menu and the splash. For the
two to line up, the theme's `terminal-*` box is the whole screen.

What rendering themes in real GRUB taught — none of it is an error, each just
draws wrong:

- **16-bit PNGs come out in the wrong colours** (a grey hairline drew green).
  Write every image `PNG32:` (or `-depth 8`).
- The countdown is easiest as a **`label` with `id = "__timeout__"`**: GRUB fills
  its `%d` with the seconds and hides it the moment a key stops the count. The
  `@TIMEOUT_NOTIFICATION_*@` texts are substituted only in a `progress_bar` —
  in a label they print literally. (The rain theme's bar draws white text on a
  white fill, which is why its countdown cannot be read.)
- A thin `progress_bar` (height 2) with pixmaps draws **thick**; a hairline is
  an `image`.
- `circular_progress` draws nothing unless **both** `center_bitmap` and
  `tick_bitmap` are set.
- `boot_menu` items are always **left-aligned** in their box; positions take
  sums like `15%+84` or `50%-110`.
- No letter-spacing and no shadows: tracking is typed in as spaces (unspaced
  Anurati reads "SKYPHUS"), and a picture behind text needs its own shade.
- `grub-mkfont -n` is the family; the name is `"<family> Regular <size>"`.

**Checking the entries** without the machine: run the built `install-grub.sh` in a private
mount namespace (`unshare -m`, an ext4 loop on `/boot`, a tmpfs with made-up profiles on
`/nix/var/nix/profiles`, a pre-seeded `/boot/grub/state` so it skips `grub-install`), copy
the result to a FAT image with `mcopy`, add a `grub-mkimage` `BOOTX64.EFI`, and boot that.

**Rendering one:** `qemu` with `OVMF` and `grub2_efi`, an ISO whose `grub.cfg`
loads `efi_gop`, `gfxterm`, `png`, `gfxmenu`, each `.pf2`, `set theme=…`, and
copies of the real entries; `-device VGA,edid=on,xres=2560,yres=1080 -vga none`
gives a true 2560x1080 GOP mode, and `screendump` on the QEMU monitor grabs it
(wait ~10 s). ⚠ Don't time a menu on one image: the same files took 5.6 or 22.6 s here
depending only on where they sat on the FAT image. ⚠ The BIOS route (`video_bochs`) tops out at 1600x1200 and fell
back to 800x600.

## Plymouth boot splash

`Modules/Boot/plymouth.nix` — Sisyphus and Elektra. Early KMS so the splash gets a
real framebuffer: the initrd GPU modules come from `my.plymouth.initrdGpuModules`
(default `[ "amdgpu" ]`; Elektra sets the four nvidia modules in its host file,
because that option is declared here and `nvidia.nix` must stay importable without
plymouth). Kernel params `quiet splash loglevel=3 rd.udev.log_level=3
vt.global_cursor_default=0` (no blinking console cursor in the gaps; getty's
`/etc/issue` turns it back on for a Ctrl+Alt+F2 login).

`my.plymouth.theme`: `"spinner"` (Plymouth's own, the default, and Elektra's),
`"constellation"` (**Sisyphus, 2026-12-15**; the stag since 2026-12-26) or
`"picture"` (below; the default
once `my.plymouth.picture` is set). NixOS also ships `bgrt`, `fade-in`,
`solar`, `tribar`; the 80 adi1090x themes are `pkgs.adi1090x-plymouth-themes`
(on the *Boot looks* page rock compared ten of them before picking the
constellation).

### The constellation

The machine's own constellation, the one it has in the rebuild panel, 400 px high on
pure black, the host's name small underneath in Orbitron Light, and a loading bar under
that. A light goes through the figure from left to right, star after star, 2.4 s a
crossing, one straight after the other. The first one leaves the figure behind it; from
then on the figure is always whole. It ends where the black veil and Rainlock begin
(`Claude/rainglass.md` → Booting into the lock).

Sisyphus's is the **stag with a star between its antlers** (rock, 2026-12-26: *"Ok love the
dear lock it in and also change the Plymouth to have the dear as well"*). Before it, seven
stars drew themselves into a figure, held and faded: splash H of the *Boot looks* page, in
git at `59c85f9`.

- **One drawing for the panel and the splash.** `Resources/Plymouth/constellation.py` runs
  the panel's `stars/draw.py` (`Claude/deploy.md` → The figures) as the splash is built,
  larger, with finer lines and twice the steps. Move a star in `draw.py` and it moves in
  both. It draws the figure named after the host, so the theme works on any machine that
  has one there.
- **The light is 84 small pictures over the whole figure**: one for each step along the
  lines, one for each star or few that go off together. `constellation.script` only changes
  how bright each is. Plymouth paints a picture's whole box again, on every monitor, when
  that changes, so each is cut to what is on it.
- **`cover.png`** hides what the first light hasn't reached yet: black, with a soft edge at
  the light's own slant, moving off to the right with it.
- The sizes and places are in `plymouth.nix` (`figureH`, `figureDy`, `nameDy`, `barDy`),
  the speed and the brightness at the top of `constellation.script`.
- It adds about 630 KB to each version's initrd (the seven stars were ~10), and took about
  a sixth of one core while it was up (2560x1080, drawn without a GPU).
- **A light runs along a bar under the name**, right to left (rock, 2026-12-25;
  until then it pulsed out of the middle): a faint 240 px track (`barW`, `barDy`
  in `plymouth.nix`) and a soft-ended light (`lightW`, `light.png`) crossing it
  every 1.8 s (`light_cycle` in the script), cropped at the track's ends. It
  shows no real progress on purpose: Plymouth's progress is a guess from the
  last boot's timings, and a bar that stalls or jumps reads worse. The light in
  the figure above it goes the other way, left to right, as rock wants it there.
- The name is a **PNG, not `Image.Text`** — the initrd carries one font
  (`boot.plymouth.font`, DejaVu Sans), and it is not Orbitron.
- With no index, `Window.GetWidth()` is the space every monitor shares and each
  monitor shows its middle, so the figure is centred on both screens. `place()` puts
  everything again if that space grows, which it does when a monitor turns up late.
- It has password and message handlers in plain text, though Sisyphus has no
  encrypted disk: a script theme without them leaves a prompt invisible. ⚠ Don't name a
  local there `dots` or `ask`: those are the prompt's sprites, and a name that exists at
  the top level is the one a function finds (the password's dots drew as `#(0x…)`).

### The picture splash

`my.plymouth.picture` set (and `theme` left alone, or `"picture"`): a small script
theme of ours fills every screen with that picture and breathes three dots under
it. Pointed at the Rainglass GRUB background, GRUB and the splash are the same
picture — what Sisyphus booted for a day (2026-12-15, the black-flash pass) before
the merge put it back on the constellation + a black menu; the commented block in
`Hosts/Sisyphus/system.nix` brings it back with `my.grub.theme = "rainglass"`. ⚠
Plymouth's script plugin stacks monitors **centred on one canvas**, not side by
side, so one sprite covers both.

**Plymouth → SDDM is NOT handed over** (`Modules/Boot/sddm.nix`). ⛔ 2026-12-15 tried
NixOS's GDM approach (the display manager conflicting with `plymouth-quit`, `plymouth
deactivate` before SDDM, `quit --retain-splash` after, Xorg's `-background none` keeping
the frame): on Sisyphus it gave a **black screen with no greeter and no working password
field** and rock had to boot an older generation. It was taken out the same day; NixOS's
own ordering (SDDM after `plymouth-quit`) stands, with a short black between the two.
⛔⛔ Main kept the hand-off by mistake: this revert lived only on
`claude/sddm-handoff-revert`, the 2026-12-16 merge brought the hand-off back with
everything else, and Sisyphus booted to the same black screen again on 2026-12-18
(GRUB and the splash fine, then nothing). Don't bring it back.

### Seeing a theme without rebooting

The real `plymouthd` runs with its **X11 renderer** under `Xvfb` (any
`DISPLAY` makes it try `x11.so` first), then `plymouth show-splash` and `xwd`, or
`ffmpeg -f x11grab -framerate 50` to film it. As root, in a scratch container — it
writes under `/run/plymouth`, so **not on a running Sisyphus**.
`PLY_CREATE_FAKE_MULTI_HEAD_SETUP=1` makes it draw two monitors side by side. To run
more than one at once, give each its own network namespace (`unshare -mn`): the client
finds `plymouthd` by a name they would share. Four things each stopped it, all found
2026-12-15:

- `--kernel-command-line` must **start with `splash`**: Plymouth looks for the
  first occurrence of the word, and inside `plymouth.splash=NAME` it is followed
  by `=`, so a line that names the theme first counts as "no splash" and shows
  the text details screen.
- A serial console (a container's `ttyS0`) forces the details screen. What
  worked was both `plymouth.ignore-serial-consoles` and, in an `unshare -m`,
  a file reading `tty0` bind-mounted over `/sys/class/tty/console/active`.
- NixOS's plymouthd looks for plugins in **`/run/plymouth/plugins`** and themes
  in `/run/plymouth/themes`: symlink the package's `lib/plymouth` and the theme.
- `plymouth.debug=file:PATH` for the trace — plain `plymouth.debug` writes it to
  the console, which here is nowhere.

## wrapper-modules (niri)

`Modules/Desktop/niri.nix` uses `wrapper-modules` to build a niri package with
its config baked in (a `perSystem` package the NixOS module installs). Noctalia
does **not** — it uses the noctalia flake's own NixOS module.

- Settings use wrapper-modules syntax (`spawn-sh` vs `spawn`, `Mod` vs `Super`).
- Actions with no argument are `_: {}`, not `null`.
- Raw KDL that Nix can't express (window rules with `match`) goes in `extraConfig`.

## Remote machines

Elektra and Asgard are separate hardware on the tailnet, deployed with
`nixos-rebuild --target-host` and the default system profile (no `-p`).
Apollo is a USB stick, written and updated by `apollo-install`. `system-rebuild` and the
`apollo-*` helpers handle all of it — see `Claude/deploy.md`.
