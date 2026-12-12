class_name CreatureAnatomy
extends RefCounted
## Internals for each body plan, built from primitives so every creature in the
## CC0 pack gets organs without authored assets. The Gore--Test anatomy model is
## a human skeleton; these follow the animal instead:
##
##   mammal     ribcage, spine, heart, lungs, liver, stomach, coiled gut (rat)
##   amphibian  no ribs at all: a huge three-lobed liver, balloon lungs, yellow fat
##              bodies, a green-tinged gut, an egg mass and a throat vocal sac (frog)
##   arachnid   dorsal heart tube, book lungs, branching gut, silk glands, venom
##              glands that glow (spider)
##   insect     flight-muscle blocks, silver air sacs and tracheae, gut tube, a
##              glowing venom sac at the sting (wasp)
##
## Positions are in a unit box: x right, y up, z toward the tail, each axis -1..1
## of the torso's half extents. Everything is hidden until the first hole opens.

const SHADER := preload("res://systems/creature_gore/shaders/creature_viscera.gdshader")

static var _materials := {}
static var _sphere: SphereMesh
static var _capsule: CapsuleMesh
static var _torus: TorusMesh
static var _cylinder: CylinderMesh


## Builds the organs under a new node and returns it. `half` is the torso's half
## size in metres; `glow_color` tints ichor organs (blood colour or element).
static func build(kind: String, half: Vector3, blood: Color, blood_glow: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Anatomy"
	var h := half * 0.82
	match kind:
		"layered":
			pass
		"amphibian":
			_amphibian(root, h, blood, blood_glow)
		"arachnid":
			_arachnid(root, h, blood, blood_glow)
		"insect":
			_insect(root, h, blood, blood_glow)
		_:
			_mammal(root, h, blood, blood_glow)
	return root


static func _mammal(root: Node3D, h: Vector3, blood: Color, glow: float) -> void:
	var bone := Color(0.93, 0.89, 0.78)
	# Spine along the back, ribs hooping down from it over the front half.
	for i in 9:
		var z := lerpf(-0.85, 0.85, float(i) / 8.0)
		_organ(root, h, "Vertebra", _cyl(), Vector3(0, 0.78, z), Vector3(0.16, 0.12, 0.16), bone, 0.05, 0.5)
	for i in 6:
		var z := lerpf(-0.7, 0.05, float(i) / 5.0)
		for side in [-1.0, 1.0]:
			var rib := _organ(root, h, "Rib", _tor(), Vector3(side * 0.42, 0.18, z),
				Vector3(0.72, 1.1, 0.12), bone, 0.05, 0.45)
			rib.rotation = Vector3(0, 0, side * 0.25)
	_organ(root, h, "Heart", _sph(), Vector3(0.08, 0.0, -0.42), Vector3(0.3, 0.36, 0.3),
		Color(0.42, 0.03, 0.05), 0.7, 0.15, blood, glow * 0.5, 1.0)
	for side in [-1.0, 1.0]:
		_organ(root, h, "Lung", _sph(), Vector3(side * 0.33, 0.18, -0.38), Vector3(0.38, 0.55, 0.55),
			Color(0.86, 0.45, 0.48), 0.6, 0.3)
	_organ(root, h, "Liver", _sph(), Vector3(0.0, -0.08, -0.02), Vector3(0.95, 0.3, 0.36),
		Color(0.33, 0.05, 0.06), 0.3, 0.12)
	_organ(root, h, "Stomach", _sph(), Vector3(-0.25, -0.05, 0.18), Vector3(0.4, 0.36, 0.4),
		Color(0.8, 0.5, 0.46), 0.5, 0.2)
	_gut(root, h, Vector3(0.0, -0.4, 0.45), Color(0.86, 0.56, 0.52), 6)


static func _amphibian(root: Node3D, h: Vector3, blood: Color, glow: float) -> void:
	var bone := Color(0.85, 0.88, 0.75)
	# Nine vertebrae and the long urostyle; frogs have no ribs to stop a round.
	for i in 6:
		var z := lerpf(-0.75, 0.1, float(i) / 5.0)
		_organ(root, h, "Vertebra", _cyl(), Vector3(0, 0.72, z), Vector3(0.2, 0.14, 0.18), bone, 0.05, 0.5)
	var uro := _organ(root, h, "Urostyle", _cyl(), Vector3(0, 0.66, 0.55), Vector3(0.08, 0.9, 0.08), bone, 0.05, 0.5)
	uro.rotation = Vector3(PI * 0.5, 0, 0)
	# The liver dominates the frog: three dark lobes across the front.
	for lobe in [Vector3(-0.32, 0.0, -0.32), Vector3(0.32, 0.0, -0.32), Vector3(0.0, -0.12, -0.12)]:
		_organ(root, h, "LiverLobe", _sph(), lobe, Vector3(0.52, 0.32, 0.46),
			Color(0.3, 0.09, 0.07), 0.35, 0.1)
	_organ(root, h, "Heart", _sph(), Vector3(0.0, 0.08, -0.62), Vector3(0.24, 0.26, 0.24),
		Color(0.55, 0.06, 0.08), 0.6, 0.12, blood, glow * 0.6, 1.0)
	var conus := _organ(root, h, "Conus", _cyl(), Vector3(0.0, 0.2, -0.75), Vector3(0.07, 0.25, 0.07),
		Color(0.25, 0.3, 0.55), 0.2, 0.15)
	conus.rotation = Vector3(0.9, 0, 0)
	for side in [-1.0, 1.0]:
		# Thin balloon lungs riding high, pale and almost empty.
		_organ(root, h, "Lung", _sph(), Vector3(side * 0.42, 0.32, -0.2), Vector3(0.3, 0.3, 0.55),
			Color(0.98, 0.74, 0.72), 0.8, 0.08)
		# Fat bodies: finger-like yellow-orange lobes.
		for f in 4:
			var finger := _organ(root, h, "FatBody", _cap(), Vector3(side * (0.2 + f * 0.06), -0.05 + f * 0.05, 0.25 + f * 0.08),
				Vector3(0.11, 0.38, 0.11), Color(1.0, 0.72, 0.14), 0.1, 0.25)
			finger.rotation = Vector3(1.2, side * 0.4, 0)
	_gut(root, h, Vector3(0.0, -0.4, 0.22), Color(0.6, 0.62, 0.36), 7)
	# Egg mass: black yolks in glassy, faintly glowing jelly.
	var eggs := Node3D.new()
	eggs.name = "EggMass"
	root.add_child(eggs)
	for e in 16:
		var p := Vector3(randf_range(-0.3, 0.3), randf_range(-0.35, 0.1), randf_range(0.45, 0.8))
		_organ(eggs, h, "Jelly", _sph(), p, Vector3(0.14, 0.14, 0.14), Color(0.75, 0.9, 0.7), 0.0, 0.02,
			blood, maxf(0.3, glow * 0.25), 0.0, 0.0)
		_organ(eggs, h, "Yolk", _sph(), p, Vector3(0.06, 0.06, 0.06), Color(0.03, 0.03, 0.02), 0.0, 0.3)
	# Vocal sac under the throat.
	_organ(root, h, "VocalSac", _sph(), Vector3(0.0, -0.62, -0.78), Vector3(0.55, 0.36, 0.42),
		Color(0.96, 0.86, 0.68), 0.6, 0.06)


static func _arachnid(root: Node3D, h: Vector3, blood: Color, glow: float) -> void:
	var heart := _organ(root, h, "HeartTube", _cap(), Vector3(0.0, 0.62, 0.35), Vector3(0.14, 1.0, 0.14),
		Color(0.8, 0.86, 0.92), 0.6, 0.15, blood, glow * 0.8, 1.0)
	heart.rotation = Vector3(PI * 0.5, 0, 0)
	for side in [-1.0, 1.0]:
		for plate in 6:
			_organ(root, h, "BookLung", _cyl(), Vector3(side * 0.3, -0.45 + plate * 0.035, -0.05),
				Vector3(0.36, 0.02, 0.3), Color(0.72, 0.76, 0.8), 0.2, 0.25, Color.BLACK, 0.0, 0.0, 0.3)
		var venom := _organ(root, h, "VenomGland", _cap(), Vector3(side * 0.18, 0.2, -0.72), Vector3(0.16, 0.42, 0.16),
			Color(0.2, 0.75, 0.25), 0.5, 0.08, Color(0.3, 1.0, 0.35), 2.2, 0.6)
		venom.rotation = Vector3(PI * 0.5, side * 0.3, 0)
	# Branching midgut diverticula fill the abdomen.
	for b in 10:
		var a := float(b) / 10.0 * TAU
		var branch := _organ(root, h, "Diverticulum", _cap(),
			Vector3(cos(a) * 0.4, sin(a) * 0.35, 0.42 + sin(a * 2.0) * 0.1), Vector3(0.12, 0.5, 0.12),
			Color(0.45, 0.38, 0.18), 0.4, 0.2)
		branch.rotation = Vector3(0, 0, a)
	for s in 5:
		_organ(root, h, "SilkGland", _sph(), Vector3(randf_range(-0.2, 0.2), -0.2 + s * 0.08, 0.75),
			Vector3(0.16, 0.16, 0.2), Color(0.98, 0.97, 0.92), 0.0, 0.08, Color.WHITE, 0.15, 0.0, 0.2)
	_organ(root, h, "Muscle", _sph(), Vector3(0.0, 0.0, -0.45), Vector3(0.7, 0.5, 0.45),
		Color(0.7, 0.6, 0.45), 0.4, 0.35)


static func _insect(root: Node3D, h: Vector3, blood: Color, glow: float) -> void:
	# Four flight-muscle blocks pack the thorax.
	for m in [Vector3(-0.22, 0.25, -0.45), Vector3(0.22, 0.25, -0.45),
			Vector3(-0.22, -0.12, -0.45), Vector3(0.22, -0.12, -0.45)]:
		_organ(root, h, "FlightMuscle", _sph(), m, Vector3(0.4, 0.36, 0.5),
			Color(0.9, 0.78, 0.55), 0.55, 0.4)
	var vessel := _organ(root, h, "DorsalVessel", _cap(), Vector3(0, 0.6, 0.2), Vector3(0.08, 1.2, 0.08),
		Color(0.85, 0.7, 0.3), 0.3, 0.15, blood, glow, 1.0)
	vessel.rotation = Vector3(PI * 0.5, 0, 0)
	for side in [-1.0, 1.0]:
		_organ(root, h, "AirSac", _sph(), Vector3(side * 0.35, 0.1, 0.25), Vector3(0.36, 0.4, 0.5),
			Color(0.82, 0.84, 0.88), 0.0, 0.05, Color.BLACK, 0.0, 0.0, 0.75)
		var trachea := _organ(root, h, "Trachea", _cap(), Vector3(side * 0.45, 0.0, -0.05), Vector3(0.04, 1.3, 0.04),
			Color(0.85, 0.86, 0.9), 0.0, 0.1, Color.BLACK, 0.0, 0.0, 0.8)
		trachea.rotation = Vector3(PI * 0.5, 0, side * 0.2)
	_gut(root, h, Vector3(0.0, -0.25, 0.3), Color(0.55, 0.42, 0.2), 4)
	_organ(root, h, "VenomSac", _sph(), Vector3(0.0, -0.1, 0.78), Vector3(0.32, 0.32, 0.38),
		Color(0.85, 0.7, 0.2), 0.3, 0.05, blood, maxf(1.6, glow * 1.4), 0.8)


static func _gut(root: Node3D, h: Vector3, centre: Vector3, color: Color, loops: int) -> void:
	for i in loops:
		var a := float(i) / float(loops) * TAU
		var loop := _organ(root, h, "Gut", _tor(),
			centre + Vector3(cos(a) * 0.28, sin(a * 2.0) * 0.06, sin(a) * 0.22),
			Vector3(0.3, 0.12, 0.3), color, 0.55, 0.16)
		loop.rotation = Vector3(randf_range(-0.6, 0.6), a, randf_range(-0.6, 0.6))


static func _organ(parent: Node3D, h: Vector3, name: String, mesh: Mesh, pos: Vector3, size: Vector3,
		color: Color, vein := 0.5, rough := 0.18, glow_color := Color.BLACK, glow := 0.0,
		throb := 0.0, metallic := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh
	mi.position = pos * h
	mi.scale = size * h.length() * 0.58
	mi.material_override = _material(color, vein, rough, glow_color, glow, throb, metallic)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta(&"organ", true)
	parent.add_child(mi)
	return mi


static func _material(color: Color, vein: float, rough: float, glow_color: Color, glow: float,
		throb: float, metallic: float) -> ShaderMaterial:
	var key := "%s|%.2f|%.2f|%s|%.2f|%.2f|%.2f" % [color.to_html(), vein, rough, glow_color.to_html(), glow, throb, metallic]
	if _materials.has(key):
		return _materials[key]
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("base_color", color)
	m.set_shader_parameter("vein_color", color.darkened(0.6).lerp(Color(0.35, 0.02, 0.08), 0.5))
	m.set_shader_parameter("vein_amount", vein)
	m.set_shader_parameter("roughness_amt", rough)
	m.set_shader_parameter("metallic_amt", metallic)
	m.set_shader_parameter("glow_color", glow_color)
	m.set_shader_parameter("glow", glow)
	m.set_shader_parameter("throb", throb)
	_materials[key] = m
	return m


## A wet flesh material for stumps and cut caps, keyed by colour and glow.
static func flesh_material(color: Color, glow_color: Color, glow: float) -> ShaderMaterial:
	return _material(color, 0.7, 0.15, glow_color, glow * 0.4, 0.4, 0.0)


static func _sph() -> SphereMesh:
	if _sphere == null:
		_sphere = SphereMesh.new()
		_sphere.radius = 0.5
		_sphere.height = 1.0
		_sphere.radial_segments = 12
		_sphere.rings = 6
	return _sphere


static func _cap() -> CapsuleMesh:
	if _capsule == null:
		_capsule = CapsuleMesh.new()
		_capsule.radius = 0.5
		_capsule.height = 2.0
		_capsule.radial_segments = 8
		_capsule.rings = 2
	return _capsule


static func _tor() -> TorusMesh:
	if _torus == null:
		_torus = TorusMesh.new()
		_torus.inner_radius = 0.38
		_torus.outer_radius = 0.5
		_torus.rings = 14
		_torus.ring_segments = 6
	return _torus


static func _cyl() -> CylinderMesh:
	if _cylinder == null:
		_cylinder = CylinderMesh.new()
		_cylinder.top_radius = 0.5
		_cylinder.bottom_radius = 0.5
		_cylinder.height = 1.0
		_cylinder.radial_segments = 8
		_cylinder.rings = 1
	return _cylinder
