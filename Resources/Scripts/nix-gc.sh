# nix-gc — the do-it-now clean-up: every old version, then everything in the
# store only they used. Packaged by Modules/Shell/deploy-tools.nix (lib/ui.sh
# prepended; writeShellApplication: errexit/nounset/pipefail on, shellcheck at
# build time). Also in system-rebuild. The gentle version is automatic: the
# weekly nix.gc + nix.optimise and the journald cap in Modules/Core/base.nix.
#
# ⚠ It also runs where it isn't installed: the app sends this same text to the
# other machines over ssh (collect_garbage in Resources/Rebuild/rebuild/jobs.py),
# and Asgard has no deploy-tools. So nothing here may need more than bash,
# coreutils, nix and sudo.
#
# It was `nix-collect-garbage -d`, optimise and prune until 2026-12-25, when rock
# noticed old versions still there afterwards. Three things outlived every run:
#   - Home Manager's own old versions: root's -d never looks in a home directory.
#   - The boot menu's lines for what had just been deleted, and their kernels on
#     /boot: only the bootloader's installer clears those.
#   - The newest version in EVERY profile, used or not, and whatever a link still
#     points at. Those are for you to decide, so it ends by listing them.
profiles=/nix/var/nix/profiles
state=${XDG_STATE_HOME:-$HOME/.local/state}
booted=$(readlink -f /run/booted-system || true)
rc=0      # a step that fails is reported at the end; the rest still run

# version LINK — "Version 12 - Elektra", as the boot menu writes it.
version() {
  local n=${1%-link}
  if [[ $(readlink "$1") =~ -nixos-system-(.+)-[0-9]{2}\.[0-9]{2} ]]; then
    printf 'Version %s - %s' "${n##*-}" "${BASH_REMATCH[1]}"
  else
    printf '%s' "${1##*/}"
  fi
}

# trim PROFILE [sudo] — delete every version in it but the newest, and the one
# this machine was started from. After a Next boot, or a switch it hasn't been
# restarted since, that is the last one known to start (and its files can't go
# while it runs anyway).
trim() {
  local p=$1 newest link n old=(); shift
  [[ -L $p && $p != *-link ]] || return 0
  newest=$(readlink "$p")
  for link in "$p"-*-link; do
    n=${link#"$p"-}; n=${n%-link}
    [[ $n =~ ^[0-9]+$ && ${link##*/} != "${newest##*/}" ]] || continue
    if [[ $link -ef $booted && ! $p -ef $booted ]]; then
      ui_info "$(version "$link") stays: this machine was started from it. It can go after a restart."
    else
      old+=("$n")
    fi
  done
  (( ${#old[@]} )) || return 0
  ui_info "${p##*/}"
  "$@" nix-env -p "$p" --delete-generations "${old[@]}" || rc=1
}

# The password first, so a wrong one stops it before anything has changed.
sudo true || { ui_err "nothing was changed"; exit 1; }

ui_step "Deleting every old version"
# Home Manager kept a list of versions of its own until 25.11 (2026-03-24 here).
# The system pins the live one now, so what is left of that list is all old.
hm=$state/nix/profiles/home-manager
live=$state/home-manager/gcroots/current-home
if [[ -L $hm && -e $live && ! $hm -ef $live ]]; then
  old=("$hm"-*-link)
  rm -f "$hm" "${old[@]}"
  ui_info "Home Manager's old versions: ${#old[@]}"
fi
for p in "$state"/nix/profiles/*; do trim "$p"; done
for p in "$profiles"/{system,default,system-profiles/*,per-user/*/*}; do trim "$p" sudo; done

# Before the collection, so the menu never lists a version whose files are gone.
# The menu starts with whichever version was set last; Switch and Next boot both
# set one. ⚠ Not /run/current-system: that would undo a Next boot.
ui_step "Writing the boot menu again"
last="" stale=""
for p in "$profiles"/{system,system-profiles/*}; do
  [[ -L $p && $p != *-link ]] || continue
  if [[ -z $last ]] || (( $(stat -c %Y "$p") > $(stat -c %Y "$last") )); then last=$p; fi
done
sudo "$last/bin/switch-to-configuration" boot || stale=1

ui_step "Collecting garbage"
sudo nix-collect-garbage || rc=1

# GRUB's installer copies the kernels it needs onto /boot before it deletes the
# ones it doesn't, so on a full /boot it fails, and so does every rebuild. Its
# files carry their store hash: with the deleted versions out of the store, the
# ones that match nothing are theirs. Clear those and write the menu again.
if [[ -n $stale ]]; then
  ui_step "Clearing their kernels off /boot, then writing the boot menu again"
  dead=()
  mapfile -t kernels < <(sudo ls /boot/kernels 2>/dev/null)
  for f in "${kernels[@]}"; do
    compgen -G "/nix/store/${f:0:32}-*" >/dev/null || dead+=("/boot/kernels/$f")
  done
  (( ! ${#dead[@]} )) || sudo rm -f "${dead[@]}" || rc=1
  if ! sudo "$last/bin/switch-to-configuration" boot; then
    ui_warn "the boot menu may still list deleted versions, until a rebuild rewrites it"
    rc=1
  fi
fi

ui_step "Optimising the store (hard-linking duplicates)"
sudo nix-store --optimise || rc=1

# Wolf is the only Docker user (Sisyphus). Asgard runs its containers under
# PODMAN (virtualisation.oci-containers.backend = "podman"), so a docker-only
# check found nothing there and the step silently did nothing — prune whichever
# engine the machine actually has.
#
# ⚠ `system prune -f` only, never `image prune -af`: -a removes every image not
# attached to a running container, which on Sisyphus eats the Wolf images.
for engine in docker podman; do
  if command -v "$engine" >/dev/null 2>&1; then
    ui_step "Pruning stopped containers, dangling images, unused networks ($engine)"
    sudo "$engine" system prune -f || rc=1
  fi
done

# What still holds on to the store, and how to let go of it: other machines'
# versions, builds waiting at their review, ./result links. Left out: what is
# running, the versions kept above, Home Manager's live one, and anything put in
# a profile on purpose.
left=()
while IFS= read -r line; do
  link=${line%% -> *}; link=${link//\"/}
  [[ $link -ef $last || $link -ef $booted ]] && continue
  how="rm $(printf %q "$link")"
  case $link in
    "$profiles"/system*)
      what=$(version "$link")
      p=${link%-*-link}      # gone already? then only this link is left of it
      if [[ -L $p ]]; then how="sudo rm $p{,${link#"$p"}}"; else how="sudo $how"; fi ;;
    /proc/* | /run/* | '{'* | */nix/profiles/* | */home-manager/gcroots/* | */flake-registry.json) continue ;;
    */system-rebuild/kept/*) what="a build of ${link##*/}, waiting at its review" ;;
    *) what=${line##*/}; what=${what#*-} ;;
  esac
  left+=("$what" "$(stat -c %.10y "$link" 2>/dev/null || true)" "$how")
done < <(nix-store --gc --print-roots 2>/dev/null)
if (( ${#left[@]} )); then
  ui_step "Still on the disk, because something points at it"
  for (( i = 0; i < ${#left[@]}; i += 3 )); do
    ui_info "${left[i]}  $(ui_dim "${left[i + 1]}")"
    printf '      %s\n' "$(ui_dim "${left[i + 2]}")"
  done
  ui_info "Don't need one? Run the line under it, then clean up again."
fi

(( rc == 0 )) || { ui_err "some of that didn't work: it says so above"; exit 1; }
ui_ok "store cleaned"
