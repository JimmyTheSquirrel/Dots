# system-rebuild — the control panel for this repo: rebuild the machine you're
# on, deploy to the others over the tailnet, look after the repo and the store,
# and drive the Apollo USB. Packaged by Modules/Shell/deploy-tools.nix, which
# prepends lib/ui.sh (the look, panels and the menu engine) and runs it all
# through writeShellApplication: errexit/nounset/pipefail on, shellcheck at
# build time.
#
#   system-rebuild                                    the full-screen app (below)
#   system-rebuild --classic                          these inline menus instead
#   system-rebuild help                               every menu item, explained
#   system-rebuild USER SYSTEM [--boot|--build] [--target HOST]
#
# The menus are a full-screen app now — Resources/Rebuild (Python + Textual),
# installed as system-rebuild-tui: animated, the build drawn live, sudo and
# ssh prompts as pop-up boxes. With no arguments, in a terminal, this script
# hands off to it. Everything else stays here: the command line, `help`, and
# the inline menus below as --classic (the fallback if the app ever breaks).
# ⚠ The app keeps its own copy of the host table and the rebuild pipeline
# (rebuild/hosts.py, rebuild/jobs.py): a change to either belongs in both.
#
# WHERE IT RUNS DECIDES WHAT "LOCAL" MEANS. The machine is matched by hostname
# (DOTS_HOST overrides it). On Sisyphus, `system-rebuild kitkat Elektra` pushes
# to her machine over the tailnet; on Elektra itself the very same command
# rebuilds Elektra in place. No flag to remember, no "can't reach elektra"
# when you're sitting at it.
#
# Every rebuild — menu or CLI, local or remote — is the same three steps:
#   1. build  nom build <flake>#nixosConfigurations.<user>-<Host>.config.system.build.toplevel
#   2. diff   dix <what is running> <what was built>
#   3. apply  nixos-rebuild <switch|boot> --no-reexec --store-path <built path>
#             (-p <profile> for a named one; --target-host for another machine)
# Building first and handing nixos-rebuild the finished store path (supported
# since nixos-rebuild-ng) evaluates the flake once, gives the build nom's live
# tree, and keeps all of nixos-rebuild's own activation logic: profiles, the
# systemd-run wrapper that survives a dropped SSH session, and copying the
# closure to a remote host.
#
# The flake is ~/Dots (DOTS_DIR overrides it). A machine with no checkout —
# Elektra, usually — builds github:JimmyTheSquirrel/Dots (main) instead, and
# the jobs that need a working tree (git sync, update inputs) step aside.
#
# The UI is inline: it draws in the normal scrollback and never takes over the
# screen, so what happened stays readable after it exits.
#
# ── Adding to the menus ───────────────────────────────────────────────────────
# Each menu is one function (menu_main, menu_rebuild, menu_remote, …). It lists
# its rows — `ui_item KEY ICON LABEL DESC META [COLOUR]` — shows them with
# `ui_menu ACCENT CRUMB…`, and dispatches on $UI_CHOICE in a case. A new job is
# one ui_item line plus one case arm calling `job <function> [args]`; a new
# section is a menu_* function plus its row in menu_main. The engine — keys,
# drawing, breadcrumbs — is lib/ui.sh. A new machine is one line in host_info.
# A new job also gets a line on its section's help page (help_* under Help):
# that page is what `?` shows from the menu, and what `system-rebuild help`
# prints.

# ── Machines ──────────────────────────────────────────────────────────────────
HOSTS=(Sisyphus Elektra Asgard Apollo)

# host_info NAME — sets, for that machine:
#   H_USER     flake user (the attr is H_USER-NAME) and its ssh login
#   H_SSH      tailnet name, or "-" for none
#   H_PROFILE  "system", or a named profile (-p). Sisyphus keeps its own, one
#              entry among GRUB's System Select (Claude/architecture.md)
#   H_MODE     push     deployed from whichever machine runs this
#              stick    a USB stick: built, never activated from here
#   H_ROLE, H_ICON — how the menus show it
host_info() {
  case "$1" in
    Sisyphus) H_USER=rock   H_SSH=sisyphus H_PROFILE=sisyphus H_MODE=push    H_ROLE="rock's desktop" H_ICON=$'' ;;
    Elektra)  H_USER=kitkat H_SSH=elektra  H_PROFILE=system   H_MODE=push    H_ROLE="her machine"    H_ICON=$'' ;;
    Asgard)   H_USER=rock   H_SSH=asgard   H_PROFILE=system   H_MODE=push    H_ROLE="media server"   H_ICON=$'' ;;
    Apollo)   H_USER=rock   H_SSH=-        H_PROFILE=-        H_MODE=stick   H_ROLE="rescue stick"   H_ICON=$'' ;;
    *) return 1 ;;
  esac
}

# The machine this is running on, if it is one of ours.
THIS_HOST=""
_me=${DOTS_HOST:-$(uname -n)}
for _h in "${HOSTS[@]}"; do
  if [[ "${_h,,}" == "${_me,,}" ]]; then THIS_HOST=$_h; fi
done
unset _h _me

# ── The books mirror ──────────────────────────────────────────────────────────
# A second copy of Asgard's ebook library on Sisyphus, so books can be dragged
# onto a Kindle without the server being involved. Asgard is always the source
# of truth — Shelfarr and Audiobookshelf write there — so this only ever pulls.
#
# ⭐ The copy here is FLAT: every book lands directly in ~/Server/Books as a
# single file, no author/title folders. Audiobookshelf needs that nesting;
# dragging a series onto an e-reader does not, and opening two folders per book
# was the whole complaint. The filenames already read "Author - Title.epub", so
# flattening loses nothing.
#
# It is a true mirror: new books are added, changed ones replaced, and anything
# here that is no longer in the library is removed. Nothing is duplicated.
#
# ⚠ Because it deletes, it ALWAYS shows a dry-run plan and asks first — and it
# refuses outright if the source reports zero files, which means /data/media
# failed to mount rather than that the library is empty.
#
# ⚠ Also kept in Resources/Rebuild/rebuild/hosts.py (BOOKS_*) for the app half.
BOOKS_HOST="Asgard"
BOOKS_SRC="/data/media/books/"
BOOKS_DST="$HOME/Server/Books/"

# ⭐ --no-relative is what FLATTENS. --files-from normally implies --relative,
# which would faithfully recreate "Author/Title/book.epub" at the destination;
# --no-relative writes each file under its basename alone.
# -t is load-bearing: rsync skips on mtime+size, so without it every book
# re-copies on every run. No -a and no -p — Asgard's book files are owned by
# the `media` group and some of those dirs are 0777 (see server-info.md), so
# --chmod normalises them for a home directory instead, and leaving out -p
# means permissions are never compared and never show up as a false "changed".
# No --delete either: with --files-from rsync only knows about the files it was
# told to fetch, so removals are worked out explicitly in sync_books().
BOOKS_RSYNC=(-t --no-relative "--chmod=Du=rwx,Dgo=rx,Fu=rw,Fgo=r")

# ── Where the flake is ────────────────────────────────────────────────────────
DOTS_FLAKE="github:JimmyTheSquirrel/Dots"
DOTS_URL="https://github.com/JimmyTheSquirrel/Dots"
DOTS="" FLAKE="" FLAKE_LABEL=""
find_repo() {
  local tilde='~'
  DOTS="${DOTS_DIR:-$HOME/Dots}"
  if [[ -f "$DOTS/flake.nix" ]]; then
    cd "$DOTS"
    FLAKE="."
    FLAKE_LABEL=$DOTS
    [[ "$DOTS" == "$HOME"/* ]] && FLAKE_LABEL="$tilde/${DOTS#"$HOME"/}"
  else
    DOTS="" FLAKE="$DOTS_FLAKE" FLAKE_LABEL="$DOTS_FLAKE"
  fi
  return 0
}
find_repo

# ── Icons (Nerd Font, Font Awesome range) ─────────────────────────────────────
I_REBUILD=$'' I_REMOTE=$'' I_UTILS=$'' I_APOLLO=$''
I_SWITCH=$'' I_BOOT=$'' I_BUILD=$'' I_OTHER=$''
I_SSH=$''
I_GIT=$'' I_UPDATE=$'' I_GC=$'' I_CHECK=$'' I_CLONE=$'' I_RESET=$''
I_DEPLOY=$'' I_ISO=$'' I_KEY=$'' I_DRY=$'' I_VM=$'' I_WARN=$''
I_HELP=$'' I_KEYS=$'' I_HOSTS=$'' I_TERM=$'' I_BOOK=$''

# ── Tailnet ───────────────────────────────────────────────────────────────────
TS_JSON=""
ts_load() { TS_JSON=$(timeout 3 tailscale status --json 2>/dev/null || true); }

# ts_peer PREFIX → "state<TAB>ip<TAB>path<TAB>lastSeen" for the best-matching
# peer whose HostName starts with PREFIX (online ones win, so "apollo" finds
# whichever stick is booted). state is online / offline / missing / unknown.
ts_peer() {
  if [[ -z "$TS_JSON" ]]; then printf 'unknown\t-\t-\t-\n'; return; fi
  jq -r --arg n "$1" '
    [ .Peer[]? | select((.HostName // "" | ascii_downcase) | startswith($n)) ]
    | sort_by(.Online | not) | first
    | if . == null then "missing\t-\t-\t-" else
        [ (if .Online then "online" else "offline" end),
          (.TailscaleIPs[0] // "-"),
          (if (.CurAddr // "") != "" then "direct"
           elif (.Relay // "") != "" then "relay " + .Relay else "idle" end),
          (.LastSeen // "-") ] | @tsv
      end' <<<"$TS_JSON"
}
# peer NAME — P_STATE P_IP P_PATH P_SEEN for one of HOSTS.
peer() { IFS=$'\t' read -r P_STATE P_IP P_PATH P_SEEN <<<"$(ts_peer "${1,,}")"; }

seen_ago() {
  local e
  [[ "$1" == "-" || "$1" == 0001-* ]] && { printf 'never seen'; return; }
  e=$(date -d "$1" +%s 2>/dev/null) || { printf 'unknown'; return; }
  printf 'seen %s' "$(ui_ago "$e")"
}

dot() {
  case "$1" in
    online)  ui_c "$UI_GREEN" "●" ;;
    offline) ui_c "$UI_RED" "○" ;;
    *)       ui_c "$UI_DIM" "◌" ;;
  esac
}
# peer_status — the current peer as one coloured phrase.
peer_status() {
  case "$P_STATE" in
    online)  printf '%s %s' "$(ui_c "$UI_GREEN" "● online")" "$(ui_dim "· $P_PATH · $P_IP")" ;;
    offline) printf '%s %s' "$(ui_c "$UI_RED" "○ offline")" "$(ui_dim "· $(seen_ago "$P_SEEN")")" ;;
    missing) ui_dim "◌ not on the tailnet" ;;
    *)       ui_dim "◌ tailscale unavailable" ;;
  esac
}

# ── Generations ───────────────────────────────────────────────────────────────
profile_link() {
  if [[ "$1" == system ]]; then echo /nix/var/nix/profiles/system
  else echo "/nix/var/nix/profiles/system-profiles/$1"; fi
}
# gen_info PROFILE — G_NUM, G_WHEN (epoch it was made) for this machine's profile.
gen_info() {
  local p link
  G_NUM="" G_WHEN=""
  p=$(profile_link "$1")
  link=$(readlink "$p" 2>/dev/null) || return 0
  G_NUM=${link%-link}; G_NUM=${G_NUM##*-}
  G_WHEN=$(stat -c %Y "${p%/*}/$link" 2>/dev/null || true)   # the link's own mtime
  return 0
}

uptime_text() {
  local s=${1%.*}
  if (( s >= 86400 )); then printf '%dd %dh' $(( s / 86400 )) $(( s % 86400 / 3600 ))
  else printf '%dh %02dm' $(( s / 3600 )) $(( s % 3600 / 60 )); fi
}

# ── Home screen ───────────────────────────────────────────────────────────────
repo_line() {
  if [[ -z "$DOTS" ]]; then
    printf '%s %s' "$(ui_c "$UI_YELLOW" "$DOTS_FLAKE")" "$(ui_dim "· no checkout here")"
    return
  fi
  local branch dirty counts ahead=0 behind=0 lockage
  branch=$(git branch --show-current 2>/dev/null || echo "?")
  ui_fit_v "$branch" 22; branch=$UI_FIT
  dirty=$(git status --porcelain 2>/dev/null | wc -l)
  if counts=$(git rev-list --left-right --count "@{u}...HEAD" 2>/dev/null); then
    read -r behind ahead <<<"$counts"
  fi
  lockage=$(jq -r '.nodes[.nodes.root.inputs.nixpkgs].locked.lastModified // 0' flake.lock 2>/dev/null || echo 0)
  printf '%s  %s  %s  %s' "$(ui_c "$UI_BLUE" "$branch")" \
    "$(if (( dirty == 0 )); then ui_c "$UI_GREEN" "✔ clean"; else ui_c "$UI_YELLOW" "● $dirty changed"; fi)" \
    "$(ui_dim "↑$ahead ↓$behind")" "$(ui_dim "· locked $(ui_ago "$lockage")")"
}

machines_panel() {
  local rows=() h glyph state detail word
  for h in "${HOSTS[@]}"; do
    host_info "$h"
    if [[ "$h" == "$THIS_HOST" ]]; then
      gen_info "$H_PROFILE"
      glyph=$(ui_c "$UI_AQUA" "◆")
      state=$(ui_c "$UI_AQUA" "$(printf '%-13s' "this machine")")
      detail=$(ui_dim "generation ${G_NUM:-?}${G_WHEN:+ · built $(ui_ago "$G_WHEN")}")
    else
      peer "$h"
      glyph=$(dot "$P_STATE")
      case "$P_STATE" in
        online)
          word=online; [[ "$H_MODE" == stick ]] && word=booted
          state=$(ui_c "$UI_GREEN" "$(printf '%-13s' "$word")")
          detail=$(ui_dim "$P_PATH · $P_IP") ;;
        offline)
          word=offline; [[ "$H_MODE" == stick ]] && word="not booted"
          state=$(ui_c "$UI_RED" "$(printf '%-13s' "$word")")
          detail=$(ui_dim "$(seen_ago "$P_SEEN")") ;;
        missing) state=$(ui_dim "$(printf '%-13s' "—")"); detail=$(ui_dim "not on the tailnet") ;;
        *)       state=$(ui_dim "$(printf '%-13s' "?")"); detail=$(ui_dim "tailscale unavailable") ;;
      esac
    fi
    rows+=("$(printf ' %s  %s  %s %s %s' "$glyph" "$(ui_c "$UI_FG" "$H_ICON")" \
      "$(ui_bold "$(printf '%-9s' "$h")")" "$state" "$detail")")
  done
  ui_panel "$UI_LINE" MACHINES "${rows[@]}"
}

home_screen() {
  find_repo
  ts_load
  local os here
  os=$(sed -n 's/^VERSION_ID="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' /etc/os-release 2>/dev/null || true)
  here=${THIS_HOST:-$(uname -n)}
  ui_logo \
    "$(ui_bold "$(ui_c "$UI_FG" system-rebuild)")  $(ui_dim "rebuild · deploy · maintain")" \
    "$(ui_bold "$(ui_c "$UI_AQUA" "$here")") $(ui_dim "·") $(id -un)${os:+ $(ui_dim "·") NixOS $os}" \
    "$(repo_line)"
  echo
  machines_panel
}

# ── Waiting for a machine ─────────────────────────────────────────────────────
# wait_online HOST — true once HOST answers on the tailnet; offers to wait.
wait_online() {
  local host="$1" state
  [[ -n "$TS_JSON" ]] || ts_load
  IFS=$'\t' read -r state _ _ _ <<<"$(ts_peer "$host")"
  [[ "$state" == "online" ]] && return 0
  ui_warn "$(ui_bold "$host") is $state on the tailnet"
  (( UI_INTERACTIVE )) || { ui_info "trying anyway"; return 0; }
  case "$(ui_choose "$host is $state" "Wait until it's online:wait" "Try anyway:try" "Cancel:cancel" || echo cancel)" in
    wait)
      ui_spin "waiting for $host — power it on, ^C to give up" \
        bash -c "until timeout 4 tailscale ping -c 1 --until-direct=false '$host' >/dev/null 2>&1; do sleep 2; done"
      ui_ok "$host is online" ;;
    try) return 0 ;;
    *) return 1 ;;
  esac
}

# ── The rebuild itself ────────────────────────────────────────────────────────
kvline() { printf '%s %s' "$(ui_dim "$(printf '%-11s' "$1")")" "$2"; }

closure_size() { nix path-info -S "$1" 2>/dev/null | awk '{print $2}'; }

# rebuild SYSTEM ACTION [TARGET-HOST] — ACTION is switch, boot or build.
# Local when SYSTEM is this machine (and no TARGET); otherwise built here and
# pushed to TARGET, or SYSTEM's own tailnet name.
rebuild() {
  local system="$1" action="$2" target="${3:-}"
  host_info "$system" || { ui_err "unknown system '$system' — one of: ${HOSTS[*]}"; return 2; }
  local user=$H_USER profile=$H_PROFILE kind=remote host=${target:-$H_SSH}
  if [[ -z "$target" && "$system" == "$THIS_HOST" ]]; then kind=local; host=$(uname -n); fi
  if [[ "$kind" == remote && "$host" == "-" && "$action" != build ]]; then
    ui_err "$system is a USB stick — it can only be built (--build)"; return 2
  fi
  local key="${user}-${system}" ssh_target="${user}@${host}"
  local -a pflag=()
  [[ "$profile" != system && "$profile" != "-" ]] && pflag=(-p "$profile")
  local accent=$UI_AQUA sub="this machine"
  if [[ "$kind" == remote ]]; then
    accent=$UI_BLUE
    if [[ "$action" == build ]]; then sub="built here · nothing deployed"; else sub="→ $ssh_target"; fi
  fi
  local started=$SECONDS

  [[ -n "${FROM_MENU:-}" ]] || ui_header "system-rebuild" "${THIS_HOST:-$(uname -n)} · $(id -un)"
  ui_banner "$accent" "${action^^}" "$system" "$sub" "$key"
  [[ "$FLAKE" == "." ]] || ui_info "no checkout here — building $(ui_bold "$FLAKE") (main)"
  if [[ "$kind" == remote && "$action" != build ]]; then
    wait_online "$host" || { ui_info "nothing done"; return 1; }
  fi

  # 1 ── build ────────────────────────────────────────────────────────────────
  ui_stage "$accent" 1 "Build"
  local link tmp=""
  if [[ "$action" == "build" && -n "$DOTS" ]]; then
    link="$DOTS/result"   # a plain build leaves ./result behind, like nix build
  else
    tmp=$(mktemp -d)
    link="$tmp/result"    # a GC root for exactly as long as this run needs it
  fi
  local attr="${FLAKE}#nixosConfigurations.${key}.config.system.build.toplevel"
  local ok=1
  if (( UI_COLOR && UI_INTERACTIVE )); then
    nom build "$attr" --out-link "$link" || ok=0
  else
    nix build "$attr" --out-link "$link" -L || ok=0
  fi
  if (( ! ok )); then
    ui_box "$UI_RED" "✘ Build failed — $key" \
      "Nothing was activated; the running system is untouched." "" \
      "$(ui_dim "full log:")  nix build $attr -L"
    [[ -n "$tmp" ]] && rm -rf "$tmp"
    return 1
  fi
  local out; out=$(readlink -f "$link")
  local outname=${out#/nix/store/}; outname=${outname#*-}
  ui_ok "built in $(ui_duration $(( SECONDS - started )))  $(ui_dim "$outname")"

  # 2 ── diff against what is running ─────────────────────────────────────────
  ui_stage "$accent" 2 "Changes"
  local current="" same=0
  if [[ "$kind" == "local" ]]; then
    current=$(readlink -f /run/current-system 2>/dev/null || true)
  elif [[ "$host" != "-" ]]; then
    # ⚠ `ssh -n` (stdin from /dev/null) is load-bearing on every ssh wrapped in
    # `timeout`, and is why this step once hung forever at "Changes". `timeout`
    # puts its child in a NEW process group and never makes it the terminal's
    # foreground group, so the moment ssh reaches for the tty to forward stdin
    # to the far end the kernel stops it with SIGTTIN. A stopped process cannot
    # act on the SIGTERM `timeout` sends at the deadline, so timeout waits on a
    # child that can never exit and the script waits on timeout — forever, with
    # no output. It is racy (ssh only reads stdin if the remote command has not
    # already closed the connection), which is what made it look like an
    # occasional mystery stall rather than a bug.
    current=$(timeout 8 ssh -n -o ConnectTimeout=5 -o BatchMode=yes "$ssh_target" readlink -f /run/current-system 2>/dev/null || true)
  fi
  if [[ -n "$current" && "$current" == "$out" ]]; then
    same=1
    ui_ok "identical to what's running on $system — nothing changed"
  elif [[ -n "$current" && -e "$current" ]]; then
    local dixcolor=never; (( UI_COLOR )) && dixcolor=always
    dix --color "$dixcolor" "$current" "$out" 2>/dev/null \
      | awk '{ p = $0; gsub(/\033\[[0-9;]*m/, "", p); if (p !~ /^(<<<|>>>)/) print }' \
      | sed 's/^/    /' || ui_info "dix couldn't compare these two systems"
  elif [[ -n "$current" ]]; then
    ui_info "$system runs a system this machine never built — no package diff"
  elif [[ "$host" == "-" ]]; then
    ui_info "$system is a USB stick — nothing running to compare with"
  else
    ui_info "couldn't read what $system is running — no package diff"
  fi

  # 3 ── apply ────────────────────────────────────────────────────────────────
  local verb="built" next=""
  if [[ "$action" == "build" ]]; then
    if [[ "$link" == "$DOTS/result" ]]; then next="nothing activated · ./result → the new system"
    else next="nothing activated · it's in the store until the next GC"; fi
  elif (( same )) && [[ "$action" == "switch" ]]; then
    verb="already up to date"
    next="nothing to activate"
  else
    ui_stage "$accent" 3 "Activate · $action"
    # --no-reexec: before switch/boot, nixos-rebuild-ng swaps itself for the
    # new system's copy by building config.system.build.nixos-rebuild — from
    # --flake if given, otherwise from <nixpkgs/nixos> + NIX_PATH's
    # nixos-config, which a flake system doesn't have. It does this even with
    # --store-path, so without the flag every activation dies with "file
    # 'nixos-config' was not found". The running nixos-rebuild is fine.
    local cmd
    if [[ "$kind" == "local" ]]; then
      cmd=(sudo nixos-rebuild "$action" "${pflag[@]}" --no-reexec --store-path "$out")
    else
      # Only ask for a sudo password when the target actually wants one.
      # --ask-sudo-password used to be unconditional, which prompted even on a
      # host with passwordless sudo (Asgard) and made any non-interactive push
      # impossible — it blocks waiting on a terminal that isn't there.
      # ⚠ Passwordless still needs --sudo: --ask-sudo-password is what turned
      # sudo ON for the remote side, so dropping it with nothing in its place
      # ran the activation as the plain user — "Permission denied" setting
      # /nix/var/nix/profiles/system (2026-10-06, Asgard).
      local -a sudoflag=(--ask-sudo-password)
      if ssh -n -o BatchMode=yes -o ConnectTimeout=5 "$ssh_target" 'sudo -n true' >/dev/null 2>&1; then
        sudoflag=(--sudo)
        ui_info "$host has passwordless sudo — no password needed"
      else
        ui_info "$host will ask for $(ui_bold "$user")'s sudo password — that's the password on $system"
      fi
      cmd=(nixos-rebuild "$action" "${pflag[@]}" --no-reexec --store-path "$out" --target-host "$ssh_target" "${sudoflag[@]}")
    fi
    if ! "${cmd[@]}"; then
      # ⚠ A non-zero exit here does NOT mean the switch failed.
      # switch-to-configuration exits 4 when the system switched perfectly well
      # but some unit failed to START, and nixos-rebuild passes that straight
      # out. Against a remote host nixos-rebuild also logs "did you forget to
      # use --ask-sudo-password?" for ANY non-zero remote sudo command — it
      # prints that hint off the exception without checking whether sudo had
      # anything to do with the failure — so one unit that would not start
      # reads as a permissions failure on a deploy that never ran. Both
      # readings are alarming and both are wrong, so ask the machine what it is
      # running now instead of believing the exit code. (Same reasoning, same
      # wording, in the app: Resources/Rebuild/rebuild/jobs.py. Change both.)
      local now="" units="" bk="" ck=""
      if [[ "$kind" == "local" ]]; then
        now=$(readlink -f /run/current-system 2>/dev/null || true)
        units=$(systemctl --failed --no-legend --plain --no-pager 2>/dev/null | awk '{print $1}' || true)
        bk=$(readlink -f /run/booted-system/kernel 2>/dev/null || true)
        ck=$(readlink -f /run/current-system/kernel 2>/dev/null || true)
      else
        now=$(timeout 8 ssh -n -o ConnectTimeout=5 -o BatchMode=yes "$ssh_target" readlink -f /run/current-system 2>/dev/null || true)
        units=$(timeout 8 ssh -n -o ConnectTimeout=5 -o BatchMode=yes "$ssh_target" 'systemctl --failed --no-legend --plain --no-pager' 2>/dev/null | awk '{print $1}' || true)
        # `|| true`: tr eats the trailing newline, so read hits EOF and returns 1,
        # which under errexit would abort the whole rebuild at the last step.
        read -r bk ck < <(timeout 8 ssh -n -o ConnectTimeout=5 -o BatchMode=yes "$ssh_target" 'readlink -f /run/booted-system/kernel /run/current-system/kernel' 2>/dev/null | tr '\n' ' ') || true
      fi
      if [[ "$action" != "switch" || -z "$now" || "$now" != "$out" ]]; then
        ui_box "$UI_RED" "✘ Activation failed — $system" \
          "The new system is built (it's in the store) but did not activate cleanly." \
          "Check the output above. To retry exactly this step:" "" \
          "${cmd[*]}"
        [[ -n "$tmp" ]] && rm -rf "$tmp"
        return 1
      fi
      if [[ -n "$units" ]]; then
        ui_warn "$system switched — the new system is live, but these units failed to start:"
        while IFS= read -r u; do [[ -n "$u" ]] && ui_info "$u"; done <<<"$units"
      else
        ui_warn "$system switched — the new system is live, but a step after the switch reported an error"
      fi
      if [[ -n "$bk" && -n "$ck" && "$bk" != "$ck" ]]; then
        ui_info "$system is still running an older kernel than the system it just switched to, so an"
        ui_info "out-of-tree module can't load — a reboot clears it, and rebuilding again will not"
        next="reboot to finish — the kernel changed"
      else
        next="the system is the new one; see the units above"
      fi
    fi
    if [[ "$action" == "switch" ]]; then verb="switched"; else verb="ready for next boot"; fi
    if [[ "$action" == "boot" && "$kind" == "local" && ${#pflag[@]} -gt 0 ]]; then
      next="reboot and pick $(ui_bold "$system") under GRUB's System Select"
    elif [[ "$action" == "boot" && "$kind" == "local" ]]; then
      next="active after the next reboot"
    elif [[ "$action" == "boot" ]]; then
      next="active after $system's next reboot"
    fi
  fi

  # summary ──────────────────────────────────────────────────────────────────
  local lines=() size old_size delta=""
  lines+=("$(kvline host "$system  $(ui_dim "($key)")")")
  [[ "$kind" == "remote" && "$host" != "-" ]] && lines+=("$(kvline target "$ssh_target")")
  lines+=("$(kvline took "$(ui_duration $(( SECONDS - started )))")")
  size=$(closure_size "$out")
  if [[ -n "$size" ]]; then
    if [[ -n "$current" && -e "$current" ]] && old_size=$(closure_size "$current") && [[ -n "$old_size" ]]; then
      if (( size >= old_size )); then delta="+$(ui_bytes $(( size - old_size )))"; else delta="−$(ui_bytes $(( old_size - size )))"; fi
      delta="  $(ui_dim "($delta)")"
    fi
    lines+=("$(kvline closure "$(ui_bytes "$size")$delta")")
  fi
  if [[ "$kind" == "local" && "$action" != "build" ]]; then
    gen_info "$profile"
    [[ -n "$G_NUM" ]] && lines+=("$(kvline generation "$G_NUM")")
  fi
  [[ -n "$next" ]] && lines+=("$(kvline next "$next")")
  ui_box "$UI_GREEN" "✔ $system $verb" "${lines[@]}"
  [[ -n "$tmp" ]] && rm -rf "$tmp"
  return 0
}

# ── Jobs on other machines ────────────────────────────────────────────────────

# remote_probe NAME — what NAME is running, and its checkout if it has one, as
# menu notes (PROBE_NOTES). Quiet and quick: BatchMode, short timeouts.
PROBE_NOTES=()
remote_probe() {
  local name="$1" out rcmd
  local -a l
  PROBE_NOTES=()
  host_info "$name"
  rcmd="readlink $(profile_link "$H_PROFILE"); cut -d' ' -f1 /proc/uptime;"
  rcmd+=" if [ -d ~/Dots/.git ]; then git -C ~/Dots log -1 --format='%h|%cr'; git -C ~/Dots branch --show-current;"
  rcmd+=" git -C ~/Dots status --porcelain | wc -l; fi"
  out=$(ui_spin_out "asking $name…" timeout 8 ssh -n -o ConnectTimeout=5 -o BatchMode=yes -o LogLevel=QUIET "$H_USER@$H_SSH" "$rcmd") || true
  [[ -n "$out" ]] || { PROBE_NOTES=("$(ui_dim "couldn't ask over ssh — key not authorised, or it's busy")"); return 0; }
  mapfile -t l <<<"$out"
  local gen=${l[0]%-link}; gen=${gen##*-}
  PROBE_NOTES+=("$(ui_dim "running") generation ${gen:-?} $(ui_dim "· up") $(uptime_text "${l[1]:-0}")")
  if [[ -n "${l[2]:-}" ]]; then
    local dirty="${l[4]:-0}" state
    if (( dirty == 0 )); then state=$(ui_c "$UI_GREEN" "✔ clean"); else state=$(ui_c "$UI_YELLOW" "● $dirty changed"); fi
    PROBE_NOTES+=("$(ui_dim "its ~/Dots") $(ui_c "$UI_BLUE" "${l[3]:-?}") $(ui_dim "@") ${l[2]%%|*} $(ui_dim "(${l[2]#*|})")  $state")
  fi
}

ssh_to() {
  host_info "$1"
  ui_banner "$UI_BLUE" SSH "$1" "$H_USER@$H_SSH"
  wait_online "$H_SSH" || { ui_info "nothing done"; return 1; }
  ssh -t "$H_USER@$H_SSH"
}

# ── Jobs on the repo and the store ────────────────────────────────────────────

# lock_table FILE → "input<TAB>rev7<TAB>lastModified" for every root input.
lock_table() {
  jq -r '.nodes as $n | $n.root.inputs | to_entries[]
    | .key as $k | (.value | if type == "array" then .[-1] else . end) as $node
    | [$k, (($n[$node].locked.rev // $n[$node].locked.narHash // "?")[0:7]),
       ($n[$node].locked.lastModified // 0)] | @tsv' "$1"
}

update_inputs() {
  ui_banner "$UI_YELLOW" UPDATE "flake inputs" "nix flake update" "$(git branch --show-current 2>/dev/null)"
  local before; before=$(mktemp)
  cp flake.lock "$before"
  if ! ui_spin "fetching every input…" nix flake update; then
    rm -f "$before"; ui_err "nix flake update failed (output above)"; return 1
  fi
  local changed=0 name rev mod orev omod
  echo
  while IFS=$'\t' read -r name rev mod; do
    orev="" omod=""
    IFS=$'\t' read -r _ orev omod <<<"$(lock_table "$before" | awk -F'\t' -v k="$name" '$1 == k')" || true
    if [[ "$rev" != "${orev:-}" ]]; then
      changed=$(( changed + 1 ))
      printf '    %s %s %s %s %s\n' "$(ui_c "$UI_AQUA" "↑")" "$(ui_bold "$(printf '%-16s' "$name")")" \
        "$(ui_dim "${orev:-new}")" "$(ui_dim "→")" "$(ui_c "$UI_FG" "$rev")  $(ui_dim "$(ui_ago "${omod:-$mod}") → $(ui_ago "$mod")")"
    fi
  done < <(lock_table flake.lock)
  rm -f "$before"
  if (( changed == 0 )); then ui_ok "everything was already up to date"; return 0; fi
  ui_ok "$changed input$( (( changed > 1 )) && echo s) updated  $(ui_dim "· flake.lock changed, not committed")"
  [[ -n "$THIS_HOST" ]] || return 0
  case "$(ui_choose "Rebuild $THIS_HOST on the new inputs?" "Switch now:switch" "Build only (see the diff):build" "Later:later" || echo later)" in
    switch) rebuild "$THIS_HOST" switch ;;
    build)  rebuild "$THIS_HOST" build ;;
    *)      ui_info "run system-rebuild when you're ready" ;;
  esac
}

sync_repo() {
  ui_banner "$UI_YELLOW" SYNC "git sync" "commit · pull --rebase · push" "$(git branch --show-current 2>/dev/null)"
  local msg=""
  if [[ -n "$(git status --porcelain)" ]]; then
    git status --short | head -15 | sed 's/^/    /'
    msg=$(ui_input "commit message" "chore: sync") || return 1
  fi
  if [[ -n "$msg" ]]; then git-sync "$msg"; else git-sync; fi
  ui_ok "in sync with origin"
}

# reset_repo — the "just overwrite it" pull: make ~/Dots exactly GitHub's
# main. What would go (changed files, files git doesn't track, commits that are
# on no branch on GitHub) is listed and asked about — twice when anything would
# be lost — and kept before the reset: the files in a stash, the commits on a
# backup/reset-<when> branch. Ignored files (result links, .direnv) stay.
# Git sync is the one that keeps your changes and brings GitHub's in.
reset_repo() {
  local branch files lost behind stamp what
  ui_banner "$UI_RED" RESET "match GitHub" "overwrite ~/Dots with origin/main" "$FLAKE_LABEL"
  ui_info "fetching origin…"
  git fetch --prune origin || { ui_err "couldn't reach GitHub — nothing changed"; return 1; }
  git rev-parse -q --verify origin/main >/dev/null || { ui_err "GitHub has no main branch — nothing changed"; return 1; }
  branch=$(git branch --show-current)
  files=$(git status --porcelain --untracked-files=all | wc -l)
  lost=$(git rev-list --count HEAD --not --remotes)
  behind=$(git rev-list --count HEAD..origin/main)
  if (( files == 0 && lost == 0 )) && [[ "$branch" == main && "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]]; then
    ui_ok "already exactly GitHub's main  $(ui_dim "· $(git log -1 --format='%h %s')")"
    return 0
  fi
  echo
  ui_kv now "${branch:-no branch} · $(git log -1 --format='%h %s' HEAD)"
  ui_kv becomes "main · $(git log -1 --format='%h %s' origin/main)"
  (( behind )) && ui_kv "brings in" "$behind new commit$( (( behind > 1 )) && echo s) from GitHub"
  if (( files )); then
    echo; ui_warn "$files file$( (( files > 1 )) && echo s) changed or not in git — these go:"
    git status --short --untracked-files=all | head -15 | sed 's/^/      /'
    (( files > 15 )) && printf '      %s\n' "$(ui_dim "… and $(( files - 15 )) more")"
  fi
  if (( lost )); then
    if (( lost > 1 )); then echo; ui_warn "$lost commits that aren't on GitHub — these go:"
    else echo; ui_warn "1 commit that isn't on GitHub — it goes:"; fi
    git log --format='%h %s' HEAD --not --remotes | head -10 | sed 's/^/      /'
  fi
  echo
  ui_confirm "Overwrite ~/Dots with GitHub's main?" default-no || { ui_info "nothing changed"; return 1; }
  if (( files || lost )); then
    what=""
    (( files )) && what="$files changed file$( (( files > 1 )) && echo s)"
    (( lost )) && what="${what:+$what and }$lost unpushed commit$( (( lost > 1 )) && echo s)"
    ui_confirm "Sure? $what will leave ~/Dots (a copy is kept first)." default-no || { ui_info "nothing changed"; return 1; }
  fi
  stamp=$(date +%Y%m%d-%H%M%S)
  if (( files )); then
    git stash push --include-untracked -m "before reset $stamp" >/dev/null
    ui_info "your files are kept in a stash: \"before reset $stamp\" $(ui_dim "(git stash list)")"
  fi
  if (( lost )); then
    git branch "backup/reset-$stamp" HEAD
    ui_info "your commits are kept on the branch backup/reset-$stamp"
  fi
  git checkout -q -B main origin/main
  git branch -q --set-upstream-to=origin/main main
  ui_ok "$FLAKE_LABEL is GitHub's main  $(ui_dim "· $(git log -1 --format='%h %s')")"
  [[ -n "$THIS_HOST" ]] || return 0
  case "$(ui_choose "Rebuild $THIS_HOST on it?" "Switch now:switch" "Build only (see the diff):build" "Later:later" || echo later)" in
    switch) rebuild "$THIS_HOST" switch ;;
    build)  rebuild "$THIS_HOST" build ;;
    *)      ui_info "run system-rebuild when you're ready" ;;
  esac
}

clone_repo() {
  local dest="${DOTS_DIR:-$HOME/Dots}"
  ui_banner "$UI_YELLOW" CLONE "the repo" "$DOTS_URL" "$dest"
  [[ -e "$dest" ]] && { ui_err "$dest already exists"; return 1; }
  git clone "$DOTS_URL" "$dest"
  ui_ok "cloned — rebuilds now use it, and sync / update are in Utilities"
}

collect_garbage() {
  ui_banner "$UI_YELLOW" GC "garbage collect" "old generations · store · docker" "$(uname -n)"
  ui_warn "deletes every old generation — you can't roll back past the current one"
  ui_confirm "Collect garbage now?" default-no || { ui_info "nothing done"; return 1; }
  local before after
  before=$(df -B1 --output=avail /nix/store | tail -1)
  nix-gc
  after=$(df -B1 --output=avail /nix/store | tail -1)
  ui_ok "freed $(ui_bytes $(( after > before ? after - before : 0 )))"
}

# check_hosts — every host's toplevel evaluates (the drvPath check from
# CLAUDE.md). Builds nothing.
check_hosts() {
  ui_banner "$UI_YELLOW" CHECK "every host evaluates" "nothing is built" "$FLAKE_LABEL"
  echo
  local h key t0 drv fails=0 out err
  out=$(mktemp); err=$(mktemp)
  for h in "${HOSTS[@]}"; do
    host_info "$h"
    key="$H_USER-$h"; t0=$SECONDS
    # gum spin runs a command, not a function: a tiny bash -c writes nix's
    # stdout and stderr to the two files. $1–$3 are its own arguments.
    # shellcheck disable=SC2016
    if ui_spin "evaluating $key…" bash -c 'nix eval --raw "$1" >"$2" 2>"$3"' _ \
         "${FLAKE}#nixosConfigurations.${key}.config.system.build.toplevel.drvPath" "$out" "$err"; then
      drv=$(<"$out"); drv=${drv#/nix/store/}
      ui_ok "$(ui_bold "$(printf '%-16s' "$key")") $(ui_dim "$(ui_duration $(( SECONDS - t0 ))) · ${drv:0:12}…")"
    else
      fails=$(( fails + 1 ))
      ui_err "$(ui_bold "$key")"
      grep -v '^\s*$' "$err" | tail -6 | sed 's/^/      /' >&2 || true
    fi
  done
  rm -f "$out" "$err"
  if (( fails )); then
    ui_box "$UI_RED" "✘ $fails of ${#HOSTS[@]} hosts don't evaluate" "The errors are above; nothing was built or changed."
    return 1
  fi
  ui_box "$UI_GREEN" "✔ all ${#HOSTS[@]} hosts evaluate" "$(kvline flake "$FLAKE_LABEL")"
}

# Pull Asgard's ebook library to this machine. See "The books mirror" at the top
# for why there is no --delete.
sync_books() {
  host_info "$BOOKS_HOST"
  local target="$H_USER@$H_SSH" list want have dels_f plan rc=0 src_n
  ui_banner "$UI_YELLOW" BOOKS "mirror the ebook library" "$BOOKS_HOST → here" "$(uname -n)"
  echo

  # Fail early and clearly: rsync's own "connection unexpectedly closed" says
  # far less than naming the unreachable host. -n because this is wrapped in a
  # spinner and must not touch stdin (see Claude/deploy.md on ssh -n).
  if ! ui_spin "reaching $BOOKS_HOST…" ssh -n -o BatchMode=yes -o ConnectTimeout=5 "$target" true; then
    ui_box "$UI_RED" "✘ can't reach $BOOKS_HOST" "Tried $target. Nothing was copied."
    return 1
  fi

  # ── 1. what ebooks exist over there ─────────────────────────────────────────
  # %P prints the path relative to the library root, which is exactly what
  # --files-from wants. Only ebook formats: Audiobookshelf may drop cover.jpg
  # and metadata.json beside a book, and those are noise on a Kindle.
  list=$(mktemp); want=$(mktemp); have=$(mktemp); dels_f=$(mktemp); plan=$(mktemp)
  ssh -n -o BatchMode=yes -o ConnectTimeout=5 "$target" \
    "find '${BOOKS_SRC%/}' -type f \( -iname '*.epub' -o -iname '*.azw3' -o -iname '*.mobi' -o -iname '*.pdf' \) -printf '%P\n'" \
    > "$list" 2>/dev/null || true
  src_n=$(wc -l < "$list")

  # ⚠ THE GUARD. /data/media is a mergerfs mountpoint; if it is not mounted the
  # directory still exists and is simply empty, and mirroring "nothing" would
  # delete every book here. An empty source is a fault, never an instruction.
  if (( src_n == 0 )); then
    rm -f "$list" "$want" "$have" "$dels_f" "$plan"
    ui_box "$UI_RED" "✘ $BOOKS_HOST reports an empty library — refusing to sync" \
      "$(kvline source "$target:$BOOKS_SRC")" \
      "A mirror would delete every book here. Check that /data/media is mounted on $BOOKS_HOST." \
      "$(kvline check "ssh $H_SSH findmnt /data/media")"
    return 1
  fi

  mkdir -p "$BOOKS_DST"
  # The flat name each book will land under. Sorted + unique so `comm` works.
  sed 's|.*/||' "$list" | LC_ALL=C sort > "$want"

  # ⚠ Flattening can collide: two books at different paths with the SAME file
  # name would silently become one file. Worth naming rather than discovering
  # a missing book later.
  local dupes
  dupes=$(LC_ALL=C uniq -d "$want" || true)
  if [[ -n "$dupes" ]]; then
    ui_warn "two or more books share a file name — only one copy of each will survive:"
    while IFS= read -r d; do [[ -n "$d" ]] && ui_note_line "$d"; done <<<"$dupes"
  fi

  # ── 2. the plan ─────────────────────────────────────────────────────────────
  # --files-from + --no-relative is what flattens: each listed path is fetched
  # but written under its basename alone. -n changes nothing.
  ui_spin "working out what would change…" \
    rsync "${BOOKS_RSYNC[@]}" -n --itemize-changes --files-from="$list" \
      "$target:$BOOKS_SRC" "$BOOKS_DST" >"$plan" 2>&1 || rc=$?
  if (( rc != 0 )); then
    ui_err "rsync could not read the library (exit $rc)"
    tail -8 "$plan" | sed 's/^/      /' >&2 || true
    rm -f "$list" "$want" "$have" "$dels_f" "$plan"
    return 1
  fi

  local -a adds=() ups=()
  local line code path
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    code=${line%% *}; path=${line#* }
    [[ "$code" == ?f* ]] || continue
    if [[ "$code" == *++++++++* ]]; then adds+=("$path"); else ups+=("$path"); fi
  done <"$plan"

  # Removals are computed here, not by --delete: rsync only knows about the
  # files it was told to transfer, so it cannot see a local book that is no
  # longer in the library. Anything below the top level is stale too — it is
  # left over from the old one-folder-per-book layout.
  find "$BOOKS_DST" -maxdepth 1 -type f -printf '%f\n' 2>/dev/null | LC_ALL=C sort > "$have"
  LC_ALL=C comm -13 "$want" "$have" > "$dels_f"
  local -a dels=()
  while IFS= read -r line; do [[ -n "$line" ]] && dels+=("$line"); done <"$dels_f"
  local nested
  nested=$(find "$BOOKS_DST" -mindepth 2 -type f 2>/dev/null | wc -l)

  # ── 3. show it ──────────────────────────────────────────────────────────────
  local n_add=${#adds[@]} n_up=${#ups[@]} n_del=${#dels[@]}
  if (( n_add + n_up + n_del + nested == 0 )); then
    rm -f "$list" "$want" "$have" "$dels_f" "$plan"
    ui_box "$UI_GREEN" "✔ already in sync — nothing to do" \
      "$(kvline library "$src_n book(s) on $BOOKS_HOST")" \
      "$(kvline here "$BOOKS_DST")"
    return 0
  fi
  ui_step "What would change"
  books_plan_list "add"    "$UI_GREEN"  "+" "${adds[@]}"
  books_plan_list "update" "$UI_YELLOW" "~" "${ups[@]}"
  books_plan_list "remove" "$UI_RED"    "−" "${dels[@]}"
  (( nested )) && ui_info "$(ui_c "$UI_RED" "− flatten")  $(ui_bold "$nested") file(s) in old per-book folders, which will be removed"
  echo
  ui_kv library "$src_n book(s) on $BOOKS_HOST"
  ui_kv here "$BOOKS_DST"
  ui_kv layout "flat — one file per book, no folders"
  echo

  # ── 4. ask — default no whenever anything would be deleted ──────────────────
  local prompt="Add $n_add, update $n_up, remove $(( n_del + nested )) — go ahead?"
  if (( n_del + nested )); then
    ui_warn "$(( n_del + nested )) file(s) here will be DELETED"
    ui_confirm "$prompt" default-no || { rm -f "$list" "$want" "$have" "$dels_f" "$plan"; ui_info "nothing done"; return 1; }
  else
    ui_confirm "$prompt" || { rm -f "$list" "$want" "$have" "$dels_f" "$plan"; ui_info "nothing done"; return 1; }
  fi

  # ── 5. do it ────────────────────────────────────────────────────────────────
  rc=0
  rsync "${BOOKS_RSYNC[@]}" --human-readable --stats --files-from="$list" \
    "$target:$BOOKS_SRC" "$BOOKS_DST" >"$plan" 2>&1 || rc=$?
  if (( rc != 0 )); then
    ui_err "rsync exited $rc"
    tail -8 "$plan" | sed 's/^/      /' >&2 || true
    rm -f "$list" "$want" "$have" "$dels_f" "$plan"
    ui_box "$UI_RED" "✘ books not fully mirrored" "$(kvline to "$BOOKS_DST")"
    return 1
  fi
  # Stale top-level books, then the whole old nested layout, then empty dirs.
  local f
  while IFS= read -r f; do [[ -n "$f" ]] && rm -f -- "$BOOKS_DST$f"; done <"$dels_f"
  find "$BOOKS_DST" -mindepth 2 -type f -delete 2>/dev/null || true
  find "$BOOKS_DST" -mindepth 1 -type d -empty -delete 2>/dev/null || true
  rm -f "$list" "$want" "$have" "$dels_f" "$plan"

  local here_n
  here_n=$(find "$BOOKS_DST" -maxdepth 1 -type f 2>/dev/null | wc -l)
  ui_ok "mirrored — added $n_add, updated $n_up, removed $(( n_del + nested ))"
  ui_box "$UI_GREEN" "✔ books mirrored — $here_n here, flat" \
    "$(kvline from "$target:$BOOKS_SRC")" \
    "$(kvline to "$BOOKS_DST")"
}

# One indented plain line inside a plan list.
ui_note_line() { printf '      %s\n' "$1"; }

# One category of the plan: a count line, then the paths, capped so that a first
# sync of a big library cannot scroll the question off the screen.
#
# ⚠ Prints with ui_info/printf, NEVER ui_note. ui_note and ui_gap are MENU
# BUILDERS — they append to ui.sh's _UM_* arrays for ui_menu to draw later — so
# using them here printed nothing at all and quietly pushed junk rows into the
# next menu's buffer.
books_plan_list() {
  local what="$1" colour="$2" mark="$3"; shift 3
  (( $# )) || return 0
  local shown=12 i=0 p
  ui_info "$(ui_c "$colour" "$mark $(printf '%-7s' "$what")") $(ui_bold "$#") file(s)"
  for p in "$@"; do
    (( i < shown )) || { printf '      %s\n' "$(ui_dim "… and $(( $# - shown )) more")"; break; }
    printf '      %s %s\n' "$(ui_c "$colour" "$mark")" "$p"
    i=$(( i + 1 ))
  done
}

# ── Apollo ────────────────────────────────────────────────────────────────────
has_apollo() { command -v apollo-deploy >/dev/null 2>&1; }
apollo_mount() { findmnt -rn -o TARGET -S LABEL=Apollo 2>/dev/null || true; }

# apollo_run TAG TITLE CMD… — one of the apollo-* commands, under a banner.
apollo_run() {
  local tag="$1" title="$2"; shift 2
  ui_banner "$UI_PURPLE" "$tag" "$title" "$*"
  "$@"
}

# ── Help ──────────────────────────────────────────────────────────────────────
# One page per section, plus the basics, the machines, the command line and a
# glossary. A page is described with hp_* calls and drawn as a panel in the
# scrollback (so it stays readable above the menu that comes back after it).
# `?` in a section's menu opens that section's page; Help on the home menu
# lists them all; `system-rebuild help` prints every page.
HP_ROWS=() HP_LINES=() HP_ACC="" HP_LAST=""
HP_BW=$(( UI_WIDTH - 10 ))   # a panel row's body, less a space either side
HP_LW=17                     # the label column of hp_item

# hp_wrap TEXT WIDTH → HP_LINES: TEXT broken at spaces into lines of at most
# WIDTH characters (counted as characters, not bytes, so · and → measure 1).
# Every sentence starts a line of its own, so a page reads as separate
# statements rather than one running block (rock, 2026-10-05).
hp_wrap() {
  local LC_ALL=C.UTF-8 width="$2" line="" word stop='[.!?][)"]?$'
  local -a words
  read -ra words <<<"$1"
  HP_LINES=()
  for word in "${words[@]}"; do
    if [[ -z "$line" ]]; then line=$word
    elif (( ${#line} + 1 + ${#word} <= width )); then line+=" $word"
    else HP_LINES+=("$line"); line=$word; fi
    if [[ "$word" =~ $stop ]]; then HP_LINES+=("$line"); line=""; fi
  done
  [[ -n "$line" ]] && HP_LINES+=("$line")
  return 0
}
hp_new() { HP_ROWS=(""); HP_ACC=$1; HP_LAST=""; }
# hp_head TEXT — a heading: ◆ TEXT in the page's colour.
hp_head() {
  (( ${#HP_ROWS[@]} > 1 )) && HP_ROWS+=("")
  HP_ROWS+=(" $(ui_c "$HP_ACC" "◆") $(ui_bold "$(ui_c "$HP_ACC" "$1")")")
  HP_LAST="head"
}
# hp_text TEXT / hp_note TEXT — a paragraph, in the text colour / dimmed. A
# blank line before it unless it opens the page or follows a heading.
hp_text() {
  local l
  [[ -n "$HP_LAST" && "$HP_LAST" != head ]] && HP_ROWS+=("")
  hp_wrap "$1" "$HP_BW"
  for l in "${HP_LINES[@]}"; do HP_ROWS+=(" $(ui_c "${2:-$UI_FG}" "$l")"); done
  HP_LAST="text"
}
hp_note() { hp_text "$1" "$UI_DIM"; }
# hp_item LABEL TEXT — LABEL in the page's colour, TEXT beside it, wrapped
# under itself. A label too long for the column gets the line to itself. A
# blank line between entries, so a list doesn't read as one block (rock,
# 2026-10-05); hp_key is the tight version, for a list of one-liners.
hp_item() {
  local LC_ALL=C.UTF-8 label="$1" l sp ind first=1
  printf -v ind '%*s' "$HP_LW" ""
  hp_wrap "$2" $(( HP_BW - HP_LW ))
  [[ "$HP_LAST" == item && -z "${HP_TIGHT:-}" ]] && HP_ROWS+=("")
  if (( ${#label} >= HP_LW )); then
    HP_ROWS+=(" $(ui_bold "$(ui_c "$HP_ACC" "$label")")")
    first=0
  fi
  for l in "${HP_LINES[@]}"; do
    if (( first )); then
      printf -v sp '%*s' $(( HP_LW - ${#label} )) ""
      HP_ROWS+=(" $(ui_bold "$(ui_c "$HP_ACC" "$label")")$sp$(ui_c "$UI_FG" "$l")")
      first=0
    else
      HP_ROWS+=(" $ind$(ui_c "$UI_FG" "$l")")
    fi
  done
  HP_LAST="item"
}
hp_key() { local HP_TIGHT=1; hp_item "$@"; }
# hp_cmd COMMAND TEXT — a command on its own line, what it does under it; a
# blank line between commands.
hp_cmd() {
  local l
  [[ "$HP_LAST" == cmd ]] && HP_ROWS+=("")
  HP_LAST="cmd"
  HP_ROWS+=(" $(ui_dim "\$") $(ui_c "$HP_ACC" "$1")")
  hp_wrap "$2" $(( HP_BW - 4 ))
  for l in "${HP_LINES[@]}"; do HP_ROWS+=("    $(ui_c "$UI_FG" "$l")"); done
}
hp_show() { HP_ROWS+=(""); ui_panel "$HP_ACC" "HELP · $1" "${HP_ROWS[@]}"; }

help_basics() {
  hp_new "$UI_GREEN"
  hp_head "What this is"
  hp_text "The control panel for this repo: rebuild the machine you're on, deploy to the others over the tailnet, keep the repo and the Nix store tidy, and drive the Apollo USB. Every job is also a plain command (see Command line)."
  hp_head "The home screen"
  hp_item "DOTS line" "Where the repo is up to: the branch; ✔ clean or ● N changed (files not committed yet); ↑ commits waiting to be pushed, ↓ waiting to be pulled; and locked, how long ago the flake inputs were last updated."
  hp_item "MACHINES" "◆ this machine, and its generation (how many times it has been rebuilt). For the others: ● online, ○ offline (with when it was last seen) or ◌ not on the tailnet; direct or relay is how Tailscale reaches it, then its tailnet IP."
  hp_text "Every menu ends with Help — what each of its rows does — and Back."
  hp_head "Keys"
  hp_key "↑ ↓  j k" "move"
  hp_key "⏎  →  l" "pick the highlighted row"
  hp_key "1 – 9" "pick a numbered row straight away"
  hp_key "esc  ←  h" "back one menu"
  hp_key "?" "help for the menu you're in — or pick its Help row"
  hp_key "q" "quit"
  hp_note "After a job, ⏎ goes back to the menu (the home screen redrawn) and q leaves. Nothing clears the screen: scroll up to see what happened."
  hp_head "Colours"
  hp_item "red rows" "overwrite or erase something you can't easily undo (Push ours…, INSTALL). They always ask before doing anything."
  hp_item "green box" "the job worked: what it did, how long it took, the new generation."
  hp_item "red box" "it didn't, and what that left behind. A failed build never activates anything."
  hp_show "Getting around"
}

help_rebuild() {
  hp_new "$UI_AQUA"
  hp_text "Rebuild works on the machine you're sitting at. Every rebuild is the same three steps: Build (nom draws the build as it happens), Changes (dix lists every package added, removed or updated against what's running now), then Activate. If the build fails, nothing is activated — the running system is untouched."
  hp_head "This machine"
  hp_item "Switch" "Build, show the changes, and switch to the new system now. Services restart as needed; no reboot."
  hp_item "Boot" "Build and show the changes, but only make it the system the NEXT boot starts. For kernel, driver or boot changes, or when you don't want things restarting under you. Sisyphus has its own boot entry: reboot and pick Sisyphus under GRUB's System Select."
  hp_item "Build" "Build and show the changes, activate nothing. ./result points at the new system. The safe way to see what an edit does."
  hp_item "Other host" "Build another machine's config here and diff it against what that machine runs. Deploys nothing — a quick check that a change to Elektra or Asgard builds."
  hp_head "Going back"
  hp_text "Each Switch or Boot adds a generation, and the boot menu lists them: to undo a bad rebuild, reboot and pick the one before. Garbage collect deletes the old ones."
  hp_note "No ~/Dots on this machine? It builds GitHub's main instead, and Utilities offers to clone the repo."
  hp_show "Rebuild"
}

help_remote() {
  hp_new "$UI_BLUE"
  hp_text "Remote deploys to the other machines over Tailscale. The build happens HERE; the finished system is copied across and activated there. It asks for your sudo password on that machine — the password there, not this one's."
  hp_note "Opening a machine shows it live: online or offline and, asked over ssh, the generation it runs, how long it's been up, and its own ~/Dots if it has one. If it's offline when you pick a job you can wait (power it on — it carries on by itself), try anyway, or cancel."
  hp_head "Every machine is pushed from here"
  hp_item "Switch" "build here, copy it over, activate now"
  hp_item "Boot" "the same, but active from its next reboot"
  hp_item "Build" "build here and diff against what it runs — nothing is deployed"
  hp_item "SSH" "open a shell on it"
  hp_show "Remote"
}

help_utils() {
  hp_new "$UI_YELLOW"
  hp_item "Git sync" "Keep your changes and bring GitHub's in: commit every change (it asks for a message), pull --rebase (GitHub's new commits go underneath yours), push. Anything it can't commit is stashed and put back. The same as running git-sync."
  hp_item "Reset to GitHub" "The \"just overwrite it\" pull: fetch, then make ~/Dots exactly GitHub's main, throwing away whatever is different here. It lists what would go (changed files, files git doesn't track, commits that aren't on GitHub) and asks — twice if anything would be lost — and keeps a copy first: the files in a stash (git stash list), the commits on a backup/reset-<when> branch. Then it offers to rebuild."
  hp_item "Update inputs" "nix flake update: fetch the newest nixpkgs, home-manager and every other input, then list what moved (old → new, and how old each was). flake.lock changes but isn't committed. Then it offers to Switch, Build only (to see the diff), or leave it for later."
  hp_item "Garbage collect" "Delete every old generation, then everything in the Nix store only they used; hard-link duplicate files; on Sisyphus also prune stopped Docker containers. Frees disk space, but you can't roll back past the current generation afterwards — it asks first."
  hp_item "Check hosts" "Evaluate all four machines' configs without building anything. A fast \"did my edit break something\" check; a failure shows its error."
  hp_item "Get the repo" "Only on a machine without ~/Dots (Elektra, usually): clone it, so Git sync and Update inputs work there. Until then, rebuilds use GitHub's main."
  hp_note "A weekly automatic garbage collect runs anyway; this one is \"do it now, and delete every old generation\"."
  hp_show "Utilities"
}

help_apollo() {
  hp_new "$UI_PURPLE"
  hp_text "Apollo is the rescue + deploy stick: NixOS installed on a USB drive, wiped at every boot, that joins the tailnet by itself when a computer boots from it — so a machine can be installed from here, and a broken one fixed on the spot (rescue, on the stick). On the Apollo menu, stick says whether a computer booted from it is on the tailnet, and usb whether the stick is plugged into THIS machine."
  has_apollo || hp_note "Only on Sisyphus — this machine doesn't have the apollo tools, so there's no Apollo menu here."
  hp_item "Deploy" "Install one of the machines onto the computer booted from the stick. Pick the machine, then:"
  hp_item "  Dry run" "print the script that will partition the disks. Read the disk name in it. Changes nothing."
  hp_item "  VM test" "try that disk layout in a throwaway VM. Changes nothing."
  hp_item "  INSTALL" "ERASES that computer's disks and installs the machine. You type its name to confirm."
  hp_item "SSH" "connect to the booted stick (waits for it to appear first)"
  hp_item "Write stick" "write the stick (a new drive is erased first), or refresh it: the system is rewritten and its drive part kept"
  hp_item "Tailnet key" "write the Tailscale auth key onto the stick so it can join the tailnet by itself. Keys expire after 90 days: run this again then."
  hp_show "Apollo"
}

help_machines() {
  hp_new "$UI_FG"
  local h mode
  for h in "${HOSTS[@]}"; do
    host_info "$h"
    case "$H_MODE" in
      push)    mode="Pushed: rebuilt from whichever machine runs this (in place when it's this one)." ;;
      stick)   mode="A USB stick: written from here (Apollo › Write stick), never switched to." ;;
    esac
    hp_item "$H_ICON  $h" "$H_ROLE$([[ "$h" == "$THIS_HOST" ]] && echo " — this machine"). $mode$([[ "$H_PROFILE" != system && "$H_PROFILE" != - ]] && echo " Keeps its own boot entry ($H_PROFILE) under GRUB's System Select.")"
  done
  hp_note "\"This machine\" is whichever one system-rebuild runs on: the same menu on Elektra rebuilds Elektra in place."
  hp_show "The machines"
}

help_cli() {
  hp_new "$UI_FG"
  hp_cmd "system-rebuild" "the full-screen app: the home screen and every menu"
  hp_cmd "system-rebuild --classic" "these inline menus instead, drawn in the scrollback"
  hp_cmd "system-rebuild help" "every help page, printed"
  hp_cmd "system-rebuild rock Sisyphus" "switch Sisyphus — in place on Sisyphus, pushed from anywhere else"
  hp_cmd "system-rebuild rock Sisyphus --boot" "the same, for the next boot instead"
  hp_cmd "system-rebuild rock Sisyphus --build" "build and show the changes only"
  hp_cmd "system-rebuild kitkat Elektra" "push to Elektra (on Elektra: rebuild in place)"
  hp_cmd "system-rebuild rock Asgard" "push to Asgard (every machine is deployed from here now)"
  hp_cmd "git-sync [\"message\"]" "commit, pull --rebase, push"
  hp_cmd "nix-gc" "garbage collect now"
  if has_apollo; then
    hp_cmd "apollo-stick · apollo-key · apollo-connect" "write the stick · its tailnet key · SSH to it"
    hp_cmd "apollo-deploy [--dry-run|--vm-test] kitkat-Elektra" "install a machine onto the computer booted from the stick"
  fi
  hp_show "Command line"
}

help_words() {
  hp_new "$UI_FG"
  hp_item "generation" "One numbered version of a machine's system. Every Switch or Boot makes a new one, and the boot menu lists them, so an older one can always be booted."
  hp_item "profile" "A machine's list of generations. Sisyphus keeps its own (sisyphus), which is its own entry under GRUB's System Select."
  hp_item "switch · boot" "Make the new system live now · from the next reboot."
  hp_item "closure" "A system plus everything it needs: what gets built, and what's copied to another machine. The summary shows its size, and how much it grew or shrank."
  hp_item "flake inputs" "The outside sources this repo builds from — nixpkgs, home-manager, noctalia and the rest — pinned to exact versions in flake.lock. Update inputs moves the pins forward."
  hp_item "tailnet" "The private Tailscale network the machines reach each other over. direct means a straight connection; relay means through Tailscale's relay — it works, just slower."
  hp_item "store · GC" "/nix/store holds everything ever built; garbage collection deletes whatever no remaining generation uses."
  hp_item "nom · dix" "nom draws a build as it runs; dix lists the package changes between two systems."
  hp_show "Words"
}

HELP_TOPICS=(basics rebuild remote utils apollo machines cli words)
# help_show TOPIC — one page, then ⏎/esc back to the menu, q to quit.
help_show() {
  "help_$1"
  printf '\n  %s %s   %s %s\n' \
    "$(ui_pill "$UI_LINE" " ⏎ " "$UI_FG")" "$(ui_dim "back")" \
    "$(ui_pill "$UI_LINE" " q " "$UI_FG")" "$(ui_dim "quit")"
  (( UI_INTERACTIVE )) || return 0
  ui_term_grab
  ui_read_key
  ui_term_release
  [[ "$UI_KEY" == quit || "$UI_KEY" == eof ]] && bye
  echo
  return 0
}
# help_all — every page, one after another (system-rebuild help).
help_all() {
  local t
  for t in "${HELP_TOPICS[@]}"; do "help_$t"; echo; done
}

menu_help() {
  local last=""
  while :; do
    ui_menu_new
    ui_note "$(ui_dim "what everything in system-rebuild does — pick a topic")"
    ui_gap
    ui_item basics "$I_KEYS" "Getting around" "the home screen, the keys, the colours"
    ui_item rebuild "$I_REBUILD" Rebuild "switch · boot · build · other host" "" "$UI_AQUA"
    ui_item remote "$I_REMOTE" Remote "deploying to the other machines" "" "$UI_BLUE"
    ui_item utils "$I_UTILS" Utilities "sync · update · garbage collect · check" "" "$UI_YELLOW"
    ui_item apollo "$I_APOLLO" Apollo "the rescue + deploy stick" "$(has_apollo || echo "not on this machine")" "$UI_PURPLE"
    ui_item machines "$I_HOSTS" "The machines" "who's who, and how each is deployed"
    ui_item cli "$I_TERM" "Command line" "the same jobs without the menus"
    ui_item words "$I_BOOK" Words "generation, profile, closure, inputs…"
    ui_item_back
    UI_MENU_SEL=$last UI_MENU_HELP=1
    ui_menu "$UI_GREEN" DOTS Help
    last=$UI_CHOICE
    case "$UI_CHOICE" in
      help) help_show basics ;;
      quit) bye ;;
      back) return 0 ;;
      *)    help_show "$UI_CHOICE" ;;
    esac
  done
}

# ── Menus ─────────────────────────────────────────────────────────────────────

# job FUNC [ARGS] — run a job picked from a menu, then offer the menu back.
# It runs in a subshell with errexit on (a bare `f || rc=$?` would switch
# errexit off inside f); a job that cd's or exits only affects itself.
job() {
  local rc
  set +e
  ( set -e; "$@" )
  rc=$?
  set -e
  if ui_keys_wait; then home_screen; return 0; fi
  echo
  exit "$rc"
}
bye() { echo; exit 0; }

# help_and_back — a section menu's last rows: Help (its page; ? opens the same)
# and Back.
help_and_back() {
  ui_gap
  ui_item help "$I_HELP" Help "what each of these does" "?" "$UI_GREEN"
  ui_item back "$UI_I_BACK" Back "" esc "$UI_DIM"
}

menu_main() {
  local last="" h remotes usb
  while :; do
    remotes=""
    for h in "${HOSTS[@]}"; do
      host_info "$h"
      [[ "$h" == "$THIS_HOST" || "$H_MODE" == stick ]] && continue
      peer "$h"
      remotes+="$(ui_dim "$h") $(dot "$P_STATE")  "
    done
    ui_menu_new
    if [[ -n "$THIS_HOST" ]]; then
      ui_item rebuild "$I_REBUILD" Rebuild "$THIS_HOST · this machine" "switch · boot · build" "$UI_AQUA"
    else
      ui_item rebuild "$I_REBUILD" Rebuild "build any host's config here" "" "$UI_AQUA"
    fi
    ui_item remote "$I_REMOTE" Remote "deploy over the tailnet" "$remotes" "$UI_BLUE"
    ui_item utils "$I_UTILS" Utilities "keep the repo and the store tidy" "sync · update · gc" "$UI_YELLOW"
    if has_apollo; then
      peer Apollo
      if [[ -n "$(apollo_mount)" ]]; then usb=$(ui_c "$UI_GREEN" ✔); else usb=$(ui_dim –); fi
      ui_item apollo "$I_APOLLO" Apollo "the rescue + deploy stick" "$(ui_dim stick) $(dot "$P_STATE")  $(ui_dim usb) $usb" "$UI_PURPLE"
    fi
    ui_item help "$I_HELP" Help "what everything here does" "?" "$UI_GREEN"
    ui_item_quit
    UI_MENU_SEL=$last UI_MENU_HELP=1
    ui_menu grad DOTS
    last=$UI_CHOICE
    case "$UI_CHOICE" in
      rebuild) menu_rebuild ;;
      remote)  menu_remote ;;
      utils)   menu_utilities ;;
      apollo)  menu_apollo ;;
      help)    menu_help ;;
      *)       bye ;;
    esac
  done
}

menu_rebuild() {
  local last="" bmeta
  while :; do
    ui_menu_new
    if [[ -n "$THIS_HOST" ]]; then
      host_info "$THIS_HOST"
      gen_info "$H_PROFILE"
      ui_note "$(ui_c "$UI_AQUA" "◆") $(ui_bold "$THIS_HOST")  $(ui_dim "$H_USER-$THIS_HOST · generation ${G_NUM:-?}${G_WHEN:+, built $(ui_ago "$G_WHEN")}")"
      [[ "$H_PROFILE" != system ]] && ui_note "$(ui_dim "profile") $H_PROFILE $(ui_dim "· its own entry under GRUB's System Select")"
      [[ "$FLAKE" == "." ]] || ui_note "$(ui_c "$UI_YELLOW" "!") $(ui_dim "no ~/Dots here — builds") $DOTS_FLAKE $(ui_dim "(main)")"
      ui_gap
      ui_item switch "$I_SWITCH" Switch "build · diff · activate now"
      bmeta="next reboot"; [[ "$H_PROFILE" != system ]] && bmeta="GRUB › $THIS_HOST"
      ui_item boot "$I_BOOT" Boot "build · diff · on next boot" "$bmeta"
      ui_item build "$I_BUILD" Build "build · diff · activate nothing" "$([[ -n "$DOTS" ]] && echo ./result)"
      ui_gap
    else
      ui_note "$(ui_c "$UI_YELLOW" "!") $(uname -n) $(ui_dim "isn't one of") ${HOSTS[*]}"
      ui_gap
    fi
    ui_item other "$I_OTHER" "Other host" "build another machine's config, deploy nothing"
    help_and_back
    UI_MENU_SEL=$last UI_MENU_HELP=1
    ui_menu "$UI_AQUA" DOTS Rebuild
    last=$UI_CHOICE
    case "$UI_CHOICE" in
      help) help_show rebuild ;;
      switch | boot | build) job rebuild "$THIS_HOST" "$UI_CHOICE" ;;
      other) menu_build_other ;;
      quit)  bye ;;
      *)     return 0 ;;
    esac
  done
}

menu_build_other() {
  local h
  ui_menu_new
  ui_note "$(ui_dim "builds the config and diffs it against what that machine runs")"
  ui_gap
  for h in "${HOSTS[@]}"; do
    [[ "$h" == "$THIS_HOST" ]] && continue
    host_info "$h"
    ui_item "$h" "$H_ICON" "$h" "$H_ROLE" "$H_USER-$h"
  done
  help_and_back
  UI_MENU_HELP=1
  ui_menu "$UI_AQUA" DOTS Rebuild "Other host"
  case "$UI_CHOICE" in
    help) help_show rebuild ;;
    back) return 0 ;;
    quit) bye ;;
    *)    job rebuild "$UI_CHOICE" build ;;
  esac
}

menu_remote() {
  local last="" h
  while :; do
    ui_menu_new
    ui_note "$(ui_dim "builds here, copies the closure over the tailnet, activates there")"
    ui_gap
    for h in "${HOSTS[@]}"; do
      host_info "$h"
      [[ "$h" == "$THIS_HOST" || "$H_MODE" == stick ]] && continue
      peer "$h"
      ui_item "$h" "$H_ICON" "$h" "$H_ROLE" \
        "$(case "$P_STATE" in online) ui_c "$UI_GREEN" "● online" ;; offline) ui_c "$UI_RED" "○ offline" ;; missing) ui_dim "◌ not on the tailnet" ;; *) ui_dim "◌ unknown" ;; esac)"
    done
    help_and_back
    UI_MENU_SEL=$last UI_MENU_HELP=1
    ui_menu "$UI_BLUE" DOTS Remote
    last=$UI_CHOICE
    case "$UI_CHOICE" in
      help) help_show remote ;;
      back) return 0 ;;
      quit) bye ;;
      *)    menu_host "$UI_CHOICE" ;;
    esac
  done
}

# menu_host NAME — everything you can do to one remote machine.
menu_host() {
  local name="$1" last="" n
  peer "$name"
  local -a probe=()
  if [[ "$P_STATE" == online ]]; then remote_probe "$name"; probe=("${PROBE_NOTES[@]}"); fi
  while :; do
    host_info "$name"
    peer "$name"
    ui_menu_new
    ui_note "$(peer_status)"
    for n in "${probe[@]}"; do ui_note "$n"; done
    ui_gap
    ui_item switch "$I_SWITCH" Switch "build here, push, activate now"
    ui_item boot "$I_BOOT" Boot "build here, push, activate on its next reboot"
    ui_item build "$I_BUILD" Build "build here and diff — nothing deployed"
    ui_item ssh "$I_SSH" SSH "open a shell on $name" "$H_USER@$H_SSH"
    help_and_back
    UI_MENU_SEL=$last UI_MENU_HELP=1
    ui_menu "$UI_BLUE" DOTS Remote "$name"
    last=$UI_CHOICE
    case "$UI_CHOICE" in
      help) help_show remote ;;
      switch | boot | build) job rebuild "$name" "$UI_CHOICE" ;;
      ssh)   job ssh_to "$name" ;;
      quit)  bye ;;
      *)     return 0 ;;
    esac
  done
}

menu_utilities() {
  local last="" dirty meta
  while :; do
    ui_menu_new
    if [[ -n "$DOTS" ]]; then
      dirty=$(git status --porcelain 2>/dev/null | wc -l)
      if (( dirty )); then meta=$(ui_c "$UI_YELLOW" "● $dirty changed")
      else meta=$(ui_c "$UI_GREEN" "✔ clean"); fi
      ui_item sync "$I_GIT" "Git sync" "commit · pull --rebase · push" "$meta"
      ui_item reset "$I_RESET" "Reset to GitHub" "overwrite ~/Dots with GitHub's main" "$(ui_c "$UI_RED" "asks first")" "$UI_RED"
      ui_item update "$I_UPDATE" "Update inputs" "nix flake update + changelog" \
        "locked $(ui_ago "$(jq -r '.nodes[.nodes.root.inputs.nixpkgs].locked.lastModified // 0' flake.lock 2>/dev/null || echo 0)")"
    else
      ui_item clone "$I_CLONE" "Get the repo" "clone it to ~/Dots, for sync and update" "github"
    fi
    ui_item gc "$I_GC" "Garbage collect" "old generations · store · docker" \
      "$(df -h --output=avail /nix/store 2>/dev/null | tail -1 | tr -d ' ') free"
    ui_item check "$I_CHECK" "Check hosts" "evaluate every host, build nothing" "${#HOSTS[@]} hosts"
    # Sisyphus only: this is rock's second copy of the library, for sending a
    # book to a Kindle. It would be meaningless on Elektra, and on Asgard the
    # source and the destination would be the same machine.
    if [[ "$THIS_HOST" == "Sisyphus" ]]; then
      ui_item books "$I_BOOK" "Sync books" "copy $BOOKS_HOST's ebooks here" \
        "$(find "$BOOKS_DST" -type f 2>/dev/null | wc -l) here"
    fi
    help_and_back
    UI_MENU_SEL=$last UI_MENU_HELP=1
    ui_menu "$UI_YELLOW" DOTS Utilities
    last=$UI_CHOICE
    case "$UI_CHOICE" in
      help) help_show utils ;;
      sync)   job sync_repo ;;
      reset)  job reset_repo ;;
      update) job update_inputs ;;
      clone)  job clone_repo ;;
      gc)     job collect_garbage ;;
      check)  job check_hosts ;;
      books)  job sync_books ;;
      quit)   bye ;;
      *)      return 0 ;;
    esac
  done
}

menu_apollo() {
  local last="" mnt
  while :; do
    peer Apollo
    mnt=$(apollo_mount)
    ui_menu_new
    case "$P_STATE" in
      online)  ui_note "$(ui_dim "stick") $(ui_c "$UI_GREEN" "● booted") $(ui_dim "· $P_PATH · $P_IP")" ;;
      offline) ui_note "$(ui_dim "stick") $(ui_c "$UI_RED" "○ not booted") $(ui_dim "· $(seen_ago "$P_SEEN")")" ;;
      *)       ui_note "$(ui_dim "stick") $(ui_dim "◌ never seen on the tailnet")" ;;
    esac
    if [[ -n "$mnt" ]]; then ui_note "$(ui_dim "usb  ") $(ui_c "$UI_GREEN" "✔ mounted") $(ui_dim "· $mnt")"
    elif [[ -e /dev/disk/by-label/Apollo ]]; then ui_note "$(ui_dim "usb  ") $(ui_c "$UI_YELLOW" "! plugged in, not mounted") $(ui_dim "· udisksctl mount -b /dev/disk/by-label/Apollo")"
    else ui_note "$(ui_dim "usb  ") $(ui_dim "– not plugged in")"; fi
    ui_gap
    ui_item deploy "$I_DEPLOY" Deploy "install onto the booted machine" "$(ui_c "$UI_RED" "wipes its disks")"
    ui_item ssh "$I_SSH" SSH "connect to the booted stick" "apollo-connect"
    ui_item stick "$I_ISO" "Write stick" "write it, or refresh it (keeps its drive part)" "apollo-stick"
    ui_item key "$I_KEY" "Tailnet key" "write the auth key onto the stick" "apollo-key"
    help_and_back
    UI_MENU_SEL=$last UI_MENU_HELP=1
    ui_menu "$UI_PURPLE" DOTS Apollo
    last=$UI_CHOICE
    case "$UI_CHOICE" in
      help) help_show apollo ;;
      deploy) menu_apollo_deploy ;;
      ssh)    job apollo_run SSH "the booted stick" apollo-connect ;;
      stick)  job apollo_run STICK "write the stick" apollo-stick ;;
      key)    job apollo_run KEY "tailnet key → the stick" apollo-key ;;
      quit)   bye ;;
      *)      return 0 ;;
    esac
  done
}

menu_apollo_deploy() {
  local h
  while :; do
    ui_menu_new
    ui_note "$(ui_c "$UI_RED" "$I_WARN  the target must be booted from the stick · INSTALL erases its disks")"
    ui_gap
    for h in "${HOSTS[@]}"; do
      [[ -n "$DOTS" && -f "$DOTS/Hosts/$h/_disko.nix" ]] || continue
      host_info "$h"
      ui_item "$h" "$H_ICON" "$h" "$H_ROLE" "$H_USER-$h · disko$([[ -f "$DOTS/Hosts/$h/facter.json" ]] && echo " + facter")"
    done
    help_and_back
    UI_MENU_HELP=1
    ui_menu "$UI_PURPLE" DOTS Apollo Deploy
    case "$UI_CHOICE" in
      help) help_show apollo ;;
      back) return 0 ;;
      quit) bye ;;
      *)    menu_apollo_mode "$UI_CHOICE" ;;
    esac
  done
}

menu_apollo_mode() {
  local name="$1" key
  host_info "$name"
  key="$H_USER-$name"
  ui_menu_new
  ui_note "$(ui_dim "apollo-deploy") $key $(ui_dim "→ the machine booted from the stick")"
  ui_gap
  ui_item dry "$I_DRY" "Dry run" "print the disk script, change nothing"
  ui_item vm "$I_VM" "VM test" "apply the layout in a throwaway VM"
  ui_gap
  ui_item install "$I_WARN" "INSTALL" "erase its disks, install $name" "you type $name" "$UI_RED"
  help_and_back
  UI_MENU_HELP=1
  ui_menu "$UI_PURPLE" DOTS Apollo Deploy "$name"
  case "$UI_CHOICE" in
    help)    help_show apollo ;;
    dry)     job apollo_run DRY-RUN "$key" apollo-deploy --dry-run "$key" ;;
    vm)      job apollo_run VM-TEST "$key" apollo-deploy --vm-test "$key" ;;
    install) job apollo_run INSTALL "$key" apollo-deploy "$key" ;;
    quit)    bye ;;
    *)       return 0 ;;
  esac
}

# ── Entry ─────────────────────────────────────────────────────────────────────
usage() {
  echo "Usage: system-rebuild USER SYSTEM [--boot|--build] [--target HOST]"
  echo "   or: system-rebuild            (the full-screen app)"
  echo "   or: system-rebuild --classic  (the inline menus instead)"
  echo "   or: system-rebuild help       (what every menu item does)"
  echo "SYSTEM is one of: ${HOSTS[*]}. This machine${THIS_HOST:+ ($THIS_HOST)} rebuilds in place;"
  echo "any other is built here and pushed over the tailnet."
}

CLASSIC=""
case "${1:-}" in
  help) help_all; exit 0 ;;
  -h | --help) usage; exit 0 ;;
  --classic) CLASSIC=1; shift ;;
esac

if [[ -z "${1:-}" ]]; then
  FROM_MENU=1
  (( UI_INTERACTIVE )) || { usage; exit 2; }
  if [[ -z "$CLASSIC" && "${TERM:-dumb}" != dumb ]] && command -v system-rebuild-tui >/dev/null 2>&1; then
    exec system-rebuild-tui
  fi
  home_screen
  menu_main
fi

# CLI: system-rebuild USER SYSTEM [--boot|--build] [--target HOST]
system="${2:-}"
action="switch"
target=""
shift 2 2>/dev/null || true
while [[ $# -gt 0 ]]; do
  case "$1" in
    --boot) action="boot" ;;
    # --test kept as an alias: it always meant "build only" here, never
    # nixos-rebuild's own `test`.
    --build|--test) action="build" ;;
    --target) target="${2:-}"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) ui_err "unknown option: $1"; exit 2 ;;
  esac
  shift
done
[[ -n "$system" ]] || { usage; exit 2; }
host_info "$system" || { ui_err "unknown system '$system' — one of: ${HOSTS[*]}"; exit 2; }
rebuild "$system" "$action" "$target"
