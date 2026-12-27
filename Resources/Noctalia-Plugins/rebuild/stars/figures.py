"""The machines' constellations, and how the line travels through them.

For the rebuild panel. ⚠ draw.py doesn't use them yet, it still has its own.

A figure is its stars, name: (x, y, size), from 1, small, to 4, the brightest, and 5, the
four-pointed one; and its paths, the stars a line goes through in the order it gets to them.
The first path starts on the left, and the others leave from a star that a line has reached
by then: so it all sets off from one star, and is done on the right. A star that is on no
path is lit last, when the figure is whole.
"""
from math import cos, dist, radians, sin

# A stag, with a star between its antlers. In from the tip of an antler, and out at the tail.
SISYPHUS = {
    "stars": {
        # the antler on the left, from its tip
        "a": (-140, -110, 2), "b": (-108, -102, 2), "c": (-114, -138, 3), "d": (-72, -80, 1), "e": (-80, -114, 2),
        # its head: brow, ear, nose, jaw
        "brow": (-48, -58, 2), "ear": (-27, -60, 1), "nose": (-76, -34, 2), "jaw": (-50, -26, 1),
        # the other antler
        "f": (-26, -84, 1), "g": (-16, -116, 2), "h": (12, -104, 2), "i": (22, -140, 3), "j": (48, -116, 2),
        # along its back, and its hind leg
        "nape": (-28, -32, 1), "withers": (-10, -16, 3), "back": (18, -14, 1), "rump": (48, -20, 2), "tail": (65, -8, 1),
        "thigh": (54, 16, 1), "hock": (62, 40, 1), "hoof": (55, 72, 2),
        # its chest, the leg it has lifted, the one it stands on, its belly
        "chest": (-30, 16, 2), "knee": (-54, 24, 1), "toe": (-46, 46, 1),
        "elbow": (-6, 24, 1), "shin": (-13, 46, 1), "foot": (-10, 72, 2), "belly": (32, 20, 1),
        "star": (-47, -134, 5),
    },
    "paths": ["a b d brow ear nape withers back rump tail", "b c", "d e", "brow f h j", "f g", "h i",
              "brow nose jaw chest elbow belly thigh", "chest knee toe", "elbow shin foot", "rump thigh hock hoof"],
}

# A cat that has nearly caught a star: from the star, across the gap to its paw, and out at the tip of its tail.
ELEKTRA = {
    "stars": {
        "star": (-78, -120, 5), "paw": (-57, -98, 3), "wrist": (-61, -84, 1), "elbow": (-44, -60, 2), "chest": (-28, -44, 1),
        "leg": (-25, -18, 1), "foot": (-34, 2, 2), "toes": (-6, 3, 2),
        "inside": (-36, -72, 1), "throat": (-18, -62, 1), "chin": (-29, -80, 1), "cheek": (-31, -94, 1),
        "ear": (-19, -117, 3), "crown": (-6, -102, 1), "ear2": (10, -111, 3), "eye": (-15, -90, 1),
        "nape": (9, -78, 1), "back": (20, -50, 2), "hip": (32, -22, 1), "rump": (28, 0, 3),
        "haunch": (6, -32, 2), "shin": (2, -10, 1),
        "t1": (50, 6, 1), "t2": (72, -6, 2), "t3": (76, -26, 1), "t4": (64, -38, 3),
    },
    "paths": ["star paw wrist elbow chest leg foot toes rump t1 t2 t3 t4",
              "paw inside throat chin cheek ear crown ear2 nape back hip rump", "back haunch shin toes"],
    "gaps": ["star paw"],                                         # no line there: it hasn't got it yet
}

# The world tree, an ash: up out of a root, and into its branches.
ASGARD = {
    "stars": {
        "r1": (-86, 44, 2), "r2": (-40, 40, 1), "r3": (-26, 66, 1), "r4": (24, 68, 2), "r5": (40, 38, 1), "r6": (84, 46, 1),
        "foot": (0, 20, 2), "fork": (-4, -26, 3),
        "a": (-50, -50, 1), "b": (-106, -40, 3), "c": (-88, -88, 2),
        "d": (-20, -84, 1), "e": (-48, -128, 2), "f": (6, -142, 4),
        "g": (44, -58, 2), "h": (58, -112, 2), "i": (104, -78, 3), "j": (96, -32, 1),
    },
    "paths": ["r1 r2 foot fork d f", "foot r3", "foot r4", "foot r5 r6", "fork a b", "a c", "d e", "fork g i", "g h", "g j"],
}


def apollo():
    """A key with the sun for its bow: round the sun both ways at once, and out along the key."""
    at = lambda r, a: (r * cos(radians(a)), r * sin(radians(a)))
    stars = {"sun": (0, 0, 5)}
    for i in range(8):                                                # its rays, long and short by turns, and the dips between them
        stars[f"ray{i}"] = (*at(38 if i % 2 else 48, 180 + 45 * i), 1 if i % 2 else 2)
        stars[f"dip{i}"] = (*at(25, 202.5 + 45 * i), 1)
    stars |= {"a": (82, 0, 1), "b": (128, 0, 2), "c": (152, 0, 1), "tip": (178, 0, 3), "bit": (128, 34, 2), "bit2": (152, 24, 2)}
    t = radians(-30)
    return {
        "stars": {n: (x * cos(t) - y * sin(t), x * sin(t) + y * cos(t), z) for n, (x, y, z) in stars.items()},
        "paths": ["ray0 dip0 ray1 dip1 ray2 dip2 ray3 dip3 ray4 a b c tip", "ray0 dip7 ray7 dip6 ray6 dip5 ray5 dip4 ray4",
                  "b bit", "c bit2"],
    }


FIGURES = {"Sisyphus": SISYPHUS, "Elektra": ELEKTRA, "Asgard": ASGARD, "Apollo": apollo()}


def travel(figure):
    """The way through a figure, at one steady speed: when each star is lit, and the lines, (star, star, from when, to when),
    all from 0, when it sets off, to 1, when it's whole."""
    stars, pairs = figure["stars"], []
    for path in figure["paths"]:
        path = path.split()
        pairs += zip(path, path[1:])
    gaps = [tuple(gap.split()) for gap in figure.get("gaps", ())]
    lit, todo, lines = {pairs[0][0]: 0.0}, pairs, []
    while todo:                                                       # the one that sets off first, again and again
        a, b = min((pair for pair in todo if pair[0] in lit), key=lambda pair: lit[pair[0]])
        todo.remove((a, b))
        there = lit[a] + dist(stars[a][:2], stars[b][:2])
        if (a, b) not in gaps:
            lines.append((a, b, lit[a], there))
        lit[b] = min(there, lit.get(b, there))
    whole = max(max(lit.values()), max(line[3] for line in lines))
    return ({name: lit.get(name, whole) / whole for name in stars},
            [(a, b, t0 / whole, t1 / whole) for a, b, t0, t1 in lines])
