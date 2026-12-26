"""What the boot splash is painted with (constellation.py): skies, stars, firs, soft light.

A picture is an array of 0 to 1, height x width x red, green, blue. Every random number
comes from a fixed seed, so a build always paints the same picture.
"""
from math import hypot, sqrt

import numpy as np
from PIL import Image, ImageDraw, ImageFont

W, H = 2560, 1080                                                     # DP-2's own size
X, Y = (a.astype(np.float32) for a in np.meshgrid(np.arange(W), np.arange(H)))
seeded = np.random.RandomState


def rgb(text):
    return np.array([int(text[i:i + 2], 16) for i in (1, 3, 5)], np.float32) / 255


def clip(a, top=1.0):
    return np.clip(a, 0, top)


# ── putting one thing on another ──────────────────────────────────────────────
def lay(img, color, a):
    """Paint a colour over the picture, a of it (0 to 1, for every pixel)."""
    a = a[..., None]
    img *= 1 - a
    img += color * a


def light(img, color, a):
    """Shine a colour on the picture."""
    img[:] = 1 - (1 - img) * (1 - clip(color * a[..., None]))


def around(img, x, y, r):
    """The square of the picture within r of a place, and how far its pixels are from there."""
    x0, x1, y0, y1 = max(0, int(x - r)), min(img.shape[1], int(x + r + 1)), max(0, int(y - r)), min(img.shape[0], int(y + r + 1))
    if x1 <= x0 or y1 <= y0:
        return img[:0, :0], np.zeros((0, 0)), np.zeros((0, 0))
    yy, xx = np.mgrid[y0:y1, x0:x1]
    return img[y0:y1, x0:x1], xx - x, yy - y


def spot(img, x, y, r, color, a, fall=2.0):
    """A soft round light."""
    part, dx, dy = around(img, x, y, r)
    light(part, color, a * clip(1 - np.hypot(dx, dy) / r) ** fall)


def glint(img, x, y, r, color, a):
    """A four-pointed one."""
    part, dx, dy = around(img, x, y, r)
    light(part, color, clip(a * (clip(1 - abs(dx) / r) ** 3 * np.exp(-(dy / .9) ** 2) + clip(1 - abs(dy) / r) ** 3 * np.exp(-(dx / .9) ** 2))))


# ── softness ──────────────────────────────────────────────────────────────────
def grow(a, w, h):
    return np.asarray(Image.fromarray(a.astype(np.float32)).resize((w, h), Image.BICUBIC))


def blur(a, r):
    """Three box blurs are as good as a real one. A wide one is done small."""
    h, w = a.shape
    k = max(1, int(r / 6))
    b = a.astype(np.float32) if k == 1 else np.asarray(Image.fromarray(a.astype(np.float32)).resize((w // k, h // k), Image.BOX))
    n = max(1, round(sqrt(4 * (r / k) ** 2 + 1) / 2 - .5))
    for axis in (0, 1) * 3:
        c = np.cumsum(np.pad(b, [(n + 1, n) if axis == i else (0, 0) for i in (0, 1)], mode="edge"), axis=axis, dtype=np.float64)
        b = (np.take(c, range(2 * n + 1, c.shape[axis]), axis) - np.take(c, range(c.shape[axis] - 2 * n - 1), axis)) / (2 * n + 1)
    return b.astype(np.float32) if k == 1 else grow(b, w, h)


def cloud(seed, cx, cy, n=6, fall=.55, w=W, h=H, loop=False):
    """Clouds from 0 to 1, cx wide and cy high, with smaller ones in them. loop: the right end meets the left."""
    r, out, size = seeded(seed), 0, 1.0
    for i in range(n):
        sx, sy = max(2, cx / 2 ** i), max(2, cy / 2 ** i)
        if loop:
            sx = w / max(1, round(w / sx))
        g = r.rand(int(h / sy) + 4, int(w / sx + .5) + 4)
        if loop:
            m = round(w / sx)
            g[:, m:] = g[:, :g.shape[1] - m]
        big = grow(g, round(g.shape[1] * sx), round(g.shape[0] * sy))
        out = out + size * big[int(sy):int(sy) + h, int(sx):int(sx) + w]
        size *= fall
    low, high = np.percentile(out, (1, 99))
    return clip((out - low) / (high - low))


def dither(img, seed=5):
    """To whole numbers with a grain finer than one step, so that dark skies don't show as bands. (One small square of it
    over and over: nobody can see that, and the picture packs into a good deal less.)"""
    h, w = img.shape[:2]
    grain = np.tile(seeded(seed).rand(64, 64), (h // 64 + 1, w // 64 + 1))[:h, :w, None]
    return clip(np.round(img * 255 + grain - .5), 255).astype(np.uint8)


# ── shapes ────────────────────────────────────────────────────────────────────
class Shape:
    """Filled shapes and lines, drawn k times as large and made small again: done() is how much of each pixel they cover."""

    def __init__(self, k=3):
        self.k, self.im = k, Image.new("L", (W * k, H * k))
        self.pen = ImageDraw.Draw(self.im)

    def poly(self, pts, v=255):
        self.pen.polygon([(p[0] * self.k, p[1] * self.k) for p in pts], fill=v)

    def line(self, pts, w, v=255):
        self.pen.line([(p[0] * self.k, p[1] * self.k) for p in pts], fill=v, width=max(1, int(w * self.k)), joint="curve")

    def done(self):
        return np.asarray(self.im.resize((W, H), Image.BOX), np.float32) / 255


def curve(pts, shut=False, n=9):
    """A smooth line through pts, as many short ones. A point with a third number is a corner."""
    m, out = len(pts), []

    def way(i, back):
        """Where the curve is going at point i, no further than its nearer neighbour."""
        if len(pts[i % m]) > 2 or (not shut and i in (0, m - 1)):
            return 0, 0
        a, p, b = pts[(i - 1) % m], pts[i % m], pts[(i + 1) % m]
        far = hypot(b[0] - a[0], b[1] - a[1]) or 1
        s = back * .375 * min(hypot(p[0] - a[0], p[1] - a[1]), hypot(p[0] - b[0], p[1] - b[1])) / far
        return (b[0] - a[0]) * s, (b[1] - a[1]) * s

    for i in range(m if shut else m - 1):
        a, b, u, v = pts[i], pts[(i + 1) % m], way(i, 1), way(i + 1, -1)
        for t in (j / n for j in range(n)):
            f = (1 - t) ** 3, 3 * t * (1 - t) ** 2, 3 * t * t * (1 - t), t ** 3
            out.append(tuple(f[0] * a[q] + f[1] * (a[q] + u[q]) + f[2] * (b[q] + v[q]) + f[3] * b[q] for q in (0, 1)))
    return out if shut else out + [pts[-1][:2]]


def taper(line, w0, w1):
    """A branch along a line, w0 wide where it starts and w1 at its tip."""
    one, other, last = [], [], len(line) - 1
    for i, (x, y) in enumerate(line):
        (ax, ay), (bx, by) = line[max(0, i - 1)], line[min(last, i + 1)]
        far = hypot(bx - ax, by - ay) or 1
        r = (w0 + (w1 - w0) * (i / last) ** .9) / 2 / far
        one.append((x - (by - ay) * r, y + (bx - ax) * r))
        other.append((x + (by - ay) * r, y - (bx - ax) * r))
    return one + other[::-1]


def ridge(seed, y, rough, wide, n=5, fall=.5):
    """A skyline: how far down it is at every x."""
    r, out, size, all_ = seeded(seed), 0, 1.0, 0
    for s in (wide / 2 ** i for i in range(n)):
        k, t = r.rand(int(W / s) + 4), np.arange(W) / s + 1
        j = t.astype(int)
        u = (t - j) ** 2 * (3 - 2 * (t - j))
        out, all_, size = out + size * (k[j] * (1 - u) + k[j + 1] * u - .5), all_ + size, size * fall
    return y + rough * 2 * out / all_


def under(line):
    """Everything below a skyline."""
    return clip(Y - line[None, :] + .5)


def fir(shape, r, x, foot, high, wide=.2, lean=0.0):
    """A fir: ragged branches hanging down, shorter towards the top."""
    n, left, right = max(7, int(high / (9 if high < 260 else 13))), [], []
    for i in range(n):
        t = (i + .6) / n
        y, cx = foot - high * (1 - t * .94), x + lean * (1 - t) * high
        for side, out in ((-1, left), (1, right)):
            w, drop = high * wide * t ** .82 * (.62 + .55 * r.rand()), high * .028 * (1 + r.rand())
            out += [(cx + side * w * (.14 + .24 * r.rand()), y - high / n * .35), (cx + side * w, y + drop), (cx + side * w * .55, y + drop * .7)]
    k = high * .012
    shape.poly([(x + lean * high, foot - high), *right, (x + k, foot - high * .04), (x + k, foot + 6), (x - k, foot + 6), (x - k, foot - high * .04), *left[::-1]])


# ── a night ───────────────────────────────────────────────────────────────────
def sky(*stops):
    """Colours from the top of the picture to the bottom: (how far down, colour)."""
    c = np.array([rgb(c) for _, c in stops])
    down = [np.interp(np.linspace(0, 1, H), [y for y, _ in stops], c[:, i]) for i in range(3)]
    return np.repeat(np.stack(down, 1)[:, None], W, 1).astype(np.float32)


def stars(img, seed, n, a, keep, more=None):
    """Stars, nearly all of them faint. keep(x, y) is how likely one stays (0 to 1); more is where there are more.
    Where the bright ones are, and how bright."""
    r, bright = seeded(seed), []
    for x, y, q, c, s, t in zip(r.rand(n) * (W - 1), r.rand(n) * (H - 1), r.rand(n) ** 5, r.rand(n), r.rand(n), r.rand(n)):
        if t > keep(x, y) or (more is not None and s > .25 + .75 * more[int(y), int(x)]):
            continue
        color = rgb("#ffedd1" if c < .12 else "#b8dbff" if c < .55 else "#edf7ff")
        part, dx, dy = around(img, x, y, 5)
        light(part, color, a * (.22 + .73 * q ** .6) * np.exp(-(dx * dx + dy * dy) / (.75 + 1.35 * q) ** 2))
        if q > .55:
            spot(img, x, y, 9 + 12 * q, color, .22 * a * q, 2.5)
            bright.append((x, y, q))
        if q > .977:
            glint(img, x, y, 16 + 14 * q, color, .55 * a)
    return bright


def word(text, font, size, track):
    """Letters set wide apart, as a mask."""
    k = 4
    font, at, x = ImageFont.truetype(font, size * k), [], 4 * k
    for c in text:
        at.append(x)
        x += font.getlength(c) + track * k
    im = Image.new("L", (int(x - track * k) + 4 * k, int(size * k * 1.5)))
    pen = ImageDraw.Draw(im)
    for c, x in zip(text, at):
        pen.text((x, size * k * .15), c, font=font, fill=255)
    a = np.asarray(im.resize((im.width // k, im.height // k), Image.LANCZOS), np.float32) / 255
    rows = np.flatnonzero(a.max(1) > .02)
    return a[rows[0]:rows[-1] + 1]
