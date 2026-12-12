extends Node
## Gun anatomy probe: the capture pass that makes the gun judgeable.
##
##   ./tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . --resolution 1600x900 \
##       res://tools/gun_anatomy_probe.tscn
##
## One run writes the evidence sheets plus a machine-readable readout, all from
## the real `GunAssembler`, so the pictures and the game cannot disagree:
##
##   screenshots/gun_parts_sheet.png     every part, side view, on its 5 cm grid
##   screenshots/gun_parts_3q.png        the same parts at 3/4
##   screenshots/gun_builds_side.png     every fixture build at 1:1 with a real-gun
##                                       silhouette behind each one
##   screenshots/gun_held_*.png          the same builds in the player's hands
##   screenshots/gun_anatomy.json        every measurement, with pass bands
##
## Each PNG also gets a `_view.jpg` capped at 1280 px wide. That is deliberate:
## the project's 720p PNGs run about 1 MB, which is larger than a review tool can
## attach, so the view copy is the file that actually gets looked at.
##
## The probe exits non-zero when a measurement leaves its band. The bands are the
## researched real-world proportions in `docs/14-gun-anatomy-reference.md`, not
## opinions: a barrel must not be fatter than the receiver it screws into, a
## handguard rail must line up with the receiver rail, an iron sight plane sits
## 66 mm over the bore, and so on.

const OUT := "res://screenshots"
const CELL := 0.05
const SHEET_SIZE := Vector2i(1920, 1080)
const VIEW_WIDTH := 1280
const GunMaterialContract := preload("res://game/player/gun_material_contract.gd")
const Fixtures := preload("res://tools/gun_test_fixtures.gd")

## Bands, in millimetres or ratios. Keep these in sync with docs/14.
const BARREL_RECEIVER_RATIO_MAX := 0.55
const RAIL_STEP_MM := 1.0
const HANDGUARD_CLEARANCE_MM := 6.0
const SIGHT_PLANE_MM := 66.0
const SIGHT_PLANE_TOLERANCE_MM := 8.0
## A front and a rear sight must agree with each other, not just with the band.
const SIGHT_PAIR_MM := 1.0
## Underside of the optic housing relative to the bore: the rail is at 48 mm, so
## anything above ~42 mm is clamped to the rail instead of hanging into the receiver.
const SIGHT_BOTTOM_CLEAR_MM := 42.0
const OPTIC_HEIGHT_MAX_MM := 62.0
const GRIP_ANGLE_MIN := 15.0
const GRIP_ANGLE_MAX := 30.0
# Length of pull is measured on the assembled gun, and the build bed caps
# overall length: a 14-cell 12ga is ~0.45 m where the real gun is ~1.0 m. The
# band is scaled to that budget instead of the real 343 mm.
const LOP_MIN_MM := 150.0
const LOP_MAX_MM := 260.0
const BRAKE_LENGTH_MIN_MM := 40.0
const BRAKE_LENGTH_MAX_MM := 90.0
const BRAKE_OD_MAX_MM := 45.0
const CAN_OD_MIN_MM := 33.0
const CAN_OD_MAX_MM := 48.0
const HANDGUARD_COVERAGE_MIN := 0.60
const GAP_MAX_MM := 0.5
const CELL_OVERFLOW_MM := 2.0
const RIFLE_GRID_LENGTH := 0.55
const RIFLE_SCALE_MIN := 0.85
const PISTOL_SCALE_MIN := 0.95

var catalog: Array[PartDef] = []
var filaments: Array[FilamentDef] = []
var checks: Array[Dictionary] = []
var failures := 0
var measurements := {}


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	catalog = Fixtures.catalog()
	filaments = _load_dir("res://data/filaments")
	if catalog.is_empty():
		printerr("[anatomy] no parts found")
		get_tree().quit(1)
		return
	print("=== GUN ANATOMY PROBE === %d parts" % catalog.size())
	await _parts_sheet(false)
	await _parts_sheet(true)
	await _builds_sheet()
	await _sights_closeup()
	await _held_shots()
	_check_part_orientation()
	_measure_all()
	_write_report()
	print("=== %d checks, %d failures ===" % [checks.size(), failures])
	get_tree().quit(0 if failures == 0 else 1)


# ---------------------------------------------------------------- sheets

## Laid out as a grid of stages rendered by one orthographic camera. A single
## frame per sheet keeps the whole pass to a few seconds and makes every part
## comparable at the same scale.
func _parts_sheet(three_quarter: bool) -> void:
	var stage := _stage()
	var world := _world(stage)
	var columns := 6
	var cell := Vector2(0.34, 0.22)
	var rows := ceili(float(catalog.size()) / float(columns))
	for index in catalog.size():
		var part := catalog[index]
		var column := index % columns
		var row := index / columns
		var origin := Vector3(
			(column - (columns - 1) * 0.5) * cell.x,
			((rows - 1) * 0.5 - row) * cell.y,
			0.0)
		_add_part_stage(world, part, origin, three_quarter)
	var camera := _camera(stage, rows * cell.y * 1.14)
	if three_quarter:
		camera.position = Vector3(0.0, 1.4, 3.0)
		camera.look_at(Vector3(0.0, 0.0, 0.0), Vector3.UP)
	await _capture(stage.get_node("Viewport") as SubViewport,
		"gun_parts_3q" if three_quarter else "gun_parts_sheet")
	stage.queue_free()


func _add_part_stage(stage: Node, part: PartDef, origin: Vector3, three_quarter: bool) -> void:
	var root := Node3D.new()
	root.name = "Stage_%s" % part.id
	root.position = origin
	root.rotation_degrees = Vector3(0.0, -35.0 if three_quarter else 0.0, 0.0)
	stage.add_child(root)
	var grid := _grid_lines(part)
	root.add_child(grid)
	var holder := Node3D.new()
	holder.name = "Visual"
	root.add_child(holder)
	if part.visual_scene != null:
		var visual := part.visual_scene.instantiate()
		if visual is Node3D:
			GunMaterialContract.prepare(visual)
			holder.add_child(visual)
			GunFit.fit_visual(visual as Node3D, part)
		else:
			visual.free()
	var label := Label3D.new()
	label.text = "%s\n%d cells%s" % [part.id, part.cell_area(),
		"  %.0fmm deep" % (GunFit.part_depth(part) * 1000.0)
			if not is_equal_approx(GunFit.part_depth(part), 0.05) else ""]
	label.font_size = 30
	label.pixel_size = 0.00030
	label.modulate = Color(0.92, 0.95, 1.0)
	label.outline_size = 8
	label.outline_modulate = Color(0.02, 0.03, 0.05)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = Vector3(0.0, 0.088, 0.0)
	label.no_depth_test = true
	root.add_child(label)


## Eleven builds at true print metres. The faint plate behind each is a 1:1 AR-15
## profile, so "how do ours look against a real one" is one picture, not an
## argument.
func _builds_sheet() -> void:
	var stage := _stage()
	var world := _world(stage)
	var builds := [
		["starter 9mm", Fixtures.starter_9mm()],
		["compact 9mm", _compact()],
		["12ga", Fixtures.stocked_12ga()],
		["9mm drum", _drum()],
		["long rifle 20x8", Fixtures.long_20x8()],
		["9mm irons", Fixtures.irons_9mm()],
		["5.56 rifle", Fixtures.rifle_556()],
		[".308 siege", Fixtures.sniper_308()],
		["9mm revolver", Fixtures.revolver_9mm()],
		["9mm + RPG", Fixtures.rpg_launcher()],
		["twin 9mm", Fixtures.twin_9mm()],
	]
	var columns := 3
	var cell := Vector2(1.35, 0.62)
	for index in builds.size():
		var column := index % columns
		var row := index / columns
		var origin := Vector3(
			(column - (columns - 1) * 0.5) * cell.x,
			((1 - row) * 0.5) * cell.y,
			0.0)
		var holder := GunAssembler.assemble(builds[index][1], catalog, filaments,
			{"view_space": false})
		holder.position = origin
		world.add_child(holder)
		_add_reference_plate(world, origin, holder)
		_add_ruler(world, origin)
		var label := Label3D.new()
		label.text = builds[index][0]
		label.font_size = 30
		label.pixel_size = 0.00032
		label.modulate = Color(0.92, 0.95, 1.0)
		label.outline_size = 8
		label.outline_modulate = Color(0.02, 0.03, 0.05)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position = origin + Vector3(0.0, 0.19, 0.0)
		label.no_depth_test = true
		world.add_child(label)
	var camera := _camera(stage, 2.6)
	camera.position = Vector3(0.0, 0.0, 3.0)
	await _capture(stage.get_node("Viewport") as SubViewport, "gun_builds_side")
	stage.queue_free()


## A 1:1 side profile of an AR-15 at 1 mm per pixel, drawn once and reused. It
## is a reference proportion plate, not a claim about the game's art: bore at
## y=0, butt at the left, muzzle at the right.
func _add_reference_plate(stage: Node, origin: Vector3, holder: Node3D) -> void:
	var image := _ar15_profile()
	if image == null:
		return
	var texture := ImageTexture.create_from_image(image)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_texture = texture
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = false
	var quad := QuadMesh.new()
	quad.size = Vector2(image.get_width() / 1000.0, image.get_height() / 1000.0)
	var plate := MeshInstance3D.new()
	plate.name = "ReferenceAR15"
	plate.mesh = quad
	plate.material_override = material
	plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var box := GunAssembler.visual_bounds(holder)
	# Align the reference muzzle with the build's muzzle and the bores together.
	plate.position = Vector3(box.end.x - quad.size.x, 0.0, -0.06)
	stage.add_child(plate)


func _ar15_profile() -> Image:
	var width := 980
	var height := 300
	var image := Image.create(width, height, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	var ink := Color(0.62, 0.74, 0.9, 0.20)
	# x is metres from the butt, y is metres from the bore; 1 mm per pixel.
	var origin := Vector2(10.0, 60.0)
	var px := func(x_m: float, y_m: float) -> Vector2:
		return Vector2(origin.x + x_m * 1000.0, origin.y - y_m * 1000.0)
	var rect := func(x0: float, y0: float, x1: float, y1: float) -> void:
		var a: Vector2 = px.call(x0, y0)
		var b: Vector2 = px.call(x1, y1)
		var from := Vector2i(int(minf(a.x, b.x)), int(minf(a.y, b.y)))
		var to := Vector2i(int(maxf(a.x, b.x)), int(maxf(a.y, b.y)))
		image.fill_rect(Rect2i(from, to - from), ink)
	# Buffer tube, stock, receiver, handguard, barrel, sight line.
	rect.call(0.02, -0.03, 0.05, 0.03)            # buttpad
	rect.call(0.05, -0.025, 0.14, 0.025)          # stock body
	rect.call(0.14, 0.0, 0.18, 0.028)             # buffer tube / castle nut
	rect.call(0.18, -0.012, 0.40, 0.030)          # upper receiver
	rect.call(0.18, -0.050, 0.32, -0.012)         # lower receiver
	rect.call(0.20, -0.190, 0.285, -0.050)        # magazine
	rect.call(0.40, -0.028, 0.62, 0.028)          # handguard
	rect.call(0.62, -0.010, 0.925, 0.010)         # barrel
	rect.call(0.925, -0.012, 0.965, 0.012)        # muzzle device
	rect.call(0.24, 0.030, 0.33, 0.060)           # optic
	rect.call(0.60, 0.028, 0.615, 0.066)          # front sight post
	# Grip: rearward rake, drawn as a filled parallelogram.
	var grip_top := Vector2(0.19, -0.050)
	var grip_bottom := Vector2(0.235, -0.170)
	var half := 0.018
	for step in 60:
		var t := step / 59.0
		var centre := grip_top.lerp(grip_bottom, t)
		rect.call(centre.x - half, centre.y, centre.x + half, centre.y - 0.003)
	return image


func _add_ruler(stage: Node, origin: Vector3) -> void:
	var mesh := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(0.75, 0.82, 0.95, 0.75)
	var base_y := -0.13
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, material)
	for step in 11:
		var x := step * 0.01
		var tall := 0.012 if step % 5 == 0 else 0.007
		mesh.surface_add_vertex(origin + Vector3(x, base_y, -0.05))
		mesh.surface_add_vertex(origin + Vector3(x, base_y + tall, -0.05))
	mesh.surface_add_vertex(origin + Vector3(0.0, base_y, -0.05))
	mesh.surface_add_vertex(origin + Vector3(0.10, base_y, -0.05))
	mesh.surface_end()
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stage.add_child(instance)


func _grid_lines(part: PartDef) -> MeshInstance3D:
	var footprint := Vector2i(maxi(1, part.footprint.x), maxi(1, part.footprint.y))
	var width := footprint.x * CELL
	var height := footprint.y * CELL
	var depth := GunFit.part_depth(part)
	var z := -depth * 0.5 - 0.004
	var vertices := PackedVector3Array()
	var x := -width * 0.5
	while x <= width * 0.5 + 0.0001:
		vertices.append(Vector3(x, -height * 0.5, z))
		vertices.append(Vector3(x, height * 0.5, z))
		x += CELL
	var y := -height * 0.5
	while y <= height * 0.5 + 0.0001:
		vertices.append(Vector3(-width * 0.5, y, z))
		vertices.append(Vector3(width * 0.5, y, z))
		y += CELL
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(0.32, 0.52, 0.8, 0.55)
	mesh.surface_set_material(0, material)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


## The builds sheet draws the iron-sight pair a dozen pixels tall. This is the
## same assembled gun at a few pixels per millimetre, so "do the sights read as
## sights" is a picture and not a claim.
func _sights_closeup() -> void:
	var stage := _stage()
	var world := _world(stage)
	var holder := GunAssembler.assemble(Fixtures.irons_9mm(), catalog, filaments,
		{"view_space": false})
	world.add_child(holder)
	var map := BuildValidator.catalog_map(catalog)
	var pair := AABB()
	var found := false
	for slot in GunAssembler.placement_nodes(holder):
		var id: StringName = slot.get_meta(&"part_id", &"")
		if id != &"sight_front" and id != &"sight_rear":
			continue
		var box := GunAssembler.visual_bounds(slot)
		pair = pair.merge(box) if found else box
		found = true
	if not found:
		printerr("[anatomy] no iron sights in the close-up build")
		stage.queue_free()
		return
	var focus := pair.get_center()
	var camera := _camera(stage, 0.2)
	camera.size = maxf(pair.size.y * 5.0, (pair.size.x + 0.12) / 1.7778)
	# Show the pair as the player sees them on the rail, not edge-on: the front
	# post and the open rear aperture are the point of this sheet.
	camera.position = focus + Vector3(0.5, 0.18, 0.8)
	camera.look_at(focus, Vector3.UP)
	print("  iron sights %.0fmm apart on the rail" % (pair.size.x * 1000.0))
	await _capture(stage.get_node("Viewport") as SubViewport, "gun_sights_closeup")
	stage.queue_free()


## Geometry orientation is easy to regress with a single Euler tweak. These
## checks pin the two things a player reads immediately: the front sight is a
## post flanked left/right, the rear sight is an open aperture facing the bore,
## and the drum's axis runs down the gun instead of across it.
func _check_part_orientation() -> void:
	var front := (load("res://scenes/parts/sight_front.tscn") as PackedScene).instantiate()
	var ear_left := front.get_node_or_null("EarLeft") as Node3D
	var ear_right := front.get_node_or_null("EarRight") as Node3D
	var post := front.get_node_or_null("Post") as Node3D
	_check("front sight ears straddle the post", ear_left != null and ear_right != null
		and ear_left.position.z < -0.006 and ear_right.position.z > 0.006,
		"ear z %.3f / %.3f" % [ear_left.position.z if ear_left != null else 0.0,
			ear_right.position.z if ear_right != null else 0.0])
	_check("front sight keeps a centred post", post != null and absf(post.position.z) < 0.001,
		"post z %.3f" % (post.position.z if post != null else 999.0))
	var post_top := -INF
	if post is MeshInstance3D and post.mesh != null:
		post_top = post.position.y + post.mesh.get_aabb().end.y
	var ear_top := -INF
	if ear_left is MeshInstance3D and ear_left.mesh != null:
		ear_top = ear_left.position.y + ear_left.mesh.get_aabb().end.y
	_check("front post rises above its ears", post_top > ear_top + 0.002,
		"post %.3f vs ear %.3f" % [post_top, ear_top])
	front.free()

	var rear := (load("res://scenes/parts/sight_rear.tscn") as PackedScene).instantiate()
	var aperture := rear.get_node_or_null("Aperture") as MeshInstance3D
	var wing_left := rear.get_node_or_null("WingLeft") as Node3D
	var wing_right := rear.get_node_or_null("WingRight") as Node3D
	var aperture_axis := Vector3.UP
	if aperture != null:
		aperture_axis = (aperture.basis * Vector3.UP).normalized()
	_check("rear aperture faces down the bore", aperture != null
		and aperture.mesh is TorusMesh and absf(aperture_axis.dot(Vector3.RIGHT)) > 0.9,
		"axis %s" % str(aperture_axis))
	_check("rear sight wings flank the aperture", wing_left != null and wing_right != null
		and wing_left.position.z < -0.01 and wing_right.position.z > 0.01,
		"wing z %.3f / %.3f" % [wing_left.position.z if wing_left != null else 0.0,
			wing_right.position.z if wing_right != null else 0.0])
	rear.free()

	var drum := (load("res://scenes/parts/feed_9mm_drum.tscn") as PackedScene).instantiate()
	var body := drum.get_node_or_null("Drum") as Node3D
	var drum_axis := Vector3.UP
	if body != null:
		drum_axis = (drum.transform.basis * body.transform.basis * Vector3.UP).normalized()
	_check("drum lies along the bore", body != null
		and absf(drum_axis.dot(Vector3.RIGHT)) > 0.9, "axis %s" % str(drum_axis))
	drum.free()


# ---------------------------------------------------------------- held shots

func _held_shots() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var main := (load("res://game/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await _frames(2)
	GameState.settings["display_mode"] = "borderless"
	GameState.settings["resolution"] = "1600x900"
	GameState.settings["quality"] = "high"
	DisplaySettings.apply(GameState.settings)
	await _frames(2)
	main._start_run(20241130)
	await _frames(30)
	var player: Player = main.player
	var weapon: Weapon = player.weapon
	for entry in [["starter", Fixtures.starter_9mm()], ["12ga", Fixtures.stocked_12ga()],
			["long", Fixtures.long_20x8()], ["irons", Fixtures.irons_9mm()],
			["drum", _drum()], ["rpg", Fixtures.rpg_launcher()]]:
		weapon.equip(entry[1], GameState.catalog)
		await _frames(8)
		var image := get_viewport().get_texture().get_image()
		_save_pair(image, "gun_held_%s" % entry[0])
	main.queue_free()
	await _frames(2)


# ---------------------------------------------------------------- measurements

func _measure_all() -> void:
	var builds := {
		"starter": Fixtures.starter_9mm(),
		"compact": _compact(),
		"12ga": Fixtures.stocked_12ga(),
		"drum": _drum(),
		"long": Fixtures.long_20x8(),
		"irons": Fixtures.irons_9mm(),
		"rifle": Fixtures.rifle_556(),
		"sniper": Fixtures.sniper_308(),
		"revolver": Fixtures.revolver_9mm(),
		"rpg": Fixtures.rpg_launcher(),
		"twin": Fixtures.twin_9mm(),
	}
	for label in builds.keys():
		_measure_build(label, builds[label])
	_check_optics()
	_check_undercarriage()
	# Per-part checks that do not need a build.
	for part in catalog:
		if part.part_class == PartDef.PartClass.GRIP:
			var angle := _authored_grip_angle(part)
			if angle > 0.0:
				_check("part %s grip angle %.1f deg" % [part.id, angle],
					angle >= GRIP_ANGLE_MIN and angle <= GRIP_ANGLE_MAX,
					"band %.0f-%.0f" % [GRIP_ANGLE_MIN, GRIP_ANGLE_MAX])


## Multi-barrel and under-barrel geometry that is easier to assert from the
## assembled holder than from a side view: parallel bores, a horizontal shell
## tube seated on the barrel and an RPG tube hanging below the ballistic bore.
func _check_undercarriage() -> void:
	var map := BuildValidator.catalog_map(catalog)
	var twin := GunAssembler.assemble(Fixtures.twin_9mm(), catalog, filaments, {"view_space": false})
	add_child(twin)
	var twin_slots := GunAssembler.placement_nodes(twin)
	var bores: Array = []
	for slot in twin_slots:
		if map.get(slot.get_meta(&"part_id", &""), null) is PartDef 				and (map[slot.get_meta(&"part_id", &"")] as PartDef).part_class == PartDef.PartClass.BARREL:
			bores.append(GunAssembler.visual_bounds(slot))
	_check("twin barrels are parallel", bores.size() == 2
			and absf(absf(bores[0].get_center().y - bores[1].get_center().y) - BuildDef.CELL_M) <= 0.005
			and absf(bores[0].get_center().z - bores[1].get_center().z) <= 0.001,
		"%d bores: y %.3f / %.3f, z %.3f / %.3f" % [bores.size(),
			bores[0].get_center().y if bores.size() > 0 else 0.0,
			bores[1].get_center().y if bores.size() > 1 else 0.0,
			bores[0].get_center().z if bores.size() > 0 else 0.0,
			bores[1].get_center().z if bores.size() > 1 else 0.0])
	var twin_muzzles: Array = twin.get_meta(&"muzzles", [])
	_check("twin muzzles stay parallel and each pays its cost", twin_muzzles.size() == 2
			and absf(absf(float(twin_muzzles[0]["position"].y) - float(twin_muzzles[1]["position"].y)) - BuildDef.CELL_M) <= 0.005
			and int(twin_muzzles[0]["ammo_cost"]) == 1,
		"%d muzzles: y %.3f / %.3f" % [twin_muzzles.size(),
			float(twin_muzzles[0]["position"].y) if twin_muzzles.size() > 0 else 0.0,
			float(twin_muzzles[1]["position"].y) if twin_muzzles.size() > 1 else 0.0])
	twin.queue_free()

	var shotgun := GunAssembler.assemble(Fixtures.stocked_12ga(), catalog, filaments, {"view_space": false})
	add_child(shotgun)
	var feed_box := AABB()
	var barrel_box := AABB()
	for slot in GunAssembler.placement_nodes(shotgun):
		var part: PartDef = map.get(slot.get_meta(&"part_id", &""), null)
		if part == null:
			continue
		if part.id == &"feed_12ga":
			feed_box = GunAssembler.visual_bounds(slot)
		elif part.id == &"barrel_12ga":
			barrel_box = GunAssembler.visual_bounds(slot)
	var tube_gap := (barrel_box.position.y - feed_box.end.y) * 1000.0
	_check("12ga tube is horizontal", feed_box.size.x > feed_box.size.y * 1.8,
		"%.0f x %.0f mm" % [feed_box.size.x * 1000.0, feed_box.size.y * 1000.0])
	_check("12ga tube seats on the barrel", absf(tube_gap) <= 0.5,
		"gap %.1fmm" % tube_gap)
	shotgun.queue_free()

	var rpg := GunAssembler.assemble(Fixtures.rpg_launcher(), catalog, filaments, {"view_space": false})
	add_child(rpg)
	var ballistic := AABB()
	var tube := AABB()
	for slot in GunAssembler.placement_nodes(rpg):
		var part: PartDef = map.get(slot.get_meta(&"part_id", &""), null)
		if part == null:
			continue
		if part.id == &"barrel_9mm_short":
			ballistic = GunAssembler.visual_bounds(slot)
		elif part.id == &"barrel_rpg":
			tube = GunAssembler.visual_bounds(slot)
	_check("RPG hangs under the ballistic bore", tube.size != Vector3.ZERO 			and tube.get_center().y < ballistic.get_center().y - 0.02,
		"tube y %.3f / bore y %.3f" % [tube.get_center().y, ballistic.get_center().y])
	_check("RPG clamp meets the barrel underside", absf((ballistic.position.y - tube.end.y) * 1000.0) <= 3.0,
		"gap %.1fmm" % ((ballistic.position.y - tube.end.y) * 1000.0))
	rpg.queue_free()


## Every optic wrapper is checked against the rail without needing a build: an
## optic sits in the cells above the receiver, so its cell bottom is the receiver
## top at 75 mm and one cell adds 50 mm of height.
func _check_optics() -> void:
	for part in catalog:
		if part.part_class != PartDef.PartClass.OPTIC or part.visual_scene == null:
			continue
		var visual := part.visual_scene.instantiate() as Node3D
		if visual == null:
			continue
		GunFit.fit_visual(visual, part)
		var box := GunAssembler.visual_bounds(visual)
		var cell_bottom := 75.0
		var cell_center := cell_bottom + part.footprint.y * CELL * 1000.0 * 0.5
		var plane := cell_center + box.get_center().y * 1000.0
		# The fitted wrapper's origin is the cell centre, so its underside is the
		# centre less the box's own offset.
		var bottom := cell_center + box.position.y * 1000.0
		var height := box.size.y * 1000.0
		_check("part %s sight height %.0fmm" % [part.id, plane],
			absf(plane - SIGHT_PLANE_MM) <= SIGHT_PLANE_TOLERANCE_MM,
			"cell centre %.0fmm, band %.0f+/-%.0f" % [cell_center, SIGHT_PLANE_MM, SIGHT_PLANE_TOLERANCE_MM])
		_check("part %s sits on the rail (%.0fmm tall)" % [part.id, height],
			bottom >= SIGHT_BOTTOM_CLEAR_MM and height <= OPTIC_HEIGHT_MAX_MM,
			"underside %.0fmm, max height %.0fmm" % [bottom, OPTIC_HEIGHT_MAX_MM])
		visual.free()


func _measure_build(label: String, build: BuildDef) -> void:
	var holder := GunAssembler.assemble(build, catalog, filaments, {"view_space": false})
	add_child(holder)
	var map := BuildValidator.catalog_map(catalog)
	var slots := GunAssembler.placement_nodes(holder)
	var boxes := {}
	var parts := {}
	for slot in slots:
		var part: PartDef = map.get(slot.get_meta(&"part_id", &""), null)
		if part == null:
			continue
		var box := GunAssembler.visual_bounds(slot)
		if box.size == Vector3.ZERO:
			continue
		var part_class: int = part.part_class
		if not boxes.has(part_class):
			boxes[part_class] = box
			parts[part_class] = part
		else:
			boxes[part_class] = (boxes[part_class] as AABB).merge(box)
	var result := {"build": label}
	var receiver: AABB = boxes.get(PartDef.PartClass.RECEIVER, AABB())
	var barrel: AABB = boxes.get(PartDef.PartClass.BARREL, AABB())
	var handguard: AABB = boxes.get(PartDef.PartClass.HANDGUARD, AABB())
	var muzzle: AABB = boxes.get(PartDef.PartClass.MUZZLE, AABB())
	var optic: AABB = boxes.get(PartDef.PartClass.OPTIC, AABB())
	var stock: AABB = boxes.get(PartDef.PartClass.STOCK, AABB())
	var stock_part: PartDef = parts.get(PartDef.PartClass.STOCK, null)
	var grip: AABB = boxes.get(PartDef.PartClass.GRIP, AABB())

	var launcher_build := false
	for slot in slots:
		var slotted: PartDef = map.get(slot.get_meta(&"part_id", &""), null)
		if slotted != null and slotted.launcher:
			launcher_build = true
			break
	if receiver.size != Vector3.ZERO and barrel.size != Vector3.ZERO and not launcher_build:
		# The barrel's widest point is its chamber collar, which sits inside the
		# receiver. What has to stay slim is the tube, so measure the OD of the
		# longest mesh in the barrel slot rather than the whole silhouette.
		var barrel_od := _barrel_tube_od(slots, map) if _has_class(slots, map, PartDef.PartClass.BARREL) else maxf(barrel.size.y, barrel.size.z) * 1000.0
		var receiver_depth := receiver.size.z * 1000.0
		var ratio := barrel_od / maxf(receiver_depth, 0.001)
		result["barrel_od_mm"] = snappedf(barrel_od, 0.1)
		result["receiver_depth_mm"] = snappedf(receiver_depth, 0.1)
		result["barrel_receiver_ratio"] = snappedf(ratio, 0.01)
		_check("%s barrel OD %.1fmm vs receiver depth %.1fmm" % [label, barrel_od, receiver_depth],
			ratio <= BARREL_RECEIVER_RATIO_MAX, "ratio %.2f max %.2f" % [ratio, BARREL_RECEIVER_RATIO_MAX])

	if handguard.size != Vector3.ZERO and receiver.size != Vector3.ZERO:
		var step := (handguard.end.y - receiver.end.y) * 1000.0
		result["rail_step_mm"] = snappedf(step, 0.1)
		_check("%s handguard rail vs receiver rail" % label,
			absf(step) <= RAIL_STEP_MM, "step %.1fmm (hg %.1f rec %.1f), band +/-%.1f" % [step, handguard.end.y * 1000.0, receiver.end.y * 1000.0, RAIL_STEP_MM])
		if barrel.size != Vector3.ZERO:
			var clearance := (handguard.size.y - maxf(barrel.size.y, barrel.size.z)) * 1000.0
			result["handguard_clearance_mm"] = snappedf(clearance, 0.1)
			_check("%s handguard clears the barrel" % label,
				clearance >= HANDGUARD_CLEARANCE_MM,
				"%.1fmm, need %.0f" % [clearance, HANDGUARD_CLEARANCE_MM])
			var coverage := handguard.size.x / maxf(barrel.size.x, 0.001)
			result["handguard_coverage"] = snappedf(coverage, 0.01)
			var coverage_min := 0.28 if handguard.size.x < 0.16 else HANDGUARD_COVERAGE_MIN
			_check("%s handguard covers the barrel" % label,
				coverage >= coverage_min and coverage <= 1.35,
				"%.2f, band %.2f-1.35" % [coverage, coverage_min])

	# Every sighting part is measured on its own. An authored `AimPoint` marker is
	# the line of sight; without one the housing centre is the honest proxy.
	var sight_planes := {}
	if barrel.size != Vector3.ZERO:
		var bore_y := barrel.get_center().y
		for slot in slots:
			var part: PartDef = map.get(slot.get_meta(&"part_id", &""), null)
			if part == null or part.part_class != PartDef.PartClass.OPTIC:
				continue
			var box := GunAssembler.visual_bounds(slot)
			if box.size == Vector3.ZERO:
				continue
			var plane := (box.get_center().y - bore_y) * 1000.0
			var aim := slot.find_child("AimPoint", true, false) as Node3D
			if aim != null:
				plane = (aim.global_position.y - bore_y) * 1000.0
				var tip := (aim.global_position.y - box.end.y) * 1000.0
				# Protective ears legitimately rise above the post or aperture, so the
				# marker only has to be part of the housing, not its highest point.
				_check("%s %s aim point sits on its housing" % [label, part.id],
					tip >= -22.0 and tip <= 2.0, "%.1fmm below the top" % -tip)
			var bottom := (box.position.y - bore_y) * 1000.0
			sight_planes[part.id] = plane
			result["sight_%s_mm" % part.id] = snappedf(plane, 0.1)
			_check("%s %s sight height %.0fmm over bore" % [label, part.id, plane],
				absf(plane - SIGHT_PLANE_MM) <= SIGHT_PLANE_TOLERANCE_MM,
				"band %.0f+/-%.0f" % [SIGHT_PLANE_MM, SIGHT_PLANE_TOLERANCE_MM])
			_check("%s %s clamps to the rail" % [label, part.id],
				bottom >= SIGHT_BOTTOM_CLEAR_MM and box.size.y * 1000.0 <= OPTIC_HEIGHT_MAX_MM,
				"underside %.0fmm, housing %.0fmm" % [bottom, box.size.y * 1000.0])
		if not sight_planes.is_empty():
			var first: float = sight_planes.values()[0]
			result["sight_plane_mm"] = snappedf(first, 0.1)
	var has_front := sight_planes.has(&"sight_front")
	var has_rear := sight_planes.has(&"sight_rear")
	if has_front or has_rear:
		_check("%s ships both iron sights" % label, has_front and has_rear,
			"front %s, rear %s" % [has_front, has_rear])
	if has_front and has_rear:
		var pair := absf(float(sight_planes[&"sight_front"]) - float(sight_planes[&"sight_rear"]))
		result["sight_pair_delta_mm"] = snappedf(pair, 0.01)
		_check("%s front and rear share one plane (%.2fmm apart)" % [label, pair],
			pair <= SIGHT_PAIR_MM, "max %.1fmm" % SIGHT_PAIR_MM)

	if muzzle.size != Vector3.ZERO:
		var device: PartDef = parts.get(PartDef.PartClass.MUZZLE, null)
		var od := maxf(muzzle.size.y, muzzle.size.z) * 1000.0
		result["muzzle_od_mm"] = snappedf(od, 0.1)
		if device != null and device.suppressed:
			_check("%s suppressor OD %.1fmm" % [label, od],
				od >= CAN_OD_MIN_MM and od <= CAN_OD_MAX_MM,
				"band %.0f-%.0f" % [CAN_OD_MIN_MM, CAN_OD_MAX_MM])
		else:
			var length := muzzle.size.x * 1000.0
			result["muzzle_length_mm"] = snappedf(length, 0.1)
			_check("%s muzzle device %.0fmm long, %.1fmm OD" % [label, length, od],
				length >= BRAKE_LENGTH_MIN_MM and length <= BRAKE_LENGTH_MAX_MM
					and od <= BRAKE_OD_MAX_MM,
				"length band %.0f-%.0f, OD max %.0f" % [
					BRAKE_LENGTH_MIN_MM, BRAKE_LENGTH_MAX_MM, BRAKE_OD_MAX_MM])

	if stock.size != Vector3.ZERO and receiver.size != Vector3.ZERO:
		var trigger: Vector3 = holder.get_meta(&"trigger", Vector3.ZERO)
		var lop := (trigger.x - stock.position.x) * 1000.0
		var lop_max := 360.0 if stock_part != null and stock_part.id == &"stock_rifle" else LOP_MAX_MM
		result["lop_mm"] = snappedf(lop, 0.1)
		_check("%s length of pull %.0fmm" % [label, lop],
			lop >= LOP_MIN_MM and lop <= lop_max,
			"band %.0f-%.0f" % [LOP_MIN_MM, lop_max])

	if grip.size != Vector3.ZERO:
		var grip_part: PartDef = parts.get(PartDef.PartClass.GRIP, null)
		var angle := _authored_grip_angle(grip_part)
		if angle > 0.0:
			result["grip_angle_deg"] = snappedf(angle, 0.1)

	# Presented scale: a rifle must not be shrunk to toy size in the hands.
	var view := GunAssembler.assemble(build, catalog, filaments)
	var grid_length := float(view.get_meta(&"grid_length", 0.0))
	var view_length := float(view.get_meta(&"view_length", 0.0))
	if grid_length > 0.01:
		var scale := view_length / grid_length
		result["presented_scale"] = snappedf(scale, 0.01)
		var minimum := RIFLE_SCALE_MIN if grid_length >= RIFLE_GRID_LENGTH else PISTOL_SCALE_MIN
		_check("%s presented scale %.2f" % [label, scale],
			scale >= minimum and scale <= 1.02,
			"grid %.2fm, band %.2f-1.02" % [grid_length, minimum])
	view.free()

	# Gaps between parts that share an edge: a printed gun should not float.
	var worst_gap := 0.0
	var worst_pair := ""
	for i in slots.size():
		for j in range(i + 1, slots.size()):
			var a: AABB = GunAssembler.visual_bounds(slots[i])
			var b: AABB = GunAssembler.visual_bounds(slots[j])
			if a.size == Vector3.ZERO or b.size == Vector3.ZERO:
				continue
			var gap := _touch_gap(a, b)
			if gap < 0.0:
				continue
			if gap > worst_gap:
				worst_gap = gap
				worst_pair = "%s/%s" % [str(slots[i].name), str(slots[j].name)]
	result["worst_gap_mm"] = snappedf(worst_gap * 1000.0, 0.1)
	_check("%s parts meet (worst %s)" % [label, worst_pair if worst_pair != "" else "n/a"],
		worst_gap * 1000.0 <= GAP_MAX_MM, "%.1fmm, max %.1f" % [worst_gap * 1000.0, GAP_MAX_MM])

	# Nothing may sit more than 2 mm outside the cells it owns.
	var overflow := 0.0
	var overflow_part := ""
	for slot in slots:
		var box := GunAssembler.visual_bounds(slot)
		if box.size == Vector3.ZERO:
			continue
		var cell: Vector2i = Vector2i.ZERO
		var footprint := Vector2i.ONE
		var part: PartDef = null
		var index := int(slot.get_meta(&"placement_index", -1))
		if index >= 0:
			var entry: Dictionary = build.placements[index]
			cell = entry.get("cell", Vector2i.ZERO)
			part = map.get(entry.get("part", &""), null)
		if part == null:
			continue
		footprint = part.footprint
		var low := Vector2(
			(cell.x - build.grid_width * 0.5) * CELL,
			(cell.y - build.grid_height * 0.5) * CELL)
		var high := low + Vector2(footprint.x * CELL, footprint.y * CELL)
		# Real guns overhang their mount cells: a handguard wraps the barrel row
		# beneath it, a stock's receiver extension and buttpad reach back, and an
		# optic's mount bridges down to the rail. Everything still stays inside
		# its frame in X, to the sides and at the top.
		if part != null:
			low.x -= part.overhang_back_m
			low.y -= part.overhang_down_m
			high.x += part.overhang_forward_m
			high.y += part.overhang_up_m
		var over_x := maxf(low.x - box.position.x, box.end.x - high.x)
		var over_y := maxf(low.y - box.position.y, box.end.y - high.y)
		var over := maxf(over_x, over_y)
		if over > overflow:
			overflow = over
			overflow_part = "%s X%.1f Y%.1f" % [str(part.id), over_x * 1000.0, over_y * 1000.0]
	result["cell_overflow_mm"] = snappedf(overflow * 1000.0, 0.1)
	_check("%s stays inside its cells (%s)" % [label, overflow_part if overflow_part != "" else "n/a"],
		overflow * 1000.0 <= CELL_OVERFLOW_MM,
		"%.1fmm outside, max %.0f" % [overflow * 1000.0, CELL_OVERFLOW_MM])

	measurements[label] = result
	holder.queue_free()


## Gap along the axis two parts share when their cells touch. Negative means
## they do not touch.
func _touch_gap(a: AABB, b: AABB) -> float:
	var x_touch := absf(a.end.x - b.position.x) < 0.001 or absf(b.end.x - a.position.x) < 0.001
	var y_touch := absf(a.end.y - b.position.y) < 0.001 or absf(b.end.y - a.position.y) < 0.001
	if x_touch:
		var overlap_y := minf(a.end.y, b.end.y) - maxf(a.position.y, b.position.y)
		if overlap_y <= 0.001:
			return -1.0
		return minf(absf(a.end.x - b.position.x), absf(b.end.x - a.position.x))
	if y_touch:
		var overlap_x := minf(a.end.x, b.end.x) - maxf(a.position.x, b.position.x)
		if overlap_x <= 0.001:
			return -1.0
		return minf(absf(a.end.y - b.position.y), absf(b.end.y - a.position.y))
	return -1.0


func _has_class(slots: Array, map: Dictionary, part_class: int) -> bool:
	for slot in slots:
		var part: PartDef = map.get(slot.get_meta(&"part_id", &""), null)
		if part != null and part.part_class == part_class:
			return true
	return false


## Outer diameter of a barrel's main tube, in millimetres.
func _barrel_tube_od(slots: Array, map: Dictionary) -> float:
	var longest := 0.0
	var od := 0.0
	for slot in slots:
		var part: PartDef = map.get(slot.get_meta(&"part_id", &""), null)
		if part == null or part.part_class != PartDef.PartClass.BARREL:
			continue
		for mesh_node in slot.find_children("*", "MeshInstance3D", true, false):
			var mesh := (mesh_node as MeshInstance3D).mesh
			if mesh == null:
				continue
			var bounds: AABB = mesh_node.global_transform * mesh.get_aabb()
			if bounds.size.x > longest:
				longest = bounds.size.x
				od = maxf(bounds.size.y, bounds.size.z) * 1000.0
	return od


func _authored_grip_angle(part: PartDef) -> float:
	if part == null or part.visual_scene == null:
		return 0.0
	var visual := part.visual_scene.instantiate()
	var angle := 0.0
	if visual.has_meta(&"grip_angle_deg"):
		angle = float(visual.get_meta(&"grip_angle_deg"))
	visual.free()
	return angle


# ---------------------------------------------------------------- plumbing

func _compact() -> BuildDef:
	var build := BuildDef.new()
	build.display_name = "Compact"
	build.add(&"receiver_compact", Vector2i(0, 2), false, &"pla_basic")
	build.add(&"fire_control_match", Vector2i(0, 1), false, &"pla_basic")
	build.add(&"feed_9mm_mag", Vector2i(1, 0), false, &"pc_hightemp")
	build.add(&"barrel_9mm_short", Vector2i(2, 2), false, &"pc_hightemp")
	build.add(&"muzzle_comp", Vector2i(5, 2), false, &"pc_hightemp")
	return build


func _drum() -> BuildDef:
	var build := BuildDef.new()
	build.display_name = "Drum"
	build.grid_width = 16
	build.add(&"receiver_compact", Vector2i(1, 2), false, &"pla_basic")
	build.add(&"fire_control_auto", Vector2i(1, 1), false, &"pla_basic")
	build.add(&"feed_9mm_drum", Vector2i(2, 0), false, &"pc_hightemp")
	build.add(&"barrel_9mm_short", Vector2i(3, 2), false, &"pc_hightemp")
	build.add(&"optic_ring", Vector2i(1, 4), false, &"pc_hightemp")
	return build


func _stage() -> Node3D:
	var stage := Node3D.new()
	stage.name = "Sheet"
	add_child(stage)
	var viewport := SubViewport.new()
	viewport.name = "Viewport"
	viewport.size = SHEET_SIZE
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.own_world_3d = true
	stage.add_child(viewport)
	var world := Node3D.new()
	world.name = "World"
	viewport.add_child(world)
	var environment := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.055, 0.062, 0.075)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.78, 0.9)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.environment = env
	world.add_child(environment)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-38.0, -28.0, 0.0)
	key.light_energy = 1.5
	key.shadow_enabled = false
	world.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(18.0, 145.0, 0.0)
	fill.light_energy = 0.55
	world.add_child(fill)
	var camera := Camera3D.new()
	camera.name = "Camera"
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position = Vector3(0.0, 0.0, 3.0)
	camera.current = true
	world.add_child(camera)
	return stage


func _world(stage: Node) -> Node3D:
	return stage.get_node("Viewport/World") as Node3D


func _camera(stage: Node, height: float) -> Camera3D:
	var camera := stage.get_node("Viewport/World/Camera") as Camera3D
	camera.size = maxf(0.2, height)
	camera.position = Vector3(0.0, 0.0, 3.0)
	camera.rotation = Vector3.ZERO
	return camera


func _capture(viewport: SubViewport, name: String) -> void:
	# The dummy renderer has no swap chain; measurements still run headless, the
	# image is simply skipped instead of waiting forever for a drawn frame.
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	_save_pair(image, name)


func _save_pair(image: Image, name: String) -> void:
	if image == null or image.is_empty():
		failures += 1
		printerr("[anatomy] %s: empty capture" % name)
		return
	var full := "%s/%s.png" % [OUT, name]
	image.save_png(ProjectSettings.globalize_path(full))
	var view := image.duplicate() as Image
	if view.get_width() > VIEW_WIDTH:
		var ratio := float(VIEW_WIDTH) / float(view.get_width())
		view.resize(VIEW_WIDTH, maxi(1, roundi(view.get_height() * ratio)),
			Image.INTERPOLATE_LANCZOS)
	var view_path := "%s/%s_view.jpg" % [OUT, name]
	view.save_jpg(ProjectSettings.globalize_path(view_path), 0.86)
	print("[anatomy] %s %dx%d -> %s ; view %dx%d" % [
		name, image.get_width(), image.get_height(), full,
		view.get_width(), view.get_height()])


func _check(label: String, passed: bool, detail: String) -> void:
	checks.append({"label": label, "passed": passed, "detail": detail})
	if passed:
		print("  PASS  %s (%s)" % [label, detail])
	else:
		failures += 1
		print("  FAIL  %s (%s)" % [label, detail])


func _write_report() -> void:
	var report := {
		"generated": Time.get_datetime_string_from_system(),
		"checks": checks,
		"failures": failures,
		"builds": measurements,
	}
	var file := FileAccess.open("%s/gun_anatomy.json" % OUT, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "  "))
		file.close()


func _load_dir(path: String) -> Array[FilamentDef]:
	var out: Array[FilamentDef] = []
	var dir := DirAccess.open(path)
	if dir == null:
		return out
	var names := dir.get_files()
	names.sort()
	for name in names:
		if not name.ends_with(".tres"):
			continue
		var resource := load(path + "/" + name) as FilamentDef
		if resource != null:
			out.append(resource)
	return out


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame
