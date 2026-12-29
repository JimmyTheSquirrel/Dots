# Music: ask in Aurral, play from Jellyfin (2026-12-29)

`Modules/Server/music.nix` on Asgard, `Modules/Apps/feishin.nix` on Sisyphus.

```
Aurral (asgard:3001)  →  Usenet, then YouTube's sound for what it hasn't got
                      →  /data/media/music  =  Jellyfin's Music library
                      →  every Jellyfin player
```

## Asking

**`http://asgard:3001`**, or the *Aurral* tile. The usual name and password. Search for a **song, an album or
an artist** and add it. It looks on Usenet first (through Prowlarr and SABnzbd, so inside the VPN like the
rest), and takes the sound off YouTube with yt-dlp when Usenet has nothing.

On rock's phone the tile doesn't open: only the Asgard app is on Tailscale there.

## Playing

One Jellyfin login everywhere; what's played, liked and put in a playlist follows along.

| Where | With what | Server address |
|---|---|---|
| Phones | **Finamp** (free, Play Store and App Store); downloads for offline | `https://jellyfin.bifrost-vault.com` |
| Sisyphus | **Feishin** (installed) | `http://asgard:8096` |
| The TV | Kodi's Jellyfin addon: add the Music library in it | as it is |
| Anything else | a browser on Jellyfin | either |

⚠️ The public address on the phones, never the tailnet one: only the Asgard app is on Tailscale on
rock's phone, and it stays that way.

## Lidarr is gone

Aurral 3 looks after the music folder itself: single songs too, which Lidarr can't do. Two programs filing
the same folder undo each other's work, so Lidarr was taken out. Nothing of it was deleted: its data is
still in `/data/.state/services/lidarr` and its key in `Secrets/secrets.yaml`. Any music already there stays
where it is, and Aurral takes it in.

## Notes

- `aurral-setup` fills in Aurral's first-run page, Prowlarr and SABnzbd from sops on every boot.
- Aurral may only see its own data, the music folder and `/downloads`. ⚠️ SABnzbd needs its `aurral`
  category (in `music.nix`): nixflix deletes any it doesn't know.
- ⚠️ In `/api/health/bootstrap`, `ssoOnly: true` means nothing here; the page still asks for a password.
- Tested on a copy of Asgard: the setup, and real FLAC files through to a phone-style player, original and
  as MP3. ⚠️ **Not tested: a real download**, which needs Usenet.
