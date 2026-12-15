#!/usr/bin/env bash
# rainglass-grub-still: render the GRUB menu's background.
#
# GRUB has no shaders and cannot animate anything — a gfxmenu theme is a static
# picture with text laid over it (Claude/rainglass.md → The GRUB menu). So the
# background is ONE FRAME of the real rain over a real wallpaper, rendered by
# this script and committed to the repo as grub/background.png. The system build
# only copies that file, which is what keeps a rebuild from needing a GPU.
#
# ⚠ RUN BY HAND, from a workstation, like Resources/ESPHome/flash.sh. It is not
# part of any rebuild. Re-run it after changing wallpaper if the boot menu
# should follow, then commit the PNG.
#
#   Resources/Rainglass/grub-still.sh [wallpaper] [width] [height] [seed]
#
# With no wallpaper it asks skwd for the one on the primary monitor, so the
# boot menu matches the desktop as it is now.
#
# It renders under its own headless sway rather than on the live session: a
# window flashing up on rock's desktop is a side effect this does not need, and
# Qt's `offscreen` platform gives Qt Quick no GL context at all, so ShaderEffect
# draws nothing there (tried first, 2026-12-11). Everything is software
# rendered — one frame at 2560x1080 takes a few seconds.
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd -- "$here/../.." && pwd)
host=${HOST_ATTR:-rock-Sisyphus}

wall=${1:-}
width=${2:-2560}
height=${3:-1080}
seed=${4:-37}
out="$here/grub/background.png"

say() { printf '%s\n' "rainglass-grub-still: $*" >&2; }

need() {
  local attr=$1
  nix eval --raw "$repo#nixosConfigurations.$host.pkgs.$attr.outPath"
}

say "resolving the shader, the defaults and a Qt to draw with"
# The built greeter theme already holds the compiled shader and the generated
# defaults.js, so the still is drawn with exactly what the desktop draws with.
theme=$(nix build --no-link --print-out-paths \
  "$repo#nixosConfigurations.$host.config.my.rainglass.greeter.theme")
themedir="$theme/share/sddm/themes/rainglass"
qtdecl=$(need qt6.qtdeclarative)
swaybin=$(need sway)

if [[ -z $wall ]]; then
  # Whatever skwd has on the primary monitor, as rainglass draws it (a video or
  # a Wallpaper Engine wallpaper arrives as the same still frame).
  srcs=$(grep -oP '(?<=var sourcesCmd = ")[^"]+' "$themedir/defaults.js")
  jqbin=$(need jq)/bin/jq
  wall=$("$srcs" | "$jqbin" -er 'to_entries | .[0].value.image' 2>/dev/null) || {
    say "skwd named no wallpaper; pass one as the first argument"
    exit 1
  }
fi
[[ -f $wall ]] || { say "no such wallpaper: $wall"; exit 1; }
say "wallpaper: $wall"

work=$(mktemp -d)
# ⛔ sway builds $XDG_RUNTIME_DIR/sway-ipc.<uid>.<pid>.sock and blows the
# 108-byte sun_path if the runtime dir is long — it dies with nothing but
# "Socket path won't fit into ipc_sockaddr->sun_path" in the log, and SWAYSOCK
# is ignored by the server. So the sockets live in a short dir of their own and
# only the files go in $work.
run="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/rgs.$$"
mkdir -p "$run"
# KEEP=1 leaves $work behind, which is the only way to read the QML's own
# output: console.warn from `qml` prints nothing here whatever QT_LOGGING_RULES
# says, so the exit code and the files are all there is to go on.
if [[ -n ${KEEP:-} ]]; then
  trap 'rm -rf "$run"; say "left $work behind"' EXIT
else
  trap 'rm -rf "$work" "$run"' EXIT
fi

cp "$themedir/rain.frag.qsb" "$themedir/defaults.js" "$work/"
cp "$here/grub/still.qml" "$work/"

# No border and no gap, or the tiled window comes out a few pixels short of
# the output and the picture is not the size that was asked for (2556x1053
# instead of 2560x1080, first time round).
cat > "$work/sway.conf" <<CONF
output HEADLESS-1 mode ${width}x${height}
default_border none
default_floating_border none
titlebar_padding 0
gaps inner 0
gaps outer 0
exec_always "$work/draw.sh"
CONF

# Two things here are not style:
#   - `-I` is not optional. QML_IMPORT_PATH alone leaves `qml` with no QtQuick,
#     and it exits 2 with "Did not load any objects" rather than an import error.
#   - still.qml is given a BARE FILE NAME and runs in $work, because
#     grabToImage's result will not save to an absolute path or a file:// URL
#     (still.qml says more). The frame is copied out of $work afterwards.
cat > "$work/draw.sh" <<CONF
#!/usr/bin/env bash
set -euo pipefail
cd "$work"
LIBGL_ALWAYS_SOFTWARE=1 QT_QPA_PLATFORM=wayland \\
  "$qtdecl/bin/qml" -I "$qtdecl/lib/qt-6/qml" still.qml -- \\
  "$wall" out.png "$width" "$height" "$seed" || echo "qml failed: \$?" >&2
# Whatever happened, do not leave a compositor running.
"$swaybin/bin/swaymsg" -s "\$SWAYSOCK" exit >/dev/null 2>&1 || true
CONF
chmod +x "$work/draw.sh"

say "rendering ${width}x${height} under headless sway (software, this takes a moment)"
if ! env -u LD_LIBRARY_PATH -u WAYLAND_DISPLAY -u DISPLAY \
      XDG_RUNTIME_DIR="$run" \
      WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_HEADLESS_OUTPUTS=1 \
      timeout 300 "$swaybin/bin/sway" -c "$work/sway.conf" > "$work/sway.log" 2>&1; then
  say "sway exited non-zero; its log follows"
  cat "$work/sway.log" >&2
fi

if [[ ! -s $work/out.png ]]; then
  say "no frame was rendered. sway's log:"
  cat "$work/sway.log" >&2
  exit 1
fi

mkdir -p "$here/grub"
cp "$work/out.png" "$out"
say "wrote $out"
say "now: git add Resources/Rainglass/grub/background.png && rebuild"
