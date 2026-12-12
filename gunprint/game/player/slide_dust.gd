class_name SlideDust
extends GPUParticles3D
## The dust a slide throws off the floor.
##
## Built in code rather than authored into player.tscn so the particle tuning
## lives next to its reasoning. It reuses the room's vendored dust sprite and the
## same unshaded billboard material as the ambient motes, which is what keeps it
## part of the game's look instead of a second art language.
##
## It fades fast on purpose: a 0.35 s life with the alpha gone by half of it
## reads as a puff the boots kicked up, not a fog bank the player drags around.
##
## Playtest read it as too few, too big and too far ahead: a handful of large
## cards floating past the viewmodel. It is now a denser spray of small grains
## emitted close to the boots, so the plume reads as gravel underfoot rather
## than scenery drifting through the camera.

const AMOUNT := 190
const LIFETIME := 0.35
## The dust sprite is a wispy, mostly-transparent scan (mean alpha 0.08), so the
## tint has to carry the body: 0.14 was invisible against the floor, 0.7 reads.
## Alpha still reaches zero by half the life.
const TINT := Color(0.78, 0.72, 0.62, 0.85)
## Density follows speed through `amount_ratio`. Changing `amount` restarts the
## whole system (documented Godot behaviour), so the count stays fixed and only
## the ratio moves.
const SLOW_SPEED := 5.0
const FAST_SPEED := 14.0


static func spawn() -> SlideDust:
	var dust := SlideDust.new()
	dust.name = "SlideDust"
	dust.amount = AMOUNT
	dust.lifetime = LIFETIME
	dust.local_coords = false
	dust.fixed_fps = 30
	dust.interpolate = true
	dust.emitting = false
	dust.amount_ratio = 0.0
	# World-space particles outlive the emitter's position, and a culled emitter
	# would pop the trail out of existence mid-slide.
	dust.visibility_aabb = AABB(Vector3(-12.0, -2.0, -12.0), Vector3(24.0, 8.0, 24.0))
	dust.process_material = _make_process()
	dust.draw_pass_1 = FxAssets.sprite_quad(0.30, FxAssets.DUST_02, TINT)
	GIContract.disable_dynamic(dust)
	return dust


static func _make_process() -> ParticleProcessMaterial:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(0.45, 0.16, 0.28)
	process.direction = Vector3(0.0, 0.25, 1.0)
	process.spread = 22.0
	process.initial_velocity_min = 0.9
	process.initial_velocity_max = 1.9
	process.gravity = Vector3(0.0, -1.0, 0.0)
	process.damping_min = 1.6
	process.damping_max = 2.4
	process.scale_min = 0.24
	process.scale_max = 0.55
	process.lifetime_randomness = 0.35
	process.color = TINT
	process.color_ramp = _ramp()
	process.scale_curve = _scale_curve()
	return process


## Full alpha for the first frames, gone by half of the life. The tail is dead
## weight: dust that lingers stops reading as a kick-up and starts reading as fog.
static func _ramp() -> GradientTexture1D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.08, 0.32, 0.5, 1.0])
	gradient.colors = PackedColorArray([
		Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.55),
		Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.0),
	])
	var texture := GradientTexture1D.new()
	texture.gradient = gradient
	return texture


static func _scale_curve() -> CurveTexture:
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.45))
	curve.add_point(Vector2(0.35, 0.85))
	curve.add_point(Vector2(1.0, 1.0))
	var texture := CurveTexture.new()
	texture.curve = curve
	return texture


## Called every physics frame while sliding. `speed` is horizontal m/s.
func update_speed(speed: float, sliding: bool) -> void:
	if not sliding:
		emitting = false
		amount_ratio = 0.0
		return
	emitting = true
	var t := clampf((speed - SLOW_SPEED) / (FAST_SPEED - SLOW_SPEED), 0.0, 1.0)
	amount_ratio = 0.25 + 0.75 * t


## The emitter sits at the floor contact, aimed back along travel. Aiming matters:
## a vertical fountain reads as steam, a backward spray reads as friction.
func aim_at(floor_point: Vector3, travel: Vector3) -> void:
	global_position = floor_point
	var flat := Vector3(travel.x, 0.0, travel.z)
	if flat.length_squared() > 0.01:
		var backward := -flat.normalized()
		var process := process_material as ParticleProcessMaterial
		if process != null:
			process.direction = (backward + Vector3(0.0, 0.7, 0.0)).normalized()
