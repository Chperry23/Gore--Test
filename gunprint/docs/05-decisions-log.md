# 05 — Decisions log

The contract. One row per decision, with the date it was taken, why, and what it
costs to reverse. A decision is only real when it is in this file.

Status values:

- **LOCKED** — decided, implemented where applicable, reversing is expensive.
- **DECIDED** — decided by you or by the approved plan; cheap enough to revise.
- **OPEN** — a questionnaire default applies until you answer.
- **PARKED** — considered and deliberately not now.

---

## 1. Locked

| ID | Decision | Date | Why | Cost to reverse |
|----|----------|------|-----|-----------------|
| D-001 | Engine pinned to **Godot 4.7.2** (`4.7.2.stable.official.ed1daf0bf`) | 2026-11-30 | Addon ecosystem lags; migration mid-project costs days and every `.import` | High |
| D-002 | Renderer **Forward+**, physics **Jolt** | 2026-11-30 | Decals, instancing, `z_clip_scale`; Jolt handles gib rigid bodies | Medium |
| D-003 | Assembly is a **2.5D cell grid**, not a 3D socket graph | 2026-11-30 | Snap-together is the pitch; sockets were tried and abandoned by the closest competitor (B1) | Very high — every part and the validator |
| D-004 | **Cell = 5 cm**, default build 14×6 | 2026-11-30 | Footprint = print cost = mass; one unit for everything | Very high |
| D-005 | **One barrel maximum** | 2026-11-30 | Multiple barrels doubles firing logic, art and balance | High |
| D-006 | Bonding = **orthogonal adjacency + directional connect faces** | 2026-11-30 | Generous enough to experiment, strict enough to look assembled | High |
| D-007 | **Everything is a `Resource`**; content is `.tres`, not code | 2026-11-30 | "Adding content must never mean editing code" | Medium (the whole point of the architecture) |
| D-008 | Filaments are **trade-offs on three axes**, never tiers | 2026-11-30 | A ladder makes two thirds of materials dead content | Medium |
| D-009 | Floors are **Isaac-shaped**: 9×8 grid, centre start, boss on the farthest dead end | 2026-11-30 | You asked for Isaac levels; the generator implements it and is verified over 200 seeds | High — feeds room selection, doors, minimap |
| D-010 | Gore is **rigid-body gibs + particles + capped decal pools**, not per-limb dismemberment | 2026-11-30 | Matches your "GMod, a few bits" description; per-limb is a month | Low to add later |

## 2. Decided (from the plan and your messages)

| ID | Decision | Date | Why | Cost to reverse |
|----|----------|------|-----|-----------------|
| D-011 | Scope target: **6 floors / 3 zones**, 3 bosses, ~40 parts, 6 filaments, 3 calibers | 2026-11-30 | A $4.99 game, not a hall-of-fame game | Medium |
| D-012 | Run length **25–40 min** at 1–2 hours to a first clear | 2026-11-30 | Your own statement | Medium |
| D-013 | **No Steam Workshop** in near-term scope | 2026-11-30 | Your call: stop scope drift | Low (data model stays open) |
| D-014 | **No danmaku.** Enemy projectiles ≤ ~12 m/s with a ≥0.3 s telegraph | 2026-11-30 | "At most arrows you might have to dodge" | Low |
| D-015 | Art: **CC0 low-poly** (your Quaternius dungeon kit, Quaternius guns, bestiary) | 2026-11-30 | Licence-clean and consistent | Medium (re-art is a full pass) |
| D-016 | Audio: **three-layer weapon model** (mechanism / body / tail) | 2026-11-30 | The cheapest route to guns that feel distinct | Low |
| D-017 | Prototype **before** vertical slice; playable by **end of week 2** | 2026-11-30 | Fun is the only thing that cannot be added later | Low |
| D-018 | No auth, no accounts, no backend, no telemetry service | 2026-11-30 | Single-player, offline, $5 | Low |
| D-019 | All player-facing text goes through `tr()` from day one | 2026-11-30 | K-09 default; retrofitting is a full UI pass | Low |

## 3. Open — questionnaire defaults currently in force

Each row is a question from `01-questionnaire.md`. Until you answer, the default
is what gets built. **Answering a row here is a one-line change; that is the
whole purpose of this table.**

| ID | Ref | Question | In force | Answered? |
|----|-----|----------|----------|-----------|
| D-101 | A-01 | One-sentence pitch | "Print a gun from scavenged filament, then fight a dungeon with it." | no |
| D-102 | A-02 | First sixty seconds | Wake in a cell, finish a half-printed pistol, shoot the door open | no |
| D-103 | A-03 | Emotional core | Improvisation, with greed as pacing pressure | no |
| D-104 | A-06 | Gore tone | Grindhouse leaning slapstick | no |
| D-105 | A-09 | Run length | 25–40 min | no |
| D-106 | A-10 | Price | $4.99 | no |
| D-107 | B-01 | Movement | 5.0 m/s, no sprint | no |
| D-108 | B-02 | Dash | One dash, 1.2 s cooldown | no |
| D-108B | B-03 | Verticality | Jump + kick (one air kick, wall kick) + wall slide + raised routes (0.45–2.4 m), no air jump | no |
| D-109 | B-05 | Player shots | Fast projectile 60–90 m/s with tracers | no |
| D-110 | B-09 | Health | HP with pickups only, no regen | no |
| D-111 | B-17 | Ammo | Ammo from kills, magazine-limited | no |
| D-112 | C-02 | Max grid | 14×6, extendable to 20×8 by handguard | no |
| D-113 | C-05 | Symmetry | Mirrored by default, per-part opt-out | no |
| D-114 | C-08 | Building mid-run | At benches found in ~1 in 4 rooms | no |
| D-115 | C-09 | Bench presentation | Full-screen 2.5D grid over a blurred scene | no |
| D-116 | C-12 | Stat combination | Flat add, then clamp | no |
| D-117 | C-22 | Part tiers | None; filament is the progression axis | no |
| D-118 | D-01 | Print cost unit | Filament units, one per cell | no |
| D-119 | D-04 | Print failure | Possible, chance from filament + complexity, half refund | no |
| D-120 | D-09 | Blueprint persistence | Permanent across runs | no |
| D-121 | D-19 | Heat | Yes, gentle: a jam, not an explosion | no |
| D-122 | E-02 | Floors/zones | 6 floors, 3 zones | no |
| D-123 | E-03 | Persistence | Blueprints only | no |
| D-124 | E-09 | Relics | None in v1 | no |
| D-125 | E-16 | Mid-run save | Between floors only | no |
| D-126 | F-04 | Room templates | 8 per zone at launch, 3 for the prototype | no |
| D-127 | F-06 | Room connection | Each room its own scene, loaded on entry | no |
| D-128 | F-09 | Zone identity | Palette + one prop family + lighting per zone | no |
| D-129 | G-01 | Enemy types | 2 per zone for the prototype, 3 for launch | no |
| D-130 | G-03 | Enemy roles | Four roles, tagged per enemy | no |
| D-131 | G-09 | Telegraph | 0.3–0.5 s | no |
| D-132 | H-01 | Gib model | 4–6 rigid chunks, particles, capped pools | no |
| D-133 | H-07 | Weapon audio | Three layers, mixed by caliber and class | no |
| D-134 | I-03 | Viewmodel | `z_clip_scale` + `fov_override`, no SubViewport | no |
| D-135 | I-04 | Art style | Low-poly flat-shaded, bright palette | no |
| D-136 | J-01 | Damage scale | 1–100 integers | no |
| D-137 | K-05 | Minimum hardware | Integrated GPU laptop ~2020, measured in week 1 | no |
| D-138 | K-06 | Steam Deck | Aim for playable, verify with Proton | no |
| D-139 | K-12 | Version control | Git, one branch, commit per session | no |
| D-140 | L-01 | Hours per week | 10–20 assumed by the schedule | no |

### Movement amendment — 2026-12-02

B-01, B-02 and B-03 are amended, not replaced. The base walk stays 5.0 m/s with
no sprint, and the dash stays one 13 m/s burst on a 1.2 s cooldown. Added on top:
Deadlock-style air momentum (dash and wall-jump speed is not clamped back to
walking), a 6 m/s crouch-slide with a 0.6 s low-friction window, and a wall
slide with exactly one wall jump per airtime; touching the ground is the reset.
The wall-jump half of this paragraph is historical: the 2026-12-04 kick
amendment below replaces it with the wall kick and gives the one-per-airtime
budget to the air kick.
There is deliberately no
stamina resource, air jump, mantle, zipline or slide infinite-ammo rule; those
belong to Deadlock's own economy, not this game's ammo-from-kills loop. Rooms
keep their 1.96 m doorways; the shell has a real ceiling slab and door-header
collision so a wall jump cannot leave a locked room.

Amended 2026-12-03: the rooms are no longer one flat box. `wall_height` is
**5.0 m** (a 2.4 m mezzanine needs 1.75 m of headroom, and 4 m did not give it),
the dressing phase composes one of five archetypes with a single lit route up,
and hand-built rooms are supported through a `RoomBlueprint` resource in
`data/rooms/`. The movement contract at that point was unchanged: same jump,
same dash, same one wall jump per airtime. The 2026-12-04 kick amendment below
supersedes the wall-jump clause. See `docs/13-verticality.md`.

### Kick amendment — 2026-12-04

B-03 is amended again: the automatic wall jump on Space is removed, and `F`
replaces it with a kick. Space is only an ordinary jump. A ground kick recoils
the player backward by about 1.5 m/s and has a 0.55 s cooldown; an air kick is
one per airtime, pushes back about 3 m/s and gives no lift. Touching the floor
resets the air kick; a pause or controls lock does not. Facing a wall in the air
turns the kick into a wall kick that reuses the old curve — 7.0 → 3.0 m/s
outward and 4.6 → 5.6 m/s upward as the input moves from away to into the wall —
so the established wall feel carries over. The boot deals 18 damage, shoves a
normal enemy at 8 m/s for 0.22 s into a short RECOVER, and is scaled by
`stagger_resistance`; the forge boss (0.8) only takes a small nudge and keeps
its wind-up. Wall slide and wall coyote remain. `V` remains the knife and the
zero-ammo fire fallback. The kick has an authored first-person printed-boot
`AnimationPlayer` clip (0.32 s) and hides the gun for the strike.

### Wall jump restoration and player body — 2026-12-04

The kick amendment above is itself amended the same day: the automatic wall jump
is restored on Space because the kick alone made vertical traversal feel worse
than the move it replaced. It is one wall jump per airtime, reset by the floor,
with the same into/away curve as the wall kick. `F` keeps the kick on its own
separate air charge, so a wall jump and a wall kick can chain in one jump.

The kick reaches further to match: 1.25 m → 2.0 m hitbox range, 0.55 m → 0.6 m
radius, an 8 m/s / 0.22 s shove → 10.5 m/s / 0.26 s, and a first-person boot clip
that lunges to 0.86 m instead of 0.59 m.

The player also gains a visible body: the downloaded Mixamo security-guard rig
and its sixteen locomotion clips, converted to
`assets/characters/guard/security_guard.glb` by `tools/rig/build_guard_glb.py`
and driven by `game/player/player_body.gd`. The first-person camera culls the
body (visual layer 19) while it still casts a shadow; `T` pulls the same camera
behind the player for third person. The animation set has no jump clip, so the
body holds its last stride while airborne rather than floating a walk cycle.

All sixteen staged clips now drive a state. The two gait entrances,
`walk_start` and `walk_start_back`, play their first 0.34 s when movement begins
from a stand, then crossfade into the matching loop; the set has no jump clip,
so the body freezes its stride in the air. `walk_circle` is the one omission: a
17.37 s circular root-motion walk that would orbit the rig off the capsule. It
stays in the GLB for cinematics or NPC use, not a player state.

### Renderer on Windows — 2026-12-04

`project.godot` now sets `rendering/rendering_device/driver="d3d12"` (and the
Windows override). The live client exposed a Vulkan presentation failure on this
machine: `Couldn't get Vulkan surface capabilities (VkResult error -13)` repeated
on every swapchain resize, with the frame never presenting. The same error
appears in an empty Godot 4.7.2 project on the same AMD driver, so the scene,
display mode and resolution were not the cause; OpenGL compatibility runs but
would drop the Forward+ features this game uses. D3D12 was verified with the
body, kick and live-client probes and launches clean from `godot --path .` with
zero swapchain errors. A machine with a working Vulkan driver can override with
`--rendering-driver vulkan`.

## 4. Parked

| ID | Thing | Why parked | What would un-park it |
|----|-------|------------|-----------------------|
| D-201 | Steam Workshop / mod upload | Your call, 2026-11-30 | Shipping v1 first; the data model already supports it |
| D-202 | Co-op multiplayer | Multiplies testing and level design | Never, probably |
| D-203 | Per-limb dismemberment | A month of rig work | If the gib prototype is a hit and time remains |
| D-204 | Relics / passive items | A second progression axis | If the prototype feels flat after C-24 |
| D-205 | Console ports | Certification cost | Only if the game sells |
| D-206 | Localisation beyond English | Text volume is small but testing is not | Post-launch, if the `tr()` discipline holds |

---

## How to use this file

- Answering the questionnaire adds a row to §3 with your choice and the date.
- Any change to a §1 row needs a note saying what broke and why the reversal is
  worth it. That note is the only thing standing between you and a rewrite at
  2 a.m.
- If a decision is not here, it is not decided, no matter how many times it was
  said in chat.
