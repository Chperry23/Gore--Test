"""Inspect the guard model and one animation clip before conversion.

Run headless:
  blender -b -P tools/rig/inspect_guard.py -- <guard.fbx> <clip.fbx>
"""

import sys

import bpy


def summarize(label):
    print("=== %s ===" % label)
    for obj in bpy.context.scene.objects:
        print("obj", obj.name, obj.type, "scale", tuple(round(v, 4) for v in obj.scale))
        if obj.type == "ARMATURE":
            bones = [b.name for b in obj.data.bones]
            print("  bones", len(bones), bones[:6], "...", bones[-3:])
            if obj.animation_data:
                act = obj.animation_data.action
                print("  action", act.name if act else None)
                if act:
                    print("  frame_range", tuple(act.frame_range), "slots", len(getattr(act, "slots", [])))
        if obj.type == "MESH":
            print("  verts", len(obj.data.vertices), "materials",
                  [m.name if m else None for m in obj.data.materials])
            print("  dims", tuple(round(v, 3) for v in obj.dimensions))
    for img in bpy.data.images:
        print("image", img.name, img.size[:], img.filepath)


argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=argv[0], automatic_bone_orientation=True)
summarize("GUARD")

if len(argv) > 1:
    before = set(bpy.data.objects)
    bpy.ops.import_scene.fbx(filepath=argv[1], automatic_bone_orientation=True)
    for obj in bpy.context.scene.objects:
        if obj not in before and obj.type == "ARMATURE":
            act = obj.animation_data.action if obj.animation_data else None
            print("CLIP armature", obj.name, "bones", len(obj.data.bones))
            print("CLIP action", act.name if act else None, tuple(act.frame_range) if act else None)
            clip_bones = [b.name for b in obj.data.bones]
            print("CLIP first bones", clip_bones[:6])
