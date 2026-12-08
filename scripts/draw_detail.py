"""Draw a construction detail as SVG, to scale, with numbered items and a legend.

Usage: python scripts/draw_detail.py DETAIL.yaml OUT.svg [--lang de|fr|it|en] [--set name=value ...] [--reference PATH]

Reference solver for the ConstructionDetail class. The drawing holds numbers
only, so it is the same in every language; title and legend carry the text.
Numbers follow the record and do not change with parameter values. A number
sits in its item where it fits. Otherwise a line with right angles leads to a
number beside the drawing, on the side where it crosses less material.

Legend headings are component names, read from elements/ in the Reference: the
checkout given with --reference, or the folder above the detail's own folder.
"""

from __future__ import annotations

import argparse
import sys
from dataclasses import dataclass
from html import escape
from pathlib import Path

import yaml
from shapely.affinity import affine_transform
from shapely.geometry import LineString, Point, box
from shapely.ops import polylabel, unary_union

from detail_solver import Solved, check, resolve

LANGS = ("de", "fr", "it", "en")
# material: (fill, hatch, names in the order of LANGS)
MATERIALS = {
    "concrete": ("#d4d4d4", "diagonal", ("Beton", "Béton", "Calcestruzzo", "Concrete")),
    "lightweight_concrete": ("#e0e0dc", "diagonal", ("Leichtbeton", "Béton léger", "Calcestruzzo leggero", "Lightweight concrete")),
    "masonry": ("#e3cfc2", "diagonal", ("Mauerwerk", "Maçonnerie", "Muratura", "Masonry")),
    "earth": ("#d8c8b4", "dots", ("Lehm", "Terre crue", "Terra cruda", "Earth")),
    "loose_fill": ("#e6e0d4", "dots", ("Schüttung", "Remblai en vrac", "Materiale sfuso", "Loose fill")),
    "insulation": ("#fbf3c8", "cross", ("Wärmedämmung", "Isolation thermique", "Isolamento termico", "Insulation")),
    "gypsum": ("#f3f3f3", "dots", ("Gips", "Plâtre", "Gesso", "Gypsum")),
    "render": ("#dcdcdc", "dots", ("Putz", "Crépi", "Intonaco", "Render")),
    "timber": ("#ead2ac", "grain", ("Holz", "Bois", "Legno", "Timber")),
    "board": ("#e2cda6", "grain", ("Platte", "Panneau", "Pannello", "Board")),
    "steel": ("#3c4650", None, ("Metall", "Métal", "Metallo", "Metal")),
    "glass": ("#cfe3ee", None, ("Glas", "Verre", "Vetro", "Glass")),
    "panel": ("#d8d8d8", None, ("Paneel", "Panneau de façade", "Pannello di facciata", "Panel")),
    "screed": ("#dedcd2", "dots", ("Unterlagsboden", "Chape", "Sottofondo", "Screed")),
    "membrane": ("#111111", None, ("Bahn", "Lé", "Membrana", "Membrane")),
    "substrate": ("#cbb89a", "dots", ("Substrat", "Substrat", "Substrato", "Substrate")),
    "drainage": ("#c8ccd0", "dots", ("Drainage", "Drainage", "Drenaggio", "Drainage")),
    "tile": ("#e2c6b8", None, ("Ziegel", "Tuile", "Tegola", "Tile")),
    "stone": ("#d6d4ce", "diagonal", ("Naturstein", "Pierre naturelle", "Pietra naturale", "Stone")),
    "ceramic": ("#e8e4e0", None, ("Keramik", "Céramique", "Ceramica", "Ceramic")),
    "synthetic": ("#dcdce4", None, ("Kunststoff", "Matière synthétique", "Materiale sintetico", "Synthetic")),
    "textile": ("#dcd8d0", "grain", ("Textil", "Textile", "Tessile", "Textile")),
    "paint": ("#f0f0f0", None, ("Anstrich", "Peinture", "Pittura", "Paint")),
    "pipe": ("#5a5a64", None, ("Rohr", "Tuyau", "Tubo", "Pipe")),
    "pv": ("#4a5468", None, ("Photovoltaik", "Photovoltaïque", "Fotovoltaico", "Photovoltaics")),
    "mortar": ("#cfcac2", "dots", ("Mörtel", "Mortier", "Malta", "Mortar")),
    "foam": ("#f6dfa0", "cross", ("Schaum", "Mousse", "Schiuma", "Foam")),
    "sealant": ("#7a6f9b", None, ("Dichtstoff", "Mastic", "Sigillante", "Sealant")),
    "air": ("#ffffff", None, ("Luftraum", "Vide d'air", "Intercapedine d'aria", "Air gap")),
}
JUNCTION = dict(zip(LANGS, ("Anschluss", "Raccord", "Raccordo", "Connection")))
DIMENSIONS = dict(zip(LANGS, ("Masse", "Cotes", "Quote", "Dimensions")))
PATTERNS = """<pattern id="diagonal" width="3" height="3" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><path d="M0 0V3" stroke="#555" stroke-width=".2"/></pattern>
<pattern id="cross" width="4" height="4" patternUnits="userSpaceOnUse"><path d="M0 0L4 4M4 0L0 4" stroke="#a08c3c" stroke-width=".15"/></pattern>
<pattern id="dots" width="2" height="2" patternUnits="userSpaceOnUse"><circle cx=".6" cy=".6" r=".14" fill="#555"/><circle cx="1.6" cy="1.5" r=".14" fill="#555"/></pattern>
<pattern id="grain" width="6" height="1.6" patternUnits="userSpaceOnUse"><path d="M0 .8Q1.5 .2 3 .8T6 .8" fill="none" stroke="#8c6a3c" stroke-width=".15"/></pattern>"""
DRAW_ORDER = {"layer": 0, "members": 0, "block": 1, "polygon": 1, "sheet": 2, "fixing": 3}
# Paper sizes in mm.
MARGIN, TITLE, TEXT, CHAR = 10.0, 24.0, 2.6, 1.4
RADIUS, PITCH = 2.2, 5.0  # number circle, distance between numbers beside the drawing
TRACK, TRACK_START = 1.6, 3.0  # vertical pieces of the lines beside the drawing
LINE_GAP = 1.4  # wanted distance between parallel lines
DIM_STEP, ROW = 7.0, 4.6
LINE = 'fill="none" stroke="#111" stroke-width=".15"'


@dataclass
class Marker:
    """Number of one item. Coordinates are paper mm from the top left corner of the view."""

    key: str
    number: int
    x: float
    y: float
    anchor: tuple[float, float] | None = None  # start of the line; None when the number sits in the item
    side: int = 0  # -1 left, 1 right
    track: float | None = None  # x of the vertical piece; None for a straight line

    def line(self) -> list[tuple[float, float]]:
        if self.anchor is None:
            return []
        ax, ay = self.anchor
        end = (self.x - self.side * RADIUS, self.y)
        return [(ax, ay), end] if self.track is None else [(ax, ay), (self.track, ay), (self.track, self.y), end]


def polygons(shape) -> list:
    if shape.geom_type == "Polygon":
        return [] if shape.is_empty else [shape]
    return [g for g in getattr(shape, "geoms", []) if g.geom_type == "Polygon"]


def millimetres(value: float) -> str:
    return f"{value * 1000:.1f}".rstrip("0").rstrip(".")


def legend_groups(solved: Solved) -> list[tuple[str | None, list[str]]]:
    """Item keys per component, None for joint material. Walls first, from outside to inside."""
    record = solved.record
    assemblies = sorted(
        record["assemblies"],
        key=lambda a: (a["run"] != "y", solved.items[f"{a['key']}.{a['layers'][0]['key']}"].shape.bounds[0] if a["run"] == "y" else 0),
    )
    groups: dict[str | None, list[str]] = {}
    for a in assemblies:
        keys = groups.setdefault(a["element"], [])
        for layer in a["layers"]:
            keys.append(f"{a['key']}.{layer['key']}")
            if "members" in layer:
                keys.append(f"{a['key']}.{layer['key']}.members")
    for part in record.get("parts") or []:
        groups.setdefault(part.get("element"), []).append(part["key"])
    joint = groups.pop(None, None)
    return [*groups.items(), *([(None, joint)] if joint else [])]


class Layout:
    """Places one number per visible item."""

    def __init__(self, solved: Solved):
        view = solved.view
        self.k = 1000 / solved.record["view"]["scale"]  # paper mm per metre
        self.width = (view["right"] - view["left"]) * self.k
        self.height = (view["top"] - view["bottom"]) * self.k
        self.solved = solved
        window = box(view["left"], view["bottom"], view["right"], view["top"])
        visible = {key: item.shape.intersection(window) for key, item in solved.items.items()}
        self.numbers = {key: n for n, key in enumerate((k for _, keys in legend_groups(solved) for k in keys), 1)}
        self.shapes = {key: self.to_paper(shape) for key, shape in visible.items() if polygons(shape)}
        self.markers = self._inside()
        placed = {marker.key for marker in self.markers}
        self._beside([key for key in self.shapes if key not in placed])

    def to_paper(self, shape):
        view = self.solved.view
        return affine_transform(shape, [self.k, 0, 0, -self.k, -view["left"] * self.k, view["top"] * self.k])

    def _covered(self, key: str):
        """Everything drawn on top of an item."""
        order = DRAW_ORDER[self.solved.items[key].kind]
        above = [s for other, s in self.shapes.items() if other != key and DRAW_ORDER[self.solved.items[other].kind] > max(order, 1)]
        return unary_union(above) if above else Point(-1e6, -1e6)

    def _inside(self) -> list[Marker]:
        markers = []
        for key, shape in self.shapes.items():
            free = polygons(shape.difference(self._covered(key).buffer(0.4)))
            spots = [polylabel(p, 0.2) for p in free]
            spots = [(min(p.exterior.distance(s), RADIUS + 2), p.area, s) for p, s in zip(free, spots)]
            if not spots:
                continue
            clearance, _, spot = max(spots, key=lambda t: t[:2])
            if clearance >= RADIUS + 0.4:
                markers.append(Marker(key, self.numbers[key], spot.x, spot.y))
        # Numbers of the wall layers stand in one row.
        walls = {a["key"] for a in self.solved.record["assemblies"] if a["run"] == "y"}
        row = [m for m in markers if m.key.split(".")[0] in walls and self.solved.items[m.key].kind == "layer"]
        if row:
            top = max(self.shapes[m.key].bounds[1] for m in row)
            bottom = min(self.shapes[m.key].bounds[3] for m in row)
            y = top + (bottom - top) * 0.65
            for m in row:
                x0, _, x1, _ = self.shapes[m.key].bounds
                spot = Point((x0 + x1) / 2, y)
                if self.shapes[m.key].difference(self._covered(m.key)).buffer(-RADIUS - 0.3).contains(spot):
                    m.x, m.y = spot.x, spot.y
        return markers

    def _beside(self, keys: list[str]) -> None:
        inside = list(self.markers)
        taken: list[tuple[float, float, float]] = []  # y, x range of the lines so far
        outside: list[Marker] = []
        # The item with the least height to choose from goes first.
        for key in sorted(keys, key=lambda k: self.shapes[k].bounds[3] - self.shapes[k].bounds[1]):
            shape = self.shapes[key]
            others = unary_union([s for other, s in self.shapes.items() if other != key] or [Point(-1e6, -1e6)])
            covered = self._covered(key)
            top, bottom = shape.bounds[1], shape.bounds[3]
            best = None
            for i in range(41):
                y = top + (bottom - top) * (0.02 + 0.96 * i / 40)
                cut = shape.intersection(LineString([(-1, y), (self.width + 1, y)]))
                spans = sorted(g.bounds[0::2] for g in getattr(cut, "geoms", [cut]) if g.length > 1e-6)
                if not spans:
                    continue
                for side in (-1, 1):
                    x0, x1 = spans[0] if side < 0 else spans[-1]
                    inset = min((x1 - x0) / 2, 4.0)
                    x = x0 + inset if side < 0 else x1 - inset
                    lo, hi = (0.0, x) if side < 0 else (x, self.width)
                    crossed = others.intersection(LineString([(lo, y), (hi, y)])).length if hi > lo else 0.0
                    spot = Point(x, y)
                    cost = 0.2 * crossed + 0.02 * (hi - lo) + 0.5 * abs(i / 40 - 0.5)
                    cost += 40 * max(0.0, min(0.8, (bottom - top) / 4) - min(y - top, bottom - y)) if self.solved.items[key].kind != "sheet" else 0.0
                    cost += 15 * max(0.0, 0.8 - covered.distance(spot))
                    for ty, tlo, thi in taken:
                        if tlo < hi + 1 and thi > lo - 1:
                            cost += 20 * max(0.0, LINE_GAP - abs(ty - y))
                    for m in inside:
                        if lo - RADIUS < m.x < hi + RADIUS:
                            cost += 30 * max(0.0, RADIUS + 0.5 - abs(m.y - y))
                    if best is None or cost < best[0] - 1e-9:
                        best = (cost, x, y, side, lo, hi)
            _, x, y, side, lo, hi = best
            taken.append((y, lo, hi))
            outside.append(Marker(key, self.numbers[key], 0.0, y, (x, y), side))
        for side in (-1, 1):
            self._stack(sorted((m for m in outside if m.side == side), key=lambda m: (m.anchor[1], side * m.anchor[0])), side)
        self.markers += outside

    def _stack(self, column: list[Marker], side: int) -> None:
        """Spread the numbers of one side with the smallest shift that keeps their order."""
        blocks: list[list[Marker]] = []

        def start(block: list[Marker]) -> float:
            return sum(m.anchor[1] - i * PITCH for i, m in enumerate(block)) / len(block)

        for marker in column:
            blocks.append([marker])
            while len(blocks) > 1 and start(blocks[-2]) + len(blocks[-2]) * PITCH > start(blocks[-1]) + 1e-9:
                last = blocks.pop()
                blocks[-1] += last
        for block in blocks:
            y = start(block)
            for i, m in enumerate(block):
                m.y = y + i * PITCH
        for n, block in enumerate(blocks):  # let one line of a block run straight if there is room
            shift = min((m.anchor[1] - m.y for m in block), key=abs)
            above = blocks[n - 1][-1].y if n else -1e9
            below = blocks[n + 1][0].y if n + 1 < len(blocks) else 1e9
            if block[0].y + shift >= above + PITCH and block[-1].y + shift <= below - PITCH:
                for m in block:
                    m.y += shift
        rising = [m for m in column if m.y < m.anchor[1] - 0.05]
        falling = [m for m in column if m.y > m.anchor[1] + 0.05]
        edge = self.width if side > 0 else 0.0
        # This order of the vertical pieces keeps the lines from crossing.
        for group in (rising, falling[::-1]):
            for i, m in enumerate(group):
                m.track = edge + side * (TRACK_START + i * TRACK)
        tracks = max(len(rising), len(falling))
        for m in column:
            if m.track is None:
                m.y = m.anchor[1]
            m.x = edge + side * (TRACK_START + tracks * TRACK + 1 + RADIUS)

    def extent(self) -> tuple[float, float, float, float]:
        """Left, right, top and bottom of view and numbers."""
        xs = [0.0, self.width, *(m.x + d for m in self.markers for d in (-RADIUS, RADIUS))]
        ys = [0.0, self.height, *(m.y + d for m in self.markers for d in (-RADIUS, RADIUS))]
        return min(xs), max(xs), min(ys), max(ys)


def dimension_rows(entries: list[tuple[str, float, float]]) -> list[list[tuple[str, float, float, bool]]]:
    """Put dimensions in one row as long as neither lines nor text overlap. The flag says the text fits inside."""
    rows: list[list[tuple[str, float, float, bool]]] = []
    ends: list[float] = []
    for text, lo, hi in sorted(entries, key=lambda e: e[1:]):
        fits = hi - lo > len(text) * CHAR + 1.5
        end = hi if fits else hi + 2 + len(text) * CHAR
        row = next((i for i, value in enumerate(ends) if lo >= value - 1e-6), None)
        if row is None:
            rows.append([])
            ends.append(0.0)
            row = len(rows) - 1
        rows[row].append((text, lo, hi, fits))
        ends[row] = end
    return rows


def translated(text: dict | None, lang: str) -> str:
    return (text or {}).get(lang) or (text or {}).get("de") or ""


def item_text(solved: Solved, key: str, lang: str) -> str:
    item = solved.items[key]
    text = translated(item.name, lang) or MATERIALS[item.material][2][LANGS.index(lang)]
    if item.kind == "members":
        return f"{text} {millimetres(item.thickness)} × {millimetres(solved.items[key.removesuffix('.members')].thickness)} mm"
    return f"{text} {millimetres(item.thickness)} mm" if item.thickness and item.kind != "fixing" else text


def draw_items(solved: Solved, layout: Layout) -> str:
    out = []
    w, h = layout.width, layout.height
    for item in sorted(solved.items.values(), key=lambda i: DRAW_ORDER[i.kind]):
        fill, hatch, _ = MATERIALS[item.material]
        thin = item.kind in ("sheet", "fixing") or item.material == "membrane"
        d = ""
        for polygon in polygons(layout.to_paper(item.shape)):
            for ring in (polygon.exterior, *polygon.interiors):
                # Push edges on the view border outwards, so that no outline closes a continuing item.
                points = [(x - 2 if x <= 1e-6 else x + 2 if x >= w - 1e-6 else x, y - 2 if y <= 1e-6 else y + 2 if y >= h - 1e-6 else y)
                          for x, y in ring.coords]
                d += "M" + "L".join(f"{x:.2f} {y:.2f}" for x, y in points[:-1]) + "Z"
        out.append(f'<path d="{d}" fill="{fill}" fill-rule="evenodd" stroke="{fill if thin else "#111"}" stroke-width="{0.1 if thin else 0.3}"/>')
        if hatch and not thin:
            out.append(f'<path d="{d}" fill="url(#{hatch})" fill-rule="evenodd"/>')
    return f'<g clip-path="url(#view)">{"".join(out)}</g>'


def draw_markers(layout: Layout) -> str:
    out = []
    for m in layout.markers:
        if m.anchor:
            out.append(f'<path class="leader" {LINE} d="M' + "L".join(f"{x:.2f} {y:.2f}" for x, y in m.line()) + '"/>')
    for m in layout.markers:
        if m.anchor:
            out.append(f'<circle cx="{m.anchor[0]:.2f}" cy="{m.anchor[1]:.2f}" r=".6" fill="#111" stroke="#fff" stroke-width=".15"/>')
        out.append(f'<circle cx="{m.x:.2f}" cy="{m.y:.2f}" r="{RADIUS}" fill="#fff" stroke="#111" stroke-width=".2"/>'
                   f'<text x="{m.x:.2f}" y="{m.y + 0.9:.2f}" text-anchor="middle">{m.number}</text>')
    return "".join(out)


def render(solved: Solved, lang: str = "de", element_names: dict[str, dict] | None = None) -> str:
    record, view, layout = solved.record, solved.view, Layout(solved)
    left, right, top, bottom = layout.extent()

    letters: list[tuple[str, dict, float]] = []  # named dimensions get a letter, explained in the legend
    along: dict[str, list[tuple[str, float, float]]] = {"x": [], "y": []}
    for d, a, b in solved.dimensions:
        text = millimetres(abs(b - a))
        if d.get("name"):
            letters.append((chr(ord("a") + len(letters)), d["name"], abs(b - a)))
            text = f"{letters[-1][0]} {text}"
        origin = view["left"] if d["axis"] == "x" else view["bottom"]
        along[d["axis"]].append((text, *sorted(((a - origin) * layout.k, (b - origin) * layout.k))))
    dims = []
    x_rows, y_rows = dimension_rows(along["x"]), dimension_rows(along["y"])
    for n, row in enumerate(x_rows):
        y = layout.height + 6 + n * DIM_STEP
        for text, lo, hi, fits in row:
            dims.append(f'<path {LINE} d="M{lo:.2f} {y:.2f}H{hi:.2f}M{lo - 0.9:.2f} {y + 0.9:.2f}l1.8 -1.8M{hi - 0.9:.2f} {y + 0.9:.2f}l1.8 -1.8M{lo:.2f} {y - 2:.2f}v4M{hi:.2f} {y - 2:.2f}v4"/>')
            dims.append(f'<text x="{(lo + hi) / 2:.2f}" y="{y - 1:.2f}" text-anchor="middle">{text}</text>' if fits
                        else f'<text x="{hi + 2:.2f}" y="{y + 0.9:.2f}">{text}</text>')
    for n, row in enumerate(y_rows):
        x = left - 5 - n * DIM_STEP
        for text, lo, hi, fits in row:
            a, b = layout.height - lo, layout.height - hi
            dims.append(f'<path {LINE} d="M{x:.2f} {a:.2f}V{b:.2f}M{x - 0.9:.2f} {a + 0.9:.2f}l1.8 -1.8M{x - 0.9:.2f} {b + 0.9:.2f}l1.8 -1.8M{x - 2:.2f} {a:.2f}h4M{x - 2:.2f} {b:.2f}h4"/>')
            dims.append(f'<text transform="translate({x - 1:.2f},{(a + b) / 2:.2f}) rotate(-90)" text-anchor="middle">{text}</text>' if fits
                        else f'<text transform="translate({x + 0.9:.2f},{b - 2:.2f}) rotate(-90)">{text}</text>')

    # Legend
    legend, texts = [], []
    lx, ly = right + 10, 2.0
    for element, keys in legend_groups(solved):
        rows = [(str(layout.numbers[key]), item_text(solved, key, lang)) for key in keys if key in layout.shapes]
        if rows:
            heading = JUNCTION[lang] if element is None else (
                translated((element_names or {}).get(element), lang) or element.rsplit("/", 1)[-1].replace("-", " ").capitalize())
            texts.append((heading, rows))
    if letters:
        texts.append((DIMENSIONS[lang], [(letter, f"{translated(name, lang)} {millimetres(value)} mm") for letter, name, value in letters]))
    for heading, rows in texts:
        legend.append(f'<text x="{lx:.2f}" y="{ly:.2f}" font-weight="bold">{escape(heading)}</text>')
        for mark, text in rows:
            ly += ROW
            legend.append(f'<text x="{lx + 3.4:.2f}" y="{ly:.2f}" text-anchor="end">{mark}</text><text x="{lx + 5.5:.2f}" y="{ly:.2f}">{escape(text)}</text>')
        ly += ROW + 2

    title = translated(record["name"], lang)
    x0 = MARGIN - (left - (5 + (len(y_rows) - 1) * DIM_STEP + 4 if y_rows else 0))
    y0 = TITLE - min(top, 0.0)
    longest = max(len(text) for heading, rows in texts for text in (heading, *(t for _, t in rows)))
    page_w = max(x0 + lx + 5.5 + longest * CHAR, MARGIN + len(title) * 2.3) + MARGIN
    page_h = y0 + max(bottom, layout.height + 6 + DIM_STEP * len(x_rows), ly - ROW) + 4
    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="{page_w:.1f}mm" height="{page_h:.1f}mm" viewBox="0 0 {page_w:.1f} {page_h:.1f}" font-family="Helvetica, Arial, sans-serif" font-size="{TEXT}">
<defs>{PATTERNS}<clipPath id="view"><rect width="{layout.width:.2f}" height="{layout.height:.2f}"/></clipPath></defs>
<rect width="100%" height="100%" fill="#fff"/>
<text x="{MARGIN}" y="9" font-size="4" font-weight="bold">{escape(title)}</text>
<text x="{MARGIN}" y="14">{escape(record['detail_type'])} · 1:{record['view']['scale']}</text>
<g transform="translate({x0:.2f},{y0:.2f})">
<g id="drawing">
{draw_items(solved, layout)}
<rect width="{layout.width:.2f}" height="{layout.height:.2f}" fill="none" stroke="#999" stroke-width=".15" stroke-dasharray="3 1 .5 1"/>
{''.join(dims)}
{draw_markers(layout)}
</g>
<g id="legend">{''.join(legend)}</g>
</g>
</svg>
"""


def load_element_names(reference: Path) -> dict[str, dict]:
    names = {}
    for path in (reference / "elements").glob("*.yaml"):
        record = yaml.safe_load(path.read_text(encoding="utf-8"))
        names[record["id"]] = record.get("name") or {}
    return names


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("detail", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("--lang", default="de", choices=LANGS)
    parser.add_argument("--set", action="append", default=[], metavar="name=value", help="Parameter value in metres.")
    parser.add_argument("--reference", type=Path, help="Checkout of the pragmaticBIM Reference, for component names.")
    args = parser.parse_args()
    record = yaml.safe_load(args.detail.read_text(encoding="utf-8"))
    values = {name: float(value) for name, value in (entry.split("=", 1) for entry in args.set)}
    errors = check(record, values)
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    names = load_element_names(args.reference or args.detail.resolve().parents[1])
    args.out.write_text(render(resolve(record, values), args.lang, names), encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
