"""The panel's pictures: python3 sky.py, run by hand, writes the SVGs beside it.
noctalia draws an SVG itself (librsvg), so a whole sky is one picture to the
panel instead of a couple of hundred pieces.

Each page has a sky of its own, because stars belong only where the page is
bare: none behind a card, a list or a line of words. Coordinates are the
panel's own 1240 x 820; panel.luau lays the picture over the whole of it.
Most stars are faint and small, a few bright with a glow, from a fixed seed, so
running it again draws the same sky.

glow-ice and glow-amber are the light round a constellation's star
(lib/stars.luau), white-blue, and amber for a machine that needs something. The
beams are one piece of the light that runs along its lines, fading out to both
ends: laid at a third of their length they add up to an even line. Ink and umber
are the same two on a light theme.
"""
from math import cos, pi
from pathlib import Path

W, H, N, SEED = 1240, 820, 760, 1969
SIDE = 316                                    # the machines' menu: no stars in it
CORNER = (1180, 0, W, 62)                     # the close button

# name → (where stars may be, where they may not)
SKIES = {
    # Home while something builds: the figure on the left, words on the right.
    "building": ([(SIDE + 8, 6, W - 8, 296)], [CORNER, (846, 34, 1214, 292)]),
    # Home when nothing runs: figures over their names.
    "quiet": ([(SIDE + 8, 6, W - 8, 292)], [CORNER, (SIDE, 206, W, 292)]),
    # Repo, History and Help: a strip beside the title.
    "page": ([(SIDE + 8, 6, W - 8, 62)], [CORNER, (336, 14, 470, 62)]),
    # A machine: its name on the left, its figure on the right, a list under them.
    "machine": ([(SIDE + 8, 6, W - 8, 214), (SIDE + 8, 676, 552, H - 8)], [CORNER, (336, 48, 668, 188)]),
}


# How the light round a star falls away: distance from the middle, strength.
FADE = (0, .62), (.14, .3), (.32, .11), (.6, .03), (1, 0)


def glow(color: str) -> str:
    return ('<radialGradient id="g">' + "".join(
        f'<stop offset="{o}" stop-color="{color}" stop-opacity="{a}"/>' for o, a in FADE) + "</radialGradient>")


def sky(where, clear) -> str:
    s, bins, glows = SEED, {}, []

    def r() -> float:
        nonlocal s
        s = s * 16807 % 2147483647
        return s / 2147483647

    inside = lambda x, y, box, m=0: box[0] - m < x < box[2] + m and box[1] - m < y < box[3] + m
    for _ in range(N):
        x, y, q = r() * W, r() * H, r() ** 4
        if not any(inside(x, y, b) for b in where) or any(inside(x, y, b, 6) for b in clear):
            continue
        if q > 0.8:
            glows.append(f'<circle cx="{x:.0f}" cy="{y:.0f}" r="{9 + 7 * q:.0f}" fill="url(#g)" fill-opacity=".7"/>')
        bins.setdefault(min(9, int(q * 10)), []).append(f"M{x:.1f} {y:.1f}h.01")
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">',
           glow("#cfe6f3"), *glows]
    for lv, pts in sorted(bins.items()):
        q = (lv + 0.5) / 10
        out.append(f'<path d="{"".join(pts)}" fill="none" stroke="#f1f6fa" stroke-linecap="round" '
                   f'stroke-width="{1.7 + 2.6 * q:.2f}" stroke-opacity="{.3 + .6 * q:.2f}"/>')
    return "\n".join([*out, "</svg>", ""])


HERE = Path(__file__).parent
for name, (where, clear) in SKIES.items():
    (HERE / f"{name}.svg").write_text(sky(where, clear))
for name, color in {"glow-ice": "#cfe6f3", "glow-amber": "#f2c46d"}.items():
    (HERE / f"{name}.svg").write_text('<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128">'
                                      + glow(color) + '<circle cx="64" cy="64" r="64" fill="url(#g)"/></svg>\n')

BEAM = 96, 16                                 # a third of it, top to bottom, is the line itself
for name, color in {"ice": "#ffffff", "amber": "#fff0cc", "ink": "#0b1118", "umber": "#5e3c03"}.items():
    w, h = BEAM
    fade = "".join(f'<stop offset="{i / 12:.3f}" stop-color="{color}" stop-opacity="{.85 * cos(pi * (i / 12 - .5)) ** 2:.3f}"/>'
                   for i in range(13))
    (HERE / f"beam-{name}.svg").write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">'
        f'<linearGradient id="b">{fade}</linearGradient>'
        f'<rect y="3.4" width="{w}" height="9.2" fill="url(#b)" fill-opacity=".45"/>'
        f'<rect y="4.6" width="{w}" height="6.8" fill="url(#b)"/></svg>\n')
