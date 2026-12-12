# 09 — Questionnaire gap audit

Last updated: 2026-12-01

This is a code-and-build review of `docs/01-questionnaire.md`, not an answer
sheet rewrite. The questionnaire contains **207 defaults**. Sections A and L are
pitch, production and scope decisions; the rest are testable features. The
shipped build is a complete, playable vertical slice, but it is **not** the full
v1.0 described by every default. The list below is the difference.

Legend: **MISSING** = no implementation found; **PARTIAL** = a simpler version
exists; **FIXED** = closed in this pass and covered by a gate or explicit check;
**UNVERIFIED** = implemented but not measured; **OPEN** = a known defect.

## 1. Fixed in this pass

| Item | Before | Now | Evidence |
|---|---|---|---|
| Gun facing | The old whole-gun viewmodel yawed `AR_1` the wrong way, so its muzzle faced the camera. | The assembler places every part from the grid, with +X forward in canonical part space; the viewmodel points the assembly down the player's -Z. The support hand sits on the barrel root or handguard, and the reload clip clears it. | `game/player/gun_assembler.gd`; `screenshots/viewmodel_pose_1080.png`, `viewmodel_fire_1080.png`, `viewmodel_reload_1080.png`, `screenshots/silhouette_*_720.png` |
| Anti-aliasing | 2× MSAA only. | **4× MSAA** (3D), **2× MSAA** (2D); screen-space AA is off so the image stays sharp. **TAA** is selectable in Graphics but not the default because its ghosting fights the fast viewmodel. 2× 3D MSAA is withheld because it breaks screen-space GI on AMD Vulkan. | `project.godot` `[rendering]`, `game/ui/display_settings.gd`, `docs/12-visual-quality.md` |
| Misleading notes | The old viewmodel claimed the muzzle was `-X`; `GameState` claimed every setting was in the pause menu. | Both comments now state the real behaviour. | code comments |
| C-24 first drop | First corpse had only the ordinary 12% part chance. | The first ordinary kill now guarantees a new blueprint if one exists; a checked assertion covers the drop. | `game/autoload/game_state.gd`, `game/dungeon/room_content.gd`, `tools/smoke_test.gd` |
| Satisfaction/editor pass | B-12, C-15, C-19, C-20, B-11, I-12, I-08, H-15, E-18 and I-15 were still open. | Deterministic recoil, handling-driven turn/bob, editable/auto-named guns, three saved presets, bob slider, optional damage numbers, toggleable vignette, printer hum, one-time bench tip and invert-Y control. The grain layer was removed after it read as static over every frame. Exported tuning and the editor guide are in `docs/11`. | `docs/10-player-satisfaction.md`, `docs/11-editor-guide.md`, code and scenes |
| C-03 handguard extension | Every build was fixed at 14×6. | The long handguard carries `grid_extension = (20, 8)`; mounting it widens the bed, removing it restores the base, and the grid rescales cell pixels instead of clipping. | `resource_defs/part_def.gd`, `data/parts/handguard_long.tres`, `game/ui/workbench.gd`, `game/ui/grid_canvas.gd`; smoke places and removes it with real palette/grid input. |
| C-05 mirroring | Mirroring was a no-op flag; the old button was removed rather than pretend. | Mirror placement is **on by default** for every mirrorable part; 41 of 45 parts default to mirrored, with the bolt carrier, canted grip, ring sight and buffer stock opting out. The placement stores `mirrored = true`; the grid keeps the footprint and draws an `L`/`R` depth-side badge, and the assembler applies the real Z reflection to the part. The viewmodel is now assembled from the same part wrappers (C-14), so the mirrored silhouette is visible in the hand and the bench preview. | `resource_defs/part_def.gd`, `data/parts/*.tres`, `game/ui/workbench.gd`, `game/ui/grid_canvas.gd`; validator checks the default/exceptions and smoke toggles the authored checkbox, clicks the grid and places a receiver/barrel. |
| J-09 damage falloff | One damage number for the whole flight. | Each barrel resource owns `falloff_start_m`, `falloff_end_m` and `falloff_min`; the projectile scales damage by distance travelled, and the bench prints the curve. | `data/parts/*.tres`, `game/player/weapon.gd`, `game/combat/projectile.gd`; smoke fires through the real input action and compares near/far damage. |
| J-11 burn and stagger | No status system. | Barrel resources carry `burn_dps`, `burn_seconds` and `stagger_force`; impacts apply a burn DoT, a stagger interrupt and a Label3D status readout. Enemy resources tune the response. | `game/enemies/enemy.gd`, `game/combat/projectile.gd`, `data/parts/*.tres`; smoke fires a status projectile, checks the label and waits for a burn tick. |
| J-13 armour and penetration | No armour or penetration. | Enemy resources own flat armour; barrels own penetration; the projectile subtracts the unpenetrated remainder with a minimum-damage floor. Bosses carry armour too. | `resource_defs/enemy_def.gd`, `game/enemies/enemy.gd`, `game/combat/projectile.gd`, `data/parts/*.tres`; smoke hits an armoured enemy and checks the reduced health. |
| F-04 authored room templates | One procedural 8×6 room. | **Prototype subset:** nine authored `RoomTemplate` resources (three per zone) choose a 11–12 × 9–10 cell footprint (24–28 m arenas), prop family, prop count and torch lighting deterministically per room. The real floor builder selects them by zone. The 24-template launch target remains content work. | `resource_defs/room_template.gd`, `data/rooms/*.tres`, `game/dungeon/dungeon.gd`, `game/dungeon/room_shell.gd`, `game/dungeon/room_dressing.gd`; validator checks the 3-per-zone set and smoke checks entered rooms in all three zones. |
| G-12 three bosses | One spider kit reused with tint/damage scaling. | `boss_stone`, `boss_crypt` and `boss_forge` are separate resources and rigs; they use fan, radial and slam patterns respectively, with per-boss pattern values in `EnemyDef`. Specials are the only attack path, and the crypt ring keeps its authored gap. | `data/enemies/boss_*.tres`, `game/enemies/boss.gd`, `game/enemies/enemy_models.gd`; smoke enters all three boss rooms, counts each pattern, checks the crypt gap/phase-two timing and measures each silhouette. |
| E-15 ascension | No second-run hook. | Each win increments a meta-persistent ascension level; six authored `AscensionTuning` tiers and a resource-backed endless overflow supply cumulative health/damage multipliers and a readable description. HUD, menu and end card show it, and `NEW RUN` carries it forward. | `resource_defs/ascension_tuning.gd`, `data/balance/ascension_tuning.tres`, `game/autoload/game_state.gd`; smoke wins through the end screen, checks meta reload, level seven and starts the next run. |

The printed builds are rendered side-on through the same assembler the game
uses: starter, compact, 12ga, drum, long, irons, 5.56 rifle, .308 siege, revolver,
RPG and twin. The support-hand anchor and muzzle placement are checked on each
build; the sheet is `screenshots/gun_builds_side.png`.

## 2. Build depth — the defaults that change how the game plays

| ID | Default asks for | Build has | Status |
|---|---|---|---|
| C-14 | Real per-part art for the vertical slice. | Forty-five part wrappers assemble from the printed grid: eleven Quaternius modular pack wrappers, plus grid-native receivers, barrels, grips/stocks, fire-control, feeds, shell tube, handguards, optics and muzzle devices. The bench and editor use the same meshes. | **DONE** |
| C-15 | Gun mass slows turn speed and increases sway. | `handling` now scales look speed, viewmodel bob and recoil; there is no separate aim-sway system yet. | **PARTIAL** |
| C-18 | No overlap for solid parts; optics may overlap decoratively. | `BuildValidator` rejects every overlap and the in-game bench always writes `overlap = false`; the editor preview can place overlapping footprints, but the shipped bench cannot. | **MISSING** |
| B-12 | Deterministic per-class recoil climb, recoverable by pulling down. | Recoil now follows a deterministic per-caliber pattern and resets after a pause, so pulling down is learnable; the pattern is keyed by caliber, not by every part class. | **PARTIAL** |
| B-04 | Hip-fire only; optics tighten spread and add a rangefinder reticle. | Hip-fire only is shipped and optics modify spread through the stat vocabulary, but there is no rangefinder reticle or optic zoom readout. | **PARTIAL** |
| B-11 | Viewmodel sway/bob with a slider to zero it. | The title settings now expose a `View bob` slider from 0 to 2; there is no separate sway term. | **PARTIAL** |

## 3. Combat and content

| ID | Default asks for | Build has | Status |
|---|---|---|---|
| G-01 | Two enemy types per zone for the prototype, six for launch. | Three regular types (`thrall`, `archer`, `brute`) shared across all zones, plus three zone bosses. Zone-specific regular kits are still the launch content task. | **PARTIAL** |
| G-05 | Navigation/avoidance around geometry. | Enemies steer directly toward the player (`enemy.gd:_approach`); no navigation mesh, obstacle avoidance or pathfinding. | **MISSING** |
| G-06 | Flying enemies in the crypt only. | No flying archetype or flight movement. | **MISSING** |
| G-08 | One elite modifier per zone. | No elite variant, modifier pool or elite loot. | **MISSING** |
| G-14 | Enemy projectiles damage other enemies. | Enemy projectile mask is world + player only; friendly fire is off. | **MISSING** |
| G-16 | Distinct spawn/attack/death audio per enemy type. | Shared `enemy_shot`, `enemy_die`, `windup` cues for every type. | **PARTIAL** |
| H-03 | Brief blood droplets on the camera, cleared by dash, with a toggle. | No camera blood overlay. | **MISSING** |
| H-04 | Ragdoll on death, gibs on overkill. | Every death spawns the same gib/blood/decal burst; no ragdoll. | **PARTIAL** |
| H-05 | Dismemberment on death. | Gib chunks only; no limb-specific meshes or cuts. | **MISSING** |
| H-07 | Three-layer weapon audio (mechanism/body/tail) mixed by caliber and part class. | One sample per class (`gun_light`, `gun_medium`, `gun_heavy`, `gun_unknown`); no layer mix. | **PARTIAL** |
| H-08 | One ambient loop per zone plus a combat intensity layer. | A menu, dungeon and boss bed exist and the ambience loop is shared; the dungeon bed is the same in all three zones and there is no combat intensity layer. Boss beds are selected by boss floor, not by combat state. | **PARTIAL** |
| H-13 | Four impact families (flesh, bone, metal, stone) with three variants each. | Two impact cues: `hit_flesh` and `hit_stone`; no bone/metal family and no variants. | **MISSING** |
| H-15 | Printer idle hum, print whir and completion chime, audible from the next room. | A quiet 3D `printer_hum.wav` loop is attached to the printer; print whir and a printer-local completion chime are not implemented. | **PARTIAL** |
| H-16 | Two guns distinguishable by ear alone. | Four class samples, not a per-build mix; builds in the same class sound identical. | **PARTIAL** |

## 4. Dungeon and encounter variety

| ID | Default asks for | Build has | Status |
|---|---|---|---|
| F-08 | Occasional pits and one step up in one or two templates per zone. | Flat floors; no vertical room geometry or navmesh changes. | **MISSING** |
| F-09 | Palette + one new prop family + one lighting change per zone. | Palette and torch colour change per zone; room templates now select prop families and torch lighting per zone, but there is no fully zone-exclusive prop set. | **PARTIAL** |
| F-12 | Telegraphed spike traps and fire hazards. | No hazard nodes, damage volumes or telegraphs in rooms. | **MISSING** |
| F-13 | Destructible props only. | Props are static meshes; no destructible prop state. | **MISSING** |
| F-16 | Crypt water slows movement; forge heat vents damage. | No zone gimmick; the same movement and damage rules apply in all three zones. | **MISSING** |
| F-17 | A slightly different wall the player shoots/interacts with to open the secret room. | A `SECRET` room is placed directly on the floor graph and entered through a normal door; there is no hidden-wall interaction. | **PARTIAL** |
| F-18 | Guaranteed connectivity, boss, one bench and one new-part drop per floor. | Connectivity, boss, a printer and the shop are guaranteed from floor start: both stations live in the central spawn hub. The first ordinary corpse of a run now guarantees a new part (C-24), but a per-floor guarantee is still missing; later floors rely on chest/boss drops. | **PARTIAL** |

## 5. Progression, economy and teaching

| ID | Default asks for | Build has | Status |
|---|---|---|---|
| D-10 | Recycle parts at the bench for half value. | No recycle action or salvage value. | **MISSING** |
| D-15 | A cap on spools, unlimited parts. | Filament is a single uncapped integer; no spool inventory or cap. | **MISSING** |
| D-17 | Weighted random drops with at least one new part guaranteed per floor. | Weighted random parts from chests and bosses; no per-floor guarantee. | **PARTIAL** |
| E-08 | Stone teaches dodging, Crypt teaches target priority, Forge teaches heat limits, each with its own boss. | The three bosses now have fan, radial and slam kits, so each zone has a distinct boss pattern. The wider zone-specific teaching loop (hazards, regular enemy kits and explicit lessons) is still incomplete. | **PARTIAL** |
| E-18 | A single tutorial prompt the first time the bench opens. | The first bench open shows one line about placing, validity and printing, then records it in settings. | **PARTIAL** |
| A-02 | Cold-open in a cell: find a half-printed pistol, finish it, shoot the door open. | The title menu starts a run directly in the first room with a complete working gun; there is no cell, half-printed pickup or door-opening beat. | **MISSING** |
| C-21 | Starting loadout is receiver + short barrel + magazine, with no fire control, so printing one is the first lesson. | The starter build already includes `fire_control_auto`; the player begins with a complete weak pistol. | **PARTIAL** |
| E-01 / A-09 | 25–40 minute successful run. | Docs claim roughly 20 minutes; no human timing exists, so this is unverified and likely below target. | **UNVERIFIED** |

## 6. UI, settings and accessibility

| ID | Default asks for | Build has | Status |
|---|---|---|---|
| I-03 | Viewmodel uses `z_clip_scale` + `fov_override` instead of a second viewport, so it does not clip into walls. | No `z_clip_scale` or `fov_override` exists in any scene or material; the viewmodel shares the main camera and can clip. | **MISSING** |
| I-05 | Class colour plus shape icons, so class survives colour blindness. | Class colour only; no shape icon per class. | **PARTIAL** |
| I-08 | Slight, toggleable vignette and grain. | A toggleable HUD-space **vignette** is wired. The grain layer was deliberately removed at the user's request: animated per-pixel noise read as a static filter over the whole game and obscured the lighting. | **PARTIAL** (grain removed by request) |
| I-12 | Damage numbers off by default but available in options. | World-space numbers with a kill treatment are available in Settings and off by default. | **PARTIAL** |
| I-13 | Three colour-blind palette presets plus shape icons. | No colour-blind preset or simulation test. | **MISSING** |
| I-14 | Captions for key sounds (wind-up, boss reveal). | No caption system. | **MISSING** |
| I-15 | Full input rebinding plus sensitivity sliders. | Sensitivity, FOV and invert-Y controls exist in the title and pause settings; key/mouse rebinding is still fixed in `GameState._setup_input`. | **PARTIAL** |
| — | Settings available during a run. | Pause `SETTINGS` reuses the authored title panel; Back returns to pause, not the title. | **FIXED** |

## 7. Shipping, QA and production

| ID | Default asks for | Build has | Status |
|---|---|---|---|
| K-04 | 60 fps at 1080p with 8 enemies and 40 gibs. | Measured with a real 1920×1080 framebuffer on the RX 6650 XT / Ryzen 7 5700X: Low 6.06 ms, Medium 6.31 ms, High 9.09 ms (p95 12.7), Ultra 10.04 ms (p95 13.9). High is the default and stays under the 16.7 ms budget, but 40-gib stress and minimum hardware are still untested. | **PARTIAL** |
| K-05 | Minimum-hardware test on real hardware. | No hardware inventory or measured minimum-spec run. | **UNVERIFIED** |
| J-14 | Local-only run length, floor reached, deaths per enemy and builds-used counters. | No telemetry or local run stats file. | **MISSING** |
| J-15 | Console with spawn/give/god/noclip plus a seed setter. | No console or debug commands; only the test harnesses call internals. | **MISSING** |
| K-06 / K-15 | Steam Deck check and gamepad support including the bench. | Keyboard/mouse only; no controller bindings or bench navigation. | **MISSING** |
| K-13 | Crash log in `user://` with a send-log path. | No crash handler; only the normal save/meta files. | **MISSING** |
| K-12 | Git with one branch and a session commit history. | The project folder has no `.git`, no committed history and no `.gitignore`-enforced rollback. | **MISSING** |
| K-10 / K-14 | One-command build automation and a Windows launch build. | Headless verification scripts exist; no `export_presets.cfg`, export pipeline or packaged build. | **PARTIAL** |
| H-11 / L-09 | Store page copy and a demo build. | No store page, capsule, trailer or demo branch. | **MISSING** |
| — | Human balance and fun playtest. | Automated six-floor win/loss pass and screenshots exist; no human has played a full run in this pass. | **UNVERIFIED** |
| — | Audio content target ~120 files. | 30 audio files shipped; 25 gameplay cues are exercised through the live mixer. Enough for the slice, not for the target. | **PARTIAL** |
| — | No renderer leaks at shutdown. | Gate runs exit 0, but visual/smoke/playthrough still print leaked mesh/material/shader/instance RIDs from preloaded scenes at exit. | **OPEN** |
| — | Content target ~40 parts, 6–9 enemy types, 3 bosses, 24 room templates. | 45 parts, 3 regular types + 3 bosses, 3 boss rigs and 9 room templates (the prototype 3-per-zone target). The 24-template launch target is content volume, not missing plumbing. | **PARTIAL** |

## 8. Implemented and verified (not gaps)

These are real, wired systems, not aspirational text:

- **Run structure:** menu → 6 floors / 3 zones → boss → win/loss card → meta save; winning increments the meta ascension level and the next run keeps it.
- **Movement/combat:** 5 m/s movement, jump, 13 m/s dash with 1.2 s cooldown, hip-fire projectiles, 0.3–0.5 s telegraphs, knockback, hit markers, ammo/reload/heat/jam.
- **Build loop:** 5 cm grid, 45 parts, ammo families, mount sockets, four receiver tiers, nine-stat vocabulary, footprint→cost, one receiver, multiple same-family ballistic barrels, directional bonds, ten validation rules, live ghost preview, red invalid cells, default mirroring with asymmetric opt-outs, and a handguard-extendable 14×6 → 20×8 bed.
- **Economy:** six trade-off filaments, print cost, print failure with half refund, filament/ammo/part drops, shop with filament/heal/blueprint, blueprints persist across runs.
- **Dungeon:** seeded Isaac-shaped floor graph, boss farthest, treasure/secret placement, central spawn hub with the printer and shop, locked combat rooms, safe enemy spawn ring, minimap, backtracking, six-floor saves and Continue.
- **Enemies:** three rigged archetypes, tier/depth weighting, three zone bosses with fan/radial/slam patterns plus summons, flat armour, burn DoT, stagger interrupts, room clear signals.
- **Gore/audio:** capped gibs, blood particles, capped decals, mixer buses, music/ambience, 25 cues through the live mixer.
- **Presentation:** authored printer, authored arms, low-poly kit, triplanar CC0 PBR surfaces, palette zones with per-zone fog and lighting, HUD/minimap, title settings, pause/end screens, 4× MSAA + 2× 2D MSAA (screen-space AA off by default).

## 9. Remaining build order

1. **G-08 + F-12 + F-16** — one elite modifier per zone, then telegraphed hazards and the crypt/forge gimmicks. The bosses and room templates now exist; these are the next variety layer.
2. **H-08 + H-13 + G-16** — zone beds, impact families and per-enemy audio. The art is already in the kit; the current cues are shared.
3. **I-15 / I-13 / I-14** — rebinding, colour-blind presets and captions before the UI hardens.
4. **K-04 + K-10/K-14** — measure the AA cost, then produce an export and a playable Windows build.
5. **Content target** — 45 parts now exceeds the ~40 target; the remaining work is 9 room templates → 24 and zone-specific regular enemies. This is authoring volume, not a missing system.
6. **Human balance/fun playtest** — the gates prove the loop runs; only a human can judge whether the new range, armour, status and ascension choices are *fun*.

The vertical slice is honest and complete enough to play; it is not yet the 40-part, three-boss, 24-room v1.0 in content volume. Treat the table above as the backlog, in that order.
