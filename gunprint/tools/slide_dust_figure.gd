extends Node
## Slide-dust evidence pass: a real slide, a control run of the same slide with
## the dust emitter hidden, and the measured pixel difference between them.
##
##   ./tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . res://tools/slide_dust_figure.tscn
##
## The two runs start from the same pose, hold crouch for the same number of
## physics ticks and follow the same decelerating path, so camera motion, FOV
## dip, roll, viewmodel sway and lighting cancel out. What is left in the diff is
## the dust. The live frame is written to `screenshots/24_slide_dust.png`; the
## measured mean absolute difference over the lower 60% of the frame and the
## fraction of pixels that changed by more than 16/255 are printed, and the
## process exits non-zero when the puff is not measurable.

const MAIN := preload("res://game/main.tscn")
const OUT := "res://screenshots"
const FIGURE := "24_slide_dust"
const SEED := 20241130
## The floor and the plume live below the horizon; the upper 40% is lit walls
## and would only dilute the measurement.
const BAND_TOP := 0.40
const CHANGED_LEVEL := 16.0
const PASS_MEAN := 2.5
const PASS_CHANGED := 0.04
const TICKS := 8

var main: Node
var player: Player
var _guard := TestSaveGuard.new()


func _ready() -> void:
	_guard.backup()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	main = MAIN.instantiate()
	add_child(main)
	await get_tree().process_frame
	# The same capture contract as the other figure passes: the shipped default
	# framebuffer, not whatever resolution the save happens to hold.
	GameState.settings["display_mode"] = "borderless"
	GameState.settings["resolution"] = "1920x1080"
	GameState.settings["quality"] = "high"
	GameState.settings["aa"] = "msaa4"
	DisplaySettings.apply(GameState.settings)
	await get_tree().process_frame
	main._start_run(SEED)
	await _frames(12)
	player = main.player

	var room := await _lane_room()
	var origin := room.global_position
	var start := origin + Vector3(room.shell.width * 0.5, 0.1, room.shell.depth - 4.0)
	var forward := Vector3(0.0, 0.0, -1.0)

	await _reset(start, forward)
	var standing := await _capture()

	await _reset(start, forward)
	var live := await _slide_capture(true)

	# Let the live plume die before the control run so no particle is left in
	# the world when the emitter is hidden.
	await _reset(start, forward)
	await _frames(30)
	var control := await _slide_capture(false)

	await _reset(start, forward)
	_dust().visible = true

	var delta := _measure(live, control)
	var versus_standing := _measure(live, standing)
	_save(live, FIGURE)
	print("[slide-dust] live vs same slide without dust: mean %.3f/255, changed %.2f%%, bbox %s"
		% [delta["mean"], delta["changed"] * 100.0, delta["bbox"]])
	print("[slide-dust] live vs standing still:          mean %.3f/255, changed %.2f%%, bbox %s"
		% [versus_standing["mean"], versus_standing["changed"] * 100.0, versus_standing["bbox"]])
	var passed: bool = delta["mean"] >= PASS_MEAN and delta["changed"] >= PASS_CHANGED
	print("[slide-dust] %s (need mean >= %.2f/255 and changed >= %.0f%% in the lower band)"
		% ["PASS" if passed else "FAIL", PASS_MEAN, PASS_CHANGED * 100.0])
	_guard.restore()
	get_tree().quit(0 if passed else 1)


## A measure-only production room: real shell, torches, fog and floor, with no
## archetype in the lane so both slide runs cross the same empty ground twice.
func _lane_room() -> Room:
	var room := (load("res://scenes/dungeon/room.tscn") as PackedScene).instantiate() as Room
	room.kind = Room.Kind.COMBAT
	room.zone = 0
	room.depth = 1
	room.doors = [Room.Dir.NORTH]
	room.prop_count_base = 0
	room.prop_count_step = 0
	room.combat_enemy_base = 1
	room.combat_enemy_step = 0
	room.kaykit_dressing = false
	room.compose_layout = false
	room.player = player
	room.position = Vector3(4000.0, 0.0, 0.0)
	main.add_child(room)
	room.build()
	room.fall_recovery_y = -1000.0
	await _frames(3)
	for enemy in room.content.enemies:
		if enemy is CollisionObject3D:
			(enemy as CollisionObject3D).collision_layer = 0
			(enemy as CollisionObject3D).collision_mask = 0
		enemy.process_mode = Node.PROCESS_MODE_DISABLED
		enemy.visible = false
	await _frames(12)
	return room


func _reset(start: Vector3, forward: Vector3) -> void:
	player._sliding = false
	player._slide_time = 0.0
	player._slide_boost_timer = 0.0
	player.velocity = Vector3.ZERO
	player.teleport_to(start, start + forward)
	# Two full seconds of settle: the camera's FOV and roll easing are cleared.
	await _frames(30)


## A real slide: the same private state the crouch handler sets, held for the same
## ticks in both runs. The dust is only hidden in the control, never the motion.
func _slide_capture(with_dust: bool) -> Image:
	_dust().visible = with_dust
	var forward := -player.global_transform.basis.z
	forward.y = 0.0
	player._sliding = true
	player._slide_time = 0.0
	player._slide_entry_speed = 13.0
	player.velocity = forward.normalized() * 13.0
	for i in TICKS:
		await get_tree().physics_frame
	return await _capture()


func _dust() -> SlideDust:
	return player._slide_dust as SlideDust


func _capture() -> Image:
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


## Byte-level absolute difference over the lower band. Returns the mean over all
## pixels (0-255), the fraction changed by more than 16/255, and the bounding box
## of those changed pixels so the number can be checked against the figure.
func _measure(a: Image, b: Image) -> Dictionary:
	var w := a.get_width()
	var h := a.get_height()
	var y0 := int(h * BAND_TOP)
	var band := Rect2i(0, y0, w, h - y0)
	# The viewport image can come back RGB8 or RGBA8 depending on the frame; a
	# byte walk assumes one layout, so normalise both before measuring.
	var ca: Image = a.duplicate()
	var cb: Image = b.duplicate()
	ca.convert(Image.FORMAT_RGBA8)
	cb.convert(Image.FORMAT_RGBA8)
	if ca.get_size() != cb.get_size():
		return {"mean": 0.0, "changed": 0.0,
			"bbox": "size mismatch %s vs %s" % [str(ca.get_size()), str(cb.get_size())]}
	var da := ca.get_region(band).get_data()
	var db := cb.get_region(band).get_data()
	var rows := h - y0
	var sum := 0.0
	var changed := 0
	var min_x := w
	var max_x := -1
	var min_y := rows
	var max_y := -1
	for y in rows:
		for x in w:
			var i := (y * w + x) * 4
			var d := (absi(da[i] - db[i]) + absi(da[i + 1] - db[i + 1])
				+ absi(da[i + 2] - db[i + 2])) / 3.0
			sum += d
			if d > CHANGED_LEVEL:
				changed += 1
				min_x = mini(min_x, x)
				max_x = maxi(max_x, x)
				min_y = mini(min_y, y)
				max_y = maxi(max_y, y)
	var pixels := rows * w
	var bbox := "none"
	if changed > 0:
		bbox = "(%d,%d)-(%d,%d)" % [min_x, min_y + y0, max_x, max_y + y0]
	return {
		"mean": sum / float(pixels),
		"changed": float(changed) / float(pixels),
		"bbox": bbox,
	}


func _save(image: Image, name: String) -> void:
	var path := "%s/%s.png" % [OUT, name]
	var result := image.save_png(ProjectSettings.globalize_path(path))
	print("[slide-dust] %s -> %s (%s) %s" % [name, path, error_string(result), image.get_size()])


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame
