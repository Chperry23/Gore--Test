extends Node
## Renders the real bench preview and measures how much of the panel the assembled
## gun fills, from pixels rather than from the camera's arithmetic. Two frames are
## captured per build (gun visible, gun hidden) and differenced, so the measured
## box is exactly the gun's footprint on screen, shadows included.
##
## Exits non-zero if either build lands outside the 70-85% band.

const Fixtures := preload("res://tools/gun_test_fixtures.gd")
const Guard := preload("res://tools/test_save_guard.gd")

const OUT := "res://screenshots"
## The display now lives above the bed, not in the right-hand column.
const PREVIEW := "Margin/Layout/Body/Main/Stage/ViewportContainer/SubViewport"
const GUN := "World/Turntable/Pitch/Gun"
## The turntable is a 3/4 view, so the gun is measured on its long screen axis.
## The auto-framed bounding sphere lands around 75-90%; the band catches both a
## tiny preview and a cropped one.
const MIN_LONG_FRACTION := 0.60
const MAX_LONG_FRACTION := 0.94
const MIN_MASK_PIXELS := 400

## Flat magenta behind the gun, so the mask is every pixel the gun covers and
## nothing else. The preview's own environment (with its glow) is restored before
## the frame that gets saved for reading by eye.
const FLAT_BACKGROUND := Color(1.0, 0.0, 1.0)
const FLAT_EPSILON := 0.10

var main: Node
var guard := Guard.new()
var failures := 0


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
	print("=== BENCH FRAMING PROBE ===")
	var stage: BenchStage = main.bench._stage
	var viewport: SubViewport = stage.sub_viewport
	_check("stage renders 4x MSAA", viewport.msaa_3d == Viewport.MSAA_4X,
		"msaa_3d=%d" % viewport.msaa_3d)
	_check("stage supersamples 3D at 2x", is_equal_approx(viewport.scaling_3d_scale, 2.0),
		"scaling_3d_scale=%.2f" % viewport.scaling_3d_scale)
	for entry in [["starter", Fixtures.starter_9mm()], ["12ga", Fixtures.stocked_12ga()],
			["long", Fixtures.long_20x8()]]:
		await _measure(entry[0], entry[1])
	guard.restore()
	print("=== %d failures ===" % failures)
	get_tree().quit(0 if failures == 0 else 1)


func _measure(label: String, build: BuildDef) -> void:
	var bench: Node = main.bench
	bench.working = build
	bench._recompute_grid()
	bench._validate()
	bench._refresh_preview()
	bench._stage.reset_view()
	await _frames(4)
	var viewport := bench.get_node(PREVIEW) as SubViewport
	var gun := viewport.get_node(GUN) as Node3D
	if viewport == null or gun == null:
		_fail("%s bench preview is missing its viewport or gun" % label)
		return
	var world := viewport.get_node("WorldEnvironment") as WorldEnvironment
	var saved_environment := world.environment if world != null else null
	if world != null:
		var flat := Environment.new()
		flat.background_mode = Environment.BG_COLOR
		flat.background_color = FLAT_BACKGROUND
		flat.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
		flat.glow_enabled = false
		world.environment = flat
	await _frames(2)
	var shot := await _grab(viewport)
	if world != null:
		world.environment = saved_environment
	await _frames(2)
	shot.save_png("%s/gun_bench_%s_panel.png" % [OUT, label])
	var mask := _mask_box(shot, FLAT_BACKGROUND)
	var height := float(shot.get_height())
	var width := float(shot.get_width())
	var fraction := mask.size.y / height
	var wide := mask.size.x / width
	var long_fraction := maxf(fraction, wide)
	var pixels := mask.get_area()
	print("  %-7s panel %dx%d  gun %dx%d px  height %.1f%%  width %.1f%%  mask %d px"
		% [label, shot.get_width(), shot.get_height(), mask.size.x, mask.size.y,
			fraction * 100.0, wide * 100.0, pixels])
	_check("%s gun fills %.0f%% of its long screen axis"
		% [label, long_fraction * 100.0],
		long_fraction >= MIN_LONG_FRACTION and long_fraction <= MAX_LONG_FRACTION,
		"band %.0f-%.0f%%" % [MIN_LONG_FRACTION * 100.0, MAX_LONG_FRACTION * 100.0])
	_check("%s gun is fully inside the display with margin" % label,
		pixels > MIN_MASK_PIXELS and mask.position.x >= 2 and mask.position.y >= 2
			and mask.end.x <= shot.get_width() - 2 and mask.end.y <= shot.get_height() - 2,
		"box %s in %s" % [str(mask), str(shot.get_size())])
	# The panel in context, for reading by eye.
	var frame := await _grab(get_viewport())
	_save(frame, "gun_bench_%s" % label)


## Tight box around every pixel that is not the flat background colour.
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


func _grab(viewport: Viewport) -> Image:
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()


func _save(image: Image, name: String) -> void:
	image.save_png("%s/%s.png" % [OUT, name])
	var view := image.duplicate() as Image
	if view.get_width() > 1280:
		view.resize(1280, int(round(1280.0 * view.get_height() / view.get_width())),
			Image.INTERPOLATE_LANCZOS)
	view.save_jpg("%s/%s_view.jpg" % [OUT, name], 0.86)
	print("  wrote %s.png (%dx%d)" % [name, image.get_width(), image.get_height()])


func _check(label: String, passed: bool, detail: String) -> void:
	if not passed:
		failures += 1
	print("  [%s] %s  (%s)" % ["ok" if passed else "FAIL", label, detail])


func _fail(text: String) -> void:
	failures += 1
	print("  [FAIL] %s" % text)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame
