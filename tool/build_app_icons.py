"""Builds the app icon and the start screen in every accent, light and dark.

The icon is a T and a plus drawn as four transit lines, joined by two change
stops. Its colours follow the Appearance screen, so each accent has a light and
a dark icon; teal light is the default. Inside the app the logo is drawn by
lib/widgets/app_logo.dart, from the same shape and colour rules: change both.

The start screen is what Android shows while the app loads. The strokes of the
logo are trains there, standing on their tracks; passengers fill them, change
over the bridges, and off they go. It is all resources, drawn by Android itself,
so it moves while the app is still busy starting.
lib/services/start_screen_service.dart picks the accent and theme.

    python3 tool/build_app_icons.py
    dart run flutter_launcher_icons
    dart run flutter_native_splash:create

Needs nothing but Python. Run all three after changing the shape or a colour,
and commit the result; the app and CI never run it. The first writes everything
for Android, assets/branding/ and the store icon, the other two make the iOS
icons and the start screens of iOS and the web from assets/branding/.
"""

import colorsys
import math
import struct
import zlib
from pathlib import Path
from typing import NamedTuple

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "android" / "app" / "src" / "main" / "res"
BRANDING = ROOT / "assets" / "branding"
STORE = ROOT / "fastlane" / "metadata" / "android" / "en-US" / "images"

# kAccentColors in lib/theme/accent_colors.dart.
ACCENTS = {
    "teal": "#007185",
    "blue": "#007AFF",
    "green": "#34C759",
    "orange": "#FF9500",
    "red": "#FF3B30",
    "purple": "#AF52DE",
    "pink": "#FF2D55",
    "indigo": "#5856D6",
}
DEFAULT = "teal_light"

# Page background and the change stops, from lib/providers/theme_provider.dart.
PAGE = {"light": "#FFFFFF", "dark": "#202124"}
STOP = {"light": "#FFFFFF", "dark": "#E8EAED"}
# darkThemeAccent in lib/theme/dark_accent.dart.
DARK_MAX_SATURATION = 0.5
DARK_LIGHTNESS = 0.64

GROUND_WASH = 0.2
PLUS_STRENGTH = {"light": 0.45, "dark": 0.5}
# Light accents are darkened until the T stands out this much from the ground.
MIN_CONTRAST = 2.3
MONOCHROME_PLUS = 0.5

# An adaptive icon is a 108 square of which launchers show about the middle 72.
# The ground fills it and the lines run past its edge, so no mask shape or
# launcher animation ever shows where the artwork ends.
VIEWPORT = 108
MARGIN = 18
VISIBLE = VIEWPORT - 2 * MARGIN
OUTSIDE = 24

# Everything below is in the visible 72 square.
LINE = 8.5
STOP_WIDTH = 4.59
T_BAR_Y = 20.2
PLUS_BAR_Y = 31.3
T_STEM_X = 23
T_STEM_TOP = T_BAR_Y + 2  # so its round cap stays hidden in the bar
PLUS_STEM_X = 34.1
T_BAR_END = 46.31
PLUS_BAR_START = 14.12
PLUS_STEM_TOP = 12.21
BEND_Y = 49.9
T_RADIUS = 22.1
PLUS_RADIUS = 11
BAR_STOP = (42.09, 20.75, 30.75)  # x, from y, to y
STEM_STOP = (43.29, 23.55, 33.55)  # y, from x, to x

# The start screen. Android draws it 288 dp wide and cuts it to the phone's icon
# shape. That is a circle of 192 dp, which the ends of the tracks just fit; the
# letters stay well inside the 176 dp that every other shape shows too.
START_DP = 288
START_VIEW = 138
START_MIDDLE = (25.3, 36.7)
TRACK_PAST = 12  # how far a track runs on past its train, at both ends
TRACK_STRENGTH = {"t": 0.18, "plus": 0.1}


class Train(NamedTuple):
    """A stroke of the logo, on a track that runs on past it at both ends."""

    part: str
    axis: int  # 0 along the bars, 1 along the stems
    line: float  # where the track is on the other axis
    start: float
    end: float
    way: int  # the direction it leaves in, and the next one comes in
    leaves: int  # in milliseconds, as every time below
    past_start: float = TRACK_PAST

    @property
    def track(self):
        return self.start - self.past_start, self.end + TRACK_PAST

    @property
    def out(self):
        """How far it goes until it is off its track."""
        first, last = self.track
        return (last - self.start if self.way > 0 else self.end - first) + LINE

    @property
    def into(self):
        """How far the next one comes from, just off the other end."""
        first, last = self.track
        return (self.end - first if self.way > 0 else last - self.start) + LINE

    def at(self, along):
        return (along, self.line) if self.axis == 0 else (self.line, along)


PLUS_ARM = PLUS_STEM_X - PLUS_BAR_START
# In the logo's paint order, so a train dives under the lines above its own.
TRAINS = [
    # Its track shows above the bar, like the others past the end of a line.
    Train(
        *("t", 1, T_STEM_X, T_STEM_TOP, 65.7, -1, 1040),
        past_start=T_STEM_TOP - T_BAR_Y + TRACK_PAST,
    ),
    Train("plus", 1, PLUS_STEM_X, PLUS_STEM_TOP, PLUS_BAR_Y + PLUS_ARM, 1, 1080),
    Train("t", 0, T_BAR_Y, 2 * T_STEM_X - T_BAR_END, T_BAR_END, -1, 960),
    Train("plus", 0, PLUS_BAR_Y, PLUS_BAR_START, PLUS_STEM_X + PLUS_ARM, 1, 1000),
]
T_STEM, PLUS_STEM, T_BAR, PLUS_BAR = range(4)
BRIDGES = [  # the change stops, as their two ends
    ((BAR_STOP[0], BAR_STOP[1]), (BAR_STOP[0], BAR_STOP[2])),
    ((STEM_STOP[1], STEM_STOP[0]), (STEM_STOP[2], STEM_STOP[0])),
]
OUT = 620  # how long a train takes to leave
NEXT = 980  # after it set off, when the next one comes in on the empty track
INTO = 620
LOOP = 2900

# Passengers, as (train, seat along it, when they turn up).
STAYING = [
    (T_BAR, 3, 0),
    (T_STEM, 58.8, 20),
    (T_BAR, 11, 60),
    (PLUS_STEM, 13.6, 90),
    (T_BAR, 19, 120),
    (T_STEM, 65.2, 140),
    (PLUS_BAR, 17, 160),
    (T_BAR, 27, 180),
]


class Change(NamedTuple):
    """A passenger who changes over a bridge, and when."""

    bridge: int
    turns_up: int
    sets_off: int
    train: int
    seat: float
    to: int
    new_seat: float


CHANGES = [
    Change(0, 50, 230, T_BAR, 35, PLUS_BAR, 50),
    Change(1, 80, 310, T_STEM, 52, PLUS_STEM, 50.4),
    Change(0, 110, 450, PLUS_BAR, 25.5, T_BAR, 35),
    Change(1, 150, 530, PLUS_STEM, 39, T_STEM, 52),
]
TO_THE_BRIDGE = 120
OVER_IT = 160
POP = 170  # how long a passenger takes to turn up
PASSENGER = 4.2
PASSENGER_POP = 5
PASSENGER_ON_BRIDGE = 3.3
# Not 0: Android draws a stroke of no width one pixel wide.
NOBODY = 0.01

LEFT = TOP = -OUTSIDE
RIGHT = BOTTOM = VISIBLE + OUTSIDE
DIAGONAL = math.sqrt(0.5)
CORNER = 0.23  # corner radius of the rounded logo, as a share of its side


# Colours


def rgb(colour):
    return [int(colour[i : i + 2], 16) for i in (1, 3, 5)]


def to_hex(channels):
    return "#" + "".join(f"{int(c + 0.5):02X}" for c in channels)


def over(colour, ground, alpha):
    return to_hex(
        c * alpha + g * (1 - alpha) for c, g in zip(rgb(colour), rgb(ground))
    )


def with_hls(colour, change):
    hls = colorsys.rgb_to_hls(*(c / 255 for c in rgb(colour)))
    return to_hex(c * 255 for c in colorsys.hls_to_rgb(*change(*hls)))


def dark_accent(colour):
    return with_hls(
        colour, lambda h, l, s: (h, DARK_LIGHTNESS, min(s, DARK_MAX_SATURATION))
    )


def luminance(colour):
    linear = [
        c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4
        for c in (v / 255 for v in rgb(colour))
    ]
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]


def contrast(a, b):
    low, high = sorted((luminance(a), luminance(b)))
    return (high + 0.05) / (low + 0.05)


def darkened_until_clear(colour, ground):
    result, step = colour, 0
    while contrast(result, ground) < MIN_CONTRAST:
        step += 1
        result = with_hls(colour, lambda h, l, s: (h, max(0, l - step * 0.02), s))
    return result


def palette(accent, mode):
    line = dark_accent(accent) if mode == "dark" else accent
    ground = over(line, PAGE[mode], GROUND_WASH)
    if mode == "light":
        line = darkened_until_clear(line, ground)
    return {
        "ground": ground,
        "t": line,
        "plus": over(line, ground, PLUS_STRENGTH[mode]),
        "stop": STOP[mode],
        **{
            f"{part}_track": over(line, ground, strength)
            for part, strength in TRACK_STRENGTH.items()
        },
    }


# Shape: each line is its points and, for the two that turn, a bend radius.


def stem(x, top, radius):
    """Down from [top], then 45 degrees to the right and off the icon."""
    turn_x = x + radius * (1 - DIAGONAL)
    turn_y = BEND_Y + radius * DIAGONAL
    run = BOTTOM - turn_y
    return [(x, top), (x, BEND_Y), (turn_x, turn_y), (turn_x + run, BOTTOM)], radius


# In paint order: the T passes over the plus at the top and under it below.
LINES = [
    ("t", stem(T_STEM_X, T_STEM_TOP, T_RADIUS), LINE),
    ("plus", stem(PLUS_STEM_X, PLUS_STEM_TOP, PLUS_RADIUS), LINE),
    ("t", ([(LEFT, T_BAR_Y), (T_BAR_END, T_BAR_Y)], None), LINE),
    ("plus", ([(PLUS_BAR_START, PLUS_BAR_Y), (RIGHT, PLUS_BAR_Y)], None), LINE),
    ("stop", ([(BAR_STOP[0], y) for y in BAR_STOP[1:]], None), STOP_WIDTH),
    ("stop", ([(x, STEM_STOP[0]) for x in STEM_STOP[1:]], None), STOP_WIDTH),
]


# Vector drawables


def number(value):
    return f"{value:.2f}".rstrip("0").rstrip(".")


def path(*steps):
    """Path data from ("M", x, y) steps, moved into the 108 viewport. An arc is
    ("A", radius, sweep, x, y)."""
    data = []
    for command, *values in steps:
        if command == "Z":
            data.append("Z")
            continue
        *arc, x, y = values
        start = f"{number(arc[0])},{number(arc[0])} 0 0 {arc[1]} " if arc else ""
        data.append(f"{command}{start}{number(x + MARGIN)},{number(y + MARGIN)}")
    return " ".join(data)


def centre_line(points, radius):
    steps = [("M", *points[0]), ("L", *points[1])]
    if radius:
        steps += [("A", radius, 0, *points[2]), ("L", *points[3])]
    return path(*steps)


XML = (
    '<?xml version="1.0" encoding="utf-8"?>\n'
    "<!-- Generated by tool/build_app_icons.py. -->\n"
)
NAMESPACE = 'xmlns:android="http://schemas.android.com/apk/res/android"'


def vector(paths):
    return (
        f"{XML}<vector {NAMESPACE}\n"
        f'    android:width="{VIEWPORT}dp"\n'
        f'    android:height="{VIEWPORT}dp"\n'
        f'    android:viewportWidth="{VIEWPORT}"\n'
        f'    android:viewportHeight="{VIEWPORT}">\n'
        + "".join(
            "    <path"
            + "".join(f'\n        android:{k}="{v}"' for k, v in p.items())
            + " />\n"
            for p in paths
        )
        + "</vector>\n"
    )


def foreground(colours):
    return vector(
        {
            "pathData": centre_line(*line),
            "strokeColor": colours[part],
            "strokeWidth": number(width),
            "strokeLineCap": "round",
        }
        for part, line, width in LINES
    )


def monochrome():
    """The layer themed icons tint. Only its alpha counts, so the plus is a
    weaker T, the stops are notches cut out of the lines, and the T is cut where
    the plus passes over it. Drawn as outlines because a stroke has no holes."""
    h, s = LINE / 2, STOP_WIDTH / 2
    bar_x, bar_from, bar_to = BAR_STOP
    stem_y, stem_from, stem_to = STEM_STOP

    def stem_outline(x, start, radius, notch):
        """Clockwise from the top left; [start] is its top edge, [notch] the
        steps that cut the stop out of the right or the left side."""
        outer, inner = radius + h, radius - h
        far = stem(x, 0, radius)[0]
        (turn_x, turn_y), (end_x, end_y) = far[2], far[3]
        off = h * DIAGONAL
        return [
            *start,
            *(notch if notch[0][1] > x else []),
            ("L", x + h, BEND_Y),
            ("A", inner, 0, turn_x + off, turn_y - off),
            ("L", end_x + off, end_y - off),
            ("L", end_x - off, end_y + off),
            ("L", turn_x - off, turn_y + off),
            ("A", outer, 1, x - h, BEND_Y),
            *(notch if notch[0][1] < x else []),
            ("Z",),
        ]

    left, right = T_STEM_X - h, T_STEM_X + h
    above, below = PLUS_BAR_Y - h, PLUS_BAR_Y + h
    t = [
        # Bar, notched from below.
        ("M", LEFT, T_BAR_Y - h),
        ("L", T_BAR_END, T_BAR_Y - h),
        ("A", h, 1, T_BAR_END, T_BAR_Y + h),
        ("L", bar_x + s, T_BAR_Y + h),
        ("L", bar_x + s, bar_from),
        ("A", s, 0, bar_x - s, bar_from),
        ("L", bar_x - s, T_BAR_Y + h),
        ("L", right, T_BAR_Y + h),
        # Stem down to the plus, in one piece with the bar.
        ("L", right, above),
        ("L", left, above),
        ("L", left, T_BAR_Y + h),
        ("L", LEFT, T_BAR_Y + h),
        ("Z",),
        *stem_outline(
            T_STEM_X,
            [("M", left, below), ("L", right, below)],
            T_RADIUS,
            [
                ("L", right, stem_y - s),
                ("L", stem_from, stem_y - s),
                ("A", s, 0, stem_from, stem_y + s),
                ("L", right, stem_y + s),
            ],
        ),
    ]
    left, right = PLUS_STEM_X - h, PLUS_STEM_X + h
    plus = [
        ("M", PLUS_BAR_START, above),
        ("L", bar_x - s, above),
        ("L", bar_x - s, bar_to),
        ("A", s, 0, bar_x + s, bar_to),
        ("L", bar_x + s, above),
        ("L", RIGHT, above),
        ("L", RIGHT, below),
        ("L", PLUS_BAR_START, below),
        ("A", h, 1, PLUS_BAR_START, above),
        ("Z",),
        *stem_outline(
            PLUS_STEM_X,
            [("M", left, PLUS_STEM_TOP), ("A", h, 1, right, PLUS_STEM_TOP)],
            PLUS_RADIUS,
            [
                ("L", left, stem_y + s),
                ("L", stem_to, stem_y + s),
                ("A", s, 0, stem_to, stem_y - s),
                ("L", left, stem_y - s),
            ],
        ),
    ]
    return vector(
        [
            {
                "pathData": path(*plus),
                "fillColor": "#FFFFFF",
                "fillAlpha": MONOCHROME_PLUS,
            },
            {"pathData": path(*t), "fillColor": "#FFFFFF"},
        ]
    )


def adaptive(variant):
    return (
        f"{XML}<adaptive-icon {NAMESPACE}>\n"
        f'    <background android:drawable="@color/launcher_ground_{variant}" />\n'
        f'    <foreground android:drawable="@drawable/launcher_foreground_{variant}" />\n'
        '    <monochrome android:drawable="@drawable/launcher_monochrome" />\n'
        "</adaptive-icon>\n"
    )


def ground_colours(variants):
    return (
        f"{XML}<resources>\n"
        + "".join(
            f'    <color name="launcher_ground_{name}">{colours["ground"]}</color>\n'
            for name, colours in variants.items()
        )
        + "</resources>\n"
    )


# Start screen


class Node:
    """An XML element, and how its attributes move."""

    def __init__(self, tag, *children, moves=None, **attributes):
        self.tag, self.children, self.attributes = tag, children, attributes
        self.moves = moves or {}
        self.name = None

    def write(self, depth=1):
        pad = "    " * depth
        named = {"name": self.name} if self.name else {}
        lines = [
            f'\n{pad}    android:{key}="{value}"'
            for key, value in {**named, **self.attributes}.items()
        ]
        inside = "".join(child.write(depth + 1) for child in self.children)
        end = f">\n{inside}{pad}</{self.tag}>\n" if inside else " />\n"
        return f"{pad}<{self.tag}{''.join(lines)}{end}"

    def walk(self):
        yield self
        for child in self.children:
            yield from child.walk()


def start_stroke(start, end, colour, width, **more):
    dx, dy = (START_VIEW / 2 - middle for middle in START_MIDDLE)
    (ax, ay), (bx, by) = start, end
    return Node(
        "path",
        pathData=f"M{number(ax + dx)},{number(ay + dy)}"
        f" L{number(bx + dx)},{number(by + dy)}",
        strokeColor=f"?attr/{start_attribute(colour)}",
        strokeWidth=number(width),
        strokeLineCap="round",
        **more,
    )


def dot(at, colour, widths):
    """A passenger, whose width over time is [widths]."""
    x, y = at
    return start_stroke(
        at, (x + 0.01, y), colour, widths[0][1], moves={"strokeWidth": widths}
    )


def turning_up(at):
    return [
        (0, NOBODY),
        (at, NOBODY),
        (at + POP * 0.65, PASSENGER_POP, "linear_out_slow_in"),
        (at + POP, PASSENGER, "fast_out_slow_in"),
    ]


def moving(axis, keys, *children):
    """A group that slides along [axis] over time."""
    return Node("group", *children, moves={f"translate{'XY'[axis]}": keys})


def bridge_door(change, train):
    """Where along [train] the bridge of [change] is."""
    return BRIDGES[change.bridge][0][TRAINS[train].axis]


def passengers(index):
    """Everyone who is on the train at [index] at some time."""
    train = TRAINS[index]
    for on, seat, at in STAYING:
        if on == index:
            yield dot(train.at(seat), "stop", turning_up(at))
    for change in CHANGES:
        at_bridge = change.sets_off + TO_THE_BRIDGE
        over = at_bridge + OVER_IT
        if change.train == index:
            walk = bridge_door(change, index) - change.seat
            yield moving(
                train.axis,
                [(0, 0), (change.sets_off, 0), (at_bridge, walk, "fast_out_slow_in")],
                dot(
                    train.at(change.seat),
                    "stop",
                    # The bridge covers them by the time they are gone.
                    turning_up(change.turns_up)
                    + [(at_bridge, PASSENGER), (at_bridge + 40, NOBODY)],
                ),
            )
        if change.to == index:
            walk = bridge_door(change, index) - change.new_seat
            yield moving(
                train.axis,
                [(0, walk), (over, walk), (over + TO_THE_BRIDGE, 0, "fast_out_slow_in")],
                dot(
                    train.at(change.new_seat),
                    "stop",
                    [(0, NOBODY), (over - 40, NOBODY), (over, PASSENGER)],
                ),
            )


def on_the_bridge(change):
    """The same passenger on the white bridge, so in the T's colour there."""
    ends = BRIDGES[change.bridge]
    axis = 1 - TRAINS[change.train].axis
    here = change.train in (T_BAR, T_STEM)
    start, end = ends if here else ends[::-1]
    steps_on = change.sets_off + TO_THE_BRIDGE
    steps_off = steps_on + OVER_IT
    return moving(
        axis,
        [(0, 0), (steps_on, 0), (steps_off, end[axis] - start[axis], "fast_out_slow_in")],
        dot(
            start,
            "t",
            [
                (0, NOBODY),
                (steps_on - 30, NOBODY),
                (steps_on + 20, PASSENGER_ON_BRIDGE),
                (steps_off - 20, PASSENGER_ON_BRIDGE),
                (steps_off + 30, NOBODY),
            ],
        ),
    )


def start_scene():
    """The whole start screen, from back to front."""
    nodes = [
        start_stroke(
            *(train.at(end) for end in train.track), f"{train.part}_track", LINE
        )
        for train in TRAINS
    ]
    for index, train in enumerate(TRAINS):
        first, last = train.track
        out, into = train.way * train.out, train.way * train.into
        nodes.append(
            Node(
                "group",
                Node("clip-path", pathData=capsule(train.at(first), train.at(last))),
                moving(
                    train.axis,
                    [
                        (0, 0),
                        (train.leaves, 0),
                        (train.leaves + OUT, out, "fast_out_linear_in"),
                        (train.leaves + NEXT, out),
                        (train.leaves + NEXT + INTO, out + into, "linear_out_slow_in"),
                    ],
                    *(
                        start_stroke(
                            train.at(train.start - ahead),
                            train.at(train.end - ahead),
                            train.part,
                            LINE,
                        )
                        for ahead in (0, out + into)
                    ),
                    *passengers(index),
                ),
            )
        )
    nodes += [start_stroke(*ends, "stop", STOP_WIDTH) for ends in BRIDGES]
    nodes += [on_the_bridge(change) for change in CHANGES]
    moved = [node for top in nodes for node in top.walk() if node.moves]
    for index, node in enumerate(moved):
        node.name = f"part_{index}"
    return nodes, moved


def capsule(start, end):
    """The outline of a line with round ends, a little wider than a train: this
    is a cut without smooth edges, which must only show at the ends."""
    wider = 0.4
    r = LINE / 2 + wider
    axis = 0 if start[1] == end[1] else 1
    ((first, line), (last, _)) = (
        [end[side] + START_VIEW / 2 - START_MIDDLE[side] for side in (axis, 1 - axis)]
        for end in (start, end)
    )

    def at(along, across):
        point = (along, line + across) if axis == 0 else (line - across, along)
        return ",".join(map(number, point))

    first, last = first + wider, last - wider
    turn = f"A{number(r)},{number(r)} 0 0 1"
    return (
        f"M{at(first, -r)} L{at(last, -r)} {turn} {at(last, r)}"
        f" L{at(first, r)} {turn} {at(first, -r)} Z"
    )


def start_logo():
    """The start screen standing still, which is how it begins: the bare logo on
    its tracks."""
    nodes, _ = start_scene()
    return (
        f"{XML}<vector {NAMESPACE}\n"
        f'    android:width="{START_DP}dp"\n'
        f'    android:height="{START_DP}dp"\n'
        f'    android:viewportWidth="{START_VIEW}"\n'
        f'    android:viewportHeight="{START_VIEW}">\n'
        + "".join(node.write() for node in nodes)
        + "</vector>\n"
    )


def start_logo_running():
    """How the parts of [start_logo] move, over and over. It has to repeat for
    ever: Android keeps an animation that ends on screen for at least 400 ms,
    even when the app is ready sooner."""

    def keyframe(ms, value, way=None):
        way = f' android:interpolator="@android:interpolator/{way}"' if way else ""
        return (
            f'                    <keyframe android:fraction="{number4(ms / LOOP)}"'
            f' android:value="{number(value)}"{way} />\n'
        )

    def move(name, keys):
        if keys[-1][0] < LOOP:
            keys = [*keys, (LOOP, keys[-1][1])]
        return (
            "                <propertyValuesHolder"
            f' android:propertyName="{name}" android:valueType="floatType">\n'
            + "".join(keyframe(*key) for key in dict.fromkeys(keys))
            + "                </propertyValuesHolder>\n"
        )

    _, moved = start_scene()
    return (
        f"{XML}<animated-vector {NAMESPACE}\n"
        '    xmlns:aapt="http://schemas.android.com/aapt"\n'
        '    android:drawable="@drawable/start_logo">\n'
        + "".join(
            f'    <target android:name="{node.name}">\n'
            '        <aapt:attr name="android:animation">\n'
            "            <objectAnimator\n"
            f'                android:duration="{LOOP}"\n'
            '                android:interpolator="@android:interpolator/linear"\n'
            '                android:repeatCount="infinite">\n'
            + "".join(move(*each) for each in node.moves.items())
            + "            </objectAnimator>\n"
            "        </aapt:attr>\n"
            "    </target>\n"
            for node in moved
        )
        + "</animated-vector>\n"
    )


def number4(value):
    return f"{value:.4f}".rstrip("0").rstrip(".")


START_COLOURS = ["ground", "t", "plus", "stop", "t_track", "plus_track"]


def start_attribute(part):
    return "start" + "".join(word.title() for word in part.split("_"))


def start_style(accent, mode, look):
    """The start screen of an accent. [look] is what the rider picked: light,
    dark, or system, which follows the phone."""
    colours = palette(ACCENTS[accent], mode)
    return (
        f'    <style name="StartScreen_{ACCENTS[accent][1:]}_{look}"'
        f' parent="StartScreen.{mode.title()}">\n'
        + "".join(
            f'        <item name="{start_attribute(part)}">{colours[part]}</item>\n'
            for part in START_COLOURS
        )
        + "    </style>\n"
    )


def start_styles():
    """All start screens by day, and by night the ones that follow the phone."""
    attributes = "".join(
        f'    <attr name="{start_attribute(part)}" format="color" />\n'
        for part in START_COLOURS
    )
    day = "".join(
        f"    <!-- {accent} -->\n"
        + start_style(accent, "light", "light")
        + start_style(accent, "dark", "dark")
        + start_style(accent, "light", "system")
        for accent in ACCENTS
    )
    night = "".join(
        f"    <!-- {accent} -->\n" + start_style(accent, "dark", "system")
        for accent in ACCENTS
    )
    return (
        f"{XML}<resources>\n{attributes}\n{day}</resources>\n",
        f"{XML}<resources>\n{night}</resources>\n",
    )


# Images


def distance(points, radius):
    """A function giving the distance from (x, y) to the middle of a line."""

    def segment(a, b):
        (ax, ay), (bx, by) = a, b
        dx, dy = bx - ax, by - ay
        length = dx * dx + dy * dy

        def measure(x, y):
            t = ((x - ax) * dx + (y - ay) * dy) / length
            t = 0 if t < 0 else 1 if t > 1 else t
            return math.hypot(x - ax - t * dx, y - ay - t * dy)

        return measure

    first = segment(points[0], points[1])
    if not radius:
        return first
    last = segment(points[2], points[3])
    centre_x, centre_y = points[1][0] + radius, points[1][1]

    def measure(x, y):
        nearest = min(first(x, y), last(x, y))
        dx, dy = centre_x - x, y - centre_y
        if 0 <= dy <= dx:  # within the 45 degrees the bend covers
            nearest = min(nearest, abs(math.hypot(dx, dy) - radius))
        return nearest

    return measure


def square(x, y):
    return -1


def rounded(x, y):
    half, corner = VISIBLE / 2, VISIBLE * CORNER
    dx = abs(x - half) - half + corner
    dy = abs(y - half) - half + corner
    outside = math.hypot(max(dx, 0), max(dy, 0))
    return outside + min(max(dx, dy), 0) - corner


def start_png(colours, size):
    """[start_logo] as a [size] pixel image with nothing behind it."""
    unit = START_VIEW / size
    left, top = (middle - START_VIEW / 2 for middle in START_MIDDLE)
    strokes = [
        (f"{train.part}_track", *map(train.at, train.track), LINE) for train in TRAINS
    ]
    strokes += [
        (train.part, train.at(train.start), train.at(train.end), LINE)
        for train in TRAINS
    ]
    strokes += [("stop", *ends, STOP_WIDTH) for ends in BRIDGES]
    lines = [
        (rgb(colours[part]), distance((start, end), None), width / 2)
        for part, start, end, width in strokes
    ]
    rows = bytearray()
    for row in range(size):
        y = top + (row + 0.5) * unit
        rows.append(0)
        for column in range(size):
            x = left + (column + 0.5) * unit
            pixel, alpha = [0, 0, 0], 0  # premultiplied
            for colour, measure, half in lines:
                cover = min(max(0.5 - (measure(x, y) - half) / unit, 0), 1)
                if cover:
                    pixel = [
                        c * cover + p * (1 - cover) for c, p in zip(colour, pixel)
                    ]
                    alpha = cover + alpha * (1 - cover)
            rows += bytes(int(p / alpha + 0.5) if alpha else 0 for p in pixel)
            rows.append(int(alpha * 255 + 0.5))
    return encoded(size, rows, opaque=False)


def png(colours, size, mask, side=VISIBLE):
    """The icon as a [size] pixel image showing [side] units, cut to [mask]."""
    unit = side / size
    origin = (VISIBLE - side) / 2
    ground = rgb(colours["ground"])
    lines = [(rgb(colours[p]), distance(*line), w / 2) for p, line, w in LINES]
    opaque = mask is square
    rows = bytearray()
    for row in range(size):
        y = origin + (row + 0.5) * unit
        rows.append(0)
        for column in range(size):
            x = origin + (column + 0.5) * unit
            alpha = min(max(0.5 - mask(x, y) / unit, 0), 1)
            if not alpha:
                rows += b"\0\0\0\0"
                continue
            pixel = ground
            for colour, measure, half in lines:
                cover = 0.5 - (measure(x, y) - half) / unit
                if cover >= 1:
                    pixel = colour
                elif cover > 0:
                    pixel = [
                        c * cover + p * (1 - cover) for c, p in zip(colour, pixel)
                    ]
            rows += bytes(int(c + 0.5) for c in pixel)
            if not opaque:
                rows.append(int(alpha * 255 + 0.5))
    return encoded(size, rows, opaque)


def encoded(size, rows, opaque):
    """A square PNG of [rows], each a filter byte and its pixels."""

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

    header = struct.pack(">IIBBBBB", size, size, 8, 2 if opaque else 6, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", header)
        + chunk(b"IDAT", zlib.compress(bytes(rows), 9))
        + chunk(b"IEND", b"")
    )


def write(target, content):
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(content.encode() if isinstance(content, str) else content)


def main():
    variants = {
        f"{name}_{mode}": palette(accent, mode)
        for mode in ("light", "dark")
        for name, accent in ACCENTS.items()
    }

    adaptive_icons = RES / "mipmap-anydpi-v26"
    for name, colours in variants.items():
        write(RES / "drawable" / f"launcher_foreground_{name}.xml", foreground(colours))
        write(adaptive_icons / f"launcher_icon_{name}.xml", adaptive(name))
    write(adaptive_icons / "launcher_icon.xml", adaptive(DEFAULT))
    write(RES / "drawable" / "launcher_monochrome.xml", monochrome())
    write(RES / "values" / "launcher_colors.xml", ground_colours(variants))

    light, dark = variants[DEFAULT], variants[DEFAULT.replace("light", "dark")]
    # For Android 7 and for app stores that read the icon out of the APK.
    for density, size in {
        "mdpi": 48,
        "hdpi": 72,
        "xhdpi": 96,
        "xxhdpi": 144,
        "xxxhdpi": 192,
    }.items():
        write(RES / f"mipmap-{density}" / "launcher_icon.png", png(light, size, rounded))

    write(BRANDING / "logo.png", png(light, 1024, square))
    logo = png(light, 512, rounded)
    write(BRANDING / "logo_rounded.png", logo)
    write(STORE / "icon.png", logo)
    write(BRANDING / "logo_rounded_dark.png", png(dark, 512, rounded))

    write(RES / "drawable" / "start_logo.xml", start_logo())
    write(RES / "drawable" / "start_logo_running.xml", start_logo_running())
    day, night = start_styles()
    write(RES / "values" / "start_screens.xml", day)
    write(RES / "values-night" / "start_screens.xml", night)
    # For iOS and the web, at four pixels to the point.
    write(BRANDING / "start_logo.png", start_png(light, 4 * START_DP))
    write(BRANDING / "start_logo_dark.png", start_png(dark, 4 * START_DP))


if __name__ == "__main__":
    main()
