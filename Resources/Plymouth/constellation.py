"""Paints Sisyphus's boot splash: python3 constellation.py FIGURE NAME FONT OUT

Modules/Boot/plymouth.nix runs this as the splash is built. FIGURE is Modules/Boot/_constellation.nix
as JSON: the seven stars, and the lines between them, which the boot menu has too. OUT gets the
pictures, and layout.script, which tells constellation.script where they go.

The night is nearly black, with small stars, and along the bottom of it lies a nebula: billows of gas,
made of many thin veils, one behind the other. It is peach in some places and violet in others. The light
on it comes from above, from the constellation, and how much of that gets to a place is how bright it is:
pale where all of it does, then the gas's own colour, then dark purple. A blue haze hangs behind it. (An
edge that is drawn as one, or fine shapes that are pulled along with the large ones, look like brush
strokes, and billows that are bright along their edge and dark right below it look like layers: rock
saw both straight away.)

It drifts the way a cloud does: what is near a little faster than what is far, some places a little faster
than others, and nowhere an edge where that changes. (Rows that each had a speed of their own, and swayed,
looked like "4 layers moving out of sync".) Every bit of gas has its own speed for that, and is shared out
between two of BODIES pictures, those whose speeds are nearest to it. All the script does is slide them,
one over the other. They are cut into strips: only their soft edges have to be see-through, which costs
Plymouth a lot more than a solid picture does, and what is hidden all the time needn't be there at all.
The gas is always lit: a light that passed over it, and left it dark behind, looked "really strange" (rock).

Every random number comes from a fixed seed, so a build always paints the same.
"""
import json
import os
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

SKY = "#010208", "#040512", "#0b0c26"                                 # from the top down
GAS = ("#ffe9d6", "#f8867a", "#5c2060"), ("#ffe0f0", "#b464dc", "#301c78")     # peach, violet: each from the most light to the least
HAZE = "#3a66e0"
SKY_STARS, SPECKS = 430, 60                                           # the small stars behind the gas, and those in front of it

# The gas begins at row TOP. Down to row CLEAR there is only some on the left, up to column LEFT: right of that is where the
# constellation glows, and nothing may move there.
TOP, CLEAR, LEFT = 440, 600, 640

# Its strips are STRIP high, and a number of BLOCKs wide. It takes SETS frames to move them all: every so many of them at a time.
STRIP, BLOCK, SETS = 16, 32, 3

# It drifts to the right: the nearest of the BODIES and the farthest this many pixels a second, and the others in between, but
# slower and slower, and never further than in REST seconds. Painted here is how it looks after EVEN of them. DIFFER is how much
# the speed differs from place to place, in banks: at 1, some of a bank drifts as fast as the one in front of it does elsewhere.
BODIES, SPEED, REST, EVEN, DIFFER = 6, (20, 9), 25, 5, 1.
SPEEDS = np.linspace(*SPEED, BODIES)
X0 = -SPEED[0] * (REST - EVEN) - 4                                    # so this is how wide it has to be
X1 = X0 + -(-(W + SPEED[0] * EVEN + 4 - X0) // BLOCK) * BLOCK
ENDS = LEFT + SPEED[1] * (REST - EVEN) + 40                           # and this is how far to the right that on the left ever gets

# Three banks of gas, the nearest first: a seed, how fine, how far down it begins (in the middle, far left, far right), how
# ragged, how soft its edge is, how bright, how thick, and how much of it gets to be pale. Places in it are in screen heights from
# the middle. Each is of VEILS veils, and the last one reaches DEPTH higher than the first. In some places it's SOFT softer.
BANKS = [(71, 3.1, .535, .345, .410, .19, .15, .34, 1.5, .30),
         (5, 2.3, .490, .240, .335, .23, .08, .90, 1.0, .55),
         (33, 1.6, .440, .140, .260, .23, .08, .78, .7, .55)]
VEILS, DEPTH, SOFT = 10, .14, .12
V, U = np.mgrid[0:H - TOP, 0:X1 - X0].astype(np.float32)
U, V = (U + .5 + X0 - W / 2) / H, (V + .5 + TOP - H / 2) / H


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


def spread(a, r):
    """The picture a, blurred: three times over, the mean of what is up to r pixels away."""
    def means(a):                                                     # along the rows
        total = np.cumsum(np.pad(a, ((0, 0), (r + 1, r)), "edge"), 1, np.float64)
        return ((total[:, 2 * r + 1:] - total[:, :-2 * r - 1]) / (2 * r + 1)).astype(np.float32)

    for _ in range(3):
        a = means(means(a).T).T
    return a


# ── the nebula ──────────────────────────────────────────────────────────────
def noise(x, y, seed, z=0., n=5, gain=.5, only=range(99), puff=0.):
    """Perlin's noise, and finer noise on that, n times over; only: which of those it gives. It changes smoothly with z, so
    one veil's shape carries on into the next. puff: how much of it is folded over, which makes it billow."""
    out, a, total = 0, 1., 0
    for i in range(n):
        if i in only:
            r = np.random.RandomState(seed * 101 + i)
            p = np.concatenate([r.permutation(256)] * 2)
            turn = r.rand(256) * 2 * np.pi + z * (1 + .5 * i) * (r.rand(256) * 2 - 1) * 2.2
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
            v = 1.5 * (top + v * (low - top))
            out = out + a * ((1 - puff) * v + puff * (.55 - 2.2 * np.abs(v)) if puff else v)
        total += a
        a *= gain
        x, y = 1.62 * x + 1.18 * y + 13.7, 1.62 * y - 1.18 * x - 7.3  # twice as fine, and turned, so that no grid shows
    return (out / total).astype(np.float32)


def under(a, by):
    """The picture a, moved down: what is above a place."""
    out = np.zeros_like(a)
    out[by:] = a[:-by]
    return out


def bank(which, pool):
    """One bank's veils, the nearest first: of each, how much gas is at each place, and how much light that gives: the pale, the
    gas's own colour, and the dark, each by itself. And how far into the bank a place is."""
    seed, fine, middle, left, right, ragged, soft, bright, thick, pale = BANKS[which]
    x, y = U * fine + 51.2, V * fine * 1.15 + 1.7
    px, py = noise(x * .75, y * .75, seed, n=3), noise(x * .75 + 5.2, y * .75 + 1.3, seed + 1, n=3)                 # stirs the rest

    # how far into the bank a place is, going by its large shapes; less than 0 is outside
    edge = middle + (np.where(U < 0, left, right) - middle) * step(0, 1.15, np.abs(U)) + .02 * np.sin(U * 4.1 + which)
    deep = V - edge + ragged * noise(x + .55 * px, y + .55 * py, seed + 2, n=9, gain=.58, only=range(3))
    soft = soft + SOFT * step(-.12, .22, noise(U * 1.7 + 7.7, V * 1.7 + 3.1 + 5 * which, 640 + which, n=3))

    def veil(i):
        """How much gas is at each place of a veil, and how much of the light that takes just below it: some for its fine shapes,
        more for its billows. Its fine shapes are hardly stirred: they'd be drawn out into strokes."""
        z = (i + .5) / VEILS
        d = deep + DEPTH * (z - .5) + ragged * noise(x + .12 * px, y + .12 * py, seed + 2, z * .9, 8, .58, range(3, 8), .35)
        d = step(0, soft, d) * np.clip(.42 + 1.92 * noise(x * 1.3 + 7.7 + .1 * py, y * 1.3 + 2.2 - .1 * px, seed + 60, z * .7, 8, .56,
                                                          puff=.35), 0, 1.8)
        return d, 1.8 * under(spread(d, 2), 4) + 3.6 * under(spread(d, 5), 12) + 12 * under(spread(d, 13), 32)

    veils = list(pool.map(veil, range(VEILS)))
    # what stands in the light's way further up: the further, the softer its shadow
    whole, ways = sum(d for d, near in veils) / VEILS, (0, 5, 12, 26, 56, 118, 240)
    above = sum(pool.map(lambda a, b: under(spread(whole, max(2, round(b * .42))), b) * (b - a) / H, ways, ways[1:]))

    def lit(i):
        d, near = veils[i]
        way = 105 * (1.35 - .8 * i / VEILS) * above + near
        way = 9 * (1 - np.exp(-way / 9))                              # some light gets everywhere: it's gas, not ground
        return thick * d, bright * np.dstack([
            5.3 * pale * np.exp(-2.4 * way),
            4.5 * np.exp(-.7 * way) * (1 - .8 * np.exp(-2 * way)),
            (2.6 * np.exp(-.28 * way) * (1 - .6 * np.exp(-way)) + .07) * (.23 + 1.4 * d)])

    return list(pool.map(lit, range(VEILS))), deep


def nebula(pool):
    """The gas, as BODIES pictures, the nearest first: their colours, and how much of what's behind them they hide. The last one has
    the haze and the sky in it, and hides everything."""
    much, clear = np.zeros((BODIES,) + U.shape + (3,), np.float32), np.ones((BODIES,) + U.shape, np.float32)
    differs = np.clip(2.6 * noise(U * 1.35 + 17.3, V * 2.2 + 6.1, 777, n=2), -1, 1)
    for which in range(len(BANKS)):
        veils, deep = bank(which, pool)

        def take(k):
            """A body's share of each veil, the nearest first: each hides some of the next."""
            for i, (d, glow) in enumerate(veils):
                at = np.clip((which + (i + .5) / VEILS + DIFFER * (1 + differs)) / (len(BANKS) + 2 * DIFFER), 0, 1) * (BODIES - 1)
                share = np.clip(1 - np.abs(at - k), 0, 1)
                if share.any():
                    left = np.exp(-d * share)
                    much[k] += (clear[k] * (1 - left))[..., None] * glow
                    clear[k] *= left

        list(pool.map(take, range(BODIES)))
    haze = .51 * np.exp(-(np.clip(deep, None, 0) / .085) ** 2) * step(.06, -.03, deep) \
        * np.clip(.42 + 1.5 * noise(U * BANKS[-1][1] * 1.5 + 80.8, V * BANKS[-1][1] * 1.725 + 11.55, 202, n=5, gain=.5), .02, None)

    # its colours: here the one, there the other, in large soft patches; and it's brightest under the constellation, dark along the
    # bottom of the screen, and some of it glows more than the rest
    other = step(-.16, .20, noise(U * 1.25 + 9.1, V * 1.9 + 4.4, 91, n=3))[..., None]
    bright = ((.42 + .70 / (1 + (np.hypot(U * .62, V + .09) / .62) ** 2.6)) * (1 - .6 * step(.36, .50, V))
              * np.clip(1 + 3.5 * noise(U * 1.6 + 31.3, V * 2.72 + 12.1, 311, n=4), .16, 2.4))[..., None]

    def coloured(k):
        a, b = (much[k] @ np.array([light(c) for c in gas], np.float32) for gas in GAS)
        img = a + (b - a) * other
        return (img if k < BODIES - 1 else img + (clear[k] * haze)[..., None] * light(HAZE)) * bright

    bodies = list(pool.map(coloured, range(BODIES)))
    img, seen = 0, 1                                                  # all of them, one over the other, for the glow
    for body, open_ in zip(bodies, clear):
        img, seen = img + seen * body, seen * open_[..., None]
    soft = list(pool.map(lambda i: spread(img[..., i[0]], i[1]), [(i, r) for r in (13, 60) for i in range(3)]))
    glow = .286 * np.dstack(soft[:3]) + .237 * np.dstack(soft[3:])
    x, y = (np.arange(X0, X1) + .5)[None], (np.arange(TOP, H) + .5)[:, None]

    def finished(k):
        """What is brighter than what is round it gets brighter still, and what is darker, darker; then the glow of it all."""
        last = k == BODIES - 1
        there = np.ones(U.shape, np.float32) if last else 1 - clear[k] + 1e-3
        img = bodies[k] / there[..., None]                            # as bright as it is by itself, also where there's little of it
        grey = img.mean(2) + .01
        around = [spread(grey * there, r) / spread(there, r) for r in (3, 9)]
        img = .84 * img * np.clip((grey ** 2 / around[0] / around[1]) ** .4, .4, 2.)[..., None] + glow
        grey = img.mean(2, keepdims=True)
        img = .98 * np.clip(grey + 1.22 * (img - grey), 0, None)
        end = LEFT - (SPEEDS[k] - SPEED[1]) * (REST - EVEN)           # what is faster gets further
        here = step(TOP, TOP + 210, y) * (1 - step(end - 160, end, x) * step(CLEAR + 60, CLEAR, y))
        if last:
            return screen(sky(TOP, H) * (1 - (1 - clear[k]) * here)[..., None] + img * here[..., None]), None
        return screen(img), np.clip(1.2 * (1 - clear[k]) - .05, 0, 1) * here         # next to nothing is nothing, and nearly solid is solid

    return list(pool.map(finished, range(BODIES)))


def cut(bodies):
    """The bodies in strips, the farthest first, and of each body those that move in the same frame together: (body, set, left, top,
    colours, how solid). Nothing that is behind something solid, or off the screen, for as long as it drifts."""
    rows, columns = (H - TOP) // STRIP, (X1 - X0) // BLOCK
    bodies = [(img, a if a is None else np.where(a > .985, 1, a)) for img, a in bodies]
    blocks = [a.reshape(rows, STRIP, columns, BLOCK) for img, a in bodies[:-1]]
    least, most = ([getattr(b, m)((1, 3)) for b in blocks] for m in ("min", "max"))

    def runs(line):
        """A row's stretches of one kind: (kind, from, to)."""
        ends = [0, *np.flatnonzero(np.diff(line)) + 1, columns]
        return [(line[a], a, b) for a, b in zip(ends, ends[1:])]

    out = []
    for k in reversed(range(BODIES)):
        seen = np.zeros((rows, columns))
        for gone in np.arange(-EVEN, REST - EVEN + 1):
            at = X0 + BLOCK * np.arange(columns) + SPEEDS[k] * gone   # where its blocks are by then
            open_ = np.tile((at > -BLOCK) & (at < W), (rows, 1)).astype(float)
            for j in range(k):                                        # and what is in front of them
                on = np.clip((at - SPEEDS[j] * gone - X0) // BLOCK, 0, columns - 2).astype(int)
                open_ *= 1 - np.minimum(least[j][:, on], least[j][:, on + 1])
            seen = np.maximum(seen, open_)
        img, a = bodies[k]
        if k == BODIES - 1:                                           # the solid one: whole rows, but plain where nobody can see it
            kind = np.full((rows, columns), 2)
            kind[:(CLEAR - TOP) // STRIP, -(-(LEFT - X0) // BLOCK):] = 0
            img = np.where(np.repeat(np.repeat(seen > .004, STRIP, 0), BLOCK, 1)[..., None], img, .02)
        else:                                                         # 0: nothing to see, 1: something, 2: solid
            kind = np.where(seen * most[k] < .004, 0, np.where(least[k] == 1, 2, 1))
            a = a * np.repeat(np.repeat(kind > 0, STRIP, 0), BLOCK, 1)
            for line in kind:                                         # a short gap, or a short solid piece, isn't worth a strip of its own
                for what, from_, to in runs(line):
                    if what != 1 and to - from_ < 6 and 0 < from_ and to < columns and line[from_ - 1] == 1 == line[to]:
                        line[from_:to] = 1
        for s in range(SETS):
            for row in range(s, rows, SETS):
                for what, from_, to in runs(kind[row]):
                    if what:
                        part = np.s_[row * STRIP:(row + 1) * STRIP, from_ * BLOCK:to * BLOCK]
                        out.append((k, s, from_ * BLOCK, row * STRIP, img[part], None if what == 2 else a[part]))
    return out


# ── the sky ─────────────────────────────────────────────────────────────────
def sky(first, last):
    """The sky's own light, from one row to another."""
    v, (top, middle, low) = ((np.arange(first, last) + .5) / H)[:, None, None], (light(c) for c in SKY)
    return np.where(v < .5, top + (middle - top) * step(0, .5, v), middle + (low - middle) * step(.5, 1, v)).astype(np.float32)


def night(at, stars, ends):
    """What's behind the gas, as light: the sky, its small stars, and a faint glow round each of the seven. None of the small
    ones is close enough to the constellation, the name or the bar to be taken for a part of them."""
    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    img = np.repeat(sky(0, H), W, 1)

    def around(px, py, r):
        part = np.s_[max(0, int(py) - r):int(py) + r + 1, max(0, int(px) - r):int(px) + r + 1]
        return part, np.hypot(x[part] - px, y[part] - py)

    r, left, tints = np.random.RandomState(8), SKY_STARS, [light(c) for c in ("#ffffff", "#cfe4ff", "#dcebff", "#f4f1ff")]
    while left:
        px, py, q = r.rand() * W, r.rand() * H, r.rand() ** 9         # q: nearly all are faint, and a few bright
        near = away(px, py, ends)
        if near < 46:
            continue
        left -= 1
        if near < 230:
            q *= .3
        size, much, tint = .5 + .75 * q, .03 + .22 * r.rand() ** 2.5 + .9 * q, tints[r.randint(4)]
        if py < (CLEAR if px > ENDS else TOP) - 12:                   # further down there would be gas in front of it
            part, d = around(px, py, 16)
            img[part] += (much * (np.exp(-d ** 2 / (2 * size ** 2)) + .010 * np.exp(-d ** 2 / 30)))[..., None] * tint
    for (px, py), s in zip(at, stars):
        part, d = around(px, py, 130)
        d = d * 5 / s["r"]
        img[part] += (.024 * np.exp(-(d / 13) ** 2) + .0072 * np.exp(-(d / 34) ** 1.6))[..., None] * light("#bcd9f2")
    return img


def dither(img):
    """To whole numbers with a grain finer than one step, so that a dark sky doesn't show as bands. (One small square of
    it over and over: nobody can see that, and the picture packs into a good deal less.)"""
    h, w = img.shape[:2]
    grain = np.tile(np.random.RandomState(5).rand(64, 64), (h // 64 + 1, w // 64 + 1))[:h, :w, None]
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

    with ThreadPoolExecutor(min(8, os.cpu_count() or 1)) as pool:
        bodies = nebula(pool)
    Image.fromarray(dither(screen(night(at, stars, np.array([(at[a], at[b]) for a, b in links], np.float32))))).save(out / "back.bmp")
    strips, order = cut(bodies), []
    for i, (k, s, x, y, img, a) in enumerate(strips):
        order.append((BODIES - 1 - k) * SETS + s)
        img, file = dither(img), f"gas-{i}." + ("bmp" if a is None else "png")
        if a is not None:
            a = np.round(a * 255).astype(np.uint8)[..., None]
            img = np.dstack([img * (a > 0), a])
        Image.fromarray(img).save(out / file, compress_level=0)       # all of the start-up image is packed anyway, and this loads faster
        script.append(f'gas_file[{i}] = "{file}"; gas_x[{i}] = {x}; gas_y[{i}] = {TOP + y};')
    value(picture_w=W, picture_h=H, gas_count=len(strips), gas_left=X0, gas_rest=REST, gas_even=EVEN, gas_bodies=BODIES, gas_sets=SETS)
    script.extend(f"gas_speed[{i}] = {speed:.2f};" for i, speed in enumerate(reversed(SPEEDS)))
    script.extend(f"gas_from[{i}] = {np.searchsorted(order, i)};" for i in range(BODIES * SETS + 1))

    # a few small stars in front of the gas, in six sizes, none of them near the name or the bar
    for i, (size, much) in enumerate(((.62, .30), (.66, .42), (.72, .55), (.80, .70), (.95, .85), (1.15, 1))):
        d = np.hypot(*(np.mgrid[0:17, 0:17] - 8))
        picture(f"speck-{i}", rgb("#e6f0ff"), much * (np.exp(-d ** 2 / (2 * size ** 2)) + .09 * np.exp(-d ** 2 / 14) * step(8, 5, d)))
    r, left = np.random.RandomState(21), SPECKS
    while left:
        x, y, q = r.rand() * W, TOP + r.rand() * (H - TOP - 12), r.rand()
        if abs(x - MX) < 230 and NAME_Y - 60 < y < BAR_Y + 60 or x > ENDS and y < CLEAR:
            continue
        left -= 1
        script.append(f"speck_x[{left}] = {x:.0f}; speck_y[{left}] = {y:.0f}; speck_size[{left}] = {int(6 * q ** 2.4)};")

    # the name, and the bar's track
    letters = word(name, font, 18, 14)
    picture("name", rgb("#c6d0d8"), letters)
    picture("track", line, np.full((2, BAR_W), .16))
    value(speck_count=SPECKS, speck_sizes=6, name_x=MX, name_y=NAME_Y, bar_x=MX - BAR_W // 2, bar_y=BAR_Y, bar_w=BAR_W, pad=PAD,
          star_count=len(stars), line_count=len(links))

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
