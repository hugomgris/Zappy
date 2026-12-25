from pathlib import Path
import ezdxf
from ezdxf import path as ezdxf_path
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen

DXF_PATH = Path("gui/zappy/assets/fonts/zappy_font_base.dxf")
OUT_TTF  = Path("gui/zappy/assets/fonts/ZappyDisplay.ttf")

CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890!?.,:;+-_%=[]()"

UPM = 1000
CAP_HEIGHT = 800
SIDEBEARING = 50
MONOSPACE = False

def signed_area(pts):
    a = 0.0
    n = len(pts)
    for i in range(n):
        x1, y1 = pts[i]
        x2, y2 = pts[(i + 1) % n]
        a += (x1 * y2 - x2 * y1)
    return 0.5 * a

def point_in_poly(pt, poly):
    x, y = pt
    inside = False
    n = len(poly)
    for i in range(n):
        x1, y1 = poly[i]
        x2, y2 = poly[(i + 1) % n]
        if ((y1 > y) != (y2 > y)) and (x < (x2 - x1) * (y - y1) / (y2 - y1 + 1e-12) + x1):
            inside = not inside
    return inside

def extract_polys(doc):
    msp = doc.modelspace()
    by_layer = {}
    for e in msp:
        if e.dxftype() not in ("LWPOLYLINE", "POLYLINE"):
            continue
        pts = [(p[0], p[1]) for p in ezdxf_path.make_path(e).flattening(0.05)]
        if len(pts) < 3:
            continue
        if pts[0] == pts[-1]:
            pts = pts[:-1]
        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        by_layer.setdefault(e.dxf.layer, []).append({
            "pts": pts,
            "bbox": (min(xs), min(ys), max(xs), max(ys)),
            "color": e.dxf.color,
        })
    return by_layer

doc = ezdxf.readfile(DXF_PATH)
by_layer = extract_polys(doc)
print("Layers found:", {k: len(v) for k, v in by_layer.items()})

grid_cells = []
glyph_polys = []
for layer, items in by_layer.items():
    is_grid_layer = (layer == "1") or ("grid" in layer.lower()) or ("guide" in layer.lower())
    for it in items:
        if is_grid_layer or it["color"] == 6:
            grid_cells.append(it)
        else:
            glyph_polys.append(it)

print(f"Grid boxes: {len(grid_cells)}, Glyph polylines: {len(glyph_polys)}")

grid_cells.sort(key=lambda c: c["bbox"][0])
cells = []
for gc in grid_cells:
    gx0, gy0, gx1, gy1 = gc["bbox"]
    members = []
    for gp in glyph_polys:
        x0, y0, x1, y1 = gp["bbox"]
        cx, cy = (x0 + x1) * 0.5, (y0 + y1) * 0.5
        if gx0 <= cx <= gx1 and gy0 <= cy <= gy1:
            members.append(gp)
    if members:
        cells.append((gc["bbox"], members))

print(f"Detected {len(cells)} glyph cells (CHARS has {len(CHARS)} characters)")

all_y0 = min(g["bbox"][1] for _, ms in cells for g in ms)
all_y1 = max(g["bbox"][3] for _, ms in cells for g in ms)
scale = CAP_HEIGHT / max(all_y1 - all_y0, 1e-6)
cell_w_max = max((cb[2] - cb[0]) for cb, _ in cells) * scale

fb = FontBuilder(UPM, isTTF=True)
glyph_order = [".notdef", "space"]
cmap = {32: "space"}
glyphs = {}
metrics = {}

# Simple rectangular .notdef box (Windows prefers a non-empty .notdef)
pen = TTGlyphPen(None)
pen.moveTo((50, 0)); pen.lineTo((50, 700)); pen.lineTo((450, 700)); pen.lineTo((450, 0)); pen.closePath()
pen.moveTo((110, 60)); pen.lineTo((390, 60)); pen.lineTo((390, 640)); pen.lineTo((110, 640)); pen.closePath()
glyphs[".notdef"] = pen.glyph()
metrics[".notdef"] = (500, 50)

pen = TTGlyphPen(None)
glyphs["space"] = pen.glyph()
metrics["space"] = (int(round(cell_w_max * 0.55)), 0)

count = min(len(cells), len(CHARS))
for i in range(count):
    ch = CHARS[i]
    gname = f"uni{ord(ch):04X}"
    glyph_order.append(gname)
    cmap[ord(ch)] = gname
    # Map lowercase a-z to uppercase A-Z for all-caps display preview
    if "A" <= ch <= "Z":
        cmap[ord(ch.lower())] = gname

    cb, members = cells[i]
    gx0 = cb[0] if MONOSPACE else min(g["bbox"][0] for g in members)
    gx1 = cb[2] if MONOSPACE else max(g["bbox"][2] for g in members)

    pen = TTGlyphPen(None)
    polys = [m["pts"] for m in members]
    for idx, poly in enumerate(polys):
        depth = sum(
            1 for j, other in enumerate(polys)
            if j != idx and point_in_poly(poly[0], other)
        )
        is_hole = (depth % 2 == 1)

        tpts = [
            (int(round((x - gx0) * scale + SIDEBEARING)), int(round((y - all_y0) * scale)))
            for x, y in poly
        ]
        area = signed_area(tpts)
        if (not is_hole and area > 0) or (is_hole and area < 0):
            tpts.reverse()

        pen.moveTo(tpts[0])
        for pt in tpts[1:]:
            pen.lineTo(pt)
        pen.closePath()

    glyphs[gname] = pen.glyph()
    adv = int(round((gx1 - gx0) * scale + SIDEBEARING * 2))
    metrics[gname] = (adv, SIDEBEARING)

fb.setupGlyphOrder(glyph_order)
fb.setupCharacterMap(cmap)
fb.setupGlyf(glyphs)
fb.setupHorizontalMetrics(metrics)
fb.setupHorizontalHeader(ascent=850, descent=-150)
fb.setupNameTable({
    "familyName": "Zappy Display",
    "styleName": "Regular",
    "uniqueFontIdentifier": "1.000;ZAPY;ZappyDisplay-Regular",
    "fullName": "Zappy Display Regular",
    "version": "Version 1.000",
    "psName": "ZappyDisplay-Regular",
})
fb.setupOS2(
    sTypoAscender=850,
    sTypoDescender=-150,
    sTypoLineGap=0,
    usWinAscent=850,
    usWinDescent=150,
    usWeightClass=400,
    usWidthClass=5,
    fsSelection=0x0040,
    ulUnicodeRange1=0x00000001,
    ulCodePageRange1=0x00000001,
    achVendID="ZAPY",
)
fb.setupPost()
fb.save(OUT_TTF)
print(f"Saved {OUT_TTF} ({count} glyphs)")
