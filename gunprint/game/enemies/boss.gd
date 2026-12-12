class_name Boss
extends Enemy
## One floor boss, selected by zone (G-12). All three share the two-phase
## contract; their authored resource chooses the silhouette and attack kit:
## stone fan, crypt radial, forge slam.

const BOSS_SCENE := preload("res://scenes/entities/boss.tscn")
const THRALL_SCENE := preload("res://scenes/entities/enemy.tscn")

@export_group("Boss fight")
@export_range(0.05, 0.95, 0.05) var phase_two_fraction := 0.5
@export_range(0, 6) var summon_count := 2

var _phase := 1
var _slam_cooldown := 0.0
var _summoned := false
var _style := &"fan"


func _ready() -> void:
	super._ready()
	add_to_group(&"boss")
	# A readable silhouette at the end of the floor: warm rim light and a low
	# red emission separate the spider from the brown boss arena.
	var glow := OmniLight3D.new()
	glow.position = Vector3(0, 2.4, 0)
	glow.light_color = _def.eye_color
	glow.light_energy = 1.6
	glow.omni_range = 6.5
	glow.shadow_enabled = false
	# The rim light is attached to a moving boss, not to a fixture. It must not
	# keep injecting probes at every chase position.
	GIContract.configure_transient_light(glow)
	add_child(glow)
	set_ambient_glow(Color(1.0, 0.22, 0.1), 0.18)


static func spawn() -> Boss:
	return BOSS_SCENE.instantiate() as Boss


func configure_boss(zone: int, depth: int) -> void:
	var def := Enemy.boss_for_zone(zone)
	configure(String(def.id) if def != null else "boss_stone", depth, zone)
	damage = _def.damage * (1.0 + float(zone) * 0.1)
	_style = _def.boss_style


func _think(delta: float) -> void:
	if _slam_cooldown > 0.0:
		_slam_cooldown -= delta
	if health < max_health * phase_two_fraction and _phase == 1:
		_enter_phase_two()
	super._think(delta)


## Bosses own their approach band. Inherited ranged movement holds at 6-9.5 m,
## which is outside Stone/Forge attack range and made them strafe forever.
func _approach(direction: Vector3, distance: float, delta: float) -> void:
	var hold := attack_range * 0.78
	var wish := direction
	if distance > hold:
		wish = direction
	elif distance < hold * 0.6:
		wish = -direction
	else:
		wish = direction.cross(Vector3.UP) * _strafe
	var desired := wish.normalized() * speed
	velocity.x = move_toward(velocity.x, desired.x, 22.0 * delta)
	velocity.z = move_toward(velocity.z, desired.z, 22.0 * delta)


func _enter_phase_two() -> void:
	_phase = 2
	speed *= _def.boss_phase_two_speed_scale
	windup_time = _def.boss_phase_two_windup
	recover_time = _def.boss_phase_two_recover
	attack_range = _def.boss_phase_two_range
	Sfx.play_at("boss_roar", global_position, 0.0)
	var parent := get_parent()
	if not _summoned and parent is Node3D:
		_summoned = true
		var parent_3d := parent as Node3D
		for i in summon_count:
			var add := THRALL_SCENE.instantiate() as Enemy
			add.configure("thrall", 6, 2)
			add.target = target
			var desired := global_position + Vector3(randf_range(-3.0, 3.0), 0.0,
				randf_range(1.5, 3.5))
			# The room owns the ring, landing and prop policy. Fall back to the old
			# relative placement only for a boss hosted outside a Room.
			var spawn_position := desired - parent_3d.global_position
			if parent.has_method("enemy_add_position"):
				spawn_position = parent.enemy_add_position(desired)
			parent.add_child(add)
			add.position = spawn_position
			if parent.has_method("register_enemy"):
				parent.register_enemy(add)


func _attack() -> void:
	# Boss specials are the whole attack: inheriting Enemy._attack() would add a
	# direct aimed shot to every pattern and fire through the radial gap.
	_windup_glow = false
	_refresh_overlay()
	_cooldown = recover_time + 0.2
	if _style == &"radial":
		_radial()
	elif _style == &"slam":
		if _slam_cooldown <= 0.0:
			_slam()
	else:
		if _phase == 2 and _slam_cooldown <= 0.0:
			_slam()
		elif _phase == 1:
			_fan()


func _fan() -> void:
	if target == null:
		return
	var origin_height := _def.boss_volley_origin_height
	var target_height := _def.boss_volley_target_height
	var origin := global_position + Vector3(0, origin_height, 0)
	var base := (target.global_position + Vector3(0, target_height, 0) - origin).normalized()
	var count := maxi(2, _def.boss_volley_count)
	var spread_degrees := _def.boss_volley_spread_degrees
	var speed := _def.boss_volley_speed
	var scale := _def.boss_volley_damage_scale
	Sfx.play_at("enemy_shot", origin, -4.0, 0.85)
	for i in count:
		var spread := deg_to_rad(-spread_degrees + (spread_degrees * 2.0) * float(i) / float(count - 1))
		var direction := base.rotated(Vector3.UP, spread)
		_spawn_bullet(origin, direction, speed, damage * scale, Color(1.0, 0.45, 0.25))


## The crypt boss's readable pattern: a ring with one safe gap. Phase two adds
## a second ring offset by half a step, so the player must keep moving.
func _radial() -> void:
	if target == null:
		return
	var origin := global_position + Vector3(0, _def.boss_radial_origin_height, 0)
	var count := maxi(2, _def.boss_radial_count if _phase == 1 else _def.boss_radial_phase_two_count)
	var phase_offset := 0.0 if _phase == 1 else PI / count
	var gap := _def.boss_radial_gap
	var scale := _def.boss_radial_damage_scale
	var speed := _def.boss_radial_speed
	Sfx.play_at("enemy_shot", origin, -4.0, 0.75)
	for i in count:
		if i < gap:
			continue
		var angle := TAU * float(i) / float(count) + phase_offset
		var direction := Vector3(sin(angle), 0.0, cos(angle))
		_spawn_bullet(origin, direction, speed, damage * scale, Color(0.4, 0.95, 0.85))


func _spawn_bullet(origin: Vector3, direction: Vector3, speed: float, shot_damage: float, tint: Color) -> void:
	var parent := get_parent() as Node3D
	if parent == null:
		return
	var bullet := ProjectilePool.acquire(parent)
	if bullet == null:
		return
	bullet.tint = tint
	bullet.damage = shot_damage
	bullet.global_position = origin
	bullet.setup(direction, speed, shot_damage, false)


func _slam() -> void:
	_slam_cooldown = _def.boss_slam_cooldown
	if target == null:
		return
	Sfx.play_at("hit_stone", global_position, 0.0, 0.7)
	var distance := global_position.distance_to(target.global_position)
	var radius := _def.boss_slam_radius
	if distance <= radius:
		target.take_damage(damage * _def.boss_slam_damage_scale,
			global_position, (target.global_position - global_position).normalized())
		target.add_shake(0.9)
	_shockwave()


func _shockwave() -> Node3D:
	var parent := get_parent()
	if not (parent is Node3D):
		return null
	var wave := Node3D.new()
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 24
	sphere.rings = 8
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1.0, 0.35, 0.2, 0.5)
	sphere.material = material
	mesh.mesh = sphere
	# The wave is created after Boss._ready(), so the root GI contract does not
	# reach it. Mark the new moving mesh explicitly; otherwise it injects stale
	# probes into SDFGI while it scales.
	GIContract.disable_dynamic(mesh)
	wave.add_child(mesh)
	(parent as Node3D).add_child(wave)
	wave.global_position = global_position + Vector3(0, 0.6, 0)
	var tween := wave.create_tween()
	tween.tween_property(wave, "scale", Vector3(9.0, 0.4, 9.0), 0.35)
	tween.tween_callback(wave.queue_free)
	return wave
