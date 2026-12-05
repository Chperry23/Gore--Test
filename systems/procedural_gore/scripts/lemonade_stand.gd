class_name LemonadeStand
extends Node3D

## "Keemies Premies": the lemonade stand in the back of the lab. It builds a
## counter, a canopy, a chair and a desk bell, and spawns a second, seated
## dummy (a clone of the target) behind the counter. The bell is rung by
## shooting it: its own script plays the clip found at `audio_path` in full.

@export var dummy_scene: PackedScene
@export var audio_path: String = ""

const BELL_SCRIPT := preload("res://systems/procedural_gore/scripts/lemonade_bell.gd")
const WOOD := Color(0.62, 0.43, 0.25)
const WOOD_LIGHT := Color(0.82, 0.66, 0.44)
const WOOD_DARK := Color(0.42, 0.28, 0.16)
const CANOPY := Color(0.78, 0.22, 0.18)
const SIGN := Color(0.95, 0.90, 0.62)
const BRASS := Color(0.93, 0.76, 0.28)

var _materials: Dictionary = {}
var _bell: Node3D
var _keemie: GoreDummy


func _ready() -> void:
	_build_counter()
	_build_canopy()
	_build_chair()
	_spawn_clone()
	_build_bell()


func _material(color: Color, roughness: float = 0.85) -> StandardMaterial3D:
	var key := color.to_html() + "/" + str(roughness)
	if _materials.has(key):
		return _materials[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	_materials[key] = material
	return material


func _box(
	name: String,
	size: Vector3,
	position: Vector3,
	color: Color,
	parent: Node3D = self
) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.name = name
	instance.mesh = mesh
	instance.position = position
	instance.material_override = _material(color)
	parent.add_child(instance)
	return instance


func _label(
	text: String,
	position: Vector3,
	font_size: int,
	pixel_size: float,
	parent: Node3D = self,
	billboard: bool = true
) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.position = position
	label.font_size = font_size
	label.pixel_size = pixel_size
	label.outline_size = 12
	label.billboard = (
		BaseMaterial3D.BILLBOARD_ENABLED if billboard else BaseMaterial3D.BILLBOARD_DISABLED
	)
	label.modulate = Color(0.22, 0.12, 0.05)
	parent.add_child(label)
	return label


func _build_counter() -> void:
	_box("Counter", Vector3(2.6, 1.0, 0.7), Vector3(0.0, 0.5, 0.0), WOOD)
	_box("CounterTop", Vector3(2.8, 0.06, 0.85), Vector3(0.0, 1.03, 0.02), WOOD_LIGHT)
	_box("Board", Vector3(2.0, 0.42, 0.06), Vector3(0.0, 0.72, 0.37), SIGN)
	_label("KEEMIES PREMIES", Vector3(0.0, 0.72, 0.43), 96, 0.0032, self, false)
	_box("Shelf", Vector3(2.2, 0.05, 0.3), Vector3(0.0, 0.62, -0.42), WOOD_LIGHT)
	# One solid box for the counter and its top: the player cannot walk into
	# the stand, and shots aimed at the counter stop at it. The chair has no
	# collision on purpose: its seat edge would pop the seated ragdoll.
	var body := StaticBody3D.new()
	body.name = "CounterBody"
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.8, 1.06, 0.9)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = Vector3(0.0, 0.53, 0.02)
	body.add_child(collider)
	add_child(body)


func _build_canopy() -> void:
	_box("PostLeft", Vector3(0.08, 2.5, 0.08), Vector3(-1.3, 1.25, -0.15), WOOD_DARK)
	_box("PostRight", Vector3(0.08, 2.5, 0.08), Vector3(1.3, 1.25, -0.15), WOOD_DARK)
	var canopy := _box("Canopy", Vector3(3.0, 0.08, 1.5), Vector3(0.0, 2.55, 0.05), CANOPY)
	canopy.rotation.x = deg_to_rad(-8.0)
	_box("CanopyFront", Vector3(3.0, 0.22, 0.06), Vector3(0.0, 2.45, 0.8), SIGN)
	_label("KEEMIES PREMIES", Vector3(0.0, 2.45, 0.84), 72, 0.0028, self, false)


func _build_chair() -> void:
	_box("Seat", Vector3(0.62, 0.07, 0.55), Vector3(0.0, 0.5, -1.05), WOOD_DARK)
	_box("Back", Vector3(0.62, 0.75, 0.07), Vector3(0.0, 0.9, -1.3), WOOD_DARK)
	for side in [-1.0, 1.0]:
		for depth in [-1.0, 1.0]:
			_box(
				"Leg_%s_%s" % [side, depth],
				Vector3(0.06, 0.5, 0.06),
				Vector3(0.26 * side, 0.25, -1.05 + 0.22 * depth),
				WOOD_DARK
			)


## The clone is a second GoreDummy, seated on the chair behind the counter.
## `pose_seated` rebuilds its hitbox, reset snapshot and ragdoll from the
## seated pose, so a shot or an R reset matches the clone the user sees.
func _spawn_clone() -> void:
	if dummy_scene == null:
		push_warning("Keemies Premies stand has no dummy scene to clone")
		return
	var clone := dummy_scene.instantiate() as GoreDummy
	if clone == null:
		push_warning("Keemies Premies stand needs a GoreDummy scene")
		return
	clone.name = "Keemie"
	clone.position = Vector3(0.0, 0.0, -1.05)
	clone.rotation.y = PI
	add_child(clone)
	_keemie = clone
	clone.pose_seated(0.44)
	clone.target_eliminated.connect(_on_keemie_eliminated)


## Killing the seated clone cuts the bell's clip: the music dies with Keemie.
func _on_keemie_eliminated() -> void:
	_silence_bell(true)


func _silence_bell(silenced: bool) -> void:
	if _bell == null:
		return
	_bell.set("silenced", silenced)
	if _bell.has_method("stop"):
		_bell.call("stop")


## The lab's R reset restores the stand too: the clip stops and Keemie is
## rebuilt from his seated snapshot, ready to be rung at again.
func reset() -> void:
	_silence_bell(false)
	if _keemie != null:
		_keemie.reset_dummy()


func _build_bell() -> void:
	var bell := StaticBody3D.new()
	bell.name = "Bell"
	bell.set_script(BELL_SCRIPT)
	# The stand's export is the single knob when it is set; an empty stand path
	# leaves a scene-set Bell.audio_path alone instead of clearing it.
	if not audio_path.is_empty():
		bell.set("audio_path", audio_path)
	bell.position = Vector3(0.95, 1.06, 0.05)
	add_child(bell)
	_bell = bell
	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = 0.16
	base_mesh.bottom_radius = 0.18
	base_mesh.height = 0.05
	var base := MeshInstance3D.new()
	base.name = "BellBase"
	base.mesh = base_mesh
	base.position = Vector3(0.0, 0.02, 0.0)
	base.material_override = _material(BRASS, 0.3)
	bell.add_child(base)
	var dome_mesh := SphereMesh.new()
	dome_mesh.radius = 0.12
	dome_mesh.height = 0.12
	dome_mesh.is_hemisphere = true
	var dome := MeshInstance3D.new()
	dome.name = "Dome"
	dome.mesh = dome_mesh
	dome.position = Vector3(0.0, 0.04, 0.0)
	dome.material_override = _material(BRASS, 0.2)
	bell.add_child(dome)
	bell.set("dome", dome)
	var shape := SphereShape3D.new()
	shape.radius = 0.16
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = Vector3(0.0, 0.06, 0.0)
	bell.add_child(collider)
	_label("only ring if youre alex", Vector3(0.0, 0.36, 0.0), 44, 0.0013, bell)
