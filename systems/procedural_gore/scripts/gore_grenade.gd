class_name GoreGrenade
extends RigidBody3D

## A thrown frag grenade: a real rigid body with continuous collision, a fuse,
## and a radial blast. The blast physically pushes every rigid body in range
## (ragdoll bodies on layer 2, gibs and other debris on layer 4) and applies
## region damage to every GoreDummy in the dummy group through the same
## `GoreDummy.apply_blast` the rifle's projectiles use, so the gore response is
## the one already audited.

@export var fuse_seconds: float = 2.8
@export_range(0.5, 20.0, 0.1) var blast_radius: float = 7.5
@export_range(0.0, 600.0, 1.0) var blast_damage: float = 300.0
@export_range(0.0, 30.0, 0.1) var blast_impulse: float = 12.0
@export var explosion_sound: AudioStream

const GROUP_DUMMY := &"gore_dummy"
const MAX_BLAST_BODIES := 64

## Puff textures and materials are shared by every blast. A fresh
## StandardMaterial3D per blast lets Godot free its generated shader when the
## previous blast is gone, so every explosion recompiled it on the frame it
## appeared; the noise textures also cost a GDScript pass of 64x64 samples each.
static var _puff_textures := {}
static var _puff_materials := {}

var _fuse := 0.0
var _exploded := false


func _ready() -> void:
	mass = 0.42
	gravity_scale = 1.0
	# A thrown grenade crosses the room in a fraction of a second; continuous
	# collision keeps a 6 cm body from stepping through the floor or a wall.
	continuous_cd = true
	collision_layer = 4
	collision_mask = 1 | 8 | 16
	var material := PhysicsMaterial.new()
	material.friction = 0.90
	material.bounce = 0.22
	# The room is 20 m long. Without damping a 12 m/s throw keeps skipping for
	# the whole fuse; this makes it settle into a roll near where it landed.
	linear_damp = 0.9
	angular_damp = 1.2
	physics_material_override = material
	add_to_group(&"gore_grenade")
	_fuse = fuse_seconds


## Called by the gun right after the grenade enters the tree.
func begin(launch_velocity: Vector3, spin: Vector3) -> void:
	linear_velocity = launch_velocity
	angular_velocity = spin


func _physics_process(delta: float) -> void:
	if _exploded:
		return
	_fuse -= delta
	if _fuse <= 0.0:
		explode()


func explode() -> void:
	if _exploded:
		return
	_exploded = true
	var centre := global_position
	var parent := get_parent() as Node3D
	# Damage first: a standing target has no physical bones until apply_blast
	# starts the ragdoll. Pushing first left the common case with no body to
	# push and a blast that only removed health.
	_damage_dummies(centre)
	_push_bodies(centre)
	if parent != null:
		_spawn_blast_visuals(parent, centre)
		_play_explosion(parent, centre)
	# The blast is over; leaving the body hidden for a moment keeps its own
	# debris and the smoke from popping out on the same frame.
	_hide_body()
	if parent != null:
		var life := Timer.new()
		life.one_shot = true
		life.wait_time = 0.6
		life.timeout.connect(queue_free)
		add_child(life)
		life.start()
	else:
		queue_free()


## A hidden grenade must not keep blocking the blast centre: the 0.6 s debris
## window used to leave a 6 cm collider standing in the smoke, which a player
## walking through the frag could feel. Layers go to zero with the visual.
func _hide_body() -> void:
	hide()
	collision_layer = 0
	collision_mask = 0
	set_physics_process(false)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO


## Every rigid body inside the radius gets a radial impulse scaled by falloff and
## by its own mass, so a light gib and a heavy ragdoll body both read the push
## instead of the light one flying away. The dummy's region damage is separate
## (GoreDummy.apply_blast); this is the physical side of the blast.
func _push_bodies(centre: Vector3) -> void:
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var sphere := SphereShape3D.new()
	sphere.radius = blast_radius
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform = Transform3D(Basis(), centre)
	query.collision_mask = 1 | 2 | 4
	query.collide_with_bodies = true
	query.collide_with_areas = false
	query.exclude = [get_rid()]
	var hits := space.intersect_shape(query, MAX_BLAST_BODIES)
	for hit in hits:
		var body := hit["collider"] as RigidBody3D
		if body == null or body == self or not is_instance_valid(body):
			continue
		var offset := body.global_position - centre
		var distance := offset.length()
		var falloff := clampf(1.0 - distance / maxf(blast_radius, 0.1), 0.0, 1.0)
		if falloff <= 0.0:
			continue
		if offset.length_squared() < 0.0001:
			offset = Vector3.UP
		body.sleeping = false
		body.apply_central_impulse(
			offset.normalized() * blast_impulse * falloff * maxf(body.mass, 0.05)
		)
		body.apply_torque_impulse(
			Vector3(
				randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)
			)
			* blast_impulse
			* falloff
			* maxf(body.mass, 0.05)
			* 0.4
		)


func _damage_dummies(centre: Vector3) -> void:
	if not is_inside_tree():
		return
	for node in get_tree().get_nodes_in_group(GROUP_DUMMY):
		var dummy := node as GoreDummy
		if dummy == null or not is_instance_valid(dummy):
			continue
		if centre.distance_to(dummy.global_position) > blast_radius + 2.0:
			continue
		dummy.apply_blast(centre, blast_damage, blast_radius)
	for node in get_tree().get_nodes_in_group(&"visceral_target"):
		if node != null and is_instance_valid(node) and node.has_method("apply_blast"):
			node.call("apply_blast", centre, blast_damage, blast_radius)


func _spawn_blast_visuals(parent: Node3D, centre: Vector3) -> void:
	var root := Node3D.new()
	root.name = "GrenadeBlast"
	root.add_to_group(&"gore_impact")
	parent.add_child(root)
	root.global_position = centre
	root.reset_physics_interpolation()

	var flash := OmniLight3D.new()
	flash.light_color = Color(1.0, 0.62, 0.24)
	flash.light_energy = 1.2
	flash.omni_range = minf(blast_radius, 3.0)
	flash.shadow_enabled = false
	root.add_child(flash)

	# Fire is two layers: a short bright core and slower tongues around it,
	# so the close-up reads as a lit centre inside flames instead of a
	# scatter of equal orange orbs.
	var fire_core_ramp := Gradient.new()
	fire_core_ramp.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	fire_core_ramp.colors = PackedColorArray(
		[
			Color(1.0, 0.90, 0.62, 0.95),
			Color(1.0, 0.55, 0.14, 0.75),
			Color(0.35, 0.12, 0.04, 0.0),
		]
	)
	_add_puff_layer({
		"root": root, "texture": _puff_texture(7, 0.8), "additive": true,
		"priority": 3, "amount": 12, "lifetime": 0.7, "quad": 0.34,
		"scale": Vector2(1.0, 2.2), "velocity": Vector2(0.5, 1.4),
		"spread": 180.0, "rise": 0.6, "ramp": fire_core_ramp,
		"angle": Vector2(0.0, 180.0),
	})
	var fire_ramp := Gradient.new()
	fire_ramp.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
	fire_ramp.colors = PackedColorArray(
		[
			Color(1.0, 0.50, 0.10, 0.8),
			Color(0.95, 0.28, 0.02, 0.5),
			Color(0.20, 0.12, 0.08, 0.0),
		]
	)
	_add_puff_layer({
		"root": root, "texture": _puff_texture(17, 0.45), "priority": 2,
		"amount": 20, "lifetime": 2.0, "quad": 0.18,
		"scale": Vector2(0.8, 1.9), "velocity": Vector2(1.6, 3.4),
		"spread": 180.0, "rise": 1.4, "ramp": fire_ramp,
		"angle": Vector2(0.0, 180.0),
	})

	# Smoke is three overlapping layers: a wide low cloud, a rising middle
	# plume and a fast outer wisp, each with its own texture, size, spread,
	# rotation and opacity, so the puff has visible structure.
	var smoke_base_ramp := Gradient.new()
	smoke_base_ramp.offsets = PackedFloat32Array([0.0, 0.2, 1.0])
	smoke_base_ramp.colors = PackedColorArray(
		[
			Color(0.60, 0.58, 0.55, 0.5),
			Color(0.46, 0.44, 0.41, 0.62),
			Color(0.40, 0.39, 0.37, 0.0),
		]
	)
	_add_puff_layer({
		"root": root, "texture": _puff_texture(101, 0.7), "amount": 30,
		"lifetime": 3.6, "quad": 0.85, "scale": Vector2(1.0, 2.4),
		"velocity": Vector2(0.25, 0.9), "spread": 95.0, "rise": 0.2,
		"ramp": smoke_base_ramp, "angle": Vector2(0.0, 180.0),
	})
	var smoke_mid_ramp := Gradient.new()
	smoke_mid_ramp.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	smoke_mid_ramp.colors = PackedColorArray(
		[
			Color(0.56, 0.54, 0.50, 0.55),
			Color(0.42, 0.40, 0.37, 0.55),
			Color(0.40, 0.38, 0.36, 0.0),
		]
	)
	_add_puff_layer({
		"root": root, "texture": _puff_texture(202, 0.5), "amount": 22,
		"lifetime": 3.0, "quad": 0.55, "scale": Vector2(0.8, 1.7),
		"velocity": Vector2(0.7, 1.7), "spread": 55.0, "rise": 0.35,
		"ramp": smoke_mid_ramp, "angle": Vector2(15.0, 105.0),
	})
	var smoke_top_ramp := Gradient.new()
	smoke_top_ramp.offsets = PackedFloat32Array([0.0, 0.2, 1.0])
	smoke_top_ramp.colors = PackedColorArray(
		[
			Color(0.62, 0.60, 0.57, 0.35),
			Color(0.50, 0.48, 0.46, 0.42),
			Color(0.45, 0.43, 0.41, 0.0),
		]
	)
	_add_puff_layer({
		"root": root, "texture": _puff_texture(303, 0.4), "amount": 14,
		"lifetime": 2.4, "quad": 0.40, "scale": Vector2(0.6, 1.2),
		"velocity": Vector2(1.0, 2.2), "spread": 30.0, "rise": 0.9,
		"ramp": smoke_top_ramp, "angle": Vector2(0.0, 70.0),
	})

	var tween := create_tween()
	tween.tween_property(flash, "light_energy", 0.0, 0.30)

	var life := Timer.new()
	life.one_shot = true
	# Rendering the sheet takes longer than 2.6 s of wall time between the
	# blast and its aftermath row; the longest smoke layer lives 3.6 s, so keep
	# the paused emitter alive long enough for that evidence pass to see it.
	life.wait_time = 4.0
	life.timeout.connect(root.queue_free)
	root.add_child(life)
	life.start()


## A puff's own texture: a radial falloff multiplied by three octaves of
## value noise, so a single quad shows a lumpy billow and a broken edge
## instead of one smooth gradient ball. `squash` above 1 stretches the falloff
## along the quad's V axis, so the layer's silhouette is not a circle.
func _puff_texture(noise_seed: int, squash: float) -> ImageTexture:
	var key := Vector2(noise_seed, squash)
	var cached: ImageTexture = _puff_textures.get(key)
	if cached != null:
		return cached
	var size := 64
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = noise_seed
	noise.frequency = 0.06
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 3
	for y in size:
		for x in size:
			var u := (float(x) + 0.5) / float(size) - 0.5
			var v := (float(y) + 0.5) / float(size) - 0.5
			var radius := sqrt(u * u + v * v * squash)
			var edge := clampf(1.0 - radius * 2.0, 0.0, 1.0)
			var value := noise.get_noise_2d(float(x), float(y))
			var billow := clampf(0.45 + value * 0.95, 0.0, 1.0)
			var alpha := clampf(edge * (0.25 + 0.9 * billow), 0.0, 1.0)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	var texture := ImageTexture.create_from_image(image)
	_puff_textures[key] = texture
	return texture


func _puff_material(texture: ImageTexture, priority: int, additive: bool) -> StandardMaterial3D:
	var key := [texture.get_rid(), priority, additive]
	var cached: StandardMaterial3D = _puff_materials.get(key)
	if cached != null:
		return cached
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# Additive keeps a lit core; an alpha blend keeps grey smoke's colour
	# instead of summing the overlaps to a white disc.
	material.blend_mode = (
		BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	)
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = texture
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	material.render_priority = priority
	_puff_materials[key] = material
	return material


## One puff layer from a spec: each layer carries its own texture, quad size,
## lifetime, spread, rotation range and opacity, so the close-up reads as
## overlapping volumes rather than one soft ball. `scale` and `velocity` are
## min/max pairs, `rise` is the upward gravity that lifts a puff off the fire,
## and `ramp` is the layer's shared opacity curve.
func _add_puff_layer(spec: Dictionary) -> CPUParticles3D:
	var puff := CPUParticles3D.new()
	puff.one_shot = true
	puff.amount = int(spec.get("amount", 1))
	puff.lifetime = float(spec.get("lifetime", 1.0))
	puff.explosiveness = 0.85
	puff.randomness = 0.8
	puff.direction = Vector3.UP
	puff.spread = float(spec.get("spread", 180.0))
	var velocity: Vector2 = spec.get("velocity", Vector2(0.5, 1.0))
	puff.initial_velocity_min = velocity.x
	puff.initial_velocity_max = velocity.y
	puff.gravity = Vector3.UP * float(spec.get("rise", 0.2))
	puff.damping_min = 0.6
	puff.damping_max = 1.6
	puff.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	puff.emission_sphere_radius = 0.24
	var scale: Vector2 = spec.get("scale", Vector2(1.0, 1.0))
	puff.scale_amount_min = scale.x
	puff.scale_amount_max = scale.y
	# A rotated billboard breaks the single round silhouette: the angle range
	# is the particle's own spin, not the emitter's direction.
	puff.particle_flag_rotate_y = true
	var angle: Vector2 = spec.get("angle", Vector2(0.0, 180.0))
	puff.angle_min = angle.x
	puff.angle_max = angle.y
	puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var quad := float(spec.get("quad", 0.2))
	var mesh := QuadMesh.new()
	mesh.size = Vector2(quad, quad)
	puff.mesh = mesh
	puff.material_override = _puff_material(
		spec["texture"], int(spec.get("priority", 1)), bool(spec.get("additive", false))
	)
	puff.color_ramp = spec["ramp"]
	(spec["root"] as Node3D).add_child(puff)
	puff.emitting = true
	return puff


func _play_explosion(parent: Node3D, centre: Vector3) -> void:
	if explosion_sound == null:
		return
	var audio := AudioStreamPlayer3D.new()
	audio.stream = explosion_sound
	audio.volume_db = 4.0
	# The free library's shotgun report pitched right down is a believable low
	# blast body; the fire crackle layer is the particles, not a second clip.
	audio.pitch_scale = 0.62
	audio.max_distance = 60.0
	audio.unit_size = 12.0
	parent.add_child(audio)
	audio.global_position = centre
	audio.play()
	audio.finished.connect(audio.queue_free)
