class_name CreatureSeverModifier
extends SkeletonModifier3D
## Collapses severed bones after the animation pose is applied, so a leg that
## has come off stays gone while the run cycle keeps animating the rest. The
## stump cap on the parent bone covers the collapsed joint.

var severed: PackedInt32Array = []


func _process_modification_with_delta(_delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null:
		return
	for bone in severed:
		skeleton.set_bone_pose_scale(bone, Vector3.ONE * 0.0001)
