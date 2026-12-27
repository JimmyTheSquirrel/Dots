"""The machines' constellations, and the way a line travels through each of them.

draw.py makes the rebuild panel's pictures out of these.

A figure is its stars, name: (x, y, size): from 1, small, to 4, the brightest, and 5, the
four-pointed one. Size 0 is a bend in a line with no star on it. And its paths: the stars a
line goes through, one after another, and always from left to right. "~" is a gap: nothing
is drawn from the star before to this one.

It all sets off from the first star of the first path. A path that starts on a star the line
gets to goes on from there. One that only ends on such a star runs in from the side, just in
time for both to get there together. A star that's on no path is one the lines go round.
"""
from math import cos, dist, inf, radians, sin

# A stag, with a star between its antlers: from the tip of an antler to the hoof farthest back.
SISYPHUS = {
    "stars": {
        # the antler on the left, and its tines
        "a1": (-140, -118, 2), "a2": (-114, -108, 1), "a3": (-96, -88, 1), "a4": (-70, -76, 1), "a5": (-54, -56, 0),
        "tip": (-116, -136, 3), "tine1": (-128, -86, 1), "tine2": (-76, -108, 2),
        # its head
        "brow": (-50, -58, 1), "face": (-67, -46, 1), "nose": (-72, -36, 1), "throat": (-50, -27, 1), "ear": (-26, -65, 1),
        "nape": (-38, -48, 1), "eye": (-54, -45, 1),
        # the other antler
        "b1": (-44, -60, 0), "b2": (-28, -80, 1), "b3": (0, -92, 1), "b4": (20, -110, 1), "tip2": (24, -138, 3),
        "tine3": (-18, -110, 2), "tine4": (36, -92, 1), "tine5": (48, -122, 2),
        # along its back, and its hind leg
        "neck": (-30, -30, 1), "withers": (-14, -18, 2), "back": (16, -14, 1), "rump": (46, -18, 2), "tail": (62, -12, 1),
        "seat": (57, -2, 1), "thigh": (54, 14, 1), "hock": (65, 34, 1), "hoof": (58, 70, 1), "hoof2": (50, 70, 0),
        "shin": (52, 38, 1), "flank": (36, 19, 1),
        # its chest, the leg it stands on, and the one it has lifted
        "breast": (-42, -6, 1), "chest": (-28, 16, 1), "knee": (-20, 40, 1), "toe": (-16, 70, 0), "toe2": (-8, 70, 1),
        "calf": (-8, 40, 1), "elbow": (4, 23, 1), "lifted": (-50, 24, 1), "lifted2": (-44, 44, 1),
        "star": (-47, -132, 5),
    },
    "paths": ["a1 a2 a3 a4 a5 ~brow ear nape neck withers back rump tail seat thigh hock hoof", "tip a2", "tine1 a3", "tine2 a4",
              "brow face nose throat breast chest knee toe toe2 calf elbow flank shin hoof2 hoof", "lifted2 lifted chest",
              "brow ~b1 b2 b3 b4 tip2", "b2 tine3", "b3 tine4", "b4 tine5"],
}

# A cat that has nearly caught a star: from the star to the tip of its tail.
ELEKTRA = {
    "stars": {
        "star": (-76, -119, 5), "paw": (-56, -98, 2), "eye": (-17, -91, 2),
        # its arm, and down to its front feet
        "wrist": (-61, -87, 1), "elbow": (-46, -62, 2), "chest": (-29, -47, 1), "leg": (-24, -28, 2), "shin": (-25, -8, 1),
        "foot": (-34, 0, 2), "toes": (-14, 1, 1), "calf": (-11, -20, 1), "shoulder": (-1, -39, 1),
        # the inside of its arm, its face, its ears
        "palm": (-48, -90, 1), "inside": (-37, -72, 1), "throat": (-19, -61, 1), "chin": (-17, -72, 1), "mouth": (-28, -77, 1),
        "cheek": (-32, -88, 1), "temple": (-26, -100, 1), "ear": (-19, -117, 3), "crown": (-7, -102.5, 1), "ear2": (9, -110, 3),
        # its back, its haunch, its tail
        "nape": (9, -89, 1), "neck": (8, -69, 1), "back": (18, -53, 2), "hip": (28, -34, 1), "rump": (32, -15, 1), "seat": (28, -1, 2),
        "hind": (-3, 2, 2), "hind2": (4, -10, 1), "haunch": (3, -24, 1), "haunch2": (12, -36, 2),
        "tail1": (46, 3, 1), "tail2": (63, -2, 1), "tail3": (74, -15, 2), "tail4": (74, -28, 1), "tail5": (64, -35, 3),
    },
    "paths": ["star ~paw wrist elbow chest leg shin foot toes calf shoulder",
              "paw palm inside throat chin mouth cheek temple ear crown ear2 nape neck back hip rump seat tail1 tail2 tail3 tail4 tail5",
              "toes ~hind seat", "hind hind2 haunch haunch2 hip"],
}

# The world tree, holding a star: in from its boughs and its root on the left, through the trunk, and out on the right.
ASGARD = {
    "stars": {
        "root": (-94, 66, 2), "root2": (-48, 52, 1), "foot": (-17, 28, 1), "trunk": (-9, -10, 2),
        "a1": (-34, -42, 1), "a2": (-80, -50, 2), "a3": (-118, -74, 3), "a4": (-112, -28, 1), "a5": (-52, -90, 1), "a6": (-82, -126, 2),
        "a7": (-28, -142, 3),
        "root3": (92, 68, 2), "root4": (50, 50, 1), "foot2": (18, 30, 1), "trunk2": (11, -12, 2),
        "b1": (38, -46, 1), "b2": (84, -46, 2), "b3": (120, -64, 3), "b4": (106, -18, 1), "b5": (58, -90, 1), "b6": (88, -120, 2),
        "b7": (34, -146, 3),
        "star": (3, -90, 5),
    },
    "paths": ["a3 a2 a1 trunk", "a4 a2", "a6 a5 a1", "a5 a7", "root root2 foot trunk",
              "trunk ~trunk2 b1 b2 b3", "b2 b4", "b1 b5 b6", "b5 b7", "trunk2 foot2 root4 root3"],
}


def apollo(tilt=-30):
    """A key with the sun for its bow: round the sun both ways at once, and out along the key."""
    at = lambda r, a: (r * cos(radians(a)), r * sin(radians(a)))
    stars = {"sun": (0, 0, 5)}
    for i in range(12):                                               # its rays, long and short by turns, and the dips between them
        stars[f"ray{i}"] = (*at(38 if i % 2 else 47, 30 * i), 3 if i == 6 else 1 if i % 2 else 2)
        stars[f"dip{i}"] = (*at(27, 30 * i + 15), 0)
    stars |= {
        "collar": (49.5, 0, 0), "collar1": (55, -9, 1), "collar2": (55, 9, 1), "neck": (60.5, 0, 0),
        "a0": (67.5, -4.2, 0), "a1": (98, -4.2, 1), "a2": (134, -4.2, 1), "a3": (172, -4.2, 1), "a4": (196, -4.2, 0), "tip": (201, 0, 3),
        "b0": (67.5, 4.2, 0), "b1": (116, 4.2, 1), "b2": (152, 4.2, 1), "bit1": (152, 40.2, 2), "bit2": (165, 40.2, 1), "b3": (165, 4.2, 1),
        "b4": (176, 4.2, 1), "bit3": (176, 29.2, 1), "bit4": (189, 29.2, 2), "b5": (189, 4.2, 1), "b6": (196, 4.2, 0),
    }
    turn = lambda x, y: (x * cos(radians(tilt)) - y * sin(radians(tilt)), x * sin(radians(tilt)) + y * cos(radians(tilt)))
    over = " ".join(f"ray{i} dip{i}" for i in range(6, 12))
    under = " ".join(f"dip{i} ray{i}" for i in range(5, -1, -1))
    return {
        "stars": {name: (*turn(x, y), size) for name, (x, y, size) in stars.items()},
        "paths": [f"{over} ray0 collar collar1 neck a0 a1 a2 a3 a4 tip", f"ray6 {under}",
                  "collar collar2 neck b0 b1 b2 bit1 bit2 b3 b4 bit3 bit4 b5 b6 tip"],
        "ring": ("sun", 18.5),                                        # round the sun, and as much a part of it as its points
    }


FIGURES = {"Sisyphus": SISYPHUS, "Elektra": ELEKTRA, "Asgard": ASGARD, "Apollo": apollo()}

# The stag again for the bar and the panel's logo, where the real one would be a smudge: far
# fewer lines, in a square of 24, the long ones on whole pixels so they stay sharp. Here a
# star's size is its radius.
ICON = {
    "stars": {
        "a1": (0.8, 5, 0), "a2": (4.4, 5.8, 0), "a3": (8, 7.2, 0), "a4": (10, 9.8, 0), "tip": (3, 1.2, 0), "tip-star": (3, 1.4, 1.1),
        "tine": (7.6, 3.4, 0),
        "nose": (7.6, 12, 0), "face": (10.4, 9.5, 0), "ear": (13.8, 8.4, 0), "nape": (12.4, 11, 0), "withers": (14.6, 13.5, 0),
        "rump": (20.4, 13.5, 0), "tail": (22.4, 15, 0), "thigh": (21.4, 17.6, 0), "hock": (22.5, 20, 0), "hoof": (21.9, 23.5, 0),
        "hoof-star": (21.9, 23.3, 0.8),
        "b1": (11.4, 9.2, 0), "b2": (13.2, 6.8, 0), "b3": (17, 5.4, 0), "tip2": (18.5, 1.2, 0), "tip2-star": (18.5, 1.4, 1.1),
        "tine2": (13.8, 3.4, 0), "tine3": (20.8, 4.6, 0),
        "jaw": (10.4, 12.9, 0), "breast": (12.4, 16.8, 0), "chest": (13.2, 18, 0), "toe": (14.5, 23.5, 0), "toe-star": (14.5, 23.3, 0.8),
        "belly": (16.4, 17.5, 0), "knee": (9.8, 18.2, 0), "lifted": (10.6, 21, 0),
        "star": (10.7, 2.2, 1.6),
    },
    "paths": ["a1 a2 a3 a4 ~face ear nape withers rump tail thigh hock hoof", "tip a2", "tine a3", "nose face", "nose jaw breast chest toe",
              "chest belly thigh", "lifted knee breast", "face ~b1 b2 b3 tip2", "b2 tine2", "b3 tine3"],
}


def travel(figure):
    """The lines, (star, star, from when, to when): at one steady speed, from 0, when it sets off, to 1, when the last one is there."""
    stars, steps = figure["stars"], []
    for path in figure["paths"]:
        path = path.split()
        steps += [(a.strip("~"), b.strip("~"), b[0] != "~") for a, b in zip(path, path[1:])]
    long = lambda step: dist(stars[step[0]][:2], stars[step[1]][:2])
    at, before = {steps[0][0]: 0.0}, None
    while at != before:
        before = dict(at)
        for step in steps:                                            # on from every star it has got to
            a, b, _ = step
            if a in at and at[a] + long(step) < at.get(b, inf) - 1e-9:
                at[b] = at[a] + long(step)
        if at == before:                                              # and back along the ones that only join it
            for step in steps:
                a, b, _ = step
                if b in at and a not in at:
                    at[a] = at[b] - long(step)
                    break
    first, last = min(at.values()), max(at[s[0]] + long(s) for s in steps)
    when = lambda t: (t - first) / (last - first)
    return [(a, b, when(at[a]), when(at[a] + long((a, b)))) for a, b, line in steps if line]
