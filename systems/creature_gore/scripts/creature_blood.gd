class_name CreatureBlood
extends Node3D
## Blood that flies, lands and stays, ported from Gore--Test's visceral blood
## system and cut down to three draw calls: one instanced droplet mesh, one
## instanced splat mesh (floor splats, wall streaks and growing pools) and the
## pooled mist bursts that [Gore] already owns.
##
## It also owns the creature gibs (severed limbs, organs and corpses): one
## bounded ring of rigid bodies that freezes pieces once they settle.
##
## Lives under the SceneTree root like the Gore ring, so a room change parks it
## and [method retire_room] wipes the room's blood.

const MAX_DROPLETS := 360
const MAX_SPLATS := 220
const MAX_GIBS := 28
const MAX_CORPSES := 14
const MAX_JETS := 16
const WORLD_MASK := 1
const DROPLET_LIFE := 2.6
const GIB_SETTLE := 4.0

const SPLAT_SHADER := preload("res://systems/creature_gore/shaders/creature_splat.gdshader")
const DROPLET_SHADER := preload("res://systems/creature_gore/shaders/creature_droplet.gdshader")

static var _instance: CreatureBlood

var _drops: MultiMeshInstance3D
var _drop_pos := PackedVector3Array()
var _drop_vel := PackedVector3Array()
var _drop_col := PackedColorArray()
var _drop_glow := PackedFloat32Array()
var _drop_size := PackedFloat32Array()
var _drop_life := PackedFloat32Array()
var _drop_floor := PackedFloat32Array()
var _drop_stretch := PackedFloat32Array()
var _drop_cursor := 0
var _drop_live := 0

var _splats: MultiMeshInstance3D
var _splat_cursor := 0
var _splat_used := 0
## Pools grow after they are placed: [index, xform, from_scale, to_scale, t, duration].
var _growing: Array = []

## Arterial jets and dripping stumps: anchor node, local direction, colour data.
var _jets: Array[Dictionary] = []

var _gibs: Array[RigidBody3D] = []
var _gib_cursor := 0
var _corpses: Array[Node3D] = []


## Create the FX root ahead of the first hit (Main calls this at boot).
static func prewarm() -> void:
	get_instance()


static func get_instance() -> CreatureBlood:
	if _instance != null and is_instance_valid(_instance):
		return _instance
	var loop := Engine.get_main_loop() as SceneTree
	if loop == null or loop.root == null:
		return null
	_instance = CreatureBlood.new()
	_instance.name = "CreatureBlood"
	loop.root.add_child.call_deferred(_instance)
	return _instance


static func enabled() -> bool:
	return CreatureGoreHost.enabled()


func _ready() -> void:
	_build_droplets()
	_build_splats()
	CreatureGoreHost.disable_dynamic(self)


static func clear() -> void:
	if _instance != null and is_instance_valid(_instance):
		_instance.queue_free()
	_instance = null


## A room was left: its blood, its corpses and its pieces go with it.
static func retire_room() -> void:
	if _instance == null or not is_instance_valid(_instance):
		return
	_instance._wipe()


func _wipe() -> void:
	if _splats != null:
		for i in MAX_SPLATS:
			_splats.multimesh.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0, -500, 0)))
	_splat_used = 0
	_growing.clear()
	_drop_life.fill(0.0)
	_drop_live = 0
	_jets.clear()
	for gib in _gibs:
		if is_instance_valid(gib):
			gib.queue_free()
	_gibs.clear()
	for corpse in _corpses:
		if is_instance_valid(corpse):
			corpse.queue_free()
	_corpses.clear()


# ---------------------------------------------------------------- renderers

func _build_droplets() -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	mesh.radial_segments = 6
	mesh.rings = 4
	var mat := ShaderMaterial.new()
	mat.shader = DROPLET_SHADER
	mesh.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = MAX_DROPLETS
	mm.visible_instance_count = MAX_DROPLETS
	_drops = MultiMeshInstance3D.new()
	_drops.name = "Droplets"
	_drops.multimesh = mm
	_drops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_drops.extra_cull_margin = 16384.0
	add_child(_drops)
	_drop_pos.resize(MAX_DROPLETS)
	_drop_vel.resize(MAX_DROPLETS)
	_drop_col.resize(MAX_DROPLETS)
	_drop_glow.resize(MAX_DROPLETS)
	_drop_size.resize(MAX_DROPLETS)
	_drop_life.resize(MAX_DROPLETS)
	_drop_floor.resize(MAX_DROPLETS)
	_drop_stretch.resize(MAX_DROPLETS)
	_drop_life.fill(0.0)
	var hidden := Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0, -500, 0))
	for i in MAX_DROPLETS:
		mm.set_instance_transform(i, hidden)


func _build_splats() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var mat := ShaderMaterial.new()
	mat.shader = SPLAT_SHADER
	quad.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = MAX_SPLATS
	_splats = MultiMeshInstance3D.new()
	_splats.name = "Splats"
	_splats.multimesh = mm
	_splats.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_splats.extra_cull_margin = 16384.0
	add_child(_splats)
	var hidden := Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0, -500, 0))
	for i in MAX_SPLATS:
		mm.set_instance_transform(i, hidden)


# ---------------------------------------------------------------- public FX

## One droplet. `floor_y` is where it lands and leaves a splat.
func add_droplet(pos: Vector3, vel: Vector3, color: Color, glow: float, size: float,
		floor_y: float, stretch := 1.4) -> void:
	if _drops == null:
		return
	var i := _drop_cursor
	_drop_cursor = (_drop_cursor + 1) % MAX_DROPLETS
	_drop_pos[i] = pos
	_drop_vel[i] = vel
	_drop_col[i] = color
	_drop_glow[i] = glow
	_drop_size[i] = size
	_drop_life[i] = DROPLET_LIFE
	_drop_floor[i] = floor_y
	_drop_stretch[i] = stretch
	_drop_live = mini(_drop_live + 1, MAX_DROPLETS)
	_drops.multimesh.set_instance_color(i, color)
	_drops.multimesh.set_instance_custom_data(i, Color(glow, 0, 0, 0))


## A spray cone of droplets from `pos` along `dir`.
func spray(pos: Vector3, dir: Vector3, count: int, speed_min: float, speed_max: float,
		spread: float, color: Color, glow: float, stretch := 1.4) -> void:
	if count <= 0:
		return
	var floor_y := floor_below(pos)
	var d := dir.normalized() if dir.length_squared() > 0.0001 else Vector3.UP
	for k in count:
		var jitter := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * spread
		var v := (d + jitter).normalized() * randf_range(speed_min, speed_max)
		v.y += randf_range(0.3, 1.6)
		add_droplet(pos, v, color, glow, randf_range(0.018, 0.05), floor_y, stretch)


## A decal flat on a surface. `shape`: 0 splat, 1 streak, 2 pool.
func add_splat(pos: Vector3, normal: Vector3, size: float, color: Color, glow: float,
		shape := 0, grow_seconds := 0.0, stretch := 1.0, up_hint := Vector3.ZERO) -> void:
	if _splats == null:
		return
	var n := normal.normalized() if normal.length_squared() > 0.0001 else Vector3.UP
	var basis := _basis_facing(n, up_hint)
	var scale := Vector3(size, size * stretch, 1.0)
	var xf := Transform3D(basis * Basis.from_scale(scale),
		pos + n * (0.012 + float(_splat_cursor % 7) * 0.0012))
	var i := _splat_cursor
	_splat_cursor = (_splat_cursor + 1) % MAX_SPLATS
	_splat_used = mini(_splat_used + 1, MAX_SPLATS)
	_splats.multimesh.set_instance_color(i, Color(color.r, color.g, color.b, 0.92))
	_splats.multimesh.set_instance_custom_data(i, Color(randf(), float(shape), glow, 0.0))
	for g in range(_growing.size() - 1, -1, -1):
		if int(_growing[g][0]) == i:
			_growing.remove_at(g)
	if grow_seconds > 0.0:
		var start := Transform3D(basis * Basis.from_scale(Vector3(size * 0.15, size * 0.15 * stretch, 1.0)), xf.origin)
		_splats.multimesh.set_instance_transform(i, start)
		_growing.append([i, basis, xf.origin, size, stretch, 0.0, grow_seconds])
	else:
		_splats.multimesh.set_instance_transform(i, xf)


## Arterial jet or a drip from a stump / gib. `anchor` is followed until freed.
func add_jet(anchor: Node3D, local_dir: Vector3, color: Color, glow: float, seconds: float,
		rate := 40.0, speed := 3.5, stretch := 1.4) -> void:
	if anchor == null:
		return
	if _jets.size() >= MAX_JETS:
		_jets.pop_front()
	_jets.append({
		"anchor": anchor, "dir": local_dir.normalized(), "color": color, "glow": glow,
		"time": seconds, "total": seconds, "rate": rate, "speed": speed, "acc": 0.0,
		"floor": floor_below(anchor.global_position), "probe": 0.0, "stretch": stretch,
	})


## The world surface under a point, from one ray. Falls back to 4 m below.
func floor_below(pos: Vector3) -> float:
	var hit := ray(pos + Vector3.UP * 0.1, pos + Vector3.DOWN * 6.0)
	if hit.is_empty():
		return pos.y - 4.0
	return (hit["position"] as Vector3).y


func ray(from: Vector3, to: Vector3) -> Dictionary:
	if not is_inside_tree():
		return {}
	var space := get_world_3d().direct_space_state
	if space == null:
		return {}
	var query := PhysicsRayQueryParameters3D.create(from, to, WORLD_MASK)
	query.collide_with_areas = false
	return space.intersect_ray(query)


# ---------------------------------------------------------------- gibs

## A rigid piece of creature: a severed limb, an organ or a shell shard.
func spawn_gib(mesh: Mesh, xf: Transform3D, half_extents: Vector3, velocity: Vector3,
		spin: Vector3, bleed_color := Color.TRANSPARENT, bleed_glow := 0.0,
		materials: Array = [], mesh_scale := Vector3.ONE, node: Node3D = null) -> RigidBody3D:
	if (mesh == null and node == null) or not is_inside_tree():
		if node != null:
			node.free()
		return null
	var body := RigidBody3D.new()
	body.collision_layer = 0
	body.collision_mask = WORLD_MASK
	body.mass = clampf(half_extents.x * half_extents.y * half_extents.z * 60.0, 0.2, 6.0)
	body.continuous_cd = true
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = (half_extents * 2.0).max(Vector3.ONE * 0.04)
	shape.shape = box
	body.add_child(shape)
	if node != null:
		body.add_child(node)
	else:
		var mi := MeshInstance3D.new()
		mi.name = "Mesh"
		mi.mesh = mesh
		mi.scale = mesh_scale
		for s in mini(materials.size(), mesh.get_surface_count()):
			if materials[s] != null:
				mi.set_surface_override_material(s, materials[s])
		body.add_child(mi)
	add_child(body)
	body.global_transform = xf
	body.linear_velocity = velocity
	body.angular_velocity = spin
	body.set_meta(&"settle_at", Time.get_ticks_msec() + int(GIB_SETTLE * 1000.0))
	CreatureGoreHost.disable_dynamic(body)
	if bleed_color.a > 0.0:
		add_jet(body, Vector3.UP, bleed_color, bleed_glow, 1.2, 22.0, 0.6)
	_gibs.append(body)
	while _gibs.size() > MAX_GIBS:
		var old: RigidBody3D = _gibs.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	return body


## A baked, posed body left on the floor. Room-scoped through [method retire_room].
func keep_corpse(node: Node3D) -> void:
	_corpses.append(node)
	while _corpses.size() > MAX_CORPSES:
		var old: Node3D = _corpses.pop_front()
		if is_instance_valid(old):
			old.queue_free()


# ---------------------------------------------------------------- simulation

func _physics_process(delta: float) -> void:
	_tick_jets(delta)
	_tick_droplets(delta)
	_tick_growth(delta)
	_tick_gibs()


func _tick_droplets(delta: float) -> void:
	if _drop_live <= 0:
		return
	var mm := _drops.multimesh
	var hidden := Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0, -500, 0))
	var live := 0
	var gravity := Vector3(0, -14.0, 0)
	for i in MAX_DROPLETS:
		var life := _drop_life[i]
		if life <= 0.0:
			continue
		life -= delta
		var v := _drop_vel[i] + gravity * delta
		v *= 1.0 - 0.6 * delta
		var p := _drop_pos[i] + v * delta
		if p.y <= _drop_floor[i] or life <= 0.0:
			if p.y <= _drop_floor[i] + 0.05 and randf() < 0.45:
				var size := _drop_size[i] * randf_range(3.0, 6.5)
				var hdir := Vector3(v.x, 0, v.z)
				add_splat(Vector3(p.x, _drop_floor[i], p.z), Vector3.UP, size,
					_drop_col[i], _drop_glow[i] * 0.5, 0, 0.0,
					1.0 + clampf(hdir.length() * 0.25, 0.0, 1.5), hdir)
			_drop_life[i] = 0.0
			mm.set_instance_transform(i, hidden)
			continue
		_drop_life[i] = life
		_drop_pos[i] = p
		_drop_vel[i] = v
		live += 1
		var s := _drop_size[i]
		var speed := v.length()
		var basis: Basis
		if speed > 0.5:
			var fwd := v / speed
			var side := fwd.cross(Vector3.UP if absf(fwd.y) < 0.95 else Vector3.RIGHT).normalized()
			var up := side.cross(fwd).normalized()
			var stretch := 1.0 + minf(speed * 0.12, 1.0) * _drop_stretch[i]
			basis = Basis(side * s, up * s, -fwd * s * stretch)
		else:
			basis = Basis().scaled(Vector3.ONE * s)
		mm.set_instance_transform(i, Transform3D(basis, p))
	_drop_live = live


func _tick_growth(delta: float) -> void:
	if _growing.is_empty():
		return
	for g in range(_growing.size() - 1, -1, -1):
		var e: Array = _growing[g]
		e[5] = float(e[5]) + delta
		var t := clampf(float(e[5]) / float(e[6]), 0.0, 1.0)
		var eased := 1.0 - pow(1.0 - t, 2.2)
		var size := float(e[3]) * lerpf(0.15, 1.0, eased)
		var basis: Basis = e[1]
		_splats.multimesh.set_instance_transform(int(e[0]),
			Transform3D(basis * Basis.from_scale(Vector3(size, size * float(e[4]), 1.0)), e[2]))
		if t >= 1.0:
			_growing.remove_at(g)


func _tick_jets(delta: float) -> void:
	for j in range(_jets.size() - 1, -1, -1):
		var jet: Dictionary = _jets[j]
		var anchor_ref = jet["anchor"]
		if not is_instance_valid(anchor_ref) or not (anchor_ref as Node3D).is_inside_tree():
			_jets.remove_at(j)
			continue
		var anchor := anchor_ref as Node3D
		jet["time"] = float(jet["time"]) - delta
		if float(jet["time"]) <= 0.0:
			_jets.remove_at(j)
			continue
		jet["probe"] = float(jet["probe"]) - delta
		if float(jet["probe"]) <= 0.0:
			jet["probe"] = 0.3
			jet["floor"] = floor_below(anchor.global_position)
		var fade := float(jet["time"]) / float(jet["total"])
		# Arterial pulse: the heart is still pushing.
		var pulse := 0.45 + 0.55 * maxf(0.0, sin(Time.get_ticks_msec() * 0.011))
		jet["acc"] = float(jet["acc"]) + float(jet["rate"]) * delta * (0.3 + 0.7 * fade)
		var dir: Vector3 = anchor.global_transform.basis.orthonormalized() * (jet["dir"] as Vector3)
		while float(jet["acc"]) >= 1.0:
			jet["acc"] = float(jet["acc"]) - 1.0
			var jitter := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.25
			var v := (dir + jitter).normalized() * float(jet["speed"]) * pulse * (0.4 + 0.6 * fade)
			add_droplet(anchor.global_position, v, jet["color"], float(jet["glow"]),
				randf_range(0.015, 0.035), float(jet["floor"]), float(jet["stretch"]))


func _tick_gibs() -> void:
	if _gibs.is_empty():
		return
	var now := Time.get_ticks_msec()
	for gib in _gibs:
		if is_instance_valid(gib) and not gib.freeze and now >= int(gib.get_meta(&"settle_at", 0)):
			gib.freeze = true


static func _basis_facing(n: Vector3, up_hint: Vector3) -> Basis:
	# Quad faces +Z; build a basis whose Z is the surface normal.
	var ref := up_hint if up_hint.length_squared() > 0.0001 else Vector3(randf_range(-1, 1), 0.0, randf_range(-1, 1))
	ref = ref - n * ref.dot(n)
	if ref.length_squared() < 0.0001:
		ref = Vector3.FORWARD if absf(n.y) > 0.9 else Vector3.UP
		ref = ref - n * ref.dot(n)
	var y := ref.normalized()
	var x := y.cross(n).normalized()
	return Basis(x, y, n)
