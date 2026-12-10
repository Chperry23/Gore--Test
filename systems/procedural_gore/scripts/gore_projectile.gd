class_name GoreProjectile
extends Node3D

## One round in flight from a GoreGun. It is not a hit-scan: the round is a
## node that integrates its own velocity and gravity, sweeps a ray from last
## frame's position to this frame's position, and only resolves the gore when
## that swept ray arrives. A shot at the target therefore lands after its travel
## time, not on the trigger frame; a fast round is split into short segments so
## it cannot tunnel through a thin hitbox (or a wall) between frames.
##
## The gore call is unchanged: it is still `GoreDummy.apply_shot(...)`, so
## severing, the ragdoll push, blood and wounds behave exactly as before.

## Longest accepted gap between two swept queries, in metres. A 170 m/s round
## covers 2.83 m per 60 Hz step; 1.25 m bounds the number of queries per frame
## while keeping every query short enough for a 3.5 cm sliver.
const MAX_SEGMENT := 1.25

var velocity := Vector3.ZERO
var gravity := Vector3.ZERO
var damage := 0.0
var impulse := 0.0
var max_range := 140.0
var hit_mask := 1 | 2 | 16
## Wound kind handed to a visceral target: a key of VisceralCharacter.WOUND_KINDS.
var damage_kind: StringName = &"pierce"
## False for a melee strike: it resolves like a round but draws no streak.
var show_tracer := true

var _direction := Vector3.FORWARD
var _launch_origin := Vector3.ZERO
var _traveled := 0.0
var _finished := false
var _impact_parent: Node3D
var _impact_strength := 1.0
var _tracer_width := 0.006
var _tracer: MeshInstance3D
static var _shared_tracer_mesh: BoxMesh
static var _shared_tracer_material: StandardMaterial3D
## Long enough for a 60 Hz frame to draw it and for the eye to catch: a 55 ms
## fade is three frames, and a 7 m hit at 170 m/s arrives in 0.041 s.
var _tracer_life := 0.12
var _tracer_age := 0.0


func _ready() -> void:
	add_to_group(&"gore_projectile")


## Called once by the gun after the node is inside the tree. `from` is the
## world-space muzzle, `shot_velocity` already includes the muzzle speed and the
## spread, and `gravity_strength` is the profile's deliberate exaggeration.
func launch(
	from: Vector3,
	shot_velocity: Vector3,
	shot_damage: float,
	shot_impulse: float,
	mask: int,
	parent: Node3D,
	width: float,
	gravity_strength: float
) -> void:
	velocity = shot_velocity
	damage = shot_damage
	impulse = shot_impulse
	hit_mask = mask
	_impact_parent = parent
	_tracer_width = maxf(width, 0.0015)
	gravity = Vector3.DOWN * gravity_strength
	if velocity.length_squared() > 0.000001:
		_direction = velocity.normalized()
	global_position = from
	_launch_origin = from
	# A round is placed and redrawn every physics tick. Interpolated, its first
	# frame was drawn part way from where the node was created (the effects
	# parent's origin) toward the muzzle, so the streak started in mid-air.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_build_tracer()


func _physics_process(delta: float) -> void:
	if _finished:
		return
	var previous := global_position
	var start_velocity := velocity
	velocity += gravity * delta
	var step := (start_velocity + velocity) * 0.5 * delta
	var step_length := step.length()
	if step_length <= 0.000001:
		_age_tracer(delta)
		return
	var segments := maxi(1, int(ceil(step_length / MAX_SEGMENT)))
	var segment := step / float(segments)
	for i in segments:
		var from := global_position
		var to := from + segment
		# Include detached layer-4 gibs and elbow/knee chain halves so rounds
		# visibly splatter, break, and kick severed limbs and chunks on the floor.
		var query := PhysicsRayQueryParameters3D.create(
			from, to, hit_mask | GoreGib.CHAIN_LAYER | 4
		)
		query.collide_with_areas = false
		query.collide_with_bodies = true
		var result := get_world_3d().direct_space_state.intersect_ray(query)
		if not result.is_empty():
			global_position = result["position"]
			# The run to the impact is the last streak: without this update the
			# visible line stopped a frame before the hit and the target had no
			# tracer on it, only the round that had already arrived.
			_update_tracer(_launch_origin, global_position)
			_resolve(result)
			_finish()
			return
		global_position = to
		_traveled += segment.length()
		if _traveled >= max_range:
			_finish()
			return
	_update_tracer(_launch_origin, global_position)
	_age_tracer(delta)


func _update_tracer(from: Vector3, to: Vector3) -> void:
	if _tracer == null:
		return
	var displacement := to - from
	var full_length := displacement.length()
	if full_length <= 0.0001:
		return
	var direction := displacement / full_length
	# Leave the barrel the player is holding. A few centimetres of clearance
	# keeps the streak off the camera near-plane without starting it in mid-air.
	var start_dist := 0.06
	if full_length <= start_dist + 0.04:
		_tracer.visible = false
		return
	var start := from + direction * start_dist
	var length := full_length - start_dist
	# A unit box whose local -Z is the shot direction. The scale is applied in
	# the box's own axes (right-multiplied), so the length runs along the shot
	# and the width stays the thickness whatever way the player faces.
	var up_ref := Vector3.UP if absf(direction.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	var basis := Basis.looking_at(direction, up_ref) * Basis.from_scale(
		Vector3(_tracer_width, _tracer_width, length)
	)
	_tracer.global_transform = Transform3D(basis, (start + to) * 0.5)
	_tracer.visible = true
	# Any frame with movement keeps the streak alive. Without this reset the
	# 55 ms fade hides the tracer after the first few metres of a long flight.
	_tracer_age = 0.0


func _age_tracer(delta: float) -> void:
	if _tracer == null:
		return
	_tracer_age += delta
	if _tracer_age < _tracer_life:
		return
	_tracer.visible = false


## Shotgun pellets still bunched within `TUNNEL_RANGE` of the muzzle punch
## through (`tunnel`); further out they shred.
const TUNNEL_RANGE := 2.6


func _arrival_kind() -> StringName:
	if damage_kind == &"shred" and _traveled < TUNNEL_RANGE:
		return &"tunnel"
	return damage_kind


## The one tracer material every round shares; a lab shader warm-up draws it too.
static func shared_tracer_material() -> StandardMaterial3D:
	if _shared_tracer_material == null:
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color(1.0, 0.82, 0.45, 0.42)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_shared_tracer_material = material
	return _shared_tracer_material


func _build_tracer() -> void:
	if not show_tracer:
		return
	if _shared_tracer_mesh == null:
		_shared_tracer_mesh = BoxMesh.new()
		_shared_tracer_mesh.size = Vector3.ONE
	var tracer := MeshInstance3D.new()
	tracer.name = "Tracer"
	tracer.mesh = _shared_tracer_mesh
	tracer.material_override = shared_tracer_material()
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tracer.visible = false
	add_child(tracer)
	_tracer = tracer


## The same hit resolution the stock rifle used, now in the round that arrives.
## A gore hit still enters GoreDummy.apply_shot; a world hit gets a dust/spark
## puff (the little impact a bullet leaves on a wall or the floor).
func _resolve(result: Dictionary) -> void:
	var collider: Object = result["collider"]
	if collider is Object and collider.has_method("ring"):
		collider.call("ring")
	var hit_position: Vector3 = result["position"]
	var hit_normal: Vector3 = result["normal"]
	var world_surface := true
	var region := &"torso"
	var bone := &""
	var dummy: GoreDummy = null

	if collider is Object and collider.has_method("receive_visceral_hit"):
		collider.call(
			"receive_visceral_hit", hit_position, hit_normal, _direction, damage, impulse, _arrival_kind()
		)
		return

	if collider is GoreHitbox:
		var hitbox := collider as GoreHitbox
		dummy = hitbox.gore_owner
		region = hitbox.get_region_for_shape(result["shape"])
		bone = hitbox.get_bone_for_shape(result["shape"])
		world_surface = false
	elif collider is GoreGib:
		var gib := collider as GoreGib
		if gib.chain_body and gib.chain_hinge != null and is_instance_valid(gib.chain_hinge):
			gib.break_hinge(hit_position, hit_normal, _direction, damage)
		elif gib.gore_owner != null and is_instance_valid(gib.gore_owner):
			var kind := String(gib.get_meta("debris_kind", "chunk"))
			if kind == "limb":
				gib.gore_owner.break_gib(gib, hit_position, hit_normal, _direction, damage)
			else:
				if gib.gore_owner.blood != null:
					gib.gore_owner.blood.spawn_directional_puff(
						hit_position, hit_normal, _direction, maxf(damage, 10.0)
					)
				gib.sleeping = false
				gib.apply_impulse(
					_direction * clampf(impulse * 0.22, 0.35, 2.0),
					hit_position - gib.global_position
				)
		return
	elif collider is GoreBone:
		var physical_bone := collider as GoreBone
		dummy = physical_bone.gore_owner
		bone = StringName(physical_bone.bone_name)
		if dummy:
			region = dummy.region_for_bone(bone)
		world_surface = false
	elif collider is CollisionObject3D:
		world_surface = true

	if world_surface:
		if _impact_parent != null and is_instance_valid(_impact_parent):
			GoreImpactFx.spawn(
				_impact_parent, hit_position, hit_normal, _direction, _impact_strength
			)
		return
	if dummy == null or not is_instance_valid(dummy):
		return
	dummy.apply_shot(
		hit_position, hit_normal, _direction, damage, impulse, region, bone, world_surface
	)


func _finish() -> void:
	if _finished:
		return
	_finished = true
	# A hit used to hide the streak on the same frame it landed, so a round
	# that reaches the target (7 m at 170 m/s = 0.04 s) never showed a tracer
	# at all. Stop integrating, let the streak that just connected fade out
	# over its own 55 ms, then free the round.
	if _tracer != null:
		set_physics_process(false)
		var timer := get_tree().create_timer(_tracer_life + 0.015)
		timer.timeout.connect(queue_free)
		return
	queue_free()


func _process(delta: float) -> void:
	if _finished:
		_age_tracer(delta)
