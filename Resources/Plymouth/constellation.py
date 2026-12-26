"""The boot splash's pictures: python3 constellation.py STARS HOST HIGH DY OUT

Modules/Boot/plymouth.nix runs this as the splash is built, then makes PNGs of
the SVGs, because plymouth loads nothing else. STARS is the rebuild panel's
stars folder: the machines' constellations are in its draw.py, which draws them
for both, so the figure and the light through it are the panel's own. Here they
are larger, with finer lines and more steps. HIGH is the figure's height and DY
how far its middle is from the middle of the screen.

OUT gets:
    figure.svg        the whole figure
    cover.svg         black with a soft left edge, which hides what the light
                      hasn't got to yet, the first time it goes through
    part-<i>.svg      the light: the bits of line at each of its steps, then the
                      stars that have their turn together
    geometry.script   where they go, from the middle of the screen, and when
"""
import re
import sys
from math import ceil, floor
from pathlib import Path

sys.path.insert(0, sys.argv[1])
import draw

HOST, HIGH, DY, OUT = sys.argv[2], float(sys.argv[3]), float(sys.argv[4]), Path(sys.argv[5])
BOLD = 0.75                 # its stars and lines, against the panel's at this size
STEPS = 48                  # the light's steps across the lines
SOFT = 40                   # the cover's edge, in pixels
SPARE = 6                   # how many steps the cover starts before the figure, and ends after it

c = draw.Cut(getattr(draw, HOST.lower())(), size=HIGH, bold=BOLD, steps=STEPS)
left, top = -round(c.w / 2), round(DY - c.high / 2)                   # the drawing's corner, from the middle of the screen


def write(name, text, around):
    """A picture with nothing empty round it, and where its corner goes. around: x, y, how much room that place needs."""
    x, y = floor(min(x - r for x, _, r in around)), floor(min(y - r for _, y, r in around))
    w, h = ceil(max(x + r for x, _, r in around)) - x, ceil(max(y + r for _, y, r in around)) - y
    (OUT / f"{name}.svg").write_text(re.sub(r'width="[^"]*" height="[^"]*" viewBox="[^"]*"',
                                            f'width="{w}" height="{h}" viewBox="{x} {y} {w} {h}"', text, count=1))
    return left + x, top + y, w, h


def front(u):
    """Where the light is u of the way through: its x along the top of the drawing (it leans, see draw.LEAN)."""
    a, b = -c.w, 2 * c.w + draw.LEAN * c.high
    for _ in range(40):
        m = (a + b) / 2
        a, b = (m, b) if c.when((m, 0)) < u else (a, m)
    return a


on_lines = [(*p[:2], 4.5 * c.j + 1) for _, line in c.lines for p in line]
fx, fy, fw, fh = write("figure", draw.figure(c, "fine"), on_lines + [(x, y, 8.5 * c.radius(z)) for x, y, z in c.stars])

parts = []                                                            # x, y, when the light gets there
for i in range(STEPS + 1):
    bits = [p for _, line in c.lines for bit in c.between(line, (i - 1) / STEPS, (i + 1) / STEPS) for p in bit]
    if bits:
        parts.append((*write(f"part-{len(parts)}", draw.run(c, i, "ice"), [(*p, 4.5 * c.j + 1) for p in bits])[:2], i / STEPS))
lines = len(parts)
for at, some in draw.turns(c):
    parts.append((*write(f"part-{len(parts)}", draw.flare(c, some, "ice"),
                         [(x, y, max(9.5 * c.radius(z), 10 * c.k)) for x, y, z in some])[:2], at))

slant = draw.LEAN * fh                                                # how much further left the light is at the figure's foot
wide = ceil(fw + slant + SOFT)
(OUT / "cover.svg").write_text(draw.svg(
    wide, fh, f'<linearGradient id="g" gradientUnits="userSpaceOnUse" x1="0" x2="{SOFT}" y1="0" y2="0" '
    f'gradientTransform="matrix(1 0 {-draw.LEAN} 1 {slant:.2f} 0)"><stop offset="0" stop-opacity="0"/><stop offset="1"/></linearGradient>',
    f'<rect width="{wide}" height="{fh}" fill="url(#g)"/>'))
# front() is along the top of the drawing, and the cover begins at the figure's own top, fy - top below it
cover = [left + front((i - SPARE) / STEPS) - draw.LEAN * (fy - top) - slant - SOFT / 2 for i in range(STEPS + 2 * SPARE + 1)]

(OUT / "geometry.script").write_text("\n".join([
    "# Written by Resources/Plymouth/constellation.py as the splash is built.",
    f"steps = {STEPS};", f"figure_x = {fx};", f"figure_y = {fy};", f"line_count = {lines};", f"part_count = {len(parts)};",
    *[f"part_x[{i}] = {x}; part_y[{i}] = {y}; part_at[{i}] = {at:.4f};" for i, (x, y, at) in enumerate(parts)],
    f"cover_spare = {SPARE};", f"cover_count = {len(cover)};",
    *[f"cover_x[{i}] = {x:.1f};" for i, x in enumerate(cover)], ""]))
