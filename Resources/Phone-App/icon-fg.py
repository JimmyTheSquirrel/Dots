"""The adaptive icon's foreground: an app's square icon.svg drawn 77dp wide in
the middle of Android's 108dp layer. A launcher's mask shows about the middle
72dp, so the icon's own square edge stays just outside it whatever the shape,
and art kept in the icon's middle 80% (62dp) stays inside. Run by
Modules/Server/_phone-app.nix.

    python3 icon-fg.py icon.svg > fg.svg
"""
import re
import sys

GROW = 108 / 77          # the layer, in icon widths
PAD = (GROW - 1) / 2     # the margin each side

src = open(sys.argv[1], encoding="utf-8").read()
start = src.index("<svg")
open_end = src.index(">", start) + 1
close = src.rindex("</svg>")
tag, inner = src[start:open_end], src[open_end:close]

m = re.search(r'viewBox="([^"]+)"', tag)
if not m:
    sys.exit("icon-fg: the icon needs a viewBox")
x, y, w, h = (float(v) for v in m.group(1).replace(",", " ").split())

sys.stdout.write(
    '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" '
    f'viewBox="0 0 {w * GROW:g} {h * GROW:g}">'
    f'<g transform="translate({w * PAD - x:g} {h * PAD - y:g})">{inner}</g></svg>\n'
)
