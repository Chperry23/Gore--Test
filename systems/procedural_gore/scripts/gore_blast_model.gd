class_name GoreBlastModel
extends RefCounted

## Radial blast damage and region-centre lookup. The facade owns the target and
## performs the per-region shot; this helper never creates a body or reads input.

var _skeleton: Skeleton3D
var _region_health: Dictionary
var _bone_regions: Dictionary
var _apply_shot: Callable
var _ragdoll_active: Callable
var _global_position: Callable


func _init(
	skeleton: Skeleton3D,
	region_health: Dictionary,
	bone_regions: Dictionary,
	apply_shot: Callable,
	ragdoll_active: Callable,
	position: Callable
) -> void:
	_skeleton = skeleton
	_region_health = region_health
	_bone_regions = bone_regions
	_apply_shot = apply_shot
	_ragdoll_active = ragdoll_active
	_global_position = position


## A blast applies the same per-region damage path a shot uses, once per
## region, with a distance falloff. Each region is a separate apply_shot, so the
## severs, blood and the ragdoll are the audited ones; a close frag destroys
## the torso and severs the limbs in the same event. The physical push of the
## blast is applied by GoreGrenade, not here, so a body is not pushed twice.
func apply(blast_center: Vector3, blast_damage: float, radius: float) -> Dictionary:
	var summary := {"damage": 0.0, "severed": 0, "ragdoll": false}
	if radius <= 0.0 or blast_damage <= 0.0:
		return summary
	# The torso severs last: its cut plane takes everything above the spine, so
	# a torso sever before the limbs would carry both arms and the head away
	# inside the chest piece instead of leaving them as their own.
	var regions: Array = _region_health.keys()
	if regions.has("torso"):
		regions.erase("torso")
		regions.append("torso")
	for region_key in regions:
		var region := StringName(region_key)
		var point := center(region)
		var falloff := clampf(1.0 - blast_center.distance_to(point) / radius, 0.0, 1.0)
		if falloff <= 0.0:
			continue
		var outward := point - blast_center
		if outward.length_squared() < 0.0001:
			outward = Vector3.UP
		var direction := outward.normalized()
		var result: Dictionary = _apply_shot.call(
			point,
			direction,
			direction,
			blast_damage * falloff,
			0.0,
			region,
			region_center_bone(region),
			false
		)
		summary["damage"] = float(summary["damage"]) + float(result.get("damage", 0.0))
		if bool(result.get("severed", false)):
			summary["severed"] = int(summary["severed"]) + 1
	summary["ragdoll"] = _ragdoll_active.call()
	return summary


## The world-space middle of a region, used as the blast's contact point.
func center(region: StringName) -> Vector3:
	var bone := region_center_bone(region)
	var index := _skeleton.find_bone(String(bone)) if _skeleton else -1
	if index >= 0:
		return _skeleton.global_transform * _skeleton.get_bone_global_pose(index).origin
	var origin: Vector3 = _global_position.call()
	return origin + Vector3(0.0, 1.0, 0.0)


func region_center_bone(region: StringName) -> StringName:
	var bones: Array = _bone_regions.get(String(region), [])
	if bones.is_empty():
		# A region with no table entry centers on the torso's middle bone,
		# not a hard-coded Mixamo name.
		var torso: Array = _bone_regions.get("torso", [])
		if torso.is_empty():
			return &"Hips"
		return StringName(torso[torso.size() / 2])
	return StringName(bones[bones.size() / 2])
