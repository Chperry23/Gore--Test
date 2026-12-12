"""Build the player character GLB from the Mixamo guard rig and clip FBXs.

Run headless from the project root:
  blender -b -P tools/rig/build_guard_glb.py -- \
      assets/characters/guard/source/Guard.fbx \
      assets/characters/guard/source/clips \
      assets/characters/guard/textures \
      assets/characters/guard/security_guard.glb

Every clip FBX is imported, its action is pushed onto an NLA track of the guard
armature (named after the clip), the temporary import is deleted, and the guard
is exported with one glTF animation per NLA track. Bone names are identical
(Mixamo), so no retargeting pass is needed.
"""

import os
import sys

import bpy

argv = sys.argv[sys.argv.index("--") + 1:]
GUARD_FBX, CLIPS_DIR, TEX_DIR, OUT_GLB = argv[:4]

# Stable animation names, keyed by the downloaded file stem.
CLIP_NAMES = {
    "Standard Walk": "walk_standard",
    "Walk Forward": "walk_forward",
    "Walk In Circle": "walk_circle",
    "Walking Backwards": "walk_back",
    "Start Walking": "walk_start",
    "Start Walking Backwards": "walk_start_back",
    "Crouch Walk Forward": "crouch_forward",
    "Crouch Walk Back": "crouch_back",
    "Crouch Walk Left": "crouch_left",
    "Crouch Walk Right": "crouch_right",
    "Rifle Crouch Walk": "rifle_crouch_walk",
    "Rifle Walk To Stop": "rifle_walk_stop",
    "Injured Walk": "injured_walk",
    "Injured Walking": "injured_walking",
    "Injured Walk Backwards": "injured_walk_back",
    "Kicking": "kick",
}

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=GUARD_FBX, automatic_bone_orientation=True)
armature = next(o for o in bpy.context.scene.objects if o.type == "ARMATURE")
if armature.animation_data:
    armature.animation_data_clear()

# The FBX points at the exporter's temp skin folder. Re-link every guard image
# to the textures we actually ship, then reload so the export embeds pixels.
textures = {f.lower(): f for f in os.listdir(TEX_DIR)}
for image in bpy.data.images:
    stem = os.path.splitext(os.path.basename(image.name))[0].lower()
    for lower, filename in textures.items():
        if lower.startswith(stem) or stem.startswith(os.path.splitext(lower)[0]):
            image.filepath = os.path.join(TEX_DIR, filename)
            image.reload()
            print("relinked", image.name, "->", filename)
            break
    else:
        print("WARNING: no texture for", image.name, image.filepath)

if not armature.animation_data:
    armature.animation_data_create()

tracks = []
for filename in sorted(os.listdir(CLIPS_DIR)):
    stem, ext = os.path.splitext(filename)
    if ext.lower() != ".fbx":
        continue
    name = CLIP_NAMES.get(stem, stem.lower().replace(" ", "_"))
    before = set(bpy.context.scene.objects)
    bpy.ops.import_scene.fbx(filepath=os.path.join(CLIPS_DIR, filename),
                             automatic_bone_orientation=True)
    imported = [o for o in bpy.context.scene.objects if o not in before]
    clip_arm = next(o for o in imported if o.type == "ARMATURE")
    action = clip_arm.animation_data.action if clip_arm.animation_data else None
    if action is None:
        print("WARNING: no action in", filename)
        continue
    action.name = name
    action.use_fake_user = True
    track = armature.animation_data.nla_tracks.new()
    track.name = name
    strip = track.strips.new(name, int(action.frame_range[0]), action)
    strip.name = name
    if hasattr(strip, "action_slot") and len(action.slots):
        strip.action_slot = action.slots[0]
    tracks.append((name, tuple(round(v, 1) for v in action.frame_range)))
    print("clipped", filename, "->", name, action.frame_range)
    for obj in imported:
        bpy.data.objects.remove(obj, do_unlink=True)

bpy.context.view_layer.update()
bpy.ops.export_scene.gltf(
    filepath=OUT_GLB,
    export_format="GLB",
    export_yup=True,
    export_apply=False,
    export_animations=True,
    export_animation_mode="NLA_TRACKS",
    export_force_sampling=True,
    export_optimize_animation_size=False,
    export_anim_single_armature=True,
)
print("EXPORTED", OUT_GLB, "animations", tracks)
