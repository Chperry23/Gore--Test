# 00 — References and sources

Every design claim in this project is tagged with where it came from and how
much to trust it. That tagging matters: a store page, a press kit or a public
post should only ever quote **Tier A**.

- **Tier A — read directly.** Official documentation or primary material,
  read during this project. Safe to rely on; safe to cite.
- **Tier B — secondary, seen through a search excerpt.** Reviews, interviews,
  wiki summaries. Directionally right, details worth re-checking before you
  repeat a specific number in public.
- **Tier C — folklore.** Community consensus, my own recollection, design
  common sense. Useful for framing, never for a factual claim.

Anything marked *verify* means: the claim is sound but the exact wording or URL
should be re-checked before it goes in a trailer, a store description or a press
email.

**58 numbered sources: 36 Tier A, 16 Tier B, 6 Tier C.** (Counted from the
numbered rows below, not estimated — see the audit note at the end.)

---

## Tier A — Godot 4.7 documentation

These are the pages the scaffold is actually built against.

| # | Source | What it settles |
|---|--------|-----------------|
| A1 | [Resources](https://docs.godotengine.org/en/stable/tutorials/scripting/resources.html) | Why `PartDef`/`BuildDef` are `Resource` subclasses: serialisable, inspector-editable, `class_name`-addressable. |
| A2 | [Resource class](https://docs.godotengine.org/en/stable/classes/class_resource.html) | `ResourceSaver.save`, `resource_path`, `.tres` format. |
| A3 | [BaseMaterial3D](https://docs.godotengine.org/en/stable/classes/class_basematerial3d.html) | `z_clip_scale` and `fov_override` — the no-SubViewport viewmodel route (I-03). |
| A4 | [Renderers](https://docs.godotengine.org/en/stable/tutorials/rendering/renderers.html) | Forward+ vs Mobile vs Compatibility; decals and instancing decided here (K-02). |
| A5 | [Optimization using MultiMesh](https://docs.godotengine.org/en/stable/tutorials/performance/using_multimesh.html) | MultiMesh is render-only and frustum-culls as one unit; per-instance culling does not exist. Drives the "instancing is for repeats, not for rooms" rule. |
| A6 | [Occlusion culling](https://docs.godotengine.org/en/stable/tutorials/3d/occlusion_culling.html) | Indoor scenes with rooms are the textbook case. |
| A7 | [GridMap](https://docs.godotengine.org/en/stable/classes/class_gridmap.html) and [MeshLibrary](https://docs.godotengine.org/en/stable/classes/class_meshlibrary.html) | Why the dungeon kit is converted to a MeshLibrary: GridMap items must live in one. |
| A8 | [Using Jolt Physics](https://docs.godotengine.org/en/stable/tutorials/physics/using_jolt_physics.html) | Jolt is built in from 4.4; chosen for gib rigid bodies (K-03). |
| A9 | [Physics introduction](https://docs.godotengine.org/en/stable/tutorials/physics/physics_introduction.html) | Collision layers and masks, used for enemy friendly-fire (G-14). |
| A10 | [NavigationAgent3D](https://docs.godotengine.org/en/stable/classes/class_navigationagent3d.html) | Melee pathing (G-05). |
| A11 | [RandomNumberGenerator](https://docs.godotengine.org/en/stable/classes/class_randomnumbergenerator.html) | `seed` field — the floorplan generator's determinism (J-04, E-17). |
| A12 | [Saving games](https://docs.godotengine.org/en/stable/tutorials/io/saving_games.html) | `user://` plus JSON, the recommended save route (K-07). |
| A13 | [Internationalizing games](https://docs.godotengine.org/en/stable/tutorials/i18n/internationalizing_games.html) | `tr()` from day one (K-09). |
| A14 | [Making plugins / editor tools](https://docs.godotengine.org/en/stable/tutorials/plugins/editor/making_plugins.html) | `@tool` scripts and why the workbench is one (03). |
| A15 | [@export_tool_button](https://docs.godotengine.org/en/stable/classes/class_%40gdscript.html) | The "Rebuild / Validate / Save preset" buttons in the inspector. |
| A16 | [Multiplayer / high-level API](https://docs.godotengine.org/en/stable/tutorials/networking/high_level_multiplayer.html) | Not used. Listed so future-you knows co-op was considered and parked. |

## Tier A — engine and tool versions

| # | Source | What it settles |
|---|--------|-----------------|
| A17 | [Godot 4.7 release notes](https://godotengine.org/releases/4.7/) *(verify exact URL)* | 4.7 is current stable; 4.8 is beta. Pinned via `--headless --version` → `4.7.2.stable.official.ed1daf0bf`. |
| A18 | [godotengine/godot releases](https://github.com/godotengine/godot/releases) | The `4.7.2-stable` asset naming used by the download script. |
| A19 | [barichello/godot-ci](https://github.com/abarichello/godot-ci) | A `4.7.2` image exists, so headless CI is available later. |
| A20 | [GdUnit4](https://github.com/MikeSchulze/gdUnit4) | v6.2 targets 4.7.1; `master` tracks 4.7.x. Not installed yet — see K-11. |
| A21 | [LimboAI](https://github.com/limbonaut/limboai) | 1.8.1 built against 4.7.2. Candidate if enemy AI outgrows simple states. |
| A22 | [Beehave](https://github.com/bitbrain/beehave) | 2.10+ needs 4.5+. Behaviour-tree alternative. |
| A23 | [Phantom Camera](https://github.com/ramokz/phantom-camera) | v0.12 needs 4.4+. Useful for bosses and death cams. |
| A24 | [Godot Steam](https://github.com/GodotSteam/GodotSteam) | 4.23.2 is MIT and supports 4.7 (4.20+ needed after `callable_method_pointer.h` was renamed). Workshop still needs a Steam partner account — parked, per your call. |

## Tier A — game design sources read in detail

| # | Source | What it settles |
|---|--------|-----------------|
| A25 | The Binding of Isaac: Rebirth wiki — [Chapter / floor generation](https://bindingofisaacrebirth.wiki.gg/) *(verify page)* | The 9×8 (13×13 in later versions) grid, centre start, "refuse a neighbour that touches two rooms", coin-flip growth, boss on the farthest dead end, super secret second. `FloorplanGenerator` implements this shape; Gunprint moves the shop out of the dead-end order and into the central hub with the printer. |
| A26 | Isaac room-type ordering (same wiki as A25, page "Rooms") | Why the generator sorts dead ends by BFS distance rather than randomly. |
| A27 | [Mothergunship official site](https://www.mothergunship.com/) | The genre reference for snap-together gun assembly, and the "more barrels" fantasy deliberately rejected at C-04. |
| A28 | Quaternius — [CC0 asset packs](https://quaternius.com/) | Licence and the low-poly art direction (I-04). Your dungeon kit and the Sci-Fi Modular Guns set come from here. |
| A29 | [Input examples / InputMap](https://docs.godotengine.org/en/stable/tutorials/inputs/input_examples.html) | Action-based binding for rebinds and heartbeats (I-15). |
| A30 | [Viewports](https://docs.godotengine.org/en/stable/tutorials/rendering/viewports.html) | Why a `SubViewport` viewmodel costs a second scene render, and why I-03 avoids it. |
| A31 | [GPUParticles3D](https://docs.godotengine.org/en/stable/classes/class_gpuparticles3d.html) | One-shot blood bursts (H-01). |
| A32 | [Using decals](https://docs.godotengine.org/en/stable/tutorials/3d/using_decals.html) | Forward+ decals for blood pools (H-02), and what they cost per surface. |
| A33 | [CharacterBody3D](https://docs.godotengine.org/en/stable/classes/class_characterbody3d.html) | Player and melee movement — `move_and_slide`, floor snapping (B-01, G-05). |
| A34 | [AudioStreamPlayer3D](https://docs.godotengine.org/en/stable/classes/class_audiostreamplayer3d.html) | Positional telegraphs and the three-layer mix (H-07, H-16). |
| A35 | [Command line tutorial](https://docs.godotengine.org/en/stable/tutorials/editor/command_line_tutorial.html) | `--headless`, `--import`, `--script` — the exact flags the verification gate uses. |
| A36 | [Exporting for Windows](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_windows.html) | The export step in K-10's build script. |

## Tier B — secondary sources (re-check before quoting)

| # | Source | What it supports | Caveat |
|---|--------|------------------|--------|
| B1 | Mothergunship developer interviews (Terrible Posture Games, ~2018–2019) — find: “Mothergunship interview gun crafting prototype” | They prototyped a free-form socket gun builder, found it took months and produced unusable guns, and shipped a constrained energy-budget system instead. | Outlet and date need verification. The *lesson* (constraint beats freedom) is the load-bearing part, and is also visible in the shipped game. |
| B2 | GunCrafter (Naquatic, 16 May 2013) store page and reviews — find: “GunCrafter Naquatic review guns” | Snap-together 2D gun assembly, wood→gold material ladder, and the recurring review complaint "you cannot make bigger guns". | Reviews are anecdotal; the "bigger guns" complaint appears often enough to treat as real. Directly motivates C-03. |
| B3 | Pimp My Gun (web toy, late 2000s) — find: “Pimp My Gun archived weapon builder” | The 2.5D side-profile assembly lineage this project borrows its camera-space model from. | Original site is gone; archive only. |
| B4 | Borderlands 2/3 part-generation write-ups — find: “Borderlands 2 weapon parts data mining” | Parts as data with stat deltas and a name generator; the model for auto-naming (C-19). | Community documentation, not official. |
| B5 | Escape from Tarkov weapon-modding critiques — find: “Tarkov weapon modding too many attachments” | The failure mode of too many near-identical parts: a modding UI that becomes an inventory management game. Motivates keeping the part list at ~40. | Opinion pieces; treat as design warning, not fact. |
| B6 | Doom Eternal combat-loop analyses, incl. Game Maker's Toolkit — find: “Doom Eternal combat loop analysis” | 360° pressure, aggression as the answer, ammo-from-kills as the single resource loop, enemy roles. Basis for B-17, G-03. | Several competing analyses; I have used the consensus, not one article. |
| B7 | Isaac floor-generation explanations, community posts — find: “how Binding of Isaac generates floors” | Independent confirmation of A25's algorithm shape. | Community reverse-engineering, so treat numbers as approximate. |
| B8 | Dead Cells room-graph talks — find: “Dead Cells level design talk room graph” | Room graphs with weighted templates and door rules; the model for `RoomDef`. | Talk details vary by year. |
| B9 | Modular kit conventions: trim sheets, palette atlases, pivot at base — find: “modular environment kit trim sheet convention” | The 2 m grid and shared-material rule in `04-art-and-audio-pipeline.md`. | General industry practice rather than one citable source. |
| B10 | Weapon audio layering breakdowns — find: “gun sound design layers mechanism tail” | The three-layer model in H-07: 30–120 ms transient, 50–200 ms body, 0.3–2 s tail. | Widely repeated figures; verify before printing exact milliseconds in public. |
| B11 | Bullet-hell readability writing: colour separation, telegraph standards — find: “bullet hell bullet readability design” | Why player projectiles and enemy projectiles must never share a colour, and why 0.3 s is the floor for a telegraph (B-06, G-09). | Design writing, not measured research. |
| B12 | Store pages and review data for Gunforged, NIMRODS, MOLD-09, Earthfall, ShotForge — find: each title on Steam | Competitive set: several modular-gun shooters exist and most are small. Positions the $4.99 price (A-10). | Store figures change constantly; re-pull before pricing. |
| B13 | Store pages and reviews for Gunfire Reborn, Roboquest, Ziggurat 2 — find: each title on Steam | The roguelike-FPS competitive set (as opposed to B12's modular-gun set). Sets the expectation for run length and meta-progression (A-09, E-03). | Review counts and prices move; treat as shape, not fact. |
| B14 | Receiver II (Wolfire) coverage — find: “Receiver 2 Wolfire review” | The reference for per-part gun *handling* realism, and for why manual controls stay niche. Supports B-19's "feel over simulation" call. | Niche title; commentary is enthusiast-level. |
| B15 | Cruelty Squad coverage and reviews — find: “Cruelty Squad review art style” | Evidence that a deliberately ugly art direction can sell on identity alone — the counter-argument to I-04's clean low-poly, worth knowing you rejected. | Taste-driven; not a licence to ship placeholders. |
| B16 | Godot community threads on `@tool` script lifecycle — find: “godot @tool script _ready editor” | Confirms editor scripts run `_ready`/setters outside play mode, which is why `GunWorkbench` guards every rebuild with `is_inside_tree()` and defers with `call_deferred`. | Forum advice varies by version; the guard is in the code and observable. |

## Tier C — folklore and design common sense

Numbered so they can be cited internally and challenged later. Use for framing
only; never as evidence.

| # | Claim | Status |
|---|-------|--------|
| C1 | "Two weeks to playable" | Rule of thumb, not a measurement. It is the gate in `07-production-plan.md`, and if it slips once it is still a gate. |
| C2 | "30% of a small game's schedule is polish" | Repeated everywhere, sourced nowhere. Used only to justify reserving time, not to plan it. |
| C3 | "Wishlists accumulate over months" | Directionally right; the exact curve varies wildly by genre and by whether a demo exists. |
| C4 | "Isaac's room count is `5 + rand(0,1) + round(depth × 2.6)`" | Community arithmetic. The wiki gives a range, not a constant; `FloorplanGenerator` uses this curve as a *shape*, not a quote from a developer. |
| C5 | "Players do not read tutorials" | True often enough to design around (E-18 teaches by layout), false often enough that a single prompt is still worth keeping. |
| C6 | "Gore gets you filtered on some storefronts" | Believed widely, unverified here. If it matters, it is a store-page/age-rating question (H-11), not a design one. |

## Sources deliberately rejected

| Source | Why |
|--------|-----|
| "FPS Hands" and similar GPLv3 addons | GPLv3 is incompatible with a closed-source commercial release. |
| Freesound CC-BY-NC samples | Non-commercial clause forbids a paid game. |
| FMOD / Wwise free tiers | Revenue and title-count thresholds make them a trap for a $5 game; Godot's built-in audio is enough. |
| Ripped or "free" game assets | Obvious, and still the most common way small projects die. |

## How this list stays honest

When a new claim enters a doc, it gets a tier. When a Tier B claim becomes
load-bearing (it changes a system), it gets re-checked against a primary source
and promoted to A, or it gets demoted and the system stops depending on it.

Two rules keep the count honest:

1. **Every numbered entry is a distinct source.** A row that cites the same page
   as another row is either merged into it or removed.
2. **The counts in the header are checked against the rows,** not carried forward
   from a previous draft. If a row is added, the header changes in the same edit.

### Audit note (2026-11-30)

Rows were counted mechanically from this file: 36 Tier A rows (`A1`–`A36`), 16
Tier B rows (`B1`–`B16`), 6 Tier C rows (`C1`–`C6`), 58 total, no duplicate ids,
no gaps. No claim in this file is presented as sourced when it is Tier C: the
Tier C table is labelled folklore in both its heading and its column header, and
nothing in `02`–`07` depends on a Tier C entry as evidence.
