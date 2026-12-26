# apollo-rescue — open the NixOS on this machine's disk from the Apollo stick.
# Packaged by Hosts/Apollo/system.nix, so it exists on the stick only.
#
#   apollo-rescue            find the system, mount it at /mnt, then ask
#   apollo-rescue shell      … and go straight to a shell inside it
#   apollo-rescue rebuild    … and rebuild it from ~/Dots, for its next boot
#   apollo-rescue close      unmount it
#
# It never formats anything. Installing onto an empty or wiped disk is
# apollo-deploy's job, from Sisyphus.
usage() {
  echo "Usage: apollo-rescue [shell|rebuild|close]"
  exit 2
}
want="${1:-ask}"
case "$want" in ask | shell | rebuild | close) ;; *) usage ;; esac

root=/mnt
bold() { printf '\033[1m%s\033[0m' "$1"; }

close_it() {
  if mountpoint -q "$root"; then
    sync
    sudo umount -R "$root"
    echo ":: $root unmounted. Safe to reboot."
  else
    echo ":: nothing is open"
  fi
}
if [[ "$want" == close ]]; then close_it; exit 0; fi

# newest_system ROOT — the system that machine last switched to, as a store
# path. Not simply profiles/system: Sisyphus builds into a profile of its own
# (system-profiles/sisyphus), and its `system` can be months old.
newest_system() {
  local dir="$1/nix/var/nix/profiles" link target best="" best_t=0 t
  for link in "$dir/system" "$dir"/system-profiles/*; do
    [[ -L "$link" && "$link" != *-link ]] || continue
    target=$(readlink "$link")                      # system-512-link
    [[ -L "${link%/*}/$target" ]] || continue
    t=$(stat -c %Y "${link%/*}/$target")
    if (( t > best_t )); then best_t=$t; best=$(readlink "${link%/*}/$target"); fi
  done
  [[ -n "$best" ]] && printf '%s\n' "$best"
}
# host_of STOREPATH — "Sisyphus" from …-nixos-system-Sisyphus-26.05…
host_of() { sed -E 's/.*-nixos-system-(.+)-[0-9]{2}\.[0-9]{2}.*/\1/' <<<"$1"; }

if mountpoint -q "$root"; then
  echo ":: $root is in use already: carrying on with what is there (apollo-rescue close to let go)"
else
  # ── find it ─────────────────────────────────────────────────────────────────
  # Every partition with a Linux filesystem, except the stick's own disk.
  self=$(lsblk -nro PKNAME "$(findmnt -nro SOURCE /nix | head -1)" 2>/dev/null | head -1 || true)
  probe=$(mktemp -d)
  parts=() names=()
  while read -r dev fs parent; do
    [[ -n "$self" && "$parent" == "$self" ]] && continue
    case "$fs" in ext4 | btrfs | xfs | f2fs) ;; *) continue ;; esac
    # noload: a disk that went down badly is looked at without replaying its log.
    opts=ro; [[ "$fs" == ext4 ]] && opts=ro,noload
    sudo mount -o "$opts" "$dev" "$probe" 2>/dev/null || continue
    if [[ -e "$probe/etc/NIXOS" ]] && sys=$(newest_system "$probe"); then
      parts+=("$dev"); names+=("$(host_of "$sys")")
    fi
    sudo umount "$probe"
  done < <(lsblk -lnpo NAME,FSTYPE,PKNAME | awk 'NF == 3 { sub(".*/", "", $3); print }')
  rmdir "$probe"

  if (( ${#parts[@]} == 0 )); then
    echo "❌ no NixOS system found on this machine's disks."
    echo "   lsblk -f shows what is there. An encrypted one has to be opened first:"
    echo "   sudo cryptsetup open /dev/<partition> rescue"
    exit 1
  fi
  pick=0
  if (( ${#parts[@]} > 1 )); then
    for i in "${!parts[@]}"; do printf '  %s  %s  %s\n' "$(( i + 1 ))" "$(bold "${names[i]}")" "${parts[i]}"; done
    read -r -p "Which one? " n
    if [[ ! "$n" =~ ^[0-9]+$ ]] || (( n < 1 || n > ${#parts[@]} )); then echo "aborted"; exit 1; fi
    pick=$(( n - 1 ))
  fi

  # ── mount it ────────────────────────────────────────────────────────────────
  sudo mkdir -p "$root"
  sudo mount "${parts[pick]}" "$root"
fi

sys=$(newest_system "$root") || { echo "❌ $root holds no NixOS system"; exit 1; }
host=$(host_of "$sys")

# Its other partitions, as its own fstab names them. Only those a rebuild needs:
# a media disk that is failing should not stop the system being fixed.
while read -r dev dir fs; do
  mountpoint -q "$root$dir" && continue
  sudo mkdir -p "$root$dir"
  sudo mount -t "$fs" "$dev" "$root$dir" || echo "⚠️  couldn't mount $dev on $dir"
done < <(sudo chroot "$root" "$sys/sw/bin/cat" "$sys/etc/fstab" 2>/dev/null \
  | awk '$2 ~ /^\/(boot|boot\/efi|efi|home|var)$/ { print $1, $2, $3 }' | sort -k2)

echo -e "\033[1;32m==> $host is open at $root\033[0m"

# ── what to do with it ────────────────────────────────────────────────────────
shell_in() {
  echo ":: a shell inside $host, as root. exit comes back here."
  sudo nixos-enter --root "$root" --system "$sys" || true
}

rebuild_it() {
  local dots="$HOME/Dots" attr
  if [[ ! -f "$dots/flake.nix" ]]; then
    echo "❌ no ~/Dots yet: it is cloned once the network is up (systemctl status apollo-dots)"
    return 1
  fi
  # rock-Sisyphus from "Sisyphus": the attribute is <user>-<Host>.
  attr=$(nix eval --json "$dots#nixosConfigurations" --apply builtins.attrNames \
    | jq -r --arg h "$host" '[ .[] | select((split("-") | .[1:] | join("-") | ascii_downcase) == ($h | ascii_downcase)) ] | first // empty')
  [[ -n "$attr" ]] || { echo "❌ ~/Dots has no machine called $host"; return 1; }
  echo ":: building $(bold "$attr") from ~/Dots onto its own disk, for its next boot."
  echo ":: its files are kept, and the version it has now stays in its boot menu."
  read -r -p "Continue? [y/N] " ok
  [[ "$ok" == [yY] ]] || { echo "aborted"; return 1; }
  sudo nixos-install --root "$root" --flake "$dots#$attr" --no-root-password --no-channel-copy
  echo -e "\033[1;32m==> Done. apollo-rescue close, then reboot without the stick.\033[0m"
}

case "$want" in
  shell) shell_in ;;
  rebuild) rebuild_it ;;
  ask)
    while :; do
      echo
      echo "  1  a shell inside $host"
      echo "  2  rebuild $host from ~/Dots"
      echo "  3  close it (unmount)"
      echo "  4  leave it open at $root"
      read -r -p "> " n || n=4
      case "$n" in
        1) shell_in ;;
        2) rebuild_it || true ;;
        3) close_it; break ;;
        4 | "" | q) break ;;
      esac
    done
    ;;
esac
