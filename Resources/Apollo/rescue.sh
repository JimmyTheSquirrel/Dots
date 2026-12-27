# rescue — fix a machine from this repo, booted from the stick. Packaged by
# Hosts/Apollo/system.nix; the machines it knows are /etc/apollo/hosts.json,
# generated there from each host's own fileSystems (so Sisyphus's disks by
# UUID and the disko hosts' by partlabel are both covered).
#
#   rescue              find a repo machine's disks in this PC, mount them at
#                       /mnt, show its generations, offer the fixes
#   rescue <Host>       the same, for that machine (Sisyphus, Elektra, Asgard)
#   rescue --mounted    use whatever is already mounted at /mnt: any NixOS,
#                       mounted by hand (its root at /mnt, its ESP at /mnt/boot)
#   rescue --unmount    unmount /mnt
#
# Every fix ends the way `system-rebuild … --boot` does: the machine's profile
# points at a working generation and its boot loader is reinstalled from it
# (NIXOS_INSTALL_BOOTLOADER=1 switch-to-configuration boot, inside nixos-enter
# — the same step nixos-install takes). Nothing is switched live: there is no
# live system to switch. Reboot without the stick afterwards.
#
# The night this exists for (2026-12-18/19): a cleanup (`nix-gc`, which runs
# `nix-collect-garbage -d`) deleted every older generation while the current
# one was broken, and the boot menu still listed the deleted ones — every
# entry failed and GRUB's own prompt was all that was left. Here, "gone"
# against a generation means exactly that.
R=/mnt
HOSTS=/etc/apollo/hosts.json

c()    { printf '\033[%sm%s\033[0m' "$1" "$2"; }
say()  { printf '  %s\n' "$*"; }
ok()   { printf '  %s %s\n' "$(c "1;32" "✔")" "$*"; }
warn() { printf '  %s %s\n' "$(c "1;33" "!")" "$*"; }
die()  { printf '  %s %s\n' "$(c "1;31" "✘")" "$*" >&2; exit 1; }
ask()  { local a; read -r -p "  $1 " a; printf '%s' "$a"; }

# ── which machine ─────────────────────────────────────────────────────────────

# attr<TAB>host<TAB>root-device, one line per machine in the repo.
machines() {
  jq -r '.[] | [.attr, .host, (.mounts[] | select(.mountPoint == "/") | .device)] | @tsv' "$HOSTS"
}

pick() {
  local want="${1:-}" line found=()
  while IFS= read -r line; do
    local attr host dev
    IFS=$'\t' read -r attr host dev <<<"$line"
    if [ -n "$want" ]; then
      [ "${host,,}" = "${want,,}" ] && found+=("$line")
    elif [ -e "$dev" ]; then
      found+=("$line")
    fi
  done < <(machines)

  if [ ${#found[@]} -eq 0 ]; then
    if [ -n "$want" ]; then
      die "no machine called '$want' in the dots ($(machines | cut -f2 | paste -sd' '))"
    fi
    {
      say "No machine from the dots has its disk in this PC."
      say "These are the disks here:"
      echo
      lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTLABEL,MOUNTPOINTS | sed 's/^/    /'
      echo
      say "Another NixOS? Mount its root at /mnt and its boot partition at /mnt/boot,"
      say "then: rescue --mounted [Host]"
    } >&2
    exit 1
  fi
  if [ ${#found[@]} -eq 1 ]; then
    printf '%s' "${found[0]}"
    return
  fi
  say "More than one machine's disk is here:" >&2
  local i=1
  for line in "${found[@]}"; do
    printf '    %d) %s\n' "$i" "$(cut -f2 <<<"$line")" >&2
    i=$((i + 1))
  done
  local n
  n=$(ask "which one?")
  [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -ge 1 ] && [ "$n" -le ${#found[@]} ] || die "nothing picked"
  printf '%s' "${found[$((n - 1))]}"
}

# ── mounting ──────────────────────────────────────────────────────────────────

mount_machine() {
  local attr="$1" mp dev fstype opts target
  # "/" first, then the rest by depth, so /mnt/boot lands on the real root.
  while IFS=$'\t' read -r mp dev fstype opts; do
    target="$R${mp%/}"
    [ "$mp" = "/" ] && target="$R"
    if mountpoint -q "$target"; then
      ok "$mp already mounted"
      continue
    fi
    if [ ! -e "$dev" ]; then
      [ "$mp" = "/" ] && die "its root ($dev) isn't here"
      warn "$mp: $dev isn't here — carrying on without it"
      continue
    fi
    sudo mkdir -p "$target"
    # x-systemd.* and friends are for systemd, not mount(8).
    opts=$(tr ',' '\n' <<<"$opts" | grep -vE '^(x-|nofail$|noauto$|$)' | paste -sd, || true)
    local mopts=()
    [ -n "$opts" ] && mopts=(-o "$opts")
    if sudo mount -t "$fstype" "${mopts[@]}" "$dev" "$target"; then
      ok "$mp  ←  $dev"
    else
      [ "$mp" = "/" ] && die "couldn't mount its root. Is the filesystem damaged? Try: sudo fsck -f $dev"
      warn "couldn't mount $mp — carrying on without it"
    fi
  done < <(jq -r --arg a "$attr" '.[] | select(.attr == $a) | .mounts
             | sort_by(.mountPoint | length)[]
             | [.mountPoint, .device, .fsType, (.options | join(","))] | @tsv' "$HOSTS")
}

# ── generations ───────────────────────────────────────────────────────────────

# The profile's directory and name inside the machine, e.g.
# /nix/var/nix/profiles/system-profiles + sisyphus.
PROFILE=""
set_profile() {
  local want="$1"
  if [ -L "$R/nix/var/nix/profiles/$want" ]; then
    PROFILE="/nix/var/nix/profiles/$want"
  elif [ -L "$R/nix/var/nix/profiles/system" ]; then
    warn "no $want profile here — using the default one"
    PROFILE="/nix/var/nix/profiles/system"
  else
    die "no NixOS profile under $R/nix/var/nix/profiles — is this the right disk?"
  fi
}

# One line per generation, newest first: N<TAB>date<TAB>store path<TAB>state
generations() {
  local d n link store state
  d="$R$(dirname "$PROFILE")"
  for link in "$d/$(basename "$PROFILE")"-*-link; do
    [ -L "$link" ] || continue
    n=${link##*/}; n=${n%-link}; n=${n##*-}
    store=$(readlink "$link")
    state=ok
    [ -e "$R$store" ] || state=gone
    # stat without -L reads the link itself: its target is a store path, and
    # resolved from here it would be the stick's /nix/store, not the machine's.
    printf '%s\t%s\t%s\t%s\n' "$n" "$(date -d "@$(stat -c %Y "$link")" '+%a %d %b %H:%M')" "$store" "$state"
  done | sort -rn
}

# The store path the profile points at now, as the machine sees it. Not
# readlink -f: the links are absolute store paths, and from the stick they
# would resolve against the stick's own /nix/store.
gen_store() {
  readlink "$R$(dirname "$PROFILE")/$(readlink "$R$PROFILE")"
}

current_gen() {
  local l
  l=$(readlink "$R$PROFILE")
  l=${l%-link}
  printf '%s' "${l##*-}"
}

show_generations() {
  local cur n date store state name
  cur=$(current_gen)
  echo
  say "$(c 1 "Generations") of $(basename "$PROFILE") (newest first):"
  while IFS=$'\t' read -r n date store state; do
    name=${store#/nix/store/*-nixos-system-}
    local mark="  "
    [ "$n" = "$cur" ] && mark=$(c "1;36" "▶ ")
    if [ "$state" = gone ]; then
      printf '    %s%4s  %s  %s\n' "$mark" "$n" "$date" "$(c "1;31" "gone — garbage-collected, can't boot")"
    else
      printf '    %s%4s  %s  %s\n' "$mark" "$n" "$date" "$name"
    fi
  done < <(generations)
  echo
}

# ── the fixes ─────────────────────────────────────────────────────────────────

# nixos-enter borrows bash and /etc from one of the machine's systems. Its
# default is the `system` profile, which on Sisyphus is stale and after a
# cleanup may be gone; ENTER is a generation that is still in the store.
ENTER=""
set_enter() {
  local n store state
  if [ -e "$R$(gen_store)/sw/bin/bash" ]; then
    ENTER="$PROFILE"
    return
  fi
  while IFS=$'\t' read -r n _ store state; do
    if [ "$state" = ok ] && [ -e "$R$store/sw/bin/bash" ]; then
      ENTER="$store"
      return
    fi
  done < <(generations)
  die "no generation of $(basename "$PROFILE") is left in the store — only a rebuild can help (3)"
}

inside() { sudo nixos-enter --root "$R" --system "$ENTER" -c "$1"; }

install_boot() {
  echo
  say "Reinstalling the boot loader from $(c 1 "$1")…"
  inside "NIXOS_INSTALL_BOOTLOADER=1 $1/bin/switch-to-configuration boot" \
    || die "the boot loader didn't install — the output above says why"
  echo
  ok "Done. Reboot without the stick (or pick the machine in the PC's boot menu)."
  say "From there, system-rebuild carries on as normal."
}

fix_menu() {
  local cur store
  cur=$(current_gen)
  store=$(gen_store)
  if [ ! -e "$R$store/bin/switch-to-configuration" ]; then
    die "generation $cur is gone from the store — roll back to one that isn't (2)"
  fi
  install_boot "$PROFILE"
}

roll_back() {
  local n line store state
  n=$(ask "which generation? (a number from the list)")
  line=$(generations | awk -F'\t' -v n="$n" '$1 == n')
  [ -n "$line" ] || die "no generation $n"
  IFS=$'\t' read -r _ _ store state <<<"$line"
  [ "$state" = ok ] || die "generation $n is gone from the store — pick one that isn't marked gone"
  inside "nix-env -p $PROFILE --switch-generation $n" || die "couldn't switch the profile to $n"
  ok "generation $n is the default now"
  install_boot "$PROFILE"
}

rebuild() {
  local attr="$1" user="$2" src="" tmp out
  local theirs="$R/home/$user/Dots" ours="$HOME/Dots"
  if [ -f "$theirs/flake.nix" ] && [ -f "$ours/flake.nix" ]; then
    say "Build from:"
    say "  1) the machine's own ~/Dots — its last commit $(sudo git -c safe.directory='*' -C "$theirs" log -1 --format='%cr' 2>/dev/null), uncommitted changes included"
    say "  2) the stick's ~/Dots — $(git -C "$ours" log -1 --format='%s (%cr)' 2>/dev/null)"
    case "$(ask "1 or 2?")" in
      1) src="$theirs" ;;
      2) src="$ours" ;;
      *) die "nothing picked" ;;
    esac
  elif [ -f "$theirs/flake.nix" ]; then src="$theirs"
  elif [ -f "$ours/flake.nix" ]; then src="$ours"
  else die "no ~/Dots on the machine or on the stick (dots sync)"
  fi

  # The tracked files only — what the flake sees through git — copied as root
  # into RAM: Nix refuses a git repo owned by another user ("repository path
  # … is not owned by current user"), and this one is the machine's rock, not
  # necessarily the stick's.
  tmp=$(mktemp -d /tmp/rescue-dots.XXXXXX)
  sudo git -c safe.directory='*' -C "$src" ls-files -z \
    | sudo tar -C "$src" --null --ignore-failed-read -T - -cf - \
    | sudo tar -C "$tmp" -xf -

  echo
  say "Building $(c 1 "$attr") from $src into the machine's own store."
  say "Most of it downloads; it needs the network. This can take a while."
  echo
  # --eval-store auto: evaluate (and fetch the flake's inputs) in the stick's
  # store; only the build lands on the machine's disk. "auto?trusted=1": what
  # the stick already has is copied rather than downloaded — nixos-install's
  # own trick.
  out=$(sudo nix build --store "$R" --eval-store auto \
          --extra-substituters "auto?trusted=1" \
          "path:$tmp#nixosConfigurations.$attr.config.system.build.toplevel" \
          --no-link --print-out-paths) || die "the build failed — the output above says why"
  sudo rm -rf "$tmp"
  ok "built $out"
  inside "nix-env -p $PROFILE --set $out" || die "couldn't point the profile at it"
  install_boot "$PROFILE"
}

# ── main ──────────────────────────────────────────────────────────────────────

case "${1:-}" in
  --unmount)
    sudo umount -R "$R" && ok "unmounted $R"
    exit 0 ;;
  -h|--help)
    cat <<'USAGE'
rescue              find a machine from the dots in this PC, mount it at /mnt, fix it
rescue <Host>       the same, for that machine (Sisyphus, Elektra, Asgard)
rescue --mounted [Host]
                    use what is already mounted at /mnt (root at /mnt, ESP at /mnt/boot)
rescue --unmount    unmount /mnt
USAGE
    exit 0 ;;
esac

attr="" host="" user="" profile="system"
if [ "${1:-}" = "--mounted" ]; then
  mountpoint -q "$R" || die "nothing is mounted at $R"
  host="the machine at $R"
  user=root
  # Naming it (one of ours) makes the rebuild possible too.
  if [ -n "${2:-}" ]; then
    line=$(machines | awk -F'\t' -v h="${2,,}" 'tolower($2) == h' | head -1)
    [ -n "$line" ] || die "no machine called '$2' in the dots"
    attr=$(cut -f1 <<<"$line"); host=$(cut -f2 <<<"$line")
    profile=$(jq -r --arg a "$attr" '.[] | select(.attr == $a) | .profile' "$HOSTS")
    user=${attr%%-*}
  fi
else
  line=$(pick "${1:-}") || exit 1
  IFS=$'\t' read -r attr host _ <<<"$line"
  user=${attr%%-*}
  profile=$(jq -r --arg a "$attr" '.[] | select(.attr == $a) | .profile' "$HOSTS")
  echo
  say "$(c "1;36" "$host") — mounting its disks at $R"
  mount_machine "$attr"
fi

set_profile "$profile"
set_enter

# How the disk itself is doing — a dying drive changes which fix makes sense.
rootdev=$(findmnt -no SOURCE "$R" || true)
disk=$(lsblk -no PKNAME "$rootdev" 2>/dev/null | head -1 || true)
if [ -n "$disk" ]; then
  health=$(sudo smartctl -H "/dev/$disk" 2>/dev/null | grep -E 'overall-health|SMART Health Status' | sed 's/.*: *//' || true)
  [ -n "$health" ] && say "disk /dev/$disk health: $health"
fi

while true; do
  show_generations
  say "1) Fix the boot menu — reinstall it from the generation it's on now"
  say "2) Roll back — make an older generation the default, then reinstall the boot menu"
  if [ -n "$attr" ]; then
    say "3) Rebuild from the dots — build $attr fresh and make it the default"
  fi
  say "4) A shell inside $host (as root; su - $user for the user)"
  say "5) Unmount and leave"
  say "q) Leave it mounted at $R"
  echo
  case "$(ask "?")" in
    1) fix_menu; break ;;
    2) roll_back; break ;;
    3) [ -n "$attr" ] && { rebuild "$attr" "$user"; break; } ;;
    4) sudo nixos-enter --root "$R" --system "$ENTER" || true ;;
    5) sudo umount -R "$R" && ok "unmounted"; exit 0 ;;
    q|Q) say "still mounted at $R — rescue --unmount when you're done"; exit 0 ;;
  esac
done
echo
say "Still mounted at $R. rescue --unmount, then reboot."
