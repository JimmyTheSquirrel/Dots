# The Services card's icons

One per service in `Modules/Server/asgard-app.nix` → `services` (its `icon`),
drawn in rock's Asgard app (*Server → System → Services*). Served as-is from
`/services/` (`asgard-app.nix` links this folder into the app). The logos belong
to their projects.

| File | From | Licence |
|---|---|---|
| audiobookshelf, aurral, bazarr, home-assistant, immich, jellyfin, jellyseerr, prowlarr, radarr, romm, sabnzbd, sonarr, suwayomi `.svg` | [selfh.st icons](https://github.com/selfhst/icons) at `190a571a30c931422e0b09c19b635ecee53bbacf`, unchanged | CC BY 4.0 |
| `shelfarr.png` | the same set's `webp/shelfarr.webp` (no SVG there), scaled to 96 px and reduced to 128 colours | CC BY 4.0 |
| `filebrowser.svg` | [dashboard-icons](https://github.com/homarr-labs/dashboard-icons) at `a3b1928ca23eb004d33577c7473474aeb0d58bef`, unchanged (not in selfh.st's set) | Apache 2.0 |
| `terminal.svg`, `free-games.svg` | drawn for this repo (neither has a logo in either set) | the repo's |

The retired Glance used the same selfh.st names (`sh:jellyfin` and so on),
fetched from a CDN on every load. These are local, so the card works with no
internet. To add one: take the SVG from the same set (scan it: no `<script>`, no
`<image>`), drop it here, and name it in the service's `icon`.
