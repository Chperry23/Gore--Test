class_name RoomAtmosphere
extends Node3D
## One low-cost atmosphere layer per room. Particles are cosmetic and seeded by
## the emitter layout, so they never enter the room's gameplay RNG stream.
##
## Dust is always on (it gives the torchlight something to catch), embers sit
## over the braziers, and Crypt adds a thin floor mist. The room host frees this
## node with the room, so a new floor cannot accumulate old weather.

const DUST_AMOUNT := 48
const MIST_AMOUNT := 16
const EMBER_AMOUNT := 12


@onready var _emitters: Node3D = $Emitters


func configure(room_size: Vector3, zone: int, brazier_spots: Array[Vector3]) -> void:
	_add_dust(room_size, zone)
	if zone == 1:
		_add_mist(room_size)
	for spot in brazier_spots:
		_add_embers(spot, zone)


func _add_dust(room_size: Vector3, zone: int) -> void:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(
		room_size.x * 0.44, room_size.y * 0.38, room_size.z * 0.44)
	process.direction = Vector3(0, 1, 0)
	process.spread = 180.0
	process.initial_velocity_min = 0.02
	process.initial_velocity_max = 0.12
	process.gravity = Vector3(0, -0.012, 0)
	process.damping_min = 0.0
	process.damping_max = 0.03
	process.scale_min = 0.018
	process.scale_max = 0.05
	process.lifetime_randomness = 0.55
	var tint := Color(0.92, 0.82, 0.66, 0.55)
	if zone == 1:
		tint = Color(0.62, 0.86, 0.82, 0.50)
	elif zone == 2:
		tint = Color(1.0, 0.68, 0.40, 0.55)
	process.color = tint
	var dust := _emitter(process, DUST_AMOUNT, 9.0, 0.06, 5.0)
	dust.position = Vector3(room_size.x * 0.5, room_size.y * 0.55, room_size.z * 0.5)
	_emitters.add_child(dust)


func _add_mist(room_size: Vector3) -> void:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(room_size.x * 0.42, 0.12, room_size.z * 0.42)
	process.direction = Vector3(0, 1, 0)
	process.spread = 180.0
	process.initial_velocity_min = 0.02
	process.initial_velocity_max = 0.07
	process.gravity = Vector3.ZERO
	process.damping_min = 0.01
	process.damping_max = 0.05
	process.scale_min = 0.5
	process.scale_max = 0.95
	process.lifetime_randomness = 0.45
	var tint := Color(0.46, 0.68, 0.66, 0.10)
	process.color = tint
	var mist := _emitter(process, MIST_AMOUNT, 10.0, 1.1, 6.0)
	mist.position = Vector3(room_size.x * 0.5, 0.55, room_size.z * 0.5)
	_emitters.add_child(mist)


func _add_embers(spot: Vector3, zone: int) -> void:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(0.28, 0.10, 0.28)
	process.direction = Vector3(0, 1, 0)
	process.spread = 30.0
	process.initial_velocity_min = 0.22
	process.initial_velocity_max = 0.62
	process.gravity = Vector3(0, 0.16, 0)
	process.damping_min = 0.0
	process.damping_max = 0.08
	process.scale_min = 0.012
	process.scale_max = 0.028
	process.lifetime_randomness = 0.5
	var tint := Color(1.8, 0.72, 0.24, 1.0)
	if zone == 1:
		tint = Color(0.45, 1.5, 1.15, 1.0)
	elif zone == 2:
		tint = Color(2.0, 0.48, 0.16, 1.0)
	process.color = tint
	var embers := _emitter(process, EMBER_AMOUNT, 2.6, 0.045, 1.6)
	embers.position = spot + Vector3(0, 1.15, 0)
	_emitters.add_child(embers)


## The particle material already tints through `process.color`; the mesh stays
## white so embers are not multiplied twice into white-hot dots.
func _emitter(process: ParticleProcessMaterial, amount: int, lifetime: float,
		mesh_size: float, preprocess: float) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.amount = amount
	particles.lifetime = lifetime
	particles.preprocess = preprocess
	particles.process_material = process
	particles.draw_pass_1 = FxAssets.quad(mesh_size, Color.WHITE)
	particles.local_coords = false
	particles.visibility_aabb = AABB(Vector3(-30, -4, -30), Vector3(60, 14, 60))
	return particles
