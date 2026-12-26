"""The boot splash's pictures: python3 constellation.py SCENE NAME FONT OUT

Modules/Boot/plymouth.nix runs this as the splash is built. SCENE is the night the stag stands
in: forest, moon or lake. paint.py has the brushes. OUT gets
    back.bmp       what is behind everything that moves (a BMP, which plymouth can simply copy)
    front.png      what is in front of it: the stag, the ground, the nearest firs, the name
    layer-*.png    what drifts or glows between the two
    part-*.png     the light on the stag's lines, a picture for each step from left to right
    …              a star as the light gets to it, one in the sky, a firefly, and so on
    layout.script  where they all go and when, in the picture's own pixels
"""
import sys
from pathlib import Path

from paint import *

NAME_Y, BAR_Y, BAR_W = 902, 962, 360
STEPS = 44                                                            # the light's, across the stag
LEAN = .22                                                            # its front leans: the feet have their turn a little before the head

# ── the stag ──────────────────────────────────────────────────────────────────
# In its own measures: the ground is 0, up is minus, 640 to the tips of its antlers. In the
# outlines a third number is a corner; in the stars it is how large.
BODY = [(-206, -333), (-207, -342), (-199, -351), (-178, -361), (-158, -373), (-141, -389), (-126, -396), (-110, -393), (-97, -380),
        (-88, -358), (-74, -330), (-52, -304), (-24, -290), (8, -281), (52, -272), (98, -272), (136, -276), (164, -264), (182, -242),
        (190, -212), (187, -180), (175, -150), (172, -130), (183, -112), (176, -92), (169, -64), (167, -34), (173, -18), (167, 0, 1),
        (147, 0, 1), (152, -18), (154, -36), (153, -64), (156, -92), (144, -122), (122, -146), (104, -160), (66, -158), (22, -150),
        (-14, -150), (-44, -156), (-74, -168), (-95, -186), (-108, -206), (-107, -222), (-114, -238), (-112, -254), (-118, -270),
        (-117, -286), (-123, -299), (-131, -309), (-148, -316), (-170, -319), (-188, -322), (-200, -326)]
EARS = [[(-114, -386), (-96, -406), (-66, -418, 1), (-73, -396), (-94, -372)], [(-134, -390), (-143, -410), (-141, -430, 1), (-126, -412), (-120, -392)]]
LEGS = [[(-40, -176), (-52, -150), (-72, -134), (-94, -122), (-95, -108), (-86, -86), (-82, -70), (-80, -60), (-84, -46, 1), (-100, -52, 1),
         (-97, -66), (-97, -84), (-108, -110), (-116, -126), (-110, -140), (-102, -164), (-96, -196)],                    # the lifted one
        [(-34, -172), (-18, -146), (-22, -112), (-26, -86), (-24, -60), (-27, -34), (-22, -18), (-27, 0, 1), (-47, 0, 1), (-42, -18),
         (-40, -34), (-38, -60), (-42, -86), (-42, -112), (-54, -150)],
        [(118, -170), (112, -140), (104, -122), (114, -106), (106, -86), (98, -60), (94, -34), (100, -18), (94, 0, 1), (74, 0, 1),
         (79, -18), (82, -34), (84, -60), (88, -88), (78, -114), (66, -136), (72, -165)]]
TAIL = [(178, -250), (194, -236), (201, -212), (194, -196, 1), (185, -212)]
MID = -120                                                            # the middle of its antlers; they are drawn for the right one
BEAM = [(7, -384), (20, -420), (58, -450), (104, -484), (132, -532), (132, -584), (112, -636)]
TINES = [([(14, -404), (6, -436), (12, -470)], 9), ([(58, -450), (66, -490), (52, -532)], 10), ([(90, -473), (136, -480), (172, -508)], 10),
         ([(123, -512), (110, -550), (84, -584)], 9), ([(133, -548), (160, -576), (172, -612)], 9)]
ANTLER_STARS = [(112, -636, 3), (172, -612, 2), (172, -508, 2), (84, -584, 2), (52, -532, 2), (12, -470, 1), (20, -420, 1), (58, -450, 1),
                (104, -484, 1), (132, -532, 1), (133, -556, 1)]
NORTH = MID, -566                                                     # the big star between them
RIM_STARS = [(-205, -341, 2), (-150, -380, 1), (-66, -418, 1), (-52, -304, 2), (8, -281, 1), (70, -271, 1), (136, -276, 2), (189, -214, 2),
             (183, -112, 1), (157, -2, 2), (113, -106, 1), (84, -2, 1), (22, -150, 1), (-24, -86, 1), (-37, -2, 2), (-116, -126, 2),
             (-91, -50, 1), (-108, -206, 1), (-118, -270, 1), (-148, -316, 1), (-156, -359, 1)]
# the same stag as a constellation: stars inside it, and the lines between them
BONES = [[(-196, -338, 2), (-150, -371, 1), (-118, -384, 2), (-82, -334, 1), (-50, -293, 2), (8, -271, 1), (72, -262, 1), (134, -266, 2),
          (178, -220, 2), (163, -148, 1), (173, -112, 1), (161, -58), (157, -5, 2)],
         [(-196, -338), (-146, -326, 1), (-118, -384)], [(-146, -326), (-106, -272, 1), (-97, -208, 2), (-42, -168, 1), (26, -160, 1), (102, -172, 1), (178, -220)],
         [(-50, -293), (-97, -208), (-104, -120, 2), (-90, -52, 1)], [(-42, -168), (-32, -88, 1), (-37, -5, 2)], [(102, -172), (104, -108, 1), (90, -58), (84, -5, 1)],
         [(-118, -384), (-72, -411, 1)]]


class Stag:
    """The stag standing at x, y, k times its own size: its shape, and where the light on it goes."""

    def __init__(self, x, y, k):
        self.x, self.y, self.k = x, y, k
        body, horns, bones = Shape(4), Shape(4), Shape(4)
        for part in (*LEGS, BODY, *EARS, TAIL):
            body.poly(self.at(curve(part, True)))
        for side in (-1, 1):
            for line, w0, w1 in ((BEAM, 18, 3), *((line, w, 2) for line, w in TINES)):
                line = curve([(MID + side * x, y) for x, y in line])
                horns.poly(self.at(taper(line, w0, w1)))
                bones.line(self.at(line), 1.8)
        for line in BONES:
            bones.line(self.at(line), 1.8)
        self.body, self.horns, self.bones = body.done(), horns.done(), bones.done()
        self.all = np.maximum(self.body, self.horns)
        b = blur(self.all, 1.5)
        self.rim = clip(4 * b * (1 - b)) ** 1.4
        self.up = clip((y - Y) / (636 * k))                           # how high in it a place is

    def at(self, pts):
        return [(self.x + p[0] * self.k, self.y + p[1] * self.k, *p[2:]) for p in pts]

    def stars(self, body):
        antlers = [(MID + side * x, y, z) for side in (-1, 1) for x, y, z in ANTLER_STARS]
        return self.at([p for p in body if len(p) > 2] + antlers)


def shine(img, places, soft, white, small=1.0):
    """The stag's stars."""
    for x, y, z in places:
        spot(img, x, y, small * (8 + 7 * z), soft, .6, 2.2)
        spot(img, x, y, small * (2.2 + 1.25 * z), white, 1, .55)
        glint(img, x, y, small * (9 + 7 * z), white, .95)


def big(img, x, y, soft, warm, white, a=1.0):
    """The one between its antlers."""
    spot(img, x, y, 130, soft, .34 * a, 2.6)
    spot(img, x, y, 36, warm, .7 * a, 2)
    glint(img, x, y, 62, white, a)
    glint(img, x, y, 34, white, a)
    spot(img, x, y, 9, white, a, .5)


def galaxy(s, deep, *clouds):
    """The sky inside a stag made of light: a picture. clouds: a seed, how wide and high, how much there is of it, how sharp, its colour and how strong."""
    img = np.zeros((H, W, 3), np.float32) + rgb(deep)
    for seed, wide, high, low, sharp, color, a in clouds:
        light(img, rgb(color), clip((cloud(seed, wide, high, 6, .58) - low) * sharp) * a)
    stars(img, 95, 30000, 1, lambda x, y: s.all[int(y), int(x)])
    return img


def of_light(img, s, inside, far, near, soft, white):
    """A stag made of light, with another sky in it. How much of what is behind it is hidden."""
    hoof = clip(s.up / .22)                                           # its legs fade towards the ground
    light(img, rgb(far), blur(s.all, 80) * .48)
    light(img, rgb(near), blur(s.all, 20) * .32)
    solid = s.body * (.35 + .6 * hoof)
    img *= 1 - solid[..., None]
    img += inside * solid[..., None]
    alive = .55 + .9 * cloud(96, 120, 120, 4, .6)
    light(img, soft, clip(blur(1 - s.all, 13) * s.all * 1.8) * (.25 + .45 * hoof) * alive * .8)
    horns = s.horns * clip((s.y - 388 * s.k - Y) / 30) * .8           # they grow out of its head
    lay(img, soft * .82 + white * .06, horns)                         # not white yet: the light that goes through it is
    light(img, white, clip(s.rim * (.35 + .5 * hoof) * alive * .72))
    light(img, soft, clip(blur(s.rim, 4) * alive * (.3 + .7 * hoof) * 1.2))
    return np.maximum(solid, horns)


# ── what the scenes are made of ───────────────────────────────────────────────
def wood(img, seed, y, rough, small, tall, step, color, mist, a, keep=lambda x: 1):
    """A forest with mist at its foot."""
    r, line, shape, x = seeded(seed), ridge(seed + 1, y, rough, 420, 6), Shape(), -40
    while x < W + 40:
        if r.rand() < keep(x):
            fir(shape, r, x, line[min(W - 1, max(0, int(x)))] + 8, small + (tall - small) * r.rand() ** 1.6, .2 * (.8 + .4 * r.rand()), (r.rand() - .5) * .03)
        x += step * (.5 + r.rand())
    lay(img, rgb(color), np.maximum(shape.done(), under(line)))
    lay(img, rgb(mist), clip(a * np.exp(-((Y - line[None, :] - 26) / 58) ** 2) * (.45 + .8 * cloud(seed + 2, 520, 60, 5, .52))))


def aside(a, b):
    """Fewer trees in the middle: none within a of it, all of them b further out."""
    return lambda x: min(1, max(0, (abs(x - W / 2) - a) / b))


def ground(img, seed, grass, dark, firs):
    """The hill it stands on, the tall firs at the sides, and the dark below for the name. How much of what is behind is hidden."""
    line = 838 - 46 * np.exp(-((np.arange(W) - 1290) / 420) ** 2) + ridge(seed, 0, 5, 60, 4)
    r, blades = seeded(seed + 1), Shape()
    for _ in range(2600):
        x, h, k = r.rand() * W, 5 + 13 * r.rand() ** 2, (r.rand() - .5) * 9
        y = line[int(x)] + 3
        blades.poly([(x - 1.3, y), (x + k, y - h), (x + 1.3, y)])
    hill = np.maximum(under(line), blades.done())
    lay(img, rgb(grass), hill)
    r, trees = seeded(seed + 10), Shape()
    for x, h in ((-30, 900), (110, 760), (250, 560), (395, 420), (505, 300), (2590, 940), (2455, 800), (2320, 610), (2190, 450), (2085, 320), (30, 520), (2520, 560)):
        fir(trees, r, x, 1130, h + 90, .2 + .03 * r.rand())
    trees = trees.done()
    lay(img, rgb(firs), trees)
    all_ = np.maximum(hill, trees)
    lay(img, rgb(dark), all_ * clip((Y - 790) / 130))
    return all_


def mist(seed, high, color, a, cx=520, cy=70, thin=.38, n=5):
    """A strip of mist or cloud as wide as the picture, whose right end meets its left."""
    m = clip((cloud(seed, cx, cy, n, .55, W, high, loop=True) - thin) / (1 - thin)) ** 1.25
    return m * np.sin(np.linspace(0, np.pi, high))[:, None] ** 1.5 * a, rgb(color)


# ── the three nights ──────────────────────────────────────────────────────────
# Each paints what is behind, says what moves in front of that, and then paints the rest on a
# copy; what the copy has more of is the front.
def forest():
    """Misty blue forest under the Milky Way, the stag made of stars, fireflies."""
    img = sky((0, "#02050c"), (.22, "#061325"), (.45, "#0c2740"), (.62, "#174459"), (.74, "#2d6a7a"), (.8, "#3b7c88"), (1, "#3b7c88"))
    d = (X - 1290 + (Y - 760) * .36) / (250 + (760 - Y) * .12)        # across the Milky Way
    c = cloud(12, 260, 180, 7, .6)
    way = np.exp(-d * d) * (.35 + .9 * cloud(11, 420, 300, 7, .56) - .55 * np.exp(-((d + .12 + (c - .5) * .8) / .22) ** 2) * (.4 + .6 * c))
    way = clip(way) * clip((820 - Y) / 500)
    light(img, rgb("#5d86b8"), way * .62)
    light(img, rgb("#a988ee"), clip(way - .36) * .85)
    light(img, rgb("#ffdcc8"), clip(way - .58) * 1.1)
    light(img, rgb("#2a5b86"), cloud(13, 700, 340, 5) ** 2 * .16 * clip((760 - Y) / 500))
    bright = stars(img, 21, 9000, .8, lambda x, y: max(0, min(1, (770 - y) / 330)) ** .8, clip(way * 1.6))
    wood(img, 31, 742, 60, 40, 92, 15, "#2a6172", "#4d8f9a", .55)
    wood(img, 41, 762, 70, 70, 165, 24, "#17414f", "#3a7683", .5, aside(40, 420))
    wood(img, 51, 800, 70, 130, 300, 44, "#0b2733", "#235361", .5, aside(250, 380))
    back = img.copy()

    soft, white, gold = rgb("#a9e2f5"), rgb("#f2fbff"), rgb("#ffd98e")
    solid = ground(img, 61, "#04101a", "#01040a", "#020912")
    s = Stag(1322, 792, .92)
    inside = galaxy(s, "#071a33", (91, 190, 130, .35, 1.7, "#1f7fb8", .8), (92, 150, 110, .5, 2.2, "#7b5cf0", .75),
                    (118, 110, 70, .64, 3, "#ff9fd6", .5), (94, 90, 60, .7, 3, "#9ff0ff", .5))
    solid = np.maximum(solid, of_light(img, s, inside, "#2f8fc0", "#6cc4e0", soft, white))
    places = s.stars(RIM_STARS)
    shine(img, places, soft, white)
    r = seeded(5)
    return dict(
        back=back, img=img, solid=solid, stag=s, line=s.rim, places=places, bright=bright, soft=soft, white=white,
        north=(gold, rgb("#ffe9bd"), rgb("#fffaf0")),
        layers=[(mist(71, 150, "#5b9aa6", .50), 0, 664, 1, 13, 0, 0), (mist(72, 120, "#6fb0ba", .42, 420, 60), 0, 728, 1, 26, 0, 0)],
        mote=(22, 2.6, rgb("#ffc766"), rgb("#fff1cf")),
        motes=[(W / 2 + (r.rand() - .5) * 1750, 812 - r.rand() ** 1.4 * 230, 70 + 80 * r.rand(), -46 * r.rand() + 12, 5 + 4 * r.rand(), r.rand(), 8 + 10 * r.rand(), .55 + .45 * r.rand()) for _ in range(26)])


def moon():
    """A harvest moon behind the hill, the stag dark against it with its stars inside, embers."""
    img = sky((0, "#070512"), (.25, "#170f29"), (.45, "#33203f"), (.6, "#5e3446"), (.72, "#935547"), (.8, "#ba764c"), (1, "#ba764c"))
    mx, my, mr = 1262, 452, 322
    d = np.hypot(X - mx, Y - my)
    bright = stars(img, 22, 5200, .8, lambda x, y: max(0, min(1, (600 - y) / 420)) ** .8 * (np.hypot(x - mx, y - my) > 440))
    beyond = np.exp(-clip(d - mr, 9999) / 190) * .46 + np.exp(-clip(d - mr, 9999) / 34) * .34
    light(img, rgb("#ff9446"), beyond * (d > mr - 2))
    seas = clip((cloud(301, 250, 220, 4, .5) - .5) * 2.6) * clip(1.25 - (d / mr) ** 3)
    face = np.array([1.0, .80, .52]) * (1 - np.array([.02, .10, .20]) * (d / mr)[..., None] ** 2.6)          # warmer, not greener, to the edge
    face = face * (1 - np.array([.13, .20, .27]) * seas[..., None]) * (1 - np.array([.05, .16, .26]) * clip((Y - my + 60) / mr)[..., None])
    face = face * (1 + .05 * (cloud(302, 46, 46, 4, .6) - .5))[..., None]
    lay_in(img, clip(face), clip(mr - d + .5))
    wood(img, 131, 738, 50, 40, 90, 15, "#83493f", "#c98054", .5)
    wood(img, 141, 760, 70, 70, 165, 24, "#4f2b34", "#965545", .5, aside(60, 420))
    wood(img, 151, 800, 70, 130, 300, 44, "#271623", "#573138", .5, aside(260, 380))
    back = img.copy()

    soft, white = rgb("#ffcf8a"), rgb("#fff6e4")
    solid = ground(img, 161, "#0e0912", "#040207", "#08050c")
    s = Stag(1322, 792, .92)
    light(img, rgb("#ffb765"), clip(blur(s.all, 9) * (1 - s.all) * .5))
    lay(img, rgb("#0d0813"), s.all)
    light(img, rgb("#7a4a6a"), s.all * (.05 + .35 * cloud(191, 130, 90, 6, .6)) * .5)
    light(img, rgb("#ffbe73"), s.rim * s.all * .6)
    light(img, soft, clip(blur(s.bones, 5) * 1.7) * s.all)
    light(img, white, s.bones * .85)
    places = s.stars([p for line in BONES for p in line])
    shine(img, places, soft, white, .85)
    r = seeded(6)
    return dict(
        back=back, img=img, solid=np.maximum(solid, s.all), stag=s, line=s.bones, places=places, bright=bright, soft=soft, white=white,
        north=(rgb("#fff0cc"), rgb("#fff0cc"), white),
        layers=[(mist(303, 90, "#3b2036", .62, 760, 34, .42), 0, 286, 1, 9, 0, 0), (mist(304, 100, "#4a2638", .66, 900, 36, .40), 0, 520, 1, 15, 0, 0),
                (mist(305, 130, "#c4805a", .40), 0, 690, 1, 24, 0, 0)],
        mote=(18, 2.1, rgb("#ff8f3c"), rgb("#ffe2b0")),
        motes=[(W / 2 + (r.rand() - .5) * 1750, 850 - r.rand() * 90, 90 + 110 * r.rand(), -170 - 240 * r.rand(), 5 + 5 * r.rand(), r.rand(), 6 + 12 * r.rand(), .5 + .5 * r.rand()) for _ in range(30)])


def lay_in(img, other, a):
    """Another picture, a of it."""
    img *= 1 - a[..., None]
    img += other * a[..., None]


def curtain(seed, play, y0, y1, fold, loop, wave, high, x0=-300, x1=W + 300, fine=1.0, b=4):
    """Northern lights: a ribbon that winds towards us and away again, with a ray going up from every bit of it. How
    bright it is, and its colour, everywhere. play is which of its rays are lit; the ribbon stays where it is."""
    n = 14000
    p, q, u = seeded(seed).rand(14) * 2 * np.pi, seeded(seed + 1000 + play).rand(14) * 2 * np.pi, np.linspace(0, 1, n)
    sway = lambda f, a: np.sin(2 * np.pi * f * u + a)
    near = .62 * sway(2.6, p[0] + np.pi / 2) + .3 * sway(6.7, p[1] + np.pi / 2) + .08 * sway(15, p[2] + np.pi / 2)
    x = (x0 + (x1 - x0) * u + fold * (sway(2.6, p[0]) + .42 * sway(6.7, p[1]) + .13 * sway(15, p[2]))) / b
    y = y0 + (y1 - y0) * u + wave * (sway(1.1, p[3]) + .35 * sway(3.1, p[4])) + loop * near
    lit = np.clip(.62 + .42 * sway(1.7, q[6]) + .3 * sway(4.3, q[7]), .05, 1.4) * np.clip(np.minimum(u, 1 - u) * 9, 0, 1) * (1 + .35 * near)
    lit *= np.clip(.66 + .42 * sway(53 * fine, q[8]) * sway(19 * fine, q[9]) + .26 * sway(117 * fine, q[10]) + .16 * sway(211 * fine, q[12]), .12, 1.5)
    tall = high * (1 + .4 * near) * np.clip(.85 + .3 * sway(5.1, q[11]) + .22 * sway(37 * fine, q[2]) + .12 * sway(90 * fine, q[13]), .35, 1.6)
    much, far = np.zeros((2, W // b, H // b))
    ok = np.flatnonzero((x >= 0) & (x < W // b - 1))
    ok = ok[np.argsort(x[ok].astype(int), kind="stable")]             # column by column
    at, first = np.unique(x[ok].astype(int), return_index=True)
    part, tall = (x[ok] % 1)[:, None], tall[ok][:, None]
    up = clip(y[ok][:, None] - np.arange(H // b)[None, :] * b, 9999)
    ray = (1 - np.exp(-up / 9)) * (.66 * np.exp(-up / (tall * .3)) + .34 * np.exp(-up / tall)) * lit[ok][:, None]
    for step, share in ((0, 1 - part), (1, part)):
        much[at + step] += np.add.reduceat(ray * share, first)
        far[at + step] += np.add.reduceat(ray * share * clip(up / high / 1.5, 1.4), first)
    far = grow((far / np.maximum(much, 1e-6)).T, W, H)[..., None]
    green, blue, violet = rgb("#7dffb4"), rgb("#2fbfc9"), rgb("#9a62ff")
    color = np.where(far < .45, green + (blue - green) * clip(far / .45), blue + (violet - blue) * clip((far - .45) / .5))
    return clip(grow(much.T * (x1 - x0) / n / b, W, H), 9), color


def peak(img, r, x, foot, high, left, right, colors, cap):
    """A mountain: a lit side and one in shade, snow on both, and the line between them zigzagging down. Where it is."""
    top = x, foot - high

    def edge(to, n=16):
        out = [top]
        for t in (i / n for i in range(1, n)):
            k = high * .075 * (1 - .5 * t)
            out.append((top[0] + (to[0] - top[0]) * t + (r.rand() - .5) * k, top[1] + (to[1] - top[1]) * t + (r.rand() - .5) * k))
        return out + [to]

    def snow(side, deep):
        low = foot - high * (1 - deep)
        a, b = ([p for p in line if p[1] < low] for line in (side, crest))
        n = 13
        rag = [(a[-1][0] + (b[-1][0] - a[-1][0]) * i / n, low + (high * .12 * r.rand() ** 1.5 + high * .02 if i % 2 else -high * .05 * r.rand())) for i in range(1, n)]
        return a + rag + b[::-1]

    one, other = edge((x - left, foot + 30)), edge((x + right, foot + 30))
    crest = [top] + [(x + (right * .22 - left * .05) * t + (1 if i % 2 else -1) * high * .055 * (.4 + t) * (.6 + .8 * r.rand()), foot - high * (1 - t * 1.1)) for i, t in ((i, i / 11) for i in range(1, 12))]
    all_ = np.zeros((H, W), np.float32)
    for pts, color in zip((one + crest[::-1], other + crest[::-1], snow(one, cap), snow(other, cap * .86)), colors):
        shape = Shape(2)
        shape.poly(pts)
        a = shape.done()
        lay(img, rgb(color), a)
        all_ = np.maximum(all_, a)
    return all_


SHORE, HOOF = 640, 726


def lake():
    """Northern lights over mountains and a still lake, and the stag standing on the water."""
    img = sky((0, "#02030a"), (.25, "#060f22"), (.45, "#0b2036"), (.6, "#123549"), (1, "#123549"))
    bright = stars(img, 23, 8000, .8, lambda x, y: max(0, min(1, (640 - y) / 380)) ** .7)
    sheets = (421, 455, 290, 190, 70, 56, 270), (439, 540, 520, 120, 26, 20, 110)

    def glow(play, a, small):
        """The lights as a colour and how much of it."""
        color, much = np.zeros((H, W, 3), np.float32), np.zeros((H, W), np.float32)
        for (seed, *rest), k in zip(sheets, (a, a * small)):
            m, c = curtain(seed, play, *rest)
            m = (1 - np.exp(-m * k)).astype(np.float32)
            for m, c in ((m, c), (blur(m, 40) * .26, rgb("#7dffb4")), (blur(m, 110) * .25, rgb("#2fbfc9"))):
                all_ = 1 - (1 - much) * (1 - m)
                color, much = (color * (much * (1 - m))[..., None] + c * m[..., None]) / np.maximum(all_, 1e-4)[..., None], all_
        return color, much

    lay_in(img, *glow(0, 1.5, .55))
    back = img.copy()
    r, solid = seeded(77), np.zeros((H, W), np.float32)
    far, near = ("#1c4657", "#123140", "#8fc3cc", "#3f7482"), ("#143847", "#0b2230", "#79b0bb", "#2f6170")
    for x, h, a, b in ((-60, 250, 330, 330), (330, 205, 280, 300), (690, 150, 240, 260), (1890, 165, 260, 250), (2240, 235, 310, 300), (2600, 270, 330, 300), (1010, 86, 190, 210), (1600, 98, 200, 200)):
        solid = np.maximum(solid, peak(img, r, x, SHORE, h, a, b, far, .44))
    lay(img, rgb("#2c7f86"), clip((Y - SHORE + 150) / 150) * .42)
    for x, h, a, b in ((120, 170, 250, 270), (520, 118, 220, 230), (2060, 130, 230, 240), (2430, 175, 260, 260), (860, 62, 170, 170), (1760, 70, 170, 180)):
        solid = np.maximum(solid, peak(img, r, x, SHORE, h, a, b, near, .36))
    lay(img, rgb("#2c7f86"), clip((Y - SHORE + 70) / 70) * .4)
    r, trees, line, x = seeded(521), Shape(), ridge(522, SHORE - 5, 6, 300, 6), -40
    while x < W + 40:
        side = min(1, max(0, (abs(x - W / 2) - 60) / 760))
        fir(trees, r, x, line[min(W - 1, max(0, int(x)))] + 6, 20 + 34 * r.rand() + 120 * side * r.rand(), .21)
        x += 13 * (.5 + r.rand())
    trees = np.maximum(trees.done(), under(line))
    lay(img, rgb("#04111a"), trees)
    solid = np.maximum(solid, trees)

    # the lake: all of it upside down and darker, pulled sideways by the ripples
    def mirror(pic, from_, squash, seed, near_, far_, cx):
        n = H - from_
        row = np.arange(n)
        pull = (cloud(seed, cx, 6.5, 4, .6, W, n) - .5) * (near_ + far_ * row / n)[:, None] * 2
        pic = pic[np.maximum(0, from_ - 1 - (row * squash).astype(int))[:, None], np.clip(np.arange(W)[None, :] + pull.astype(int), 0, W - 1)]
        return np.dstack([blur(pic[..., i], 1.6) for i in range(3)]), row / n

    pic, deep = mirror(img, SHORE, 1.32, 601, 2, 22, 360)
    k = (.74 - .46 * deep ** .8)[:, None, None]
    water = (pic * k + rgb("#03101a") * (1 - k) * .5).astype(np.float32)
    light(water, rgb("#8ff0dc"), clip((cloud(602, 300, 4, 4, .6, W, H - SHORE) - .62) * 3) * np.exp(-np.arange(H - SHORE) / 120)[:, None] * .2)
    img[SHORE:] = water
    light(img, rgb("#9ff2e2"), np.exp(-((Y - SHORE) / 2.6) ** 2) * .2)

    # the stag: northern lights in its shape, in the water first
    soft, white = rgb("#9ff5dd"), rgb("#f3fffb")
    s = Stag(1318, HOOF, .86)
    inside = galaxy(s, "#051d30", (741, 190, 130, .34, 1.8, "#12a98c", .8), (742, 150, 110, .5, 2.2, "#4a6cff", .7),
                    (743, 120, 80, .62, 2.8, "#a45cff", .6), (744, 90, 60, .68, 3, "#a8ffdc", .5))
    places = s.stars(RIM_STARS)
    north = rgb("#c9fff0"), rgb("#c9fff0"), white
    alone = np.zeros_like(img)
    of_light(alone, s, inside, "#2fd6b0", "#6ff0d0", soft, white)
    shine(alone, places, soft, white)
    pic, deep = mirror(alone, HOOF, 1.05, 603, 2, 34, 240)
    img[HOOF:] = 1 - (1 - img[HOOF:]) * (1 - pic * (clip(1 - deep * (H - HOOF) / 235) ** 1.1 * .62)[:, None, None])
    lay(img, rgb("#02070c"), clip((Y - 820) / 170) * .66)
    back[SHORE + 4:] = img[SHORE + 4:]                                # nothing moves behind the water
    solid[SHORE + 4:] = 0
    solid = np.maximum(solid, of_light(img, s, inside, "#2fd6b0", "#6ff0d0", soft, white))
    shine(img, places, soft, white)
    r = seeded(8)
    layers, plays = [], [glow(play, 2.2, .7) for play in (1, 2, 3)]
    for i, x in enumerate(range(180, W, 365)):                        # rays that light up, here and there along them
        c, m = plays[i % 3]
        m = clip(m * np.cos(clip(abs(X - x) / 200) * np.pi / 2) ** 2 * 1.1 - .08)
        ys, xs = edges(m[:SHORE - 40])
        y0, x0 = ys.start // 4 * 4, xs.start // 4 * 4
        small = np.uint8(np.dstack([c, m])[y0:ys.stop, x0:xs.stop] * 255 + .5)
        small = np.asarray(Image.fromarray(small, "RGBA").resize((small.shape[1] // 4, small.shape[0] // 4), Image.BOX), np.float32) / 255
        layers.append((np.pad(small, ((1, 1), (1, 1), (0, 0)), mode="edge"), x0 - 4, y0 - 4, 4, 0, 4.2 + 2.6 * r.rand(), r.rand()))
    return dict(
        back=back, img=img, solid=solid, stag=s, line=s.rim, places=places, bright=bright, soft=soft, white=white, north=north,
        layers=layers, mote=(17, 2, rgb("#7dffcf"), rgb("#f0fff9")),
        motes=[(1290 + (r.rand() - .5) * 1100, 770 - r.rand() * 60, 50 + 60 * r.rand(), -90 - 170 * r.rand(), 5 + 4 * r.rand(), r.rand(), 5 + 9 * r.rand(), .4 + .5 * r.rand()) for _ in range(22)],
        rings=[s.at([p])[0] for p in ((-37, 0), (84, -4), (157, 0))])


# ── cutting it up ─────────────────────────────────────────────────────────────
def lift(img, back, solid):
    """What has to lie on back to make img of it: as little as will do, but at least solid. A picture with an alpha."""
    a = np.maximum((img - back) / np.maximum(1 - back, 1e-3), (back - img) / np.maximum(back, 1e-3)).max(2)
    a = clip(np.maximum(a, solid))
    a[a < 1 / 255] = 0
    return np.dstack([clip(back + (img - back) / np.maximum(a, 1e-4)[..., None]) * (a > 0)[..., None], a])


def dark(w, h):
    """Something to draw a light on: how much of it there is."""
    return np.zeros((h, w, 1), np.float32)


class Out:
    """The folder the pictures go into, and the script that says where they belong."""

    def __init__(self, folder):
        self.folder, self.script = Path(folder), ["# Written by Resources/Plymouth/constellation.py as the splash is built."]

    def picture(self, name, pic):
        Image.fromarray(np.round(clip(pic) * 255).astype(np.uint8), "RGBA").save(self.folder / f"{name}.png", compress_level=9)

    def light(self, name, much, soft, white=None):
        """A light as a picture with a palette, a quarter of the size: much of it (0 to 1), soft where there is little and white where there is a lot."""
        much, k = much[..., 0] if much.ndim > 2 else much, np.linspace(0, 1, 256)[:, None]
        im = Image.fromarray(np.round(clip(much) * 255).astype(np.uint8), "P")
        im.putpalette(np.round((soft + ((soft if white is None else white) - soft) * k) * 255).astype(np.uint8).tobytes())
        im.save(self.folder / f"{name}.png", transparency=bytes(range(256)), compress_level=9)

    def value(self, **values):
        self.script += [f"{name} = {number(v)};" for name, v in values.items()]

    def table(self, name, fields, rows):
        self.value(**{f"{name}_count": len(rows)})
        self.script += [" ".join(f"{name}_{f}[{i}] = {number(v)};" for f, v in zip(fields.split(), row)) for i, row in enumerate(rows)]


def number(v):
    return f"{v:.4f}".rstrip("0").rstrip(".") if v % 1 else str(int(v))


def edges(a):
    """The part of a picture that has something on it."""
    ys, xs = (np.flatnonzero((a > 1.5 / 255).any(axis)) for axis in (1, 0))
    return slice(ys[0], ys[-1] + 1), slice(xs[0], xs[-1] + 1)


def main(scene, name, font, folder):
    out, t = Out(folder), {"forest": forest, "moon": moon, "lake": lake}[scene]()
    s, soft, white, img = t["stag"], t["soft"], t["white"], t["img"]

    # the light: when it gets to a place, half by where that is and half by how many stars have had
    # their turn by then, so that they come at an even beat (as in the rebuild panel, stars/draw.py)
    (nx, ny), = s.at([NORTH])
    ends = np.sort([x + LEAN * y for x, y, *_ in (*t["places"], (nx, ny))])
    first, far = ends[0], ends[-1] - ends[0]
    beat = [0, *(ends - first) / far, 1], [0, *(np.arange(len(ends)) + .5) / len(ends), 1]

    def when(x, y):
        at = clip((x + LEAN * y - first) / far)
        return (at + np.interp(at, *beat)) / 2

    # the front gets the name, the bar's track and the big star too
    big(img, nx, ny, *t["north"], .72)
    letters, halo = word(name, font, 46, 26), np.zeros((H, W), np.float32)
    h, w = letters.shape
    x, y = round((W - w) / 2), round(NAME_Y - h / 2)
    halo[y:y + h, x:x + w] = letters
    light(img, white, clip(blur(halo, 9) * .55))
    lay(img, white, halo * .96)
    x = (W - BAR_W) // 2
    light(img[BAR_Y:BAR_Y + 2, x:x + BAR_W], soft, np.full((2, BAR_W), .22, np.float32))
    Image.fromarray(dither(t["back"])).save(out.folder / "back.bmp")
    front = lift(img, t["back"], t["solid"])
    ys, xs = edges(front[..., 3])
    out.picture("front", front[ys, xs])
    out.value(picture_w=W, picture_h=H, front_x=xs.start, front_y=ys.start, bar_x=x, bar_y=BAR_Y, bar_w=BAR_W)

    # what is between them: where, how much larger, how fast it drifts, or how long it takes to come and go, and where in that it starts
    for i, (pic, *_) in enumerate(t["layers"]):
        out.light(f"layer-{i}", *pic) if isinstance(pic, tuple) else out.picture(f"layer-{i}", pic)
    out.table("layer", "x y scale speed every from", [rest for _, *rest in t["layers"]])

    # the light along the lines, then the stars
    u, rows = when(X, Y), []
    much = 1 - (1 - clip(t["line"] * 1.1)) * (1 - clip(blur(t["line"], 5) * 1.1))
    for i in range(STEPS):
        here = much * clip(1 - abs(u * (STEPS - 1) - i))
        high = np.flatnonzero((here > 1.5 / 255).any(1))
        for lot in np.split(high, np.flatnonzero(np.diff(high) > 16) + 1):      # its back and its feet are pictures of their own
            if len(lot):
                ys, xs = edges(here[lot[0]:lot[-1] + 1])
                out.light(f"part-{len(rows)}", here[lot[0]:lot[-1] + 1][ys, xs], soft, white)
                rows.append((xs.start, lot[0] + ys.start, i / (STEPS - 1)))
    out.table("part", "x y at", rows)
    for z in (1, 2, 3):
        r = 32 + 14 * z
        pic = dark(2 * r + 1, 2 * r + 1)
        spot(pic, r, r, r, 1, .85, 2.2)
        spot(pic, r, r, 7 + 3 * z, 1, 1, .8)
        glint(pic, r, r, r, 1, 1)
        glint(pic, r, r, r * .6, 1, 1)
        out.light(f"flare-{z}", pic, soft, white)
    out.table("star", "x y size at", sorted(((round(x), round(y), z, float(when(x, y))) for x, y, z in t["places"]), key=lambda p: p[3]))
    pic = dark(221, 221)
    spot(pic, 110, 110, 110, 1, .55, 2.4)
    big(pic, 110, 110, 1, 1, 1)
    glint(pic, 110, 110, 108, 1, .9)
    out.light("north", pic, *t["north"][::2])
    out.value(north_x=round(nx), north_y=round(ny), north_at=float(when(nx, ny)))

    # stars that twinkle: bright ones with nothing in front of them, well apart
    for i, r in enumerate((17, 26)):
        pic = dark(2 * r + 1, 2 * r + 1)
        spot(pic, r, r, r * .7, 1, .5, 2.4)
        spot(pic, r, r, 3.2 + i, 1, 1, .7)
        glint(pic, r, r, r, 1, 1)
        out.light(f"twinkle-{i}", pic, rgb("#cfe6ff"), rgb("#ffffff"))
    chosen, r = [], seeded(9)
    for x, y, q in sorted(t["bright"], key=lambda p: -p[2]):
        if 330 < x < W - 330 and y > 20 and front[int(y), int(x), 3] == 0 and all(np.hypot(x - a, y - b) > 150 for a, b, *_ in chosen):
            chosen.append((round(x), round(y), int(q > .9), 2.6 + 3.4 * r.rand(), r.rand()))
    out.table("twinkle", "x y size every from", chosen[:16])

    # a shooting star: the way it goes is the way its tail lies, to the right
    pic, n = dark(330, 130), 260
    for i in range(n):
        spot(pic, 12 + 300 * i / n, 10 + 104 * i / n, 1 + 1.9 * i / n, 1, .10 + .55 * (i / n) ** 2, .9)
    spot(pic, 312, 114, 15, 1, .7, 2.2)
    out.light("shooting", pic, soft, white)
    out.table("shot", "x y", [(1500, 30), (40, 40), (1560, 110), (0, 150)])

    # fireflies, embers
    r, core, *colors = t["mote"]
    pic = dark(2 * r + 1, 2 * r + 1)
    spot(pic, r, r, r, 1, .6, 2.4)
    spot(pic, r, r, core, 1, .95, .7)
    out.light("mote", pic, *colors)
    out.table("mote", "x y dx dy life from sway most", t["motes"])

    # rings on the water, from where it stands
    n = 14 if "rings" in t else 0
    for i in range(n):
        k = (i + .5) / n
        rx = 8 + 112 * k ** .8
        ry = rx * .2
        yy, xx = np.mgrid[-int(ry + 6):int(ry + 6) + 1, -int(rx + 6):int(rx + 6) + 1]
        d = np.hypot(xx / rx, yy / ry)
        steep = np.hypot(xx / rx ** 2, yy / ry ** 2) / np.maximum(d, 1e-3)      # so that the line is as wide all the way round
        out.light(f"ring-{i}", np.exp(-((d - 1) / np.maximum(steep, 1e-4) / 1.3) ** 2) * (1 - k) ** 1.3 * .8, soft)
    out.value(ring_steps=n)
    out.table("ring", "x y at", [(round(x), round(y) + 2, float(when(x, y))) for x, y in t.get("rings", [])])

    # the loading bar's light: a small star and the tail behind it
    out.light("tail", np.repeat(np.linspace(0, 1, 170)[None] ** 2, 2, 0), soft, white)
    pic = dark(41, 41)
    spot(pic, 20, 20, 18, 1, .55, 2.4)
    glint(pic, 20, 20, 15, 1, 1)
    spot(pic, 20, 20, 3.6, 1, 1, .7)
    out.light("head", pic, soft, white)
    Image.new("RGB", (8, 8)).save(out.folder / "black.png")
    (out.folder / "layout.script").write_text("\n".join(out.script) + "\n")


if __name__ == "__main__":
    main(*sys.argv[1:])
