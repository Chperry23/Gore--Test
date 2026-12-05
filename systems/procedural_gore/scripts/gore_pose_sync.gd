class_name GorePoseSync
extends RefCounted

## Owns pose inspection, the built-pose snapshot and the skeleton writeback.
## The facade supplies the rig and exposed pose tuning; this class neither
## creates bodies nor owns damage.

const POSE_TRAVEL_LIMIT_METERS := 6.0
## Import prefix of a Mixamo export. Clip files and the guard mesh both write
## bones as `mixamorig:Name_NN`; every table is keyed by the plain name.
const MIXAMO_PREFIX := "mixamorig"

var _skeleton: Skeleton3D
var _animation_player: AnimationPlayer
var _idle_animation: StringName
var _idle_pose_seconds: float
var _idle_arm_drop_degrees: float
var _physical_bones: Callable
var _ragdoll_active: Callable
var _clear_ragdoll: Callable
var _rebuild_ragdoll: Callable
var _idle_root_bone: StringName
var _rest_global_poses: Array[Transform3D] = []


func _init(
	skeleton: Skeleton3D,
	animation_player: AnimationPlayer,
	idle_animation: StringName,
	idle_pose_seconds: float,
	idle_arm_drop_degrees: float,
	physical_bones: Callable,
	ragdoll_active: Callable,
	clear_ragdoll: Callable,
	rebuild_ragdoll: Callable,
	idle_root_bone: StringName = &"Hips"
) -> void:
	_skeleton = skeleton
	_animation_player = animation_player
	_idle_animation = idle_animation
	_idle_pose_seconds = idle_pose_seconds
	_idle_arm_drop_degrees = idle_arm_drop_degrees
	_physical_bones = physical_bones
	_ragdoll_active = ragdoll_active
	_clear_ragdoll = clear_ragdoll
	_rebuild_ragdoll = rebuild_ragdoll
	_idle_root_bone = idle_root_bone


func idle() -> void:
	_pose_idle()


func capture_snapshot() -> void:
	_capture_pose_snapshot()


func restore_snapshot() -> void:
	_restore_pose_snapshot()


func normalize_bone_names() -> void:
	_normalize_skeleton_bone_names()


func current_bone_pose(bone_idx: int) -> Transform3D:
	return _current_bone_pose(bone_idx)


func sync_visual_skeleton() -> void:
	_sync_visual_skeleton()


func _pose_idle() -> void:
	if _animation_player and _animation_player.has_animation(_idle_animation):
		var idle := _animation_player.get_animation(_idle_animation)
		# The Sketchfab male ships one baked "animation" that is a single
		# frame of the bind pose. It poses nothing, so it only counts when
		# it actually has time on it.
		if idle != null and idle.length > 0.05:
			_animation_player.play(_idle_animation)
			_animation_player.seek(minf(_idle_pose_seconds, idle.length), true)
			_animation_player.pause()
			return
	_normalize_skeleton_bone_names()
	_relax_arms()


## Seats a freshly spawned dummy: drops the hips by `drop` metres in world
## space, bends the legs like a chair, then rebuilds the hitbox, the reset
## snapshot and the ragdoll from that pose. A prop calls this once after
## adding the dummy; the clone then resets back into the chair.
func pose_seated(drop: float) -> void:
	_clear_ragdoll.call()
	if _skeleton == null:
		return
	var hips := _skeleton.find_bone(_idle_root_bone)
	if hips < 0:
		# A rig without the profile's idle root cannot sit; hand back a
		# standing clone with a working hitbox rather than one with none.
		_rebuild_ragdoll.call()
		return
	var world_scale := maxf(_skeleton.global_transform.basis.get_scale().y, 0.000001)
	var hips_rest := _skeleton.get_bone_rest(hips)
	_skeleton.set_bone_pose_position(
		hips, hips_rest.origin + Vector3(0.0, -drop / world_scale, 0.0)
	)
	for side in ["Left", "Right"]:
		var thigh := _skeleton.find_bone(StringName(side + "UpLeg"))
		if thigh >= 0:
			var rest := _skeleton.get_bone_rest(thigh)
			_skeleton.set_bone_pose_rotation(
				thigh,
				rest.basis.get_rotation_quaternion()
					* Quaternion(Vector3(1.0, 0.0, 0.0), -PI * 0.5)
			)
		var shin := _skeleton.find_bone(StringName(side + "Leg"))
		if shin >= 0:
			var rest := _skeleton.get_bone_rest(shin)
			_skeleton.set_bone_pose_rotation(
				shin,
				rest.basis.get_rotation_quaternion()
					* Quaternion(Vector3(1.0, 0.0, 0.0), PI * 0.5)
			)
	_skeleton.force_update_all_bone_transforms()
	_rebuild_ragdoll.call()


## The one bone-name rule. A Mixamo export names bones `mixamorig:Name_NN`
## (FBX) or `mixamorig_Name_NN` (glTF), and every table here is keyed by the
## plain bone name, so the prefix and the numeric suffix are stripped by this
## rule alone. The skeleton renamer and the clip merge both call it, so a clip
## track path cannot disagree with the bone it names.
static func normalize_bone_name(raw_name: String) -> String:
	if not raw_name.begins_with(MIXAMO_PREFIX):
		return raw_name
	var plain := raw_name.substr(MIXAMO_PREFIX.length())
	while plain.begins_with("_") or plain.begins_with(":"):
		plain = plain.substr(1)
	var cut := plain.rfind("_")
	if cut > 0 and plain.substr(cut + 1).is_valid_int():
		plain = plain.substr(0, cut)
	return plain


## Renames a rig's imported Mixamo bones to their plain names, so the tables,
## the merged clip tracks and every lookup agree. The pose sync and the
## player's body both call this one rule.
static func normalize_skeleton_bones(skeleton: Skeleton3D) -> void:
	if skeleton == null:
		return
	for idx in skeleton.get_bone_count():
		var raw := String(skeleton.get_bone_name(idx))
		var plain := normalize_bone_name(raw)
		if plain != raw:
			skeleton.set_bone_name(idx, StringName(plain))


## Renames a rig's bones to the plain form the tables and clips use. The
## model's pieces are baked onto one canonical index-bound skin by `GoreRig`
## first, so renaming bones here cannot break a skin's named binds.
static func normalize_rig(_root: Node, skeleton: Skeleton3D) -> void:
	if skeleton == null:
		return
	normalize_skeleton_bones(skeleton)


func _normalize_skeleton_bone_names() -> void:
	normalize_rig(_skeleton.get_parent(), _skeleton)


## A Mixamo bind pose is a T-pose: the arms stick straight out, which reads as
## a coat hanger rather than a body. The shoulders are dropped once into a
## relaxed A-pose, and because the reset snapshot is captured after this, the
## pose is the one every reset restores.
func _relax_arms() -> void:
	if _skeleton == null:
		return
	var drop := deg_to_rad(_idle_arm_drop_degrees)
	for side in ["Left", "Right"]:
		var arm := _skeleton.find_bone(StringName(side + "Arm"))
		if arm < 0:
			continue
		var sign := 1.0 if side == "Left" else -1.0
		var rest := _skeleton.get_bone_rest(arm).basis.get_rotation_quaternion()
		_skeleton.set_bone_pose_rotation(
			arm,
			rest * Quaternion(Vector3(0.0, 0.0, 1.0), sign * drop)
		)


## Remembers the pose the rig is standing in. Reset writes this back, which is
## the only way a target returns to exactly where it started: the animation
## player is paused for the whole ragdoll and will not re-apply it.
func _capture_pose_snapshot() -> void:
	_rest_global_poses.clear()
	for bone_idx in _skeleton.get_bone_count():
		_rest_global_poses.append(_skeleton.get_bone_global_pose(bone_idx))


func _restore_pose_snapshot() -> void:
	if _rest_global_poses.size() != _skeleton.get_bone_count():
		return
	for bone_idx in _skeleton.get_bone_count():
		_skeleton.set_bone_global_pose(bone_idx, _rest_global_poses[bone_idx])
	_skeleton.force_update_all_bone_transforms()


func _current_bone_pose(bone_idx: int) -> Transform3D:
	if not _ragdoll_active.call():
		return _skeleton.get_bone_global_pose(bone_idx)
	var bones: Dictionary = _physical_bones.call()
	var physical_bone: GoreBone = bones.get(String(_skeleton.get_bone_name(bone_idx)))
	if physical_bone and is_instance_valid(physical_bone):
		var bone_pose := _physical_pose_in_skeleton_space(physical_bone)
		if _pose_is_sane(bone_pose, bone_idx):
			return bone_pose
		return _rest_pose_of(bone_idx)
	# Fingers and toes have no body; make them follow the nearest simulated
	# ancestor rigidly.
	var ancestor_idx := _skeleton.get_bone_parent(bone_idx)
	while ancestor_idx >= 0:
		var ancestor_bone: GoreBone = bones.get(
			String(_skeleton.get_bone_name(ancestor_idx))
		)
		if ancestor_bone and is_instance_valid(ancestor_bone):
			var ancestor_pose := _physical_pose_in_skeleton_space(ancestor_bone)
			var ancestor_delta := (
				ancestor_pose * _skeleton.get_bone_global_rest(ancestor_idx).affine_inverse()
			)
			var follow_pose := ancestor_delta * _skeleton.get_bone_global_rest(bone_idx)
			if _pose_is_sane(follow_pose, bone_idx):
				return follow_pose
			return _rest_pose_of(bone_idx)
		ancestor_idx = _skeleton.get_bone_parent(ancestor_idx)
	return _rest_pose_of(bone_idx)


func _rest_pose_of(bone_idx: int) -> Transform3D:
	if bone_idx >= 0 and bone_idx < _rest_global_poses.size():
		return _rest_global_poses[bone_idx]
	return _skeleton.get_bone_global_pose(bone_idx)


## Reject non-finite poses and bones that travelled beyond the ragdoll limit;
## one bad body must not stretch the skinned mesh.
func _pose_is_sane(pose: Transform3D, bone_idx: int) -> bool:
	var o := pose.origin
	if not (is_finite(o.x) and is_finite(o.y) and is_finite(o.z)):
		return false
	if not is_finite(pose.basis.determinant()):
		return false
	if bone_idx < 0 or bone_idx >= _rest_global_poses.size():
		return true
	var rest_origin := _rest_global_poses[bone_idx].origin
	# Skeleton-local units are ~7x smaller than metres on this rig, so compare
	# in world space instead of guessing a local threshold.
	var travel := _skeleton.global_transform.basis * (o - rest_origin)
	return travel.length() <= POSE_TRAVEL_LIMIT_METERS


func _physical_pose_in_skeleton_space(physical_bone: GoreBone) -> Transform3D:
	# The body carries the capsule frame; bone_offset maps it back to the bone.
	var bone_world := physical_bone.global_transform * physical_bone.bone_offset
	var pose := _skeleton.global_transform.affine_inverse() * bone_world
	# Bone poses are unit-scaled; orthonormalize so the model scale is not
	# re-applied to the mesh.
	pose.basis = pose.basis.orthonormalized()
	return pose


func _sync_visual_skeleton() -> void:
	if not _ragdoll_active.call() or _skeleton == null:
		return
	for bone_idx in _skeleton.get_bone_count():
		_skeleton.set_bone_global_pose(bone_idx, _current_bone_pose(bone_idx))
	_skeleton.force_update_all_bone_transforms()
