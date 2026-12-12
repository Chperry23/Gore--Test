# 02 — Weapon part specification

The rules of the grid. `resource_defs/part_def.gd` and
`resource_defs/build_validator.gd` are the source of truth and this document
explains the shipped v1, including C-03 (handguard grid extension) and C-05
(part mirroring). If this file and the code ever disagree, the code wins and
this file gets fixed.

## 1. The grid

- **Cell size: 5 cm** (`BuildDef.CELL_M = 0.05`).
- Builds live on an **integer XY grid**, X forward, Y up, viewed from the left
  side. Mirroring is the default (C-05): a mirrorable part's placement is
  flagged as reflected across the gun's centreline. This is a profile/silhouette
  property, not a second footprint; the `Mirror placement` checkbox turns the
  flag off, and asymmetric parts set `mirrorable = false`.
- Build area: **14 × 6 cells** = 70 cm × 30 cm. A mounted handguard extends the
  bed forward to **20 × 8**, and removing it restores the base bed (C-03). The
  grid rescales its cell pixels to fit the fixed 616 × 264 rect rather than
  clipping the wider bed.
- A part's **footprint** is its cell rectangle. Footprint area is the part's
  print cost, its mass driver and its gun real estate. This single identity —
  *footprint = cost* — is the project's original twist (A-12).

### Coordinates

`cell` is the part's **bottom-left** cell. A 3×2 part at `(0, 2)` occupies
`x 0..2, y 2..3`. Positions are stored as `Vector2i`, never as world space, so a
build is resolution-independent and can be re-rendered by any view.

## 2. Part classes

| Class | Enum | Role | Typical footprint | May exist |
|-------|------|------|-------------------|-----------|
| Receiver | `RECEIVER` | The core. Everything bonds to it. | 2×2 / 3×2 / 4×2 / 6×3 | exactly 1 |
| Handguard | `HANDGUARD` | Bridges receiver and barrel; its underside rail accepts grips/lights; extends the bed to 20 × 8. | 3×1 / 20×8 extension | 0–1 |
| Barrel | `BARREL` | Sets ammo family, damage, velocity, falloff. Every ballistic barrel fires in the volley; a launcher is an extra barrel. | 3×1–7×1 | 0–4 |
| Fire control | `FIRE_CONTROL` | Sets fire mode and rate. | 1×1 | 0–1 |
| Action | `ACTION` | Cycle behaviour. `action_bolt` ships the bolt carrier group with a charging handle and gas key. | 2×1 | 0–1 |
| Feed | `FEED` | Capacity and reload. Its family must match the ballistic barrels. | 1×2 / 3×1 / 2×1 / 2×2 | 0–2 |
| Muzzle | `MUZZLE` | Recoil, flash, spread. | 1×1 | 0–1 |
| Stock | `STOCK` | Recoil control, handling. | 2×1 | 0–1 |
| Grip | `GRIP` | Handling, sway (stat is currently unused; C-15 gap). | 1×1 | 0–2: one under the receiver, one under a handguard as the foregrip. |
| Optic | `OPTIC` | Spread; no range readout or overlap yet (C-18 gap). | 1×1, 4×1, 3×2 for scopes | 0–2, at most one magnified |
| Light | `LIGHT` | Underbarrel illumination. The wrapper owns a real `SpotLight3D`; no stealth/awareness system yet. | 2×1 | 0–1 |

Adding a class is a code change (the enum); adding a *part* is not. That is the
line, and it is deliberate.

## 3. Connect faces

Each part declares which of its own edges may bond, as a bitmask
(`connect_faces`, inspector checkboxes Up / Right / Down / Left):

```text
UP = 1    RIGHT = 2    DOWN = 4    LEFT = 8    ALL = 15
```

**A bond needs both touching faces enabled.** Adjacency alone is not enough:
this is what stops a barrel hanging off the side of a magazine.

The one exception is the **muzzle seat**: a `MUZZLE` part bonds to the front
edge of a `BARREL` with its own `LEFT` face even though the barrel lists only
its rear mount. The seat accepts no other class, so a handguard cannot hang off
the barrel's front. It does not affect barrel directionality: a barrel still
mounts only by its rear `LEFT` face, which is what stops a backwards barrel.

The second exception is the **handguard seat**: a `GRIP` or `LIGHT` bonds to a
`HANDGUARD` one cell above it, even though the barrel owns the row between them.
Without the seat a foregrip has nowhere legal to sit, because the handguard's
`DOWN` rail points into the barrel row rather than at the cell below it. The
seat is exactly one row deep and accepts only those two classes, so it cannot be
used to hang a second receiver or barrel under a handguard.

The third is the **underbarrel seat**: a `FEED` tube or a `launcher` barrel
bonds one row under a host barrel, and a second feed section bonds under another
feed. It must declare its own `UP` face, overlap the host in X, and sit exactly
one row below; a ballistic barrel is deliberately excluded so two bores cannot
stack.

| Part | Connect faces | Because |
|------|---------------|---------|
| Receiver | all | It is the hub. |
| Barrel | `LEFT` | Rear mount. Its front edge is a muzzle seat. |
| Feed | `UP` | Magazine sits under the receiver. |
| Fire control | `UP` | Drop-in from below. |
| Muzzle | `LEFT` | Screws onto the barrel's front. |
| Stock | `RIGHT` | Extends rearward. |
| Grip | `UP` | Under the receiver, or one row under a handguard's rail (the handguard seat). |
| Handguard | `LEFT` + `RIGHT` + `DOWN` | Passes through; the underside is a real rail for grips/lights, and mounting it widens the bed to 20×8. |
| Optic | `DOWN` | Sits on top. |

Directional faces are the reason a build *looks* assembled rather than piled up
(C-17). Loosening them later is additive; tightening them is not.

## 4. Ammo families

`caliber` is the display/loot tag. Compatibility is the coarser `ammo_family`
(`PartDef.family()`), so a 9mm, .45 or 10mm barrel all take the same pistol
feed. Six `AmmoDef` resources live in `data/ammo/` (the .45 and .308 ids begin with a
dot, so shell globs need `ls -a`).

| Family | Calibers | Base mods | Cost/barrel | Notes |
|--------|----------|-----------|-------------|-------|
| pistol | `9mm`, `.45`, `10mm` | 9mm ×1.0; .45 ×1.15 damage, ×0.9 velocity, +0.5 pen; 10mm ×1.05 damage, ×1.15 velocity, +1 pen | 1 | The baseline pistol pool. |
| shotgun | `12ga` | ×1.0, −0.1 spread | 3 | Six shots per 18-unit tube. |
| rifle | `5.56`, `.308` | 5.56 ×1.0, ×1.2 velocity, +0.5 pen; .308 ×1.35 damage, ×1.3 velocity, +2 pen | 2 | Magazine capacities are in units, not rounds. |
| grenade | `grenade` | launcher only | 1 | RMB alt-fire, not part of the bullet volley. |

Rules:

- A ballistic barrel with an empty family fails validation.
- Every ballistic barrel in a build must share one family.
- A feed part's family must match the ballistic barrels; an empty family is universal.
- Launchers are exempt from the family rule, spend one `GameState.grenades` on
  RMB, and are not counted in `volley_cost()`.
- Magazine capacity is the feed's declared capacity: the weapon tuning base is
  zero, so an 18-unit tube is exactly six 3-unit shotgun shots.

## 5. Stat vocabulary

These nine keys are the only ones the game reads from `stat_mods` (J-02). Keys
are strings; values are floats; they sum flat and then clamp (C-12).

| Key | Meaning | Polarity | Clamp |
|-----|---------|----------|-------|
| `damage` | Per-shot damage | higher better | ≥ 0 |
| `fire_rate` | Rounds per second modifier | higher better | 0.5 – 20 |
| `spread` | Cone in degrees | **lower better** | ≥ 0.01 |
| `velocity` | Projectile speed modifier | higher better | 0.2 – 3.0 |
| `capacity` | Rounds per magazine | higher better | 1 – 200 |
| `reload` | Reload time modifier | **lower better** | 0.3 – 6.0 |
| `handling` | Turn and sway modifier (declared; no consumer yet, C-15) | higher better | 0.4 – 1.6 |
| `heat` | Heat per shot | **lower better** | 0 – 5 |
| `recoil` | Kick per shot | **lower better** | 0 – 5 |

Negative values are legal and expected (`spread: -0.05` on a long barrel).
Nothing in the vocabulary is multiplicative — see C-12 for why.

Barrel resources own four more combat curves that are deliberately **not**
generic stat keys, because they need a start/end or a status identity rather
than a flat sum: `falloff_start_m`, `falloff_end_m`, `falloff_min` (J-09),
`penetration` (J-13), and `burn_dps` / `burn_seconds` / `stagger_force` (J-11).
Enemy resources own `armor` (J-13) and the burn/stagger response values. The
workbench reads them into the stat sheet and the projectile consumes the same
fields.

## 6. Validation rules

Run in this order by `BuildValidator.validate()`. Every failure is a sentence a
player could read.

| # | Rule | Error text shape |
|---|------|------------------|
| V1 | A build exists and has a catalog. | "no build assigned" / "catalog is empty" |
| V2 | Every placement names a part that exists. | "placement 3: unknown part id 'x'" |
| V3 | Every part lies fully inside the current bed. | "footprint (3, 1) at (20, 0) leaves the 20x8 grid" |
| V4 | No two parts occupy the same cell. | "placement 2 overlaps placement 1 at (3, 2)" |
| V5 | Exactly one receiver. | "no receiver: a build needs exactly one core" |
| V6 | Every ballistic barrel shares one family; launchers are exempt. | "barrels must share one family" |
| V7 | Every feed part matches the ballistic family. | "feed family 'shotgun' does not fit barrel 'pistol'" |
| V8 | Every part is bonded to the receiver, directly or transitively. | "placement 1 (feed_9mm_mag) is not attached to the receiver" |
| V9 | At most two optics, so a front and rear iron fit together. | "3 optics: mount at most two sighting parts" |
| V10 | At most one magnified optic. | "2 magnified optics: only one scope is allowed" |

V8 is a flood fill over bonds, not a distance check: a part can be adjacent and
still illegal if one of the two faces is switched off. The barrel-tip muzzle
seat in §3 is the one exception: a `MUZZLE` bonds to a barrel's front without
the barrel enabling that face.

**Legality is not quality.** A build can be legal and terrible. The validator
exists to stop nonsense, not to balance (J-16).

## 7. The starter build, cell by cell

`data/builds/preset_starter.tres`, as rendered by the workbench:

```text
y=5  .  .  .  .  .  .  .  .  .  .  .  .  .  .
y=4  .  .  .  .  .  .  .  .  .  .  .  .  .  .
y=3  R  R  R  .  .  .  .  .  .  .  .  .  .  .
y=2  R  R  R  B  B  B  .  .  .  .  .  .  .  .
y=1  G  F  .  .  .  .  .  .  .  .  .  .  .  .
y=0  .  F  .  .  .  .  .  .  .  .  .  .  .  .
     x=0 1  2  3  4  5 ...

R receiver_basic 3x2 @ (0,2)     6 cells  PLA
G fire_control_auto 1x1 @ (0,1)  1 cell   PLA
F feed_9mm_mag 1x2 @ (1,0)       2 cells  carbon PETG
B barrel_9mm_short 3x1 @ (3,2)   3 cells  carbon PETG
```

Totals, printed by the verification script:

```text
Starter 9mm: 4 parts, 12 cells, 1.15 kg | capacity +20.00, damage +3.00,
fire_rate +0.35, handling -0.15, heat +0.10, reload -0.05, spread +0.03,
velocity +0.20
```

Three deliberate lessons in this one build:

1. The receiver bonds on all faces, so it does not constrain a new player.
2. The fire control hangs *below* the receiver — the first "oh, it is a grid"
   moment.
3. The barrel and magazine share a caliber, so V7 can be taught by the first
   illegal build the player makes.

## 8. Print cost (and reserved print time)

The live cost is footprint area × `filament.cost_per_cell`. The bench prints
instantly. `FilamentDef.print_seconds_per_cell` and `print_seconds()` are
reserved for a timed print pass; nothing calls them today, so the times below
are design data, not current behaviour.

```text
cost   = footprint area × filament.cost_per_cell
time   = footprint area × filament.print_seconds_per_cell   # unused today
```

| Filament | Cells | Cost | Design print time (unused) | Failure |
|----------|-------|------|------------|---------|
| PLA Basic | 6 | 6 | 7.2 s | 2% |
| Carbon PETG | 6 | 18 | 12.0 s | 6% |
| Rubberised TPU | 6 | 12 | 15.6 s | 10% |

Two live consequences:

- A **big** build is expensive in filament, so the workbench pushes players
  toward designs that earn their cells.
- A **cheap** filament costs less and fails more often; if timed printing ships,
  its shorter print time becomes a second trade-off (D-04/D-19).

## 9. Presentation

Parts carry their own visual contract. `PartDef` has optional
`visual_scene: PackedScene`, `visual_scale: Vector3` and
`visual_offset: Vector3`; a part with no scene falls back to a class-coloured
blockout. A wrapper scene lives in `scenes/parts/<id>.tscn`, keeps the original
GLB untouched and is the art the game assembles.

The held gun, the bench's 3D preview and the standalone editor preview all call
`game/player/gun_assembler.gd`. Nothing chooses a silhouette from final stats.
The 45 shipped parts use the CC0 Quaternius modular pack for the pack
attachments (compensator, suppressor, foregrip, lamp, scopes, sights) and
grid-native custom scenes for everything structural: four receiver tiers,
eight barrels (including the launcher), two handguards, two fire-control groups,
the bolt carrier, eight feed parts, three stocks, three grips, the compensator,
the flash hider, the suppressor and the ring sight. Eleven wrappers use the pack
GLBs directly. Those custom pieces exist because the pack's
bodies include integrated grips and long tails that cannot be fitted to one
grid cell without floating away from the barrel and magazine, and because a
real silhouette needs sizes the pack does not offer.

Every structural wrapper is now **authored at real size** rather than stretched
to fill its cells: a 19 mm barrel tube stays 19 mm inside a 15 cm footprint.
See `docs/14-gun-anatomy-reference.md` for the reference table and the probe
that measures the assembled gun.

Rules for the art side:

- **Canonical part space:** 1 unit = 1 m, 5 cm cells, **+X forward, +Y up,
  +Z right**, origin at the footprint centre. A wrapper is fitted inside
  `footprint × depth`; adjacent parts meet at the same cell face.
- **Mirror is a depth-side reflection on Z.** The grid footprint does not move,
  the assembler reflects the part around its cell on Z, and the grid draws an
  `L`/`R` badge. It is not a front-to-back X flip.
- A mirrored part must look right mirrored; anything asymmetric (canted irons,
  side-mounted laser) sets `mirrorable = false` on its `PartDef`.
- Wrap a pack GLB rather than splitting the seven old assembled guns. The pack
  is authored around its own assembled-gun origin (node scale 100, -90° X);
  the wrapper re-pivots, rescales and fits it.
- `poly_budget` is a soft ceiling per part: 400 for a part, 1200 for a
  receiver. The wrappers use flat-shaded materials and a filament tint. The
  Polygonal pack imports are the documented exception: they carry their measured
  counts (526–1226) because this toolchain has no Blender to decimate them.
- **Joint contract.** Attachments do not meet on a bare face. The four barrel
  wrappers carry a dark rear collar that plugs into the receiver's
  `BarrelSocket`; the two magazine wrappers carry a well lip; the receiver and
  handguard share a top-rail line; optics sit on their own rail clamps. Pack
  imports set `visual_material` so their flat grey surface joins the shared
  `gun_mat_*` family.
- **Three fit modes.** `authored_fit = true` leaves the wrapper at the metres it
  was modelled in and only applies `visual_scale`/`visual_offset`, so a real
  19 mm tube, 45 mm receiver and 38 mm suppressor keep their proportions
  whatever the footprint length is. `uniform_fit = true` scales by one factor
  (accessories that must stay round). The old per-axis stretch is now only the
  blockout fallback: it turned the 9 mm drum into an ellipse and made every
  barrel as wide as its cell.
- **Declared overhangs.** A real gun does not fit in its mount cells: a
  handguard wraps the barrel row beneath it (`overhang_down_m`), an optic's
  mount bridges down to the rail (`overhang_down_m`), a stock's buttpad and
  receiver extension reach back (`overhang_back_m`), and a stock spigot or the
  receiver's barrel socket overlaps its neighbour (`overhang_forward_m`).
  `validate_resources.gd` and the anatomy probe both honour these and fail on
  anything else that leaves its cells.
- A uniform-fit part normally carries `visual_scale = (1, 1, 1)`. The pack
  compensator keeps `(1, 2.2, 2.2)`, which is circular in Y and Z: its mesh is
  authored at 1.9 cm across for a 5 cm barrel and read as a pin without it.
- Calibrate a wrapper in `workbench/part_calibration.tscn` (5 cm grid, AABB and
  live scale/offset fields that write back to the `.tres`), then save the values
  to the `.tres`. For the parts whose silhouettes were argued over, the shipped
  result is `screenshots/23_attachment_calibration.png`, produced by
  `tools/attachment_calibration.tscn`: the 9mm drum, both muzzle devices, a
  foregrip under a handguard and the fire-control group, all built through
  `GunAssembler`. Rerun it after touching `fit_visual`, `uniform_fit` or a
  wrapper transform; reading a number cannot tell you whether a drum looks
  round.
- The 3D bench preview camera is orthogonal and looks at the build's rendered
  bounds, so long barrels, drum magazines and muzzle devices stay in frame.

## 10. How to add a part (no code, one wrapper)

1. Duplicate `data/parts/fire_control_auto.tres`.
2. Change `id` (unique, snake_case, `class_what`), `display_name`, `part_class`,
   `footprint`, `connect_faces`, `ammo_family` and `caliber` (barrels/feeds),
   `ammo_cost`, `max_cells` (receivers), `stat_mods`, `mass_kg`, and the
   `mounts` sockets the part exposes. `cell_label` is the short bed name.
3. Duplicate a wrapper in `scenes/parts/`, replace its mesh, and set
   `visual_scene` plus a fit mode on the `.tres`. Structural parts set
   `authored_fit = true` and are modelled in metres around the cell centre;
   accessories set `uniform_fit = true` and keep `visual_scale` at `(1, 1, 1)`.
   Declare `overhang_down_m`/`overhang_back_m`/`overhang_forward_m` if the real
   shape has to leave its cells. Use the calibration scene and
   `tools/gun_anatomy_probe.tscn` until the wrapper reads at real proportions.
4. Add it to a loot table in `data/loot/`.
5. Run `tools/validate_resources.gd` headless — it will fail loudly on a
   duplicate id, a bad footprint, a barrel with no caliber, a missing wrapper
   or an empty wrapper mesh.

That is the whole workflow. It is the same workflow for the 45th part as for
the fourth, which is the point of the resource model (see `03-tech-architecture.md`).

## 11. What is deliberately not in the spec

- **No free placement.** Grid cells and connect faces decide legality; authored
  `MountDef` sockets only close the visual seam after placement.
- **No rarity tiers.** Sidegrades only (C-22).
- **No mixed-family barrels.** Every ballistic barrel in a build shares one
  family; same-family twins and an extra grenade launcher are legal.
- **No stat multiplication.** Flat sums and clamps (C-12).
- **No free rotation.** Parts are axis-aligned. Mirroring is a centreline
  reflection, not rotation; the `Mirror placement` assist can be turned off.
