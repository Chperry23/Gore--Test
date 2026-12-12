class_name KeyPickup
extends Area3D
## A dropped elemental key. It hovers, spins and glows in its element's colour,
## then drifts to the player so it cannot be missed in the gore.
##
## Art hook: set `key_scene` on the ElementDef to use an authored model. Until
## then assets/keys/key_placeholder.tscn is used and tinted per element.

const PLACEHOLDER := preload("res://assets/keys/key_placeholder.tscn")
const MAGNET_DELAY := 0.9
const MAGNET_RANGE := 14.0
const KEY_HEIGHT := 0.9

var def: ElementDef
var target: Node3D
var _model: Node3D
var _age := 0.0
var _taken := false


static func spawn(element: ElementDef) -> KeyPickup:
	var pickup := KeyPickup.new()
	pickup.def = element
	pickup.name = "Key_%s" % element.id
	return pickup


## The key's model on its own, for the Keybearer to carry.
static func make_model(element: ElementDef) -> Node3D:
	var model: Node3D
	if element.key_scene != null:
		var art := element.key_scene.instantiate() as Node3D
		model = Node3D.new()
		model.add_child(art)
		# Fit any authored key to the same 0.9 m height and centre it.
		var box := _bounds(art)
		if box.size.y > 0.001:
			var s := KEY_HEIGHT / box.size.y
			art.scale = Vector3.ONE * s
			art.position = -box.get_center() * s
		for anim in art.find_children("*", "AnimationPlayer", true, false):
			var ap := anim as AnimationPlayer
			var list := ap.get_animation_list()
			if not list.is_empty():
				var clip := "Magic" if ap.has_animation("Magic") else String(list[0])
				ap.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
				ap.play(clip)
	else:
		model = PLACEHOLDER.instantiate() as Node3D
		var mat := StandardMaterial3D.new()
		mat.albedo_color = element.tint.lightened(0.2)
		mat.metallic = 0.8
		mat.roughness = 0.25
		mat.emission_enabled = true
		mat.emission = element.glow_color
		mat.emission_energy_multiplier = 2.5
		for node in model.find_children("*", "MeshInstance3D", true, false):
			(node as MeshInstance3D).material_override = mat
	var light := OmniLight3D.new()
	light.light_color = element.light_color
	light.light_energy = 2.0
	light.omni_range = 4.0
	model.add_child(light)
	return model


static func _bounds(root: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		var xf := root.global_transform.affine_inverse() * mi.global_transform if mi.is_inside_tree() else _xf_to(root, mi)
		var b := xf * mi.get_aabb()
		if first:
			out = b
			first = false
		else:
			out = out.merge(b)
	return out


static func _xf_to(root: Node3D, node: Node3D) -> Transform3D:
	var xf := Transform3D()
	var n: Node = node
	while n != null and n != root:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


func _ready() -> void:
	collision_layer = 0
	collision_mask = 2
	monitoring = true
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.9
	shape.shape = sphere
	add_child(shape)
	_model = make_model(def)
	add_child(_model)
	var beam := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.05
	cyl.bottom_radius = 0.35
	cyl.height = 14.0
	beam.mesh = cyl
	var beam_mat := StandardMaterial3D.new()
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	beam_mat.albedo_color = Color(def.glow_color, 0.25)
	beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	beam.material_override = beam_mat
	beam.position = Vector3(0, 6.0, 0)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(beam)
	body_entered.connect(_on_body)
	Sfx.play_at("pickup", global_position, -2.0, 0.7)


func _process(delta: float) -> void:
	_age += delta
	if _model != null:
		_model.rotation.y += delta * 2.2
		_model.position.y = sin(_age * 2.6) * 0.18
	if target == null or not is_instance_valid(target) or _age < MAGNET_DELAY:
		return
	var to := target.global_position + Vector3.UP * 1.0 - global_position
	if to.length() < MAGNET_RANGE:
		global_position += to.normalized() * minf(to.length(), delta * (3.0 + _age * 4.0))


func _on_body(body: Node3D) -> void:
	if _taken or not body is Player:
		return
	_taken = true
	ElementalRun.collect(def, body)
	var fx := CreatureBlood.get_instance()
	if fx != null:
		fx.spray(global_position, Vector3.UP, 40, 2.0, 6.0, 1.5, def.particle_color, 5.0, 1.0)
	queue_free()
