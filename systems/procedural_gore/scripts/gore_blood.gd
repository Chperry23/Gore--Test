class_name GoreBlood
extends Node3D

## Owns the blood presentation layer for one GoreDummy:
## - CPU droplet bursts and the sever mist
## - the textureless procedural splatter decals and their active/retiring sets
## - the bleed window and the pools it leaves under the body
## - wall back-spray, gib landing splats, and body wounds/stains/overlay
##
## The dummy only supplies world-space hit/contact information and the physical
## hip anchor used for bleeding. This keeps ragdoll and damage logic separate
## from blood/decal lifetime management.

const WORLD_LAYER := 1

@export_group("Blood")
@export var blood_color: Color = Color(0.30, 0.05, 0.048, 1.0)
@export_range(0, 96, 1) var blood_particles_per_hit: int = 22
@export_range(0.1, 5.0, 0.01) var blood_particle_scale: float = 1.0

@export_group("Splatter decals")
## Ceiling for decals still in their active set. When spawn would exceed it, the
## oldest active splatter is moved to the retiring set and fades out.
@export_range(0, 128, 1) var max_blood_decals: int = 128
## Trail marks are a separate budget: with one shared cap, 32 gibs x 4 marks
## evicted the impact spray and the pools this pass exists to add.
@export_range(0, 96, 1) var max_trail_decals: int = 48
@export_range(0.5, 300.0, 0.5) var blood_decal_lifetime_seconds: float = 120.0
@export_range(0.05, 2.0, 0.01) var blood_decal_grow_seconds: float = 0.18
@export_range(0.0, 120.0, 0.5) var blood_decal_dry_seconds: float = 18.0
@export_range(0.05, 3.0, 0.01) var blood_decal_fade_seconds: float = 0.7
@export_range(0.0, 1.0, 0.01) var blood_decal_opacity: float = 0.92
@export_range(0.0, 1.0, 0.01) var blood_back_spray_chance: float = 0.8
@export_range(0.5, 16.0, 0.1) var blood_back_spray_distance: float = 12.0

@export_group("Mist")
@export_range(0, 48, 1) var blood_mist_particles: int = 10
@export_range(0.5, 8.0, 0.1) var blood_mist_scale: float = 2.0

@export_group("Bleeding")
@export_range(0.0, 30.0, 0.1) var blood_pool_seconds: float = 10.0
## A pool spreads while the body bleeds; the old 0.5 s stamp read as a
## printed disc. This is how long the shader takes to grow it to full size.
@export_range(0.5, 12.0, 0.1) var blood_pool_grow_seconds: float = 5.0
@export_range(0.1, 2.0, 0.05) var blood_pool_interval: float = 0.35
@export_range(0.1, 2.0, 0.01) var blood_pool_size: float = 1.15

## One floor pool and one impact puff share a neighborhood. Lateral distance is
## measured on the surface, in metres. Separation is along the surface normal,
## so a step stays its own pool. A wall fails the normal test. A retired decal
## is dropped from the set and is not revived. Reuse grows a live pool only up
## to POOL_SCALE_LIMIT times `blood_pool_size`. 0.85 m is one torso landing.
const POOL_MERGE_RADIUS := 0.85
const POOL_MERGE_SEPARATION := 0.12
const POOL_NORMAL_MIN_DOT := 0.85
const POOL_SCALE_LIMIT := 1.35
const POOL_GROWTH := 1.06
## One shotgun's pellets, and shorter than the SMG cadence.
const IMPACT_CLUSTER_MSEC := 45

var _active_decals: Array[GoreDecal] = []
var _retiring_decals: Array[GoreDecal] = []
var _trail_decals: Array[GoreDecal] = []
## Bumped by reset_effects so a pending arterial timer cannot spawn into the
## next life of the dummy.
var _effect_stamp := 0
var _body_marks: GoreBodyMarks
var _bleed_anchor: Node3D = null
var _bleed_time_left: float = 0.0
var _bleed_accum: float = 0.0
var _pool_decals: Array[GoreDecal] = []
var _impact_marks: Array[Dictionary] = []
## Set only while the pool for a sever is spawned, so that pool is the accent
## the cap is not allowed to fade.
var _mark_sever_pool := false

var _rng := RandomNumberGenerator.new()
var _blood_particle_mesh: SphereMesh
var _blood_particle_material: StandardMaterial3D
var _blood_scale_curve: Curve
var _blood_particle_color_ramp: Gradient
var _blood_mist_mesh: SphereMesh
var _blood_mist_material: StandardMaterial3D
var _blood_mist_color_ramp: Gradient
var _shared_decal_material: ShaderMaterial
var _shared_decal_quad: QuadMesh
var _decal_pool: Array[GoreDecal] = []
var _emitter_pool: Array[CPUParticles3D] = []
var _active_emitters: Array[Dictionary] = []

const MAX_POOLED_DECALS := 96
const MAX_POOLED_EMITTERS := 28

var debug_log: bool = false
var _drip_log_counter: int = 0


func _blood_log(msg: String) -> void:
	if not debug_log or DisplayServer.get_name() == "headless":
		return
	print("[GORE BLOOD] " + msg)


func shared_decal_material() -> ShaderMaterial:
	return _shared_decal_material


func shared_particle_materials() -> Array[Material]:
	var mats: Array[Material] = []
	if _blood_particle_material != null:
		mats.append(_blood_particle_material)
	if _blood_mist_material != null:
		mats.append(_blood_mist_material)
	return mats


func _exit_tree() -> void:
	for decal in _decal_pool:
		if is_instance_valid(decal):
			decal.free()
	_decal_pool.clear()
	for emitter in _emitter_pool:
		if is_instance_valid(emitter):
			emitter.free()
	_emitter_pool.clear()
	_active_emitters.clear()


## Explicit test seed. Gameplay never calls this; _ready randomizes instead.
func seed_run(run_seed: int) -> void:
	_rng.seed = run_seed
	if _body_marks:
		_body_marks.seed_run(run_seed + 1)


func _ready() -> void:
	_rng.randomize()
	# The gore marks belong in the world, not in the dummy's local space. This
	# keeps old blood in place if the dummy is repositioned later.
	top_level = true
	_build_shared_resources()
	_body_marks = GoreBodyMarks.new(blood_color)


func _build_shared_resources() -> void:
	_blood_particle_color_ramp = Gradient.new()
	_blood_particle_color_ramp.offsets = PackedFloat32Array([0.0, 0.72, 1.0])
	_blood_particle_color_ramp.colors = PackedColorArray(
		[
			Color(1.0, 1.0, 1.0, 1.0),
			Color(1.0, 1.0, 1.0, 1.0),
			Color(1.0, 1.0, 1.0, 0.0),
		]
	)

	_blood_particle_material = StandardMaterial3D.new()
	# Arterial blood is a deep red, not a saturated fire-engine red. The old
	# 1.8x lift turned every bead into a plastic ruby under the ceiling key.
	_blood_particle_material.albedo_color = Color(
		blood_color.r * 1.5, blood_color.g * 1.0, blood_color.b * 0.95, 1.0
	)
	_blood_particle_material.vertex_color_use_as_albedo = true
	# Fresh blood is a fluid film, so a droplet keeps a tight, bright
	# highlight instead of the matte surface of a dried spot.
	_blood_particle_material.roughness = 0.17
	_blood_particle_material.metallic_specular = 0.70

	# A 4-segment sphere read as a red octagon at close range, and a round bead
	# reads as confetti at any range. The drop is elongated along its travel and
	# the emitter aligns +Y to the velocity, so a fast droplet is a streak and a
	# slow one is a bead.
	_blood_particle_mesh = SphereMesh.new()
	# A 5:1 ellipsoid read as a glossy red sausage next to the camera, and
	# even at 5.5 mm a close burst was a wall of red beans. A finer bead still
	# streaks when aligned to its velocity, but it reads as spray, not debris.
	# 2.2 x 9 mm: large enough to read as a drop in the air, small enough
	# that a near-camera streak does not fill the frame.
	_blood_particle_mesh.radius = 0.0022 * blood_particle_scale
	_blood_particle_mesh.height = 0.009 * blood_particle_scale
	_blood_particle_mesh.radial_segments = 6
	_blood_particle_mesh.rings = 3

	_blood_scale_curve = Curve.new()
	_blood_scale_curve.add_point(Vector2(0.0, 1.0))
	_blood_scale_curve.add_point(Vector2(1.0, 0.55))

	_blood_mist_color_ramp = Gradient.new()
	_blood_mist_color_ramp.offsets = PackedFloat32Array([0.0, 0.65, 1.0])
	_blood_mist_color_ramp.colors = PackedColorArray(
		[
			Color(1.0, 1.0, 1.0, 1.0),
			Color(1.0, 1.0, 1.0, 0.75),
			Color(1.0, 1.0, 1.0, 0.0),
		]
	)

	_blood_mist_material = StandardMaterial3D.new()
	_blood_mist_material.albedo_color = Color(
		blood_color.r * 1.55, blood_color.g * 1.1, blood_color.b * 1.05, 0.13
	)
	_blood_mist_material.vertex_color_use_as_albedo = true
	_blood_mist_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_blood_mist_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_blood_mist_material.roughness = 1.0
	_blood_mist_material.render_priority = 1

	_blood_mist_mesh = SphereMesh.new()
	_blood_mist_mesh.radius = 0.02 * blood_particle_scale * blood_mist_scale
	_blood_mist_mesh.height = 0.04 * blood_particle_scale * blood_mist_scale
	_blood_mist_mesh.radial_segments = 5
	_blood_mist_mesh.rings = 3

	_shared_decal_material = ShaderMaterial.new()
	_shared_decal_material.shader = GorePaths.SHADER_BLOOD_SPLATTER
	_shared_decal_material.render_priority = 1
	_shared_decal_material.set_shader_parameter(
		"color_fresh",
		Color(
			minf(blood_color.r * 1.70, 1.0),
			minf(blood_color.g * 1.45, 1.0),
			minf(blood_color.b * 1.45, 1.0),
			1.0
		)
	)
	_shared_decal_material.set_shader_parameter(
		"color_dry", Color(blood_color.r * 0.62, blood_color.g * 0.72, blood_color.b * 0.78, 1.0)
	)
	_shared_decal_quad = QuadMesh.new()
	_shared_decal_quad.size = Vector2.ONE
	_shared_decal_quad.material = _shared_decal_material


## Normal body hit: a droplet burst scaled by damage.
func spawn_impact(
	position: Vector3,
	normal: Vector3,
	direction: Vector3,
	damage: float,
	sever_burst: bool = false,
	spray_marks: bool = true
) -> void:
	if blood_particles_per_hit <= 0:
		return
	# A sever always plays. A second wound in the same neighborhood does not
	# stack another cloud on the one that just read.
	if not sever_burst and _clustered_impact(position, normal):
		return
	_remember_impact(position, normal)
	var strength := clampf(damage / 35.0, 0.55, 2.5) * (1.5 if sever_burst else 1.0)
	var spray := _spray_direction(normal, direction)
	# Three size classes. One uniform bead burst is what read as confetti: every
	# drop the same size, the same speed and the same silhouette in the air.
	var tiers := [
		{
			"name": "BloodSprayFine",
			"amount": maxi(6, int(blood_particles_per_hit * 0.85 * strength)),
			"lifetime": 0.7,
			"spread": 58.0,
			"velocity_min": 1.5,
			"velocity_max": 3.6,
			"damping_min": 0.4,
			"scale_min": 0.2,
			"scale_max": 0.35,
		},
		{
			"name": "BloodSprayMedium",
			"amount": maxi(4, int(blood_particles_per_hit * 0.5 * strength)),
			"lifetime": 0.9,
			"spread": 38.0,
			"velocity_min": 2.4,
			"velocity_max": 5.2,
			"damping_min": 0.2,
			"scale_min": 0.45,
			"scale_max": 0.75,
		},
		{
			"name": "BloodSprayHeavy",
			"amount": maxi(2, int(blood_particles_per_hit * 0.18 * strength)),
			"lifetime": 1.15,
			"spread": 26.0,
			"velocity_min": 3.0,
			"velocity_max": 6.4,
			"damping_min": 0.1,
			"scale_min": 0.7,
			"scale_max": 1.05,
		},
	]
	for tier in tiers:
		_emit_particles(
			tier["name"],
			position,
			normal,
			{
				"amount": tier["amount"],
				"lifetime": tier["lifetime"],
				"randomness": 0.65,
				"spread": tier["spread"],
				"velocity_min": tier["velocity_min"],
				"velocity_max": tier["velocity_max"],
				"gravity": Vector3(0.0, -9.8, 0.0),
				"damping_min": tier["damping_min"],
				"damping_max": 1.2,
				"scale_min": tier["scale_min"],
				"scale_max": tier["scale_max"],
				"offset": 0.03,
				"spray_direction": spray,
				"align_y": true,
			},
			_blood_particle_mesh,
			_blood_particle_material,
			_blood_particle_color_ramp
		)
	# A hit also throws a short haze of finer droplets; without it a shot is a
	# handful of hard beads in clean air. Small scale and low alpha keep it as
	# atmosphere behind the spray instead of a red fog over the room.
	if blood_mist_particles > 0:
		_emit_particles(
			"BloodMistHit",
			position,
			normal,
			{
				"amount": maxi(1, int(blood_mist_particles * 0.4)),
				"lifetime": 0.42,
				"randomness": 0.8,
				"spread": 64.0,
				"velocity_min": 0.5,
				"velocity_max": 1.9,
				"gravity": Vector3(0.0, -1.2, 0.0),
				"damping_min": 0.8,
				"damping_max": 1.6,
				"scale_min": 0.4,
				"scale_max": 0.9,
				"offset": 0.02,
				"spray_direction": spray,
			},
			_blood_mist_mesh,
			_blood_mist_material,
			_blood_mist_color_ramp
		)
	if spray_marks:
		spawn_spray_marks(position, normal, direction, int(clampf(8.0 + damage * 0.12, 8.0, 14.0)))


## Ordinary hit. One tight cone along the shot, no floor decals. A rifle is
## one of these. Pellets inside the neighborhood and the cluster window share
## that one puff, so a shotgun reads as one impact.
func spawn_directional_puff(
	position: Vector3, normal: Vector3, direction: Vector3, damage: float
) -> void:
	if blood_particles_per_hit <= 0:
		return
	if _clustered_impact(position, normal):
		return
	_remember_impact(position, normal)
	var amount := 8
	if damage >= 35.0:
		amount = 11
	_emit_particles(
		"BloodPuff",
		position,
		normal,
		{
			"amount": amount,
			"lifetime": 0.28,
			"randomness": 0.35,
			"spread": 14.0,
			"velocity_min": 1.6,
			"velocity_max": 3.4,
			"gravity": Vector3(0.0, -9.8, 0.0),
			"damping_min": 0.35,
			"damping_max": 0.9,
			"scale_min": 0.35,
			"scale_max": 0.65,
			"offset": 0.02,
			"spray_direction": _spray_direction(normal, direction),
			"align_y": true,
		},
		_blood_particle_mesh,
		_blood_particle_material,
		_blood_particle_color_ramp
	)


## Socket mist for a cut. The detached limb and its cap are the sever.
func spawn_cut_puff(position: Vector3, normal: Vector3, direction: Vector3) -> void:
	if blood_particles_per_hit <= 0:
		return
	_emit_particles(
		"CutPuff",
		position,
		normal,
		{
			"amount": 6,
			"lifetime": 0.34,
			"randomness": 0.4,
			"spread": 22.0,
			"velocity_min": 1.1,
			"velocity_max": 2.6,
			"gravity": Vector3(0.0, -9.8, 0.0),
			"damping_min": 0.4,
			"damping_max": 1.0,
			"scale_min": 0.4,
			"scale_max": 0.75,
			"offset": 0.02,
			"spray_direction": _spray_direction(normal, direction),
			"align_y": true,
		},
		_blood_particle_mesh,
		_blood_particle_material,
		_blood_particle_color_ramp
	)


## A sever is a bigger burst plus a short, translucent mist.
func spawn_sever_effect(position: Vector3, normal: Vector3, direction: Vector3) -> void:
	spawn_impact(position, normal, direction, 90.0, true)
	# The stump keeps feeding the pool while the body bleeds. That pool is the
	# sever accent: later splats may fill the cap, and they retire each other
	# instead of this one.
	spawn_pool_below(position, true)
	# Four pulses over ~0.8 s: three over 0.44 s read as a single squirt.
	# `blood_particles_per_hit = 0` means no droplets anywhere, including the
	# stump, so the toggle cannot hide half of the same effect.
	if blood_particles_per_hit > 0:
		var stamp := _effect_stamp
		for pulse in 4:
			var timer := get_tree().create_timer(float(pulse) * 0.27)
			timer.timeout.connect(
				_emit_arterial_pulse.bind(position, _spray_direction(normal, direction), stamp)
			)
	if blood_mist_particles <= 0:
		return
	_emit_particles(
		"BloodMist",
		position,
		normal,
		{
			"amount": blood_mist_particles,
			"lifetime": 0.75,
			"randomness": 0.8,
			"spread": 70.0,
			"velocity_min": 0.4,
			"velocity_max": 2.4,
			"gravity": Vector3(0.0, -0.8, 0.0),
			"damping_min": 0.7,
			"damping_max": 1.5,
			"scale_min": 0.8,
			"scale_max": 2.4,
			"offset": 0.04,
			"spray_direction": _spray_direction(normal, direction),
		},
		_blood_mist_mesh,
		_blood_mist_material,
		_blood_mist_color_ramp
	)


## A burst at the new gib's starting position.
func spawn_gib_burst(position: Vector3, direction: Vector3) -> void:
	spawn_impact(position, Vector3.UP, direction, 45.0, true, false)


## High-velocity ballistic hit spray + through-and-through exit streak along
## the shot direction. Uses one pooled emitter per unclustered impact (keeping
## rapid-fire and shotgun pellet bursts clean) and projects Mode 0 floor exit
## streaks or Mode 2 vertical gravity wall runs behind the struck limb/torso.
func spawn_exit_spray(
	position: Vector3, normal: Vector3, direction: Vector3, damage: float, stage: int = 1
) -> void:
	if not is_inside_tree():
		return
	var clustered := _clustered_impact(position, normal)
	if not clustered:
		_remember_impact(position, normal)
	var dir := direction.normalized()
	if dir.length_squared() < 0.0001:
		dir = _spray_direction(normal, Vector3.FORWARD)

	if blood_particles_per_hit > 0 and not clustered:
		var strength := clampf(damage / 35.0, 0.75, 2.0) * (1.0 + float(stage - 1) * 0.22)
		var spray_dir := (dir * 0.75 + _spray_direction(normal, dir) * 0.25).normalized()
		_emit_particles(
			"BloodExitSpray",
			position,
			normal,
			{
				"amount": maxi(8, int((9.0 + float(stage) * 3.0) * strength)),
				"lifetime": 0.40,
				"randomness": 0.45,
				"spread": 24.0 if stage <= 1 else 30.0,
				"velocity_min": 2.0,
				"velocity_max": 5.2,
				"gravity": Vector3(0.0, -9.8, 0.0),
				"damping_min": 0.18,
				"damping_max": 0.72,
				"scale_min": 0.34,
				"scale_max": 0.76,
				"offset": 0.02,
				"spray_direction": spray_dir,
				"align_y": true,
			},
			_blood_particle_mesh,
			_blood_particle_material,
			_blood_particle_color_ramp
		)

	# Exit spatter projection onto walls or floor behind the struck limb/torso.
	if clustered:
		return
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var rays := 1 if stage <= 1 else mini(3, stage)
	var helper := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var side := dir.cross(helper).normalized()
	var up := side.cross(dir).normalized()
	var decals_placed := 0
	var wall_hits := 0
	for i in rays:
		var spread_a := _rng.randf_range(0.0, TAU)
		var spread_r := _rng.randf_range(0.04, 0.22)
		var ray_dir := (
			dir + (side * cos(spread_a) + up * sin(spread_a)) * spread_r + Vector3.DOWN * 0.06
		).normalized()
		var start := position + ray_dir * 0.16
		var hit := space.intersect_ray(
			PhysicsRayQueryParameters3D.create(start, start + ray_dir * 5.2, WORLD_LAYER)
		)
		if hit.is_empty():
			continue
		var hit_norm: Vector3 = hit["normal"]
		var is_wall := absf(hit_norm.y) < 0.6
		var splat_size := _rng.randf_range(0.28, 0.56) if is_wall else _rng.randf_range(0.18, 0.42)
		_spawn_decal(
			hit["position"],
			hit_norm,
			splat_size,
			ray_dir,
			false,
			not is_wall,
			2.0 if is_wall else 0.0
		)
		decals_placed += 1
		if is_wall:
			wall_hits += 1
	_blood_log(
		"exit_spray stage=%d dmg=%.1f rays=%d placed=%d (wall_drip=%d floor_streak=%d) active_decals=%d"
		% [stage, damage, rays, decals_placed, wall_hits, decals_placed - wall_hits, _active_decals.size()]
	)


## Active oozing wound drip below a live moving open wound. Emits tiny falling
## droplets and stamps an organic Mode 3 micro-drop cluster on the floor below.
func spawn_wound_drip(world_origin: Vector3, stage: int = 1) -> void:
	if not is_inside_tree():
		return
	if blood_particles_per_hit > 0:
		_emit_particles(
			"WoundDrip",
			world_origin,
			Vector3.DOWN,
			{
				"amount": 2 if stage <= 1 else 3,
				"lifetime": 0.48,
				"randomness": 0.35,
				"spread": 12.0,
				"velocity_min": 0.15,
				"velocity_max": 0.55,
				"gravity": Vector3(0.0, -9.8, 0.0),
				"damping_min": 0.05,
				"damping_max": 0.2,
				"scale_min": 0.30,
				"scale_max": 0.55,
				"offset": 0.01,
				"spray_direction": Vector3.DOWN,
				"align_y": true,
			},
			_blood_particle_mesh,
			_blood_particle_material,
			_blood_particle_color_ramp
		)
	var hit := _ray_down(world_origin, 2.8)
	if hit.is_empty():
		return
	var normal: Vector3 = hit["normal"]
	if normal.dot(Vector3.UP) < 0.6:
		return
	var drip_size := _rng.randf_range(0.10, 0.18) * (1.0 + float(stage - 1) * 0.22)
	_spawn_decal(hit["position"], normal, drip_size, Vector3.ZERO, false, true, 3.0)
	_drip_log_counter += 1
	if _drip_log_counter % 10 == 1:
		_blood_log("wound_drip #%d stage=%d size=%.2f active_decals=%d" % [_drip_log_counter, stage, drip_size, _active_decals.size()])


## Five rhythmic, pressure-tapering arterial pulses from the live stump bone.
func follow_stump_pulses(stump_position: Callable, direction: Vector3) -> void:
	if blood_particles_per_hit <= 0 or not is_inside_tree():
		return
	var stamp := _effect_stamp
	var spray := _spray_direction(Vector3.UP, direction)
	for pulse in 5:
		var timer := get_tree().create_timer(float(pulse) * 0.24)
		timer.timeout.connect(_emit_followed_pulse.bind(stump_position, spray, stamp, pulse))


func _emit_followed_pulse(
	stump_position: Callable, spray: Vector3, stamp: int, pulse: int = 0
) -> void:
	if not is_inside_tree() or stamp != _effect_stamp or not stump_position.is_valid():
		return
	var origin: Vector3 = stump_position.call()
	var pressure := clampf(1.0 - float(pulse) * 0.17, 0.28, 1.0)
	_emit_arterial_pulse(origin, spray, stamp, pressure)
	if pulse < 3:
		var space := get_world_3d().direct_space_state
		if space != null:
			var arc_dir := (spray * (0.85 * pressure) + Vector3.DOWN * 0.65).normalized()
			var hit := space.intersect_ray(
				PhysicsRayQueryParameters3D.create(origin + arc_dir * 0.08, origin + arc_dir * 2.6, WORLD_LAYER)
			)
			if not hit.is_empty():
				var hnorm: Vector3 = hit["normal"]
				_spawn_decal(
					hit["position"],
					hnorm,
					_rng.randf_range(0.16, 0.34) * pressure,
					arc_dir,
					false,
					true,
					2.0 if absf(hnorm.y) < 0.6 else 0.0
				)


func _emit_arterial_pulse(
	position: Vector3, spray: Vector3, stamp: int, pressure: float = 1.0
) -> void:
	if not is_inside_tree() or stamp != _effect_stamp:
		return
	_emit_particles(
		"ArterialSpurt",
		position,
		spray,
		{
			"amount": maxi(3, int(round(8.0 * pressure))),
			"lifetime": 0.55,
			"randomness": 0.5,
			"spread": lerpf(24.0, 12.0, pressure),
			"velocity_min": 2.4 * pressure,
			"velocity_max": 4.2 * pressure,
			"gravity": Vector3(0.0, -9.8, 0.0),
			"damping_min": 0.1,
			"damping_max": 0.6,
			"scale_min": 0.52 * pressure + 0.15,
			"scale_max": 1.05 * pressure + 0.15,
			"offset": 0.02,
			"spray_direction": spray,
			"align_y": true,
		},
		_blood_particle_mesh,
		_blood_particle_material,
		_blood_particle_color_ramp
	)


## Event-time spray marks. Raycasting per particle would be absurd; a handful of
## rays through the spray cone is enough for the floor and walls to answer the
## hit immediately, instead of waiting for a gib to land on them.
func spawn_spray_marks(
	position: Vector3, normal: Vector3, direction: Vector3, count: int = 10
) -> void:
	if not is_inside_tree():
		return
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var spray := _spray_direction(normal, direction)
	var helper := Vector3.UP if absf(spray.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var side := spray.cross(helper).normalized()
	var up := side.cross(spray).normalized()
	for i in count:
		var angle := _rng.randf_range(0.0, TAU)
		var lean := _rng.randf_range(0.15, 0.95)
		var dir := (spray + (side * cos(angle) + up * sin(angle)) * lean).normalized()
		var start := position + dir * 0.06
		var hit := space.intersect_ray(
			PhysicsRayQueryParameters3D.create(start, start + dir * 3.0, WORLD_LAYER)
		)
		if hit.is_empty():
			continue
		_spawn_decal(
			hit["position"],
			hit["normal"],
			_rng.randf_range(0.05, 0.19),
			dir,
			false
		)
	# Two heavy arcs thrown along the shot: the long streaks a high-velocity
	# impact leaves on the floor ahead of the body.
	for i in 2:
		var dir := (direction.normalized() + Vector3(_rng.randf_range(-0.2, 0.2), 0.05, _rng.randf_range(-0.2, 0.2))).normalized()
		if dir.length_squared() < 0.01:
			dir = Vector3.FORWARD
		var start := position + dir * 0.08
		var hit := space.intersect_ray(
			PhysicsRayQueryParameters3D.create(start, start + dir * 2.4, WORLD_LAYER)
		)
		if hit.is_empty():
			continue
		_spawn_decal(
			hit["position"],
			hit["normal"],
			_rng.randf_range(0.38, 0.7),
			dir,
			false
		)


## Bias the outward spray slightly along the shot so a hit has a direction,
## while keeping most droplets on the surface normal side.
func _spray_direction(normal: Vector3, direction: Vector3) -> Vector3:
	var spray := normal.normalized()
	if spray.length_squared() < 0.0001:
		spray = Vector3.UP
	if direction.length_squared() > 0.0001:
		spray = (spray + direction.normalized() * 0.35).normalized()
	return spray


## One shared pooled particle-emission path for bursts, drips, and mist.
## Reuses detached CPUParticles3D nodes from `_emitter_pool` so sustained fire
## allocates zero particle nodes or timers.
func _emit_particles(
	node_name: String,
	position: Vector3,
	normal: Vector3,
	settings: Dictionary,
	mesh: Mesh,
	material: Material,
	color_ramp: Gradient
) -> void:
	if settings.get("amount", 0) <= 0:
		return
	var particles: CPUParticles3D = null
	while not _emitter_pool.is_empty():
		var candidate := _emitter_pool.pop_back() as CPUParticles3D
		if is_instance_valid(candidate):
			particles = candidate
			break
	if particles == null:
		particles = CPUParticles3D.new()
		particles.one_shot = true
		particles.explosiveness = 1.0
		particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.name = node_name
	particles.emitting = false
	particles.amount = int(settings["amount"])
	particles.lifetime = float(settings["lifetime"])
	particles.randomness = float(settings["randomness"])
	var spray: Vector3 = settings.get("spray_direction", normal)
	if spray.length_squared() < 0.0001:
		spray = Vector3.UP
	particles.direction = spray.normalized()
	particles.spread = float(settings["spread"])
	particles.initial_velocity_min = float(settings["velocity_min"])
	particles.initial_velocity_max = float(settings["velocity_max"])
	particles.gravity = settings["gravity"]
	particles.damping_min = float(settings["damping_min"])
	particles.damping_max = float(settings["damping_max"])
	particles.scale_amount_min = float(settings["scale_min"])
	particles.scale_amount_max = float(settings["scale_max"])
	particles.particle_flag_align_y = bool(settings.get("align_y", false))
	particles.scale_amount_curve = _blood_scale_curve
	particles.mesh = mesh
	particles.material_override = material
	particles.color_ramp = color_ramp
	add_child(particles)
	var offset_normal := normal.normalized() if normal.length_squared() > 0.0001 else Vector3.UP
	particles.global_position = position + offset_normal * float(settings["offset"])
	particles.restart()
	particles.emitting = true
	_active_emitters.append({
		"node": particles,
		"ttl": particles.lifetime + 0.35,
	})


## Downward surface query shared by impact pools and the bleed tick.
func _ray_down(origin: Vector3, depth: float) -> Dictionary:
	var start := origin + Vector3.UP * 0.1
	var end := origin + Vector3.DOWN * depth
	return get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(start, end, WORLD_LAYER)
	)


func _surface_normal(normal: Vector3) -> Vector3:
	if normal.length_squared() < 0.0001:
		return Vector3.UP
	return normal.normalized()


## True when a live pool already covers this surface point. Grows that pool
## toward the scale cap. Retired and fading decals are dropped, not revived.
func _reuse_nearby_pool(position: Vector3, normal: Vector3) -> bool:
	normal = _surface_normal(normal)
	var cap := blood_pool_size * POOL_SCALE_LIMIT
	var kept: Array[GoreDecal] = []
	var reused := false
	for decal in _pool_decals:
		if not is_instance_valid(decal) or decal.is_queued_for_deletion() or decal.is_retiring():
			continue
		kept.append(decal)
		if reused:
			continue
		var pool_normal := decal.global_transform.basis.z
		if decal.has_meta(&"pool_normal"):
			pool_normal = decal.get_meta(&"pool_normal")
		pool_normal = _surface_normal(pool_normal)
		if pool_normal.dot(normal) < POOL_NORMAL_MIN_DOT:
			continue
		var delta := decal.global_position - position
		var along := delta.dot(normal)
		if absf(along) > POOL_MERGE_SEPARATION:
			continue
		var lateral := delta - normal * along
		if lateral.length() > POOL_MERGE_RADIUS:
			continue
		var sx := decal.scale.x
		var sy := decal.scale.y
		if sx < cap:
			sx = minf(sx * POOL_GROWTH, cap)
		if sy < cap:
			sy = minf(sy * POOL_GROWTH, cap)
		if sx > decal.scale.x or sy > decal.scale.y:
			decal.scale = Vector3(sx, sy, decal.scale.z)
		if _mark_sever_pool:
			_mark_sever_accent(decal)
		reused = true
	_pool_decals = kept
	return reused


## Same RandomNumberGenerator draws as the pool branch of `_spawn_decal`, in order.
func _consume_pool_draw() -> void:
	_rng.randf()
	_rng.randf_range(0.0, 100.0)
	_rng.randf_range(0.34, 0.48)
	_rng.randi_range(3, 6)
	_rng.randf_range(0.05, 0.2)
	_rng.randf_range(0.0, 0.2)
	_rng.randf_range(-180.0, 180.0)
	_rng.randf_range(0.72, 1.15)


func _remember_pool(decal: GoreDecal, normal: Vector3) -> void:
	if decal == null or decal.is_retiring():
		return
	decal.set_meta(&"pool_normal", _surface_normal(normal))
	if _mark_sever_pool:
		_mark_sever_accent(decal)
	_pool_decals.append(decal)


func _mark_sever_accent(decal: GoreDecal) -> void:
	if decal == null or decal.is_retiring():
		return
	decal.set_meta(&"sever_accent", true)


func _is_sever_accent(decal: GoreDecal) -> bool:
	return (
		is_instance_valid(decal)
		and decal.has_meta(&"sever_accent")
		and bool(decal.get_meta(&"sever_accent"))
		and not decal.is_retiring()
	)


func _clustered_impact(position: Vector3, normal: Vector3) -> bool:
	normal = _surface_normal(normal)
	var now := Time.get_ticks_msec()
	var kept: Array[Dictionary] = []
	var hit := false
	for mark in _impact_marks:
		if now - int(mark["msec"]) > IMPACT_CLUSTER_MSEC:
			continue
		kept.append(mark)
		if hit:
			continue
		var mark_normal: Vector3 = mark["normal"]
		if mark_normal.dot(normal) < POOL_NORMAL_MIN_DOT:
			continue
		var delta: Vector3 = position - mark["position"]
		var along := delta.dot(normal)
		if absf(along) > POOL_MERGE_SEPARATION:
			continue
		if (delta - normal * along).length() > POOL_MERGE_RADIUS:
			continue
		hit = true
	_impact_marks = kept
	return hit


func _remember_impact(position: Vector3, normal: Vector3) -> void:
	_impact_marks.append({
		"position": position,
		"normal": _surface_normal(normal),
		"msec": Time.get_ticks_msec(),
	})


## Spawn a pool under a world-space point. `sever_accent` marks the pool a
## sever owns, so the decal cap retires the splats around it instead.
func spawn_pool_below(position: Vector3, sever_accent: bool = false) -> void:
	var hit := _ray_down(position, 4.0)
	if hit.is_empty():
		return
	var normal: Vector3 = hit["normal"]
	if sever_accent:
		_mark_sever_pool = true
	if _reuse_nearby_pool(hit["position"], normal):
		# The duplicate pool is gone, but the draws it would have taken stay
		# consumed so a later splat in this shot does not move.
		_rng.randf_range(0.7, 1.1)
		_consume_pool_draw()
		_mark_sever_pool = false
		return
	_spawn_decal(hit["position"], normal, _rng.randf_range(0.7, 1.1), Vector3.ZERO, true)
	_mark_sever_pool = false


## Blood that escaped the body and hit a nearby wall/floor behind it. This is
## what makes wall splatter reachable in normal play.
func spawn_back_spray(position: Vector3, direction: Vector3) -> void:
	if _rng.randf() > blood_back_spray_chance:
		return
	var dir := direction.normalized()
	if dir.length_squared() < 0.0001:
		return
	var start := position + dir * 0.12
	var hit := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(
			start, start + dir * blood_back_spray_distance, WORLD_LAYER
		)
	)
	if hit.is_empty():
		return
	_spawn_decal(hit["position"], hit["normal"], _rng.randf_range(0.32, 0.72), dir, false)


## Called by GoreDummy after a gib's first world contact.
func spawn_landing_splat(position: Vector3, normal: Vector3, size: float) -> void:
	_spawn_decal(position, normal, clampf(size, 0.2, 0.95), Vector3.ZERO, false)


## A bounded droplet mark left below a flying large gib. Smaller and dimmer
## than the landing splat; the dummy supplies the life stamp.
func spawn_trail_splat(position: Vector3, normal: Vector3, size: float) -> void:
	if max_trail_decals <= 0:
		return
	_spawn_decal(position, normal, clampf(size, 0.12, 0.36), Vector3.ZERO, false, true)
	_prune_decals()


## A direct world-surface splat for custom weapons/harnesses.
func spawn_world_splat(
	position: Vector3, normal: Vector3, size: float, direction: Vector3 = Vector3.ZERO
) -> void:
	_spawn_decal(position, normal, clampf(size, 0.05, 2.0), direction, false)


func start_bleeding(anchor: Node3D) -> void:
	if blood_pool_seconds <= 0.0 or anchor == null:
		return
	_bleed_anchor = anchor
	_bleed_time_left = maxf(_bleed_time_left, blood_pool_seconds)


func stop_bleeding() -> void:
	_bleed_anchor = null
	_bleed_time_left = 0.0
	_bleed_accum = 0.0


func _process(delta: float) -> void:
	if not _active_emitters.is_empty():
		for i in range(_active_emitters.size() - 1, -1, -1):
			var entry: Dictionary = _active_emitters[i]
			var ttl := float(entry["ttl"]) - delta
			entry["ttl"] = ttl
			if ttl > 0.0:
				continue
			var node := entry["node"] as CPUParticles3D
			_active_emitters.remove_at(i)
			if node == null or not is_instance_valid(node):
				continue
			node.emitting = false
			if node.get_parent() == self:
				remove_child(node)
			if _emitter_pool.size() < MAX_POOLED_EMITTERS:
				_emitter_pool.append(node)
			else:
				node.queue_free()
	if _bleed_time_left <= 0.0:
		return
	if _bleed_anchor == null or not is_instance_valid(_bleed_anchor):
		stop_bleeding()
		return
	_bleed_time_left = maxf(0.0, _bleed_time_left - delta)
	_bleed_accum += delta
	var interval := maxf(blood_pool_interval, 0.05)
	var ticks := 0
	while _bleed_accum >= interval and _bleed_time_left > 0.0 and ticks < 4:
		_bleed_accum -= interval
		ticks += 1
		_spawn_bleed_pool()


## Snapped positions of the live surface decals, for the variation harness.
## The registry itself stays private; this is a read-only evidence accessor.
func decal_positions() -> Array:
	var out: Array = []
	for child in get_children():
		if child is GoreDecal and not child.is_queued_for_deletion():
			var pos := (child as GoreDecal).global_position
			out.append([snappedf(pos.x, 0.001), snappedf(pos.y, 0.001), snappedf(pos.z, 0.001)])
	return out


## Public count for the harness; the registry itself stays private.
func active_decal_count() -> int:
	return _active_decals.size()


## Retiring decals fade out; only the newest 64 are kept so a burst's trail churn
## cannot leave an unbounded fading layer.
func _retire(decal: GoreDecal) -> void:
	if _is_sever_accent(decal):
		return
	_pool_decals.erase(decal)
	if is_instance_valid(decal) and not decal.is_retiring():
		decal.retire()
		_retiring_decals.append(decal)
	while _retiring_decals.size() > 64:
		var dead: GoreDecal = _retiring_decals.pop_front()
		_recycle_decal(dead)


## Everything on screen: impact/pool decals, trail marks and retiring decals.
func total_decal_count() -> int:
	return _active_decals.size() + _trail_decals.size() + _retiring_decals.size()


func _spawn_bleed_pool() -> void:
	if _bleed_anchor == null or not is_instance_valid(_bleed_anchor):
		return
	var origin := (
		_bleed_anchor.global_position
		+ Vector3(_rng.randf_range(-0.38, 0.38), 0.35, _rng.randf_range(-0.38, 0.38))
	)
	var hit := _ray_down(origin, 3.0)
	if hit.is_empty():
		return
	var normal: Vector3 = hit["normal"]
	# Only pool on a surface below the body, never up a wall.
	if normal.dot(Vector3.UP) < 0.55:
		return
	if _reuse_nearby_pool(hit["position"], normal):
		_rng.randf_range(0.55, 1.05)
		_consume_pool_draw()
		return
	_spawn_decal(
		hit["position"], normal, blood_pool_size * _rng.randf_range(0.55, 1.05), Vector3.ZERO, true
	)


## Clear all blood effects, including decals that were already fading and any
## live particle emitters. Used by the dummy's reset path.
func reset_effects() -> void:
	stop_bleeding()
	_effect_stamp += 1
	_pool_decals.clear()
	_impact_marks.clear()
	_mark_sever_pool = false
	_active_emitters.clear()
	for child in get_children():
		if child is GoreDecal and _decal_pool.size() < MAX_POOLED_DECALS:
			var decal := child as GoreDecal
			decal.mark_pooled()
			remove_child(decal)
			_decal_pool.append(decal)
		elif child is CPUParticles3D and _emitter_pool.size() < MAX_POOLED_EMITTERS:
			var emitter := child as CPUParticles3D
			emitter.emitting = false
			remove_child(emitter)
			_emitter_pool.append(emitter)
		else:
			child.free()
	_active_decals.clear()
	_retiring_decals.clear()
	_trail_decals.clear()
	if _body_marks:
		_body_marks.clear()


## Body wounds/stains are owned here too: the dummy supplies skeleton and pose
## data, while the visual resources and lifetime live with the blood layer.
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
	if _body_marks:
		_body_marks.add_bullet_wound(
			skeleton,
			pose_provider,
			hit_position,
			hit_normal,
			region,
			bone_name,
			world_radius,
			max_marks
		)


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
	if _body_marks:
		_body_marks.add_sever_marks(
			skeleton,
			pose_provider,
			space,
			region,
			torso_idx,
			attachment_bone,
			cut_world,
			hit_normal,
			severed_bones,
			world_radius,
			max_marks,
			stain_normal,
			stain_radius
		)


func remove_body_marks_for_region(region: StringName) -> void:
	if _body_marks:
		_body_marks.remove_region(region)


func clear_body_marks() -> void:
	if _body_marks:
		_body_marks.clear()


func apply_body_overlay(mesh_instance: MeshInstance3D) -> void:
	if _body_marks:
		_body_marks.apply_overlay(mesh_instance)


func restore_body_overlay(mesh_instance: MeshInstance3D) -> void:
	if _body_marks:
		_body_marks.restore_overlay(mesh_instance)


func _spawn_decal(
	position: Vector3,
	normal: Vector3,
	size: float,
	direction: Vector3 = Vector3.ZERO,
	pool: bool = false,
	trail: bool = false,
	mode_override: float = -1.0
) -> GoreDecal:
	if not is_inside_tree():
		return null
	if trail and max_trail_decals <= 0:
		return null
	if not trail and max_blood_decals <= 0:
		return null
	if normal.length_squared() < 0.0001:
		normal = Vector3.UP
	normal = normal.normalized()

	var flat_direction := direction - normal * direction.dot(normal)
	var tangent: Vector3
	if not pool and flat_direction.length_squared() > 0.0025:
		tangent = flat_direction.normalized()
	else:
		var up_hint := Vector3.UP if absf(normal.dot(Vector3.UP)) < 0.97 else Vector3.FORWARD
		tangent = up_hint.cross(normal).normalized()
	if tangent.length_squared() < 0.0001:
		tangent = Vector3.RIGHT
	var bitangent := normal.cross(tangent).normalized()
	var basis := Basis(tangent, bitangent, normal)
	if _rng.randf() < 0.5 and (pool or flat_direction.length_squared() <= 0.0025):
		basis = Basis(normal, PI) * basis

	var is_wall := not pool and absf(normal.y) < 0.6
	var style_mode := mode_override
	if style_mode < 0.0:
		if pool:
			style_mode = 1.0
		elif is_wall:
			style_mode = 2.0
		elif trail:
			style_mode = 3.0
		else:
			style_mode = 0.0

	var seed_val := _rng.randf_range(0.0, 100.0)
	var blob_sz := _rng.randf_range(0.34, 0.48) if pool else _rng.randf_range(0.20, 0.34)
	var streaks := float(_rng.randi_range(3, 6) if pool else _rng.randi_range(4, 8))
	var drops := _rng.randf_range(0.05, 0.20) if pool else _rng.randf_range(0.50, 0.90)
	var stretch_v := (
		_rng.randf_range(0.0, 0.16)
		if pool
		else (_rng.randf_range(0.35, 0.95) if style_mode < 0.5 and flat_direction.length_squared() > 0.0025 else _rng.randf_range(0.0, 0.30))
	)
	var stretch_ang := _rng.randf_range(-180.0, 180.0) if pool else _rng.randf_range(-8.0, 8.0)

	var drip_angle := 0.0
	var drip_strength := 0.0
	if is_wall:
		var down_local := basis.inverse() * Vector3.DOWN
		if down_local.length_squared() > 0.0001:
			drip_angle = atan2(down_local.y, down_local.x)
		drip_strength = clampf(0.55 + size * 0.55, 0.0, 1.0)

	var decal := _acquire_decal()
	decal.configure_instance(
		blood_pool_grow_seconds if pool else blood_decal_grow_seconds,
		blood_decal_dry_seconds,
		blood_decal_lifetime_seconds,
		blood_decal_fade_seconds,
		blood_decal_opacity,
		style_mode,
		Vector4(seed_val, blob_sz, streaks, drops),
		Vector4(stretch_v, stretch_ang, drip_angle, drip_strength)
	)
	add_child(decal)
	decal.global_transform = Transform3D(basis, position + normal * 0.008)
	var aspect := _rng.randf_range(0.72, 1.15)
	decal.scale = Vector3(maxf(size, 0.05), maxf(size * aspect, 0.05), 1.0)

	if trail:
		_trail_decals.append(decal)
		while _trail_decals.size() > max_trail_decals:
			_retire(_trail_decals.pop_front())
		return decal
	_active_decals.append(decal)
	_prune_decals()
	if pool:
		_remember_pool(decal, normal)
	_evict_to_cap()
	return decal


func _acquire_decal() -> GoreDecal:
	while not _decal_pool.is_empty():
		var candidate := _decal_pool.pop_back() as GoreDecal
		if is_instance_valid(candidate):
			return candidate
	var decal := GoreDecal.new()
	decal.name = "BloodSplat"
	decal.mesh = _shared_decal_quad
	decal.finished.connect(_on_decal_finished)
	return decal


func _recycle_decal(decal: GoreDecal) -> void:
	if decal == null or not is_instance_valid(decal):
		return
	if decal.get_parent() == self:
		remove_child(decal)
	if _decal_pool.size() < MAX_POOLED_DECALS:
		decal.mark_pooled()
		_decal_pool.append(decal)
	else:
		decal.queue_free()


## Drop the oldest ordinary splat until the active set fits. A sever accent is
## skipped, and if nothing else can go the set is allowed to hold it.
func _evict_to_cap() -> void:
	while _active_decals.size() > max_blood_decals:
		var victim_index := -1
		for i in _active_decals.size():
			var candidate := _active_decals[i]
			if _is_sever_accent(candidate):
				continue
			victim_index = i
			break
		if victim_index < 0:
			break
		var victim := _active_decals[victim_index]
		_active_decals.remove_at(victim_index)
		_retire(victim)


func _on_decal_finished(decal: GoreDecal) -> void:
	_pool_decals.erase(decal)
	_active_decals.erase(decal)
	_retiring_decals.erase(decal)
	_trail_decals.erase(decal)
	_recycle_decal(decal)


func _prune_decals() -> void:
	for i in range(_trail_decals.size() - 1, -1, -1):
		if not is_instance_valid(_trail_decals[i]):
			_trail_decals.remove_at(i)
	for i in range(_active_decals.size() - 1, -1, -1):
		var decal := _active_decals[i]
		if not is_instance_valid(decal):
			_active_decals.remove_at(i)
		elif decal.is_retiring():
			_active_decals.remove_at(i)
			_retiring_decals.append(decal)
	for i in range(_retiring_decals.size() - 1, -1, -1):
		if not is_instance_valid(_retiring_decals[i]):
			_retiring_decals.remove_at(i)
