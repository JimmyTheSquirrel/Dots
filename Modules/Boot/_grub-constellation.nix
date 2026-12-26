# Sisyphus's GRUB menu: seven stars joined by hairlines, large, in a sky of
# fainter ones, with the list beside it as stars on a thread.
# (A helper, imported by path: import-tree skips paths containing "/_".)
#
# "Big sky", the last of four looks rock compared as real GRUB screenshots
# (2026-12-25: "The last one with just some more stars"). The words and where
# they sit are Resources/Rainglass/grub/constellation/theme.txt; this draws the
# pictures. The seven stars are in ./_constellation.nix; the boot splash had the
# same ones until it became the stag (2026-12-26).
#
# sky.png is used twice: behind the menu, and as GRUB's own background
# (grub.nix, splashImage), so after Enter the words go and the stars stay while
# the kernel loads.
{ pkgs, lib }:
let
  inherit (import ./_constellation.nix) stars links starColour lineColour;

  scale = 2.7;        # against the sizes in _constellation.nix
  midX = 1770;        # the figure's middle, on 2560x1080
  midY = 700;
  fieldStars = 620;   # the small ones around it

  # The list: every entry is a star, threaded to the one above.
  # ⚠ These two are theme.txt's item_height and item_spacing.
  itemHeight = 42;
  itemSpacing = 6;
  dotX = 9;           # the thread's middle; theme.txt's menu starts 9 px early

  str = toString;
  at = s: { x = midX + s.x * scale; y = midY + s.y * scale; inherit (s) r; };
  big = map at stars;

  glow = ''
    <radialGradient id="glow">
      <stop offset="0" stop-color="${lineColour}" stop-opacity="0.62"/>
      <stop offset="0.14" stop-color="${lineColour}" stop-opacity="0.30"/>
      <stop offset="0.32" stop-color="${lineColour}" stop-opacity="0.11"/>
      <stop offset="0.6" stop-color="${lineColour}" stop-opacity="0.03"/>
      <stop offset="1" stop-color="${lineColour}" stop-opacity="0"/>
    </radialGradient>
  '';
  svg = name: w: h: body: pkgs.writeText "grub-constellation-${name}.svg" ''
    <svg xmlns="http://www.w3.org/2000/svg" width="${str w}" height="${str h}">
      ${body}
    </svg>
  '';

  # The small stars, the same ones every build: the numbers come from a fixed
  # sequence, not from a clock. Most are faint and a few are bright.
  field = pkgs.writeText "grub-constellation-field.awk" ''
    function rnd() { seed = (seed * 16807) % 2147483647; return seed / 2147483647 }
    BEGIN {
      seed = 20261225
      n = split(big, B, " ")
      for (made = 0; made < count; ) {
        x = rnd() * 2560; y = rnd() * 1080; q = rnd(); q = q * q * q
        # Not under the words, and only faint ones in the column they are in.
        words = x > 180 && x < 900
        if (words && ((y > 145 && y < 300) || (y > 370 && y < 480) || (y > 915 && y < 1000))) continue
        if (words && y > 300 && y < 915) q = q * 0.15
        # Not crowding the figure's own stars.
        near = 0
        for (i = 1; i < n; i += 2) if ((x - B[i])^2 + (y - B[i + 1])^2 < 900) near = 1
        if (near) continue
        made++
        if (q > 0.8) printf "<circle cx=\"%.1f\" cy=\"%.1f\" r=\"%.1f\" fill=\"url(#glow)\" fill-opacity=\"0.7\"/>\n", x, y, 9 + 7 * q
        printf "<circle cx=\"%.1f\" cy=\"%.1f\" r=\"%.2f\" fill=\"%s\" fill-opacity=\"%.2f\"/>\n", x, y, 0.8 + 1.3 * q, colour, 0.2 + 0.65 * q
      }
    }
  '';

  figure = lib.concatMapStrings (l: let
    a = builtins.elemAt big (builtins.elemAt l 0);
    b = builtins.elemAt big (builtins.elemAt l 1);
  in ''
    <line x1="${str a.x}" y1="${str a.y}" x2="${str b.x}" y2="${str b.y}" stroke="${lineColour}" stroke-opacity="0.42" stroke-width="2"/>
  '') links + lib.concatMapStrings (s: ''
    <circle cx="${str s.x}" cy="${str s.y}" r="${str (s.r * 10)}" fill="url(#glow)"/>
    <circle cx="${str s.x}" cy="${str s.y}" r="${str (s.r * 1.45)}" fill="${starColour}"/>
  '') big;

  # The thread stops 11 px short of each star.
  thread = y1: y2: ''<line x1="${str dotX}" y1="${str y1}" x2="${str dotX}" y2="${str y2}" stroke="${lineColour}" stroke-opacity="0.38" stroke-width="1.6"/>'';
  dotY = itemHeight / 2;
  up = itemSpacing + dotY - 11;   # from an entry's top up to the star above
  dot = name: r: colour: opacity: halo: svg name 40 itemHeight ''
    ${glow}
    ${thread 0 (dotY - 11)}
    ${lib.optionalString halo ''<circle cx="${str dotX}" cy="${str dotY}" r="17" fill="url(#glow)"/>''}
    <circle cx="${str dotX}" cy="${str dotY}" r="${str r}" fill="${colour}" fill-opacity="${str opacity}"/>
  '';

  # A loading bar, still, with the light on it: the one the splash had when it
  # had the seven stars.
  bar = svg "bar" 520 2 ''
    <linearGradient id="light">
      <stop offset="0" stop-color="${lineColour}" stop-opacity="0"/>
      <stop offset="0.25" stop-color="${lineColour}" stop-opacity="0.25"/>
      <stop offset="0.5" stop-color="${starColour}"/>
      <stop offset="0.75" stop-color="${lineColour}" stop-opacity="0.25"/>
      <stop offset="1" stop-color="${lineColour}" stop-opacity="0"/>
    </linearGradient>
    <rect width="520" height="2" fill="${lineColour}" fill-opacity="0.2"/>
    <rect x="234" width="230" height="2" fill="url(#light)"/>
  '';
in
pkgs.runCommand "constellation-grub-theme" {
  nativeBuildInputs = [ pkgs.grub2 pkgs.imagemagick pkgs.librsvg pkgs.gawk ];
} ''
  export HOME=$TMPDIR
  mkdir -p $out
  cp ${../../Resources/Rainglass/grub/constellation/theme.txt} $out/theme.txt

  # ⛔ PNG32 on every picture: one GRUB reads as 16 bits a channel comes out in
  # the wrong colours.
  draw() { rsvg-convert "$1" -o t.png && magick t.png "PNG32:$out/$2.png"; }

  {
    echo '<svg xmlns="http://www.w3.org/2000/svg" width="2560" height="1080">'
    cat ${pkgs.writeText "glow" glow}
    echo '<rect width="2560" height="1080" fill="#000"/>'
    gawk -v count=${str fieldStars} -v colour='${starColour}' \
      -v big='${lib.concatMapStringsSep " " (s: "${str s.x} ${str s.y}") big}' -f ${field}
    cat ${pkgs.writeText "figure" figure}
    echo '</svg>'
  } > sky.svg
  draw sky.svg sky

  draw ${dot "item" 3.2 lineColour 0.55 false} item_w
  draw ${dot "sel" 5.2 starColour 1 true} sel_w
  draw ${svg "thread" 40 up (thread 0 up)} item_nw
  cp $out/item_nw.png $out/sel_nw.png
  # Empty, but they have to be there: GRUB sizes the entry from its slices.
  for s in item sel; do
    magick -size 8x${str up} xc:none PNG32:$out/''${s}_n.png
    magick -size 8x8 xc:none PNG32:$out/''${s}_c.png
  done
  draw ${bar} bar

  # -n is the FAMILY; theme.txt asks for "<family> Regular <size>".
  body="${pkgs.orbitron}/share/fonts/opentype/Orbitron Light.otf"
  grub-mkfont -s 44 -n "Rainglass Head" -o $out/head-44.pf2 ${../../Resources/Fonts/Anurati-Regular.otf}
  grub-mkfont -s 18 -n "Rainglass"      -o $out/body-18.pf2 "$body"
  grub-mkfont -s 26 -n "Rainglass"      -o $out/body-26.pf2 "$body"
  grub-mkfont -s 16 -n "Rainglass Mono" -o $out/mono-16.pf2 ${pkgs.dejavu_fonts}/share/fonts/truetype/DejaVuSansMono.ttf
''
