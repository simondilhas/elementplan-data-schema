# pragmaticBIM Elementplan Schema

This repository contains the standalone LinkML schema for pragmaticBIM Elementplan data.

This schema is used in the `elementplan.pragmaticbim.ch` app as well as in the requirements editor. It is the catalog contract for programme, BIM delivery, products and construction methods, checkable requirements (SHACL), and — in a sibling schema — authored or imported solutions.

```text
Elementplan catalog                         Solution (authoring / import)
─────────────────                           ─────────────────────────────
goals → workflows → elements/attributes     decisions, spaces, envelopes
uses → scenarios → room types → components  bubbles / outlines, overrides
products → construction methods             solution-box dimensions
requirements → regulations → SHACL          IFC import / plan scan / generators
```


## Philosophy

Elementplan structures BIM information requirements as a chain from intent to technical detail:

```text
Project goals  →  Ausprägungen (levels + complete workflow sets)  →  Workflows  →  BIM requirements
     why              how deep / which AWFs                            how              what
```

Beside that chain, usage scenarios describe how the building is used:

```text
Scenario (need)  →  Option  →  Size  →  Room-type graph  →  Configuration
                          how        how big       consequence       explicit form
```

Products and construction methods sit on the delivery side of the same catalog: what is specified, and how it is built on site. Checkable `Requirement` records (with optional SHACL) state what must be true of rooms, elements or equipment — distinct from Element attributes (IDS information requirements).

- **Usage scenarios (`UsageScenario`)** are first-class catalog records: one need, such as Wohnen mit Aussenbezug, with the inline `options` that meet it. Optional string `tags` such as `wohnen` and `aussenraum` provide filtering and presentation grouping without a separate Topic entity.
  - The "kein" option adds no room types and is marked `exclusive: true`. A scenario with a "kein" option is optional; one without is mandatory.
  - One option is chosen, unless `allows_multiple` is true. An `exclusive` option excludes every other option of its scenario.
  - With a single option and no "kein", the question is skipped and the option applies.
- **Scope and uses.** Functional requirements follow the hierarchy Project → Use → Unit type; buildings are optional tags. **Uses (`Use`)** such as Wohnen or Arbeit are catalog records. Every scenario states the required `scope` it is answered on (`ScopeLevel`):
  - `project`: once for the whole project, for example a shared waste room.
  - `use`: once per use of the project.
  - `unit`: once per unit type. A unit scenario applies to a unit type when the unit type's use is in the scenario's `uses`.

  `uses` lists the uses a scenario applies to; omit it to apply to every use. A scenario such as Abfall entsorgen can list several uses, so a mixed-use project answers it once instead of once per use. The answers live in the project, per scope node (project, use, unit type). `use` is a deprecated single-value alias of `uses`, kept for one release; do not set both.

  A use names its Bezugsgrösse in `reference_quantity` (for example the number of workstations, with an optional `unit` such as m²); the project records the value. `typical_levels` lists the project goal levels a project with this use usually chooses. They are suggestions, not rules. `use_kind` is `main` (selected by the project) or `support` (Keller, Technik, Parkierung — always present, never selected). Optional `classifications` and `uri` link external schemes and definitions.
- **Options (`ScenarioOption`)** answer *how*. `adds` names the room or container types produced by the option. `target` is the container receiving added rooms (for example, Wohnung); omit it for building-level rooms. On a `unit` scenario, an omitted `target` means the unit type being answered. `excludes` names incompatible options or room types. The rule is symmetric: declare it on one side only, and the app reads it in both directions. Optional `project_goal_levels` names the goal levels this option suits, the same way a room configuration does; omit it when the option does not follow a goal. A chosen level can then select among the options.
- **Sizes (`OptionSize`)** are the ordered grades of an option (small, medium, large; `sort_order` is the ordinal). Each size's `requirements` link spatial `Requirement` records (`subject.room_types` plus `target.min_area`, `min_height`, `min_length`, `min_width`), because one option can produce several rooms; this is the same link pattern as `Equipment`. The size question is asked when the chosen option has `sizes`.
- **Room types (`RoomType`)** form one graph. `room_type_kind: room` marks a functional room; `room_type_kind: container` marks a composition such as Wohnung. `contains` is composition, while `extends` specializes a more general room type. This replaces the separate UnitType catalog. `legacy_ids` keeps old `unit-type/*` identifiers resolvable during migration. A container is a unit type and lists exactly one use in `uses`. `default_scope` places a room on the `site`, in the `building`, or in a `unit` (`dwelling` is a deprecated alias of `unit`). `activity` and `room_name` reference the external activity and room-name vocabularies.
- **Room relationships** are directed option-specific edges (`from_room_type` → `to_room_type`). An optional `name` labels an edge and `max_distance` limits it in metres.
- **Equipment and openings** say what a room contains and how it is reached and lit. Each `RoomTypeConfiguration` may list `equipment` and `openings`; both reference **components** and leave position to a generator.
  - A **component (`Component`)** is a parametric geometry template for one placeable object: fixture, furniture, device space, plant item, door, window or clearance. `element` names the element whose applicability the placed object must satisfy. The component adds `parameters` (metres, keyed by name; `width` runs along the host wall), `clearances` that must stay free, `placement` rules, `connections` and optional `parts`.
  - An **equipment item (`Equipment`)** lists allowed `components` (the generator picks one) and a `quantity`. A quantity is an integer or an `ItemQuantity` with `min`/`max`/`default`; with `per` the count scales with the room, for example one desk per 6 m² of net floor area. `params` narrows component parameters for this room type. `when` and `unless` switch the item by project goal level or scenario option. `requirements` link the `Requirement` records the item must satisfy; placement constraints (`target.placement_relation`, `placement_target`, `placement_distance`, …) live on the Requirement, not on the row.
  - An **opening (`Opening`)** is declared by the room it leads into. `connects_to` takes exactly one of `relationships: incoming` (neighbours from the selected options' `room_relationships`), `room_types`, or `exterior: true`. A daylight opening with `quantity.min: 0` can name a `fallback`. Like equipment, an opening links placement constraints through `requirements`.
- **Option quantities.** An option may name a count question in `quantity` (for example the number of bicycle spaces); the app stores the answer.
- **How much lives in the app.** The schema is a catalog. The app stores counts for chosen container and room types.
- Every room type has at least one explicit `configuration`. A `RoomTypeConfiguration` contains its complete presets; configurations do not inherit or merge. A `RoomType` is a recipe (Raumbuch): minimum dimensions live on spatial `Requirement` records (`subject.room_types` + `configuration`, `target.min_*`), not on the room type or its configurations.
- **External boundary:** IFC entities/properties and schema.pragmaticbim.ch classifications are referenced by stable identifiers. They are not reproduced as programme classes or controlled-vocabulary hierarchies.
- This programme chain sits beside project goals. It does not replace the workflow “Szenarienentwicklung”, which is urban design variants, not a usage need.
- **Project goals** define *why* information is needed. `group` is the section of the goals step the goal is asked in (`ziele` or `rahmenbedingungen`). `uses` names the uses the goal applies to; omit it for a general goal asked in every project.
- **Ausprägungen (`ProjectGoalLevel`)** are ordered levels of a goal (e.g. grosszügig → mittel → sensitiv). `sort_order` is the ordinal. Each level’s `activated_workflows` is the **complete set** of workflows activated when that level is selected. Higher levels list lower-level workflows explicitly (copied on save).
- **Level selection:** choosing a level activates that level’s stored `activated_workflows` list. One level is chosen per goal unless the goal sets `allows_multiple: true` (default false), as Zertifizierung does so that Minergie-ECO and SNBS Hochbau can be combined. An `exclusive` level such as "Keine" is never combined with another level. The picks live in the project; `goal_level_errors` in `scripts/validate_reference.py` checks them.
- **Boundary conditions:** a project goal with `is_boundary_condition: true` sets a Rahmenbedingung instead of an information goal. Its levels list `activated_room_types`, the complete set of container room types the level activates, and `activated_workflows` may stay empty. Counts live in the app. Levels may set `performance_targets` (default values on target attributes) and `implied_levels` (minimums on other goals). A boundary condition may also ask for `quantities` (e.g. Anzahl Wohnungen) instead of, or besides, levels.
- **Goals that define unit types:** a goal whose levels set `activated_room_types` (such as Wohnungsmix) defines the project's unit types. It is answered in Functional requirements, not in the goals step.
- **Workflows** define *how* those goals are realized in project practice.
- **Elements and attributes** define *what* must be delivered in the model (the technical IDS level). `Attribute.name` is the IFC property name (a string, e.g. `PredefinedType`), not a localized catalog title. Optional `regex` may be a string or `LocalizedText`. Optional `link_uid` is a legacy editor identifier.

Creating the technical IDS is hard work, but banal: properties, datatypes, phases, IFC mapping. The hard part is linking project goals to the requirements — making every attribute answer a real project purpose, not just fill a checklist.

The link from intent to workflows is `ProjectGoalLevel.activated_workflows` on the goal. Attributes still reference workflows (`needed_for_workflows`).

Project complexity / package tags (`workflow_group`) stay a **separate** axis from project goals: complexity tends to drive base coordination workflows; goals drive additional thematic workflows.

Optional `service_kind` on a workflow records whether it is a **Grundleistung** (`basic`) or a **besondere Leistung** (`special`). Omit it when the workflow is not yet classified. The badge is on the workflow, not on attributes: an attribute shows the kind of the workflows it is needed for.

### Placement conventions (components)

A generator reads a component in its own local axes. All lengths are metres, or the name of one of the component's own `parameters`, resolved to the value chosen for the placed instance.

```
            host wall (back)
  origin ●━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┓
         ┃                                 ┃
   left  ┃           component             ┃  right
         ┃         ── width ──▶           ┃
         ┃              │ depth            ┃
         ┃              ▼                  ┃
         ┗━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┛
                  front (room side)

       ▲ viewer: standing in front, facing the component
```

- **Axes.** The origin is the back-left corner. `width` runs along the host wall from left to right, `depth` away from the wall into the room, `height` upwards from the underside.
- **Left and right** are as seen standing in front of the component, facing it.
- **`host`.** `floor` needs no wall. `wall_face` has its back against one wall. `wall_corner` has its back against one wall and one side against a second; `width` runs along the back wall, `width_2` along the side wall. `wall_opening` cuts a wall; its front is the room that declares the opening.
- **`edge_kinds`** is required for every wall host and ignored for `floor`.
- **`side_distance_min`** applies to each side that does not stand against a wall (so not to the wall side of a `wall_corner`).
- **`axis_spacing_min`** is the minimum distance between the centre lines of two neighbouring placements of the same component id.
- **`elevation`** is the underside above finished floor, 0 when omitted. For a `wall_opening` it is the sill.
- **Openings.** Doors size the opening with `clear_width`/`clear_height`, windows with `width`/`height`. A `swing` clearance opens into the room that declares the opening.
- **Clearances.** `width` runs along the touched side, `depth` away from it. `offset` shifts the centre along the touched side: positive is to the right for `front`, `back` and `swing`, towards the front for `left` and `right`.
- **`max_distance_to_shaft`** is the straight-line plan distance from the component centre to the nearest shaft edge.
- **Mirroring.** A generator may mirror any component left to right. `left` and `right` clearances swap, offsets along `width` change sign, and a `wall_corner` component takes its side wall on the other side. Write one-sided components (WC transfer area, single bed) in one hand only; do not add a mirrored copy.

`make schema-check` and `validate_reference.py` reject negative lengths, malformed parameter names, wall hosts without `edge_kinds`, and parameter names the component does not define.

### Jurisdiction (country, canton, edition)

`jurisdiction` is a multivalued list of codes matching `^(general|[a-z]{2}(-[a-z0-9]{1,3})?)$`:

- `general` — everywhere (omit the field to mean the same)
- ISO 3166-1 alpha-2 country codes (lowercase), e.g. `ch`, `de`
- ISO 3166-2 subdivisions, e.g. `ch-zh`, `ch-be`

Uppercase is invalid. Do not mix `general` with codes.

**Matching.** A project in `ch-zh` matches `general`, `ch` and `ch-zh`, but not `ch-be`. The project stores its code on `Project.jurisdiction` (often from the parcel / ÖREB canton).

**Where it applies.** Workflow, Attribute, Model, Document, UsageScenario (as before), plus ProjectGoalLevel (e.g. Minergie `ch`, DGNB `de`), RoomTypeConfiguration (national min sizes), Component (module sizes), ConstructionMethod, ValueSet (explicit set wins over the attribute's jurisdiction), SolutionOption parameter sets, Requirement and Regulation (when present).

**Editions.** `edition`, `valid_from` and `valid_until` on ValueSet, RoomTypeConfiguration, Component, ConstructionMethod, Requirement and Regulation pin the norm edition. A solution may set `check_date` in `check.yaml` (default today); matching uses jurisdiction and that date. Two configurations of the same room type must not share the same jurisdiction with overlapping validity.

**Solution-box parameters.** Each option lists `{jurisdiction, values}` sets. Generators take the most specific match (`ch-zh` before `ch` before `general`). A parameter key used in one set must exist in the `general` set or in every country set of that option.

### Domains, models, and documents

**Domains** are the stable discipline grouping (e.g. Architecture, Building services). Requirements are ordered and filtered by domain.

**Models** are optional delivery units (Teilmodelle) under a domain (e.g. Room model, Architecture element model, Facade model under Architecture). They may be predefined in master templates and inherited or extended by projects. Each model links to exactly one domain (`domain`). Optional `included_elements` is the template/default element set used as IDP pretags. Optional `scheduled_milestones` is a list of milestone catalog ids (e.g. `"11:B"`) for when the container is delivered; omit the field or use `[]` if unscheduled. There is no inlined `milestones:` block inside the container YAML.

**Documents** have the same shape as models, for non-IFC containers (e.g. a 2D plan): a required parent `domain` and optional `included_elements` pretags. They may also be predefined in master templates and inherited or extended by projects. Optional `description` is short notes (distinct from `definition`, the catalog purpose). The class is the container type: Model vs Document; the IDP shows both as columns. Neither class carries content requirements or role assignments (audience, reviewer, responsible party, or approver).

### Classifications and document requirements

**Classifications** on Model and Document are `scheme + code` references to external vocabularies (`Classification`, same slot names as the [pragmatic BIM data contract](https://schema.pragmaticbim.ch/)): `classification_scheme` is the `dcterms:identifier` of the SKOS scheme published on schema.pragmaticbim.ch, `classification_code` its `skos:notation`. Expected schemes: `KBOBDocumentTypes2016` (KBOB/IPB Dokumenttypenkatalog, e.g. `V07100` Architekturplan) and `DocumentFunctionClassification` (e.g. `TEC-PLN`) on documents, `AbstractModelClassification` (e.g. `ARC`) on models. `code` (e.g. `ARC-DOC`) stays the pragmaticBIM-internal filename token and is not repeated in `classifications`. Vocabularies are not copied into this repository; codes are not validated against SKOS by the schema check.

**Document requirements** are the document analog of Element attributes, limited to file metadata. `metadata_requirements` lists what the file's own metadata must carry (revision index, status). Each `DocumentRequirement` has a required `name` and `needed_in_phases`, optional `needed_for_workflows`, `allowed_values`, `regex`, `status`, and `jurisdiction`, and no IFC datatype or `ifc_versions`. This closes the goal → workflow → requirement chain for document metadata: a requirement can be justified by a workflow the same way an attribute is. There is no content-requirement list.

**Product sheets (`ProductSheet`)** describe the abstract product classes that element attributes select (wall separator, floor covering, window connector and so on). The [pragmatic BIM data contract](https://schema.pragmaticbim.ch/) identifies the class: notation, a short definition of what it is, hierarchy, and crosswalks to KBOB, BKP and materials. The Reference describes it: a sheet carries `name` (German and English match the contract label), `product_classification` (scheme + code, e.g. `AbstractWallSeparatorProduct` / `SWP-MASONRY`), a required `tender_text`, and optional `application_notes`, `picture_link` and `attachment_link`. The definition is not repeated on the sheet. The id is `pragmaticbim:product/` plus the lower-case code, and there is one sheet per top concept; LCA layer concepts get none.

**Construction methods (`ConstructionMethod`)** describe how a product class is built on site. Distinct from `Workflow` (a BIM use case): a method is a Bauverfahren catalog template; progress on a placed element is not stored here. The id is `pragmaticbim:method/` plus an English kebab slug. `product` is the primary product sheet, `trade` the leading trade, `result` the element(s) delivered (may be empty), and `preconditions` are shared site gates defined in the Reference as `construction-methods/_site-gates.yaml`. The [data contract](https://schema.pragmaticbim.ch/classification/construction-method.html) publishes the generated SKOS index and product/element mappings; step prose lives in the Reference YAML.

  - **Steps (`MethodStep`)** run in execution order. Each step `requires` construction states and `produces` new ones. Every required state is either produced by an earlier step of the same method or listed in `preconditions`. States produced by one method can be required by another, so trades chain without naming each other.
  - A step may `adds_products` / `adds_elements` beyond the method's `result` (e.g. reinforcement, firestop), name other `trades` when the work is not the method's own trade, and carry a `checklist`, `tolerances` (`StepTolerance`: kind, optional deviation / regulation class) and an `inspection` hold point.
  - **`meets`** links `Requirement` records the step's output is checked against (e.g. acoustic or firestop requirements).
  - Example: `examples/construction-methods/drywall-partition-single-stud.yaml` (frame → reinforcement → board A → services hold → board B → firestop).

**Construction details (`ConstructionDetail`)** describe a standard detail at the interface between elements as a parametric 2D section that a solver can draw. See [Construction details](#construction-details).

### Construction details

One record is one detail type (`detail_type`, a `DT-*` notation of the data contract) with one combination of product classes. The record holds no drawing. It states which items exist, where their edges lie relative to each other, and which items fulfil each function.

| Block | Content |
| --- | --- |
| `view` | Cut (`vertical` or `horizontal`), scale and visible window |
| `parameters` | Lengths a project may change, with default, min and max |
| `assemblies` | Layered elements that run through the section: wall, cladding, slab, roof |
| `parts` | Single pieces at the junction: `block`, `polygon`, `sheet`, `fixing` |
| `functions` | Per interface function (`IFN-*`), the items that fulfil it, in order |
| `dimensions` | Dimensions to draw, with optional `min`, `max` and `requirement` |

```yaml
parameters:
  insulation_thickness: {default: 0.16, min: 0.10, max: 0.24, unit: m}
assemblies:
- key: cladding
  element: pragmaticbim:element/architecture-wall-cladding-exterior
  product: pragmaticbim:product/facp-render-etics-wdvs
  run: y                      # layers are stacked left to right
  right: wall.left            # position relative to another assembly
  bottom: view.bottom         # continues beyond the drawing
  top: wall.top
  layers:
  - {key: render, material: render, thickness: 0.01}
  - {key: insulation, material: insulation, thickness: insulation_thickness}
functions:
- {function: IFN-AIRTIGHT, path: [wall.plaster, inner_tape, frame]}
```

Rules:

- **Axes.** `x` runs to the right and `y` up, in metres. The exterior is on the left. The record chooses its origin.
- **Expressions.** A position is a number or a sum of numbers, parameter names and edges: `frame.left + 0.015`, `wall.top + joint`. Put a space on both sides of `+` and `-`. Edges are `left`, `right`, `bottom` and `top` of `view`, an assembly, a layer (`wall.masonry.right`) or a block. There is no multiplication, and circular references are errors, so every record has exactly one solution.
- **Assemblies.** `run: y` stacks layers from left to right and needs `bottom`, `top` and one of `left` or `right`. `run: x` stacks layers from top to bottom and needs `left`, `right` and one of `bottom` or `top`. A layer may end earlier or later than its assembly by setting its own edge in the run direction.
- **Members.** A layer with studs, rafters or battens names the infill as `material` and adds `members` with `material`, `width`, `spacing` and `edge_at`, the left or bottom edge of one member. They repeat in both directions. Give `members` only when the section cuts across them. Address them as `wall.frame.members`.
- **Overlaps.** Solid items must not overlap. An item that displaces another one names it in `cuts`. Sheets and fixings may cross other items.
- **Function paths.** Each item in a path must touch the next one, within 1 mm. `air` cannot fulfil a function.
- **Materials** are drawing tokens for hatch and colour, shared with `products/_build-ups.yaml` in the Reference. The product class carries the specification.

`scripts/detail_solver.py` resolves and checks a record. `scripts/draw_detail.py` draws it to scale as SVG and is the reference for other solvers:

```bash
python scripts/draw_detail.py DETAIL.yaml sill.svg --lang fr --set insulation_thickness=0.24 --reference PATH/TO/pragmaticbim-reference
```

Layout of the drawing:

- **Numbers.** Items are numbered, and the legend explains the numbers. The drawing itself holds no words, so it is the same in de, fr, it and en.
- **Order.** The legend groups items by component: walls from outside to inside, then slabs and roofs, then windows and other components, then joint material. Numbers follow this order and do not change with parameter values.
- **Position.** A number sits in its item where it fits. Otherwise a line leads to a number beside the drawing, on the side where it crosses less material. Lines have right angles and do not cross each other.
- **Dimensions.** Widths are below and heights on the left. A dimension with a `name` gets a letter that the legend explains.
- **Headings** are component names from `elements/` in the Reference. Without a Reference checkout the solver uses the element id.

Not covered yet: hollow steel profiles, curves, 3D corners, and several product variants in one record.

**Phases** are pickable catalogs (`Phase`): SIA codes, abstract stages, or other schemes, each with ordered `values` and nested milestones. **PhaseMapping** relates two catalogs (e.g. SIA → abstract) for display and phase-picker translation via `phases` and `milestones` source→target entries.

**Milestones** belong to a **Phase** (`Phase.milestones`): delivery moments with `kind` `B` (beginning), `M` (mid), or `E` (end), an optional `date`, and a phase code. Models and documents reference them only via `scheduled_milestones` ids (no `milestones:` block inside the container YAML). Attribute `needed_in_phases` and Element `needed_for_models` stay phase codes (when an attribute/element is required), distinct from when a container is delivered.

Element catalog membership is `needed_in_domain`. IDP assignment lives on the Element: `needed_in_models` (container IDs of models and documents) and `needed_for_models` (container id → phase ids). `included_elements` on Model/Document are pretags only, until a project-specific `needed_for_models` override exists.

For ordering, only the domain is relevant. In the project, the actual model or document matters — that is what is delivered and named.

### Requirements (→ SHACL)

A `Requirement` states "this must be true", aligned 1:1 with `pbs:Requirement` in the [pragmatic BIM data contract](https://schema.pragmaticbim.ch/). An unconditional requirement states its `target` directly (walls carry FireRating). A conditional one adds `when` and/or `cases` (if load-bearing next to a stairwell and medium height, FireRating is REI 60). There is no separate Rule class. Requirements are distinct from Element attributes (information requirements delivered in IDS) and do not drive room generation (RoomType stays the room recipe). One file per requirement under `requirements/`.

- **Kind and status.** `requirement_kind` names the `pbs:*Requirement` subclass (`performance`, `spatial`, `identification`, `material`, `regulatory`, `brief`, `deliverable`, `schedule`, `cost`). `requirement_status` is `draft`, `reviewed` (prose only, not yet formalized) or `checkable` (has a `target`, `cases`, `pattern` or `shacl`). `severity` is `violation` or `warning`.
- **`source`** gives provenance: `kind` (`norm`, `goal`, `owner`, `project`, `default`), and for norms a `regulation` (a `Regulation` record under `regulations/`), `clause` and `edition`. Top-level `edition` / `valid_from` / `valid_until` pin the edition for matching.
- **`subject`** names what is constrained: `elements`, `room_types`, `equipment_functions`, or an explicit `scope`.
- **`when`** holds conditions shared by all cases: project drivers (`project_goal_levels`, `scenario_options`) and model conditions (`building_height_category`, `fire_protection_concept`, `adjacent_room_types`, `separates_units`, element `attributes`, …). Omit it for unconditional requirements.
- **`target`** is a typed payload mirroring the `pbs:*Requirement` slots: `requirement_property_key` (+ optional IFC `attribute`), `target_operator`, `target_value`, `target_unit`, or spatial, material, regulatory, brief, deliverable, schedule and cost fields. **`cases`** are `when` + `target` branches (e.g. one per `building_height_category`).
- **Patterns** under `shacl/patterns/` are parameterised templates (`adjacent-space-attribute`, `separating-units`, …). `scripts/generate_shacl.py` writes plain W3C SHACL to `shacl/generated/*.ttl`.
- **Escape hatch:** set `shacl` to a hand-written `.ttl` and omit `pattern`.
- **`DerivedValue`** documents how condition inputs such as `building_height_category` are computed from the model (e.g. Height thresholds 11 m / 30 m).
- **Legacy.** `ProjectGoalLevel.performance_targets`, `PerformanceTarget` and `Attribute.verified_by` are deprecated; use a Requirement with `when.project_goal_levels` instead.

```bash
python scripts/generate_shacl.py
```

## Solution schema

`schema/solution.linkml.yaml` is the authoring layer next to the requirements: what is designed, or what exists. It imports the Elementplan schema, so every link to a room type, configuration or option points at a real catalog record.

```text
requirements (Elementplan)  →  solution (decisions)  →  generators  →  IFC, contract graph
                                      ↑
          authoring · IFC import (ifc2yaml) · plan scans
```

- **Decisions only.** A space stores its room type, configuration, outline or bubble and edge kinds. Equipment positions, walls and ducts are derived; a hand change to a derived item is an `Override` with a reason.
- **Three links to Elementplan.** `room_type` + `configuration` say what a record is, `fulfils` names the programme item it meets, `origin.option` names the scenario option that required it.
- **One format for every source.** `origin.kind` is `requirement`, `authored`, `survey`, `plan_scan` or `ifc_import`. `review_status` (`proposed`, `confirmed`, `rejected`, `superseded`) applies to a record or a single value. A bare value means confirmed; the long form `{value, source, review_status}` is for imported or uncertain values.
- **Programme items** have stable ids that are the same for every variant and competition entry, so entries can be compared item by item.
- **IFC data as delivered.** Imported records keep all IFC properties in an `ifc` bucket (`global_id`, `entity`, `psets`). `values` holds the mapped attributes.
- **Local geometry.** Outlines are in metres in the level frame; placements chain up to LV95 at the project.
- **Envelope context.** `kind: envelope` is the max building volume (Bauenvelope) on a parcel or perimeter. It carries `parent_site`, `outline`, `base_elevation`, `height`, optional `storeys` and `basement_levels` (default 0). Id pattern `envelope/<slug>`, file `contexts/envelope-<slug>.yaml`. A building may point at it with `parent_envelope`. Element defaults to `pragmaticbim:element/architecture-planning-constraint` with `values.Name: Bauenvelope`. A volume that steps back by storey is several envelope records.
- **One record per file**, stable ids (`space/2.03`, `door/2.01-2.03`, `envelope/a`), references pointing one way (child to parent, instance to type, zone and system to what they group or serve).

### Solution box

Strategic choices (access typology, grid, …) follow the same pattern as project-goal levels. Catalog rows live under `examples/solution-dimensions/`:

- **`SolutionDimension`**: one row (`scope` `project` | `site` | `building` | `unit`, optional `uses`, `step` for the generator, inline `options`).
- **`SolutionOption`**: one cell (`exclusive` for "Keine", `excludes` for cross-dimension conflicts, `parameters` as metres keyed by name).

Answers use `solution_options` (chosen option ids) and `open_dimensions` (left open on purpose). Project- and site-scope answers sit on `Selection`; building-scope on the building `SpatialContext`; unit-scope on `Selection.unit_type_answers` (one entry per container room type). A dimension with neither is unanswered.

### Bubbles and outlines

The Solution step works in two phases: topology then exact shapes.

- **`Bubble`**: centre (`x`, `y`) and target `area` in the level frame. A space or unit with a bubble and no outline is valid.
- **`Unit.outlines` / building `outlines`**: list of `{level, outline, outline_kind}` — one footprint per occupied level.
- **`outline_kind`**: `axis` (wall centre line; default for authored/generated) or `net` (usable interior edge; typical for IFC imports).
- **Net area of an axis outline**: inset every edge by half the wall thickness from the building's Bauweise answer (catalog in the reference). Bauweise option `parameters` are keyed by `EdgeKindEnum` values such as `wall_exterior`, `wall_party_wall`, `wall_interior`, `wall_shaft` (metres). If Bauweise is unanswered or open, net area is the min/max range over that row's options. Gross floor area comes from building `outlines`, never from spaces.
- **`adjacent_to`**: project-specific neighbours on spaces and units, on top of catalog `room_relationships`.

### Several solutions per project

```text
examples/solutions/site/       shared givens (Project, parcel, envelope); slug reserved
examples/solutions/<slug>/     one design or entry; must include solution.yaml
```

`SolutionInfo` (`solution.yaml`) carries `source` (`authored` | `generated` | `ifc_import` | `plan_scan`), optional `author` / `submitted_at` / `based_on`, and `status` (`draft` | `submitted` | `checked`). Records in a solution may reference the site folder, never another solution slug.

`scripts/check_solution.py` loads a folder (merging sibling `site/` when present), validates against the schema, and checks references, solution-box rules, envelopes, openings and programme coverage.

```bash
python scripts/check_solution.py examples/solutions/authored
```

Examples: `site` (shared givens), `authored` (new design), `entry-01` (IFC delivery), `bestand` (plan scan, self-contained).

Open: zone and system kinds are placeholder enums until Elementplan has zone and system types; the data contract namespace (`pbdc:`) needs confirming.

## What Is Included

- `schema/elementplan.linkml.yaml`: main Elementplan LinkML schema (programme, delivery, products, construction methods, requirements, solution-box dimensions)
- `schema/solution.linkml.yaml`: solution (authoring / import) schema
- `schema/ifc/`: generated IFC vocabulary modules used alongside the schema
- `examples/`: sample catalog records — uses, usage scenarios, room/container types, components, project goals, workflows, elements, values, domains, models, documents, phases, product sheets, construction methods, requirements, regulations, derived values, solution dimensions and solutions
- `examples/construction-methods/`: Bauverfahren examples (e.g. single-stud drywall partition)
- `examples/requirements/`, `examples/regulations/`, `examples/derived-values/`: requirements, the norms they cite, and derived condition values
- `examples/solution-dimensions/`, `examples/solutions/`: solution-box catalog rows; shared `site/` plus per-solution folders
- `shacl/patterns/`, `shacl/generated/`: SHACL templates and compiled shapes
- `scripts/schema_check.sh`: local schema validation entry point (`make schema-check`)
- `scripts/validate_reference.py`: validate a pragmaticBIM-reference checkout against this schema
- `scripts/generate_shacl.py`: compiles requirement YAML to SHACL Turtle
- `scripts/check_solution.py`: checks a solution project folder
- `.github/workflows/schema-check.yml`: GitHub Actions workflow for automatic validation

## Schema Check

The repository includes a validation pipeline that checks:

- all YAML files in `schema/` parse correctly
- the main LinkML schema passes LinkML metamodel validation
- the main LinkML schema can be compiled to JSON Schema
- schema contracts for the `RoomType` graph (`room_type_kind`, `extends`, `contains`, `legacy_ids`), tagged `UsageScenario` records, inline option `target`/`adds`/relationships, boundary-level `activated_room_types`, explicit room configurations, product sheets, construction methods, and the requirements-delivery classes
- every room graph, scenario, option, goal-level, use, and legacy-alias reference points to an existing id; specialization and containment graphs are acyclic
- every example record validates against the compiled JSON Schema with closed classes, so unknown fields fail
- every scenario has a `scope`; every container lists exactly one use; a `unit` scenario only targets unit types of its uses
- project goals carry `group`, `uses` and `allows_multiple`, levels carry `exclusive`, uses carry `typical_levels` and `reference_quantity`; picking two levels of a single-choice goal, or an exclusive level with another, fails project validation
- equipment and openings reference existing components, room types, goal levels and options, and each `connects_to` sets exactly one target
- component placement conventions: non-negative lengths, wall hosts with `edge_kinds`, and parameter names the component defines

Run the check locally with:

```bash
python -m venv .venv
. .venv/bin/activate
python -m pip install --upgrade pip linkml
make schema-check
```

To check a pragmaticBIM-reference checkout against this schema:

```bash
python scripts/validate_reference.py ../pragmaticBIM-reference
# defaults: room_types, usage_scenarios, components, product_sheets

python scripts/validate_reference.py ../pragmaticBIM-reference uses project_goals construction_methods requirements
# any dataset collection the schema models
```

It also reports container room types that list more than one use, which the generated JSON Schema cannot express.

## Repository Layout

```text
.
|-- .github/workflows/schema-check.yml
|-- LICENSE
|-- Makefile
|-- README.md
|-- docs/                 # datamodel diagrams, meta-model notes
|-- examples/
|   |-- components/
|   |-- construction-methods/
|   |-- derived-values/
|   |-- documents/
|   |-- domains/
|   |-- elements/
|   |-- models/
|   |-- phases/
|   |-- product-sheets/
|   |-- project-goals/
|   |-- regulations/
|   |-- requirements/
|   |-- room-types/
|   |-- solution-dimensions/
|   |-- solutions/        # site/ + per-solution folders
|   |-- usage-scenarios/
|   |-- uses/
|   |-- values/
|   `-- workflows/
|-- schema/
|   |-- elementplan.linkml.yaml
|   |-- solution.linkml.yaml
|   `-- ifc/
|-- scripts/
|   |-- schema_check.sh
|   |-- validate_reference.py
|   |-- generate_shacl.py
|   |-- check_solution.py
|   `-- component_checks.py
`-- shacl/
    |-- patterns/
    `-- generated/
```

## License

This repository is licensed under the Apache License 2.0.
