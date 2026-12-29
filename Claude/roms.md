# RomM: the retro games library (Asgard, port 8085)

`Modules/Server/roms.nix`, since 2026-12-29. **`http://asgard:8085`**, or the *RomM* tile in the Asgard
app. Name and password are the usual ones; `romm-setup` makes the account on a fresh install.

## Adding a game

Put the file in its console's folder and wait: RomM looks **five minutes** after the last change.

```
/data/media/roms/<console>/<game>
```

The folder's name decides the console. The usual ones: `gb` `gbc` `gba` `nes` `snes` `n64` `nds` `ngc`
`wii` `genesis` `sms` `gamegear` `saturn` `dc` `psx` `ps2` `psp` `arcade`. A game on several discs is a
folder of its own inside the console's. Its own *Upload* page works too, and so does File Browser.

## Playing

- **In the browser**: *Play* on a game. Saves go back to RomM, so another device carries on.
- ⚠️ The browser fetches the emulator from `cdn.emulatorjs.org`: NixOS's RomM doesn't come with one. The
  games and saves stay on Asgard, but the browser needs the internet.
- ⚠️ Consoles whose emulator needs several threads (**PSP**, for one) won't run in the browser here:
  browsers only allow that over https, and this is http on the tailnet. Download the game and use an
  emulator.
- On rock's phone the tile doesn't open, like every other tile that isn't Asgard's own page: only the
  Asgard app is on Tailscale there (`Claude/phone-apps.md`).

## Covers and details

Switched on without an account: Hasheous, Playmatch, LaunchBox, HowLongToBeat. Better covers come with two
free keys, in `Secrets/logins.yaml` (`sops Secrets/logins.yaml`): **IGDB** (`igdb-client-id` and
`-secret`, from a Twitch developer app) and **SteamGridDB** (`steamgriddb-api-key`, in its preferences).

## How it is put together

- NixOS's own `services.romm`: seven units, PostgreSQL and a Redis. nginx serves the page and the games on
  8085; RomM itself is on 8086, loopback only.
- Each unit sees `/data/media/roms` inside RomM's folder through a bind mount of its own (`seesTheGames`).
- Covers, saves and BIOS files: `/data/.state/services/romm`, on the 8TB. The database is on the NVMe, so
  `romm-backup` dumps it to `…/romm/backups` at 4:40 (14 kept) and `romm-restore` puts the last one back
  when the database is empty, which is only ever a fresh install.
- ⚠️ **`watcher.py` is patched for `romm-watcher` alone.** RomM 5.4 answers a *new console's* folder with a
  scan that adds no games, so the first game of a console only showed after the 3 am scan. One word fixes
  it. If an update changes that line the build stops there: check whether upstream fixed it.
- ⚠️ `POST /api/users` wants the CSRF cookie `/api/heartbeat` hands out, echoed in `x-csrftoken`, or it is
  a bare 403.

Tested 2026-12-29 on a copy of Asgard: sign-in, two free games found by themselves, one downloaded byte for
byte and one played in a browser, and the database lost and put back.

## Where games come from

No downloader is set up, on purpose. The ones that exist for ROMs fetch from pirate sites.

- **Your own cartridges and discs**: an Epilogue GB Operator (Game Boy, Color, Advance) or SN Operator
  (SNES), Sanni's open-source cartridge reader for most others; a PC drive for PS1, PS2 and Saturn discs;
  a homebrewed Wii for its own discs and GameCube's.
- **Free, made for old consoles**: Homebrew Hub (`hh.gbdev.io`) and itch.io.
- **Official re-releases**: some hold the plain ROM files in the folder Steam installs.
