extends Node
## Pixels, not arithmetic: the turntable must keep the whole gun inside the
## display at every yaw, clamp its pitch and actually run 4x MSAA + 2x 3D scale.
##
##   godot --path . res://tools/bench_stage_probe.tscn
##
## Captures four yaw frames per fixture into screenshots/.

const Fixtures := preload("res://tools/gun_test_fixtures.gd")
const Guard := preload("res://tools/test_save_guard.gd")

const OUT := "res://screenshots"
const PREVIEW := "Margin/Layout/Body/Main/Stage/ViewportContainer/SubViewport"
const GUN := "World/Turntable/Pitch/Gun"
const FLAT_BACKGROUND := Color(1.0, 0.0, 1.0)
const FLAT_EPSILON := 0.10
const MIN_MARGIN := 8
const MIN_MASK_PIXELS := 300

var main: Node
var guard := Guard.new()
var checks := 0
var failures := 0
## The dummy renderer has no swap chain, so a headless run proves the framing
## with camera projections and skips the image capture instead of hanging on a
## frame_post_draw that never arrives.
var headless := DisplayServer.get_name() == "headless"


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	guard.backup()
	main = (load("res://game/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await _frames(4)
	main._start_run(20241130)
	await _frames(20)
	main._open_bench()
	await _frames(8)
	var bench: Node = main.bench
	var stage: BenchStage = bench._stage
	var viewport := stage.sub_viewport
	print("=== BENCH STAGE PROBE ===")
	_check("stage viewport is 4x MSAA", viewport.msaa_3d == Viewport.MSAA_4X,
		"msaa_3d=%d" % viewport.msaa_3d)
	_check("stage viewport supersamples 3D at 2x",
		is_equal_approx(viewport.scaling_3d_scale, 2.0),
		"scaling_3d_scale=%.2f" % viewport.scaling_3d_scale)
	var top_errors := BuildValidator.validate(Fixtures.stocked_12ga_top(), GameState.catalog)
	_check("top-row stock and barrel layout validates", top_errors.is_empty(),
		str(top_errors))
	var top_holder := GunAssembler.assemble(Fixtures.stocked_12ga_top(), GameState.catalog, [],
		{"view_space": false})
	var top_slots := {}
	for slot in GunAssembler.placement_nodes(top_holder):
		top_slots[slot.get_meta(&"part_id", &"")] = slot
	var receiver_slot: Node3D = top_slots.get(&"receiver_basic")
	var barrel_slot: Node3D = top_slots.get(&"barrel_12ga")
	var stock_slot: Node3D = top_slots.get(&"stock_brace")
	var feed_slot: Node3D = top_slots.get(&"feed_12ga")
	var receiver_part := GameState.part_by_id(&"receiver_basic")
	var barrel_part := GameState.part_by_id(&"barrel_12ga")
	var stock_part := GameState.part_by_id(&"stock_brace")
	var feed_part := GameState.part_by_id(&"feed_12ga")
	var bore_gap := 999.0
	if receiver_slot != null and barrel_slot != null:
		bore_gap = absf((barrel_slot.position.y + barrel_part.mount(&"rear").position.y)
			- (receiver_slot.position.y + receiver_part.mount(&"front").position.y))
	_check("top-row barrel reaches the receiver bore", bore_gap <= 0.002,
		"%.1fmm gap" % (bore_gap * 1000.0))
	var stock_gap := 999.0
	if receiver_slot != null and stock_slot != null:
		stock_gap = absf((stock_slot.position.y + stock_part.mount(&"front").position.y)
			- (receiver_slot.position.y + receiver_part.mount(&"rear").position.y))
	_check("top-row stock reaches the stock line", stock_gap <= 0.002,
		"%.1fmm gap" % (stock_gap * 1000.0))
	var tube_gap := 999.0
	if barrel_slot != null and feed_slot != null:
		tube_gap = absf((feed_slot.position.y + feed_part.mount(&"top").position.y)
			- (barrel_slot.position.y + barrel_part.mount(&"under").position.y))
	_check("top-row shell tube reaches the barrel underside", tube_gap <= 0.002,
		"%.1fmm gap" % (tube_gap * 1000.0))
	top_holder.free()
	_check_layout(bench, stage)
	if not headless:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(
			ProjectSettings.globalize_path("%s/bench_ui.png" % OUT))

	# The plan's capture set: small, medium, large and XL frames, plus the
	# signature builds. Every one gets the four yaws.
	for entry in [["starter", Fixtures.starter_9mm()], ["long", Fixtures.long_20x8()],
			["rifle", Fixtures.rifle_556()], ["sniper", Fixtures.sniper_308()],
			["12ga", Fixtures.stocked_12ga()], ["drum", Fixtures.drum_9mm()],
			["irons", Fixtures.irons_9mm()],
			["stock_top", Fixtures.stocked_12ga_top()],
			["stock_buffer", Fixtures.stocked_12ga_buffer()],
			["revolver", Fixtures.revolver_9mm()],
			["rpg", Fixtures.rpg_launcher()]]:
		await _measure_yaws(bench, stage, viewport, entry[0], entry[1])

	# Pitch is a hard rail, not a suggestion: the turntable must never flip over
	# the gun and show the player the underside of the bed.
	stage.set_orbit(0.0, 100.0)
	_check("pitch clamps at +70", is_equal_approx(stage.orbit_pitch, 70.0),
		"pitch=%.1f" % stage.orbit_pitch)
	stage.set_orbit(0.0, -100.0)
	_check("pitch clamps at -70", is_equal_approx(stage.orbit_pitch, -70.0),
		"pitch=%.1f" % stage.orbit_pitch)
	stage.reset_view()
	# Interaction path: the container must actually rotate and zoom, not just
	# expose orbit setters that the probe calls directly.
	var before_yaw := stage.orbit_yaw
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	stage._gui_input(press)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(60.0, 20.0)
	stage._gui_input(motion)
	press = InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = false
	stage._gui_input(press)
	_check("drag handler rotates the turntable", not is_equal_approx(before_yaw, stage.orbit_yaw),
		"yaw %.1f -> %.1f" % [before_yaw, stage.orbit_yaw])
	# Overlay wiring: the container used to eat the events it forwarded into its
	# own viewport, so the orbit needs the transparent Control above the texture.
	# Headless cannot establish GUI hover (gui_get_hovered_control is null), so
	# this drives the overlay signal the way the window will.
	stage.reset_view()
	var routed_before := stage.orbit_yaw
	if stage.input_layer == null:
		_check("display has an input overlay", false, "missing Input Control")
	else:
		var overlay_press := InputEventMouseButton.new()
		overlay_press.button_index = MOUSE_BUTTON_LEFT
		overlay_press.pressed = true
		stage.input_layer.gui_input.emit(overlay_press)
		var overlay_move := InputEventMouseMotion.new()
		overlay_move.relative = Vector2(70.0, 0.0)
		stage.input_layer.gui_input.emit(overlay_move)
		var overlay_release := InputEventMouseButton.new()
		overlay_release.button_index = MOUSE_BUTTON_LEFT
		overlay_release.pressed = false
		stage.input_layer.gui_input.emit(overlay_release)
		_check("input overlay drives the display",
			not is_equal_approx(routed_before, stage.orbit_yaw),
			"yaw %.1f -> %.1f" % [routed_before, stage.orbit_yaw])
	var before_zoom := stage.zoom
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	stage._gui_input(wheel)
	_check("wheel zooms the display", stage.zoom > before_zoom,
		"zoom %.2f -> %.2f" % [before_zoom, stage.zoom])
	stage.set_orbit(90.0, 40.0)
	var reset_key := InputEventKey.new()
	reset_key.keycode = KEY_R
	reset_key.pressed = true
	bench._input(reset_key)
	_check("R resets the orbit", is_equal_approx(stage.orbit_yaw, BenchStage.DEFAULT_YAW)
		and is_equal_approx(stage.orbit_pitch, BenchStage.DEFAULT_PITCH)
		and is_equal_approx(stage.zoom, 1.0),
		"yaw %.1f pitch %.1f zoom %.2f" % [stage.orbit_yaw, stage.orbit_pitch, stage.zoom])

	# A resized stage must reframe, not crop. Fit is recomputed from the new
	# aspect and the same bounds.
	bench.working = Fixtures.starter_9mm()
	bench._recompute_grid()
	bench._validate()
	bench._refresh_preview()
	await _frames(3)
	var saved_size := viewport.size
	# A SubViewport under a stretched container ignores manual size changes; the
	# probe turns stretch off for the one resize it needs to test.
	stage.viewport_container.stretch = false
	viewport.size = Vector2i(420, 220)
	await _frames(2)
	stage.set_orbit(0.0, 0.0)
	stage.reframe()
	await _frames(2)
	if headless:
		_check_rect("resized stage", _projected_rect(viewport, stage), viewport.size)
	else:
		var resized_shot := await _grab_flat(viewport)
		var resized_mask := _mask_box(resized_shot, FLAT_BACKGROUND)
		_check_mask("resized stage", resized_mask, resized_shot.get_size(), 0.0)
	viewport.size = saved_size
	stage.viewport_container.stretch = true
	await _frames(2)
	stage.reframe()

	guard.restore()
	print("=== %d checks, %d failures ===" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)


func _measure_yaws(bench: Node, stage: BenchStage, viewport: SubViewport,
		label: String, build: BuildDef) -> void:
	bench.working = build
	bench._recompute_grid()
	bench._validate()
	bench._refresh_preview()
	stage.reset_view()
	await _frames(4)
	var gun := viewport.get_node_or_null(GUN) as Node3D
	if gun == null:
		_fail("%s: display gun node is missing" % label)
		return
	if label == "long":
		bench._fit_grid()
		_check("20x8 bed fits at a usable cell size", bench._grid.cell_px >= 15.0,
			"cell=%.0f px" % bench._grid.cell_px)
	for yaw in [0.0, 90.0, 180.0, 270.0]:
		stage.set_orbit(yaw, 0.0)
		await _frames(3)
		if headless:
			_check_rect("%s yaw %d" % [label, int(yaw)],
				_projected_rect(viewport, stage), viewport.size)
		else:
			var shot := await _grab_flat(viewport)
			var mask := _mask_box(shot, FLAT_BACKGROUND)
			_check_mask("%s yaw %d" % [label, int(yaw)], mask, shot.get_size(), yaw)
			shot.save_png("%s/bench_stage_%s_yaw%d.png" % [OUT, label, int(yaw)])


## Structure checks that do not need a renderer: the display owns real estate,
## the catalog covers every known part once and the bed stays clear of it.
func _check_layout(bench: Node, stage: BenchStage) -> void:
	var palette: Control = bench._palette
	var buttons := {}
	var headers := 0
	var classes := {}
	for child in palette.get_children():
		if child is Button:
			var part_id: StringName = child.get_meta(&"part_id", &"")
			if part_id != &"":
				buttons[part_id] = int(buttons.get(part_id, 0)) + 1
		elif child is Label:
			headers += 1
	for part in GameState.known_parts():
		classes[part.part_class] = true
	var duplicates := 0
	for count in buttons.values():
		if count > 1:
			duplicates += 1
	_check("catalog lists every known part once",
		buttons.size() == GameState.known_parts().size() and duplicates == 0,
		"%d buttons / %d known / %d duplicate" % [buttons.size(),
			GameState.known_parts().size(), duplicates])
	_check("catalog has one header per used class", headers == classes.size(),
		"%d headers / %d classes" % [headers, classes.size()])
	_check("weapon display is at least 600x240", stage.size.x >= 600.0 and stage.size.y >= 240.0,
		"stage %.0fx%.0f" % [stage.size.x, stage.size.y])
	var grid: Control = bench._grid
	_check("bed stays clear of the catalog",
		grid.size.x > 200.0 and grid.size.y > 120.0 \
			and not palette.get_global_rect().intersects(grid.get_global_rect()),
		"palette %s / grid %s" % [str(palette.get_global_rect()), str(grid.get_global_rect())])


func _check_mask(label: String, mask: Rect2i, size: Vector2i, _yaw: float) -> void:
	var inside := mask.size != Vector2i.ZERO and mask.position.x >= MIN_MARGIN \
		and mask.position.y >= MIN_MARGIN and mask.end.x <= size.x - MIN_MARGIN \
		and mask.end.y <= size.y - MIN_MARGIN
	_check("%s stays inside the display" % label,
		inside and mask.get_area() >= MIN_MASK_PIXELS,
		"box %s in %s (margin %d)" % [str(mask), str(size), MIN_MARGIN])


## Screen rectangle of the gun's bounds at the current orbit, from the real
## camera. This is the headless equivalent of differencing a render: every
## visible corner must land inside the same margin the pixel probe enforces.
func _projected_rect(viewport: SubViewport, stage: BenchStage) -> Rect2:
	var box: AABB = stage._bounds
	if box.size == Vector3.ZERO or stage.camera == null:
		return Rect2()
	var xform := stage.gun_root.global_transform
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for i in 8:
		var corner := box.position + Vector3(
			box.size.x if (i & 1) else 0.0,
			box.size.y if (i & 2) else 0.0,
			box.size.z if (i & 4) else 0.0)
		var world := xform * corner
		if stage.camera.is_position_behind(world):
			return Rect2()
		var screen := stage.camera.unproject_position(world)
		low = Vector2(minf(low.x, screen.x), minf(low.y, screen.y))
		high = Vector2(maxf(high.x, screen.x), maxf(high.y, screen.y))
	return Rect2(low, high - low)


func _check_rect(label: String, rect: Rect2, size: Vector2i) -> void:
	var inside := rect.size != Vector2.ZERO and rect.position.x >= MIN_MARGIN \
		and rect.position.y >= MIN_MARGIN and rect.end.x <= size.x - MIN_MARGIN \
		and rect.end.y <= size.y - MIN_MARGIN
	_check("%s stays inside the display" % label, inside,
		"box %s in %s (margin %d)" % [str(rect), str(size), MIN_MARGIN])


func _grab_flat(viewport: SubViewport) -> Image:
	var world := viewport.get_node("WorldEnvironment") as WorldEnvironment
	var saved: Environment = world.environment if world != null else null
	if world != null:
		var flat := Environment.new()
		flat.background_mode = Environment.BG_COLOR
		flat.background_color = FLAT_BACKGROUND
		flat.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
		flat.glow_enabled = false
		flat.ssao_enabled = false
		flat.ssil_enabled = false
		world.environment = flat
	await _frames(2)
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	if world != null:
		world.environment = saved
	await _frames(1)
	return image


func _mask_box(image: Image, background: Color) -> Rect2i:
	var low := Vector2i(image.get_width(), image.get_height())
	var high := Vector2i(-1, -1)
	for y in image.get_height():
		for x in image.get_width():
			var p := image.get_pixel(x, y)
			if absf(p.r - background.r) + absf(p.g - background.g) + absf(p.b - background.b) <= FLAT_EPSILON:
				continue
			low.x = mini(low.x, x)
			low.y = mini(low.y, y)
			high.x = maxi(high.x, x)
			high.y = maxi(high.y, y)
	if high.x < 0:
		return Rect2i()
	return Rect2i(low, high - low + Vector2i.ONE)


func _check(label: String, passed: bool, detail: String) -> void:
	checks += 1
	if not passed:
		failures += 1
	print("  [%s] %s  (%s)" % ["ok" if passed else "FAIL", label, detail])


func _fail(text: String) -> void:
	checks += 1
	failures += 1
	print("  [FAIL] %s" % text)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame
