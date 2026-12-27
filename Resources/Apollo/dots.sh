# dots — the stick's ~/Dots. Packaged by Hosts/Apollo/system.nix.
#
#   dots            where ~/Dots came from, and what has changed in it
#   dots sync       make it a clone of GitHub's main (your changes come along)
#
# and, run by the stick's own boot units (not by hand):
#   dots snapshot   lay the copy baked into the stick down as ~/Dots
#   dots boot-sync  `dots sync`, but only when that copy is untouched and
#                   GitHub answers — so a fresh boot with a network ends up on
#                   main, and one without still has the dots
#
# The snapshot is the repo's tracked files as they were when the stick was
# written (/etc/apollo/dots, a store path). It becomes a git repo on a branch of
# its own, `snapshot`, which is never deleted: if the stick was written from
# work that never reached GitHub, it is still there after a sync.
dir="$HOME/Dots"
snap=/etc/apollo/dots
url=https://github.com/JimmyTheSquirrel/Dots.git

meta() { grep -o "\"$1\":\"[^\"]*\"" /etc/apollo/dots.json | cut -d'"' -f4; }

lay_down() {
  [ -e "$dir" ] && return 0
  local tmp="$dir.tmp" rev date
  rev=$(meta rev)
  date=$(meta date)
  rm -rf "$tmp"
  # --preserve=mode keeps the executable bits; the store's files are
  # read-only, so give the owner write back afterwards.
  cp -r --preserve=mode "$snap/." "$tmp"
  chmod -R u+w "$tmp"
  git -C "$tmp" init -q -b snapshot
  git -C "$tmp" add -A
  # A neutral author: this commit is the snapshot itself, not anyone's work,
  # and it only lives on the `snapshot` branch.
  git -C "$tmp" -c user.name="Apollo stick" -c user.email=apollo@localhost \
    commit -q -m "The dots as baked into the stick (${rev:0:12}, ${date:0:8})"
  git -C "$tmp" remote add origin "$url"
  mv "$tmp" "$dir"
}

sync() {
  local quiet="${1:-}"
  cd "$dir" || { echo "no ~/Dots"; return 1; }
  if [ "$(git branch --show-current)" != snapshot ]; then
    [ -n "$quiet" ] || echo "~/Dots is already a clone of GitHub ($(git branch --show-current)) — git pull to update it."
    return 0
  fi
  local dirty=""
  [ -n "$(git status --porcelain)" ] && dirty=1
  if [ -n "$quiet" ] && [ -n "$dirty" ]; then
    return 0   # boot-sync never touches changed files
  fi
  [ -n "$quiet" ] || echo "fetching GitHub's main…"
  if ! timeout 120 git fetch -q origin main 2>/dev/null; then
    [ -n "$quiet" ] || echo "couldn't reach GitHub — ~/Dots stays the stick's copy."
    return 0
  fi
  if [ -n "$dirty" ]; then
    git stash push -q -u -m "changes made on the stick"
  fi
  git checkout -q -B main origin/main
  if [ -n "$dirty" ]; then
    # The stash's base is the snapshot commit, so this is a 3-way merge onto
    # main even though the two histories are unrelated.
    if git stash pop -q; then
      echo "your changes came along onto main."
    else
      echo "your changes clash with GitHub's main — they're kept in 'git stash list'."
    fi
  fi
  [ -n "$quiet" ] || echo "~/Dots is now GitHub's main ($(git log -1 --format='%h, %cr')). The stick's copy is the 'snapshot' branch."
}

show() {
  if [ ! -d "$dir/.git" ]; then
    echo "~/Dots isn't there yet — run: dots snapshot"
    return 0
  fi
  cd "$dir" || return 1
  local branch
  branch=$(git branch --show-current)
  if [ "$branch" = snapshot ]; then
    echo "~/Dots is the copy baked into the stick: $(meta rev | cut -c1-12), $(meta date | cut -c1-8)."
    echo "'dots sync' makes it a clone of GitHub's main (needs the network)."
  else
    echo "~/Dots is a clone of GitHub: $branch, $(git log -1 --format='%h %s (%cr)')."
  fi
  local changed
  changed=$(git status --porcelain | wc -l)
  [ "$changed" -gt 0 ] && echo "$changed file(s) changed since — git status."
  echo "Pushing needs a login first: gh auth login (it lasts until the next reboot)."
}

case "${1:-}" in
  "")        show ;;
  sync)      lay_down; sync ;;
  snapshot)  lay_down ;;
  boot-sync) lay_down; sync quiet ;;
  *) echo "usage: dots [sync]"; exit 2 ;;
esac
