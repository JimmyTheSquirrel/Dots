# ============================================================================
# repo-mods — install/refresh BepInEx and the pinned mods for R.E.P.O.
# ============================================================================
#
# Body for Modules/Gaming/repo-mods.nix. The preamble that module prepends
# sets REPO_MODS_BEPINEX, REPO_MODS_PLUGINS and REPO_GAME_DIR, so everything
# below is plain shell and `shellcheck Resources/Scripts/repo-mods.sh` works on
# it directly.
#
# Re-runnable on purpose: Steam owns the game folder, so a game update or a
# "verify integrity of game files" can drop BepInEx on the floor. When mods
# stop loading, run this again before suspecting anything else.

game="${REPO_GAME_DIR:?repo-mods: REPO_GAME_DIR unset}"
pack="${REPO_MODS_BEPINEX:?repo-mods: REPO_MODS_BEPINEX unset}"

if [ ! -f "$game/REPO.exe" ]; then
  echo "repo-mods: no REPO.exe in $game" >&2
  echo "  Either the game is not installed, or Steam has it in another" >&2
  echo "  library folder — check steamapps/libraryfolders.vdf and set" >&2
  echo "  my.repoMods.gamePath to match." >&2
  exit 1
fi

# ⚠️ ADDING files under a live game is harmless — Mono has already resolved
# what it loaded — but this command also REPLACES BepInEx/core on a refresh,
# and swapping a DLL out from under a running process is not. So: refuse.
# (The pattern cannot match this script's own command line; it is `repo-mods`.)
if pgrep -f 'REPO\.exe' >/dev/null 2>&1; then
  echo "repo-mods: R.E.P.O. is running. Quit it first, then run this again." >&2
  exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

echo "repo-mods: game   $game"
echo "repo-mods: unpacking BepInEx"
unzip -q -o "$pack" -d "$tmp/pack"

if [ ! -d "$tmp/pack/BepInExPack" ]; then
  echo "repo-mods: the BepInEx zip has no BepInExPack/ at its root." >&2
  echo "  Upstream changed the layout; the module needs updating." >&2
  exit 1
fi

src="$tmp/pack/BepInExPack"

# The doorstop loader and its config live beside REPO.exe. winhttp.dll is the
# whole hook: ⚠️ under Proton it does nothing without
# WINEDLLOVERRIDES="winhttp=n,b" in the Steam launch options.
install -m 644 "$src/winhttp.dll"          "$game/winhttp.dll"
install -m 644 "$src/.doorstop_version"    "$game/.doorstop_version"

# BepInEx/core is ours to own and replace wholesale.
mkdir -p "$game/BepInEx/core" "$game/BepInEx/plugins" "$game/BepInEx/config"
rm -rf "${game:?}/BepInEx/core"
cp -a "$src/BepInEx/core" "$game/BepInEx/core"
chmod -R u+rw "$game/BepInEx/core"

# ⭐ These two are GENERATED and then owned by whoever edits them — the stock
# copies go down only when they are missing, so a re-run never undoes tuning.
# Same seam as Luciole's settings.toml: the app wins, not Nix.
if [ -e "$game/doorstop_config.ini" ]; then
  echo "repo-mods: keeping your doorstop_config.ini"
else
  install -m 644 "$src/doorstop_config.ini" "$game/doorstop_config.ini"
fi
if [ -e "$game/BepInEx/config/BepInEx.cfg" ]; then
  echo "repo-mods: keeping your BepInEx/config/BepInEx.cfg"
else
  install -m 644 "$src/BepInEx/config/BepInEx.cfg" "$game/BepInEx/config/BepInEx.cfg"
fi

# Plugins. Each is a Thunderstore zip with its dll(s) under plugins/.
for zip in ${REPO_MODS_PLUGINS:-}; do
  name=$(basename "$zip")
  echo "repo-mods: unpacking plugin ${name#*-}"
  rm -rf "$tmp/plug"
  unzip -q -o "$zip" -d "$tmp/plug"
  if [ ! -d "$tmp/plug/plugins" ]; then
    echo "repo-mods: $name has no plugins/ directory — skipped." >&2
    continue
  fi
  find "$tmp/plug/plugins" -type f -name '*.dll' -exec \
    install -m 644 -t "$game/BepInEx/plugins" {} +
done

echo
echo "repo-mods: done. Installed under $game:"
find "$game/BepInEx/plugins" -maxdepth 1 -type f -name '*.dll' -printf '  plugin  %f\n' | sort
echo
echo "  ⚠️  Steam launch options must read:"
echo "        WINEDLLOVERRIDES=\"winhttp=n,b\" %command%"
echo "      Without it BepInEx is installed and silently loads nothing."
