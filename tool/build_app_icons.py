"""Builds the app icon in every accent, light and dark, and the logo images.

The icon is a T and a plus drawn as four transit lines, joined by two change
stops. Its colours follow the Appearance screen, so each accent has a light and
a dark icon; teal light is the default. Inside the app the logo is drawn by
lib/widgets/app_logo.dart, from the same shape and colour rules: change both.

    python3 tool/build_app_icons.py
    dart run flutter_launcher_icons
    dart run flutter_native_splash:create

Needs nothing but Python. Run all three after changing the shape or a colour,
and commit the result; the app and CI never run it. The first writes the
Android launcher icons, assets/branding/ and the store icon, the other two make
the iOS icons and the splash screens from assets/branding/.

The splash tool also adds android:windowFullscreen to the styles.xml files and
reformats AndroidManifest.xml. Drop both changes: the first hides the status
bar while the app starts.
"""

import colorsys
import math
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "android" / "app" / "src" / "main" / "res"
BRANDING = ROOT / "assets" / "branding"
STORE = ROOT / "fastlane" / "metadata" / "android" / "en-US" / "images"

# _accentColors in lib/screens/appearance_screen.dart.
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


def vector(paths):
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<!-- Generated by tool/build_app_icons.py. -->\n"
        '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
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
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<!-- Generated by tool/build_app_icons.py. -->\n"
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        f'    <background android:drawable="@color/launcher_ground_{variant}" />\n'
        f'    <foreground android:drawable="@drawable/launcher_foreground_{variant}" />\n'
        '    <monochrome android:drawable="@drawable/launcher_monochrome" />\n'
        "</adaptive-icon>\n"
    )


def ground_colours(variants):
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<!-- Generated by tool/build_app_icons.py. -->\n"
        "<resources>\n"
        + "".join(
            f'    <color name="launcher_ground_{name}">{colours["ground"]}</color>\n'
            for name, colours in variants.items()
        )
        + "</resources>\n"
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


def disc(x, y):
    return math.hypot(x - VISIBLE / 2, y - VISIBLE / 2) - VISIBLE / 2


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
    # Android 12 and up show the middle two thirds of the splash image, in a
    # circle: the same share as an adaptive icon's.
    write(BRANDING / "splash_android12.png", png(light, 1152, disc, VIEWPORT))
    write(BRANDING / "splash_android12_dark.png", png(dark, 1152, disc, VIEWPORT))


if __name__ == "__main__":
    main()
