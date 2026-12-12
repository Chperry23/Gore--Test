# 06 — Toolchain and licence matrix

## 1. Verified toolchain

| Tool | Version | Verified how | Notes |
|------|---------|--------------|-------|
| Godot | **4.7.2-stable** (`ed1daf0bf`) | `--headless --version` returned `4.7.2.stable.official.ed1daf0bf` | Downloaded to `tools/godot/`, gitignored, reproducible via `project.godot` features |
| Renderer | Forward+ | `project.godot` + headless run | Required for decals, instancing, `z_clip_scale` |
| Physics | Jolt Physics | `project.godot` + headless run printed `physics: Jolt Physics` | Built into Godot 4.4+ |
| Blender import | **disabled** | `filesystem/import/blender/enabled=false` | No Blender on this machine; `.blend` and `.fbx` are skipped by the extractor |
| Python | 3.x (system) | used by `tools/extract_kit.py` | Only for asset extraction, not a runtime dependency |

Godot is downloaded, not installed. The project folder is self-contained: the
engine lives in `tools/godot/`, ignored by git, and a fresh clone re-fetches it
with the same URL.

## 2. Licence matrix — what ships

| Asset | Licence | Attribution required? | Commercial? | Used for |
|-------|---------|-----------------------|-------------|----------|
| Godot Engine 4.7.2 | MIT | No (licence file included with exports) | Yes | The engine |
| *Updated Modular Dungeon* (Quaternius) | **CC0 1.0** | No | Yes | Floors, walls, arches, stairs, props, traps |
| *Dungeon Remastered* (KayKit / Kay Lousberg) | **CC0 1.0** | No | Yes | Standing torches, banners, barrels, rubble as editor prefabs |
| Quaternius *Modular Sci-Fi Guns* | **CC0 1.0** | No | Yes | 21 separate modular parts wrapped per grid part; seven assembled guns kept as reference only |
| Quaternius *Easy Enemies* | **CC0 1.0** | No | Yes | Rat, frog, wasp, spider creatures |
| OpenGameArt *Animated Fire* (BenHickling) | **CC0 1.0** | No | Yes | Torch flame frames |
| Poly Haven stone/metal/wood PBR sets (Rob Tuytel, Amal Kumar) | **CC0 1.0** | No | Yes | Triplanar dungeon floor, wall, ceiling, prop and gate materials |
| Juhani Junkala chiptunes | **CC0 1.0** | No | Yes | Menu, dungeon, boss music |
| OpenGameArt / Kenney CC0 samples | **CC0 1.0** | No | Yes | Weapon, impact, UI, printer, ambience |
| KayKit *Adventurers* | CC0 | No | Yes | Optional extra characters |
| Fonts (chosen at I-18) | OFL / CC0 | Sometimes (OFL keeps the font name) | Yes | UI |

Everything shipped is CC0, MIT, OFL-1.1 or ISC. That is not an accident: a
$4.99 game with a licence mistake is a $4.99 game that gets delisted.

## 3. The avoid list

| Thing | Why avoid | Alternative |
|-------|-----------|-------------|
| **GPLv3 addons** (e.g. "FPS Hands") | GPLv3 is incompatible with a closed-source paid release; linking forces you to open the game | Write the 40 lines yourself, or use an MIT addon |
| **Freesound CC-BY-NC** | Non-commercial clause forbids a paid game, even at $4.99 | Kenney, Sonniss |
| **FMOD / Wwise free tiers** | Revenue and title-count thresholds turn into a bill or a rewrite later | Godot's built-in audio buses |
| **Asset-store "free" packs with unclear provenance** | The most common takedown cause for small games | Only CC0 sources with a licence file |
| **Steam Workshop integration now** | Needs a partner account and a review process; parked per D-013 | Data model stays open |
| **Blender-dependent `.blend` files** | Godot needs a configured Blender binary; a machine without one silently fails imports | Extract OBJ/FBX and let Godot import those |
| **`.fbx` from the same kit** | Same reason as above; OBJ covers 47/47 models | OBJ |
| **GdUnit4 today** | v6.2 covers 4.7.1; the 4.7.x branch is `master`. Adding a test framework before there is logic to test is backwards | The headless verification script already in `tools/` |

## 4. Optional addons, with version facts

Only if a need appears. None are installed.

| Addon | Version that fits 4.7 | Licence | When it earns its place |
|-------|----------------------|---------|-------------------------|
| GdUnit4 | v6.2 (4.7.1), `master` (4.7.x) | MIT | When there is game logic with branches worth testing, not data |
| LimboAI | 1.8.1 (built for 4.7.2) | MIT | If enemy AI outgrows a simple state machine |
| Beehave | 2.10+ (needs 4.5+) | MIT | Behaviour trees, lighter than LimboAI |
| Phantom Camera | 0.12 (needs 4.4+) | MIT | Boss cameras, death cam, screenshake |
| GodotSteam | 4.23.2 (needs 4.20+ for 4.7) | MIT | Only for achievements/cloud; Workshop parked |

Note on GodotSteam: 4.7 renamed `callable_method_pointer.h`, which broke older
versions. 4.20+ is the floor, 4.23.2 is the current fit.

## 5. Project configuration decisions, in one place

```ini
[application]
config/features = ("4.7", "Forward Plus")

[display]
window/size/viewport_width = 1280
window/size/viewport_height = 720
window/size/window_width_override = 1920
window/size/window_height_override = 1080
window/stretch/mode = "canvas_items"

[filesystem]
import/blender/enabled = false

[physics]
3d/physics_engine = "Jolt Physics"

[rendering]
renderer/rendering_method = "forward_plus"
anti_aliasing/quality/msaa_2d = 1
anti_aliasing/quality/msaa_3d = 2
anti_aliasing/quality/screen_space_aa = 0
anti_aliasing/quality/use_taa = false
scaling_3d/mode = 0
scaling_3d/scale = 1.0
```

The 1280×720 viewport is the authored UI layout; the 1920×1080 window override
and 1.0 3D scale mean the framebuffer renders at 1080p while absolute UI offsets
keep their intended size. Quality and AA are runtime policies in
`game/ui/display_settings.gd`, so a preset change does not rewrite the project.
Every authored setting still gets a line in `05-decisions-log.md`, or it does
not exist.

## 6. Build and check commands

```bash
GODOT=./tools/godot/Godot_v4.7.2-stable_win64_console.exe

# one-time / after adding assets
$GODOT --headless --path . --import

# regenerate the dungeon MeshLibrary
$GODOT --headless --path . -s res://tools/build_meshlibrary.gd

# regenerate starter content (destructive for data/parts etc.)
$GODOT --headless --path . -s res://tools/make_seed_assets.gd

# THE GATE: run before every commit touching data/ or resource_defs/
$GODOT --headless --path . -s res://tools/validate_resources.gd
```

Exit code 0 is pass. The gate prints one `PASS`/`FAIL` line per check and a
final count.

## 7. When to revisit this file

- A Godot version change (planned: never during the project).
- Any new asset pack, before it enters `assets/`.
- Any addon, before it enters `addons/`.
- Before the store page goes live: re-read §2 and make sure every shipped asset
  appears in `THIRD-PARTY.md`.
