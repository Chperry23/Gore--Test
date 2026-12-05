class_name GoreGibPresentation
extends RefCounted

## Owns the reusable gib/chunk presentation policy so GoreDummy stays focused on
## the rig, damage and sever decisions. Limb, chunk and burst paths are distinct
## entry points; the shared spawner takes an options dictionary instead of a
## positional argument list that is easy to get wrong.

var _target
var _builder := GoreGibBuilder.new()
var _budget: GoreGibBudget
var _rng: RandomNumberGenerator
## Separate stream for cosmetic spawn orientation, so adding it cannot shift
## the gameplay RNG that decides chunk counts and sever effects.
var _pose_rng := RandomNumberGenerator.new()
var _overlay_material: ShaderMaterial
var _physics_material: PhysicsMaterial
var _bone_material: Material
var _chunk_material: ShaderMaterial
var _organ_material: Material
var _gib_skin_material: StandardMaterial3D


func _init(
	target,
	budget: GoreGibBudget,
	rng: RandomNumberGenerator,
	overlay_material: ShaderMaterial,
	physics_material: PhysicsMaterial,
	bone_material: Material,
	chunk_material: ShaderMaterial,
	organ_material: Material,
	gib_skin_material: StandardMaterial3D
) -> void:
	_target = target
	_budget = budget
	_rng = rng
	_pose_rng.randomize()
	_overlay_material = overlay_material
	_physics_material = physics_material
	_bone_material = bone_material
	_chunk_material = chunk_material
	_organ_material = organ_material
	_gib_skin_material = gib_skin_material


## Seeded test runs also pin the cosmetic orientation stream.
func seed_run(run_seed: int) -> void:
	_pose_rng.seed = run_seed + 7


## `launch_speed` is metres per second, not an impulse: the caller already
## converted the shot into a velocity (see GoreDummy._launch_speed).
func spawn_limb(
	mesh: Mesh,
	centroid: Vector3,
	points: PackedVector3Array,
	direction: Vector3,
	launch_speed: float,
	cap_mesh: Mesh,
	details: Dictionary = {}
) -> void:
	_spawn(
		mesh,
		centroid,
		points,
		direction,
		launch_speed,
		{
			"trail": true,
			# The capped limb is the sever. A blood burst on the piece hides it.
			"emit_burst": false,
			"overlay": true,
			"material": _gib_skin_material,
			"kind": "limb",
			"region": String(details.get("region", "")),
			"cap_mesh": cap_mesh,
			"mass": details.get("mass", 0.0),
			"center_of_mass": details.get("center_of_mass", Vector3.ZERO),
			"has_measure": details.get("has_measure", false),
			"collision_points": details.get("collision_points", PackedVector3Array()),
		}
	)


func spawn_chunk(
	mesh: Mesh,
	centroid: Vector3,
	points: PackedVector3Array,
	direction: Vector3,
	launch_speed: float,
	material: Material,
	overlay: bool,
	kind: String = "chunk",
	wound: bool = false
) -> void:
	_spawn(
		mesh,
		centroid,
		points,
		direction,
		launch_speed,
		{"material": material, "overlay": overlay, "kind": kind, "wound": wound}
	)


## Debris that grows with repeated hits. `chunks` stays at 1–3. Bone follows
## the meat, and the heart and the other insides only when `open_torso` is set.
## A first sever does not call this.
func spawn_progressive_debris(
	origin: Vector3,
	direction: Vector3,
	launch_speed: float,
	chunks: int,
	expose_bone: bool,
	long_bone: bool,
	open_torso: bool
) -> void:
	var shot := direction
	if shot.length_squared() < 0.000001:
		shot = Vector3.UP
	shot = shot.normalized()
	for i in maxi(chunks, 0):
		var side := Vector3(
			_rng.randf_range(-0.3, 0.3),
			_rng.randf_range(0.05, 0.3),
			_rng.randf_range(-0.3, 0.3)
		)
		var chunk_dir := (shot + side).normalized()
		var built: Dictionary = _builder.build_chunk(_rng)
		spawn_chunk(
			built["mesh"],
			origin + side * 0.04,
			built["points"],
			chunk_dir,
			launch_speed * _rng.randf_range(0.85, 1.1),
			_chunk_material,
			true,
			"chunk",
			true
		)
	if expose_bone:
		spawn_built(
			_builder.build_bone_chip(_rng),
			origin,
			(shot + Vector3.UP * 0.25).normalized(),
			launch_speed * 0.9,
			_bone_material,
			false
		)
	if long_bone:
		spawn_built(
			_builder.build_long_bone(_rng),
			origin,
			(shot + Vector3.UP * 0.15).normalized(),
			launch_speed * 0.85,
			_bone_material,
			false
		)
	if not open_torso:
		return
	spawn_built(
		_builder.build_heart(),
		origin,
		(shot + Vector3.UP * 0.35).normalized(),
		launch_speed,
		_organ_material,
		true,
		"organ"
	)
	spawn_built(
		_builder.build_lungs(),
		origin,
		(shot + Vector3(0.2, 0.3, 0.0)).normalized(),
		launch_speed * 0.95,
		_organ_material,
		true,
		"organ"
	)
	spawn_built(
		_builder.build_rib(),
		origin,
		(shot + Vector3(-0.15, 0.2, 0.1)).normalized(),
		launch_speed * 0.9,
		_bone_material,
		false
	)
	spawn_built(
		_builder.build_vertebra(),
		origin,
		(shot + Vector3.UP * 0.2).normalized(),
		launch_speed * 0.85,
		_bone_material,
		false
	)


## Secondary debris from a sever. `region` picks the hard piece: a skull from
## the head, a femur from the limbs. Meat chunks stay procedural so the
## count can vary without a draw-call cost per variant. `cut_frame` and
## `cover_radius` place the meat in the gap the cut opened: a ring around the
## torso capsule put a blob inside the sleeve at a shoulder sever.
func spawn_secondary_chunks(
	origin: Vector3,
	direction: Vector3,
	launch_speed: float,
	region: StringName = &"",
	cut_frame: Dictionary = {},
	cover_radius: float = 0.0
) -> void:
	# A normal cut sets the secondary budget to zero. Meat, the hard bone and
	# the chips are the burst, not this cut.
	if _target.secondary_chunks_max <= 0:
		return
	var minimum := mini(_target.secondary_chunks_min, _target.secondary_chunks_max)
	var maximum := maxi(_target.secondary_chunks_min, _target.secondary_chunks_max)
	var count := _rng.randi_range(minimum, maximum)
	# The gap the cut opened: just inside the limb that left, bounded by the
	# cover that fills the opening. Without it the chunk starts on the torso
	# capsule, which is inside the shirt at a shoulder or hip sever.
	var wound_origin := origin
	var wound_axis := Vector3.ZERO
	if not cut_frame.is_empty():
		var axis_value: Variant = cut_frame.get("axis_world", Vector3.ZERO)
		if axis_value is Vector3 and (axis_value as Vector3).length_squared() > 0.0001:
			wound_axis = (axis_value as Vector3).normalized()
			wound_origin = (
				cut_frame.get("center_world", origin) + wound_axis * 0.03
			)
	for i in count:
		var angle := TAU * _rng.randf()
		var side := Vector3(cos(angle), _rng.randf_range(-0.1, 0.35), sin(angle))
		var chunk_direction := (direction.normalized() + side * 0.75).normalized()
		var built: Dictionary = _builder.build_chunk(_rng)
		var chunk_origin := _separated_spawn_origin(wound_origin, chunk_direction)
		if wound_axis != Vector3.ZERO and cover_radius > 0.0:
			var radial := side - wound_axis * side.dot(wound_axis)
			if radial.length_squared() < 0.0001:
				radial = wound_axis.cross(Vector3.UP)
			if radial.length_squared() < 0.0001:
				radial = wound_axis.cross(Vector3.RIGHT)
			chunk_origin = wound_origin + radial.normalized() * (cover_radius + 0.02)
		var chunk_spawn := chunk_origin + _random_offset()
		if wound_axis != Vector3.ZERO and cover_radius > 0.0:
			# A random offset can pull the chunk back toward the axis, into the
			# limb the cut opened; keep the drop and push the radial part out
			# to the cover.
			var spawn_offset := chunk_spawn - wound_origin
			var spawn_radial := spawn_offset - wound_axis * spawn_offset.dot(wound_axis)
			var radial_length := spawn_radial.length()
			if radial_length < cover_radius:
				if radial_length < 0.0001:
					chunk_spawn = chunk_origin
				else:
					chunk_spawn += (
						spawn_radial / radial_length * (cover_radius - radial_length)
					)
		spawn_chunk(
			built["mesh"],
			chunk_spawn,
			built["points"],
			chunk_direction,
			launch_speed * _rng.randf_range(0.7, 1.1),
			_chunk_material,
			true,
			"chunk",
			wound_axis != Vector3.ZERO
		)
	# There is no torso entry in `sever_root_bones`, so the only sever regions
	# are head and four limbs; a torso kill is a full burst, which adds organs.
	var hard: Dictionary = (
		_builder.build_skull() if region == &"head" else _builder.build_long_bone(_rng)
	)
	var hard_direction := (direction + Vector3.UP * 0.2).normalized()
	# The skull and splinters start at the opening the cut left. For a head the
	# cut is above the chest capsule, and the torso ring put the skull in the
	# air beside the shoulder (a second head outside the body); for a shoulder
	# or hip the ring still keeps a 0.34 m long bone out of the retained torso.
	var debris_origin := origin
	if region != &"head":
		debris_origin = _separated_spawn_origin(origin, hard_direction)
	spawn_built(
		hard,
		debris_origin + _random_offset() * 0.35,
		hard_direction,
		launch_speed * 0.92,
		_bone_material,
		false
	)
	# Splinters are guaranteed, so a cut always includes hard debris even when
	# the random meat count is at its minimum.
	for i in 2:
		var chip_direction := (direction + Vector3.UP * 0.35).normalized()
		spawn_built(
			_builder.build_bone_chip(_rng),
			debris_origin + _random_offset() * 0.5,
			chip_direction,
			launch_speed * _rng.randf_range(0.75, 1.15),
			_bone_material,
			false
		)


func spawn_built(
	built: Dictionary,
	origin: Vector3,
	direction: Vector3,
	launch_speed: float,
	material: Material,
	overlay: bool,
	kind: String = "bone"
) -> void:
	if built.is_empty():
		return
	spawn_chunk(
		built["mesh"],
		origin + _random_offset(),
		built["points"],
		direction,
		launch_speed,
		material,
		overlay,
		kind
	)


## Harness-only: four frozen pieces using the real cached meshes and the shared
## gib materials, placed after the ragdoll has settled. No random stream, no
## physics step and no budget entry; the `look ragdoll` dry/wet stills use them
## to show the untouched gib shine next to the collapsed body.
func spawn_settle_display_gibs(origin: Vector3) -> int:
	var entries: Array = [
		["skull", _builder.build_skull().get("mesh"), _bone_material, Vector3(-0.42, 0.04, 0.18), Vector3(0.3, 0.4, 0.1)],
		["heart", _builder.build_heart().get("mesh"), _organ_material, Vector3(0.38, 0.03, 0.20), Vector3(0.1, -0.3, 0.2)],
		["chunk", _builder.cached_chunk(0).get("mesh"), _chunk_material, Vector3(0.35, 0.03, -0.25), Vector3(-0.2, 0.5, 0.1)],
		["bone", _builder.cached_long_bone(0).get("mesh"), _bone_material, Vector3(-0.45, 0.03, -0.18), Vector3(0.6, -0.2, -0.4)],
	]
	var count := 0
	for entry in entries:
		var mesh: Mesh = entry[1]
		if mesh == null:
			continue
		var gib := GoreGib.new()
		gib.name = "SettleDisplay_" + String(entry[0])
		gib.freeze = true
		gib.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		gib.gravity_scale = 0.0
		gib.lifetime_seconds = 600.0
		gib.trail_enabled = false
		gib.trail_phase = 0.0
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.mesh = mesh
		mesh_instance.material_override = entry[2]
		gib.add_child(mesh_instance)
		_target.add_child(gib)
		gib.collision_layer = 0
		gib.collision_mask = 0
		gib.global_transform = Transform3D(
			Basis.from_euler(entry[4]), origin + entry[3]
		)
		count += 1
	return count


## A burst is a whole body coming apart: meat chunks on a ring, one femur, a
## heart/lung pair, rib, vertebra and one splinter. The head already dropped its
## skull through the head sever, so no second skull here.
func spawn_burst_chunks(origin: Vector3, count: int) -> void:
	for i in count:
		var angle := TAU * float(i) / maxf(float(count), 1.0)
		var direction := Vector3(cos(angle), 0.2, sin(angle)).normalized()
		var chunk_origin := _separated_spawn_origin(origin, direction)
		var built: Dictionary = _builder.build_chunk(_rng)
		spawn_chunk(
			built["mesh"],
			chunk_origin + _random_offset(),
			built["points"],
			direction,
			2.1,
			_chunk_material,
			true
		)
	# The pair is explicit: a burst contains one heart and one lung pair, not
	# two draws from a shared "organ" bag. This keeps the anatomy claim true.
	var heart_direction := Vector3(
		_rng.randf_range(-0.8, 0.8), _rng.randf_range(0.3, 0.8), _rng.randf_range(-0.8, 0.8)
	).normalized()
	spawn_built(
		_builder.build_heart(),
		_separated_spawn_origin(origin, heart_direction),
		heart_direction,
		_rng.randf_range(1.6, 2.6),
		_organ_material,
		true,
		"organ"
	)
	var lung_direction := Vector3(
		_rng.randf_range(-0.8, 0.8), _rng.randf_range(0.3, 0.8), _rng.randf_range(-0.8, 0.8)
	).normalized()
	spawn_built(
		_builder.build_lungs(),
		_separated_spawn_origin(origin, lung_direction),
		lung_direction,
		_rng.randf_range(1.6, 2.6),
		_organ_material,
		true,
		"organ"
	)
	spawn_built(
		_builder.build_long_bone(_rng),
		_separated_spawn_origin(origin, Vector3.UP),
		Vector3.UP,
		1.9,
		_bone_material,
		false
	)
	# Rib and vertebra replace two of the three generic splinters, so the hard
	# debris count and body cap stay the same while the torso reads as a torso.
	var rib_direction := Vector3(
		_rng.randf_range(-0.8, 0.8), 1.0, _rng.randf_range(-0.8, 0.8)
	).normalized()
	spawn_built(
		_builder.build_rib(),
		_separated_spawn_origin(origin, rib_direction),
		rib_direction,
		_rng.randf_range(1.6, 2.6),
		_bone_material,
		false
	)
	var vertebra_direction := Vector3(
		_rng.randf_range(-0.8, 0.8), 1.0, _rng.randf_range(-0.8, 0.8)
	).normalized()
	spawn_built(
		_builder.build_vertebra(),
		_separated_spawn_origin(origin, vertebra_direction),
		vertebra_direction,
		_rng.randf_range(1.4, 2.2),
		_bone_material,
		false
	)
	var burst_chip_direction := Vector3(
		_rng.randf_range(-1.0, 1.0), 1.0, _rng.randf_range(-1.0, 1.0)
	).normalized()
	spawn_built(
		_builder.build_bone_chip(_rng),
		_separated_spawn_origin(origin, burst_chip_direction),
		burst_chip_direction,
		_rng.randf_range(1.6, 2.6),
		_bone_material,
		false
	)


func _spawn(
	mesh: Mesh,
	centroid: Vector3,
	points: PackedVector3Array,
	direction: Vector3,
	launch_speed: float,
	options: Dictionary
) -> void:
	var spawn_center := centroid
	# A detached limb's cut centroid can sit outside the capsule while its
	# skull/foot hull reaches through the surface. Move such a limb onto the
	# separated ring; chunks use the cheaper centre test. A head gib is entirely
	# above the cut, so its hull cannot reach into the chest: the ring would
	# only push its lid off the cut the body's dish frames.
	var region := String(options.get("region", ""))
	var limb := String(options.get("kind", "")) == "limb"
	# A wound chunk is already measured from the cut, so moving it onto the
	# torso ring would only throw it away from the opening it belongs to.
	# A hero limb, including an arm, starts at the cut centroid. The ring is
	# for filler that would be born inside the chest.
	if (
		not limb
		and not bool(options.get("wound", false))
		and region != "head"
		and _torso_point_clearance(centroid) < 0.12
	):
		spawn_center = _separated_spawn_origin(centroid, direction)
	var gib := GoreGib.new()
	# Stagger trail marks from the run RNG, not the engine-global RNG: the
	# controlled seeded A/B must keep every decal in the same place.
	gib.trail_phase = _rng.randf_range(0.0, gib.trail_interval)
	gib.name = "Gib"
	gib.set_meta("debris_kind", String(options.get("kind", "chunk")))
	if String(options.get("region", "")) != "":
		gib.set_meta("sever_region", String(options.get("region", "")))
	gib.lifetime_seconds = _target.gib_lifetime_seconds
	gib.physics_material_override = _physics_material
	gib.trail_enabled = _target.gib_trails_enabled and bool(options.get("trail", true))
	if gib.trail_enabled:
		# Every piece smears; the trail budget in GoreBlood keeps this from
		# evicting the impact spray and pools.
		gib.max_trail_marks = 8
		gib.trail_size = 0.30
	var collision_points: PackedVector3Array = options.get("collision_points", PackedVector3Array())
	var hull_samples := PackedVector3Array()
	if collision_points.size() >= 4:
		# The geometry helper already decimated the skin and appended every cap
		# vertex. Do not sample this combined list again or the cut face shrinks.
		hull_samples = collision_points
	elif points.size() >= 4:
		var step := maxi(1, int(ceil(points.size() / 96.0)))
		for i in range(0, points.size(), step):
			hull_samples.append(points[i])
	if hull_samples.size() >= 4:
		var shape := ConvexPolygonShape3D.new()
		shape.set_points(hull_samples)
		var collision := CollisionShape3D.new()
		collision.shape = shape
		gib.add_child(collision)
	else:
		var collision := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = 0.12
		collision.shape = sphere
		gib.add_child(collision)
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.mesh = mesh
	var material: Material = options.get("material")
	if material != null:
		# A detached limb keeps its flesh lining and its meat bridge ring: the
		# wet skin override is for the garment surface, and overriding either
		# would paint the inside of the body, or the torn edge of the cut, with
		# the shirt's atlas.
		var meat_surfaces: PackedInt32Array = mesh.get_meta(&"gib_meat_surfaces", PackedInt32Array())
		var wet_by_material := {}
		for surface in mesh.get_surface_count():
			if meat_surfaces.has(surface):
				continue
			var own := mesh.surface_get_material(surface)
			if own != null and own.has_meta(&"gore_lining"):
				continue
			# A gib surface keeps the atlas of the surface it came from. The body's
			# textured surfaces are its garment shader; each material is copied
			# wet rather than replaced by one shared skin material.
			var override: Material = material
			if own != null and _target != null:
				var key := own.get_instance_id()
				if not wet_by_material.has(key):
					wet_by_material[key] = _target.make_wet_surface_material(own)
				override = wet_by_material[key]
			mesh_instance.set_surface_override_material(surface, override)
	if bool(options.get("overlay", true)):
		mesh_instance.material_overlay = _overlay_material
	gib.add_child(mesh_instance)
	var cap_mesh: Mesh = options.get("cap_mesh")
	if cap_mesh != null:
		var cap_instance := MeshInstance3D.new()
		cap_instance.name = "CutCap"
		cap_instance.mesh = cap_mesh
		gib.add_child(cap_instance)
	gib.splat_size = clampf(0.24 + sqrt(float(points.size())) * 0.012, 0.22, 0.7)
	_target.register_gib(gib)
	if _target.debris_root:
		_target.debris_root.add_child(gib)
	else:
		_target.add_child(gib)
	# A severed limb keeps the cut's orientation and leaves along the shot.
	# A chunk still gets a fresh basis so the burst pieces do not all match.
	if limb:
		gib.global_transform = Transform3D(Basis.IDENTITY, spawn_center)
	else:
		var spawn_basis := Basis.from_euler(
			Vector3(
				_pose_rng.randf_range(-PI, PI),
				_pose_rng.randf_range(-PI, PI),
				_pose_rng.randf_range(-PI, PI)
			)
		)
		gib.global_transform = Transform3D(spawn_basis, spawn_center)
	var mass_override := float(options.get("mass", 0.0))
	if mass_override > 0.0:
		# Region mass is the single tuned presentation mass for a large gib,
		# deliberately not the sum of the ragdoll's per-bone values; the vertex
		# count is only a fallback for generic chunks.
		gib.mass = mass_override
	else:
		gib.mass = maxf(0.35, points.size() * 0.002)
	if bool(options.get("has_measure", false)):
		# The gib mesh is already offset around its bounds centre; this custom
		# centre makes a tumbling limb rotate around its meat instead.
		gib.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
		var center_of_mass: Vector3 = options.get("center_of_mass", Vector3.ZERO)
		gib.center_of_mass = center_of_mass
	# A limb leaves along the shot: no pop-up, about ±1.2 rad/s. A chunk keeps
	# a wider cone and about ±2.5 rad/s.
	if limb:
		var limb_dir := direction
		if limb_dir.length_squared() > 0.000001:
			limb_dir = limb_dir.normalized()
		else:
			limb_dir = Vector3.FORWARD
		gib.linear_velocity = limb_dir * launch_speed
		gib.angular_velocity = Vector3(
			_rng.randf_range(-1.2, 1.2),
			_rng.randf_range(-1.2, 1.2),
			_rng.randf_range(-1.2, 1.2)
		)
	else:
		var launch_dir := direction.normalized()
		if launch_dir.length_squared() > 0.000001:
			launch_dir = (
				launch_dir
				+ Vector3(
					_rng.randf_range(-0.12, 0.12),
					_rng.randf_range(-0.03, 0.10),
					_rng.randf_range(-0.12, 0.12)
				)
			).normalized()
		gib.linear_velocity = (
			launch_dir * launch_speed * _rng.randf_range(0.92, 1.08)
			+ Vector3.UP * _rng.randf_range(0.4, 1.2)
		)
		gib.angular_velocity = Vector3(
			_rng.randf_range(-2.5, 2.5), _rng.randf_range(-2.5, 2.5), _rng.randf_range(-2.5, 2.5)
		)
	_budget.limit = _target.max_active_gibs
	_budget.track(gib, String(options.get("kind", "")) == "limb")
	if bool(options.get("emit_burst", false)) and _target.blood:
		_target.blood.spawn_gib_burst(spawn_center, direction)


## The torso's own segment: the facade is the one owner of the rig's torso
## pair, not a named Mixamo bone, so another rig gets its own spine bones.
func _torso_segment() -> Array:
	var segment: Array = _target.torso_segment()
	return [StringName(segment[0]), StringName(segment[1])]


## Signed centre-to-surface distance from the torso capsule. Used to keep a
## detached limb whose cut centroid is just outside the chest from leaving part
## of its hull inside it.
func _torso_point_clearance(point: Vector3) -> float:
	var segment := _torso_segment()
	var a: Vector3 = _target.physical_bone_position(StringName(segment[0]))
	var b: Vector3 = _target.physical_bone_position(StringName(segment[1]))
	var ab: Vector3 = b - a
	var t := 0.0
	if ab.length_squared() > 0.000001:
		t = clampf((point - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	var closest := a + ab * t
	var radius := float(
		_target.collider_radius_by_bone.get(
			String(segment[0]), _target.collider_radius_by_region.get("torso", 0.10)
		)
	)
	return point.distance_to(closest) - radius


## Loose debris starts just outside the torso capsule instead of at the spine
## centre. Without this, burst filler and secondary sever pieces spawn inside
## the chest, which cannot be measured as a clean spawn invariant. The ring uses
## the same collider radius the torso body uses, plus one chunk-radius margin.
func _separated_spawn_origin(origin: Vector3, direction: Vector3) -> Vector3:
	var segment := _torso_segment()
	var radius := float(
		_target.collider_radius_by_bone.get(
			String(segment[0]), _target.collider_radius_by_region.get("torso", 0.10)
		)
	)
	# 0.65 m of radial margin covers the chunk offset, the largest organ hull
	# and the longest detached limb hull (its cut centroid starts 12 mm from
	# the capsule, while its far vertices reach back through it). Two unseeded
	# draws needed 0.498 m of hull radius; 0.50 m put those hulls 78 mm and
	# 21 mm inside, while 0.65 m leaves a positive margin for the same draws.
	var ring := maxf(radius + 0.57, 0.65)
	var a: Vector3 = _target.physical_bone_position(StringName(segment[0]))
	var b: Vector3 = _target.physical_bone_position(StringName(segment[1]))
	var axis: Vector3 = (b - a).normalized()
	if axis.length_squared() < 0.0001:
		axis = Vector3.UP
	# Use the torso segment's nearest centreline point, then displace radially.
	# A launch direction parallel to the spine must not place a piece on the
	# capsule's axis, where it is still inside the chest.
	var along: float = clampf((origin - a).dot(axis), 0.0, (b - a).length())
	var base: Vector3 = a + axis * along
	var radial: Vector3 = direction - axis * direction.dot(axis)
	if radial.length_squared() < 0.0001:
		radial = Vector3.FORWARD - axis * axis.dot(Vector3.FORWARD)
	if radial.length_squared() < 0.0001:
		radial = Vector3.RIGHT - axis * axis.dot(Vector3.RIGHT)
	if radial.length_squared() < 0.0001:
		radial = Vector3.UP
	return base + radial.normalized() * ring


func _random_offset() -> Vector3:
	# Wide enough that two runs do not stack chunks on the same spawn anchor;
	# still under one 0.1 m cell so nothing starts inside the body.
	return Vector3(
		_rng.randf_range(-0.10, 0.10),
		_rng.randf_range(-0.04, 0.14),
		_rng.randf_range(-0.10, 0.10)
	)
