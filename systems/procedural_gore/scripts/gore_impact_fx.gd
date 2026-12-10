class_name GoreImpactFx
extends RefCounted

## The little puff a travelling round leaves on a world surface: a short burst
## of dust/plaster chips along the surface normal plus a few bright sparks.
## Meshes, materials and gradients are cached statically so rapid fire allocates
## zero GPU resources per impact.

static var _dust_mesh: SphereMesh
static var _dust_material: StandardMaterial3D
static var _dust_ramp: Gradient
static var _spark_mesh: SphereMesh
static var _spark_material: StandardMaterial3D


static func _ensure_resources() -> void:
	if _dust_mesh == null:
		_dust_mesh = SphereMesh.new()
		_dust_mesh.radius = 0.012
		_dust_mesh.height = 0.024
		_dust_mesh.radial_segments = 4
		_dust_mesh.rings = 2
	if _dust_material == null:
		_dust_material = StandardMaterial3D.new()
		_dust_material.vertex_color_use_as_albedo = true
		_dust_material.albedo_color = Color(0.42, 0.38, 0.34, 1.0)
		_dust_material.roughness = 1.0
		_dust_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if _dust_ramp == null:
		_dust_ramp = Gradient.new()
		_dust_ramp.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
		_dust_ramp.colors = PackedColorArray(
			[
				Color(1.0, 1.0, 1.0, 1.0),
				Color(0.9, 0.88, 0.85, 0.7),
				Color(0.8, 0.78, 0.75, 0.0),
			]
		)
	if _spark_mesh == null:
		_spark_mesh = SphereMesh.new()
		_spark_mesh.radius = 0.006
		_spark_mesh.height = 0.012
		_spark_mesh.radial_segments = 3
		_spark_mesh.rings = 2
	if _spark_material == null:
		_spark_material = StandardMaterial3D.new()
		_spark_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_spark_material.albedo_color = Color(1.0, 0.72, 0.32, 1.0)
		_spark_material.emission_enabled = true
		_spark_material.emission = Color(1.0, 0.5, 0.12)
		_spark_material.emission_energy_multiplier = 3.0


## The dust and spark materials, for a lab shader warm-up. Both are drawn as
## particles, so a warm-up should draw them through a CPUParticles3D too.
static func shared_materials() -> Array[StandardMaterial3D]:
	_ensure_resources()
	return [_dust_material, _spark_material]


static func spawn(
	parent: Node3D,
	position: Vector3,
	normal: Vector3,
	direction: Vector3,
	strength: float
) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	_ensure_resources()
	var node := Node3D.new()
	node.name = "ImpactFx"
	node.add_to_group(&"gore_impact")
	parent.add_child(node)
	node.global_position = position + normal.normalized() * 0.01
	node.reset_physics_interpolation()

	var spray := normal.normalized()
	if direction.length_squared() > 0.0001:
		spray = (spray + direction.normalized() * 0.25).normalized()

	var dust := CPUParticles3D.new()
	dust.name = "Dust"
	dust.one_shot = true
	dust.emitting = false
	dust.amount = int(clampf(6.0 + strength * 5.0, 5.0, 16.0))
	dust.lifetime = 0.42
	dust.explosiveness = 1.0
	dust.randomness = 0.75
	dust.direction = spray
	dust.spread = 62.0
	dust.initial_velocity_min = 0.8
	dust.initial_velocity_max = 2.4 * maxf(strength, 0.4)
	dust.gravity = Vector3.DOWN * 5.5
	dust.damping_min = 1.0
	dust.damping_max = 2.4
	dust.scale_amount_min = 0.08
	dust.scale_amount_max = 0.3
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dust.mesh = _dust_mesh
	dust.material_override = _dust_material
	dust.color_ramp = _dust_ramp
	node.add_child(dust)
	dust.emitting = true

	var sparks := CPUParticles3D.new()
	sparks.name = "Sparks"
	sparks.one_shot = true
	sparks.emitting = false
	sparks.amount = int(clampf(3.0 + strength * 3.0, 3.0, 9.0))
	sparks.lifetime = 0.20
	sparks.explosiveness = 1.0
	sparks.randomness = 0.8
	sparks.direction = spray
	sparks.spread = 42.0
	sparks.initial_velocity_min = 2.2
	sparks.initial_velocity_max = 5.4 * maxf(strength, 0.5)
	sparks.gravity = Vector3.DOWN * 9.8
	sparks.damping_min = 0.2
	sparks.damping_max = 1.0
	sparks.scale_amount_min = 0.5
	sparks.scale_amount_max = 1.0
	sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sparks.mesh = _spark_mesh
	sparks.material_override = _spark_material
	node.add_child(sparks)
	sparks.emitting = true

	var life := Timer.new()
	life.one_shot = true
	life.wait_time = 0.9
	life.timeout.connect(node.queue_free)
	node.add_child(life)
	life.start()
