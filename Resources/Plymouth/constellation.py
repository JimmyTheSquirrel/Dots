"""The boot splash's pictures: python3 constellation.py NAME FONT OUT

Modules/Boot/plymouth.nix runs this as the splash is built. paint.py has the brushes. OUT gets
    back.bmp       what is behind everything that moves (a BMP, which plymouth can simply copy)
    front.png      what is in front of it: the stag, the ground, the nearest firs, the name
    layer-*.png    the mist that drifts between the two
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


class Stag:
    """The stag standing at x, y, k times its own size: its shape, and where the light on it goes."""

    def __init__(self, x, y, k):
        self.x, self.y, self.k = x, y, k
        body, horns = Shape(4), Shape(4)
        for part in (*LEGS, BODY, *EARS, TAIL):
            body.poly(self.at(curve(part, True)))
        for side in (-1, 1):
            for line, w0, w1 in ((BEAM, 18, 3), *((line, w, 2) for line, w in TINES)):
                line = curve([(MID + side * x, y) for x, y in line])
                horns.poly(self.at(taper(line, w0, w1)))
        self.body, self.horns = body.done(), horns.done()
        self.all = np.maximum(self.body, self.horns)
        b = blur(self.all, 1.5)
        self.rim = clip(4 * b * (1 - b)) ** 1.4
        self.up = clip((y - Y) / (636 * k))                           # how high in it a place is

    def at(self, pts):
        return [(self.x + p[0] * self.k, self.y + p[1] * self.k, *p[2:]) for p in pts]

    def stars(self):
        return self.at(RIM_STARS + [(MID + side * x, y, z) for side in (-1, 1) for x, y, z in ANTLER_STARS])


def shine(img, places, soft, white):
    """The stag's stars."""
    for x, y, z in places:
        spot(img, x, y, 8 + 7 * z, soft, .6, 2.2)
        spot(img, x, y, 2.2 + 1.25 * z, white, 1, .55)
        glint(img, x, y, 9 + 7 * z, white, .95)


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


# ── what the forest is made of ────────────────────────────────────────────────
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


def mist(seed, high, color, a, cx=520, cy=70):
    """A strip of mist as wide as the picture, whose right end meets its left."""
    m = clip((cloud(seed, cx, cy, 5, .55, W, high, loop=True) - .38) / .62) ** 1.25
    return m * np.sin(np.linspace(0, np.pi, high))[:, None] ** 1.5 * a, rgb(color)


# ── the night ─────────────────────────────────────────────────────────────────
# It paints what is behind, says what moves in front of that, and then paints the rest on a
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
    places = s.stars()
    shine(img, places, soft, white)
    r = seeded(5)
    return dict(
        back=back, img=img, solid=solid, stag=s, places=places, bright=bright, soft=soft, white=white,
        north=(gold, rgb("#ffe9bd"), rgb("#fffaf0")),
        layers=[(mist(71, 150, "#5b9aa6", .50), 664, 13), (mist(72, 120, "#6fb0ba", .42, 420, 60), 728, 26)],
        mote=(22, 2.6, rgb("#ffc766"), rgb("#fff1cf")),
        motes=[(W / 2 + (r.rand() - .5) * 1750, 812 - r.rand() ** 1.4 * 230, 70 + 80 * r.rand(), -46 * r.rand() + 12, 5 + 4 * r.rand(), r.rand(), 8 + 10 * r.rand(), .55 + .45 * r.rand()) for _ in range(26)])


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


def main(name, font, folder):
    out, t = Out(folder), forest()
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

    # the mist between them: how far down, and how fast it drifts
    for i, (pic, *_) in enumerate(t["layers"]):
        out.light(f"layer-{i}", *pic)
    out.table("layer", "y speed", [rest for _, *rest in t["layers"]])

    # the light along the lines, then the stars
    u, rows = when(X, Y), []
    much = 1 - (1 - clip(s.rim * 1.1)) * (1 - clip(blur(s.rim, 5) * 1.1))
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

    # the fireflies
    r, core, *colors = t["mote"]
    pic = dark(2 * r + 1, 2 * r + 1)
    spot(pic, r, r, r, 1, .6, 2.4)
    spot(pic, r, r, core, 1, .95, .7)
    out.light("mote", pic, *colors)
    out.table("mote", "x y dx dy life from sway most", t["motes"])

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
