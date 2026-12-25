"""Builds assets/fonts/transportia_icons.ttf from the SVGs in assets/icons/.

These are the icons Lucide does not have, drawn by Lucide's rules (24 grid,
stroke 2, round caps and joins) so the two can stand side by side. The font
copies Lucide's metrics for the same reason.

    pip install fonttools skia-pathops
    python3 tool/build_icon_font.py

Run it after adding or changing an SVG, and commit the font. The app and CI
never run it. A new icon needs a codepoint in CODEPOINTS and a constant in
lib/utils/transportia_icons.dart; a codepoint in use never changes.
"""

import xml.etree.ElementTree as ET
from pathlib import Path

import pathops
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.svgLib.path import SVGPath

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "assets" / "icons"
OUTPUT = ROOT / "assets" / "fonts" / "transportia_icons.ttf"

FAMILY = "TransportiaIcons"
CODEPOINTS = {"tram": 0xE000, "seat-off": 0xE001, "mesh": 0xE002}

EM = 1000
GRID = 24
STROKE = 2
CURVE_TOLERANCE = 0.5
MITER_LIMIT = 4


def outline(svg: Path) -> pathops.Path:
    """The filled shape the strokes of [svg] cover, on the 24 grid."""
    root = ET.parse(svg).getroot()
    assert root.get("viewBox") == f"0 0 {GRID} {GRID}", svg
    assert root.get("stroke-width") == str(STROKE), svg
    result = pathops.Path()
    for element in root:
        single = ET.Element(root.tag, root.attrib)
        single.append(element)
        path = pathops.Path()
        SVGPath.fromstring(ET.tostring(single)).draw(path.getPen())
        path.stroke(
            STROKE,
            pathops.LineCap.ROUND_CAP,
            pathops.LineJoin.ROUND_JOIN,
            MITER_LIMIT,
        )
        path.convertConicsToQuads()
        result = pathops.op(result, path, pathops.PathOp.UNION)
    return result


def glyph(svg: Path):
    pen = TTGlyphPen(None)
    scale = EM / GRID
    # SVG counts down from the top, a font up from the baseline.
    flipped = TransformPen(
        Cu2QuPen(pen, CURVE_TOLERANCE, reverse_direction=False),
        (scale, 0, 0, -scale, 0, EM),
    )
    outline(svg).draw(flipped)
    return pen.glyph()


def main() -> None:
    glyphs = {".notdef": TTGlyphPen(None).glyph()}
    for name in CODEPOINTS:
        glyphs[name] = glyph(SOURCE / f"{name}.svg")

    font = FontBuilder(EM, isTTF=True)
    font.setupGlyphOrder(list(glyphs))
    font.setupCharacterMap({code: name for name, code in CODEPOINTS.items()})
    font.setupGlyf(glyphs)
    font.setupHorizontalMetrics(
        {name: (EM, getattr(g, "xMin", 0)) for name, g in glyphs.items()}
    )
    font.setupHorizontalHeader(ascent=EM, descent=0)
    font.setupNameTable({"familyName": FAMILY, "styleName": "Regular"})
    font.setupOS2(
        sTypoAscender=EM, sTypoDescender=0, usWinAscent=EM, usWinDescent=0
    )
    font.setupPost()
    # Fixed dates, so an unchanged icon gives an unchanged file.
    font.updateHead(created=0, modified=0)
    font.font.recalcTimestamp = False
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    font.save(OUTPUT)
    print(f"Wrote {len(CODEPOINTS)} icon(s) to {OUTPUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
