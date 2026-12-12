# 11 — Editor guide

Last updated: 2026-12-04

## Opening this project

Double-click **`Open Editor.cmd`** in the project root. It starts the bundled
Godot 4.7.2 editor with this folder as the project, so the Project Manager's
recent-project list never appears.

If you start the editor yourself, use the bundled binary with
`--editor --path .`, or in the Project Manager click **Import** and choose this
folder's `project.godot`. The workspace can live under a hidden `.config`
folder, so paste its path if the picker cannot see it. To find it from the
Project Manager, locate the folder that contains `Open Editor.cmd` (right-click
the launcher and choose **Open file location**), then pick `project.godot`
there. The editor window title should contain **Gunprint**, not **Project
Manager**.

For room work, open `workbench/room_workshop.tscn`. `scenes/dungeon/room.tscn`
is the procedural runtime: tune it from the root exports and the **Rebuild
editor preview** button, but it is not a hand-layout scene. The workshop
walkthrough is under *Building a room by hand* below.

The project uses the
Forward+ renderer, Jolt physics, the shared `assets/ui/theme.tres`, and the
`GameState` and `Sfx` autoloads. No generated files need to be checked in beyond
Godot’s normal `.godot/` cache and the `.import` sidecars.

## Scene map

| Scene | What is editable there |
|---|---|
| `game/main.tscn` | The whole runtime: world, dungeon, player, HUD, menu, bench, shop, end screen. `main.gd` exposes floor transition time and floor-clear heal. |
| `scenes/entities/player.tscn` | Camera rig, weapon mount, collision, viewmodel. `player.gd` exposes movement and game-feel values. |
| `scenes/entities/weapon.tscn` | The viewmodel rig, flash light, arms and authored transform. The gun under `Viewmodel/Parts` is assembled at runtime from the printed build, not authored here. `weapon.gd` exposes recoil and bob values. |
| `scenes/entities/viewmodel_arms.tscn` | Gloved forearms, reload animation and grip placement. |
| `scenes/parts/*.tscn` | One visual wrapper per `PartDef`: a pack GLB or a grid-native custom scene, centred in footprint space. `game/player/gun_assembler.gd` places them. |
| `scenes/entities/enemy.tscn` | The authored creature rig, collision and visuals. Archetype numbers live in `data/enemies/*.tres`; `Enemy` also exposes the stagger damping/cooldown and status-label size. |
| `scenes/entities/boss.tscn` | Boss rig selection and two-phase behaviour. Each zone's model, pattern and values come from `data/enemies/boss_*.tres`. |
| `scenes/entities/projectile.tscn` | Tracer, glow and collision shape used by both player and enemy shots. |
| `scenes/props/printer.tscn` | The authored printer station: table, cabinet, lit chamber, gantry, head, bed, collision, hum and interactable. |
| `scenes/props/kaykit_*.tscn` | Authored CC0 KayKit dressing prefabs: lit brazier, red banner, decorated barrel (with collision) and rubble. Open one to change scale, brightness or placement; `Room` exposes how many are placed. |
| `scenes/ui/*.tscn` | Every screen is a normal Control scene with the shared theme: menu, HUD, pause, workbench, shop, end screen. Pause `SETTINGS` reuses the Menu `SettingsPanel`, so there is one authored control set. |
| `scenes/vfx/*.tscn` | Muzzle flash, torch flame and the floating damage number. |
| `scenes/dungeon/room.tscn` | Runtime root. Assigns `room_tuning.tres`; `room.gd` is the coordinator and exposes room size (default 12×9 cells, 24×18 m), prop count, torch energy/range, centre-fill energy, combat population and KayKit dressing counts. `room_shell.gd` builds floor, walls, ceilings, doorways, gates and the safe enemy-spawn interior, including boss phase-two adds;
 `room_dressing.gd` builds lights, props and CC0 KayKit furniture; `room_content.gd` builds enemies, the central hub's printer and shop, chest and stairs; `room_types.gd` holds the shared `Dir`/`Kind` enums. Opening the scene shows an editor preview of the default shell and dressing; the **Rebuild editor preview** inspector button refreshes it after layout/dressing changes. The same collaborators rebuild the final room for each floor at runtime. |
| `scenes/dungeon/dungeon.tscn` | Runtime root. `dungeon.gd` exposes normal/boss room sizes. |
| `workbench/gun_workbench_demo.tscn` | Standalone editor demo with the real grid, its own camera/lights and the same 3D assembly the game uses. `GunWorkbench` auto-loads every `.tres` in `data/parts/` for this preview; `catalog` is only an explicit override. |
| `workbench/part_calibration.tscn` | Calibration bench for one part: 5 cm grid, wrapper scene, AABB report and live `visual_scale`/`visual_offset` fields that write back to the `PartDef`. The part is not covered by a footprint overlay, so its surfaces can be judged directly. Its own camera auto-frames the footprint and label. |
| `workbench/room_workshop.tscn` | The hand-built-room editor: the real 24 × 18 m shell at the chosen footprint and the palette in `workbench/room_kit/`. The **Rebuild room shell** and **Save room blueprint** inspector buttons rebuild the preview and write a `RoomBlueprint`. Every palette prefab is a `@tool` preview of the same kit mesh, material and platform collider the game uses. |
| `workbench/room_playtest.tscn` | F6 walks a saved blueprint with the real shell, dressing lights and player controller. Point `blueprint_path` at the `.tres`; no fight, gates or content phase are built. |

## Data resources

Most gameplay numbers a designer should change without code are `.tres`
resources; the remaining animation/audio timings are listed under *Remaining
code-owned timings* at the end of this guide:

- `data/parts/*.tres` — `PartDef`: footprint, connect faces, stat mods, mass,
  caliber, class, description, `mirrorable`, `grid_extension` (C-03/C-05),
  `visual_scene` / `visual_scale` / `visual_offset`, and the barrel-owned
  `falloff_start_m` / `falloff_end_m` / `falloff_min` (J-09), `penetration`
  (J-13) and `burn_dps` / `burn_seconds` / `stagger_force` (J-11).
- `data/filaments/*.tres` — `FilamentDef`: strength/heat/flex, cost, print time,
  failure chance, tint.
- `data/blueprints/*.tres` — `BlueprintDef`: which part is known by default.
- `data/builds/preset_starter.tres` — starting build.
- `data/enemies/*.tres` — `EnemyDef`: health, damage, speed, range, windup,
  colour, tier, body size, flat `armor`, burn/stagger response values, and the
  boss identity/pattern values (`is_boss`, `boss_zone`, `boss_style`,
  volley/radial/slam counts, speeds and damage scales, the radial `boss_radial_gap`,
  phase-two speed/windup/recover/range and `model_offset_y` for rigs whose mesh
  origin is not their feet).
- `data/balance/weapon_tuning.tres` — `WeaponTuning`: base damage/fire rate/
  spread/velocity/capacity/reload/handling/heat/recoil, their clamps, and the
  per-caliber recoil patterns. The live gun and bench preview read the same
  object.
- `data/balance/room_tuning.tres` — `RoomTuning`: kit cell size, wall height,
  the hub station ratio, the enemy perimeter ring, doorway-landing clearance
  and centre clearance, and the three-zone floor/wall palette.
- `data/balance/run_tuning.tres` — `RunTuning`: floors per run/zone and the
  starting filament/coins.
- `data/balance/ascension_tuning.tres` — `AscensionTuning`: six authored
  tiers, an endless overflow multiplier and the end-card description (E-15).
- `data/rooms/*.tres` — `RoomTemplate`: zone, footprint, prop family/count and
  torch lighting (F-04). Three templates per zone (nine total) ship; the other
  fifteen templates for the 24-room launch target are content authoring, not
  code.
- `data/loot/*.tres` — loot tables.

Every gameplay definition resource (parts, filaments, blueprints, enemies,
room templates, ascension and room/weapon/run tuning) has a `validate()` gate.
`tools/validate_resources.gd` fails loudly on duplicate ids, bad footprints,
missing calibers, boss zones without a matching style, malformed falloff ranges
or unreferenced audio.

## Exported tuning

Select the node and edit these in the Inspector:

| Node | Group | Knobs |
|---|---|---|
| `Player` | Movement | move speed, acceleration, air acceleration, friction, jump, gravity, dash speed/time/cooldown, interact range |
| `Player` | Game feel | handling turn scale, base look sensitivity |
| `Weapon` | Tuning | `weapon_tuning.tres` (base damage/fire rate/spread/capacity/clamps and per-caliber patterns), plus pitch/yaw degrees, reset time, handling recoil scale |
| `Weapon` | Viewmodel | bob height, walk bob speed, idle bob speed |
| `Room` | Tuning / Layout / Dressing | `room_tuning.tres` (kit cell size, wall height, hub station ratio, enemy perimeter ring/landing/centre clearance, zone palette)
, room size in kit cells, prop count base/step, torch energy/range, centre fill, KayKit braziers/banners/barrels/rubble counts (brightness is exported on each prop prefab) |
| `Room` | Population / Safety | combat enemy base/step/max, void fall recovery height |
| `Dungeon` | Room sizing | normal (12×9 cells) and boss (16×12 cells) room sizes |
| `Main` | Run pacing | floor transition seconds, floor-clear heal |
| `HUD` | Notices | notice stack limit |
| `Boss` | Boss fight | phase-two health fraction, summon count; the per-zone fan/radial/slam pattern values live in `EnemyDef` |
| `Enemy` | Status | stagger damping, stagger cooldown, status-label gap and font size |
| `Projectile` | Tuning | minimum damage fraction after armour (J-13) |
| `Workbench` | Bed | `base_grid` (14×6); a mounted handguard's resource extension takes it to 20×8 |
| `FilamentPrinter` | — | head travel/time, bed rise/time |
| `Workbench` buttons | — | preset slots below the palette; click load / right-click save |
| `DamageNumber` | — | lifetime, rise, normal/kill colour and font size |

The bench treats filament as a build-wide choice: one selector, one price, and
printing stamps every cell with that material. Presets restore the material used
by the build rather than a mixed per-cell set. The bench layout, menu layout,
HUD anchors and grid rect are ordinary Control properties in their `.tscn` files. The workbench grid maps pixels to cells from
its own rect and cell size, so resizing it in the editor does not desync clicks.
Three preset buttons sit below the palette; click loads, right-click saves. The
preset data is plain JSON in the meta file, so a designer can inspect it without
a custom inspector.

## What is authored vs. generated

These are deliberate runtime roots, not broken scenes:

- `room.tscn` shows a default shell preview when opened in the editor, then the
  same script rebuilds floor/walls/doors/props for each floor at runtime;
  `Room`’s exported knobs and the **Rebuild editor preview** button are the safe
  way to tune it. The four KayKit dressing props are authored prefabs, not
  code-built meshes, and each exposes its own brightness/scale on its prefab
  root (the prefabs are `@tool`, so brightness changes show in the editor too).
- `dungeon.tscn` rooms are generated from a seeded floor plan.
- **Hand-built rooms** are authored in `workbench/room_workshop.tscn` and saved
  as a `RoomBlueprint` in `data/room_blueprints/`. The workshop builds the real
  shell from the same `RoomShell` the game uses and exposes the same kit pieces;
  **Save room blueprint** writes the existing resource shape, and
  `workbench/room_playtest.tscn` walks it with F6. The dungeon gives one combat
  room per floor to a blueprint, chosen from the run seed. The walkthrough is
  below; the full field list and height metric are in `docs/13-verticality.md`.
  `godot --headless --path . --script res://tools/blueprint_check.gd` still
  validates every saved file.
- The workbench palette buttons, HUD notices and shop cards are created at
  runtime because their contents come from resources and loot.
- The viewmodel gun is assembled from `scenes/parts/*.tscn` by
  `game/player/gun_assembler.gd`. The receiver, grip, stock, fire-control,
  drum, shell tube, handguard, ring sight and compensator are grid-native custom
  scenes; the four barrel and two magazine wrappers use the modular Quaternius
  pack. The bench preview and the editor demo call the same assembler, so the
  shape on the grid is the shape in the hand.

## Building a room by hand (Room Workshop)

`workbench/room_workshop.tscn` is the visual editor for the hand-built rooms. It
builds the production shell — floor, walls, doorways, gates and the 5 m ceiling —
with the same `RoomShell` the game uses, and it exposes the same 2 m kit pieces
the game plays with. What you drag is what ships.

1. Open `workbench/room_workshop.tscn`. The shell is generated from the root's
   exports; the generated nodes are unowned, so they never bake into the scene.
2. Select the root. Set `size_cells` (12 × 9 is 24 × 18 m) and the preview
   `doors`, then press **Rebuild room shell**. `doors` is a preview choice only:
   the dungeon still derives real doorways from the floor plan.
3. Turn on grid snapping (the magnet icon) and set the step to 0.5 m. Drag the
   pieces you want from `workbench/room_kit/` into the `Pieces` node:
   - `slab` — solid stone from the floor to `height`; the dais/cover/step piece.
   - `deck` — a 0.35 m walkable band with usable space underneath; the mezzanine.
   - `ramp`, `stair` — climbable routes. Their cyan floor arrow shows the
     up-slope direction; rotate the piece to aim it.
   - kit props (`column`, `crate`, `barrel`, `vase`, `skull`, `table_small`,
     `statue_horse`), KayKit props (`kaykit_brazier`, `kaykit_banner`,
     `kaykit_barrel`) and `enemy_spawn`.

   Keep every piece inside `Pieces` (folders inside it are fine, and a folder
   can be moved or turned). `Pieces` itself can also be moved or turned: the
   save bakes relative to the workshop root, so the file matches the preview.
   The save refuses a piece dropped elsewhere instead of silently omitting it.
   The procedural KayKit braziers, banners and barrels still run in an authored
   room; a fixed ambient spot that would overlap one of your props or a platform
   is skipped, so your pieces are never moved or silently dropped. Torches and
   atmosphere remain.
4. Each piece exposes `size`, `height` and (for ramps/stairs) `run` in the
   Inspector. Heights follow the player metric in `docs/13-verticality.md`:
   0.45 / 0.9 / 1.35 / 2.4 m. Pieces save at their Y: a prop dropped on a
   raised slab is stored at that slab's top, and a prop left at floor level
   inside a solid slab is refused rather than saved buried (a deck's under-space
   is usable). A stair that meets a 2.4 m deck must top out
   **0.15 m above it** — the palette stair is already set to 2.55 m — or the
   capsule stalls on the deck face. The smooth ramp collider is under every
   stair; the solid steps are the visible stone.
5. Drop `enemy_spawn` rings where the wave should appear. The authored room owns
   its encounter size: three rings is a three-enemy room.
6. Set `blueprint_id`, then press **Save room blueprint**. The file is written to
   `data/room_blueprints/<id>.tres`, positions rounded to 5 cm. The save is
   refused while `validate()` reports an error (empty room, platform outside the
   footprint, spawn or prop inside a platform, a ramp/stair base inside a
   platform, or a raised top with no 0.45 m step or ramp/stair route); the
   messages appear in the Output panel.
   `overwrite_existing` is off by default, so `authored_example.tres` cannot be
   replaced by accident.
7. Point `blueprint_path` on `workbench/room_playtest.tscn` at the new file and
   press F6 to walk it with the real player controller. The playtest builds no
   fight and no gates: it is the room and its lighting. Esc releases the mouse;
   click to look again.
8. Tell me the room id. I will review the file, theme it for its zone and make
   sure the dungeon selects it on a floor.

The blueprint stores slabs, decks, ramps and stairs, kit and KayKit placements,
and enemy spawns. Floor, walls, ceiling, doorways, gates and torches stay
procedural; ambient KayKit dressing also stays procedural and skips any spot
that would overlap an authored prop or platform. Chest, exit-stair and boss
markers are still placed by the content phase. `tools/blueprint_check.gd` reports a blueprint that places
nothing rather than letting it fall back to an archetype silently.

## Run and verify

```bash
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --editor --path .
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . -s res://tools/validate_resources.gd
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . -s res://tools/validate_scenes.gd
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . res://tools/smoke_test.tscn
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . res://tools/playthrough_test.tscn
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . res://tools/visual_test.tscn --resolution 1280x720 -- --no-capture
```

The windowed pass writes `screenshots/00`–`08` plus `02b_status`,
`05b_bench_20x8`, `05c_bench_12ga`, `07b_ascension`, `08b_boss_crypt`,
`08c_boss_forge` and `22_pause`; `viewmodel_shots` writes the
720/1080 viewmodel stills; `viewmodel_silhouettes` writes the starter, compact,
12ga (case `shotgun`), drum and long build silhouettes (plus a no-arms
diagnostic). The integrity and persistence harnesses write their own numbered
shots. The standalone editor preview was checked with
`tools/editor_preview_test.tscn`, which saves `screenshots/editor_workbench.png`,
the stocked 12ga `screenshots/editor_workbench_12ga.png` and the 20x8
`screenshots/editor_workbench_20x8.png` through the demo's own auto-framing
camera and lights, plus `screenshots/editor_calibration.png` from the
calibration scene's camera. `validate_resources` also spawns the demo, the
stocked 12ga scene and a no-filament assembly headlessly and fails on any
`ERROR:` from the dummy renderer, so a null-material regression cannot pass by
printing a green summary.

The `00`–`08` and `22` frames were re-rendered after the final stats, flash,
shadow and pause polish. The `10`–`21` files are integrity/persistence run
artifacts and can predate that polish; they are not the visual review set.

### Kick viewmodel probe

The kick has its own live, repeatable probe because the automated suite only
checks values:

```bash
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . --resolution 1280x720 --position 60,60 res://tools/kick_probe.tscn
```

It boots the real main scene, hides the hub HUD, builds a clean 12x9 room at
`(4000, 0, 0)` with no ambient enemy, and sends the production `F` key through
the ground, ledge, air, wall, cover and boss cases. Every run writes numbered
1280x720 frames and `readout.json` beside them under
`screenshots/kick_probe/`; the script exits non-zero if any check fails, and
currently reports 15 checks / 0 failures. The checked-in evidence set is
retained there:

- `01_boot_windup`, `02_boot_impact`, `03_boot_retract`: three fresh live
  F-input kicks, each frozen at its authored moment for a readable boot
  (the clip is never seeked).
- `02_ground_impact`: the front-enemy damage/shove frame.
- `04`–`06`: ledge approach, impact and fall.
- `07`–`08`: air wind-up and recoil.
- `09a`/`09`: wall wind-up and impact; the probe no longer writes wall state
  itself, it requires the player's real wall coyote and ray result. The camera
  looks diagonally along the wall so the wall and the pressed boot are both
  visible.
- `10`: cover rejection against a closed portcullis gate, with the rejected
  enemy visible through the bars.
- `11`–`12`: boss wind-up and nudge from a side evidence camera; the forge
  boss is too large for the first-person camera at kick range.

The boot is one complete CC0 leather work boot in
`assets/third_party/leather_boot_cc0.glb` (source and licence in
`assets/third_party/leather_boot_cc0.LICENSE.txt`), wrapped by
`game/player/boot_asset.gd` at a normalised 0.18 scale. There is no cut shader
or hidden primitive boot stack.

The probe is scripted, not a human playtest; it proves the production input,
physics, enemy and presentation path under repeatable conditions. The ledge
fall and boss frames use side evidence cameras so the platform lip, falling
enemy and boss wind-up glow are readable; the player camera would show only the
horizon or clip into the boss. The cover frame stays first-person because the
gate bars leave the enemy visible.

### Player body rig

The player's visible body is a Mixamo security guard converted from the
owner-supplied FBX set. The conversion is one Blender command and needs no
export plugin:

```bash
"/c/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b \
  -P tools/rig/build_guard_glb.py -- \
  assets/characters/guard/source/Guard.fbx \
  assets/characters/guard/source/clips \
  assets/characters/guard/textures \
  assets/characters/guard/security_guard.glb
```

It imports the guard, re-links the three body textures, imports each clip FBX,
pushes its action onto a named NLA track of the guard armature and exports one
glTF animation per track. All sixteen clips staged in `D:\Downloads\new things`
land in the GLB, and each one drives a named player state except `walk_circle`:

| GLB clip | Player state |
|----------|--------------|
| `walk_forward` | forward walk loop |
| `walk_back` | backward walk loop |
| `walk_standard` | lateral/diagonal walk loop (the set has no plain strafe) |
| `walk_start` | first 0.34 s of a forward walk from a stand, then the loop |
| `walk_start_back` | first 0.34 s of a backward walk from a stand, then the loop |
| `crouch_forward` / `crouch_back` / `crouch_left` / `crouch_right` | four-way crouch walk |
| `rifle_crouch_walk` | slide (crouched weapon carry) |
| `rifle_walk_stop` | planted idle, held on its final frame |
| `injured_walk` | injured idle, held on its first frame |
| `injured_walking` | injured forward walk |
| `injured_walk_back` | injured backward walk |
| `kick` | the full-body F kick, sped up to land with the boot viewmodel |
| `walk_circle` | **omitted**: a 17.37 s circular root-motion walk. Driving the body with it would orbit the rig off the player capsule; it stays in the GLB for a future cinematic or NPC walker |

Bone names are identical across Mixamo rigs, so no retargeting pass is needed.
The FBX sources carry a `.gdignore`; only the GLB is imported by Godot. The
separate `D:\Downloads\character__male_01.glb` download is a different 140 KB
character with one unlabeled `mixamo.com` clip, not part of the staged
sixteen-clip set, so it is not wired to a player state.

`scenes/entities/player_body.tscn` instances the GLB under `Player/Body` and
`game/player/player_body.gd` drives it from the player's movement snapshot:
walk/idle, four-way crouch, slide, injured at under 35% health, and the
full-body kick. The body is on visual layer 19, which the first-person camera
clears so the head cannot clip the view; it still casts a shadow. `T` toggles
third person, which re-enables the layer, pulls the same camera back 3.6 m and
hides the first-person gun, so aim and fire are unchanged.

The body probe drives the real Player through real input and keeps its evidence
beside the kick probe:

```bash
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . \
  --resolution 1280x720 --position 60,60 res://tools/rig/body_probe.tscn
```

It writes `01_idle`, `02_walk`, `03_crouch`, `04_kick` and `05_third_person` plus
`readout.json` to `screenshots/player_body/`, and exits non-zero on a failed
check. Frames 01–04 use a front three-quarter evidence camera (the in-game
third-person camera only shows the back); frame 05 is the real `T` view. The
probe also asserts that both gait starts (`walk_start`, `walk_start_back`) play
before their loops take over.

The live client is proven separately, with the real `game/main.tscn`, HUD, room
and seed:

```bash
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . \
  --resolution 1280x720 --position 60,60 res://tools/live_client_probe.tscn
```

`tools/live_client_probe` starts a seeded run, captures the real `T` view, fires
the production jump action against a constructed room wall while airborne, and
lands a real F kick on a thrall at 1.9 m. It keeps `a_third_person_body`,
`b_wall_jump`, `c_kick_shove` and `c_kick_after` plus `readout.json` under
`screenshots/live_client/`. The dungeon edges are deliberately dark, so the
probe adds one warm evidence light beside the subject (the kick probe does the
same); the game's own lighting is untouched.

### Windows renderer

`project.godot` selects the **D3D12** rendering driver on Windows. Godot 4.7.2's
Vulkan path fails on this machine's current AMD driver (`Couldn't get Vulkan
surface capabilities (VkResult error -13)` on every swapchain resize), and the
same failure reproduces in an empty Godot project, so it is environmental, not
scene code. D3D12 runs the same Forward+ renderer with zero swapchain errors
and `godot --path .` starts clean. If the driver is repaired and Vulkan is
preferred, launch with `--rendering-driver vulkan` or remove the override.

## Remaining code-owned timings

The core balance is resource/exported. A few presentation and implementation
timings (for example projectile speeds and shader constants) still live in
their scripts; they are implementation timing rather than the run/build/economy
dials this guide covers.

The in-game bench is a full-screen Control scene, not an `EditorPlugin`; there
is no custom inspector for assemblies yet. A designer edits parts, builds and
the bench scene directly, and uses the standalone `gun_workbench_demo.tscn` for
a live grid plus 3D preview. `workbench/part_calibration.tscn` is the wrapper
calibration scene. Nine authored room templates (three per zone) ship in
`data/rooms/`; the remaining 15 templates for the 24-room launch target are a
content task, not a missing system.
