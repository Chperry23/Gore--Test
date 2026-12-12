@tool
class_name RoomKitPiece
extends Node3D
## One draggable piece for the room workshop palette.
##
## The exported fields are the only data that gets saved: the stone body, prop
## mesh and spawn ring are generated preview children with no owner, so they show
## in the editor without ever being baked into the prefab or the workshop scene.
##
## The piece is deliberately a preview, not a second runtime builder. The
## blueprint stores the fields, and RoomDressing rebuilds the real collider and
## reservations from them when the room loads.
##
## See docs/11-editor-guide.md for the workshop walkthrough.

enum Kind { SLAB, DECK, RAMP, STAIR, PROP, KAYKIT, SPAWN }

const ZONE := 0
## Same ceiling fit as RoomDressing: a kit prop taller than this is scaled down
## so it cannot grow through the 5 m shell.
const PROP_MAX_HEIGHT := 2.6
const PROP_TINT := Color(0.46, 0.32, 0.19)
const ARROW_COLOR := Color(0.35, 0.8, 1.0)

@export var kind := Kind.SLAB:
	set(value):
		kind = value
		_rebuild_soon()
## Slab/deck footprint, and the width of a ramp or stair in `size.x`.
@export var size := Vector2(4.0, 4.0):
	set(value):
		size = value
		_rebuild_soon()
## Top surface height above the floor.
@export var height := 0.45:
	set(value):
		height = value
		_rebuild_soon()
## Horizontal length of a ramp or stair.
@export var run := 4.0:
	set(value):
		run = value
		_rebuild_soon()
## DungeonKit model for a PROP piece.
@export var model := "Crate":
	set(value):
		model = value
		_rebuild_soon()
## Authored KayKit prefab id for a KAYKIT piece.
@export_enum("brazier", "banner", "barrel") var scene_id := "brazier":
	set(value):
		scene_id = value
		_rebuild_soon()


func _ready() -> void:
	rebuild()


func _rebuild_soon() -> void:
	if is_inside_tree():
		rebuild.call_deferred()


## The prefab root is bare, so every child is a generated preview. Clearing all
## of them keeps a property change from stacking a second stair under the first.
func rebuild() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	if not is_inside_tree():
		return
	match kind:
		Kind.SLAB:
			PlatformKit.slab(self, null, Vector2.ZERO, size, height, ZONE)
		Kind.DECK:
			PlatformKit.deck(self, null, Vector2.ZERO, size, height, ZONE)
		Kind.RAMP:
			PlatformKit.ramp(self, null, Vector3.ZERO, Vector3.FORWARD, run,
				size.x, height, ZONE)
			_add_direction_arrow()
		Kind.STAIR:
			PlatformKit.stair_run(self, null, Vector3.ZERO, Vector3.FORWARD, run,
				size.x, height, ZONE)
			_add_direction_arrow()
		Kind.PROP:
			_add_prop()
		Kind.KAYKIT:
			_add_kaykit()
		Kind.SPAWN:
			_add_spawn_marker()


## A flat cyan arrow on the floor to the right of the piece, pointing along the
## same local +Z the blueprint bakes as its direction.
func _add_direction_arrow() -> void:
	var vertices := PackedVector3Array([
		Vector3(-0.06, 0.0, 0.0), Vector3(0.06, 0.0, 0.0),
		Vector3(0.06, 0.0, 0.55), Vector3(-0.06, 0.0, 0.55),
		Vector3(-0.2, 0.0, 0.55), Vector3(0.2, 0.0, 0.55),
		Vector3(0.0, 0.0, 0.95),
	])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3, 4, 5, 6])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := StandardMaterial3D.new()
	material.albedo_color = ARROW_COLOR
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var arrow := MeshInstance3D.new()
	arrow.name = "Direction"
	arrow.mesh = mesh
	arrow.material_override = material
	arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	arrow.position = Vector3(size.x * 0.5 + 0.45, 0.04, 0.0)
	add_child(arrow)


## Same AABB anchoring and height fit as RoomDressing._add_prop, so what the
## palette shows is where the runtime prop will stand.
func _add_prop() -> void:
	var mesh := DungeonKit.mesh(model)
	if mesh == null:
		push_warning("[RoomKitPiece] missing kit model '%s'" % model)
		return
	var aabb := mesh.get_aabb()
	var fit := minf(1.0, PROP_MAX_HEIGHT / maxf(aabb.size.y, 0.01))
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = DungeonMaterials.prop_material(model,
		PROP_TINT, 0.8, ZONE)
	instance.position = Vector3(
		-aabb.get_center().x * fit,
		-aabb.position.y * fit,
		-aabb.get_center().z * fit)
	instance.scale = Vector3.ONE * fit
	add_child(instance)


func _add_kaykit() -> void:
	var path := "res://scenes/props/kaykit_%s.tscn" % scene_id
	if not ResourceLoader.exists(path):
		push_warning("[RoomKitPiece] missing KayKit prefab '%s'" % path)
		return
	var packed := load(path) as PackedScene
	if packed == null:
		return
	var piece := packed.instantiate() as Node3D
	piece.name = scene_id.capitalize()
	add_child(piece)


## A red floor ring, not a collider: the marker is data for the baker and must
## never block the author while they arrange the room.
func _add_spawn_marker() -> void:
	var ring := MeshInstance3D.new()
	ring.name = "SpawnRing"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.55
	torus.rings = 24
	torus.ring_segments = 8
	ring.mesh = torus
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.95, 0.25, 0.18)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = material
	ring.position = Vector3(0.0, 0.05, 0.0)
	add_child(ring)
	var label := Label3D.new()
	label.text = "spawn"
	label.font_size = 48
	label.pixel_size = 0.005
	label.modulate = Color(1.0, 0.5, 0.4)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = Vector3(0.0, 0.5, 0.0)
	add_child(label)
