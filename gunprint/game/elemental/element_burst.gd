class_name ElementBurst
extends Node3D
## What an elemental creature leaves behind when it dies.
##   explode  a beat of warning, then a fireball that hurts within the radius
##   nova     a ring of ice that chills everything near it
##   arc      lightning jumps to the player if they are within reach
##   pool     a glowing toxic puddle that poisons whoever stands in it

var def: ElementDef
var _player: Node3D
var _light: OmniLight3D
var _age := 0.0
var _fired := false
var _life := 1.2
var _bolt: MeshInstance3D


func start(element: ElementDef, player: Node3D) -> void:
	def = element
	_player = player
	_light = OmniLight3D.new()
	_light.light_color = def.light_color
	_light.light_energy = 0.0
	_light.omni_range = def.on_death_radius * 2.0
	_light.position = Vector3(0, 1.0, 0)
	add_child(_light)
	match def.on_death:
		"explode":
			_life = 1.4
		"pool":
			_life = 7.0
			var fx := CreatureBlood.get_instance()
			if fx != null:
				var floor_y := fx.floor_below(global_position + Vector3.UP * 0.5)
				fx.add_splat(Vector3(global_position.x, floor_y, global_position.z), Vector3.UP,
					def.on_death_radius * 2.0, def.blood_color, def.blood_glow, 2, 1.2)
		_:
			_life = 0.8
			_fire()


func _process(delta: float) -> void:
	_age += delta
	if def.on_death == "explode" and not _fired:
		# The telegraph: a swelling glow before it goes up.
		_light.light_energy = _age * 6.0
		if _age >= 0.45:
			_fire()
	elif def.on_death == "pool":
		_light.light_energy = 1.2 * (1.0 - _age / _life)
		_tick_pool(delta)
	else:
		_light.light_energy = maxf(0.0, _light.light_energy - delta * 12.0)
	if _bolt != null:
		_bolt.visible = fmod(_age, 0.08) < 0.05
	if _age >= _life:
		queue_free()


func _fire() -> void:
	_fired = true
	_light.light_energy = 8.0
	var fx := CreatureBlood.get_instance()
	var at := global_position + Vector3.UP * 0.8
	match def.on_death:
		"explode":
			if fx != null:
				fx.spray(at, Vector3.UP, 60, 3.0, 10.0, 1.4, def.particle_color, 5.0, 1.0)
			Sfx.play_at("shot_heavy", at, -2.0, 0.6)
			_hurt_in_radius(def.on_death_damage)
		"nova":
			if fx != null:
				for k in 28:
					var a := float(k) / 28.0 * TAU
					fx.add_droplet(at, Vector3(cos(a), 0.4, sin(a)) * 7.0, def.particle_color, 2.5, 0.05,
						fx.floor_below(at), 2.5)
				var floor_y := fx.floor_below(at)
				fx.add_splat(Vector3(at.x, floor_y, at.z), Vector3.UP, def.on_death_radius * 1.6,
					def.blood_color, 1.0, 2, 0.4)
			Sfx.play_at("hit_stone", at, -2.0, 1.6)
			if _hurt_in_radius(def.on_death_damage):
				ElementalStatus.apply(_player, def)
		"arc":
			if _player != null and is_instance_valid(_player) \
					and _player.global_position.distance_to(global_position) <= def.on_death_radius:
				_bolt = _make_bolt(at, _player.global_position + Vector3.UP * 1.2)
				add_child(_bolt)
				_player.call("take_damage", def.on_death_damage, global_position, (_player.global_position - global_position).normalized())
				ElementalStatus.apply(_player, def)
			if fx != null:
				fx.spray(at, Vector3.UP, 24, 4.0, 9.0, 1.5, def.particle_color, 6.0, 2.0)
			Sfx.play_at("overheat", at, -4.0, 1.5)


func _tick_pool(_delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var flat := Vector2(_player.global_position.x - global_position.x, _player.global_position.z - global_position.z)
	if flat.length() < def.on_death_radius and absf(_player.global_position.y - global_position.y) < 1.5:
		if Engine.get_process_frames() % 20 == 0:
			ElementalStatus.apply(_player, def)


func _hurt_in_radius(damage: float) -> bool:
	if _player == null or not is_instance_valid(_player):
		return false
	var d := _player.global_position.distance_to(global_position)
	if d > def.on_death_radius:
		return false
	var falloff := clampf(1.0 - d / def.on_death_radius, 0.35, 1.0)
	_player.call("take_damage", damage * falloff, global_position, (_player.global_position - global_position).normalized())
	return true


func _make_bolt(from: Vector3, to: Vector3) -> MeshInstance3D:
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	var steps := 12
	for i in steps + 1:
		var t := float(i) / float(steps)
		var p := from.lerp(to, t)
		if i > 0 and i < steps:
			p += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.35
		im.surface_add_vertex(to_local(p))
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = def.particle_color
	mat.emission_enabled = true
	mat.emission = def.glow_color
	mat.emission_energy_multiplier = 6.0
	mi.material_override = mat
	return mi
