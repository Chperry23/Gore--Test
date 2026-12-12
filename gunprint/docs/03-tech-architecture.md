# 03 — Technical architecture

## The one rule

> **Adding content must never mean editing code.**

A new part is a `.tres`. A new enemy is a scene plus an `EnemyDef`. A new room
is a scene plus a `RoomDef`. A new filament is a `.tres`. If a change requires
touching GDScript to add *content*, the abstraction is wrong and gets fixed
before more content exists.

The rule has a corollary that keeps it honest: **new behaviour may require
code, new instances of existing behaviour may not.** A part that fires is
content; a part that fires *backwards* is a new behaviour and needs a code
change. That is fine. What is not fine is a hardcoded list of the parts
that exist today.

Discovery is part of the rule. Every authored pool is a folder of `.tres`, so
game code lists it with `ContentFiles.load_all()` and never with
`DirAccess.get_files()`; the helper lives in `resource_defs/content_files.gd`.
The default export rewrites each text resource as binary plus a
`<name>.tres.remap` stub, so a `.tres`-only directory walk finds nothing in a
shipped build and the pool silently falls back to its defaults — no rooms, no
authored enemy archetypes, no fitted parts. A new pool gets the same one-line
scan.

## 1. Resources, one per concept

All six live in `resource_defs/` and are `@tool` `Resource` subclasses with
`class_name`, so they are editable in the inspector as first-class types.

| Class | File | Holds | Grows by |
|-------|------|-------|----------|
| `PartDef` | `part_def.gd` | footprint, connect faces, caliber, stat mods, poly budget | one `.tres` |
| `BuildDef` | `build_def.gd` | grid size + placement list | one `.tres` (or in a save) |
| `FilamentDef` | `filament_def.gd` | three trade-off axes, print cost/time, failure | one `.tres` |
| `BlueprintDef` | `blueprint_def.gd` | which part, unlocked by default, zone | one `.tres` |
| `RoomDef` | `room_def.gd` | arena scene, size, door faces, tags, weight | one `.tres` + one scene |
| `LootTableDef` | `loot_table_def.gd` | weighted, depth-gated entries | one `.tres` |

`BuildValidator` (`resource_defs/build_validator.gd`) is a plain `RefCounted`
with only static functions. It is not a resource because it owns nothing; it is
shared by the editor workbench, the game and the headless check so all three
agree on what is legal.

### All numbers live in `.tres`

**A tuning number in GDScript is a bug.** Anything a designer might want to
change while playtesting belongs on a resource, so it can be changed without
recompiling, without a merge conflict and without a programmer.

| Number | Lives on | Example default |
|--------|----------|-----------------|
| Cell size | `BuildDef.CELL_M` | 0.05 m |
| Build area | `BuildDef.grid_width` / `grid_height` | 14 × 6 |
| Anything per part | `PartDef` | `footprint`, `connect_faces`, `caliber`, `stat_mods`, `mass_kg`, `poly_budget` |
| Anything per material | `FilamentDef` | `strength`, `heat`, `flex`, `cost_per_cell`, `print_seconds_per_cell`, `failure_chance` |
| Anything per room | `RoomDef` | `size_cells`, `door_faces`, `weight`, `min_floor` |
| Drop weights | `LootTableDef` | per-entry `weight`, `min_floor`, `max_floor` |
| Unlock state | `BlueprintDef` | `unlocked_by_default`, `zone` |

What is *allowed* in code: structural constants (a bitmask for a face, a signal
name), and derived values computed from resources. When a new tunable appears,
the sequence is: add the field to the resource, add a default in the `.tres`,
then read it. Never the reverse.

### Why `Resource` and not `Node`

- Resources serialise to text, diff cleanly, and can be edited without the game
  running.
- They can be swapped at runtime (a build is data, not a scene subtree).
- They survive being copied to another project.
- `ResourceSaver` gives you save, preset and future workshop support for free.

## 2. The assembly model

```text
BuildDef                          placements = [
  grid_width = 14                    {"part": "receiver_basic", "cell": (0,2),
  grid_height = 6                     "mirrored": false, "filament": "pla_basic"},
  placements[..]                     ...
                                   ]
```

A build is **a list of part ids and integer cells**. No scene references, no
node paths, no object identity. That is what makes preset saving, run saves and
(til you cut it) workshop sharing one function instead of three.

Rendering is a *view* of that data: `GunWorkbench.rebuild()` clears its generated
children and re-instantiates them from the list. Generated nodes are never given
an `owner`, so the preview never bakes itself into a saved scene; it is always
rebuilt from the data.

### `@tool` Gun Workbench

`workbench/gun_workbench.gd`:

- Exported `build: BuildDef` and `catalog: Array[PartDef]` with setters that
  rebuild on change.
- Draws the grid as an `ArrayMesh` of `PRIMITIVE_LINES` with an unshaded,
  depth-tested material. It skips the segments inside occupied part footprints,
  so the bed remains visible around the assembly instead of drawing blue lines
  through the receiver and barrel.
- Draws each placement by instancing its `PartDef.visual_scene` through
  `GunAssembler` at real metres, with the same fit, filament tint, mirror and
  anchors as the held gun and the in-game bench preview. A part without a
  wrapper falls back to a class-coloured blockout; the editor does not choose a
  whole-gun mesh from final stats.
- Three inspector buttons via `@export_tool_button`: **Rebuild preview**,
  **Validate build**, **Save preset**.
- `errors()` returns `PackedStringArray`; `print_report()` also pushes each error
  through `push_error` so it appears in the editor's debugger.
- `save_preset()` refuses to save an invalid build. That refusal is deliberate:
  a saved preset is a promise that the build was legal.

### Bench display

The in-game bench is a `Control` layer over a 3D turntable, not a second editor.
`scenes/ui/workbench.tscn` is three container columns: a 300 px catalog, an
expanding Main column, and a 220 px side column. Main puts `BenchStage` above
the unchanged `Bed`; the bed keeps its grid, errors, message and actions. The
catalog groups parts by `PartColors.class_label`, shows a coloured header and
count, and each row carries `display_name` plus a compact footprint/family/cost
side tag.

`game/ui/bench_stage.gd` owns a `SubViewport` with its own 3D world, 4x MSAA and
`scaling_3d_scale = 2.0`. A fixed perspective camera and fixed three-point light
rig look at a yaw/pitch/slide turntable; dragging orbits 360° and ±70°, the
wheel zooms 0.6-2.0x, and `R` resumes the default three-quarter view. Framing is
recomputed from `GunAssembler.visual_bounds` after every edit and resize, with a
0.35 m reference so a pistol is not enlarged into a product shot. The orbit is
kept across rebuilds. The old orthographic diagonal fit and `PREVIEW_TILT_DEG`
are gone.

World 3D render scale rides the Quality preset in
`DisplaySettings.apply_anti_aliasing`: Low/Medium 1.0, High 1.0, Ultra 1.25.
High stayed native because the 1.25 measurement missed the p95 budget; see
`docs/12-visual-quality.md`.

## 3. The Isaac floorplan generator

Floors are Isaac-shaped (sources A25 and B7 in `00-references.md`): a **9×8 room
grid**, growth outward from the **centre cell**, and the boss placed on the
**farthest dead end**, with the super secret and treasure filling the next dead
ends in order of distance. The shop is not a destination room: it lives in the
centre start room with the printer, so it is reachable on every floor without
spending a dead end on it.

`levels/floorplan/floorplan_generator.gd` implements this. The generation rules
are static functions, so the whole algorithm runs with no scene, no physics and
no main loop:

```gdscript
FloorplanGenerator.generate(seed: int, depth: int) -> Dictionary
FloorplanGenerator.to_ascii(plan: Dictionary) -> String
```

Returned plan:

| Key | Meaning |
|-----|---------|
| `rooms` | filled cells |
| `kinds` | cell → `Kind` (ROOM, START, BOSS, TREASURE, SECRET, SUPER_SECRET; SHOP is legacy) |
| `start` | centre cell |
| `boss` | farthest dead end |
| `super_secret`, `treasure` | second and third by distance |
| `secret` | an empty cell walled in by ≥3 rooms, outside the floor graph |
| `distances` | BFS distance from start |

The algorithm, in order:

1. `target = clamp(8 + rand(0,1) + round(depth × 2.6), 8, 22)`.
2. Keep a pool of *usable* parents; pick one at random each pass.
3. A candidate neighbour is rejected if it is out of bounds, occupied, or
   already touches more than one room (no corner-clipping).
4. Otherwise keep it with probability 0.5.
5. Retire a parent only when it has **no legal neighbour left**, so a failed coin
   flip never kills a branch. (This was a real bug found by the 200-seed check:
   the earlier version popped parents off a queue and could end a floor with two
   rooms.)
6. Sort dead ends by distance; assign boss, super secret and treasure in that
   order, skipping any cell that already has a role.
7. Resolve the start cell as the hub: the printer and shop are spawned there
   every time the room is built, and `Dungeon._kind_for` treats any legacy plan
   shop cell as a normal room.

### Enemy spawn safety

The room has a perimeter ring: `RoomTuning.enemy_ring_band` (3 m) along every
wall, plus `RoomTuning.enemy_entry_clearance` (5 m) around every doorway
landing and `RoomTuning.enemy_center_clearance` (2.5 m) around the arena middle.
`RoomShell.enemy_spawn_positions` filters a half-metre interior grid and packs
the whole wave with a sparse-first backtracking search, tightening enemy-to-
enemy spacing only when a crowded room cannot fit its authored count. This is
why walking through a door cannot drop the player into an enemy: every landing
is inside both the ring and its own exclusion pocket. Bosses use
`RoomShell.boss_spawn_position`: the centre when it is legal, otherwise the
safe point furthest from every landing. Phase-two boss adds go through
`Room.enemy_add_position` to the same checkout, so a late wave cannot appear in
the ring or a landing either.

Verified invariants (headless, 200 seeds): every floor is connected, the boss is
always the boss, the start is always present, nothing leaves the grid, and the
secret room is never inside the floor graph.

The node wrapper only prints the ASCII map and draws a preview of boxes. All
generation is in the static functions, which is what makes it testable.

## 4. File layout

```text
project.godot                 Forward+, Jolt, Blender import off
resource_defs/                authored resources + BuildValidator + ContentFiles
workbench/                    gun_workbench.gd (+ generated demo scene)
levels/floorplan/             floorplan_generator.gd (+ generated demo scene)
data/
  parts/                      17 PartDef .tres
  filaments/                  six FilamentDef .tres
  blueprints/                 one per unlocked part
  loot/                       parts_dungeon.tres
  builds/                     preset_starter.tres
scenes/
  entities/                   authored player, weapon, viewmodel arms, enemies, pickups
  parts/                      one visual wrapper per PartDef (pack GLB or grid-native scene)
  props/printer.tscn          authored bench printer (table, gantry, collision, interaction)
  dungeon/                    dungeon and room roots (contents generated per floor)
assets/
  dungeon/kit/                47 imported OBJ models (CC0)
  dungeon/dungeon_library.tres  MeshLibrary, 47 items
  guns/modular/               21 CC0 modular gun GLBs (wrapped by scenes/parts)
reference/guns/               seven old assembled firearms (.gdignore, not imported)
  enemies/                    four CC0 creature GLBs + rigged Idle/Walk/Jump/Flying/Attack/Death clips
  vfx/                        fire sheets, torch SpriteFrames
  audio/                      music, ambience, SFX + bus layout
tools/
  godot/                      pinned 4.7.2 (gitignored)
  extract_kit.py              re-extract the kit from the zip
  make_seed_assets.gd         one-shot content bootstrap
  build_meshlibrary.gd        kit → MeshLibrary
  visual_test.gd              windowed screenshot pass
  validate_resources.gd       the gate, including every audio bus/cue
  printer_check.gd            focused check of the authored printer scene
  audio_probe.tscn            runtime proof that gameplay reaches the mixer
docs/                         this folder
```

## 5. Verification

The gate is one command:

```bash
./tools/godot/Godot_v4.7.2-stable_win64_console.exe \
  --headless --path . -s res://tools/validate_resources.gd
```

It checks, and fails with a non-zero exit code on:

1. every `.tres` on disk loads and passes its own `validate()`
2. part ids are unique
3. the saved preset loads, has the expected placements, and validates
4. the preset re-saves and reloads (round trip)
5. a deliberately broken build **is** rejected — off-grid, disconnected, and
   mixed-family barrels — while two connected same-family barrels are legal
   (a validator that never fails is worse than no validator)
6. 200 floorplan seeds are legal
7. loot tables roll, and depth gating actually gates
8. the standalone editor demo, the stocked 12ga case and a no-filament
   assembly load through the dummy headless renderer with zero engine errors;
   the 12ga case keeps its six expected placement nodes and stays inside the bed

Run it before every commit that touches `data/` or `resource_defs/`. It takes
a few seconds because it also launches the headless editor cases.

### Current state of the scaffold

Built and verified: the authored resources, the validator, the workbench script, the
floorplan generator, 47-item MeshLibrary, 45 parts with visual wrappers, six filaments, 45 blueprints, a loot table, and a saved
preset. The full gate is `./tools/run_gates.sh full`; current counts live in
`docs/05-play-guide.md` so they are not duplicated here. The historical
scaffold-era figures (resource 212, scenes 42, smoke 236, playthrough 56,
persistence 7/32/7/9, integrity 35) are retained only as context and are not
current. The audio probe confirms 25 gameplay cues reach a live mixer. All 45 parts
carry visual wrappers; the viewmodel, bench and editor preview all assemble
them through `GunAssembler`.

The bench printer is now authored at `scenes/props/printer.tscn` with
`game/dungeon/printer.gd`; `room_content.gd` instances it in the central start
hub beside the shop and connects its `used` signal.
 The room itself is coordinated by `room.gd`: static
shell and doorway geometry live in `room_shell.gd`, lights/props/KayKit dressing
in `room_dressing.gd`, population and interactables in `room_content.gd`, the
shared route/role enums in `room_types.gd`, and the shared mesh/material cache
in `dungeon_kit.gd`. The first-person gloved arms are authored at
`scenes/entities/viewmodel_arms.tscn`.

Not yet verified: the workbench **in the editor GUI** (the tool buttons and the
grid have never been looked at by a human in a running editor), and human
balance playtesting. Those remain explicit gaps; see
`docs/08-review-provenance.md`.

## 6. Performance rules

- **Instancing is for repeats.** `MultiMesh` culls as one unit (A5), so it
  suits identical props, gib fields, and the room shell's repeated floor/wall
  modules. It is not a way to merge arbitrary, differently-shaped models.
- **Rooms are their own scenes** (F-06 default), loaded on entry. That keeps
  memory flat and makes lock-in trivial.
- **Occlusion culling is not enabled.** The room shell is one `MultiMesh` per
  material bucket and the shell is rebuilt at runtime; there are no baked
  static occluders for the occlusion system to use. The earlier claim was a
  planning assumption, not a shipped setting. Frustum culling still applies.
- **SDFGI has an explicit contract.** Static shell, props, torches, braziers and
  station lights use `Light3D.BAKE_STATIC`; moving geometry (enemies, viewmodel,
  projectiles, pickups, gibs, casings, grenade, gate bars, impact meshes) uses
  `GeometryInstance3D.GI_MODE_DISABLED` so it receives GI without injecting it;
  transient lamps are `BAKE_DISABLED` and carry no volumetric-fog energy.
  `GIContract` is the single helper for these rules.
- **One runtime owner for environment values.** `DisplaySettings` applies the
  SDFGI, fog, shadow and room-scale values; `assets/environment/env_dungeon.tres`
  is the initial data, not a second policy layer.
- **Decals are pooled and capped** (~64 per room, oldest faded) — H-02.
- **Gibs are rigid bodies**: cap simultaneous gibs per room (suggest 40) and
  freeze ones that have been still for 3 s.
- **A small material palette per zone, not one per tile.** The shell uses four
  jittered floor variants, three wall variants and a lintel material, batched
  into eight `MultiMesh` draw items; forward+ can still auto-instance identical
  meshes, and the material count stays flat as the room grows.
- **Measure in week one** on the weakest machine you can borrow (K-05). A number
  you measured beats a number you believe.

## 7. What the architecture deliberately does not do

- No ECS. Godot's node model plus resources is enough at this scale.
- No custom serialisation. `ResourceSaver` for content, JSON for saves.
- No network layer of any kind.
- No plugin loader. The data model is open; a loader is a later decision (D-013).
- No dependency injection, no service locator, no autoload soup. Groups and
  signals are enough.
