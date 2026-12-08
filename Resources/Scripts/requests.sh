# requests — Kit-Kat's requests list (the dashboards' Requests card), from a terminal.
#
#   requests              the list: the same numbered text the Requests page's
#                         Copy gives (newest first, who asked and when)
#   requests done 1 3     take numbers 1 and 3 off the list
#   requests done all     take everything in the last listing off
#   requests undo         put back what the last `done` took off
#   requests --json       the raw list
#
# For rock, and for Claude Code running on this machine: asked for "the
# requests", Claude runs `requests` and works from that; `requests done N`
# takes an entry off her card as well as yours (CLAUDE.md → Requests).
#
# The numbers are the LAST LISTING's, saved in ~/.cache/requests-last, not the
# list as it is now: if she adds one between your `requests` and your `done`,
# nothing shifts under you, and `done` never touches an entry you haven't seen.
#
# The backend is requests-list on Asgard (:9561, Claude/requests.md) — tailnet
# only, so this works from a tailnet machine and NOT from a cloud session.
# Writes carry `X-Dash: 1`, the header the backend wants from every write (its
# guard against a stray web page; from curl it's just a header). Each write is
# idempotent, so trying the next name after a timeout can't do anything twice.

HOSTS=${REQUESTS_HOSTS:-"asgard asgard-1 100.126.205.100"}
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}"
LAST="$CACHE/requests-last"
UNDO="$CACHE/requests-undo.json"

die() { echo "requests: $*" >&2; exit 1; }

# GET path, or POST path body. Prints the answer. A name that doesn't connect
# moves on to the next; any HTTP answer at all is the answer.
api() {
  local path=$1 body=${2:-} h
  for h in $HOSTS; do
    if [ -n "$body" ]; then
      curl -sS --max-time 6 -X POST -H 'X-Dash: 1' -H 'Content-Type: application/json' \
        --data "$body" "http://$h:9561$path" 2>/dev/null && return 0
    else
      curl -sS --max-time 6 "http://$h:9561$path" 2>/dev/null && return 0
    fi
  done
  die "can't reach requests-list on Asgard (tried: $HOSTS). It is tailnet-only."
}

# The answer to a write: say what happened, or fail with the server's words.
check() {
  jq -e '.ok == true' >/dev/null <<<"$1" || die "$(jq -r '.error // "that didn'"'"'t work"' <<<"$1" 2>/dev/null || echo "an answer that isn't JSON")"
}

case "${1:-list}" in
  list)
    state=$(api /state)
    mkdir -p "$CACHE"
    # Newest first, like both dashboards; the ids in that order are what `done` numbers.
    jq -r '.items | sort_by(-.at, .id) | .[].id' <<<"$state" > "$LAST"
    jq -r --argjson now "$(date +%s)" '
      def day: strflocaltime("%-d %b") + (if strflocaltime("%Y") == ($now | strflocaltime("%Y")) then "" else strflocaltime(" %Y") end);
      (.items | sort_by(-.at, .id)) as $l
      | if ($l | length) == 0 then "Nothing on the list."
        else "Requests from the dashboards (\($now | strflocaltime("%-d %b %Y")))\n\n" +
          ([$l | to_entries[] | ("\(.key + 1). ") as $n | ($n | length) as $w | ([range($w)] | map(" ") | add) as $pad
            | $n + (.value.text | gsub("\n"; "\n" + $pad)) + "\n" + $pad + "(\(.value.by // "Someone"), \(.value.at | day))"]
           | join("\n\n"))
        end' <<<"$state"
    ;;

  --json)
    api /state | jq .
    ;;

  done)
    shift
    [ $# -gt 0 ] || die "which ones? requests done 1 3 (numbers from the last \`requests\`), or requests done all"
    [ -s "$LAST" ] || die "list them first with \`requests\`, then: requests done N"
    mapfile -t seen < "$LAST"
    pick=()
    if [ "$1" = all ]; then
      [ "${#seen[@]}" -gt 0 ] || die "the last listing was empty"
      pick=("${seen[@]}")
    else
      for n in "$@"; do
        [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -ge 1 ] && [ "$n" -le "${#seen[@]}" ] \
          || die "$n isn't a number from the last listing (1 to ${#seen[@]})"
        pick+=("${seen[n-1]}")
      done
    fi
    res=$(api /items/remove "$(jq -cn '{ids: $ARGS.positional | unique}' --args "${pick[@]}")")
    check "$res"
    mkdir -p "$CACHE"
    jq -c '.removed' <<<"$res" > "$UNDO"
    jq -r --argjson asked "$(printf '%s\n' "${pick[@]}" | sort -u | wc -l)" '
      (.removed | length) as $n
      | "Took \($n) off the list (\(.state.items | length) left):",
        (.removed[] | "  - " + (.text | split("\n")[0])),
        (if $n < $asked then "\($asked - $n) of them had already been taken off." else empty end),
        "requests undo puts them back."' <<<"$res"
    ;;

  undo)
    [ -s "$UNDO" ] && [ "$(jq 'length' "$UNDO")" -gt 0 ] || die "nothing to undo"
    res=$(api /items/restore "$(jq -c '{items: .}' "$UNDO")")
    check "$res"
    jq -r '"Put \(.restored | length) back on the list."' <<<"$res"
    : > "$UNDO"
    ;;

  -h|--help|help)
    cat <<'HELP'
requests              the list: the same numbered text the Requests page's Copy gives
requests done 1 3     take numbers 1 and 3 (from the last listing) off the list
requests done all     take everything in the last listing off
requests undo         put back what the last `done` took off
requests --json       the raw list
HELP
    ;;

  *)
    die "unknown: $1 (requests, requests done N, requests undo, requests --json)"
    ;;
esac
