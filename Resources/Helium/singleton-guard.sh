# Runs from Helium's wrapper, before the real binary. Exit 0 = go ahead and
# launch; any other status = the wrapper exits without launching.
#
# WHY THIS EXISTS (2026-12-03)
#
# Chromium keeps exactly one browser process per profile directory. The profile
# holds a cookie DB, a disk cache and prefs files that assume a single writer,
# so a second browser on the same directory corrupts them. You never normally
# see this, because launching the browser a second time does not start a
# browser: it hands the command line to the running one, which opens a new
# WINDOW, and then exits. Windows are unlimited; browser processes are not.
#
# That handoff runs over three symlinks in the profile:
#
#   SingletonLock   -> <hostname>-<pid of the running browser>
#   SingletonSocket -> /tmp/org.chromium.Chromium.XXXXXX/SingletonSocket
#   SingletonCookie -> <random>, which must equal the cookie in the socket dir
#
# Chromium checks those, connects, and hands over. If ANY of them is stale or
# mismatched, Chromium does not warn and does not refuse — it decides the lock
# is abandoned, takes it, and starts a SECOND browser on the live profile. That
# happened here on 2026-12-03: a browser from the previous day was still
# running and still listening on its socket, yet the morning's launch took the
# lock anyway. The result was two network services holding one Default/Cookies
# and one Cache between them, a Secure Preferences file truncated to a 95-byte
# stub, "Something went wrong when opening your profile", and searches that
# spun forever while the network itself was fine.
#
# So: before launching, re-point all three symlinks at the browser that is
# genuinely alive, which makes the handoff succeed and a new window appear. If
# no handoff is possible, refuse to launch rather than silently corrupt the
# profile — a missing window with a notification is recoverable, a shredded
# profile is not.
#
# Fails OPEN everywhere else. This sits in front of the user's browser, so any
# case it does not understand must end in a normal launch. It is built with
# bashOptions = ["pipefail"] (no errexit, no nounset) for that reason: an
# unexpected non-zero from some probe must not cost the user their browser.

profile="$HOME/.config/net.imput.helium"

warn() {
  printf 'helium-singleton-guard: %s\n' "$1" >&2
  if command -v notify-send > /dev/null 2>&1; then
    notify-send -a Helium -u critical "Helium is already running" "$1"
  fi
}

# A caller that named its own profile is deliberately asking for a separate
# browser and cannot collide with the default profile. Stand aside.
for arg in "$@"; do
  case "$arg" in
    --user-data-dir | --user-data-dir=*) exit 0 ;;
  esac
done

[ -d "$profile" ] || exit 0

# Browser MAIN processes on the default profile. Every process Chromium forks
# for itself (zygote, renderer, gpu-process, utility) carries --type=; the
# browser process is the only one without it. helium_crashpad_handler has a
# basename of its own and never matches */helium.
mains=()
for proc in /proc/[0-9]*; do
  exe=$(readlink "$proc/exe" 2> /dev/null)
  case "$exe" in
    */helium) ;;
    *) continue ;;
  esac
  # Chromium rewrites the argv of every process it forks to set the process
  # title, which replaces the NUL separators with spaces — so a renderer's
  # cmdline is ONE space-joined line while the browser's is still NUL-separated.
  # Match on a token boundary, never on a line anchor, or every child looks
  # like a browser.
  args=$(tr '\0' '\n' < "$proc/cmdline" 2> /dev/null)
  printf '%s\n' "$args" | grep -qE '(^|[[:space:]])--type=' && continue
  printf '%s\n' "$args" | grep -qE '(^|[[:space:]])--user-data-dir=' && continue
  mains+=("${proc#/proc/}")
done

case ${#mains[@]} in
  0) exit 0 ;; # nothing running — ordinary launch
  1) ;;        # one browser — repair its handoff below
  *)
    warn "Two Helium processes (${mains[*]}) are already sharing one profile. Close every Helium window, then open it again."
    exit 1
    ;;
esac

pid=${mains[0]}

# The socket the live browser is actually listening on, which is the only
# authority on where the handoff should go — the symlink in the profile is
# exactly the thing we are here to distrust.
socket=$(ss -lxp 2> /dev/null | awk -v want="pid=$pid," '
  index($0, want) && /SingletonSocket/ { print $5; exit }')

if [ -z "$socket" ]; then
  warn "Helium (PID $pid) is running but is not listening for new windows, so a second one would corrupt the profile. Close its window, then open Helium again."
  exit 1
fi

sockdir=${socket%/*}
cookie=$(readlink "$sockdir/SingletonCookie" 2> /dev/null)
host=$(cat /proc/sys/kernel/hostname 2> /dev/null)

relink() { # relink <target> <link>
  [ -n "$1" ] || return 0
  [ "$(readlink "$2" 2> /dev/null)" = "$1" ] && return 0
  ln -sfn "$1" "$2" 2> /dev/null
  return 0
}

relink "$host-$pid" "$profile/SingletonLock"
relink "$socket" "$profile/SingletonSocket"
relink "$cookie" "$profile/SingletonCookie"

exit 0
