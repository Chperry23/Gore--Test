# Verticality and authored rooms

The rooms used to be one flat 24 × 18 m box with 3–5 props dropped at random
rotations. This document is the replacement: a small platform kit, five
compositions that each teach one route, and a hand-authoring path for the rooms
that deserve more than a composition.

## The metric

The player has no step-up, no mantle and no ledge grab, and the jump apex is
**0.59 m** (4.6 m/s launch against 18 m/s² gravity). Every height in the kit is
derived from that number, not chosen by eye:

| Height | Reached by | Used for |
|---|---|---|
| 0.45 m | one jump | dais, first crate step, cover you can stand on |
| 0.90 m | jump from a 0.45 m block | second step, walkway deck |
| 1.35 m | jump from a 0.90 m deck | the top of the crate-cluster route |
| 2.40 m | stairs or a ramp only | mezzanine and balcony, the sniper plane |

The rule the kit enforces: **every raised surface has a 0.45 m step or a ramp
within one jump of it.** A platform with no route is a wall, and a wall in a
combat room is a dead end the player walks into while being shot.

## Five archetypes

`game/dungeon/room_dressing.gd` picks one per room from the room seed and its
cell, so a floor does not repeat the same space twice in a row:

| Layout | Route up | Cover | Reads as |
|---|---|---|---|
| `DAIS` | one 8 × 8 m block at 0.45 m, one jump from the floor | crate ring at the rim | a shrine or altar room |
| `PILLARS` | none needed; a 4.4 m centre block at 0.45 m | two colonnades | a hall with sightline breaks |
| `BALCONY` | stairs at one end onto a 2.4 m deck that runs along one wall | crates under the deck | a guard post you can flank |
| `CROSS` | 0.45 m steps at each arm end; the horizontal walkway is three 0.9 m segments with 2 m gaps and 3 m of clearance at each wall, and the vertical arms run flush into the crossing | columns at the four corners | a bridge over the fight |
| `CLUSTER` | three stone slabs 0.45 → 0.9 → 1.35 m, ending on a ledge with an outer lip | the slabs are the cover | a store room you can climb |

The three-plane rule from the Level Design Book is the reason there are never
more than three heights in one room: bottom (floor), middle (walkway), top
(mezzanine). Titanfall's habit is the other half — the route has to be **lit**,
not signed. The room already places two braziers at 26 % and 74 % of its depth
before any layout runs (at 26 % and 74 % of both axes); what makes the route
read is the 5 cm lighter
cap on every walkable top, which separates a platform from the torchlit floor
stone it sits on.

Boss rooms keep the colonnade (`PILLARS`) with an empty centre so a charge has
somewhere to go. The start room and the shop keep a clear floor for the printer
and the shop stations.

## The shell change

`wall_height` went from 4.0 m to **5.0 m**. A 2.4 m mezzanine under a 4 m ceiling
leaves 1.6 m of headroom, which is shorter than the 1.75 m player capsule: the
top plane would have been unusable. At 5 m it has 2.6 m. Doorways are unchanged
at 1.96 m, so the seal tests and the door header still behave exactly as before;
the ceiling slab simply sits one metre higher.

The walls now stack **whole kit panels** (2.005 m measured) instead of two
panels spaced by `wall_height / 2`. Three panels reach 6.015 m; the last 0.865 m
is above the opaque ceiling slab and out of sight from inside. That closes the
25 cm band at the floor, the 50 cm slot at 2.25–2.75 m and the band under the
ceiling that the old two-panel stack left when the wall grew. A door cell skips
only its bottom panel, so the stone above the 1.96 m opening is continuous
instead of one lintel starting at 3 m; a thin 4.5 cm filler closes the band
between the header and the first whole panel. The smoke suite measures the
recorded panel edges and the door fillers and fails if the visible wall does not
start at the floor, reach the ceiling, or leave a slit above a doorway.

## The kit

`game/dungeon/platform_kit.gd` builds:

- `slab()` — a box platform with a real collider and a reserved footprint.
- `ramp()` — a walkable ramp pitched by its run and rise (the balcony stair is
  35.3°; stairs are a ramp with decorative treads:
  the capsule has no step-up, so box steps would block the player).
- `stair_run()` — a solid stepped stone mass over the smooth ramp collider: one
  MultiMesh, full-width steps from the floor up, no floating treads.
- `balcony()` / `parapet()` — the mezzanine deck and its low wall.

Every piece reserves its footprint in `RoomShell` (`RESERVE_STEP 1.6` m of
clearance) before it is placed, so props, enemy spawns and the chest cannot end
up inside a platform. That reservation is the reason the kit runs during the
dressing phase, after the hub stations and before content spawns.

## The enemy constraint, stated honestly

There is no navmesh and no step-up. Ground enemies steer around the geometry
instead: when the straight line to the player is blocked, `Enemy._steer_around`
commits to one side and follows the obstacle at a tangent, probing six heights
from 0.1 to 1.4 m so a thin ramp cannot be walked under or over. The side flips
only after 0.8 s of being blocked, and an enemy boxed in on every heading backs
out rather than pressing into the stone.

- Ground enemies use the floor and the 0.45 m dais; they do not climb.
- Ranged enemies can be placed on a ledge as a leashed threat (place, do not
  path).

The playthrough now proves the floor route instead of asserting it in prose. It
builds one production room per archetype plus the boss floor, puts a melee
thrall on the far side of that archetype's defining geometry and a stationary
player on the near side, and requires contact within 10 s of simulated time. The
straight crossing must be obstructed and the walked path must exceed the
straight distance to contact by at least 0.5 m, so an open floor cannot pass as
a detour. That is six enemy cases, three player routes (the balcony also proves
its descent) and a three-check steering-reset case; the playthrough is
**78 checks**.

The probe also caught the kit's first collider bug: `_body()` built a
`BoxShape3D` but never assigned it, so every slab, deck and ramp was walk-through
until the A5 line-of-sight test walked through a dais.

Adding a navmesh is the real fix for enemies that must climb, and it is not in
this change.

**Player routes are now asserted, not assumed.** The playthrough drives the real
controller in three production rooms: it walks into the dais block and jumps,
starts on the cluster's 0.45 m step and jumps onto the 0.9 m step, and walks the
balcony stair from the floor to the 2.4 m deck with no jump. Each case asserts
the settled capsule height to ±0.08 m and that the player is still on the
surface 20 physics frames later. Measured landings: **0.45 m, 0.90 m and
2.40 m**. Each case places the player at a start point (the chain case starts
standing on the cluster's 0.45 m step, which is the scenario) and presses the
real input map (`move_forward`, `jump`) on fixed physics steps. No velocity
pulse drives the traversal: setting `velocity` only zeroes leftover motion from
the previous case.

The route test caught and fixed a real stair defect. A capsule with no step-up
cannot pass a vertical face at a platform edge, because its front reaches the
face 0.35 m before its feet reach the top. Three rejected arrivals were measured:
the original 33.7-degree stair ending at the deck face stalled at **2.09 m**, a
flush landing stalled at **2.08 m**, and a 0.4 m lip at 41 degrees stalled at
**1.64 m**. None are in the shipped build. The shipped stair is 35.3 degrees
(run 3.6 m, rise 2.55 m), tops out 0.15 m above the deck at its face, and a
20.6-degree bevel carries the last 0.4 m. The case walks up (landed **2.40 m**)
and turns around to walk the whole stair back down (**0.00 m** above the floor).
The capsule crosses the 0.15 m bevel in a single physics frame at walking
speed (measured: no frame lands between 2.42 and 2.53 m on the way down, so the
bevel cannot be sampled), so no traversal check can test the bevel and no
isolated bevel break exists; the descent check proves the stair, failing at a
0.9 m head (landed 2.69 m) and in the no-collider break. The bevel smooths
the step; the descent still reaches the floor without it (measured), and a 0.5 m
head was also walked both ways (measured).

The assertion fails loudly. With the platform collider assignment temporarily
deleted, all six mount/settle checks **and the descent check** fail, naming the
layout, the expected surface and the measured **0.00 m** height. The descent
check requires the mount to have succeeded first, because a build where the
player can never reach the deck must not pass a check called "walks back down".

The steering-reset case is asserted the same way. Two 1 m blocks with a 2.8 m
lane between them force blocked -> clear -> blocked. It requires the enemy to be
steered before the lane and the production clear predicate to fire inside it
(control-flow preconditions of the reset), then asserts the reset itself: side
and flip are both zero inside the lane. Removing the reset branch makes only
that check fail, while contact (measured **2.14 m**) and the clearance still
pass. The case also asserts the enemy rounds both blocks at ≥0.35 m, above its
0.3 m minimum capsule radius (measured **0.38 m**), and reaches contact
(measured **2.15 m**).

## Authoring a room by hand

A `RoomBlueprint` (`resource_defs/room_blueprint.gd`) lists placements, platforms
and spawn points. Drop a `.tres` in `data/room_blueprints/` and the dungeon will
use it for one combat room per floor (the cell is derived from the run seed, so
backtracking rebuilds the same room). That folder is separate from `data/rooms/`
on purpose: those are `RoomTemplate` prop pools, and the resource validator
assumes everything in it is one.

```text
platforms   [{"kind": "slab"|"deck"|"ramp"|"stair", "position": Vector3,
              "size": Vector2, "height": float, "run": float,
              "direction": Vector3}]
placements  [{"mesh": String, "position": Vector3, "yaw": float}]
            [{"scene": "brazier"|"banner"|"barrel", "position": Vector3,
              "yaw": float}]
enemy_spawns Array[Vector3]   # honoured instead of the shell packer
size_cells  Vector2i          # the authored footprint
```

An authored room also **owns its encounter size**: its spawn list replaces the
floor's packed count instead of being padded to it. A blueprint that lists three
spawns is a three-enemy room, which is the point of authoring it.

`data/room_blueprints/authored_example.tres` is a working example: a stone slab
chain up to a 1.35 m ledge, a 2.4 m deck reached by a ramp, and three pinned
spawn points.

**Build them visually in `workbench/room_workshop.tscn`.** Open it in the
editor, set the footprint and preview doors, then drag the real kit pieces from
`workbench/room_kit/` into the `Pieces` node. Slabs, decks, ramps and stairs bake
to platform entries; kit and KayKit props bake to placements; `enemy_spawn`
rings bake to spawn points. The **Save room blueprint** button writes
`data/room_blueprints/<id>.tres` with 5 cm rounding and refuses while
`validate()` reports an error. `workbench/room_playtest.tscn` (F6) then walks the
file with the real player controller. The step-by-step walkthrough is in
`docs/11-editor-guide.md`.

A stair is baked as a real `stair_run`: the collider is the smooth ramp, the
visible stone is the solid stepped mass. A flight that meets a 2.4 m deck must
top out 0.15 m above it (the palette stair is set to 2.55 m), or the capsule
stalls against the deck face on the way up.

`validate()` enforces the metric at save time: a platform top must be one of
0.45 / 0.9 / 1.35 / 2.4 m (2.55 m for a stair's deck overshoot), a ramp or stair
needs a positive run, a non-zero direction and a slope no steeper than 45°, and
every placement must sit inside the footprint between 0 and 3 m. A prop below a
solid slab's top inside its footprint is refused (a deck's under-space is
usable), as is a ramp/stair base inside another platform. It also walks the route graph: a top above 0.45 m needs
a 0.45 m step within 1.5 m of a reached lower top, or the high end of a
ramp/stair within 0.8 m, so an orphan deck is refused instead of shipping. The workshop prints the failures in the Output panel and refuses to
write the file.

The three combat-room stills and the blood still are produced by
`tools/room_figure.tscn` (windowed): `screenshots/26_rooms_0..2.png` and
`25_blood.png`. They are real production rooms, not a test scene.

The slide-dust still has its own evidence pass,
`tools/slide_dust_figure.tscn`: it runs the same real slide twice from the same
pose with the dust live and with the emitter hidden, measures the pixel
difference, and writes `screenshots/24_slide_dust.png`. The measured value,
thresholds and exact command are in docs/12 section 4.3.

Check every blueprint without opening the editor:

```
godot --headless --path . --script res://tools/blueprint_check.gd
```

The checker reports a blueprint that loads but places nothing, an unknown
platform kind, a height outside the route metric, an unreachable top and a
placement outside the footprint. Those are the failures that would otherwise
fall back to the procedural layout and look like a bug in the room.

**Current limits:** chest, exit-stair and boss markers are still placed by the
content phase; only enemy spawn points are authored. Doors stay procedural
because they must match the floor plan. The workshop palette is the shipped kit
and the three KayKit dressing prefabs; it is not a general-purpose level editor,
so floor, walls, ceiling, gates and torches stay procedural. Ambient KayKit
dressing is procedural too, unless the blueprint places its own props: then the
authored set is authoritative and the procedural braziers/barrels stand down so
an authored piece cannot be silently dropped.
