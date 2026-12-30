# Music: Aurral (2026-12-30)

`Modules/Server/music.nix` on Asgard, `Modules/Apps/feishin.nix` on Sisyphus.

**`http://asgard:3001`**, or the *Aurral* tile. It finds the music, downloads it, keeps it and plays it, all in
one page. Not in Jellyfin (rock, 2026-12-30: *"another app to store it and play it"*), and **Tailscale only**: no
public address.

## The login

The same one as Sonarr and Radarr: `admin-username` and `admin-password` from `Secrets/secrets.yaml`. To see it,
on Sisyphus in `~/Dots`:

```bash
sops -d --extract '["admin-username"]' Secrets/secrets.yaml; echo
sops -d --extract '["admin-password"]' Secrets/secrets.yaml; echo
```

⚠️ Aurral wants at least 8 characters. `aurral-setup` makes the account on the first start only and signs in with
that login on every boot, so a password changed in one place has to be changed in the other. Someone else gets
their own login in Aurral → Settings → Users.

## Asking

Search for a **song, an album or an artist** and add it. It looks on Usenet first (through Prowlarr and SABnzbd,
so inside the VPN like the rest), and takes the sound off YouTube with yt-dlp when Usenet has nothing.

## Spotify playlists

*Create playlist → Import → Spotify → Connect Spotify*, sign in, and pick a playlist or your Liked Songs. Nothing
to export. A playlist that is kept in step is looked at again every day, and what's missing gets downloaded; whether
songs taken off it in Spotify stay is a switch there. The sign-in goes through the Lidarr project's page
(`spotify.lidarr.audio`). Playlists Spotify makes for you may not come through. An M3U file can be imported as well.

## Playing

| Where | With what |
|---|---|
| Sisyphus | Aurral's own page, or **Feishin** (installed): server type **OpenSubsonic**, `http://asgard:3001`, the same login |
| A phone or another machine on Tailscale | the page in its browser, or any Subsonic app with the same address and login |
| The TV | nothing yet: it only had Jellyfin's |

⚠️ On rock's phone only the Asgard app is on Tailscale, and it stays that way, so Aurral doesn't open there.

## Lidarr is gone

Aurral 3 looks after the music folder itself: single songs too, which Lidarr can't do. Two programs filing
the same folder undo each other's work, so Lidarr was taken out. Nothing of it was deleted: its data is
still in `/data/.state/services/lidarr` and its key in `Secrets/secrets.yaml`. Any music already there stays
where it is, and Aurral takes it in.

## Notes

- `aurral-setup` fills in Aurral's first-run page, Prowlarr and SABnzbd from sops on every boot.
- Aurral may only see its own data, the music folder and `/downloads`. ⚠️ SABnzbd needs its `aurral`
  category (in `music.nix`): nixflix deletes any it doesn't know.
- nixflix takes Jellyfin's Music library away at the next rebuild, since it isn't declared any more. The files in
  `/data/media/music` stay.
- ⚠️ In `/api/health/bootstrap`, `ssoOnly: true` means nothing here; the page still asks for a password.
- ⛔ Not without an account: with none, Aurral refuses its settings, Spotify and Subsonic apps. If the login ever
  has to go, a proxy in front can sign visitors in (`AUTH_PROXY_ENABLED`, `AUTH_PROXY_HEADER`).
- ⛔ Not on the internet as it is: Subsonic's address (`/rest`) doesn't limit wrong passwords, and until
  `aurral-setup` has run, whoever opens the page can make the account.
- Tested on a copy of Asgard: the setup, and made-up songs through to its own player. In Feishin the library and
  playlists showed, but no song played (that machine has no sound). ⚠️ **Not tested: a real download, and a real
  Spotify account.**
