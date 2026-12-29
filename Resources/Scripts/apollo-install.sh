# apollo-install [--wipe | --update] [/dev/sdX] — put Apollo on the USB stick, or update it.
# Packaged by Modules/Shell/deploy-tools.nix (see the Apollo overview there).
#
#   The stick already has Apollo   -> updated in place, nothing is wiped
#   Anything else, or --wipe       -> THE WHOLE STICK IS WIPED, then installed
#                                     (--update refuses instead)
#
# Only ever a USB drive, and never one this machine is running from. The layout
# is Hosts/Apollo/_disko.nix; disko-install does the partitioning and the copy.
#
# The noctalia panel runs this too (Resources/Rebuild/rebuild/stick.py), so every
# check on the drive is here and nowhere else. It adds two things:
#   --is ID          the drive must still be that one (identity, below)
#   APOLLO_STEPS=1   say where it is and what is on the drive, as ::step and ::found
cd "$HOME/Dots" || { echo "❌ ~/Dots not found"; exit 1; }

wipe=0 update=0 dev="" is=""
while (( $# )); do
  case "$1" in
    --wipe) wipe=1 ;;
    --update) update=1 ;;
    --is) is=${2:-}; shift ;;
    /dev/*) dev=$1 ;;
    *) echo "Usage: apollo-install [--wipe | --update] [/dev/sdX]"; exit 2 ;;
  esac
  shift
done
step() { [[ -z "${APOLLO_STEPS:-}" ]] || echo "::step $1"; }

# ── which drive ───────────────────────────────────────────────────────────────
list_usb() { lsblk -dnpbo NAME,TRAN,SIZE | awk '$2 == "usb" && $3 > 0 { print $1 }'; }
describe() { lsblk -dno SIZE,VENDOR,MODEL "$1" | sed 's/^ *//; s/  */ /g'; }
# The same words as usb_drives() in stick.py.
identity() { lsblk -dnbo SERIAL,SIZE,VENDOR,MODEL "$1" | sed 's/^ *//; s/ *$//; s/  */ /g'; }

if [[ -z "$dev" ]]; then
  mapfile -t usb < <(list_usb)
  case ${#usb[@]} in
    0) echo "❌ no USB drive plugged in."; exit 1 ;;
    1) dev=${usb[0]} ;;
    *) echo "More than one USB drive is plugged in. Say which:"
       for d in "${usb[@]}"; do echo "   apollo-install $d     $(describe "$d")"; done
       exit 1 ;;
  esac
fi
dev=$(readlink -f "$dev")
list_usb | grep -qxF "$dev" || { echo "❌ $dev is not a USB drive."; exit 1; }
if [[ -n "$is" && "$(identity "$dev")" != "$is" ]]; then
  echo "❌ $dev isn't the drive you picked any more. Nothing was changed."
  exit 1
fi
if lsblk -nro MOUNTPOINTS "$dev" | grep -qxE '/|/nix|/nix/store|/boot'; then
  echo "❌ this machine is running from $dev."
  echo "   On the stick itself, system-rebuild rock Apollo updates it."
  exit 1
fi
# disko finds the stick's partitions by NAME, and every Apollo stick has the same
# ones: with two plugged in it could format or fill the other.
other=$(lsblk -nrpo PKNAME,PARTLABEL | awk -v dev="$dev" '$2 ~ /^disk-apollo-/ && $1 != dev { print $1; exit }')
if [[ -n "$other" ]]; then
  echo "❌ $other has Apollo on it as well, and the two can't be told apart by name."
  echo "   Unplug it, then run this again."
  exit 1
fi
has=0
if lsblk -nro PARTLABEL "$dev" | grep -qx disk-apollo-nix; then has=1; fi
if (( update && ! has )); then
  echo "❌ Apollo isn't on $dev, so there is nothing to update. Nothing was changed."
  exit 1
fi
echo -e "\033[1;34m==> $dev  $(describe "$dev")\033[0m"

# What Apollo takes of the stick; the rest is its Storage. Read from the layout
# itself: disko only finds out that it doesn't fit once the stick is erased.
takes=$(( $(sed -nE 's/^ *size = "([0-9]+)G";.*/\1/p' Hosts/Apollo/_disko.nix | paste -sd+) ))
size=$(lsblk -dnbo SIZE "$dev")
gb() { echo "$(( $1 / 1000000000 )) GB"; }
rest=$(( size - takes * 1024 ** 3 ))
if (( rest < 1024 ** 3 && (wipe || ! has) )); then
  echo "❌ $dev is too small: Apollo needs $(gb $(( (takes + 1) * 1024 ** 3 + 999999999 ))). Nothing was changed."
  exit 1
fi

# With this PATH, because disko brings no mkfs.exfat of its own for the Storage.
install=(sudo env "PATH=$PATH" "$(command -v disko-install)" --flake "$HOME/Dots#rock-Apollo" --disk apollo "$dev")

# Asked for here, once. Without it nothing below can look at the drive, and one
# that is full of files would be shown as empty.
step look
sudo -v || { echo "❌ no password. Nothing was looked at or changed."; exit 1; }

part() { lsblk -lnpo NAME,PARTLABEL "$dev" | awk -v p="disk-apollo-$1" '$2 == p { print $1 }'; }

# Make room: every version but the newest goes, and what only they used. The stick
# tidies itself as it boots, so one that is only ever updated from here would fill up.
tidy() {
  local at out
  at=$(mktemp -d)
  mkdir "$at/nix"
  if sudo mount "$(part nix)" "$at/nix"; then
    if out=$(sudo env "PATH=$PATH" nix-env --store "$at" -p "$at/nix/var/nix/profiles/system" --delete-generations old 2>&1 \
      && sudo env "PATH=$PATH" nix-store --store "$at" --gc 2>&1); then
      echo ":: made room: $(tail -n 1 <<<"$out")"
    else
      echo ":: couldn't make room on it first, going on: $(tail -n 1 <<<"$out")"
    fi
    sudo umount "$at/nix"
  fi
  rmdir "$at/nix" "$at"
}

# The names it gets when it's wiped (_disko.nix), for a stick from before they were
# those. Storage is unmounted for it; one that is in use keeps the name it has.
name_parts() {
  local p
  p=$(part nix)
  [[ "$(lsblk -dnro LABEL "$p")" == "Apollo\x20-\x20System" ]] || sudo env "PATH=$PATH" e2label "$p" "Apollo - System" || true
  p=$(part storage)
  if [[ -n "$p" && "$(lsblk -dnro LABEL "$p")" != "Apollo\x20Data" ]]; then
    while findmnt -n "$p" >/dev/null; do sudo umount "$p" || return 0; done
    sudo env "PATH=$PATH" exfatlabel "$p" "Apollo Data" >/dev/null || true
  fi
}

# ── already Apollo: update ────────────────────────────────────────────────────
if (( has && ! wipe )); then
  echo ":: Apollo is on it already: updating it. Nothing is wiped, and your files on it stay."
  step ready
  tidy
  name_parts
  "${install[@]}" --mode mount
  sync
  echo -e "\033[1;32m==> Updated. The version it had is still in its boot menu.\033[0m"
  exit 0
fi

# ── the age key it will open the secrets with ─────────────────────────────────
# The stick's own (&apollo in .sops.yaml) lives in keys/ on it, and this is about
# to wipe the stick. So that folder is copied here first, and kept.
keep="$HOME/.local/share/apollo/Apollo"
mkdir -p "$keep"; chmod 700 "$keep"
probe=$(mktemp -d)
trap 'mountpoint -q "$probe" && sudo umount "$probe"; rmdir "$probe" 2>/dev/null || true' EXIT

echo -e "\n\033[1;33m==> On it now:\033[0m"
found=0
while read -r part; do
  sudo mount -o ro "$part" "$probe" 2>/dev/null || continue
  while IFS=$'\t' read -r size path; do
    found=1
    printf '   %8s  %s\n' "$size" "${path#"$probe"/}"
    [[ -z "${APOLLO_STEPS:-}" ]] || printf '::found %s|%s\n' "$size" "${path#"$probe"/}"
  done < <(sudo find "$probe" -mindepth 1 -maxdepth 1 -exec du -sh {} + 2>/dev/null | sort -h)
  if sudo test -d "$probe/keys"; then
    sudo cp -r --no-preserve=mode,ownership "$probe/keys" "$keep/"
    sudo chown -R "$(id -u):$(id -g)" "$keep/keys"
    chmod -R u=rwX,go= "$keep/keys"
    echo -e "\033[1;32m   keys/ copied to $keep/keys\033[0m"
  fi
  sudo umount "$probe"
done < <(lsblk -lnpo NAME,FSTYPE "$dev" | awk 'NF == 2 { print $1 }')
(( found )) || echo "   nothing that can be read"

# opens KEYFILE — does this key open the secrets? An empty config folder,
# because sops would otherwise try this machine's own key as well.
opens() {
  [[ -f "$1" ]] && env HOME=/var/empty XDG_CONFIG_HOME=/var/empty SOPS_AGE_KEY_FILE="$1" \
    sops -d --extract '["user-password-hash"]' Secrets/secrets.yaml >/dev/null 2>&1
}
key=""
for k in "$keep/keys/age-keys.txt" "${XDG_CONFIG_HOME:-$HOME/.config}/sops/age/keys.txt"; do
  if opens "$k"; then key=$k; break; fi
done
if [[ -z "$key" ]]; then
  echo "❌ no age key here opens Secrets/secrets.yaml, so Apollo couldn't sign in to anything."
  echo "   Looked in $keep/keys and ~/.config/sops/age. Nothing was changed."
  exit 1
fi
echo -e "\n:: secrets key: $key"

# ── wipe and install ──────────────────────────────────────────────────────────
echo -e "\033[1;31m==> This ERASES everything on $dev ($(describe "$dev")).\033[0m"
echo "    $(gb "$rest") of it will be Apollo - Storage, an ordinary USB drive."
read -r -p "Type 'apollo' to go ahead: " ok
[[ "$ok" == apollo ]] || { echo "aborted. Nothing was changed."; exit 1; }
# It may have sat at that question for a while.
if [[ -n "$is" && "$(identity "$dev")" != "$is" ]]; then
  echo "❌ $dev isn't the drive you picked any more. Nothing was changed."
  exit 1
fi
step ready

while read -r part; do
  while findmnt -n "$part" >/dev/null; do sudo umount "$part"; done
done < <(lsblk -lnpo NAME "$dev")

"${install[@]}" --mode format --extra-files "$key" nix/keys/age-keys.txt
sync
echo -e "\n\033[1;32m==> Apollo is on the stick. Boot from it: Secure Boot off, pick the USB drive in the\033[0m"
echo -e "\033[1;32m    firmware's boot menu (F8, F11 or F12 on most boards).\033[0m"
