"""Validate a pragmaticBIM-reference checkout against the Elementplan schema.

Usage: python scripts/validate_reference.py PATH/TO/pragmaticBIM-reference [collection ...]

Assembles an ElementplanDataset from the reference folders and validates it
with the JSON Schema generated from schema/elementplan.linkml.yaml (closed
classes, so unknown fields are reported). Components are also checked for
lengths that name a parameter the component does not define. Collections
default to the ones this schema models field by field: room_types,
usage_scenarios, components, product_sheets. Container room types (unit types)
must list exactly one use. The schema requires uses on containers; the
generated JSON Schema cannot cap it at one, so more than one use is checked
here.

construction_method_errors checks each method's states and steps: every
state a step names is declared, every required state is external or produced
by an earlier step, every non-external state is produced, step and state ids
are unique, and met requirements, elements and products resolve when their
collections are loaded.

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
    "construction_methods": "construction_methods",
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


def construction_method_errors(dataset: dict) -> list[str]:
    errors: list[str] = []
    element_ids = {r["id"] for r in dataset.get("elements") or []}
    product_ids = {r["id"] for r in dataset.get("product_sheets") or []}
    requirement_ids = {r["id"] for r in dataset.get("requirements") or []}
    for method in dataset.get("construction_methods") or []:
        mid = method.get("id", "?")
        states = method.get("states") or []
        state_ids = [s["id"] for s in states]
        external = {s["id"] for s in states if s.get("external")}
        for dup in {i for i in state_ids if state_ids.count(i) > 1}:
            errors.append(f"{mid}: state {dup} declared twice")
        step_ids = [s.get("id") for s in method.get("steps") or []]
        for dup in {i for i in step_ids if step_ids.count(i) > 1}:
            errors.append(f"{mid}: step {dup} declared twice")
        if element_ids and method.get("result_element") not in element_ids:
            errors.append(f"{mid}: unknown result_element {method.get('result_element')}")
        for product in method.get("products") or []:
            if product_ids and product not in product_ids:
                errors.append(f"{mid}: unknown product {product}")
        produced: set[str] = set()
        for step in method.get("steps") or []:
            sid = f"{mid}#{step.get('id')}"
            for state in step.get("required_states") or []:
                if state not in state_ids:
                    errors.append(f"{sid}: requires undeclared state {state}")
                elif state not in external and state not in produced:
                    errors.append(f"{sid}: requires {state} before any step produces it")
            for state in step.get("produced_states") or []:
                if state not in state_ids:
                    errors.append(f"{sid}: produces undeclared state {state}")
                elif state in external:
                    errors.append(f"{sid}: produces external state {state}")
                produced.add(state)
            for part in step.get("added_parts") or []:
                if element_ids and part.get("element") not in element_ids:
                    errors.append(f"{sid}: unknown element {part.get('element')}")
                if part.get("product") and product_ids and part["product"] not in product_ids:
                    errors.append(f"{sid}: unknown product {part['product']}")
            for requirement in step.get("met_requirements") or []:
                if requirement_ids and requirement not in requirement_ids:
                    errors.append(f"{sid}: unknown requirement {requirement}")
        for state in set(state_ids) - external - produced:
            errors.append(f"{mid}: state {state} is never produced")
    return errors


def main(argv: list[str]) -> int:
    if not argv:
        print(__doc__)
        return 2
    reference = Path(argv[0])
    collections = tuple(argv[1:]) or DEFAULT
    # Requirements resolve against uses / elements / room_types / regulations / workflows when present.
    needed = set(collections)
    if "requirements" in needed:
        needed.update(("uses", "elements", "room_types", "regulations", "workflows"))
    if "construction_methods" in needed:
        needed.update(("elements", "product_sheets", "requirements"))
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
    extra = container_use_errors(dataset.get("room_types", []))
    for message in extra:
        print(f"room_types: {message}")
    if "requirements" in collections:
        for message in requirement_reference_errors(dataset):
            print(f"requirements: {message}")
            extra.append(message)
    if "construction_methods" in collections:
        for message in construction_method_errors(dataset):
            print(f"construction_methods: {message}")
            extra.append(message)
    print()
    for slot in collections:
        print(f"{slot}: {len(dataset.get(slot, []))} records")
    total = len(errors) + len(extra)
    print(f"{total} error(s)")
    return 1 if total else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
