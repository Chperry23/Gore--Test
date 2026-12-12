# 07 — Production plan

The plan assumes **10–20 hours a week** (L-01 default). Every number below is
derived from that. If your real number is 8, multiply every duration by 1.75 and
read the cut list more carefully.

## 0. The shape of it

```text
 PROTOTYPE          VERTICAL SLICE        CONTENT            POLISH        SHIP
 is it fun?         can we make it?       make enough of it  make it not    put it
 2 weeks            3–4 weeks             6–8 weeks         2–3 weeks      out
```

The rule that makes this work: **you do not start the slice until the prototype
is fun.** A vertical slice of an unfun loop is an expensive way to learn nothing.

## 1. Gates

Each gate is a question with a pass/fail answer. Failing a gate means fixing it,
not continuing.

### Gate 1 — Prototype (target: end of week 2)

| Check | Pass condition |
|-------|----------------|
| Playable loop | Spawn → fight 3 rooms → pick up a part → print → swap it → fight with it |
| Grid is fun | You voluntarily built a second gun with no one asking you to |
| Feel | Shooting the starter gun for 10 seconds is not boring |
| Performance | 60 fps at 1080p with 8 enemies and 40 gibs on the weakest machine you have |
| Content rule | A fifth part was added without touching GDScript |

If the grid is not fun here, the options are: cut to 4 part classes and make
each one matter (cheap), or change the assembly model (very expensive, and the
moment to do it).

### Gate 2 — Vertical slice (weeks 3–6)

| Check | Pass condition |
|-------|----------------|
| One complete zone | Stone: 3 room templates, 2 enemies, 1 boss, a bench, a shop, a secret |
| One complete economy | Filament in, parts out, shop spend, print failure |
| One complete run | 10–12 minutes, start to boss, winnable, losable |
| Someone else plays it | A stranger finishes the slice without you explaining it |
| Art direction | It looks like a game, not a blockout |

The slice is the thing you put in a trailer and a demo. It is also the honest
measure of whether the full game is achievable.

### Gate 3 — Content complete (weeks 7–14)

3 zones × 2 floors, 24 room templates, 6 enemy types, 3 bosses, ~40 parts,
6 filaments, 3 calibers, a full economy and a save system. Nothing new after
this gate — only fixing, tuning and cutting.

### Gate 4 — Ship candidate

No crash in 10 consecutive runs; the verification script passes; 20 wishlist-scale
playtesters report no blocker; store page, demo and `THIRD-PARTY.md` are done.

## 2. MoSCoW

### Must

- Print bed = build grid; footprint drives cost, mass and space (D-004)
- One receiver, same-family multi-barrel volleys, directional bonding, the ten validation rules
- 3 part-granting pickups × 6 filament finds per run
- Isaac-shaped floors: 9×8 grid, boss on the farthest dead end, central printer/shop hub, secret
- 3 zones / 6 floors with 3 bosses
- Doom-style pressure: ammo from kills, locked rooms, telegraphs ≥ 0.3 s
- Gibs, blood decals, blood pools
- Bench UI with ghost preview and red invalid cells
- Save between floors, seed display, settings with rebinds and a shake slider
- Crash log to `user://`

### Should

- 8 room templates per zone rather than 5
- Room-level gimmick per zone (water slows, heat vents)
- Auto-named guns
- Elite variants
- Ascension modifier after the first win

### Could

- Relics (a second progression axis)
- Per-limb dismemberment
- A fourth zone
- Daily seeded run
- Workshop upload

### Won't (this version)

- Multiplayer, co-op, leaderboards
- A story campaign, dialogue, cutscenes
- Multiple barrels
- Rarity tiers or a looter-shooter loot table
- Base building, crafting trees, hunger, survival systems
- Mod API or a plugin loader
- Console ports
- Localisation beyond English (strings are `tr()`-ready regardless)

## 3. Content budget

Numbers, so that "is this enough game?" is a calculation rather than a feeling.

| Content | Target | Cost each | Notes |
|---------|--------|-----------|-------|
| Room templates | 24 (8 per zone) | 2–4 h | The biggest single line. Cut here first. |
| Enemy types | 6–9 | 6–10 h | Model, rig, 3 animations, telegraph, sounds, AI |
| Bosses | 3 | 15–20 h | Two phases each |
| Gun parts | ~40 | 1–2 h | Cheap by design — that is the point of the architecture |
| Filaments | 6 | 0.5 h | Data only |
| Props/hazards | ~12 | 1 h | Mostly from the existing kit |
| Sounds | ~120 files | — | Three-layer weapon sets dominate |

Rough total content time: **~200 hours**. At 15 h/week that is 13 weeks of
content on top of systems — which is why the cut order in §5 exists.

## 4. Weekly rhythm

| Day | Work |
|-----|------|
| Start of week | Pick the smallest thing that makes the game more fun this week |
| Every session | Commit. Run the targeted check for the code you touched; run the full gate at handoff. |
| Mid-week | Play it for 10 minutes without editing anything. Write down what annoyed you. |
| End of week | Build, export, play the export (not the editor build) |

The mid-week play test is the cheapest quality control that exists and the first
thing skipped when busy.

## 5. Cut order (decided calmly, now)

When behind, cut in this order:

1. **Room templates** 8 → 5 per zone. Costs variety, preserves feel.
2. **Enemy types** 3 → 2 per zone. Costs variety, preserves structure.
3. **Zone 3** (forge). Two zones is a smaller game, not a broken one.
4. **Bosses** 3 → 2, reusing the stone boss with a palette and a new attack.
5. **Relics, secrets, ascension.** Systems, not feel.

Never cut: the print grid, same-family multi-barrel volleys, filament trade-offs, telegraph timings,
the gore toggle, saves.

## 6. Definition of done (v1.0)

- Three zones, six floors, three bosses, a winnable 30–40 minute run
- 45 parts, 6 filaments, four ammo families (seven caliber tags), all reachable
- No crash across 10 consecutive runs
- Save/resume between floors works after a force-quit
- 60 fps at 1080p on the minimum spec you tested
- Every setting in §2 Must exists and works
- Store page, demo build, `THIRD-PARTY.md` complete
- The verification gate passes on a clean clone

## 7. Risks, ranked

| Risk | Likelihood | Damage | Mitigation |
|------|-----------|--------|------------|
| The grid is not fun | Medium | Fatal | Gate 1 exists for exactly this; two weeks, not two months |
| Room authoring eats the schedule | **High** | Serious | Budget 24, plan to ship 15, cut first |
| Gore/decals tank performance | Medium | Serious | Measure in week 1 with 40 gibs and 64 decals on screen |
| Parts feel like reskins | Medium | Serious | B-19: sound and kick before art |
| Scope creep via "cool ideas" | **High** | Fatal | The Won't list, and D-013 as precedent |
| Solo burnout | Medium | Fatal | Weekly exported build; ship something playable early |
| Licence mistake | Low | Fatal | `THIRD-PARTY.md` + the avoid list in `06` |
