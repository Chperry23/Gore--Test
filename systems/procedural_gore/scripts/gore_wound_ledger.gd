class_name GoreWoundLedger
extends RefCounted

## Tracks up to 16 bind-space progressive layered wounds across the entire body
## and uploads them into a compact 16x4 RGBAF ImageTexture read per-pixel by
## `garment_inside.gdshader` and `inner_tissue.gdshader`.
##
## Repeated hits near an existing wound merge and escalate through 3 stages:
##   Stage 1: Outer cloth/skin breach exposing intact wet subcutaneous muscle.
##   Stage 2: Muscle layer opens (`inner_ratio > 0`) exposing bones/organs.
##   Stage 3: Maximal localized cavity preparing structural limb break / chips.

const MAX_WOUNDS := 16
const MERGE_RADIUS_LIMB := 0.075
const MERGE_RADIUS_TORSO := 0.095
const DRIP_INTERVAL_MIN := 0.28
const DRIP_INTERVAL_MAX := 0.52

var _image: Image
var _texture: ImageTexture
var _wounds: Array[Dictionary] = []
var _dirty := true


func _init() -> void:
	_image = Image.create(MAX_WOUNDS, 4, false, Image.FORMAT_RGBAF)
	_image.fill(Color(0.0, 0.0, 0.0, 0.0))
	_texture = ImageTexture.create_from_image(_image)


func texture() -> ImageTexture:
	return _texture


func count() -> int:
	return _wounds.size()


func clear() -> void:
	_wounds.clear()
	_image.fill(Color(0.0, 0.0, 0.0, 0.0))
	_texture.update(_image)
	_dirty = false


func wounds() -> Array[Dictionary]:
	return _wounds


## Records a hit in bind space. Merges into an existing nearby wound on the same
## region so repeated fire deepens and widens that specific impact zone.
func record_hit(
	bone_idx: int,
	region: StringName,
	bind_center: Vector3,
	bind_normal: Vector3,
	local_bone_offset: Vector3,
	damage: float,
	rng: RandomNumberGenerator
) -> Dictionary:
	var forward := bind_normal
	if forward.length_squared() < 0.000001:
		forward = Vector3.FORWARD
	forward = forward.normalized()

	var merge_radius := MERGE_RADIUS_TORSO if region == &"torso" else MERGE_RADIUS_LIMB
	var existing_idx := _find_merge_target(region, bind_center, merge_radius)
	var heavy_shot := damage >= 65.0

	if existing_idx >= 0:
		var w: Dictionary = _wounds[existing_idx]
		var prev_stage := int(w["stage"])
		var hits := int(w["hits"]) + 1
		var next_stage := mini(3, maxi(prev_stage + 1, 2 if (hits >= 2 or heavy_shot) else 1))
		if hits >= 3:
			next_stage = 3
		w["hits"] = hits
		w["stage"] = next_stage
		# Pull center slightly toward the new shot so clusters track actual aim.
		w["center"] = (w["center"] as Vector3).lerp(bind_center, 0.22)
		var caps := _max_radii(region)
		var grow := 1.34 if next_stage == 2 and prev_stage == 1 else 1.16
		var radii: Vector3 = w["radii"]
		radii.x = minf(radii.x * grow, caps.x)
		radii.y = minf(radii.y * grow, caps.y)
		radii.z = minf(radii.z * (1.26 if next_stage == 2 else 1.14), caps.z)
		w["radii"] = radii
		w["inner_ratio"] = 0.62 if next_stage == 2 else 0.76
		w["soak_length"] = minf(float(w["soak_length"]) + 0.065, 0.28 if region == &"torso" else 0.20)
		w["bleed_left"] = maxf(float(w["bleed_left"]), 4.5 if next_stage == 2 else 6.0)
		w["bone_idx"] = bone_idx
		w["local_bone_offset"] = local_bone_offset
		_write_slot(existing_idx, w)
		_texture.update(_image)
		return {
			"slot": existing_idx,
			"stage": next_stage,
			"previous_stage": prev_stage,
			"hits": hits,
			"merged": true,
			"outer_radius": maxf(radii.x, radii.y),
			"inner_ratio": float(w["inner_ratio"]),
			"center": w["center"],
			"normal": w["forward"],
		}

	var base_radii := _initial_radii(region, damage, rng)
	var start_stage := 2 if heavy_shot else 1
	var inner_ratio := 0.58 if heavy_shot else 0.0
	if heavy_shot:
		var caps := _max_radii(region)
		base_radii.x = minf(base_radii.x * 1.32, caps.x)
		base_radii.y = minf(base_radii.y * 1.32, caps.y)
		base_radii.z = minf(base_radii.z * 1.25, caps.z)

	var side := forward.cross(Vector3.UP)
	if side.length_squared() < 0.0001:
		side = forward.cross(Vector3.RIGHT)
	side = side.normalized()
	var up := side.cross(forward).normalized()
	# Rotate tangent slightly per shot so adjacent wounds have organic angles.
	var twist := rng.randf_range(-0.55, 0.55)
	var cos_t := cos(twist)
	var sin_t := sin(twist)
	var rot_side := (side * cos_t + up * sin_t).normalized()
	var rot_up := (up * cos_t - side * sin_t).normalized()

	var entry := {
		"bone_idx": bone_idx,
		"region": region,
		"center": bind_center,
		"side": rot_side,
		"up": rot_up,
		"forward": forward,
		"radii": base_radii,
		"inner_ratio": inner_ratio,
		"soak_length": rng.randf_range(0.075, 0.125) * (1.35 if heavy_shot else 1.0),
		"seed": rng.randf_range(1.0, 97.0),
		"stage": start_stage,
		"hits": 1,
		"bleed_left": 5.5 if start_stage == 1 else 7.0,
		"drip_accum": rng.randf_range(-0.95, -0.65),
		"local_bone_offset": local_bone_offset,
	}

	var slot := _wounds.size()
	if slot < MAX_WOUNDS:
		_wounds.append(entry)
	else:
		# Replace the oldest Stage-1 wound first so deeper anatomical wounds survive.
		slot = _pick_evict_slot()
		_wounds[slot] = entry

	_write_slot(slot, entry)
	_texture.update(_image)
	return {
		"slot": slot,
		"stage": start_stage,
		"previous_stage": 0,
		"hits": 1,
		"merged": false,
		"outer_radius": maxf(base_radii.x, base_radii.y),
		"inner_ratio": inner_ratio,
		"center": bind_center,
		"normal": forward,
	}


func remove_bone_set(bone_set: Dictionary) -> void:
	if _wounds.is_empty():
		return
	var changed := false
	for i in range(_wounds.size() - 1, -1, -1):
		if bone_set.has(int(_wounds[i].get("bone_idx", -1))):
			_wounds.remove_at(i)
			changed = true
	if changed:
		_rewrite_all()


func apply_to_materials(mesh_instance: MeshInstance3D, lining_material: ShaderMaterial) -> void:
	var garment: Shader = GorePaths.SHADER_GARMENT_INSIDE
	var wound_total := _wounds.size()
	if lining_material != null:
		lining_material.set_shader_parameter("is_lining", true)
		lining_material.set_shader_parameter("wound_count", wound_total)
		lining_material.set_shader_parameter("wound_data_tex", _texture)
	if mesh_instance == null or mesh_instance.mesh == null:
		return
	for surface in mesh_instance.mesh.get_surface_count():
		var mat := mesh_instance.mesh.surface_get_material(surface) as ShaderMaterial
		if mat == null or mat.shader != garment:
			continue
		mat.set_shader_parameter("wound_count", wound_total)
		mat.set_shader_parameter("wound_data_tex", _texture)


## Emits gravity drips below active open wounds while the body staggers or falls.
func tick_drips(
	delta: float,
	skeleton: Skeleton3D,
	pose_provider: Callable,
	blood: GoreBlood,
	rng: RandomNumberGenerator
) -> void:
	if _wounds.is_empty() or skeleton == null or blood == null:
		return
	for w in _wounds:
		var left := float(w.get("bleed_left", 0.0))
		if left <= 0.0:
			continue
		left = maxf(0.0, left - delta)
		w["bleed_left"] = left
		var accum := float(w.get("drip_accum", 0.0)) + delta
		var stage := int(w.get("stage", 1))
		var interval := lerpf(DRIP_INTERVAL_MAX, DRIP_INTERVAL_MIN, float(stage - 1) * 0.5)
		if accum < interval:
			w["drip_accum"] = accum
			continue
		w["drip_accum"] = rng.randf_range(0.0, 0.12)
		var bone_idx := int(w.get("bone_idx", -1))
		if bone_idx < 0 or bone_idx >= skeleton.get_bone_count():
			continue
		var pose: Transform3D = (
			pose_provider.call(bone_idx)
			if pose_provider.is_valid()
			else skeleton.get_bone_global_pose(bone_idx)
		)
		var world_origin: Vector3 = (
			skeleton.global_transform * (pose * (w["local_bone_offset"] as Vector3))
		)
		blood.spawn_wound_drip(world_origin, stage)


func _find_merge_target(region: StringName, center: Vector3, merge_radius: float) -> int:
	var best_idx := -1
	var best_dist := merge_radius
	for i in _wounds.size():
		if _wounds[i].get("region", &"") != region:
			continue
		var dist := (center - (_wounds[i]["center"] as Vector3)).length()
		if dist < best_dist:
			best_dist = dist
			best_idx = i
	return best_idx


func _pick_evict_slot() -> int:
	for i in _wounds.size():
		if int(_wounds[i].get("stage", 1)) <= 1:
			return i
	return 0


func _initial_radii(region: StringName, damage: float, rng: RandomNumberGenerator) -> Vector3:
	var dmg_scale := clampf(0.82 + damage / 95.0, 0.85, 1.38)
	var aspect := rng.randf_range(0.88, 1.18)
	match String(region):
		"left_arm", "right_arm":
			var r := 0.029 * dmg_scale
			return Vector3(r, r * aspect, 0.025)
		"left_leg", "right_leg":
			var r := 0.034 * dmg_scale
			return Vector3(r, r * aspect, 0.030)
		"head":
			var r := 0.027 * dmg_scale
			return Vector3(r, r * aspect, 0.040)
		_:
			var r := 0.042 * dmg_scale
			# Extra Z depth cuts cleanly through overlapping tie + shirt + lining
			# without piercing the opposite side of the torso (~0.24 m thick).
			return Vector3(r, r * aspect, 0.056)


func _max_radii(region: StringName) -> Vector3:
	match String(region):
		"left_arm", "right_arm":
			return Vector3(0.056, 0.068, 0.036)
		"left_leg", "right_leg":
			return Vector3(0.068, 0.082, 0.048)
		"head":
			return Vector3(0.054, 0.058, 0.060)
		_:
			return Vector3(0.092, 0.105, 0.082)


func _write_slot(slot: int, w: Dictionary) -> void:
	var center: Vector3 = w["center"]
	var radii: Vector3 = w["radii"]
	var side: Vector3 = (w["side"] as Vector3) / maxf(radii.x, 0.002)
	var up: Vector3 = (w["up"] as Vector3) / maxf(radii.y, 0.002)
	var forward: Vector3 = (w["forward"] as Vector3) / maxf(radii.z, 0.002)
	_image.set_pixel(slot, 0, Color(center.x, center.y, center.z, 1.0))
	_image.set_pixel(slot, 1, Color(side.x, side.y, side.z, float(w["inner_ratio"])))
	_image.set_pixel(slot, 2, Color(up.x, up.y, up.z, float(w["soak_length"])))
	_image.set_pixel(slot, 3, Color(forward.x, forward.y, forward.z, float(w["seed"])))


func _rewrite_all() -> void:
	_image.fill(Color(0.0, 0.0, 0.0, 0.0))
	for i in _wounds.size():
		_write_slot(i, _wounds[i])
	_texture.update(_image)
