class_name Projectile
extends Area3D
## A fast, swept projectile (B-05 default: 60-90 m/s with a tracer).
##
## Movement is a raycast from the previous position to the next, so a 70 m/s
## bullet at 60 Hz cannot tunnel through a 2 m wall or a thin enemy hitbox.

const DAMAGE_NUMBER_SCENE := preload("res://scenes/vfx/damage_number.tscn")
## Enemy rounds are read at range, so they keep the old broad tracer silhouette
## even though the player round in projectile.tscn is now slim.
const ENEMY_TRACER_SCALE := Vector3(4.0, 1.85, 4.0)
const ENEMY_GLOW_ENERGY := 0.6
const ENEMY_GLOW_RANGE := 2.2
## Authored player Glow values in projectile.tscn. Pooled rounds can come back
## from an enemy shot, so the player branch must restore these explicitly.
const PLAYER_GLOW_ENERGY := 0.35
const PLAYER_GLOW_RANGE := 1.2
const LIFETIME := 3.0

var velocity := Vector3.ZERO
var damage := 10.0
var life := 3.0
var from_player := true
var tint := Color(1.0, 0.86, 0.55)
## J-09/J-11/J-13, set by Weapon for player shots and left off for enemy shots.
var falloff_start := 0.0
var falloff_end := 0.0
var falloff_min := 1.0
var penetration := 0.0
var burn_dps := 0.0
var burn_seconds := 0.0
var stagger_force := 0.0
var _origin := Vector3.ZERO
@export_range(0.0, 1.0, 0.01) var minimum_damage_fraction := 0.1

@onready var _visual: Node3D = $Tracer
@onready var _light: OmniLight3D = $Glow
var _mesh: MeshInstance3D
var _hit_sound := "hit_flesh"
var _pooled := false
static var _tracer_materials := {}


func setup(direction: Vector3, speed: float, damage_in: float, player_shot: bool,
		falloff_start_in := 0.0, falloff_end_in := 0.0, falloff_min_in := 1.0,
		penetration_in := 0.0, burn_dps_in := 0.0, burn_seconds_in := 0.0,
		stagger_force_in := 0.0) -> void:
	velocity = direction.normalized() * speed
	damage = damage_in
	from_player = player_shot
	falloff_start = falloff_start_in
	falloff_end = falloff_end_in
	falloff_min = falloff_min_in
	penetration = penetration_in
	burn_dps = burn_dps_in
	burn_seconds = burn_seconds_in
	stagger_force = stagger_force_in
	life = LIFETIME
	_hit_sound = "hit_flesh"
	_origin = global_position
	visible = true
	set_physics_process(true)
	if from_player:
		set_meta(&"player_projectile", true)
	elif has_meta(&"player_projectile"):
		remove_meta(&"player_projectile")
	look_at(global_position + velocity.normalized(), Vector3.UP)
	_tint_visuals()


func damage_at_distance(distance: float) -> float:
	if falloff_end <= falloff_start or falloff_end <= 0.0:
		return damage
	var t := clampf((distance - falloff_start) / (falloff_end - falloff_start), 0.0, 1.0)
	return damage * lerpf(1.0, falloff_min, t)


func _ready() -> void:
	collision_layer = 0
	collision_mask = 0
	monitoring = false
	# A tracer is moving geometry. It receives SDFGI but cannot contribute to a
	# probe volume, and its glow is a transient light, not a room fixture.
	GIContract.disable_dynamic(self)
	GIContract.configure_transient_light(_light)


## The player tracer and its light are authored in projectile.tscn. Enemy shots
## swap in the larger readable profile; colour is per-shot for both.
func _tint_visuals() -> void:
	# The tracer is now a real bullet model (a small imported GLB) rather than a
	# single authored capsule. Tint its first mesh so the player/enemy colour
	# contract survives the swap, and keep the glow as the long-range read.
	_mesh = _find_mesh(_visual)
	if _mesh != null and _mesh.mesh != null and _mesh.mesh.get_surface_count() > 0:
		var source := _mesh.mesh.surface_get_material(0) as StandardMaterial3D
		var key := "%d:%s" % [source.get_instance_id() if source != null else 0, tint.to_html(false)]
		var material: StandardMaterial3D = _tracer_materials.get(key)
		if material == null:
			if source != null:
				material = source.duplicate() as StandardMaterial3D
			else:
				material = StandardMaterial3D.new()
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			material.albedo_color = tint
			material.emission_enabled = true
			material.emission = tint
			material.emission_energy_multiplier = 2.2
			_tracer_materials[key] = material
		_mesh.material_override = material
	_light.light_color = tint
	if from_player:
		_visual.scale = Vector3.ONE
		_light.light_energy = PLAYER_GLOW_ENERGY
		_light.omni_range = PLAYER_GLOW_RANGE
	else:
		_visual.scale = ENEMY_TRACER_SCALE
		_light.light_energy = ENEMY_GLOW_ENERGY
		_light.omni_range = ENEMY_GLOW_RANGE


func _find_mesh(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return node as MeshInstance3D
	for child in node.get_children():
		var found := _find_mesh(child)
		if found != null:
			return found
	return null


func _physics_process(delta: float) -> void:
	var from := global_position
	var to := from + velocity * delta
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, to, _mask())
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		global_position = to
	else:
		global_position = hit["position"]
		_impact(hit)
		return
	life -= delta
	if life <= 0.0:
		_retire()


func _mask() -> int:
	# layer 1 = world, layer 2 = player, layer 3 = enemies
	return (1 | 4) if from_player else (1 | 2)


func _impact(hit: Dictionary) -> void:
	var collider = hit.get("collider")
	var point: Vector3 = hit.get("position", global_position)
	if collider != null and collider.has_method("take_damage"):
		var dealt := damage_at_distance(global_position.distance_to(_origin))
		if from_player and collider.has_method("armor_value"):
			dealt = maxf(damage * minimum_damage_fraction, dealt - maxf(0.0, float(collider.call("armor_value")) - penetration))
		if from_player and collider is Enemy:
			(collider as Enemy).next_hit_kind = get_meta(&"hit_kind", &"bullet")
		collider.take_damage(dealt, hit.get("position", global_position), velocity.normalized())
		if not from_player and collider is Player and has_meta(&"element"):
			ElementalStatus.apply(collider, get_meta(&"element"))
		if from_player and collider.has_method("apply_status"):
			collider.call("apply_status", burn_dps, burn_seconds, stagger_force)
		_hit_sound = "hit_flesh"
		if from_player:
			Sfx.play("hit_marker", -10.0, 1.55)
			GameState.hit_confirmed.emit()
			_show_damage_number(point, collider, dealt)
		else:
			_hit_sound = "hit_stone"
	else:
		# A wall or prop: the pooled ImpactFx spark is the only flash. The old
		# per-hit SphereMesh plus Tween (and a second spark on top of it) made
		# every wall hit allocate a mesh, a mesh instance and a tween.
		_hit_sound = "hit_stone"
		ImpactFx.spark(get_parent() as Node3D, point, hit.get("normal", Vector3.UP))
	Sfx.play_at(_hit_sound, point, -6.0, randf_range(0.94, 1.08))
	_retire()


## I-12: off by default. The number is world-space so it lands where the hit
## landed, not in a fixed HUD corner that trains the eye away from the target.
func _show_damage_number(point: Vector3, collider: Object, dealt: float) -> void:
	if not bool(GameState.settings.get("damage_numbers", false)):
		return
	var parent := get_parent()
	if not (parent is Node3D):
		return
	var number := DAMAGE_NUMBER_SCENE.instantiate()
	parent.add_child(number)
	number.global_position = point + Vector3(0, 0.35, 0)
	var killed := false
	if collider.has_method("is_alive"):
		killed = not bool(collider.call("is_alive"))
	number.setup(dealt, killed)


func set_pooled(value: bool) -> void:
	_pooled = value


## Park a tracer for reuse, or free it when it was a one-off instance (probes
## and tools still build the scene directly).
func release() -> void:
	if not _pooled:
		queue_free()
		return
	visible = false
	set_physics_process(false)
	velocity = Vector3.ZERO
	life = 0.0


func _retire() -> void:
	release()
