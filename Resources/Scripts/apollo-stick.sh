# apollo-stick [--new] [/dev/sdX] — write the Apollo stick, or refresh it.
# Packaged by Modules/Shell/deploy-tools.nix, which puts the stick's layout in
# front of this text (the APOLLO_* variables) from flake.lib.apolloStick in
# Hosts/Apollo/system.nix — the same values the stick mounts by.
#
#   apollo-stick              build Apollo, pick the USB drive, write it
#   apollo-stick /dev/sdX     the same, for that drive
#   apollo-stick --new        start the drive over even if it is already a
#                             stick (ERASES ALL OF IT, the drive part too)
#
# A drive that is already an Apollo stick is REFRESHED: partitions 1 and 2 (the
# boot loader and the system) are reformatted and written fresh, so nothing
# piles up from one version to the next; partition 3, the drive part, is not
# touched. Any other drive is started over — erased and laid out as
#   1 ESP (1G)  ·  2 the system (50G)  ·  3 the drive part, "Apollo" (the rest)
# and a keys/ folder found on it first (the Ventoy stick's age key backup and
# tailnet key) is copied off and put back on the drive part.
#
# Only USB drives are offered or accepted, never a disk this machine runs on.
# APOLLO_STICK_ALLOW=/dev/loopN lets exactly that one non-USB device through —
# for testing the whole write on a loop device.
#
# Why not disko: see Hosts/Apollo/_stick.nix.
cd "$HOME/Dots" || { echo "❌ ~/Dots not found"; exit 1; }

blue()   { echo -e "\033[1;34m$*\033[0m"; }
green()  { echo -e "\033[1;32m$*\033[0m"; }
yellow() { echo -e "\033[1;33m$*\033[0m"; }
red()    { echo -e "\033[1;31m$*\033[0m"; }
die()    { red "❌ $*" >&2; exit 1; }

# Root for one command, by the binary this script resolved — not whatever
# sudo's own PATH would find (the tools here come from the store).
S() { local c="$1"; shift; sudo "$(command -v "$c")" "$@"; }

new=0 dev=""
for a in "$@"; do
  case "$a" in
    --new) new=1 ;;
    /dev/*) dev="$a" ;;
    -h|--help)
      echo "apollo-stick [--new] [/dev/sdX] — write the Apollo stick, or refresh it"
      exit 0 ;;
    *) die "unknown argument: $a" ;;
  esac
done

# ── 1. build — nothing touches a drive if this fails ────────────────────────
blue "==> Building .#rock-Apollo ..."
system=$(nix build ".#nixosConfigurations.rock-Apollo.config.system.build.toplevel" \
           --no-link --print-out-paths)
size=$(nix path-info -S "$system" | awk '{print $2}')
echo ":: $system ($(numfmt --to=iec "$size") with everything it needs)"

# ── 2. which drive ───────────────────────────────────────────────────────────
# The disks this machine is running from, never offered.
busy=""
for m in / /boot /nix /home; do
  src=$(findmnt -no SOURCE "$m" 2>/dev/null || true)
  [ -n "$src" ] && busy="$busy $(lsblk -no PKNAME "$src" 2>/dev/null | head -1)"
done

usb_disks() {
  lsblk -J -d -o PATH,NAME,TRAN,TYPE,SIZE,MODEL \
    | jq -r '.blockdevices[] | select(.type == "disk" and .tran == "usb")
             | [.path, .name, .size, (.model // "?")] | @tsv' \
    | while IFS=$'\t' read -r path name sz model; do
        case " $busy " in *" $name "*) continue ;; esac
        printf '%s\t%s\t%s\n' "$path" "$sz" "$model"
      done
}

if [ -n "$dev" ]; then
  [ -b "$dev" ] || die "$dev is not a block device"
  if [ "${APOLLO_STICK_ALLOW:-}" != "$dev" ] && ! usb_disks | cut -f1 | grep -qx "$dev"; then
    die "$dev is not a USB drive (or this machine runs from it) — refusing"
  fi
else
  mapfile -t disks < <(usb_disks)
  [ ${#disks[@]} -gt 0 ] || die "no USB drive found — plug the stick in"
  if [ ${#disks[@]} -eq 1 ]; then
    dev=$(cut -f1 <<<"${disks[0]}")
  else
    echo ":: USB drives:"
    i=1
    for d in "${disks[@]}"; do
      IFS=$'\t' read -r p s m <<<"$d"
      printf '   %d) %s  %s  %s\n' "$i" "$p" "$s" "$m"
      i=$((i + 1))
    done
    read -r -p "   Which one? " n
    [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -ge 1 ] && [ "$n" -le ${#disks[@]} ] || die "nothing picked"
    dev=$(cut -f1 <<<"${disks[$((n - 1))]}")
  fi
fi
model=$(lsblk -dno MODEL "$dev" 2>/dev/null | xargs || true)
devsize=$(lsblk -bdno SIZE "$dev")

# A partition of $dev by its GPT name (partlabel), or nothing.
part() { lsblk -lnpo NAME,PARTLABEL "$dev" | awk -v l="$1" '$2 == l {print $1; exit}'; }

mode=new
if [ "$new" = 0 ] && [ -n "$(part "$APOLLO_EFI_LABEL")" ] \
   && [ -n "$(part "$APOLLO_SYSTEM_LABEL")" ] && [ -n "$(part "$APOLLO_DATA_LABEL")" ]; then
  mode=refresh
fi

echo
blue "==> $dev — ${model:-?}, $(numfmt --to=iec "$devsize")"
lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTLABEL,MOUNTPOINTS "$dev" | sed 's/^/    /'
echo

# Let go of every partition of $dev (a desktop may have mounted them).
release() {
  local p m
  for p in "$@"; do
    while read -r m; do
      [ -n "$m" ] && S umount "$m"
    done < <(lsblk -lno MOUNTPOINTS "$p" 2>/dev/null | grep -v '^$' || true)
  done
}
partitions() { lsblk -lnpo NAME,TYPE "$dev" | awk '$2 == "part" {print $1}'; }

tmp=$(mktemp -d /tmp/apollo-stick.XXXXXX)
cleanup() {
  if mountpoint -q "$tmp/root"; then S umount -R "$tmp/root" || true; fi
  if mountpoint -q "$tmp/look"; then S umount "$tmp/look" || true; fi
  rm -rf "$tmp" 2>/dev/null || true
}
trap cleanup EXIT

# ── 3. what's on it, and what to keep ────────────────────────────────────────
keys=""
if [ "$mode" = refresh ]; then
  yellow "This is an Apollo stick. Refresh it: the boot loader and the system are"
  yellow "rewritten; the drive part ($APOLLO_DATA_FSLABEL) and everything on it are kept."
  read -r -p "Continue? [y/N] " ok
  [[ "$ok" == "y" || "$ok" == "Y" ]] || die "aborted"
else
  # Look inside every partition before it goes: list what will be lost, and
  # copy any keys/ folder (the age key backup, the tailnet key) off first.
  mkdir -p "$tmp/look"
  backup="$HOME/.local/share/apollo/stick-keys-$(date +%F_%H%M%S)"
  while read -r p; do
    m=$(lsblk -lno MOUNTPOINTS "$p" | grep -v '^$' | head -1 || true)
    if [ -z "$m" ]; then
      S mount -o ro "$p" "$tmp/look" 2>/dev/null || continue
      m="$tmp/look"
    fi
    entries=$(find "$m" -mindepth 1 -maxdepth 1 -printf '%f\n' 2>/dev/null | head -12 | paste -sd' ' || true)
    [ -n "$entries" ] && echo "    on $p: $entries"
    if [ -d "$m/keys" ] && [ -z "$keys" ]; then
      mkdir -p "$backup"
      S cp -r "$m/keys" "$backup/"
      S chown -R "$(id -u):$(id -g)" "$backup"
      chmod -R go-rwx "$backup"
      keys="$backup/keys"
      green "    keys/ copied off to $keys — it goes back on afterwards"
    fi
    if [ "$m" = "$tmp/look" ]; then S umount "$tmp/look"; fi
  done < <(partitions)
  echo
  red "EVERYTHING on $dev (${model:-?}, $(numfmt --to=iec "$devsize")) will be erased."
  [ -n "$keys" ] || yellow "No keys/ folder was found on it, so there is nothing of the stick's own to keep."
  read -r -p "Type 'erase' to go on: " ok
  [ "$ok" = "erase" ] || die "aborted — nothing was changed"
fi

# ── 4. partition / reformat ──────────────────────────────────────────────────
sys_size="$APOLLO_SYSTEM_SIZE"
if [ "$mode" = new ]; then
  # A drive too small for the full system partition still gets a drive part:
  # the system shrinks to what is left after 4G for it (never under 16G).
  need=$(( $(numfmt --from=iec "$APOLLO_EFI_SIZE") + $(numfmt --from=iec "$sys_size") + 4 * 1024 ** 3 ))
  if [ "$devsize" -lt "$need" ]; then
    left=$(( (devsize - $(numfmt --from=iec "$APOLLO_EFI_SIZE")) / 1024 ** 3 - 4 ))
    [ "$left" -ge 16 ] || die "the drive is too small: it needs at least $(numfmt --to=iec $(( $(numfmt --from=iec "$APOLLO_EFI_SIZE") + 20 * 1024 ** 3 )))"
    sys_size="${left}G"
    yellow ":: a small drive — the system gets ${sys_size} instead of $APOLLO_SYSTEM_SIZE"
  fi

  mapfile -t old < <(partitions)
  release "$dev" "${old[@]}"
  blue "==> Partitioning $dev ..."
  for p in "${old[@]}"; do S wipefs -q -a "$p" || true; done
  S wipefs -q -a "$dev"
  S sgdisk --zap-all "$dev" > /dev/null
  S sgdisk \
    -n "1:0:+$APOLLO_EFI_SIZE" -t 1:EF00 -c "1:$APOLLO_EFI_LABEL" \
    -n "2:0:+$sys_size"        -t 2:8300 -c "2:$APOLLO_SYSTEM_LABEL" \
    -n 3:0:0                   -t 3:0700 -c "3:$APOLLO_DATA_LABEL" \
    "$dev" > /dev/null
  S partprobe "$dev" 2>/dev/null || S partx -u "$dev" 2>/dev/null || true
  S udevadm settle 2>/dev/null || true
  sleep 1
fi

efi=$(part "$APOLLO_EFI_LABEL"); sys=$(part "$APOLLO_SYSTEM_LABEL"); data=$(part "$APOLLO_DATA_LABEL")
[ -n "$efi" ] && [ -n "$sys" ] && [ -n "$data" ] || die "the partitions didn't appear (lsblk $dev)"

blue "==> Formatting the boot loader and system partitions ..."
release "$efi" "$sys"
S mkfs.vfat -F 32 -n "$APOLLO_EFI_FSLABEL" "$efi" > /dev/null
S mkfs.ext4 -F -q -L "$APOLLO_SYSTEM_FSLABEL" "$sys"
if [ "$mode" = new ]; then
  release "$data"
  S mkfs.exfat -L "$APOLLO_DATA_FSLABEL" "$data" > /dev/null
fi

# ── 5. install ───────────────────────────────────────────────────────────────
# The stick's / is RAM when it runs, so only /nix and /boot are real here; the
# rest of what nixos-install writes lands in a throwaway tmpfs.
root="$tmp/root"
mkdir -p "$root"
S mount -t tmpfs -o mode=755 none "$root"
S mkdir -p "$root/nix" "$root/boot"
S mount "$sys" "$root/nix"
S mount -o fmask=0077,dmask=0077 "$efi" "$root/boot"

blue "==> Installing onto the stick (a few minutes — it's copying the whole system) ..."
# canTouchEfiVariables is off in the stick's config, so this writes no boot
# entry into THIS machine's firmware; the stick boots from the fallback path.
S nixos-install --root "$root" --system "$system" --no-root-passwd --no-channel-copy

# ── 6. the drive part ────────────────────────────────────────────────────────
look="$tmp/look"
mkdir -p "$look"
S mount -t exfat -o "uid=$(id -u),gid=$(id -g)" "$data" "$look"
if [ "$mode" = new ]; then
  cat > "$look/README.txt" <<'README'
This is the Apollo stick's drive part: an ordinary drive for any computer.

Booted from the stick, it is ~/Stick, and the only place anything outlives a
reboot. What the stick keeps here:
  keys/       the tailnet key (and the age key backup) — keep the stick safe
  netcheck/   one folder per `netcheck` run: report.txt and the raw output
  captures/   `capture` recordings (.pcapng — open with Wireshark)

Rewriting the stick from Sisyphus (apollo-stick) never touches this part.
README
  if [ -n "$keys" ]; then
    cp -r "$keys" "$look/"
    green "==> keys/ put back on the drive part"
  fi
fi
[ -s "$look/keys/ts-authkey" ] || yellow ":: no tailnet key on it yet — with the stick plugged in, run: apollo-key"
S umount "$look"
sync

echo
green "==> Done. $dev is the Apollo stick ($mode)."
echo "   Boot it from the PC's one-time boot menu (often F8, F11 or F12)."
yellow "   Secure Boot must be off: the stick isn't signed."
