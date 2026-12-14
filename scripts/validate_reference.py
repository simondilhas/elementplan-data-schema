"""Validate a pragmaticBIM-reference checkout against the Elementplan schema.

Usage: python scripts/validate_reference.py PATH/TO/pragmaticBIM-reference [collection ...] [--contract PATH]

With --contract, a checkout of the pragmatic BIM data contract, the product
classes of construction details must exist there and not be deprecated. Items
without a product class are listed; they are errors only for status active.

Assembles an ElementplanDataset from the reference folders and validates it
with the JSON Schema generated from schema/elementplan.linkml.yaml (closed
classes, so unknown fields are reported). Components are also checked for
lengths that name a parameter the component does not define, and
construction details for geometry that cannot be drawn. Collections
default to the ones this schema models field by field: room_types,
usage_scenarios, components, product_sheets. Container room types (unit types)
must list exactly one use. The schema requires uses on containers; the
generated JSON Schema cannot cap it at one, so more than one use is checked
here.

goal_level_errors checks the levels a project picked: one per goal unless the
goal allows_multiple, and an exclusive level never together with another.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import jsonschema
import yaml
from linkml.generators.jsonschemagen import JsonSchemaGenerator

from component_checks import parameter_reference_errors
from detail_solver import check as detail_errors
from detail_solver import load_product_classes, product_class_errors, product_class_gaps

ROOT = Path(__file__).resolve().parents[1]
SCHEMA = ROOT / "schema" / "elementplan.linkml.yaml"
FOLDERS = {
    "project_goals": "project_goals",
    "uses": "uses",
    "room_types": "room_types",
    "usage_scenarios": "usage_scenarios",
    "components": "components",
    "elements": "elements",
    "product_sheets": "products",
    "requirements": "requirements",
    "regulations": "regulations",
    "workflows": "workflows",
    "construction_methods": "construction-methods",
    "construction_details": "construction-details",
}
DEFAULT = ("room_types", "usage_scenarios", "components", "product_sheets")


def load_dataset(reference: Path, collections: tuple[str, ...]) -> dict:
    dataset: dict[str, list] = {}
    for slot in collections:
        folder = reference / FOLDERS[slot]
        dataset[slot] = [
            yaml.safe_load(path.read_text(encoding="utf-8"))
            for path in sorted(folder.glob("*.yaml"))
            if not path.name.startswith("_")  # generated indexes and config, not records
        ]
    return dataset


def container_use_errors(room_types: list[dict]) -> list[str]:
    return [
        f"{record.get('id')}: a container (unit type) must list exactly one use, found {len(record['uses'])}"
        for record in room_types
        if record.get("room_type_kind") == "container" and len(record.get("uses") or []) > 1
    ]


def goal_level_errors(project_goals: list[dict], picked_levels: list[str]) -> list[str]:
    errors = []
    for goal in project_goals:
        picked = [level for level in goal.get("levels") or [] if level["id"] in picked_levels]
        if len(picked) < 2:
            continue
        if not goal.get("allows_multiple"):
            errors.append(f"{goal['id']}: allows one level, found {len(picked)}")
        for level in picked:
            if level.get("exclusive"):
                errors.append(f"{goal['id']}: {level['id']} is exclusive and cannot be combined with other levels")
    return errors


def requirement_reference_errors(dataset: dict) -> list[str]:
    """Resolve uses, subjects, adjacent room types, regulations and workflows on requirements."""
    errors: list[str] = []
    use_ids = {r["id"] for r in dataset.get("uses") or []}
    element_ids = {r["id"] for r in dataset.get("elements") or []}
    room_type_ids = {r["id"] for r in dataset.get("room_types") or []}
    regulation_ids = {r["id"] for r in dataset.get("regulations") or []}
    workflow_ids = {r["id"] for r in dataset.get("workflows") or []}
    for requirement in dataset.get("requirements") or []:
        rid = requirement.get("id", "?")
        for use in requirement.get("uses") or []:
            if use_ids and use not in use_ids:
                errors.append(f"{rid}: unknown use {use}")
        subject = requirement.get("subject") or {}
        for element in subject.get("elements") or []:
            if element_ids and element not in element_ids:
                errors.append(f"{rid}: unknown subject element {element}")
        for rt in subject.get("room_types") or []:
            if room_type_ids and rt not in room_type_ids:
                errors.append(f"{rid}: unknown subject room_type {rt}")
        when = requirement.get("when") or {}
        for rt in when.get("adjacent_room_types") or []:
            if room_type_ids and rt not in room_type_ids:
                errors.append(f"{rid}: unknown adjacent_room_type {rt}")
        regulation = (requirement.get("source") or {}).get("regulation")
        if regulation and regulation_ids and regulation not in regulation_ids:
            errors.append(f"{rid}: unknown regulation {regulation}")
        for wf in requirement.get("needed_for_workflows") or []:
            if workflow_ids and wf not in workflow_ids:
                errors.append(f"{rid}: unknown workflow {wf}")
        checkable = any(requirement.get(key) for key in ("target", "cases", "pattern", "shacl"))
        if requirement.get("requirement_status") == "checkable" and not checkable:
            errors.append(f"{rid}: checkable needs target, cases, pattern or shacl")
    return errors


def main(argv: list[str]) -> int:
    if not argv:
        print(__doc__)
        return 2
    product_classes = None
    if "--contract" in argv:
        at = argv.index("--contract")
        if at + 1 == len(argv):
            print("--contract needs a path")
            return 2
        product_classes = load_product_classes(Path(argv[at + 1]))
        if not product_classes:
            print(f"no product classes found in {argv[at + 1]}")
            return 2
        argv = argv[:at] + argv[at + 2 :]
    reference = Path(argv[0])
    collections = tuple(argv[1:]) or DEFAULT
    # Requirements resolve against uses / elements / room_types / regulations / workflows when present.
    needed = set(collections)
    if "requirements" in needed:
        needed.update(("uses", "elements", "room_types", "regulations", "workflows"))
    schema = json.loads(JsonSchemaGenerator(str(SCHEMA), not_closed=False, top_class="ElementplanDataset").serialize())
    validator = jsonschema.validators.validator_for(schema)(schema)
    dataset = load_dataset(reference, tuple(sorted(needed)))
    # Validate only the collections the caller asked for.
    validate_dataset = {slot: dataset[slot] for slot in collections if slot in dataset}
    errors = list(validator.iter_errors(validate_dataset))
    for error in errors:
        where = "/".join(str(p) for p in list(error.absolute_path)[:2])
        print(f"{where}: {error.message[:200]}")
    for component in dataset.get("components") or []:
        for message in parameter_reference_errors(component):
            errors.append(message)
            print(message)
    if not errors:  # the solver expects records that match the schema
        for detail in dataset.get("construction_details") or []:
            for message in detail_errors(detail) + product_class_errors(detail, product_classes):
                errors.append(message)
                print(message)
            gaps = product_class_gaps(detail)
            if gaps and detail.get("status") != "active":
                print(f"{detail['id']}: {len(gaps)} item(s) without product class: {', '.join(gaps)}")
    extra = container_use_errors(dataset.get("room_types", []))
    for message in extra:
        print(f"room_types: {message}")
    if "requirements" in collections:
        for message in requirement_reference_errors(dataset):
            print(f"requirements: {message}")
            extra.append(message)
    print()
    for slot in collections:
        print(f"{slot}: {len(dataset.get(slot, []))} records")
    total = len(errors) + len(extra)
    print(f"{total} error(s)")
    return 1 if total else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
