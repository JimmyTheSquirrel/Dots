# minecraft-mods — put a Prism instance's mods in step with an Asgard server.
#
#   minecraft-mods                     dragons  -> the "Dragons (Asgard)" instance
#   minecraft-mods SERVER INSTANCE     any other pair
#   minecraft-mods --list              the instances this machine has
#
# Why this exists: the server's mod versions FLOAT. With nothing pinned, each
# start takes the newest file for its game version, so a restart can move Create
# or Book of Dragons on — and a client one version behind is refused at the door
# with a "mod rejections" screen. The server is the authority, so the client is
# copied FROM it rather than assembled by hand.
#
# The jars come from the Minecraft panel on Asgard (:9559, Claude/minecraft.md),
# which serves exactly what the container has in /data/mods. That port is in no
# allowedTCPPorts and the panel refuses any client outside the tailnet, so this
# only works from a tailnet machine.
#
# ⛔ Client-only mods you add yourself are LEFT WHERE THEY ARE. Sodium, Iris,
# JEI, a minimap, a HUD — the server has none of them and never should: they are
# the client's business, and moving them out of mods/ would quietly switch them
# off. This only ever REPLACES a jar the server has a different version of (the
# old one goes to mods.replaced-<when>/) and ADDS ones the server has that the
# instance doesn't. It deletes nothing.

SERVER=${1:-dragons}
INSTANCE=${2:-Dragons}
HOSTS=${MINECRAFT_PANEL_HOSTS:-"asgard asgard-1 100.126.205.100"}
PRISM="$HOME/.local/share/PrismLauncher/instances"

if [ "$SERVER" = "--list" ] || [ "$SERVER" = "-l" ]; then
  echo "Prism instances in $PRISM:"
  find "$PRISM" -mindepth 1 -maxdepth 1 -type d -printf '  %f\n' | sort
  exit 0
fi

DIR="$PRISM/$INSTANCE"
MODS="$DIR/.minecraft/mods"
if [ ! -d "$DIR" ]; then
  echo "no Prism instance called '$INSTANCE' ($DIR)." >&2
  echo "What there is:" >&2
  find "$PRISM" -mindepth 1 -maxdepth 1 -type d -printf '  %f\n' 2>/dev/null | sort >&2
  exit 1
fi

if pgrep -x prismlauncher >/dev/null 2>&1; then
  echo "⚠ PrismLauncher is open. Mods are read when an instance LAUNCHES, so" >&2
  echo "  close the instance (not necessarily Prism) before you play." >&2
fi

tmp=$(mktemp -d)
# shellcheck disable=SC2064  # $tmp must expand now, not when the trap fires
trap "rm -rf '$tmp'" EXIT

zip="$tmp/mods.zip"
got=""
for h in $HOSTS; do
  printf 'asking %s for %s mods… ' "$h" "$SERVER"
  if curl -fsS -m 60 -H "X-Dash: 1" -o "$zip" "http://$h:9559/mods/$SERVER.zip" 2>/dev/null; then
    echo "ok"
    got=$h
    break
  fi
  echo "no"
done
if [ -z "$got" ]; then
  echo "couldn't reach the Minecraft panel on any of: $HOSTS" >&2
  echo "It is tailnet-only — check 'tailscale status', and that '$SERVER' exists." >&2
  exit 1
fi

# A panel that is up but has no such server answers with text, not a zip.
if ! unzip -tqq "$zip" >/dev/null 2>&1; then
  echo "that wasn't a zip — the panel said:" >&2
  head -c 300 "$zip" >&2
  echo >&2
  exit 1
fi

unzip -oqq "$zip" -d "$tmp/new"
new="$tmp/new/mods"
[ -d "$new" ] || new="$tmp/new"
if ! find "$new" -maxdepth 1 -name '*.jar' | grep -q .; then
  echo "the server reports no mods at all — nothing to copy." >&2
  exit 1
fi

mkdir -p "$MODS"
stamp=$(date +%Y%m%dT%H%M%S)
added=0 removed=0 kept=0 yours=0

# Retire only a jar the server has a NEWER (or just different) version of.
# Anything the server has never heard of is a client-only mod and is left
# exactly where it is — see the header.
for f in "$MODS"/*.jar; do
  [ -e "$f" ] || continue
  n=$(basename "$f")
  if [ -e "$new/$n" ]; then
    kept=$((kept + 1))
    continue
  fi
  # Everything up to the first -<digit> is the mod; the rest is its version.
  stem=${n%%-[0-9]*}
  if find "$new" -maxdepth 1 -name "$stem-[0-9]*.jar" | grep -q .; then
    mkdir -p "$DIR/mods.replaced-$stamp"
    mv "$f" "$DIR/mods.replaced-$stamp/"
    removed=$((removed + 1))
  else
    yours=$((yours + 1))
  fi
done

for f in "$new"/*.jar; do
  n=$(basename "$f")
  # ⛔ A jar you turned off in Prism (it renames to <name>.jar.disabled) stays
  # off. Putting it back would undo a deliberate choice, and when the reason was
  # that a FORK of it is in there instead — the Immersive Portals Sodium fork —
  # re-adding the stock jar gives two mods with the same id and a crash.
  if [ -e "$MODS/$n.disabled" ]; then
    echo "  · $n is disabled here on purpose — left off"
    yours=$((yours + 1))
    continue
  fi
  if [ ! -e "$MODS/$n" ]; then
    cp "$f" "$MODS/$n"
    echo "  + $n"
    added=$((added + 1))
  fi
done

echo
echo "$INSTANCE now matches $SERVER on $got: $kept unchanged, $added added, $removed replaced."
if [ "$yours" -gt 0 ]; then
  echo "$yours of your own client mods left alone — the server doesn't run those."
fi
# A bare `[ … ] && echo` would end the script under errexit when it is false.
if [ -d "$DIR/mods.replaced-$stamp" ]; then
  echo "old versions are in $DIR/mods.replaced-$stamp"
fi
echo "Server address: asgard:25565 on the tailnet."
exit 0
