class_name PackProp
extends Node3D
## Fits an imported pack mesh to a real-world size for a gameplay prop.
##
## The Polygonal pack is authored at roughly 5x scale and every mesh runs along
## its own Z axis, so a raw GLB cannot be dropped into a hand or a pickup at a
## fixed node scale. This runs once at load: measure the mesh, scale the longest
## axis to [member target_length], put it at the root origin, and optionally
## leave one end of the Z axis at the origin so a held knife hangs from its grip
## instead of being balanced through its middle.

@export var target_length := 0.12
## One explicit surface for the whole prop. Pack imports ship a flat near-white
## material that disappears against the bright dungeon floor, so a grenade and
## knife carry their own steel/olive instead of inheriting the scene light.
@export var material: Material
## 0 centres the mesh, 1 puts its +Z end at the root, -1 its -Z end.
@export_enum("Centre:0", "+Z end:1", "-Z end:-1") var handle_end := 0
@export var model_path: NodePath = ^"Model"


func _ready() -> void:
	var model := get_node_or_null(model_path) as Node3D
	if model == null:
		return
	var box := GunAssembler.visual_bounds(model, Transform3D.IDENTITY)
	if box.size == Vector3.ZERO:
		return
	# The pack is not consistent about which axis a prop runs along: the knife
	# is authored upright (longest axis Y), the gun parts along Z. Turn the
	# longest axis onto Z before fitting, so a hand pose and the grip-end shift
	# mean the same thing for every prop.
	var axis := _long_axis(box.size)
	if axis != 2:
		var turn := Basis(Vector3.RIGHT, PI * 0.5) if axis == 1 else Basis(Vector3.UP, PI * 0.5)
		model.transform = Transform3D(turn, Vector3.ZERO) * model.transform
		box = GunAssembler.visual_bounds(model, Transform3D.IDENTITY)
	var longest := maxf(box.size.x, maxf(box.size.y, box.size.z))
	if longest <= 0.0001:
		return
	var fit := target_length / longest
	var offset := -box.get_center() * fit
	if handle_end > 0:
		# +Z end at the root: move the centre back by half the fitted length.
		offset.z -= box.size.z * fit * 0.5
	elif handle_end < 0:
		offset.z += box.size.z * fit * 0.5
	# Pre-multiply so this stays correct for a GLB whose root already carries a
	# scale or rotation: fit in the prop's own space, never the mesh's.
	model.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * fit), offset) * model.transform
	_apply_material(model)


func _apply_material(node: Node) -> void:
	if material == null:
		return
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		(node as MeshInstance3D).material_override = material
	for child in node.get_children():
		_apply_material(child)


static func _long_axis(size: Vector3) -> int:
	if size.y >= size.x and size.y >= size.z:
		return 1
	if size.x >= size.y and size.x >= size.z:
		return 0
	return 2
