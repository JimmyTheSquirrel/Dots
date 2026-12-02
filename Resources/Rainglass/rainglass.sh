# rainglass: rain on the glass, over the wallpaper. See Claude/rainglass.md.
#
# The program itself is Quickshell running Resources/Rainglass/shell.qml, as
# rainglass.service (started on demand, never at login). This script starts the
# service or talks to it over Quickshell IPC. @shell@ is the store directory with
# shell.qml in it, filled in by Modules/Desktop/rainglass.nix, which also wraps
# this with writeShellApplication (`set -euo pipefail`, qs/systemctl on PATH).

shell=@shell@
unit=rainglass.service

usage() {
  cat <<'USAGE'
rainglass [toggle]        start the rain, or let the glass dry off (Mod+Shift+R)
rainglass on | off
rainglass preset NAME     drizzle, rain, downpour or storm (starts it if needed)
rainglass set KEY VALUE   rain, fog, dropSize, speed, wind, outside, gloom (numbers)
                          or lightning (on/off), until it next stops
rainglass flash           a lightning flash now
rainglass reload          re-read the wallpaper and come back on top
rainglass status
USAGE
}

running() { systemctl --user is-active --quiet "$unit"; }
ipc() { qs --path "$shell" ipc call rainglass "$@"; }
start() { systemctl --user start "$unit"; }

# Just after a start, the IPC socket takes a moment to appear.
ipc_ready() {
  local _
  for _ in $(seq 1 50); do
    ipc status >/dev/null 2>&1 && return 0
    sleep 0.1
  done
  echo "rainglass: running but not answering; see journalctl --user -u $unit" >&2
  return 1
}

need_running() {
  running || { echo "rainglass: not running (rainglass on)" >&2; exit 1; }
}

cmd=${1:-toggle}
[[ $# -gt 0 ]] && shift

case $cmd in
  toggle)
    if running; then ipc toggle 2>/dev/null || { ipc_ready && ipc toggle; }; else start; fi ;;
  on|start)
    if running; then ipc start 2>/dev/null || { ipc_ready && ipc start; }; else start; fi ;;
  off|stop)
    if running; then ipc stop 2>/dev/null || { ipc_ready && ipc stop; }; fi ;;
  preset)
    [[ $# -eq 1 ]] || { usage >&2; exit 2; }
    running || start
    ipc_ready && ipc preset "$1" ;;
  set)
    [[ $# -eq 2 ]] || { usage >&2; exit 2; }
    need_running
    ipc set "$1" "$2" ;;
  flash|reload)
    need_running
    ipc "$cmd" ;;
  status)
    if running; then ipc status; else echo '{"raining": false, "running": false}'; fi ;;
  help|-h|--help)
    usage ;;
  *)
    usage >&2
    exit 2 ;;
esac
