"""Resolve and check construction details (class ConstructionDetail).

resolve() turns a record into shapely geometry; check() returns one message per
broken rule. Positions are evaluated by following references, so there is one
result per set of parameter values. Lengths are in metres.
"""

from __future__ import annotations

import math
import re
from dataclasses import dataclass, field
from pathlib import Path

from shapely.geometry import LineString, Polygon, box
from shapely.geometry.base import BaseGeometry
from shapely.ops import unary_union

TOLERANCE = 0.001  # items closer than this touch
MIN_OVERLAP = 1e-7  # m2
TOKEN = re.compile(r"[0-9]+(?:\.[0-9]+)?|[a-z][a-z0-9_]*(?:\.[a-z][a-z0-9_]*)*|[+-]")
EDGES = ("left", "right", "bottom", "top")
# run direction: (start edge, end edge) of the run, (near, far) edge of the stack
RUN = {"y": (("bottom", "top"), ("left", "right")), "x": (("left", "right"), ("top", "bottom"))}


class DetailError(ValueError):
    """The record cannot be resolved to geometry."""


@dataclass
class Item:
    key: str
    name: dict
    material: str
    kind: str
    shape: BaseGeometry
    thickness: float | None = None
    cuts: list[str] = field(default_factory=list)


@dataclass
class Solved:
    record: dict
    items: dict[str, Item]
    dimensions: list[tuple[dict, float, float]]
    overlaps: list[str]
    parameters: dict[str, float]
    view: dict[str, float]


class Resolver:
    def __init__(self, record: dict, values: dict[str, float] | None = None):
        self.record = record
        self.view = record["view"]
        self.parameters = {k: float(p["default"]) for k, p in (record.get("parameters") or {}).items()}
        for key, value in (values or {}).items():
            if key not in self.parameters:
                raise DetailError(f"unknown parameter '{key}'")
            self.parameters[key] = float(value)
        self.assemblies = {a["key"]: a for a in record["assemblies"]}
        self.parts = {p["key"]: p for p in record.get("parts") or []}
        keys = [a["key"] for a in record["assemblies"]] + [p["key"] for p in record.get("parts") or []]
        for key in keys:
            if key == "view" or keys.count(key) > 1:
                raise DetailError(f"key '{key}' is reserved or used twice")
        for a in record["assemblies"]:
            layer_keys = [layer["key"] for layer in a["layers"]]
            if len(set(layer_keys)) != len(layer_keys) or set(layer_keys) & set(EDGES):
                raise DetailError(f"{a['key']}: layer keys must be unique and not an edge name")
            (start, end), stack = RUN[a["run"]]
            if start not in a or end not in a or sum(edge in a for edge in stack) != 1:
                raise DetailError(f"{a['key']}: run {a['run']} needs {start}, {end} and exactly one of {' and '.join(stack)}")
            for layer in a["layers"]:
                if any(edge in layer for edge in stack):
                    raise DetailError(f"{a['key']}.{layer['key']}: only {start} and {end} may be set on a layer")
        self.cache: dict[str, float] = {}
        self.active: list[str] = []

    def value(self, expression: float | str) -> float:
        if isinstance(expression, (int, float)):
            return float(expression)
        total, sign = 0.0, 1.0
        for token in TOKEN.findall(expression):
            if token in "+-":
                sign = -1.0 if token == "-" else 1.0
            else:
                total += sign * (float(token) if token[0].isdigit() else self.reference(token))
                sign = 1.0
        return total

    def reference(self, name: str) -> float:
        if name in self.cache:
            return self.cache[name]
        if name in self.active:
            raise DetailError("circular reference: " + " -> ".join([*self.active[self.active.index(name):], name]))
        self.active.append(name)
        self.cache[name] = self._lookup(name)
        self.active.pop()
        return self.cache[name]

    def _lookup(self, name: str) -> float:
        bits = name.split(".")
        if len(bits) == 1 and name in self.parameters:
            return self.parameters[name]
        if bits[-1] in EDGES:
            if bits[0] == "view" and len(bits) == 2:
                return self.value(self.view[bits[1]])
            if bits[0] in self.assemblies and len(bits) == 2:
                return self._assembly_edge(self.assemblies[bits[0]], bits[1])
            if bits[0] in self.assemblies and len(bits) == 3:
                return self._layer_edge(self.assemblies[bits[0]], bits[1], bits[2])
            if bits[0] in self.parts and len(bits) == 2:
                part = self.parts[bits[0]]
                if part["kind"] == "block" and bits[1] in part:
                    return self.value(part[bits[1]])
        raise DetailError(f"unknown reference '{name}'")

    def _assembly_edge(self, a: dict, edge: str) -> float:
        if edge in a:
            return self.value(a[edge])
        near, far = RUN[a["run"]][1]
        total = sum(self.value(layer["thickness"]) for layer in a["layers"])
        # Stacking runs left to right (+x) or top to bottom (-y).
        direction = 1.0 if a["run"] == "y" else -1.0
        return self.value(a[far]) - direction * total if edge == near else self.value(a[near]) + direction * total

    def _layer_edge(self, a: dict, key: str, edge: str) -> float:
        index = next((i for i, layer in enumerate(a["layers"]) if layer["key"] == key), None)
        if index is None:
            raise DetailError(f"unknown layer '{a['key']}.{key}'")
        (start, end), (near, _) = RUN[a["run"]]
        if edge in (start, end):
            return self.value(a["layers"][index].get(edge, a[edge]))
        count = index if edge == near else index + 1
        offset = sum(self.value(layer["thickness"]) for layer in a["layers"][:count])
        return self._assembly_edge(a, near) + (offset if a["run"] == "y" else -offset)

    def rectangle(self, name: str) -> Polygon:
        left, right, bottom, top = (self.reference(f"{name}.{edge}") for edge in EDGES)
        if right - left <= 0 or top - bottom <= 0:
            raise DetailError(f"{name}: right must exceed left and top must exceed bottom")
        return box(left, bottom, right, top)

    def member_shape(self, a: dict, layer: dict) -> BaseGeometry:
        """Members of a layer. One that would stick out of the layer end is left out, unless the layer continues beyond the view."""
        key, members = f"{a['key']}.{layer['key']}", layer["members"]
        width, spacing, edge = (self.value(members[name]) for name in ("width", "spacing", "edge_at"))
        if width <= 0 or spacing <= width:
            raise DetailError(f"{key}: member width must be positive and spacing must exceed it")
        start_edge, end_edge = RUN[a["run"]][0]
        start, end = self.reference(f"{key}.{start_edge}"), self.reference(f"{key}.{end_edge}")
        open_start = start <= self.reference(f"view.{start_edge}") + 1e-9
        open_end = end >= self.reference(f"view.{end_edge}") - 1e-9
        near, far = self.rectangle(key).bounds[0::2] if a["run"] == "y" else self.rectangle(key).bounds[1::2]
        shapes = []
        for n in range(math.floor((start - edge) / spacing) - 1, math.ceil((end - edge) / spacing) + 1):
            lo, hi = edge + n * spacing, edge + n * spacing + width
            if hi <= start + 1e-9 or lo >= end - 1e-9:
                continue
            if (lo < start - 1e-9 and not open_start) or (hi > end + 1e-9 and not open_end):
                continue
            lo, hi = max(lo, start), min(hi, end)
            shapes.append(box(near, lo, far, hi) if a["run"] == "y" else box(lo, near, hi, far))
        if not shapes:
            raise DetailError(f"{key}: no member lies within the layer")
        return unary_union(shapes)

    def part_shape(self, part: dict) -> tuple[BaseGeometry, float | None]:
        key, kind = part["key"], part["kind"]
        path = [(self.value(p["x"]), self.value(p["y"])) for p in part.get("path") or []]
        if kind == "block":
            if path or "thickness" in part or any(edge not in part for edge in EDGES):
                raise DetailError(f"{key}: a block needs the four edges and no path or thickness")
            return self.rectangle(key), None
        if any(edge in part for edge in EDGES):
            raise DetailError(f"{key}: {kind} uses path, not edges")
        if kind == "polygon":
            shape = Polygon(path) if len(path) >= 3 else Polygon()
            if "thickness" in part or not shape.is_valid or shape.area <= 0:
                raise DetailError(f"{key}: a polygon needs a path of three or more points that does not cross itself")
            return shape, None
        if "thickness" not in part or len(path) < 2 or (kind == "fixing" and len(path) != 2):
            raise DetailError(f"{key}: {kind} needs thickness and a path of {'two' if kind == 'fixing' else 'two or more'} points")
        thickness = self.value(part["thickness"])
        if thickness <= 0:
            raise DetailError(f"{key}: thickness must be positive")
        return LineString(path).buffer(thickness / 2, cap_style="flat", join_style="mitre"), thickness


def resolve(record: dict, values: dict[str, float] | None = None) -> Solved:
    r = Resolver(record, values)
    view = {edge: r.reference(f"view.{edge}") for edge in EDGES}
    if view["left"] >= view["right"] or view["bottom"] >= view["top"]:
        raise DetailError("view is empty")
    items: dict[str, Item] = {}
    for a in record["assemblies"]:
        for layer in a["layers"]:
            key = f"{a['key']}.{layer['key']}"
            items[key] = Item(key, layer.get("name") or {}, layer["material"], "layer", r.rectangle(key),
                              r.value(layer["thickness"]), a.get("cuts") or [])
            if "members" in layer:
                shape = r.member_shape(a, layer)
                members = layer["members"]
                items[key].shape = items[key].shape.difference(shape)
                if items[key].shape.is_empty:
                    raise DetailError(f"{key}: members leave no room for the infill")
                items[f"{key}.members"] = Item(f"{key}.members", members.get("name") or {}, members["material"], "members",
                                               shape, r.value(members["width"]), a.get("cuts") or [])
    for part in record.get("parts") or []:
        shape, thickness = r.part_shape(part)
        items[part["key"]] = Item(part["key"], part["name"], part["material"], part["kind"], shape, thickness, part.get("cuts") or [])
    for item in items.values():
        for target in item.cuts:
            if target == item.key or (target not in items and target not in r.assemblies):
                raise DetailError(f"{item.key}: cuts unknown item '{target}'")
            for key, other in items.items():
                if other is not item and (key == target or key.startswith(target + ".")):
                    other.shape = other.shape.difference(item.shape)
                    if other.shape.is_empty:
                        raise DetailError(f"{item.key}: removes '{key}' completely")
    solid = [i for i in items.values() if i.kind in ("layer", "members", "block", "polygon")]
    overlaps = [
        f"{a.key} and {b.key} overlap; move an edge or add cuts"
        for n, a in enumerate(solid) for b in solid[n + 1:]
        if a.shape.intersection(b.shape).area > MIN_OVERLAP
    ]
    dimensions = [(d, r.value(d["from"]), r.value(d["to"])) for d in record.get("dimensions") or []]
    return Solved(record, items, dimensions, overlaps, r.parameters, view)


def check(record: dict, values: dict[str, float] | None = None) -> list[str]:
    """Return one message per broken rule; empty when the detail can be drawn."""
    try:
        solved = resolve(record, values)
    except DetailError as error:
        return [f"{record['id']}: {error}"]
    errors = list(solved.overlaps)
    for key, parameter in (record.get("parameters") or {}).items():
        value = solved.parameters[key]
        if not parameter.get("min", value) <= value <= parameter.get("max", value):
            errors.append(f"parameter {key} = {value} is outside {parameter.get('min')} to {parameter.get('max')}")
    for entry in record["functions"]:
        path = entry["path"]
        unknown = [key for key in path if key not in solved.items]
        if unknown:
            errors.append(f"{entry['function']}: unknown item {', '.join(unknown)}")
            continue
        errors += [f"{entry['function']}: {key} is air" for key in path if solved.items[key].material == "air"]
        for a, b in zip(path, path[1:]):
            gap = solved.items[a].shape.distance(solved.items[b].shape)
            if gap > TOLERANCE:
                errors.append(f"{entry['function']}: gap of {gap * 1000:.1f} mm between {a} and {b}")
    for d, start, end in solved.dimensions:
        length = abs(end - start)
        label = (d.get("name") or {}).get("en") or f"{d['from']} to {d['to']}"
        if "min" in d and length < d["min"] - 1e-9:
            errors.append(f"dimension {label}: {length:.3f} m is below the minimum {d['min']} m")
        if "max" in d and length > d["max"] + 1e-9:
            errors.append(f"dimension {label}: {length:.3f} m is above the maximum {d['max']} m")
    return [f"{record['id']}: {message}" for message in errors]


def classified_items(record: dict) -> dict[str, str | None]:
    """Product class notation per item key, None where it is missing. Air needs none."""
    items: dict[str, str | None] = {}
    for a in record["assemblies"]:
        for layer in a["layers"]:
            key = f"{a['key']}.{layer['key']}"
            if layer["material"] != "air":
                items[key] = layer.get("product_class")
            if "members" in layer:
                items[f"{key}.members"] = layer["members"].get("product_class")
    for part in record.get("parts") or []:
        if part["material"] != "air":
            items[part["key"]] = part.get("product_class")
    return items


def product_class_gaps(record: dict) -> list[str]:
    """Keys of items without a product class."""
    return [key for key, notation in classified_items(record).items() if notation is None]


def product_class_errors(record: dict, known: dict[str, bool] | None = None) -> list[str]:
    """Rules for product classes. known maps notations of the data contract to True when deprecated."""
    errors = []
    if record.get("status") == "active":
        errors += [f"{key} has no product_class, required for status active" for key in product_class_gaps(record)]
    for key, notation in classified_items(record).items():
        if known is not None and notation is not None:
            if notation not in known:
                errors.append(f"{key}: product class {notation} is not in the data contract")
            elif known[notation]:
                errors.append(f"{key}: product class {notation} is deprecated in the data contract")
    return [f"{record['id']}: {message}" for message in errors]


def load_product_classes(contract: Path) -> dict[str, bool]:
    """Product class notations in a checkout of the data contract, True when deprecated."""
    from rdflib import Graph
    from rdflib.namespace import OWL, SKOS

    known: dict[str, bool] = {}
    for path in sorted((contract / "classification").glob("abstract-*-product-classification/*.skos.ttl")):
        graph = Graph().parse(path, format="turtle")
        for concept, notation in graph.subject_objects(SKOS.notation):
            known[str(notation)] = any(value.toPython() is True for value in graph.objects(concept, OWL.deprecated))
    return known
