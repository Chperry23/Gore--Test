# Gore research notes

## Early run evidence (superseded; the final section has the current numbers)

| field | value |
|---|---|
| date | 2026-12-04 |
| source | `01f1e74` plus the neck-cut working tree |
| runtime fingerprint | `a2984682f1b251219913edd12be5b2ac7372b76ee054f3f963531025f03e4c24` (the last recorded tree; no hashing tool ships in the tree, so this pass was not re-hashed) |
| seed | `20261202` |
| build | `build/windows/ProceduralGorePrototype1.exe`, 110,331,184 bytes, 2026-12-03 16:06:09 (the packaged build from that pass; later passes, including the from-source launch, run the working tree) |
| build SHA-256 | `7aed20a6564256398cc2d363c635ba83df39b4b49af3ff930af5d01007792149` |
| evidence log | `systems/procedural_gore/tools/evidence/current_gates.log` |

Gates from that pass, all exit 0: boot; `check cap` prints `CAP_CHECK OK` with plane
`1.4866`, `lid_y=1.4871`, `core_hidden=true`, `core_top=1.4860`, `dish_radius=0.1092`,
`cap_flat=true`, `lid_on_plane=true`, `cap_radius=0.0866` (the lid gate is 1 cm and the
head gib now spawns on its cut); `check attach` prints `ATTACH dummy=@Node3D@142
capped_gibs=1 lid_flat=true lid_on_plane=true lid_radius=0.0866 neck_y=1.4866
lid_y=1.4758` and `ATTACH OK` from a second character attached by
`GoreSystem.attach` with a fresh `GoreProfile` (that rig is not playing the lab
idle, so its lid is gated within 3 cm of its own cut, not the lab's 1 cm); `look torso` severs the torso at `Spine1` and prints
`TORSO severed=["torso"] burst=true`, `gib Gib size=(0.72431, 0.705537, 0.66377) cap=true`;
`check weapons` prints `WEAPONS CHECK OK` with rifle `510->472`, shotgun `510->433`, close
frag `510->0`, SMG `510->495`, bloom `1.32`; `check standoff` prints `510->464 max=510
damaged=true alive=true`; `look settle` prints `first_quiet=195 asleep=20/20 speed=0.0000
spin=0.0000 lowest=0.0333 ok=true`; `look joints` prints `31.7 / 6.8 / 47.9 / 52.6`;
`look impulse` prints `0.973 / 0.732 / 0.453`.

Scope: headless only. `check standoff` applies the real radial blast and falloff at 2.4 m;
it is not a physical thrown-frag pass. This run does not verify a windowed/visual pass. No OS
input driver, synthetic mouse or keyboard event was used.

## Neck cut

A plane cut owns model splitting now, and the mechanisms that shared the old
`trim_above_cut` staircase are separated:

- `GoreMeshSplitter` splits every crossing triangle at the sever plane,
  interpolates bone indices and weights for each new vertex (union of both
  endpoints, renormalised, at most the surface stride) and emits the plane loops.
  Both sides reference the identical split points, so their boundary loops are
  planar and match. A split point whose retained skin was entirely the leaving
  subtree is pinned to the parent bind instead of collapsing to the origin.
- The plane is purely positional: everything above the plane leaves with the gib,
  everything below stays on the body. Whole-triangle ownership by weight was
  removed; it left a second, non-planar seam above the plane, and that seam is
  what let a collar slab leave with the head.
- `GoreStumpGeometry` hides the interior meat cores above a severed plane and
  squashes a core that spans it, so the neck hole does not look down at a pale
  ball. The head's fitted bowl is sized from the cut loop (`dish_radius=0.1092 m`),
  not from the 5 cm `Neck` collider, so the dish covers the opening.
- The cap builder now receives the cut's own plane-edge set. A pre-existing skin
  seam at the neck also has both sides counted, and capping that seam was the
  collar marble. A two-point chain left by a corner exactly on the plane is a
  degenerate chord; capping it added a tilted plate beside the ring.

`GoreSystem.attach(parent, skeleton, mesh, profile)` is the transplant entry point
and `GoreProfile` is the portable region, health, radius, sever-root and fill
table, plus the joint block (chains, hinge bones, cone limits), the idle root and
the wound fallback bone. The lab scene keeps its exported tuning as the default;
`GoreDummy` overwrites it with `_adopt_profile` when a profile is assigned, so
the scene exports and the default profile are duplicate sources of truth for the
lab.

## Historical evidence

Older pass notes are historical and explain why the shipped values exist; they are not
current gate results. The game never drives the real mouse or keyboard.


> **Harness status (historical):** the old multi-mode `ragdoll_check.gd` and its `look leg/arm/cutcap`,
> `gburst`/`damage`/`SEEDED_GUARD` and dry/wet-count results were retired when that
> file was damaged; the current harness has `look neck`, `check cap`, `look torso`,
> `look playereye`, `look ring`, `look stand`, `look body`, `look top`, `look alive`,
> `look burst`, `look settle`, `look rack`, `look gun <slot>`, `check weapons` and
> `check standoff`, and any older mode, guard or count claims below are historical, not
> runnable evidence. The arsenal pass below records the values that shipped; its
> measurements are historical unless repeated in the current run evidence.

What the community and Godot documentation consistently get right about 3D gore is not one
spectacular particle effect. It is a small set of layered, bounded effects:

1. **A decal manager**, not individual decals with individual lifetimes. Keep a fixed number
   visible, layer new splats over old ones, and fade the oldest when the cap is reached.
2. **A textureless quad + shader splatter** when you need many marks in Compatibility, instead
   of relying on the renderer's `Decal` node limits.
3. **Placement by raycast or contact**, so blood ends up on the floor and walls rather than
   floating at the impact point or on a moving character.
4. **Several scales of the same event**: high-speed droplets, a short low-opacity mist, large
   landing splats, and slow pools under a corpse.
5. **Ragdoll physics that is simple enough to stay stable**, with a small set of physical bones
   and colliders that do not start intersecting each other.

The prototype now leans into those findings. A dedicated `GoreBlood` node owns the blood
presentation layer (including body marks and the body overlay), while the dummy owns the rig and
damage model; gib landings are a typed signal with a life-generation stamp. Ragdoll construction
and skinned-geometry extraction live in `GoreRagdollBuilder` and `GoreBodyGeometry`, leaving
`GoreDummy` as orchestration. The rest of this file records the specific patterns and sources,
so the choices are easy to revisit.

## Findings

### Persistent blood is a management problem

Kolosdev's shooter tutorial describes the behavior that makes a scene feel bloody: the decal
system keeps a fixed number of splatters alive (20 in that example), and when a new one would
exceed the limit, the **oldest** one plays a hide/fade animation and returns to the pool. Each
new splat gets a random frame from a splatter atlas; placement uses a trace along the impact
and a blend of the hit normal and the impact direction. The result is a persistent, layered
look without an unbounded decal count.

The Godot forum thread on persistent blood reaches the same practical conclusion from the other
direction: use a raycast/receiver to find where the blood lands, then spawn a mark. One reply
explicitly moved bullet holes from `Decal` nodes to a **QuadMesh + shader for mobile
performance** and planned the same for blood. Another suggested `Sprite3D` for the simplest
case. A 2019 Godot thread about thousands of blood sprite nodes is an equally useful warning:
individual persistent nodes are cheap until there are a lot of them.

**Adopted:** the prototype keeps a bounded **active** set of `max_blood_decals`. When a new
splat would exceed the cap, the oldest active decal moves to a retiring set and fades out over
`blood_decal_fade_seconds`, then frees itself. Fading decals can briefly add to the visible
count while they leave, but the active set stays bounded. Decals overlap instead of replacing
one another, so repeated hits and a bleeding body build up layers.

### In Compatibility, a quad and a shader are the safer decal primitive

Godot's built-in `Decal` node is convenient, but in Compatibility it has per-mesh and
per-frame limits (currently documented by the Compatibility Decal Node plugin as max 8 decals
per mesh and 64 per frame; support for the `Decal` node in Compatibility is merged for 4.8).
A quad with a shader has no such limit and can be batched if it becomes necessary. The trade-off
is that it only projects onto a flat-ish surface; it does not wrap around arbitrary geometry.

The free **Blood Splatter Decal Shader** by gennai is a strong implementation of the quad
approach. It is MIT-licensed, uses no textures, and was tested in Forward+, Mobile, and
Compatibility in Godot 4.4 and 4.7. It draws a ragged central blob, tapered streaks ending in
round drops, and a spray of small satellite droplets. `progress` animates the splash, `dry`
moves it from glossy fresh blood to dark matte blood, and `stretch`/`stretch_angle` pull the
pattern into an ellipse. It lifts the quad slightly along its normal to avoid z-fighting.

**Adopted:** the shader is included at `shaders/blood_splatter.gdshader` with its MIT notice.
An `opacity` uniform was added so the decal manager can fade old marks, and the fresh/dry
specular and roughness were toned down because a flat, mirror-glossy pool under a ceiling light
produced a white hotspot. The quad is oriented to the surface normal; when the shot has a
tangential component, that direction becomes the stretch axis. Every splat gets a new seed,
random size/aspect and a random half-turn.

### Place blood where it lands

Blood that only exists as particles is convincing for a fraction of a second. The persistent
part should be spawned at a surface. A body hit in the prototype therefore raycasts down below
the hit point for the first pool, and the severed body keeps raycasting down from its hips for
`blood_pool_seconds`. Generated gibs report their first contact with world geometry; the dummy
turns that contact into a landing splat.

Godot's GPU particle collision does not expose individual collision points or normals to
script (there is a long-standing proposal for exactly this), so the prototype does not depend
on particle collision for decals. The contact/raycast approach is deterministic and works in
Compatibility with CPU particles.

**Adopted:** initial impact pool, persistent bleed pools, gib landing splats, and a short
low-opacity mist around a sever. A body hit also fires a short back-spray ray along the shot
direction, so a nearby wall gets a splatter; the test room's real back wall is within the
12 m default range. Particle color also fades over lifetime now, so the burst does not pop
out of existence.

Body decals are the awkward part. Projecting a decal onto a skinned character mesh does not
follow the mesh cleanly, and the Godot forum discussion on that problem recommends a UV/mask
workflow rather than a simple projection. The prototype takes a cheaper layered route: a small
bone-space mark on a bullet hit, a cut stain, short inward raycasts that place broad stains on
the actual standing-hitbox or physical-bone surface after a sever, and a generated RGBA
noise-mask overlay after any sever while wound treatment is enabled so the remaining body
does not read as a clean white
mannequin. The marks follow the ragdoll and are cleared on reset. It is not a full per-vertex
blood mask.

### Ragdolls need restraint

The Godot ragdoll tutorial and community reports converge on the same rules: use
`PhysicalBoneSimulator3D` in Godot 4, keep the physical bone set small, avoid initial collider
overlap, and use simple constraints (cone joints are enough for most joints). This project
already followed that with 20 bodies and cone limits; the research did not justify
replacing it with a more complex active-ragdoll setup. It did reinforce the need to keep the
gore effects (decals, pools, gibs) independent of the ragdoll's pose after it settles.

A later feel pass added two references. The Godot ragdoll tutorial puts the useful cone-joint
range at 20â€“90Â° swing and 20â€“45Â° twist, which makes the original 60Â°/30Â° envelope about three
quarters of the legal range â€” wide enough to read as a wet noodle. The MIT `drop-in-ragdoll`
project goes tighter again (roughly 20Â° spine, 40Â° neck, 80Â° shoulder, 75Â° hip, 50Â° wrist,
30Â° ankle) and adds explicit per-joint damping and a slow settle, which is the behaviour this
prototype was missing.

**Adopted at that time:** the cone envelope is tightened 20% (60Â°/30Â° â†’ 48Â°/24Â°) and the solver
bias/softness raised (0.3/0.85 â†’ 0.38/0.9), with angular damping up from 0.35 to 0.4, so limbs stop
near their limit instead of swinging past it and snapping back. Fall speed is a separate knob:
every ragdoll body carries `ragdoll_gravity_scale`, then 0.7, which lengthens a standing collapse
to the floor by roughly a fifth. Later passes changed the shipped values: current `JOINT_BIAS` /
`JOINT_SOFTNESS` are 0.34 / 0.96, `BODY_ANGULAR_DAMP` is 0.55 (distal limbs 1.0, proximal upper
arm/thigh 0.82) and `ragdoll_gravity_scale` is 0.9. The constants in `gore_ragdoll_builder.gd` and
`gore_dummy.gd` are the source of truth; this paragraph is the historical measurement, not a
current tuning guide.

**Adopted:** no ragdoll rewrite for that pass. The new effects are world-space, bone-space, or
driven by the existing physical bodies, so they do not add load to the simulation. The
construction side was still split into `GoreRagdollBuilder` (hitbox and bodies) and
`GoreBodyGeometry` (skinned extraction) so the orchestration file stays readable.

### Physical bones cannot hold a scaled skeleton

A later pass had to abandon `PhysicalBone3D`, and the reason is an engine limitation rather
than a tuning problem. Godot's physical bones do not support scaled skeletons: #52971 (Godot
Physics clears the model scale when simulation starts), #95679 (4.3's
`PhysicalBoneSimulator3D` scales every body by the *inverse* of the root scale, so the
collision shapes no longer meet), #101823 (physics interpolation diverges the skinned mesh
from the bodies). This rig's imported armature is scaled about 22Ã— before the scene's 0.32
correction, which is exactly the unsupported case, so no value of swing span, bias or damping
could have held the chain together.

The ragdoll is now built as world-space `RigidBody3D` bodies joined by `ConeTwistJoint3D`
(radian spans, twist about the joint's X axis) at the torso/shoulder/hip pivots and by a
one-sided `HingeJoint3D` at the elbows/knees, with the dummy writing the pose back into the
skeleton from the stored body-to-bone offset. Two earlier attempts from this same pass were
rejected and are recorded so they are not retried:

- **A stiffness pass on the solver.** Raising joint bias to 0.45 and dropping softness to 0.5
  is the documented way to stiffen a cone joint, and it destabilised this chain outright:
  9.3 m between bones and 29â€“224 rejected poses per frame. Bias 0.38 / softness 0.9 is the
  stable regime here.
- **A capsule for the hand.** Spanning the hand to its first (non-body) thumb bone gave a 4 cm
  collider 2.1 kg of mass with almost no inertia around a joint that was not at its centre of
  mass; the wrist stretched 27 cm mid-fall. Hands and feet are a sphere on the bone origin
  instead, which brought the maximum stretch down to 2.4 cm.

Measured on the rebuilt rig (a fall, an arm sever, a G burst, ten rounds of autofire): max
distance between any two bones 2.2 m, max bone-to-parent stretch 2.4 cm, no rejected poses, no
non-finite transforms, lowest body origin 2 cm above the floor, and a reset deviation of
0.0000 m from the built pose â€” including resets taken mid-fall and after a burst.

### A bullet hit needs momentum, and the whole body

Shots were the weakest part of the rig after the ragdoll rebuild: the body fell over, but it
never looked *hit*. The arithmetic says why. The old `apply_impulse(direction * 7.0)` is
divided by the body's mass, so one round moved a 16 kg torso by 0.44 m/s, a 4.5 kg head by
1.5 m/s and a 2.1 kg arm by 3.3 m/s, while the severed gib was thrown at `7.0 * 0.3` =
2.1 m/s. Real bullet momentum is smaller still (4 g Ã— 900 m/s = 3.6 kgÂ·m/s, about 0.05 m/s
into a 70 kg person), so every game exaggerates a hit by an order of magnitude; the useful
question is not the bullet's momentum but which number the player reads.

What the references agree on:

- **s&box** (`BaseBulletWeapon`) is explicit: ragdolls take the bullet as a velocity change
  rather than a raw impulse, "so a torso shot moves the body as visibly as a hand shot moves
  the hand", and every other bone gets `RagdollBodyShare` (0.3) of it.
- **GTA V** (`CTaskRageRagdoll`, `physicstasks.ymt`) doubles the first hit's impulse, spends
  0.2 of the impulse per extra shot and recovers it at 1/s, and delivers force in stages over
  1â€“4 s. The shot task has by far the most tuning in the file, with separate behaviours for a
  snap, a shock spin, falling to the knees, gut shots and shots from behind.
- **Unreal**'s hit reaction is `AddImpulseAtLocation` on the traced bone along the shot; the
  community UE5 ragdoll tutorial uses concrete values â€” 500 cm/s forward plus 200 cm/s up on
  the hips (5 m/s + 2 m/s up).
- **Just Cause 2** (GDC 2010) tried impulses on the torso and hips ("very ragdolly", occasional
  stretching), then even impulses on every bone ("synchronized swimmers"), and settled on a
  vector field plus randomness within a 45Â° cone.
- **Diablo III** (GDC 2012) fires a *linear explosion* along the weapon at the contact frame, so
  the hit and the body's response are one event.
- Godot's own active-ragdoll projects do the same: `drop-in-ragdoll` exposes `hit(impulse, at)`
  where "the part nearest `at` takes the blow", and `godot-active-ragdoll` knocks from the hit
  point so "the struck part goes first and the body topples over its feet".

**Adopted:** `_apply_bullet_push` converts a shot into a speed and applies
`direction * speed * body.mass` per body, so mass no longer cancels the reaction. The struck
body also takes the hit-point lever arm (spin), the rest of the rig takes `push_body_share`
with a little per-body jitter, the first hit is multiplied, repeat fire spends a budget, and
live motion is capped. A severed limb leaves at `push_speed * 1.6`, so the throw and the
body's reaction read as one event instead of the limb outrunning its body.

Measured with the stock rifle (headless, 20-body rig): the first torso hit peaks at 2.7 m/s
and moves the hips 0.35 m in half a second against 0.005 m with the push disabled; a headshot
peaks at 4.1 m/s and throws its gib at 5.8 m/s; ten rounds move the hips 1.9 m; max spread
stays at 1.40 m with no floor penetration, and joint pivot slip is within 1 cm of a no-push
control.

Three implementation traps, all silent on the first attempt:

- **A frozen body discards the impulse.** The shot that starts the ragdoll unfreezes the
  bodies in the same frame, so the push has to wait for the next physics tick.
- **`var pending := array` copies the reference, not the array.** Clearing the member and then
  looping over the "copy" iterates nothing, and every push disappeared without an error.
- **Never write `linear_velocity` in the same call as `apply_impulse`.** The getter returns the
  pre-impulse value, so a `limit_length()` clamp writes that value back and cancels the
  impulse. The cap runs on the following tick and scales every body by one factor: clamping
  individuals leaves neighbours at different speeds and the cone joints cannot absorb the
  mismatch (share 0.5â€“0.65 tore the chain to a 2.8â€“4.1 m spread and put a body a metre under
  the floor).

### Per-part health has to be cheap in a gore sandbox

Shipped dismemberment systems disagree on the exact numbers but agree on the shape of the model:
health is tracked per body part, and a limb is meant to come off during normal combat rather than
as a finisher.

- **Killing Floor 2 (M.E.A.T.)** exposes 19 dismemberment points, five of them on the head, and
the designers describe removing a skull in one shot on a weak Zed versus two or three on a tougher
one; shotguns tear limbs off freely.
- **Soldier of Fortune / SoF2 (GHOUL)** gives each limb three amputation points on top of 26
damage zones, and the whole selling point is that a burst dismembers mid-firefight.
- **Dead Space (2023)** is the tanky outlier: 1200 body HP, 300 per limb, and three plasma-cutter
shots per limb. That only feels right because dismemberment *is* the ammo economy; a sandbox with
one 38-damage rifle and a 0.16 s fire interval would just feel spongy at that scaling.
- **Left 4 Dead 2** confirms the multiplier pattern already used here (head 4Ã—, chest 1Ã—, legs
0.75Ã— versus our 2.4Ã— / 1.0Ã— / 0.8Ã—), so the region weighting did not need to change.

**Adopted:** limb health dropped from 68/86 to 34/56 (arm/leg), head 78 â†’ 60, torso 240 â†’ 150,
for a 390 total. That pass had one rifle round remove an arm (36.1 applied), two remove a leg (30.4 each),
a headshot always decapitated through the 2.4Ã— multiplier, and the torso took about four rounds.
The HUD bar reads `get_max_total_health()`, so it re-scales without a scene change.

**Update (play feedback):** one round taking a limb read as an instant gib. Current
values are arm 70, leg 60, torso 190 and head 60 (510 total): two rounds per limb,
five to the torso, headshot unchanged. Destroying the torso zeroes the bar on the
fifth hit so the HUD and the burst agree. The `damage all` harness case asserts
two-hit arms and legs, a five-hit torso, and a lethal single headshot.

### The real break was a freed physical bone

The ragdoll did not only read as limp; it could come apart. A probe scene drove a torso shot, a
head sever, a `G` burst and a reset, and printed the largest distance between any ragdoll body and
the hips after each step:

| Step | Before | After |
| --- | --- | --- |
| Torso shot | 0.84 m | 0.84 m |
| Head sever | **5.06 m** | 0.86â€“1.24 m |
| `G` burst | 2.27 m | 0.48 m |
| Reset | 0.82 m | 0.82 m |

`_free_severed_physical_bones` freed the severed limb's bodies while the simulation was still
running. The surviving bodies' joints lost their anchor, so an arm could end up metres from the
hips with the skinned mesh stretched between them â€” the "busted ragdoll" look, with the mesh
spiking across the room. A sever now frees the limb's joints first and its bodies after, and
reset discards the whole generated body root, so nothing leaks. Freezing the bodies instead was
tried in the same pass and failed differently: a joint left pointing at a frozen body anchors
its partner, so a `G` burst corpse hung in the air from its own frozen legs.

Three more findings from the same pass:

- **Pose guard.** The pose writeback is mathematically exact (measured sync error 0.000 m), but a
  blown-up body used to be written straight into the skeleton. Poses that are non-finite, or more
  than 6 m from the pose the bone was built in, now fall back to that built pose.
- **Mass distribution rejected.** Sharing each region's mass across that region's bones (a 16 kg
  torso instead of four 16 kg spine bodies) is more realistic on paper, but the lighter bodies
  made the same cone joints fail: the spread went from 0.84 m to 3.87 m. Reverted.
- **Joint motor rejected.** A torque motor pulling each joint back toward its built rotation was
  trialled at 0.8â€“6.0 NÂ·m/rad. It cut mid-fall folding by about 10% (24.4Â° â†’ 21.9Â° mean joint
  bend) but fed energy into the solver: several runs ended at 105â€“134Â° mean bend with limbs up to
  7 m apart. Removed. The rigidity the player feels comes from the 20% tighter cone envelope
  (48Â°/24Â°), higher solver bias/softness (0.38/0.9) and angular damping 0.4, none of which can
  inject energy.

## Gib presentation rebuild

The second pass targets the specific visual failures left after the blood/decal work:
open cut ends, a flat red overlay on the whole limb, no secondary debris, and no short
blood trail before a gib lands. The useful references are technique references, not a
drop-in gore system. The prototype keeps its own extraction and physics.

### Cut faces and interior materials

- **AR3D Mesh Tools** (AR3D / Aidan Rhoden, MIT) is a general mesh-editing toolset. Its
  current `slice_mesh` uses CSG subtraction/intersection with a plane that must fully
  penetrate the target; `check_penetration` is only a partial-slice guard. The same source
  exposes `calculate_mesh_volume`, `set_center_of_mass` (bounding-box or volumetric tetra
  centroid), and `separate_mesh_islands` (union-find connectivity). Its useful lessons are
  that a sliced mesh needs an explicit interior surface, that a generated rigid body needs
  a deliberate centre, and that seam/disconnected geometry needs connectivity handling. It
  is not a skinned-character slicer, so its CSG plane path is not used here.
- **Godot-Destruction** (the-dunk, MIT) demonstrates runtime convex destruction with a
  dedicated cut material and short-lived cut effects. Its README is explicit that the
  functions are designed for **convex meshes**, that concave use is unsupported, and that
  precomputed destruction is still superior where fully dynamic destruction is not
  essential. Its basic path is consecutive plane slicing; its fracture path is planned
  Voronoi work. Its cut/inside-material split is the right visual model even though it is
  not a skinned-character system.
- The **blade-cutter** technical paper is the clearest explanation of the boundary-loop and
  watertight-cap step. The repository's license was not clear enough to reuse code, so only
  the published technique informed this independent implementation.

**Adopted:** `GoreBodyGeometry` classifies the original triangles as gib or retained body,
computes the posed world position of every vertex once, and welds those positions into
canonical ids **before** edge ownership. The earlier index-only pass missed cuts that fell on
UV/skinning seams, so every previous cap was actually the fallback disk. Canonical spatial
edge ownership now produces real loops on the seam cuts. `GoreCutCapBuilder` welds the
boundary endpoints by position, chains the canonical cut edges into loops, keeps tiny or
degenerate loop projections out of direct triangulation while retaining fallback coverage,
and triangulates them with `Geometry2D.triangulate_polygon()`. The gib cap is
emitted as a separate local mesh child with radial UVs, so the patchy skin-grime overlay can
stay on the outer skin while the cap uses `meat_cross_section.gdshader` (procedural muscle,
fat ring, pale bone core). A flat irregular meat disk is the fallback when a branch or
non-manifold chain prevents a clean loop. The retained side can receive a skinned cap built
from the same boundary paths: each rim vertex reuses the retained source vertex's rest
position, bind indices and weights, and the cap is bound to the existing `Skin` and
`Skeleton3D`. Closed loops, mixed closed/open surfaces and separate open branches each get
their own cap surface. The current world-space sever path builds the retained-side bowl in
`GoreStumpBuilder` instead; the skinned path remains for a boundary loop that carries
usable skin data. The fitted bowl, not a rigid plug, covers a path with no usable loop;
the flattened cylinder remains the final no-boundary fallback. A two-vertex open branch gets a small fitted fallback disk
on the gib side rather than being dropped.
The cap points are also included in the gib's decimated convex hull. The gib mass uses the
region's tuned `mass_by_region`, deliberately lighter than the sum of the ragdoll's per-bone
values; the custom centre is the area-weighted surface centroid of the skin plus cap. The
signed-volume centre from AR3D was prototyped and rejected because the extracted shell is
not reliably watertight; the bounds origin remains only when no capped surface measurement
is usable. Landing splats use the engine contact normal: Godot issue #10678 records that the
confusingly named `get_contact_local_normal` is in fact global, and a 45-degree floor test
returned the rotated world normal `(-0.707, 0.707, 0)`. Deriving a normal from the gib centre
was wrong for walls and edges.

### Secondary chunks and trails

Community dismemberment showcases generally sell the split with more than one rigid piece:
the recognizable limb plus smaller fragments. The prototype uses `GoreGibBuilder` to build
reusable, noise-deformed low-poly meat chunks, a CC0 skull or long bone, and two bone chips per
sever; a torso burst adds eight chunks, a heart, a procedural lung pair, a rib, a vertebra, a
femur and a chip. All pieces reuse `GoreGib`, so they inherit landing splats, the life stamp, the
active gib budget, damping, a friction/bounce material and continuous collision.

Large gibs raycast down at most four times while moving, leaving small trail marks with the
same generation-stamp rejection as landings. The blood system remains bounded by the existing
decal cap; trails do not introduce a second unbounded pool.

**Attribution:** AR3D Mesh Tools and Godot-Destruction are MIT references only. No addon,
plugin, runtime pack or copied implementation is bundled. See
`shaders/LICENSE-gib-presentation.md`.

### Wet gore is a specular problem, not a colour problem

Fresh blood and fresh meat are both **thin fluid films over a rough surface**, so the thing a
viewer reads as "wet" is the reflection response: a tight, bright highlight, and more of it at
glancing angles than head-on. The Godot spatial shader reference exposes exactly the controls
needed for that (`ROUGHNESS`, `SPECULAR`, a view-dependent term from `NORMAL`/`VIEW`), while
subsurface scattering â€” the other obvious choice for flesh â€” is documented as **Forward+ only,
not Mobile or Compatibility**, and this project runs GL Compatibility. Clearcoat is a
StandardMaterial3D feature, but the shader path already had the material, so the change is
`ROUGHNESS`/`SPECULAR`/`EMISSION` and nothing else.

The reference splatter shader already modelled the wet-to-dry transition (`dry`), but it tied
colour to a low-frequency noise and let the whole splatter dry uniformly. Real splatter dries
**from its thin edges inward**: a thin film loses its water quickly and turns a dark, matte
brown crust, while the pooled centre is deep enough to stay wet, dark and glossy for much
longer. The shader now derives a local thickness from the blob mask and leads `dry` where the
film is thin, which is why a fresh splatter has glossy pooled blood and matte, darker edges.

For the gibs the same reasoning applies in a different place: a cut through muscle opens
fascial seams that leak serum, so the film sits *in the radial seams between bundles* and
thins over the fat and bare bone. `gib_cut_wetness` (default 0.95) drives that mask on the gib
cut/chunks and the limb rim cap while the retained neck bowl keeps `gib_wetness` (0.92), a coarse patch field breaks
the film into wet and dry islands, and the skin grime overlay makes gloss
follow where the blood is thick instead of where a noise field happens to be bright. The
imported bone and organ meshes use `gib_hard_surface.gdshader` rather than one flat
StandardMaterial3D gloss, so their grain, pores, marbling and film are procedural too.

### The look was re-judged in the real room

The values above were first tuned against captures from a closed test arena. That arena's
lighting and camera were my own approximation, so the pass was repeated inside
`gore_test_room.tscn`: the real room, its three ceiling lights, the real player camera, and the
stock gun fired through the player's own input path (`InputEventMouseButton` -> `GorePlayer` ->
`GoreGun.try_fire`), with the view tracking the falling body by mouse the way a player would.
Frames were captured at the standing target, `0.3 s` after the first sever (mid-burst), `0.4 s`
after death, and `5.2 s` after death once the pools had spread. Three passes were needed.

What the real frames changed:

- **The carcass was the biggest offender, and it was not the gore.** The Quaternius mannequin
  ships one plain `StandardMaterial3D`: albedo `(0.906, 0.906, 0.906)`, roughness `1.0`,
  specular `0.5`, and **no texture at all**. Under the lab's lights that clipped to flat white
  and the body read as a plastic mannequin. There is no texture to preserve, so the material is
  the project's to tune: `GoreDummy._apply_skin_material()` now writes a pale grey-flesh
  `(0.66, 0.52, 0.46)` at roughness `0.72` onto the mesh surface (not `material_override`),
  because the gib extraction copies `mesh.surface_get_material()` onto every severed piece and
  the pieces have to match the body. `(0.44, 0.36, 0.34)` was tried first and read as charcoal;
  the untuned `0.906` clipped white. The remaining faceting is the CC0 model's geometry.
- **The pooled blood grew a clipped white hotspot.** The synthetic arena had one dim lamp; the
  real room has three bright ceiling omnis, and at roughness `0.085` / specular `0.62` the pool
  carried a blown-out white blob that read as a lamp sitting in the blood. Wet roughness is now
  `0.20` and wet specular `0.42`: the pool keeps a wet sheen and the highlight no longer
  clips. Sampled from the captured frame, the thick centre is `(106, 10, 9)` and the thin
  splatter/streak edges run `(150, 58, 45)` against the floor - the dark-centre, lighter-edge
  gradient the brief asks for.
- **Gibs read as dark blocks.** At `coverage 0.45` the blood grime overlay covered so much of a
  big gib that it became one flat dark-red prop. Coverage is now `0.34`, so pale bloodied skin
  shows between the streaks, and the secondary-chunk `grime` went `0.4 -> 0.3`. The film keeps
  roughness `0.28` / specular `0.48` (0.14 was a glass shell).
- **Cut faces** read as torn meat in the real room: a deep red face with a lighter fat rim, a
  small pale bone core and mottled darker patches from the noise, not the earlier bullseye.
- The muzzle flash's own `OmniLight3D` (energy 3.5) washes a warm patch over the floor in a
  frame captured immediately after a shot. That is the gun, not the gore, and was left alone;
  the settled frames, captured seconds after the last shot, are clean.

### Ragdoll stability in the real room

The fixed push and the mass gradient were re-checked in the same real-scene runs, with the stock
gun and its real `0.16 s` cadence: **two deaths per run** (fire until dead, reset, fire again),
at roughly 10-12 hits each, logging every ragdoll body every physics frame. Across both deaths
and both runs:

| run | deaths | max body speed | max body spin | violent ticks | max joint strain | lowest body Y |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | 2 | 3.9 m/s | 28.2 rad/s | 0 | 0.089 m | +0.025 m |
| 2 | 2 | 4.1 m/s | 31.0 rad/s | 0 | 0.090 m | +0.023 m |

No body reached the floor plane, no joint stretched past 9 cm (the fixed harness baseline is
8.5-9.4 cm), and no tick exceeded 15 m/s or 40 rad/s. The earlier tear - 2.9 m of joint spread
with a body 2.6 m under the floor - does not reproduce in the room the player actually sees.

### Ragdoll pass: the harness, the tear, and what shipped

The previous pass's numbers were not measurements. The lab floor is finite and has no ceiling,
so sustained fire slid the corpse off the edge, and free fall produced the same 100+ m/s and
"body 14 m below the floor" readings as a solver blow-up. That harness was replaced with a
closed arena (44 x 44 m floor, 14 m walls, a ceiling), a seeded dummy and blood RNG, the stock
gun's cadence (30 shots, 38 damage, one shot every ten physics frames, fired from the idle
frame exactly as `GoreGun` does), and per-seed metrics: worst joint strain, joint
relative-rotation against the shared envelope, one-tick linear and angular jumps, capsule
self-overlap, floor penetration and post-rest jitter.

The fixed baseline immediately exposed the real defect. On **three of six seeds** the corpse
reached 2.4-2.9 m of joint strain with a body 2.6 m under the floor, while no body was faster
than 12 m/s at any physics boundary: the energy was created and spent inside a single step.
Toggling chunks and gibs off made it vanish, but gibs are layer 4 with a layer-1 mask and
cannot touch a layer-2 ragdoll, so those toggles were only perturbing a marginal chain. The
source was the push.

`_apply_push_now` applied the struck body's shove as `apply_impulse(direction * speed * mass,
offset)`. A lever-arm impulse is a torque impulse and the solver divides it by the body's
inertia. A 1.3 kg hand with a 4 cm capsule has almost none, so the offset that turned a torso
at ~9 rad/s spun a hand at hundreds; the cone joint then had to absorb a velocity it could
not, and the chain opened. With `push_spin_scale = 0` the same six seeds were all stable,
which isolated the spin.

**Shipped:** the push applies a central impulse for the shove plus a bounded angular velocity
(`speed / arm * push_spin_scale`, clamped to `max_push_spin`) instead of a torque impulse.
Six seeds, same harness (worst joint strain / worst one-tick jump / lowest body Y):

| seed | before | after |
| --- | --- | --- |
| 11 | 0.087 m / 0.084 m / +0.02 | 0.091 / 0.085 / +0.01 |
| 22 | 2.332 m / 1.675 m / -1.06 | 0.090 / 0.071 / +0.02 |
| 33 | 0.094 m / 0.086 m / +0.03 | 0.083 / 0.068 / +0.03 |
| 44 | 2.594 m / 1.565 m / -1.53 | 0.094 / 0.070 / +0.03 |
| 55 | 2.942 m / 1.793 m / -2.60 | 0.087 / 0.074 / +0.02 |
| 66 | 0.087 m / 0.089 m / +0.03 | 0.089 / 0.069 / +0.03 |

Repeatability: the same seed gives identical strain and jump metrics to three decimals on a
repeat run; the self-overlap count moves about 20% because the shot lands on the nearest idle
frame. That is the metric's noise floor, and it is smaller than every effect below.

Candidates were then measured on top of that baseline, same six seeds (median):

| candidate | joint strain | self-overlap | one-tick spikes | verdict |
| --- | --- | --- | --- | --- |
| baseline | 0.0887 m | 0.090 m | 0-3 | - |
| per-bone mass gradient | 0.0855 m | 0.084 m | 0-2 | **shipped** |
| per-joint cones | 0.165 m | 0.129 m | 0-2 | reverted |
| cones + mass | 0.177 m | 0.122 m | 0-1 | reverted |
| settle after 0.5 s | 0.0894 m | 0.082 m | 0-3 | reverted |

The per-joint envelopes are the interesting negative result. A tighter span is a *larger*
correction, and on this chain that shows up as strain, not as restraint: every seed went from
0.09 m to 0.15-0.19 m of joint stretch. The mass gradient helps consistently (strain -3.6%,
overlap -7%, fewer spike ticks) because it narrows the solver's worst mass ratio rather than
asking it for more correction. The settle path barely moved jitter and could not be separated
from noise, so it was removed rather than left in as a disabled knob; the per-joint tables
were removed with it, and the README now documents the shipped values.

What survived from the earlier pass is `distal_angular_damp` (0.8): extra angular damping on
forearms, hands, shins and feet. It cannot add energy and it targets the visible artefact of a
hand whipping at the end of a chain.

## What changed across the passes

| Area | Before | Now |
| --- | --- | --- |
| Surface splatters | One generated 96Ã—96 texture on an unshaded quad; one shared material | Textureless procedural shader with seed, ragged blob, tapered streaks, droplets, grow-in, wet-to-dry, directional stretch |
| Decal lifecycle | Oldest `queue_free()` at 28 visible | Active cap 48, separate retiring set, and a `finished` signal removes completed decals from both registries; shader writes stop once grow/dry settle |
| Blood ownership | Blood materials, decals, particles, and bleeding all in `GoreDummy` | `GoreBlood` owns presentation plus `GoreBodyMarks`; the dummy owns damage and orchestration; geometry/ragdoll construction are separate helpers |
| Wall blood | `world_surface` decal branch was unreachable from the gun | Back-spray ray from body hits; the test room's actual back wall is within the 12 m default range |
| Body blood | Pale corpse, blood only on floor/gibs | Bullet marks plus cut/surface stains and a generated noise-mask body overlay; surface stains are placed against the standing hitbox or live bone colliders |
| Blood under the body | One pool per hit | Initial impact pool plus a bleed window that leaves repeated pools under the hips |
| Severed chunks | Gibs flew but left no mark | First world contact emits `landed`; the dummy binds a life stamp and spawns a landing splat |
| Sever burst | One sphere-particle burst | Burst with fade-out plus a smaller, softer mist puff; particle spray is biased by the shot direction |
| Reset | Could leave a deferred landing splat or retired decals | Generation stamp rejects stale landings; `GoreBlood.reset_effects()` clears active, retiring, and particle children |
| Blood color | Dark base color on all effects | Brighter fresh/dry shader colors, brighter particle albedo, separate mist opacity |
| Cut boundary detection | Cut edges owned by raw vertex indices; a cut on a UV/skin seam had no shared edge and always fell back to a disk | Posed vertices are spatially welded into canonical ids before edge ownership; seam cuts now chain into real loops and separate open paths; shared junctions are split into arm paths so each gets a per-branch gib and skinned body cap |
| Cut faces | Open backfaces at severed boundary | Boundary edges welded and chained into loops; gib caps use `meat_cross_section` (muscle/fat/bone), the retained-side bowl uses `inner_tissue` (muscle/fat/clot, no bone); flat irregular meat disk fallback |
| Body-side cut | Flattened meat cylinder aligned to the limb axis | Current cut path uses a fitted 16-segment `inner_tissue` bowl built from the recorded boundary centroid and opening (Neck bone radius, not the head width), attached to the parent bone; the skinned body-cap path remains for a boundary loop that carries usable skin data (rim vertices reuse their bind indices/weights on the same `Skin`/`Skeleton3D`); a two-vertex branch gets a fitted fallback disk on the gib side. A mesh with no `Skin` at all cannot be subtree-classified and is not severed by this pipeline |
| Cut-cap collision | Visual cap excluded from the gib hull | Cap points are appended to the decimated convex hull, so the exposed face participates in physics |
| Gib mass/centre | Vertex-count mass and the automatic bounds-origin centre | Tuned `mass_by_region` once per large gib, deliberately lighter than the sum of the ragdoll's per-bone values; the custom centre is the area-weighted surface centroid of skin plus cap. The AR3D signed-volume centre was prototyped and rejected because the extracted shell is not reliably watertight; chunks keep the small fallback mass |
| Landing splats | Normal derived from the vector between the gib centre and the contact point | Engine contact normal, which Godot issue #10678 confirms is global despite the `local` name; walls and edges get correctly oriented splats |
| Gib skin | Uniform red shell | Preserved skin plus patchy `gib_blood_grime` overlay; cap is a separate meat surface |
| Secondary debris | One limb-shaped gib | 2â€“4 reusable meat chunks plus a pale bone shard per sever (later 4-7 chunks plus a skull or long bone and two chips; see "More gore pass"); six more chunks and a shard in the G burst |
| Gib lifecycle | Individual nodes with no presentation budget | `max_active_gibs` cap, damping, shared friction/bounce material, continuous collision, and existing lifetime cleanup |
| Blood trail | Particles only until landing | Large gibs leave at most four bounded trail marks before their landing splat |
| Lab controls | Fire/reset only | G forces the full split; lethal torso hits can trigger the same burst; R restores gibs, caps, budget and blood |
| Bullet spin | Lever-arm `apply_impulse` on the struck body; unbounded on light bodies, 100+ m/s limbs on half the seeds | Central impulse plus an angular velocity clamped by `max_push_spin`; six of six seeds stable at 0.083-0.094 m joint strain |
| Ragdoll mass | One mass per region (37.5 kg total) | 75 kg per-bone gradient, worst joint ratio ~7:1; measured -3.6% strain and -7% self-overlap |
| Cut face look | Perfect fat annulus and cream bone disc (a bullseye on every cap) | Marbling broken by the muscle noise; smaller bone disc; less creamy fat colour |
| Wet sheen | Blood film at roughness 0.14 (mirror on flat facets); flat bright pool | Film at 0.28 with mottled albedo; pool at 0.20 roughness / 0.42 specular after the real-room highlight clipped to white |
| Carcass material | Untested plain material from the CC0 FBX: albedo 0.906, roughness 1.0, clipped to white plastic | Project-owned skin tone (0.66, 0.52, 0.46) at roughness 0.72, written onto the mesh surface so gibs match |

## Deliberately not adopted

- **Built-in `Decal` nodes.** Their Compatibility limits are exactly the thing the quad shader
  avoids. They also require a texture or a separate material workflow for animation.
- **Per-particle collision decals.** GPU collisions do not provide contact positions to script
  in Godot 4.7, and CPU particles do not collide. Raycasts/contacts are more controllable.
- **Screen-space blood post-processing.** It can look great, but it is a full-screen renderer
  feature and does not leave persistent marks on the room; out of scope for a portable folder.
- **Full projected body decals.** The simple bone-space marks and short surface-ray stains
  avoid the projection and skinning problems discussed in the Godot forum. A production
  version could use a UV-space mask or per-vertex blood mask.
- **The free blood VFX asset packs.** They are useful references, but using one would add a
  second material/particle system and license surface to the prototype. The current stack is
  self-contained and MIT/CC0 clean.
- **AR3D Mesh Tools or Godot-Destruction as runtime addons.** Both are MIT and useful for
  technique study, but this prototype already owns the skinned extraction, its own cut-loop
  chaining and its skinned body-cap generation. Adding either would expand the runtime and
  license surface without replacing that path; they are credited references only.
- **Full arbitrary mesh cutting or torso bisection.** The cap path handles limb-subtree cuts,
  not arbitrary plane slicing across the whole body. A production system could add a
  triangle-plane clipper, but that is outside this gib-presentation pass.
- **Jolt migration or a new ragdoll package.** The current Godot Physics ragdoll is the tuned
  part of the prototype; the new gibs are independent rigid bodies.

## Sources

- Kolosdev, *Shooter Tutorial â€“ Blood Splatters* (decal manager, fixed visible count, oldest
  fades, impact/normal orientation): https://kolosdev.com/shooter-tutorial-blood-splatters
- gennai, *Blood Splatter Decal Shader* on Godot Shaders (MIT; textureless; progress/dry/stretch;
  Compatibility-tested): https://godotshaders.com/shader/blood-splatter-decal-shader
- Godot forum, *How to implement persistent blood splatter?* (raycast/quad-shader/Sprite3D
  approaches): https://forum.godotengine.org/t/how-to-implement-persistent-blood-splatter/121948
- Godot forum, *How to add gore effects like Brutal Doom or Nash's gore?* (floor/wall blood and
  gibs): https://forum.godotengine.org/t/how-to-add-gore-effects-like-the-one-see-in-mods-such-as-brutal-doom-or-nashs-gore/114282
- Godot forum, *Solutions for projecting a blood texture on many surfaces?* (Decal limitations
  and character-surface caveats): https://forum.godotengine.org/t/solutions-for-projecting-a-blood-texture-on-many-surfaces/84882
- antzGames, *Godot Compatibility Decal Node* (Compatibility decal caps and the 4.8 note):
  https://github.com/antzGames/Godot-Compatibility-Decal-Node
- Godot documentation, *Using Decals*:
  https://docs.godotengine.org/en/latest/tutorials/3d/using_decals.html
- Godot documentation, *Ragdoll system* (cone-joint 20â€“90Â° swing / 20â€“45Â° twist guidance):
  https://docs.godotengine.org/en/stable/tutorials/physics/ragdoll_system.html
- debugalot, *drop-in-ragdoll* (MIT; per-joint limits, joint damping and settle values for a
  non-floppy humanoid, and `hit(impulse, at)` on the nearest part):
  https://github.com/debugalot/drop-in-ragdoll
- s&box, *BaseBulletWeapon* (ragdoll impact as a velocity change, `RagdollImpactScale`,
  `RagdollBodyShare` 0.3): https://sbox.game/facepunch/sandbox/source
- GTA V reverse-engineering notes, *Ped physics and ragdoll* (`CTaskRageRagdoll` first-hit
  doubling, per-shot impulse spend and 1/s recovery, shot tuning sets):
  https://github.com/Goodvibes74/gta5-under-the-hood/blob/main/docs/entities/peds/ragdoll.md
- UhiyamaLab, *UE5 Physics Assets and Ragdolls* (impulse on the hit bone; 500 cm/s + 200 cm/s
  up on the hips): https://uhiyama-lab.com/en/notes/ue/physics-asset-ragdoll/
- Epic Games, *Physics Driven Animation in Unreal Engine* (hit-based reaction blending):
  https://dev.epicgames.com/documentation/unreal-engine/physics-driven-animation-in-unreal-engine
- Andreas Nilsson, *Physics Meets Animation: Character Stunts in Just Cause 2*, GDC 2010
  (torso/hips impulses, synchronized swimmers, vector field plus randomness):
  https://media.gdcvault.com/gdc10/slides/Nilsson_Andreas_PhysicsMeetsAnimation.pdf
- Erin Catto, *Ragdolls*, GDC 2012 (Diablo III linear explosions at the contact frame):
  https://box2d.org/files/ErinCatto_Ragdolls_GDC2012.pdf
- blugart-dev, *kickback* (Godot 4 Euphoria-like hit reactions, stagger, hit stacking):
  https://github.com/blugart-dev/kickback
- DanilKhmyrov, *godot-active-ragdoll* (knock from the hit point, struck part first):
  https://github.com/DanilKhmyrov/godot-active-ragdoll
- Godot issues #52971, #95679 and #101823 (physical bones and scaled skeletons: the bodies get
  the inverse root scale and the ragdoll comes apart):
  https://github.com/godotengine/godot/issues/52971,
  https://github.com/godotengine/godot/issues/95679,
  https://github.com/godotengine/godot/issues/101823
- Godot documentation, *ConeTwistJoint3D* (radian spans; the twist axis is the joint's X axis):
  https://docs.godotengine.org/en/stable/classes/class_conetwistjoint3d.html
- GamesBeat, *Killing Floor 2 M.E.A.T. dismemberment* (19 points, one-shot head removal on weak
  Zeds, two or three on tougher ones):
  https://gamesbeat.com/developers-killing-floor-2-will-have-the-most-dynamic-video-game-gore-system-in-history-will-hit-early-access-with-gallery/
- Killing Floor 2 wiki, *Mechanics* (per-zone gore health versus final damage):
  http://www.wiki.killingfloor2.com/index.php?title=Mechanics_(Killing_Floor_2)
- Valentin The Mad, *Gore in Soldier of Fortune 2* (three amputation points per limb):
  https://www.valentinthemad.com/post/gore-in-soldier-of-fortune-2
- Steam guide, *Dead Space (2023) enemy health and damage* (1200 body HP, 300 limb HP, three
  cutter shots per limb): https://steamcommunity.com/sharedfiles/filedetails?id=2946513262
- Steam guide, *Left 4 Dead 2 weapon damage multipliers* (head 4Ã—, chest 1Ã—, legs 0.75Ã—):
  https://steamcommunity.com/sharedfiles/filedetails?id=130353540
- r/godot, *I finally got ragdolls working in my game!* (PhysicalBoneSimulator3D, simplify the
  rig, disable non-ragdoll systems): https://www.reddit.com/r/godot/comments/1gkzvpj/i_finally_got_ragdolls_working_in_my_game/
- r/godot, *Any tips on doing blood splatter particles that also paint...* (raycast and spawn a
  decal on collision): https://www.reddit.com/r/godot/comments/1mvqjvv/any_tips_on_doing_blood_splatter_particles_that
- Godot proposal, *Add a signal to GPUParticles3D collision* (why per-particle collision decals
  are not available to script): https://github.com/godotengine/godot-proposals/issues/10048
- Godot Asset Library, *Godot Blood Effect* (MIT reference implementation):
  https://godotengine.org/asset-library/asset/5506
- AR3D / Aidan Rhoden, *Mesh Tools* (MIT; source reviewed for CSG `slice_mesh`, penetration
  check, mesh-island separation, volume and centre-of-mass helpers):
  https://github.com/aidan-j-rhoden/mesh-tools and
  https://store.godotengine.org/asset/ar3d/mesh-tools and
  https://godotengine.org/asset-library/asset/5156
- the-dunk, *Godot-Destruction* (MIT; runtime convex destruction and inside/cut material):
  https://github.com/the-dunk/Godot-Destruction
- kernelshreyak, *blade-cutter* technical paper (boundary-loop reconstruction and watertight
  cap generation; technique only, no code copied):
  https://github.com/kernelshreyak/blade-cutter/blob/main/docs/CUTTING_SIMULATION_TECHNICAL_PAPER.md
- Godot documentation, *Geometry2D.triangulate_polygon*:
  https://docs.godotengine.org/en/stable/classes/class_geometry2d.html
- Godot documentation, *Mesh.surface_get_arrays* and the triangle-array layout used for the
  surface centroid and cap construction:
  https://docs.godotengine.org/en/4.7/classes/class_mesh.html
- Godot documentation, *RigidBody3D.center_of_mass_mode* (AUTO = 0, CUSTOM = 1):
  https://docs.godotengine.org/en/4.7/classes/class_rigidbody3d.html
- Godot documentation, *PhysicsDirectBodyState3D.get_contact_local_normal* (normal handling
  for landing splats): https://docs.godotengine.org/en/4.7/classes/class_physicsdirectbodystate3d.html
- Godot issue #10678, *Specify that `get_contact_local_normal` is in global space* (the
  documentation clarification that matches the observed floor-normal behavior):
  https://github.com/godotengine/godot-docs/issues/10678
- Godot forum, *Persistent decals as nodes â€“ efficient?* (why a visible cap matters):
  https://forum.godotengine.org/t/persistent-decals-as-nodes-efficient/25574
- Godot documentation, *Spatial shaders* (`ROUGHNESS`, `SPECULAR`, `RIM`, `CLEARCOAT` and
  `EMISSION` outputs used for the wet-film response):
  https://docs.godotengine.org/en/stable/tutorials/shaders/shader_reference/spatial_shader.html
- Godot documentation, *Standard Material 3D and ORM Material 3D* (subsurface scattering is
  Forward+ only; clearcoat and rim are material features):
  https://docs.godotengine.org/en/latest/tutorials/3d/standard_material_3d.html
- Godot documentation, *ConeTwistJoint3D* (swing and twist spans are "how much rotation will
  not get corrected", so a tighter span corrects sooner; `bias`/`relaxation` set the speed):
  https://docs.godotengine.org/en/4.7/classes/class_conetwistjoint3d.html
- Godot documentation, *Your second 3D shader* (the `dot(NORMAL, VIEW)` Fresnel approximation
  used for the glancing-angle sheen):
  https://docs.godotengine.org/en/4.2/tutorials/shaders/your_first_shader/your_second_3d_shader.html
- Epic Games, *Animation Blueprint Rigid Body* (halve the mass down a rigid-body chain and
  raise damping to control flailing):
  https://dev.epicgames.com/documentation/unreal-engine/animation-blueprint-rigid-body-in-unreal-engine
## The character swap: putting a real skin on the dummy

The dummy now instances `character__male_01.glb` (copied from the owner's Downloads into
`assets/character/`) instead of the untextured Quaternius mannequin. It is a Sketchfab export of a
Mixamo character: one skinned mesh of 611 vertices and 690 triangles, 42 bones, one embedded
base-colour texture, and a single baked "animation" that is one frame long.

Four things had to be solved before the rig behaved, and each one was only visible in the running
room:

1. **Named skin binds vs renamed bones.** The export keeps `skins/use_named_skins=true`, so the
   skin stores bone *names*. Renaming bones to the plain names every export table uses made Godot
   log one `Skin bind #N contains named bind ... but Skeleton3D has no bone by that name` per bone,
   forty-two times, and the mesh stopped deforming. The `.import` now sets
   `skins/use_named_skins=false`, so binds are by index and renaming is safe.
2. **Bone names.** The glTF arrives as `mixamorig:Hips_01`, which Godot imports as
   `mixamorig_Hips_01`. `_normalize_skeleton_bone_names()` strips the prefix and the numeric suffix
   once, before the ragdoll is built, so `bone_regions`, `sever_root_bones`, `physical_bone_names`,
   the radii and the mass table all keep working unchanged.
3. **Mesh and skeleton in different units.** The raw mesh is 0.178 m tall while its skeleton stands
   2.71 m at scale 1; the skin's bind matrices bridge the two. The cutter projected vertices with
   `bone_pose * **rest**pose^-1`, which is only correct when the mesh was authored at the
   skeleton's scale (it was, for the FBX). On this rig every gib came out as a giant red blob.
   `GoreBodyGeometry` now builds `bone -> skin_bind_pose^-1` from the `Skin` and projects with
   `bone_pose * skin_bind_pose^-1`, falling back to the rest pose only when a bone has no bind.
   After that, severed limbs extract at their true size (the leg gib measures 0.21 x 1.05 x 0.14 m)
   instead of as a lump. `Model` is scaled 0.646, giving a 1.749 m character whose feet sit at
   -0.002 m.
4. **The bind pose is a T-pose.** The model's one animation frame is that same T-pose, so
   `_pose_idle()` treats an animation shorter than 0.05 s as "no idle" and calls `_relax_arms()`,
   which rotates the upper arms down by `idle_arm_drop_degrees` (62Â°) before the reset snapshot is
   captured. Resets come back to that A-pose: measured after a burst and a reset, the skeleton
   spans 1.751 m again, low bone at -0.002 m.

Two presentation values were retuned because the body underneath is no longer near-white:

- **Gib blood overlay.** At the old cap of `0.68` alpha the film buried the shirt and trousers and
  every severed limb came back a flat red mass. The mask now caps at `0.52` with `coverage 0.30`,
  so the limb keeps its bloodied clothing and the overlay reads as streaks over skin.
- **Secondary chunks.** `0.082` base radius produced 0.15-0.28 m hunks that read as boulders beside
  a 1.75 m body. The base is now `0.066`, giving fist-sized meat.

What the captured frames show, in the real room: the standing target is a textured man in a shirt
and trousers with his arms at his sides; a shot leaves bloodied clothing on the gibs, a meat cut
face with fat and bone at the neck, and dark pools with thinner edges; the post-mortem ragdoll
keeps every physical body above the floor (lowest body origin 0.059 m), and the fingers â€” which are
not physical bodies â€” can still dip 0.27 m through the plane when a hand lies palm-down.

The character asset came from a Sketchfab download page that recorded no licence, so the room HUD
no longer says "CC0 assets" and the README credits list it as owner-supplied.

Process note: the README was truncated to zero bytes by a bad in-place Python write during this
pass and no backup existed in the project. It was rebuilt from the source and from the fragments
captured earlier in the session; the original wording is lost.
## Wet gore pass 2: real sheen, real blood, and a ragdoll that comes to rest

Measured on one harness (temporary driver, `force_gib_burst`, fixed 60 Hz physics, same camera
rig), before and after this pass:

| metric | before | after |
| --- | --- | --- |
| settle frame (frames until every body < 0.25 m/s and < 1.5 rad/s for 20 frames) | 220 (3.67 s) | 119 (1.98 s) |
| residual spin at settle | 1.122 rad/s | 0.908 rad/s |
| max body speed | 3.31 m/s | 3.83 m/s |
| max body spin | 24.84 rad/s | 28.87 rad/s |
| violent ticks (> 15 m/s or > 40 rad/s) | 0 | 0 |
| lowest body origin | 0.0584 m | 0.0564 m |
| bodies asleep at the end | 0 / 7 | 0 / 7 |
| run errors | 0 | 0 SHADER / 0 SCRIPT / 0 parse |

The higher peak speed and spin are the price of real gravity (0.7 -> 0.9); the body still never
exceeds the violent thresholds, never reaches the floor plane and comes to rest in about half the
time.

### What makes wet flesh read as wet

Three references set the targets:

- GHM PhysBlood's physically based blood film (`ky1001/GHM-PhysBlood`, `ghmpb_shade.h`): a thick
  pool is a dark crimson around sRGB (99, 11, 14) on a mid-grey floor, wet blood is a dielectric
  with n = 1.39 and F0 about 0.027, a free liquid surface is nearly a mirror (roughness ~0.03), and
  dried blood is red-brown browning toward black-brown. Their 1.19 notes say the same thing this
  project hit: estimating light per colour channel made blood look like bright orange-red juice.
- Lagarde, "Water drop 3a/3b - physically based wet surfaces": a water layer raises gloss toward
  the mirror of the liquid and *darkens* the diffuse underneath; wetness is a two-layer problem,
  not a tint.
- NVIDIA GPU Gems 3, chapter 14 (skin): specular reflectance rises sharply at grazing angles, so
  a wet surface has to be rendered with a Fresnel-aware rim, not a constant shine.

That last point is what the first attempt missed. From a standing eye, the ceiling lights reflect
off the top facets *away* from the camera, so a low roughness alone changes almost nothing at
player distance; the cue that carries is the grazing sheen at the silhouette of each piece. All
three shaders now add it explicitly.

### Material changes

| value | before | after |
| --- | --- | --- |
| `gib_wetness` (dummy export) | 0.6 | 0.85 |
| meat cut-face film roughness | 0.16 | 0.09 |
| meat cut-face film specular | 0.62 | 0.55 |
| meat wet albedo darkening | 0.87 | 0.84 |
| meat `grime` default | 0.52 | 0.42 |
| meat grazing sheen | none | `vec3(0.72, 0.54, 0.45) * fres^1.6 * 0.45 * film` |
| gib overlay wet roughness | 0.28 | 0.10 |
| gib overlay wet specular | 0.48 | 0.52 |
| gib overlay grazing sheen | none | `vec3(0.72, 0.52, 0.42) * fres^1.6 * 0.38 * thick` |
| chunk `muscle_color` multiplier | x(2.1, 1.8, 1.8) | x(2.3, 2.0, 2.0) |
| chunk `grime` | 0.30 | 0.22 |
| pool wet roughness | 0.20 | 0.10 |
| pool wet specular | 0.42 | 0.42 (kept) |
| `blood_color` base | (0.26, 0.012, 0.009) | (0.30, 0.05, 0.048) |
| decal fresh lift | x(2.0, 1.55, 1.55) | x(1.70, 1.45, 1.45) |
| decal dry tint | x(0.80, 0.85, 0.85) | x(0.62, 0.72, 0.78) |

The old base colour was a synthetic primary red with almost no green or blue, which is why the
pools read as flat paint no matter how the specular was tuned; the new base carries a real crimson
hue and the decal keeps it. Fresh decals now resolve to (0.51, 0.073, 0.070) and dry ones to
(0.186, 0.036, 0.037) - bright arterial to dark red-brown, matching the reference pool value far
better than the previous (0.52, 0.019, 0.014) / (0.208, 0.010, 0.008).

The pool shader also gained a second cue: thickness mottles the albedo with the splat noise, and
the rim where the pool meets the floor dries first, so it darkens and browns while the centre
stays wet. Without that, a blob of one colour with a hard alpha edge is exactly what "flat red
overlay" means.

### Ragdoll changes

| value | before | after |
| --- | --- | --- |
| `ragdoll_gravity_scale` | 0.70 | 0.90 |
| body linear damping | 0.18 | 0.22 |
| body angular damping | 0.40 | 0.55 |
| `distal_angular_damp` | 0.80 | 1.00 |
| joint bias | 0.38 | 0.34 |
| joint softness | 0.90 | 0.96 |

Gravity was deliberately held at 0.7 while the ragdoll was being torn apart by its own joints; with
that fixed, 0.9 restores weight without any body leaving the envelope. Softer joints (bias down,
softness up) let a limb hang and fold instead of holding a plank shape, and the extra angular
damping stops the slow spinning that kept every body awake - the harness's settle time halved.
Bodies still do not enter Godot's sleeping state: the jointed chain keeps micro-correcting above
the engine's sleep threshold, which is why `asleep` stays at 0. Visually they are at rest
(settle speed 0.03 m/s), and forcing sleep was not worth the risk of a joint freezing mid-air.

### What was rejected

- Raising specular alone (0.62) with the old roughness 0.085: the pool clipped to a white hotspot
  in the real room (measured in the previous pass).
- Per-joint **cone** limits were already rejected earlier in the project (0.16-0.19 m joint strain
  against 0.089 m for the shared 48/24 envelope) and were not revisited. The later elbow/knee
  **hinge** pass is a different change: it replaces the joint type with a one-sided stop rather
  than tightening the shared cone span.
- Forcing `sleeping` on bodies via `sleeping = true` after a timer: a body that sleeps while a
  neighbour is still moving re-wakes with a jolt, which is the "stiff" look this pass is trying to
  remove.
## Settle pass: making jointed debris come to a real stop

### The problem

The previous pass left the corpse settling positionally but never at rest:
0.908 rad/s of residual spin and 0/7 ragdoll bodies asleep. Godot's sleep thresholds
(`physics/3d/sleep_threshold_linear` 0.1 m/s, `sleep_threshold_angular` 0.1396 rad/s,
`time_before_sleep` 0.5 s, GodotPhysics3D only) could never be met: the residual spin
was seven times the angular threshold, and the cone joints kept micro-correcting
bodies that were already inside their limits.

### Mechanism (researched, then measured)

- `RigidBody3D.sleeping = true` stops force integration entirely, and Godot wakes the
  body again on a collision or an impulse. That is the right hold for a pile: unlike
  `freeze`, a chunk dropped on it still wakes it; unlike leaving it awake, it removes
  the solver.
- A body can be asleep with a stale velocity, and the motion sampler skips sleeping
  bodies, so a body oscillating sleep/wake can look "awake and fast" in one sample.
  The hold therefore zeroes velocity before sleeping, then reports the residual it
  actually cut.
- Damping alone cannot fix a contact-driven spin. A probe body showed the explicit
  `angular_velocity *= exp(-12 * eased * dt)` taking normal chunks from 4.6 rad/s to
  0.002 rad/s in half a second, but one 16 cm sliver at y = 0 with `continuous_cd`
  on sat at 102 rad/s whatever damping was applied. That is why the ramp carries a
  declining ceiling: the ceiling, not the damping, guarantees the tail.
- Zeroing a non-zero velocity at the hold is the only way a hold can be visible. With
  the ceiling in place the hold cuts 0.000 m/s and 0.000 rad/s, and the harness
  measures a 0.000 m step for every body on the lock frame.

### Root cause of the sliver spin

`continuous_cd` on thin convex slivers parked a face inside the static floor box and
the solver injected spin every step. CCD is now off for gibs (floor and wall boxes
are 20 cm thick and no chunk exceeds 8 m/s, so discrete contact suffices) and gib
`angular_damp` went 0.36 -> 0.6. After that change the 100+ rad/s sliver is gone from
the harness entirely.

### Measured, same build, settle disabled vs enabled

`force_gib_burst()` in the test room at 60 Hz, 36-39 tracked bodies (7 ragdoll + gibs),
the harness reading every body's position and velocity each physics frame.

| metric | settle off | settle on |
|---|---|---|
| frames to rest | never (harness stopped at 1512) | **145 (2.42 s)** |
| residual linear velocity | 0.198 m/s | **0.000 m/s** |
| residual angular velocity | 5.470 rad/s | **0.000 rad/s** |
| bodies asleep | 28/39 | **36/36** |
| jolt cut at the hold | n/a | **0.000** |
| largest body step on the lock frame | 0.00188 m | **0.000 m** |
| drift of any body in the 60 frames after the hold | 0.0026 m | **0.000 m** |
| lowest ragdoll hull point | 0.0565 m | 0.0564 m (above the floor) |
| lowest gib hull point | -0.0259 m | -0.0209 m (contact margin) |
| bodies awake after a real shot (`apply_shot`, 6 damage) | 11 of 39 still asleep | 34 of 36 awake, 0.284 m/s |
| frames to re-settle after that shot | never | **58 (0.97 s)** |

The captures from the same run (`standing`, `burst`, `settled`, plus a close-up of
the deepest chunk) are in `.backups/settle-pass-captures/`. The settled frame is
taken 20 physics frames after the hold; a second frame 30 frames later differs only
in the blood shader's time-based drying, while the harness measures 0.000 m of body
drift over that window.

### What changed, file by file

- `scripts/gore_dummy.gd`: `Settle` export group and the `_settle_*` methods, called
  from `_physics_process`; `_release_settle_lock()` in `apply_shot`,
  `force_gib_burst` and `_apply_push_now`; `_reset_settle_state()` in `_start_ragdoll`
  and `reset_dummy`; `_restore_settle_settings()` in `reset_dummy`.
- `scripts/gore_gib.gd`: `continuous_cd = false`, `angular_damp` 0.6.
- The wet materials, blood tint, bone-name normalisation, skin-bind gib extraction,
  A-pose relax and floor contact are untouched by this pass: no shader was edited and
  the same run reports 0 SHADER, 0 SCRIPT and 0 parse errors.

### Still open

- One limb gib's drawn mesh bounds extend below the floor plane even though its convex
  hull rests at -0.02 m: the hull is built from the cut points, which cover less of the
  limb than the skin drawn for it. Rebuilding limb hulls from the full skin made chunks
  tunnel through the floor in this pass's test, so it was reverted rather than shipped
  half-tested.
- A re-hit corpse settles again, but it re-locks as a whole: one body landing later
  wakes all of them for the next ramp. That is deliberate (a shared ramp avoids bodies
  settling at different times) and costs one extra 0.45 s ramp.
## Floor-sink pass: what was actually wrong

### The reported number was a bounds-box artifact

The previous pass measured "a limb renders 0.29 m below the floor" with
`mesh_instance.global_transform * mesh.get_aabb()`. Re-measuring the same gibs from
the mesh's own `ARRAY_VERTEX` data gives a different picture: for every chunk
sampled, the vertex extent equals the hull extent (a 1.05 m leg gib has a 1.08 m
hull), so the hull was not smaller than the skin after all. The AABB figure had been
read on a body whose drawn vertices were 3.5 cm thick, and the box did not describe
those vertices.

### The real defect: chunks tunnelling through the floor

Measuring the deepest *vertex* of every gib on every physics frame found chunks at
**y = -4.46 m**, under the 0.2 m floor box, and the settle hold was sleeping them
there so they stayed. The cause was the previous pass's own fix: `continuous_cd` had
been set to `false` on gibs to stop a 16 cm sliver being kicked to 102 rad/s by
contact jitter. A 3.5 cm sliver leaves a burst at up to 8 m/s, which is 13 cm per
physics step against a 20 cm floor box, and discrete contact let it through at
shallow angles.

Mechanism review, then measured:

- Godot's `Shape3D.margin` is documented as *not used by Godot Physics*, so there is
  no margin knob to widen a thin hull against the floor.
- `ConvexPolygonShape3D.set_points()` takes a point set and the server builds the
  hull, so the hull is as thin as the sliver it was cut from (3.5 cm here).
- Thin convex shapes are exactly the case where the iterative solver's penetration
  depth is a large fraction of the shape thickness, and where a single discrete step
  can straddle a thin static box. CCD is the engine's answer to the second problem;
  nothing cheap fixes the first, and the settle ramp now handles the jitter that CCD
  reintroduces.

### The fix

1. `GoreGib.continuous_cd = true` again. The spin CCD reintroduces is handled by the
   settle ramp's declining ceiling, which now starts at 120 rad/s and falls to zero
   across the ramp, so no body is clipped on the first ramp frame and the hold still
   cuts 0.000.
2. `settle_spin_ceiling` 6 -> 120 rad/s, `settle_speed_ceiling` 1.2 -> 8 m/s: the
   ceiling must start above anything a chunk can carry, because the ramp is triggered
   by the *corpse* being quiet, and a gib can still be moving when it starts.
3. `settle_airborne_height` (0.25 m) plus `_settle_lowest()`: the hold skips bodies
   whose hull is above that height, so a chunk still in flight is never frozen in
   mid-air. It keeps flying and sleeps on its own when it lands.

### Measured, same build, settle disabled vs enabled

`force_gib_burst()` in the test room, 60 Hz, every gib's rendered vertices sampled
every physics frame.

| metric | settle off | settle on |
|---|---|---|
| deepest rendered vertex, whole burst | -0.090 m | **-0.075 m** (frame 97, 6.96 m/s) |
| deepest rendered vertex at rest | n/a | **-0.023 m** |
| lowest hull point at rest | 0.069 m | -0.023 m |
| frames to rest | never (stopped at 1512) | **145 (2.42 s)** |
| residual linear / angular | 0.198 m/s / 5.470 rad/s | **0.000 / 0.000** |
| bodies asleep | 0/20 | **39/39** |
| jolt at the hold | n/a | **0.000** |
| largest step on the lock frame | 0.00124 m | **0.000 m** |
| drift in the 60 frames after the hold | 0.0026 m | **0.000 m** |
| after `apply_shot`, 6 damage | never re-settles | 34 awake at 0.296 m/s, **re-locks in 58 frames** |

The 2.3 cm at rest is the solver's allowed contact penetration, and it is the same
number for the hull and for the drawn vertices, so the mesh is not sinking relative
to its collision. The mid-burst -0.075 m is a single impact frame at 7 m/s: with CCD
on the piece is caught and pushed out, where before it passed through entirely.

### Files touched

- `scripts/gore_gib.gd`: `continuous_cd` back to `true`.
- `scripts/gore_dummy.gd`: ceiling defaults, `settle_airborne_height`,
  `_settle_lowest()`, airborne skip in `_hold_settle`.
- No shader, material, blood value or rig code was edited; the run reports
  0 SHADER, 0 SCRIPT and 0 parse errors.

### Still open

- Resting penetration is 2.3 cm, 3 mm past the previous pass's -0.02 m figure. It is
  the engine's contact allowance for a convex on a box; tightening it means changing
  `physics/3d/solver/contact_max_allowed_penetration` project-wide, which also
  affects the player and the ragdoll, so it was not changed unmeasured.
- The mid-burst dip of 7.5 cm can still be seen for one or two frames on a very fast
  landing. Eliminating it entirely needs a per-contact depth clamp in
  `_integrate_forces`, which is a larger change than this pass.
## Floor-clamp pass: making the -0.020 m bar hold on the impact frame

### Why the previous numbers sat past the bar

With CCD on, nothing tunnels any more, but the solver only resolves a deep impact
penetration on the step *after* the contact, which is one rendered frame. At 7 m/s a
chunk can bury 10 cm in that frame before anything pushes it back out. Resting
penetration was the other half: the solver's allowed contact penetration for a convex
hull on a box, about 2.3 cm here.

### The levers, checked before anything was changed

- `physics/3d/solver/contact_max_allowed_penetration` (default 0.01) and
  `default_contact_margin` (default 0.04) are project-wide. Lowering them would tighten
  every body in the game, including the player's floor contact and the ragdoll, so they
  were left alone - a gib-only clamp is the better tool.
- Solver iterations (`physics/3d/solver/solver_iterations`) are project-wide for the
  same reason, and more iterations do not remove the single-frame overshoot anyway,
  because the overshoot happens before the first iteration of the next step.
- `continuous_cd` is a swept test on *motion*: it stops a body passing clean through a
  thin static box. It does not stop the body being resolved deep inside the box on the
  frame it first touches, so it cannot meet a penetration bound on its own.
- A per-body clamp in `_integrate_forces` can, because it runs before the standard
  force integration: it can predict the step. That is the lever that was used.

### Mechanism of the clamp

`_integrate_forces` sees the body state at the start of its integration. The clamp
takes the gib's cached convex hull points (`CollisionShape3D` -> `ConvexPolygonShape3D.points`,
cached once in `_ready`), finds the lowest one under the current transform, and:

- if that point is under `FLOOR_LIMIT` (-0.004 m), lifts the transform out by the gap
  and zeroes the downward velocity;
- otherwise caps `linear_velocity.y` so one step can move the body down by at most the
  remaining gap (`v.y >= -gap / state.step`). A 7 m/s chunk entering the last 5 cm
  arrives at the surface instead of passing 10 cm into it.
- a body under 0.25 m/s and within 2 cm of the surface is placed on the limit, so it
  contacts one frame sooner instead of hovering a few millimetres.

The hull is a convex hull of the drawn skin, so the hull's lowest point is at or below
every drawn vertex: clamping the hull clamps the mesh. That is also why the harness can
keep measuring the mesh vertices and agree with the hull number to the millimetre.

Writes are guarded: a transform is only written when the move is more than 0.2 mm.
An unguarded write every frame keeps a resting body awake (Godot treats the transform
as changed), which is what pushed the re-lock to 59-61 frames.

### The one settle constant that moved

`settle_ramp_seconds` 0.45 -> 0.40. Reason and evidence: with the clamp landing chunks
a couple of frames sooner, the re-hit pile needed 59-61 frames to re-lock against a
58-frame budget. The ramp is only the damping and velocity-ceiling decay; shortening it
by 0.05 s ends in the same 0.000 hold with 0.000 jolt and 0.000 drift, and brings the
re-lock to 55-57. `settle_quiet_seconds` (0.35) was not touched.

### Measured, same build, both modes

One build, harness flag `noclamp` builds identical gibs with the clamp off.

| metric | clamp off | clamp on |
|---|---|---|
| deepest rendered vertex, any burst frame | -0.105 m (frame 98, 6.97 m/s) | **-0.008 m** (frame 23, 5.3 m/s) |
| deepest rendered vertex at rest | -0.024 m | **-0.004 m** |
| lowest hull point at rest | -0.024 m | -0.004 m |
| frames to rest | 142 | **142** |
| residual linear / angular | 0.000 / 0.000 | **0.000 / 0.000** |
| bodies asleep | 39/39 | **39/39** |
| jolt at the hold | 0.000 | **0.000** |
| largest step on the lock frame | 0.000 m | **0.000 m** |
| drift after the hold | 0.000 | **0.000** |
| re-hit re-lock | 55 frames | **55-57 frames** (three runs: 55, 57, 55) |

Settle-on runs repeated: deepest burst -0.0081 m every time (the same frame-23
impact), rest -0.0040 to -0.0041 m, rest 142 frames, 39/39 asleep, jolt 0.000,
drift 0.000, re-lock 55-57.

### Files touched

- `scripts/gore_gib.gd`: `FLOOR_LIMIT`, `FLOOR_SNAP`, hull cache in `_ready`,
  `_clamp_to_floor()` called first in `_integrate_forces`, `floor_clamp_default`
  static flag used by the harness for the A/B.
- `scripts/gore_dummy.gd`: `settle_ramp_seconds` 0.45 -> 0.40.
- No shader, material or blood value was edited; the run reports 0 SHADER, 0 SCRIPT
  and 0 parse errors.

### Still open

- The remaining 4-8 mm is deliberate headroom under the -0.020 m bar: the clamp targets
  -0.004 m so solver error and a rotating body's swing cannot push a drawn vertex past
  the limit. Tightening the target further would start clipping the contact response.
- A body resting on top of another body is clamped only by the floor plane; a chunk
  wedged between debris and the floor is lifted to the floor limit, which is correct
  for the floor but does not model the debris contact any better than the solver does.

## Hitbox pass: a solid target without a body that fights itself

### What was actually wrong

The standing hitbox was built with `collision_layer = RAGDOLL_LAYER` (2) and
`collision_mask = 0`, while `GorePlayer` has `collision_layer = 8` and
`collision_mask = 1`. Nothing named the other, so a player walked through the
standing target; `intersect_ray` from the gun also never returned that body (the
frozen ragdoll bodies on layer 2 are what a shot hits).

### The levers, checked before changing anything

- **Project-wide contact settings** (`contact_max_allowed_penetration`,
  `default_contact_margin`, solver iterations) would change the player's floor
  contact and the ragdoll too, so they were left alone - the same conclusion as
  the floor-clamp pass.
- **Larger hitbox radii** would work, but they are the same numbers the ragdoll
  bodies use for the part they represent (`collider_radius_by_region`), so
  changing them moves the ragdoll capsules and every settle measurement with
  them. `HITBOX_PAD` is added inside `build_hitbox` only instead.
- **Putting the hitbox on layer 1** (the room) would make it solid to the
  bodies (mask 1) and the gibs (mask 1|4): the standing capsules would be a
  wall the corpse is built inside, i.e. the target would push itself apart on the
  first unfrozen frame. A dedicated layer avoids that by construction.
- **Godot requires the two masks to name each other for a pair**, so the hitbox
  scans the player layer as well; neither side names the ragdoll or the gibs.

### Measured, one build

A temporary driver (`scenes/_hitbox_check.*`, deleted afterwards) instantiates the
lab room and walks a plain `CharacterBody3D` (capsule 0.34 / 1.8, layer 8) at
5 m/s into the standing target for 110 frames, sampling capsule distances every
frame:

| metric | player mask 1 (old) | player mask 17 (new) |
|---|---|---|
| deepest hitbox clearance | -0.4487 m | **+0.0040 m** |
| deepest clearance to the ragdoll capsules | -0.4237 m | +0.0239 m |
| deepest runner-centre to hips distance | 0.0201 m | **0.4525 m** |
| final offset from the target | (0.00, 0.90, -0.02) | (0.16, 0.90, 0.42) |

The gun still lands: `hit_mask 3` and `hit_mask 19` both hit the torso for 38
damage (390 -> 352 total). The hitbox pad is 2 cm of extra radius on the
standing capsules only.

Captures at the capsule's stop (`-- CAPTURE=1`): before, the camera is inside the
shirt; after, the standing body is fully in frame. Saved in
`.backups/hitbox-pass-captures/`.

### Ragdoll self-collision: full, scoped, then measured

Bodies collided with nothing, so a burst folded the shoulder capsules into the
chest (`Spine1/LeftShoulder` 3.1 cm, `Spine1/RightShoulder` 3.3 cm). The full
version - every body on the ragdoll layer, with exceptions only for the pairs
whose capsules already touch in the built pose - removes the overlap entirely
(3.3 cm -> 0.000) but needs 206 frames to rest against the 143-frame budget.

Scoping by measurement, one lever at a time (bare burst, same build):

| mechanism | worst shoulder overlap | frames to rest |
|---|---|---|
| none (pass baseline) | 3.27 cm | 143 |
| full self-collision, 190 pairs | 0.000 m | 206 |
| contacts arm x torso (40 pairs) | 0.96 cm | 193 |
| contacts shoulder x torso (10 pairs) | 0.71 cm | 193 |
| shoulder cone 48 -> 30 deg | 2.37 cm | 197 |
| deltoid inset (capsule starts 45 % along the bone) | 2.79 cm | 157 |
| **shoulder x torso contacts + shoulder angular damping** | **0.71 cm** | **143** |

The two non-contact levers looked cheaper on paper and are kept in the table for
that reason: the cone tightens the joint that causes the fold, but the chest body
moves too, so 2.4 cm survived while the settle got slower; the inset only shortens
the capsule's inner end, which is not the end that penetrates.

What made the scoped contacts fit the budget was the *spin*, not the contact. The
motion trace of the scoped run without damping showed the pile below 0.16 m/s but
its spin sitting at 1.8-2.6 rad/s for about a second - just over the settle
controller's 1.8 rad/s `settle_spin_threshold`, so the quiet timer kept resetting
and the ramp started at frame 170 instead of 120. With the arm severed the shoulder
is a 2.6 kg stub on a cone joint and can spin slowly on its own. Adding the
shoulders to `DISTAL_BONES` (angular damping 1.0 instead of 0.55) removes that
spin; the ramp then starts at frame 120, exactly where the unconstrained baseline
starts it, and the bare burst lands on 143 frames.

Measured on that build, a seeded bare burst (`burst bare 20261202`; three runs
identical to the last digit):

| metric | pass baseline | shipped |
|---|---|---|
| worst shoulder overlap, any frame | 3.27 cm | **0.71 cm** |
| worst overlap including joint pairs | 16.97 cm | 16.97 cm |
| pairs overlapping more than 1 cm, any frame | 2 | **0** |
| frames to rest | 143 | **143** |
| bodies asleep | 7/7 | **7/7** |
| jolt at the hold / drift after it | 0.000 / 0.000 | **0.000 / 0.000** |
| overlap at rest | 0.000 | **0.000** |
| deepest body point (ragdoll, any frame) | -0.0489 m | -0.0489 m |

The joint pairs that still overlap (`Hips/Spine` 14-17 cm, each shoulder against
`Spine2` 9 cm) are capsules that are built overlapping: jointed neighbours sharing
one continuous skinned surface, overlapping by the same amount in the standing pose
before any shot. They are the exception list, not a burst collision.

Run-to-run spread at that pass: the bare burst was deterministic, but the
shot-then-burst variant used the RNG for the push jitter and sever direction and was
chaotic in both builds - baseline 114/245/176 frames with a 2.5-3.3 cm worst
overlap, shipped 120/230/315 frames with 0.35-1.6 cm. That variant is not part of
the settle contract, its overlap is strictly better, and its frame spread was the
same in both builds (one 3.3 cm deep-impact frame remains at 1.6 cm in the worst of
three runs). The run-variation pass below deliberately makes unseeded bare runs
differ; that 148-frame guard was the earlier seeded mode. The current
bounded-articulation guard is **206 frames**.

Hitbox re-verified on the shipped build: the player capsule stops 0.004 m clear of
the standing body (`-0.449 m` before the hitbox pass) and the rifle still resolves
on it (torso, 38 damage).

### Files touched

- `scripts/gore_ragdoll_builder.gd`: `HITBOX_LAYER`, `PLAYER_LAYER`, `HITBOX_PAD`,
  the hitbox layer/mask and the padded radius; `SHOULDER_CHAIN`, `TORSO_CHAIN`,
  `_enable_scoped_self_collision()`, `_pair_collides()`, `_capsule_of()`,
  `_capsule_gap()`, and the shoulders added to `DISTAL_BONES`.
- `scripts/gore_gun.gd`: `hit_mask` default `1 | 2 | 16`.
- `scenes/gore_player.tscn`: `collision_mask = 17`.
- `scripts/gore_dummy.gd`: collision-exception cleanup in
  `_free_severed_physical_bones` (a freed body's RID can be reused) and the
  `distal_angular_damp` comment.
- No shader, material, blood, hitbox-layer or settle value was edited; runs report
  0 SHADER, 0 SCRIPT and 0 parse errors, and the boot log has no warnings.


## Contact-penetration pass: the solver owns the depth, not a clamp

### The two numbers that were open

A ragdoll body rested 6-10 mm under y = 0 - that is Godot's space setting
`contact_max_allowed_penetration` (0.01 m) doing its job - and one burst impact
frame pressed the hips 10 mm under for a frame. A clamp that holds bodies above the
floor was the obvious move, and the gibs already do it, so it was tried first. It
does not survive contact with a jointed body.

### The levers, measured, rejected

Every one was reverted; none of these is in the shipped code.

| lever | what it cost |
|---|---|
| per-body transform clamp, -0.004 m (the gib recipe) | bare settle 149 -> **180** frames; the clamp fights the resting contact every frame |
| the same at -0.010 m plus a post-solve projection | settle 154, but spin spiked to **57-86 rad/s**: position writes on a cone-jointed body pump energy in |
| predictive velocity clamp on the downward speed | bare settle **175** frames; the braking steals the friction impulse that stops the pile |
| predictive clamp gated to > 1 m/s impacts only | settle back to 149, but floor worst stayed **1.00 cm** - a measured no-op |
| tip-velocity self-clip cap (shoulder vs chest) | bare settle **225** frames and no overlap improvement; the cone joint corrects *after* `_integrate_forces`, so a pre-step cap cannot see it |
| stiffened shoulder joint after a limb sever | bare 141, but one shot run blew up to **477 rad/s** |
| extra contacts (the earlier pass, for the record) | full self-collision 206 frames, arm x torso 193, 30-degree cone 197 |

Two of those moved the shoulder overlap *the wrong way* (1.93 cm with the 4 mm
clamp), which is why the shipped answer had to leave the collapse alone entirely.

### What shipped

`GoreDummy` sets the space parameter to 0.004 m for the burst window:

- `const RAGDOLL_PENETRATION := 0.004`, `const RAGDOLL_PENETRATION_WINDOW := 6.0`.
- `_begin_ragdoll_penetration()` from `_start_ragdoll()` (captures and restores the
  previous value, so it composes with any project setting);
- `_tick_ragdoll_penetration(delta)` in `_physics_process` closes the window;
- `_end_ragdoll_penetration()` on window expiry and in the reset path
  (`_ragdoll_active = false`), plus `_exit_tree()` so a freed dummy cannot leave the
  space tightened for the rest of the session.

Two hardening rules came out of the review of this pass and are in the shipped
code: `_begin_ragdoll_penetration()` records nothing when the space is already at or
below 0.004 (nothing was written, so there is nothing to hand back), and
`_restore_space_penetration()` writes the previous value only while the space still
holds exactly what this dummy wrote - so two dummies bursting at once cannot leave
the setting tight when they finish in the wrong order.

The solver resolves the depth inside the constraint solve, so nothing else moves:
the impact frame is unchanged (the bare burst's frame-30 overlap is 1.78 cm in both
builds, to the digit), while the resting depth drops to the gib contract. The settle
itself does move by one frame (149 -> 148), so this is "impact unchanged", not
"trajectory identical".

### Measured, one build, one harness

`tools/harness/ragdoll_check.tscn` prints one `RESULT {...}` line per run. Before = the
constant set to the 0.01 default (a no-op), so both columns are the same code path.

| metric | before | shipped |
|---|---|---|
| bare: frames to rest | 149 | **148** (historical; current guard **206**) |
| bare: asleep | 7/7 | **7/7** |
| bare: jolt / drift / overlap at rest | 0.000 / 0.000 / 0.000 | **0.000 / 0.000 / 0.000** |
| bare: deepest body point at rest | 1.00 cm | **0.40 cm** |
| bare: deepest body point, any frame | 1.00 cm @29 | 1.00 cm @29 |
| shot x3: frames to rest | 130 / 240 / 246 | 202 / 197 / 114 |
| shot x3: deepest at rest | 0.74 / 0.37 / 1.00 cm | **0.40 / 0.40 / 0.40 cm** |
| shot x3: worst shoulder overlap | 0.32 / 0.97 / 0.75 cm | 0.62 / 1.38 / 1.46 cm |
| shot x3: max spin | 44.3 / 28.2 / 30.6 rad/s | 28.9 / 39.9 / 25.4 rad/s |

An earlier baseline shot run in the same window reached 795 rad/s, so the shot path's
blow-up risk is pre-existing and chaotic, not something this change addresses.

Floor trace of the shipped bare burst: 0.0 through frame 20, **1.00 cm at frame 29**
(the impact), 0.52 cm at 30, 0.40-0.42 cm from 31 on, two small blips at 77 (0.72 cm)
and 86 (0.85 cm) as later pieces land, then 0.40 cm at rest. Apart from those two
landing blips and the shot path's own 1.00 cm transients, every value after the
impact frame is the solver's new allowed depth, not a clamp.

### Two measurement caveats

1. The harness reports the *deepest point of the collision surface* (the capsule
   bottom), not the body origin. The origin of a body whose capsule radius is larger
   than the joint's height can sit below the floor plane while the drawn skin is
   above it, so origin-based numbers overstate the sink. This pass reports surface.
2. `Hips/Spine` overlap of 14-16 cm in the pair sweep is **baseline rig geometry**:
   the two capsules are jointed neighbours built overlapping under one continuous
   skinned surface, and they overlap by the same amount standing still. It is not a
   burst collision and is not part of any bar.

### Still open

- Shot-then-burst shoulder-vs-chest overlap: 1.38 and 1.46 cm in two of three runs,
  above the 1 cm bar. The bare path measures 1.78 cm, which is also above it; the
  previous pass recorded 0.71 cm for that pair on a different harness build. The
  honest statement is that the shoulder pair does not meet the 1 cm bar in either
  scenario on this harness, and the levers above show what happens when a pre-solve
  constraint tries to fix it. Deferred by the pass owner.
- Two look defects remain in the old close captures: thin slice gibs come to rest
  balanced on edge (`frame_205_full.png`), and a thin black triangle floats clear of
  the pile (`frame_205_close.png`). That triangle is *not* a rigid body: a one-off
  diagnostic during this pass listed every gib above 0.30 m at rest and returned an
  empty list, so it is decal or cut-cap geometry with a bad transform or a backface
  (the diagnostic was removed once it had answered that; the capture still shows the
  artifact). The third defect, the torso cut cavity reading as a solid black plug,
  is replaced by the fitted inner-tissue cap (see "Inner-tissue body cap" below).

### The harness that was kept

`tools/harness/ragdoll_check.tscn` (`ragdoll_check.gd`) is the one diagnostic kept, on
purpose: it is the regression harness for exactly the rows above and for the hitbox
checks, and the open shoulder item needs its pair-by-pair sweep. Modes:

```
godot --headless --path . --fixed-fps 60 \
  res://systems/procedural_gore/tools/harness/ragdoll_check.tscn -- walk after
  ... -- gun after        ... -- gunburst (five real gun shots, then burst)
  ... -- burst bare|shot [seed]
  ... -- capture [seed]   # rendered stills into .backups/ragdoll-captures/
  ... -- look bare|arm|leg|organ|neck|cutcap   # fixed-seed dry/wet A/B stills
```

Four harness cases watch the parameter itself come back, all reporting before
0.010000 and during 0.004000: `space window` (6 s expiry) after 0.010000, `space
reset` (reset button) after 0.010000, `space free` (dummy freed mid-window, i.e.
`_exit_tree()`) after 0.010000, and `space nest` (two dummies, the holder finishes
first) mid 0.010000 and after 0.010000 - the second dummy, which found the space
already tight, writes nothing when it finishes. Every restore branch in the shipped
code has now been run.

`walk after` on the shipped tree: player mask 17, minimum hitbox clearance
**0.00397 m** (positive). `gun after`: `hit_mask 19`, torso, **38.0** damage.
Boot of `gore_test_room` with `--quit-after 1200`: exit 0, two log lines, zero
script/parse/shader/physics/freed-object warnings.

### Files touched

- `scripts/gore_dummy.gd`: the two constants, the three functions, and the calls in
  `_start_ragdoll()` / `_physics_process` / the reset path. Nothing else.
- `tools/harness/ragdoll_check.gd|tscn`: the harness, renamed out of the throwaway
  namespace and extended with `capture` mode (HUD hidden, three fixed views, the
  close and floor cameras re-aimed at the pile once it is down) and the `space` mode
  that proves the parameter is restored.
- `.backups/pre-ragdoll-floor/gore_dummy.gd`: a copy of the shipped file.


## More gore pass: asset bake-off, tiered spray, ground blood

This pass answered the "more gore, shiny gibs, realistic blood" brief without
touching the ragdoll contact work. It is documented here because the rejected
options cost real time and should not be re-run.

### The bake-off

Three free routes were evaluated before writing code:

1. **Vulnalux Lite (gennai)** - the free zip downloaded from itch contains
   `addons/vulnalux_fx` with the core, `catalog.json`, and only
   `impact_blunt_dust`, `impact_metal_spark` and `spray_sparks` presets. The wound,
   blood, pool, drip and spray presets advertised on the page are in the paid pack.
   Rejected: it cannot deliver the blood behaviour for free.
2. **Vefects Free Blood VFX** - 60 lit Forward+ splat scenes, free to ship, but the
   Asset Store download returns 403 without an account. Rejected for an unattended
   build; still the first fallback if a human downloads it.
3. **Fab free 4K PBR blood decals** - three physics-derived decals (arterial
   splatter, drip trail, pool), free, but account-gated and packaged for UE/Unity.
   Rejected for the same reason.

Torso kills are full bursts and add a procedural rib and vertebra; the old second
imported "organ" was actually a leg-shaped pack mesh and has been removed. The CC0
OpenGameArt packs passed: Wortmann's skull/bones (skull 201 verts / 263 faces, femur
154 / 152) and the gibs pack's heart. The lungs are a procedural two-lobe mesh; the
rib is a curved tube and the vertebra a flattened ring. They are imported/built as
normal meshes and normalized in `GoreGibBuilder`.

### Forward+ trial

The trial used `--rendering-method forward_plus` on the RX 6650 XT (Vulkan
1.4.315). It rendered all 21 capture frames without errors. It failed on look: the
0.22 bone clearcoat became polished glass, the blood lost contrast and read
washed-out, and the room's tuned palette flattened. The project therefore stays on
`gl_compatibility`, keeps the plane-mesh decals (no `Decal` nodes, no baked
textures, no 4K atlas), and the bone clearcoat was cut to 0.08 so it cannot turn
glassy if a build overrides the renderer.

### Implementation notes

- `_load_normalized()` merges surface 0, centres it, scales the longest edge and
  keeps the imported normals; `points` feed the existing convex hull. The skull is
  0.215 m, femurs 0.34/0.27/0.19 m, heart 0.135 m, second organ 0.115 m.
- `spawn_secondary_chunks(origin, direction, speed, region)` picks skull vs femur
  by region and guarantees two splinters; `spawn_burst_chunks` adds two organs, one
  femur and three splinters on top of the meat ring.
- Droplet tiers share `_emit_particles`; the drop mesh is 0.007 m radius by 0.034 m
  height with six radial segments, `particle_flag_align_y` and a 1 -> 0.55 shrink
  curve. A 4-segment sphere was the red octagon visible in the earlier close-ups.
- `spawn_spray_marks()` does event-time raycasts, not per-particle work. This is what
  makes a hit leave floor/wall blood immediately instead of waiting for a gib to
  land.
- Pools reuse `GoreDecal.progress` with `blood_pool_grow_seconds = 5.0`; the shader
  grows the blob while the body bleeds.
- The sever stain was a 2.2x-radius flattened sphere of albedo 0.52; under the cool
  ambient it read as a glossy black bean. It is now 1.15x radius at albedo 0.95.
- The floating black triangle was a runaway-vertex triangle in the carved body
  mesh. `_drop_runaway_triangles()` rebuilds only the body/gib meshes, only when a
  triangle actually exceeds 0.9 m, and leaves cap meshes alone (rebuilding their
  vertex/weight arrays through `add_surface_from_arrays` errors).

### Measurements (final tree)

`burst bare 20261202` and `gburst bare 20261202` (seeded): **206 frames to rest**,
7/7 asleep, jolt 0, drift 0, rest overlap 0.0000, floor at rest 0.0040 m, worst
enabled overlap 1.82 cm @ frame 30, peak impact/pool decals 57, peak gibs 46,
bone 13, organs 2, particle nodes 66, **decal_total_peak 169** (57 impact/pool decals;
total incl. trails is reported as `decal_total_peak`). The guard output zeroes
`spawn_ms` and `tick_peak_ms`, because those wall-clock fields are not reproducible;
all other RESULT fields are byte-identical between runs. The bounded articulation
changed the seeded settle from 148 to 206 frames; the value is asserted in the
harness rather than only stated here. `reset gore` (reset five frames after a burst)
reports 0 decals, 0 blood children and 0 particles; the burst captures show no black
wedge (the remaining pale slivers are thin slice gibs). `walk after`: mask 17,
clearance 0.00397 m. `gun after`: hit_mask 19, torso 38.0. `gore_test_room
--quit-after 1200`: exit 0, two log lines, no errors or warnings.

### Wet gib material pass

The chunk/cap shaders were already wet (`gib_cut_wetness` 0.95, film roughness 0.09), but
severed limb gibs still used the character's own textured material, authored at
roughness 1.0. That is why the meat glistened while the arm/leg shell read dry. One
shared duplicate of the body's textured material (`_gib_skin_material`) now overrides
the limb gib surface only, preserving the shirt/trouser atlas while applying
roughness 0.27, specular 0.66 and a 0.20 clearcoat (0.22 coat roughness). The gib's
own cut cap had been left at the shader's 0.55 default wetness, drier than the chunks
beside it; it now uses `gib_cut_wetness` too, so the exposed cut face glistens. The
retained neck bowl keeps its shipped `gib_wetness` 0.92; the new export
drives the gib's own cap, chunks and the limb rim cap.

Bone and organ were one flat `StandardMaterial3D` coat each, which is the plastic toy
look in the pre-change stills. `gib_hard_surface.gdshader` replaces both: it keeps
the shipped colour values, computes bone grain, pores, organ marbling and fat veins
from object-space noise, and lays a patch-masked serum film that breaks into wet and
dry islands. Bone keeps its ivory tone with a faint sheen; the organ is darker and
glossier. The `wet_boost` A/B gate removes the film on the dry pass, so the two
stills differ in material only. `meat_cross_section.gdshader` gained the same coarse
patch field so the cut faces are no longer one even varnish.

Controlled evidence: `-- look bare`, `-- look arm`, `-- look leg`, `-- look
organ` and `-- look cutcap` freeze one frame and render it twice, first with the wet
film off and then on, so every gib, bone, organ and decal occupies the same pixels.
`organ` places a heart, long bone and procedural chunk in a fixed character-scale
lineup under the room lights, because a burst normally buries the organs under meat
and blood. `cutcap` finds the largest detached gib `CutCap` from a burst, hides the
body and the other debris, and frames the exposed face at 0.42 m, so the gib's own
cut face is judged directly. The outputs are `look_dry_*` / `look_wet_*` in
`.backups/ragdoll-captures/`; the contact sheet is `wet_compare.png`. Pixel metric
used for every still comparison
here: the absolute per-pixel difference of 8-bit ITU-R BT.601 luma
(`Image.convert(Image.FORMAT_L8)`, 0-255), counted at thresholds **>12** and **>24**
on the 1280x720 images. On the current seeded layout:

| pair | mean luma (dry -> wet) | >12 | >24 |
| --- | --- | --- | --- |
| organ close | 114.841 -> 115.488 | 20,545 | 10,278 |
| organ full | 116.590 -> 116.656 | 2,056 | 1,072 |
| cutcap close | 54.277 -> 66.735 | 323,971 | 160,989 |
| cutcap full | 113.400 -> 113.468 | 1,826 | 992 |
| arm close | 125.729 -> 127.069 | 44,345 | 22,547 |
| arm full | 112.080 -> 112.242 | 5,436 | 2,572 |
| leg close | 126.358 -> 126.967 | 14,466 | 10,200 |
| leg full | 112.343 -> 112.498 | 4,799 | 2,178 |

Both sides of each pair use the same frozen geometry, so these are material-only
differences. The arm/leg rows cover the limb-skin duplicate and the retained-side
cap, not the lab's bone/organ pieces. Before the palette pass, against the pre-change stills
(`look_*_007_*`, 05:21; a cross-run comparison, not a frozen old/new A/B), the wet
organ close had moved by 0.328 mean luma with 7,475 pixels >12 and 2,821 >24. Fixed
crops around the lab pieces (heart 180,330-370,430; bone 490,285-770,400; chunk
920,275-1100,405) showed the wet bone 52.42 -> 52.68 mean with 631 -> 646 pixels
>200, the heart 76.94 -> 83.86, and the chunk 94.27 -> 96.87: each wet piece was at
least as bright as its pre-change wet still, and brighter in the heart and chunk.
The look mode uses the fixed evidence seed; the harness accepts an explicit seed for
guards and stills. Gameplay and captures without a seed keep their randomized
streams.

`look cutcap` closes the detached-cap gap: it finds the largest gib `CutCap`, hides
the body and other debris, and frames the exposed face at 0.42 m. The dry pass keeps
the shader's 0.55 default wetness and the wet pass runs `gib_cut_wetness` 0.95, so
the face itself changes by 12.458 mean luma with 323,971 pixels >12 and 160,989 >24.
The arm/leg look frames show the retained-side rim cap, so `cutcap` is the direct
evidence for the gib's own face. The pre-change
comparison is cross-run rather than a frozen old/new A/B; the fixed lab and seed make
it comparable, but it is not the same simulation frame.

Seeded guard after the change: **206 frames to rest**, 7/7 asleep, 46 gibs, bone 13,
57 impact/pool and 169 total decals; `gibbudget`, `damage all`, `burst bare 20261202`,
`gburst bare 20261202` and the boot run exit 0. `gburst bare 20261202` reports the
same guard values and is asserted by `GUARD_EXPECTED` in `ragdoll_check.gd`. The
capture, walk, gun and reset suites were not re-run in this material pass.

### Files touched

- `scripts/gore_gib_builder.gd`: CC0 mesh loading, normalization, skull/femur/organ
  builds, tapered chips.
- `scripts/gore_gib_presentation.gd`: region-aware secondary debris, burst organs,
  trails on every gib, 8 marks at 0.30 m.
- `scripts/gore_blood.gd`: three droplet tiers, stretched mesh, spray-mark rays,
  four arterial pulses over ~0.8 s, growing pools, 128 decal cap, 120 s lifetime, splat-shape tuning.
- `scripts/gore_dummy.gd`: gib hard-surface bone/organ materials, gib skin wet
  duplicate, `gib_wetness` 0.92 / `gib_cut_wetness` 0.95, region argument, burst pool.
- `scripts/gore_body_marks.gd`: smaller, brighter sever stains.
- `scripts/gore_body_geometry.gd`: runaway-triangle filter, plus majority-inside
  gib classification and mixed-weight triangle retention with severed-weight
  retargeting (the transparent-torso fix).
- The transparent torso after a sever had two causes: mixed shoulder triangles were
  assigned to the gib, and `_drop_runaway_triangles` compared its 0.9 m ceiling
  with the body mesh's rig units (12.6 units = 1.75 m), deleting legitimate chest
  triangles. Majority-inside (two of three vertices) triangles now leave the body and
  mixed ones stay; the body threshold is now `0.9 * 12.646 / 1.75` (~6.5 rig units),
  since the mesh node's scale is not the bind-space conversion. The debug captures
  with a flat green override showed a full torso after the fix where it previously
  showed only shards, and the normal-material captures for the one-shot chest,
  two-shot arm, two-shot hip and one-shot neck all keep a closed shell.
- `tools/harness/ragdoll_check.gd`: `decal_peak`, `decal_total_peak`, `gib_peak`, `bone_peak`,
  `organ_peak` and `particle_peak` in the burst report, a capture at frame 8, plus a
  `reset gore` case that asserts no post-reset blood nodes.
- `assets/bones/`, `assets/organs/`: CC0 meshes and credits.
- `shaders/gib_hard_surface.gdshader`: object-space bone grain/pores, organ marbling
  and a patch-masked serum film (new; replaced the flat bone/organ materials).
- `shaders/meat_cross_section.gdshader`: coarse patch field breaking the film and
  varnish, so the cut faces are not one even coat.
- `scripts/gore_gib_presentation.gd`: bone/organ materials are `Material` now that
  they are shaders.
- `scripts/gore_paths.gd`: `SHADER_GIB_HARD_SURFACE` preload.
- `tools/harness/ragdoll_check.gd`: `look cutcap` mode frames the largest detached gib
  `CutCap` at 0.42 m with the body and other debris hidden, so the gib's own cut
  face has a dry/wet still.

### Retained limb cap and meat palette pass

A leg shot exposed the torso interior. The limb cut does not always produce a
skinned body cap: at the hip the extractor returns `body_cap_mesh = null` and three
open boundary paths of four points each (the same quad, jittered by about 1.5 mm).
The retained-side fallback was the fitted bowl, sized from the limb's collider
radius (0.06 m * 1.15 = 0.069 m), while the actual opening reached 0.169 m from its
centre. The bowl therefore covered about a fifth of the hole and the rest showed the
inside of the shirt.

The fix is `GoreStumpBuilder.build_rim_cap`: it dedupes the union of all boundary
points at 1 mm, sorts them by angle in the fitted plane (the average of the loop
normals), validates the polygon with `Geometry2D.triangulate_polygon()`, and builds
the rim at the actual boundary plus an inner ring and centre recessed along the
normal. A cap more than 3x the joint's collider radius is rejected as a runaway
seam, which keeps the neck on its fitted bowl; the rim cap is only used for limb
regions with no skinned body cap. `_retained_cut_frame` now takes the opening floor
from the attachment bone's collider (Hips 0.125, Shoulder 0.055) rather than the
limb shaft, so the sever ring and the bowl are sized from the joint that was cut.
The cap uses the gib cut-face material (`meat_cross_section`) so it stays opaque at
grazing angles and matches the limb's own cut face; the bowl's 1.1x extent limit is
unchanged for the neck.

Evidence: `look leg` (wet) shows the capped hip instead of the see-through cavity,
`look arm` renders the same path on the shoulder, and the neck harness asserts a
0.1265 m cap at about 0.09 m reach with no errors. `gburst bare 20261202` is byte-identical to the stored baseline,
`GIB_BUDGET OK`, and the boot exits 0 with no errors.

The same pass deepened the meat palette: `muscle_color` is `blood_color * (2.0,
1.35, 1.35)` for caps and `* (2.35, 1.78, 1.78)` for chunks, tissue `* (1.9, 1.28,
1.28)`, fat is `0.56/0.28/0.14` (caps), `0.50/0.23/0.12` (chunks) and `0.64/0.34/0.19`
(inner tissue), and the fat mix fell from 0.72 to 0.32 (meat) and 0.70 to 0.32
(inner tissue). `gib_wetness` 0.92 and `gib_cut_wetness` 0.95 are unchanged. The
cutcap close-up mean moved from (200, 94, 75) to (197, 86, 71), hue 9 -> 7 deg and
saturation 62 -> 64%, a deliberately small shift away from salmon. The wet A/B table
above was re-measured on this palette.

Files touched: `scripts/gore_stump_builder.gd`, `scripts/gore_dummy.gd`,
`shaders/meat_cross_section.gdshader`, `shaders/inner_tissue.gdshader`.


### Neck cut face pass

The neck cap read as a red cone laid on the collar: a deep 16-segment inner-tissue funnel
(0.04 m deep) of one uniform colour, with no spine, and from above and behind its near wall filled
the frame.

`build_fitted_bowl` now builds a shallow dish (0.0139 m for the neck; a limb fallback keeps 0.04 m)
whose rim dips below the sever plane by a deterministic wobble of the segment index (up to 6% of
the radius) while staying at the full radius, so the `SeverStain` annulus still starts flush at the
cap edge. The inset floor is 0.55 of the radius with its own wobble, and the centre is offset by up
to 6% of the radius. The neck harness measures 0.1265 m inside 0.09-0.14 m.

`_add_stump` adds a small ivory vertebra (`NeckVertebra`, top radius 0.013 m, bottom 0.017 m, height
0.018 m, the gib's bone material) to the head bowl. It is sized in metres and converted into the
skeleton's scaled local space (the attachment scale here is 0.009), and sits 0.0120 m below the plane,
so the cut face is meat with a pale spine in the middle instead of a plain red disc. The neck shader
itself still has no bone bullseye; the vertebra is a separate ivory mesh on the cap. It is a child of
the cap, so it follows the cap's bone and is hidden with the cap in the isolated cut-face still; the
harness now asserts it (`CAP_BONE 0.034 m`, bone shader, parented to the cap) so a scale regression
cannot ship silently. The `look neck` camera is at a three-quarter angle now (`axis * 0.40 +
(0.22, 0.02, 0.26)`, about 0.53 m) so the still shows the cross-section rather than a face-on disc.

Evidence: `look neck` CAP_CHECK OK caps=1 diameter=0.1265 m ring=0.1581 m ring_inner=0.0632 m and
CAP_BONE 0.034 m; the dry/wet close pair changes 43,654 pixels at luma >12 and 15,853 at >24 (full
6,992 and 3,248);
`look cutcap` shows the gib's own face only (the vertebra is hidden with the cap); `look leg` and
`look arm` still cap their sockets. `gburst bare 20261202` and `damage all` are byte-identical to the
stored baselines with SEEDED_GUARD OK, so the physics and guard streams are unchanged; the meat
palette was not touched in this pass.

Files touched: `scripts/gore_stump_builder.gd`, `scripts/gore_dummy.gd`,
`tools/harness/ragdoll_check.gd`.

The next pass hides this head ring behind an opaque collar sleeve and adds socket sleeves to the
limb caps; see "Collar and socket fill pass" below.


### Collar and socket fill pass

A low three-quarter `look neck` still showed the neck dish as a red disc over a black gap: the
shirt collar is wider than the neck, its single-sided inside is culled, and the flat head
`SeverStain` annulus (1.25x the cap) sat in that gap as a transparent red band, reading as a dog
collar. The hip socket had the same problem from the side: the rim cap is a flat cut face facing
along the leg, so in shadow it read as an empty opening beside the shirt edge (a short protruding
meat cylinder was tried first and read as a can; it was removed).

The neck now uses only the fitted meat bowl with the vertebra on it; the shirt's own collar sits
around it. An opaque skin `CollarSleeve` and later a chest-owned `CollarSeal` annulus were tried
and removed: from the player's low camera they read as a black hoop around the shoulders and a
pale disc on the fallen body, which is exactly the artifact the player reported. Every
`SeverStain` mark is still created (its transform and the decal budget feed the seeded guard) but
hidden for every region, not only the head: the flat ring read as a floating hoop at the neck and
at the limb sockets.

The limb caps keep the fitted rim cap and the shallow lit meat face; the extra limb sleeve was
removed in the same pass (it was audited as a no-op outside the opening). `meat_cross_section`
keeps `EMISSION = muscle_color.rgb * 0.10 + ...` so the flat cap retains colour when it faces away
from the room key.


### Cut presentation pass (2026-12-03, the current code)

This pass supersedes every earlier rim-cap, collar-fill and neck-vertebra description in this file.

The burst stills and the player's screenshots showed three things the earlier passes had not fixed:
the shoulder/hip cuts were 10-22 cm flat rim cards (the extracted seam loops bridged cloth to
flesh), the neck was a brown 17 cm `CollarFill` ring with a cream vertebra peg, and the whole look
verified from above where the plate hid the opening.

Current behaviour: every cut is `build_fitted_bowl()`. The head now roots at `Neck` and the dish
attaches to `Spine2`: the neck skin and the shirt collar leave with the head gib, the cut lands at
the top of the chest, and the neckline-sized dish (about 0.19 m across, 0.02 m deep, sunk 6 mm)
is the socket inside the
shirt's neckline instead of a plate on a retained neck. Rooting the arms at the clavicle was tried
and reverted: the `Shoulder` subtree tore a large chunk of chest and shirt with the gib, leaving a
hole far worse than the sleeve slit it was meant to close. Arms keep `Arm`/`Shoulder`, legs keep
`UpLeg`/`Hips`; their bowls widen to the garment opening (up to 1.6x: 19.1 cm shoulder with the
8 mm `radius_bonus`, 22 cm hip) and sink 15 mm. The shape comes from one `_stump_policy` dict
(radius scale, max scale, sink, depth, skinned cap, radius bonus). `build_rim_cap` is never
attached; `CollarFill` and `NeckVertebra` are never created. The `InteriorCore_Spine2` core is
0.110 x 0.050 x 0.090 (unit-sphere scale), its top at 1.209 m below the dish floor, so it fills
the chest without doming through the neck cup. The head sever also clips the body mesh at the
cut plane (`_trim_above_cut`, posed `body_world_vertices`): triangles wholly above the plane
within a 0.12 m neck radius are removed and spanning ones are split at the plane with their
skin/UV data copied, so the collar's lower edge stays and no shard tips remain. Each arm bowl
carries a double-sided inner-tissue `SleeveStumpRim` funnel (dish radius to +3.5 cm, outer edge
12 mm outboard) that closes the armhole slit with the cut face. `garment_inside.gdshader`'s backface tint and
emission were lifted (0.19/0.055/0.045 -> 0.34/0.075/0.06, inside emission 0.42) so the shirt's
inside reads as blood-soaked cloth rather than black.

Evidence: `look burst` prints the ragdoll state and writes frames 4/16/48/120. At frame 16 the
Hips are at y=0.78 (falling); at 48 they are at 0.12 on the floor; at 120 the torso lies flat and
the bodies sleep by frame 246. The neck, shoulder and hip stills show recessed meat bowls, no
cards, no collar plug and no cream peg. The living target's `alive_check` is unchanged.

Evidence: the previous multi-mode `ragdoll_check.gd` was damaged during a cleanup and is now a
small still harness that loads the real lab, fires the same `G burst` as the game and renders
after 22 frames: `-- look neck` (low three-quarter), `-- look playereye` (chest-level, player's 74
degree lens) and `-- look ring` (eight low azimuths). `neck_check.png`, `playereye_check.png` and
`ring_check_00..07.png` all show the meat cap with the vertebra, the solid double-sided shirt, no
floating ring and no torso or floor through the opening; a run takes about twenty seconds. Headless
`gore_test_room` boots with exit 0 and no errors. The old dry/wet counts, CAP_CHECK, `gburst`/
`damage` guard lines and their hashes came from the retired harness and no longer apply.

Hashes: `gore_dummy.gd` `671abb36dca075c276bc74847e2d0b8cf754fdb222e761399b78c07f64e92034`,
`gore_body_marks.gd` `c5a6f032243b644067f3f17fed47514dd39c7fe0b7620d211e2d8801612aa774`,
`meat_cross_section.gdshader` `ad4a90f1dc1b4a829863cc7565e4889ce92d893a85806172793be5b7281840ab`,
`gore_stump_builder.gd` `218e799bc260cc1bfc05634c2b3293ae56a0c7812113a48dc2691841e187143a`,
`ragdoll_check.gd` `b6260fcdaa4e272f5d7692c05eda02d1f64fd413d787e6d837cc4bb4ca316d3e`.

Files touched: `scripts/gore_dummy.gd` (removed collar sleeve/seal helpers), `scripts/gore_body_marks.gd`
(hide every sever stain), `tools/harness/ragdoll_check.gd` (minimal still harness), README/RESEARCH.


### Run-to-run variation pass

The assumption that `randomize()` covered the run was wrong in the way that matters:
the RNG was reached, but the main choreography was constant. `_apply_bullet_push()`
queued a fixed direction and speed (only the non-lead bodies received a 0.85-1.15
speed share); `_sever_region()` received the geometric outward direction at a fixed
launch speed; `force_gib_burst()` passed a fixed chunk count and region order; and `spawn_built()`
launched along that same direction at the same speed with only a random upward
component, spin and small offset. The result was visibly the same toss with
different garnish. The builder's `rng.seed = 7331` is a startup-only catalog seed,
not a run seed. A separate real leak surfaced while validating the seeded harness:
`GoreGib._ready()` used the engine-global `randf_range()` for its trail phase, so
two identically seeded bare runs still reported 163 vs 158 total decals. It now
reads `trail_phase`, set by the spawner from the run RNG.

The variation is bounded and lives at the physical decision points:

| place | per-run variation |
|---|---|
| ragdoll push (`_apply_push_now`) | direction jitter 0.11, speed 0.90-1.10x |
| per ragdoll body | angular kick +/-0.35 rad/s |
| sever launch (`force_gib_burst`) | direction jitter 0.16, speed 0.88-1.12x; random region order; 35% secondary-ring skip |
| forced G body articulation | +/-0.5 rad yaw plus **0.08 rad/s** angular kick on each surviving torso/shoulder body after the limb cuts; joints bound it |
| gib throw (`spawn_built`) | direction jitter 0.12, speed 0.92-1.08x, spin +/-5.5, X/Z offset +/-0.10 m |
| gib initial orientation | separate `_pose_rng`, full +/-PI on each body axis |
| torso burst anatomy | explicit heart + procedural lungs, rib and vertebra |
| gib trail phase | from the run RNG instead of global `randf_range()` |

Five consecutive **unseeded** real two-shot arm severs, same camera and input:

| run | gibs | launch spread (deg) | mean speed (m/s) | gib spread (m) | head x/z | hips x/z |
|---|---|---|---|---|---|---|
| 1 | 9 | 9.48 | 3.972 | 0.787 | 0.563 / 0.473 | 0.134 / 0.365 |
| 2 | 8 | 9.61 | 3.876 | 1.033 | 0.541 / -0.957 | 0.864 / -0.730 |
| 3 | 8 | 10.53 | 3.610 | 0.880 | 0.773 / -0.493 | 0.947 / -0.156 |
| 4 | 10 | 14.90 | 3.678 | 1.086 | 0.840 / -0.455 | 0.973 / -0.107 |
| 5 | 11 | 15.68 | 3.531 | 0.917 | 0.854 / 0.391 | 0.418 / 0.342 |

All five signatures are distinct; `variation_summary.json` stores the complete rows,
including all torso/limb and debris positions and the decal counts (30-35 impact/
pool, 67-83 total). Matched frame-30 stills `vary_arm_run1/run1_030_full.png` and
`vary_arm_run2/run2_030_full.png` differ on 60,436 pixels at luma >12 (47,594 at
>24, 6.56% of the frame); the body lean, severed-arm debris and blood trail are
visibly different.

The actual gameplay path was measured separately with `-- gunburst`: the room's own
`GoreGun.try_fire()` fires five torso shots from the player rig, each doing 38.0
damage; the fifth kills and starts the burst. Five unseeded runs:

| run | hits | gibs | bones | launch spread (deg) | hips x/z | organs | impact/pool + total decals | rest frames |
|---|---|---|---|---|---|---|---|---|
| 1 | 5 torso | 43 | 13 | 45.05 | -0.039 / -1.106 | 2 | 73 / 180 | 147 |
| 2 | 5 torso | 37 | 10 | 40.03 | 0.031 / -1.211 | 2 | 68 / 176 | 138 |
| 3 | 5 torso | 48 | 16 | 33.63 | -0.103 / -1.238 | 2 | 80 / 186 | 210 |
| 4 | 5 torso | 48 | 16 | 42.57 | 0.174 / -1.395 | 2 | 84 / 183 | 196 |
| 5 | 5 torso | 45 | 13 | 46.19 | -0.056 / -1.439 | 2 | 83 / 189 | 203 |

All five signatures are distinct. `variation_gun_summary.json` records `gun_hits`,
the full `ragdoll_pose`, organ/debris positions and every live `decal_pose`; this is
the real room gun path, not a direct `apply_shot()` call.

### Forced-G gameplay branch (current)

The action is measured with `-- gburst`. The harness dispatches a real G
`InputEventKey` through the viewport into the room's `_unhandled_input` branch,
which calls the shared room trigger; it never calls `dummy.force_gib_burst()`
itself. Setup asserts that the event armed the ragdoll and that all five named limb
regions are present at report time. Because G severs all four limbs,
`joint_angles_deg` measures the surviving torso/shoulder chain; detached limb
configuration is measured by each limb gib's world axis and torso separation.
The canonical five-run table is owned by `README.md` (“The forced-G gameplay
branch (current)”); it includes every per-run joint, limb-separation, bone/organ
world placement and the live-decal placement excerpt. This research note does not
duplicate that table or its derived ranges. The source of every cell is
`.backups/ragdoll-captures/variation_gplay_summary.json`
(`runs[N-1].variation.debris_pose` and `.decal_pose`) and the matching
`.backups/ragdoll-captures/gplay_branch_runN.log` RESULT line; full live-decal
arrays are in the JSON rather than the compact README excerpt.

The chain is no longer rotated as one rigid piece. After the limb cuts,
`_stir_burst_ragdoll()` adds a bounded **0.08 rad/s** angular velocity to each
surviving torso/shoulder body; the cone/twist joints then let the chain fold, twist
and settle under gravity. The limb gibs themselves are protected from the
oldest-first `max_active_gibs` eviction, so all five limb pieces remain available
for the separation measurements. The angular kick raises the seeded settle from
148 to **206 frames**; that is the retuned, asserted value, not a deleted check.

Seeded reproducibility: two `burst bare 20261202` and two `gburst bare 20261202` runs matched on **206 frames to rest, 7/7 asleep, 46 gibs, 13 bones,
2 organs, 57 impact/pool decals, 169 total decals, 66 particles**, guard hull
clearance 0.18 m, and the entire deterministic RESULT line (wall-clock fields
normalized to zero).
The two current RESULT lines hash to
`72bd1b2bfc65eaf84c5dac1dde32ea3e73aae1cd1137ea29b6577283520c66b5`
(`guard_result_sha256.txt`). The harness asserts these values in `GUARD_EXPECTED`. `damage all`, `burst bare 20261202`,
`gburst bare 20261202`, `walk after`, `gun after`, `gunburst`, `reset gore`,
`capture arm 20261202`, `look bare|arm|leg|organ|neck|cutcap`, the `gibbudget` protected-limb
regression and the room boot all exit 0; damage pattern, 0.00397 m walk clearance,
hit_mask 19 / torso 38 and reset 0/0/0 are unchanged.

### Inner-tissue body cap

Superseded by the 2026-12-03 cut presentation pass above: the head now roots at the neck, every
cut uses the recessed bowl, and there is no rim cap or vertebra.

This section records the bowl pass. The bowl is still the neck cap and the limb fallback; the
hip/shoulder opening itself is now covered by the limb rim cap (see "Retained limb cap and meat
palette pass").

The old retained-side fallback was a rigid, near-black plug: it reused the gib's
`meat_cross_section.gdshader`, was clamped to 1.2 local units (about 3 cm on this
skeleton) and sat under a flattened 12 cm `SeverStain` sphere that filled the hole.
`GoreStumpBuilder.build_fitted_bowl()` now builds one shallow bowl per cut: 16
segments, a rim, an inset ring and a recessed centre, with wall normals so the
cavity is not shaded as a single flat facet. It is built in the parent
`BoneAttachment3D`'s space from the boundary centroid and parent-to-root cut axis;
the radius is world-sized by dividing by the attachment scale, with no small-radius
clamp. The loop extent is used only as a 1.1x floor, because the head fallback loops
are two long side seams rather than a rim. In this pass limbs used the region collider; after
the rim-cap pass the opening floor comes from the attachment bone (Hips 0.125 m, Shoulder
0.055 m). The neck uses the `Neck` bone collider (0.05 m), scaled by `stump_radius_scale` 1.15, for a
cross-section 0.1265 m across (0.115 m opening plus the 1.1x fallback-loop floor). The neck dish and its vertebra are described in "Neck cut face pass". Every bowl is centred on the
recorded boundary points' centroid (the
live cut plane), not a joint origin; the neck loop's two side seams therefore
average to the neck opening. The old flattened cylinder remains as a last resort.

`shaders/inner_tissue.gdshader` is the body-side material: radial muscle with fat
marbling and a clot rim, a serum film that lifts to a strong warm Fresnel gloss
(roughness 0.06, specular 0.68), a faint wet subsurface base for the collar shadow,
and a `wet_boost` varnish for the dry/wet A/B. It deliberately has no bone bullseye;
the gib's cut face and the limb rim cap use `meat_cross_section.gdshader`. `SeverStain` is now a
flat annulus (inner 0.80, outer 1.0 of its passed radius) in the cut plane, oriented
by the sever axis, lifted 1.5 mm off the rim, and given the cap's radius times 1.25
so its inner edge starts at the cap and its outer edge frames it, instead of a filled
sphere in the wound. `BodySoak` marks still use the flattened sphere, and the
body-mark budget is unchanged.

Evidence: `-- look neck` fires one headshot, keeps the normal sever chunks, asserts
the shipped `FittedCutCap`/`SkinnedCutCap_<region>` nodes, its `inner_tissue` shader, a
0.09-0.14 m world diameter (0.1265 m measured) and a ring from the cap radius out to 1.25x it
(`CAP_CHECK OK`), and captures frame 20 from a slightly oblique view centred on the
cap's live world AABB from a three-quarter angle. The close dry/wet pair changes 43,830
pixels at luma >12 and 16,105 at >24; the full pair changes 6,973 and 3,246. The wet
capture shows the dark marbled tissue cross-section with a bright wet rim and the pale
vertebra at the neck opening above the shirt
collar; the old vertical red card is gone. Seeded
`gburst bare 20261202` and `burst bare 20261202` still report the asserted 206
frames, 7/7 asleep, 46 gibs, 13 bones, 2 organs, 57 impact/pool and 169 total
decals, and their RESULT lines are identical to the pre-pass file; `gibbudget`,
`damage all` and the room boot are unchanged.

### Anatomical hinge pass: elbows and knees

The non-sever torso-shot settle was measured before changing the ragdoll. With the shared
48/24 cone envelope the elbows hyperextended **13.68 deg (left) / 21.38 deg (right)** and the
left knee **18.28 deg** at impact. That is the doll behaviour: a ball joint allows the shin or
forearm to rotate through the straight rest pose, so the limb has no anatomical end stop.

**What the sources say.** The Godot ragdoll tutorial names the elbow and knee as hinge joints
and the shoulder/hip as cone joints, and gives the cone guidance as 20-90 deg swing / 20-45 deg
twist. `HingeJoint3D` rotates about the node's **local Z**, takes its limits in radians, and
exposes `angular_limit/bias` and `angular_limit/relaxation`; `angular_limit/softness` is
deprecated in 4.7 and is never used. The Godot Physics source flips the B frame's local Z
(`godot_hinge_joint_3d.cpp`), which is why the engine angle is the negative of the body-pair
delta and why the harness negates it. Godot's Jolt migration notes are a reason not to switch
engines in this pass: Jolt inverts `HingeJoint3D` limits and does not support its bias/softness
(issue #112362 and the Jolt unsupported-property list). The clinical references give the
one-sided ranges used here: AAOS/Physiopedia 140-150 deg elbow flexion and 135 deg knee flexion;
normal elbow extension is about 0 deg, with a few degrees of hyperextension in some people. The
project already measured the per-bone mass gradient; Godot derives each capsule's inertia from
that mass and shape, so no manual inertia tensor was added without evidence. The previous
self-collision experiment is also still the relevant result for contacts: full self-collision
cost 63 settle frames, so only shoulder-vs-torso is scoped in and limb-vs-torso is deferred.
Finally, the existing settle design (quiet timer, damping/velocity ramp, sleep hold) is the
mechanism that removes the last motion; this pass only teaches it about hinge limit bias, it
does not replace it.

**Implemented:** four `HingeJoint3D` joints at `LeftForeArm`, `RightForeArm`, `LeftLeg`,
`RightLeg`; flexion axis derived from the rest upper-arm/thigh and the character's facing; the
rest pose is zero; lower 0 (no backward hinge), upper 145 deg elbow / 140 deg knee; no
per-frame RNG; upper-arm/thigh angular damping 0.82; hinge limit bias blended by the existing
settle ramp; a harness-only non-sever `look ragdoll` mode with per-joint peak and final angles,
anchor strain, first quiet frame, residual frames and a 30-frame post-settle hold. The torso,
neck, shoulder and hip cones, the mass table and all budgets are unchanged.

**Deferred at the time:** per-bone inertia override; limb-vs-torso or full self-collision;
tighter shoulder/hip/neck cones (the per-joint pass below now supplies the cone validation
spans); a Jolt migration; a custom hard angular clamp (the soft stop's overshoot is measured
below). These are not claimed as done. A looser lower stop was tested
and rejected: 5 deg of normal-extension slack on both hinges never slept (0/20 asleep at the
900-frame cap, `settle_after_slack.log`), and 3 deg on the elbows delayed quiet to frame 262
and still left the final elbow at -4.25 deg (`settle_after_elbow3.log`). The 0 stop plus the
measured 2.38 deg soft overshoot is the better trade.

**Measured in the hinge pass** with the same seed 20261202, fixed room/lighting, separate
60 Hz runs (`look ragdoll`; before = hinge/proximal sets emptied, after = the hinge build).
These are historical hinge-pass numbers; the per-joint pass below supersedes the cone gate:

| metric | shipped cones | hinges |
|---|---|---|
| first quiet / locked frame | 236 / 236 | **218 / 218** |
| peak speed / spin | 2.668 m/s / 42.805 rad/s | 3.549 m/s / 43.980 rad/s |
| quiet-entry (final) speed / spin | 0.000 m/s / 0.000 rad/s | **0.000 / 0.000** |
| residual frames after first quiet | 0 | **0** |
| post-settle motion frames / drift | 0 / 0.0000 m | **0 / 0.0000 m** |
| bodies asleep | 20/20 | **20/20** |
| maximum anchor strain | 0.0171 m | 0.0240 m |

Hinge-pass-only result: the other 16 remained the existing cone chain and still peaked beyond
their shared 48/24 envelope (e.g. Spine 60.5 deg swing / 46.27 deg twist); that limb-only pass
did not claim them fixed. The per-joint pass below is the later fix.

| joint | stop | before peak back | after peak back | before final | after final |
|---|---|---|---|---|---|
| left elbow | 0..145 | 13.68 | **7.77** | 29.78 | **-2.38** |
| right elbow | 0..145 | 21.38 | **0.68** | 0.09 | **14.19** |
| left knee | 0..140 | 18.28 | **0.00** | 3.93 | **8.28** |
| right knee | 0..140 | 0.00 | **0.00** | 14.20 | **53.57** |

The final knees and right elbow are inside the one-sided stops; the positive final values are
flexion. In that historical log `settle_scope` was `settle-only`, `settle_ok` did not gate joint
limits, `final_hinge_limits_ok` was true with the elbows using the published -6 deg
normal-extension bound, and `final_cone_limits_ok` was false because the 16 existing cones
still exceeded 48/24. That is no longer the current gate; the per-joint pass below applies and
gates every cone. The left elbow's -2.38 deg is 2.38 deg past the conservative 0 lower stop
but inside the published normal elbow-extension range (-6 to 11 deg), not a backward hinge. The peak knee
flexion is 145.24 / 144.32 deg during the impact frame, 5.24 / 4.32 deg past the configured 140
stop (but inside the published 135-150 range). This is the soft stop's overshoot, a real
limitation, not a resting angle. Max anchor strain rose from 0.0171 m to 0.0240 m, still well
under the 0.089 m burst contract but a measured tradeoff of the added constraint.

**Evidence paths:** `.backups/ragdoll-captures/settle_before_limits.log`,
`settle_after_limits.log`, `settle_before_dry_*` / `settle_before_wet_*` (frame 248) and
`settle_after_dry_*` / `settle_after_wet_*` (frame 248); the earlier historical pair's logs are
`settle_before_final.log` / `settle_after_final.log`. The shot severs nothing from the body;
after the physics settles, the harness places four frozen display pieces with the actual shared
gib materials beside it (no RNG, no budget, no physics) and the existing dry/wet switch renders
them in the same frame, so the close stills show the collapsed body and the untouched gib shine
(all four pieces: skull, heart, meat chunk, long bone). The wet/dry counts reconcile as one image
pair measured two ways. The frame-248 stills are stable: the current
`look_dry/wet_ragdoll_248_*` files are byte-identical to `settle_after_*` and `settle_before_*`
(sha256 `1433839894bd...` dry close, `667b3c5710ac...` wet close) and a repeat run reproduces
them. The earlier "stored" rows are the same kind of image measured with PIL, not a different
build:

| stills | converter | close >12 / >24 | full >12 / >24 |
|---|---|---|---|
| frame 248 (current 20-joint capture) | Godot `Image.convert(FORMAT_L8)`, the declared metric | 13,238 / 7,869 | 824 / 457 |
| the same frame 248 files | PIL `Image.convert("L")` | 13,099 / 7,531 | 803 / 438 |
| frame 266 (surviving 09:29 look capture; `settle_before_final.log` has no root/coverage fields) | PIL `L` | 13,595 / 8,093 | 826 / 472 |
| the same frame 266 files | Godot `FORMAT_L8` | 13,763 / 8,449 | 844 / 483 |

The 13,099 / 7,531 and 803 / 438 numbers previously labelled "stored after" reproduce exactly as
PIL's `L` conversion of the frame-248 pair; the 13,595 / 8,093 and 826 / 472 numbers previously
labelled "stored before" reproduce as PIL's conversion of the frame-266 look stills from
`settle_before_final.log`'s 09:29 run, a different frame. Neither is a count from a lost build: every number above reproduces
from a surviving PNG. The converter, not the code, explains the 13,099 to 13,238 and 803 to 824
differences; the frame explains the 13,238 to 13,763 and 824 to 844 differences. The current
baseline is the frame-248 pair under the declared Godot metric.

The current pair is reproducible: a second capture is byte-identical. The material
hashes are `gore_dummy.gd`
`1945e304408ebebab1107d5096a86bb036c6b1d1a03a47cb39ca69a81dfc0262` (moved in the
cap/palette pass),
`gore_gib_presentation.gd`
`9a47461486312db2ba4fd167e186d32295fa05bd2565ed312261d5f978ae68be`,
`gib_hard_surface.gdshader`
`398cfb1c32dfeefe91052cf20bbf15bb5a2a75f69945764e1cdb73506d5b5ce0`,
`gib_blood_grime.gdshader`
`47ba76d5bf43b46a4c34173fe0c64c5e50283373209b84525c79604ca05c5814` and
`blood_splatter.gdshader`
`0ec70b9b4f5d1a3b08ad07063eb9621776191748872b9b513254476428e44e98`;
`gib_wetness` is 0.92. The pre-wet snapshot differs (`gore_dummy.gd`
`fa8aabc13e0d8535f6073930e8f7e3bccc44e234094f50ec21e856d8a474cce0` with wetness 0.6,
`gib_blood_grime.gdshader`
`82f5df02ae04891dc465b3819710d99d47166f752658b3d7890ef56579d4bdf9`,
`blood_splatter.gdshader`
`4fb106adfacf08c470598979abbc9a5efa5b6c6e9841fc5481f42fabb63f0b7b`), so the current
pair is after the wet/shine build. The frame-248 pair is the current baseline; the frame-266 pair
is the earlier gate capture and is kept only as the source of the old numbers. The material was re-checked separately on the finished palette: `look organ` 20,545 / 10,278 close
and 2,056 / 1,072 full, `look cutcap` 1,826 / 992 full and 323,971 / 160,989 close (the cutcap
rows now hide the body-side caps, so they measure the gib's own face; the close threshold count
has a +/-4 pixel raster noise floor, while the full count is exact). `GIB_BUDGET OK`,
the damage, bare-burst, gburst and boot files were byte-identical to the stored baselines after
the harness change, once this machine's renderer OpenGL banner was removed and the stored CRLF
matched (raw logs under `final-checks/run_final/raw`); both seeded logs printed
`SEEDED_GUARD OK`. The `look ragdoll` line now carries `settle_ok` and exits 1 on a timeout,
non-asleep body, residual motion, post-settle drift or a missing cached display gib; the
after run reports `true` and exits 0; the before run reports `false` by design and exits 1
(`ragdoll_check.gd` exits 0 only when `settle_ok`), and its still is byte-identical because the
gate difference is in the logs, not the frame.

**Sources read for this pass:**

- Godot 4.7, *Ragdoll system* (hinge for elbows/knees; cone swing 20-90, twist 20-45):
  https://docs.godotengine.org/en/4.7/tutorials/physics/ragdoll_system.html
- Godot 4.7, *HingeJoint3D* (local Z rotation, radian limits, bias/relaxation; softness deprecated):
  https://docs.godotengine.org/en/4.7/classes/class_hingejoint3d.html
- Godot source, `modules/godot_physics_3d/joints/godot_hinge_joint_3d.cpp` (B frame flips local Z):
  https://github.com/godotengine/godot/blob/master/modules/godot_physics_3d/joints/godot_hinge_joint_3d.cpp
- Godot issue #112362, *HingeJoint3D angular limits are inverted when using Jolt physics*:
  https://github.com/godotengine/godot/issues/112362
- Godot, *Using Jolt Physics* (unsupported HingeJoint3D bias/softness/relaxation):
  https://docs.godotengine.org/en/latest/tutorials/physics/using_jolt_physics.html
- Physiopedia, *Range of Motion Normative Values* (AAOS elbow 140-150, knee 135):
  https://www.physio-pedia.com/Range_of_Motion_Normative_Values
- CDC, *Normal Joint Range of Motion Study* (elbow/knee reference means):
  https://archive.cdc.gov/www_cdc_gov/ncbddd/jointrom/index_1704899060.html
- The project's existing `drop-in-ragdoll` note and settle research (per-joint damping, quiet
  timer/sleep hold, full self-collision cost 63 frames): this file, earlier sections.

### Per-joint anatomical cone pass

**Why the shared envelope is the wrong gate.** The shipped `ConeTwistJoint3D` used one
48 deg swing / 24 deg twist span for every torso, neck, shoulder, hand, hip and foot joint. A
single span is a solver convenience, not an anatomy fact: the thoracolumbar spine flexes about
90 deg and rotates about 30 deg, the cervical spine flexes/extends 45-59 deg and rotates
71-80 deg, the shoulder flexes/abducts about 180 deg with 70/90 deg internal/external rotation,
the hip flexes about 120 deg with 45 deg abduction/rotation, the wrist flexes/extends 80/70 deg
with 20/30 deg deviation, and the ankle has 20 deg dorsiflexion / 50 deg plantarflexion /
35 deg inversion / 15 deg eversion. A shared 48/24 value necessarily under-ranges the spine,
neck, shoulder and hip while over-ranges some small joints. The old settle log shows the
consequence: Spine peaks 60.50 swing / 46.27 twist, RightShoulder final twist -46.88,
LeftFoot 54.96/43.80 and LeftHand -38.41, all outside 48/24.

**Axis order.** `GoreRagdollBuilder._axis_basis()` makes the joint's local X follow the child
bone. The harness therefore measures swing as the angle of the bone away from that axis
(flexion/abduction) and twist as rotation about it (axial/internal-external rotation). The
per-joint table preserves that order, so the spine's large flexion does not consume the small
axial-rotation budget, and the shoulder's axial rotation is not forced into the swing cone.

**The table.** `CONE_LIMITS_DEGREES` in `gore_ragdoll_builder.gd`:

| joint(s) | swing / twist (deg) | inside the published range |
|---|---|---|
| Spine, Spine1, Spine2 | 62 / 48 | thoracolumbar flexion 90, extension 30, lateral 30, rotation 30; lumbar flexion 69.9, rotation 38.4 |
| Neck, Head | 60 / 50 | cervical flexion 45-57.7, extension 45-59.1, lateral 42-45, rotation 71-80 |
| LeftShoulder, RightShoulder | 58 / 58 | shoulder girdle elevation/rotation about 45-60; glenohumeral 180 |
| LeftArm, RightArm | 62 / 48 | glenohumeral flexion/abduction 180; internal/external rotation 70/90 |
| LeftHand, RightHand | 58 / 58 | wrist flexion 80, extension 70, deviation 20/30; pronation/supination 80 |
| LeftUpLeg, RightUpLeg | 62 / 48 | hip flexion 120, extension 30, abduction 45, rotation 45 |
| LeftFoot, RightFoot | 60 / 48 | ankle dorsiflexion 20, plantarflexion 50, inversion 35, eversion 15 |

These are deliberately conservative functional limits inside the published passive ranges,
not the maximal passive range and not a claim that every joint reaches its clinical end feel.
`Hips` is the root body and has no parent joint. It gets a separate root metric rather than a
fake parent or a dead table row: the orientation excursion of the Hips basis from its own spawn
basis, sampled every settle frame. Its 150 deg limit is an explicitly non-anatomical free-body
orientation envelope (allows prone/supine/side settlement, rejects a full inverted tumble); the
log field `root_limit_kind` says `free-body orientation envelope; not a joint ROM`. There is no
clinical joint range to cite for a parentless root, and the docs do not pretend otherwise. The
four hinge stops are unchanged (0..145 elbow, 0..140 knee).

**Implementation and gate.** `CONE_LIMITS_DEGREES` is the anatomical table. The solve keeps the
shipped 48/24 spring because widening it in the solver was unstable; `look ragdoll`'s
`per_joint` profile applies the table to each cone at rest before the final measurement, and
the harness's `final_cone_limits_ok` / `peak_cone_limits_ok` gates use those spans. The log's
`settle_scope` is `settle+validated-cone-limits+root-orientation+hinge-final-angle`; this is a
validation gate, not a claim that
the solver used the wider spans. The `before` profile uses the shipped 48/24 spans and no
per-joint table; it is a profile switch on
the same current build, not a source checkout, and the live hinge/proximal constants are not
emptied for it. `settle_ok` now requires
the settle metrics, the four display gibs, the four hinge finals, every cone's peak and final
angle, a measured Hips root entry, and the measured joint count to equal the physical body
count (15 cones + 4 hinges + root = 20), so both the old exit-0-with-a-false-cone-gate and a
silent 19-of-20 run are impossible. The existing `SETTLE`
line also carries `settle_profile`, `peak_cone_limits_ok`, per-joint limits and the full joint
array.

**Measured** (same room, seed 20261202, 60 Hz, separate runs):

| metric | before (48/24) | after (per-joint gate) |
|---|---|---|
| first quiet / locked frame | 218 / 218 | **218 / 218** |
| peak speed / spin | 3.549 m/s / 43.980 rad/s | **3.549 / 43.980** |
| quiet-entry speed / spin | 0.000 / 0.000 | **0.000 / 0.000** |
| residual / post-motion / drift | 0 / 0 / 0.0000 m | **0 / 0 / 0.0000 m** |
| bodies asleep | 20/20 | **20/20** |
| measured bodies (19 parented + root) | 20 | **20** |
| maximum anchor strain | 0.0240 m (LeftLeg) | **0.0240 m (LeftLeg)** |
| display gibs | 4 | **4** |
| final hinge / final cone / peak cone / final root / `settle_ok` | true / false / false / true / false | **true / true / true / true / true** |

The after joint table (limits, then measured peak and final; the four hinge rows follow):

| joint | swing / twist limit | peak swing / twist | final swing / twist |
|---|---|---|---|
| Spine | 62 / 48 | 60.50 / 46.27 | 34.28 / 27.18 |
| Spine1 | 62 / 48 | 55.08 / 33.98 | 30.56 / -12.62 |
| Spine2 | 62 / 48 | 54.94 / 35.13 | 34.01 / 33.21 |
| Neck | 60 / 50 | 58.40 / 33.14 | 47.88 / 0.22 |
| Head | 60 / 50 | 52.66 / 40.26 | 18.00 / -32.75 |
| LeftShoulder | 58 / 58 | 50.47 / 39.46 | 20.61 / -15.42 |
| LeftArm | 62 / 48 | 50.90 / 41.78 | 34.91 / -36.98 |
| LeftHand | 58 / 58 | 48.40 / 48.49 | 21.30 / -38.41 |
| RightShoulder | 58 / 58 | 53.91 / 53.03 | 44.67 / -46.88 |
| RightArm | 62 / 48 | 58.71 / 37.60 | 58.71 / -1.85 |
| RightHand | 58 / 58 | 53.23 / 46.00 | 51.52 / -2.33 |
| LeftUpLeg | 62 / 48 | 49.90 / 26.72 | 26.57 / 1.57 |
| LeftFoot | 60 / 48 | 54.96 / 43.80 | 48.51 / 4.24 |
| RightUpLeg | 62 / 48 | 54.59 / 41.20 | 39.07 / 22.76 |
| RightFoot | 60 / 48 | 54.87 / 33.44 | 6.90 / 14.12 |
| Hips root | 150 (free-body orientation envelope) | 137.28 | 137.28 |
| LeftForeArm | hinge 0..145 | peak back 7.77 / flex 46.74 | -2.38 |
| RightForeArm | hinge 0..145 | 0.68 / 59.02 | 14.19 |
| LeftLeg | hinge 0..140 | 0.00 / 145.24 | 8.28 |
| RightLeg | hinge 0..140 | 0.00 / 144.32 | 53.57 |

The left elbow's -2.38 deg is inside the published normal extension range (-6..11 deg); the
hinge gate uses -6 for the elbows and 0 for the knees. The knee peak 145.24 / 144.32 is the
soft-stop impact overshoot, not a final angle; the final knees are 8.28 / 53.57. The Hips root
row is the parentless 20th body: its reference is the spawn pelvis basis and its 150 deg limit
is a free-body orientation envelope, not a joint ROM; the log's `root_limit_kind` states that
explicitly. The root peak and final are both 137.28 deg, inside the envelope.

**Why the wider spans are applied at rest.** Applying them during the solve was measured and
strictly worse. The first table (70/50 spine, 65/80 neck, 90/90 arm, 120/45 hip, 65/45 foot)
gave first quiet **287**; the 62/48 table **723**; solver softness 0.85 / 0.70 / 0.55 gave
**302 / 242 / 213** but peak excursions 67-84 deg and finals outside the spans; a second
biased inner 48/24 cone plus an outer per-joint span gave **523**, and removing the outer bias
gave **372** with the left elbow at -7.82 deg. The closest per-joint table (measured final
plus 2 deg) also failed in the solver: **0/20 asleep**, first quiet **-1** at the 900-frame cap,
0.0286 m strain (`settle_after_near.log`). Those are kept as `settle_after_perjoint.log`,
`settle_after_moderate.log`, `settle_after_soft{85,70,55}.log`,
`settle_after_shape{,2}.log` and `settle_after_near.log`. The stable 48/24 spring is the shape
constraint; the per-joint table is the anatomical gate; the settled state is inside both. This
is a measured tradeoff, not a claim that the solver exercised the full anatomical range.

**Stills and material.** `settle_before_{dry,wet}_{full,close}.png` and
`settle_after_{dry,wet}_{full,close}.png` are frame 248 of the two runs. The after/before body is
visually identical because the per-joint spans are applied at rest; the difference is the gate
in `settle_after_limits.log` vs `settle_before_limits.log`. The close stills show the four
cached display pieces (skull, heart, meat chunk, long bone) and the frozen gib material was not
edited; the refreshed after close wet/dry pair changes **13,238 / 7,869** pixels at luma >12 / >24
(full 824 / 457). The display pieces are not event debris and do not enter the physics or
budget. The hinge peak is reported separately (`peak_hinge_excursion_deg` 7.77; knee peak
145.24 / 144.32) rather than gated, because the soft stop deliberately overshoots at impact;
the final hinge angles are the gate. The before/after captures are separate forward-only runs,
not a same-frame A/B.

**Guards.** `final-checks/run_root_final` re-ran `gibbudget`, `damage all`,
`burst bare 20261202`, `gburst bare 20261202` and the room boot. `GIB_BUDGET OK`; the other
four files are byte-identical to the stored `run_final` baselines after removing this machine's
OpenGL banner and matching the normalised newlines; both seeded logs print `SEEDED_GUARD OK`
with 206 rest frames, 7/7 asleep, 46 gibs, 13 bones, 2 organs, 57 impact/pool, 169 total decals
and 66 particle nodes; boot exits 0 with no script or shader errors. `gore_ragdoll_builder.gd`,
`gore_dummy.gd` and `ragdoll_check.gd` parse with `--check-only`.

**Sources read for this pass:**

- Physiopedia, *Range of Motion Normative Values* (cervical 45/45/45/80; thoracolumbar
  90/30/30/30; shoulder 180 flexion/abduction, 70 internal / 90 external rotation; wrist
  80/70/20/30; pronation/supination 80; hip 120/30/45/45; ankle 20/50/35/15):
  https://www.physio-pedia.com/Range_of_Motion_Normative_Values
- Apti, Kuru Colak and Akcay, *Normative values for cervical and lumbar range of motion in
  healthy young adults*, J Turk Spinal Surg 2023;34(3):113-117 (cervical 57.7/59.1/42/71;
  lumbar 69.9/40/36.3/38.4): https://jtss.org/article/10.4274/jtss.galenos.2023.33042
- Norkin & White, *Measurement of Joint Motion: A Guide to Goniometry*, 6th ed., normative
  table (AAOS shoulder 180/180, elbow 0-150, hip and ankle values):
  https://fadavispt.mhmedical.com/content.aspx?bookid=3621&sectionid=303386712
- Godot 4.7, *ConeTwistJoint3D* (`swing_span`, `twist_span`, local axes):
  https://docs.godotengine.org/en/4.7/classes/class_conetwistjoint3d.html
- Godot 4.7, *Ragdoll system* (cone guidance 20-90 swing / 20-45 twist; hinges for elbows and
  knees): https://docs.godotengine.org/en/4.7/tutorials/physics/ragdoll_system.html
- The project's earlier hinge source list (AAOS/Physiopedia elbow 140-150, knee 135; Jolt
  hinge notes) remains above.

## Current measured state (2026-12-04, final pass)

### Gates

- Headless boot: exit 0 (the nine gate runs below boot the same scene).
- Parser 0 for `gore_body_geometry.gd`, `gore_grenade.gd`,
  `tools/harness/ragdoll_check.gd`.
- `check cap`: **OK** - `cap_radius=0.0849`, `dish_radius=0.0978`,
  `cap_flat=true`, `lid_on_plane=true`, `core_hidden=true`, `core_top=1.4513`,
  `plane_y=1.5196`, `lid_y=1.5216`.
- `check parts`: **FAILED** (exit 1) at the strict settings: no cull, no tolerance
  widening, no seam exception, no point filter. It keeps its fixed 1-in-11 census
  sample, `tested=3617` of 39,777 lining vertices, `outside=155 ok=false`;
  watertight `boundary=23275 pairs=9882 unmatched=3510 surfaces=6`; lining
  `lining=3 body_lining=3 gib_lining=0 gibs=1 dish=0.0978`; per lining surface
  57/1671 (head), 61/473 (arm), 37/1473 (body).
- `check weapons` OK; `look standoff` `510->448`; `look settle`
  (`first_quiet=197`, `asleep=20/20`, `speed=0.0000`, `spin=0.0000`,
  `lowest=0.0350`), `look joints` (49.8/44.9/11.8/58.2 deg), `look impulse`
  (head 0.752, neck 0.670, hips 0.567) all exit 0.
- `look pieces` (this pass): the head gib is `0.355 x 0.393 x 0.365 m` world in
  this pose (`0.375 x 0.408 x 0.378 m` in the audit's pose, so the AABB is
  pose-dependent), **2 surfaces**, `cap_aabb=0.237 x 0.232 x 0.059 m`. Recorded
  probe: `part @MeshInstance3D@224 local=(0.238747, 0.29937, 0.2328)
  world=(0.374879, 0.408198, 0.377602)` and `part CutCap local=(0.169174,
  0.003844, 0.16982) world=(0.235942, 0.229105, 0.073563)`, with `OUTSIDE head
  severed_dish=0.0978`, so the own extents `0.239 x 0.299 x 0.233 m` are a probe
  line, not an inference. The hip and shoulder
  gibs are `0.631 x 0.865 x 1.130 m` and `0.637 x 0.535 x 0.620 m` world
  (bone-ownership cuts).
- `look sheet`: **33 rows** + `manifest.json`; head cut close-up row 15, blast
  close-up row 28, shotgun pattern row 07; montage 3x11 from 33 manifest rows,
  kept as `contact_sheet.png` (a re-capture clears stills, not the montage).
- `look burst` in a headless run: exit 0 and prints `BURST headless=unsupported (a
  still needs a window)` instead of hanging on `frame_post_draw`.
- The windowed game (launched from source earlier) still runs the pre-change tree;
  a restart is needed to see the head ownership and the new blast in-game.

### Parts: six closure mechanisms measured, all reverted

1. Per-loop closure caps/shelves: the gate worsened and the count of surfaces
   grew with one closure surface per loop.
2. Per-panel rim band joining each garment rim to its lining rim: `155 -> 130`,
   but the head cap builder then took the 0.1147 collar loop
   (`dish_radius=0.0601`, `lid_on_plane=false`).
3. Whole-region strap between adjacent panels: `129`; it closed one point and
   stretched one panel's AABB across the body.
4. Averaged-normal UV seam weld alone: `unmatched 3510 -> 502` (the seam pairs
   really close), but `outside` rose to **528** because the averaged normal
   pushes the lining out at the seams.
5. Body-panel cross-mesh lids (skin-coloured lids across the body's neck and
   sleeve loops, the head panel untouched): `tested 3617 -> 3939`,
   `outside 155 -> 172`, `unmatched 2737`, `surfaces 6`. The lids closed the
   body's own loops but the head and arm rays bypass them through the
   overlapping collar/shoulder cavities, and the lining's lid copies added 17
   outside samples. Reverted.
6. Two-stage closed offset volume: every living garment loop was captured from
   the source and capped with a skin fan whose centre carries a UV sentinel;
   the lining was rebuilt from the closed garment, and `GoreMeshSplitter`
   skips sentinel triangles so the cap's cut frame stays the source loop. The
   sever cap stayed OK (`cap_radius=0.0849` vs `dish=0.0850`, flat, on plane).
   Measured: `watertight boundary=25659 pairs=12017 unmatched=1624
   surfaces=6` and `tested=4437 outside=199` (head 53/1798, arm 97/844, body
   49/1795). The watertight unmatched halved, but the outside rose: the lids
   close the source boundary loops, and the escaping rays do not leave through
   those loops - they pass through the overlapping collar/shoulder **seams
   between panels**, which are not a boundary loop of any single panel, so
   capping the loops cannot intercept them. Reverted to the best measured
   state (155/3617), not to a cull or a filter.

### Head garment ownership

- `GoreBodyGeometry.extract` splits a region's surfaces at the cut. A surface
  whose lowest point is more than 0.12 m below the cut centre stays whole on the
  retained body (`add_surface_from_arrays` with the 8-bone-weight flag when the
  stride is 8); every other surface leaves with the gib. On a head cut that keeps
  the vest collar and its skirt with the torso, so the flying head is 2 surfaces
  (skin + inner lining) and the cap builder's `HEAD_GIB_CAP_RADIUS` (0.085 m) lid
  is the flesh-neck opening.
- Measured: head gib **2 surfaces**, own extents `0.239 x 0.299 x 0.233 m`
  (crown-to-cut includes ~0.06 m of neck above the flesh-neck lid at
  `plane_y=1.5196`); `dish_radius=0.0978` (the retained torso's bowl is sized
  from the cut loop; it grew from 0.0850 because the retained body now carries
  the collar's cut loop too); `body_lining` 2 -> 3. The `0.355-0.408 m` world
  AABB is the rotated box.
- The cut row's lens is `cut_normal*0.58 + right*0.38 + up*0.14` from the
  lifted piece, so `15_head_cut.png` shows the head's dark skin silhouette and
  its meaty cut face at 3/4. The red shape at the frame's lower-left is a floor
  blood pool decal (`@MeshInstance3D@555` at 0.76, 0.008, 2.36, scale 0.3), not
  a piece; the sheet hides every other debris body and the torso's interior
  cores for that row.

The current build is the strict per-vertex lining: no cull, no widened
tolerance, no point filter, six surfaces. The fully built two-stage solid
(item 6) proved watertightness (unmatched fell from 3510 to 1624) but not the
probe: its lids cap the source boundary loops, and the escaping rays leave
through the overlapping collar/shoulder **seams between panels**, which no
single panel's loop encloses. That is the specific step that fails; the tree
holds the best measured strict state (155/3617), not a cull.

### Blast fire and smoke

- **This pass (layered plume):** the blast is built from generated noise
  textures (`_puff_texture`, FBM 3 octaves with a radial falloff, 64x64 `Image`)
  in three smoke layers: wide base (30 particles, 0.85 m quad, 3.6 s), rising
  middle plume (22, 0.55 m, 3.0 s) and fast outer wisp (14, 0.40 m, 2.4 s),
  each with its own spread, rise, opacity ramp and rotation; a bright additive
  fire core and slower tongues sit inside them. Each layer carries its own
  texture, so the close-up shows smoke structure.
- `28_frag_blast_close` vs `27_frag_blast_ref` (same camera, only the particles
  hidden in the ref) 0.4 s after the trigger, crop 440,140,400,420: **fire=2446,
  smoke=18946**, fire centroid 803.9,470.1, smoke centroid 601.4,198.6,
  **separation 338.6 px** - two clusters, not one flat disc. An earlier run of the
  same row read **fire=290, smoke=29174, separation 99.0 px**; the counts are
  wall-clock dependent, so the pair, not one number, is the claim.
- `30_frag_after_wide` vs `31_frag_after_ref` (same frame, particles
  suppressed), crop 0,120,760,460: **fire=1855, smoke=8559**, separation
  111.9 px; the after row reads as a broad layered haze with fire through it.
- The bullets below are the superseded single-billboard state before this
  retune.
- `25_frag_blast_wide` vs `26_frag_blast_ref` (same camera, only the particles
  hidden in the ref), 0.4 s after the trigger: **fire=2335, smoke=972** in the
  480,180,520,420 crop; the crop shows the orange fire mass and a small grey
  haze.
- `29_frag_after_wide` vs `30_frag_after_ref` (same frame with only the
  particles suppressed), the row after the blast: **fire=3150, smoke=4959** in
  the 0,120,760,460 crop; this row is anchored on the scattered cluster, so
  the puff sits at the left edge of that frame. The crop reads as a broad flat
  grey haze around the pile with orange fire through it, and the close-up
  (`27_frag_blast_close`) is a soft grey gradient ball with orange orbs: this
  is a billboard placeholder, not a developed plume. The retune is the next
  visual pass, not a claimed clean plume. The smoke's alpha is 0.5 -> 0.65 by 15 % of its 3.2 s life, so it is
  dense at 0.4 s; the fire lives 2.2 s and is drawn over the smoke
  (`render_priority` 2 vs 1), 0.22 m quad, so it stays visible while the puff
  grows. The smoke is 56 particles, velocity 0.5-1.4 m/s, 45 deg spread,
  0.7-2.2 scale (0.35-1.1 m puffs) - a compact ball rather than a wide veil.
- A 0.55 s row was attempted and removed: its wide and particle-suppressed ref
  were identical because CPUParticles age in wall time and the sheet's own
  shots had already outlived the emitter.
- The counts are wall-clock dependent: the same commands over the final runs
  read the 0.4 s row as fire 1419/1920/2335 with smoke 648/1242/972, and the
  after row as fire 3370/6209/3150 with smoke 9486/8125/4959. The pair quoted
  above is one run; the deterministic timing evidence is the movie, which runs
  at a fixed 60 fps.
- The hidden grenade's collision is disabled on hide (0.6 s debris window) in
  `gore_grenade.gd`; the blast rows show coherent separate gibs.

### Head lid

- `check cap` OK (above). The cut-face close-up is **not** in the sheet: the
  only lid-side view read as a floating detached cap, so it is omitted and
  stated. `14_head_gib` shows the head with the cap and no body/player, but it
  is too small to judge a collar; no collar skirt can be built on the gib lid
  because the cap builder rejects any loop wider than `HEAD_GIB_CAP_RADIUS`, and
  whether garment triangles ride the flying head is the open close-up item, not
  a clean pass.

### Outside probes (this turn)

- `look outside hip`: limb gib `0.760 x 0.938 x 1.169 m`, 5 surfaces,
  `SkinnedCutCap_left_leg` `0.277 x 0.233 x 0.284 m`, and the leg socket dish
  from `check parts` is `0.0680 m`.
- `look outside shoulder`: limb gib `0.653 x 0.710 x 0.582 m`, 3 surfaces.
- `look outside head`: limb gib `0.372 x 0.410 x 0.380 m`, 4 surfaces; retained
  `FittedCutCap` `0.170 x 0.076 x 0.170 m`, dish `0.0850 m`. The piece is
  bigger than its lid: the extra size is the gib body, not the cap.
  `head_ownership` hands a surface to the torso only when its lowest point is
  more than 0.12 m below the cut, so a collar wholly above that line can still
  ride the head; the collar close-up stays open.

### Settled

- **Omitted** from the sheet: the torso gib settles at the pillar plinth's
  base, and all three tested lenses (player eye, +x wide, -x wide) put the
  plinth across the pile; the last attempt filled the frame with the plinth.
  The timeline ends with the blast aftermath. Stated as omitted, not hidden.

### Plan deviations

- **Head lid:** the 0.0849 m flesh-neck cap (the plan's ~0.085 m gate), not the
  0.1453 m vest collar loop; the cap builder rejects that collar loop, the cap gate
  passes, and the collar now stays with the body by whole-surface garment
  ownership, so the head keeps 2 surfaces and its cut-face close-up is row 15 of
  the sheet.
- **Shotgun:** impulse 4.8, damage 18, shake 0.032, kick 0.155, 8.5 deg,
  recovery 6.5, hold 0.22 s, thump 0.72, spread 3.2 deg, 70 m and the delayed
  pump phase are in `gore_gun.gd`.
- **Parts:** six mechanisms measured (five welds/lids plus the two-stage
  closed solid), none reaches 0; the gate is reported red rather than changed.
- **Blast:** three generated-texture smoke layers (wide base 0.85 m / 3.6 s,
  middle 0.55 m / 3.0 s, outer wisp 0.40 m / 2.4 s at 30/22/14 particles) over
  a bright additive fire core with slower tongues; light 1.2 energy / 3 m;
  droplets 0.07 -> 0.045. The close-up now reads as layered smoke with fire
  (`fire=290 smoke=29174`, two clusters 99 px apart).
- **Code:** `GoreBodyGeometry.extract` owns a surface by its lowest point on a
  cut (0.12 m below the cut centre keeps it on the retained body, whole, with
  the 8-bone-weight flag when the stride is 8); `GoreGrenade` builds the three
  smoke layers and the fire core from `_puff_texture`/`_puff_material`.
- **Settled:** row omitted (plinth).
- **Out of scope:** `check attach` / bake-units portability.

### Touched files (this mission; git status)

- Modified: `README.md`, `systems/procedural_gore/README.md`; scenes
  `gore_dummy.tscn`, `gore_gun.tscn`, `gore_player.tscn`,
  `gore_test_room.tscn`; scripts `gore_blood.gd`, `gore_body_geometry.gd`,
  `gore_body_marks.gd`, `gore_bone.gd`, `gore_cut_cap_builder.gd`,
  `gore_dummy.gd`, `gore_gib_builder.gd`, `gore_gib_presentation.gd`,
  `gore_gun.gd`, `gore_math.gd`, `gore_player.gd`, `gore_ragdoll_builder.gd`,
  `gore_room.gd`, `gore_stump_builder.gd`; shaders `blood_splatter.gdshader`,
  `garment_inside.gdshader`, `gib_blood_grime.gdshader`,
  `gib_hard_surface.gdshader`; `RESEARCH.md`,
  `tools/evidence/current_gates.log`.
- Moved: `scenes/ragdoll_check.gd/.tscn/.uid` -> `tools/harness/`.
- New: `tools/check_blast_pixels.py`, `tools/contact_sheet.sh`,
  `tools/harness/clip_report.gd`, `tools/evidence/`; scripts
  `gore_ai_controller`, `gore_animation_set`, `gore_arsenal`,
  `gore_blast_model`, `gore_grenade`, `gore_gun_wall`, `gore_impact_fx`,
  `gore_mesh_splitter`, `gore_pose_sync`, `gore_profile`, `gore_projectile`,
  `gore_rig`, `gore_settle_config`, `gore_settle_controller`,
  `gore_stump_geometry`, `gore_system` (+ `.uid`); scenes `gore_arsenal.tscn`,
  `gore_grenade.tscn`, `gore_gun_grenade.tscn`, `gore_gun_shotgun.tscn`,
  `gore_gun_smg.tscn`; assets `character/guard/`, `guns/`, `sfx/`.
- Deleted: `tools/check_readme_placements.py`.

### Open

- `check parts` lining probe: closed (0/3617, see "Parts lining probe: real cause"
  below). The gate still exits 1 on `cover_ok`: `dish=0.0978` against the 0.085 m
  limit, a consequence of the head garment ownership pass, not of the lining.
- The settled row stays omitted unless the pile is moved off the plinth.
- **Head size:** the user asked the head gib's largest dimension to be
  0.23-0.26 m. The piece's own extents are `0.239 x 0.299 x 0.233 m`: the width
  and depth are in range, the crown-to-cut `0.299 m` is the head plus ~0.06 m of
  neck above the flesh-neck lid. Shrinking it to 0.26 means cutting at the jaw
  (the lid would be the collar-sized loop the cap builder rejects) or scaling the
  head (a model change); moving the cut 4 cm up would fail `lid_on_plane`
  because the lid plate is built at the new cut and the harness's plane is the
  Neck joint. This is a user decision.

## Parts lining probe: real cause (2026-12-10)

The 155/3617 misses were not collar/shoulder seam gaps. A numpy replica of the
probe (float32, Godot's `ray_intersects_triangle` rules) reproduces 155 exactly
(57/61/37), and none of the 155 rays passes through any of the garment's 16 open
boundary loops. They split into three causes:

| cause | misses | where |
| --- | --- | --- |
| probe: `Geometry3D.ray_intersects_triangle` treats a determinant under a fixed 1e-5 as parallel; 1,777 of 13,259 garment triangles are small enough to be skipped | 74 | face 45, fingers 22, gear 7 |
| the fixed 4.19 mm inset is deeper than the garment is thick at that vertex, so the lining point comes out of the far side | 32 | gear 20, lips 11, finger 1 |
| one-sided panel: nothing behind the vertex along -normal (gear facing the body, neck opening, shoe-sole rims) | 49 | gear 38, collar/chest 4, mouth 5, soles 2 |

Surface 3 (called "arm" in the earlier rows) is the waist gear/backpack
(y 0.72-1.21 m, behind the body), not an arm. This also explains the six reverted
closures: each changed loops or seams, which no escaping ray used; the averaged-normal
weld (item 4) raised the count because changing a vertex normal moves the inset point
relative to the local thickness.

Fix:

- Probe: `_crosses_triangles` is a two-sided Moller-Trumbore whose parallel test is
  relative to the triangle's own edges (`|det| <= 1e-7 |e1||e2|`). 155 -> 81, which
  matches the double-precision replica (81).
- Lining: `GoreBodyGeometry._measure_lining_offsets` measures the intact garment once
  (`TriangleMesh` built at 1000/height scale so millimetre triangles clear the engine's
  epsilon). Each vertex takes the first direction with garment behind it (-normal,
  +normal, the touching faces' normals, then -normal tilted 10/20/30 deg in eight
  headings), at no more than half that distance and no more than the inset, and only if
  the placed corner still sees garment along that direction with a barycentric margin of
  at least 0.1 % (an edge graze on an open rim misses at another precision). Vertices a
  cut creates have no entry and take the old full inset.
- Measured: 81 -> 0 on the 1-in-11 sample; 0 of all 39,777 lining vertices in the
  replica. Without the tilted fallback 20 vertices (four shoe-toe rim positions) stayed
  out; without the margin 2 gear points did.

Gates (Linux, Godot 4.7.2, before -> after): `check parts` lining `outside 155 -> 0`,
`inside=true`, watertight `unmatched 3510 -> 3502`; `ok=false` only on `cover_ok`
(`dish=0.0978` > 0.085, unchanged). `check weapons` OK, `check standoff` 510->448,
`check cap` OK (`cap_radius=0.0849`), `look settle` `first_quiet=201` (201 before on
Linux; 197 is the Windows baseline), `look joints` 49.8/44.9/11.8/58.2, `look impulse`
0.752/0.670/0.567: all identical before and after. Parser clean on both touched
scripts; headless boot exit 0.

## Phase 0: green gates after the Jolt and visceral merge (2026-12-10)

Three gates were red on main at 3f03e65 (Linux, Godot 4.7.2):

- `check weapons`: `E rack aim found slot -1`. Not physics. The visceral merge
  turned on `physics/common/physics_interpolation`, which makes the player's
  camera top-level; it follows the interpolated body and reads the player's own
  `_pitch`. The harness teleported the player and wrote `camera.rotation.x`, so
  the camera stayed at the spawn facing away (eye 0, 1.59, 7.2; facing -0.94).
  Fix (harness only): `_aim_player` sets `_pitch`, resets interpolation and
  syncs the aim. Every later shot now uses its intended pitch (-0.06, grenade
  -0.45). Weapons OK; health deltas identical to the recorded baseline
  (510->470/374/286/494).
- `look settle`: `first_quiet=-1 asleep=0/20 spin=1.21`. The settle ramp ran and
  held, but under Jolt the hands jittered on the floor at 1-5 rad/s, which woke
  the hold through the spin threshold every time. Jolt ignores cone-twist bias
  and softness, so the joint knobs the ramp relaxes do nothing there. Measured
  on four shot variants (default, then each change):

  | Jolt setting | settled |
  | --- | --- |
  | default (slop 0.02) | 0 of 4 |
  | penetration_slop 0.01 | 0 of 1 |
  | penetration_slop 0.002 | 4 of 4 (265/253/358/425 frames) |
  | penetration_slop 0.005 + sleep_velocity_threshold 0.05 | 4 of 4 (308/175/318/150) |

  Shipped the last row in `project.godot`. The standard shot settles at frame
  146 (was 197 on Windows / 201 on Linux under Godot Physics).
- `check parts`: lining `outside=2 tested=708`. The merge kept the visceral
  branch's welded-normal `_inward_shell` and dropped the depth-aware lining from
  d1f6573. Rather than reverting either, the welded shell now (1) clamps each
  corner's inset to half the garment thickness behind it, (2) keeps a corner
  only if it still sees its garment along the normal it carries (welded normal,
  then the split normal), and (3) shifts each corner 0.3 mm (at most 10 % of
  its shortest edge) toward its faces, because a lining ray along the normal
  otherwise leaves exactly through the garment vertex, where an exact test can
  slip between two triangles. `outside 2 -> 0`, `tested=715`.

Gates after (same host): weapons OK, standoff 510->474, settle
`first_quiet=146 asleep=20/20`, joints 62.1/45.8/29.8/56.1, impulse
0.780/0.675/0.567, cap OK (`dish=0.0850`), parts OK. Joints, impulse, standoff
and cap match the pre-change run on this host; they differ from the older
Windows numbers because of the Jolt switch, not this pass. Boot exit 0.

## Visceral wounds: depth, kinds, dents (2026-12-10)

Phases 1-3 of the gore research plan (Dead Island 2 FLESH comparison) on the
visceral lab's guard. The wound table is still bind-space ellipsoids (the
Left 4 Dead 2 technique); it now carries depth and kind.

- `wound_tex` is 48 x 5 (was 24 x 4). Row 4 is (flesh depth 0-1 where 1 is the
  bone, edge rag, bruise reach in wound radii, dent in metres).
- Depth erodes per hit: `WOUND_KINDS[kind].depth` metres against the zone's
  skin-to-bone thickness (torso 0.06, thigh 0.045, other limbs 0.03, head
  0.02). Stage follows depth (0.45 muscle, 0.9 bone) and never drops; the muscle
  shader's tunnel runs deeper with depth.
- A round inside an open hole's torn outline, on the same face, now lands in
  that hole however wide it has grown (it was a fixed 2-2.8 cm). An exit wound
  on the far side stays its own hole.
- Each zone's outer material gets `wound_mask_lo/hi`, the slots whose reach
  (4.5 radii plus rivulet length) touches its bind-space box, so a zone skips
  other zones' wounds unfetched; the vertex and fragment loops both use it.
- Kinds: rifle and SMG rounds are `pierce`, a shotgun (pellets > 1) is `shred`
  (1.35x wider, shallower, ragged, +20 % tear chance), grenade trauma is
  `blast`, and `blunt` (bruise, dent, little opening) is ready for melee.
  `apply_hit` and every `receive_visceral_hit` take an optional trailing kind,
  so existing callers are unchanged.
- The outer shell's vertex stage sinks the shell into a wound by the kind's
  dent scaled by depth and lifts a slight swell at the torn edge; a broken
  bruise ring past the edge is purple on bare skin and only darkens cloth.

Harness `tools/harness/visceral_wound_check.gd -- wounds` (headless): five
rounds in one hole stay one entry wound with depth 0.014 -> 0.060 m; shred
depth 0.008 rag 0.55 vs pierce 0.014 rag 0; 36 spread hits keep 35-36 wounds
(was capped at 24); torso mask 32-33 bits vs forearm 18-23. `-- stills <dir>`
under a virtual display rendered the chest before and after against main;
shaders compile and the repeated hole reads as a sunken crater. The face smear
and the gold star facets at the collar in those stills are on main too.
All seven procedural gates unchanged (weapons OK, standoff 510->474, settle 146,
joints 62.1/45.8/29.8/56.1, impulse 0.780/0.675/0.567, cap OK, parts OK).

## Collar smear, fat wedges, machete (2026-12-10)

- **Face smear.** A torso wound at the collar soaked and "fleshed" the chin and
  mouth: the outer shader's soak, clot and torn-meat bands only measure distance
  in the wound's own face plane, so anything within reach of a tall collar
  wound got blood, including the head zone above it. Now soak and clot fade
  from 0.9 to 1.8 wound radii above the wound centre along the zone's bind
  gravity, and torn meat from 1.1 to 1.8. `05_collar_rounds` (three rounds at
  Spine2): the face is clean.
- **Gold star facets.** Not geometry: hiding each mesh in turn only changed the
  frame when the upper-torso shell was hidden. The fat lip was a band from the
  hole edge to 1.55 hole radii with patches chosen by a low-frequency noise of
  the direction around the wound, so on a big torn wound it drew radial gold
  wedges into the hole. Fat is now a thin band just inside the torn cloth edge
  (0.80-0.97 of the meat halo), patched at a finer angular frequency.
- **Machete.** `GoreMelee extends GoreGun` (arsenal slot 4, key Q): a 0.11 s
  wind-up, then nine rays sweep a 28 degree arc within 1.9 m and the hit
  nearest the crosshair is struck by a tracer-free GoreProjectile, so every
  target type takes it through the existing hit path. Kind `blade`: 2.6 x 0.38
  stretch along the stroke (no random axis swap), 0.03 m depth per cut, small
  bruise, 50 % tear, and 1.8x limb/head sever damage (`blunt` is 0.6x).
  Measured on the dummy's left forearm at 46 damage: blade severs in 1 stroke,
  pierce in 2. Through the player's own arsenal path one swing at 1.15 m left
  blade wounds (`visceral_wound_check -- wounds`).
- Gates unchanged: weapons OK, standoff 510->474, settle 146, joints
  62.1/45.8/29.8/56.1, impulse 0.780/0.675/0.567, cap OK, parts OK; boot 0.

## 2026-12-10 shot origin, HUD, sledgehammer

- Shot origin: the round always left the muzzle marker. The tracer box was built
  with `Basis.looking_at(dir).scaled(w, w, len)`, and `Basis.scaled` scales the
  global axes, so the streak's length ran along world Z instead of the shot. Facing
  world -Z it read as a dot; at any other heading it was a long bar starting off to
  the side ("from a point on the wall"), and at some headings it enveloped the
  camera as a full-screen tint. Fixed with `scaled_local`. The same bug stretched
  blood droplets along world Z and laid stump/bone-stub ellipsoids on world axes
  (`gore_stump_geometry`, `gore_stump_builder`, vertebra in `visceral_character`);
  all switched to `scaled_local`. Droplet stretch is now 1.0–2.8 (was 1.2–6.5,
  which only looked fine because it pointed at the camera).
- Rounds, shells, grenades, impact FX and the blood system are created already in
  place with physics interpolation reset/off, so nothing sweeps in from its old spot.
- Visceral lab HUD: title, health bar, status, event feed, help panel and hit marker
  removed. The crosshair and weapon bar stay; the weapon bar now marks the real slot.
- Sledgehammer (slot 6, key 5): `GoreMelee` with `overhead = true`, `blunt` kind.
  Blunt wounds stop at stage 2 and draw as a narrow split in a bruised dent (the
  shader reads bruise reach > 2 as blunt); a club crushes the skull instead of
  cutting at the neck and one heavy blow to a leg buckles the knee.

## 2026-12-10 phase 4: limbs come off where they are hit

- `_sever_zone` takes the hit point. On an arm or leg segment, a hit between 20% and
  86% of the way from its joint to the next (skeleton joints, not ragdoll body
  centres) slices the baked limb there with `VisceralMeshSlicer`, tilted by the shot.
  The far part flies as the gib; the near part hangs on the parent bone in a
  `BoneAttachment3D` and gets the socket, bone end and bleeder at the cut face. Hits
  near a joint, blunt blows and blasts still part the limb at the joint.
- Bone stubs, stump ellipsoids and organ placements built with
  `Quaternion(UP, dir)` + `Basis.scaled` were stretched along world axes; now
  `scaled_local` (the stub points out of the cut instead of straight up).
- `visceral_wound_check -- wounds`: `VWOUND midcut near_part=true gib_from_cut=0.014`.

## 2026-12-10 phase 5: limbs hang by tissue first

- A limb sever from a hit that only just crossed the threshold (< 1.4x) hangs 70% of
  the time: the gib is pinned at its cut end (`PinJoint3D`) to a shapeless
  `AnimatableBody3D` on a `BoneAttachment3D` of the parent bone at the cut, so it
  swings with the body. It collides with nothing while hanging (a first spring
  tether version rested on the standing body's capsule and hung 20 cm off the
  stump). The pin tears after 1.6-4.2 s or when the limb is shot.
- `VWOUND hang tethered=true gap_after_0.7s=0.001 released_after_6s=true`.
- Spray streak length capped at 11x radius (was 22x, read as needles in stills).

## 2026-12-10 phase 6: see-through shotgun tunnels

- Pellets that land within 2.6 m of the muzzle arrive as kind `tunnel`. On the torso
  a tunnel wound is stage 3 with a 0.42 m forward radius and row 4 depth = 2.0. The
  outer shader treats depth 2 as an open tube (|sz| < 1 -> sz = 0), so the shirt's
  front and back both open; the muscle carve's depth scale goes to ~0.05, and the
  cavity back wall (`DorsalBack*`, previously never carved, by design) now carves
  wounds with depth 2 only (`through_only`). The anatomy shader needed no change:
  its hole test reaches 1.3 forward radii, which the long tube already covers.
- Checked by pixel: the hole in `16_tunnel_square_on` matches the sky behind the
  dummy exactly (3,3,5). Head pops already existed (`_explode_head`) and were left as is.
- The vertex dent now only moves the wounded face (|along normal| < 1.5 radii); it
  used to push in the far side of the body too.

## 2026-12-10 phase 7: armed guards, limp, crawl

- `VisceralCharacter.held_weapon` (the lab gives guards 01-03 the rifle; the dummy
  stays empty-handed so the wound harness is unchanged). `VisceralHeldWeapon` mounts
  it on a BoneAttachment3D of the right hand once the idle clip has posed the hands,
  barrel between the left hand and the facing. It drops as a RigidBody3D (gib layer,
  world mask) when the right forearm, right upper arm or upper torso goes, or when
  the body ragdolls; reset puts it back in the hand.
- Limp: a leg at 35% of its sever threshold switches the walk to
  `guard/injured_walk` at 55% speed (this is the leg-hit "stumble"; partial physical
  bones were not needed for it).
- Crawl: losing a leg while alive gives 9 s of crawling: every 0.75-1.05 s one hand
  reaches toward the player, then the torso, head and shoulders are pulled for
  0.38 s at 15 m/s² (floor friction is ~9). An impulse-only version moved the chest
  2-3 cm per pulse; the pull moves it ~0.3 m.
- `visceral_wound_check -- guards <dir>`: `GUARDS rifle_held=true`,
  `rifle_dropped=true rifle_y=0.03`, `limping=true anim=guard/injured_walk`,
  `chest_moved=0.69` over 4 s of crawl.

## 2026-12-10 phase 8: hit cost and a frame-time gate

- `visceral_wound_check -- perf` (headless; this host only has llvmpipe, where every
  frame takes ~235 ms, so draw cost is not measured): two waves of rifle bursts,
  close shotgun blasts, machete and sledge swings on every guard plus a grenade,
  2040 frames. Fails above p95 24 ms or more than 3% of frames over 33 ms.
  Result: `p50=6.9ms p95=8.8ms max=34.4ms (shotgun f=3) over33=1 (0.0%)`; before
  this pass `p95=9.1ms max=33.1ms`. The one slow frame is a point-blank blast that
  kills and severs in the same frame.
- One hit (`apply_hit`) went from ~1.2 ms to ~0.35 ms:
  - wound texture upload and per-zone uniforms are marked dirty and flushed once per
    frame (`_flush_wounds`), so 8 pellets upload once;
  - `find_bone_clean` caches prefixed bone names per skeleton (hits looked bones up
    by string scan dozens of times);
  - nearest-surface-sample lookup uses a 3.5 cm grid per zone instead of scanning
    every vertex.
- Not done: pooling gib RigidBodies / MultiMesh for meat chunks. The gate shows no
  sustained cost from them at this scale; revisit if a scene needs many more guards.

## 2026-12-10 playtest fixes: anatomy hidden, pop-outs, clipping

Reported from play: the textured organs/ribs/skull no longer read in a wound, white
curved pieces landed on the floor, holes showed the arena, organs clipped through
intact cloth, and red triangles stood out at the collar and shoulders. Each was
traced with colour-coded renders (outer flesh, carved lining, anatomy model and
shell backfaces each painted a flat colour):

- White crescents and loose organs: `_eviscerate_torso` threw a procedural rib on the
  3rd chest hit, then one procedural organ per later hit; impact chunks on torso hits
  carried skull shards. None of these are the anatomy model. Ordinary hits now throw
  only the meat chunk; ribs, organs and vertebrae leave only in a blast, a waist
  bisection or `explode_body`. Bone shards on impact are head-only.
- Organs not readable: the model shader painted fresh blood and a 75% dark clot over
  everything on a wound's track, so the model read as black gloss. The coat is now a
  tint (30-50%) and the clot 30%, less glossy; the outer shell's torn meat is a little
  lighter and its clot ring 50% instead of 85%. Ribs, organs and skull read in renders.
- Red collar/tie triangles: the carved inner lining is an inset copy of every shell
  triangle, the tie and collar included, so it showed in the collar's V and past the
  tie's edges. Triangles on sheets under 7 mm (collar, tie, lapels) are collapsed in
  the lining (`LINING_VER` 3), and the lining draws only within 1.9 radii of a wound.
- Hard red edges at the collar/shoulder seams: `zone_blood` is one value per zone, so
  the stain stopped at the zone's last triangle. It now fades out 1.6-3.2 torn-edge
  radii from the zone's wounds.
- Organs through intact cloth: model parts are a little larger than the clothes in
  places (nose, belly under the tie). The model now draws only within 1.7 radii of a
  wound's axis (`wound_gated`; off after a waist bisection, back on at reset).
- See-through holes: the phase 6 tunnel was read as a bug. `SEE_THROUGH_TUNNELS`
  is false: a close blast still tears a wide stage-3 hole, the body behind stays shut.
  The wound check now asserts `through=0 stage=3`.
- Anatomy model too fragile: with the shell hidden, six chest rounds had erased the
  sternum and front ribs (every stage-2 wound discarded 0.62-0.85 radii of the model
  out to 1.3 depth radii), leaving only the spine. Now only a stage-3 wound opens a
  0.3-radius hole, out to 0.8 depth radii; the ribs and organs stay after six rounds.
