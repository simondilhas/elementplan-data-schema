"""Draw a construction detail as SVG, to scale.

Usage: python scripts/draw_detail.py DETAIL.yaml OUT.svg [--lang de] [--set name=value ...]

Reference solver for the ConstructionDetail class. It shows that a record holds
everything a drawing needs; hatches and label layout are kept simple.
"""

from __future__ import annotations

import argparse
import sys
from html import escape
from pathlib import Path

import yaml
from shapely.geometry import MultiPolygon, box

from detail_solver import Solved, check, resolve

# material: (fill, hatch, German, English)
MATERIALS = {
    "concrete": ("#d4d4d4", "diagonal", "Beton", "Concrete"),
    "lightweight_concrete": ("#e0e0dc", "diagonal", "Leichtbeton", "Lightweight concrete"),
    "masonry": ("#e3cfc2", "diagonal", "Mauerwerk", "Masonry"),
    "earth": ("#d8c8b4", "dots", "Lehm", "Earth"),
    "loose_fill": ("#e6e0d4", "dots", "Schüttung", "Loose fill"),
    "insulation": ("#fbf3c8", "cross", "Wärmedämmung", "Insulation"),
    "gypsum": ("#f3f3f3", "dots", "Gips", "Gypsum"),
    "render": ("#dcdcdc", "dots", "Putz", "Render"),
    "timber": ("#ead2ac", "grain", "Holz", "Timber"),
    "board": ("#e2cda6", "grain", "Platte", "Board"),
    "steel": ("#3c4650", None, "Metall", "Metal"),
    "glass": ("#cfe3ee", None, "Glas", "Glass"),
    "panel": ("#d8d8d8", None, "Paneel", "Panel"),
    "screed": ("#dedcd2", "dots", "Unterlagsboden", "Screed"),
    "membrane": ("#111111", None, "Bahn", "Membrane"),
    "substrate": ("#cbb89a", "dots", "Substrat", "Substrate"),
    "drainage": ("#c8ccd0", "dots", "Drainage", "Drainage"),
    "tile": ("#e2c6b8", None, "Ziegel", "Tile"),
    "stone": ("#d6d4ce", "diagonal", "Naturstein", "Stone"),
    "ceramic": ("#e8e4e0", None, "Keramik", "Ceramic"),
    "synthetic": ("#dcdce4", None, "Kunststoff", "Synthetic"),
    "textile": ("#dcd8d0", "grain", "Textil", "Textile"),
    "paint": ("#f0f0f0", None, "Anstrich", "Paint"),
    "pipe": ("#5a5a64", None, "Rohr", "Pipe"),
    "pv": ("#4a5468", None, "Photovoltaik", "Photovoltaics"),
    "mortar": ("#cfcac2", "dots", "Mörtel", "Mortar"),
    "foam": ("#f6dfa0", "cross", "Schaum", "Foam"),
    "sealant": ("#7a6f9b", None, "Dichtstoff", "Sealant"),
    "air": ("#ffffff", None, "Luftraum", "Air gap"),
}
PATTERNS = """<pattern id="diagonal" width="3" height="3" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><path d="M0 0V3" stroke="#555" stroke-width=".2"/></pattern>
<pattern id="cross" width="4" height="4" patternUnits="userSpaceOnUse"><path d="M0 0L4 4M4 0L0 4" stroke="#a08c3c" stroke-width=".15"/></pattern>
<pattern id="dots" width="2" height="2" patternUnits="userSpaceOnUse"><circle cx=".6" cy=".6" r=".14" fill="#555"/><circle cx="1.6" cy="1.5" r=".14" fill="#555"/></pattern>
<pattern id="grain" width="6" height="1.6" patternUnits="userSpaceOnUse"><path d="M0 .8Q1.5 .2 3 .8T6 .8" fill="none" stroke="#8c6a3c" stroke-width=".15"/></pattern>"""
MARGIN, TITLE, DIM_STEP, LABEL_STEP, TEXT = 10.0, 14.0, 7.0, 5.2, 2.6


def polygons(shape):
    return list(shape.geoms) if isinstance(shape, MultiPolygon) else [shape] if shape.geom_type == "Polygon" else []


def millimetres(value: float) -> str:
    return f"{value * 1000:.1f}".rstrip("0").rstrip(".")


def render(solved: Solved, lang: str = "de") -> str:
    record, view, scale = solved.record, solved.view, solved.record["view"]["scale"]
    k = 1000 / scale  # paper mm per metre
    width, height = (view["right"] - view["left"]) * k, (view["top"] - view["bottom"]) * k

    def px(x: float) -> float:
        return MARGIN + (x - view["left"]) * k

    def py(y: float) -> float:
        return TITLE + MARGIN + (view["top"] - y) * k

    out: list[str] = []
    window = box(view["left"], view["bottom"], view["right"], view["top"])
    beyond = 1.0 / k * 2
    order = {"layer": 0, "members": 0, "block": 1, "polygon": 1, "sheet": 2, "fixing": 3}
    for item in sorted(solved.items.values(), key=lambda i: order[i.kind]):
        fill, hatch = MATERIALS[item.material][:2]
        thin = item.kind in ("sheet", "fixing") or item.material == "membrane"
        d = ""
        for polygon in polygons(item.shape):
            for ring in (polygon.exterior, *polygon.interiors):
                # Push edges on the view border outwards, so that no outline closes a continuing item.
                points = [
                    (x - beyond if x <= view["left"] + 1e-9 else x + beyond if x >= view["right"] - 1e-9 else x,
                     y - beyond if y <= view["bottom"] + 1e-9 else y + beyond if y >= view["top"] - 1e-9 else y)
                    for x, y in ring.coords
                ]
                d += "M" + "L".join(f"{px(x):.2f} {py(y):.2f}" for x, y in points[:-1]) + "Z"
        stroke = f'stroke="{fill if thin else "#111"}" stroke-width="{0.1 if thin else 0.3}"'
        out.append(f'<path d="{d}" fill="{fill}" fill-rule="evenodd" {stroke}/>')
        if hatch and not thin:
            out.append(f'<path d="{d}" fill="url(#{hatch})" fill-rule="evenodd"/>')
    drawing = f'<g clip-path="url(#view)">{"".join(out)}</g>'

    # Labels: one row per visible item on the right, ordered by the height of its anchor.
    anchors = []
    layers_seen: dict[str, int] = {}
    for item in solved.items.values():
        visible = item.shape.intersection(window)
        if visible.is_empty:
            continue
        point = visible.representative_point()
        x, y = point.x, point.y
        if item.kind == "layer":
            assembly = item.key.split(".")[0]
            n = layers_seen[assembly] = layers_seen.get(assembly, 0) + 1
            x0, y0, x1, y1 = visible.bounds
            run = next(a["run"] for a in record["assemblies"] if a["key"] == assembly)
            if run == "y":
                first_assembly = assembly == record["assemblies"][0]["key"]
                y = y0 + (y1 - y0) * min((0.08 if first_assembly else 0.28) + 0.09 * n, 0.9)
            else:
                x = x1 - (x1 - x0) * 0.08 * n
        text = item.name.get(lang) or item.name.get("de") or MATERIALS[item.material][2 if lang == "de" else 3]
        if item.kind == "members":
            depth = solved.items[item.key.removesuffix(".members")].thickness
            text += f", {millimetres(item.thickness)} × {millimetres(depth)} mm"
        elif item.thickness and item.kind != "fixing":
            text += f", {millimetres(item.thickness)} mm"
        anchors.append((py(y), px(x), text))
    y_dims = [d for d in solved.dimensions if d[0]["axis"] == "y"]
    x_dims = [d for d in solved.dimensions if d[0]["axis"] == "x"]
    label_x = MARGIN + width + 6 + DIM_STEP * len(y_dims) + 4
    total = LABEL_STEP * (len(anchors) - 1)
    first = TITLE + MARGIN + max((height - total) / 2, 2)
    labels = []
    for row, (ay, ax, text) in enumerate(sorted(anchors)):
        ly = first + row * LABEL_STEP
        labels.append(
            f'<circle cx="{ax:.2f}" cy="{ay:.2f}" r=".6"/><path d="M{ax:.2f} {ay:.2f}L{label_x - 5:.2f} {ly:.2f}H{label_x - 1:.2f}" fill="none" stroke="#111" stroke-width=".12"/>'
            f'<text x="{label_x:.2f}" y="{ly + 0.9:.2f}">{escape(text)}</text>')

    dims = []
    for n, (d, a, b) in enumerate(x_dims):
        y = TITLE + MARGIN + height + 6 + n * DIM_STEP
        xa, xb = sorted((px(a), px(b)))
        name = (d.get("name") or {}).get(lang)
        text = f"{name + ' ' if name else ''}{millimetres(abs(b - a))}"
        dims.append(f'<path d="M{xa:.2f} {y}H{xb:.2f}M{xa - 1:.2f} {y + 1}l2 -2M{xb - 1:.2f} {y + 1}l2 -2M{xa:.2f} {y - 2}v4M{xb:.2f} {y - 2}v4" stroke="#111" stroke-width=".18"/>'
                    f'<text x="{xb + 2:.2f}" y="{y + 0.9}">{escape(text)}</text>')
    for n, (d, a, b) in enumerate(y_dims):
        x = MARGIN + width + 6 + n * DIM_STEP
        ya, yb = sorted((py(a), py(b)))
        name = (d.get("name") or {}).get(lang)
        text = f"{name + ' ' if name else ''}{millimetres(abs(b - a))}"
        dims.append(f'<path d="M{x} {ya:.2f}V{yb:.2f}M{x - 1} {ya + 1:.2f}l2 -2M{x - 1} {yb + 1:.2f}l2 -2M{x - 2} {ya:.2f}h4M{x - 2} {yb:.2f}h4" stroke="#111" stroke-width=".18"/>'
                    f'<text transform="translate({x - 1},{ya - 2:.2f}) rotate(-90)">{escape(text)}</text>')

    page_w = label_x + 62
    page_h = TITLE + MARGIN + max(height + 6 + DIM_STEP * len(x_dims), first - TITLE - MARGIN + total) + 6
    title = record["name"].get(lang) or record["name"]["de"]
    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="{page_w:.1f}mm" height="{page_h:.1f}mm" viewBox="0 0 {page_w:.1f} {page_h:.1f}" font-family="Helvetica, Arial, sans-serif" font-size="{TEXT}">
<defs>{PATTERNS}<clipPath id="view"><rect x="{MARGIN}" y="{TITLE + MARGIN}" width="{width:.2f}" height="{height:.2f}"/></clipPath></defs>
<rect width="100%" height="100%" fill="#fff"/>
<text x="{MARGIN}" y="9" font-size="4" font-weight="bold">{escape(title)}</text>
<text x="{MARGIN}" y="14">{escape(record['detail_type'])} · 1:{scale}</text>
{drawing}
<rect x="{MARGIN}" y="{TITLE + MARGIN}" width="{width:.2f}" height="{height:.2f}" fill="none" stroke="#999" stroke-width=".15" stroke-dasharray="3 1 .5 1"/>
{''.join(dims)}
{''.join(labels)}
</svg>
"""


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("detail", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("--lang", default="de", choices=("de", "en"))
    parser.add_argument("--set", action="append", default=[], metavar="name=value", help="Parameter value in metres.")
    args = parser.parse_args()
    record = yaml.safe_load(args.detail.read_text(encoding="utf-8"))
    values = {name: float(value) for name, value in (entry.split("=", 1) for entry in args.set)}
    errors = check(record, values)
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    args.out.write_text(render(resolve(record, values), args.lang), encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
