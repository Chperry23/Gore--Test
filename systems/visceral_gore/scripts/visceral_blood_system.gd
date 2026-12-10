class_name VisceralBloodSystem
extends Node3D

## Living world-space blood engine for Visceral Gore v2.
##
## Features:
##   - 112 pooled SURFACE-CONFORMING decals that project a 5x5 subdivided grid
##     onto real world geometry (floors, bumpy rocks, steps, walls) so blood
##     wraps naturally over every contour with ZERO floating/clipping stickers!
##   - Living arterial pools that smoothly creep outward over 5-8s, animated
##     impact smears that unfurl along bullet trajectories, and staggered
##     gravity wall drips crawling downward over 4-7s!
##   - Continuous wound bleeders & bleeding corpses that leave wet drip trails
##     as wounded guards walk and grow pools beneath downed ragdolls!
##   - 256-slot aerodynamic MultiMesh ballistic blood droplets with drag &
##     dynamic surface splatter spawning on impact.
##   - 36-slot camera-facing soft radial-FBM fluid mist puffs (ZERO solid balls).

const SHADER_DECAL := preload("res://systems/visceral_gore/shaders/visceral_blood_decal.gdshader")
const SHADER_MIST := preload("res://systems/visceral_gore/shaders/visceral_blood_mist.gdshader")

const MAX_DECALS := 144
const MAJOR_DECAL_SLOTS := 96 # Pools, streaks, drips. Recycled oldest-first so a new shot does not wipe fresh blood.
const MAX_DROPLETS := 256
const MAX_MIST := 64
const MAX_SPRAY := 1200
const WORLD_MASK := 1
const DECAL_GRID := 4 # 4x4 quads = 5x5 vertices projected onto rocks/floors!

var _spray_mm: MultiMesh
var _spray_pos := PackedVector3Array()
var _spray_vel := PackedVector3Array()
var _spray_age := PackedFloat32Array()
var _spray_life := PackedFloat32Array()
var _spray_size := PackedFloat32Array()
var _spray_drag := PackedFloat32Array()
var _spray_cursor: int = 0
var _spray_buf := PackedFloat32Array()

const MAX_BITS := 220
const BIT_REST_SECONDS := 14.0
var _bits_mm: MultiMesh
var _bit_pos := PackedVector3Array()
var _bit_vel := PackedVector3Array()
var _bit_axis := PackedVector3Array()
var _bit_angle := PackedFloat32Array()
var _bit_spin := PackedFloat32Array()
var _bit_scale := PackedFloat32Array()
var _bit_age := PackedFloat32Array()
var _bit_rest := PackedByteArray()
var _bit_color := PackedColorArray()
var _bit_cursor: int = 0
var _bit_buf := PackedFloat32Array()
var _spray_rgb := Color(0.42, 0.015, 0.012)
var _droplet_mat: StandardMaterial3D


## Pushes VisceralGoreSettings blood color into every blood material.
func apply_settings() -> void:
	var tint := VisceralGoreSettings.blood_tint()
	if _decal_material != null:
		_decal_material.set_shader_parameter("blood_tint", tint)
	if _mist_material != null:
		_mist_material.set_shader_parameter("blood_tint", tint)
	_spray_rgb = VisceralGoreSettings.tint_color(Color(0.42, 0.015, 0.012))
	if _droplet_mat != null:
		_droplet_mat.albedo_color = VisceralGoreSettings.tint_color(Color(0.28, 0.008, 0.007, 1.0))
		_droplet_mat.emission = VisceralGoreSettings.tint_color(Color(0.12, 0.004, 0.004))

var _decal_material: ShaderMaterial
var _mist_material: ShaderMaterial
var _mist_quad: QuadMesh
var _decals: Array[Dictionary] = []
var _major_cursor: int = 0
var _minor_cursor: int = 0

var _droplet_mm: MultiMesh
var _droplet_mmi: MultiMeshInstance3D
var _droplets: Array[Dictionary] = []

var _mist_pool: Array[Dictionary] = []
var _mist_cursor: int = 0

var _jets: Array[Dictionary] = []
var _bleeders: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	# Pooled mist, drops and decals are moved to a new spot on reuse; drawn
	# interpolated they would sweep there from their last spot for one frame.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_rng.randomize()
	_init_decal_pool()
	_init_droplet_renderer()
	_init_mist_pool()
	_init_spray_renderer()
	_init_bits_renderer()


func clear_all() -> void:
	for entry in _decals:
		var mi: MeshInstance3D = entry["mesh"]
		mi.visible = false
		entry["active"] = false
	_major_cursor = 0
	_minor_cursor = 0
	_droplets.clear()
	if _droplet_mm != null:
		_droplet_mm.visible_instance_count = 0
	for m in _mist_pool:
		(m["mesh"] as MeshInstance3D).visible = false
		m["active"] = false
	_jets.clear()
	_bleeders.clear()
	_spray_age.fill(999.0)
	if _spray_mm != null:
		_spray_mm.visible_instance_count = 0
	_bit_age.fill(999.0)
	if _bits_mm != null:
		_bits_mm.visible_instance_count = 0


func _process(delta: float) -> void:
	_tick_decals(delta)
	_tick_mist(delta)
	_tick_spray(delta)


func _physics_process(delta: float) -> void:
	_tick_jets(delta)
	_tick_bleeders(delta)
	_tick_droplets(delta)
	_tick_bits(delta)


## Directional fluid impact spray: fine billowing crimson aerosol mist +
## varied multi-scale arcing droplets + unfurling wall/floor exit splatters.
## `exits` says whether the round left the body. A round that stays in only
## throws back-spatter out of the entry; one that leaves throws the heavy
## forward cone, tissue and the wall/floor streaks from `exit_pos` (when finite),
## otherwise from a point just past the entry.
func spawn_bullet_impact(
	hit_pos: Vector3,
	hit_normal: Vector3,
	shot_dir: Vector3,
	damage: float,
	stage: int = 1,
	exits: bool = true,
	exit_pos: Vector3 = Vector3.INF
) -> void:
	var dir := shot_dir.normalized() if shot_dir.length_squared() > 0.0001 else Vector3.FORWARD
	var nrm := hit_normal.normalized() if hit_normal.length_squared() > 0.0001 else -dir
	var power := clampf(damage / 40.0, 0.5, 3.0)
	var out_pos := exit_pos if exit_pos.is_finite() else hit_pos + dir * 0.08

	# Entry: a tight cluster of small, fast puffs, then a faint haze that hangs
	# in the air a moment longer. Large dense clouds read as flat cards.
	for _k in 2 + int(stage >= 2):
		var jit := Vector3(_rng.randf_range(-0.35, 0.35), _rng.randf_range(-0.1, 0.4), _rng.randf_range(-0.35, 0.35))
		spawn_mist(hit_pos + nrm * 0.03, (nrm + jit).normalized() * _rng.randf_range(0.7, 1.3), (0.08 + 0.03 * stage) * _rng.randf_range(0.8, 1.2), 0.22, 0.42)
	spawn_mist(hit_pos + nrm * 0.06, nrm * 0.35 + Vector3(0, 0.08, 0), 0.20 + 0.04 * stage, 0.85, 0.22)
	if exits:
		# Exit: a plume stretched along the round's path, puffs further out
		# larger and thinner.
		var puffs := 2 + int(stage >= 2) + int(power >= 1.2)
		for k in puffs:
			var along := 0.04 + 0.11 * float(k)
			var grow := 1.0 + 0.45 * float(k)
			spawn_mist(out_pos + dir * along, dir * (1.9 - 0.3 * float(k)) + Vector3(0, 0.12, 0), (0.10 + 0.04 * stage) * grow, 0.28 + 0.07 * float(k), 0.55 / grow)

	# Small entry back-spatter always; the dense fine cone only where the round comes out.
	spawn_directional_spray(hit_pos + nrm * 0.02, nrm, int(10 + stage * 5), 2.0, 5.0, 0.45, 0.8)
	if exits:
		spawn_directional_spray(out_pos + dir * 0.02, dir, int(46 + stage * 20 + power * 14), 4.5, 12.5 + power * 2.5, 0.26, 1.0)
		# Atomised fringe: fine, wide and fast, it fills the cone in.
		spawn_directional_spray(out_pos + dir * 0.02, dir, int(24 + stage * 10), 6.0, 15.0, 0.48, 0.6)
	# Real tissue bits torn out of the wound.
	spawn_bits(hit_pos + nrm * 0.02, (nrm * 0.6 - dir * 0.2 + Vector3(0, 0.25, 0)).normalized(), 2 + stage * 2, 1.6, 3.6)
	if exits:
		spawn_bits(out_pos + dir * 0.02, (dir + Vector3(0, 0.15, 0)).normalized(), 1 + stage, 2.5, 5.0)

	# Multi-scale ballistic spray: mix of fast fine mist droplets & heavier arterial globs.
	# Without an exit every droplet leaves through the entry, and fewer of them.
	var drop_count := clampi(int(10 + stage * 5 + power * 4), 10, 30)
	if not exits:
		drop_count = clampi(int(drop_count * 0.45), 5, 14)
	for i in drop_count:
		var back_side := exits and i >= drop_count / 3
		var base_dir := dir if back_side else (nrm * 0.75 - dir * 0.25).normalized()
		var spread := Vector3(
			_rng.randf_range(-0.42, 0.42),
			_rng.randf_range(-0.16, 0.46),
			_rng.randf_range(-0.42, 0.42)
		)
		var is_fine := (i % 2 == 0)
		var speed := _rng.randf_range(3.2, 8.2) if is_fine else _rng.randf_range(1.8, 4.8)
		if not back_side:
			speed *= 0.72
		var radius := _rng.randf_range(0.0055, 0.011) if is_fine else _rng.randf_range(0.012, 0.022)
		var origin := out_pos + dir * 0.04 if back_side else hit_pos + nrm * 0.03
		_add_droplet(origin, (base_dir + spread).normalized() * speed, radius, back_side or not is_fine)

	# A couple of exit streaks. More than that recycled the decal pool and the
	# previous shot's blood vanished. No exit, no streaks on the wall behind.
	if not exits:
		return
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var rays := clampi(1 + int(stage > 1) + int(power > 1.6), 1, 3)
	for r in rays:
		var cone := Vector3(
			_rng.randf_range(-0.28, 0.28),
			_rng.randf_range(-0.24, 0.16),
			_rng.randf_range(-0.28, 0.28)
		)
		var ray_dir := (dir + cone).normalized()
		var from := out_pos + dir * 0.02
		var to := from + ray_dir * 5.2
		var q := PhysicsRayQueryParameters3D.create(from, to, WORLD_MASK)
		q.collide_with_bodies = true
		q.collide_with_areas = false
		var res := space.intersect_ray(q)
		if res.is_empty():
			continue
		var wn: Vector3 = res["normal"]
		var wp: Vector3 = res["position"]
		if absf(wn.y) < 0.48:
			spawn_wall_drip(wp, wn, _rng.randf_range(0.36, 0.72) * (0.85 + 0.18 * stage))
		else:
			spawn_streak(wp, wn, ray_dir, _rng.randf_range(0.42, 0.92), _rng.randf_range(0.20, 0.36))


## Massive directional crimson mist cloud + multi-scale ballistic droplets +
## living expanding arterial pool + radial wall/floor splatters for head pops,
## waist bisections, and grenade obliterations.
func spawn_catastrophic_burst(center: Vector3, intensity: float = 1.0, bias_dir: Vector3 = Vector3.UP) -> void:
	var mist_n := clampi(int(6.0 * intensity), 4, 10)
	for i in mist_n:
		var off := Vector3(_rng.randf_range(-0.24, 0.24), _rng.randf_range(-0.10, 0.26), _rng.randf_range(-0.24, 0.24))
		var drift := (off.normalized() * _rng.randf_range(0.8, 2.2) + bias_dir * 0.65)
		spawn_mist(
			center + off,
			drift,
			_rng.randf_range(0.34, 0.62) * sqrt(intensity),
			_rng.randf_range(0.45, 0.78),
			0.74
		)

	var count := clampi(int(58.0 * intensity), 36, 92)
	for i in count:
		var d := Vector3(
			_rng.randf_range(-1.0, 1.0),
			_rng.randf_range(0.08, 1.20),
			_rng.randf_range(-1.0, 1.0)
		).normalized()
		d = (d + bias_dir * 0.35).normalized()
		var is_fine := (i % 3 != 0)
		var spd := _rng.randf_range(2.6, 8.8) * sqrt(intensity)
		var rad := _rng.randf_range(0.006, 0.013) if is_fine else _rng.randf_range(0.014, 0.026)
		_add_droplet(center, d * spd, rad, true)

	# Thick directional cone of fine atomised blood + a looser omnidirectional cloud.
	var bias := bias_dir.normalized() if bias_dir.length_squared() > 0.0001 else Vector3.UP
	spawn_directional_spray(center, bias, int(clampf(320.0 * intensity, 180.0, 520.0)), 3.0, 11.0, 0.55, 1.2)
	spawn_directional_spray(center, Vector3.UP, int(clampf(140.0 * intensity, 80.0, 240.0)), 1.5, 6.0, 1.6, 1.0)

	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var down_q := PhysicsRayQueryParameters3D.create(center + Vector3(0, 0.25, 0), center + Vector3(0, -3.5, 0), WORLD_MASK)
	var down_res := space.intersect_ray(down_q)
	if not down_res.is_empty():
		spawn_pool(down_res["position"], down_res["normal"], _rng.randf_range(0.85, 1.38) * sqrt(intensity), 5.8)
	var radial_n := clampi(int(7.0 * intensity), 5, 12)
	for k in radial_n:
		var ang := TAU * float(k) / float(radial_n) + _rng.randf_range(-0.22, 0.22)
		var rdir := Vector3(cos(ang), _rng.randf_range(-0.36, 0.28), sin(ang)).normalized()
		var rq := PhysicsRayQueryParameters3D.create(center, center + rdir * 5.2, WORLD_MASK)
		var rres := space.intersect_ray(rq)
		if rres.is_empty():
			continue
		var wn: Vector3 = rres["normal"]
		if absf(wn.y) < 0.48:
			spawn_wall_drip(rres["position"], wn, _rng.randf_range(0.46, 0.90))
		else:
			spawn_streak(rres["position"], wn, rdir, _rng.randf_range(0.55, 1.15), _rng.randf_range(0.24, 0.44))


## Attaches a rhythmic systolic pulsing arterial jet to a severed stump!
func add_arterial_jet(
	anchor: Node3D,
	local_offset: Vector3,
	local_dir: Vector3,
	duration: float = 6.5,
	strength: float = 1.0
) -> void:
	if anchor == null or not is_instance_valid(anchor):
		return
	_jets.append({
		"anchor": anchor,
		"local_offset": local_offset,
		"local_dir": local_dir.normalized() if local_dir.length_squared() > 0.0001 else Vector3.UP,
		"time": 0.0,
		"duration": duration,
		"strength": strength,
		"emit_acc": 0.0,
	})


## Attaches a continuous wound/corpse bleeder that drips blood while moving and
## grows a living expanding arterial pool beneath downed corpses!
func add_active_bleeder(
	anchor: Node3D,
	local_offset: Vector3,
	duration: float = 9.0,
	rate: float = 1.0,
	corpse_pool: bool = false
) -> void:
	if anchor == null or not is_instance_valid(anchor):
		return
	if _bleeders.size() >= 18:
		_bleeders.remove_at(0)
	_bleeders.append({
		"anchor": anchor,
		"local_offset": local_offset,
		"time": 0.0,
		"duration": duration,
		"rate": rate,
		"corpse_pool": corpse_pool,
		"drip_acc": 0.0,
		"pool_spawned": false,
		"last_pos": anchor.global_position,
	})


func spawn_pool(pos: Vector3, normal: Vector3, diameter: float = 0.65, grow_secs: float = 5.2) -> void:
	diameter *= clampf(0.7 + VisceralGoreSettings.intensity * 0.3, 0.75, 1.4)
	_place_decal(0, pos, normal, Vector3.ZERO, diameter, diameter, 0.10, grow_secs)


func spawn_streak(pos: Vector3, normal: Vector3, flow_dir: Vector3, length: float = 0.70, width: float = 0.28) -> void:
	_place_decal(1, pos, normal, flow_dir, width, length, 0.08, 0.20)


func spawn_wall_drip(pos: Vector3, normal: Vector3, width: float = 0.45) -> void:
	_place_decal(2, pos, normal, Vector3.DOWN, width, width * 2.15, 0.08, _rng.randf_range(4.2, 7.2))


func spawn_spatter(pos: Vector3, normal: Vector3, size: float = 0.22) -> void:
	_place_decal(3, pos, normal, Vector3.ZERO, size, size, 0.28, 0.22)


func spawn_mist(
	pos: Vector3,
	drift_vel: Vector3 = Vector3(0, 0.3, 0),
	max_radius: float = 0.35,
	duration: float = 0.38,
	density: float = 0.70
) -> void:
	if _mist_pool.is_empty():
		return
	var entry: Dictionary = _mist_pool[_mist_cursor % _mist_pool.size()]
	_mist_cursor += 1
	var mi: MeshInstance3D = entry["mesh"]
	mi.global_position = pos
	mi.scale = Vector3.ONE * 0.06
	mi.visible = true
	mi.set_instance_shader_parameter(&"u_seed", _rng.randf_range(0.5, 99.0))
	mi.set_instance_shader_parameter(&"u_life", 0.0)
	mi.set_instance_shader_parameter(&"u_density", density)
	entry["active"] = true
	entry["time"] = 0.0
	entry["duration"] = duration
	entry["max_scale"] = max_radius * 2.0
	entry["vel"] = drift_vel


## Free slot if there is one, otherwise the oldest decal in that pool.
## Round-robin was replacing the previous shot's blood on the very next trigger pull.
func _claim_decal_slot(major: bool) -> int:
	var start := 0
	var count := mini(MAJOR_DECAL_SLOTS, _decals.size())
	if not major:
		start = MAJOR_DECAL_SLOTS
		count = maxi(_decals.size() - start, 0)
	if count <= 0:
		return 0
	var best := start
	var best_age := -1.0
	for i in count:
		var e: Dictionary = _decals[start + i]
		if not bool(e["active"]):
			best = start + i
			break
		var age := float(e["age"])
		if age > best_age:
			best_age = age
			best = start + i
	if major:
		_major_cursor += 1
	else:
		_minor_cursor += 1
	return best


func _place_decal(
	mode: int,
	pos: Vector3,
	normal: Vector3,
	flow_dir: Vector3,
	width: float,
	length: float,
	start_growth: float,
	grow_seconds: float
) -> void:
	if _decals.is_empty():
		return
	var idx := _claim_decal_slot(mode != 3)
	var entry: Dictionary = _decals[idx]
	var mi: MeshInstance3D = entry["mesh"]
	var n := normal.normalized() if normal.length_squared() > 0.0001 else Vector3.UP

	var tangent_y: Vector3
	if mode == 2:
		tangent_y = (Vector3.DOWN - n * Vector3.DOWN.dot(n))
	elif mode == 1 and flow_dir.length_squared() > 0.0001:
		tangent_y = (flow_dir - n * flow_dir.dot(n))
	else:
		var ang := _rng.randf_range(0.0, TAU)
		var ref := Vector3.RIGHT if absf(n.x) < 0.85 else Vector3.FORWARD
		var b1 := ref.cross(n).normalized()
		var b2 := n.cross(b1).normalized()
		tangent_y = b1 * cos(ang) + b2 * sin(ang)
	if tangent_y.length_squared() < 0.0001:
		tangent_y = (Vector3.FORWARD if absf(n.z) < 0.85 else Vector3.RIGHT).cross(n)
	tangent_y = tangent_y.normalized()
	var tangent_x := tangent_y.cross(n).normalized()

	var center := pos
	if mode == 1:
		center += tangent_y * (length * 0.36)
	elif mode == 2:
		center += tangent_y * (length * 0.28)

	# Project a 5x5 subdivided surface-conforming mesh onto the actual world floor,
	# rocks, steps, and walls so blood drapes over contours with ZERO floating corners!
	var mesh := _build_conforming_decal_mesh(center, n, tangent_x, tangent_y, width, length)
	mi.mesh = mesh
	mi.global_transform = Transform3D.IDENTITY
	mi.visible = true

	mi.set_instance_shader_parameter(&"u_mode", mode)
	mi.set_instance_shader_parameter(&"u_seed", _rng.randf_range(0.5, 99.0))
	mi.set_instance_shader_parameter(&"u_growth", start_growth)
	mi.set_instance_shader_parameter(&"u_age", 0.0)
	mi.set_instance_shader_parameter(&"u_opacity", _rng.randf_range(0.88, 1.0))

	entry["active"] = true
	entry["age"] = 0.0
	entry["growth"] = start_growth
	entry["start_growth"] = start_growth
	entry["grow_seconds"] = grow_seconds
	entry["mode"] = mode


func _build_conforming_decal_mesh(
	center: Vector3,
	nrm: Vector3,
	tx: Vector3,
	ty: Vector3,
	width: float,
	length: float
) -> ArrayMesh:
	var space := get_world_3d().direct_space_state
	var steps := DECAL_GRID
	var row := steps + 1
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	verts.resize(row * row)
	norms.resize(row * row)
	uvs.resize(row * row)

	var lift := 0.007 + float((_major_cursor + _minor_cursor) % 23) * 0.00042
	var probe_up := 0.28
	var probe_down := 0.34
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = WORLD_MASK
	q.collide_with_bodies = true
	q.collide_with_areas = false

	for iy in row:
		var v_f := float(iy) / float(steps)
		var ly := (v_f - 0.5) * length
		for ix in row:
			var u_f := float(ix) / float(steps)
			var lx := (u_f - 0.5) * width
			var flat_p := center + tx * lx + ty * ly
			var final_p := flat_p + nrm * lift
			var final_n := nrm
			if space != null:
				q.from = flat_p + nrm * probe_up
				q.to = flat_p - nrm * probe_down
				var res := space.intersect_ray(q)
				if not res.is_empty():
					var hit_n: Vector3 = res["normal"]
					if hit_n.dot(nrm) > 0.22:
						final_n = hit_n.normalized()
						final_p = (res["position"] as Vector3) + final_n * lift
			var vi := iy * row + ix
			verts[vi] = final_p
			norms[vi] = final_n
			uvs[vi] = Vector2(u_f, v_f)

	for iy in steps:
		for ix in steps:
			var a := iy * row + ix
			var b := a + 1
			var c := a + row
			var d := c + 1
			indices.append(a); indices.append(b); indices.append(d)
			indices.append(a); indices.append(d); indices.append(c)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


func _tick_decals(delta: float) -> void:
	for entry in _decals:
		if not bool(entry["active"]):
			continue
		var age := float(entry["age"]) + delta
		entry["age"] = age
		var mi: MeshInstance3D = entry["mesh"]
		var grow_s := float(entry["grow_seconds"])
		if grow_s > 0.001 and float(entry["growth"]) < 0.999:
			var frac := clampf(age / grow_s, 0.0, 1.0)
			# Smooth organic fluid ease-out (fast initial gush, slow viscous creep!)
			var eased := 1.0 - pow(1.0 - frac, 3.0)
			var g := lerpf(float(entry["start_growth"]), 1.0, eased)
			entry["growth"] = g
			mi.set_instance_shader_parameter(&"u_growth", g)
		if int(age * 8.0) != int((age - delta) * 8.0):
			mi.set_instance_shader_parameter(&"u_age", age)


func _tick_mist(delta: float) -> void:
	for entry in _mist_pool:
		if not bool(entry["active"]):
			continue
		var t := float(entry["time"]) + delta
		var dur := float(entry["duration"])
		var mi: MeshInstance3D = entry["mesh"]
		if t >= dur:
			mi.visible = false
			entry["active"] = false
			continue
		entry["time"] = t
		var frac := t / dur
		var vel: Vector3 = entry["vel"]
		# Air resistance slows the crimson cloud as it billows outward.
		vel *= maxf(0.0, 1.0 - delta * 4.2)
		vel.y -= delta * 0.45
		entry["vel"] = vel
		mi.global_position += vel * delta
		var sc := lerpf(0.08, float(entry["max_scale"]), 1.0 - pow(1.0 - frac, 2.4))
		mi.scale = Vector3.ONE * sc
		mi.set_instance_shader_parameter(&"u_life", frac)


func _tick_jets(delta: float) -> void:
	for i in range(_jets.size() - 1, -1, -1):
		var j: Dictionary = _jets[i]
		var raw_anchor: Variant = j.get("anchor")
		if raw_anchor == null or not is_instance_valid(raw_anchor):
			_jets.remove_at(i)
			continue
		var anchor: Node3D = raw_anchor as Node3D
		if anchor == null or not anchor.is_inside_tree():
			_jets.remove_at(i)
			continue
		var t := float(j["time"]) + delta
		var dur := float(j["duration"])
		if t >= dur:
			_jets.remove_at(i)
			continue
		j["time"] = t
		var fade := clampf(1.0 - t / dur, 0.0, 1.0)
		# Rhythmic heartbeat systolic pulse (~1.35 Hz) spurting bright arterial arcs!
		var beat := pow(maxf(0.0, sin(t * TAU * 1.35)), 2.2)
		var rate := (7.0 + 30.0 * beat) * fade * float(j["strength"])
		var acc := float(j["emit_acc"]) + rate * delta
		var to_emit := int(acc)
		j["emit_acc"] = acc - float(to_emit)
		if to_emit <= 0:
			continue
		var gx := anchor.global_transform
		var origin := gx * (j["local_offset"] as Vector3)
		var base_dir := (gx.basis * (j["local_dir"] as Vector3)).normalized()
		for _e in mini(to_emit, 5):
			var jitter := Vector3(
				_rng.randf_range(-0.20, 0.20),
				_rng.randf_range(-0.14, 0.24),
				_rng.randf_range(-0.20, 0.20)
			)
			var spd := lerpf(0.75, 5.4, beat) * fade * float(j["strength"])
			var rad := _rng.randf_range(0.008, 0.018)
			_add_droplet(origin, (base_dir + jitter).normalized() * spd, rad, _rng.randf() < 0.45)
		# Each pump throws a fine stream around the heavy drops, and the
		# strongest beats burst into a short mist.
		spawn_directional_spray(origin, base_dir, int(4 + 10 * beat * fade), 1.2 + 3.5 * beat, 2.5 + 5.0 * beat * fade, 0.16, 0.9)
		if beat > 0.8 and not bool(j.get("misted", false)):
			j["misted"] = true
			spawn_mist(origin + base_dir * 0.04, base_dir * 1.2 * fade + Vector3(0, 0.1, 0), 0.10 * float(j["strength"]), 0.30, 0.38 * fade)
		elif beat < 0.3:
			j["misted"] = false


func _tick_bleeders(delta: float) -> void:
	var space := get_world_3d().direct_space_state
	for i in range(_bleeders.size() - 1, -1, -1):
		var b: Dictionary = _bleeders[i]
		var raw_anchor: Variant = b.get("anchor")
		if raw_anchor == null or not is_instance_valid(raw_anchor):
			_bleeders.remove_at(i)
			continue
		var anchor: Node3D = raw_anchor as Node3D
		if anchor == null or not anchor.is_inside_tree():
			_bleeders.remove_at(i)
			continue
		var t := float(b["time"]) + delta
		var dur := float(b["duration"])
		if t >= dur:
			_bleeders.remove_at(i)
			continue
		b["time"] = t
		var fade := clampf(1.0 - t / dur, 0.0, 1.0)
		var pos := anchor.global_transform * (b["local_offset"] as Vector3)
		var last_p: Vector3 = b["last_pos"]
		var moved := pos.distance_to(last_p)

		# Corpse bleeders: once the corpse settles near the floor, spawn a large living pool!
		if bool(b["corpse_pool"]) and not bool(b["pool_spawned"]) and t > 0.55 and moved < 0.025 and space != null:
			var q := PhysicsRayQueryParameters3D.create(pos + Vector3(0, 0.25, 0), pos + Vector3(0, -1.2, 0), WORLD_MASK)
			var res := space.intersect_ray(q)
			if not res.is_empty():
				var pp: Vector3 = res["position"]
				var pn: Vector3 = res["normal"]
				var size_k := float(b["rate"])
				spawn_pool(pp, pn, _rng.randf_range(1.35, 1.85) * size_k, _rng.randf_range(8.5, 11.0))
				var off := Vector3(_rng.randf_range(-0.35, 0.35), 0.0, _rng.randf_range(-0.35, 0.35))
				spawn_pool(pp + off, pn, _rng.randf_range(0.85, 1.25) * size_k, _rng.randf_range(6.0, 8.0))
				b["pool_spawned"] = true

		# Active dripping droplets (faster when bleeding freshly or moving!).
		var drip_rate := (1.8 + 3.2 * float(b["rate"]) + moved * 8.0) * fade
		var acc := float(b["drip_acc"]) + drip_rate * delta
		if acc >= 1.0:
			b["drip_acc"] = acc - floorf(acc)
			var drift := Vector3(_rng.randf_range(-0.35, 0.35), _rng.randf_range(-0.15, 0.25), _rng.randf_range(-0.35, 0.35))
			_add_droplet(pos, drift, _rng.randf_range(0.008, 0.016), true)
		else:
			b["drip_acc"] = acc
		b["last_pos"] = pos


## Fine non-colliding atomised blood streaks (cheap, hundreds at once) that
## give head shots and exit wounds a dense directional red cloud.
func spawn_directional_spray(
	origin: Vector3,
	dir: Vector3,
	count: int,
	speed_min: float,
	speed_max: float,
	cone: float,
	size_scale: float = 1.0
) -> void:
	if _spray_mm == null:
		return
	var base := dir.normalized() if dir.length_squared() > 0.0001 else Vector3.UP
	for _i in mini(int(count * VisceralGoreSettings.intensity), MAX_SPRAY):
		var idx := _spray_cursor % MAX_SPRAY
		_spray_cursor += 1
		var jitter := Vector3(_rng.randfn(0.0, 1.0), _rng.randfn(0.0, 1.0), _rng.randfn(0.0, 1.0)) * cone
		var d := (base + jitter).normalized()
		var spd := _rng.randf_range(speed_min, speed_max)
		_spray_pos[idx] = origin + Vector3(_rng.randf_range(-0.03, 0.03), _rng.randf_range(-0.03, 0.03), _rng.randf_range(-0.03, 0.03))
		_spray_vel[idx] = d * spd
		_spray_age[idx] = 0.0
		_spray_life[idx] = _rng.randf_range(0.16, 0.45)
		_spray_size[idx] = _rng.randf_range(0.0022, 0.0060) * size_scale
		_spray_drag[idx] = _rng.randf_range(1.2, 3.0)


func _tick_spray(delta: float) -> void:
	if _spray_mm == null:
		return
	var alive := 0
	var buf := _spray_buf
	for i in MAX_SPRAY:
		var age := _spray_age[i]
		var life := _spray_life[i]
		if age >= life:
			continue
		age += delta
		_spray_age[i] = age
		if age >= life:
			continue
		var vel := _spray_vel[i]
		vel *= exp(-_spray_drag[i] * delta)
		vel.y -= 9.8 * delta
		_spray_vel[i] = vel
		var pos := _spray_pos[i] + vel * delta
		_spray_pos[i] = pos

		var spd := vel.length()
		var dirn := vel / spd if spd > 0.05 else Vector3.DOWN
		var a := dirn.cross(Vector3.UP)
		if a.length_squared() < 0.0001:
			a = dirn.cross(Vector3.RIGHT)
		a = a.normalized()
		var b := dirn.cross(a)
		var r := _spray_size[i] * (1.0 - 0.5 * age / life)
		var length := r * clampf(2.0 + spd * 1.8, 2.0, 11.0)
		var x := a * r
		var y := b * r
		var z := dirn * length
		var o := alive * 16
		buf[o + 0] = x.x; buf[o + 1] = y.x; buf[o + 2] = z.x; buf[o + 3] = pos.x
		buf[o + 4] = x.y; buf[o + 5] = y.y; buf[o + 6] = z.y; buf[o + 7] = pos.y
		buf[o + 8] = x.z; buf[o + 9] = y.z; buf[o + 10] = z.z; buf[o + 11] = pos.z
		var fade := 1.0 - age / life
		buf[o + 12] = _spray_rgb.r; buf[o + 13] = _spray_rgb.g; buf[o + 14] = _spray_rgb.b; buf[o + 15] = clampf(fade * 1.4, 0.0, 0.9)
		alive += 1
	_spray_mm.visible_instance_count = alive
	if alive > 0:
		_spray_mm.buffer = buf


## Small lit 3D tissue fragments (flesh, fat, cloth-soaked meat) blown out of a
## wound. They fly ballistically, bounce once off the world, settle and stay.
func spawn_bits(origin: Vector3, dir: Vector3, count: int, speed_min: float, speed_max: float) -> void:
	if _bits_mm == null:
		return
	var base := dir.normalized() if dir.length_squared() > 0.0001 else Vector3.UP
	# Fewer, smaller and more varied than a spray of identical blobs: most are
	# dark clot, some raw muscle, the odd fleck of fat.
	for _i in mini(int(ceilf(count * 0.6 * VisceralGoreSettings.intensity)), MAX_BITS):
		var idx := _bit_cursor % MAX_BITS
		_bit_cursor += 1
		var roll := _rng.randf()
		if roll < 0.62:
			_bit_color[idx] = Color(0.42, 0.10, 0.09).lerp(Color(0.30, 0.05, 0.05), _rng.randf())
		elif roll < 0.92:
			_bit_color[idx] = Color(1.0, 0.78, 0.74).lerp(Color(0.85, 0.55, 0.50), _rng.randf())
		else:
			_bit_color[idx] = Color(1.0, 0.92, 0.70)
		var jitter := Vector3(_rng.randfn(0.0, 1.0), _rng.randfn(0.0, 1.0), _rng.randfn(0.0, 1.0)) * 0.45
		_bit_pos[idx] = origin
		_bit_vel[idx] = (base + jitter).normalized() * _rng.randf_range(speed_min, speed_max)
		_bit_axis[idx] = Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)).normalized()
		_bit_angle[idx] = _rng.randf_range(0.0, TAU)
		_bit_spin[idx] = _rng.randf_range(8.0, 22.0)
		_bit_scale[idx] = _rng.randf_range(0.10, 0.28) * (1.0 if _rng.randf() < 0.8 else 1.6)
		_bit_age[idx] = 0.0
		_bit_rest[idx] = 0


func _tick_bits(delta: float) -> void:
	if _bits_mm == null:
		return
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = WORLD_MASK
	var alive := 0
	var buf := _bit_buf
	for i in MAX_BITS:
		var age := _bit_age[i]
		if age >= BIT_REST_SECONDS:
			continue
		age += delta
		_bit_age[i] = age
		if age >= BIT_REST_SECONDS:
			continue
		var pos := _bit_pos[i]
		if _bit_rest[i] == 0:
			var vel := _bit_vel[i]
			vel.y -= 9.8 * delta
			vel *= exp(-0.6 * delta)
			var next := pos + vel * delta
			if space != null:
				q.from = pos
				q.to = next
				var res := space.intersect_ray(q)
				if not res.is_empty():
					var n: Vector3 = res["normal"]
					next = (res["position"] as Vector3) + n * 0.006
					var spd := vel.length()
					if spd > 1.6:
						vel = vel.bounce(n) * 0.25
						if spd > 2.5 and _rng.randf() < 0.35:
							spawn_spatter(res["position"], n, _rng.randf_range(0.06, 0.12))
					else:
						vel = Vector3.ZERO
						_bit_rest[i] = 1
			_bit_vel[i] = vel
			_bit_angle[i] = _bit_angle[i] + _bit_spin[i] * delta
			pos = next
			_bit_pos[i] = pos
		var fade := clampf((BIT_REST_SECONDS - age) / 1.5, 0.0, 1.0)
		var s := _bit_scale[i] * fade
		# A landed bit slumps flat on the surface instead of standing as a ball.
		var b := Basis(_bit_axis[i], _bit_angle[i]).scaled_local(Vector3(s, s * 0.7, s))
		if _bit_rest[i] == 1:
			b = Basis(Vector3.UP, _bit_angle[i]).scaled(Vector3(s * 1.15, s * 0.32, s * 1.15))
		var o := alive * 16
		var c := _bit_color[i]
		buf[o + 0] = b.x.x; buf[o + 1] = b.y.x; buf[o + 2] = b.z.x; buf[o + 3] = pos.x
		buf[o + 4] = b.x.y; buf[o + 5] = b.y.y; buf[o + 6] = b.z.y; buf[o + 7] = pos.y
		buf[o + 8] = b.x.z; buf[o + 9] = b.y.z; buf[o + 10] = b.z.z; buf[o + 11] = pos.z
		buf[o + 12] = c.r; buf[o + 13] = c.g; buf[o + 14] = c.b; buf[o + 15] = 1.0
		alive += 1
	_bits_mm.visible_instance_count = alive
	if alive > 0:
		_bits_mm.buffer = buf


func _init_bits_renderer() -> void:
	_bit_pos.resize(MAX_BITS)
	_bit_vel.resize(MAX_BITS)
	_bit_axis.resize(MAX_BITS)
	_bit_angle.resize(MAX_BITS)
	_bit_spin.resize(MAX_BITS)
	_bit_scale.resize(MAX_BITS)
	_bit_age.resize(MAX_BITS)
	_bit_age.fill(999.0)
	_bit_rest.resize(MAX_BITS)
	_bit_color.resize(MAX_BITS)
	_bit_buf.resize(MAX_BITS * 16)

	var mesh := VisceralAnatomyMeshes.meat_slab(1).duplicate() as ArrayMesh
	mesh.surface_set_material(0, VisceralAnatomyModel.flesh_chunk_material())

	_bits_mm = MultiMesh.new()
	_bits_mm.transform_format = MultiMesh.TRANSFORM_3D
	_bits_mm.use_colors = true
	_bits_mm.mesh = mesh
	_bits_mm.instance_count = MAX_BITS
	_bits_mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "TissueBits"
	mmi.multimesh = _bits_mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.extra_cull_margin = 16384.0
	add_child(mmi)


func _init_spray_renderer() -> void:
	_spray_pos.resize(MAX_SPRAY)
	_spray_vel.resize(MAX_SPRAY)
	_spray_age.resize(MAX_SPRAY)
	_spray_age.fill(999.0)
	_spray_life.resize(MAX_SPRAY)
	_spray_life.fill(0.0)
	_spray_size.resize(MAX_SPRAY)
	_spray_drag.resize(MAX_SPRAY)
	_spray_buf.resize(MAX_SPRAY * 16)

	var mesh := SphereMesh.new()
	mesh.radius = 1.0
	mesh.height = 2.0
	mesh.radial_segments = 4
	mesh.rings = 2
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1, 1, 1, 1)
	mat.roughness = 0.15
	mat.metallic_specular = 0.7
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.render_priority = 5
	mesh.material = mat

	_spray_mm = MultiMesh.new()
	_spray_mm.transform_format = MultiMesh.TRANSFORM_3D
	_spray_mm.use_colors = true
	_spray_mm.mesh = mesh
	_spray_mm.instance_count = MAX_SPRAY
	_spray_mm.visible_instance_count = 0

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "BloodFineSpray"
	mmi.multimesh = _spray_mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.extra_cull_margin = 16384.0
	add_child(mmi)


func _add_droplet(pos: Vector3, vel: Vector3, radius: float, spawns_decal: bool) -> void:
	if _droplets.size() >= MAX_DROPLETS:
		_droplets.remove_at(0)
	_droplets.append({
		"pos": pos,
		"vel": vel,
		"radius": radius,
		"age": 0.0,
		"spawns_decal": spawns_decal,
	})


func _tick_droplets(delta: float) -> void:
	if _droplets.is_empty():
		if _droplet_mm != null and _droplet_mm.visible_instance_count != 0:
			_droplet_mm.visible_instance_count = 0
		return
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = WORLD_MASK
	q.collide_with_bodies = true
	q.collide_with_areas = false

	for i in range(_droplets.size() - 1, -1, -1):
		var d: Dictionary = _droplets[i]
		var age := float(d["age"]) + delta
		if age > 2.4:
			_droplets.remove_at(i)
			continue
		var pos: Vector3 = d["pos"]
		var vel: Vector3 = d["vel"]
		# Gravity + realistic aerodynamic drag so fine mist slows gracefully while heavy globs arc cleanly!
		var drag := clampf(1.0 - delta * (0.45 + 0.015 / maxf(float(d["radius"]), 0.005)), 0.85, 0.995)
		vel *= drag
		vel.y -= 9.81 * delta
		var next := pos + vel * delta

		var hit := false
		if space != null and next.distance_squared_to(pos) > 0.000001:
			q.from = pos
			q.to = next
			var res := space.intersect_ray(q)
			if not res.is_empty():
				hit = true
				if bool(d["spawns_decal"]):
					var wn: Vector3 = res["normal"]
					var wp: Vector3 = res["position"]
					var spd := vel.length()
					# Most droplets leave a small lasting spatter (minor slots).
					# Streaks and pools are rare so they don't evict the last shot.
					if absf(wn.y) < 0.48:
						if spd > 3.4 and _rng.randf() < 0.22:
							spawn_wall_drip(wp, wn, _rng.randf_range(0.16, 0.34))
						else:
							spawn_spatter(wp, wn, _rng.randf_range(0.07, 0.15))
					else:
						var horiz := Vector3(vel.x, 0.0, vel.z)
						if horiz.length() > 3.2 and _rng.randf() < 0.18:
							spawn_streak(wp, wn, horiz.normalized(), _rng.randf_range(0.22, 0.48), _rng.randf_range(0.09, 0.18))
						elif float(d["radius"]) > 0.016 and _rng.randf() < 0.12:
							spawn_pool(wp, wn, _rng.randf_range(0.16, 0.32), _rng.randf_range(2.2, 4.2))
						else:
							spawn_spatter(wp, wn, _rng.randf_range(0.07, 0.16))

		if hit:
			_droplets.remove_at(i)
		else:
			d["pos"] = next
			d["vel"] = vel
			d["age"] = age

	if _droplet_mm == null:
		return
	var vis := mini(_droplets.size(), MAX_DROPLETS)
	_droplet_mm.visible_instance_count = vis
	for i in vis:
		var d: Dictionary = _droplets[i]
		var pos: Vector3 = d["pos"]
		var vel: Vector3 = d["vel"]
		var r := float(d["radius"])
		var spd := vel.length()
		var stretch := clampf(1.0 + spd * 0.28, 1.0, 2.8)
		var b := Basis.IDENTITY
		if spd > 0.08:
			var dir := vel / spd
			var up_ref := Vector3.RIGHT if absf(dir.y) > 0.92 else Vector3.UP
			b = Basis.looking_at(dir, up_ref)
		# Aerodynamic teardrop streak (narrow cross-section, smooth velocity tail).
		b = b.scaled_local(Vector3(r * 0.85, r * 0.85, r * stretch))
		_droplet_mm.set_instance_transform(i, Transform3D(b, pos))


func _init_decal_pool() -> void:
	_decal_material = ShaderMaterial.new()
	_decal_material.shader = SHADER_DECAL
	_decal_material.render_priority = 4

	var fallback_quad := QuadMesh.new()
	fallback_quad.size = Vector2(0.1, 0.1)

	for i in MAX_DECALS:
		var mi := MeshInstance3D.new()
		mi.name = "BloodDecal_%03d" % i
		mi.mesh = fallback_quad
		mi.material_override = _decal_material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 3.0
		mi.visible = false
		add_child(mi)
		_decals.append({
			"mesh": mi,
			"active": false,
			"age": 0.0,
			"growth": 1.0,
			"start_growth": 1.0,
			"grow_seconds": 0.0,
			"mode": 0,
		})


func _init_droplet_renderer() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 6
	sphere.rings = 4

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.28, 0.008, 0.007, 1.0)
	mat.roughness = 0.06
	mat.metallic = 0.0
	mat.clearcoat = 0.95
	mat.clearcoat_roughness = 0.08
	mat.emission_enabled = true
	mat.emission = Color(0.12, 0.004, 0.004)
	mat.emission_energy_multiplier = 0.35
	sphere.material = mat
	_droplet_mat = mat

	_droplet_mm = MultiMesh.new()
	_droplet_mm.transform_format = MultiMesh.TRANSFORM_3D
	_droplet_mm.mesh = sphere
	_droplet_mm.instance_count = MAX_DROPLETS
	_droplet_mm.visible_instance_count = 0

	_droplet_mmi = MultiMeshInstance3D.new()
	_droplet_mmi.name = "BloodDroplets"
	_droplet_mmi.multimesh = _droplet_mm
	_droplet_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_droplet_mmi.extra_cull_margin = 16384.0
	add_child(_droplet_mmi)


func _init_mist_pool() -> void:
	_mist_material = ShaderMaterial.new()
	_mist_material.shader = SHADER_MIST
	_mist_material.render_priority = 6

	_mist_quad = QuadMesh.new()
	_mist_quad.size = Vector2(1.0, 1.0)

	for i in MAX_MIST:
		var mi := MeshInstance3D.new()
		mi.name = "BloodMist_%02d" % i
		mi.mesh = _mist_quad
		mi.material_override = _mist_material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 2.0
		mi.visible = false
		add_child(mi)
		_mist_pool.append({
			"mesh": mi,
			"active": false,
			"time": 0.0,
			"duration": 0.38,
			"max_scale": 0.65,
			"vel": Vector3.ZERO,
		})
