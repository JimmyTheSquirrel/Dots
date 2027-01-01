# Start kodi when the launch-script exits.
# Hardened restart: wait for moonlight-qt to fully exit and release DRM master
# before Kodi grabs the GPU again, otherwise Kodi's GBM backend fails to init
# ("failed to initialize Atomic/Legacy DRM") and comes up on a dead/dummy display,
# which looks like a hang on returning to the Kodi menu.
_moonlight_restart_kodi() {
  LOG=/storage/moonlight-exit.log
  echo "$(date -Iseconds) moonlight exited, waiting for DRM release" >>"$LOG"

  # Wait up to 10s for the moonlight-qt process to be gone.
  for i in $(seq 1 20); do
    pgrep moonlight-qt >/dev/null 2>&1 || break
    sleep 0.5
  done

  # Settle so the kernel reaps the DRM master fd before Kodi reopens card1.
  sleep 3

  echo "$(date -Iseconds) starting kodi (drm status: $(cat /sys/class/drm/card1-HDMI-A-1/status 2>/dev/null))" >>"$LOG"
  systemctl start kodi

  # Make sure it really came up. Kodi has come back every time but once, and
  # that once left the TV on a black screen with no way back but the plug.
  for i in $(seq 1 10); do
    systemctl is-active --quiet kodi && break
    sleep 1
  done
  if ! systemctl is-active --quiet kodi; then
    echo "$(date -Iseconds) kodi did NOT come up, trying once more" >>"$LOG"
    systemctl restart kodi
  fi
}

# ⚠️ EXIT alone is not enough. The companion stop.sh runs an explicit
# `systemctl stop kodi`, and an explicit stop defeats kodi.service's own
# `Restart=always` — so if this script is killed rather than allowed to
# finish, nothing else in the system will ever start Kodi again and the TV
# stays black. A plain `trap … EXIT` does not run when the shell is killed by
# a signal, which is the one way this has been seen to happen.
#
# Naming the signals as well covers every ending but SIGKILL, which no
# in-process handler can catch. `_moonlight_ran` keeps the restart to once
# when a signal and EXIT both fire.
_moonlight_ran=
_moonlight_restart_kodi_once() {
  [ -n "$_moonlight_ran" ] && return 0
  _moonlight_ran=1
  _moonlight_restart_kodi
}
trap _moonlight_restart_kodi_once EXIT HUP INT TERM
