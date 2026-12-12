class_name ImpactFx
extends RefCounted
## One-shot world-space bursts backed by FxPool.
##
## The pool is prewarmed at boot with all configured CPUParticles nodes; a hit
## only repositions, retints and restarts an existing entry. If a fight exhausts
## the bound, the oldest entry is recycled rather than a new node allocated.

const SPARK_CAPACITY := 32
const BLAST_CAPACITY := 8
const SPARK_TTL := 0.65
const BLAST_TTL := 1.1


static func prewarm() -> void:
	FxPool.prewarm(FxPool.KIND_SPARK, Callable(ImpactFx, "_make_spark"), SPARK_CAPACITY)
	FxPool.prewarm(FxPool.KIND_BLAST, Callable(ImpactFx, "_make_blast"), BLAST_CAPACITY)


static func spark(parent: Node3D, point: Vector3, normal: Vector3) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var burst := FxPool.acquire(FxPool.KIND_SPARK, Callable(ImpactFx, "_make_spark"),
		SPARK_CAPACITY, SPARK_TTL) as CPUParticles3D
	if burst == null:
		return
	burst.global_position = point
	burst.direction = normal if normal.length_squared() > 0.001 else Vector3.UP
	burst.restart()
	burst.emitting = true


static func blast(parent: Node3D, point: Vector3, radius: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var burst := FxPool.acquire(FxPool.KIND_BLAST, Callable(ImpactFx, "_make_blast"),
		BLAST_CAPACITY, BLAST_TTL) as CPUParticles3D
	if burst == null:
		return
	burst.global_position = point
	burst.emission_sphere_radius = maxf(0.2, radius * 0.2)
	burst.restart()
	burst.emitting = true


static func _make_spark() -> CPUParticles3D:
	var burst := CPUParticles3D.new()
	burst.amount = 10
	burst.lifetime = 0.42
	burst.one_shot = true
	burst.explosiveness = 1.0
	burst.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINT
	burst.direction = Vector3.UP
	burst.spread = 55.0
	burst.initial_velocity_min = 1.4
	burst.initial_velocity_max = 4.2
	burst.gravity = Vector3(0, -9.8, 0)
	burst.scale_amount_min = 0.012
	burst.scale_amount_max = 0.038
	burst.color = Color(1.9, 1.1, 0.55, 1.0)
	# The material is white: CPUParticles3D.color is the only tint, otherwise the
	# mesh albedo and the particle colour multiply into an HDR white blob.
	burst.mesh = FxAssets.quad(0.05, Color.WHITE)
	GIContract.disable_dynamic(burst)
	return burst


static func _make_blast() -> CPUParticles3D:
	var burst := CPUParticles3D.new()
	burst.amount = 28
	burst.lifetime = 0.75
	burst.one_shot = true
	burst.explosiveness = 1.0
	burst.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	burst.emission_sphere_radius = 1.0
	burst.direction = Vector3.UP
	burst.spread = 180.0
	burst.initial_velocity_min = 2.0
	burst.initial_velocity_max = 6.0
	burst.gravity = Vector3(0, -5.0, 0)
	burst.scale_amount_min = 0.02
	burst.scale_amount_max = 0.065
	burst.color = Color(2.0, 0.8, 0.25, 1.0)
	burst.mesh = FxAssets.quad(0.09, Color.WHITE)
	GIContract.disable_dynamic(burst)
	return burst
