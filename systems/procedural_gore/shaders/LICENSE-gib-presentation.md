# Gib presentation attribution

The gib cut-face, gib blood-grime, skinned body-side cap and fitted inner-tissue
bowl (with its flattened-cylinder last resort) in this folder are original
reimplementations for this prototype. No third-party runtime addon, plugin or
mesh-cutting pack is bundled.

Technique references (MIT):

- **AR3D Mesh Tools** — AR3D / Aidan Rhoden. MIT. Mesh cleanup, separation,
  CSG slicing, volume/centre-of-mass and generated interior-surface ideas. The
  cap path in this project independently classifies the skinned triangles,
  spatially welds seam positions, chains the cut edges into loops and paths,
  triangulates them with Godot's `Geometry2D`, and builds a skinned body cap
  from the retained vertices' own bind indices and weights; no AR3D code is
  copied or loaded at runtime.
  - https://github.com/aidan-j-rhoden/mesh-tools
  - https://store.godotengine.org/asset/ar3d/mesh-tools
  - https://godotengine.org/asset-library/asset/5156

- **Godot-Destruction** — the-dunk. MIT. Real-time convex mesh destruction and
  the idea of assigning a dedicated "inside" material to newly exposed cut
  surfaces. This project applies an independent meat/fat/bone material to the
  generated gib caps, the skinned body-side cap and the fitted inner-tissue bowl.
  - https://github.com/the-dunk/Godot-Destruction

The shaders `meat_cross_section.gdshader`, `inner_tissue.gdshader` and
`gib_blood_grime.gdshader` are part of this prototype and are provided under the
same MIT terms as the reference material above. They are textureless and were
written for the GL Compatibility renderer.
