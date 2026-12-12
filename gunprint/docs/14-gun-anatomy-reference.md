# 14. Gun anatomy reference and the capture probe

This is the reference the gun art is held to: what the real parts are, roughly
what size they are, and how the shipped wrappers compare. It also documents
`tools/gun_anatomy_probe`, the pass that renders every part and every build and
measures the assembled gun, so "does it match a real gun" is a check and not an
opinion.

## Why a dedicated probe

The project's existing capture passes write 1920×1080 PNGs of about 1 MB. That
is fine for a human, but it is unreadable by an image tool with a small size
limit, so the gun art had never actually been inspected against references. The
probe writes the same frames plus a `_view.jpg` copy (1280 px, q86, roughly
50–160 KB) beside each PNG, which makes every sheet reviewable. It is a normal
tool scene in the project's figure-pass style: run it, read the console, open
the sheets, and it exits non-zero when a measurement leaves its band.

```
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . \
    --resolution 1600x900 res://tools/gun_anatomy_probe.tscn
```

Output in `screenshots/`:

| File | What it shows |
| --- | --- |
| `gun_parts_sheet.png` | all parts, orthographic side, 5 cm cell outline, labelled |
| `gun_parts_3q.png` | the same parts at 3/4, to catch flat slabs |
| `gun_builds_side.png` | eleven builds at 1:1 (starter, compact, 12ga, drum, long, irons, 5.56, .308, revolver, RPG, twin) with a 10 cm ruler and a 1:1 AR-15 side profile behind each |
| `gun_held_starter/12ga/long/drum/rpg.png` | first-person held frames for the same builds |
| `gun_anatomy.json` | every measurement, its band and every check |
| `*_view.jpg` | 1280 px copy of each sheet |

## The reference numbers

Values are industry-typical for an AR-pattern carbine; the exact numbers vary by
part. They are used as targets, not as a tolerance stack.

| Area | Real part | Reference | Sources |
| --- | --- | --- | --- |
| Barrel | 5.56/.223 and 9 mm barrel tube | 16–19 mm at the muzzle, 25–30 mm barrel nut/collar | [Barrel (firearms)](https://en.wikipedia.org/wiki/Barrel_(firearms)) |
| Upper receiver | houses barrel, handguard, gas system, bolt carrier, charging handle, ejection port | ~25 mm wide, ~40 mm above the bore line to the rail | [AR-15 style rifle](https://en.wikipedia.org/wiki/AR-15_style_rifle) |
| Lower receiver | trigger group, safety, bolt catch, magazine release, buffer tube, grip | same width, ~55 mm below the bore | [AR-15 style rifle](https://en.wikipedia.org/wiki/AR-15_style_rifle) |
| Bolt carrier group | bolt, carrier, gas key, cam pin, firing pin, extractor | ~180 mm long, 25 mm across | [Bolt carrier group](https://en.wikipedia.org/wiki/Bolt_carrier_group) |
| Gas system | gas port, gas block, gas tube into the carrier key | block ~20–30 mm tall over the barrel | [Gas-operated reloading](https://en.wikipedia.org/wiki/Gas-operated_reloading) |
| Top rail | Picatinny (MIL-STD-1913) | 21.2 mm across, 1.24 in (31 mm) from bore to rail top | [Picatinny rail](https://en.wikipedia.org/wiki/Picatinny_rail) |
| Handguard | free-float tube, M-LOK slots, rail continuous with the receiver | 38–50 mm outer diameter, 7–15 in long | [Handguard](https://en.wikipedia.org/wiki/Handguard) |
| Iron sights | front post and rear aperture on one sight plane | 2.6 in (66 mm) above the bore | [Iron sights](https://en.wikipedia.org/wiki/Iron_sights) |
| Optic | red dot or scope on the rail | glass centre 1.5–1.9 in (38–48 mm) above the rail | [Red dot sight](https://en.wikipedia.org/wiki/Red_dot_sight) |
| Pistol grip | rake from vertical | A2 25–30°, modern 15–20° | [Pistol grip](https://en.wikipedia.org/wiki/Pistol_grip) |
| Stock | buffer tube, castle nut, buttpad | length of pull 13.5 in (343 mm) | [Length of pull](https://en.wikipedia.org/wiki/Length_of_pull) |
| Suppressor | tube with mount and end cap | 33–48 mm outer diameter, 120–230 mm long | [Suppressor](https://en.wikipedia.org/wiki/Suppressor) |
| Muzzle brake / hider | ported or slotted device | 40–90 mm long, up to 45 mm across | [Muzzle brake](https://en.wikipedia.org/wiki/Muzzle_brake) |

## What changed in the art

The first pass of wrappers had two structural problems that no amount of detail
could fix:

1. **Every wrapper was stretched to fill its cells.** A barrel fitted to a
   3×1 cell became 5 cm across — wider than the receiver it screws into — and a
   drum became an ellipse.
2. **Parts were modelled as flat slabs** because the depth was pinned to the
   cell's 5 cm.

`PartDef` now offers three ways to fit a wrapper, chosen per part:

- `authored_fit` (new): the wrapper is modelled in metres at real size around
  the cell centre and is not scaled at all. Barrels, receivers, handguards,
  fire control, feed, stocks, grips, the compensator, the flash hider, the bolt
  carrier and the ring sight use it.
- `uniform_fit`: one factor for all axes (accessories that must not stretch).
- default per-axis: only the blockout fallback still uses it.

Real guns also *overhang* their mount cells, so the validator now accepts three
declared overhangs instead of pretending everything fits in a box:

- `overhang_down_m` — a handguard wraps the barrel row beneath it (5 cm), and an
  optic's mount bridges down from its cell to the receiver rail (6 cm).
- `overhang_back_m` — a stock's receiver extension and buttpad.
- `overhang_forward_m` — a stock's mount spigot, and the receiver's barrel
  socket, which have to overlap to read as one joint.

## The measurements and their bands

| Measurement | Band | Why |
| --- | --- | --- |
| barrel tube OD / receiver depth | ≤ 0.55 | the older art was 1.19–1.33: the barrel was fatter than the receiver |
| handguard rail vs receiver rail | ± 1 mm | one continuous sight line, no step at the receiver |
| handguard clearance over the barrel | ≥ 6 mm | a free-float tube, not a sleeve touching the barrel |
| handguard coverage of the barrel | 0.60–1.35 | the tube has to actually cover the barrel |
| sight plane over the bore | 66 ± 8 mm | iron-sight height; optics are authored into the same band |
| front and rear sight agreement | ≤ 1 mm | two sights on one rail are a pair only if they share a plane |
| optic underside / housing height | ≥ 42 mm / ≤ 62 mm | clamps to the rail instead of filling its row |
| bench preview gun height | 70–85% of the panel | measured from rendered pixels, not from the camera's arithmetic |
| grip rake | 15–30° | authored `grip_angle_deg` metadata on the wrapper |
| length of pull | 150–260 mm | see the deviation note below |
| brake / hider length | 40–90 mm, OD ≤ 45 mm | real device sizes |
| suppressor OD | 33–48 mm | real can sizes |
| presented scale | 0.85–1.02 (rifle), 0.95–1.02 (pistol) | the old 0.60 view scale made a rifle a toy in the hands |
| gap between touching parts | ≤ 0.5 mm | the printed gun must not float apart |
| wrapper outside its cells | ≤ 2 mm | plus the declared overhangs above |

## Iron sights and optic height

The gun ships a front and a rear iron sight as two `OPTIC` parts:

| Part | Cells | Mounts on | Shape |
| --- | --- | --- | --- |
| `sight_front` (“Front Iron Post”) | 1×1, connects `DOWN` | handguard or receiver top rail | orange post rising above two protective ears |
| `sight_rear` (“Rear Iron Sight”) | 1×1, connects `DOWN` | receiver top rail | winged aperture |

Each wrapper carries an `AimPoint` marker on its line of sight. The probe measures
both markers on the assembled `irons` build, requires both parts to be present,
and requires the two planes to agree within 1 mm. The shipped pair sits 181 mm
apart on the rail, 64 mm over the bore, 0.00 mm out of agreement.

The handguard connects `UP` so a front sight can clamp to its rail; the front and
rear sights are the same height by construction, and the marker check is what
keeps them that way if either wrapper is edited.

Sighting parts share the top rail, so `BuildValidator` allows two optics and at
most one magnified one (`sight_pack_1` is the “Mini Reflex Sight”; `sight_pack_2/3` and `optic_ring` do not magnify;
`scope_pack_1` and `scope_pack_4` do). Every optic wrapper is also checked on its
own: its underside has to reach the rail (≥ 42 mm over the bore) and its housing
may be at most 62 mm tall, with the sight line inside the 66 ± 8 mm band. The pack
optics carry `visual_offset` and `overhang_down_m = 0.06` so they drop onto the
rail instead of filling a cell, and `scope_pack_4` is scaled to a real scope body.

## Underbarrel tube, launcher and held drum

Three fitted pieces needed explicit treatment in the assembled gun:

- **12ga shell tube.** `feed_12ga` is a horizontal 3x1 tube seated under the
  barrel (`UP` face, one row below, X overlap), 18 units, with a 2x1 extension
  that bonds tube-to-tube for another 12. Two barrel bands and an end cap keep it
  attached in silhouette. It is a feed, not a magazine: it does not hang
  vertically from the receiver.
- **RPG launcher.** `barrel_rpg` is a 4x1 tube with a venturi, heat shield and
  clamp. It bonds under a host barrel through the same underbarrel seat, keeps
  its own muzzle, and fires on RMB for one grenade. The grenade warhead is the
  Polygonal `rocket_1` projectile with impact splash; the HUD counts launchers
  separately and shows the grenade pool.
- **9mm drum.** The 2x2 drum keeps its 24-unit capacity and pistol family,
  including .45. Its axis now runs down the bore, with the pivot and feed
  tower squared to the receiver's magwell; the face reads from the front and
  the body reads as a canister from the side. The stage captures
  (`screenshots/bench_stage_drum_yaw*.png`) show both profiles, and the held
  view hides most of it behind the viewmodel and hands.

The mount snap is measured by `tools/gun_anatomy_probe.gd`: joint gaps <= 0.5 mm,
rail steps <= 1 mm, parallel twin bores, the horizontal 12ga tube and the
under-barrel launcher seat. Stocks now seat vertically onto the receiver's
stock line instead of keeping their top-row cell centre: a one-cell stock can
only top- or bottom-align with a two-cell receiver, so the socket datum is what
makes the buttstock read level with the bore. Stocks declare a 30 mm vertical
allowance for that seat; a single barrel, its muzzle device and the 12ga tube
declare 60 mm because they are a full half-cell from a top-row socket. Feeds
and launchers keep their grid row and receive only a vertical seat so ballistic
bores stay parallel. Optics keep their authored vertical seat; fire control and
handguards are not moved because their silhouettes live inside their cells. A
lone barrel also takes the receiver's
bore height, which is what pulls a barrel placed on the receiver's top row down
to the muzzle line; two or more ballistic barrels keep their authored row
separation so twin bores stay parallel.

### Wrapper triangle counts

Measured with `Mesh.get_faces()` over each shipped wrapper, including the
grid-native collars and rails. The soft budget is 400 triangles.

| Wrapper | Tris | Over budget |
|---|---:|---|
| `barrel_rifle` | 1,237 | yes |
| `barrel_rifle_heavy` | 466 | yes |
| `barrel_pistol_long` | 380 | no |
| `barrel_rpg` | 773 | yes |
| `feed_rifle` | 284 | no |
| `feed_rifle_short` | 232 | no |
| `feed_pistol_long` | 232 | no |
| `feed_revolver` | 746 | yes |
| `handguard_short` | 288 | no |
| `stock_rifle` | 548 | yes |
| `grip_rifle` | 893 | yes |

## Bench presentation

`tools/bench_framing_probe.gd` boots the real game, opens the real bench and
measures panel pixels in the new stage: the gun is rendered on a flat magenta
background, every non-background pixel is boxed, and the box height is divided by
the panel height. The stage is a SubViewport at 4x MSAA and 2x 3D scale, framed
from `GunAssembler.visual_bounds` with a 0.35 m minimum reference, so the whole
build stays inside the panel at yaw 0/90/180/270 and at both pitch clamps. The
old 45-degree in-plane tilt (`PREVIEW_TILT_DEG`) and orthographic 1.22 pad are
gone; the probe now checks the live stage path and orbit captures instead.

## Known deviations from the reference

- **Length of pull is 150–260 mm, not 343 mm.** The build bed is 14 cells
  (0.70 m) and the assembled 12ga is about 0.45 m long, so a real 343 mm LOP
  cannot fit inside a printable bed. The band is scaled to the bed; the stock
  now carries a receiver extension, castle nut and buttpad so the silhouette
  reads correctly even though the absolute number is short.
- **The receiver is 45 mm deep**, a little wider than a real 25 mm forged
  receiver, because every part in this game is 5 cm deep at the cell level and
  the receiver has to carry the hand, the rail and the socket.

## Related

- `docs/02-weapon-part-spec.md` §9 — the presentation contract for wrappers.
- `tools/bench_framing_probe.gd` — the rendered-frame bench framing check.
- `tools/gun_anatomy_probe.gd` — the pass itself, bands at the top of the file.
- `screenshots/gun_*` — the evidence set produced by the last run
  (`gun_sights_closeup` is the sight pair at 1:1, `gun_bench_*` the bench panel
  and its magenta measurement frame).
