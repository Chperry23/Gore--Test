class_name CreatureGoreHost
extends RefCounted
## The few game services the creature gore model calls, answered for the gore
## lab: blood mist and box gibs from CreatureBlood, no GI contract, no sound bus.
## In Gunprint the same calls go to Gore, GIContract and Sfx.

static var _gib_mesh: BoxMesh
static var _gib_mats := {}


static func enabled() -> bool:
	return true


static func spawn_blood(_parent: Node3D, position: Vector3, color: Color, amount := 14) -> void:
	var fx := CreatureBlood.get_instance()
	if fx != null and fx.is_inside_tree():
		fx.spray(position, Vector3.UP, maxi(1, amount / 2), 0.4, 2.2, 1.6, color, 0.0, 1.0)


static func spawn_gibs(position: Vector3, color: Color, count := 5) -> void:
	var fx := CreatureBlood.get_instance()
	if fx == null or not fx.is_inside_tree():
		return
	if _gib_mesh == null:
		_gib_mesh = BoxMesh.new()
		_gib_mesh.size = Vector3.ONE * 0.08
	var key := color.to_html()
	if not _gib_mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.25
		_gib_mats[key] = m
	for i in count:
		fx.spawn_gib(_gib_mesh, Transform3D(Basis(), position + Vector3(randf_range(-0.1, 0.1), 0.1, randf_range(-0.1, 0.1))),
			Vector3.ONE * 0.04, Vector3(randf_range(-2.5, 2.5), randf_range(2.0, 4.5), randf_range(-2.5, 2.5)),
			Vector3(randf_range(-10, 10), randf_range(-10, 10), randf_range(-10, 10)), Color.TRANSPARENT, 0.0,
			[_gib_mats[key]])


static func disable_dynamic(_node: Node) -> void:
	pass


static func play_at(_name: String, _position: Vector3, _volume := 0.0, _pitch := 1.0) -> void:
	pass
