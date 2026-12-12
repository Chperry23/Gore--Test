# Third-party notices

This project ships third-party assets and an engine. This file is the manifest
required to keep the release legal. It lists what is actually on disk, not what
might be added later.

Last updated: 2026-12-05

## Engine

**Godot Engine 4.7.2** — MIT License — https://godotengine.org
Copyright © 2007–2026 Juan Linietsky, Ariel Manzur and the Godot Engine
contributors. The engine's `COPYRIGHT.txt` is included with every export.

## 3D art

All third-party 3D assets are **CC0 1.0 Universal** (public domain dedication),
except the **CC-BY-SA 3.0** Polygonal weapon pack (see below; its share-alike
terms cover those meshes and derivatives) and the owner-supplied player body
rig, whose licence is still unverified (see below and **Provenance gaps**).
Attribution is not legally required for the CC0 packs; it is recorded here
because provenance prevents future confusion. The relevant licence text is
shipped beside each pack.

### Dungeon kit

**Updated Modular Dungeon (May 2019)** — Quaternius — https://quaternius.com
47 models imported as OBJ into `assets/dungeon/kit/` and compiled into
`assets/dungeon/dungeon_library.tres`. All `.obj` and `.mtl` files from the
pack's `OBJ/` folder are used; `.blend` and `.fbx` copies are not imported.

### KayKit dungeon dressing

**Dungeon Remastered (1.0)** — Kay Lousberg / KayKit — https://kaylousberg.itch.io/kaykit-dungeon-remastered — **CC0 1.0**
Four GLB props imported into `assets/kaykit/props/`: a lit standing torch, red
wall banner, decorated barrel and rubble pile. They are wrapped as normal
editor scenes under `scenes/props/kaykit_*.tscn` and placed by
`game/dungeon/room_dressing.gd`; the unmodified licence is at
`assets/kaykit/LICENSE.txt`. The source repository is
https://github.com/KayKit-Game-Assets/KayKit-Dungeon-Remastered-1.0.

### Dungeon PBR textures

Seven **CC0 1.0** Poly Haven materials, downloaded on 2026-12-02 through the
public Poly Haven API (no account or key) as 1K JPG diffuse + OpenGL normal
maps. They live under `assets/dungeon/pbr/<slug>/` and are applied triplanar by
`game/dungeon/dungeon_materials.gd`; the source maps are unmodified, and the
zone palette is applied only as a material tint at runtime. Poly Haven asks
that its library be identified as the source of the assets.

| Material | Author | Source |
|---|---|---|
| Cobblestone Floor 04 | Rob Tuytel | https://polyhaven.com/a/cobblestone_floor_04 |
| Castle Wall Slates | Rob Tuytel | https://polyhaven.com/a/castle_wall_slates |
| Cobblestone Floor 07 | Rob Tuytel | https://polyhaven.com/a/cobblestone_floor_07 |
| Castle Wall Variation | Rob Tuytel | https://polyhaven.com/a/castle_wall_varriation |
| Metal Plate | Rob Tuytel | https://polyhaven.com/a/metal_plate |
| Broken Wall | Rob Tuytel | https://polyhaven.com/a/broken_wall |
| Wood Planks | Amal Kumar | https://polyhaven.com/a/wood_planks |

### Kick boot

**Brown Leather Boot** — mint.gg free 3D models — https://mint.gg/free-3d-models/brown-leather-boot — **CC0 1.0**
One 19,476-triangle GLB and its 1K diffuse, normal and ORM maps ship as
`assets/third_party/leather_boot_cc0.glb` and
`assets/third_party/leather_boot_cc0_{diffuse,normal,orm}.jpg`. It is the
first-person kick viewmodel loaded by `game/player/boot_asset.gd`; the wrapper
normalises the arbitrary source units to 0.18 scale. The source and licence
are recorded in `assets/third_party/leather_boot_cc0.LICENSE.txt`.

### Player body rig — security guard (owner-supplied, licence unverified)

`assets/characters/guard/` holds the player's visible third-person body: a
65-bone Mixamo security-guard mesh (`source/Guard.fbx`, three JPEG body/head/gear
textures) and sixteen animation FBX clips in `source/clips/` (walk, back, start,
circle, four crouch walks, rifle crouch walk, rifle walk-to-stop, three injured
walks and a kick). All were supplied by the project owner from
`D:\Downloads\new things\` on 2026-12-04. The FBX metadata identifies Mixamo but
records no account or entitlement; the mesh's download page is unknown.

`tools/rig/build_guard_glb.py` imports the guard, re-links the three textures,
pushes every clip onto an NLA track and exports
`assets/characters/guard/security_guard.glb`, which is the only file loaded at
runtime. The FBX sources are kept out of Godot's import tree by `.gdignore` so
the build is reproducible without shipping an engine import path Godot does not
support. **Confirm the Mixamo/asset terms before release, or replace the rig
with a documented CC0 character.**

### Firearms

**Modular Sci-Fi Guns Pack** — Quaternius — https://quaternius.com — official pack page: https://quaternius.com/packs/scifimodularguns.html
Twenty-one separate modular GLBs in `assets/guns/modular/`, covering bodies,
barrels, grips, magazines, stocks, scopes, sights, a handguard and a cylinder.
Eleven Quaternius modular-pack wrappers in `scenes/parts/` import these meshes
and fit them to the grid. Of the remaining 34 part scenes, 25 are grid-native
primitives and nine are Polygonal attachment wrappers, listed below.
`game/player/gun_assembler.gd` places the wrappers from the printed `BuildDef`,
so the held gun and the bench preview are built from the same cells the player
edits. The full CC0 text is at `assets/guns/modular/LICENCE-CC0-1.0.txt`.
Obtained through the public Quaternius showcase mirror
(`github.com/trebeljahr/quaternius-showcase`) of the original pack.

The eleven wrappers added with the rifle/RPG content are:

| Wrapper | Source GLB | Measured tris | Notes |
|---|---|---:|---|
| `barrel_rifle` | `Barrel_AR_1` | 1,237 | 5×1, 5.56 |
| `barrel_rifle_heavy` | `Barrel_Sniper_1` | 466 | 7×1, rifle family (.308 display tag) |
| `barrel_pistol_long` | `Barrel_Pistol_1` | 380 | 4×1, 10mm |
| `barrel_rpg` | `Barrel_Grenade_1` | 773 | 4×1 launcher; custom venturi, heat shield and clamp. Its flying projectile is Polygonal `rocket_1` (CC-BY-SA 3.0), not a Quaternius mesh. |
| `feed_rifle` | `Magazine_AR` | 284 | 1×2, 20 units |
| `feed_rifle_short` | `Magazine_Sniper_1` | 232 | 1×2, 10 units |
| `feed_pistol_long` | `Magazine_SMG_1` | 232 | 1×2, 14 units |
| `feed_revolver` | `Cylinder_Pistol_1` | 746 | 2×1, 6 units |
| `handguard_short` | `Handguard_Pistol_3` | 288 | 2×1; custom top and bottom rails |
| `stock_rifle` | `Stock_AR_1` | 548 | 3×1; custom collar and cheek riser |
| `grip_rifle` | `Grip_AR_1` | 893 | 1×1; custom rail block and accent panel |

The measured counts come from `Mesh.get_faces()` over each wrapper scene, not from the authored `poly_budget` estimate. Six wrappers exceed the 400-triangle soft budget: `barrel_rifle` (1,237), `barrel_rifle_heavy` (466), `barrel_rpg` (773), `feed_revolver` (746), `stock_rifle` (548) and `grip_rifle` (893).

The Quaternius `Body_*` meshes are deliberately not used: each is a single
body with an integrated grip and tail, which cannot be split into modular grip
and stock cells. The `rocket_launcher_1.fbx` mesh is not used or converted: it
is a merged whole weapon, not a modular tube.

The original seven assembled whole-gun GLBs are preserved for reference in
`reference/guns/`, which carries a `.gdignore`; they are outside Godot's import
tree, are not loaded by the runtime and no longer drive the viewmodel. The
modular wrappers replaced them.

### Polygonal Modern Weapons Collection 1

**Polygonal Modern Weapons Collection 1** — Aligned Games — https://opengameart.org/content/polygonal-modern-weapons-collection-1-asset-package — **CC-BY-SA 3.0**
Fifteen GLB meshes in `assets/guns/polygonal/`, wrapped by `scenes/parts/`,
`scenes/props/` and listed in `assets/guns/polygonal/README.md`: nine
attachments (compensator, suppressor, vertical grip, tactical light, two
scopes, three sights), the rifle bullet projectile, the ejected 12ga shell, the
thrown grenade (`explosive_1`), the melee knife (`knive_4`), and the RPG
projectile (`rocket_1`, wrapped by `scenes/props/rocket_prop.tscn`). The
grenade, knife, rifle round and 12ga casing are shipped gameplay content: loot
drops, the thrown arc/blast, the kick swing, the bullet visual and the ejected
shell all draw these meshes. `rocket_1` is spawned by `Weapon.try_launch()` for
the RPG's impact rocket. `explosive_3` (stick charge) remains imported but
unplaced and unreferenced. The pack's full guns are not used because they are
merged meshes; specifically, `rocket_launcher_1.fbx` is not converted or
shipped. The unmodified source and the FBX conversion notes are in
`reference/polygonal_pack/`; the licence text is at
`assets/guns/polygonal/LICENCE-CC-BY-SA-3.0.txt`. **This is a deliberate
exception to the CC0-only policy:** the share-alike term applies to these meshes
(and derivatives of them), not to the game code, but it must be accounted for in
a closed-source release. The pack is also offered under GPL 3.0; CC-BY-SA 3.0 is
the option used here.

### In-house grid-native gun parts

The four receivers (`receiver_compact.tscn`, `receiver_basic.tscn`,
`receiver_large.tscn`, `receiver_xlarge.tscn`), the older 9mm/.45/12ga barrels,
the 9mm/.45 magazines, the rebuilt 9mm drum and 12ga tube, the 12ga tube
extension, the long handguard, both fire-control groups, the bolt carrier, the
wire brace and buffer stock, the angled and vertical grips, the compensator,
the ring sight and the irons are authored for this project
from Godot primitive meshes. They are deliberately grid-native: each fills its
`PartDef` footprint so it can meet a neighbouring pack barrel, magazine or
handguard. No external mesh or texture is used in these scenes. The rebuilt
9mm drum (`feed_9mm_drum`) and 12ga tube (`feed_12ga`, `feed_12ga_ext`) are
project-authored grid-native rebuilds with no third-party mesh: 24 pistol
units, 18 shotgun units and 12 more in the extension. The Quaternius wrappers
listed above and the nine Polygonal attachment wrappers are the only part
scenes that load an external mesh.

### Creatures

**Easy Enemies Pack** — Quaternius — https://quaternius.com
Four creature GLBs in `assets/enemies/`: `Rat.glb` (thrall), `Frog.glb` (brute),
`Wasp.glb` (archer), `Spider.glb` (boss). Each carries its full rigged clip set
(`Idle`, `Walk`/`Run`/`Jump`/`Flying`, `Attack`, `Death`); `game/enemies/enemy.gd`
switches them from the brain state and velocity.

### In-house viewmodel arms

**Authored for this project** — `scenes/entities/viewmodel_arms.tscn` and
`game/player/viewmodel_arms.gd`. Low-poly gloved/armored forearms built from
Godot primitive meshes (capsules, boxes, cylinders) and posed onto the grip and
fore-end anchors supplied by `GunAssembler`; the reload clip is an authored
`AnimationPlayer` rotation. The forearms were slimmed after the grid guns proved
thinner than the old whole-gun meshes. No external arm asset is used or shipped.
The WRAD ARMS T-pose was evaluated and rejected because it could not be posed
into a believable grip with the compact pistol silhouette.

### In-house printer

`scenes/props/printer.tscn` and `game/dungeon/printer.gd`. Cabinet, bed, gantry,
head, nozzle and spool are authored from Godot primitives; the table is the CC0
Quaternius `Table_Small` dungeon-kit mesh listed above.

## 2D effects

**Animated Fire** — BenHickling — OpenGameArt — CC0 1.0
https://opengameart.org/content/animated-fire

One 640×384 transparent sheet ships in `assets/vfx/fire_1.png` (60 orange
frames at 64×64). The torch animation crops twenty of those frames
(`assets/vfx/torch_flame_frames.tres`); the rest are not imported.

**Slide loop** — in-house synthesis, not a third-party asset and no longer an
edit of `melt_debris.mp3`: `tools/make_slide_loop.py` generates a 1.80 s
seamless band-limited-noise scrape and encodes it to
`assets/audio/sfx/slide_loop.ogg`; the recipe is recorded in
`docs/04-art-and-audio-pipeline.md`.

**Muzzle Flash particle sheet** — leftshoe18 — OpenGameArt — CC0 1.0
https://opengameart.org/content/muzzle-flash-particle-sheet

Four 128×128 white flash shapes, converted to RGBA and cropped from
`muzzle_flash_sheet.png` at runtime by the alpha-blended billboard in
`scenes/vfx/muzzle_flash.tscn`.

**Particle Pack** — Kenney — https://kenney.nl/assets/particle-pack — **CC0 1.0**
Downloaded through the maintained mirror
https://github.com/Calinou/kenney-particle-pack (MIT repository, CC0 assets).
Three 256×256 sprites ship in `assets/vfx/`: `dust_01–03.png`, the slide-dust
puffs. Their source alpha is preserved and the colour is flattened to white, so
the game's tint owns the hue, and they were resized to 256 px. The pack's scorch
sprites were downloaded and rejected: `decal_pool.gd` already generates its own
scorch texture, so they were deleted rather than shipped twice.

**Blood Splat** — TobiasM — OpenGameArt — **CC0 1.0**
https://opengameart.org/content/blood-splat
One sprite ships as `assets/vfx/blood_spray.png`, 256 px, original alpha kept and
colour flattened to white so the burst tint owns the hue. It is the albedo for
both passes of the blood burst.

**Liquid Splatter** — AlejandroHaibi — OpenGameArt — **CC0 1.0**
https://opengameart.org/content/liquid-splatter
One sprite ships as `assets/vfx/blood_decal.png`, 256 px, original alpha kept and
colour flattened to white. It is the albedo of the merged blood-decal batch.

**Blob shadow** — in-house — source not recorded

`assets/vfx/blob_shadow.png` is a 128×128 soft radial shadow, used by the enemy
ground-shadow quads in `game/enemies/enemy.gd`. It is listed as in-house rather
than third-party because no external source is recorded for it; the project also
has no recorded generation path for it.

### Generated runtime textures

These are built in code and have no image file to import:

| Texture | Code | Used on |
|---|---|---|
| 96×96 grime | `game/dungeon/decal_pool.gd` | Six faded floor grime Decals per room; the generic grime albedo for floor detail |
| 96×96 scorch | `game/dungeon/decal_pool.gd` | Grenade blast floor scorch and the three Forge room scorch marks |
| 128×128 puddle | `game/dungeon/decal_pool.gd` | Crypt-only glossy floor puddle planes (three per room) |
| 64×64 soft dot | `game/vfx/fx_assets.gd` | Weapon impact sparks, grenade blast particles, room dust, Crypt floor mist and brazier embers |

The old 96×96 wall-moss texture and its offset wall-patch quads were removed;
nothing in the runtime consumes them now.

## Audio

Every shipped sound and music track is **CC0 1.0**, except the two
owner-supplied files under [Owner-supplied](#owner-supplied), which carry no
licence claim. The CC0 text is at `assets/audio/LICENCE-CC0-1.0.txt`.

### Music

| File | Track | Author | Licence |
|------|-------|--------|---------|
| `assets/audio/music/dungeon_theme.ogg` | Stage 2 | Juhani Junkala | CC0 1.0 |
| `assets/audio/music/boss_theme.ogg` | Boss Fight | Juhani Junkala | CC0 1.0 |
| `assets/audio/music/victory.wav` | Victory sting | OpenGameArt CC0 contributor | CC0 1.0 |
| `assets/audio/music/menu_theme_v2.mp3` | Hangover (Instrumental) | LAZER DIM 700 — owner-supplied | No licence claim — see [Owner-supplied](#owner-supplied) |

Juhani Junkala's chiptune tracks are used as the dungeon and boss beds. The old
CC0 menu bed (`menu_theme.ogg`, Stage 1) was removed when the menu switched to
`menu_theme_v2.mp3`: `validate_resources` rejects any audio sample nothing wires
up, so an unreferenced track cannot stay in `assets/`.

### Ambience

`assets/audio/ambience/dungeon_ambient.ogg` — looping dungeon room tone,
OpenGameArt CC0 contributor.

### Sound effects

| Files | Source | Licence |
|-------|--------|---------|
| `boss_roar.ogg`, `breath.ogg`, `door.ogg`, `enemy_die.ogg`, `enemy_hit.ogg`, `enemy_shot.ogg`, `floor_transition.ogg`, `gib.ogg`, `hit_flesh.ogg`, `hit_stone.ogg`, `hurt.ogg`, `lose.ogg`, `windup.ogg` | OpenGameArt — author **rubberduck** | CC0 1.0 |
| `overheat.ogg`, `reload.ogg` | OpenGameArt CC0 contributor (no artist tag in the source files) | CC0 1.0 |
| `gun_light.wav`, `gun_medium.wav`, `gun_heavy.wav`, `gun_unknown.wav` | OpenGameArt "Gunshots" pack — CC0 contributor | CC0 1.0 |
| `dry_fire.wav`, `ui_click.wav`, `pickup.wav`, `purchase.wav`, `print_done.wav`, `print_fail.wav` | Kenney and OpenGameArt CC0 sample packs (per-file artist tags were not preserved by the source packs) | CC0 1.0 |
| `melt_debris.mp3` | Owner-supplied (alex\_jauk, "debris slide") | No licence claim — see below |

### Derived audio

The four `gun_*.wav` files were trimmed, normalised, and given a short decaying
72 Hz body so the shot carries weight on small speakers. The light, heavy and
12ga sources arrived as multi-take recordings: `gun_light.wav` and
`gun_heavy.wav` each held a second near-full report 0.2–0.5 s later, and
`gun_unknown.wav` held five gunshots across 5.7 s. `dry_fire.wav` held seven
clicks across 5.7 s. Each is now cut to its first report so one trigger pull
plays one sound. `print_done.wav` is a
printer-completion chime layered with the coin sound; `print_fail.wav` is the
same chime reversed. These edits are covered by CC0.

### Owner-supplied

Two files came in with the title-screen work and were supplied by the project
owner, who accepted the licensing risk for them. They are **not** CC0 and not
covered by any licence above; they ship on the owner's instruction only.

| File | What it is | Licence |
|------|-----------|---------|
| `music/menu_theme_v2.mp3` | "Hangover (Instrumental)" by LAZER DIM 700 | None held. No licence, no grant of redistribution rights. |
| `sfx/melt_debris.mp3` | "debris slide" sound by alex\_jauk | None held. No licence, no grant of redistribution rights. |

If the project is published anywhere, these two rows are the first thing to
clear or replace: everything else in `assets/audio/` is CC0.

## Typefaces

All three families are licensed under the **SIL Open Font License 1.1** and are
used as-is; licence texts sit next to the files.

| Family | Files | Used for | Source |
|--------|-------|----------|--------|
| Barlow Condensed (Jeremy Tribby) | `BarlowCondensed-Bold.ttf` + `barlow-condensed-OFL.txt` | display headings, wordmark | github.com/google/fonts/ofl/barlowcondensed |
| Chakra Petch (Cadson Demak) | `ChakraPetch-Regular.ttf`, `ChakraPetch-SemiBold.ttf` + `chakra-petch-OFL.txt` | UI labels, buttons, body | github.com/google/fonts/ofl/chakrapetch |
| IBM Plex Mono (IBM) | `IBMPlexMono-Medium.ttf` + `ibm-plex-mono-OFL.txt` | HUD numerals, prices, stats | github.com/google/fonts/ofl/ibmplexmono |

They are wrapped in `assets/ui/font_display.tres`, `font_label.tres` and
`font_mono.tres` and composed into the shared `assets/ui/theme.tres`.

## Icons

**Lucide** — ISC License — https://lucide.dev — `assets/icons/`
Eleven 24px stroke icons from github.com/lucide-icons/lucide, recoloured white
so Godot's SVG import can modulate them: `box`, `coins`, `gauge`, `heart`,
`layers`, `map`, `package`, `printer`, `settings`, `skull`, `zap`. The ISC notice
is at `assets/icons/LUCIDE-LICENSE.txt`.

## Provenance gaps

The player body rig in `assets/characters/guard/` has no licence file. The mesh
and sixteen clips came from the owner's downloads and the FBX metadata only
identifies Mixamo; the acquiring account and the mesh's source page are not
recorded. Treat it as unverified until that is written down or the rig is
replaced.

Fourteen shipped audio files have no preserved artist tag. All are CC0, so the
licence is clear, but the attribution record is incomplete: `music/victory.wav`,
`ambience/dungeon_ambient.ogg`, `sfx/overheat.ogg`, `sfx/reload.ogg`, the four
`gun_*.wav` shot samples, and `dry_fire.wav`, `ui_click.wav`, `pickup.wav`,
`purchase.wav`, `print_done.wav`, `print_fail.wav`. The affected rows above say
"CC0 contributor" rather than inventing a name. Closing the gap means revisiting
the original download pages and filling those names in. The full review trail
and the remaining architecture debt are recorded in
`docs/08-review-provenance.md`.

## Deliberately excluded

- **WRAD ARMS and other downloaded arm rigs** — the T-pose could not be posed into a believable grip; not shipped.
- **GPLv3 addons** — incompatible with a closed-source commercial release.
- **Freesound CC-BY-NC samples** — the non-commercial clause forbids a paid game.
- **FMOD / Wwise** — licensing thresholds, not a licence problem; excluded for
  scope reasons (see `docs/06-toolchain-and-licence-matrix.md`).
- Any asset without a licence file.

## Tooling (not shipped)

Godot 4.7.2 binary (MIT) in `tools/godot/`, gitignored. Python 3 is used during
development for asset preparation only.

## How to verify before release

1. Every entry above resolves to a file that exists in `assets/`.
2. Every shipped asset appears above.
3. No shipped file comes from the excluded list.
4. `assets/` contains no file with an unknown origin.
5. The reviewer trail and remaining gaps are current in `docs/08-review-provenance.md`.
