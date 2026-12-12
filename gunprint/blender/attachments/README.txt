Gunprint attachment exports
===========================

One glTF 2.0 file per shipped part, named by part id.

Space
  1 unit = 1 metre in the file. +X is forward, +Y is up, +Z is right. Blender
  imports glTF Y-up into its Z-up view, so there the part stands +Z up, +X
  forward and -Y to its right. The origin is the grid anchor the assembler
  places the part at (mounts keep their authored positions relative to it),
  so every file loads at the same canonical spot instead of at the cursor.

What is baked in
  Each file is the part exactly as the held gun draws it: the authored fit,
  uniform-fit scale, visual_scale and the saved visual_offset are already
  applied, and surfaces use the shared gun palette (gun_mat_body / gun_mat_dark
  / gun_mat_accent). The tactical light keeps its own emissive lens material.
  Edits therefore match the in-game silhouette 1:1.

Catalogue
  manifest.csv lists every file with its display name, cell, footprint,
  mass, mount ids, triangle and vertex counts and byte size, so a mesh open in
  Blender can be traced back to its part without launching the game. Footprint
  and cell are the effective values: 1x1 and the display name when a part
  authors neither. The file is generated from these exports and data/parts, so
  re-run it after an export:
    python tools/attachment_manifest.py            # write
    python tools/attachment_manifest.py --check    # verify it is current
  A failed, partial or incomplete export writes nothing and leaves the old
  catalogue alone; --check exits nonzero when the file no longer matches.

Regenerate after changing a wrapper
  ./tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . \
      res://tools/export_attachments.tscn

Bringing an edit back
  Replace the mesh in scenes/parts/<part_id>.tscn (or the source .glb it
  wraps) and let GunAssembler fit it again. Do not import this export as a new
  wrapper: the fit is baked into these files, so it would be applied twice.

This folder contains a .gdignore, so Godot never imports these files and
nothing in Blender (including a .blend saved here) can leak into the game's
resource pool.
