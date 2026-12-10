class_name GoreMelee
extends GoreGun

## A hand weapon in the arsenal. A swing winds up, then strikes the first body
## in an arc in front of the eye within `reach`; the strike resolves through a
## tracer-free GoreProjectile, so a guard, a ragdoll part, a gib or a wall takes
## it through exactly the same hit path as a round. The wound kind is
## `damage_kind` (a key of VisceralCharacter.WOUND_KINDS): a blade slashes long
## and deep, a blunt weapon dents and bruises.

@export_group("Melee")
@export var damage_kind: StringName = &"blade"
## Metres from the eye a strike can land.
@export_range(0.5, 4.0, 0.05) var reach: float = 1.9
## Seconds from the click to the strike landing.
@export_range(0.0, 0.5, 0.01) var wind_up: float = 0.11
## Seconds the whole swing takes on the view model.
@export_range(0.1, 1.5, 0.01) var swing_seconds: float = 0.42
## Half-width of the swept arc in degrees, right to left across the crosshair.
@export_range(0.0, 60.0, 1.0) var arc_degrees: float = 28.0
## True swings top to bottom through the crosshair (a club or hammer); false
## cuts right to left (a blade).
@export var overhead: bool = false

const ARC_RAYS := 9

var _swing_age := -1.0
var _strike_pending := false
var _strikes := 0


func try_fire() -> bool:
	if not can_fire():
		return false
	_cooldown = fire_interval
	_shots_fired += 1
	_swing_age = 0.0
	_strike_pending = true
	_play_report()
	return true


func _process(delta: float) -> void:
	super._process(delta)
	if _swing_age < 0.0:
		return
	_swing_age += delta
	if _strike_pending and _swing_age >= wind_up:
		_strike_pending = false
		_strike()
	var t := clampf(_swing_age / swing_seconds, 0.0, 1.0)
	if view_model and overhead:
		# Lifted high over the shoulder, a heavy drop through the crosshair, then
		# a slow recovery: the drop takes the stretch from the wind-up to 40%.
		var lift := smoothstep(0.0, 0.16, t) * (1.0 - smoothstep(0.16, 0.30, t))
		var drop := smoothstep(0.16, 0.38, t)
		var rest := smoothstep(0.5, 1.0, t)
		var hold := 1.0 - rest
		view_model.rotation_degrees += Vector3(
			55.0 * lift - 58.0 * drop * hold,
			-10.0 * drop * hold,
			8.0 * lift
		)
		view_model.position += Vector3(-0.14 * drop, 0.10 * lift - 0.02 * drop, -0.12 * drop) * hold
	elif view_model:
		# Raised back to the right, a fast cut across to the left, then a slow
		# return: the cut takes the first third of the swing.
		var cut := smoothstep(0.08, 0.34, t)
		var back := smoothstep(0.45, 1.0, t)
		var raise := (1.0 - smoothstep(0.0, 0.12, t)) * smoothstep(0.0, 0.04, t)
		view_model.rotation_degrees += Vector3(
			-25.0 * raise + 18.0 * cut * (1.0 - back),
			55.0 * cut * (1.0 - back),
			-70.0 * cut * (1.0 - back) + 20.0 * raise
		)
		view_model.position += Vector3(-0.22 * cut, -0.05 * cut, -0.10 * cut) * (1.0 - back)
	if t >= 1.0:
		_swing_age = -1.0


func strikes_landed() -> int:
	return _strikes


## Sweeps the arc right to left and sends the strike at the first hit nearest
## the crosshair, so a swing that grazes a limb at the edge still lands.
func _strike() -> void:
	if aim_camera == null or not is_inside_tree():
		return
	var space := aim_camera.get_world_3d().direct_space_state
	var eye := aim_camera.global_position
	var basis := aim_camera.global_transform.basis
	var forward := -basis.z
	var best: Dictionary = {}
	var best_off := INF
	for i in ARC_RAYS:
		var u := (float(i) / float(ARC_RAYS - 1)) * 2.0 - 1.0
		var direction := forward.rotated(basis.y, deg_to_rad(arc_degrees) * u).rotated(
			basis.x, deg_to_rad(6.0) * u
		)
		if overhead:
			direction = forward.rotated(basis.x, deg_to_rad(arc_degrees) * -u).rotated(
				basis.y, deg_to_rad(4.0) * u
			)
		var query := PhysicsRayQueryParameters3D.create(
			eye, eye + direction * reach, hit_mask | GoreGib.CHAIN_LAYER | 4
		)
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		if absf(u) < best_off:
			best_off = absf(u)
			best = hit
	if best.is_empty():
		return
	var parent := effect_parent if effect_parent != null else get_tree().current_scene
	if parent == null:
		return
	var target: Vector3 = best["position"]
	var direction := (target - eye).normalized()
	var projectile := GoreProjectile.new()
	projectile.name = "Strike"
	projectile.damage_kind = damage_kind
	projectile.show_tracer = false
	projectile.max_range = eye.distance_to(target) + 0.25
	parent.add_child(projectile)
	projectile.launch(eye, direction * muzzle_speed, damage, impulse, hit_mask, parent, 0.0, 0.0)
	_strikes += 1
	_recoil = 0.6
	_hold = recoil_hold_seconds
	_request_camera_shake(camera_shake)
