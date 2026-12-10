class_name GoreGun
extends Node3D

## One weapon. It fires travelling rounds, not a hit-scan: every pellet becomes
## a GoreProjectile that carries its own velocity and gravity and resolves the
## gore when it arrives. The stock rifle's exported feel is kept and extended
## per weapon (recoil, flash, brass, report, camera shake, pump cadence), so the
## shotgun, frag grenade and MAC-10-style SMG are the same script with their
## own exported values and their own view model scene.
##
## It deliberately knows only the GoreDummy/GoreBone public interface, so the
## gore folder can be dropped into another project as-is.

@export var aim_camera: Camera3D
@export var view_model: Node3D
@export var muzzle: Node3D
@export var effect_parent: Node3D

@export_group("Shot")
@export_range(1.0, 500.0, 0.1) var range_meters: float = 140.0
@export_range(0.1, 500.0, 0.1) var damage: float = 38.0
@export_range(0.0, 60.0, 0.1) var impulse: float = 7.0
@export_range(0.02, 2.0, 0.01) var fire_interval: float = 0.16
## Room (1), ragdoll bodies (2) and the standing hitbox (16, see
## GoreRagdollBuilder.HITBOX_LAYER). Without 16 a shot passes through the
## standing target and only stops on the wall behind it.
@export_flags_3d_physics var hit_mask: int = 1 | 2 | 16
@export var automatic: bool = false
@export_range(1, 30, 1) var pellets: int = 1
## Deliberately slower than a real muzzle speed so the travel and the drop read
## over the lab's 20 m room. At 170 m/s a round covers the 7 m to the target in
## about 2.5 physics frames and drops about 5 cm at 12 m with the 2x gravity.
@export_range(1.0, 900.0, 1.0) var muzzle_speed: float = 170.0
@export_range(0.0, 60.0, 0.1) var projectile_gravity: float = 19.6
@export_range(0.0, 20.0, 0.01) var spread_degrees: float = 0.6
## Per-shot bloom on top of the base cone, and how fast it recovers. The SMG
## uses this for its climbing burst; the other guns leave it at zero.
@export_range(0.0, 3.0, 0.01) var spread_growth_degrees: float = 0.0
@export_range(0.5, 20.0, 0.1) var spread_recovery: float = 6.0
@export_range(0.001, 0.05, 0.001) var tracer_width: float = 0.006
@export var tracer_enabled: bool = true

@export_group("Feel")
@export_range(0.0, 0.2, 0.001) var recoil_kick: float = 0.055
@export_range(0.0, 15.0, 0.1) var recoil_rotation_degrees: float = 3.2
@export_range(1.0, 40.0, 0.1) var recoil_recovery: float = 13.0
@export_range(0.0, 0.5, 0.01) var recoil_hold_seconds: float = 0.08
@export_range(0.0, 0.08, 0.001) var camera_shake: float = 0.008
## Delayed second recoil beat, used by the pump shotgun. Zero on every other
## weapon, so adding the exports does not change their feel.
@export_range(0.0, 0.2, 0.001) var pump_kick: float = 0.0
@export_range(0.0, 0.6, 0.01) var pump_delay: float = 0.0
@export_range(0.0, 15.0, 0.1) var pump_rotation_degrees: float = 0.0
@export_range(0.01, 0.15, 0.001) var flash_size: float = 0.045
@export var flash_color := Color(1.0, 0.72, 0.26)
@export_range(0.5, 12.0, 0.1) var flash_energy: float = 4.0
@export_range(0.0, 12.0, 0.1) var flash_light_energy: float = 3.5

@export_group("Report")
@export var shot_sound: AudioStream
@export_range(-30.0, 12.0, 0.1) var shot_volume_db: float = 0.0
@export_range(0.5, 1.5, 0.01) var shot_pitch_min: float = 0.95
@export_range(0.5, 1.5, 0.01) var shot_pitch_max: float = 1.05
@export_range(1.0, 80.0, 0.5) var shot_max_distance: float = 45.0
@export_range(0.5, 1.6, 0.01) var thump_pitch: float = 1.0

@export_group("Brass")
@export var eject_shell: bool = true
@export_range(0.005, 0.03, 0.001) var shell_size: float = 0.011
@export_range(0.01, 0.09, 0.001) var shell_length: float = 0.042

@export_group("Grenade")
@export var grenade_scene: PackedScene
@export_range(4.0, 40.0, 0.5) var throw_speed: float = 12.0
@export_range(0.0, 8.0, 0.1) var throw_lift: float = 2.4

const MAX_SHELLS := 24
const SHELL_LIFE := 6.0

var _cooldown: float = 0.0
var _spread_bloom: float = 0.0
var _recoil: float = 0.0
var _hold: float = 0.0
var _pump: float = 0.0
var _shots_fired: int = 0
var _flash_time: float = 0.0
var _rest_position := Vector3.ZERO
var _rest_rotation := Vector3.ZERO
var _muzzle_flash: MeshInstance3D
var _muzzle_light: OmniLight3D
var _audio: AudioStreamPlayer3D
var _thump: AudioStreamPlayer3D
## Shared by every gun: the brass cap is for the room, not for one weapon.
static var _live_shells: Array[RigidBody3D] = []
var _brass_material: StandardMaterial3D


func _ready() -> void:
	if view_model:
		_rest_position = view_model.position
		_rest_rotation = view_model.rotation_degrees
	_brass_material = StandardMaterial3D.new()
	_brass_material.albedo_color = Color(0.82, 0.66, 0.28, 1.0)
	_brass_material.metallic = 0.9
	_brass_material.roughness = 0.28
	_build_audio()
	# A grenade has no muzzle flash; it gets a throw thump and a blast, not a
	# flash glued to a view model that is not shown.
	if grenade_scene == null:
		_build_muzzle_fx()


func _process(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	_spread_bloom = move_toward(_spread_bloom, 0.0, spread_recovery * delta)
	if _hold > 0.0:
		_hold = maxf(0.0, _hold - delta)
	else:
		_recoil = move_toward(_recoil, 0.0, delta * recoil_recovery)
	_pump = move_toward(_pump, 0.0, delta * recoil_recovery)
	if view_model:
		# The pump stroke is a second, delayed kick, not a longer first one: it
		# comes back toward the shoulder while the first recoil is still held.
		view_model.position = (
			_rest_position
			+ Vector3(0.0, 0.012, recoil_kick) * _recoil
			+ Vector3(0.0, -0.006, pump_kick) * _pump
		)
		view_model.rotation_degrees = _rest_rotation + Vector3(
			recoil_rotation_degrees * _recoil + pump_rotation_degrees * _pump, 0.0, 0.0
		)
	if _flash_time > 0.0:
		_flash_time -= delta
		if _flash_time <= 0.0 and _muzzle_light:
			_muzzle_light.light_energy = 0.0
		if _flash_time <= 0.0 and _muzzle_flash:
			_muzzle_flash.visible = false


func can_fire() -> bool:
	return _cooldown <= 0.0 and aim_camera != null


## True when pulling the trigger feeds rounds (the player holds it down and the
## manager calls try_fire every physics frame). Pump and grenade are semi.
func is_automatic() -> bool:
	return automatic and grenade_scene == null


func try_fire() -> bool:
	if not can_fire():
		return false
	_cooldown = fire_interval
	_recoil = 1.0
	_hold = recoil_hold_seconds
	_shots_fired += 1
	var forward := -aim_camera.global_transform.basis.z

	if grenade_scene != null:
		_throw_grenade(forward)
		_play_report()
		_request_camera_shake(camera_shake * 1.6)
		return true

	var parent := effect_parent
	if parent == null:
		parent = get_tree().current_scene
	if parent == null:
		return false

	var aim_origin := aim_camera.global_position
	var origin := aim_origin
	if muzzle != null:
		origin = muzzle.global_position
	# The view model's muzzle sits to the right of and below the eye. Firing
	# straight along the camera axis from there sends every round past the
	# right edge of the crosshair at range; converge the round on the aim point
	# instead so the muzzle is only where the tracer starts, not where it hits.
	var shot_spread := spread_degrees + _spread_bloom
	var aim_point := aim_origin + forward * range_meters
	# Find what the crosshair is actually over, then start the round at the
	# muzzle and send it there. Converging on a point 140 m away would still
	# leave the round a hand's width right of the crosshair at 7 m.
	var space := aim_camera.get_world_3d().direct_space_state
	if space != null:
		var query := PhysicsRayQueryParameters3D.create(aim_origin, aim_point, hit_mask)
		var aim_hit := space.intersect_ray(query)
		if not aim_hit.is_empty():
			aim_point = aim_hit["position"]
	var aim_direction := (aim_point - origin).normalized()
	var fired := 0
	for pellet in pellets:
		var direction := _spread_direction(aim_direction, shot_spread)
		var projectile := GoreProjectile.new()
		projectile.name = "Round"
		projectile.hit_mask = hit_mask
		projectile.damage = damage
		projectile.impulse = impulse
		projectile.max_range = range_meters
		# A spread of pellets tears and shreds; a single round punctures.
		projectile.damage_kind = &"shred" if pellets > 1 else &"pierce"
		parent.add_child(projectile)
		projectile.launch(
			origin,
			direction * muzzle_speed,
			damage,
			impulse,
			hit_mask,
			parent,
			tracer_width if tracer_enabled else 0.0015,
			projectile_gravity
		)
		fired += 1
	if fired <= 0:
		return false
	if spread_growth_degrees > 0.0:
		_spread_bloom = minf(_spread_bloom + spread_growth_degrees, 3.0)

	_show_muzzle_flash()
	_play_report()
	if eject_shell:
		_eject_shell(forward)
	_request_camera_shake(camera_shake)
	_schedule_pump()
	return true


## A pellet's direction inside a cone around the aim. A uniform disc rather
## than a uniform angle, so the pellets cluster like a real pattern instead of
## piling on the rim.
func _spread_direction(forward: Vector3, spread_value: float) -> Vector3:
	var spread := deg_to_rad(spread_value)
	if spread <= 0.0:
		return forward
	var angle := randf() * TAU
	var radius := sqrt(randf()) * spread
	var up := Vector3.UP
	if absf(forward.dot(up)) > 0.98:
		up = Vector3.RIGHT
	var right := forward.cross(up).normalized()
	var local_up := right.cross(forward).normalized()
	return (forward + right * cos(angle) * radius + local_up * sin(angle) * radius).normalized()


func has_thump() -> bool:
	return _thump != null


func shots_fired() -> int:
	return _shots_fired


func is_report_playing() -> bool:
	return _audio != null and _audio.playing


func is_thump_playing() -> bool:
	return _thump != null and _thump.playing


func get_spread_bloom() -> float:
	return _spread_bloom


## The shotgun's pump stroke arrives after the shot has already thrown the
## view model back. A timer rather than a second decay phase keeps the two
## beats independent, and the scene's pump_* exports are zero everywhere else.
func _schedule_pump() -> void:
	if pump_kick <= 0.0 and pump_rotation_degrees <= 0.0:
		return
	if not is_inside_tree():
		return
	var timer := get_tree().create_timer(maxf(pump_delay, 0.0))
	# The timer outlives a gun that is swapped mid-stroke; the signal drops the
	# connection when this node is freed, so no guard is needed here.
	timer.timeout.connect(_kick_pump)


func _kick_pump() -> void:
	_pump = 1.0


func _request_camera_shake(strength: float) -> void:
	if strength <= 0.0:
		return
	var arsenal := get_parent() as GoreArsenal
	if arsenal != null:
		arsenal.add_camera_shake(strength)


func _throw_grenade(forward: Vector3) -> void:
	if effect_parent == null:
		return
	var grenade := grenade_scene.instantiate() as GoreGrenade
	if grenade == null:
		push_warning("GoreGun grenade scene is not a GoreGrenade")
		return
	effect_parent.add_child(grenade)
	grenade.global_position = (
		aim_camera.global_position + forward * 0.45 + Vector3.DOWN * 0.14
	)
	grenade.reset_physics_interpolation()
	# A little hand jitter, not a random throw: the grenade has to land in the
	# room, and the harness seeds the global stream so the claim is repeatable.
	grenade.begin(
		forward * throw_speed
		+ Vector3.UP * throw_lift
		+ Vector3(randf_range(-0.2, 0.2), 0.0, randf_range(-0.2, 0.2)),
		Vector3(
			randf_range(-2.0, 2.0),
			randf_range(-2.0, 2.0),
			randf_range(-2.0, 2.0)
		)
	)


func _build_audio() -> void:
	if shot_sound != null:
		_audio = AudioStreamPlayer3D.new()
		_audio.name = "Report"
		_audio.stream = shot_sound
		_audio.volume_db = shot_volume_db
		_audio.max_distance = shot_max_distance
		_audio.unit_size = 7.0
		# The rifle report is longer than its cadence. Polyphony lets the tails
		# overlap instead of every shot chopping the previous one to a click.
		_audio.max_polyphony = 4
		# The report comes from the gun in the player's hands; attenuation and
		# distance still make it a room sound rather than a UI beep.
		add_child(_audio)
	# Built even without a shot clip, so the grenade's throw gets its low whump.
	_build_thump()


## A synthesised 180 ms low thump under the recording gives the shot weight the
## small CC0 clip alone does not carry. It is generated once per gun (no new
## asset), short enough not to smear the automatic cadence.
func _build_thump() -> void:
	var rate := 44100
	var frames := int(rate * 0.18)
	var data := PackedByteArray()
	data.resize(frames * 2)
	for index in frames:
		var t := float(index) / float(rate)
		var envelope := exp(-t * 22.0)
		var sample := sin(TAU * 54.0 * t) * 0.52 + sin(TAU * 108.0 * t) * 0.18
		sample *= envelope
		data.encode_s16(index * 2, int(clampf(sample, -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.stereo = false
	stream.data = data
	_thump = AudioStreamPlayer3D.new()
	_thump.name = "Thump"
	_thump.stream = stream
	_thump.volume_db = -4.0
	_thump.max_polyphony = 3
	_thump.max_distance = shot_max_distance
	_thump.unit_size = 9.0
	add_child(_thump)


func _play_report() -> void:
	if _audio != null:
		_audio.pitch_scale = randf_range(shot_pitch_min, shot_pitch_max)
		_audio.play()
	if _thump != null:
		# A grenade has no shot_sound but still gets the low throw thump.
		_thump.pitch_scale = thump_pitch * randf_range(0.94, 1.04)
		_thump.play()


func _eject_shell(forward: Vector3) -> void:
	if effect_parent == null or muzzle == null:
		return
	var shell := RigidBody3D.new()
	shell.name = "Brass"
	shell.mass = 0.01
	shell.gravity_scale = 1.0
	shell.collision_layer = 4
	shell.collision_mask = 1
	shell.add_to_group(&"gore_shell")
	var shape := BoxShape3D.new()
	shape.size = Vector3(shell_size, shell_size, shell_length)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	shell.add_child(collider)
	var mesh := CylinderMesh.new()
	mesh.top_radius = shell_size * 0.42
	mesh.bottom_radius = shell_size * 0.5
	mesh.height = shell_length
	mesh.radial_segments = 6
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = _brass_material
	instance.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	shell.add_child(instance)
	effect_parent.add_child(shell)
	var right := forward.cross(Vector3.UP).normalized()
	shell.global_position = muzzle.global_position + right * 0.05 + Vector3.DOWN * 0.03
	shell.reset_physics_interpolation()
	shell.linear_velocity = (
		right * randf_range(1.3, 2.6)
		+ Vector3.UP * randf_range(1.1, 2.2)
		+ forward * 0.35
	)
	shell.angular_velocity = Vector3(
		randf_range(-14.0, 14.0),
		randf_range(-14.0, 14.0),
		randf_range(-14.0, 14.0)
	)
	# Prune brass freed by its own lifetime/reset, then cap the whole room.
	for index in range(_live_shells.size() - 1, -1, -1):
		if not is_instance_valid(_live_shells[index]):
			_live_shells.remove_at(index)
	_live_shells.append(shell)
	while _live_shells.size() > MAX_SHELLS:
		var oldest: RigidBody3D = _live_shells.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()
	# A timer parented to the shell dies with it. A SceneTreeTimer holding a
	# captured shell would outlive a reset that frees the brass and then call
	# into a freed object.
	var life := Timer.new()
	life.one_shot = true
	life.wait_time = SHELL_LIFE
	life.timeout.connect(shell.queue_free)
	shell.add_child(life)
	life.start()


func _build_muzzle_fx() -> void:
	if muzzle == null:
		return
	var sphere := SphereMesh.new()
	sphere.radius = flash_size
	sphere.height = flash_size * 2.0
	sphere.radial_segments = 6
	sphere.rings = 3
	var flash_material := StandardMaterial3D.new()
	flash_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_material.albedo_color = flash_color
	flash_material.emission_enabled = true
	flash_material.emission = flash_color
	flash_material.emission_energy_multiplier = flash_energy

	_muzzle_flash = MeshInstance3D.new()
	_muzzle_flash.name = "MuzzleFlash"
	_muzzle_flash.mesh = sphere
	_muzzle_flash.material_override = flash_material
	_muzzle_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_muzzle_flash.visible = false
	muzzle.add_child(_muzzle_flash)

	_muzzle_light = OmniLight3D.new()
	_muzzle_light.name = "MuzzleLight"
	_muzzle_light.light_color = flash_color
	_muzzle_light.light_energy = 0.0
	_muzzle_light.omni_range = 3.0
	_muzzle_light.shadow_enabled = false
	muzzle.add_child(_muzzle_light)


func _show_muzzle_flash() -> void:
	_flash_time = 0.045
	if _muzzle_flash:
		_muzzle_flash.visible = true
		# Golden-angle variation keeps the flash from looking stamped without an
		# engine-global RNG draw that would leak into a seeded capture.
		_muzzle_flash.rotation.z = fmod(float(_shots_fired) * 2.399963, TAU)
		var size := 1.0 + randf_range(-0.18, 0.26)
		_muzzle_flash.scale = Vector3(size, size, size)
	if _muzzle_light:
		_muzzle_light.light_energy = flash_light_energy
