class_name VisceralFlinchModifier
extends SkeletonModifier3D

## Additive hit reactions layered on top of the animated (or frozen) pose.
## Each kick is a short damped rotation of one bone, so a standing body visibly
## jerks from the impact and springs back. Modifier output is not written back
## into the stored pose, so a paused animation never drifts.

const KICK_LIFE := 0.55

var _kicks: Array[Dictionary] = []


func kick(bone_idx: int, local_axis: Vector3, amplitude: float) -> void:
	if bone_idx < 0 or local_axis.length_squared() < 0.0001:
		return
	if _kicks.size() >= 24:
		_kicks.remove_at(0)
	_kicks.append({"bone": bone_idx, "axis": local_axis.normalized(), "amp": amplitude, "t": 0.0})


func clear_kicks() -> void:
	_kicks.clear()


func _process_modification_with_delta(delta: float) -> void:
	var sk := get_skeleton()
	if sk == null or _kicks.is_empty():
		return
	for i in range(_kicks.size() - 1, -1, -1):
		var k: Dictionary = _kicks[i]
		var t := float(k["t"]) + delta
		k["t"] = t
		if t >= KICK_LIFE:
			_kicks.remove_at(i)
			continue
		var attack := clampf(t / 0.025, 0.0, 1.0)
		var angle := float(k["amp"]) * attack * exp(-t * 7.5) * cos(t * 15.0)
		var b := int(k["bone"])
		sk.set_bone_pose_rotation(b, sk.get_bone_pose_rotation(b) * Quaternion(k["axis"], angle))
