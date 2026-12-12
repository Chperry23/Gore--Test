extends Node3D
## Attachment calibration sheet. Renders the five parts whose orientation and
## fit have been argued about - the 9mm drum, both muzzle devices, the foregrip
## under a handguard, and the fire control group under the receiver - through the
## real GunAssembler, so the still shows what the game actually builds rather
## than what a `.tres` claims.
##
##   godot --path . res://tools/attachment_calibration.tscn
##
## Writes `screenshots/23_attachment_calibration.png`. Rerun it after touching
## `fit_visual`, `uniform_fit`, a part wrapper transform or a `visual_scale`.

const GunTestFixtures := preload("res://tools/gun_test_fixtures.gd")

const OUT := "res://screenshots/23_attachment_calibration.png"
## Five guns in a 2x3 grid. Cell width has to clear the longest build; the row
## pitch only has to clear its height, which the hanging drum and the pistol grip
## make about three quarters of its length.
const CELL := Vector2(2.45, 0.85)
const VIEW_LENGTH := 1.4
const CAMERA_SIZE := 3.0

var _catalog: Array[PartDef] = []
var _filaments: Array[FilamentDef] = []


func _ready() -> void:
	_catalog = GunTestFixtures.catalog()
	_filaments = _load_filaments("res://data/filaments")

	_make_environment()
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = CAMERA_SIZE
	camera.position = Vector3(0.0, 0.0, 6.0)
	camera.current = true
	add_child(camera)

	# Captions stay short so they fit inside a cell; the parts are named again in
	# the doc that uses the sheet.
	var rows: Array[Dictionary] = [
		{"label": "9mm drum", "build": _drum()},
		{"label": "compensator", "build": _muzzle(&"muzzle_comp")},
		{"label": "compensator pack", "build": _muzzle(&"muzzle_comp_pack")},
		{"label": "foregrip", "build": _foregrip()},
		{"label": "fire control", "build": _fire_control()},
	]
	# A sheet of invalid builds would look confident and prove nothing, so the
	# whole render refuses rather than writing one.
	var broken := 0
	for row in rows:
		var errors := BuildValidator.validate(row["build"], _catalog)
		if not errors.is_empty():
			printerr("[sheet] %s is invalid: %s" % [row["label"], str(errors)])
			broken += 1
	if broken > 0:
		printerr("[sheet] %d build(s) invalid, no figure written" % broken)
		get_tree().quit(1)
		return

	for i in rows.size():
		var build: BuildDef = rows[i]["build"]
		var col := i % 2
		var row := i / 2
		var centre := Vector3(
			(float(col) - 0.5) * CELL.x,
			(1.0 - float(row)) * CELL.y,
			0.0)
		_place(String(rows[i]["label"]), build, centre)

	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	print("[sheet] write -> %s" % error_string(image.save_png(ProjectSettings.globalize_path(OUT))))
	get_tree().quit(0)


## A 3/4 view: yaw shows the right side and the mount faces, pitch shows the
## underside rail and the drum's silhouette, which are the two things that were
## reported as wrong.
func _place(label: String, build: BuildDef, at: Vector3) -> void:
	var holder := GunAssembler.assemble(build, _catalog, _filaments, {"view_space": false})
	add_child(holder)
	holder.rotation_degrees = Vector3(-16.0, -34.0, 0.0)

	var box := GunAssembler.visual_bounds(holder)
	var extent := maxf(box.size.x, 0.0001)
	var factor := VIEW_LENGTH / extent
	holder.scale = Vector3.ONE * factor
	var centre := box.get_center() * factor
	# Centre the assembly in its cell after scaling, then lift the label above.
	holder.position = at - centre

	var caption := Label3D.new()
	caption.text = label
	caption.font_size = 40
	caption.pixel_size = 0.0032
	# Label3D lays its text out inside a 500 px box anchored on the origin. Left at
	# the default, a caption starts 0.8 m to the left of where it is placed and
	# runs off the frame; width 0 hugs the text and centres it on that point.
	caption.width = 0.0
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.modulate = Color(0.82, 0.88, 0.94)
	caption.outline_size = 10
	caption.outline_modulate = Color(0.02, 0.03, 0.04)
	caption.position = Vector3(at.x, at.y + 0.47, 0.0)
	caption.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	add_child(caption)


func _make_environment() -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-34.0, -40.0, 0.0)
	light.light_energy = 1.2
	add_child(light)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-12.0, 150.0, 0.0)
	fill.light_energy = 0.5
	add_child(fill)

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.055, 0.06, 0.07)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.58, 0.64)
	e.ambient_light_energy = 0.55
	env.environment = e
	add_child(env)


# ------------------------------------------------------------------- builds

## Receiver rows 2-3; the drum hangs off its underside, the barrel off its right.
func _drum() -> BuildDef:
	# The drum is 2x2 and wants both rows under the receiver, so it is the only
	# feed on this build: a magazine beside it would overlap.
	var build := BuildDef.new()
	build.add(&"receiver_basic", Vector2i(0, 2))
	build.add(&"feed_9mm_drum", Vector2i(0, 0))
	build.add(&"barrel_9mm_short", Vector2i(3, 2))
	return build


func _muzzle(device: StringName) -> BuildDef:
	var build := _base()
	build.add(device, Vector2i(6, 2))
	return build


## The shipped bench layout: handguard on the receiver's top-right, barrel below
## it on the bottom-right, foregrip one row under the barrel, pistol grip under
## the receiver.
func _foregrip() -> BuildDef:
	var build := BuildDef.new()
	build.grid_width = 20
	build.grid_height = 8
	build.add(&"receiver_basic", Vector2i(0, 2))
	build.add(&"grip_angled", Vector2i(0, 1))
	build.add(&"barrel_9mm_short", Vector2i(3, 2))
	build.add(&"handguard_long", Vector2i(3, 3))
	build.add(&"grip_angled", Vector2i(4, 1))
	return build


func _fire_control() -> BuildDef:
	return _base()


## Starter shape with the magazine in the same cell the drum uses, so the drum
## and its neighbours are read at the same scale.
func _base() -> BuildDef:
	var build := BuildDef.new()
	build.add(&"receiver_basic", Vector2i(0, 2))
	build.add(&"fire_control_auto", Vector2i(0, 1))
	build.add(&"feed_9mm_mag", Vector2i(1, 0))
	build.add(&"barrel_9mm_short", Vector2i(3, 2))
	return build


func _load_filaments(path: String) -> Array[FilamentDef]:
	var out: Array[FilamentDef] = []
	var dir := DirAccess.open(path)
	if dir == null:
		return out
	var names := dir.get_files()
	names.sort()
	for file in names:
		if file.ends_with(".tres"):
			out.append(load(path + "/" + file) as FilamentDef)
	return out
