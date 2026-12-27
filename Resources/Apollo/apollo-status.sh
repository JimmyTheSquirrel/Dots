# apollo-status — the page printed at every login on the stick (console and
# ssh). Packaged by Hosts/Apollo/system.nix.
#
# Answers, without typing anything: is it on the tailnet, which network is it
# on, is the drive part there to save to, where ~/Dots came from, whose disks
# are in this PC — and what to type next. Plain ANSI only: it runs on a bare
# Linux console.
#
# Best effort throughout: a login must never fail because a line couldn't be
# worked out.
set +e

c() { printf '\033[%sm%s\033[0m' "$1" "$2"; }
row() { printf '   %-9s ' "$1"; }

echo
c "1;36" "  ╭───────────────────────────────────────────────────────────╮"; echo
c "1;36" "  │  APOLLO — rescue + deploy stick                           │"; echo
c "1;36" "  ╰───────────────────────────────────────────────────────────╯"; echo
echo

# ── tailnet ──
state=$(tailscale status --json 2>/dev/null | jq -r '.BackendState' 2>/dev/null)
ip=$(tailscale ip -4 2>/dev/null | head -1)
row tailnet
if [ "$state" = "Running" ] && [ -n "$ip" ]; then
  c "1;32" "connected"; printf "  %s  (as '%s')  " "$ip" "$(hostname)"
  printf "from Sisyphus: "; c "1;33" "apollo-connect"; echo
elif [ "$(systemctl is-active apollo-tailscale-up 2>/dev/null)" = "activating" ] \
     || systemctl list-jobs --no-legend apollo-tailscale-up.service 2>/dev/null | grep -q .; then
  # The console logs in the moment it can, usually before the join is done
  # (or even started: it waits for the network). A queued job is "inactive".
  c "1;33" "joining"; echo " — type apollo-status again in a moment"
else
  c "1;31" "not connected"; printf "  (%s)\n" "${state:-Unknown}"
  echo "             why: journalctl -u apollo-tailscale-up | tail"
  echo "             fix: 'apollo-key' on Sisyphus with the stick plugged in, or: sudo tailscale up"
fi

# ── this network ──
row network
read -r iface gw < <(ip -4 route show default 2>/dev/null | awk '{print $5, $3; exit}')
if [ -n "$iface" ]; then
  addr=$(ip -4 -o addr show dev "$iface" 2>/dev/null | awk '{print $4; exit}')
  printf "%s  %s  router %s\n" "$iface" "$addr" "$gw"
else
  c "1;33" "none"; echo "  — plug in a cable, or: nmtui (Wi-Fi)"
fi

# ── the drive part ──
row stick
if mountpoint -q /stick; then
  read -r size avail < <(df -h --output=size,avail /stick 2>/dev/null | tail -1)
  printf "~/Stick  %s free of %s — what you save there stays; everything else goes at reboot\n" "$avail" "$size"
else
  c "1;33" "drive part not mounted"; echo " — anything saved now is gone at reboot"
fi

# ── ~/Dots ──
row "~/Dots"
if [ -d "$HOME/Dots/.git" ]; then
  branch=$(git -C "$HOME/Dots" branch --show-current 2>/dev/null)
  rev=$(git -C "$HOME/Dots" log -1 --format='%h, %cr' 2>/dev/null)
  if [ "$branch" = "snapshot" ]; then
    printf "the copy baked into the stick (%s) — " "$(jq -r '.rev[0:7]' /etc/apollo/dots.json 2>/dev/null)"
    c "1;33" "dots sync"; echo " for GitHub's"
  else
    printf "a clone of GitHub (%s, %s)\n" "$branch" "$rev"
  fi
else
  echo "not laid down yet (systemctl status apollo-dots)"
fi
echo

# ── this PC ──
stickdisk=$(lsblk -no PKNAME /dev/disk/by-partlabel/apollo-system 2>/dev/null | head -1)
echo "   disks"
lsblk -dno NAME,SIZE,TRAN,MODEL 2>/dev/null | while read -r name size rest; do
  mark=""
  [ "$name" = "$stickdisk" ] && mark="  ← this stick"
  printf '     %-9s %8s  %s%s\n' "$name" "$size" "$rest" "$mark"
done
# A machine from the dots whose disks are here: the first thing to say.
jq -r '.[] | [.host, (.mounts[] | select(.mountPoint == "/") | .device)] | @tsv' \
  /etc/apollo/hosts.json 2>/dev/null | while IFS=$'\t' read -r host dev; do
  if [ -e "$dev" ]; then
    printf "     "; c "1;32" "$host's disk is in this PC"; printf " — "; c "1;33" "rescue $host"; echo
  fi
done
gpu=$(lspci 2>/dev/null | grep -iE 'vga|3d controller' | sed 's/^[^ ]* //' | head -2)
[ -n "$gpu" ] && printf '%s\n' "$gpu" | sed 's/^/   gpu       /'
printf "   ram       %s\n" "$(awk '/MemTotal/ {printf "%.1f GB", $2/1048576}' /proc/meminfo)"
echo

# ── what to type ──
cmd() { printf '   '; c "1;33" "$(printf '%-9s' "$1")"; printf ' %s\n' "$2"; }
cmd rescue   "fix a machine from the dots: its boot menu, a rollback, a rebuild"
cmd netcheck "survey this network (devices, Sonos, router, speed) → ~/Stick/netcheck"
cmd capture  "record this network's traffic → ~/Stick/captures"
cmd dots     "where ~/Dots came from; dots sync for GitHub's"
cmd desktop  "the niri desktop (Helium, kitty)"
echo "             gh auth login · claude · nmtui — logins last until the next reboot"
echo
