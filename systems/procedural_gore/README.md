# Procedural Gore Lab

A single-room Godot 4 sandbox that builds a humanoid ragdoll at runtime from a skinned
character and cuts dismemberment geometry out of the pose the body is actually in. There are
no pre-fractured meshes and no canned death animations: the physical body, the severed gibs
and their cut faces are generated from the live skinned mesh.

The back corner has a **Keemies Premies** lemonade stand with a seated clone of the target and a
brass desk bell labelled "only ring if youre alex". Shooting the bell plays an audio clip;
killing the clone cuts the clip, and `R` resets the lab, the clone and the bell together.

Behind the spawn is a **gun wall** with an assault rifle, pump shotgun, frag grenade and
MAC-10-style SMG. Rounds travel with drop and a tracer instead of resolving hit-scan, so a
shot lands when it arrives. The shotgun fires nine pellets, the grenade bounces on a 2.8 s fuse,
and every hit goes through the same `GoreDummy.apply_shot` path.

## Play it

[**Download the Windows x64 build**](https://github.com/Developing-Developer-Dudes/procedural-gore-prototype-1/releases/tag/prototype-1)
and run `ProceduralGorePrototype1.exe`. It is one self-contained file; Godot is not required.
The build is unsigned, so SmartScreen may ask for **More info → Run anyway**.

The linked `prototype-1` release predates the arsenal pass. This source tree and the locally
rebuilt `build/windows/ProceduralGorePrototype1.exe` include the gun wall and travelling
rounds; the public release will be refreshed separately.

To rebuild it from source, install the Godot 4.7.2 export templates. The exporter does not
create its output folder, so make it first:

```bash
mkdir -p build/windows
godot --headless --path . --export-release "Windows Desktop" build/windows/ProceduralGorePrototype1.exe
```

## Run from source

Requires **Godot 4.7** with the GL Compatibility renderer.

Open `project.godot` in the editor once: the first open imports the meshes and builds the
script class cache. Then press F5, or run from a terminal:

```bash
godot --path .
```

Main scene: `res://systems/procedural_gore/scenes/gore_test_room.tscn`.

A bare `godot --path .` on a fresh clone reports `Could not find type "GoreBone"` until the
first editor open has built that class cache.

## Review captures

Rendering needs the windowed binary; `--headless` cannot draw. One windowed boot runs a
scripted timeline over the guard, the rifle, the shotgun, a head and an arm sever, the gib
burst, a frag and the settled pile, then writes a dated still sheet and a manifest:

```bash
godot --path . --rendering-method gl_compatibility --resolution 1280x720 \
  systems/procedural_gore/tools/harness/ragdoll_check.tscn -- look sheet
bash systems/procedural_gore/tools/contact_sheet.sh
```

The sheet lands in `systems/procedural_gore/.backups/ragdoll-captures/sheet_<date>/` with
`manifest.json`; `contact_sheet.sh` writes a `contact_sheet.png` montage beside it
(ImageMagick 7). Each row prints `SHEET <event> <view> health=… gibs=…`, and every camera
is framed from the live anchor after the event. The same timeline feeds Godot's Movie Maker for feel:

```bash
godot --path . --write-movie capture.avi --fixed-fps 60 \
  systems/procedural_gore/tools/harness/ragdoll_check.tscn -- look movie
ffmpeg -ss 2.6 -i capture.avi -frames:v 1 frame.png
```

The harness still runs all gates headless; the sheet is for judging what the numbers
describe, not a replacement for the gates.

## Controls

| Input | Action |
| --- | --- |
| Click the game window | Capture the mouse (opt-in) |
| Escape | Release the mouse |
| Leaving the window | Release the mouse |
| LMB | Fire (hold for the rifle and SMG) |
| 1 / 2 / 3 / 4 | Assault rifle / pump shotgun / frag grenade / MAC-10 |
| E | Take the rack gun under the crosshair |
| G | Gib burst |
| R | Reset the lab |
| WASD / Space | Move / jump |
| H | Toggle the help panel |

The game never captures the mouse on startup. Capture is opt-in, and the cursor is released
when the window loses focus.

## Architecture

```
systems/procedural_gore/
  scenes/       gameplay scenes: test room, dummy, gun, player, arsenal, rack
  scripts/      runtime systems
    gore_dummy.gd            public facade: signals, exports, shot/reset entry points
    gore_settle_config.gd     single settle-value object behind the flat exports
    gore_settle_controller.gd  quiet timer, settle ramp, sleep hold, contact window
    gore_pose_sync.gd         idle/seated pose, snapshot, validation, skeleton sync
    gore_stump_geometry.gd    fitted bowls, retained caps, interior clipping, stump policy
    gore_blast_model.gd       radial blast and region-centre lookup
    gore_ragdoll_builder.gd   joint blocks, hinge stops, scoped self-collision
    gore_body_geometry.gd     skinned triangle extraction and body/gib meshes
    gore_mesh_splitter.gd     plane cut, split skin, plane loops, edge ownership
    gore_cut_cap_builder.gd   loop welding, plane-edge caps, skinned body cap
    gore_profile.gd           portable bone regions, health, radii, sever roots, fills
    gore_system.gd            GoreSystem.attach entry point for any skinned model
    gore_stump_builder.gd     the recessed inner-tissue bowl
    gore_gib_presentation.gd  limb/chunk/burst spawning and presentation policy
    gore_gib_builder.gd       reusable low-poly chunk and hard-piece meshes
    gore_gib_budget.gd        bounded live-gib registry
    gore_blood.gd             droplets, decals, pools, bleeding, body marks
    gore_bone.gd              one world-space physical body
    gore_hitbox.gd            standing collider before the ragdoll wakes
    gore_gun.gd               one weapon: travelling rounds, recoil, report
    gore_arsenal.gd           the four-slot weapon manager
    gore_projectile.gd         swept-round travel, tracer, impact handoff
    gore_impact_fx.gd          short dust/spark puff on world hits
    gore_grenade.gd            CCD frag body, fuse, radial blast
    gore_gun_wall.gd           procedural rack, pegs, labels, display models
    gore_player.gd             first-person test rig
    gore_room.gd               room HUD and reset entry points
    gore_math.gd               shared geometry and quantized-key helpers
    gore_paths.gd              shader and scene path constants
    lemonade_bell.gd           bell clip playback
    lemonade_stand.gd          stand geometry and seated clone
  tools/harness/                developer-only headless harness
  tools/evidence/               current headless evidence log
  shaders/                      cut-face, retained-cap and splatter shaders
  assets/                       character, bones, organs, room, guns, sfx
```

`GoreDummy` is the facade. It owns the exported tuning tables, signals, `apply_shot`,
`reset_dummy`, `seed_run`, `register_gib` and the public getters. Damage, health and sever
decisions remain in the facade; the blast collaborator owns the radial damage pass. Pose, settle
and cut geometry are explicit collaborators created by the facade, not autoloads. There is no
global mutable state and no test harness in the runtime autoload list.

The harness under `tools/harness/` is developer tooling. It instantiates the real room, fires the
same `G` burst the game uses and writes stills. It is not part of the shipped game and it never
moves the physical cursor or sends OS input events.

## How it works

- **Ragdoll:** `GoreRagdollBuilder` reads the standing or already-dying bone poses and creates
  one `RigidBody3D` per physical bone. Torso, neck, shoulder and hip chains use a
  `ConeTwistJoint3D`; the two elbows and two knees use a one-sided `HingeJoint3D`. `GoreBone` is
  a plain `RigidBody3D`, not a `PhysicalBone3D`, so the joint envelope, damping and mass stay
  under the project's control.
- **Rig bake:** `GoreRig.bake` turns any imported skinned body into one canonical rig before
  the capsules and the animation are attached. A Maya/Mixamo export splits the body into one
  skinned mesh per material (`body`, `items`, `Head`), each with its own `Skin`; the bake reads
  every piece's named or indexed binds, bakes each triangle into the one rest space in metres
  under a skin from `Skeleton3D.create_skin_from_rest_transforms()`, and drops the pieces named
  in `hidden_pieces` (the player's body exports its own head mesh). The merged piece is the only
  mesh the ragdoll, caps and gibs read, and the old per-rig unit constants are gone: one space,
  metres on a metre-scale import. A rig whose mesh space is not metres keeps its own units
  (the old male at model scale 0.646 still measures a 0.1994 m collar lid), which is the
  measured portability limit recorded in `RESEARCH.md`.
- **Pose sync:** `GorePoseSync` writes the live body transforms into the `Skeleton3D` every
  rendered frame. A pose that is non-finite, or a bone further than the travel limit from where
  it was built, falls back to the built pose so one bad body cannot stretch the skinned mesh.
- **Severing:** `GoreMeshSplitter` cuts every triangle at the sever plane, interpolates the
  bone indices and weights of each new vertex and emits the plane loops on both sides;
  `GoreBodyGeometry` reads the rig and assembles the gib, the retained body mesh and the caps.
  The cut is purely positional, so the gib and body boundary is the plane itself.
  `GoreCutCapBuilder` caps the plane edges and builds the rest-space skinned body cap;
  `GoreStumpGeometry` builds the retained-side bowl, hides the meat cores above the plane
  and sizes the head dish from the real cut loop.
- **Transplanting:** `GoreSystem.attach(parent, skeleton, mesh, profile)` builds the dummy for
  another skinned model; `GoreProfile` names that rig's bone regions, health, radii, sever
  roots, joint block (chains, hinge bones, cone limits), idle root, cap policy and
  interior fills. The lab scene keeps its exports as the default. `check attach` attaches
  a second character through `GoreSystem.attach` and severs its head, so the transplant
  path is measured, not only asserted.
- **Gibs and blood:** a large limb gib keeps the preserved skin material plus a blood-grime
  overlay and a separate meat cap. `GoreGibPresentation` bounds the active gib set; limb gibs are
  protected from oldest-first filler eviction. `GoreBlood` owns the particles, decals, pools,
  landing splats, body wounds and the bleed window.
- **Settle:** `GoreSettleController` waits for every tracked body to be quiet, ramps damping and
  relaxes joint bias, scales the remaining velocity down, and sleeps the bodies once they are on
  the floor. A new shot or burst releases the lock and wakes the body, so a pile can be shot
  again.
- **Reset:** `reset_dummy()` clears damage, severed regions, gibs, stumps, caps and decals,
  restores the captured standing pose and rebuilds the hitbox and ragdoll from it.

## Tuning

All tuning values are exported on `GoreDummy` or on their weapon scene. Important groups:

- **Rig:** `skeleton`, `mesh_instance`, `animation_player`, `debris_root`, `blood`,
  `idle_animation`, `idle_pose_seconds`, `idle_arm_drop_degrees`.
- **Profile:** `profile`; when set, it replaces the region, health, sever-root, radius,
  mass and interior-fill tables before the first build.
- **Body regions:** `bone_regions`, `region_health`, `damage_multiplier`, `sever_root_bones`,
  `stump_attachment_bones`, `physical_bone_names`, collider radii and per-bone mass.
- **Ragdoll:** `joint_swing_degrees` / `joint_twist_degrees` are the default cone envelope;
  the builder's per-joint table is the anatomical gate. `elbow_flex_degrees` and
  `knee_flex_degrees` are the one-sided hinge stops. `ragdoll_gravity_scale`, `impulse_scale`,
  `gib_lifetime_seconds` and `stump_radius_scale` are the other top-level values.
- **Bullet impact:** `push_speed`, `push_body_share`, `push_up_bias`,
  `push_first_hit_multiplier`, `push_repeat_falloff`, `push_spin_scale`.
- **Gib presentation:** `max_active_gibs`, `secondary_chunks_min` / `max`, `burst_chunks`,
  `lethal_torso_burst`, `gib_trails_enabled`, `gib_wetness` (retained neck bowl) and
  `gib_cut_wetness` (gib, chunks and limb bowls). A gib surface keeps the atlas of the
  surface it came from; the wet film is copied per material instead of one shared
  skin material.
- **Wounds:** `wound_enabled`, `wound_radius`, `max_bullet_wounds`.
- **Settle:** the flat `settle_*` exports and `max_push_*` caps proxy one
  `GoreSettleConfig` object; enabled, thresholds, quiet/ramp/hold timings, damping peak,
  joint bias, spin and speed ceilings, sleep speeds and airborne height live there.
- **Gun:** every weapon is its own `gore_gun` scene under `GoreArsenal`; `range_meters`,
  `damage`, `impulse`, `fire_interval`, `pellets`, `spread_degrees`, `muzzle_speed`,
  `projectile_gravity`, recoil, report, brass and tracers are exported there. The
  pump shotgun adds `pump_kick`, `pump_delay` and `pump_rotation_degrees`; they stay
  at 0 on the other three guns.
- **Blood:** `blood_color`, particle count and scale, decal and trail caps, lifetimes,
  grow/dry timings and pool behaviour.

## Evidence policy

`RESEARCH.md` is the research and evidence log. Its current run entry names the exact build
hash, seed, headless commands and `tools/evidence/current_gates.log`. Older pass notes are
historical: they explain why a shipped value exists, but they are not current gate results.

Runtime changes are verified with the headless harness only. The game does not drive the real
mouse or keyboard, and no test driver is shipped in the game.

## Known limitations

- The head and neck cut is a real plane cut: the gib carries a flat inner-tissue lid and the
  retained torso a recessed bowl sized from the cut loop (guard `0.0849 m` lid half-extent,
  `0.0978 m` dish), sunk 20 mm below the plane and 45 mm deep. The lid is the flesh-neck
  opening; the vest collar loop (0.29 m) is wider than `HEAD_GIB_CAP_RADIUS` (`0.085 m`), so
  the collar loop cannot be capped onto the gib. Garment ownership on the head cut keeps that
  collar with the body: a surface whose lowest point is more than 0.12 m below the cut leaves
  with the torso, so the flying head keeps only its skin and its inner lining (2 surfaces,
  own extents `0.239 x 0.299 x 0.233 m`; its world AABB is the rotated box, not garment
  geometry: `0.355 x 0.393 x 0.365 m` in one pose and `0.375 x 0.408 x 0.378 m` in another,
  so it is pose-dependent) and the sheet's `15_head_cut.png` close-up shows its cut face. `check cap` measures a lid flat and on the plane. A limb's bowl is sized from the
  measured opening, sunk 20 mm and 60 mm deep, so its dish stays in the socket band (`check
  parts` arms `0.0562 m`, legs `0.0680 m`). The 16-segment bowl is still the fallback when a
  cut loop cannot be closed.
- A limb is cut by whole-triangle bone ownership, so the arm or leg leaves whole and the
  sleeve, trouser or shoulder seam is the torn boundary (`check parts`). A triangle with
  any corner on the limb leaves with it, so no shirt triangle is left pinned to the torso
  across the empty sleeve. That bridge ring is garment surface, so the gib draws it as its
  own surface in the cut's meat material instead of the shirt atlas; it stays on the piece
  because those triangles are what close the seam loop the bowl is fitted to (a
  whole-corner rule leaves gaps in the ring). Three stored chunks on the socket ring read
  as meat at the base of the limb; they are visuals on the bone attachment, not physics
  bodies.
- A full gib burst tears the torso in two at the spine after the head and limbs leave, so
  the chest becomes a big gib and the pelvis stays on the ragdoll. A grenade blast severs
  the torso last for the same reason; severed first it would carry both arms and the head
  off inside the chest piece.
- The lab's default profile duplicates the scene's exported region tables. A profile assigned
  to a scene dummy overrides those exports (`_adopt_profile`), so the two stay the only
  duplicate source of truth.
- A source mesh with no `Skin` at all cannot be severed: without skin arrays the bone subtree
  cannot be mapped to triangles.
- Blood decals land on whatever the ray or contact hits. They are intended for floors and broad
  walls, and sit on the character only where a body surface stopped them.
- Non-physical finger and toe bones follow a physical hand or foot, so fingertips can dip a few
  centimetres through the floor while the hand lies palm-down.
- The limb's torn edge is a whole-triangle staircase, not a curve; the stored chunks and the
  bowl cover it, but no ragged flesh ring is generated around the cut itself.
- The character is one closed, one-face clothed shell with no body behind it. `GoreBodyGeometry`
  adds the flesh body (`flesh_lining`, 6 mm under the cloth) and the garment renders its
  outside only, so an opening shows tissue instead of the shirt's dark backface. The lining
  is rebuilt from the body a cut retained (`append_lining`), so it cannot keep triangles the
  garment sent with the gib, and its inner-tissue material reads as solid meat rather than a
  red layer. `check parts` samples every eleventh lining vertex (a fixed 1-in-11 census:
  3,617 of 39,777 on the guard rig) against every garment surface; the stride is fixed,
  not chosen to pass, and no sampled point is excused; the lining inset is 4 mm, capped
  per vertex at half the garment's own thickness behind it, and a one-sided panel (gear
  facing the body) is lined on the side that has material. The probe's ray test is
  exact for millimetre triangles. On the guard rig 0 of 3,617 sampled points (and 0 of
  all 39,777) reach the room. `check parts` still exits 1 on its separate cover check:
  the head dish is 0.0978 m against a 0.085 m limit since the collar stays with the
  torso. The numbers are in `RESEARCH.md` and `tools/evidence/current_gates.log`. The
  first-person camera can end up inside the corpse once the head is gibbed; the player near
  plane stays at 0.04 m.
- Thin slice gibs can come to rest on their edge, and their cut faces read as black from behind.
- A hip or shoulder sever is a bone-ownership cut, not a plane: `look outside hip` measures
  a `0.760 x 0.938 x 1.169 m` leg gib and `look outside shoulder` a `0.653 x 0.710 x
  0.582 m` arm gib, where the positional plane used to leave `0.859 x 1.538 x 1.329 m` and
  `0.886 x 1.096 x 1.555 m` slabs of the whole body. The head and the torso keep the
  plane; on a head cut a surface whose lowest point is more than 0.12 m below the cut goes
  by whole-triangle ownership, so the collar stays with the torso; the open item is the
  head piece's crown-to-cut length (`0.299 m` including 6 cm of neck above the flesh-neck
  lid) against a 0.23-0.26 m head-only target, which a cut move would resolve only by
  breaking `lid_on_plane`.
- The rack label says `1 AK` while the HUD says `ASSAULT RIFLE`.
- The gun reports are trimmed field takes plus a synthesized low thump; they are not layered
  distance-filtered mixes. The pump shotgun has no per-shell reload animation.
- The shotgun pattern hides the rounds' parent nodes, because Godot auto-renames the round
  bodies; the nine pellet impacts are readable and the tracer streak is gone
  (`07_shotgun_pattern.png`).
- The blast is three smoke layers (wide base `0.85 m`/`3.6 s`, rising middle
  `0.55 m`/`3.0 s`, fast outer wisp `0.40 m`/`2.4 s`, 30/22/14 particles) over a bright
  additive fire core and slower tongues, each layer with its own generated noise texture;
  the close-up `28_frag_blast_close.png` measures fire=290 and smoke=29174 pixels in two
  clusters 99 px apart.
- There is no ammo count, reloading or weapon wheel; that is deliberate.
- A flat grenade throw at 12 m/s still carries about 34 m if it never touches anything. Aim at
  the floor or the target's feet and let the 2.8 s fuse finish.
- The bell loads its clip from `audio_path` on the `LemonadeStand` node, which is empty by
  default. Without a file it rings visually and silently.

## Credits

- **Character Male 01** — skinned, 42 Mixamo bones, one 611-vertex mesh with an embedded skin
  texture. Supplied by the project owner; the download page recorded no licence, so the project
  does not claim it is CC0. File: `assets/character/character_male_01.glb`.
- **Animated Human** — Quaternius, CC0 1.0; the previous dummy rig. See
  `assets/character/LICENSE-Quaternius.txt`.
- **Skull and long bone** — Paul Wortmann, *3D Dungeon Debris: Skull and Bones*, CC0 1.0.
  Files under `assets/bones/`; see `assets/bones/CREDITS-Wortmann.txt`.
- **Heart** — Paul Wortmann, *3D Dungeon Debris: Gibs*, CC0 1.0. File
  `assets/organs/gib_001.obj`; see `assets/organs/CREDITS-Wortmann.txt`. The lung pair, rib
  and vertebra are procedural.
- **Pichuliru, CC0 Flat Guns East** — assault rifle, pump shotgun and compact SMG. Files under
  `assets/gun/` and `assets/guns/`; see `assets/guns/LICENSE-Pichuliru-guns.txt`.
- **Pichuliru, CC0 Flat Grenades** — frag model. File `assets/guns/Frag_East.glb`; same licence
  file.
- **The Free Firearm Sound Library** — CC0 1.0 field recordings, trimmed to short one-shots for
  the three gun reports. Files under `assets/sfx/`; see
  `assets/sfx/LICENSE-FreeFirearmSoundLibrary.txt`.
- **Room and gun props** — CC0 packs shipped with the project under `assets/room` and
  `assets/gun`.
- **Blood splatter and gib presentation shaders** — see `shaders/LICENSE-blood-splatter.md` and
  `shaders/LICENSE-gib-presentation.md`.
- The ragdoll builder, plane-cut splitter with interpolated skin weights, loop welding,
  plane-edge caps, skinned body-side cap, fitted inner-tissue bowl and cylinder fallback are an
  independent implementation. The design notes and technique references are in `RESEARCH.md`.

## Guard model and clips

The target and the player's body are `assets/character/guard/source/Guard.fbx` with
its 16 Mixamo clip files under `assets/character/guard/animations/`. `gore_animation_set.gd`
merges them into one `guard` AnimationLibrary (clip names are the file stems) and
`gore_dummy.gd` attaches it to the target; the player attaches the same library to its
body. `gore_pose_sync.gd` owns the one bone-name rule: the import keeps the Mixamo
spelling on the bones and on every skin bind, so both are renamed together.

The library is added to an `AnimationPlayer` even when its list is empty: an imported
export can ship an empty player (the guard's body does) while the sixteen clips supply the
animation. A held stance seeks just inside the clip's end and pauses, because seeking to the
length finishes a non-looping clip and a finished player resets its pose to frame zero. The
player holds the same stop clip at rest and applies a small breathing sway to the spine bones
and arm roll, so looking down at its body shows a held, moving body rather than a frozen one.

Known limits: the download has no idle, aim or grip clip, so the held stance is the last
frame of `rifle_walk_to_stop`; the gun viewmodel is not held by IK; the player's body
follows yaw only (no camera-pitch lean); feet can slide on a turn; the standing hitbox
capsules are approximations of the animated skeleton. The guard's severed head takes the
flesh-neck lid, not the vest collar: the 0.29 m collar loop is wider than
`HEAD_GIB_CAP_RADIUS`, so the flying head's lid is the 0.0849 m flesh-neck cap (`check cap`
is flat and on the plane) and the collar loop cannot be capped onto it. Garment ownership on
the head cut keeps that collar on the body, so the head piece is 2 surfaces with its own
`0.239 x 0.299 x 0.233 m` extents; the sheet's `15_head_cut.png` close-up shows the cut
face, and the measured numbers stay in `RESEARCH.md`.
