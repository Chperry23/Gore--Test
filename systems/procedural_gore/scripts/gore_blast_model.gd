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


## A blast hits the closest region once, with that region's distance falloff.
## It reads as one shot, not a sever of every limb. The physical push of the
## blast is applied by GoreGrenade, not here.
func apply(blast_center: Vector3, blast_damage: float, radius: float) -> Dictionary:
	var summary := {"damage": 0.0, "severed": 0, "ragdoll": false}
	if radius <= 0.0 or blast_damage <= 0.0:
		return summary
	var closest_region := &""
	var closest_distance := INF
	var closest_point := Vector3.ZERO
	for region_key in _region_health.keys():
		var region := StringName(region_key)
		var point := center(region)
		var distance := blast_center.distance_to(point)
		if distance < closest_distance:
			closest_distance = distance
			closest_region = region
			closest_point = point
	if closest_region == &"" or closest_distance >= radius:
		return summary
	var falloff := clampf(1.0 - closest_distance / radius, 0.0, 1.0)
	var outward := closest_point - blast_center
	if outward.length_squared() < 0.0001:
		outward = Vector3.UP
	var direction := outward.normalized()
	var result: Dictionary = _apply_shot.call(
		closest_point,
		direction,
		direction,
		blast_damage * falloff,
		0.0,
		closest_region,
		region_center_bone(closest_region),
		false
	)
	summary["damage"] = float(result.get("damage", 0.0))
	if bool(result.get("severed", false)):
		summary["severed"] = 1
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
