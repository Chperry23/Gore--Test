# Polygonal Modern Weapons Collection 1 — shipped subset

Source: https://opengameart.org/content/polygonal-modern-weapons-collection-1-asset-package
Author: **Aligned Games**. Licence: **CC-BY-SA 3.0** (see `LICENCE-CC-BY-SA-3.0.txt`).
The pack is also offered under GPL 3.0; this project uses the CC-BY-SA option.

The unmodified evaluation copy and the per-asset conversion notes stay in
`reference/polygonal_pack/`. This folder contains only what the game loads.

## What ships

- `parts/`: nine modular attachments, converted from FBX with FBX2glTF 0.9.7
  and wrapped by `scenes/parts/<id>.tscn`. Every mesh is one object, so it is
  used whole — the same contract as the Quaternius barrels.
  - `compensator_1`, `silencer_1` (MUZZLE)
  - `grip_1` (GRIP)
  - `flashlight_1` (LIGHT)
  - `scope_1`, `scope_4`, `sight_1`, `sight_2`, `sight_3` (OPTIC)
- `ammo/`: `rifle_bullet_1` (player projectile visual) and
  `shotgun_bullet_1` (ejected 12ga casing).
- `props/`: `explosive_1`, `knive_4` and `rocket_1` are shipped gameplay
  content, wrapped by `scenes/props/grenade_prop.tscn`,
  `scenes/props/knife_prop.tscn` and `scenes/props/rocket_prop.tscn`.
  `explosive_1` is the lootable grenade that the player throws and that arcs,
  fuses and blasts; `knive_4` is the zero-ammo melee knife shown in the
  viewmodel swing; `rocket_1` is the projectile spawned by the RPG's
  `Weapon.try_launch()`. `explosive_3` (stick charge) remains imported but
  unplaced and unreferenced by gameplay. `rocket_launcher_1.fbx` is not used,
  converted or shipped: it is a merged whole weapon, not a modular tube.

`PackProp` fits each prop mesh to a real-world length at load. The pack is
roughly 5x scale with meshes along Z, so neither the grenade nor the knife uses
a fixed node scale; the wrapper sets a target length (17 cm grenade, 40 cm
knife) and optionally leaves the knife's grip end at the node origin. Each prop
also carries its own steel/olive surface, because the pack import's flat
near-white material disappears against the dungeon floor in hand.

No full weapon from the pack is used; the pack's guns are single merged meshes
and cannot be split into grid parts. The RPG is the Quaternius
`Barrel_Grenade_1` tube with custom hardware, not this pack's
`rocket_launcher_1`.

## Scale and materials

The pack is authored roughly 5x real size (node scale 100). The prop wrappers
normalise their own length with `PackProp`, so they do not depend on that
assumption. The part wrappers
are fitted to their 5 cm grid footprint by `GunAssembler`, with per-axis
`visual_scale` in the `PartDef` preserving the silhouette. Each part wrapper
also pre-scales its imported `Model` into metres (0.12-0.22, mesh-dependent),
so the wrapper root is in the same canonical part space as the grid-native
scenes and the joint hardware authored beside it keeps its real dimensions
after fitting. The pack's textures were not included in the zipped source, so
every mesh converts with one flat grey material. `gun_material_contract.gd`
normalises every imported surface onto the project's shared
`gun_mat_{body,dark,accent}` palette (light body, low-luminance dark, warm
accent) with the palette's roughness/metalness, so a pack attachment and a
Quaternius barrel read as one finish; the per-part filament tint then applies on
top. Authored glow, such as the tactical light's lens, is left untouched. Joint
collars, rail clamps and magazine lips land on `gun_mat_dark`.

## Mount contract

Every attachment carries the geometry of the joint it makes, in metres, on the
face that meets its host. `tools/validate_resources.gd` (`-- polygonal pack --`)
checks each one's material, its position on the joining face and its fitted
size, so a wrapper cannot silently ship without its join.

| Parts | Node | Joint |
|-------|------|-------|
| `compensator_1`, `silencer_1` | `ThreadCollar` | 15-16 mm dark collar half-lapped onto the barrel's front face, matching the receiver's `BarrelSocket` |
| `scope_1`, `scope_4`, `sight_1/2/3` | `RailClamp` | dark clamp on the underside, resting on the shared receiver/handguard top rail |
| `grip_1`, `flashlight_1` | `RailBlock` | dark block on top, bonding up into the handguard or receiver underside |

The rest of the contract is grid-native: barrels carry a `JointCollar` that
plugs into the receiver's `BarrelSocket`, receivers and the long handguard each
author a `TopRail` on their own top face (so a handguard in the receiver's top
row continues the rail), magazines carry a `WellLip` and the receiver a
`MagWell`. The tactical light owns a real `SpotLight3D`: it is live on
the held gun and switched off by `GunAssembler.set_lights_enabled()` in the
bench and editor previews so the print bed is never floodlit.

## Mesh budget

Measured triangles: silencer 252, grip 256, sight 1 526, compensator 556,
light 672, scope 1 792, sight 3 832, sight 2 874, scope 4 1226. These exceed the
project's 400-triangle soft ceiling; each part records its measured count in
`poly_budget`, and the pack is the documented exception because Blender is not
available in this toolchain to decimate it.
