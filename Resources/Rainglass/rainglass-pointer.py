"""rainglass-pointer: where the mouse is, so the glass can have parallax.

usage: rainglass-pointer [--scale F] [--hz N] X,Y,W,H [X,Y,W,H ...]

Prints "<x> <y>" (one line per change, global logical pixels) for every
output rect given on the command line, which shell.qml fills in from
Quickshell.screens. Started only while my.rainglass.parallax is non-zero;
nothing runs when the rain is off.

Why this exists at all
----------------------
No Wayland client is told where the cursor is. niri 26.04's IPC has no
pointer event and no cursor command (its whole event enum is workspaces,
windows, keyboard layouts, overview, config), and Quickshell 0.3.0 has no
cursor API. Rainglass itself sits on the Bottom layer with an empty input
region, so it never sees a pointer event even in the gaps between windows.
The kernel is the only global source left.

Why /dev/input/mice and not /dev/input/event*
---------------------------------------------
`mice` is mousedev's aggregate: every pointer on the machine already merged
into one node, three bytes per packet, buttons and relative dx/dy. It cannot
carry a keystroke -- there is no field for one. An event* node can: a combo
receiver puts a keyboard and a mouse behind one device. So this reads the one
node that is a mouse by construction, and gains hotplug for free (a mouse
plugged in later just starts appearing in the same stream). It is root:input
mode 660, and rock is already in the `input` group; this opens it read-only
and never grabs it, so the compositor is unaffected.

Why dead reckoning is exact here
--------------------------------
A mouse reports movement, not position, so this integrates. That is normally
hopeless against libinput's acceleration curve -- but niri.nix sets
`input.mouse.accel-profile "flat"` with no accel-speed, and flat at speed 0
passes device counts straight through as logical pixels. Clamping to the
outputs then re-syncs the reckoning against the truth every time the pointer
is shoved into an edge, which is exactly what the compositor does with the
real cursor. If the profile ever changes to "adaptive", or a mouse turns up
whose counts the hwdb rescales, --scale is the one knob (`rainglass set
pointerScale N` tunes it live).
"""

import os
import select
import sys
import time

DEV = "/dev/input/mice"


def die(msg, code=1):
    sys.stderr.write("rainglass-pointer: " + msg + "\n")
    raise SystemExit(code)


def parse_rects(args):
    """X,Y,W,H per output, in the compositor's global logical pixels."""
    rects = []
    for a in args:
        parts = a.split(",")
        if len(parts) != 4:
            die("not an output rect (X,Y,W,H): " + a, 2)
        try:
            x, y, w, h = (int(round(float(v))) for v in parts)
        except ValueError:
            die("not an output rect (X,Y,W,H): " + a, 2)
        if w <= 0 or h <= 0:
            die("output rect has no size: " + a, 2)
        rects.append((x, y, w, h))
    return rects


def clamp(x, y, rects):
    """The nearest place the compositor would let the cursor be.

    The union of the outputs is not a rectangle here (DP-2 sits at 0,1080 and
    HDMI-A-1 at 320,0), so this is "inside any output, else the closest point
    of the closest output" rather than a box clamp. Every clamp is also a
    resync: an overshoot is thrown away here just as the compositor throws it
    away, so the reckoning cannot drift past an edge.
    """
    for (rx, ry, rw, rh) in rects:
        if rx <= x <= rx + rw - 1 and ry <= y <= ry + rh - 1:
            return x, y
    best = None
    for (rx, ry, rw, rh) in rects:
        cx = min(max(x, rx), rx + rw - 1)
        cy = min(max(y, ry), ry + rh - 1)
        d = (cx - x) ** 2 + (cy - y) ** 2
        if best is None or d < best[0]:
            best = (d, cx, cy)
    return best[1], best[2]


def emit(x, y):
    try:
        sys.stdout.write("%.1f %.1f\n" % (x, y))
        sys.stdout.flush()
    except (BrokenPipeError, OSError):
        # shell.qml let go (the rain stopped, or a reload): nothing to say.
        raise SystemExit(0)


def main(argv):
    scale, hz, rects = 1.0, 60.0, []
    i = 0
    while i < len(argv):
        a = argv[i]
        if a in ("-h", "--help"):
            sys.stdout.write(__doc__)
            return 0
        if a in ("--scale", "--hz"):
            if i + 1 >= len(argv):
                die("missing value for " + a, 2)
            try:
                v = float(argv[i + 1])
            except ValueError:
                die("not a number: " + argv[i + 1], 2)
            if a == "--scale":
                scale = v
            elif v > 0:
                hz = v
            i += 2
            continue
        rects.append(a)
        i += 1

    rects = parse_rects(rects) or [(0, 0, 1920, 1080)]

    try:
        fd = os.open(DEV, os.O_RDONLY | os.O_NONBLOCK)
    except OSError as e:
        die("cannot read %s (%s); parallax stays off" % (DEV, e.strerror))

    # Start in the middle of the first output. The first edge the pointer
    # touches syncs the reckoning to the real cursor for that axis.
    x0, y0, w0, h0 = rects[0]
    x, y = x0 + w0 / 2.0, y0 + h0 / 2.0
    emit(x, y)

    frame = 1.0 / hz
    buf = b""
    moved = False
    tick = time.monotonic() + frame
    while True:
        ready, _, _ = select.select([fd], [], [], max(0.0, tick - time.monotonic()))
        if ready:
            try:
                chunk = os.read(fd, 192)
            except BlockingIOError:
                chunk = b""
            except OSError as e:
                die("%s went away (%s)" % (DEV, e.strerror))
            if ready and chunk == b"":
                die("%s closed" % DEV)
            buf += chunk
            dx = dy = 0
            while len(buf) >= 3:
                head = buf[0]
                # Bit 3 is PS/2's always-one. Without it we are mid-packet:
                # drop a byte and look again.
                if not head & 0x08:
                    buf = buf[1:]
                    continue
                ddx, ddy = buf[1], buf[2]
                if head & 0x10:
                    ddx -= 256
                if head & 0x20:
                    ddy -= 256
                # PS/2 counts y upwards; screens count it down. (mousedev
                # keeps whatever a packet could not hold for the next one,
                # so nothing is lost on a fast flick.)
                dx += ddx
                dy -= ddy
                buf = buf[3:]
            if dx or dy:
                x, y = clamp(x + dx * scale, y + dy * scale, rects)
                moved = True
        now = time.monotonic()
        if now >= tick:
            # One line per frame at most: the shader is on a 60 Hz clock too,
            # and a 1000 Hz mouse would otherwise send 1000 lines a second.
            if moved:
                emit(x, y)
                moved = False
            tick = now + frame


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
