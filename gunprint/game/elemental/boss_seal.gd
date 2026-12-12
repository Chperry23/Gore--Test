class_name BossSeal
extends Node3D
## The barrier across a doorway into the boss chamber: a swirling disc with
## one socket per key, lit in that key's colour once it is carried. All three
## lit, the seal fades and the door opens.

const SHADER := preload("res://game/elemental/boss_seal.gdshader")

var _disc: MeshInstance3D
var _mat: ShaderMaterial
var _opened := false
var _fade := 1.0


func setup(door_center: Vector3, axis: Vector3) -> void:
	position = door_center + Vector3(0, 1.7, 0) + axis * 0.15
	look_at(global_position + axis, Vector3.UP)
	_disc = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(3.6, 3.6)
	_disc.mesh = quad
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_disc.material_override = _mat
	_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_disc)
	var light := OmniLight3D.new()
	light.light_color = Color(0.85, 0.75, 1.0)
	light.light_energy = 1.6
	light.omni_range = 5.0
	light.position = Vector3(0, 0, -0.6)
	add_child(light)
	ElementalRun.events.changed.connect(_refresh)
	_refresh()


func _exit_tree() -> void:
	if ElementalRun.events.changed.is_connected(_refresh):
		ElementalRun.events.changed.disconnect(_refresh)


func _refresh() -> void:
	if _mat == null:
		return
	var colors := PackedColorArray()
	var lit := PackedFloat32Array()
	for i in 3:
		var def: ElementDef = ElementalRun.key_elements[i] if i < ElementalRun.key_elements.size() else null
		colors.append(def.glow_color if def != null else Color.GRAY)
		lit.append(1.0 if ElementalRun.has_key(def) else 0.0)
	_mat.set_shader_parameter("socket_color", colors)
	_mat.set_shader_parameter("socket_lit", lit)
	if ElementalRun.has_all_keys() and not _opened:
		_opened = true
		Sfx.play_at("floor_transition", global_position, -4.0, 1.3)


func _process(delta: float) -> void:
	if _opened and _mat != null:
		_fade = maxf(0.0, _fade - delta * 0.6)
		_mat.set_shader_parameter("open", 1.0 - _fade)
		if _fade <= 0.0:
			queue_free()
