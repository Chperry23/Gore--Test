class_name GoreBodyMarks
extends RefCounted

## Body-space blood marks and the generated noise-mask body overlay. GoreBlood owns one
## of these; GoreDummy supplies the skeleton, the current bone-pose callable, and
## geometry data. Keeping the visual work here makes the dummy orchestration
## smaller and gives body-blood tuning one home.

const RAGDOLL_LAYER := 2

var _rng := RandomNumberGenerator.new()
var _marks: Array[Node3D] = []
var _wound_material: StandardMaterial3D
var _wound_mesh: SphereMesh
var _stain_material: StandardMaterial3D
var _stain_mesh: SphereMesh
var _sever_stain_mesh: ArrayMesh
var _body_overlay: StandardMaterial3D
var _original_overlay: Material
var _overlay_applied := false


## Explicit test seed for the harness. Gameplay keeps the randomize() stream.
func seed_run(run_seed: int) -> void:
	_rng.seed = run_seed


func _init(blood_color: Color) -> void:
	_rng.randomize()
	_build_resources(blood_color)


func _build_resources(blood_color: Color) -> void:
	_wound_material = StandardMaterial3D.new()
	_wound_material.albedo_color = Color(
		blood_color.r * 0.9, blood_color.g * 0.9, blood_color.b * 0.9, 1.0
	)
	# A fresh wound is wet, so it keeps a highlight instead of reading as
	# dried dirt on the skin. The surface stain dries toward matte on its own.
	_wound_material.roughness = 0.22
	_wound_material.metallic_specular = 0.62

	_wound_mesh = SphereMesh.new()
	_wound_mesh.radius = 1.0
	_wound_mesh.height = 2.0
	_wound_mesh.radial_segments = 8
	_wound_mesh.rings = 4

	_stain_material = StandardMaterial3D.new()
	# 0.52 turned every sever stain into a near-black leathery disc under the
	# room's cool ambient. A stain is thinner than a wound, so it keeps more of
	# the blood colour instead of going to shadow.
	_stain_material.albedo_color = Color(
		blood_color.r * 0.95, blood_color.g * 1.0, blood_color.b * 1.0, 1.0
	)
	_stain_material.roughness = 0.38

	_stain_mesh = SphereMesh.new()
	_stain_mesh.radius = 1.0
	_stain_mesh.height = 2.0
	_stain_mesh.radial_segments = 10
	_stain_mesh.rings = 6

	# The sever stain is a flat ring on the cut rim, not a solid plug in the
	# wound: a filled disc hides the inner-tissue cap completely. A flat
	# annulus also lets the mark orientation put it exactly in the cut plane.
	_sever_stain_mesh = _make_ring_mesh(0.80, 1.0, 32)

	_body_overlay = StandardMaterial3D.new()
	_body_overlay.albedo_color = Color.WHITE
	_body_overlay.albedo_texture = _make_overlay_texture(blood_color)
	_body_overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# The body wash is a thin, still-wet film, not a dry red coat.
	_body_overlay.roughness = 0.34
	_body_overlay.render_priority = 1


## A tiny generated RGBA stain mask. RGB is the blood color; alpha is a
## thresholded noise field, so the body gets irregular patches instead of a
## uniform red wash while still using a plain StandardMaterial3D overlay.
func _make_overlay_texture(blood_color: Color) -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = 1337
	noise.frequency = 0.045
	var image := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	var stain_color := Color(
		minf(blood_color.r * 1.25, 1.0),
		minf(blood_color.g * 0.95, 1.0),
		minf(blood_color.b * 0.95, 1.0),
		1.0
	)
	for y in 128:
		for x in 128:
			var n := (noise.get_noise_2d(float(x), float(y)) + 1.0) * 0.5
			var alpha := smoothstep(0.46, 0.74, n) * 0.72
			image.set_pixel(x, y, Color(stain_color.r, stain_color.g, stain_color.b, alpha))
	return ImageTexture.create_from_image(image)


func clear() -> void:
	for mark in _marks:
		if is_instance_valid(mark):
			mark.free()
	_marks.clear()


func remove_region(region: StringName) -> void:
	for i in range(_marks.size() - 1, -1, -1):
		var mark := _marks[i]
		if not is_instance_valid(mark):
			_marks.remove_at(i)
		elif String(mark.get_meta("gore_region", "")) == String(region):
			mark.free()
			_marks.remove_at(i)


func add_bullet_wound(
	skeleton: Skeleton3D,
	pose_provider: Callable,
	hit_position: Vector3,
	hit_normal: Vector3,
	region: StringName,
	bone_name: StringName,
	world_radius: float,
	max_marks: int
) -> void:
	if skeleton == null or world_radius <= 0.0:
		return
	_add_bone_mark(
		skeleton,
		pose_provider,
		String(bone_name),
		hit_position,
		hit_normal,
		region,
		world_radius,
		"BulletWound",
		_wound_material,
		_wound_mesh,
		max_marks
	)


## Cut stain plus body-surface spatter after a sever. The dummy passes the
## already-collected subtree so marks never attach to a bone that is leaving.
func add_sever_marks(
	skeleton: Skeleton3D,
	pose_provider: Callable,
	space: PhysicsDirectSpaceState3D,
	region: StringName,
	torso_idx: int,
	attachment_bone: String,
	cut_world: Vector3,
	hit_normal: Vector3,
	severed_bones: Dictionary,
	world_radius: float,
	max_marks: int,
	stain_normal: Vector3 = Vector3.ZERO,
	stain_radius: float = 0.0
) -> void:
	if skeleton == null or world_radius <= 0.0:
		return
	# The cut stain belongs to the sever plane, not to the shot direction: a
	# ring oriented by the bullet lies edge-on to a neck cut and floats above
	# the cap. The caller passes the parent-to-root axis when it has one.
	var stain_axis := hit_normal
	if stain_normal.length_squared() > 0.0001:
		stain_axis = stain_normal
	# The retained-side cap owns the opening size. The caller passes the ring's
	# outer radius so it sits over the cap rim instead of inside the bowl.
	var stain_world_radius := world_radius * 1.25
	if stain_radius > 0.0:
		stain_world_radius = stain_radius
	var stain := _add_bone_mark(
		skeleton,
		pose_provider,
		attachment_bone,
		cut_world,
		stain_axis,
		region,
		stain_world_radius,
		"SeverStain",
		_stain_material,
		_sever_stain_mesh,
		max_marks
	)
	# A flat ring around any stump reads as a floating hoop from the player's
	# low camera, not as a cut: at the neck it looked like a collar, at a
	# shoulder like a necklace. Keep the mark in the seeded budget (the guard
	# baselines count it) but suppress every one; the fitted cap is the cut.
	if stain != null:
		stain.visible = false
	if region != &"head" or torso_idx < 0:
		return
	var torso_world := (
		skeleton.global_transform * _pose_for(skeleton, pose_provider, torso_idx).origin
	)
	_mark_body_surface(
		skeleton,
		pose_provider,
		space,
		torso_world,
		region,
		severed_bones,
		skeleton.get_bone_name(torso_idx),
		world_radius,
		max_marks
	)


func _mark_body_surface(
	skeleton: Skeleton3D,
	pose_provider: Callable,
	space: PhysicsDirectSpaceState3D,
	center: Vector3,
	region: StringName,
	severed_bones: Dictionary,
	fallback_bone: String,
	world_radius: float,
	max_marks: int
) -> void:
	if space == null:
		return
	var directions: Array[Vector3] = [
		Vector3.UP,
		Vector3.DOWN,
		Vector3.LEFT,
		Vector3.RIGHT,
		Vector3.FORWARD,
		Vector3.BACK,
	]
	var hits := 0
	for direction in directions:
		var start := center + direction * 0.55
		var hit := space.intersect_ray(
			PhysicsRayQueryParameters3D.create(start, center, RAGDOLL_LAYER)
		)
		if hit.is_empty():
			continue
		var collider = hit["collider"]
		var bone_name := &""
		if collider is GoreBone:
			bone_name = collider.bone_name
		elif collider is GoreHitbox:
			bone_name = collider.get_bone_for_shape(int(hit.get("shape", -1)))
		if bone_name == &"":
			continue
		var bone_idx := skeleton.find_bone(bone_name)
		if bone_idx < 0 or severed_bones.has(bone_idx):
			continue
		_add_bone_mark(
			skeleton,
			pose_provider,
			String(bone_name),
			hit["position"],
			hit["normal"],
			region,
			world_radius * _rng.randf_range(0.8, 1.2),
			"BodySoak",
			_stain_material,
			_stain_mesh,
			max_marks
		)
		hits += 1
	if hits == 0:
		# A weapon can fire on the exact reset frame, before the rebuilt hitbox
		# has reached the physics server. Keep a small fallback cluster so the
		# sever still leaves body blood.
		for i in 3:
			var offset := Vector3(
				_rng.randf_range(-0.09, 0.09),
				_rng.randf_range(-0.05, 0.05),
				_rng.randf_range(-0.09, 0.09)
			)
			_add_bone_mark(
				skeleton,
				pose_provider,
				fallback_bone,
				center + offset,
				Vector3.UP,
				region,
				world_radius * 1.0,
				"BodySoak",
				_stain_material,
				_stain_mesh,
				max_marks
			)


func _make_ring_mesh(inner: float, outer: float, segments: int) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in segments + 1:
		var angle := TAU * float(i) / float(segments)
		var direction := Vector3(cos(angle), sin(angle), 0.0)
		vertices.append(direction * outer)
		normals.append(Vector3.BACK)
		vertices.append(direction * inner)
		normals.append(Vector3.BACK)
	for i in segments:
		var outer_a := i * 2
		var inner_a := outer_a + 1
		var outer_b := outer_a + 2
		var inner_b := outer_a + 3
		indices.append_array([outer_a, outer_b, inner_b, outer_a, inner_b, inner_a])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _stain_material)
	return mesh


## The spine bone a wound falls back to when the region's own bone is missing.
## Another rig does not have to call its spine `Spine1`.
func _fallback_bone(skeleton: Skeleton3D) -> String:
	if skeleton == null:
		return ""
	for index in skeleton.get_bone_count():
		var bone := String(skeleton.get_bone_name(index))
		if bone.contains("Spine"):
			return bone
	if skeleton.get_bone_count() > 0:
		return String(skeleton.get_bone_name(0))
	return ""


func _add_bone_mark(
	skeleton: Skeleton3D,
	pose_provider: Callable,
	bone_name: String,
	hit_position: Vector3,
	hit_normal: Vector3,
	region: StringName,
	world_radius: float,
	mark_name: String,
	material: Material,
	mesh: Mesh,
	max_marks: int
) -> Node3D:
	if skeleton == null or world_radius <= 0.0:
		return null
	var bone := bone_name
	var bone_idx := skeleton.find_bone(bone)
	if bone_idx < 0:
		# A region bone can be missing on another rig: fall back to the first
		# spine bone it has instead of a hard-coded Mixamo name.
		bone = _fallback_bone(skeleton)
		bone_idx = skeleton.find_bone(bone)
	if bone_idx < 0:
		return null
	var skeleton_scale := skeleton.global_transform.basis.get_scale().x
	if skeleton_scale < 0.0001:
		return null

	var local_hit := skeleton.global_transform.affine_inverse() * hit_position
	var local_normal := skeleton.global_transform.basis.inverse() * hit_normal
	if local_normal.length_squared() < 0.0001:
		local_normal = Vector3.FORWARD
	local_normal = local_normal.normalized()
	var hint := Vector3.UP if absf(local_normal.dot(Vector3.UP)) < 0.95 else Vector3.FORWARD
	var tangent := hint.cross(local_normal).normalized()
	if tangent.length_squared() < 0.0001:
		tangent = Vector3.RIGHT
	var bitangent := local_normal.cross(tangent).normalized()
	var mark_basis := Basis(tangent, bitangent, local_normal)

	var pose := _pose_for(skeleton, pose_provider, bone_idx)

	var attachment := BoneAttachment3D.new()
	attachment.name = "Mark_" + String(region)
	attachment.bone_name = bone
	attachment.set_meta("gore_region", String(region))
	skeleton.add_child(attachment)
	attachment.transform = pose.affine_inverse() * Transform3D(mark_basis, local_hit)

	var mark := MeshInstance3D.new()
	mark.name = mark_name
	mark.mesh = mesh
	mark.material_override = material
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var local_radius := world_radius / maxf(skeleton_scale, 0.0001)
	mark.scale = Vector3(local_radius, local_radius, local_radius * 0.35)
	attachment.add_child(mark)

	_marks.append(attachment)
	while _marks.size() > max_marks:
		var oldest: Node3D = _marks.pop_front()
		if is_instance_valid(oldest):
			oldest.free()
	return attachment


func _pose_for(skeleton: Skeleton3D, pose_provider: Callable, bone_idx: int) -> Transform3D:
	if pose_provider.is_valid():
		var pose: Transform3D = pose_provider.call(bone_idx)
		return pose
	return skeleton.get_bone_global_pose(bone_idx)


func apply_overlay(mesh_instance: MeshInstance3D) -> void:
	if mesh_instance == null:
		return
	if not _overlay_applied:
		_original_overlay = mesh_instance.material_overlay
		_overlay_applied = true
	mesh_instance.material_overlay = _body_overlay


func restore_overlay(mesh_instance: MeshInstance3D) -> void:
	if mesh_instance == null or not _overlay_applied:
		return
	mesh_instance.material_overlay = _original_overlay
	_overlay_applied = false
