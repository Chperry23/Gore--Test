class_name GoreGunWall
extends Node3D

## The rack behind the player's spawn: a steel and wood plate on the +Z wall
## holding the four weapons the lab can hand you. It builds its own frame,
## pegs, name plates and display models procedurally (like LemonadeStand), so
## the room only needs to instance it and give it the model scenes and names.
##
## The display models never collide; a shot at the wall hits the backing plate
## and the player cannot walk through it. `slot_under_aim` is what an `E` press
## uses to take the gun you are looking at, and the same four slots are on the
## 1-4 keys anywhere in the room.

@export var display_models: Array[PackedScene] = []
@export var display_names: PackedStringArray = PackedStringArray()
@export_range(0.2, 2.5, 0.05) var display_scale: float = 1.25
## The grenade model is a small hand-held piece, so it is displayed larger to
## read at the same distance as a rifle.
@export var display_scales: PackedFloat32Array = PackedFloat32Array(
	[1.25, 1.25, 3.2, 1.7]
)
@export_range(0.5, 5.0, 0.05) var slot_spacing: float = 0.78
@export_range(0.5, 3.0, 0.05) var slot_height: float = 1.36
@export_range(0.3, 5.0, 0.1) var pick_distance: float = 3.8
@export_range(0.0, 89.0, 1.0) var pick_angle_degrees: float = 44.0

const STEEL := Color(0.17, 0.18, 0.19)
const STEEL_LIGHT := Color(0.31, 0.32, 0.34)
const WOOD := Color(0.44, 0.30, 0.19)
const WOOD_LIGHT := Color(0.60, 0.44, 0.28)
const SIGN := Color(0.93, 0.88, 0.72)
const BRASS := Color(0.82, 0.65, 0.30)

var _materials: Dictionary = {}
var _slot_positions: Array[Vector3] = []


func _ready() -> void:
	_build_frame()
	_build_slots()
	_build_collider()


func _material(color: Color, roughness: float = 0.7, metallic: float = 0.0) -> StandardMaterial3D:
	var key := "%s/%s/%s" % [color.to_html(), roughness, metallic]
	if _materials.has(key):
		return _materials[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	_materials[key] = material
	return material


func _box(
	name: String,
	size: Vector3,
	position: Vector3,
	color: Color,
	roughness: float = 0.7,
	metallic: float = 0.0
) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.name = name
	instance.mesh = mesh
	instance.position = position
	instance.material_override = _material(color, roughness, metallic)
	add_child(instance)
	return instance


func _label(text: String, position: Vector3) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.position = position
	label.font_size = 44
	label.pixel_size = 0.0022
	label.outline_size = 10
	label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	# The rack faces the room from the +Z wall, so its readable side is -Z.
	label.rotation.y = PI
	label.modulate = SIGN
	label.no_depth_test = false
	add_child(label)
	return label


func _build_frame() -> void:
	# Backing plate and its wooden shadow board. The plate is at the local
	# origin, so the room can place this node against the +Z wall.
	_box("BackPlate", Vector3(3.3, 1.44, 0.10), Vector3(0.0, 1.32, 0.0), STEEL, 0.52, 0.42)
	_box("WoodBoard", Vector3(3.02, 1.20, 0.04), Vector3(0.0, 1.32, -0.05), WOOD, 0.8)
	for row in 3:
		_box(
			"Slat_%d" % row,
			Vector3(2.9, 0.05, 0.03),
			Vector3(0.0, 0.94 + 0.20 * row, -0.08),
			WOOD_LIGHT,
			0.8
		)
	for side in [-1.0, 1.0]:
		_box(
			"Post_%s" % side,
			Vector3(0.10, 1.6, 0.14),
			Vector3(1.57 * side, 1.30, -0.02),
			STEEL_LIGHT,
			0.4,
			0.6
		)
	_box("TopRail", Vector3(3.16, 0.09, 0.12), Vector3(0.0, 2.06, -0.03), STEEL_LIGHT, 0.4, 0.6)
	_box("BottomRail", Vector3(3.16, 0.10, 0.12), Vector3(0.0, 0.54, -0.03), STEEL_LIGHT, 0.4, 0.6)
	var header := _label("WEAPONS", Vector3(0.0, 2.30, -0.12))
	header.font_size = 58
	header.pixel_size = 0.0026
	_label("take one with  E      or press  1 - 4", Vector3(0.0, 2.14, -0.12)).font_size = 30


func _build_slots() -> void:
	var count := maxi(display_models.size(), display_names.size())
	if count <= 0:
		return
	var first := -slot_spacing * float(count - 1) * 0.5
	for slot in count:
		# The rack faces -Z, so a positive local X is the viewer's left. Slot 1
		# must read left to right from the room, not backwards from the code.
		var x := -first - slot_spacing * float(slot)
		var slot_local := Vector3(x, slot_height, -0.10)
		_slot_positions.append(slot_local)
		# The peg is a short horizontal bar the display piece sits on.
		var peg_mesh := CylinderMesh.new()
		peg_mesh.top_radius = 0.020
		peg_mesh.bottom_radius = 0.020
		peg_mesh.height = 0.30
		var peg := MeshInstance3D.new()
		peg.name = "Peg_%d" % slot
		peg.mesh = peg_mesh
		peg.position = slot_local + Vector3(0.0, -0.12, -0.06)
		peg.rotation_degrees = Vector3(0.0, 0.0, 90.0)
		peg.material_override = _material(BRASS, 0.32, 0.72)
		add_child(peg)
		if slot < display_models.size() and display_models[slot] != null:
			_build_display(slot, slot_local)
		if slot < display_names.size():
			_label(display_names[slot], Vector3(x, slot_height + 0.47, -0.14)).font_size = 40


func _build_display(slot: int, slot_local: Vector3) -> void:
	var scene := display_models[slot]
	var holder := Node3D.new()
	holder.name = "Display_%d" % slot
	add_child(holder)
	# Lay the piece flat on the board: its barrel runs along the board (+X) and
	# its flat side faces the room (-Z). The basis columns are the model's
	# axes in this holder's space.
	holder.basis = Basis(Vector3(0.0, 0.0, -1.0), Vector3(0.0, 1.0, 0.0), Vector3(1.0, 0.0, 0.0))
	var scale := display_scale
	if slot < display_scales.size():
		scale = display_scales[slot]
	holder.scale = Vector3.ONE * scale
	holder.position = slot_local
	var display := scene.instantiate()
	if display == null:
		return
	holder.add_child(display)
	# The pack's pieces are authored around the grip, not the middle of the
	# gun, so centre the model on its own bounds or half of every rifle hangs
	# off one side of its peg. The holder basis already keeps the model's +Y up
	# and turns its barrel along the board; no extra roll is needed.
	var bounds := _model_aabb(display)
	if bounds.size.length_squared() > 0.000001:
		display.position = -bounds.get_center()


func _model_aabb(root: Node3D) -> AABB:
	var found := false
	var bounds := AABB()
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		if instance == null or instance.mesh == null:
			continue
		var box := instance.mesh.get_aabb()
		if found:
			bounds = bounds.merge(box)
		else:
			bounds = box
			found = true
	return bounds


func _build_collider() -> void:
	var body := StaticBody3D.new()
	body.name = "RackBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := BoxShape3D.new()
	shape.size = Vector3(3.3, 1.6, 0.22)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = Vector3(0.0, 1.30, -0.06)
	body.add_child(collider)
	add_child(body)


## Slot under the crosshair, or -1. The player has to be near the wall and
## looking at it; this is the same public function the room's E handler uses.
func slot_under_aim(camera: Camera3D) -> int:
	if camera == null or _slot_positions.is_empty():
		return -1
	var forward := -camera.global_transform.basis.z
	var eye := camera.global_position
	var best := -1
	var best_score := 0.0
	var minimum_facing := cos(deg_to_rad(pick_angle_degrees))
	for slot in _slot_positions.size():
		var point := to_global(_slot_positions[slot] + Vector3(0.0, 0.0, -0.14))
		var offset := point - eye
		var distance := offset.length()
		if distance > pick_distance or distance < 0.001:
			continue
		var facing := forward.dot(offset / distance)
		if facing < minimum_facing:
			continue
		var score := facing - distance * 0.06
		if score > best_score:
			best_score = score
			best = slot
	return best
