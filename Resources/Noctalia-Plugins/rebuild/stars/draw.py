"""The rebuild panel's pictures: python3 draw.py PLUGIN

Modules/Desktop/rebuild-panel.nix runs this as the panel is built, so nothing it
makes is in the repo: PLUGIN/stars/*.svg, and PLUGIN/lib/figures.luau, which tells
lib/stars.luau how they fit together. What it draws is in figures.py.

noctalia has no canvas, but it draws an SVG itself (librsvg). So a figure that keeps
still is one picture. One whose lines travel is a picture of its stars, which never
change, laid over lines that stars.luau makes out of boxes.
"""
import sys
from math import cos, dist, pi, sin
from pathlib import Path

from figures import FIGURES, ICON, travel

# ── how a figure is drawn ─────────────────────────────────────────────────────
# One drawing for every size, on purpose: bold and simple, also where it's large. This is
# how high it is in the machines' menu, where it was drawn, and all of these are its pixels.
HEIGHT = 76
PAD = 22                                                              # kept round it, for the light of its stars
LINE = 1.05
SIZES = 0, 1.1, 1.45, 1.95, 2.45, 2.45                                # how large a star is


class Cut:
    """One figure on its picture: s wide and HEIGHT high, with PAD round it."""

    def __init__(self, figure):
        stars = figure["stars"]
        xs, ys = [p[0] for p in stars.values()], [p[1] for p in stars.values()]
        scale = HEIGHT / (max(ys) - min(ys))
        self.at = {n: (PAD + (x - min(xs)) * scale, PAD + (y - min(ys)) * scale, size) for n, (x, y, size) in stars.items()}
        self.s = (max(xs) - min(xs)) * scale
        self.h = HEIGHT / self.s
        self.w, self.high = self.s + 2 * PAD, HEIGHT + 2 * PAD
        self.stars = [p for p in self.at.values() if p[2]]
        self.lines = [(self.at[a], self.at[b], t0, t1) for a, b, t0, t1 in travel(figure)]
        self.ring = "ring" in figure and (*self.at[figure["ring"][0]][:2], figure["ring"][1] * scale)


# ── drawing ───────────────────────────────────────────────────────────────────
N = lambda v: f"{v:.2f}".rstrip("0").rstrip(".")

# How the light round a star falls away: distance from the middle, strength.
FADE = (0, .62), (.14, .3), (.32, .11), (.6, .03), (1, 0)


def svg(w, h, *body):
    return "\n".join([f'<svg xmlns="http://www.w3.org/2000/svg" width="{N(w)}" height="{N(h)}" viewBox="0 0 {N(w)} {N(h)}">',
                      *[b for b in body if b], "</svg>", ""])


def glow(color):
    return ('<radialGradient id="g">' + "".join(
        f'<stop offset="{o}" stop-color="{color}" stop-opacity="{a}"/>' for o, a in FADE) + "</radialGradient>")


def ball(x, y, r, fill, more=""):
    return f'<circle cx="{N(x)}" cy="{N(y)}" r="{N(r)}" fill="{fill}"{more}/>'


def points(x, y, n, a, fill, alpha, more=""):
    """A four-pointed star, n from its middle to a point, a wide at the waist."""
    c = [f"{N(x + u)} {N(y + v)}" for u, v in ((-n, 0), (-a, -a), (0, -n), (a, -a), (n, 0), (a, a), (0, n), (-a, a))]
    return (f'<path d="M{c[0]}Q{c[1]} {c[2]}Q{c[3]} {c[4]}Q{c[5]} {c[6]}Q{c[7]} {c[0]}Z" fill="{fill}" '
            f'fill-opacity="{alpha}"{more}/>')


# How a figure looks: its stars, its lines and how strong, the light round it.
# fine · need (it needs something) · away (hollow)
LOOKS = {
    "fine": ("#f1f6fa", "#cfe6f3", .58, "#cfe6f3"), "need": ("#ffdf9c", "#f2c46d", .52, "#f2c46d"),
    "away": ("#76858f", "#cfe6f3", .24, None),
    # and on a light theme, where nothing glows
    "fine-day": ("#24313b", "#3d5160", .58, None), "need-day": ("#8a5a08", "#a8741a", .58, None),
    "away-day": ("#94a1ab", "#3d5160", .24, None),
}


def figure(c, look, lines=True):
    """A figure, or only its stars. All its lines are one stroke, so they're no brighter where two of them meet."""
    star, line, strong, light = LOOKS[look]
    away, d = look.startswith("away"), ""
    for a, b, *_ in c.lines if lines else ():                         # to a hollow star's edge only, or they'd show through it
        cut = .9 / dist(a[:2], b[:2]) if away else 0
        u, v = SIZES[a[2]] * cut, 1 - SIZES[b[2]] * cut
        if u < v:
            d += "M" + "L".join(f"{N(a[0] + (b[0] - a[0]) * w)} {N(a[1] + (b[1] - a[1]) * w)}" for w in (u, v))
    drawn = f' stroke="{line}" stroke-width="{LINE}" stroke-opacity="{strong}" stroke-linecap="round"'
    out = [light and glow(light), d and f'<path d="{d}" fill="none"{drawn}/>', c.ring and ball(*c.ring, "none", drawn)]
    if light:
        out += [ball(x, y, SIZES[z] * [0, 5.5, 7, 7.5, 8, 8.5][z], "url(#g)", ' fill-opacity=".85"') for x, y, z in c.stars]
    edge = f' stroke="{star}" stroke-width=".78" stroke-opacity=".85" stroke-linejoin="round"'
    for x, y, z in c.stars:
        r = SIZES[z]
        if away:
            out.append(points(x, y, r * 3.2, r * .4, "none", 0, edge) if z == 5 else ball(x, y, r * .9, "none", edge))
            continue
        if z == 5:
            out.append(points(x, y, r * 3.4, r * .36, star, .9))
        out.append(ball(x, y, r * (.8 if z == 5 else 1), star))
    return svg(c.w, c.high, *out)


# ── the sky ───────────────────────────────────────────────────────────────────
# Each page has a sky of its own, because stars belong only where the page is
# bare: none behind a card, a list, a line of words, or inside a figure, where one
# would look like a part of it. Coordinates are the panel's own 1240 x 820, and
# panel.luau lays the picture over the whole of it. Most stars are faint and small,
# a few bright with a glow, from a fixed seed, so it is the same sky every time.
W, H, COUNT, SEED = 1240, 820, 760, 1969
SIDE = 316                                    # the machines' menu: no stars in it
MAIN = 344, 868                               # where a page starts, and how wide it is
CORNER = (1180, 0, W, 62)                     # the close button


def outline(c, x, y, w, h, px, py, ax=0.5, room=26):
    """The outline round a figure in a room of the panel's, as S.fig puts it there (lib/stars.luau)."""
    s = min(w - 2 * px, (h - 2 * py) / c.h)
    left, top = x + px + (w - 2 * px - s) * ax, y + py + (h - 2 * py - s * c.h) / 2
    pts = sorted({(round(left + (p[0] - PAD) * s / c.s + room * cos(a * pi / 4), 1),
                   round(top + (p[1] - PAD) * s / c.s + room * sin(a * pi / 4), 1))
                  for p in c.at.values() for a in range(8)})

    def half(pts):
        out = []
        for p in pts:
            while len(out) > 1 and ((out[-1][0] - out[-2][0]) * (p[1] - out[-2][1])
                                    <= (out[-1][1] - out[-2][1]) * (p[0] - out[-2][0])):
                out.pop()
            out.append(p)
        return out[:-1]
    return half(pts) + half(pts[::-1])


def sky(where, clear, outlines=()):
    s, bins, glows = SEED, {}, []

    def r():
        nonlocal s
        s = s * 16807 % 2147483647
        return s / 2147483647

    inside = lambda x, y, box, m=0: box[0] - m < x < box[2] + m and box[1] - m < y < box[3] + m
    within = lambda x, y, ring: all((bx - ax) * (y - ay) >= (by - ay) * (x - ax)
                                    for (ax, ay), (bx, by) in zip(ring, ring[1:] + ring[:1]))
    for _ in range(COUNT):
        x, y, q = r() * W, r() * H, r() ** 4
        if (not any(inside(x, y, b) for b in where) or any(inside(x, y, b, 6) for b in clear)
                or any(within(x, y, o) for o in outlines)):
            continue
        if q > 0.8:
            glows.append(ball(round(x), round(y), 9 + 7 * q, "url(#g)", ' fill-opacity=".7"'))
        bins.setdefault(min(9, int(q * 10)), []).append(f"M{x:.1f} {y:.1f}h.01")
    dots = []
    for lv, pts in sorted(bins.items()):
        q = (lv + 0.5) / 10
        dots.append(f'<path d="{"".join(pts)}" fill="none" stroke="#f1f6fa" stroke-linecap="round" '
                    f'stroke-width="{1.7 + 2.6 * q:.2f}" stroke-opacity="{.3 + .6 * q:.2f}"/>')
    return svg(W, H, glow("#cfe6f3"), *glows, *dots)


def skies(cuts):
    """name → its picture. The rooms are the ones panel.luau gives the figures: move one there and move it here."""
    x, wide = MAIN
    top = (SIDE + 8, 6, W - 8, 292)
    out = {"page": sky([(SIDE + 8, 6, W - 8, 62)], [CORNER, (x - 8, 14, x + 126, 62)]),            # Repo, History, Help
           "waiting": sky([(8, 8, W - 8, H - 8)], [CORNER, (260, 524, 980, H)],                    # before the first look
                          [outline(cuts["Sisyphus"], 360, 259.5, 520, 260, 40, 34)])}
    for name, c in cuts.items():                                      # its name on the left, its figure on the right
        high, low = (260, (SIDE + 8, 556, W - 8, H - 8)) if name == "Apollo" else (194, (SIDE + 8, 676, 552, H - 8))
        out[f"machine-{name}"] = sky([(SIDE + 8, 6, W - 8, high + 20), low], [CORNER, (x - 8, high / 2 - 49, x + 324, high / 2 + 91)],
                                     [outline(c, x + 308, 16, 560, high, 40, 22, 0.62)])
        out[f"home-{name}"] = sky([top], [CORNER, (x + 502, 34, 1214, 292)], [outline(c, x, 16, 512, 262, 40, 34)])
    hosts = [n for n in cuts if n != "Apollo"]
    for skip in (*hosts, None):                                       # Home: two of them, or all three, over their names
        some = [(i, n) for i, n in enumerate(n for n in hosts if n != skip)]
        room = wide / len(some)
        if len(some) == 2:
            clear, figures = [(SIDE, 206, W, 292)], [outline(cuts[n], x + room * i, 28, room - 20, 176, 34, 24) for i, n in some]
        else:                                                         # smaller and higher while each has a button under it
            clear = [(x + room * (i + .5) - 100, 166, x + room * (i + .5) + 100, 292) for i, _ in some]
            figures = [outline(cuts[n], x + room * i, y, room, h, 34, 24) for i, n in some for y, h in ((29, 172), (22, 134))]
        out["home-" + "-".join(n for _, n in some)] = sky([top], [CORNER, *clear], figures)
    return out


# ── all of it ─────────────────────────────────────────────────────────────────

def lua(v):
    if isinstance(v, dict):
        return "{ " + ", ".join((k if k.isidentifier() else f'["{k}"]') + f" = {lua(w)}" for k, w in v.items()) + " }"
    if isinstance(v, (list, tuple)):
        return "{ " + ", ".join(map(lua, v)) + " }"
    return f'"{v}"' if isinstance(v, str) else str(v).lower() if isinstance(v, bool) else f"{v:.4f}".rstrip("0").rstrip(".")


def main(plugin):
    stars, cuts, figures = plugin / "stars", {name: Cut(fig) for name, fig in FIGURES.items()}, {}
    for name, c in cuts.items():
        for look in LOOKS:
            (stars / f"{name}-{look}.svg").write_text(figure(c, look))
            if not look.startswith("away"):                           # one that's off keeps still
                (stars / f"{name}-{look}-stars.svg").write_text(figure(c, look, lines=False))
        part = lambda v: v / c.s                                      # everything as a part of the figure's width
        figures[name] = {"h": c.h, "w": part(c.w), "tall": part(c.high), "pad": part(PAD), "lines": [
            [part(a[0] - PAD), part(a[1] - PAD), part(b[0] - PAD), part(b[1] - PAD), t0, t1] for a, b, t0, t1 in c.lines]}
    names, at = skies(cuts), ICON["stars"]
    for name, text in names.items():
        (stars / f"sky-{name}.svg").write_text(text)
    rows = [*(f"  {name} = {lua(f)}," for name, f in figures.items()), "}", "",
            f"M.height, M.line = {HEIGHT}, {LINE}",
            "M.icon = " + lua({"size": 24, "thick": 1.1, "dots": [p for p in at.values() if p[2]],
                               "lines": [[*at[a][:2], *at[b][:2], t0, t1] for a, b, t0, t1 in travel(ICON)]}),
            "M.looks = " + lua({look: of[1:3] for look, of in LOOKS.items()}),
            "M.skies = " + lua({name: True for name in names}), "", "return M", ""]
    (plugin / "lib/figures.luau").write_text(
        "--!nonstrict\n-- Written by stars/draw.py as the panel is built: how its pictures fit together, and\n"
        "-- where the lines go: from x, y, to x, y, from when, to when.\nlocal M = {}\n\nM.figures = {\n" + "\n".join(rows))


if __name__ == "__main__":
    main(Path(sys.argv[1]))
