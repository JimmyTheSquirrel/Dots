# The GRUB menu, with every line saying what it boots.
# (A helper, imported by path: import-tree skips paths containing "/_".)
#
#   Version 512 - Sisyphus
#   Older versions
#     Version 511 - Sisyphus   20 Nov 2026
#     Version 12 - Elektra   1 Apr 2026
#
# NixOS's own installer calls the first line "NixOS" whatever it is, then writes
# a submenu for the default profile and one for every profile on the disk. So a
# menu could not say whether the last switch was Sisyphus or somebody else's
# system built here (rock, 2026-12-25: "i cant tell from that if that rebuild
# switch was for Sisyphus or if I locally built elektra"). It has no option for
# any of that, so this runs right after it (`extraInstallCommands`), on the
# grub.cfg it has just written:
#
#   - The name comes from the system the entry really boots (its init= path is
#     /nix/store/…-nixos-system-<name>-26.05…), never from the profile's name or
#     from the machine this runs on. That is what makes it true.
#   - The submenus become ONE list, newest first, ten at most, without the
#     system already on the first line.
#   - Anything else in the menu (os-prober's Windows, say) is left as it is.
#
# ⚠ Both GRUB modules use it, Sisyphus's and Elektra's: the menu is written by
# the system being switched TO, so Elektra built on Sisyphus's disk would
# otherwise put the plain "NixOS" back.
#
# ⛔ Don't drop the list to one line: it is how a build that won't start is
# undone without the USB stick.
#
# Nothing here can cost a boot. The new menu replaces NixOS's only if GRUB's own
# checker accepts it; otherwise NixOS's stays, and it says so.
{ pkgs, lib }:
let
  rename = pkgs.writeText "name-grub-menu.awk" ''
    # The line that closes the block opened on line i (entries have braces too).
    function closing(i,   depth) {
      for (; i <= NR; i++) {
        if (L[i] ~ /\{$/) depth++
        else if (L[i] ~ /^[ \t]*\}$/ && --depth == 0) return i
      }
      print "a block never closes" > "/dev/stderr"; bad = 1; exit 1
    }
    # The system lines a to b boot: its store path, and its name in NAME.
    function system_in(a, b,   m) {
      for (; a <= b; a++)
        if (match(L[a], /init=(\/nix\/store\/[^\/ ]+-nixos-system-(.+)-[0-9][0-9]\.[0-9][0-9][^\/ ]*)\/init/, m)) { NAME = m[2]; return m[1] }
      NAME = "NixOS"; return ""
    }
    function day(d,   p) { split(d, p, "-"); return (p[3] + 0) " " substr("JanFebMarAprMayJunJulAugSepOctNovDec", p[2] * 3 - 2, 3) " " p[1] }
    # Line i with the title between its first quotes replaced.
    function titled(i, title,   q) { q = index(L[i], "\""); return substr(L[i], 1, q) title substr(L[i], q + index(substr(L[i], q + 1), "\"")) }

    { L[NR] = $0 }

    END {
      if (bad) exit 1
      for (i = 1; i <= NR; i++) {
        if (L[i] ~ /^submenu "NixOS - (All configurations|Profile .*)"/) {
          if (!list) list = i
          skip[i] = closing(i)
          for (j = i + 1; j < skip[i]; j++) {
            if (!match(L[j], /"NixOS - Configuration ([0-9]+)[^"]*\(([0-9]+-[0-9]+-[0-9]+) - [^"]*\)"/, m)) continue
            n++; from[n] = j; to[n] = closing(j); num[n] = m[1]; date[n] = m[2]
            path[n] = system_in(j, to[n]); name[n] = NAME; j = to[n]
          }
          i = skip[i]
        } else if (!top && L[i] ~ /^menuentry "NixOS"/) {
          top = i; now = system_in(i, closing(i)); title = NAME
        }
      }
      if (!top || now == "") { print "no NixOS entry" > "/dev/stderr"; exit 1 }

      # Newest first; the same day keeps the order NixOS had them in.
      for (i = 1; i <= n; i++) {
        for (j = i; j > 1 && date[at[j - 1]] < date[i]; j--) at[j] = at[j - 1]
        at[j] = i
      }
      for (i = 1; i <= n; i++) if (path[at[i]] == now) { title = "Version " num[at[i]] " - " title; break }
      seen[now] = 1

      for (i = 1; i <= NR; i++) {
        if (i == top) print titled(i, title)
        else if (!(i in skip)) print L[i]
        else {
          if (i == list) {
            shown = 0
            for (j = 1; j <= n && shown < 10; j++) {
              k = at[j]; if (path[k] in seen) continue
              seen[path[k]] = 1
              if (!shown++) print "submenu \"Older versions\" --class submenu {"
              for (l = from[k]; l <= to[k]; l++) {
                # A version with specialisations is a submenu of its own; what
                # follows the number there (" - Default") is kept.
                if (match(L[l], /"NixOS - Configuration [0-9]+( - [^"(]*[^"( ])?( \([^"]*\))?"/, m))
                  print titled(l, "Version " num[k] " - " name[k] m[1] (m[2] == "" ? "" : "   " day(date[k])))
                else print L[l]
              }
            }
            if (shown) print "}"
          }
          i = skip[i]
        }
      }
    }
  '';
in
pkgs.writeShellScript "name-grub-menu" ''
  export PATH=${lib.makeBinPath [ pkgs.coreutils pkgs.gawk pkgs.grub2 ]}
  menu=''${1:-/boot/grub/grub.cfg}

  if awk -f ${rename} "$menu" > "$menu.new" \
    && grub-script-check "$menu.new" \
    && mv "$menu.new" "$menu"
  then :
  else
    rm -f "$menu.new"
    echo "note: left the boot menu as NixOS wrote it (Modules/Boot/_name-menu.nix)" >&2
  fi
  exit 0
''
