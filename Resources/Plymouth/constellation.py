"""Paints Sisyphus's boot splash: python3 constellation.py FIGURE NAME FONT OUT

Modules/Boot/plymouth.nix runs this as the splash is built. FIGURE is Modules/Boot/_constellation.nix
as JSON: the seven stars, and the lines between them, which the boot menu has too. OUT gets the
pictures, and layout.script, which tells constellation.script where they go.

The night is nearly black, with small stars, and along the bottom of it lies a nebula: glowing gas in
thin veils, one behind the other. Which colour it glows in depends on how far a place is from the edge
that faces the constellation, as in the pictures from space: a haze over it, the pale edge itself, a
strong colour under it and a dark one deep in, and dark dust in front. It's painted twice, dim and lit.
The dim one is the night (back.bmp); the lit one goes over it in three parts (glow-*.png), and the
script lights each up with the lines above it.

Every random number comes from a fixed seed, so a build always paints the same.
"""
import json
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

W, H = 2560, 1080                                                     # DP-2's own size
MX, MY = W // 2, H // 2                                               # the figure's places are from the middle of the screen
NAME_Y, BAR_Y, BAR_W, LIGHT_W = MY + 231, MY + 266, 240, 110
PAD = 3                                                               # the margin round each line's picture
K = 4                                                                 # things are drawn this much larger, and made small again

SKY = "#010207", "#03060f", "#07101f"                                 # from the top down
GAS = "#2a62c4", "#ffdcba", "#e0603a", "#6a1c50"                      # the haze over the edge, the edge, under it, deep in
MUCH = .36, 1.0, 1.55, 1.0                                            # how much light each of the four gives
DIM, LIT = .34, 1.10                                                  # all of it, before the lines reach it and with them
SKY_STARS = 430

# The gas is soft, so it's worked out at half size. Places in it are measured in screen heights from the middle.
w, h = W // 2, H // 2
V, U = np.mgrid[0:h, 0:w].astype(np.float32)
U, V = (U + .5 - w / 2) / h, (V + .5 - h / 2) / h

# Three banks of it, the nearest first: a seed, how fine, how far down it begins (in the middle, far left, far right),
# how ragged, how much light, how much dust, and of how many veils.
BANKS = [(71, 3.1, .535, .345, .410, .19, .28, 2.8, 6),
         (5, 2.3, .490, .240, .335, .23, 1.0, 1.1, 8),
         (33, 1.6, .440, .140, .260, .23, .80, .6, 6)]


def rgb(text):
    return np.array([int(text[i:i + 2], 16) for i in (1, 3, 5)], np.float32) / 255


def light(text):
    """A colour as an amount of light: two lights on one place add up, two screen colours don't."""
    return rgb(text) ** 2.2


def screen(img):
    """Light as screen colours: very bright only gets close to white."""
    return (1 - np.exp(-1.15 * img)) ** (1 / 2.2)


def step(a, b, x):
    """0 up to a, 1 from b, and smooth in between."""
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def lay(img, color, a):
    """Paint a colour over the picture, a of it (0 to 1, for every pixel)."""
    img += (color - img) * a[..., None]


def drawn(w, h, draw):
    """How much of each pixel of a w x h picture a drawing covers."""
    im = Image.new("L", (w * K, h * K))
    draw(ImageDraw.Draw(im))
    return np.asarray(im.resize((w, h), Image.BOX), np.float32) / 255


def away(x, y, ends):
    """How far a place is from the nearest of the lines."""
    a, b = ends[:, 0], ends[:, 1] - ends[:, 0]
    t = np.clip(((np.array([x, y]) - a) * b).sum(1) / (b * b).sum(1), 0, 1)
    return np.hypot(*(np.array([x, y]) - a - t[:, None] * b).T).min()


# ── the nebula ──────────────────────────────────────────────────────────────
def noise(x, y, seed, z, n=5, gain=.5):
    """Perlin's noise, and finer noise on that, n times. It changes smoothly with z: one veil's shape carries on into the next."""
    out, a, total = 0, 1., 0
    for i in range(n):
        r = np.random.RandomState(seed * 101 + i)
        p = np.concatenate([r.permutation(256)] * 2)
        turn = r.rand(256) * 2 * np.pi + z * (1 + .35 * i) * (r.rand(256) * 2 - 1) * 2.2
        gx, gy = np.cos(turn).astype(np.float32), np.sin(turn).astype(np.float32)
        x0, y0 = np.floor(x), np.floor(y)
        fx, fy, xi, yi = x - x0, y - y0, x0.astype(np.int32) & 255, y0.astype(np.int32) & 255

        def corner(dx, dy):
            q = p[p[(xi + dx) & 255] + yi + dy]
            return gx[q] * (fx - dx) + gy[q] * (fy - dy)

        u, v = (t * t * t * (t * (t * 6 - 15) + 10) for t in (fx, fy))
        top, low = corner(0, 0), corner(0, 1)
        top += u * (corner(1, 0) - top)
        low += u * (corner(1, 1) - low)
        out = out + a * 1.5 * (top + v * (low - top))
        total += a
        a *= gain
        x, y = 1.62 * x + 1.18 * y + 13.7, 1.62 * y - 1.18 * x - 7.3  # twice as fine, and turned, so that no grid shows
    return (out / total).astype(np.float32)


def threads(x, y, seed, z):
    """Fine bright threads: folds in the noise, and finer folds along those."""
    out, a, total, near = 0, 1., 0, 1.
    for i in range(8):
        fold = np.clip(1 - 1.9 * np.abs(noise(x, y, seed + 3 * i, z * (1 + .4 * i), 1)), 0, 1) ** 2 * near
        near = np.clip(1.7 * fold + .08, 0, 1)
        out = out + a * fold
        total += a
        a *= .68
        x, y = 1.58 * x + 1.12 * y + 3.1, 1.58 * y - 1.12 * x + 7.7
    return (out / total * 1.9).astype(np.float32)


def veil(job):
    """One veil of a bank: how much of each of the four kinds of light it gives, and how much dust is in it."""
    bank, i = job
    seed, fine, middle, left, right, ragged, glow, dust, veils = BANKS[bank]
    x, y, z = U * fine + 51.2, V * fine * 1.15 + 1.7, i * .05
    px, py = noise(x * .75, y * .75, seed, z, 3), noise(x * .75 + 5.2, y * .75 + 1.3, seed + 1, z, 3)       # stirs the rest
    n = noise(x + .55 * px, y + .55 * py, seed + 2, z, 9, .58)
    f = threads(x * 1.1 + .45 * py, y * 1.1 + .45 * px, seed + 10, z)
    edge = middle + (np.where(U < 0, left, right) - middle) * step(0, 1.15, np.abs(U)) + .02 * np.sin(U * 4.1 + bank)
    deep = V - edge + ragged * n + .02 * (i / veils - .5)             # how far into the bank a place is; less than 0 is outside
    inside = np.clip(deep, 0, None)
    return np.stack([
        glow * np.exp(-(np.clip(deep, None, 0) / .070) ** 2) * step(.09, -.03, deep) * (.45 + .6 * n + .6 * f),
        glow * np.exp(-((deep - .010) / .015) ** 2) * (.04 + 1.25 * f ** 1.5),
        glow * step(-.005, .05, deep) * np.exp(-inside / .055) * (.10 + f),
        glow * step(.01, .14, deep) * np.exp(-inside / .20) * (.22 + .8 * f),
        dust * step(0, .10, deep) * np.clip(.35 + 1.2 * n + .5 * (1 - f), 0, 1.6),
    ]).astype(np.float32) / veils


def spread(a, r):
    """The light in a, spread about r pixels out."""
    kernel = np.exp(-np.arange(-4, 5) ** 2 / 5)
    q = np.asarray(Image.fromarray(a).resize((w // (r // 3), h // (r // 3)), Image.BOX))
    for axis in (0, 1):
        q = np.apply_along_axis(lambda row: np.convolve(np.pad(row, 4, "edge"), kernel / kernel.sum(), "valid"), axis, q)
    return np.asarray(Image.fromarray(q.astype(np.float32)).resize((w, h), Image.BICUBIC))


def nebula():
    """The gas's light, and how much of what's behind it can still be seen; both at the picture's full size."""
    clear, lights, gas = np.ones((h, w), np.float32), np.zeros((4, h, w), np.float32), np.zeros((h, w, 3), np.float32)
    with ThreadPoolExecutor(4) as pool:                               # the nearest veil first, and each hides some of the ones behind it
        for v in pool.map(veil, [(bank, i) for bank, b in enumerate(BANKS) for i in range(b[-1])]):
            lights += clear * v[:4]
            clear *= np.exp(-1.6 * v[4])
    # brightest under the constellation, whose light it is, and dark along the bottom of the screen
    fall = (.42 + .70 / (1 + (np.hypot(U * .62, V + .09) / .62) ** 2.6)) * (1 - .55 * step(.34, .50, V))
    for a, much, color in zip(lights, MUCH, GAS):
        a = (a * much * fall).astype(np.float32)
        gas += (.80 * a + .30 * spread(a, 14) + .16 * spread(a, 60))[..., None] * light(color)

    def large(a):
        return np.asarray(Image.fromarray(a).resize((W, H), Image.BICUBIC)).clip(0, None)

    return np.dstack([large(np.ascontiguousarray(gas[..., i])) for i in range(3)]), large(clear).clip(0, 1)


# ── the sky ─────────────────────────────────────────────────────────────────
def night(clear, at, stars, ends):
    """What's behind the gas, as light: the sky, its small stars, and a faint glow round each of the seven. None of the small
    ones is close enough to the constellation, the name or the bar to be taken for a part of them."""
    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    v, (top, middle, low) = ((y + .5) / H)[..., None], (light(c) for c in SKY)
    img = np.where(v < .5, top + (middle - top) * step(0, .5, v), middle + (low - middle) * step(.5, 1, v)) * clear[..., None]

    def around(px, py, r):
        part = np.s_[max(0, int(py) - r):int(py) + r + 1, max(0, int(px) - r):int(px) + r + 1]
        return part, np.hypot(x[part] - px, y[part] - py)

    r, left, tints = np.random.RandomState(8), SKY_STARS, [light(c) for c in ("#ffffff", "#cfe4ff", "#dcebff", "#f4f1ff")]
    while left:
        px, py, q = r.rand() * W, r.rand() * H, r.rand() ** 9         # q: nearly all are faint, and a few bright
        near = away(px, py, ends)
        if near < 46 or (abs(px - MX) < 210 and NAME_Y - 56 < py < BAR_Y + 54):
            continue
        left -= 1
        if near < 230:
            q *= .3
        size, much = .5 + .75 * q, (.03 + .22 * r.rand() ** 2.5 + .9 * q) * clear[int(py), int(px)] ** 2
        part, d = around(px, py, 16)
        img[part] += (much * (np.exp(-d ** 2 / (2 * size ** 2)) + .010 * np.exp(-d ** 2 / 30)))[..., None] * tints[r.randint(4)]
    for (px, py), s in zip(at, stars):
        part, d = around(px, py, 130)
        d = d * 5 / s["r"]
        img[part] += (.024 * np.exp(-(d / 13) ** 2) + .0072 * np.exp(-(d / 34) ** 1.6))[..., None] * light("#bcd9f2")
    return img.astype(np.float32)


def dither(img):
    """To whole numbers with a grain finer than one step, so that a dark sky doesn't show as bands. (One small square of
    it over and over: nobody can see that, and the picture packs into a good deal less.)"""
    grain = np.tile(np.random.RandomState(5).rand(64, 64), (H // 64 + 1, W // 64 + 1))[:H, :W, None]
    return np.clip(np.round(img * 255 + grain - .5), 0, 255).astype(np.uint8)


def word(text, font, size, track):
    """Letters set wide apart: how much of each pixel they cover."""
    font, at, x = ImageFont.truetype(font, size * K), [], K
    for c in text:
        at.append(x)
        x += font.getlength(c) + track * K
    a = drawn(int(x / K) - track + 2, size * 2, lambda pen: [pen.text((x, size), c, font=font, fill=255) for c, x in zip(text, at)])
    rows = np.flatnonzero(a.max(1) > .02)
    return a[rows[0]:rows[-1] + 1]


def main(figure, name, font, out):
    figure, out = json.loads(Path(figure).read_text()), Path(out)
    stars, links, star, line = figure["stars"], figure["links"], rgb(figure["starColour"]), rgb(figure["lineColour"])
    at = [(MX + s["x"], MY + s["y"]) for s in stars]
    script = ["# Written by Resources/Plymouth/constellation.py as the splash is built."]

    def value(**values):
        script.extend(f"{n} = {v};" for n, v in values.items())

    def picture(name, color, a):
        """One colour, as much of it as a says, as a picture with a palette: a quarter of the size."""
        im = Image.fromarray(np.round(np.clip(a, 0, 1) * 255).astype(np.uint8), "P")
        im.putpalette(np.tile(np.round(color * 255).astype(np.uint8), 256).tobytes())
        im.save(out / f"{name}.png", transparency=bytes(range(256)), compress_level=9)

    # what stays where it is: the night, the name, and the bar's track; once with the gas dim, once with it lit
    gas, clear = nebula()
    sky, letters = night(clear, at, stars, np.array([(at[a], at[b]) for a, b in links], np.float32)), word(name, font, 18, 14)
    x, y = round(MX - letters.shape[1] / 2), round(NAME_Y - letters.shape[0] / 2)
    bar_x, both = MX - BAR_W // 2, []
    for much in (DIM, LIT):
        img = screen(sky + much * gas)
        lay(img[y:y + letters.shape[0], x:x + letters.shape[1]], rgb("#c6d0d8"), letters)
        lay(img[BAR_Y - 1:BAR_Y + 1, bar_x:bar_x + BAR_W], line, np.full((2, BAR_W), .16, np.float32))
        both.append(dither(img))
    Image.fromarray(both[0]).save(out / "back.bmp")

    # The lit one in three, left, middle and right, each fading out into the next. (By the square root, or there would be
    # a darker gap between two of them: they're laid one over the other, not added up.)
    x, down = np.arange(W), step(560, 700, np.arange(H))[:, None]
    a, b = step(330, 1190, x), step(1370, 2230, x)
    for i, much in enumerate((1 - a, a - b, b)):
        alpha = np.round(255 * down * np.sqrt(much)).astype(np.uint8)
        xs, ys = np.flatnonzero(alpha.any(0)), np.flatnonzero(alpha.any(1))
        cut = np.s_[ys[0]:, xs[0]:xs[-1] + 1]
        Image.fromarray(np.dstack([both[1][cut], alpha[cut]]), "RGBA").save(out / f"glow-{i}.png", compress_level=9)
        script.append(f"glow_x[{i}] = {xs[0]}; glow_y[{i}] = {ys[0]};")
    value(picture_w=W, picture_h=H, bar_x=bar_x, bar_y=BAR_Y, bar_w=BAR_W, pad=PAD, glow_count=3, star_count=len(stars), line_count=len(links))

    for i, (s, (x, y)) in enumerate(zip(stars, at)):
        n, r = 2 * int(np.ceil(s["r"])) + 4, s["r"]
        picture(f"star-{i}", star, drawn(n, n, lambda pen: pen.ellipse([(n / 2 - r) * K, (n / 2 - r) * K, (n / 2 + r) * K, (n / 2 + r) * K], fill=255)))
        script.append(f"star_x[{i}] = {x}; star_y[{i}] = {y};")

    # a line's picture is the box round it and a margin, nothing else on it: the script shows as much of it as is drawn by then
    for i, (a, b) in enumerate(links):
        (ax, ay), (bx, by) = at[a], at[b]
        x, y = min(ax, bx) - PAD, min(ay, by) - PAD
        picture(f"line-{i}", line, .6 * drawn(abs(ax - bx) + 2 * PAD, abs(ay - by) + 2 * PAD, lambda pen: pen.line(
            [(ax - x) * K, (ay - y) * K, (bx - x) * K, (by - y) * K], fill=255, width=round(1.8 * K))))
        script.append(f"line_ax[{i}] = {ax}; line_ay[{i}] = {ay}; line_bx[{i}] = {bx}; line_by[{i}] = {by};")

    # the light that runs along the bar: brightest in the middle, nothing at both ends
    picture("light", star, np.repeat(np.interp(np.linspace(0, 1, LIGHT_W), [0, .25, .5, .75, 1], [0, .25, 1, .25, 0])[None], 2, 0))
    Image.new("RGB", (8, 8)).save(out / "black.png")
    (out / "layout.script").write_text("\n".join(script) + "\n")


if __name__ == "__main__":
    main(*sys.argv[1:])
