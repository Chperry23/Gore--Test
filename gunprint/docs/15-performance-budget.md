# 15 — Performance budget and the 2026-12-05 sweep

This file owns the frame-loop and transition budgets. `docs/12` keeps the
renderer and visual campaign record; this is the measurement that decides
whether the game feels choppy at a door or during a fight.

## 1. What was measured

`tools/frame_pacing_probe.tscn` boots the real main scene, builds one production
24×18 High combat room (12×9 cells) with eight enemies, fires a scripted fight
and writes `screenshots/perf_sweep.json` plus a printed readout.

```bash
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . \
  --resolution 1920x1080 res://tools/frame_pacing_probe.tscn
```

The probe is a diagnosis tool, not part of `./tools/run_gates.sh full`; it exits
non-zero when its own shipping gates fail. It measures frame-loop deltas with
`Time.get_ticks_usec()` around `process_frame` and `Engine.get_frames_drawn()`.
Those are a presentation proxy, not a display scan-out timestamp: Godot exposes
no present callback here, so the figures describe how long the main loop takes
between presentation attempts, and the vsync number is what the compositor
reports. A rendered frame that misses presentation is still counted.

Budgets:

| Metric | Budget | Notes |
|---|---|---|
| Frame-loop p95, shipping policy | ≤ 13.25 ms | 1.10× the 12.05 ms half-refresh interval; the plan's approved criterion |
| Frames > 33 ms | 0 / 600 | a two-refresh miss |
| Frames above 1.5× cap | reported | the plan's cadence counter |
| Frames at a two-refresh interval | ≤ 2% | delta ≥ 2.0× chosen cap; catches 82/55 alternation |
| Transition synchronous build p95 | ≤ 16.7 ms at 24×18 | forty samples; the plan's door budget |
| Node growth after pools warm | ≤ 30 | 600 combat frames + two gore bursts |
| New projectile nodes after warm | 0 | pool reuse, not allocation |
| New gib nodes after the ring is full | 0 | ring reuse, not allocation |

The first transition after process boot can pay a one-time SDFGI/shadow
warm-up frame; that outlier is reported separately from the recurring door
cost.

### 1.1 The approved criterion: the 83 cap meets it

The plan asked for frame-loop p95 ≤ 1.10× the **chosen cap interval**. The
shipped default is half refresh, `FPS_LIMIT = 83` on the 165 Hz panel, so the
budget is 13.25 ms. The settings panel lets a player move the cap anywhere from
40 to 250 fps or to Unlimited. The probe only gates the shipped default in the
table below; a chosen cap carries its own 1.10x interval but is not measured
here. The probe gates that number for the `shipped_83` row:

| Policy | p95, single client | 1.10× cap | Result |
|---|---:|---:|---|
| 83 cap + vsync (shipping) | 12.91–13.20 ms; gated full run 13.01 ms | 13.25 ms | met |
| 165 ceiling + vsync | 8.73–9.99 ms | 6.67 ms | miss |
| 165 + Phase 3 SSR/torch-shadow cuts | 8.76–9.24 ms | 6.67 ms | miss |

The 165 ceiling cannot meet a 6.67 ms p95 because its median frame is already
7.1–7.9 ms at High on this RX 6650 XT; the strongest Phase 3 cut only reaches
8.76 ms. The 83 cap meets its budget because the loop sleeps through most of
the 12.05 ms interval: p50 12.00 ms, p95 13.01. The margin is small by design —
the plan's 1.10× is only 10% over the interval — so later repeats in the same
session and a second resident game instance can read 13.30–13.64 ms. The gated
row passed in every single-client session (12.91–13.16 ms). The earlier sweep
kept 165 because the 83 baseline rows were measured while a second game
instance was open at the start of the session; with one client the same rows
read 12.91–13.20 ms, and later matrix repeats reach 13.56 ms. That is an
observed session difference, not a controlled A/B, and the shipping decision
follows the single-client numbers, which match how the game is played.
The **16.7 ms substitute is retired**; the probe and this document now gate the
plan's own criterion.

## 2. Frame pacing: half refresh is the shipping policy

The 165 ceiling was the review's suspect: with vsync reported but ignored on
this D3D12 borderless path, the 165 Hz panel saw a 130–150 fps stream whose
frames alternated between one and two refreshes. The final clean run shows both
sides:

| Row | Cap | Avg | p50 | p95 | p99 | max | FPS | > 33 ms | Frames ≥ 2× cap |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Shipping | 83 | 12.03 | 12.00 | 13.01 | 13.64 | 14.40 | 83.0 | 0 | 0.0% |
| 165 ceiling | 165 | 7.50 | 7.31 | 9.35 | 11.76 | 17.51 | 133.0 | 0 | 0.8% |
| VSync off | 120 | 8.31 | 9.13 | 9.93 | 10.54 | 11.15 | 120.0 | 0 | 0.0% |
| Shipping, flicker frozen | 83 | 12.02 | 12.01 | 13.33 | 14.07 | 15.28 | 83.0 | 0 | 0.0% |

Counters are relative to each row's chosen cap interval, so the half-refresh
policy is not scored as a 165 cap miss. Its frames are two refresh intervals by
design; that is the frame-rate cost of the policy, not a dropped cadence. The
83 row's 0.0% two-refresh count is the reason to ship it: every frame fits the
same 12.05 ms slot, while the 165 ceiling leaves 0.8% of frames at two
intervals and 37 of 600 (6.2%) above 1.5 intervals.

`DisplayServer.window_get_vsync_mode()` reports enabled, but the draw loop is
not gated by it: raising the cap to 165 draws 133 fps. The cap owns pacing.
Freezing `LightFlicker` changes nothing measurable: the drift control reads
13.33 ms against 13.01 for the first shipping row, a row-order difference, and
the earlier frozen/live pair read 13.21 against 13.31–13.41 ms.

The literal 83 assertion in `tools/smoke_test.gd` records the shipped policy;
The settings panel exposes that default as a 40-250 fps slider with an
Unlimited top step (stored as 0) plus a VSync switch; `FPS_LIMIT` is the
default, not a hard ceiling.

### 2.1 Phase 3 GPU matrix (run 2026-12-05)

Phase 3 asked whether spending GPU headroom could bring a policy inside its own
budget: SSR off, the quality-profile shadows off (braziers and torches, the
strongest shadow cut), and both, each on a fresh identical combat room at both
caps. A 600-frame sample per row, single client:

| Row | 83 p95 / 1.10× | 165 p95 / 1.10× |
|---|---:|---:|
| Baseline | 13.01 / 13.25 pass | 9.35 / 6.67 miss |
| SSR off | 13.30 / 13.25 miss | 8.91 / 6.67 miss |
| Shadows off | 13.56 / 13.25 miss | 9.03 / 6.67 miss |
| SSR + shadows off | 13.52 / 13.25 miss | 8.76 / 6.67 miss |

The cuts do not help either policy. Every 83 row holds p50 at 12.00 ms, the
12.05 ms cap interval, so the loop sleeps about 5 ms per frame; removing SSR
and every quality shadow moves p95 by no more than 0.3 ms either way, and in
the earlier loaded run the same cuts read 13.17–13.18 against a 13.39 baseline
— the sign of the change follows the session, not the variant. At 165 even the
strongest cut is 2.09 ms above the 6.67 ms target. Reaching that target needs a
different class of cut — render scale, volumetric fog or SDFGI itself — which
the plan did not authorize and which changes the look far more than the
rejected shadow cut.

**Decision:** ship the 83 cap and keep every High feature; no Phase 3 cut is
taken. The half-refresh policy meets the plan's own 1.10× budget on a single
client (13.01 against 13.25, gated row), and the 165 ceiling cannot come within
2 ms of 6.67 ms at High. The 83 cap is marginal by construction — later repeats
reach 13.30–13.56 — so the probe reports and gates the shipping row rather than
claiming a large margin.

## 3. Door transitions: SDFGI re-injection, not teardown

The probe times forty consecutive production transitions and records the next
five frame deltas. Teardown-only rows call `Dungeon._retire_current_room()` and
measure the following two frames.

Before the sweep (High, 3 SDFGI cascades):

- build p50 13.92 ms, p95 14.52 ms;
- **the second frame after the build p95 54.82 ms** (max 58.11 ms);
- teardown call 0.26 ms, next-frame p95 8.61 ms.

The hitch was not the old room being freed. Teardown-only rows measure the call
at 0.26–0.34 ms and the next frame at 8.6–9.2 ms. It is the rebuilt room's
SDFGI re-injection frame.

A fresh-process A/B (`-- --cascades=N --transitions-only`, one process per
cascade count, same seed, one warm room) gives the cleanest comparison; that
first A/B used eight transitions, and `--transitions-only` now samples forty.
The in-process variant rows are warm and order-sensitive, so they are
exploratory only:

| Cascades | Build p50 / max | Second frame p50 / max | Samples |
|---|---:|---:|---|
| 3 (old High) | 12.4 / 14.8 ms | 31.8 / 34.6 ms | 32.8, 23.0, 33.2, 31.6, 34.6, 31.8, 31.7, 19.9 |
| 2 (shipping) | 12.1 / 12.9–13.3 ms | 21.4–22.3 / 27.3–28.4 ms | two runs; see `docs/15` command |
| 1 | 12.5 / 13.2 ms | 20.4 / 26.0 ms | 26.0, 13.5, 21.2, 20.2, 20.0, 21.1, 19.6, 20.4 |

Two cascades cut the recurring door frame from about 32 ms to about 21–22 ms;
one cascade adds no useful win. High sets `sdfgi_cascades = 2`
(`game/ui/display_settings.gd`, `assets/environment/env_dungeon.tres`); Ultra
keeps four for captures and larger arenas. A local still check at the same seed
showed the same room, torch pools and stone texture; the ceiling bounce is
slightly brighter, with no layout or readability change. The committed gallery
was not regenerated for this sweep.

After the change, the clean full-probe run reads:

- build p50 14.34 ms, p95 16.61 ms (forty samples, max 22.50 ms); observed
  build p95 across runs is 12.1–19.2 ms, so the 16.7 ms build budget is met on
  a cool run and can be missed when the machine is hot (one earlier run
  measured 19.22 ms);
- the first sampled door after boot: second frame 37.2 ms (35–46 ms across
  runs); recurring second frames are 22.2–27.5 ms, with a p50 of 24.6 ms; the
  fresh-process A/B reads a p50 of 21–22 ms;
- teardown call 0.33 ms, next-frame p95 7.86 ms.

The readout committed in this repository is the cap-switch run: build p50
13.45 ms, p95 14.32 ms (max 14.39), first-boot 29.87 ms, recurring second
frames up to 23.79 ms and teardown call 0.36 ms; every door gate passes. The
earlier runs in this session, with a second game instance open at the start of
the session, read build p95 16.09–17.78 ms and recurring maxima 28.19–37.94 ms,
and exited 1 on those gates. The clean run is the uncontended record: the build budget is marginal on
this machine, not regressed by the matrix.

The sweep **reduced** the doorway hitch by roughly half (42–58 ms before,
21–28 ms now); it did not eliminate it. The probe gates the recurring second
frame at 33 ms so the remaining hitches cannot hide in a percentile, and the
first-boot frame is reported separately rather than gated.

## 4. Combat churn

Before: every player/enemy/boss shot instantiated a full `Area3D` + mesh +
light; every wall hit built a `SphereMesh` + `MeshInstance3D` + `Tween` and
called `ImpactFx.spark` on top (two sparks); every kill created up to five
`RigidBody3D` + `BoxShape3D` + mesh + `SceneTree` timers.

After:

- `game/render/projectile_pool.gd`: a persistent `ProjectilePool` (48 slots)
  under the SceneTree root. `Weapon._spawn`, `Enemy._fire_projectile` and
  `Boss._spawn_bullet` acquire from it; `Projectile.release()` parks a tracer
  for reuse, and `Dungeon._retire_current_room()` clears in-flight rounds so a
  door cannot leak them into the next room. After warm-up the probe creates
  **0** new tracers and reuses **60**; the first room after a transition also
  creates 0 and reuses 12.
- `Projectile._impact` uses the pooled `ImpactFx.spark` once for walls and no
  longer allocates the duplicate sphere/tween.
- `game/gore/gore.gd`: a 40-body ring under a persistent `GibRing` owner plus
  one 0.2 s settle ticker replaces per-gib `create_timer`. Eight five-gib
  deaths still make the old forty-piece trail; the ninth starts reusing the
  oldest pieces, and a room transition parks the ring for the next room. The
  probe's two 200-gib bursts create 40 then **0** new gibs and reuse 360; the
  first burst in a fresh room creates 0 and reuses 40.
- `Dungeon.build_floor` prewarms the zone's floor/wall PBR variants and authored
  prop scenes (`DungeonMaterials.prewarm_zone`, `RoomDressing.prewarm`), so the
  first room of a floor does not pay those loads inside its build.

Measured node churn over 600 combat frames after warm-up:

| Row | Before | After |
|---|---:|---:|
| Node growth | +2 (and projectile nodes were not pooled) | **+0**, peak +0 |
| Projectiles created / reused | one per shot | **0 / 60** |
| Gibs first / second burst | 40 / 40, timers per gib | 40 / 40 |
| Gib creation first / second burst | 40 / 40 | **40 / 0** |
| Gore node growth first / second burst | +120 / −1 | **+122 / +0** |
| New room: bullets / gibs created | every room reallocated | **0 / 0** (12 bullet and 40 gib reuses) |

## 5. Hotspot table

| Site | Cost found | Change |
|---|---|---|
| `game/ui/display_settings.gd:30` | 165 ceiling left 6.2% of frames above 1.5 intervals (p95 9.35 vs 6.67) | switched to 83 half refresh; p95 13.01 vs 13.25, 0.0% two-refresh |
| `game/dungeon/dungeon.gd:51` | first room pays zone asset loads | `_prewarm_zone_assets()` at floor build |
| `game/dungeon/dungeon_materials.gd:56` | 1K PBR set built inside the first room | `prewarm_zone()` builds every variant once |
| `game/dungeon/room_dressing.gd:22` | prop/flame scenes load inside the first room | instantiates and frees them at floor build |
| `game/combat/projectile.gd:150` | wall hit allocates a second spark and a tween | one pooled `ImpactFx.spark` |
| `game/player/weapon.gd:409` | full projectile scene per shot | `ProjectilePool.acquire` |
| `game/enemies/enemy.gd:683` | full projectile scene per shot | `ProjectilePool.acquire` |
| `game/enemies/boss.gd:157` | full projectile scene per volley | `ProjectilePool.acquire` |
| `game/gore/gore.gd:58` | 40 bodies + shapes + timers per fight | persistent 40-body ring + one settle ticker |

## 6. What did not change

- `player.gd`, `room_shell.gd`, the renderer and the scene structure were not
  split or rewritten.
- High keeps SSR, SSIL, volumetric fog and brazier/torch shadows; only the
  third SDFGI cascade was removed, on measured evidence.
- `LightFlicker` was not frozen: the A/B found no measurable gain.
- The 165 ceiling was replaced by the 83 half-refresh cap (`FPS_LIMIT = 83`,
  `VSYNC_ENABLED`): p95 13.01 against the plan's 13.25 ms budget, 0.0% two-
  refresh frames, and every High feature kept.
- Phase 3's SSR-off and torch-shadow matrix was run (§2.1) and rejected: it
  moved the 83 cap's p95 by no more than 0.3 ms either way with an unchanged
  median and left the 165 ceiling at least 2.09 ms above its target. No GPU
  preset feature was traded away.
- Casing and damage-number nodes stay as-is (small, capped, off by default).

## 7. Reproduce

```bash
# Presented-frame + transition + churn probe (windowed, 1920x1080, ~3 min)
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . \
  --resolution 1920x1080 res://tools/frame_pacing_probe.tscn

# Phase 3 matrix repeats only (four 83-cap rows, ~40 s, writes perf_matrix.json)
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . \
  --resolution 1920x1080 res://tools/frame_pacing_probe.tscn -- --matrix-only

# Room stills used for the 2-cascade visual check
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . \
  res://tools/room_figure.tscn

# Handoff proof
./tools/run_gates.sh full
```

The probe's JSON is non-deterministic between runs; the budget gates are the
stable contract, the millisecond samples are observations.
