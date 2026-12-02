# rainglass-sources: which picture is on each monitor, as rainglass should draw it.
# Prints {"DP-2": {"image": "/abs/path.jpg", "fill": "fill"}, ...} on stdout and
# explains anything it had to leave out on stderr (shell.qml logs it).
#
# Asks skwd: `skwd-helm outputs --json` gives each output's wallpaper type
# (static / video / we), path, Wallpaper Engine id and fill mode. A JPEG or PNG
# is used as it is. Anything else (a video, a Wallpaper Engine item, a WebP or
# AVIF that Qt may lack a plugin for) becomes one still frame via ffmpeg, cached
# in $XDG_RUNTIME_DIR/rainglass by source path, so each is made once per boot.
# A Wallpaper Engine scene with no file to grab falls back to skwd's own
# thumbnail of the last wallpaper it applied, when that is the same one.
#
# Wrapped by writeShellApplication in Modules/Desktop/rainglass.nix, which puts
# skwd-helm, jq and ffmpeg on PATH and adds `set -euo pipefail`.

cache="${XDG_RUNTIME_DIR:-/tmp}/rainglass"
mkdir -p "$cache"

if ! status=$(skwd-helm outputs --json 2>/dev/null); then
  echo "rainglass-sources: skwd-walld is not answering; no rain until it is" >&2
  echo '{}'
  exit 0
fi

# One still JPEG of <file>, made once.
still_of() {
  local src=$1 key out
  key=$(printf '%s' "$src" | sha1sum | cut -c1-16)
  out="$cache/$key.jpg"
  if [[ ! -s $out ]]; then
    ffmpeg -nostdin -loglevel error -y -ss 1 -i "$src" -frames:v 1 -q:v 2 "$out" 2>/dev/null \
      || ffmpeg -nostdin -loglevel error -y -i "$src" -frames:v 1 -q:v 2 "$out" \
      || { rm -f "$out"; return 1; }
  fi
  printf '%s\n' "$out"
}

# skwd's thumbnail of the last applied wallpaper, if that is <we id> or <path>.
thumb_of_last() {
  local id=$1 path=$2 last="${XDG_CACHE_HOME:-$HOME/.cache}/skwd-wall-v2/last-wallpaper.json"
  [[ -s $last ]] || return 1
  jq -er --arg id "$id" --arg p "$path" '
    select(((.we_id // "") == $id and $id != "") or ((.path // "") == $p and $p != ""))
    | .thumb | select(. != null and . != "")' "$last"
}

result='{}'
# \x1f separates the fields: a tab would collapse empty ones (no we_id) when read.
while IFS=$'\x1f' read -r name kind path we fill; do
  image=""
  if [[ $kind == static && ${path,,} =~ \.(jpe?g|png)$ && -f $path ]]; then
    image=$path
  else
    if [[ -f $path ]]; then image=$(still_of "$path") || image=""; fi
    if [[ -z $image ]]; then image=$(thumb_of_last "$we" "$path") || image=""; fi
  fi
  if [[ -n $image && -f $image ]]; then
    result=$(jq -c --arg n "$name" --arg i "$image" --arg f "${fill:-fill}" \
      '. + {($n): {image: $i, fill: $f}}' <<<"$result")
  else
    echo "rainglass-sources: no still picture for $name (${kind:-?} ${path:-$we}); no rain on it" >&2
  fi
done < <(jq -r '.outputs[]? | select(.connected != false)
  | [.name, (.type // ""), (.path // ""), (.we_id // ""), (.fill // "fill")] | join("\u001f")' <<<"$status")

printf '%s\n' "$result"
