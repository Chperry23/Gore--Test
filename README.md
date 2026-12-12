# Procedural Gore Prototype 1

A Godot 4 single-room sandbox that builds a humanoid ragdoll at runtime from a skinned character and
cuts dismemberment geometry out of the pose the body is actually in. No pre-fractured meshes and no
canned death animations: the physical body, the severed gibs and their cut faces are generated from
the live skinned mesh.

The back corner of the lab has a **Keemies Premies** lemonade stand with a seated clone of the target
and a brass desk bell labelled "only ring if youre alex". Shooting the bell plays an audio clip;
killing the clone cuts the clip, and `R` resets the lab, the clone and the bell together.

Behind the spawn is a **gun wall** with an assault rifle, pump shotgun, frag grenade and MAC-10-style
SMG. Rounds are not hit-scan: each one travels with drop and a tracer, so a shot lands when it
arrives. The shotgun fires nine pellets, the grenade bounces on a 2.8 s fuse, and every hit still
goes through the same `GoreDummy.apply_shot` path as the rest of the gore.

The system itself is documented in **[`systems/procedural_gore/README.md`](systems/procedural_gore/README.md)**:
rig and ragdoll builder, sever decisions, cut-cap construction, every shader, and all tuning values.

## Play it

[**Download the Windows x64 build**](https://github.com/Developing-Developer-Dudes/procedural-gore-prototype-1/releases/tag/prototype-1)
— unzip and run `ProceduralGorePrototype1.exe`. It is one self-contained file, no Godot install
required. The build is unsigned, so SmartScreen may ask for **More info → Run anyway**.

The linked `prototype-1` release predates the arsenal pass. This source tree and the locally
rebuilt `build/windows/ProceduralGorePrototype1.exe` include the gun wall and travelling rounds; the
public release will be refreshed separately.

To rebuild it from source (needs the Godot 4.7.2 export templates). The exporter does not create
its output folder, so make it first:

```bash
mkdir -p build/windows
godot --headless --path . --export-release "Windows Desktop" build/windows/ProceduralGorePrototype1.exe
```

## Run from source

Requires **Godot 4.7** (GL Compatibility renderer; the built-in one works).

Open `project.godot` in the editor once — the first open imports the meshes and builds the script
class cache — then press F5, or run from a terminal afterwards:

```bash
godot --path .
```

Main scene: `res://systems/procedural_gore/scenes/gore_test_room.tscn`. A bare `godot --path .` on a
fresh clone reports `Could not find type "GoreBone"` until that first editor open. For a headless
first run (CI), `godot --headless --path . --editor --quit` builds the same script class cache
without opening a window.

| Input | Action |
| --- | --- |
| Click window | Capture mouse (opt-in; Escape releases, leaving the window releases) |
| LMB | Fire (hold for the rifle and SMG) |
| 1 / 2 / 3 / 4 | Assault rifle / pump shotgun / frag grenade / MAC-10 |
| E | Take the rack gun under the crosshair |
| G | Gib burst |
| R | Reset the lab |
| WASD / Space | Move / jump |
| H | Toggle the help panel |

## Note on the bell audio

The bell loads its clip from a local file, not from this repository or the build: `audio_path` on the
`LemonadeStand` node is empty by default. Point it at a local MP3 to hear the bell; without that file
it rings visually and silently.

## gunprint/ — creature gore and the Elemental Keys level

A snapshot of the Gunprint project (`colas-level` work) with the visceral gore
model ported onto its creatures and Sump07, plus the Elemental Keys level.
It is its own Godot 4.7 project: open `gunprint/project.godot`, not the root one.

- Play from the title: **ELEMENTAL KEYS** button, or open
  `levels/elemental_keys/elemental_keys.tscn` and press F6.
- Command line: `godot --path gunprint -- --elemental`.
- Headless check: `godot --headless --path gunprint res://tools/elemental_probe.tscn`.

## systems/creature_gore — Sump07 in the gore lab

The creature gore model (the one ported into Gunprint) now lives here too, and
Sump07 stands in the visceral lab to the left of the guards. His suit tears
first, the muscle under it tears narrower, then bone shows; arms and legs come
off at the joint; a grenade or point-blank shotgun can burst him. Every lab
weapon hits him. R resets him with the rest of the lab.
