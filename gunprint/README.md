# Gunprint

Print, assemble and fire modular guns inside a procedurally generated dungeon.

You print parts at a station, bolt them onto a grid by their real mounts, and
take the result into the next floor. Four receivers combine with barrels, feeds,
optics, grips, stocks and muzzle devices into wildly different weapons; enemies
and a two-phase boss answer with the same rules.

Built with **Godot 4.7.2** (Forward+, Jolt physics). In development.

## Run it

The engine is not committed — `tools/godot/` is gitignored. Download the
**4.7.2-stable** Windows builds from
[godotengine/godot releases](https://github.com/godotengine/godot/releases) and
put both into `tools/godot/`:

- `Godot_v4.7.2-stable_win64.exe` — the editor, launched by `Open Editor.cmd`
- `Godot_v4.7.2-stable_win64_console.exe` — the console build every command below uses

```bash
# Play. The console build prints its log to this terminal.
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --path .

# Edit, if you are not double-clicking Open Editor.cmd in the project root.
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --editor --path .
```

The main scene is `game/main.tscn`. `docs/11-editor-guide.md` is the scene map.

No export preset is committed: `export_presets.cfg` is gitignored, so this
repository is the project itself rather than a packaged executable.

## Check it

```bash
./tools/run_gates.sh full
```

Six checks: smoke, playthrough, resource validation, scene validation, blueprint
assembly and the docs verifier. Current counts live in
[`docs/05-play-guide.md`](docs/05-play-guide.md); the runner asserts them, so a
shortened suite cannot pass as a full one. For iteration use
`./tools/run_gates.sh fast {movement|data|scenes|docs}`.

## Layout

| Path | What lives there |
|---|---|
| `game/` | Runtime code: main loop, player, gun assembly, weapons, enemies, UI |
| `scenes/` | Authored scenes, including one visual wrapper per part in `scenes/parts/` |
| `data/` | `PartDef`, enemy, boss and room data as `.tres` |
| `resource_defs/` | The resource scripts every `data/` file points at |
| `assets/` | Art, audio, UI theme, materials and the compiled dungeon mesh library |
| `levels/`, `workbench/` | The floorplan generator demo and the standalone editor benches |
| `tools/` | Probes, validators, the gate runner and the exporters below |
| `blender/` | Blender-facing exports (see below) |
| `docs/` | Design, production and provenance record |
| `reference/`, `screenshots/` | Source packs kept for provenance, and capture output used by the docs |

## Blender attachment exports

[`blender/attachments/`](blender/attachments/) holds one glTF 2.0 file per
shipped part, 45 in all: the exact held-gun silhouette with the authored fit,
uniform-fit scale, visual scale and saved offset already baked in, in metres,
+X forward, origin on the grid anchor. The folder carries a `.gdignore`, so Godot
never imports it and a `.blend` saved there cannot leak into the resource pool.

[`manifest.csv`](blender/attachments/manifest.csv) maps every file to its
display name, cell, footprint, mass, mounts and mesh counts.

```bash
# Re-export after changing a wrapper
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . \
    res://tools/export_attachments.tscn

# Refresh the catalogue, or check it still matches the files
python tools/attachment_manifest.py
python tools/attachment_manifest.py --check

# Rebuild the rounded pistol slide meshes (assets/guns/custom/receiver_slide_*.tres)
./tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . \
    -s res://tools/make_slide_mesh.gd
```

[`blender/attachments/README.txt`](blender/attachments/README.txt) owns the
details: the axes as Blender displays them, and how an edit comes back — replace
the mesh in `scenes/parts/<part_id>.tscn` and let `game/player/gun_assembler.gd`
fit it. Do not import these baked files as a new wrapper, or the fit is applied
twice.

## Third-party material

[`THIRD-PARTY.md`](THIRD-PARTY.md) is the licence manifest for everything on
disk: CC0 art packs, the engine, and the two items with caveats (the CC-BY-SA
Polygonal weapon pack and the player body rig with unverified provenance).
