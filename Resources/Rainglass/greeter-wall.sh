# rainglass-greeter-wall: put the desktop's current wallpaper where the SDDM
# greeter can read it.
#
# The greeter runs as the `sddm` user and /home/<user> is 0700, so it cannot
# read skwd's picture where skwd keeps it. This copies it, as a JPEG, into a
# world-readable directory (@dir@, made by systemd-tmpfiles), and the greeter's
# Image reads it from there — falling back to the one baked into the theme if
# this has never run.
#
# Run by rainglass-greeter-wall.service: once when the session comes up, and
# again every time skwd writes last-wallpaper.json (a .path unit watches it).
#
# It asks rainglass-sources rather than reading skwd itself, so a video or a
# Wallpaper Engine wallpaper arrives here as the same still frame the rain is
# already drawn over on the desktop.
#
# Wrapped by writeShellApplication in Modules/Desktop/rainglass.nix, which puts
# rainglass-sources, jq and ffmpeg on PATH and adds `set -euo pipefail`.

dir="@dir@"
out="$dir/wallpaper.jpg"
want="@output@"   # the monitor to take the picture from, or empty for the first

if [[ ! -d $dir ]]; then
  echo "rainglass-greeter-wall: $dir is not there; nothing to copy into" >&2
  exit 0
fi

sources=$(rainglass-sources) || {
  echo "rainglass-greeter-wall: rainglass-sources failed; leaving the greeter's picture as it is" >&2
  exit 0
}

# The named monitor if it has a picture, else whichever output comes first.
# `.[$w] // (to_entries | .[0].value)` is empty when there are no outputs at
# all, which is the skwd-is-down case and not an error worth failing on.
src=$(jq -er --arg w "$want" '
  (if $w != "" and has($w) then .[$w] else (to_entries | .[0].value // empty) end)
  | .image' <<<"$sources") || {
  echo "rainglass-greeter-wall: skwd named no picture; leaving the greeter's picture as it is" >&2
  exit 0
}

# Same bytes as last time? Nothing to do — this runs on every wallpaper change,
# and a monitor other than the one we take from changing is a no-op here.
sum=$(sha1sum "$src" | cut -d' ' -f1)
stamp="$dir/.source"
if [[ -s $out && -s $stamp && $(cat "$stamp") == "$sum" ]]; then
  exit 0
fi

# Re-encoded rather than copied: the greeter's Qt may lack a plugin for the
# source format (WebP, AVIF), and a JPEG keeps the greeter's first paint quick
# on a 60 MB PNG. `-update 1` so ffmpeg writes one still, not an image sequence.
# Shrunk to fit 3840x2160 (never enlarged): the greeter now loads this
# SYNCHRONOUSLY so its first frame has the picture, and the session's first
# frames show it too (niri's `wallpaper-bridge`), so a huge picture would be a
# visible wait in both.
tmp=$(mktemp "$dir/.wall.XXXXXX.jpg")
trap 'rm -f "$tmp"' EXIT
if ! ffmpeg -nostdin -loglevel error -y -i "$src" -frames:v 1 -update 1 \
    -vf "scale=w='min(iw,3840)':h='min(ih,2160)':force_original_aspect_ratio=decrease" \
    -q:v 3 "$tmp"; then
  echo "rainglass-greeter-wall: could not re-encode $src" >&2
  exit 0
fi

# 0644 and a rename, so the greeter never reads a half-written file: mktemp
# makes it 0600, and the greeter is a different user.
chmod 644 "$tmp"
mv -f "$tmp" "$out"
trap - EXIT
printf '%s\n' "$sum" > "$stamp"
