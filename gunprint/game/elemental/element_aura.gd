class_name ElementAura
extends Node3D
## The look and bite of an elemental buff on one enemy: drifting particles, a
## coloured light, element sparks on every hit, an on-death effect and the
## status it puts on the player. Stats are scaled by ElementalRun before _ready.

var def: ElementDef
var _enemy: Enemy
var _particles: GPUParticles3D
var _light: OmniLight3D
var _base_energy := 1.0
var _t := 0.0


func setup(enemy: Enemy, element: ElementDef, body_size: Vector3) -> void:
	_enemy = enemy
	def = element
	_particles = GPUParticles3D.new()
	_particles.name = "AuraParticles"
	_particles.amount = maxi(1, def.particle_amount)
	_particles.lifetime = 1.4
	_particles.local_coords = false
	_particles.visibility_aabb = AABB(Vector3(-3, -1, -3), Vector3(6, 6, 6))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(body_size.x * 0.45, body_size.y * 0.45, body_size.z * 0.45)
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0 if def.particle_speed > 2.0 else 35.0
	pm.initial_velocity_min = def.particle_speed * 0.5
	pm.initial_velocity_max = def.particle_speed
	pm.gravity = Vector3(0, def.particle_gravity, 0)
	pm.damping_min = 0.5
	pm.damping_max = 1.5
	pm.scale_min = 0.6
	pm.scale_max = 1.2
	var ramp := Gradient.new()
	ramp.set_color(0, Color(def.particle_color, 1.0))
	ramp.set_color(1, Color(def.particle_color, 0.0))
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	pm.color_ramp = ramp_tex
	_particles.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * def.particle_size
	quad.material = ElementalRun.glow_sprite_material(def.particle_texture)
	_particles.draw_pass_1 = quad
	_particles.position = Vector3(0, body_size.y * 0.5, 0)
	add_child(_particles)
	_light = OmniLight3D.new()
	_light.light_color = def.light_color
	_light.light_energy = def.light_energy
	_light.omni_range = maxf(2.5, body_size.y * 2.2)
	_light.shadow_enabled = false
	_light.position = Vector3(0, body_size.y * 0.6, 0)
	add_child(_light)
	_base_energy = def.light_energy
	_t = randf() * 10.0


func _process(delta: float) -> void:
	_t += delta
	if _light == null:
		return
	var flicker := 0.85 + 0.15 * sin(_t * 9.0) * sin(_t * 3.3)
	if def.on_hit == "shock" and randf() < 0.04:
		flicker = 2.2
	_light.light_energy = _base_energy * flicker
	if not def.cycle_colors.is_empty():
		var n := def.cycle_colors.size()
		var f := fmod(_t * 0.5, float(n))
		var a := def.cycle_colors[int(f) % n]
		var b := def.cycle_colors[(int(f) + 1) % n]
		var c := a.lerp(b, f - floorf(f))
		_light.light_color = c
		if _enemy != null and _enemy.gore_body != null and Engine.get_process_frames() % 3 == 0:
			_enemy.gore_body.set_element(c, def.rim_energy, def.skin_pattern, c, def.blood_glow, def.blood_mix)


func on_hit(at: Vector3) -> void:
	var fx := CreatureBlood.get_instance()
	if fx != null and fx.is_inside_tree():
		fx.spray(at, Vector3.UP, 6, 1.0, 3.5, 0.9, def.particle_color, 4.0, 1.0)


## The enemy's attack connected with the player.
func on_attack_hit(player: Node) -> void:
	ElementalStatus.apply(player, def)


func on_death() -> void:
	if _enemy == null or def.on_death == "none":
		return
	var room := _enemy.get_parent() as Node3D
	if room == null:
		return
	var burst := ElementBurst.new()
	room.add_child(burst)
	burst.global_position = _enemy.global_position
	burst.start(def, _enemy.target)
