#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

python - <<'PY'
from pathlib import Path

import yaml

schema_files = sorted(Path("schema").rglob("*.yaml"))

if not schema_files:
    raise SystemExit("No schema YAML files found under schema/.")

for path in schema_files:
    with path.open("r", encoding="utf-8") as handle:
        yaml.safe_load(handle)
    print(f"YAML OK: {path}")

schema_path = Path("schema/elementplan.linkml.yaml")
with schema_path.open("r", encoding="utf-8") as handle:
    schema = yaml.safe_load(handle)

attribute_slots = schema["classes"]["Attribute"]["slots"]
if "unit" not in attribute_slots:
    raise SystemExit("Attribute class is missing the unit slot.")

unit_slot = schema["slots"].get("unit")
if unit_slot.get("range") != "string":
    raise SystemExit("unit slot must have range: string")

print("Schema contract OK: Attribute.unit (string)")

attribute_name_usage = schema["classes"]["Attribute"].get("slot_usage", {}).get("name", {})
if attribute_name_usage.get("range") != "string" or not attribute_name_usage.get("required"):
    raise SystemExit("Attribute.name must be a required string (IFC property name).")
if "link_uid" not in attribute_slots:
    raise SystemExit("Attribute class is missing the link_uid slot.")
regex_slot = schema["slots"].get("regex")
regex_any_of = {item.get("range") for item in (regex_slot or {}).get("any_of") or []}
if regex_any_of != {"string", "LocalizedText"}:
    raise SystemExit("regex slot must accept string or LocalizedText.")

print("Schema contract OK: Attribute.name (string), link_uid, regex")

if "ProjectGoal" not in schema["classes"]:
    raise SystemExit("ProjectGoal class is missing.")

dataset_slots = schema["classes"]["ElementplanDataset"]["slots"]
if "project_goals" not in dataset_slots:
    raise SystemExit("ElementplanDataset is missing the project_goals slot.")
if dataset_slots.index("project_goals") >= dataset_slots.index("workflows"):
    raise SystemExit("project_goals must appear before workflows on ElementplanDataset.")

if "documents" not in dataset_slots:
    raise SystemExit("ElementplanDataset is missing the documents slot.")
if dataset_slots.index("models") >= dataset_slots.index("documents"):
    raise SystemExit("models must appear before documents on ElementplanDataset.")

workflow_slots = schema["classes"]["Workflow"]["slots"]
if "needed_for_project_goals" in workflow_slots:
    raise SystemExit("Workflow must not include needed_for_project_goals.")
if "needed_for_project_goals" in schema["slots"]:
    raise SystemExit("needed_for_project_goals slot must be removed.")

print("Schema contract OK: Workflow without needed_for_project_goals")

jurisdiction_slot = schema["slots"].get("jurisdiction")
if not jurisdiction_slot:
    raise SystemExit("jurisdiction slot is missing.")
if jurisdiction_slot.get("range") != "string":
    raise SystemExit("jurisdiction slot must have range: string")
if jurisdiction_slot.get("pattern") != "^(general|[a-z]{2}(-[a-z0-9]{1,3})?)$":
    raise SystemExit("jurisdiction slot must use the ISO 3166 pattern.")
if not jurisdiction_slot.get("multivalued"):
    raise SystemExit("jurisdiction slot must be multivalued.")
for slot_name in ("edition", "valid_from", "valid_until"):
    if slot_name not in schema["slots"]:
        raise SystemExit(f"{slot_name} slot is missing.")

for class_name in (
    "Workflow", "Attribute", "Model", "Document", "UsageScenario",
    "ProjectGoalLevel", "RoomTypeConfiguration", "Component", "ValueSet",
):
    class_def = schema["classes"][class_name]
    class_slots = class_def.get("slots") or []
    if "jurisdiction" not in class_slots:
        raise SystemExit(f"{class_name} class is missing the jurisdiction slot.")
for class_name in ("RoomTypeConfiguration", "Component", "ValueSet"):
    class_slots = schema["classes"][class_name]["slots"]
    for slot_name in ("edition", "valid_from", "valid_until"):
        if slot_name not in class_slots:
            raise SystemExit(f"{class_name} is missing {slot_name}.")
if "SolutionParameterSet" not in schema["classes"]:
    raise SystemExit("SolutionParameterSet class is missing.")
param_attr = schema["classes"]["SolutionOption"]["attributes"]["parameters"]
if param_attr.get("range") != "SolutionParameterSet":
    raise SystemExit("SolutionOption.parameters must be SolutionParameterSet list.")

print("Schema contract OK: jurisdiction pattern, editions, parameter sets")

if "ServiceKindEnum" not in schema.get("enums", {}):
    raise SystemExit("ServiceKindEnum is missing.")
service_kind_values = set(schema["enums"]["ServiceKindEnum"].get("permissible_values", {}))
if service_kind_values != {"basic", "special"}:
    raise SystemExit("ServiceKindEnum must permit basic and special.")

if "service_kind" not in workflow_slots:
    raise SystemExit("Workflow class is missing the service_kind slot.")

service_kind_slot = schema["slots"].get("service_kind")
if not service_kind_slot or service_kind_slot.get("range") != "ServiceKindEnum":
    raise SystemExit("service_kind slot must have range: ServiceKindEnum")
if service_kind_slot.get("required"):
    raise SystemExit("service_kind must be optional so unclassified workflows stay valid.")

print("Schema contract OK: Workflow.service_kind")

project_goals_slot = schema["slots"].get("project_goals")
if (
    not project_goals_slot
    or project_goals_slot.get("range") != "ProjectGoal"
    or not project_goals_slot.get("multivalued")
    or not project_goals_slot.get("inlined_as_list")
):
    raise SystemExit(
        "project_goals slot must be multivalued ProjectGoal with inlined_as_list: true"
    )

print("Schema contract OK: ProjectGoal above Workflow")

if "ProjectGoalLevel" not in schema["classes"]:
    raise SystemExit("ProjectGoalLevel class is missing.")

project_goal_slots = schema["classes"]["ProjectGoal"]["slots"]
if "levels" not in project_goal_slots:
    raise SystemExit("ProjectGoal class is missing the levels slot.")

level_slots = schema["classes"]["ProjectGoalLevel"]["slots"]
if "activated_workflows" not in level_slots:
    raise SystemExit("ProjectGoalLevel class is missing the activated_workflows slot.")

levels_slot = schema["slots"].get("levels")
if (
    not levels_slot
    or levels_slot.get("range") != "ProjectGoalLevel"
    or not levels_slot.get("multivalued")
    or not levels_slot.get("inlined_as_list")
):
    raise SystemExit(
        "levels slot must be multivalued ProjectGoalLevel with inlined_as_list: true"
    )

activated_workflows_slot = schema["slots"].get("activated_workflows")
if (
    not activated_workflows_slot
    or activated_workflows_slot.get("range") != "Workflow"
    or not activated_workflows_slot.get("multivalued")
    or activated_workflows_slot.get("inlined") is not False
):
    raise SystemExit(
        "activated_workflows slot must be multivalued Workflow with inlined: false"
    )
activated_desc = activated_workflows_slot.get("description") or ""
if "Complete set of workflows activated when this goal level is selected" not in activated_desc:
    raise SystemExit(
        "activated_workflows description must state the complete set, not a delta"
    )
if "delta" in activated_desc.lower() or "union" in activated_desc.lower():
    raise SystemExit("activated_workflows description must not use delta/union language")

print("Schema contract OK: ProjectGoalLevel.activated_workflows")

if "RoomType" not in schema["classes"]:
    raise SystemExit("RoomType class is missing.")
if "UsageScenario" not in schema["classes"]:
    raise SystemExit("UsageScenario class is missing.")

room_type_slots = schema["classes"]["RoomType"]["slots"]
for slot_name in (
    "id",
    "code",
    "sort_order",
    "name",
    "definition",
    "status",
    "configurations",
):
    if slot_name not in room_type_slots:
        raise SystemExit(f"RoomType class is missing the {slot_name} slot.")
for legacy_slot in ("attribute_presets", "restrictions"):
    if legacy_slot in room_type_slots:
        raise SystemExit(
            f"RoomType must not include {legacy_slot}; presets belong on RoomTypeConfiguration and minimum sizes on spatial Requirements."
        )

if "RoomTypeConfiguration" not in schema["classes"]:
    raise SystemExit("RoomTypeConfiguration class is missing.")
configuration_slots = schema["classes"]["RoomTypeConfiguration"]["slots"]
for slot_name in (
    "id",
    "sort_order",
    "name",
    "description",
    "project_goal_levels",
    "attribute_presets",
    "status",
):
    if slot_name not in configuration_slots:
        raise SystemExit(
            f"RoomTypeConfiguration class is missing the {slot_name} slot."
        )
project_goal_levels_slot = schema["slots"].get("project_goal_levels")
if (
    not project_goal_levels_slot
    or project_goal_levels_slot.get("range") != "ProjectGoalLevel"
    or not project_goal_levels_slot.get("multivalued")
    or project_goal_levels_slot.get("inlined") is not False
    or project_goal_levels_slot.get("required")
):
    raise SystemExit(
        "project_goal_levels slot must be an optional multivalued ProjectGoalLevel reference (inlined: false)."
    )
configuration_slot_usage = schema["classes"]["RoomTypeConfiguration"].get("slot_usage", {})
if configuration_slot_usage.get("project_goal_levels", {}).get("required"):
    raise SystemExit("RoomTypeConfiguration.project_goal_levels must stay optional.")
configurations_usage = schema["classes"]["RoomType"].get("slot_usage", {}).get(
    "configurations", {}
)
if (
    not configurations_usage.get("required")
    or configurations_usage.get("minimum_cardinality") != 1
):
    raise SystemExit(
        "RoomType.configurations must be required with minimum_cardinality: 1."
    )
if not schema["classes"]["RoomTypeConfiguration"].get("slot_usage", {}).get(
    "attribute_presets", {}
).get("required"):
    raise SystemExit(
        "RoomTypeConfiguration.attribute_presets must be required, including as an empty list."
    )
configurations_slot = schema["slots"].get("configurations")
if (
    not configurations_slot
    or configurations_slot.get("range") != "RoomTypeConfiguration"
    or not configurations_slot.get("multivalued")
    or not configurations_slot.get("inlined_as_list")
):
    raise SystemExit(
        "configurations slot must be multivalued RoomTypeConfiguration with inlined_as_list: true"
    )

if "RoomTypeRestriction" in schema["classes"]:
    raise SystemExit(
        "RoomTypeRestriction must not exist; minimum sizes are spatial Requirements."
    )
if "SizeRestriction" in schema["classes"]:
    raise SystemExit(
        "SizeRestriction must not exist; OptionSize.requirements links spatial Requirements."
    )
for gone_slot in ("restrictions", "size_restrictions"):
    if gone_slot in schema["slots"]:
        raise SystemExit(f"Shared slot {gone_slot} must be removed.")
if "PlacementRule" in schema["classes"]:
    raise SystemExit("PlacementRule must not exist; placement lives on Requirement.target.")
for slot_name in ("min_area", "min_height", "min_length", "min_width"):
    measure = schema["slots"].get(slot_name)
    if not measure or measure.get("range") != "float" or measure.get("required"):
        raise SystemExit(f"{slot_name} slot must be an optional float.")

if "AttributePreset" not in schema["classes"]:
    raise SystemExit("AttributePreset class is missing.")
preset_slots = schema["classes"]["AttributePreset"]["slots"]
for slot_name in ("element", "name", "pset", "value"):
    if slot_name not in preset_slots:
        raise SystemExit(f"AttributePreset class is missing the {slot_name} slot.")
preset_name = schema["classes"]["AttributePreset"].get("slot_usage", {}).get("name", {})
if preset_name.get("range") != "string" or not preset_name.get("required"):
    raise SystemExit("AttributePreset.name must be a required string (IFC property name).")
if not schema["classes"]["AttributePreset"].get("slot_usage", {}).get("element", {}).get("required"):
    raise SystemExit("AttributePreset.element must be required.")
element_ref_slot = schema["slots"].get("element") or {}
if element_ref_slot.get("range") != "string" or element_ref_slot.get("inlined"):
    raise SystemExit("AttributePreset.element must be an opaque external string id.")

attribute_presets_slot = schema["slots"].get("attribute_presets")
if (
    not attribute_presets_slot
    or attribute_presets_slot.get("range") != "AttributePreset"
    or not attribute_presets_slot.get("multivalued")
    or not attribute_presets_slot.get("inlined_as_list")
):
    raise SystemExit(
        "attribute_presets slot must be multivalued AttributePreset with inlined_as_list: true"
    )
value_slot = schema["slots"].get("value")
value_any_of = {item.get("range") for item in (value_slot or {}).get("any_of") or []}
if value_any_of != {"string", "boolean", "integer", "float", "LocalizedText"}:
    raise SystemExit(
        "value slot must accept string, boolean, integer, float, or LocalizedText."
    )

def require_class_slots(class_name, slot_names):
    if class_name not in schema["classes"]:
        raise SystemExit(f"{class_name} class is missing.")
    class_slots = schema["classes"][class_name]["slots"]
    for slot_name in slot_names:
        if slot_name not in class_slots:
            raise SystemExit(f"{class_name} class is missing the {slot_name} slot.")


def require_required(class_name, slot_name):
    usage = schema["classes"][class_name].get("slot_usage", {}).get(slot_name, {})
    if not usage.get("required"):
        raise SystemExit(f"{class_name}.{slot_name} must be required.")


def require_reference(slot_name, range_name, multivalued):
    slot = schema["slots"].get(slot_name)
    if (
        not slot
        or slot.get("range") != range_name
        or bool(slot.get("multivalued")) != multivalued
        or slot.get("inlined") is not False
    ):
        kind = "multivalued" if multivalued else "single"
        raise SystemExit(
            f"{slot_name} slot must be a {kind} {range_name} reference with inlined: false"
        )


def require_inlined_list(slot_name, range_name):
    slot = schema["slots"].get(slot_name)
    if (
        not slot
        or slot.get("range") != range_name
        or not slot.get("multivalued")
        or not slot.get("inlined_as_list")
    ):
        raise SystemExit(
            f"{slot_name} slot must be multivalued {range_name} with inlined_as_list: true"
        )


for removed in (
    "ScenarioJob",
    "ScopeLevel",
    "Activity",
    "ScenarioSolution",
    "SolutionSize",
    "UnitVariant",
    "UnitRoom",
    "UnitType",
    "ScenarioTopic",
):
    if removed in schema["classes"]:
        raise SystemExit(f"{removed} class must not exist.")
for removed in (
    "jobs",
    "solutions",
    "activities",
    "scope_levels",
    "scope_level",
    "parent_scope_level",
    "always_included",
    "counted_room_types",
    "scenario_group",
    "variants",
    "unit_variants",
    "unit_rooms",
    "count",
    "topic",
    "unit_types",
    "unit_type",
    "parent_unit_type",
    "parent_topic",
    "scenario_topics",
    "required_room_types",
    "required_unit_types",
):
    if removed in schema["slots"]:
        raise SystemExit(f"{removed} slot must not exist.")

require_class_slots(
    "RoomType",
    (
        "id",
        "code",
        "sort_order",
        "name",
        "definition",
        "room_type_kind",
        "default_scope",
        "activity",
        "room_name",
        "uses",
        "extends",
        "contains",
        "legacy_ids",
        "status",
        "configurations",
    ),
)
require_required("RoomType", "room_type_kind")
room_kind_values = set(
    schema["enums"].get("RoomTypeKindEnum", {}).get("permissible_values", {})
)
if room_kind_values != {"room", "container"}:
    raise SystemExit("RoomTypeKindEnum must permit room and container.")
require_reference("extends", "RoomType", False)
require_inlined_list("contains", "RoomTypeComponent")
require_class_slots("RoomTypeComponent", ("room_type",))
require_required("RoomTypeComponent", "room_type")
legacy_ids_slot = schema["slots"].get("legacy_ids") or {}
if legacy_ids_slot.get("range") != "string" or not legacy_ids_slot.get("multivalued"):
    raise SystemExit("legacy_ids must be a multivalued string slot.")

require_class_slots(
    "UsageScenario",
    (
        "id",
        "code",
        "sort_order",
        "name",
        "description",
        "scope",
        "uses",
        "use",
        "tags",
        "status",
        "jurisdiction",
        "allows_multiple",
        "options",
    ),
)
usage_scenario_slots = schema["classes"]["UsageScenario"]["slots"]
for slot_name in (
    "topic",
    "required_room_types",
    "required_unit_types",
    "room_relationships",
):
    if slot_name in usage_scenario_slots:
        raise SystemExit(f"UsageScenario must not include {slot_name}; it lives on ScenarioOption.")
tags_slot = schema["slots"].get("tags") or {}
if tags_slot.get("range") != "string" or not tags_slot.get("multivalued"):
    raise SystemExit("tags slot must be a multivalued string.")
allows_multiple_slot = schema["slots"].get("allows_multiple")
if not allows_multiple_slot or allows_multiple_slot.get("range") != "boolean":
    raise SystemExit("allows_multiple slot must be a boolean.")

enums = schema.get("enums", {})
if set(enums.get("ScopeLevel", {}).get("permissible_values", {})) != {"project", "use", "unit"}:
    raise SystemExit("ScopeLevel must permit project, use, and unit.")
scope_slot = schema["slots"].get("scope") or {}
if scope_slot.get("range") != "ScopeLevel" or scope_slot.get("multivalued"):
    raise SystemExit("scope slot must be a single ScopeLevel.")
require_required("UsageScenario", "scope")
require_reference("uses", "Use", multivalued=True)
require_reference("use", "Use", multivalued=False)
if not schema["slots"]["use"].get("deprecated"):
    raise SystemExit("use slot must be marked deprecated in favour of uses.")
require_class_slots("Use", ("id", "code", "sort_order", "name", "definition", "status"))
dataset_uses = schema["classes"]["ElementplanDataset"].get("slot_usage", {}).get("uses", {})
if not dataset_uses.get("inlined_as_list"):
    raise SystemExit("ElementplanDataset.uses must be an inlined list of Use records.")

default_scope_values = enums.get("DefaultScopeEnum", {}).get("permissible_values", {})
if set(default_scope_values) != {"site", "building", "unit", "dwelling"}:
    raise SystemExit("DefaultScopeEnum must permit site, building, unit, and dwelling.")
if not (default_scope_values["dwelling"] or {}).get("deprecated"):
    raise SystemExit("DefaultScopeEnum.dwelling must be marked deprecated.")
if (schema["slots"].get("default_scope") or {}).get("range") != "DefaultScopeEnum":
    raise SystemExit("default_scope slot must have range: DefaultScopeEnum")
if (schema["slots"].get("activity") or {}).get("range") != "string":
    raise SystemExit("activity slot must be a string.")

container_rules = [
    rule
    for rule in schema["classes"]["RoomType"].get("rules") or []
    if rule.get("preconditions", {}).get("slot_conditions", {}).get("room_type_kind", {}).get("equals_string") == "container"
]
container_uses = (
    container_rules[0].get("postconditions", {}).get("slot_conditions", {}).get("uses", {})
    if len(container_rules) == 1
    else {}
)
if not container_uses.get("required") or container_uses.get("exact_cardinality") != 1:
    raise SystemExit("RoomType must have a rule requiring exactly one use on containers.")

print("Schema contract OK: UsageScenario.scope/uses and RoomType.default_scope/uses")

require_class_slots(
    "ScenarioOption",
    (
        "id",
        "sort_order",
        "name",
        "description",
        "project_goal_levels",
        "target",
        "sizes",
        "adds",
        "room_relationships",
    ),
)
require_class_slots("ScenarioOption", ("exclusive", "excludes"))
if schema["classes"]["ScenarioOption"].get("slot_usage", {}).get("project_goal_levels", {}).get("required"):
    raise SystemExit("ScenarioOption.project_goal_levels must stay optional.")
target_usage = schema["classes"]["ScenarioOption"].get("slot_usage", {}).get("target", {})
if target_usage.get("range") != "RoomType" or target_usage.get("inlined") is not False:
    raise SystemExit("ScenarioOption.target must be a RoomType reference.")
exclusive_slot = schema["slots"].get("exclusive")
if not exclusive_slot or exclusive_slot.get("range") != "boolean":
    raise SystemExit("exclusive slot must be a boolean.")
excludes_slot = schema["slots"].get("excludes") or {}
excludes_ranges = {item.get("range") for item in excludes_slot.get("any_of") or []}
if (
    excludes_ranges != {"ScenarioOption", "SolutionOption", "RoomType"}
    or not excludes_slot.get("multivalued")
    or excludes_slot.get("inlined") is not False
):
    raise SystemExit(
        "excludes slot must be multivalued, inlined: false, any_of ScenarioOption / SolutionOption / RoomType."
    )

require_class_slots("ProjectGoal", ("is_boundary_condition",))
boundary_slot = schema["slots"].get("is_boundary_condition")
if not boundary_slot or boundary_slot.get("range") != "boolean":
    raise SystemExit("is_boundary_condition slot must be a boolean.")
require_class_slots("ProjectGoalLevel", ("activated_room_types",))
require_reference("activated_room_types", "RoomType", True)
if schema["classes"]["ProjectGoalLevel"].get("slot_usage", {}).get("activated_workflows", {}).get("required"):
    raise SystemExit("ProjectGoalLevel.activated_workflows must stay optional for boundary conditions.")

require_class_slots("ProjectGoal", ("group", "uses", "allows_multiple"))
if set(enums.get("ProjectGoalGroupEnum", {}).get("permissible_values", {})) != {"ziele", "rahmenbedingungen"}:
    raise SystemExit("ProjectGoalGroupEnum must permit ziele and rahmenbedingungen.")
group_slot = schema["slots"].get("group") or {}
if group_slot.get("range") != "ProjectGoalGroupEnum" or group_slot.get("multivalued"):
    raise SystemExit("group slot must be a single ProjectGoalGroupEnum.")
goal_allows_multiple = schema["classes"]["ProjectGoal"].get("slot_usage", {}).get("allows_multiple", {})
if str(goal_allows_multiple.get("ifabsent")).lower() != "false":
    raise SystemExit("ProjectGoal.allows_multiple must default to false.")
require_class_slots("ProjectGoalLevel", ("exclusive",))
require_class_slots("Use", ("reference_quantity", "typical_levels", "use_kind"))
require_reference("typical_levels", "ProjectGoalLevel", multivalued=True)
if "UseKindEnum" not in enums:
    raise SystemExit("UseKindEnum is missing.")
if set(enums["UseKindEnum"].get("permissible_values", {})) != {"main", "support"}:
    raise SystemExit("UseKindEnum must permit main and support.")
if schema["classes"]["Use"].get("slot_usage", {}).get("use_kind", {}).get("required") is not True:
    raise SystemExit("Use.use_kind must be required.")
for class_name, slots in (
    ("ProjectGoal", ("quantities",)),
    ("ProjectGoalLevel", ("implied_levels", "performance_targets")),
):
    require_class_slots(class_name, slots)
if "QuantityDefinition" not in schema["classes"] or "PerformanceTarget" not in schema["classes"]:
    raise SystemExit("QuantityDefinition and PerformanceTarget classes are required.")
reference_quantity_slot = schema["slots"].get("reference_quantity") or {}
if (
    reference_quantity_slot.get("range") != "ReferenceQuantity"
    or reference_quantity_slot.get("multivalued")
    or reference_quantity_slot.get("inlined") is not True
):
    raise SystemExit("reference_quantity slot must be a single inlined ReferenceQuantity.")
require_class_slots("ReferenceQuantity", ("id", "code", "sort_order", "name", "unit", "status"))

print("Schema contract OK: ProjectGoal group/uses/allows_multiple, exclusive levels, Use typical_levels/reference_quantity")

require_class_slots("OptionSize", ("id", "sort_order", "name"))
for class_name in ("OptionSize", "Equipment", "Opening"):
    requirements_attr = schema["classes"][class_name].get("attributes", {}).get("requirements") or {}
    if (
        requirements_attr.get("range") != "Requirement"
        or not requirements_attr.get("multivalued")
        or requirements_attr.get("inlined") is not False
    ):
        raise SystemExit(
            f"{class_name}.requirements must be a multivalued Requirement reference with inlined: false."
        )
requirement_target_attrs = schema["classes"]["RequirementTarget"]["attributes"]
for attr_name in (
    "placement_relation",
    "placement_target",
    "placement_side",
    "placement_distance",
    "placement_value",
    "placement_quantifier",
    "placement_outside",
    "placement_variants",
    "geometry_topic",
):
    if attr_name not in requirement_target_attrs:
        raise SystemExit(f"RequirementTarget is missing the {attr_name} attribute.")
if "opening_functions" not in schema["classes"]["RequirementSubject"]["attributes"]:
    raise SystemExit("RequirementSubject is missing opening_functions.")

for slot_name, range_name in (
    ("room_type", "RoomType"),
    ("from_room_type", "RoomType"),
    ("to_room_type", "RoomType"),
):
    require_reference(slot_name, range_name, multivalued=False)
require_reference("adds", "RoomType", multivalued=True)

for slot_name, range_name in (
    ("options", "ScenarioOption"),
    ("sizes", "OptionSize"),
    ("room_relationships", "RoomRelationship"),
):
    require_inlined_list(slot_name, range_name)
    if slot_name in dataset_slots:
        raise SystemExit(f"{slot_name} must not be a dataset catalog slot.")

require_class_slots("RoomRelationship", ("from_room_type", "to_room_type", "name", "max_distance"))
max_distance_slot = schema["slots"].get("max_distance")
if (
    not max_distance_slot
    or max_distance_slot.get("range") != "float"
    or max_distance_slot.get("required")
):
    raise SystemExit("max_distance slot must be an optional float.")
require_required("RoomRelationship", "from_room_type")
require_required("RoomRelationship", "to_room_type")
if schema["classes"]["RoomRelationship"].get("slot_usage", {}).get("name", {}).get("required") is not False:
    raise SystemExit("RoomRelationship.name must be optional.")

catalog_order = ("project_goals", "uses", "room_types", "usage_scenarios", "workflows")
for slot_name, range_name in (
    ("room_types", "RoomType"),
    ("usage_scenarios", "UsageScenario"),
):
    require_inlined_list(slot_name, range_name)
for slot_name in catalog_order:
    if slot_name not in dataset_slots:
        raise SystemExit(f"ElementplanDataset is missing the {slot_name} slot.")
for before, after in zip(catalog_order, catalog_order[1:]):
    if dataset_slots.index(before) >= dataset_slots.index(after):
        raise SystemExit(f"{before} must appear before {after} on ElementplanDataset.")

print("Schema contract OK: RoomType graph and UsageScenario options")

if "included_elements" not in schema["classes"]["Model"]["slots"]:
    raise SystemExit("Model class is missing the included_elements slot.")

included_elements_slot = schema["slots"].get("included_elements")
if (
    not included_elements_slot
    or included_elements_slot.get("range") != "Element"
    or not included_elements_slot.get("multivalued")
    or included_elements_slot.get("inlined") is not False
):
    raise SystemExit(
        "included_elements slot must be multivalued Element with inlined: false"
    )

print("Schema contract OK: Model.included_elements")

if "Document" not in schema["classes"]:
    raise SystemExit("Document class is missing.")

if "included_elements" not in schema["classes"]["Document"]["slots"]:
    raise SystemExit("Document class is missing the included_elements slot.")

documents_slot = schema["slots"].get("documents")
if (
    not documents_slot
    or documents_slot.get("range") != "Document"
    or not documents_slot.get("multivalued")
    or not documents_slot.get("inlined_as_list")
):
    raise SystemExit(
        "documents slot must be multivalued Document with inlined_as_list: true"
    )

print("Schema contract OK: Document.included_elements")

if "Milestone" not in schema["classes"]:
    raise SystemExit("Milestone class is missing.")

if "MilestoneKindEnum" not in schema.get("enums", {}):
    raise SystemExit("MilestoneKindEnum is missing.")
kind_values = set(schema["enums"]["MilestoneKindEnum"].get("permissible_values", {}))
if kind_values != {"B", "M", "E"}:
    raise SystemExit("MilestoneKindEnum must permit B, M, and E.")

if "milestones" in dataset_slots:
    raise SystemExit("ElementplanDataset must not include milestones; they belong on Phase.")

if "milestones" not in schema["classes"]["Phase"]["slots"]:
    raise SystemExit("Phase class is missing the milestones slot.")

milestones_slot = schema["slots"].get("milestones")
if (
    not milestones_slot
    or milestones_slot.get("range") != "Milestone"
    or not milestones_slot.get("multivalued")
    or not milestones_slot.get("inlined_as_list")
):
    raise SystemExit(
        "milestones slot must be multivalued Milestone with inlined_as_list: true"
    )

scheduled_milestones_slot = schema["slots"].get("scheduled_milestones")
if (
    not scheduled_milestones_slot
    or scheduled_milestones_slot.get("range") != "Milestone"
    or not scheduled_milestones_slot.get("multivalued")
    or scheduled_milestones_slot.get("inlined") is not False
):
    raise SystemExit(
        "scheduled_milestones slot must be multivalued Milestone with inlined: false"
    )

if "scheduled_milestones" not in schema["classes"]["Model"]["slots"]:
    raise SystemExit("Model class is missing the scheduled_milestones slot.")
if "scheduled_milestones" not in schema["classes"]["Document"]["slots"]:
    raise SystemExit("Document class is missing the scheduled_milestones slot.")

if "idp_content_column" in schema["slots"]:
    raise SystemExit("idp_content_column slot must be removed.")
if "idp_content_column" in schema["classes"]["Model"]["slots"]:
    raise SystemExit("Model must not include idp_content_column.")
if "idp_content_column" in schema["classes"]["Document"]["slots"]:
    raise SystemExit("Document must not include idp_content_column.")

milestone_slots = schema["classes"]["Milestone"]["slots"]
for required_slot in ("id", "code", "sort_order", "name", "status", "phase", "kind", "date"):
    if required_slot not in milestone_slots:
        raise SystemExit(f"Milestone class is missing the {required_slot} slot.")

date_slot = schema["slots"].get("date")
if not date_slot or date_slot.get("range") != "date":
    raise SystemExit("date slot must have range: date")

milestone_phase = schema["classes"]["Milestone"].get("slot_usage", {}).get("phase", {})
if milestone_phase.get("range") != "string" or not milestone_phase.get("required"):
    raise SystemExit("Milestone.phase must be a required string (phase code).")

kind_slot = schema["slots"].get("kind")
if not kind_slot or kind_slot.get("range") != "MilestoneKindEnum":
    raise SystemExit("kind slot must have range: MilestoneKindEnum")

print("Schema contract OK: Milestone and scheduled_milestones")

if "PhaseMapping" not in schema["classes"]:
    raise SystemExit("PhaseMapping class is missing.")
if "PhaseMapEntry" not in schema["classes"]:
    raise SystemExit("PhaseMapEntry class is missing.")

if "phase_mappings" not in dataset_slots:
    raise SystemExit("ElementplanDataset is missing the phase_mappings slot.")
if dataset_slots.index("phases") >= dataset_slots.index("phase_mappings"):
    raise SystemExit("phase_mappings must appear after phases on ElementplanDataset.")

phase_mappings_slot = schema["slots"].get("phase_mappings")
if (
    not phase_mappings_slot
    or phase_mappings_slot.get("range") != "PhaseMapping"
    or not phase_mappings_slot.get("multivalued")
    or not phase_mappings_slot.get("inlined_as_list")
):
    raise SystemExit(
        "phase_mappings slot must be multivalued PhaseMapping with inlined_as_list: true"
    )

mapping_slots = schema["classes"]["PhaseMapping"]["slots"]
for required_slot in (
    "id",
    "source",
    "target",
    "status",
    "name",
    "comment",
    "phases",
    "milestones",
):
    if required_slot not in mapping_slots:
        raise SystemExit(f"PhaseMapping class is missing the {required_slot} slot.")

mapping_usage = schema["classes"]["PhaseMapping"].get("slot_usage", {})
for slot_name in ("source", "target"):
    usage = mapping_usage.get(slot_name, {})
    if usage.get("range") != "Phase" or not usage.get("required") or usage.get("inlined") is not False:
        raise SystemExit(
            f"PhaseMapping.{slot_name} must be a required Phase reference (inlined: false)."
        )
if mapping_usage.get("comment", {}).get("range") != "LocalizedText":
    raise SystemExit("PhaseMapping.comment must have range: LocalizedText")
for slot_name in ("phases", "milestones"):
    usage = mapping_usage.get(slot_name, {})
    if (
        usage.get("range") != "PhaseMapEntry"
        or not usage.get("multivalued")
        or not usage.get("inlined_as_list")
    ):
        raise SystemExit(
            f"PhaseMapping.{slot_name} must be multivalued PhaseMapEntry with inlined_as_list: true"
        )

entry_slots = schema["classes"]["PhaseMapEntry"]["slots"]
if "source" not in entry_slots or "target" not in entry_slots:
    raise SystemExit("PhaseMapEntry must include source and target slots.")

print("Schema contract OK: PhaseMapping")

element_slots = schema["classes"]["Element"]["slots"]
if "needed_in_models" not in element_slots:
    raise SystemExit("Element class is missing the needed_in_models slot.")
if "needed_for_models" not in element_slots:
    raise SystemExit("Element class is missing the needed_for_models slot.")
if "attachment_link" not in element_slots:
    raise SystemExit("Element class is missing the attachment_link slot.")
if "model_link" in element_slots:
    raise SystemExit("Element must use attachment_link, not model_link.")
if "model_link" in schema["slots"]:
    raise SystemExit("model_link slot must be replaced by attachment_link.")

needed_in_models_slot = schema["slots"].get("needed_in_models")
if (
    not needed_in_models_slot
    or needed_in_models_slot.get("range") != "Model"
    or not needed_in_models_slot.get("multivalued")
    or needed_in_models_slot.get("inlined") is not False
):
    raise SystemExit(
        "needed_in_models slot must be multivalued Model with inlined: false"
    )

print("Schema contract OK: Element.needed_in_models and attachment_link")

if "Classification" not in schema["classes"]:
    raise SystemExit("Classification class is missing.")
classification_slots = schema["classes"]["Classification"]["slots"]
for required_slot in (
    "classification_scheme",
    "classification_code",
    "classification_label",
    "classification_uri",
    "classification_version",
    "classification_source",
):
    if required_slot not in classification_slots:
        raise SystemExit(f"Classification class is missing the {required_slot} slot.")
for slot_name in ("classification_scheme", "classification_code"):
    slot = schema["slots"].get(slot_name)
    if not slot or slot.get("range") != "string" or not slot.get("required"):
        raise SystemExit(f"{slot_name} slot must be a required string.")

classifications_slot = schema["slots"].get("classifications")
if (
    not classifications_slot
    or classifications_slot.get("range") != "Classification"
    or not classifications_slot.get("multivalued")
    or not classifications_slot.get("inlined_as_list")
):
    raise SystemExit(
        "classifications slot must be multivalued Classification with inlined_as_list: true"
    )

for forbidden_slot in (
    "responsible_role",
    "reviewing_roles",
    "approver_role",
    "audience_roles",
    "content_requirements",
):
    if forbidden_slot in schema["slots"]:
        raise SystemExit(f"{forbidden_slot} slot must not exist on Model or Document.")

for class_name in ("Model", "Document"):
    class_slots = schema["classes"][class_name]["slots"]
    if "classifications" not in class_slots:
        raise SystemExit(f"{class_name} class is missing the classifications slot.")
    for forbidden_slot in (
        "responsible_role",
        "reviewing_roles",
        "approver_role",
        "audience_roles",
        "content_requirements",
    ):
        if forbidden_slot in class_slots:
            raise SystemExit(f"{class_name} must not include {forbidden_slot}.")

print("Schema contract OK: Classification on Model, Document")

if "DocumentRequirement" not in schema["classes"]:
    raise SystemExit("DocumentRequirement class is missing.")
requirement_slots = schema["classes"]["DocumentRequirement"]["slots"]
for required_slot in (
    "name",
    "sort_order",
    "definition",
    "allowed_values",
    "regex",
    "needed_in_phases",
    "needed_for_workflows",
    "status",
    "jurisdiction",
):
    if required_slot not in requirement_slots:
        raise SystemExit(f"DocumentRequirement class is missing the {required_slot} slot.")
for forbidden_slot in ("ifc_versions", "datatype", "pset", "is_applicability"):
    if forbidden_slot in requirement_slots:
        raise SystemExit(f"DocumentRequirement must not include the IFC slot {forbidden_slot}.")
requirement_usage = schema["classes"]["DocumentRequirement"].get("slot_usage", {})
if not requirement_usage.get("name", {}).get("required"):
    raise SystemExit("DocumentRequirement.name must be required.")
phases_usage = requirement_usage.get("needed_in_phases", {})
if not phases_usage.get("required") or phases_usage.get("minimum_cardinality") != 1:
    raise SystemExit("DocumentRequirement.needed_in_phases must be required with minimum_cardinality 1.")

if schema["classes"]["Attribute"].get("is_a"):
    raise SystemExit("Attribute must not inherit from another class.")

metadata_slot = schema["slots"].get("metadata_requirements")
if (
    not metadata_slot
    or metadata_slot.get("range") != "DocumentRequirement"
    or not metadata_slot.get("multivalued")
    or not metadata_slot.get("inlined_as_list")
):
    raise SystemExit(
        "metadata_requirements slot must be multivalued DocumentRequirement with inlined_as_list: true"
    )
if "metadata_requirements" not in schema["classes"]["Document"]["slots"]:
    raise SystemExit("Document class is missing the metadata_requirements slot.")
if "metadata_requirements" in schema["classes"]["Model"]["slots"]:
    raise SystemExit("Model must not include metadata_requirements.")
if "content_requirements" in schema["slots"] or "content_requirements" in schema["classes"]["Document"]["slots"]:
    raise SystemExit("Document must not include content_requirements.")

print("Schema contract OK: DocumentRequirement and Document.metadata_requirements")
PY

echo "Running LinkML metamodel validation..."
linkml lint --validate-only schema/elementplan.linkml.yaml

echo "Compiling LinkML schema to JSON Schema..."
gen-json-schema schema/elementplan.linkml.yaml > /tmp/elementplan.schema.json

python - <<'PY'
import json
from pathlib import Path

import yaml

compiled = json.loads(Path("/tmp/elementplan.schema.json").read_text(encoding="utf-8"))
unit_property = compiled["$defs"]["Attribute"]["properties"].get("unit")
if not unit_property or "string" not in unit_property.get("type", []):
    raise SystemExit("Compiled JSON Schema Attribute.unit must allow string values.")

print("JSON Schema OK: Attribute.unit (string)")

attribute_name_prop = compiled["$defs"]["Attribute"]["properties"].get("name")
if not attribute_name_prop or "string" not in attribute_name_prop.get("type", []):
    raise SystemExit("Compiled JSON Schema Attribute.name must allow string values.")
if "link_uid" not in compiled["$defs"]["Attribute"]["properties"]:
    raise SystemExit("Compiled JSON Schema Attribute is missing link_uid.")

print("JSON Schema OK: Attribute.name (string) and link_uid")

if "ProjectGoal" not in compiled["$defs"]:
    raise SystemExit("Compiled JSON Schema is missing ProjectGoal.")

dataset_props = compiled["$defs"]["ElementplanDataset"]["properties"]
if "project_goals" not in dataset_props:
    raise SystemExit("Compiled JSON Schema ElementplanDataset is missing project_goals.")

workflow_props = compiled["$defs"]["Workflow"]["properties"]
if "needed_for_project_goals" in workflow_props:
    raise SystemExit(
        "Compiled JSON Schema Workflow must not include needed_for_project_goals."
    )

print("JSON Schema OK: Workflow without needed_for_project_goals")

for class_name in ("Workflow", "Attribute", "Model", "Document"):
    class_props = compiled["$defs"][class_name]["properties"]
    if "jurisdiction" not in class_props:
        raise SystemExit(
            f"Compiled JSON Schema {class_name} is missing jurisdiction."
        )

print("JSON Schema OK: jurisdiction on Workflow, Attribute, Model, Document")

if "service_kind" not in workflow_props:
    raise SystemExit("Compiled JSON Schema Workflow is missing service_kind.")

print("JSON Schema OK: Workflow.service_kind")

print("JSON Schema OK: ProjectGoal above Workflow")

if "ProjectGoalLevel" not in compiled["$defs"]:
    raise SystemExit("Compiled JSON Schema is missing ProjectGoalLevel.")

goal_props = compiled["$defs"]["ProjectGoal"]["properties"]
if "levels" not in goal_props:
    raise SystemExit("Compiled JSON Schema ProjectGoal is missing levels.")

level_props = compiled["$defs"]["ProjectGoalLevel"]["properties"]
if "activated_workflows" not in level_props:
    raise SystemExit(
        "Compiled JSON Schema ProjectGoalLevel is missing activated_workflows."
    )

print("JSON Schema OK: ProjectGoalLevel.activated_workflows")

if "RoomType" not in compiled["$defs"]:
    raise SystemExit("Compiled JSON Schema is missing RoomType.")
if "UsageScenario" not in compiled["$defs"]:
    raise SystemExit("Compiled JSON Schema is missing UsageScenario.")
defs = compiled["$defs"]
for class_name in (
    "ScenarioJob",
    "Activity",
    "ScenarioSolution",
    "SolutionSize",
    "UnitType",
    "ScenarioTopic",
):
    if class_name in defs:
        raise SystemExit(f"Compiled JSON Schema must not include {class_name}.")
for class_name, props in (
    ("RoomType", ("id", "room_type_kind", "default_scope", "activity", "room_name", "uses", "extends", "contains", "legacy_ids", "configurations")),
    ("RoomTypeComponent", ("room_type",)),
    ("UsageScenario", ("scope", "uses", "use", "tags", "allows_multiple", "options")),
    ("Use", ("id", "code", "sort_order", "name", "definition", "status", "reference_quantity", "typical_levels", "use_kind")),
    ("ReferenceQuantity", ("id", "code", "sort_order", "name", "unit", "status")),
    ("ScenarioOption", ("id", "project_goal_levels", "target", "sizes", "adds", "room_relationships", "exclusive", "excludes")),
    ("ProjectGoal", ("is_boundary_condition", "group", "uses", "allows_multiple")),
    ("ProjectGoalLevel", ("activated_room_types", "exclusive")),
    ("OptionSize", ("requirements",)),
    ("Equipment", ("requirements",)),
    ("Opening", ("requirements",)),
):
    if class_name not in defs:
        raise SystemExit(f"Compiled JSON Schema is missing {class_name}.")
    for prop_name in props:
        if prop_name not in defs[class_name]["properties"]:
            raise SystemExit(f"Compiled JSON Schema {class_name} is missing {prop_name}.")
for old_prop in ("topic", "required_room_types", "required_unit_types"):
    if old_prop in defs["UsageScenario"]["properties"]:
        raise SystemExit(f"Compiled JSON Schema UsageScenario must not include {old_prop}.")
if "scope" not in defs["UsageScenario"].get("required", []):
    raise SystemExit("Compiled JSON Schema UsageScenario must require scope.")
for class_name in ("UsageScenario", "RoomType", "ProjectGoal"):
    if defs[class_name]["properties"]["uses"].get("items", {}).get("type") != "string":
        raise SystemExit(f"Compiled JSON Schema {class_name}.uses must be a list of Use ids.")
if defs["Use"]["properties"]["typical_levels"].get("items", {}).get("type") != "string":
    raise SystemExit("Compiled JSON Schema Use.typical_levels must be a list of ProjectGoalLevel ids.")
if {"$ref": "#/$defs/ReferenceQuantity"} not in defs["Use"]["properties"]["reference_quantity"].get("anyOf", []):
    raise SystemExit("Compiled JSON Schema Use.reference_quantity must inline a ReferenceQuantity.")
if set(defs["ProjectGoalGroupEnum"].get("enum", [])) != {"ziele", "rahmenbedingungen"}:
    raise SystemExit("Compiled JSON Schema ProjectGoalGroupEnum must permit ziele and rahmenbedingungen.")
if set(defs["ScopeLevel"].get("enum", [])) != {"project", "use", "unit"}:
    raise SystemExit("Compiled JSON Schema ScopeLevel must permit project, use, and unit.")
if defs["ScenarioOption"]["properties"]["adds"].get("items", {}).get("type") != "string":
    raise SystemExit("Compiled JSON Schema ScenarioOption.adds must be a list of RoomType ids.")
if defs["ScenarioOption"]["properties"]["project_goal_levels"].get("items", {}).get("type") != "string":
    raise SystemExit("Compiled JSON Schema ScenarioOption.project_goal_levels must be a list of ProjectGoalLevel ids.")
if "project_goal_levels" in set(defs["ScenarioOption"].get("required", [])):
    raise SystemExit("Compiled JSON Schema ScenarioOption.project_goal_levels must stay optional.")
if defs["ProjectGoalLevel"]["properties"]["activated_room_types"].get("items", {}).get("type") != "string":
    raise SystemExit("Compiled JSON Schema ProjectGoalLevel.activated_room_types must be a list of RoomType ids.")
for class_name in ("UnitVariant", "UnitRoom"):
    if class_name in defs:
        raise SystemExit(f"Compiled JSON Schema must not include {class_name}.")
if "RoomRelationship" not in compiled["$defs"]:
    raise SystemExit("Compiled JSON Schema is missing RoomRelationship.")
if "room_relationships" not in compiled["$defs"]["ScenarioOption"]["properties"]:
    raise SystemExit("Compiled JSON Schema ScenarioOption is missing room_relationships.")
if "room_relationships" in compiled["$defs"]["UsageScenario"]["properties"]:
    raise SystemExit("Compiled JSON Schema UsageScenario must not include room_relationships.")
for gone_class in ("RoomTypeRestriction", "SizeRestriction", "PlacementRule"):
    if gone_class in compiled["$defs"]:
        raise SystemExit(f"Compiled JSON Schema must not include {gone_class}.")
if "RoomTypeConfiguration" not in compiled["$defs"]:
    raise SystemExit("Compiled JSON Schema is missing RoomTypeConfiguration.")
room_type_props = compiled["$defs"]["RoomType"]["properties"]
if "configurations" not in room_type_props:
    raise SystemExit("Compiled JSON Schema RoomType is missing configurations.")
for legacy_prop in ("attribute_presets", "restrictions"):
    if legacy_prop in room_type_props:
        raise SystemExit(
            f"Compiled JSON Schema RoomType must not include {legacy_prop}."
        )
configuration_props = compiled["$defs"]["RoomTypeConfiguration"]["properties"]
for prop_name in (
    "id",
    "sort_order",
    "name",
    "description",
    "project_goal_levels",
    "attribute_presets",
    "status",
):
    if prop_name not in configuration_props:
        raise SystemExit(
            f"Compiled JSON Schema RoomTypeConfiguration is missing {prop_name}."
        )
if configuration_props["project_goal_levels"].get("items", {}).get("type") != "string":
    raise SystemExit(
        "Compiled JSON Schema RoomTypeConfiguration.project_goal_levels must be a list of ProjectGoalLevel ids."
    )
configuration_required = set(
    compiled["$defs"]["RoomTypeConfiguration"].get("required", [])
)
if "attribute_presets" not in configuration_required:
    raise SystemExit(
        "Compiled JSON Schema RoomTypeConfiguration must require attribute_presets."
    )
if "project_goal_levels" in configuration_required:
    raise SystemExit(
        "Compiled JSON Schema RoomTypeConfiguration.project_goal_levels must stay optional."
    )
if "restrictions" in configuration_props:
    raise SystemExit("Compiled JSON Schema RoomTypeConfiguration must not include restrictions.")
for measure_name in ("min_area", "min_height", "min_length", "min_width"):
    if measure_name not in compiled["$defs"]["RequirementTarget"]["properties"]:
        raise SystemExit(f"Compiled JSON Schema RequirementTarget is missing {measure_name}.")
if "max_distance" not in compiled["$defs"]["RoomRelationship"]["properties"]:
    raise SystemExit("Compiled JSON Schema RoomRelationship is missing max_distance.")
if "room_relationships" in compiled["$defs"]["ElementplanDataset"]["properties"]:
    raise SystemExit("Compiled JSON Schema ElementplanDataset must not include room_relationships.")
if "AttributePreset" not in compiled["$defs"]:
    raise SystemExit("Compiled JSON Schema is missing AttributePreset.")
element_ref_prop = compiled["$defs"]["AttributePreset"]["properties"].get("element") or {}
if "string" not in element_ref_prop.get("type", []):
    raise SystemExit("Compiled JSON Schema AttributePreset.element must be a string.")
dataset_props = compiled["$defs"]["ElementplanDataset"]["properties"]
for prop_name in ("uses", "room_types", "usage_scenarios"):
    if prop_name not in dataset_props:
        raise SystemExit(f"Compiled JSON Schema ElementplanDataset is missing {prop_name}.")
if dataset_props["uses"].get("items", {}).get("$ref") != "#/$defs/Use":
    raise SystemExit("Compiled JSON Schema ElementplanDataset.uses must inline Use records.")
for prop_name in ("unit_types", "scenario_topics"):
    if prop_name in dataset_props:
        raise SystemExit(f"Compiled JSON Schema ElementplanDataset must not include {prop_name}.")

print("JSON Schema OK: RoomType graph and UsageScenario options")

model_props = compiled["$defs"]["Model"]["properties"]
if "included_elements" not in model_props:
    raise SystemExit(
        "Compiled JSON Schema Model is missing included_elements."
    )

print("JSON Schema OK: Model.included_elements")

if "Document" not in compiled["$defs"]:
    raise SystemExit("Compiled JSON Schema is missing Document.")

if "documents" not in dataset_props:
    raise SystemExit("Compiled JSON Schema ElementplanDataset is missing documents.")

document_props = compiled["$defs"]["Document"]["properties"]
if "included_elements" not in document_props:
    raise SystemExit(
        "Compiled JSON Schema Document is missing included_elements."
    )

print("JSON Schema OK: Document.included_elements")

if "Milestone" not in compiled["$defs"]:
    raise SystemExit("Compiled JSON Schema is missing Milestone.")

if "milestones" in dataset_props:
    raise SystemExit(
        "Compiled JSON Schema ElementplanDataset must not include milestones."
    )

phase_props = compiled["$defs"]["Phase"]["properties"]
if "milestones" not in phase_props:
    raise SystemExit("Compiled JSON Schema Phase is missing milestones.")

if "scheduled_milestones" not in model_props:
    raise SystemExit(
        "Compiled JSON Schema Model is missing scheduled_milestones."
    )
if "idp_content_column" in model_props:
    raise SystemExit(
        "Compiled JSON Schema Model must not include idp_content_column."
    )

if "scheduled_milestones" not in document_props:
    raise SystemExit(
        "Compiled JSON Schema Document is missing scheduled_milestones."
    )
if "idp_content_column" in document_props:
    raise SystemExit(
        "Compiled JSON Schema Document must not include idp_content_column."
    )

milestone_props = compiled["$defs"]["Milestone"]["properties"]
for required_prop in ("id", "code", "sort_order", "name", "status", "phase", "kind", "date"):
    if required_prop not in milestone_props:
        raise SystemExit(
            f"Compiled JSON Schema Milestone is missing {required_prop}."
        )

print("JSON Schema OK: Milestone and scheduled_milestones")

if "PhaseMapping" not in compiled["$defs"]:
    raise SystemExit("Compiled JSON Schema is missing PhaseMapping.")
if "PhaseMapEntry" not in compiled["$defs"]:
    raise SystemExit("Compiled JSON Schema is missing PhaseMapEntry.")
if "phase_mappings" not in dataset_props:
    raise SystemExit(
        "Compiled JSON Schema ElementplanDataset is missing phase_mappings."
    )

print("JSON Schema OK: PhaseMapping")

element_props = compiled["$defs"]["Element"]["properties"]
if "needed_in_models" not in element_props:
    raise SystemExit("Compiled JSON Schema Element is missing needed_in_models.")
if "needed_for_models" not in element_props:
    raise SystemExit("Compiled JSON Schema Element is missing needed_for_models.")
if "attachment_link" not in element_props:
    raise SystemExit("Compiled JSON Schema Element is missing attachment_link.")
if "model_link" in element_props:
    raise SystemExit("Compiled JSON Schema Element must not include model_link.")

print("JSON Schema OK: Element.needed_in_models and attachment_link")

if "Classification" not in compiled["$defs"]:
    raise SystemExit("Compiled JSON Schema is missing Classification.")
classification_required = set(compiled["$defs"]["Classification"].get("required", []))
if not {"classification_scheme", "classification_code"} <= classification_required:
    raise SystemExit(
        "Compiled JSON Schema Classification must require classification_scheme and classification_code."
    )

for class_name in ("Model", "Document"):
    class_props = compiled["$defs"][class_name]["properties"]
    if "classifications" not in class_props:
        raise SystemExit(f"Compiled JSON Schema {class_name} is missing classifications.")
    for prop_name in (
        "responsible_role",
        "reviewing_roles",
        "approver_role",
        "audience_roles",
        "content_requirements",
    ):
        if prop_name in class_props:
            raise SystemExit(f"Compiled JSON Schema {class_name} must not include {prop_name}.")

print("JSON Schema OK: Classification on Model, Document")

if "DocumentRequirement" not in compiled["$defs"]:
    raise SystemExit("Compiled JSON Schema is missing DocumentRequirement.")
requirement_props = compiled["$defs"]["DocumentRequirement"]["properties"]
for prop_name in ("needed_in_phases", "needed_for_workflows"):
    if prop_name not in requirement_props:
        raise SystemExit(f"Compiled JSON Schema DocumentRequirement is missing {prop_name}.")
if "ifc_versions" in requirement_props:
    raise SystemExit("Compiled JSON Schema DocumentRequirement must not include ifc_versions.")
requirement_required = set(compiled["$defs"]["DocumentRequirement"].get("required", []))
if not {"name", "needed_in_phases"} <= requirement_required:
    raise SystemExit(
        "Compiled JSON Schema DocumentRequirement must require name and needed_in_phases."
    )

if "metadata_requirements" not in document_props:
    raise SystemExit("Compiled JSON Schema Document is missing metadata_requirements.")
if "metadata_requirements" in model_props:
    raise SystemExit("Compiled JSON Schema Model must not include metadata_requirements.")
if "content_requirements" in document_props or "content_requirements" in model_props:
    raise SystemExit("Compiled JSON Schema must not include content_requirements.")

print("JSON Schema OK: DocumentRequirement and Document.metadata_requirements")


def load_examples(directory):
    for path in sorted(Path("examples", directory).glob("*.yaml")):
        with path.open("r", encoding="utf-8") as handle:
            yield path, yaml.safe_load(handle)


known = {
    kind: set()
    for kind in ("room_type", "option", "project_goal_level", "use")
}
for _, record in load_examples("uses"):
    known["use"].add(record["id"])
for _, record in load_examples("room-types"):
    known["room_type"].add(record["id"])
for _, record in load_examples("project-goals"):
    for level in record.get("levels") or []:
        known["project_goal_level"].add(level["id"])
scenarios = list(load_examples("usage-scenarios"))
for _, record in scenarios:
    known["option"].update(option["id"] for option in record.get("options") or [])

configuration_ids = set()
legacy_ids = set()
extends_graph = {}
contains_graph = {}
for path, record in load_examples("room-types"):
    for legacy_key in ("attribute_presets", "restrictions", "options"):
        if legacy_key in record:
            raise SystemExit(
                f"{path}: {legacy_key} is not allowed at room-type level; use configurations."
            )
    kind = record.get("room_type_kind")
    if kind not in {"room", "container"}:
        raise SystemExit(f"{path}: room_type_kind must be room or container.")
    components = record.get("contains") or []
    if kind == "room" and components:
        raise SystemExit(f"{path}: a room must not contain other room types.")
    if kind == "container" and not components:
        raise SystemExit(f"{path}: a container must contain at least one room type.")
    if kind == "container" and len(record.get("uses") or []) != 1:
        raise SystemExit(f"{path}: a container (unit type) must list exactly one use.")
    extends_graph[record["id"]] = record.get("extends")
    contains_graph[record["id"]] = [
        component.get("room_type") for component in components
    ]
    aliases = record.get("legacy_ids") or []
    if len(aliases) != len(set(aliases)):
        raise SystemExit(f"{path}: duplicate legacy_ids.")
    for alias in aliases:
        if alias in known["room_type"] or alias in legacy_ids:
            raise SystemExit(f"{path}: duplicate or colliding legacy id {alias}.")
        legacy_ids.add(alias)
    configurations = record.get("configurations")
    if not isinstance(configurations, list) or not configurations:
        raise SystemExit(f"{path}: configurations must be a non-empty list.")
    for configuration in configurations:
        configuration_id = configuration.get("id")
        if not configuration_id:
            raise SystemExit(f"{path}: every configuration must have an id.")
        if configuration_id in configuration_ids:
            raise SystemExit(
                f"{path}: duplicate room type configuration id {configuration_id}."
            )
        configuration_ids.add(configuration_id)
        if "attribute_presets" not in configuration:
            raise SystemExit(
                f"{path}: configuration {configuration_id} must explicitly list attribute_presets."
            )

reference_kinds = {
    "extends": ("room_type",),
    "target": ("room_type",),
    "adds": ("room_type",),
    "activated_room_types": ("room_type",),
    "room_type": ("room_type",),
    "from_room_type": ("room_type",),
    "to_room_type": ("room_type",),
    "excludes": ("option", "room_type"),
    "project_goal_levels": ("project_goal_level",),
    "typical_levels": ("project_goal_level",),
    "uses": ("use",),
    "use": ("use",),
}


def check_references(path, node):
    if isinstance(node, list):
        for item in node:
            check_references(path, item)
        return
    if not isinstance(node, dict):
        return
    for key, value in node.items():
        if key in reference_kinds and value is not None:
            allowed = set().union(*(known[kind] for kind in reference_kinds[key]))
            for ref in value if isinstance(value, list) else [value]:
                if ref not in allowed:
                    raise SystemExit(f"{path}: {key} references unknown id {ref}.")
        check_references(path, value)
    if "excludes" in node and node.get("id") in (node.get("excludes") or []):
        raise SystemExit(f"{path}: {node['id']} must not exclude itself.")


for directory in ("usage-scenarios", "project-goals", "room-types", "uses"):
    for path, record in load_examples(directory):
        check_references(path, record)

for path, record in scenarios:
    tags = record.get("tags") or []
    if any(not isinstance(tag, str) or not tag.strip() for tag in tags):
        raise SystemExit(f"{path}: tags must be non-empty strings.")

room_types_by_id = {record["id"]: record for _, record in load_examples("room-types")}
for path, record in scenarios:
    if record.get("scope") not in {"project", "use", "unit"}:
        raise SystemExit(f"{path}: scope must be project, use, or unit.")
    if "use" in record and "uses" in record:
        raise SystemExit(f"{path}: set uses or the deprecated use alias, not both.")
    scenario_uses = record.get("uses") or ([record["use"]] if record.get("use") else [])
    if record["scope"] != "unit":
        continue
    for option in record.get("options") or []:
        target = room_types_by_id.get(option.get("target"))
        if target is None:
            continue
        if target.get("room_type_kind") != "container":
            raise SystemExit(f"{path}: {option['id']} target must be a unit type (container).")
        if scenario_uses and target["uses"][0] not in scenario_uses:
            raise SystemExit(f"{path}: {option['id']} targets a unit type whose use is not in the scenario's uses.")


def assert_acyclic(graph, label):
    for node_id in graph:
        active = set()
        visited = set()

        def visit(current):
            if current in active:
                raise SystemExit(f"{label} cycle at {node_id}.")
            if current in visited:
                return
            active.add(current)
            edges = graph.get(current) or []
            if isinstance(edges, str):
                edges = [edges]
            for target in edges:
                visit(target)
            active.remove(current)
            visited.add(current)

        visit(node_id)


assert_acyclic(extends_graph, "Room type specialization")
assert_acyclic(contains_graph, "Room type containment")

for room_id, parent in extends_graph.items():
    if parent == room_id:
        raise SystemExit(f"{room_id}: room type must not extend itself.")
for room_id, children in contains_graph.items():
    if room_id in children:
        raise SystemExit(f"{room_id}: room type must not contain itself.")

for old_directory in ("unit-types", "scenario-topics"):
    if any(Path("examples", old_directory).glob("*.yaml")):
        raise SystemExit(f"examples/{old_directory} must not contain catalog records.")

print("Example references OK: room graph, aliases, options, goal levels, configurations, uses, scopes")
PY

python - <<'PY'
import json
import sys
from pathlib import Path

import jsonschema
import yaml

schema = yaml.safe_load(Path("schema/elementplan.linkml.yaml").read_text(encoding="utf-8"))
classes = schema["classes"]
compiled = json.loads(Path("/tmp/elementplan.schema.json").read_text(encoding="utf-8"))
defs = compiled["$defs"]

# Components, equipment and openings
if "components" not in classes["ElementplanDataset"]["slots"]:
    raise SystemExit("ElementplanDataset is missing the components slot.")
components_slot = schema["slots"].get("components") or {}
if components_slot.get("range") != "Component" or not components_slot.get("inlined_as_list"):
    raise SystemExit("components slot must be multivalued Component with inlined_as_list: true")
configuration_slots = classes["RoomTypeConfiguration"]["slots"]
for slot_name in ("equipment", "openings"):
    if slot_name not in configuration_slots:
        raise SystemExit(f"RoomTypeConfiguration is missing the {slot_name} slot.")
if classes["RoomTypeConfiguration"].get("slot_usage", {}).get("name", {}).get("required") is not False:
    raise SystemExit("RoomTypeConfiguration.name must be optional.")
for class_name in (
    "Component", "ComponentParameter", "ComponentPlacement", "Clearance", "Connection",
    "ComponentPart", "ComponentRepresentation", "Equipment", "Opening", "ItemQuantity",
    "QuantityPer", "ParamOverride", "Condition", "ConnectsTo", "OptionQuantity",
):
    if class_name not in defs:
        raise SystemExit(f"Compiled JSON Schema is missing {class_name}.")
for class_name in ("Equipment", "Opening"):
    props = defs[class_name]["properties"]
    if props["components"].get("items", {}).get("type") != "string":
        raise SystemExit(f"{class_name}.components must be a list of Component ids.")
    shapes = {json.dumps(item, sort_keys=True) for item in props["quantity"].get("anyOf", [])}
    if shapes != {json.dumps({"type": "integer"}), json.dumps({"$ref": "#/$defs/ItemQuantity"}, sort_keys=True)}:
        raise SystemExit(f"{class_name}.quantity must be an integer or an ItemQuantity.")
if "ComponentParameter" not in json.dumps(defs["Component"]["properties"]["parameters"]):
    raise SystemExit("Component.parameters must be keyed ComponentParameter records.")

print("Schema contract OK: Component, Equipment, Opening")

# Examples validate against the compiled schema (closed classes).
folders = {
    "domains": "domains", "models": "models", "documents": "documents",
    "project_goals": "project-goals", "uses": "uses", "room_types": "room-types",
    "usage_scenarios": "usage-scenarios", "solution_dimensions": "solution-dimensions",
    "requirements": "requirements", "regulations": "regulations", "derived_values": "derived-values",
    "workflows": "workflows", "valuesets": "values",
    "elements": "elements", "components": "components",
    "product_sheets": "product-sheets", "construction_methods": "construction-methods",
    "construction_details": "construction-details",
}
dataset = {
    slot: [yaml.safe_load(path.read_text(encoding="utf-8")) for path in sorted(Path("examples", folder).glob("*.yaml"))]
    for slot, folder in folders.items()
}
validator = jsonschema.validators.validator_for(compiled)(compiled)
errors = sorted(validator.iter_errors(dataset), key=lambda error: list(error.absolute_path))
if errors:
    for error in errors[:20]:
        print("/".join(str(part) for part in error.absolute_path), error.message[:200])
    raise SystemExit(f"{len(errors)} example record(s) do not match the schema.")

print("Examples OK: every example record validates against the compiled schema")

# Scope and uses: variants of example records the compiled schema must accept or reject.
scenario = next(r for r in dataset["usage_scenarios"] if r["id"].endswith("/waesche-waschen"))
container = next(r for r in dataset["room_types"] if r["id"].endswith("/wohnung"))
room = next(r for r in dataset["room_types"] if r["id"].endswith("/kueche"))


def without(record, key):
    return {k: v for k, v in record.items() if k != key}


def is_valid(slot, record):
    return not list(validator.iter_errors({slot: [record]}))


legacy_scenario = {**without(scenario, "uses"), "use": "pragmaticbim:use/wohnen"}
cases = (
    ("scenario without scope", "usage_scenarios", without(scenario, "scope"), False),
    ("scenario with unknown scope", "usage_scenarios", {**scenario, "scope": "building"}, False),
    ("scenario with deprecated use alias", "usage_scenarios", legacy_scenario, True),
    ("scenario with both use and uses", "usage_scenarios", {**scenario, "use": "pragmaticbim:use/wohnen"}, False),
    ("container without uses", "room_types", without(container, "uses"), False),
    ("room with deprecated default_scope dwelling", "room_types", {**room, "default_scope": "dwelling"}, True),
    ("room with unknown default_scope", "room_types", {**room, "default_scope": "floor"}, False),
)
for label, slot, record, expected in cases:
    if is_valid(slot, record) != expected:
        raise SystemExit(f"Compiled JSON Schema must {'accept' if expected else 'reject'} a {label}.")


sys.path.insert(0, "scripts")
from validate_reference import container_use_errors

two_uses = {**container, "uses": ["pragmaticbim:use/wohnen", "pragmaticbim:use/verkehr"]}
if not container_use_errors([two_uses]) or container_use_errors(dataset["room_types"]):
    raise SystemExit("validate_reference must reject a container with more than one use.")
if container_use_errors([{**room, "uses": ["pragmaticbim:use/wohnen", "pragmaticbim:use/verkehr"]}]):
    raise SystemExit("validate_reference must allow a room with several uses.")

print("Scope checks OK: scope required, use alias, default_scope, one use per container")

# Project goals: picked levels must respect allows_multiple and exclusive levels.
from validate_reference import goal_level_errors

certification = next(r for r in dataset["project_goals"] if r["id"].endswith("/zertifizierung"))
dwelling_mix = next(r for r in dataset["project_goals"] if r["id"].endswith("/wohnungsmix"))
none_level, eco_level, snbs_level = (level["id"] for level in certification["levels"])
mix_levels = [level["id"] for level in dwelling_mix["levels"]]
single_choice = {**certification, "allows_multiple": False}
goal_cases = (
    ("two levels of a multiple-choice goal", [certification], [eco_level, snbs_level], True),
    ("an exclusive level with another level", [certification], [none_level, snbs_level], False),
    ("an exclusive level alone", [certification], [none_level], True),
    ("two levels of a goal with allows_multiple: false", [single_choice], [eco_level, snbs_level], False),
    ("two levels of a goal without allows_multiple", [dwelling_mix], mix_levels[:2], False),
    ("one level of a single-choice goal", [dwelling_mix], mix_levels[:1], True),
)
for label, goals, picked, expected in goal_cases:
    if (not goal_level_errors(goals, picked)) != expected:
        raise SystemExit(f"Project validation must {'accept' if expected else 'reject'} {label}.")
for label, slot, record in (
    ("goal with unknown group", "project_goals", {**certification, "group": "sonstiges"}),
    ("use with an inline typical level", "uses", {**dataset["uses"][0], "typical_levels": [certification["levels"][0]]}),
):
    if is_valid(slot, record):
        raise SystemExit(f"Compiled JSON Schema must reject a {label}.")

print("Project goal checks OK: group, allows_multiple, exclusive levels, typical_levels")

# References from equipment and openings
import sys
sys.path.insert(0, "scripts")
from component_checks import parameter_reference_errors

# Construction details: every example resolves, also with each parameter at its limits.
import copy
from detail_solver import check as detail_errors

for record in dataset["construction_details"]:
    cases = [{}] + [
        {key: parameter[limit]}
        for key, parameter in (record.get("parameters") or {}).items()
        for limit in ("min", "max") if limit in parameter
    ]
    for values in cases:
        for message in detail_errors(record, values):
            raise SystemExit(f"{message} (parameters {values})")

# Drawing layout: every visible item has one number, lines have right angles and do not
# cross each other, numbers do not overlap, and the drawing is the same in every language.
from itertools import combinations
from shapely.geometry import LineString
from detail_solver import resolve as resolve_detail
from draw_detail import LANGS, MATERIALS, RADIUS, Layout, render as render_detail

if set(MATERIALS) != set(schema["enums"]["DetailMaterialEnum"]["permissible_values"]):
    raise SystemExit("draw_detail.MATERIALS must cover DetailMaterialEnum.")
for record in dataset["construction_details"]:
    numbering = None
    for values in [{}] + [
        {key: parameter[limit]} for key, parameter in (record.get("parameters") or {}).items()
        for limit in ("min", "max") if limit in parameter
    ]:
        layout = Layout(resolve_detail(record, values))
        where = f"{record['id']} (parameters {values})"
        if sorted(m.key for m in layout.markers) != sorted(layout.shapes):
            raise SystemExit(f"{where}: every visible item needs exactly one number.")
        if numbering not in (None, layout.numbers):
            raise SystemExit(f"{where}: numbers must not depend on parameter values.")
        numbering = layout.numbers
        lines = {m.number: m.line() for m in layout.markers if m.anchor}
        for number, points in lines.items():
            if any(abs(x0 - x1) > 1e-6 and abs(y0 - y1) > 1e-6 for (x0, y0), (x1, y1) in zip(points, points[1:])):
                raise SystemExit(f"{where}: line {number} is diagonal.")
        for (a, line_a), (b, line_b) in combinations(lines.items(), 2):
            if LineString(line_a).intersects(LineString(line_b)):
                raise SystemExit(f"{where}: lines {a} and {b} cross.")
        for a, b in combinations(layout.markers, 2):
            if ((a.x - b.x) ** 2 + (a.y - b.y) ** 2) ** 0.5 < 2 * RADIUS:
                raise SystemExit(f"{where}: numbers {a.number} and {b.number} overlap.")
    drawings = {render_detail(resolve_detail(record), lang).split('<g id="drawing">')[1].split('<g id="legend">')[0] for lang in LANGS}
    if len(drawings) != 1:
        raise SystemExit(f"{record['id']}: the drawing must not contain text in one language.")

sill = next(r for r in dataset["construction_details"] if r["id"].endswith("/window-sill-masonry-etics"))


def detail_variant(change):
    record = copy.deepcopy(sill)
    change(record, {part["key"]: part for part in record["parts"]})
    return record


for label, expected, change in (
    ("a gap in a function path", "IFN-AIRTIGHT: gap", lambda r, p: p["inner_tape"]["path"].pop()),
    ("an overlap", "overlap", lambda r, p: p["sash"].update(bottom="frame.top - 0.01")),
    ("an unknown layer", "unknown layer", lambda r, p: p["frame"].update(left="wall.brick.left")),
    ("a circular reference", "circular reference", lambda r, p: p["frame"].update(left="frame.right - 0.08", right="frame.left + 0.08")),
    ("a dimension outside its limit", "below the minimum", lambda r, p: r["dimensions"][2].update(min=0.05)),
    ("an assembly with both stacking edges", "exactly one of", lambda r, p: r["assemblies"][0].update(right=0.3)),
):
    record = detail_variant(change)
    if not is_valid("construction_details", record):
        raise SystemExit(f"Compiled JSON Schema must accept the test detail with {label}.")
    if not any(expected in message for message in detail_errors(record)):
        raise SystemExit(f"Detail check must report {label}.")
jamb = next(r for r in dataset["construction_details"] if r["id"].endswith("/window-jamb-timber-frame"))
for label, expected, change in (
    ("members wider than their spacing", "spacing must exceed", {"spacing": 0.05}),
    ("a layer without members in it", "no member lies within", {"edge_at": "wall.top", "spacing": 5}),
):
    record = copy.deepcopy(jamb)
    next(l for a in record["assemblies"] if a["key"] == "wall" for l in a["layers"] if l["key"] == "frame")["members"].update(change)
    if not is_valid("construction_details", record) or not any(expected in message for message in detail_errors(record)):
        raise SystemExit(f"Detail check must report {label}.")
record = copy.deepcopy(jamb)
record["functions"].append({"function": "IFN-THERMAL", "path": ["cladding.gap"]})
if not any("is air" in message for message in detail_errors(record)):
    raise SystemExit("Detail check must report a function fulfilled by air.")
for label, change in (
    ("unknown material", lambda r, p: p["frame"].update(material="wood")),
    ("malformed expression", lambda r, p: p["frame"].update(left="wall.left * 2")),
    ("malformed detail type", lambda r, p: r.update(detail_type="window sill")),
    ("unknown field", lambda r, p: p["frame"].update(color="red")),
):
    if is_valid("construction_details", detail_variant(change)):
        raise SystemExit(f"Compiled JSON Schema must reject a detail with {label}.")

print("Construction details OK: examples resolve at all parameter limits, broken variants are reported")

component_ids = {record["id"] for record in dataset["components"]}
room_type_ids = {record["id"] for record in dataset["room_types"]}
goal_level_ids = {level["id"] for record in dataset["project_goals"] for level in record.get("levels") or []}
option_ids = {option["id"] for record in dataset["usage_scenarios"] for option in record.get("options") or []}
for record in dataset["components"]:
    for part in record.get("parts") or []:
        if part["component"] not in component_ids:
            raise SystemExit(f"{record['id']}: part references unknown component {part['component']}.")
    for message in parameter_reference_errors(record):
        raise SystemExit(message)
seen = set()
for record in dataset["room_types"]:
    for configuration in record["configurations"]:
        for key in ("equipment", "openings"):
            for item in configuration.get(key) or []:
                if item["id"] in seen:
                    raise SystemExit(f"duplicate {key} id {item['id']}.")
                seen.add(item["id"])
                for component in item["components"]:
                    if component not in component_ids:
                        raise SystemExit(f"{item['id']}: unknown component {component}.")
                for condition in (item.get("when"), item.get("unless")):
                    for level in (condition or {}).get("project_goal_levels") or []:
                        if level not in goal_level_ids:
                            raise SystemExit(f"{item['id']}: unknown project goal level {level}.")
                    for option in (condition or {}).get("scenario_options") or []:
                        if option not in option_ids:
                            raise SystemExit(f"{item['id']}: unknown scenario option {option}.")
                connects_to = item.get("connects_to")
                if key == "openings":
                    if len(connects_to) != 1:
                        raise SystemExit(f"{item['id']}: connects_to takes exactly one of relationships, room_types, exterior.")
                    for room_type in connects_to.get("room_types") or []:
                        if room_type not in room_type_ids:
                            raise SystemExit(f"{item['id']}: unknown room type {room_type}.")

print("Example references OK: components, equipment, openings")

# Product sheets: one sheet per classification code, id derived from the code.
seen_codes = set()
for record in dataset["product_sheets"]:
    code = record["product_classification"]["classification_code"]
    if code in seen_codes:
        raise SystemExit(f"{record['id']}: duplicate product sheet for {code}.")
    seen_codes.add(code)
    if record["id"] != f"pragmaticbim:product/{code.lower()}":
        raise SystemExit(f"{record['id']}: id must be pragmaticbim:product/{code.lower()}.")
    if "definition" in record:
        raise SystemExit(f"{record['id']}: the short definition stays in the data contract.")

print("Example references OK: product sheets")
PY

# Solution schema: compiles, and every example project passes its checks.
python - <<'PY'
from pathlib import Path

import yaml

solution = yaml.safe_load(Path("schema/solution.linkml.yaml").read_text(encoding="utf-8"))
kinds = set(solution["enums"]["ContextKindEnum"]["permissible_values"])
for required in ("perimeter", "parcel", "envelope", "building", "level"):
    if required not in kinds:
        raise SystemExit(f"ContextKindEnum must include {required}.")
envelope = solution["enums"]["ContextKindEnum"]["permissible_values"]["envelope"]
if envelope.get("meaning"):
    raise SystemExit("envelope meaning must stay unset until the data-contract class is confirmed.")

attrs = solution["classes"]["SpatialContext"]["attributes"]
for required in (
    "parent_site",
    "parent_envelope",
    "outline",
    "base_elevation",
    "height",
    "storeys",
    "basement_levels",
):
    if required not in attrs:
        raise SystemExit(f"SpatialContext is missing {required}.")
if attrs["basement_levels"].get("ifabsent") != "int(0)":
    raise SystemExit("basement_levels must default to 0.")

rules = solution["classes"]["SpatialContext"].get("rules") or []
if not any("envelope" in (r.get("description") or "").lower() for r in rules):
    raise SystemExit("SpatialContext needs a rule that an envelope requires parent_site, outline and height.")

envelope_example = Path("examples/solutions/site/contexts/envelope-a.yaml")
if not envelope_example.exists():
    raise SystemExit(f"missing {envelope_example}")
building = yaml.safe_load(
    Path("examples/solutions/authored/contexts/building-a.yaml").read_text(encoding="utf-8")
)
if building.get("parent_envelope") != "envelope/a":
    raise SystemExit("building-a.yaml must point parent_envelope at envelope/a.")

# Solution box + bubbles / multi-solution layout
elementplan = yaml.safe_load(Path("schema/elementplan.linkml.yaml").read_text(encoding="utf-8"))
for enum_name, values in (
    ("SolutionScopeEnum", {"project", "site", "building", "unit"}),
    ("SolutionStepEnum", {"form", "access", "grid", "units", "spaces"}),
):
    got = set(elementplan["enums"][enum_name]["permissible_values"])
    if got != values:
        raise SystemExit(f"{enum_name} must permit exactly {sorted(values)}.")
for class_name in ("SolutionDimension", "SolutionOption", "SolutionParameter"):
    if class_name not in elementplan["classes"]:
        raise SystemExit(f"missing {class_name}")
if "solution_dimensions" not in elementplan["classes"]["ElementplanDataset"]["slots"]:
    raise SystemExit("ElementplanDataset is missing solution_dimensions.")
if not list(Path("examples/solution-dimensions").glob("*.yaml")):
    raise SystemExit("examples/solution-dimensions must contain catalog records.")

for class_name in ("Bubble", "LevelOutline", "UnitTypeAnswer", "SolutionInfo"):
    if class_name not in solution["classes"]:
        raise SystemExit(f"solution schema missing {class_name}")
for enum_name in ("OutlineKindEnum", "SolutionSourceEnum", "SolutionStatusEnum"):
    if enum_name not in solution["enums"]:
        raise SystemExit(f"solution schema missing {enum_name}")

for required in ("authored", "entry-01", "site", "bestand"):
    if not (Path("examples/solutions") / required).is_dir():
        raise SystemExit(f"missing examples/solutions/{required}/")
for slug in ("authored", "entry-01", "bestand"):
    if not (Path("examples/solutions") / slug / "solution.yaml").exists():
        raise SystemExit(f"missing examples/solutions/{slug}/solution.yaml")
if (Path("examples/solutions/site/solution.yaml")).exists():
    raise SystemExit("site must not have solution.yaml")

print("Schema contract OK: envelope context kind and slots")
print("Schema contract OK: solution box, bubbles, multi-solution layout")

# Jurisdiction validation: uppercase rejected; overlapping room-type configs rejected.
import re
from datetime import date

jur_pat = re.compile(r"^(general|[a-z]{2}(-[a-z0-9]{1,3})?)$")
for bad in ("CH", "ch-ZH", "switzerland"):
    if jur_pat.match(bad):
        raise SystemExit(f"jurisdiction pattern must reject {bad!r}")
for good in ("general", "ch", "de", "ch-zh", "ch-be"):
    if not jur_pat.match(good):
        raise SystemExit(f"jurisdiction pattern must accept {good!r}")

# Overlapping validity for same room type + jurisdiction
room_types = [
    yaml.safe_load(p.read_text(encoding="utf-8"))
    for p in sorted(Path("examples/room-types").glob("*.yaml"))
]


def intervals(conf):
    start = conf.get("valid_from") or "0001-01-01"
    end = conf.get("valid_until") or "9999-12-31"
    return start, end


def overlaps(a, b):
    return a[0] <= b[1] and b[0] <= a[1]


def is_editioned(conf):
    return bool(conf.get("edition") or conf.get("valid_from") or conf.get("valid_until"))


for rt in room_types:
    by_jur: dict = {}
    for conf in rt.get("configurations") or []:
        if not is_editioned(conf):
            continue  # size/quality alternatives coexist under the same jurisdiction
        for j in conf.get("jurisdiction") or ["general"]:
            by_jur.setdefault(j, []).append(conf)
    for j, confs in by_jur.items():
        for i, left in enumerate(confs):
            for right in confs[i + 1 :]:
                if overlaps(intervals(left), intervals(right)):
                    raise SystemExit(
                        f"{rt['id']}: configurations {left['id']} and {right['id']} "
                        f"overlap for jurisdiction {j}"
                    )

# Parameter-set coverage on solution options
for path in sorted(Path("examples/solution-dimensions").glob("*.yaml")):
    dim = yaml.safe_load(path.read_text(encoding="utf-8"))
    for opt in dim.get("options") or []:
        sets = opt.get("parameters") or []
        if not sets or isinstance(sets, dict):
            continue
        by_j = {
            (e.get("jurisdiction") or "general"): set((e.get("values") or {}))
            for e in sets
        }
        all_keys = set().union(*by_j.values()) if by_j else set()
        general = by_j.get("general")
        countries = {j: ks for j, ks in by_j.items() if j != "general" and "-" not in j}
        for key in all_keys:
            ok = (general is not None and key in general) or (
                bool(countries) and all(key in ks for ks in countries.values())
            )
            if not ok:
                raise SystemExit(f"{opt['id']}: parameter {key} missing from general/country sets")

print("Validation OK: jurisdiction pattern, config overlap, parameter sets")

# Requirements + SHACL generator
import subprocess
import sys

elementplan = yaml.safe_load(Path("schema/elementplan.linkml.yaml").read_text(encoding="utf-8"))
for class_name in (
    "Requirement", "RequirementCondition", "RequirementCase", "RequirementSource",
    "RequirementSubject", "RequirementTarget", "Regulation", "DerivedValue",
):
    if class_name not in elementplan["classes"]:
        raise SystemExit(f"missing {class_name}")
for class_name in ("Rule", "RuleCondition", "RuleCase", "RuleSource"):
    if class_name in elementplan["classes"]:
        raise SystemExit(f"{class_name} was replaced by Requirement; remove it.")
for enum_name in (
    "RequirementKindEnum", "RequirementSeverityEnum", "RequirementStatusEnum",
    "RequirementSourceKindEnum", "BuildingHeightCategoryEnum",
):
    if enum_name not in elementplan["enums"]:
        raise SystemExit(f"missing {enum_name}")
for slot in ("requirements", "regulations"):
    if slot not in elementplan["classes"]["ElementplanDataset"]["slots"]:
        raise SystemExit(f"ElementplanDataset is missing {slot}.")
if len(list(Path("examples/requirements").glob("*.yaml"))) < 2:
    raise SystemExit("examples/requirements needs at least two Wohnen requirements.")
if list(Path("examples/rules").glob("*.yaml")):
    raise SystemExit("examples/rules was renamed to examples/requirements.")
if not list(Path("shacl/patterns").glob("*.json")):
    raise SystemExit("shacl/patterns is empty.")

subprocess.check_call([sys.executable, "scripts/generate_shacl.py"])
generated = Path("shacl/generated/fr-wh-01.ttl")
if not generated.exists() or "sh:NodeShape" not in generated.read_text(encoding="utf-8"):
    raise SystemExit("generate_shacl.py must write shacl/generated/fr-wh-01.ttl with a NodeShape")
print("Schema contract OK: Requirement class and SHACL generation")
PY
gen-json-schema schema/solution.linkml.yaml > /dev/null
echo "Solution schema OK: compiles to JSON Schema"
python scripts/check_solution.py examples/solutions/site
for project in examples/solutions/*/; do
  name="$(basename "$project")"
  if [[ "$name" == "site" ]]; then
    continue
  fi
  python scripts/check_solution.py "$project"
done

echo "Schema check passed."
