class_name VisceralGib
extends RigidBody3D

## Completely independent world-space detached body part, organ, skull shard,
## bone, meat slab, or dangling intestine link.
##
## ALWAYS `top_level = true` inside the room's `WorldDebris` node — NEVER a
## child of a character model — so detached parts can NEVER stay tethered or
## dragged when the character moves, turns, or ragdolls.
##
## Anti-jam rules: gibs only collide with the world for a short grace window
## after spawning (so organs bursting from the same cavity never wedge inside
## each other), intestines hang from a tearable spring instead of a rigid pin,
## and anything that falls out of the world is removed.

const MAX_WORLD_GIBS := 128
const GIB_LAYER := 4
const WORLD_LAYER := 1
const RAGDOLL_LAYER := 2
const HITBOX_LAYER := 16
const SPAWN_GRACE := 0.4
const MAX_SLICE_DEPTH := 2

## Shared cross-section material for procedural slice caps on baked limbs.
static var cut_material: Material = null
static var _strand_material: StandardMaterial3D = null


## Wet torn-muscle material for tissue strands hanging out of cuts.
static func strand_material() -> StandardMaterial3D:
	if _strand_material == null:
		_strand_material = StandardMaterial3D.new()
		_strand_material.albedo_color = Color(0.25, 0.02, 0.016)
		_strand_material.roughness = 0.42
		_strand_material.metallic_specular = 0.45
		_strand_material.clearcoat_enabled = true
		_strand_material.clearcoat = 0.22
	return _strand_material


## Adds 2-4 strands of torn muscle sticking out of a cut face to `parent`.
static func add_tissue_strands(parent: Node3D, cap_local: Vector3, cap_normal_local: Vector3, cap_r: float) -> void:
	var n := cap_normal_local.normalized() if cap_normal_local.length_squared() > 0.0001 else Vector3.UP
	var t := n.cross(Vector3.UP)
	if t.length_squared() < 0.0001:
		t = n.cross(Vector3.RIGHT)
	t = t.normalized()
	var b := n.cross(t).normalized()
	for i in randi_range(3, 6):
		var mi := MeshInstance3D.new()
		mi.mesh = VisceralAnatomyMeshes.muscle_strip(randi())
		mi.material_override = strand_material()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 2.0
		var lateral := (t * randf_range(-1.0, 1.0) + b * randf_range(-1.0, 1.0))
		var off := lateral.normalized() * cap_r * randf_range(0.15, 0.8) if lateral.length_squared() > 0.0001 else Vector3.ZERO
		var dir := (n + lateral * 0.8).normalized()
		var sc := randf_range(0.35, 0.75)
		var thin := randf_range(0.30, 0.50)
		var half_len := mi.mesh.get_aabb().size.y * 0.5 * sc
		mi.transform = Transform3D(Basis(Quaternion(Vector3.UP, dir)).scaled_local(Vector3(sc * thin, sc, sc * thin)), cap_local + off + dir * (half_len - 0.012))
		parent.add_child(mi)


## Raw cut gore on a detached piece: hanging tissue, a dying arterial spurt, and
## steady dripping from the cut face.
func add_cut_gore(cap_local: Vector3, cap_normal_local: Vector3, cap_r: float) -> void:
	add_tissue_strands(self, cap_local, cap_normal_local, cap_r)
	if blood_system == null or not is_instance_valid(blood_system):
		return
	if blood_system._bleeders.size() < 14:
		blood_system.add_active_bleeder(self, cap_local, randf_range(6.0, 10.0), 1.3, false)
	blood_system.add_arterial_jet(self, cap_local, cap_normal_local.normalized(), randf_range(1.5, 3.0), 0.55)

var gib_kind: StringName = &"chunk" # &"limb", &"head", &"organ", &"bone", &"brain", &"skull_shard", &"gut_link", &"chunk"
var blood_system: VisceralBloodSystem
var break_joint: Joint3D = null
var partner_gib: VisceralGib = null
var bone_material: Material = null
var brain_material: Material = null
var mesh_instance: MeshInstance3D = null
var slice_depth: int = 0
var blood_stamps_left: int = 4

## Soft spring tether (dangling guts): pulls this link toward a node that follows
## the body, and tears free when overstretched or after `tether_time` seconds.
var tether_node: Node3D = null
var tether_local := Vector3.ZERO
var tether_time: float = 0.0
## A limb hanging by tissue: `break_joint` pins it to the stump until this many
## seconds pass or the limb is shot, then the last tissue tears.
var hang_seconds: float = 0.0

var _stamp_cooldown: float = 0.0
var _popped: bool = false
var _grace: float = SPAWN_GRACE

static var _all_gibs: Array[VisceralGib] = []


func _ready() -> void:
	top_level = true
	collision_layer = GIB_LAYER
	collision_mask = WORLD_LAYER
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 2
	linear_damp = maxf(linear_damp, 0.35)
	angular_damp = maxf(angular_damp, 0.55)
	var pm := PhysicsMaterial.new()
	pm.friction = 0.88
	pm.bounce = 0.14
	physics_material_override = pm
	body_entered.connect(_on_body_entered)
	_register_self()


func _exit_tree() -> void:
	_all_gibs.erase(self)


func _physics_process(delta: float) -> void:
	if _stamp_cooldown > 0.0:
		_stamp_cooldown -= delta
	if _grace > 0.0:
		_grace -= delta
		if _grace <= 0.0 and gib_kind != &"gut_link":
			# After the spawn window, parts also collide with ragdolls and standing
			# bodies so they can't sink into a corpse or pass through a guard.
			collision_mask = WORLD_LAYER | GIB_LAYER | RAGDOLL_LAYER | HITBOX_LAYER
	if tether_node != null:
		_tick_tether(delta)
	if hang_seconds > 0.0:
		hang_seconds -= delta
		if hang_seconds <= 0.0:
			_tear_hang()
	if global_position.y < -4.0:
		queue_free()
		return
	# Never let a wedged piece spin itself into a blur.
	if angular_velocity.length_squared() > 900.0:
		angular_velocity = angular_velocity.limit_length(30.0)


func _tick_tether(delta: float) -> void:
	if not is_instance_valid(tether_node) or not tether_node.is_inside_tree():
		_release_tether()
		return
	tether_time -= delta
	var target := tether_node.global_transform * tether_local
	var d := target - global_position
	if tether_time <= 0.0 or d.length() > 0.42:
		_release_tether()
		return
	var omega := 20.0
	var force := d * (omega * omega) - linear_velocity * (2.0 * omega * 0.75)
	apply_central_force(force * mass)


## Collide with nothing while it hangs on the body (it would otherwise rest on
## the standing body's own capsule); normal collisions return after `seconds`
## or when the hang tears.
func hold_without_collision(seconds: float) -> void:
	_grace = maxf(_grace, seconds)
	collision_mask = 0


func _tear_hang() -> void:
	hang_seconds = 0.0
	if collision_mask == 0:
		collision_mask = WORLD_LAYER
		_grace = minf(_grace, 0.15)
	sleeping = false
	if break_joint != null and is_instance_valid(break_joint):
		break_joint.queue_free()
		break_joint = null
		if blood_system != null and is_instance_valid(blood_system):
			blood_system.spawn_directional_spray(global_position, Vector3.DOWN, 18, 0.7, 2.2, 0.6, 0.9)


func _release_tether() -> void:
	tether_node = null
	sleeping = false
	if blood_system != null and is_instance_valid(blood_system):
		blood_system.spawn_directional_spray(global_position, Vector3.DOWN, 14, 0.6, 2.0, 0.6, 0.9)


## Called directly by GoreProjectile when a bullet or shotgun pellet hits a
## detached limb, head, organ, or intestine link!
func receive_visceral_hit(
	hit_pos: Vector3,
	hit_normal: Vector3,
	shot_dir: Vector3,
	damage: float,
	impulse: float,
	_kind: StringName = &"pierce"
) -> void:
	sleeping = false
	if blood_system != null and is_instance_valid(blood_system):
		blood_system.spawn_bullet_impact(hit_pos, hit_normal, shot_dir, damage, 2)

	if tether_node != null:
		_release_tether()
	if hang_seconds > 0.0:
		_tear_hang()

	# Break elbow/knee hinge OR tear a dangling intestine chain free from the body!
	if break_joint != null and is_instance_valid(break_joint):
		break_joint.queue_free()
		break_joint = null
		if partner_gib != null and is_instance_valid(partner_gib):
			partner_gib.break_joint = null
			partner_gib.sleeping = false
			partner_gib.apply_central_impulse(
				(shot_dir + Vector3(0, 0.35, 0)).normalized() * clampf(impulse * 0.35, 0.8, 3.0)
			)
		if blood_system != null and is_instance_valid(blood_system):
			blood_system.spawn_mist(hit_pos, hit_normal * 0.6 + Vector3(0, 0.3, 0), 0.32, 0.34, 0.72)

	# Shoot a detached head on the floor -> pop it into skull shards & brain chunks!
	if gib_kind == &"head" and not _popped and damage >= 28.0:
		_pop_severed_head(hit_pos, shot_dir)
		return

	# Shoot a severed limb or organ -> cut it in two where the round went through.
	if damage >= 22.0 and slice_at(hit_pos, shot_dir, impulse):
		return

	apply_impulse(
		shot_dir.normalized() * clampf(impulse * 0.32, 0.6, 3.6) + Vector3(0, 0.65, 0),
		hit_pos - global_position
	)
	apply_torque_impulse(
		Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.25
	)


func can_slice() -> bool:
	if mesh_instance == null or not is_instance_valid(mesh_instance) or mesh_instance.mesh == null:
		return false
	if slice_depth >= MAX_SLICE_DEPTH or not mesh_instance.scale.is_equal_approx(Vector3.ONE):
		return false
	var longest := mesh_instance.mesh.get_aabb().get_longest_axis_size()
	if gib_kind == &"limb":
		return longest >= 0.15
	if gib_kind == &"organ":
		return longest >= 0.07
	return false


## Cuts this gib at a world point. The plane runs across the piece's long axis
## with a random tilt, so no two cuts look the same.
func slice_at(world_point: Vector3, push_dir: Vector3, impulse: float = 4.0) -> bool:
	if not can_slice():
		return false
	var mesh := mesh_instance.mesh
	var aabb := mesh.get_aabb()
	var axis := Vector3.ZERO
	axis[aabb.get_longest_axis_index()] = 1.0
	var tilt := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.45
	var n_local := (axis + tilt).normalized()
	var p_local := to_local(world_point)
	# Keep the cut inside the middle of the piece so both halves have substance.
	var along := (p_local - aabb.get_center()).dot(axis)
	var half := aabb.get_longest_axis_size() * 0.5
	along = clampf(along, -half * 0.55, half * 0.55)
	p_local = aabb.get_center() + axis * along + (p_local - aabb.get_center() - axis * (p_local - aabb.get_center()).dot(axis)) * 0.3

	var cap_mat := cut_material if mesh_instance.material_override == null else null
	var res := VisceralMeshSlicer.slice(mesh, p_local, n_local, cap_mat)
	if res.is_empty():
		return false

	var parent := get_parent() as Node3D
	if parent == null:
		return false
	var xf := global_transform
	var n_world := (xf.basis * n_local).normalized()
	var split_push := (push_dir.normalized() * 0.4 + Vector3(0, 0.3, 0)) * clampf(impulse * 0.25, 0.5, 2.5)
	var cap_world: Vector3 = xf * (res["cap_center"] as Vector3)
	var cap_r := float(res["cap_radius"])
	var pieces: Array[VisceralGib] = []
	for side in [1.0, -1.0]:
		var key := "pos" if side > 0.0 else "neg"
		var piece := _spawn_slice_piece(
			parent,
			res[key + "_mesh"],
			xf * (res[key + "_centroid"] as Vector3),
			xf.basis,
			res[key + "_points"],
			linear_velocity + n_world * side * 1.1 + split_push,
			mass * 0.5
		)
		pieces.append(piece)
		if gib_kind == &"limb" and bone_material != null:
			_add_cap_bone_stub(piece, cap_world, -n_world * side, cap_r)
		piece.add_cut_gore(piece.to_local(cap_world), piece.global_transform.basis.inverse() * (-n_world * side), cap_r)
	if blood_system != null and is_instance_valid(blood_system):
		blood_system.spawn_directional_spray(cap_world, n_world, 40, 1.5, 5.0, 0.6, 1.0)
		blood_system.spawn_directional_spray(cap_world, -n_world, 40, 1.5, 5.0, 0.6, 1.0)
	if break_joint != null and is_instance_valid(break_joint):
		break_joint.queue_free()
	queue_free()
	return true


func _spawn_slice_piece(
	parent: Node3D, mesh: ArrayMesh, world_center: Vector3, basis_w: Basis,
	pts: PackedVector3Array, vel: Vector3, piece_mass: float
) -> VisceralGib:
	var g := VisceralGib.new()
	g.name = "VisceralSlice_" + String(gib_kind)
	g.gib_kind = gib_kind
	g.mass = maxf(piece_mass, 0.08)
	g.blood_system = blood_system
	g.bone_material = bone_material
	g.brain_material = brain_material
	g.slice_depth = slice_depth + 1
	g.blood_stamps_left = 4
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mesh_instance.material_override
	mi.extra_cull_margin = 4.0
	g.add_child(mi)
	g.mesh_instance = mi
	var shape := CollisionShape3D.new()
	if pts.size() >= 6:
		var hull := ConvexPolygonShape3D.new()
		hull.points = pts
		shape.shape = hull
	else:
		var box := BoxShape3D.new()
		box.size = mesh.get_aabb().size.max(Vector3(0.03, 0.03, 0.03))
		shape.shape = box
		shape.position = mesh.get_aabb().get_center()
	g.add_child(shape)
	parent.add_child(g)
	g.global_transform = Transform3D(basis_w, world_center)
	g.reset_physics_interpolation()
	g.linear_velocity = vel
	g.angular_velocity = angular_velocity + Vector3(randf_range(-4, 4), randf_range(-4, 4), randf_range(-4, 4))
	return g


func _add_cap_bone_stub(piece: VisceralGib, cap_world: Vector3, out_world: Vector3, cap_r: float) -> void:
	var stub := MeshInstance3D.new()
	stub.mesh = VisceralAnatomyMeshes.broken_bone_stub()
	stub.material_override = bone_material
	stub.extra_cull_margin = 4.0
	piece.add_child(stub)
	var r := clampf(cap_r * 0.22, 0.007, 0.016)
	var l := clampf(cap_r * 0.55, 0.018, 0.040)
	var b := Basis(Quaternion(Vector3.UP, out_world.normalized())).scaled_local(Vector3(r, l, r))
	stub.global_transform = Transform3D(b, cap_world - out_world.normalized() * (l * 0.35))


func _pop_severed_head(hit_pos: Vector3, shot_dir: Vector3) -> void:
	_popped = true
	var parent := get_parent() as Node3D
	if blood_system != null and is_instance_valid(blood_system):
		blood_system.spawn_catastrophic_burst(global_position, 0.9, shot_dir)
	if parent != null:
		for i in 4:
			var shard := create_simple(
				parent,
				VisceralAnatomyMeshes.skull_shard(i),
				bone_material,
				global_position + Vector3(randf_range(-0.05, 0.05), randf_range(0.0, 0.08), randf_range(-0.05, 0.05)),
				(shot_dir * 0.5 + Vector3(randf_range(-1, 1), randf_range(0.4, 1.4), randf_range(-1, 1))).normalized() * randf_range(2.2, 4.8),
				0.18,
				&"skull_shard",
				blood_system
			)
			shard.blood_stamps_left = 2
		for i in 3:
			var br := create_simple(
				parent,
				VisceralAnatomyMeshes.brain_chunk(i),
				brain_material,
				global_position + Vector3(randf_range(-0.04, 0.04), randf_range(0.0, 0.06), randf_range(-0.04, 0.04)),
				(shot_dir * 0.4 + Vector3(randf_range(-1, 1), randf_range(0.3, 1.2), randf_range(-1, 1))).normalized() * randf_range(1.6, 3.8),
				0.22,
				&"brain",
				blood_system
			)
			br.blood_stamps_left = 3
	queue_free()


func _on_body_entered(_body: Node) -> void:
	if blood_stamps_left <= 0 or _stamp_cooldown > 0.0:
		return
	var spd := linear_velocity.length()
	if spd < 0.75:
		return
	if blood_system == null or not is_instance_valid(blood_system):
		return
	_stamp_cooldown = 0.22
	blood_stamps_left -= 1
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var q := PhysicsRayQueryParameters3D.create(
		global_position + Vector3(0, 0.08, 0),
		global_position + Vector3(0, -0.35, 0),
		WORLD_LAYER
	)
	var res := space.intersect_ray(q)
	if res.is_empty():
		return
	if gib_kind == &"limb" or gib_kind == &"head" or gib_kind == &"organ":
		if spd > 1.6:
			blood_system.spawn_streak(res["position"], res["normal"], linear_velocity.normalized(), randf_range(0.38, 0.78), randf_range(0.18, 0.34))
		else:
			blood_system.spawn_pool(res["position"], res["normal"], randf_range(0.36, 0.62), randf_range(3.5, 6.0))
	else:
		blood_system.spawn_spatter(res["position"], res["normal"], randf_range(0.16, 0.32))


static func create_simple(
	debris_parent: Node3D,
	mesh: Mesh,
	material: Material,
	world_pos: Vector3,
	velocity: Vector3,
	gib_mass: float,
	kind: StringName,
	blood: VisceralBloodSystem,
	initial_basis: Basis = Basis.IDENTITY,
	mesh_scale: Vector3 = Vector3.ONE
) -> VisceralGib:
	var gib := VisceralGib.new()
	gib.name = "VisceralGib_" + String(kind)
	gib.gib_kind = kind
	gib.mass = maxf(gib_mass, 0.08)
	gib.blood_system = blood

	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	if material != null:
		mi.material_override = material
	mi.scale = mesh_scale
	mi.extra_cull_margin = 4.0
	gib.add_child(mi)
	gib.mesh_instance = mi

	var aabb := mesh.get_aabb()
	var sz := aabb.size * mesh_scale
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(sz.x, 0.03), maxf(sz.y, 0.025), maxf(sz.z, 0.03))
	shape.shape = box
	shape.position = aabb.get_center() * mesh_scale
	gib.add_child(shape)

	debris_parent.add_child(gib)
	var rot := initial_basis
	if rot == Basis.IDENTITY and kind != &"limb" and kind != &"head":
		rot = Basis.from_euler(Vector3(randf_range(-PI, PI), randf_range(-PI, PI), randf_range(-PI, PI)))
	gib.global_transform = Transform3D(rot, world_pos)
	gib.reset_physics_interpolation()
	gib.linear_velocity = velocity
	gib.angular_velocity = Vector3(randf_range(-5.5, 5.5), randf_range(-5.5, 5.5), randf_range(-5.5, 5.5))
	return gib


## Spawns a pre-baked textured severed limb / head piece with convex collision
## hull at its exact world centroid, preserving orientation and velocity.
static func create_from_baked_zone(
	debris_parent: Node3D,
	baked: Dictionary,
	velocity: Vector3,
	angular_vel: Vector3,
	gib_mass: float,
	kind: StringName,
	blood: VisceralBloodSystem,
	bone_mat: Material = null,
	brain_mat: Material = null
) -> VisceralGib:
	var mesh: ArrayMesh = baked.get("mesh") as ArrayMesh
	if mesh == null:
		return null
	var centroid: Vector3 = baked.get("centroid", Vector3.ZERO)
	var pts: PackedVector3Array = baked.get("collision_points", PackedVector3Array())

	var gib := VisceralGib.new()
	gib.name = "VisceralLimb_" + String(kind)
	gib.gib_kind = kind
	gib.mass = maxf(gib_mass, 0.35)
	gib.blood_system = blood
	gib.bone_material = bone_mat
	gib.brain_material = brain_mat
	gib.blood_stamps_left = 5

	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.extra_cull_margin = 4.0
	gib.add_child(mi)
	gib.mesh_instance = mi

	# Add a splintered protruding bone stub on the detached limb's cut cap too!
	if bone_mat != null and baked.has("cap_world_pos") and kind == &"limb":
		var cap_local: Vector3 = (baked["cap_world_pos"] as Vector3) - centroid
		var cap_nrm: Vector3 = baked["cap_world_normal"]
		var cap_r := float(baked.get("cap_radius", 0.05))
		var stub := MeshInstance3D.new()
		stub.mesh = VisceralAnatomyMeshes.broken_bone_stub()
		stub.material_override = bone_mat
		stub.extra_cull_margin = 4.0
		var b := Basis(Quaternion(Vector3.UP, cap_nrm.normalized()))
		var r := clampf(cap_r * 0.22, 0.008, 0.018)
		var l := clampf(cap_r * 0.55, 0.020, 0.042)
		stub.transform = Transform3D(b.scaled_local(Vector3(r, l, r)), cap_local - cap_nrm * (l * 0.35))
		gib.add_child(stub)

	var shape := CollisionShape3D.new()
	if pts.size() >= 6:
		var hull := ConvexPolygonShape3D.new()
		hull.points = pts
		shape.shape = hull
	else:
		var aabb := mesh.get_aabb()
		var box := BoxShape3D.new()
		box.size = Vector3(maxf(aabb.size.x, 0.08), maxf(aabb.size.y, 0.08), maxf(aabb.size.z, 0.08))
		shape.shape = box
		shape.position = aabb.get_center()
	gib.add_child(shape)

	debris_parent.add_child(gib)
	gib.global_transform = Transform3D(Basis.IDENTITY, centroid)
	gib.reset_physics_interpolation()
	gib.linear_velocity = velocity
	gib.angular_velocity = angular_vel
	if baked.has("cap_world_pos") and (kind == &"limb" or kind == &"head"):
		gib.add_cut_gore(
			(baked["cap_world_pos"] as Vector3) - centroid,
			baked.get("cap_world_normal", Vector3.UP),
			float(baked.get("cap_radius", 0.05))
		)
	return gib


## Spawns a dangling glossy physics intestine rope. The first link hangs from
## `anchor_node` (any node that follows the body, e.g. a BoneAttachment3D) on a
## tearable spring, so the guts swing with the body and eventually rip free
## and spill onto the floor. With no anchor the chain simply tumbles out.
static func spawn_intestine_chain(
	debris_parent: Node3D,
	anchor_node: Node3D,
	world_origin: Vector3,
	out_dir: Vector3,
	gut_material: Material,
	blood: VisceralBloodSystem,
	link_count: int = 6
) -> Array[VisceralGib]:
	var links: Array[VisceralGib] = []
	var link_len := 0.088
	var mesh := VisceralAnatomyMeshes.intestine_link(link_len, 0.017)
	var out_n := out_dir.normalized() if out_dir.length_squared() > 0.0001 else Vector3.FORWARD
	var step_dir := (out_n * 0.45 + Vector3.DOWN * 0.85).normalized()
	var prev_gib: VisceralGib = null
	# Start the rope just outside the body so it never spawns wedged inside the torso.
	var start := world_origin + out_n * 0.06

	for i in link_count:
		var arch := out_n * (0.03 + float(i) * 0.016) + Vector3.DOWN * (link_len * (float(i) + 0.45))
		var pos := start + arch
		var gib := VisceralGib.new()
		gib.name = "VisceralGutLink_%d" % i
		gib.gib_kind = &"gut_link"
		gib.mass = 0.14
		gib.linear_damp = 1.6
		gib.angular_damp = 2.6
		gib.blood_system = blood
		gib.blood_stamps_left = 3

		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = gut_material
		mi.extra_cull_margin = 4.0
		gib.add_child(mi)
		gib.mesh_instance = mi

		var col := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.016
		cap.height = link_len * 0.82
		col.shape = cap
		gib.add_child(col)

		debris_parent.add_child(gib)
		var b := Basis(Quaternion(Vector3.UP, -step_dir))
		gib.global_transform = Transform3D(b, pos)
		gib.reset_physics_interpolation()
		gib.linear_velocity = out_n * randf_range(0.45, 1.05) + Vector3(0, -0.35, 0)

		if i == 0 and anchor_node != null and is_instance_valid(anchor_node):
			gib.tether_node = anchor_node
			gib.tether_local = anchor_node.global_transform.affine_inverse() * pos
			gib.tether_time = randf_range(3.5, 7.0)
		if prev_gib != null:
			var joint := PinJoint3D.new()
			joint.name = "GutJoint_%d" % i
			joint.top_level = true
			debris_parent.add_child(joint)
			joint.global_position = start + out_n * (0.03 + float(i) * 0.014) + Vector3.DOWN * (link_len * float(i))
			joint.node_a = prev_gib.get_path()
			joint.node_b = gib.get_path()
			joint.exclude_nodes_from_collision = true
			gib.break_joint = joint
			gib.partner_gib = prev_gib

		links.append(gib)
		prev_gib = gib
	return links


static func clear_all_world_gibs() -> void:
	var copy := _all_gibs.duplicate()
	_all_gibs.clear()
	for g in copy:
		if is_instance_valid(g):
			if g.break_joint != null and is_instance_valid(g.break_joint):
				g.break_joint.queue_free()
			g.queue_free()


func _register_self() -> void:
	_all_gibs.append(self)
	if _all_gibs.size() <= MAX_WORLD_GIBS:
		return
	# Evict oldest small chunk/shard first so limbs and major organs stay!
	var victim_idx := 0
	for i in _all_gibs.size() - 1:
		var k := _all_gibs[i].gib_kind
		if k == &"chunk" or k == &"skull_shard" or k == &"brain" or k == &"bone":
			victim_idx = i
			break
	var victim := _all_gibs[victim_idx]
	_all_gibs.remove_at(victim_idx)
	if is_instance_valid(victim):
		if victim.break_joint != null and is_instance_valid(victim.break_joint):
			victim.break_joint.queue_free()
		victim.queue_free()
