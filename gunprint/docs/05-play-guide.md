# GUNPRINT — play guide

A first-person roguelike about printing your own gun, one snap-together part at a
time, in a dungeon that only opens when the room is quiet.

## Run it

Open the folder in **Godot 4.7.2** (the pinned build is in `tools/godot/`) and press **F5**.
Or from a shell:

```
tools/godot/Godot_v4.7.2-stable_win64_console.exe --path .
```

Renderer is Forward+, physics is Jolt. No assets to download, no setup step.

**Controls:** WASD moves, mouse looks, left click fires, R reloads, E interacts,
Space jumps and wall jumps, F kicks, V swings the knife, Shift dashes, Ctrl or C
crouches, T switches the camera behind the player, Esc pauses. The menu's Settings
panel has Master, Music and Effects sliders, a Frame limit slider from 40 to
250 fps with Unlimited at the top, and a VSync switch (the reference borderless
path ignores vsync; the frame limit does the pacing there). They are saved with
the rest of the options and re-applied on launch.

## In the editor

`game/main.tscn` is the whole game: a WorldEnvironment, a World node holding the
Dungeon, and a UI CanvasLayer holding Menu, HUD, Workbench, Shop, PauseMenu and
EndScreen. Open it and every screen and system is a node you can select, tweak
and press F5 on.

Everything worth touching is an authored scene under `scenes/`:

| Scene | What lives there |
| --- | --- |
| `entities/player.tscn` | capsule, camera height and FOV, the weapon instance |
| `entities/weapon.tscn` | held position, scale, fill light, muzzle flash and the `Viewmodel/Muzzle` Marker3D that spawns and aims player shots |
| `entities/viewmodel_arms.tscn` | authored gloved/armored forearms, grip pose and reload clip |
| `entities/enemy.tscn`, `entities/boss.tscn` | collision plus the creature rig slot; Quaternius GLBs are attached at runtime |
| `entities/projectile.tscn` | tracer mesh and glow light |
| `entities/pickup.tscn` | core, blueprint ring, light |
| `entities/interactable.tscn` | prompt text, one-shot flag, editor marker |
| `props/printer.tscn` | the bench filament printer: table, lit cabinet, bed, gantry, spool, collision and interaction |
| `ui/*.tscn` | every menu, the HUD, the bench layout, the shop |
| `dungeon/*.tscn` | dungeon and room roots (contents generated per floor) |

Numbers are resources, not code: `data/parts`, `data/filaments`,
`data/blueprints`, `data/loot`, `data/builds` and `data/enemies`. Each
`EnemyDef` carries health, speed, damage, telegraph time, colours, body size and
spawn tier, so retuning a thrall is a field edit.

`tools/validate_scenes.gd` loads and instantiates every scene and checks it has a
node tree — run it after moving nodes around.

## UI and type

Every screen wears `assets/ui/theme.tres`, so colour, spacing and type are one
edit instead of six. The theme defines type roles rather than per-node
overrides: `DisplayXL` for the wordmark, `DisplayL`/`DisplayM` for screen
titles, `Subtitle`, `Caption`, `HUDLabel`, `HUDHeading`, `Mono`/`MonoSmall`/
`MonoBig`/`MonoLarge` for numbers, and `PrimaryButton`/`ResumeButton` for the two
kinds of call to action. A node joins a role with `theme_type_variation`.

Three bundled OFL families carry the hierarchy: Barlow Condensed for headings,
Chakra Petch for labels and body, IBM Plex Mono for every number that changes
(health, ammo, scrap, filament, prices, stats). Icons are Lucide's stroke set,
recoloured white and modulated per widget: `heart`, `zap`, `coins`, `layers`,
`box`, `gauge`, `map`, `package`, `skull`, `printer`, `settings`. Licences and
provenance are in `THIRD-PARTY.md`; `validate_resources` fails if a font,
licence or icon goes missing, if an icon or font ships unused, or if a deleted
font leaves an `.import` behind.

The HUD is treated as a designed surface, not floating text: three translucent
`HUDFrame` panels hold vitals, ammo and the minimap, the health bar is divided
into quarter ticks, and the weapon's heat has a live `HEAT n%` readout that
shifts from blue to orange as it climbs. Bar fills scale against the authored
track rectangles, so changing the layout cannot detach the two. The bench
catalog is a 300 px left column and the print bed sits below the display, so
the two can never overlap; `smoke_test` asserts that, plus the grid's
pixel-to-cell mapping, so the geometry cannot regress silently.

## Continue and saves

A run lives in `user://gunprint_run.json`, written at four checkpoints: the start
of each floor, every floor transition, and closing the bench or the peddler.
Never mid-room, so quitting or crashing cannot restore a half-cleared fight.

The menu shows **CONTINUE** only when that file exists and parses at the current
version. Dying, winning or abandoning deletes it, so a fresh player sees a plain
START RUN.

The save holds the seed, floor, filament, scrap, kills, rooms entered, known
blueprints, the printed gun grid cell by cell, health, max health, ammo and how
many heals the run has already bought (so the peddler's price resumes where you
left it rather than resetting to the first-heal price). The
floor itself is not stored: it is regenerated from `seed + floor * 977`, which is
exactly why the resumed layout and its central hub are the ones you left. Ammo
comes back, heat and jams do not.

## Controls

| Input | Action |
| --- | --- |
| WASD | move (5.0 m/s, no sprint) |
| Shift | dash (13 m/s for 0.15 s, 1.2 s cooldown); jump during it to keep the speed |
| Space | jump; wall jump near a wall in the air (one per airtime) |
| F | kick: 2 m reach, backward recoil; one air kick per airtime; a wall kick near a wall |
| V | knife melee (also LMB when the gun is dry) |
| Ctrl / C | crouch; crouch above 6 m/s to slide |
| Mouse | look |
| LMB | fire (hold for automatic) |
| R | reload |
| E | interact (bench, chest, shop, stairs) |
| T | third-person view (shows the rigged body; press again for first person) |
| Esc | pause / close the bench |

Movement keeps momentum: a dash carries into the air instead of being clamped
back to walking speed. Hold into a wall while falling to wall slide (the fall is
capped for about a second); wall slide and wall coyote remain. **Space is a jump,
and the wall jump is back**: near a wall in the air, Space launches you away
along the same curve the wall kick uses — press into the wall for height, or away
from it for distance — once per airtime. **F kicks**: a longer boot (about 2.4 m
from the feet) with a small backward recoil on the ground and a modest nudge in
the air. You get one air kick per airtime, on its own budget, so a wall jump and
a wall kick can chain; touching the ground resets both, while a pause or controls
lock resets neither. Facing a wall in the air turns the kick into a wall kick.
The boot shoves an enemy at about 10.5 m/s for 0.26 s and puts a normal enemy
into RECOVER; heavy bosses resist, so the forge boss only takes a small nudge.
Kick damage is light (18), so it is a setup for a shot rather than a replacement
for the gun. **T** pulls the camera behind the player so the rigged body and its
walk, crouch, injured and kick animations are visible; it is the same camera, so
your shots still leave through the crosshair.
Sliding keeps its entry speed for the first 0.6 s, then scrubs speed off;
jumping out of a slide preserves it. Entering a slide adds a **1.8 m/s push**,
so a dash into a crouch is the fastest line across a room, and the push has a
**2 s cooldown** so it cannot be spammed. A slide lasts at least 0.22 s: a
crouch tap will not chatter the stance. The camera widens 4° and rolls slightly
into the slide, scaled by the Shake setting, and the slide loop pitches up and
brightens with speed. There is no sprint or stamina bar in this pass — the dash
cooldown is still the only meter, and the slide cooldown is a second, quieter
one.

Rooms have verticality now: 0.45 m steps, 0.9 m walkways, a 1.35 m crate top and
a 2.4 m mezzanine reached by stairs or a ramp. Every raised surface has a lit
route up; the floor is the fight, the middle is the flank, the top is the
sighting line.

## The run

Six floors in three zones, roughly 20 minutes if you are any good. Each floor is
an Isaac-shaped plan of rooms; **one room exists at a time** and its doors are
locked until every enemy in it is dead, which is the whole rhythm: enter, kill,
loot, choose a door. The central start room is the floor hub: the printer and
the shop are always there, so you can print and spend before or after a run of
rooms without looking for a landmark.

Enemies never spawn in the perimeter band along the walls or within five metres
of a doorway landing; boss phase-two adds use the same check. Walking through a
door therefore never drops you into a spawn pocket; the fight starts at a
readable distance.

- **Floors 2, 4 and 6** end with a boss (a huge ranged thing that speeds up and
  starts slamming at half health).
- **Floors 1, 3 and 5** end in a heavy room; clearing it reveals stairs down.
- **Blueprints** drop from chests and bosses and are sold by the peddler. They
  persist between runs — losing costs you the run, not your catalogue.
- **Filament** is the printing currency: dropped by enemies, bought with scrap.
- **Scrap** drops from every kill (a boss pays far more) and from every chest,
  and buys filament, a full heal, or an unknown blueprint.
- Each heal in a run costs more than the last: 12, then 20, 33, 54, 89 —
  `round(12 x 1.65 ^ heals already bought)`. The peddler's heal row stays on
  the shelf at the new price after a purchase, and greys out at full health so
  the first-heal price cannot be burned for nothing.

## The bench

Press E at the printer in the central spawn room (one is guaranteed on every
floor). The grid is 14 × 6 cells at 5 cm each; the compact receiver is 2×2, the
standard 3×2, the heavy 4×2 and the siege 6×3. A long handguard extends the bed
to 20 × 8.

- The bench is three container columns: a 300 px **Catalog** (grouped by class,
  with counts; presets and the mirror toggle below), a **Main** column with the
  weapon display on top and the print bed below, and a 220 px **Side** column
  (filament, stat sheet, Close). The `Hint` line stays at the bottom.
- **Weapon display:** drag to orbit 360° and pitch ±70°, wheel to zoom 0.6–2.0×,
  `R` or **Reset view** for the default three-quarter view. It reframes from the
  assembled bounds after every edit and keeps your orbit across rebuilds.
- Left click places the selected part, right click removes one. The display is a
  separate SubViewport and never eats a grid click.
- **Filament** cycles the material: each trades strength, heat resistance and
  flex against cost, print time and failure chance.
- Printing costs `cells × cost_per_cell`; cheap filament can warp the print and
  refunds half.
- Parts must share a face with the rest of the gun, anything the build cannot
  support turns red, and **Print & equip** is disabled until the build is valid.
- Bonds are directional: each catalog row names the side it mounts on ("9mm
  Barrel (Short)  3x1 · pistol · R"), the ghost outline marks the edge that
  bonds, and a rejected part says which way to move it. A part that is merely
  touching with the wrong edge does not bond.
- The compensator is the one exception: it screws onto the barrel's front even
  though the barrel lists only its rear mount. Nothing else bonds there.
- The catalog scrolls and the three columns are container layout, so the panels
  cannot overlap or leave the window at any resolution.

Eight parts are known at the start (standard receiver, 9mm short barrel,
9mm stick magazine, full-auto trigger, angled grip, compensator, flash hider,
wire brace); the other thirty-seven — three more receiver tiers, six pistol/rifle/shotgun
barrels, the launcher, eight feeds, a long handguard, an optic, a match trigger
and the pack furniture — are found.

## What is verified

For iteration, use `./tools/run_gates.sh fast movement` (or the matching fast
check for the area you changed). Run the timed full proof once at handoff:

```
./tools/run_gates.sh full
```

The playthrough also asserts movement and combat risk, not only the run flow:
bench print and scrap, shop open/buy/close, all six floors, win and loss. Six
enemy cases put a melee thrall against each raised archetype plus the boss
floor. Three player cases drive the real controller onto the 0.45 m dais, the
0.45 -> 0.9 m chain and the 2.4 m mezzanine, then walk the balcony stair
back down. A steering case
checks the enemy's side and flip clear inside a lane between two blocks, that it
keeps a measured 0.38 m off both, and that it reaches contact. All counts
include those checks.

The individual gates and their current counts are:

```
godot --headless --path . -s res://tools/validate_resources.gd   # 457 checks
godot --headless --path . --script res://tools/blueprint_check.gd # 1 check
godot --headless --path . -s res://tools/validate_scenes.gd      # 77 checks
godot --headless --path . res://tools/smoke_test.tscn            # 410 checks
godot --headless --path . res://tools/playthrough_test.tscn      # 78 checks
godot --path . res://tools/visual_test.tscn -- --no-capture      # screenshots
godot --headless --path . res://tools/ammo_probe.tscn           # 39 ammo checks
godot --headless --path . res://tools/bench_stage_probe.tscn    # 62 stage checks
./tools/run_gates.sh fast docs                                  # 357 doc checks
# presented-frame / transition / churn probe (not part of full; docs/15)
godot --path . --resolution 1920x1080 res://tools/frame_pacing_probe.tscn
```

The doc verifier reads the retained run evidence from `RUNS_DIR` (default
`/tmp/final2`); verification logs stay outside the project. Set `RUNS_DIR` to
another retained run set when comparing a different campaign.

The playthrough boots the real main scene, prints a build at the bench, buys from
the shop, clears all six floors through the same signals the game uses, checks the
win screen, then dies on purpose and checks the loss screen. It also builds one
room per raised-geometry archetype plus the boss floor and asserts a melee enemy
reaches contact across the geometry: the straight line must be obstructed and the
walked path must show a real detour. The visual pass
writes `screenshots/*.png` so the rendering can actually be looked at.

## Honest gaps

- **Floor geometry is generated, not hand-placed.** `room.tscn` is a root with a
  coordinator script: `room_shell.gd` builds the floor tiles, walls, doorway
  triggers and gates; `room_dressing.gd` builds the props, torches and KayKit
  furniture; `room_content.gd` builds the enemies, stations, chest and stairs.
  Nine authored `RoomTemplate` resources (`data/rooms/`) choose footprint, prop
  family and lighting, but the geometry is still assembled in code. You can edit
  a template without dragging a room around. The filament printer is authored
  (`scenes/props/printer.tscn`) and instanced by the room content; the shop,
  chest and exit are generated in `room_content.gd`. The floor and wall variants
  are batched into a few `MultiMesh`
  draw calls and share one static body, so rebuilding a room does not create a
  body and material per tile; the props stay individual nodes because they are
  the parts the player sees up close and interacts with. Props are anchored by
  their mesh AABB and get a box collider from those same bounds, so solid
  dressing (table, crate, barrel, vase, statue) is solid where it is drawn and
  oversized kit pieces are fitted under the ceiling.
  A room is rebuilt on every visit, so the cleared set travels with it: walking
  back in builds the furniture and the stairs but not the fight or the barred
  gates.
- **No save migration.** `SAVE_VERSION` in `game/autoload/game_state.gd` is checked
  and any other version is rejected, which costs the player their run instead of
  loading a gun with missing fields. A migration step is the right fix once the
  format actually changes.
- **Saves survive only clean quits.** The file is written at checkpoints, so a
  crash between checkpoints loses progress back to the last one.
- **Two widgets are drawn canvases.** The bench grid (`game/ui/grid_canvas.gd`)
  and the minimap/crosshair (`game/ui/minimap.gd`, `crosshair.gd`) paint
  themselves; their rects and colours are exported fields in their scenes, but
  their cells are not individual nodes. The minimap redraws only when the plan,
  the visited/cleared sets, the current cell, the arrival door or the room
  instance changes, so a quiet frame costs no canvas work. It marks the doorways
  of the room you are in, tinting the one you came through.
- **Enemy and boss art is a small CC0 creature set** (rat, frog, wasp,
  spider). Ground rigs take their collision capsule from `data/enemies/*.tres`,
  so a swapped model can drift from its box. Hovering rigs (`EnemyModels.HOVER`)
  fit their capsule to the rendered mesh and hold their altitude instead of
  falling to the floor, because the wasp is modelled around its flight centre.
- **Audio is sampled** (CC0 music, ambience and SFX) on real buses. The director
  lives in `game/autoload/sfx.gd`; volume settings persist in the meta save and
  are applied on load. Fourteen files still lack a preserved artist name; the
  licence is CC0, but the attribution gap is listed in `THIRD-PARTY.md` and
  `docs/08-review-provenance.md`.
- **Continue resumes the last between-floor checkpoint.** The save is written to
  `user://gunprint_run.json`, is offered only while a run is suspended, and is
  deleted when the run ends.
- **Balance has not been playtested by a human.** The tests prove the systems run
  and connect; they do not prove the sixth floor feels fair.
