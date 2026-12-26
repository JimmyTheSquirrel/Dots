"""The rebuild panel's pictures: python3 draw.py PLUGIN

Modules/Desktop/rebuild-panel.nix runs this as the panel is built, so nothing it
makes is in the repo: PLUGIN/stars/*.svg, and PLUGIN/lib/figures.luau, which
tells lib/stars.luau how they fit together. Resources/Plymouth/constellation.py
draws the boot splash with it too, so a figure is the same drawing in both.

noctalia has no canvas, but it draws an SVG itself (librsvg), so a whole figure
is one picture to it. The light that goes through it from left to right is a set
of them too: one for every star or few that have their turn together, and one for
every STEPS-th of the way with the bits of line the light is on just then. Lit
one after another they are a steady light, going from star to star.

A line is a list of points, straight from one to the next, or a curve through
them:
    (x, y)              a bend
    (x, y, size)        a star, 1 small to 4 the brightest, 5 the four-pointed one
"""
import sys
from bisect import bisect_right
from math import cos, dist, pi, radians, sin
from pathlib import Path


# ── the figures ───────────────────────────────────────────────────────────────

def sisyphus():
    """A stag, with a star between its antlers."""
    return {
        "lines": [
            (2, False, [(-72, -36, 1), (-67, -46, 1), (-50, -58, 1), (-26, -65, 1), (-38, -48, 1), (-30, -30, 1), (-14, -18, 2),
                        (16, -14, 1), (46, -18, 2), (62, -12, 1), (57, -2, 1), (54, 14, 1), (65, 34, 1), (58, 70, 1), (50, 70),
                        (52, 38, 1), (36, 19, 1), (4, 23, 1), (-8, 40, 1), (-8, 70, 1), (-16, 70), (-20, 40, 1), (-28, 16, 1),
                        (-42, -6, 1), (-50, -27, 1), (-72, -36)]),
            (2, False, [(-28, 16), (-50, 24, 1), (-44, 44, 1)]),
            # its antlers
            (2, True, [(-44, -60), (-28, -80, 1), (0, -92, 1), (20, -110, 1), (24, -138, 3)]),
            (2, False, [(-28, -80), (-18, -110, 2)]),
            (2, False, [(0, -92), (36, -92, 1)]),
            (2, False, [(20, -110), (48, -122, 2)]),
            (2, True, [(-54, -56), (-70, -76, 1), (-96, -88, 1), (-114, -108, 1), (-116, -136, 3)]),
            (2, False, [(-70, -76), (-76, -108, 2)]),
            (2, False, [(-96, -88), (-128, -86, 1)]),
            (2, False, [(-114, -108), (-140, -118, 2)]),
        ],
        "loose": [(-54, -45, 1), (-47, -132, 5)],
    }


def elektra():
    """A cat that has nearly caught a star. A leap is where the light goes without a
    line: from that star to its paw."""
    return {
        "lines": [
            (2, False, [(-32, -88, 1), (-26, -100, 1), (-19, -117, 3), (-7, -102.5, 1), (9, -110, 3),
                        (9, -89, 1), (8, -69, 1), (18, -53, 2), (28, -34, 1), (32, -15, 1), (28, -1, 2),
                        (46, 3, 1), (63, -2, 1), (74, -15, 2), (74, -28, 1), (64, -35, 3)]),
            (2, False, [(-32, -88), (-28, -77, 1), (-17, -72, 1), (-19, -61, 1), (-37, -72, 1), (-48, -90, 1),
                        (-56, -98, 2), (-61, -87, 1), (-46, -62, 2), (-29, -47, 1), (-24, -28, 2), (-25, -8, 1),
                        (-34, 0, 2), (-14, 1, 1), (-11, -20, 1), (-1, -39, 1)]),
            (1, False, [(28, -1), (-3, 2, 2), (4, -10, 1), (3, -24, 1), (12, -36, 2), (28, -34)]),
        ],
        "loose": [(-76, -119, 5), (-17, -91, 2)],
        "leaps": [[(-76, -119), (-56, -98)]],
    }


def asgard():
    """The world tree, with stars for leaves."""
    limbs = [
        (2, [(-96, 17, 2), (-80, 13), (-63, 8), (-46, 3), (-30, -4), (-17, -15), (-11, -31), (-12, -48), (-23, -61),
             (-38, -71), (-54, -77), (-71, -80), (-88, -82, 1)]),
        (1, [(-54, -77), (-72, -107, 1)]),
        (1, [(-63, 8), (-75, 29, 2)]),
        (2, [(-53, 32, 2), (-40, 22), (-27, 12), (-14, 1), (-9, -15), (-6, -31), (-6, -48), (-11, -64), (-20, -78),
             (-30, -92), (-40, -105), (-50, -118, 1)]),
        (1, [(-30, -92), (-62, -109, 1)]),
        (2, [(-13, 37, 2), (-11, 20), (-5, 4), (-3, -13), (-2, -30), (-2, -47), (-4, -64), (-5, -82), (-8, -99), (-13, -115),
             (-19, -131, 1)]),
        (2, [(94, 17, 2), (78, 13), (61, 8), (45, 3), (30, -4), (17, -15), (11, -31), (12, -47), (22, -60),
             (36, -70), (52, -77), (68, -81), (85, -83, 1)]),
        (1, [(52, -77), (69, -104, 1)]),
        (1, [(61, 8), (71, 29, 2)]),
        (2, [(55, 32, 2), (41, 22), (28, 13), (15, 2), (9, -14), (6, -30), (6, -47), (10, -63), (19, -77),
             (29, -91), (40, -104), (51, -116, 1)]),
        (1, [(29, -91), (62, -110, 1)]),
        (2, [(16, 37, 2), (11, 20), (5, 4), (3, -13), (2, -31), (2, -48), (3, -65), (7, -82), (12, -99), (15, -116),
             (19, -133, 1)]),
    ]
    leaves = [
        (-53, -61, 1), (-68, -52, 2), (-64, -71, 1), (-102, -71, 3), (-116, -78, 1), (-32, -87, 1),
        (-52, -90, 3), (-90, -92, 1), (-102, -94, 2), (-121, -103, 2), (-15, -84, 2), (-106, -122, 3),
        (-25, -99, 1), (-82, -116, 1), (-71, -129, 1), (-88, -129, 1), (-32, -111, 1), (-17, -110, 1),
        (5, -99, 2), (-72, -150, 1), (-48, -143, 3), (14, -87, 1), (20, -72, 1), (-60, -146, 1),
        (0, -123, 2), (-30, -148, 1), (-23, -159, 1), (38, -65, 2), (28, -106, 1), (-9, -153, 1),
        (39, -92, 2), (4, -148, 1), (28, -121, 2), (0, -161, 4), (49, -81, 1), (60, -75, 1),
        (65, -59, 3), (30, -153, 2), (68, -93, 1), (60, -144, 2), (82, -50, 1), (83, -105, 3),
        (73, -134, 1), (96, -79, 2), (83, -126, 1), (101, -97, 1), (91, -140, 1), (108, -107, 1),
        (118, -80, 1), (114, -118, 1), (127, -98, 3),
    ]
    return {"lines": [(w, True, p) for w, p in limbs], "loose": leaves}


def apollo():
    """A key with the sun for its bow."""
    at = lambda r, a: (r * cos(radians(a)), r * sin(radians(a)))
    rays = []
    for i in range(12):
        rays += [(*at(38 if i % 2 else 47, 30 * i), 3 if i == 6 else 1 if i % 2 else 2), at(27, 30 * i + 15)]
    ring = [at(18.5, 15 + 30 * i) for i in range(12)]
    end = (60.5, 0)                                                   # where the collar opens into the shaft's two sides
    return {
        "lines": [
            (2, False, [*rays, rays[0][:2]]),
            (1, True, [*ring, ring[0]]),
            (2, False, [(47, 0), (49.5, 0), (55, -9, 1), end]),
            (2, False, [(49.5, 0), (55, 9, 1), end]),
            (2, False, [end, (67.5, -4.2), (98, -4.2, 1), (134, -4.2, 1), (172, -4.2, 1), (196, -4.2), (201, 0, 3)]),
            (2, False, [end, (67.5, 4.2), (116, 4.2, 1), (152, 4.2, 1), (152, 40.2, 2), (165, 40.2, 1), (165, 4.2, 1),
                        (176, 4.2, 1), (176, 29.2, 1), (189, 29.2, 2), (189, 4.2, 1), (196, 4.2), (201, 0)]),
        ],
        "loose": [(0, 0, 5)], "tilt": -30,
    }


# Sisyphus's again for the bar and the logo, where the figure would be a smudge: the
# same stag with far fewer lines, w by h, the long ones on whole pixels so they stay
# sharp. Dots are x, y, how big. lib/stars.luau draws it out of boxes, because it
# takes the bar's colour and noctalia can't tint a picture.
ICON = {
    "w": 24, "h": 24,
    "lines": [
        [(7.6, 12), (10.4, 9.5), (13.8, 8.4)],
        [(13.8, 8.4), (12.4, 11), (14.6, 13.5), (20.4, 13.5), (22.4, 15), (21.4, 17.6), (22.5, 20), (21.9, 23.5)],
        [(7.6, 12), (10.4, 12.9), (13.2, 18), (14.5, 23.5)],
        [(13.2, 18), (16.4, 17.5), (21.4, 17.6)],
        [(12.4, 16.8), (9.8, 18.2), (10.6, 21)],
        # its antlers
        [(11.4, 9.2), (13.2, 6.8), (17, 5.4), (18.5, 1.2)], [(13.2, 6.8), (13.8, 3.4)], [(17, 5.4), (20.8, 4.6)],
        [(10, 9.8), (8, 7.2), (4.4, 5.8), (3, 1.2)], [(8, 7.2), (7.6, 3.4)], [(4.4, 5.8), (0.8, 5)],
    ],
    "dots": [(18.5, 1.4, 1.1), (3, 1.4, 1.1), (10.7, 2.2, 1.6), (14.5, 23.3, 0.8), (21.9, 23.3, 0.8)],
}


# ── how a figure is drawn ─────────────────────────────────────────────────────
# One drawing for every size, on purpose: bold and simple, also where it's large.
STEPS = 24                                                            # the pictures it takes the light to cross the lines
HEIGHT = 124                                                          # a figure is drawn this high
LEAN = 0.3                                                            # the light is a little sooner higher up: it goes down an upright line, not all of it at once


class Cut:
    """One figure, drawn `size` high. Everything here is in the picture's own pixels, and s is how wide the figure is in it.
    bold is for its stars and lines, steps for the light's. (The boot splash's are larger, finer and more.)"""

    def __init__(self, fig, size=HEIGHT, bold=1, steps=STEPS):
        t = radians(fig.get("tilt", 0))
        turn = lambda p: (p[0] * cos(t) - p[1] * sin(t), p[0] * sin(t) + p[1] * cos(t), *p[2:])
        lines = [(w, curved, [turn(p) for p in pts]) for w, curved, pts in fig["lines"]]
        loose = [turn(p) for p in fig["loose"]]
        drawn = [self.trace(curved, pts) for _, curved, pts in lines]
        every = [p for line in drawn for p in line] + loose
        x0, y0 = min(p[0] for p in every), min(p[1] for p in every)
        wide, high = max(p[0] for p in every) - x0, max(p[1] for p in every) - y0
        self.h = high / wide
        self.s = s = size / self.h
        self.steps = steps
        self.k = bold * (size / 76) ** 0.9                            # 76 high, in the machines' menu, is where it was drawn
        self.j = bold * (size / 76) ** 0.8
        self.line = {1: 0.88 * self.j, 2: 1.05 * self.j}
        self.pad = 22 * self.k
        put = lambda p: (self.pad + (p[0] - x0) * s / wide, self.pad + (p[1] - y0) * s / wide, *p[2:])
        self.w, self.high = s + 2 * self.pad, s * self.h + 2 * self.pad
        self.lines = [(w, [put(p) for p in line]) for (w, _, _), line in zip(lines, drawn)]
        self.stars = [put(p) for p in [q for _, _, pts in lines for q in pts if len(q) > 2] + loose]
        self.leaps = [[put(turn(p)) for p in leap] for leap in fig.get("leaps", ())]
        lean = lambda p: p[0] + LEAN * p[1]
        ends = [lean(p) for p in [q for _, line in self.lines for q in line] + self.stars]
        first, far = min(ends), max(ends) - min(ends)
        self.place = lambda p: (lean(p) - first) / far
        turns = sorted(map(self.place, self.stars))
        self.even = [(0, 0), *((at, (i + 0.5) / len(turns)) for i, at in enumerate(turns)), (1, 1)]

    def when(self, p):
        """When the light gets to a place, 0 at the left to 1 at the right: half by where it is, and half by how
        many stars have had their turn by then, so they come at an even beat."""
        at = self.place(p)
        i = min(bisect_right(self.even, (at, 2)), len(self.even) - 1)
        (a, u), (b, v) = self.even[i - 1], self.even[i]
        return (at + u + (v - u) * (at - a) / ((b - a) or 1)) / 2

    def radius(self, size):
        return self.k * [0, 1.05, 1.4, 1.9, 2.4, 2.4][size]

    @staticmethod
    def trace(curved, pts, n=5):
        """A line as the points it is drawn through; the ones it was given keep their size."""
        if not curved:
            return pts
        shut, last = pts[0][:2] == pts[-1][:2], len(pts) - 1

        def way(i):                                                   # which way the curve goes through point i
            a = pts[i - 1] if i else pts[-2] if shut else None
            b = pts[i + 1] if i < last else pts[1] if shut else None
            if not a or not b:
                return None
            d = dist(a[:2], b[:2]) or 1
            return (b[0] - a[0]) / d, (b[1] - a[1]) / d

        out = []
        for i in range(last):
            a, b, ta, tb = pts[i], pts[i + 1], way(i), way(i + 1)
            g = dist(a[:2], b[:2]) * 0.36
            c = ta and (a[0] + ta[0] * g, a[1] + ta[1] * g)
            e = tb and (b[0] - tb[0] * g, b[1] - tb[1] * g)
            c = c or (e and ((a[0] + e[0]) / 2, (a[1] + e[1]) / 2)) or a
            e = e or ((b[0] + c[0]) / 2, (b[1] + c[1]) / 2)
            out.append(a)
            for k in range(1, n):
                u, v = k / n, 1 - k / n
                out.append(tuple(v ** 3 * a[q] + 3 * v * v * u * c[q] + 3 * v * u * u * e[q] + u ** 3 * b[q] for q in (0, 1)))
        return out + [pts[-1]]

    def between(self, line, t0, t1):
        """The bits of a line the light is on from t0 to t1."""
        bits, last = [], None
        for p, q in zip(line, line[1:]):
            a, b = self.when(p), self.when(q)
            if a == b:
                u, v = (0, 1) if t0 <= a <= t1 else (0, 0)
            else:
                u, v = sorted((min(1, max(0, (t0 - a) / (b - a))), min(1, max(0, (t1 - a) / (b - a)))))
            if v - u < 1e-6:
                last = None
                continue
            c, d = [(p[0] + (q[0] - p[0]) * w, p[1] + (q[1] - p[1]) * w) for w in (u, v)]
            if last and dist(last, c) < 0.01:
                bits[-1].append(d)
            else:
                bits.append([c, d])
            last = d
        return bits


# ── drawing ───────────────────────────────────────────────────────────────────
N = lambda v: f"{v:.2f}".rstrip("0").rstrip(".")
path = lambda pts: "M" + "L".join(f"{N(p[0])} {N(p[1])}" for p in pts)

# How the light round a star falls away: distance from the middle, strength.
FADE = (0, .62), (.14, .3), (.32, .11), (.6, .03), (1, 0)
FLARE = (0, .8), (.1, .5), (.22, .24), (.42, .08), (.68, .02), (1, 0)


def svg(w, h, *body):
    return "\n".join([f'<svg xmlns="http://www.w3.org/2000/svg" width="{N(w)}" height="{N(h)}" viewBox="0 0 {N(w)} {N(h)}">',
                      *[b for b in body if b], "</svg>", ""])


def glow(color, fade=FADE, name="g"):
    return (f'<radialGradient id="{name}">' + "".join(
        f'<stop offset="{o}" stop-color="{color}" stop-opacity="{a}"/>' for o, a in fade) + "</radialGradient>")


def ball(x, y, r, fill, more=""):
    return f'<circle cx="{N(x)}" cy="{N(y)}" r="{N(r)}" fill="{fill}"{more}/>'


def stroke(d, color, width, alpha, more=' stroke-linecap="round"'):
    return (f'<path d="{d}" fill="none" stroke="{color}" stroke-width="{N(width)}" stroke-opacity="{alpha:.3f}" '
            f'stroke-linejoin="round"{more}/>') if d else ""


def points(x, y, n, a, fill, alpha, more=""):
    """A four-pointed star, n from its middle to a point, a wide at the waist."""
    c = [f"{N(x + u)} {N(y + v)}" for u, v in ((-n, 0), (-a, -a), (0, -n), (a, -a), (n, 0), (a, a), (0, n), (-a, a))]
    return (f'<path d="M{c[0]}Q{c[1]} {c[2]}Q{c[3]} {c[4]}Q{c[5]} {c[6]}Q{c[7]} {c[0]}Z" fill="{fill}" '
            f'fill-opacity="{alpha}"{more}/>')


# How a figure looks: its stars, its lines and how strong, the light round it.
# fine · need (it needs something) · away (hollow)
LOOKS = {
    "fine": ("#f1f6fa", "#cfe6f3", 1, "#cfe6f3"), "need": ("#ffdf9c", "#f2c46d", .8, "#f2c46d"),
    "away": ("#76858f", "#cfe6f3", .42, None),
    # and on a light theme, where nothing glows
    "fine-day": ("#24313b", "#3d5160", 1, None), "need-day": ("#8a5a08", "#a8741a", 1, None),
    "away-day": ("#94a1ab", "#3d5160", .42, None),
}
# The light at its brightest: its lines, and what is round them.
HOT = {"ice": ("#ffffff", "#cfe6f3", 1), "amber": ("#fff0cc", "#f2c46d", 1), "ink": ("#0b1118", "#24313b", .25),
       "umber": ("#5e3c03", "#8a5a08", .25)}


def reach(c, line):
    """A line cut short at the edge of the stars it ends on, where it would show through them."""
    line = [p[:2] for p in line]
    for i, step in ((0, 1), (-1, -1)):
        r = next((c.radius(z) * 0.9 for x, y, z in c.stars if dist((x, y), line[i]) < 0.1), 0)
        while r and len(line) > 1:
            a, b = line[i], line[i + step]
            d = dist(a, b)
            if d > r:
                line[i] = (a[0] + (b[0] - a[0]) * r / d, a[1] + (b[1] - a[1]) * r / d)
                break
            r -= d
            line.pop(i)
    return line


def figure(c, look):
    star, line, strong, light = LOOKS[look]
    out = [light and glow(light)]
    hollow, pieces = look.startswith("away"), c.lines
    if hollow:                                                        # from star to star, and not through them
        pieces = []
        for w, whole in c.lines:
            cut = [i for i, p in enumerate(whole) if i in (0, len(whole) - 1) or len(p) > 2]
            pieces += [(w, reach(c, whole[a:b + 1])) for a, b in zip(cut, cut[1:])]
    data = {w: "".join(path(p) for v, p in pieces if v == w and len(p) > 1) for w in (1, 2)}
    if light:
        out += [stroke(data[1] + data[2], light, w * c.j, a) for w, a in ((9, .018), (7, .024), (5.2, .03), (3.6, .04), (2.4, .06))]
    out += [stroke(data[w], line, c.line[w], {1: .44, 2: .58}[w] * strong) for w in (1, 2)]
    for x, y, z in c.stars:
        r = c.radius(z)
        if light:
            out.append(ball(x, y, r * [0, 5.5, 7, 7.5, 8, 8.5][z], "url(#g)", ' fill-opacity=".85"'))
    for x, y, z in c.stars:
        r = c.radius(z)
        if hollow and z == 5:
            out.append(points(x, y, r * 3.2, r * 0.4, "none", 0, f' stroke="{star}" stroke-width="1.1" stroke-opacity=".85" stroke-linejoin="round"'))
            continue
        if hollow:
            out.append(ball(x, y, r * 0.9, "none", f' stroke="{star}" stroke-width="1.1" stroke-opacity=".85"'))
            continue
        if z == 5:
            out.append(points(x, y, r * 3.4, r * 0.36, star, .9))
        out.append(ball(x, y, r * (0.8 if z == 5 else 1), star))
    return svg(c.w, c.high, *out)


def turns(c):
    """The stars in the order the light gets to them, the ones that are close together as one: when, and which."""
    some = {}
    for star in c.stars:
        some.setdefault(round(c.when(star) * c.steps), []).append(star)
    return [(sum(map(c.when, group)) / len(group), group) for _, group in sorted(some.items())]


def flare(c, stars, color):
    """Stars as they are lit."""
    line, light, strong = HOT[color]
    out = [glow(light, FLARE)]
    for x, y, z in stars:
        r = c.radius(z)
        out.append(ball(x, y, max(r * 9.5, 10 * c.k), "url(#g)", f' fill-opacity="{strong}"'))
        n, a = (4.6, .5) if z == 5 else (4, .3) if z > 2 else (3.4, .3)
        out += [points(x, y, r * n, r * a, line, .75), ball(x, y, r * 1.3, line)]
    return svg(c.w, c.high, *out)


def run(c, i, color, levels=5):
    """The lines at step i of the light's way, strongest where it is and gone by the steps either side."""
    line, light, strong = HOT[color]
    out, uses = [], []
    for n in range(levels):                                           # shorter and shorter pieces, one on another
        half = (1 - (n + 0.5) / levels) / c.steps
        d = "".join(path(bit) for _, whole in c.lines for bit in c.between(whole, i / c.steps - half, i / c.steps + half))
        if not d:
            continue
        uses.append(f'<path id="p{n}" d="{d}"/>')
        for width, a in ((9, .05 * strong), (6, .08 * strong), (3.8, .13 * strong), (1.5, .9)):
            before, now = 1 - a * n / levels, 1 - a * (n + 1) / levels
            out.append(f'<use href="#p{n}" fill="none" stroke="{line if width < 2 else light}" stroke-width="{N(width * c.j)}" '
                       f'stroke-opacity="{1 - now / before:.4f}" stroke-linejoin="round"/>')
    return svg(c.w, c.high, uses and "<defs>" + "".join(uses) + "</defs>", *out)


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
    pts = sorted({(round(left + (p[0] - c.pad) * s / c.s + room * cos(a * pi / 4), 1),
                   round(top + (p[1] - c.pad) * s / c.s + room * sin(a * pi / 4), 1))
                  for p in [q for _, line in c.lines for q in line] + c.stars for a in range(8)})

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

def hops(c):
    """Every straight bit a dot runs along ahead of the light: from when, to when, from x y, to x y, as parts of the figure's width."""
    at = lambda p: ((p[0] - c.pad) / c.s, (p[1] - c.pad) / c.s)
    out = []
    for line in [line for _, line in c.lines] + c.leaps:
        ways, i = [], 0                                               # the parts of it that go one way, each from left to right
        when = [c.when(p) for p in line]
        while i < len(line) - 1:
            j, up = i + 1, when[i + 1] > when[i]
            while j < len(line) - 1 and (when[j + 1] > when[j]) == up:
                j += 1
            ways.append([(*line[k][:2], when[k]) for k in (range(i, j + 1) if up else range(j, i - 1, -1))])
            i = j
        for way in ways:
            keep = [way[0]]
            for i in range(1, len(way) - 1):                          # leave out what is nearly straight, and nearly even
                a, b, e = keep[-1], way[i], way[i + 1]
                d, u = dist(a[:2], e[:2]) or 1, dist(a[:2], b[:2]) / (dist(a[:2], b[:2]) + dist(b[:2], e[:2]) or 1)
                if (abs((e[0] - a[0]) * (b[1] - a[1]) - (e[1] - a[1]) * (b[0] - a[0])) / d > 0.35
                        or abs(a[2] + (e[2] - a[2]) * u - b[2]) > 0.008):
                    keep.append(b)
            keep.append(way[-1])
            out += [(a[2], b[2], *at(a), *at(b)) for a, b in zip(keep, keep[1:]) if b[2] - a[2] > 0.01]
    return sorted(out)


def lua(v):
    return "{ " + ", ".join(map(lua, v)) + " }" if isinstance(v, (list, tuple)) else N(v)


def main(plugin):
    stars = plugin / "stars"
    cuts = {name: Cut(fig) for name, fig in
            {"Sisyphus": sisyphus(), "Elektra": elektra(), "Asgard": asgard(), "Apollo": apollo()}.items()}
    rows = []
    for name, c in cuts.items():
        for look in LOOKS:
            (stars / f"{name}-{look}.svg").write_text(figure(c, look))
        for color in HOT:
            for i, (_, some) in enumerate(turns(c), 1):
                (stars / f"{name}-{color}-{i}.svg").write_text(flare(c, some, color))
            for i in range(STEPS + 1):
                (stars / f"{name}-{color}-line-{i}.svg").write_text(run(c, i, color))
        way = hops(c)
        most = max(sum(a <= t < b for a, b, *_ in way) for t in [i / 600 for i in range(600)])
        row = [f"h = {c.h:.5f}, w = {c.w / c.s:.5f}, tall = {c.high / c.s:.5f}, pad = {c.pad / c.s:.5f}, "
               f"spark = {9.5 * c.k / c.s:.5f}, lights = {most}",
               "turns = { " + ", ".join(f"{at:.4f}" for at, _ in turns(c)) + " }",
               "hops = { " + ", ".join("{ " + ", ".join(f"{v:.4f}" for v in q) + " }" for q in way) + " }"]
        rows.append(f"  {name} = {{\n    " + ",\n    ".join(row) + ",\n  },")
    for color, (line, light, strong) in HOT.items():                  # the light itself: a dot, and the glow round it
        (stars / f"spark-{color}.svg").write_text(svg(64, 64, glow(light, FLARE), ball(32, 32, 32, "url(#g)", f' fill-opacity="{strong}"'),
                                                      ball(32, 32, 4.8, line)))
    names = skies(cuts)
    for name, text in names.items():
        (stars / f"sky-{name}.svg").write_text(text)
    (plugin / "lib/figures.luau").write_text(
        "--!nonstrict\n-- Written by stars/draw.py as the panel is built: how its pictures fit together.\n"
        f"return {{ steps = {STEPS}, figures = {{\n"
        + "\n".join(rows) + "\n}, icon = { " + ", ".join(f"{k} = {lua(v)}" for k, v in ICON.items()) + " }, skies = { " + ", ".join(f'["{n}"] = true' for n in names) + " } }\n")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
