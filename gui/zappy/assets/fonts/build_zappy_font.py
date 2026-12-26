import argparse
from pathlib import Path
import ezdxf
from ezdxf import path as ezdxf_path
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen

DEFAULT_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890!?.,:;+-_%=[]()#"

def signed_area(pts):
    a = 0.0
    n = len(pts)
    for i in range(n):
        x1, y1 = pts[i]
        x2, y2 = pts[(i + 1) % n]
        a += x1 * y2 - x2 * y1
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

def build_font(dxf_path: Path, out_ttf: Path, family: str, chars: str, grid_layer: str = "1", style: str = "Regular", weight: int = 400):
    doc = ezdxf.readfile(dxf_path)
    by_layer = extract_polys(doc)
    print(f"[{dxf_path.name}] Layers:", {k: len(v) for k, v in by_layer.items()})

    grid_cells, glyph_polys = [], []
    for layer, items in by_layer.items():
        is_grid = (layer == grid_layer) or ("grid" in layer.lower()) or ("guide" in layer.lower())
        for it in items:
            if is_grid or it["color"] == 6:
                grid_cells.append(it)
            else:
                glyph_polys.append(it)

    grid_cells.sort(key=lambda c: c["bbox"][0])
    cells = []
    for gc in grid_cells:
        gx0, gy0, gx1, gy1 = gc["bbox"]
        members = [
            gp for gp in glyph_polys
            if gx0 <= (gp["bbox"][0] + gp["bbox"][2]) * 0.5 <= gx1
            and gy0 <= (gp["bbox"][1] + gp["bbox"][3]) * 0.5 <= gy1
        ]
        if members:
            cells.append((gc["bbox"], members))

    print(f"[{dxf_path.name}] Grid boxes: {len(grid_cells)}, Detected cells: {len(cells)} / {len(chars)} chars")

    all_y0 = min(g["bbox"][1] for _, ms in cells for g in ms)
    all_y1 = max(g["bbox"][3] for _, ms in cells for g in ms)
    scale = 800.0 / max(all_y1 - all_y0, 1e-6)
    cell_w_max = max((cb[2] - cb[0]) for cb, _ in cells) * scale
    sidebearing = 50

    fb = FontBuilder(1000, isTTF=True)
    glyph_order = [".notdef", "space"]
    cmap = {32: "space"}
    glyphs, metrics = {}, {}

    pen = TTGlyphPen(None)
    pen.moveTo((50, 0)); pen.lineTo((50, 700)); pen.lineTo((450, 700)); pen.lineTo((450, 0)); pen.closePath()
    pen.moveTo((110, 60)); pen.lineTo((390, 60)); pen.lineTo((390, 640)); pen.lineTo((110, 640)); pen.closePath()
    glyphs[".notdef"] = pen.glyph()
    metrics[".notdef"] = (500, 50)

    pen = TTGlyphPen(None)
    glyphs["space"] = pen.glyph()
    metrics["space"] = (int(round(cell_w_max * 0.55)), 0)

    count = min(len(cells), len(chars))
    for i in range(count):
        ch = chars[i]
        gname = f"uni{ord(ch):04X}"
        glyph_order.append(gname)
        cmap[ord(ch)] = gname
        if "A" <= ch <= "Z":
            cmap[ord(ch.lower())] = gname

        _, members = cells[i]
        gx0 = min(g["bbox"][0] for g in members)
        gx1 = max(g["bbox"][2] for g in members)

        pen = TTGlyphPen(None)
        polys = [m["pts"] for m in members]
        for idx, poly in enumerate(polys):
            depth = sum(1 for j, other in enumerate(polys) if j != idx and point_in_poly(poly[0], other))
            is_hole = (depth % 2 == 1)
            tpts = [
                (int(round((x - gx0) * scale + sidebearing)), int(round((y - all_y0) * scale)))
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
        metrics[gname] = (int(round((gx1 - gx0) * scale + sidebearing * 2)), sidebearing)

    ps_name = "".join(c for c in family if c.isalnum())
    fb.setupGlyphOrder(glyph_order)
    fb.setupCharacterMap(cmap)
    fb.setupGlyf(glyphs)
    fb.setupHorizontalMetrics(metrics)
    fb.setupHorizontalHeader(ascent=850, descent=-150)
    fb.setupNameTable({
        "familyName": family,
        "styleName": style,
        "uniqueFontIdentifier": f"1.000;ZAPY;{ps_name}-{style}",
        "fullName": f"{family} {style}",
        "version": "Version 1.000",
        "psName": f"{ps_name}-{style}",
    })
    fb.setupOS2(
        sTypoAscender=850, sTypoDescender=-150, sTypoLineGap=0,
        usWinAscent=850, usWinDescent=150, usWeightClass=weight, usWidthClass=5,
        fsSelection=0x0040, ulUnicodeRange1=0x00000001, ulCodePageRange1=0x00000001,
        achVendID="ZAPY",
    )
    fb.setupPost()
    fb.save(out_ttf)
    print(f"Saved {out_ttf} ({count} glyphs)")

if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--dxf", required=True, type=Path)
    p.add_argument("--out", required=True, type=Path)
    p.add_argument("--family", required=True)
    p.add_argument("--chars", default=DEFAULT_CHARS)
    p.add_argument("--grid-layer", default="1")
    p.add_argument("--style", default="Regular")
    p.add_argument("--weight", type=int, default=400)
    args = p.parse_args()
    build_font(args.dxf, args.out, args.family, args.chars, args.grid_layer, args.style, args.weight)
