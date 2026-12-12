class_name Grenade
extends Node3D
## Thrown grenade. A short physics arc with a fuse, then a radius blast.
##
## It is deliberately not a [RigidBody3D]: the arc uses the same raycast-and-
## bounce step as [ShotgunCasing], so it settles on the kit geometry without
## needing a collision shape of its own, and the blast reads the enemy collision
## layer (4) and calls the same `take_damage` entry point a bullet uses.
## Damage falls off linearly to a quarter at the rim.

const PROP_SCENE := preload("res://scenes/props/grenade_prop.tscn")
const GRAVITY := 9.8
const BOUNCE := 0.3
const FRICTION := 0.62
const REST_SPEED := 0.6
const BLAST_MAX_ENEMIES := 16

var velocity := Vector3.ZERO
var spin := Vector3.ZERO
var fuse := 2.4
var radius := 4.5
var damage := 120.0
var thrown_by: Node3D
## A rocket detonates on the first solid hit instead of waiting for the fuse.
var impact := false
## Optional visual override (the launcher uses the pack's rocket mesh).
var prop_scene: PackedScene

var _exploded := false
var _resting := false


func _ready() -> void:
	add_to_group(&"thrown_grenades")
	var scene := prop_scene if prop_scene != null else PROP_SCENE
	var prop := scene.instantiate()
	add_child(prop)
	GIContract.disable_dynamic(self)
	# Pin pull: the dry-fire click is the closest existing mechanical cue.
	Sfx.play("ui_click", -12.0, 0.8)


func _physics_process(delta: float) -> void:
	if _exploded:
		return
	fuse -= delta
	if fuse <= 0.0:
		explode()
		return
	if _resting:
		return

	velocity.y -= GRAVITY * delta
	var from := global_position
	var to := from + velocity * delta
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	if thrown_by is CollisionObject3D:
		query.exclude = [(thrown_by as CollisionObject3D).get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		global_position = to
	else:
		global_position = hit["position"]
		if impact:
			explode()
			return
		velocity = velocity.bounce(hit["normal"]) * BOUNCE * FRICTION
		spin *= 0.6
		Sfx.play_at("hit_stone", global_position, -14.0, 1.4)
		if velocity.length() < REST_SPEED:
			_resting = true

	if impact and velocity.length_squared() > 0.01:
		# A rocket points where it travels. The grenade keeps tumbling instead.
		look_at(global_position + velocity, Vector3.UP)
	if spin != Vector3.ZERO:
		rotate_x(spin.x * delta)
		rotate_y(spin.y * delta)
		rotate_z(spin.z * delta)


## Radius damage through [method Enemy.take_damage], then a short emissive blast
## owned by the grenade's parent (the room) so it outlives this node.
func explode() -> void:
	if _exploded:
		return
	_exploded = true
	set_physics_process(false)

	var space := get_world_3d().direct_space_state
	if space != null:
		var sphere := SphereShape3D.new()
		sphere.radius = radius
		var params := PhysicsShapeQueryParameters3D.new()
		params.shape = sphere
		params.transform = Transform3D(Basis.IDENTITY, global_position)
		params.collision_mask = 4
		params.collide_with_bodies = true
		params.collide_with_areas = false
		if thrown_by is CollisionObject3D:
			params.exclude = [(thrown_by as CollisionObject3D).get_rid()]
		for hit in space.intersect_shape(params, BLAST_MAX_ENEMIES):
			var body = hit.get("collider")
			if body == null or not body.has_method("take_damage"):
				continue
			var point: Vector3 = (body as Node3D).global_position if body is Node3D else global_position
			var distance := global_position.distance_to(point)
			var falloff := clampf(1.0 - distance / radius, 0.25, 1.0)
			var direction := point - global_position
			if direction.length_squared() < 0.0001:
				direction = Vector3.UP
			if body is Enemy:
				(body as Enemy).next_hit_kind = &"blast"
			body.take_damage(damage * falloff, point, direction.normalized())

	_spawn_blast()
	Sfx.play_at("shot_heavy", global_position, -1.0, 0.55)
	queue_free()


func _spawn_blast() -> void:
	var parent := get_parent()
	if parent == null:
		return
	var blast := MeshInstance3D.new()
	blast.name = "GrenadeBlast"
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 24
	sphere.rings = 12
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1.0, 0.62, 0.22, 0.85)
	material.emission_enabled = true
	material.emission = Color(1.0, 0.5, 0.15)
	material.emission_energy_multiplier = 5.0
	blast.mesh = sphere
	blast.material_override = material
	parent.add_child(blast)
	GIContract.disable_dynamic(blast)
	blast.global_position = global_position

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.65, 0.3)
	light.light_energy = 9.0
	light.omni_range = radius * 2.0
	parent.add_child(light)
	GIContract.configure_transient_light(light)
	light.global_position = global_position

	# A blast leaves a mark and throws embers; both are capped by the room's
	# decal pool and free themselves, so repeated grenades cannot pile up. The
	# scorch is projected onto the floor under the blast instead of using the
	# fuse point, because a mid-air detonation must not leave a mark floating.
	var pool := get_tree().get_first_node_in_group(&"decal_pool")
	if pool is DecalPool:
		var query := PhysicsRayQueryParameters3D.create(
			global_position + Vector3.UP * 0.5,
			global_position + Vector3.DOWN * 5.0, 1)
		var floor_hit := get_world_3d().direct_space_state.intersect_ray(query)
		if not floor_hit.is_empty() and Vector3(floor_hit["normal"]).y > 0.5:
			(pool as DecalPool).add_ground("scorch", floor_hit["position"], radius * 0.9)
	ImpactFx.blast(parent as Node3D, global_position, radius)

	var duration := 0.42
	var tween := blast.create_tween()
	tween.set_parallel(true)
	tween.tween_property(blast, "scale", Vector3.ONE * radius * 0.6, duration)
	tween.tween_property(material, "albedo_color", Color(1.0, 0.3, 0.05, 0.0), duration)
	tween.tween_property(light, "light_energy", 0.0, duration)
	tween.chain().tween_callback(blast.queue_free)
	tween.chain().tween_callback(light.queue_free)
