# Ammunition, families and the mount contract

This is the reference for the systems added with the multi-barrel, launcher,
shotgun-tube and receiver-tier work. It describes what the shipped data and
code actually do; the older part-spec rules in
`docs/02-weapon-part-spec.md` still apply wherever this file does not override
them.

## 1. Ammunition is grouped by family, not by caliber

`AmmoDef` (`resource_defs/ammo_def.gd`) owns the loadable rounds. A barrel's
`PartDef.ammo_family` is what the weapon chambers. `PartDef.caliber` remains
the display and loot tag, and is also the fallback used to infer a family when
`ammo_family` is empty.

| Family | Rounds | Starting units | Pool cap | Damage | Velocity | Recoil | Spread | Penetration |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| pistol | 9mm | 90 | 400 | 1.00× | 1.00× | 1.00× | +0.0 | +0.0 |
| pistol | .45 ACP | 48 | 400 | 1.15× | 0.90× | 1.30× | +0.0 | +0.5 |
| pistol | 10mm Auto | 60 | 400 | 1.05× | 1.15× | 1.15× | +0.0 | +1.0 |
| shotgun | 12ga | 36 | 400 | 1.00× | 1.00× | 1.00× | −0.1 | +0.0 |
| rifle | 5.56 | 90 | 400 | 1.00× | 1.20× | 0.90× | +0.0 | +0.5 |
| rifle | .308 | 40 | 400 | 1.35× | 1.30× | 1.40× | +0.0 | +2.0 |

The table comes from `data/ammo/` (including the dot-prefixed `.45.tres` and
`.308.tres`). The pool cap is the `AmmoDef` default (`max_units = 400`) because
none of the six files overrides it.

Ammo costs are charged per ballistic barrel, in the same units the feed holds:

| Barrel family | Units per trigger pull |
|---|---:|
| pistol | 1 |
| rifle | 2 |
| shotgun | 3 |
| grenade (launcher) | 1 grenade, not an ammo-pool unit |

A volley fires every ballistic barrel once, so two 9mm barrels spend 2
units, and a 12ga barrel spends 3 units for its shell. The 12ga tube itself
holds 18 units, i.e. six shots of three; a receiver capacity modifier adds to
the magazine on top of the feed, as it does for every other feed. The launcher
is not part of the ballistic volley and does not draw from the magazine.

`Q` cycles the selected load among the rounds whose family matches the
gun. The weapon returns its loaded magazine to the old pool before refilling
from the new one, so switching conserves the total. Per-type totals live in
`GameState.ammo_pools`; `GameState.selected_ammo` is the current choice.
Save version 3 stores those pools and the selection. A version-2 save's
single `reserve` is migrated into the first compatible round for the saved
build, falling back to the default 9mm pool when the build has no readable
family; for the starter build that is 9mm.

## 2. The mount contract

`MountDef` (`resource_defs/mount_def.gd`) is a socket authored in part space
(+X forward, +Y up, +Z right, metres, origin at the footprint centre):

- `id` — stable name such as `front`, `under`, `top` or `top_under`.
- `kind` — `BARREL`, `RAIL`, `UNDERBARREL`, `MAGWELL`, `STOCK`, `GRIP` or
  `MUZZLE`.
- `position` and `normal` — the contact point and the outward direction.
- `width` — contact width in metres; a wider socket accepts a narrower plug.
- `accepts` — kinds the socket will take. Empty means “the same kind only”.

Two sockets face each other when their normals are nearly opposite
(`dot <= -0.85`) and either socket names the other's kind. This is the same
contract authored in `PartDef.mounts`. A placement may also name a mount with
the optional `"mount"` field on a `BuildDef` entry; the assembler uses it when
a part has more than one plausible socket.

`GunAssembler` resolves mounts after placement. Starting at the receiver, it
walks outward through the bonded-neighbour graph. Each child picks the
closest compatible parent/child socket pair, applies the correction, and
clamps it to **30 mm** (`MOUNT_CLAMP_M`). The correction is then trimmed so
the moved silhouette stays inside its grid footprint plus the part's authored
overhangs (`overhang_down_m`, `overhang_up_m`, `overhang_back_m`,
`overhang_forward_m`). The grid remains authoritative: a socket closes a
visual seam; it does not move a part to a different cell.

The deliberate exceptions are part of the contract:

- **Optics keep their vertical seat.** Their whole job is to sit down onto
  the rail, so the vertical component of the correction is retained.
- **Feeds and launchers keep their vertical seat.** A magazine or shell tube
  seats up into the well/barrel underside, and an RPG tube seats up under a
  host barrel. A feed's horizontal correction is still bounded by the cells;
  the launcher keeps only the vertical component of its under-barrel pair.
- **Fire control and handguards are not nudged.** Their silhouettes are
  authored against the receiver floor/barrel row; a socket correction would
  push them outside the cells that placed them. Their cell faces already
  close the seam.
- **Two ballistic barrels keep their row separation.** The receiver's front
  socket is one bore line; when a second barrel is on another row, the
  vertical correction is zeroed so the bores stay parallel instead of
  stacking.

## 3. Receiver tiers

`PartDef.max_cells` replaces the old hard six-cell limit. It is the maximum
cell area a part may occupy; the default is 6. One receiver is still
required, and only one is legal.

| Id | Name | Footprint | Cells | `max_cells` | Role |
|---|---|---:|---:|---:|---|
| `receiver_compact` | Compact Receiver | 2×2 | 4 | 6 | Fast pistol frame |
| `receiver_basic` | Standard Receiver | 3×2 | 6 | 6 | Starter frame |
| `receiver_large` | Heavy Receiver | 4×2 | 8 | 8 | Rifle frame, longer rail and bigger well |
| `receiver_xlarge` | Siege Receiver | 6×3 | 18 | 18 | Largest frame, multi-row barrel plate |

The large receivers add a taller top rail/riser, side M-LOK detail, a longer
barrel plate, an underbarrel rail and a bigger magwell. They keep the same
marker names (`BarrelSocket`, `StockMount`, `MagWell`, `TopRail`) the
assembler reads.

## 4. Multi-barrel and launcher rules

- Any number of ballistic barrels is legal, provided every barrel traces a
  bond path to the receiver and all ballistic barrels share one ammo family.
- Each barrel has its own muzzle and its own `ammo_cost`; damage is split
  across the barrels so the total alpha stays the build's flat-stat total.
- A feed must match the ballistic family. A pistol magazine cannot feed a
  shotgun, but a 9mm drum can feed a .45 or 10mm pistol barrel because all
  three are pistol-family.
- A launcher is exempt from the family rule. `barrel_rpg` is an extra barrel,
  fired with RMB. It spends one `GameState.grenades` (not a magazine unit),
  spawns a rocket with an impact splash, and the HUD shows a separate
  `RPG N` launcher count.
- The launcher seats under a host barrel through the underbarrel seat: the
  tube's top socket aligns with the host barrel's underside socket, one row
  below it. A launcher can also attach directly to a receiver when no host
  barrel is present.

## 5. Shotgun tube

`feed_12ga` is a horizontal 3×1 tube that hangs under the barrel, not the old
vertical 1×2 box. It holds **18 units**, which is six 3-unit shots.
`feed_12ga_ext` adds a 2×1 section with **+12 units** (four more shots). The
tube uses `UP` to seat on the barrel and `LEFT`/`RIGHT` for tube-to-tube
sections; `barrel_12ga.ammo_cost = 3`. The wrapper has two barrel bands,
a rear follower cap and a muzzle-side end cap.

## 6. Drum

`feed_9mm_drum` remains a 2×2, **24-unit** pistol-family feed. The cylinder
axis runs down the bore, so the face reads from the front and the body reads as
a canister from the side; the feed tower stays at the real top/front feed
point and the wrapper carries a well lip. Because family, not caliber, controls
compatibility, it accepts 9mm, .45 and 10mm barrels. The display name is
**9mm Drum Magazine**.

## 7. RPG

`barrel_rpg` is a 4×1 launcher tube built from Quaternius
`Barrel_Grenade_1` with a venturi, heat shield and underbarrel clamp. It is a
grenade-family, `launcher = true` extra barrel (`connect_faces = 9`, `UP` and
`LEFT`), cost one grenade. `Weapon.try_launch()` spawns
`scenes/props/rocket_prop.tscn` (Polygonal `rocket_1`) with an impact mode and
splash. `barrel_rpg` is not a replacement for the ballistic barrel.

## 8. New content inventory

| Id | Name | Footprint | Family / class | Source |
|---|---|---:|---|---|
| `receiver_large` | Heavy Receiver | 4×2 | receiver | grid-native |
| `receiver_xlarge` | Siege Receiver | 6×3 | receiver | grid-native |
| `barrel_rifle` | 5.56 Barrel | 5×1 | rifle | `Barrel_AR_1` |
| `barrel_rifle_heavy` | Sniper Barrel | 7×1 | rifle | `Barrel_Sniper_1` |
| `barrel_pistol_long` | 10mm Barrel | 4×1 | pistol | `Barrel_Pistol_1` |
| `barrel_rpg` | RPG Tube | 4×1 | grenade launcher | `Barrel_Grenade_1` + custom hardware |
| `feed_rifle` | 5.56 Magazine | 1×2 | rifle | `Magazine_AR` |
| `feed_rifle_short` | Short Rifle Magazine | 1×2 | rifle | `Magazine_Sniper_1` |
| `feed_pistol_long` | Long Pistol Magazine | 1×2 | pistol | `Magazine_SMG_1` |
| `feed_revolver` | Revolver Cylinder | 2×1 | pistol | `Cylinder_Pistol_1` |
| `feed_12ga` | 12ga Shell Tube | 3×1 | shotgun | grid-native rebuild |
| `feed_12ga_ext` | Shell Tube Extension | 2×1 | shotgun | grid-native rebuild |
| `handguard_short` | Short Handguard | 2×1 | handguard | `Handguard_Pistol_3` |
| `stock_rifle` | Rifle Stock | 3×1 | stock | `Stock_AR_1` + custom collar/cheek riser |
| `grip_rifle` | Rifle Grip | 1×1 | grip | `Grip_AR_1` + custom rail block/panel |

The `stock_rifle` and `grip_rifle` wrappers use the approved `Stock_AR_1` and
`Grip_AR_1` sources. The Quaternius `Body_*` meshes are still not used because
each is a single body with integrated grip and tail, which cannot be split into
modular cells.

`barrel_pistol_long` costs one pistol unit; rifle barrels cost two; the
shotgun barrel costs three; the launcher uses one grenade. See `data/parts/`
for the complete stat rows.

## 9. How to verify

Run these from the project root with the bundled Godot:

```bash
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . \
    res://tools/ammo_probe.tscn          # 45 checks, 0 failures
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . \
    res://tools/gun_anatomy_probe.tscn   # 99 checks, 0 failures
./tools/run_gates.sh fast data           # 456 resource checks + 1 blueprint
./tools/run_gates.sh fast scenes         # 77 scene checks
```

`ammo_probe` boots the real main scene and exercises starter, twin-barrel,
shotgun, drum and RPG builds through the production `Weapon` path.
`gun_anatomy_probe` measures parallel bores, the horizontal shell tube, the
under-barrel RPG seat, receiver/handguard joints and cell overflow. Without
`--headless` it also writes the anatomy screenshots; headless runs skip the
pixel captures on the dummy renderer but keep every measurement check.
