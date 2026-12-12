class_name Gore
extends RefCounted
## Gibs, blood and decals, with hard caps (H-01, H-02 defaults).
##
## Gibs are inert rigid bodies: they collide with the world and each other but
## never hurt anyone. That is the difference between comedy and physics puzzles.

const MAX_GIBS := 40
const MAX_DECALS := 64
const MAX_BLOOD_BURSTS := 12
## A gib is frozen this long after spawning, checked by one shared ticker.
const SETTLE_SECONDS := 3.0
const SETTLE_TICK := 0.2

static var _unit_gib_mesh: BoxMesh
static var _gib_materials := {}
static var _blood_materials := {}
static var _decal_batch: MeshInstance3D
static var _decal_batch_parent: Node3D
static var _decal_batch_next := 0
static var _decal_batch_records: Array[Dictionary] = []
static var _decal_batch_material: StandardMaterial3D
## Ring of bodies reused across deaths. The bodies live under a scene-root
## holder, so a room change parks them instead of invalidating them; one shared
## ticker freezes them instead of one SceneTree timer per piece.
static var _gib_pool: Array[RigidBody3D] = []
static var _gib_cursor := 0
static var _gib_creates := 0
static var _gib_reuses := 0
static var _settle_ticker: Node
## Gibs live under a persistent ring owner at the SceneTree root, not the room
## they died in, so a door transition parks the pieces for reuse instead of
## freeing and rebuilding forty bodies.
static var _holder: Node3D


## One ticker instead of one SceneTree timer per gib. It walks only the live gib
## group every 0.2 s and freezes bodies whose settle deadline has passed.
class SettleTicker:
	extends Node
	var _elapsed := 0.0

	func _process(delta: float) -> void:
		_elapsed += delta
		if _elapsed < SETTLE_TICK:
			return
		_elapsed = 0.0
		var now := Time.get_ticks_msec()
		for node in get_tree().get_nodes_in_group(&"gib"):
			var body := node as RigidBody3D
			if body == null or body.freeze:
				continue
			if now >= int(body.get_meta(&"settle_at", 0)):
				body.freeze = true
				body.set_meta(&"settled", true)


static func enabled() -> bool:
	return bool(GameState.settings.get("gore", true))


static func spawn_gibs(position: Vector3, color: Color, count := 5) -> void:
	if not enabled():
		return
	_ensure_ticker()
	_ensure_holder()
	if _holder == null:
		return
	var claimed: Array[RigidBody3D] = []
	for i in count:
		var gib := _take_gib(claimed)
		if gib == null:
			return
		claimed.append(gib)
		var size := Vector3(
			randf_range(0.09, 0.20),
			randf_range(0.09, 0.18),
			randf_range(0.09, 0.20))
		var mesh_instance := gib.get_node("Mesh") as MeshInstance3D
		mesh_instance.scale = size
		mesh_instance.material_override = _gib_material(color)
		var shape := gib.get_node("Shape") as CollisionShape3D
		var box_shape := shape.shape as BoxShape3D
		if box_shape == null:
			box_shape = BoxShape3D.new()
			shape.shape = box_shape
		box_shape.size = size
		gib.global_position = position + Vector3(
			randf_range(-0.2, 0.2),
			randf_range(0.2, 0.7),
			randf_range(-0.2, 0.2))
		gib.linear_velocity = Vector3(
			randf_range(-2.6, 2.6),
			randf_range(2.2, 5.0),
			randf_range(-2.6, 2.6))
		gib.angular_velocity = Vector3(
			randf_range(-12.0, 12.0),
			randf_range(-12.0, 12.0),
			randf_range(-12.0, 12.0))
		gib.set_meta(&"settle_at", Time.get_ticks_msec() + int(SETTLE_SECONDS * 1000.0))
		gib.set_meta(&"settled", false)


## Park every gib when the room that owned the blood is retired. The bodies are
## frozen and hidden, then thawed on the next death in the next room.
static func retire_room() -> void:
	for body in _gib_pool:
		if body != null and is_instance_valid(body):
			body.freeze = true
			body.visible = false
			body.linear_velocity = Vector3.ZERO
			body.angular_velocity = Vector3.ZERO


## Release the persistent ticker and ring. Main owns the lifetime of transient
## pools that live outside the room tree, so room teardown cannot leave them
## behind.
static func clear() -> void:
	if _settle_ticker != null and is_instance_valid(_settle_ticker):
		_settle_ticker.queue_free()
	_settle_ticker = null
	if _holder != null and is_instance_valid(_holder):
		_holder.queue_free()
	_holder = null
	_gib_pool.clear()
	_gib_cursor = 0


static func stats() -> Dictionary:
	return {"creates": _gib_creates, "reuses": _gib_reuses, "pool": _gib_pool.size()}


static func reset_stats() -> void:
	_gib_creates = 0
	_gib_reuses = 0


static func _take_gib(claimed: Array[RigidBody3D]) -> RigidBody3D:
	var size := _gib_pool.size()
	# Grow to the cap before recycling anything: eight five-gib deaths keep the
	# old forty-piece trail, then the ninth starts reusing the oldest pieces.
	if size < MAX_GIBS:
		var made := _make_gib()
		_gib_pool.append(made)
		_gib_cursor = _gib_pool.size() % MAX_GIBS
		_gib_creates += 1
		return made
	for step in size:
		var index := (_gib_cursor + step) % size
		var body := _gib_pool[index]
		if body != null and is_instance_valid(body) and body.get_parent() == _holder \
				and not claimed.has(body):
			_gib_cursor = (index + 1) % size
			body.freeze = false
			body.set_meta(&"settled", false)
			body.visible = true
			_gib_reuses += 1
			return body
	# Full ring with no reusable slot (a scene change invalidated the holder).
	# Replace the oldest slot in place.
	var slot := _gib_cursor % MAX_GIBS
	_gib_cursor = (slot + 1) % MAX_GIBS
	var old := _gib_pool[slot]
	if old != null and is_instance_valid(old):
		old.queue_free()
	var made := _make_gib()
	_gib_pool[slot] = made
	_gib_creates += 1
	return made


static func _make_gib() -> RigidBody3D:
	var gib := RigidBody3D.new()
	gib.name = "Gib"
	gib.add_to_group(&"gib")
	gib.collision_layer = 0
	gib.collision_mask = 1
	gib.mass = 0.4
	gib.freeze = false
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "Mesh"
	# One unit cube scaled per gib keeps the mesh resource count flat; the small
	# dark palette keeps the pieces from looking cloned.
	mesh_instance.mesh = _unit_gib()
	# A 10 cm chunk's shadow is not silhouette information; keeping 40 of them
	# out of the shadow pass buys draws without touching the body/gun
	# silhouettes the room reads by.
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	GIContract.disable_dynamic(mesh_instance)
	gib.add_child(mesh_instance)
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	shape.shape = BoxShape3D.new()
	gib.add_child(shape)
	_holder.add_child(gib)
	return gib


static func _ensure_holder() -> void:
	if _holder != null and is_instance_valid(_holder):
		return
	var loop := Engine.get_main_loop() as SceneTree
	if loop == null:
		return
	if loop.root == null:
		return
	_holder = Node3D.new()
	_holder.name = "GibRing"
	# The SceneTree root owns it, like FxPool, so it survives every room and the
	# smoke harness's current-scene root without a tree search.
	loop.root.add_child(_holder)


static func _ensure_ticker() -> void:
	if _settle_ticker != null and is_instance_valid(_settle_ticker):
		return
	var loop := Engine.get_main_loop() as SceneTree
	if loop == null or loop.root == null:
		return
	_settle_ticker = SettleTicker.new()
	_settle_ticker.name = "GibSettleTicker"
	loop.root.add_child(_settle_ticker)


## Prewarm the bounded blood pool. Called with the impact pools at boot; the
## first hit must not pay for a node/material upload.
static func prewarm_fx() -> void:
	FxPool.prewarm(FxPool.KIND_BLOOD, Callable(Gore, "_make_blood_burst"),
		MAX_BLOOD_BURSTS)


static func spawn_blood(parent: Node3D, position: Vector3, color: Color, amount := 14) -> void:
	if not enabled() or parent == null:
		return
	var burst := FxPool.acquire(FxPool.KIND_BLOOD, Callable(Gore, "_make_blood_burst"),
		MAX_BLOOD_BURSTS, 1.4) as GPUParticles3D
	if burst == null:
		return
	burst.amount = amount
	burst.global_position = position
	var process_material := burst.process_material as ParticleProcessMaterial
	if process_material != null:
		process_material.color = color
	var halo := burst.draw_pass_2 as QuadMesh
	if halo != null:
		halo.material = FxAssets.sprite_material(FxAssets.BLOOD_SPRAY,
			Color(color.r, color.g, color.b, 0.35))
	var quad := burst.draw_pass_1 as QuadMesh
	if quad != null:
		quad.material = _blood_material(color)
	burst.restart()
	burst.emitting = true


static func _make_blood_burst() -> GPUParticles3D:
	var burst := GPUParticles3D.new()
	burst.amount = 14
	burst.lifetime = 0.7
	burst.one_shot = true
	burst.explosiveness = 0.95
	burst.emitting = false
	# Two passes of the same particles: a small spray and a wider, fainter halo.
	# One pass of identical quads is what made a hit read as confetti.
	burst.draw_passes = 2
	# The process material scales each particle by 0.03-0.09, so the quad is ~1 m:
	# a 0.09 m quad scaled down by the same factor is a 5 mm speck and reads as
	# nothing at two metres, which is how the first textured pass shipped invisible.
	burst.draw_pass_1 = FxAssets.sprite_quad(0.45, FxAssets.BLOOD_SPRAY,
		Color(0.65, 0.06, 0.05))
	burst.draw_pass_2 = FxAssets.sprite_quad(0.85, FxAssets.BLOOD_SPRAY,
		Color(0.65, 0.06, 0.05, 0.35))
	burst.process_material = _blood_process(Color(0.65, 0.06, 0.05))
	GIContract.disable_dynamic(burst)
	# GPUParticles are culled against their visibility AABB. With a zero bound the
	# burst stays `visible = true`, `emitting = true` and textured, and still draws
	# nothing: the pool stats and the material checks all pass while the screen is
	# empty. State the bound explicitly.
	burst.visibility_aabb = AABB(Vector3(-4.0, -2.0, -4.0), Vector3(8.0, 8.0, 8.0))
	return burst


## A ballistic spray that fades and shrinks. The alpha ramp and the scale curve
## are the whole difference between a spray and red squares that hold full size
## and then vanish on the last frame.
static func _blood_process(color: Color) -> ParticleProcessMaterial:
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3(0, 1, 0)
	process.spread = 65.0
	process.initial_velocity_min = 1.5
	process.initial_velocity_max = 5.0
	process.gravity = Vector3(0, -18.0, 0)
	process.scale_min = 0.03
	process.scale_max = 0.09
	process.lifetime_randomness = 0.4
	process.color = color
	process.color_ramp = _alpha_ramp()
	process.scale_curve = _shrink_curve()
	return process


static func _alpha_ramp() -> GradientTexture1D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.07, 0.45, 0.7, 1.0])
	gradient.colors = PackedColorArray([
		Color(1, 1, 1, 0.0), Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.85),
		Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.0),
	])
	var texture := GradientTexture1D.new()
	texture.gradient = gradient
	return texture


static func _shrink_curve() -> CurveTexture:
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.65))
	curve.add_point(Vector2(0.25, 1.0))
	curve.add_point(Vector2(1.0, 0.4))
	var texture := CurveTexture.new()
	texture.curve = curve
	return texture


## Blood decals are one merged mesh, not 64 individual quads. The quads are
## coplanar, unshaded and share one material; rebuilding a tiny ArrayMesh on a
## hit turns a full fight's decal trail into one draw per room while keeping
## the same per-decal size, angle, position, tint and 64-decal cap.
static func add_decal(parent: Node3D, position: Vector3, color: Color) -> void:
	if not enabled() or parent == null:
		return
	var batch := _decal_batch_for(parent)
	if batch == null:
		return
	var size := randf_range(0.35, 0.9)
	var basis := Basis.from_euler(Vector3(-PI * 0.5, randf() * TAU, 0.0)).scaled(
		Vector3.ONE * size)
	var local_position := parent.to_local(position)
	var record := {
		"basis": basis,
		"position": Vector3(local_position.x, 0.02, local_position.z),
		"color": Color(color.r * 0.5, color.g * 0.12, color.b * 0.12, 0.75),
	}
	if _decal_batch_records.size() < MAX_DECALS:
		_decal_batch_records.append(record)
	else:
		_decal_batch_records[_decal_batch_next] = record
	_decal_batch_next = (_decal_batch_next + 1) % MAX_DECALS
	_rebuild_decal_mesh(batch)


## Test-only snapshot for the render probe. The records are the same basis,
## position and tint data the merged mesh was built from; returning them lets
## the probe reconstruct the pre-batching 64-quad workload without changing
## the shipped decal path.
static func decal_records_snapshot() -> Array[Dictionary]:
	return _decal_batch_records.duplicate(true)


static func _decal_batch_for(parent: Node3D) -> MeshInstance3D:
	if _decal_batch != null and is_instance_valid(_decal_batch) \
			and _decal_batch_parent == parent:
		return _decal_batch
	if _decal_batch != null and is_instance_valid(_decal_batch):
		_decal_batch.queue_free()
	_decal_batch = MeshInstance3D.new()
	_decal_batch.name = "BloodDecals"
	_decal_batch.material_override = _batch_decal_material()
	_decal_batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	GIContract.disable_dynamic(_decal_batch)
	parent.add_child(_decal_batch)
	_decal_batch_parent = parent
	_decal_batch_next = 0
	_decal_batch_records.clear()
	return _decal_batch


static func _rebuild_decal_mesh(batch: MeshInstance3D) -> void:
	# A quad is four vertices and two triangles. Six explicit vertices per decal
	# keep the rebuild trivial and let vertex colour carry the per-hit tint.
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners := [
		Vector2(-0.5, -0.5), Vector2(0.5, -0.5),
		Vector2(0.5, 0.5), Vector2(-0.5, 0.5),
	]
	var order := [0, 1, 2, 0, 2, 3]
	for record in _decal_batch_records:
		var basis: Basis = record["basis"]
		var origin: Vector3 = record["position"]
		var tint: Color = record["color"]
		for corner_index in order:
			var corner: Vector2 = corners[corner_index]
			var point := basis * Vector3(corner.x, corner.y, 0.0) + origin
			tool.set_color(tint)
			tool.set_normal(Vector3.UP)
			tool.set_uv(corner + Vector2(0.5, 0.5))
			tool.add_vertex(point)
	batch.mesh = tool.commit()


static func _batch_decal_material() -> StandardMaterial3D:
	if _decal_batch_material != null:
		return _decal_batch_material
	var made := StandardMaterial3D.new()
	made.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	made.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	made.albedo_texture = FxAssets.BLOOD_DECAL
	made.albedo_color = Color.WHITE
	made.vertex_color_use_as_albedo = true
	made.cull_mode = BaseMaterial3D.CULL_DISABLED
	made.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_decal_batch_material = made
	return made


static func _unit_gib() -> BoxMesh:
	if _unit_gib_mesh == null:
		_unit_gib_mesh = BoxMesh.new()
		_unit_gib_mesh.size = Vector3.ONE
	return _unit_gib_mesh


static func _gib_material(color: Color) -> StandardMaterial3D:
	var shade := randi() % 4
	var key := "%s:%d" % [color.to_html(false), shade]
	if _gib_materials.has(key):
		return _gib_materials[key] as StandardMaterial3D
	var made := StandardMaterial3D.new()
	made.albedo_color = color.darkened(float(shade) * 0.06)
	made.roughness = 0.85
	_gib_materials[key] = made
	return made


static func _blood_material(color: Color) -> StandardMaterial3D:
	# Kept as the named hook the tests and callers know; the recipe lives in
	# FxAssets so blood and dust cannot drift apart.
	return FxAssets.sprite_material(FxAssets.BLOOD_SPRAY, color)


static func hit_effect(parent: Node3D, position: Vector3, color: Color) -> void:
	if not enabled() or parent == null:
		return
	spawn_blood(parent, position, color, 10)
	add_decal(parent, position, color)
