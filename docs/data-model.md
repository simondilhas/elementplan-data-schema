# Target data model: template, project, solution

Status: **proposal**, for discussion before the open schema and app issues are worked. Tracked in #24.

This note describes where Elementplan data lives and in which shape. Most of today's logic stays: the catalog copy pinned with `master_version`, upgrades on a preview branch, the derived programme tree, one record per file in solutions, and the SHACL rule checks. What changes is where answers are stored and how many shapes a requirement takes.

## Rules

1. **The template says what can apply.** It is the catalog, copied into each project repo and pinned with `master_version`. A project does not edit it.
2. **Git holds only what a person decided or stated.** That means picks, stated requirements and deviations.
3. **Anything that can be computed is build output, not stored.** Activated workflows, the room programme tree, the effective requirement set and the IDS are built from the stored files.
4. **One file per decision.** A list that answers one question (uses, regulations) is one file.
5. **References point one way:** solution → requirements → template.
6. **Metadata is separate from content.** `project.yaml` and `solution.yaml` say what the folder is, not what is in it.

## Layout

The template stays at the repo root, as today; everything project-specific goes under `project/`, with two subfolders. Master template repos keep their layout: a master is the same tree without `project/`.

```text
README.md  .github/  assets/
domains/  project_goals/  uses/  room_types/  usage_scenarios/   template copy at master_version,
workflows/  elements/  values/  rules/  phases/  …               written only by template sync and upgrade
project/
  project.yaml            metadata: name, client, number, template pin, languages,
                          placement (LV95), jurisdiction — the only project record
  requirements/           everything given to the design
    vision.yaml           the client's guiding sentence
    site/                 parcel, perimeter, confirmed envelope, site facts
    goals/  scenarios/  configurations/  units/       picks, one file each
    uses.yaml  regulations.yaml  building.yaml        picks that are one list or one set
    stated/               budget, dates, brief items, site rules (Requirement records)
    catalog/              the project's own catalog records and full copies, in the template's
                          folder names (room_types/, uses/, usage_scenarios/, …)
    programme/            programme items (same id for every variant)
    brief.yaml            brief notes, layout and variants
  solutions/
    <slug>/
      solution.yaml       metadata: source, author, status
      decisions/<dimension>.yaml   solution-box answers
      spaces/ units/ openings/ equipment/ zones/ systems/ overrides/   design records, one per file
```

In one sentence: `requirements/` is what the design has to meet, `solutions/` is what a design offers.

- Everything outside `project/` is template. A template sync writes only the template folders and never touches `project/`.
- The project's own catalog records (`local:use/…`, `local:room/…`, `local:scenario/…`) and full copies of template records live in `project/requirements/catalog/`, in the same folder names as the template, so one parser reads both. A record there with `based_on` is a deviation; one without is the project's own.
- `project/project.yaml` replaces both today's root `project.yaml` and the Project record in `solutions/site/project.yaml`.
- `site` is project data, not a reserved solution slug. An envelope computed from parcel and rules is build output until someone confirms it; then it is a given in `requirements/site/`.
- `context.yaml` splits into records under `requirements/site/`; as a first step it may move there as one file.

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
# project/requirements/catalog/room_types/schlafzimmer.yaml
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
- Solutions and goals are not in production yet, so these changes need no backward compatibility: `selection.yaml`, per-solution `programme/` and the reserved `site` slug are replaced directly.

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

## Existing projects

The 50+ project repos in production use the template folders (elements, attributes, workflows, models, and the IDS and IDP built from them). Those folders do not move. Per repo, one migration commit:

- moves `project.yaml` to `project/project.yaml`;
- moves `vision.yaml` and `context.yaml` into `project/requirements/`;
- turns answer keys in `project.yaml`, where a project has them, into files;
- moves own records (`local:…`) out of the template folders into `project/requirements/catalog/`.

A dry run lists, per tenant, each repo with its layout, answer keys, own records, open branches and open pull requests before anything moves. Open pull requests are merged or closed first; the script migrates `main` and the draft branches. Until every repo is migrated, the app reads both layouts and recognises the new one by `project/project.yaml`. Old release tags keep the old paths; comparisons with an old release read its published output.

## Order

1. Agree this note.
2. Path constants in elementplanV4 (`PROJECT_ROOT`, requirements and solutions folders, the project file), still pointing at today's places: no behaviour change.
3. Storage change: picks and solution decisions as files under `project/` (#18 without its budget part, #19, #21, #22 with `min_area` kept for now, #23; elementplanV4 #445–#448, #452, #453).
4. Site givens and the single project record under `project/`.
5. One migration commit per existing repo.
6. `Requirement` class and full-copy deviations; then adjust #18 (budget part), #20 and elementplanV4 #449, #450, and move `ProgrammeItem.min_area` into requirements.
