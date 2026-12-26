"""The rebuild panel's pictures: python3 draw.py PLUGIN CONSTELLATION.json

Modules/Desktop/rebuild-panel.nix runs this as the panel is built, so nothing it
makes is in the repo: PLUGIN/stars/*.svg, and PLUGIN/lib/figures.luau, which
tells lib/stars.luau how they fit together. CONSTELLATION.json is Sisyphus's
seven stars, from Modules/Boot/_constellation.nix: move one there and it moves
on the splash, in the boot menu and here.

noctalia has no canvas, but it draws an SVG itself (librsvg), so a whole figure
is one picture to it. The light is a set of them, one for every half beat: what
is lit just then, fading out to its neighbours either side. Lit one after
another they are a light that goes from star to star.

A line is a list of points, straight from one to the next, or a curve through
them:
    (x, y)              a bend
    (x, y, size, beat)  a star, 1 small to 4 the brightest, 5 the four-pointed
                        one, and the beat the light gets there on
    (x, y, 0, beat)     a star another line has drawn, or a line's bare end
The light goes to the higher beat. Two that meet on a line meet in its middle.
"""
import json
import sys
from math import atan2, cos, dist, hypot, pi, radians, sin
from pathlib import Path


# ── the figures ───────────────────────────────────────────────────────────────

def elektra():
    """A cat that has nearly caught a star. The light starts there, comes down its
    paw, and ends at the tip of its tail."""
    return {
        "lines": [
            (2, False, [(-32, -88, 1, 7), (-26, -100, 1, 8), (-19, -117, 3, 9), (-7, -102.5, 1, 10), (9, -110, 3, 11),
                        (9, -89, 1, 12), (8, -69, 1, 13), (18, -53, 2, 13), (28, -34, 1, 12), (32, -15, 1, 11), (28, -1, 2, 10),
                        (46, 3, 1, 11), (63, -2, 1, 12), (74, -15, 2, 13), (74, -28, 1, 14), (64, -35, 3, 15)]),
            (2, False, [(-32, -88, 0, 7), (-28, -77, 1, 6), (-17, -72, 1, 5), (-19, -61, 1, 4), (-37, -72, 1, 3), (-48, -90, 1, 2),
                        (-56, -98, 2, 1), (-61, -87, 1, 2), (-46, -62, 2, 3), (-29, -47, 1, 4), (-24, -28, 2, 5), (-25, -8, 1, 6),
                        (-34, 0, 2, 7), (-14, 1, 1, 8), (-11, -20, 1, 9), (-1, -39, 1, 10)]),
            (1, False, [(28, -1, 0, 10), (-3, 2, 2, 9), (4, -10, 1, 10), (3, -24, 1, 11), (12, -36, 2, 12), (28, -34, 0, 12)]),
        ],
        "loose": [(-76, -119, 5, 0), (-17, -91, 2, 8)],
        "leaps": [(-76, -119, 0, -56, -98, 1), (-14, 1, 8, -3, 2, 9)],
        "beats": 15, "hop": True,
    }


def asgard():
    """The world tree. The light comes in by the roots and climbs, and the leaves
    are lit from left to right."""
    limbs = [
        (2, [(-96, 17, 2, 0), (-80, 13), (-63, 8, 0, 2.1), (-46, 3), (-30, -4), (-17, -15), (-11, -31), (-12, -48), (-23, -61),
             (-38, -71), (-54, -77, 0, 8.7), (-71, -80), (-88, -82, 1, 10)]),
        (1, [(-54, -77, 0, 8.7), (-72, -107, 1, 10)]),
        (1, [(-63, 8, 0, 2.1), (-75, 29, 2, 1)]),
        (2, [(-53, 32, 2, 1.5), (-40, 22), (-27, 12), (-14, 1), (-9, -15), (-6, -31), (-6, -48), (-11, -64), (-20, -78),
             (-30, -92, 0, 9), (-40, -105), (-50, -118, 1, 10.5)]),
        (1, [(-30, -92, 0, 9), (-62, -109, 1, 10.5)]),
        (2, [(-13, 37, 2, 3), (-11, 20), (-5, 4), (-3, -13), (-2, -30), (-2, -47), (-4, -64), (-5, -82), (-8, -99), (-13, -115),
             (-19, -131, 1, 11)]),
        (2, [(94, 17, 2, 12), (78, 13), (61, 8, 0, 9.9), (45, 3), (30, -4), (17, -15, 0, 6.7), (11, -31), (12, -47), (22, -60),
             (36, -70), (52, -77, 0, 11.3), (68, -81), (85, -83, 1, 13.5)]),
        (1, [(52, -77, 0, 11.3), (69, -104, 1, 13)]),
        (1, [(61, 8, 0, 9.9), (71, 29, 2, 11)]),
        (2, [(55, 32, 2, 10), (41, 22), (28, 13), (15, 2), (9, -14, 0, 6.3), (6, -30), (6, -47), (10, -63), (19, -77),
             (29, -91, 0, 10.6), (40, -104), (51, -116, 1, 12.5)]),
        (1, [(29, -91, 0, 10.6), (62, -110, 1, 13)]),
        (2, [(16, 37, 2, 8.5), (11, 20), (5, 4), (3, -13, 0, 5.9), (2, -31), (2, -48), (3, -65), (7, -82), (12, -99), (15, -116),
             (19, -133, 1, 12)]),
    ]
    leaves = [
        (-53, -61, 1, 7.5), (-68, -52, 2, 7.5), (-64, -71, 1, 8), (-102, -71, 3, 8), (-116, -78, 1, 8.5), (-32, -87, 1, 8.5),
        (-52, -90, 3, 8.5), (-90, -92, 1, 9), (-102, -94, 2, 9), (-121, -103, 2, 9.5), (-15, -84, 2, 9.5), (-106, -122, 3, 9.5),
        (-25, -99, 1, 10), (-82, -116, 1, 10), (-71, -129, 1, 10), (-88, -129, 1, 10.5), (-32, -111, 1, 10.5), (-17, -110, 1, 10.5),
        (5, -99, 2, 11), (-72, -150, 1, 11), (-48, -143, 3, 11), (14, -87, 1, 11.5), (20, -72, 1, 11.5), (-60, -146, 1, 11.5),
        (0, -123, 2, 12), (-30, -148, 1, 12), (-23, -159, 1, 12), (38, -65, 2, 12.5), (28, -106, 1, 12.5), (-9, -153, 1, 12.5),
        (39, -92, 2, 13), (4, -148, 1, 13), (28, -121, 2, 13), (0, -161, 4, 13.5), (49, -81, 1, 13.5), (60, -75, 1, 13.5),
        (65, -59, 3, 14), (30, -153, 2, 14), (68, -93, 1, 14), (60, -144, 2, 14.5), (82, -50, 1, 14.5), (83, -105, 3, 14.5),
        (73, -134, 1, 14.5), (96, -79, 2, 15), (83, -126, 1, 15), (101, -97, 1, 15), (91, -140, 1, 15.5), (108, -107, 1, 15.5),
        (118, -80, 1, 15.5), (114, -118, 1, 16), (127, -98, 3, 16),
    ]
    return {"lines": [(w, True, p) for w, p in limbs], "loose": leaves, "leaps": [], "beats": 16, "hop": False}


def apollo():
    """A key with the sun for its bow. The light goes round the sun both ways, along
    the shaft and round the teeth, and ends on the tip."""
    at = lambda r, a: (r * cos(radians(a)), r * sin(radians(a)))
    rays = []
    for i in range(12):
        a, long = 30 * i, i % 2 == 0
        rays += [(*at(47 if long else 38, a), 3 if i == 6 else 2 if long else 1, 6 - min(i, 12 - i)), at(27, a + 15)]
    rays.append((*at(47, 0), 0, 6))
    ring = [(*at(18.5, 15 + 30 * i), 0, 6 - min(15 + 30 * i, 345 - 30 * i) / 30) for i in range(12)]
    end = (60.5, 0, 0, 7.5)                   # where the collar opens into the shaft's two sides
    return {
        "lines": [
            (2, False, rays),
            (1, True, [*ring, ring[0]]),
            (2, False, [(47, 0, 0, 6), (49.5, 0, 0, 6.2), (55, -9, 1, 7), end]),
            (2, False, [(49.5, 0, 0, 6.2), (55, 9, 1, 7), end]),
            (2, False, [end, (67.5, -4.2), (98, -4.2, 1, 8), (134, -4.2, 1, 9), (172, -4.2, 1, 12), (196, -4.2), (201, 0, 3, 14)]),
            (2, False, [end, (67.5, 4.2), (116, 4.2, 1, 8.5), (152, 4.2, 1, 9.5), (152, 40.2, 2, 10.5), (165, 40.2, 1, 11),
                        (165, 4.2, 1, 11.5), (176, 4.2, 1, 12), (176, 29.2, 1, 12.5), (189, 29.2, 2, 13), (189, 4.2, 1, 13.5),
                        (196, 4.2), (201, 0, 0, 14)]),
        ],
        "loose": [(0, 0, 5, 3)], "leaps": [], "quiet": {1},          # no light of its own runs on the ring
        "beats": 14, "hop": True, "tilt": -30,
    }


def sisyphus(boot):
    """The boot splash's. Its own star sizes, and lines from one to the next."""
    beats = [0, 1, 2, 3, 4, 5, 6]
    P = [(s["x"], s["y"], s["r"], b) for s, b in zip(boot["stars"], beats)]
    return {"lines": [(2, False, [P[a][:2] + (0, beats[a]), P[b][:2] + (0, beats[b])]) for a, b in boot["links"]],
            "loose": P, "leaps": [], "beats": 6, "hop": True, "boot": boot}


# ── how a figure is drawn at a size ───────────────────────────────────────────
# Sisyphus is drawn three times, because the bigger it is, the smaller its stars
# are for its size. The others are the same drawing at every size, on purpose.
CUTS = {"Sisyphus": (94, 221, 424)}
HEIGHT = 124                                                          # the others are drawn this high


class Cut:
    """One figure, drawn s wide. Everything here is in the picture's own pixels."""

    def __init__(self, fig, s=None):
        t = radians(fig.get("tilt", 0))
        turn = lambda p: (p[0] * cos(t) - p[1] * sin(t), p[0] * sin(t) + p[1] * cos(t), *p[2:])
        lines = [(w, curved, [turn(p) for p in pts]) for w, curved, pts in fig["lines"]]
        loose = [turn(p) for p in fig["loose"]]
        drawn = [self.trace(curved, pts) for _, curved, pts in lines]
        every = [p for line in drawn for p in line] + loose
        x0, y0 = min(p[0] for p in every), min(p[1] for p in every)
        wide, high = max(p[0] for p in every) - x0, max(p[1] for p in every) - y0
        self.h = high / wide
        self.s = s = s or HEIGHT / self.h
        self.fig, self.boot = fig, "boot" in fig
        if self.boot:
            self.k = 1.1 * (s / 226) ** (0.8 if s < 226 else 0.35)
            self.line = {2: 1.35 if s < 160 else 1.6 if s < 330 else 1.9}
            self.pad = max(p[2] for p in loose) * self.k * 10
        else:
            self.k = (HEIGHT / 76) ** 0.9                             # 76 high, in the machines' menu, is where it was drawn
            j = (HEIGHT / 76) ** 0.8
            self.line = {1: 0.88 * j, 2: 1.05 * j}
            self.pad = 22 * self.k
        self.j = self.line[2] / 1.05
        put = lambda p: (self.pad + (p[0] - x0) * s / wide, self.pad + (p[1] - y0) * s / wide, *p[2:])
        self.w, self.high = s + 2 * self.pad, s * self.h + 2 * self.pad
        self.lines = [(w, [put(p) for p in line]) for (w, _, _), line in zip(lines, drawn)]
        self.stars = [put(p) for p in [q for _, _, pts in lines for q in pts if len(q) > 2 and q[2]] + loose]
        self.runs = [(i, w, run) for i, (w, line) in enumerate(self.lines) for run in self.time(line)]
        self.leaps = [[(*put(turn((x, y))), a), (*put(turn((u, v))), b)] for x, y, a, u, v, b in fig["leaps"]]

    def radius(self, size):
        return self.k * (size if self.boot else [0, 1.05, 1.4, 1.9, 2.4, 2.4][size])

    @staticmethod
    def trace(curved, pts, n=5):
        """A line as the points it is drawn through; the ones it was given keep their size and beat."""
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

    @staticmethod
    def time(line):
        """A line cut up where its beats are known, each piece as (x, y, beat) in the way the light goes."""
        known = [i for i, p in enumerate(line) if len(p) > 2]
        for a, b in zip(known, known[1:]):
            piece, ta, tb = [p[:2] for p in line[a:b + 1]], line[a][3], line[b][3]
            if tb < ta:
                piece, ta, tb = piece[::-1], tb, ta
            far = [0.0]
            for p, q in zip(piece, piece[1:]):
                far.append(far[-1] + dist(p, q))
            part = [f / (far[-1] or 1) for f in far]
            if tb > ta:
                yield [(*p, ta + (tb - ta) * u) for p, u in zip(piece, part)]
                continue
            i = next(i for i, u in enumerate(part) if u >= 0.5)       # from both ends at once: half a beat each
            r = (0.5 - part[i - 1]) / (part[i] - part[i - 1])
            mid = tuple(piece[i - 1][q] + (piece[i][q] - piece[i - 1][q]) * r for q in (0, 1))
            for way, share in ((piece, part), (piece[::-1], [1 - u for u in part[::-1]])):
                yield [(*p, ta + u) for p, u in zip(way, share) if u < 0.5] + [(*mid, ta + 0.5)]

    @staticmethod
    def between(run, t0, t1):
        """The part of a run the light is on from t0 to t1."""
        out = []
        for (x0, y0, a), (x1, y1, b) in zip(run, run[1:]):
            if b <= t0 or a >= t1 or b <= a:
                continue
            for u in (max(0, (t0 - a) / (b - a)), min(1, (t1 - a) / (b - a))):
                p = (x0 + (x1 - x0) * u, y0 + (y1 - y0) * u)
                if not out or dist(p, out[-1]) > 0.01:
                    out.append(p)
        return out if len(out) > 1 else []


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
# fine · need (it needs something) · away (hollow) · wait (a build hasn't got there yet)
LOOKS = {
    "fine": ("#f1f6fa", "#cfe6f3", 1, "#cfe6f3"), "need": ("#ffdf9c", "#f2c46d", .8, "#f2c46d"),
    "away": ("#76858f", "#cfe6f3", .42, None), "wait": ("#76858f", "#cfe6f3", .5, None),
    # and on a light theme, where nothing glows
    "fine-day": ("#24313b", "#3d5160", 1, None), "need-day": ("#8a5a08", "#a8741a", 1, None),
    "away-day": ("#94a1ab", "#3d5160", .42, None), "wait-day": ("#94a1ab", "#3d5160", .5, None),
}
# The light at its brightest: its lines, and what is round them.
HOT = {"ice": ("#ffffff", "#cfe6f3", 1), "amber": ("#fff0cc", "#f2c46d", 1), "ink": ("#0b1118", "#24313b", .25),
       "umber": ("#5e3c03", "#8a5a08", .25)}


def reach(c, line):
    """A line cut short at the edge of the stars it ends on, for where it would show through them or over them."""
    line = [p[:2] for p in line]
    for i, step in ((0, 1), (-1, -1)):
        r = next((c.radius(z) * 0.9 for x, y, z, _ in c.stars if dist((x, y), line[i]) < 0.1), 0)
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
    if light and not c.boot:
        out += [stroke(data[1] + data[2], light, w * c.j, a) for w, a in ((9, .018), (7, .024), (5.2, .03), (3.6, .04), (2.4, .06))]
    out += [stroke(data[w], line, c.line.get(w, 0), (.48 if c.boot else {1: .44, 2: .58}[w]) * strong) for w in (1, 2)]
    for x, y, z, _ in c.stars:
        r = c.radius(z)
        if light:
            out.append(ball(x, y, r * (6.5 if c.boot else [0, 5.5, 7, 7.5, 8, 8.5][z]), "url(#g)", ' fill-opacity=".85"'))
    for x, y, z, _ in c.stars:
        r = c.radius(z)
        if hollow and z == 5:
            out.append(points(x, y, r * 3.2, r * 0.4, "none", 0, f' stroke="{star}" stroke-width="1.1" stroke-opacity=".85" stroke-linejoin="round"'))
            continue
        if hollow:
            out.append(ball(x, y, r * 0.9, "none", f' stroke="{star}" stroke-width="{1.4 if c.boot else 1.1}" stroke-opacity=".85"'))
            continue
        if z == 5:
            out.append(points(x, y, r * 3.4, r * 0.36, star, .9))
        out.append(ball(x, y, r * (0.8 if z == 5 else 1), star))
    return svg(c.w, c.high, *out)


def lit(c, t0, t1, day):
    """What a build has joined up from beat t0 to t1."""
    star, line, light = ("#0b1118", "#24313b", None) if day else ("#ffffff", "#e8f3fa", "#cfe6f3")
    parts = lambda before: [(w, p) for _, w, run in c.runs if (p := c.between(run, t0 - before, t1))]
    out = [light and glow(light)]
    if light and not c.boot:                                          # end to end: lapped over, it would show as ribs
        halo = "".join(path(p) for _, p in parts(0))
        out += [stroke(halo, light, w * c.j, a, "") for w, a in ((7, .03), (4.6, .06), (3, .1))]
    data = {w: "".join(path(reach(c, p)) for v, p in parts(0.02) if v == w) for w in (1, 2)}
    out += [stroke(data[w], line, c.line.get(w, 0) + 0.3, .88 if w == 2 else .7, "") for w in (1, 2)]
    here = [(x, y, z, c.radius(z)) for x, y, z, t in c.stars if t0 < t <= t1]
    if light:
        out += [ball(x, y, r * (6.5 if c.boot else 8), "url(#g)", ' fill-opacity=".95"') for x, y, _, r in here]
    for x, y, z, r in here:
        if z == 5:
            out.append(points(x, y, r * 3.4, r * 0.36, star, .95))
        out.append(ball(x, y, r * (0.8 if z == 5 else 1.04), star))
    return svg(c.w, c.high, *out)


def hot(c, i, per, color, levels=5):
    """What the light is on at step i, strongest there and gone by the steps either side."""
    line, light, strong = HOT[color]
    at, reach = i / per, 1 / per
    out, uses = [glow(light, FLARE)], []
    for n in range(levels):                                           # shorter and shorter pieces, one on another
        half = reach * (1 - (n + 0.5) / levels)
        d = "".join(path(p) for _, _, run in c.runs if (p := c.between(run, at - half, at + half)))
        if not d:
            continue
        uses.append(f'<path id="p{n}" d="{d}"/>')
        for width, a in ((9, .05 * strong), (6, .08 * strong), (3.8, .13 * strong), (1.5, .9)):
            before, now = 1 - a * n / levels, 1 - a * (n + 1) / levels
            out.append(f'<use href="#p{n}" fill="none" stroke="{line if width < 2 else light}" stroke-width="{N(width * c.j)}" '
                       f'stroke-opacity="{1 - now / before:.4f}" stroke-linejoin="round"/>')
    for x, y, z, t in c.stars:
        if abs(t - at) > 1e-6:
            continue
        r = c.radius(z)
        out.append(ball(x, y, max(r * 9.5, 10 * c.k) if not c.boot else r * 9, "url(#g)", f' fill-opacity="{strong}"'))
        n, a = (2.9, .26) if c.boot else (4.6, .5) if z == 5 else (4, .3) if z > 2 else (3.4, .3)
        out += [points(x, y, r * n, r * a, line, .75), ball(x, y, r * (1.08 if c.boot else 1.3), line)]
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
    """Every straight bit a light runs along: from beat, to beat, from x y, to x y, as parts of the figure's width."""
    at = lambda p: ((p[0] - c.pad) / c.s, (p[1] - c.pad) / c.s)
    out = []
    for run in [r for i, _, r in c.runs if i not in c.fig.get("quiet", ())] + c.leaps:
        keep = [run[0]]
        for i in range(1, len(run) - 1):                              # leave out what is nearly straight
            a, b, e = keep[-1], run[i], run[i + 1]
            d = dist(a[:2], e[:2]) or 1
            if abs((e[0] - a[0]) * (b[1] - a[1]) - (e[1] - a[1]) * (b[0] - a[0])) / d > 0.35:
                keep.append(b)
        keep.append(run[-1])
        out += [(a[2], b[2], *at(a), *at(b)) for a, b in zip(keep, keep[1:])]
    return sorted(out)


def main(plugin, boot):
    stars, boot = plugin / "stars", json.loads(boot.read_text())
    figs = {"Sisyphus": sisyphus(boot), "Elektra": elektra(), "Asgard": asgard(), "Apollo": apollo()}
    rows, first = [], {}
    for name, fig in figs.items():
        per, cuts = 4 if "boot" in fig else 2, []
        for s in CUTS.get(name, (None,)):
            c = Cut(fig, s)
            first.setdefault(name, c)
            tag = f"{name}-{s}" if s else name
            for look in LOOKS:
                (stars / f"{tag}-{look}.svg").write_text(figure(c, look))
            for i in range(fig["beats"] * per + 1):
                for color in HOT:
                    (stars / f"{tag}-{color}-{i}.svg").write_text(hot(c, i, per, color))
                for day in ("", "-day"):                              # all a build has joined up by then, and only what's new
                    (stars / f"{tag}-lit{day}-{i}.svg").write_text(lit(c, -1, i / per, day))
                    (stars / f"{tag}-new{day}-{i}.svg").write_text(lit(c, (i - 1) / per, i / per, day))
            cuts.append(f'{{ s = {N(c.s)}, tag = "{tag}", w = {c.w / c.s:.5f}, h = {c.high / c.s:.5f}, pad = {c.pad / c.s:.5f}, '
                        f"spark = {9.5 * c.k * (1.25 if c.boot else 1) / c.s:.5f} }}")
        c = first[name]
        way = hops(c)
        most = max(sum(a <= t < b for a, b, *_ in way) for t in [i / 40 + 0.0125 for i in range(fig["beats"] * 40)])
        row = [f"h = {c.h:.5f}, beats = {fig['beats']}, per = {per}, hop = {str(fig['hop']).lower()}, lights = {most}",
               f"cuts = {{ {', '.join(cuts)} }}",
               "hops = { " + ", ".join("{ " + ", ".join(N(round(v, 4)) if i < 2 else f"{v:.4f}" for i, v in enumerate(q)) + " }" for q in way) + " }"]
        if c.boot:                                                    # the bar's icon is drawn from these (S.icon)
            row += ["stars = { " + ", ".join(f"{{ {(x - c.pad) / c.s:.4f}, {(y - c.pad) / c.s:.4f}, {r}, {t} }}" for x, y, r, t in c.stars) + " }",
                    "lines = { " + ", ".join(f"{{ {a + 1}, {b + 1} }}" for a, b in boot["links"]) + " }"]
        rows.append(f"  {name} = {{\n    " + ",\n    ".join(row) + ",\n  },")
    for color, (line, light, strong) in HOT.items():                  # the light itself: a dot, and the glow round it
        (stars / f"spark-{color}.svg").write_text(svg(64, 64, glow(light, FLARE), ball(32, 32, 32, "url(#g)", f' fill-opacity="{strong}"'),
                                                      ball(32, 32, 4.8, line)))
    names = skies(first)
    for name, text in names.items():
        (stars / f"sky-{name}.svg").write_text(text)
    (plugin / "lib/figures.luau").write_text(
        "--!nonstrict\n-- Written by stars/draw.py as the panel is built: how its pictures fit together.\nreturn { figures = {\n"
        + "\n".join(rows) + "\n}, skies = { " + ", ".join(f'["{n}"] = true' for n in names) + " } }\n")


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]))
