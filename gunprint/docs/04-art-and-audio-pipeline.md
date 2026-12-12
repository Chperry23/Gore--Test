# 04 — Art and audio pipeline

Everything here assumes CC0 low-poly art and a solo schedule. The numbers in §1
were measured from the actual files, not read off a store page.

## 1. The dungeon kit, measured

`assets/dungeon/kit/` — 47 models from *Updated Modular Dungeon (May 2019)* by
Quaternius, CC0. Measured from the OBJ vertices:

| Model | Nominal size (m) | Measured vertex extent (m) | Notes |
|-------|------------------|----------------------------|-------|
| `Floor_Modular` | 2.000 × 2.000, 0.25 thick | 2.001 × 2.005 × 0.250 | The grid unit. Everything else is a multiple of 2 m. |
| `Wall_Modular` | 2.000 w × 2.000 h × 0.440 d | 2.001 × 2.005 × 0.438 | Same 2 m module. |
| `Stairs_Modular` | 2.013 × 2.019 × 2.052 | 2.013 × 2.019 × 2.052 | Fits one cell, rises one level. |
| `Arch` | 4.100 × 4.010 × 0.990 | 4.104 × 4.010 × 0.993 | Spans two cells. |
| `WallCover_Modular` | 2.010 × 0.432 × 0.509 | 2.010 × 0.432 × 0.509 | Trim for wall faces. |
| `Stairs_SideCover` | 0.443 × 2.031 × 2.059 | 0.443 × 2.031 × 2.059 | Edge piece. |
| `Trap_spikes` | 1.989 × 1.173 × 1.989 | 1.989 × 1.173 × 1.989 | A hazard that fits one cell exactly. |

The *nominal* column is the design spec — what the kit is meant to be, and what
the 2 m room grid snaps to. The *measured* column is what the vertices actually
say, re-read from the `.obj` files. The two differ by up to 6 mm on the big
pieces, which is invisible when rooms snap to 2 m cells but visible if you butt
two pieces together without a small overlap. Build rooms from the nominal grid;
use the measured figures only when something has to touch exactly.

All pivots are **centred**. The kit has **no ceiling pieces** — which is fine
given the dark-skybox decision (F-10), and is the reason a room shell is a floor
plus four walls and nothing else.

Consequences for level building:

- **Room sizes are quoted in 2 m cells** (F-05): ordinary arenas are 12×9
  (24 × 18 m) and boss arenas are 16×12 (32 × 24 m). The room is still built on
  the same 2 m kit grid; the bigger footprint is what gives a 5 m/s player and
  ranged enemies room to move.
- A doorway is a **2 m gap with an `Arch`**, so a door is one cell wide by
  construction. No bespoke door meshes needed. The gap is cut at the middle of
  its wall, and `Room.place_player` puts the player at the doorway opposite the
  one they used, so walking a doorway straight takes you through the matching
  gap in the next room rather than off the line.
- A ramp is `Stairs_Modular`; it rises exactly 2 m, which matches one wall
  height. Verticality (F-08) is therefore free where the kit already supports it.

### KayKit dressing prefabs

A second CC0 set, KayKit's *Dungeon Remastered*, supplies four authored props in
`assets/kaykit/props/`: `torch_lit.glb`, `banner_red.glb`,
`barrel_large_decorated.glb` and `rubble_large.glb`. They are imported as normal
Godot scenes, wrapped in `scenes/props/kaykit_brazier.tscn`,
`kaykit_banner.tscn`, `kaykit_barrel.tscn` and `kaykit_rubble.tscn`, and placed
by `RoomDressing._build_kaykit_dressing()`. The brazier carries its own warm light and
animated flame; the barrel carries a collision body; the banner and rubble are
visual dressing. `Room` exposes the counts and a `kaykit_dressing` toggle in the
Inspector, so a designer can open the prefabs, scale them, or disable the set
per room.

## 2. Kit → MeshLibrary

`tools/build_meshlibrary.gd` loads every imported `.obj`, builds a `MeshLibrary`
and saves `assets/dungeon/dungeon_library.tres`. Item names are the model file
names, so a `GridMap` cell can be picked by name in code and by eye in the
inspector.

Why a MeshLibrary rather than a folder of scenes:

- `GridMap` requires one (A7).
- It gives you a single asset that can be droppped into any room scene.
- The measured AABB of each item is printed by the builder, which is how §1's
  table was produced, and re-running it is how you catch a kit update that
  silently changes scale.

The builder is idempotent: re-run it after adding a model and the library
regenerates. It skips `.blend` and `.fbx` on purpose — Godot can only import
`.blend` with a Blender binary configured, and this machine has none.

## 3. Gun parts

The gun is now assembled from the same cells the player edits. The project uses
the CC0 Quaternius **Sci-Fi Modular Gun Pack** as separate parts, not the seven
assembled guns that were imported first. Those seven now sit in ignored
`reference/guns/`; nothing loads them at runtime. The official pack page is
https://quaternius.com/packs/scifimodularguns.html (78 models, untextured, CC0);
the shipped modular GLBs were checked against that source and the existing
showcase mirror.

### The visual contract

`PartDef` carries `visual_scene`, `visual_scale` and `visual_offset`. A wrapper
in `scenes/parts/<id>.tscn` embeds one pack GLB (or a custom grid-native scene)
and is fitted inside the part's `footprint × depth`. A part with no scene still
assembles as a class-coloured blockout, but every shipped part has a wrapper
and `validate_resources` fails if one is missing or empty.

Canonical part space:

- 1 unit = 1 m, 5 cm cells.
- **+X forward, +Y up, +Z right**; origin at the footprint centre.
- The wrapper is centred and fitted to the footprint; adjacent parts meet at
  the same cell face. There is no 6% gap between a receiver and its barrel.

### What is a pack wrapper and what is custom

Pack wrappers: the four barrels and the two box/stick magazines, plus the
Polygonal pack attachments (two muzzle devices, a vertical grip, a tactical
light, two scopes and three sights). The Quaternius barrels carry a dark rear
collar that plugs into the receiver socket, and both magazines carry a well lip;
every imported surface is normalised onto the shared `gun_mat_*` palette
instead of keeping its flat imported grey. These joints are the reason a barrel
no longer meets the receiver as a hard step. Custom grid-native scenes: receiver
(basic/compact), grip, stock, fire-control group, 9 mm drum, 12 ga shell tube,
long handguard, ring sight and compensator. The pack bodies
include integrated grips and long tails, so their AABBs cannot be centred in a
single receiver cell without detaching the barrel and magazine. The custom
chassis is deliberately blocky: it reads as a printed receiver, fills its cells
and gives the pack parts something to bolt onto. Its surfaces follow the
reference sheet’s light-upper / dark-lower split, with the pack’s warm orange
used only as trim; the lower receiver, grip and stock are dark gunmetal rather
than one pale body colour. The three palette materials are shared from
`assets/materials/gun_mat_*.tres`, and `GunAssembler.tinted_color()` keeps their
luminance separation when a filament tint is applied.

`GunMaterialContract.prepare()` is what makes that hold for imported geometry:
before the tint it walks every mesh surface and maps it onto body (light), dark
(low luminance) or accent (warm) with the palette’s authored roughness and
metalness, so a Quaternius barrel, a pack attachment and a grid-native receiver
share one finish and differ only by the filament each was printed in. Authored
glow (the tactical light’s lens) is left untouched. `validate_resources`
(`-- material language --`) asserts one palette value per placement with no
missing or off-palette material.

### Assembly

`game/player/gun_assembler.gd` is the single source for the held gun, the
in-game bench preview and the standalone editor preview:

- Grid X maps to local +X, grid Y to +Y, cell centre to local origin.
- The assembler fits each wrapper, applies the filament tint, computes the
  muzzle/grip/foregrip anchors and scales the whole gun into the viewmodel
  range.
- The bench preview rotates the assembled gun 90° so the barrel runs across the
  panel; the editor demo uses the same assembly at real metres over a 5 cm grid.
- The viewmodel arms use the computed grip and foregrip anchors. Their sleeves
  were slimmed because the grid guns are thinner than the old whole-gun meshes.

### Rules

- **Mirror is a depth-side reflection on Z**, not a front/back X flip. The grid
  footprint stays put and the badge reads `L`/`R`; asymmetric parts opt out
  through `mirrorable = false`.
- **One material language.** Every wrapper — custom or imported — resolves to
  the shared `assets/materials/gun_mat_{body,dark,accent}.tres` palette through
  `gun_material_contract.gd`. Imported per-surface greys are gone; the filament
  tint then preserves the palette’s light/dark split so class trim stays
  readable.
- `poly_budget`: 400 per part, 1200 for a receiver. Enforced by review, not code. The Polygonal pack attachments are the documented exception and carry their measured counts.
- **Gun-to-hand scale:** the viewmodel is presented at ×1.1 and the assembled
  gun is clamped to a 0.60 m view length; the arm rig is 0.78 (firing) / 0.72
  (support). Measured in game: the starter presents 0.33 m, the printed grip is
  28 × 48 mm, the glove palms are 72–73 mm across (2.4–2.9 grips), the firing
  palm sits 3.1 cm from the grip anchor and the support palm 3.6 cm from the
  fore-end anchor, 14–19 cm ahead of the firing hand. `validate_resources`
  asserts the static numbers and `smoke_test` the live hand placement.
- Reference palette: light grey upper/body, dark gunmetal lower/grip/stock and
  warm orange accent only. The filament tint is applied on top; it does not
  replace that light/dark split. The bench preview uses a lower studio key/fill
  than the dungeon so those authored values read accurately at the bench.
- `workbench/part_calibration.tscn` is the calibration scene: 5 cm grid, the
  wrapper, its AABB and live scale/offset fields that write back to the
  `PartDef`. The grid is clear behind the mesh; no translucent footprint box
  tints the part being judged.

## 4. Rendering

- **Viewmodel:** an assembled part hierarchy under the main camera. The gun and
  its authored arms share the same viewmodel transform, so the hands move with
  the recoil, bob and reload instead of floating over it. Player shots spawn at the authored
  `Viewmodel/Muzzle` marker and aim from that muzzle to the camera's crosshair
  hit point, so tracers both leave the gun and land where the crosshair is. The
  intended no-SubViewport clipping fix (`z_clip_scale` + `fov_override`, A3/I-03)
  is **not implemented**
  yet, so the viewmodel can clip into walls.
- **Instancing:** forward+ auto-instances identical mesh + material pairs. That
  is why the palette shares materials: a room full of identical crates is one
  draw call, a room of 12 uniquely-textured crates is 12.
- **Occlusion culling** on room shells. Without ceilings, walls are the only
  occluders, so culling is conservative — measure before relying on it.
- **Materials:** seven CC0 Poly Haven PBR sets under `assets/dungeon/pbr/`,
  applied through `game/dungeon/dungeon_materials.gd`. The kit OBJs have no UVs,
  so shell and prop materials use world/local triplanar mapping; the zone
  palette survives as a material tint, and floors use fixed per-variant tint
  offsets instead of a material per tile.
- **Lighting:** dark ambient tinted per zone, emissive flames and props, four
  perimeter torches plus a centre fill per arena, and shadowed braziers on
  High. SDFGI provides the dynamic bounce that a procedurally rebuilt room can
  use; SSAO/SSIL keep contact, and SSR shows the wet Crypt floor. Quality can
  disable any of these in `game/ui/display_settings.gd`.
- **Post:** one toggleable vignette (`assets/shaders/post_fx.gdshader`). There
  is no grain and no chromatic aberration.
- **Anti-aliasing:** 4x MSAA for 3D and 2x MSAA for 2D; screen-space AA is off
  by default. The white gun edges and torch posts were the worst aliasing cases
  before this. TAA is selectable in Graphics but off by default because its
  ghosting fights the fast viewmodel.

## 5. Gore

The cheap GMod route, matching your description (H-01):

```text
Enemy (CharacterBody3D + rig)
  ├── health / hitboxes
  └── on death:
        ├── ragdoll (RigidBody3D per bone, or a single body + joints)
        ├── 4–6 gib chunks (RigidBody3D, small convex shapes)
        ├── blood particle burst (GPUParticles3D, one-shot)
        └── decal (pooled, capped, oldest faded)
```

Rules:

- **Cap simultaneous gibs per room** (~40) and freeze bodies still for 3 s.
- **Decal pool ~64 per room**; oldest fades. A long fight must not become a
  frame-time cliff (H-02).
- **Gibs are inert**: no damage, no collision with the player's movement, only
  with the floor and each other. Comedy, not physics puzzles.
- **Overkill creates gibs; a clean kill ragdolls.** That difference is a reward
  for a big gun and it costs one `if`.
- A **gore toggle** disables decals and gibs but keeps hit flashes (H-12).

### The shipped burst

The first version was a quad with no albedo texture and no lifetime curves: hard
red squares that held full brightness to the last frame and then vanished. The
shipped effect is one 0.7 s burst of 14 particles over a vendored CC0 sprite
(`assets/vfx/blood_spray.png`, grayscale so the vertex tint owns hue): launched
upward with a 65° spread at 1.5–5.0 m/s under 18 m/s² gravity, drawn twice — a
0.45 m spray pass and a 0.85 m, 35 %-alpha halo pass of the same particles (each
particle is then scaled 0.03–0.09 by the process material).

Both passes carry an alpha ramp that reaches zero before the particle's end and
a scale curve that opens then shrinks, so nothing pops out on the last frame.
The merged decal batch uses `assets/vfx/blood_decal.png` as its albedo. The smoke
suite asserts the texture, the ramp and the curve, so the placeholder cannot come
back unnoticed.

## 6. Audio

### Three-layer weapon model (H-07)

| Layer | Length | Job | Source |
|-------|--------|-----|--------|
| **Mechanism** | 30–120 ms | The transient: sear, spring, bolt. Sells responsiveness. | Layer several one-shots with slight random pitch |
| **Body** | 50–200 ms | The report. Sells power and caliber. | One sample per caliber family |
| **Tail** | 0.3–2 s | The room. Sells space and distance. | Reverb send, not baked into the sample |

Mix parameters per part class, not per gun: the barrel sets the body, the fire
control sets the rhythm, the filament adds a filter character (a TPU gun sounds
dull and thuddy, carbon sounds sharp). That is how 40 parts get 40 voices without
40 sample sets.

### Everything else

- **Impact sounds (design target):** four families (flesh, bone, metal, stone) ×
  3 variants. Shipped: one `hit_flesh` and one `hit_stone` cue; H-13 is open.
- **Telegraphs:** every enemy attack has a distinct sound, panned from its world
  position. In a 360° game this is the only channel that works behind you (G-16).
- **Printer (design target):** idle hum, print whir and completion chime,
  audible from the next room, so it doubles as navigation. The shipped printer
  is silent; H-15 is open.
- **Music (design target):** one ambient loop per zone, one intensity layer that
  fades in on combat. Shipped: menu, dungeon and boss beds; the dungeon bed is
  shared by all three zones and boss beds are selected by boss floor, with no
  combat intensity layer (H-08 gap).
- **Silence:** music drops on boss reveal; ambient stops in secret rooms (H-14).

### Sliding

The slide loop is a separate Ogg, not a cut of a one-shot and not a cut of the
title screen's debris take. Reusing that recording made every slide sound like
the intro, so `assets/audio/sfx/slide_loop.ogg` is synthesised instead:
`python tools/make_slide_loop.py` builds 1.80 s of band-limited noise (bright
scrape over a low body, with a sparse crackle for grit) and encodes it to Ogg.
A loop point cut into a compressed sample pops at the seam
(godotengine/godot#64775), so the generator's own last 0.25 s is equal-power
crossfaded onto its head, and the file loops without a click. Regenerate it with
that command; nothing from `melt_debris.mp3` is involved.

At runtime the loop sits on a `Slide` bus under `SFX` (created at startup) and
follows speed continuously: pitch **0.90 → 1.30** over **2 → 14 m/s**, volume
−12 → −2 dB, lowpass **700 → 6000 Hz**. The filter is what keeps a 14 m/s slide
from sounding like a chipmunk, and the SFX slider stays the single loudness
owner. `Sfx.slide_active` is reconciled against the player's slide state once
per physics frame, so a jump-out or a ceiling lock cannot leave the loop
running.

### Shipped samples

The design above is implemented with CC0 samples rather than a synth: Juhani
Junkala's Stage 2 / Boss Fight tracks for the dungeon and boss beds, with an
owner-supplied track (no licence claim, see `THIRD-PARTY.md`) on the menu;
a looping dungeon room tone; a gunshot set with four calibers; and OpenGameArt /
Kenney one-shots for impacts, telegraphs, UI, printing and pickups. Music and
ambience crossfade on their own buses, SFX plays through a 2D/3D pool, and
Master/Music/SFX volumes persist in `user://gunprint_meta.json`. The cue library
and bus routing live in `game/autoload/sfx.gd`. The light, heavy and 12ga
sources arrived as multi-take recordings, with a second near-full report or
several later gunshots in each file; the empty-trigger source held seven clicks.
All are cut to their first report, because playing the whole file made one
trigger pull fire several sounds. `smoke_test` caps every gun cue's length
through `Sfx.ONE_SHOT_MAX_SECONDS`.

### Sources

Quaternius and KayKit (CC0 models), BenHickling's *Animated Fire* (CC0), Juhani
Junkala (CC0 music), OpenGameArt and Kenney CC0 samples. Nothing from Freesound's
CC-BY-NC pool, and no FMOD or Wwise — see `06-toolchain-and-licence-matrix.md`
and `THIRD-PARTY.md`.

## 7. Gun feel parameters

The dials that decide whether two builds feel different (B-19). The shipped
rows are data-driven; the rows marked as gaps are design targets, not behaviour:

| Parameter | Where | Range | Effect |
|-----------|-------|-------|--------|
| `fire_rate` | part stats | 0.5–20 | Rhythm. The strongest identity signal after sound. |
| `recoil` | part stats | 0–5 | Camera kick per shot, recovers over 0.25 s. |
| `spread` | part stats | 0.01–15° | Cone at 10 m. |
| Camera kick pattern | per class | — | Not implemented: recoil adds a random yaw cone (B-12 gap). |
| Viewmodel bob | per gun | fixed | Fixed bob; mass does not scale it (C-15 gap). |
| Sway | per gun | — | No sway; `handling` is not read (C-15 gap). |
| Hit-stop | global | 0–40 ms | Optional; must never change game timing (B-20). |
| Muzzle flash | per caliber | 40–120 ms | Lights the room for one frame; sells power cheaply. |

## 8. Asset checklist for a new part

1. A `scenes/parts/<id>.tscn` wrapper with its mesh centred in footprint
   space (+X forward, +Y up, +Z right), ≤ 400 tris.
2. A small material set: shared `gun_mat_body` / `gun_mat_dark` / `gun_mat_accent`
   for a custom wrapper, or the pack’s per-surface gunmetal/polymer materials
   for an imported wrapper; the filament tint is applied by the assembler.
3. `.tres` with `footprint` matching the mesh's real size / 0.05, plus
   `visual_scene`, `visual_scale` and `visual_offset`.
4. `connect_faces` set to the faces that actually touch something — except a
   barrel's front, which stays off its mask because the muzzle seat bonds by
   class (`02-weapon-part-spec.md` §3).
5. A crude sound pair (mechanism + body) if it moves.
6. Run the validator.

Six steps, no code, same for part 4 and part 40.
