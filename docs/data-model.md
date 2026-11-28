# Target data model: template, project, solution

Status: **proposal**, for discussion before the open schema and app issues are worked. Tracked in #24.

This note describes where Elementplan data lives and in which shape. Most of today's logic stays: the catalog copy pinned with `master_version`, upgrades on a preview branch, the derived programme tree, one record per file in solutions, and the SHACL rule checks. What changes is where answers are stored and how many shapes a requirement takes.

## Rules

1. **The template says what can apply.** It is the catalog, copied into each project repo and pinned with `master_version`. A project does not edit it.
2. **Git holds only what a person decided or stated.** That means picks, stated requirements and deviations.
3. **Anything that can be computed is build output, not stored.** Activated workflows, the room programme tree, the effective requirement set and the IDS are built from the stored files.
4. **One file per decision.** A list that answers one question (uses, regulations) is one file.
5. **References point one way:** solution → project → template.
6. **Metadata is separate from content.** `project.yaml` and `solution.yaml` say what the folder is, not what is in it.

## Layout

```text
project.yaml                  metadata: name, client, number, template pin, languages, country, phase model
vision.yaml, context.yaml, brief.yaml
<template folders>            catalog copy at master_version (project_goals/, room_types/, rules/, workflows/, …)
requirements/
  goals/  scenarios/  configurations/  units/      picks, one file each
  uses.yaml  regulations.yaml  building.yaml       picks that are one list or one set
  stated/                                          requirements the client or the brief adds
  room-types/                                      deviations: full copies of template room types
  programme/                                       programme items (same id for every variant)
solutions/
  site/                       shared givens: project record, parcel, envelope
  <slug>/
    solution.yaml             metadata: source, author, status
    decisions/<dimension>.yaml   solution-box answers
    spaces/ units/ openings/ …   design records, one per file
```

## Three kinds of project content

### Picks: activation by existence

A pick is a file that exists. `requirements/goals/kosten-budgetsensitivitaet.yaml` naming `kosten-mittel` means that level applies; `requirements/configurations/schlafzimmer.yaml` means that configuration applies. Deleting the file removes the pick.

What a pick activates (workflows, performance targets, room types) is not copied into the project. It follows from the pick at build time, so changing a level changes everything downstream without files to clean up.

In a graph or database projection, a pick is a relation (project → selects → level), not a content row.

### Stated requirements

What the client or the brief adds on top of the template: a budget cap, a handover date, "12 Klassenzimmer à 72 m²", an Ausnützungsziffer from the BZO. They are `Requirement` records (below) with `origin` `brief`, `client` or `regulation` and a source citation.

### Deviations: full copies

When the project changes a template record (today mainly a room type and its configurations), the project gets a **full copy**, not a patch:

```yaml
# requirements/room-types/schlafzimmer.yaml
id: local:room/schlafzimmer
based_on: pragmaticbim:room-type/schlafzimmer
based_on_version: v1.3.1      # master_version at copy time
based_on_hash: 9f3c…          # hash of the template record at copy time
configurations: [...]         # complete, same class as in the template
```

- A full copy never changes because the template changed. Silent changes are excluded.
- `based_on_version` and `based_on_hash` let the upgrade preview list copies whose template has changed since, with a diff. Per copy, the reviewer keeps it, takes the template version, or merges by hand; the decision is a commit.
- A room that differs in one unit becomes its own copy with its own id, and that unit's room row points at it. The patch classes and the three-level precedence (unit > project > template) go away.
- Default is **copy on deviation**: only changed records are copied. A **freeze** action at a milestone (e.g. a signed Bestellung) can copy every activated record, so the project becomes self-contained.

## One `Requirement` class

Today a checked statement has at least seven shapes:

| Today | Becomes |
|---|---|
| `Rule` (norm rules, SHACL) | `Requirement` with `cases`, `origin: regulation`, `check.pattern` |
| `site/rules.yaml` of the site skill (no schema yet) | `Requirement` on `project` or a zone/edge, `origin: regulation`, source with quote |
| Brief room programme (`area_each_m2`, free-text requirements) | `ProgrammeItem` (room type, count) plus `Requirement` records, `origin: brief` |
| `ProgrammeItem.min_area` | `Requirement` on the item's room type, `origin: brief` |
| `RoomTypeConfiguration.restrictions`, `OptionSize.size_restrictions`, `RoomRelationship.max_distance` | stay in the configuration (the generator reads them there); the checker reads them as requirements, they are not stored twice |
| `PerformanceTarget` on goal levels | `Requirement` in the template; the level activates it |
| Budget and client dates | `Requirement` on `project` (`TargetCost` maximum, `HandoverDate` …); the `ePset_ProjectRequirement` pset is the IFC export |

Shape:

```yaml
id: pragmaticbim:requirement/fr-wh-01
applies_to: {element: pragmaticbim:element/architecture-wall-interior-loadbearing}   # or room_type, use, project, zone
when: {adjacent_room_types: [pragmaticbim:room-type/treppenhaus], fire_protection_concept: structural}
property: FireRating          # IFC property, quantity (NetFloorArea) or law parameter (Ausnützungsziffer)
operator: equals              # equals | minimum | maximum | range | present
cases:                        # or a single value + unit
  - {when: {building_height_category: low}, value: REI 30}
  - {when: {building_height_category: medium}, value: REI 60}
source: {norm: VKF BSR 15-15, clause: "3.7.1", edition: BSV 2015}   # or {document, page, quote}
origin: regulation            # regulation | catalog | brief | client
severity: violation
review_status: confirmed
check: {pattern: adjacent-space-attribute}   # optional; hand-written shacl as escape hatch
```

It maps onto the data contract's `Requirement` (`applies_to_entities`, `requirement_property_key`, `target_operator`, `target_value_*`, `target_unit`, `source_artifact`), so an export needs no mapping per class. One check engine and one report format then serve norms, brief, client and site rules.

Not merged:

- **Picks.** They choose which requirements apply.
- **Room configurations as generator templates.** Equipment, openings and placement stay in the configuration.
- **IDS attribute presence** (attribute needed in a phase). It fits as `operator: present`, but the attribute catalog stays as authored for now and is converted at build time.

## Solutions

- `decisions/<dimension>[@<node>].yaml` replaces `selection.yaml`: one file per solution-box answer.
- Goal levels, options, sizes and counts are not repeated in a solution; every variant is checked against the same project requirements.
- Programme items are project data (`requirements/programme/`), so entries can be compared item by item.

## Build output

Built at publish or on demand, never committed:

- the effective requirement set: template requirements activated by picks, plus stated requirements, with deviations replacing their template records;
- the room programme tree, activated workflows, IDS;
- `requirements.json` and `solutions.json` for the viewer;
- later, a database or graph projection: one row per file, one relation row per reference (with a path for references inside a body), rebuilt per commit from the changed files.

## Open questions

1. Template folder name for requirements: keep `rules/` or rename to `requirements/` (which would collide in name, not in place, with the project folder).
2. Whether configuration minimums move into `Requirement` records later or stay a generator-side shorthand.
3. Zone and edge targets for site rules: geometry reference format.
4. A data contract class for decisions, or picks stay relations only.
5. Freeze: an explicit action, or automatic at a phase milestone.

## Order

1. Storage change, no behaviour change: picks and solution decisions into files (#18 without its budget part, #19, #21, #22 with `min_area` kept as it is for now, #23; elementplanV4 #445–#448, #452, #453).
2. Agree this note.
3. `Requirement` class and full-copy deviations; then adjust #18 (budget part), #20 and elementplanV4 #449, #450, and move `ProgrammeItem.min_area` into requirements.
