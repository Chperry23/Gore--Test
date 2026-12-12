extends Node
## Headless integration test. Exit code 0 means the loop works.
##
##   godot --headless --path . res://tools/smoke_test.tscn
##
## This boots the real main scene and drives it: start a run, check the floor
## was built, fire the gun, kill an enemy, open the bench and place a part,
## descend a floor. It proves logic and wiring, not visuals.
##
## Fast iteration uses the same order as the full run, but can stop after a
## named suite. Later suites depend on the earlier run, so only prefixes are
## supported:
##
##   godot --headless --path . res://tools/smoke_test.tscn -- --list
##   godot --headless --path . res://tools/smoke_test.tscn -- --through=movement_tech

var failures := 0
var checks := 0
var main: Node
var _guard := TestSaveGuard.new()
var _suites: Array[Dictionary] = []
var _through := ""

## These are called from another suite rather than registered in the table.
## Keeping the list explicit makes an unregistered top-level check fail loudly.
const SMOKE_HELPERS := [
	"_check_data",
	"_check_boot",
	"_check_locked_room_escape",
	"_check_crosshair_convergence",
	"_check_boss_patterns",
	"_check_all_door_directions",
]


func _ready() -> void:
	_guard.backup()
	await get_tree().process_frame
	_suites = _build_suites()
	_parse_args()
	if not _validate_suites():
		_print_suites()
		_guard.restore()
		get_tree().quit(2)
		return

	if OS.get_cmdline_user_args().has("--list"):
		_print_suites()
		_guard.restore()
		get_tree().quit(0)
		return
	if _through != "" and not _suite_names().has(_through):
		printerr("unknown smoke suite '%s'" % _through)
		_print_suites()
		_guard.restore()
		get_tree().quit(2)
		return

	print("=== GUNPRINT SMOKE TEST ===")
	print("engine %s" % Engine.get_version_info()["string"])

	_check_data()
	await _check_boot()
	if main != null:
		for suite in _suites:
			await _run_suite(suite)
			if _through == suite["name"]:
				break

	# Tests may open the real bench and start a run; leave the player's meta and
	# Continue button exactly as they were.
	_guard.restore()
	if _through == "":
		print("=== %d checks, %d failures ===" % [checks, failures])
	else:
		print("=== %d checks, %d failures (through %s) ===" % [checks, failures, _through])
	if failures > 0:
		printerr("SMOKE TEST FAILED")
	get_tree().quit(0 if failures == 0 else 1)


func _build_suites() -> Array[Dictionary]:
	return [
		{"name": "menu", "call": Callable(self, "_check_menu")},
		{"name": "run", "call": Callable(self, "_check_run")},
		{"name": "movement_tech", "call": Callable(self, "_check_movement_tech")},
		{"name": "render_contracts", "call": Callable(self, "_check_render_contracts")},
		{"name": "combat", "call": Callable(self, "_check_combat")},
		{"name": "fx_pool", "call": Callable(self, "_check_fx_pool")},
		{"name": "sidearms", "call": Callable(self, "_check_sidearms")},
		{"name": "bench", "call": Callable(self, "_check_bench")},
		{"name": "pack_builds", "call": Callable(self, "_check_pack_builds")},
		{"name": "viewmodel_hands", "call": Callable(self, "_check_viewmodel_hands")},
		{"name": "floor_progress", "call": Callable(self, "_check_floor_progress")},
		{"name": "room_geometry", "call": Callable(self, "_check_room_geometry")},
		{"name": "enemy_spawn_ring", "call": Callable(self, "_check_enemy_spawn_ring")},
		{"name": "door_round_trip", "call": Callable(self, "_check_door_round_trip")},
		{"name": "door_physics_transition", "call": Callable(self, "_check_door_physics_transition")},
		{"name": "prop_collision", "call": Callable(self, "_check_prop_collision")},
		{"name": "empty_rooms_open", "call": Callable(self, "_check_empty_rooms_open")},
		{"name": "cleared_revisit", "call": Callable(self, "_check_cleared_revisit")},
		{"name": "revisit_arrival", "call": Callable(self, "_check_revisit_arrival")},
		{"name": "minimap", "call": Callable(self, "_check_minimap")},
		{"name": "flying_hitbox", "call": Callable(self, "_check_flying_hitbox")},
		{"name": "room_template_zones", "call": Callable(self, "_check_room_template_zones")},
		{"name": "editor_preview", "call": Callable(self, "_check_editor_preview")},
		{"name": "start_combat_seeds", "call": Callable(self, "_check_start_combat_seeds")},
		{"name": "boss_adds", "call": Callable(self, "_check_boss_adds")},
		{"name": "boss_variants", "call": Callable(self, "_check_boss_variants")},
		{"name": "ascension", "call": Callable(self, "_check_ascension")},
		{"name": "hud_notices", "call": Callable(self, "_check_hud_notices"), "async": false},
		{"name": "audio", "call": Callable(self, "_check_audio"), "async": false},
	]


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--through="):
			_through = arg.trim_prefix("--through=")


func _run_suite(suite: Dictionary) -> void:
	var call: Callable = suite["call"]
	if bool(suite.get("async", true)):
		await call.call()
	else:
		call.call()


func _validate_suites() -> bool:
	var registered := {}
	for suite in _suites:
		var suite_name: String = suite["name"]
		if suite_name.is_empty() or registered.has(suite_name):
			printerr("smoke suite names must be unique and non-empty")
			return false
		registered[suite_name] = true
	for suite in _suites:
		var call: Callable = suite["call"]
		registered[call.get_method()] = true
	var missing: Array[String] = []
	for method in get_method_list():
		var method_name: String = method["name"]
		if method_name.begins_with("_check_") and not registered.has(method_name) \
			and not SMOKE_HELPERS.has(method_name):
			missing.append(method_name)
	if not missing.is_empty():
		printerr("smoke suite table is missing: %s" % str(missing))
		return false
	return true


func _suite_names() -> Array[String]:
	var names: Array[String] = []
	for suite in _suites:
		names.append(suite["name"])
	return names


func _print_suites() -> void:
	print("smoke suites (always run: data, boot):")
	for name in _suite_names():
		print("  %s" % name)


## Regression: floor transitions fire two notices inside the fade window, so a
## fast run used to stack three of them down the middle of the screen.
func _check_hud_notices() -> void:
	print("\n-- hud notices --")
	main.hud._on_notice("notice one")
	main.hud._on_notice("notice two")
	main.hud._on_notice("notice three")
	var shown: int = main.hud._notices.get_child_count()
	_expect("notices never stack past the limit", shown <= main.hud.notice_limit,
		"(showing %d)" % shown)
	var newest := main.hud._notices.get_child(shown - 1) as Label
	_expect("newest notice is the one shown last", newest != null and newest.text == "notice three",
		"(got '%s')" % (newest.text if newest != null else "none"))


## Regression for the exit leaks: the pool must be releasable, and on a machine
## with no audio device (headless Dummy driver) no playback may start at all,
## because those playbacks were never reclaimed and showed up as leaked
## AudioStreamWAV/Playback instances at exit. Also guards the one-shot gun
## cues: a multi-take recording would fire extra bangs after the shot.
func _check_audio() -> void:
	print("\n-- audio shutdown --")
	# One trigger pull is one report. The gun WAVs arrived as multi-take
	# recordings: playing a whole file fired extra bangs seconds after the shot,
	# with nothing on screen pulling a trigger. Each cue has its own cap, because
	# a single report with a long natural tail (gun_medium is 0.9 s) must pass.
	var long_cues: Array[String] = []
	for cue_name in Sfx.ONE_SHOT_MAX_SECONDS:
		var cue: AudioStream = Sfx.LIBRARY.get(cue_name)
		var seconds := 0.0
		if cue is AudioStreamWAV:
			seconds = (cue as AudioStreamWAV).get_length()
		elif cue is AudioStreamOggVorbis:
			seconds = (cue as AudioStreamOggVorbis).get_length()
		var limit: float = Sfx.ONE_SHOT_MAX_SECONDS[cue_name]
		if seconds <= 0.0 or seconds > limit:
			long_cues.append("%s=%.2fs>%.2fs" % [cue_name, seconds, limit])
	_expect("every gunshot cue is one report", long_cues.is_empty(), str(long_cues))
	var headless := AudioServer.get_driver_name() == "Dummy"
	_expect("audio device state is detected", Sfx._silent_output == headless,
		"(silent=%s driver=%s)" % [Sfx._silent_output, AudioServer.get_driver_name()])
	Sfx.play("ui_click")
	Sfx.play_at("ui_click", Vector3.ZERO)
	var started := 0
	for player in Sfx._players_2d:
		if player.playing:
			started += 1
	if headless:
		_expect("no playback starts without an audio device", started == 0, "(playing=%d)" % started)
	Sfx.stop_all()
	var busy := 0
	var held := 0
	for player in Sfx._players_2d:
		if player.playing:
			busy += 1
		if player.stream != null:
			held += 1
	for player in Sfx._players_3d:
		if player.playing:
			busy += 1
		if player.stream != null:
			held += 1
	_expect("stop_all leaves no player playing", busy == 0, "(playing=%d)" % busy)
	_expect("stop_all releases every stream", held == 0, "(streams=%d)" % held)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


## Physics waits for controller checks: process frames can outrun the fixed
## physics tick in headless mode, which makes timing assertions flaky.
func _physics_frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _expect(label: String, condition: bool, detail := "") -> void:
	checks += 1
	if condition:
		print("  PASS  %s" % label)
	else:
		failures += 1
		printerr("  FAIL  %s %s" % [label, detail])


func _check_data() -> void:
	print("\n-- data --")
	_expect("catalog loaded", GameState.catalog.size() >= 15, "(got %d)" % GameState.catalog.size())
	_expect("filaments loaded", GameState.filaments.size() >= 6, "(got %d)" % GameState.filaments.size())
	var bad := 0
	for part in GameState.catalog:
		if not part.validate().is_empty():
			bad += 1
			printerr("    invalid part: %s %s" % [part.id, part.validate()])
	_expect("every part validates", bad == 0, "(%d invalid)" % bad)
	var barrels := 0
	var receivers := 0
	for part in GameState.catalog:
		if part.part_class == PartDef.PartClass.BARREL:
			barrels += 1
		elif part.part_class == PartDef.PartClass.RECEIVER:
			receivers += 1
	_expect("barrels and receivers present", barrels >= 3 and receivers >= 2,
		"(%d barrels, %d receivers)" % [barrels, receivers])
	print("     catalog: %d parts, %d filaments, %d blueprints" % [
		GameState.catalog.size(), GameState.filaments.size(), GameState.blueprints.size()])


func _check_boot() -> void:
	print("\n-- boot --")
	var scene := load("res://game/main.tscn") as PackedScene
	_expect("main scene loads", scene != null)
	if scene == null:
		return
	main = scene.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect("main built its UI", main.menu != null and main.bench != null and main.hud != null)
	_expect("menu is showing", main.menu.visible)


## Structural guard for the title screen. The corrupted menu scene still
## instantiated and passed every other gate, so only a direct contract check
## catches duplicate or missing controls. Paths mirror menu.gd's bindings.
func _check_menu() -> void:
	print("\n-- menu --")
	var panel := main.menu.get_node_or_null("SettingsPanel") as Control
	_expect("settings panel exists", panel != null)
	if panel == null:
		return
	var root_paths := {
		# The plate is the title photo, so it is a texture, not a flat colour.
		"Background": "TextureRect",
		"Scrim": "ColorRect",
		"Rule": "ColorRect",
		"Title": "Label",
		"Tagline": "Label",
		"Controls": "Label",
	}
	var root_wrong: Array[String] = []
	for key in root_paths:
		var path := String(key)
		var node: Node = main.menu.get_node_or_null(path)
		if node == null or node.get_class() != String(root_paths[key]):
			root_wrong.append(path)
	_expect("title screen has its visual furniture", root_wrong.is_empty(),
		"(missing or wrong type: %s)" % ", ".join(root_wrong))
	# 13 authored children (plate, scrim, rule, three labels, four buttons, the
	# settings panel and the melt rim) plus the save-coalescing timer and the
	# Elemental Keys button menu.gd adds.
	_expect("title screen has the expected 15 direct children",
		main.menu.get_child_count() == 15, "(has %d)" % main.menu.get_child_count())
	_expect("settings panel starts hidden", not panel.visible)
	_expect("settings panel has exactly one of every control",
		panel.get_child_count() == 39, "(has %d)" % panel.get_child_count())
	var paths := {
		"ContinueButton": "Button",
		"StartButton": "Button",
		"SettingsButton": "Button",
		"QuitButton": "Button",
		"Footer": "Label",
		"SettingsPanel/Background": "ColorRect",
		"SettingsPanel/Heading": "Label",
		"SettingsPanel/IconSettings": "TextureRect",
		"SettingsPanel/Rule": "ColorRect",
		"SettingsPanel/SensitivityLabel": "Label",
		"SettingsPanel/BobLabel": "Label",
		"SettingsPanel/Sensitivity": "HSlider",
		"SettingsPanel/Bob": "HSlider",
		"SettingsPanel/FovLabel": "Label",
		"SettingsPanel/DamageNumbers": "CheckButton",
		"SettingsPanel/Fov": "HSlider",
		"SettingsPanel/PostFx": "CheckButton",
		"SettingsPanel/ShakeLabel": "Label",
		"SettingsPanel/InvertY": "CheckButton",
		"SettingsPanel/Shake": "HSlider",
		"SettingsPanel/VolumeLabel": "Label",
		"SettingsPanel/Volume": "HSlider",
		"SettingsPanel/MusicLabel": "Label",
		"SettingsPanel/Music": "HSlider",
		"SettingsPanel/SfxLabel": "Label",
		"SettingsPanel/Sfx": "HSlider",
		"SettingsPanel/Gore": "CheckButton",
		"SettingsPanel/SeedLabel": "Label",
		"SettingsPanel/SeedEdit": "LineEdit",
		"SettingsPanel/BackButton": "Button",
		"SettingsPanel/GraphicsHeading": "Label",
		"SettingsPanel/QualityLabel": "Label",
		"SettingsPanel/Quality": "OptionButton",
		"SettingsPanel/DisplayLabel": "Label",
		"SettingsPanel/Display": "OptionButton",
		"SettingsPanel/ResolutionLabel": "Label",
		"SettingsPanel/Resolution": "OptionButton",
		"SettingsPanel/AaLabel": "Label",
		"SettingsPanel/Aa": "OptionButton",
		"SettingsPanel/FrameLimitLabel": "Label",
		"SettingsPanel/FrameLimitValue": "Label",
		"SettingsPanel/FrameLimit": "HSlider",
		"SettingsPanel/VSync": "CheckButton",
		"SettingsPanel/GraphicsHint": "Label",
	}
	var wrong: Array[String] = []
	for key in paths:
		var path := String(key)
		var want_type := String(paths[key])
		var node: Node = main.menu.get_node_or_null(path)
		if node == null or node.get_class() != want_type:
			wrong.append(path)
	_expect("every menu path menu.gd binds resolves", wrong.is_empty(),
		"(missing or wrong type: %s)" % ", ".join(wrong))
	var heading := main.menu.get_node_or_null("SettingsPanel/Heading") as Label
	_expect("settings heading uses the panel display size",
		heading != null and heading.theme_type_variation == &"DisplayM")
	# The static filter was a full-screen animated hash. Presence of the old
	# uniform means it came back, even if its strength is zero.
	var post := main.hud.get_node_or_null("Post") as ColorRect
	var grade: ShaderMaterial = null
	if post != null:
		grade = post.material as ShaderMaterial
	var grain := false
	if grade != null and grade.shader != null:
		for uniform in grade.shader.get_shader_uniform_list():
			if String(uniform.get("name", "")) == "grain_strength":
				grain = true
	_expect("scene grade no longer draws animated grain", not grain)
	if post != null:
		main.hud._set_post_fx(false)
		_expect("vignette toggle hides the scene grade", not post.visible)
		main.hud._set_post_fx(true)
		_expect("vignette toggle restores the scene grade", post.visible)
	# A graphics choice must reach the saved settings and the live Environment,
	# not just the OptionButton label.
	var quality_button := main.menu.get_node_or_null("SettingsPanel/Quality") as OptionButton
	_expect("graphics quality list is populated",
		quality_button != null and quality_button.item_count == 4)
	var env := load("res://assets/environment/env_dungeon.tres") as Environment
	# AA is a separate setting from Quality. Isolate it here so a player who
	# saved AA Off still gets the Ultra quality check this test is about.
	var aa_before := str(GameState.settings.get("aa", "msaa4"))
	GameState.settings["aa"] = "msaa4"
	if quality_button != null and env != null:
		quality_button.select(3)
		quality_button.item_selected.emit(3)
		_expect("ultra quality enables SDFGI",
			GameState.settings.get("quality") == "ultra" and env.sdfgi_enabled)
		_expect("4x MSAA is active with screen-space AA off",
			get_viewport().msaa_3d == Viewport.MSAA_4X
			and get_viewport().screen_space_aa == Viewport.SCREEN_SPACE_AA_DISABLED)
		quality_button.select(0)
		quality_button.item_selected.emit(0)
		_expect("low quality disables SDFGI and screen-space AO",
			GameState.settings.get("quality") == "low"
			and not env.sdfgi_enabled and not env.ssao_enabled)
		quality_button.select(2)
		quality_button.item_selected.emit(2)
	# The shadow policy is per role, not per light: High spends its map on the
	# braziers and perimeter torches next to the fight; Medium still keeps only
	# the braziers so its atlas stays cheap.
	var probe_light := OmniLight3D.new()
	main.add_child(probe_light)
	DisplaySettings.register_light(probe_light, "brazier")
	_expect("high quality shadows the braziers", probe_light.shadow_enabled)
	DisplaySettings.register_light(probe_light, "torch")
	_expect("high quality shadows the perimeter torches", probe_light.shadow_enabled)
	if quality_button != null:
		quality_button.select(1)
		quality_button.item_selected.emit(1)
		_expect("medium quality leaves perimeter torches unshadowed",
			not probe_light.shadow_enabled)
		quality_button.select(2)
		quality_button.item_selected.emit(2)
		_expect("high quality restores torch shadows", probe_light.shadow_enabled)
	probe_light.free()
	var floor_material := DungeonMaterials.floor_material(0, 0, Color(0.5, 0.48, 0.44))
	_expect("dungeon floor uses the triplanar CC0 material",
		floor_material.uv1_triplanar and floor_material.albedo_texture != null
		and floor_material.normal_enabled)
	var display_button := main.menu.get_node_or_null("SettingsPanel/Display") as OptionButton
	if display_button != null:
		_expect("display mode offers windowed, borderless and fullscreen",
			display_button.item_count == 3
			and str(display_button.get_item_metadata(1)) == "borderless")
		display_button.select(1)
		display_button.item_selected.emit(1)
		_expect("borderless display mode reaches the saved settings",
			GameState.settings.get("display_mode") == "borderless")
	var aa_button := main.menu.get_node_or_null("SettingsPanel/Aa") as OptionButton
	if aa_button != null:
		_expect("2x MSAA is not offered because it breaks screen-space GI on AMD Vulkan",
			aa_button.item_count == 3
			and str(aa_button.get_item_metadata(1)) == "msaa4")
	GameState.settings["aa"] = aa_before
	DisplaySettings.apply(GameState.settings)
	# frame_pacing_probe measures the half-refresh cap inside its own 13.25 ms
	# p95 budget on a single client; the 165 ceiling misses 6.67 ms at High.
	_expect("shipping frame cap is 83, half of the 165 Hz panel",
		DisplaySettings.FPS_LIMIT == 83)
	# The frame-limit slider covers 40-250 with Unlimited as its top step. A
	# stored 0 is unlimited, matching Engine.max_fps; the headless gate cannot
	# prove the live cap, so assert the values the menu writes and maps.
	var fps_slider := main.menu.get_node_or_null("SettingsPanel/FrameLimit") as HSlider
	var vsync_button := main.menu.get_node_or_null("SettingsPanel/VSync") as CheckButton
	if fps_slider != null and vsync_button != null:
		fps_slider.value = DisplaySettings.FPS_UNLIMITED
		_expect("frame limit top step saves unlimited",
			GameState.settings.get("fps_limit") == 0
			and DisplaySettings.fps_cap(0) == 0
			and DisplaySettings.fps_label(0) == "Unlimited")
		fps_slider.value = 120
		_expect("frame limit saves a 40-250 fps value",
			GameState.settings.get("fps_limit") == 120
			and DisplaySettings.fps_cap(120) == 120)
		vsync_button.button_pressed = false
		_expect("vsync switch reaches the saved settings",
			GameState.settings.get("vsync") == false)
		vsync_button.button_pressed = true
		fps_slider.value = DisplaySettings.FPS_LIMIT
		_expect("frame limit restores the shipping default",
			GameState.settings.get("fps_limit") == 83
			and fps_slider.value == 83)
	var resolution_button := main.menu.get_node_or_null("SettingsPanel/Resolution") as OptionButton
	if resolution_button != null:
		resolution_button.select(0)
		resolution_button.item_selected.emit(0)
		_expect("resolution choice reaches the saved settings",
			GameState.settings.get("resolution") == "1280x720")
		resolution_button.select(2)
		resolution_button.item_selected.emit(2)
	var icon := main.menu.get_node_or_null("SettingsPanel/IconSettings") as TextureRect
	_expect("settings gear icon is authored", icon != null and icon.texture != null)
	var ranges := {
		"Sensitivity": Vector3(0.0005, 0.008, 0.0001),
		"FrameLimit": Vector3(40.0, 251.0, 1.0),
		"Bob": Vector3(0.0, 2.0, 0.05),
		"Fov": Vector3(60.0, 96.0, 1.0),
		"Shake": Vector3(0.0, 1.5, 0.05),
		"Volume": Vector3(0.0, 1.0, 0.01),
		"Music": Vector3(0.0, 1.0, 0.01),
		"Sfx": Vector3(0.0, 1.0, 0.01),
	}
	var drifted: Array[String] = []
	for key in ranges:
		var slider := main.menu.get_node_or_null("SettingsPanel/" + String(key)) as HSlider
		var want := ranges[key] as Vector3
		if slider == null or not is_equal_approx(slider.min_value, want.x) or not is_equal_approx(slider.max_value, want.y) or not is_equal_approx(slider.step, want.z):
			drifted.append(String(key))
	_expect("settings sliders keep their working ranges", drifted.is_empty(),
		"(drifted: %s)" % ", ".join(drifted))
	# The title buttons are the first thing the player touches; drive the real
	# signals rather than trusting node presence.
	(main.menu.get_node("SettingsButton") as Button).pressed.emit()
	await get_tree().process_frame
	_expect("title settings opens the authored panel",
		panel.visible and not (main.menu.get_node("StartButton") as Button).visible)
	(main.menu.get_node("SettingsPanel/BackButton") as Button).pressed.emit()
	await get_tree().process_frame
	_expect("settings back restores the title buttons",
		not panel.visible and (main.menu.get_node("StartButton") as Button).visible)
	(main.menu.get_node("SettingsPanel/SeedEdit") as LineEdit).text = "777"
	# Start burns the title away before the run begins, so wait for the hand-off
	# rather than one frame: a stuck melt then fails here instead of cascading.
	# Lambdas capture locals by value, so the seed is collected into an array.
	var handed_off: Array[int] = []
	var on_start := func(seed_value: int) -> void: handed_off.append(seed_value)
	main.menu.start_requested.connect(on_start)
	(main.menu.get_node("StartButton") as Button).pressed.emit()
	var deadline := Time.get_ticks_msec() + 5000
	while handed_off.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	main.menu.start_requested.disconnect(on_start)
	await get_tree().process_frame
	_expect("title start burns the menu then begins a run",
		not handed_off.is_empty() and main.state == main.State.PLAY and main.player != null,
		"(handed off %s, state %d)" % [str(handed_off), int(main.state)])
	_expect("title start carries the seed field into the run",
		handed_off == [777] and GameState.seed_value == 777,
		"(signalled %s, seed %d)" % [str(handed_off), GameState.seed_value])
	(main.menu.get_node("SettingsPanel/SeedEdit") as LineEdit).text = ""


func _check_run() -> void:
	print("\n-- run start --")
	main._start_run(424242)
	for i in 8:
		await get_tree().physics_frame
	_expect("player exists", main.player != null)
	_expect("player is in the player group", main.player.is_in_group(&"player"))
	_expect("player has a weapon", main.player.weapon != null)
	_expect("floor plan generated", not main.dungeon.plan.is_empty())
	_expect("room built", main.dungeon.current_room != null)
	if main.dungeon.current_room != null:
		var start_room: Room = main.dungeon.current_room
		var decal_pool := start_room.get_node_or_null("Decals") as DecalPool
		var floor_grime := 0
		var wall_cards := 0
		if decal_pool != null:
			for child in decal_pool.get_children():
				if child.has_meta(&"wall_patch"):
					wall_cards += 1
				var decal := child as Decal
				if decal != null and decal.get_meta(&"decal_kind", &"") == &"grime":
					floor_grime += 1
		_expect("floor grime is placed and floating wall cards are gone",
			floor_grime > 0 and wall_cards == 0,
			"(%d floor grime, %d wall cards)" % [floor_grime, wall_cards])
		_expect("arena is large enough for the player scale",
			start_room.shell.width >= 24.0 and start_room.shell.depth >= 18.0,
			"(%.1f x %.1f m)" % [start_room.shell.width, start_room.shell.depth])
		var kaykit_props := 0
		var start_enemies := 0
		for child in start_room.get_children():
			if String(child.name).begins_with("Kaykit"):
				kaykit_props += 1
			if child is Enemy:
				start_enemies += 1
		_expect("CC0 KayKit prefabs are instanced in the editor scene flow", kaykit_props > 0,
			"(%d props)" % kaykit_props)
		_expect("the start hub is a safe room", start_enemies == 0,
			"(%d enemies)" % start_enemies)
		var hub_printer: Node = start_room.get_node_or_null("Printer")
		var hub_shop: Node = start_room.get_node_or_null("Shop")
		_expect("the hub holds the printer", hub_printer is FilamentPrinter)
		_expect("the hub holds the shop",
			hub_shop is Interactable and (hub_shop as Interactable).prompt_text == "Trade")
		if hub_printer is Node3D and hub_shop is Node3D:
			_expect("the hub stations do not overlap",
				(hub_printer as Node3D).position.distance_to((hub_shop as Node3D).position) >= 4.0,
				"(%.1f m apart)" % (hub_printer as Node3D).position.distance_to((hub_shop as Node3D).position))
		# Presence is not usability: drive both authored interactables and check
		# the real overlays open and close through the hub's signal chain.
		if hub_shop is Interactable:
			(hub_shop as Interactable).interact(main.player)
			await get_tree().process_frame
			_expect("the hub shop really opens the shop", main.shop.visible)
			main._close_shop()
			await get_tree().process_frame
			_expect("the hub shop closes cleanly", not main.shop.visible and main.state == main.State.PLAY)
		if hub_printer is FilamentPrinter:
			var printer_use := (hub_printer as FilamentPrinter).get_node_or_null("Interactable") as Interactable
			_expect("the hub printer has its authored interactable", printer_use != null)
			if printer_use != null:
				printer_use.interact(main.player)
				await get_tree().process_frame
				_expect("the hub printer really opens the bench", main.bench.visible)
				main._close_bench()
				await get_tree().process_frame
				_expect("the hub printer closes cleanly",
					not main.bench.visible and main.state == main.State.PLAY)
	var start_cell: Vector2i = main.dungeon.plan.get("start", Vector2i(-1, -1))
	_expect("the hub is the central start cell", main.dungeon.hub_cell == start_cell,
		"(hub %s, start %s)" % [str(main.dungeon.hub_cell), str(start_cell)])
	var combat_cells := 0
	var start_neighbour_combat := false
	for cell in main.dungeon.kind_of.keys():
		if int(main.dungeon.kind_of[cell]) == Room.Kind.COMBAT:
			combat_cells += 1
			if absi(cell.x - start_cell.x) + absi(cell.y - start_cell.y) == 1:
				start_neighbour_combat = true
	_expect("starter floor contains combat rooms", combat_cells >= 2, "(%d)" % combat_cells)
	_expect("first door leads to a fight", start_neighbour_combat)
	_expect("F-04 authored room template selected",
		main.dungeon.current_room != null and main.dungeon.current_room.template != null,
		"(template missing)")
	_expect("hud visible", main.hud.visible)
	_expect("player took no fall damage", main.player.global_position.y > -2.0,
		"(y=%.2f)" % main.player.global_position.y)
	var stats: Dictionary = main.player.weapon.stats
	_expect("weapon stats came from parts", float(stats["damage"]) > 9.0,
		"(damage %.1f)" % stats["damage"])
	print("     seed %d, floor %d, rooms %d, weapon dmg %.1f @ %.1f/s" % [
		GameState.seed_value, GameState.floor_index + 1,
		Array(main.dungeon.plan.get("rooms", [])).size(), stats["damage"], stats["fire_rate"]])

	# Settings are reachable from the pause overlay, not only the title screen.
	main.state = main.State.PAUSED
	main.pause_menu.visible = true
	(main.pause_menu.get_node("SettingsButton") as Button).pressed.emit()
	_expect("pause settings opens the authored panel",
		main.menu.visible and main.menu._panel.visible and not main.pause_menu.visible)
	(main.menu.get_node("SettingsPanel/BackButton") as Button).pressed.emit()
	_expect("pause settings returns to the pause screen",
		main.pause_menu.visible and not main.menu.visible)
	main._resume()


## Physical movement regressions for the Deadlock-style controller. A private
## lane room keeps the checks deterministic without moving the dungeon or the
## save state; the player is put back exactly where this started.
func _check_movement_tech() -> void:
	print("\n-- movement tech --")
	var original_room: Room = main.dungeon.current_room
	var original_position: Vector3 = main.player.global_position
	var original_rotation: Vector3 = main.player.rotation
	var room := (load("res://scenes/dungeon/room.tscn") as PackedScene).instantiate() as Room
	# A real locked arena: one enemy keeps the production gate barred, but the
	# enemy is disabled below so it cannot interfere with the movement checks.
	room.kind = Room.Kind.COMBAT
	room.zone = 0
	room.depth = 1
	room.size_cells = Vector2i(12, 9)
	room.doors = [Room.Dir.NORTH]
	room.prop_count_base = 0
	room.prop_count_step = 0
	room.combat_enemy_base = 1
	room.combat_enemy_step = 0
	room.kaykit_dressing = false
	# A measure-only lane: the archetypes would put a walkway through the very
	# spot the physics checks teleport to.
	room.compose_layout = false
	room.player = main.player
	room.position = Vector3(4000.0, 0.0, 0.0)
	main.add_child(room)
	room.build()
	# The production room has a fall-recovery net. A seal test must see an actual
	# escape instead of a teleport back to the room, so move that net far below
	# the test volume. The room's real shell and gate are untouched.
	room.fall_recovery_y = -1000.0
	await _frames(4)
	_expect("movement lane room builds", room.shell != null and original_room != null)
	if room.shell == null:
		room.queue_free()
		return
	for enemy in room.content.enemies:
		if enemy is CollisionObject3D:
			(enemy as CollisionObject3D).collision_layer = 0
			(enemy as CollisionObject3D).collision_mask = 0
		enemy.process_mode = Node.PROCESS_MODE_DISABLED
		enemy.visible = false
	var center := room.global_position + Vector3(room.shell.width * 0.5, 0.2, room.shell.depth * 0.5)
	var east := room.global_position + Vector3(room.shell.width, 2.0, room.shell.depth * 0.5)
	var player: Player = main.player

	_expect("movement keeps the authored base speed and dash contract",
		is_equal_approx(player.move_speed, 5.0) and is_equal_approx(player.dash_speed, 13.0)
		and is_equal_approx(player.dash_time, 0.15) and is_equal_approx(player.dash_cooldown, 1.2)
		and is_equal_approx(player.jump_velocity, 4.6))

	# Air inertia: teleport above the floor, wait out the stale floor contact,
	# then launch sideways. There is no ground friction in the air.
	player.teleport_to(room.global_position + Vector3(6.0, 1.2, 9.0),
		room.global_position + Vector3(6.0, 1.2, 8.0))
	await _physics_frames(3)
	player.velocity = Vector3(13.0, 0.0, 0.0)
	await _physics_frames(15)
	_expect("air movement keeps dash momentum instead of clamping to walk speed",
		player._horizontal_speed() > 12.5 and not player.is_on_floor(),
		"(speed %.2f, floor %s)" % [player._horizontal_speed(), player.is_on_floor()])

	# Dash-jump: the jump frame must not apply ground friction.
	player.teleport_to(center, center + Vector3(0.0, 0.0, -1.0))
	for i in 30:
		await get_tree().physics_frame
		if player.is_on_floor():
			break
	player._dash_cooldown = 0.0
	player.velocity = Vector3.ZERO
	player._start_dash(Vector3.ZERO)
	var dash_jumped := player._try_jump()
	await _physics_frames(3)
	_expect("jump during a grounded dash preserves its horizontal speed",
		dash_jumped and player.velocity.y > 3.0 and player._horizontal_speed() > 11.0,
		"(jumped %s, speed %.2f, vy %.2f, floor %s)" % [dash_jumped, player._horizontal_speed(), player.velocity.y, player.is_on_floor()])
	await _physics_frames(24)

	# A dash-jump has to pay off in distance, not just a speed readout on frame
	# one. Compare a moving base-speed jump with a standing-start dash-jump in
	# the same empty lane.
	player.teleport_to(center, center + Vector3(0.0, 0.0, -1.0))
	for i in 30:
		await get_tree().physics_frame
		if player.is_on_floor():
			break
	player.velocity = Vector3(0.0, 0.0, -player.move_speed)
	player._try_jump()
	var plain_start := player.global_position.z
	for i in 120:
		await get_tree().physics_frame
		if i > 3 and player.is_on_floor():
			break
	var plain_distance := plain_start - player.global_position.z
	player.teleport_to(center, center + Vector3(0.0, 0.0, -1.0))
	for i in 30:
		await get_tree().physics_frame
		if player.is_on_floor():
			break
	player.velocity = Vector3.ZERO
	player._dash_cooldown = 0.0
	player._start_dash(Vector3.ZERO)
	player._try_jump()
	var dash_start := player.global_position.z
	for i in 120:
		await get_tree().physics_frame
		if i > 3 and player.is_on_floor():
			break
	var dash_distance := dash_start - player.global_position.z
	_expect("dash-jump lands farther than a plain moving jump",
		dash_distance > plain_distance + 1.0 and dash_distance > 4.0,
		"(plain %.2f m, dash %.2f m)" % [plain_distance, dash_distance])

	# Slide: enter from dash speed, keep momentum for the low-friction window,
	# and jump out back to the standing capsule.
	player.teleport_to(room.global_position + Vector3(6.0, 0.2, 14.0),
		room.global_position + Vector3(6.0, 0.2, 13.0))
	for i in 30:
		await get_tree().physics_frame
		if player.is_on_floor():
			break
	player.velocity = Vector3(0.0, 0.0, -13.0)
	Input.action_press("crouch")
	await _physics_frames(8)
	_expect("crouch above the slide threshold enters a low slide",
		player._sliding and player._current_height() <= 1.01 and player.camera.position.y < 1.0,
		"(sliding %s, height %.2f, eye %.2f)" % [player._sliding, player._current_height(), player.camera.position.y])
	await _physics_frames(4)
	_expect("the slide keeps meaningful momentum after 0.2 s",
		player._horizontal_speed() > 5.5, "(speed %.2f)" % player._horizontal_speed())
	# The slide is a verb with a cost: one boost on entry, then a cooldown, and a
	# minimum life long enough that a crouch tap cannot chatter the stance or
	# machine-gun the loop. The slide deliberately runs at `slide_speed_scale` of
	# the speed it entered with, so the floor is the scaled 13 m/s this test
	# feeds in, not the raw dash speed.
	_expect("entering the slide adds the entry boost",
		player._horizontal_speed() > 13.0 * player.slide_speed_scale
			and player._slide_boost_timer > 0.0,
		"(speed %.2f, cooldown %.2f)" % [player._horizontal_speed(), player._slide_boost_timer])
	var boost_speed := player._horizontal_speed()
	player._start_slide_boost()
	_expect("the slide boost cannot be farmed while it is on cooldown",
		is_equal_approx(boost_speed, player._horizontal_speed()),
		"(before %.2f, after %.2f)" % [boost_speed, player._horizontal_speed()])
	_expect("the slide loop and its dust follow the slide",
		Sfx.slide_active and player._slide_dust != null and player._slide_dust.emitting,
		"(audio %s, dust %s)" % [Sfx.slide_active, player._slide_dust != null])
	# Pitch (and the filter with it) has to rise with speed, not jump on entry.
	for i in 12:
		Sfx.slide_update(6.0)
	var slow_pitch := Sfx.slide_pitch
	var slow_cutoff := Sfx.slide_cutoff
	for i in 12:
		Sfx.slide_update(14.0)
	_expect("the slide loop brightens with speed",
		Sfx.slide_pitch > slow_pitch + 0.01 and Sfx.slide_cutoff > slow_cutoff + 100.0,
		"(pitch %.2f -> %.2f, cutoff %.0f -> %.0f)" % [slow_pitch, Sfx.slide_pitch,
			slow_cutoff, Sfx.slide_cutoff])
	# A crouch tap shorter than the minimum slide must not end it.
	Input.action_release("crouch")
	await _physics_frames(2)
	_expect("a tap shorter than the minimum slide life does not end it",
		player._sliding, "(sliding %s, time %.2f)" % [player._sliding, player._slide_time])
	Input.action_press("crouch")
	await _physics_frames(2)
	var slide_jumped := player._try_jump()
	await _physics_frames(3)
	_expect("jumping out of a slide keeps speed and restores the stand capsule",
		slide_jumped and player.velocity.y > 3.0 and player._horizontal_speed() > 10.0
		and player._current_height() > 1.7,
		"(vy %.2f, speed %.2f, height %.2f)" % [player.velocity.y, player._horizontal_speed(), player._current_height()])
	Input.action_release("crouch")
	await _physics_frames(20)
	_expect("releasing crouch after a slide stands back up",
		not player._sliding and player._current_height() > 1.7,
		"(sliding %s, height %.2f)" % [player._sliding, player._current_height()])
	_expect("standing up stops the slide loop", not Sfx.slide_active,
		"(active %s)" % Sfx.slide_active)
	player._reset_movement_state()

	# Headroom: crouch first, put a low slab overhead, then release crouch. The
	# capsule must stay low until the slab is gone, and stand automatically after.
	player.teleport_to(center, center + Vector3(0.0, 0.0, -1.0))
	await _physics_frames(6)
	Input.action_press("crouch")
	await _physics_frames(2)
	var overhead := StaticBody3D.new()
	overhead.collision_layer = 1
	overhead.collision_mask = 0
	var overhead_shape := CollisionShape3D.new()
	var overhead_box := BoxShape3D.new()
	overhead_box.size = Vector3(1.2, 0.2, 1.2)
	overhead_shape.shape = overhead_box
	overhead.add_child(overhead_shape)
	overhead.position = player.global_position + Vector3(0.0, 1.35, 0.0)
	main.add_child(overhead)
	await _physics_frames(2)
	Input.action_release("crouch")
	await _physics_frames(4)
	_expect("a low ceiling prevents the capsule from standing",
		player._current_height() < 1.21, "(height %.2f)" % player._current_height())
	overhead.queue_free()
	await _physics_frames(4)
	_expect("removing the low ceiling restores the standing capsule",
		player._current_height() > 1.7, "(height %.2f)" % player._current_height())

	# Wall slide stays against the real east wall.
	player.teleport_to(room.global_position + Vector3(room.shell.width - 0.55, 2.0, room.shell.depth * 0.5), east)
	player.velocity = Vector3(3.0, 0.0, 0.0)
	Input.action_press("move_forward")
	await _physics_frames(24)
	_expect("holding into a wall while falling caps the fall speed",
		player._wall_coyote > 0.0 and player._wall_slide_time > 0.2
		and player.velocity.y >= -player.wall_slide_fall - 0.05
		and player.velocity.y <= -player.wall_slide_fall + 0.5 and not player.is_on_floor(),
		"(vy %.2f, t %.2f, pos %s, normal %s, coyote %.2f, floor %s)" % [player.velocity.y, player._wall_slide_time, player.global_position, player._wall_normal, player._wall_coyote, player.is_on_floor()])
	# Leave the wall first: the jump must still fire inside the 0.12 s coyote
	# window, using the last wall normal after contact has ended.
	Input.action_release("move_forward")
	player.velocity = Vector3.ZERO
	player.global_position.x -= 0.45
	await _physics_frames(1)
	_expect("wall coyote lets a jump fire just after leaving the wall",
		player._wall_coyote > 0.0 and not player._wall_touching,
		"(coyote %.2f, touching %s)" % [player._wall_coyote, player._wall_touching])
	# The wall jump is restored on Space. Set the wall state directly so this
	# check is independent of the coyote countdown.
	player._dash_timer = 0.0
	player._dash_from_floor = false
	player._wall_normal = Vector3(-1.0, 0.0, 0.0)
	player._wall_coyote = 0.12
	player._wall_jumps = 0
	var wall_jumped := player._try_jump()
	_expect("Space launches a wall jump away from the wall",
		wall_jumped and player.velocity.x < -1.0 and player.velocity.y > 3.5
		and player._wall_jumps == 1 and player._wall_coyote <= 0.0,
		"(fired %s, v %s, jumps %d, coyote %.2f)" % [wall_jumped, player.velocity,
			player._wall_jumps, player._wall_coyote])
	# One per airtime: the same wall state must not produce a second launch.
	player.velocity = Vector3.ZERO
	player._wall_normal = Vector3(-1.0, 0.0, 0.0)
	player._wall_coyote = 0.12
	_expect("a second wall jump is refused before landing",
		not player._try_jump() and player._wall_jumps == 1,
		"(jumps %d)" % player._wall_jumps)
	player._reset_movement_state()

	# The rigged body carries every downloaded clip and stays out of the
	# first-person camera until the view is switched.
	var body := player.get_node_or_null("Body") as PlayerBody
	var body_anim: AnimationPlayer = null
	if body != null:
		body_anim = body.get_node_or_null("Guard/AnimationPlayer") as AnimationPlayer
	_expect("the player carries the rigged guard body with all sixteen clips",
		body != null and body_anim != null
		and body_anim.get_animation_list().size() >= 16
		and (player.camera.cull_mask & (1 << PlayerBody.BODY_LAYER)) == 0,
		"(body %s, clips %d)" % [str(body != null),
			body_anim.get_animation_list().size() if body_anim != null else 0])
	var idle_gun := player.get_node_or_null("Camera/Weapon/Viewmodel") as Node3D
	player._set_third_person(true)
	await _physics_frames(14)
	_expect("third person reveals the body and hides the first-person gun",
		(player.camera.cull_mask & (1 << PlayerBody.BODY_LAYER)) != 0
		and player._tp_distance > 1.5 and player.camera.position.z > 0.5
		and (idle_gun == null or not idle_gun.visible),
		"(mask %d, z %.2f, gun %s)" % [player.camera.cull_mask,
			player.camera.position.z, idle_gun.visible if idle_gun != null else false])
	player._set_third_person(false)
	await _physics_frames(2)

	# The authored boot is a real AnimationPlayer clip with a method track at the
	# strike frame, not a code tween. The numeric impact tests below call the same
	# method directly so they do not race a 0.14 s animation in headless mode.
	var kick_viewmodel := player.get_node_or_null("Camera/KickViewmodel") as KickViewmodel
	var weapon_viewmodel := player.get_node_or_null("Camera/Weapon/Viewmodel") as Node3D
	var kick_anim: AnimationPlayer = null
	var kick_clip: Animation = null
	if kick_viewmodel != null:
		kick_anim = kick_viewmodel.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if kick_anim != null and kick_anim.has_animation(&"kick"):
		kick_clip = kick_anim.get_animation(&"kick")
	# Play the authored clip once: the method-track name is not enough if its
	# NodePath is wrong. A real playback must emit the impact signal.
	var impact_fired := [false]
	if kick_viewmodel != null:
		kick_viewmodel.impact.connect(func() -> void: impact_fired[0] = true)
		kick_viewmodel.play_kick()
		await get_tree().create_timer(0.2).timeout
		kick_viewmodel.cancel()
	var impact_time := -1.0
	var impact_method := ""
	if kick_clip != null:
		for track in kick_clip.get_track_count():
			if kick_clip.track_get_type(track) == Animation.TYPE_METHOD:
				impact_time = kick_clip.track_get_key_time(track, 0)
				impact_method = String(kick_clip.method_track_get_name(track, 0))
				break
	_expect("kick has an authored AnimationPlayer clip that emits its impact method",
		kick_clip != null and kick_clip.length >= 0.3
		and impact_time >= 0.12 and impact_time <= 0.16
		and impact_method == "_on_animation_impact" and impact_fired[0],
		"(clip %s, length %.2f, impact %.2f, method '%s', fired %s)" % [str(kick_clip != null),
			kick_clip.length if kick_clip != null else 0.0, impact_time, impact_method,
			impact_fired[0]])

	# Ground kick: short backward recoil away from the boot, no lift, a cancelled
	# dash, and a gun-hidden/boot-visible presentation for the strike frame.
	player.teleport_to(center, center + Vector3(0.0, 0.0, -1.0))
	for i in 30:
		await get_tree().physics_frame
		if player.is_on_floor():
			break
	player.velocity = Vector3.ZERO
	player._kick_cooldown = 0.0
	player._melee_cooldown = 0.0
	player._air_kicks = 0
	player._dash_timer = 0.1
	player._dash_from_floor = true
	var f_press := InputEventKey.new()
	f_press.keycode = KEY_F
	f_press.physical_keycode = KEY_F
	f_press.pressed = true
	Input.parse_input_event(f_press)
	await get_tree().process_frame
	await get_tree().physics_frame
	var ground_kicked := player._kicking
	var dash_velocity_z := player.velocity.z
	var boot_visible := kick_viewmodel != null and kick_viewmodel.visible
	var gun_hidden := weapon_viewmodel != null and not weapon_viewmodel.visible
	# The knife must not start on top of the boot. This used to be possible and
	# left the gun drawn over a knife swing when the kick finished.
	var melee_during_kick := player.melee()
	var second_ground := player.kick()
	_expect("kick hides the gun and shows the printed boot", boot_visible and gun_hidden,
		"(boot %s, gun hidden %s)" % [boot_visible, gun_hidden])
	_expect("the knife cannot start during a kick", not melee_during_kick)
	_expect("ground kick starts its cooldown and refuses a second kick",
		player._kick_cooldown > 0.4 and not second_ground,
		"(cooldown %.2f)" % player._kick_cooldown)
	# The kick owns the whole clip, not just the hidden gun. Send a real dash
	# press during the wind-up; if the dash branch wins it overwrites the recoil.
	var dash_press := InputEventKey.new()
	dash_press.keycode = KEY_SHIFT
	dash_press.physical_keycode = KEY_SHIFT
	dash_press.pressed = true
	Input.parse_input_event(dash_press)
	await get_tree().process_frame
	await get_tree().physics_frame
	var dash_during_kick := player._dash_timer > 0.0
	_expect("a dash cannot start while the boot is out",
		not dash_during_kick and player._kicking,
		"(dash %.2f, kicking %s)" % [player._dash_timer, player._kicking])
	var dash_release := InputEventKey.new()
	dash_release.keycode = KEY_SHIFT
	dash_release.physical_keycode = KEY_SHIFT
	dash_release.pressed = false
	Input.parse_input_event(dash_release)
	# A held trigger must not spend ammo through the hidden receiver while the
	# boot animation is playing.
	var magazine_before := player.weapon.magazine
	Input.action_press("fire")
	await get_tree().create_timer(0.12).timeout
	var trigger_during_kick := player.weapon.magazine != magazine_before
	Input.action_release("fire")
	_expect("a held trigger cannot fire while the boot is out",
		not trigger_during_kick and player._kicking,
		"(mag %d -> %d, kicking %s)" % [magazine_before,
			player.weapon.magazine, player._kicking])
	# Let the authored clip reach its 0.14 s method track; do not call
	# _kick_impact() directly here, so the player's signal wiring is exercised.
	await get_tree().create_timer(0.08).timeout
	_expect("ground kick recoils backward, without lift, and cancels the dash",
		ground_kicked and player.velocity.z > dash_velocity_z + 1.0
		and player.velocity.y <= 0.01 and player._dash_timer <= 0.0,
		"(kicked %s, v %s, dash %.2f, before %.2f)" % [ground_kicked,
			player.velocity, player._dash_timer, dash_velocity_z])
	player._cancel_kick()
	var f_release := InputEventKey.new()
	f_release.keycode = KEY_F
	f_release.physical_keycode = KEY_F
	f_release.pressed = false
	Input.parse_input_event(f_release)
	Input.action_release("kick")
	_expect("cancelling a kick restores the gun",
		kick_viewmodel != null and not kick_viewmodel.visible
		and weapon_viewmodel != null and weapon_viewmodel.visible)

	# Natural finish is a different path from cancel: the AnimationPlayer must
	# emit finished, clear _kicking, hide the boot and restore the gun on its own.
	player._kick_cooldown = 0.0
	player._air_kicks = 0
	var finished_kick := player.kick()
	await get_tree().create_timer(0.4).timeout
	_expect("the authored clip finishes naturally and restores the gun",
		finished_kick and not player._kicking
		and kick_viewmodel != null and not kick_viewmodel.visible
		and weapon_viewmodel != null and weapon_viewmodel.visible,
		"(started %s, kicking %s, boot %s, gun %s)" % [finished_kick,
			player._kicking, kick_viewmodel != null and kick_viewmodel.visible,
			weapon_viewmodel != null and weapon_viewmodel.visible])

	# Cover: the sphere query must not damage an enemy through level geometry.
	# The temporary wall sits inside the boot's sphere, with the enemy just past
	# it, so the only thing that can reject the hit is the chest line-of-sight.
	var kick_cover := StaticBody3D.new()
	kick_cover.collision_layer = 1
	kick_cover.collision_mask = 0
	var cover_shape := CollisionShape3D.new()
	var cover_box := BoxShape3D.new()
	cover_box.size = Vector3(2.0, 2.0, 0.12)
	cover_shape.shape = cover_box
	kick_cover.add_child(cover_shape)
	room.add_child(kick_cover)
	kick_cover.global_position = player.global_position + Vector3(0.0, 1.0, -0.45)
	await _physics_frames(2)
	var covered_enemy := Enemy.spawn()
	covered_enemy.configure("thrall", 0, 0)
	covered_enemy.target = null
	room.add_child(covered_enemy)
	covered_enemy.global_position = player.global_position + Vector3(0.0, 0.0, -1.3)
	await _physics_frames(2)
	player._kick_cooldown = 0.0
	player._air_kicks = 0
	var covered_health := covered_enemy.health
	var cover_kicked := player.kick()
	player._kick_impact()
	_expect("level geometry blocks a kick against an enemy behind it",
		cover_kicked and covered_enemy.health == covered_health
		and covered_enemy._shove_timer <= 0.0,
		"(kicked %s, hp %.1f -> %.1f, shove %.2f)" % [cover_kicked,
			covered_health, covered_enemy.health, covered_enemy._shove_timer])
	player._cancel_kick()
	covered_enemy.queue_free()
	kick_cover.queue_free()
	await _physics_frames(2)

	# Air kick: one per airtime, modest backward nudge, no lift. Landing is the
	# only refresh; a pause/controls lock must not grant a second one.
	player.teleport_to(room.global_position + Vector3(6.0, 2.0, 9.0),
		room.global_position + Vector3(6.0, 2.0, 8.0))
	await _physics_frames(3)
	player.velocity = Vector3.ZERO
	player._kick_cooldown = 0.0
	player._air_kicks = 0
	var air_kicked := player.kick()
	var air_forward := player._kick_forward
	player._kick_impact()
	_expect("air kick gives one modest backward nudge and no lift",
		air_kicked and player._air_kicks == 1 and player.velocity.dot(air_forward) < -2.0
		and player.velocity.y <= 0.2,
		"(kicked %s, air %d, v %s)" % [air_kicked, player._air_kicks, player.velocity])
	player._cancel_kick()
	player._kick_cooldown = 0.0
	var second_air := player.kick()
	_expect("a second air kick is refused until landing",
		not second_air and player._air_kicks == 1,
		"(fired %s, air %d)" % [second_air, player._air_kicks])
	player.set_controls_locked(true)
	player.set_controls_locked(false)
	player._kick_cooldown = 0.0
	_expect("a pause or controls lock does not refresh the air kick",
		player._air_kicks == 1 and not player.kick(),
		"(air %d)" % player._air_kicks)
	player.teleport_to(center, center + Vector3(0.0, 0.0, -1.0))
	for i in 30:
		await get_tree().physics_frame
		if player.is_on_floor():
			break
	await _physics_frames(1)
	_expect("landing resets the air kick", player._air_kicks == 0,
		"(air %d, floor %s)" % [player._air_kicks, player.is_on_floor()])

	# Wall kick: the boot takes the old wall-jump impulse curve. Facing the wall
	# gives outward and upward motion, and the move still cancels a dash.
	var wall_spot := room.global_position + Vector3(room.shell.width - 0.55, 2.0, room.shell.depth * 0.5)
	player.teleport_to(wall_spot, wall_spot + Vector3(1.0, 0.0, 0.0))
	await _physics_frames(2)
	player._wall_normal = Vector3(-1.0, 0.0, 0.0)
	player._wall_coyote = 0.12
	player._kick_cooldown = 0.0
	player._air_kicks = 0
	player._wish_dir = Vector3.ZERO
	var wall_kicked := player.kick()
	var wall_mode := player._kick_wall
	player._kick_impact()
	_expect("a wall kick launches away from the wall and upward",
		wall_kicked and wall_mode and player.velocity.x < -1.0
		and player.velocity.y > 3.5 and player._dash_timer <= 0.0
		and player._air_kicks == 1,
		"(kicked %s, wall %s, v %s, air %d)" % [wall_kicked, wall_mode,
			player.velocity, player._air_kicks])
	player._cancel_kick()

	# Into-wall vs away-wall: the same impulse code must trade height for
	# distance. Set the kick state directly so this is independent of height.
	player._kicking = true
	player._kick_wall = true
	player._kick_normal = Vector3(-1.0, 0.0, 0.0)
	player._kick_airborne = true
	player._wish_dir = Vector3(1.0, 0.0, 0.0)
	player.velocity = Vector3.ZERO
	player._apply_self_kick()
	var into_vx := player.velocity.x
	var into_vy := player.velocity.y
	player._wish_dir = Vector3(-1.0, 0.0, 0.0)
	player.velocity = Vector3.ZERO
	player._apply_self_kick()
	var away_vx := player.velocity.x
	var away_vy := player.velocity.y
	_expect("wall kick input trades height for distance",
		into_vy > away_vy and absf(into_vx) < absf(away_vx),
		"(into %.2f/%.2f, away %.2f/%.2f)" % [into_vx, into_vy, away_vx, away_vy])
	player._cancel_kick()

	# Enemy shove: a normal thrall takes damage, enters RECOVER and is pushed at
	# the full strength. The forge boss keeps its 0.8 resistance: small nudge,
	# no stun, wind-up glow intact.
	player.teleport_to(center, center + Vector3(0.0, 0.0, -1.0))
	for i in 30:
		await get_tree().physics_frame
		if player.is_on_floor():
			break
	player._kick_cooldown = 0.0
	player._air_kicks = 0
	var shoved_enemy := Enemy.spawn()
	shoved_enemy.configure("thrall", 0, 0)
	shoved_enemy.target = null
	room.add_child(shoved_enemy)
	shoved_enemy.global_position = player.global_position + Vector3(0.0, 0.0, -1.05)
	await _physics_frames(2)
	var enemy_health_before := shoved_enemy.health
	var enemy_kicked := player.kick()
	player._kick_impact()
	_expect("kick damages and shoves a normal enemy into RECOVER",
		enemy_kicked and shoved_enemy.health < enemy_health_before
		and shoved_enemy._shove_timer > 0.0
		and shoved_enemy._shove_velocity.z < -1.0
		and shoved_enemy._state == Enemy.State.RECOVER
		and not shoved_enemy._windup_glow,
		"(kicked %s, hp %.1f -> %.1f, timer %.2f, v %s, state %d)" % [enemy_kicked,
			enemy_health_before, shoved_enemy.health, shoved_enemy._shove_timer,
			shoved_enemy._shove_velocity, shoved_enemy._state])
	player._cancel_kick()
	# Let the shove run on the enemy's own physics: the point is displacement
	# and recovery expiry, not the state values read on the impact frame.
	var shove_start_z := shoved_enemy.global_position.z
	shoved_enemy.target = player
	# The shove owns 0.22 s, then the RECOVER timer is a separate 0.3 s.
	# Wait past both before asserting that RECOVER has actually expired.
	await _physics_frames(40)
	_expect("a normal shove displaces the enemy and leaves RECOVER",
		shoved_enemy._shove_timer <= 0.0
		and shoved_enemy.global_position.z < shove_start_z - 0.5
		and shoved_enemy._state != Enemy.State.RECOVER,
		"(timer %.2f, z %.2f -> %.2f, state %d)" % [shoved_enemy._shove_timer,
			shove_start_z, shoved_enemy.global_position.z, shoved_enemy._state])
	shoved_enemy.queue_free()
	await _physics_frames(2)
	# The boss test must go through the player's real kick query, not a direct
	# apply_shove() call: that is what proves target selection and damage.
	player._kick_cooldown = 0.0
	player._air_kicks = 0
	var boss := Enemy.spawn()
	boss.configure("boss_forge", 4, 2)
	boss.target = player
	room.add_child(boss)
	boss.global_position = player.global_position + Vector3(0.0, 0.0, -1.05)
	await _physics_frames(2)
	boss._state = Enemy.State.WINDUP
	boss._timer = 0.5
	boss._windup_glow = true
	var boss_timer_before := boss._timer
	var boss_health_before := boss.health
	var boss_start := boss.global_position
	var boss_kicked := player.kick()
	player._kick_impact()
	await _physics_frames(4)
	_expect("the forge boss resists the player's boot: small nudge, no stun",
		boss_kicked and boss.health < boss_health_before
		and boss.global_position.distance_to(boss_start) > 0.01
		and boss.stagger_resistance >= 0.79 and boss._shove_timer > 0.0
		# The full boot shove is 10.5 m/s; 0.8 resistance must land it near a
		# fifth of that, and the boss must not be stunned by it.
		and boss._shove_velocity.z < -0.5 and boss._shove_velocity.z > -2.6
		and boss._state == Enemy.State.WINDUP and boss._windup_glow
		and boss._timer < boss_timer_before - 0.02,
		"(kicked %s, hp %.1f -> %.1f, moved %.2f, resist %.2f, timer %.2f, v %s, state %d, glow %s, brain %.2f -> %.2f)" % [
			boss_kicked, boss_health_before, boss.health,
			boss.global_position.distance_to(boss_start), boss.stagger_resistance,
			boss._shove_timer, boss._shove_velocity, boss._state, boss._windup_glow,
			boss_timer_before, boss._timer])
	player._cancel_kick()
	boss.queue_free()
	Input.action_release("move_forward")
	Input.action_release("jump")
	player._reset_movement_state()

	# Seal: the ceiling and the door header are physical, not visual only.
	var ceiling_from := room.global_position + Vector3(room.shell.width * 0.5, 2.5, room.shell.depth * 0.5)
	# The ray reaches the ceiling wherever the kit puts it: the wall height is a
	# tuning value, so the test derives its target instead of pinning 4 m.
	var ceiling_query := PhysicsRayQueryParameters3D.create(ceiling_from,
		ceiling_from + Vector3(0.0, room.shell.wall_height - 2.5 + 0.5, 0.0), 1)
	ceiling_query.collide_with_areas = false
	var ceiling_hit := get_viewport().world_3d.direct_space_state.intersect_ray(ceiling_query)
	_expect("the room ceiling has a collision slab", not ceiling_hit.is_empty()
		and ceiling_hit["position"].y > room.shell.wall_height - 0.6,
		"(hit %s)" % str(ceiling_hit.get("position", "none")))
	var header_from := room.global_position + Vector3(room.shell.door_center_x(), 2.5, 0.8)
	var header_query := PhysicsRayQueryParameters3D.create(header_from, header_from + Vector3(0.0, 0.0, -2.0), 1)
	header_query.collide_with_areas = false
	var header_hit := get_viewport().world_3d.direct_space_state.intersect_ray(header_query)
	_expect("the doorway is sealed above its 1.96 m opening", not header_hit.is_empty(),
		"(hit %s)" % str(header_hit.get("position", "none")))

	# Physical seal: every attempt uses the real controller through Input
	# actions, and every assertion checks the room volume after a full fall.
	await _check_locked_room_escape(room, player)

	# The lock path is the bench/shop path: it must clear dash momentum, not
	# leave the player skating behind the overlay.
	player.teleport_to(center, center + Vector3(0.0, 0.0, -1.0))
	await _physics_frames(6)
	player.velocity = Vector3(13.0, 0.0, 13.0)
	player.set_controls_locked(true)
	_expect("locking controls clears dash momentum",
		player._horizontal_speed() < 0.01 and player._dash_timer <= 0.0,
		"(speed %.2f)" % player._horizontal_speed())
	player.set_controls_locked(false)
	player.velocity = Vector3.ZERO

	main.player.global_position = original_position
	main.player.rotation = original_rotation
	main.player.velocity = Vector3.ZERO
	main.player._reset_movement_state()
	Input.action_release("crouch")
	Input.action_release("move_forward")
	room.queue_free()
	await _physics_frames(3)


## Real-input escape attempts against the production locked room. Setup only
## teleports the player and presses actions; no controller wall state is written
## and no mesh/collider is added, so every result comes from the shipped
## controller and the room's own collision shell.
var _seal_escape_seen := false
var _seal_header_contact := false
var _seal_ceiling_contact := false
var _seal_wall_contact := false


func _check_locked_room_escape(room: Room, player: Player) -> void:
	print("\n-- locked room seal --")
	var door_x := room.shell.door_center_x()
	var depth := room.shell.depth
	var width := room.shell.width
	var middle_z := depth * 0.5
	_expect("locked room keeps its production gate",
		not room.cleared_flag and not room.shell.door_blocks.is_empty(),
		"(locked %s, gates %d)" % [room.cleared_flag, room.shell.door_blocks.size()])

	# 1. Running jump at the doorway. The jump's capsule top is above the gate
	# and must hit the 1.96 m header instead of crossing the door plane.
	await _seal_floor_start(room, player, Vector3(door_x, 0.2, 0.9))
	Input.action_press("move_forward")
	await _seal_wait(room, player, 10)
	var run_jumped := await _seal_jump(room, player)
	await _seal_wait_landing(room, player)
	Input.action_release("move_forward")
	_seal_expect("locked door: a run-jump cannot cross the header", room, player, run_jumped,
		"a running jump", true, "header")

	# 2. Header-height dash approach. Start airborne above the gate with the
	# capsule straddling the header band and dash straight at the opening.
	await _seal_wait_dash(room, player)
	await _seal_air_start(room, player, Vector3(door_x, 2.0, 1.2))
	Input.action_press("move_forward")
	var header_dashed := await _seal_dash(room, player)
	await _seal_wait(room, player, 24)
	await _seal_wait_landing(room, player)
	Input.action_release("move_forward")
	Input.action_release("dash")
	_seal_expect("locked door: a header-height dash stays inside", room, player, header_dashed,
		"a header-height dash", true, "header")

	# 3. Dash-jump at the doorway.
	await _seal_floor_start(room, player, Vector3(door_x, 0.2, 3.0))
	await _seal_wait_dash(room, player)
	Input.action_press("dash")
	var dash_jumped := await _seal_jump(room, player)
	await _seal_wait_landing(room, player)
	Input.action_release("dash")
	_seal_expect("locked door: a dash-jump cannot cross the header", room, player, dash_jumped,
		"a dash-jump", true, "header")

	# 4. Slide-jump at the doorway. Dash into a crouch first so this is the real
	# slide-jump path, then jump while the low capsule is moving at speed.
	await _seal_floor_start(room, player, Vector3(door_x, 0.2, 3.0))
	await _seal_wait_dash(room, player)
	Input.action_press("crouch")
	Input.action_press("dash")
	await _seal_wait(room, player, 4)
	var was_sliding: bool = player._sliding
	var slide_jumped := await _seal_jump(room, player)
	await _seal_wait_landing(room, player)
	Input.action_release("crouch")
	Input.action_release("dash")
	_seal_expect("locked door: a slide-jump cannot cross the header", room, player, slide_jumped and was_sliding,
		"a slide-jump", true, "header")

	# 5. Wall kick on the door header itself. The header is a real vertical face
	# above the gate, so this is a genuine wall-contact try at the opening. The
	# kick has to launch (a wall kick, not a whiffed air kick), but it is aimed
	# into the room, so the door check is not "reached the plane".
	await _seal_air_start(room, player, Vector3(door_x, 1.8, 0.75))
	Input.action_press("move_forward")
	await _seal_wait(room, player, 6)
	var header_kicked := await _seal_kick(room, player)
	await _seal_wait_landing(room, player)
	Input.action_release("move_forward")
	_seal_expect("locked doorway: a wall kick at the header cannot cross", room, player, header_kicked,
		"a header wall kick", false, "header")

	# 6. Wall kick at the east wall with the ceiling directly overhead.
	await _seal_air_start(room, player, Vector3(width - 0.55, 2.0, middle_z), true)
	Input.action_press("move_forward")
	await _seal_wait(room, player, 8)
	var wall_kicked := await _seal_kick(room, player)
	await _seal_wait_landing(room, player)
	Input.action_release("move_forward")
	# The barrier here is the wall, not the ceiling: the room grew taller than a
	# single wall kick, so asserting ceiling contact would pin the test to the old
	# 4 m kit instead of to the rule it is checking.
	_seal_expect("locked wall: a wall kick cannot carry over the %d m wall" % int(room.shell.wall_height),
		room, player, wall_kicked, "a wall kick", false, "wall")

	# 7. Dash-jump into the east wall from a running start. The dashed capsule
	# still has to stop at the wall face.
	await _seal_floor_start(room, player, Vector3(width - 3.0, 0.2, middle_z), true)
	await _seal_wait_dash(room, player)
	Input.action_press("move_forward")
	await _seal_wait(room, player, 8)
	Input.action_press("dash")
	var wall_dash_jumped := await _seal_jump(room, player)
	await _seal_wait_landing(room, player)
	Input.action_release("move_forward")
	Input.action_release("dash")
	_seal_expect("locked wall: a dash-jump cannot pass the wall face", room, player, wall_dash_jumped,
		"a wall dash-jump", false, "wall")
	Input.action_release("jump")


## Floor setup for an escape attempt. Actions are cleared, then the player is
## teleported and allowed to settle on the real floor.
func _seal_floor_start(room: Room, player: Player, local: Vector3, east := false) -> void:
	_seal_release_actions()
	_seal_escape_seen = false
	_seal_header_contact = false
	_seal_ceiling_contact = false
	_seal_wall_contact = false
	var target := room.global_position + local + (Vector3(1.0, 0.0, 0.0) if east else Vector3(0.0, 0.0, -1.0))
	player.teleport_to(room.global_position + local, target)
	for i in 30:
		await get_tree().physics_frame
		_seal_sample(room, player)
		if player.is_on_floor():
			break
	await _seal_wait(room, player, 1)


## Airborne setup for a header/wall try. The player is placed inside the room;
## gravity and collision do the rest.
func _seal_air_start(room: Room, player: Player, local: Vector3, east := false) -> void:
	_seal_release_actions()
	_seal_escape_seen = false
	_seal_header_contact = false
	_seal_ceiling_contact = false
	_seal_wall_contact = false
	var target := room.global_position + local + (Vector3(1.0, 0.0, 0.0) if east else Vector3(0.0, 0.0, -1.0))
	player.teleport_to(room.global_position + local, target)
	await _seal_wait(room, player, 2)


## Press jump and wait for the real controller to turn it into upward motion.
## This is intentionally not a direct controller call.
func _seal_jump(room: Room, player: Player) -> bool:
	var before := player.velocity.y
	Input.action_press("jump")
	var launched := false
	for i in 20:
		await get_tree().physics_frame
		_seal_sample(room, player)
		if player.velocity.y > maxf(before + 1.0, 0.5):
			launched = true
			break
	Input.action_release("jump")
	return launched


## Press kick and wait for the wall-kick impulse. It must be a wall kick, not a
## whiffed air kick: an air kick deliberately gives no lift, so the vertical
## velocity check alone would be a weaker proof.
func _seal_kick(room: Room, player: Player) -> bool:
	var before := player.velocity.y
	var press := InputEventKey.new()
	press.keycode = KEY_F
	press.physical_keycode = KEY_F
	press.pressed = true
	Input.parse_input_event(press)
	await get_tree().process_frame
	await get_tree().physics_frame
	var wall_mode := player._kick_wall
	var launched := false
	for i in 20:
		await get_tree().physics_frame
		_seal_sample(room, player)
		if player.velocity.y > maxf(before + 1.0, 0.5):
			launched = true
			break
	var release := InputEventKey.new()
	release.keycode = KEY_F
	release.physical_keycode = KEY_F
	release.pressed = false
	Input.parse_input_event(release)
	Input.action_release("kick")
	return launched and wall_mode


func _seal_wait_dash(room: Room, player: Player) -> void:
	for i in 120:
		if player.dash_ready() >= 0.99:
			return
		await get_tree().physics_frame
		_seal_sample(room, player)


func _seal_dash(room: Room, player: Player) -> bool:
	Input.action_press("dash")
	for i in 20:
		await get_tree().physics_frame
		_seal_sample(room, player)
		if player._horizontal_speed() > 6.0:
			return true
	return false


func _seal_wait(room: Room, player: Player, count: int) -> void:
	for i in count:
		await get_tree().physics_frame
		_seal_sample(room, player)


## Wait out an apex and a full fall. A gate top is a valid landing, so stop at
## the first floor contact and give the controller a few settle frames.
func _seal_wait_landing(room: Room, player: Player) -> void:
	for i in 150:
		await get_tree().physics_frame
		_seal_sample(room, player)
		if i > 3 and player.is_on_floor():
			break
	await _seal_wait(room, player, 4)


func _seal_release_actions() -> void:
	for action in ["jump", "dash", "crouch", "kick", "move_forward", "move_back", "move_left", "move_right"]:
		Input.action_release(action)


## The room volume is measured in room-local metres, including the capsule
## radius and the floor. A capsule that overlaps a wall face, falls through the
## floor, or whose top is above wall_height has crossed the seal. The small
## tolerance is the physics contact skin.
func _seal_inside(room: Room, player: Player) -> bool:
	var local := player.global_position - room.global_position
	var radius := _seal_radius(player)
	var top := local.y + player.stand_height
	return local.y >= -0.02 \
		and local.z - radius >= -0.01 and local.z + radius <= room.shell.depth + 0.01 \
		and local.x - radius >= -0.01 and local.x + radius <= room.shell.width + 0.01 \
		and top <= room.shell.wall_height + 0.01


func _seal_radius(player: Player) -> float:
	var node := player.get_node_or_null("Collision") as CollisionShape3D
	var capsule := node.shape as CapsuleShape3D if node != null else null
	return capsule.radius if capsule != null else 0.35


func _seal_sample(room: Room, player: Player) -> void:
	if not _seal_inside(room, player):
		_seal_escape_seen = true
	for i in player.get_slide_collision_count():
		var collision := player.get_slide_collision(i)
		var point := collision.get_position() - room.global_position
		var normal := collision.get_normal()

		# A north-facing contact above the gate top is the door header. This
		# records the actual barrier hit, not just a nearby final position.
		if point.y >= room.shell.DOOR_GAP_HEIGHT - 0.01 and point.z > 0.16 and normal.z > 0.5:
			_seal_header_contact = true
		if normal.y < -0.5 and point.y > room.shell.wall_height - 0.3:
			_seal_ceiling_contact = true
		if absf(normal.x) > 0.5 and (point.x < 0.3 or point.x > room.shell.width - 0.3):
			_seal_wall_contact = true


func _seal_expect(label: String, room: Room, player: Player, launched: bool, attempt: String, door_attempt := false, barrier := "") -> void:
	var local := player.global_position - room.global_position
	var top := local.y + player.stand_height
	var reached_door := not door_attempt or local.z < 0.9
	var contacted := true
	match barrier:
		"header": contacted = _seal_header_contact
		"ceiling": contacted = _seal_ceiling_contact
		"wall": contacted = _seal_wall_contact
	_expect(label, launched and not _seal_escape_seen and reached_door and contacted
		and _seal_inside(room, player),
		"(%s launched %s, escaped %s, reached %s, contact %s/%s/%s, pos %s, top %.2f)" % [
			attempt, launched, _seal_escape_seen, reached_door,
			_seal_header_contact, _seal_ceiling_contact, _seal_wall_contact, local, top])


## Regression guard for the renderer contract: SDFGI must never inherit
## Godot's dynamic defaults after a generated room is built.
func _check_render_contracts() -> void:
	print("\n-- render contracts --")
	var room: Room = main.dungeon.current_room
	if room == null:
		_expect("render contract room exists", false)
		return
	var bad_lights: Array[String] = []
	var fixture_lights := 0
	for node in room.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		fixture_lights += 1
		if light.light_bake_mode != Light3D.BAKE_STATIC:
			bad_lights.append(String(light.name))
	_expect("room fixtures use static light baking",
		fixture_lights >= 4 and bad_lights.is_empty(),
		"(%d lights, dynamic: %s)" % [fixture_lights, ", ".join(bad_lights)])
	var bad_meshes := 0
	for node in main.player.weapon._viewmodel.find_children("*", "MeshInstance3D", true, false):
		if (node as MeshInstance3D).gi_mode != GeometryInstance3D.GI_MODE_DISABLED:
			bad_meshes += 1
	_expect("held gun and arms receive GI without injecting it", bad_meshes == 0,
		"(%d static meshes)" % bad_meshes)
	_expect("viewmodel fill and flash are transient",
		main.player.weapon._fill.light_bake_mode == Light3D.BAKE_DISABLED
		and main.player.weapon._flash.light_bake_mode == Light3D.BAKE_DISABLED
		and is_zero_approx(main.player.weapon._fill.light_volumetric_fog_energy)
		and is_zero_approx(main.player.weapon._flash.light_volumetric_fog_energy))
	_expect("positional shadows use the 16-bit atlas",
		get_viewport().positional_shadow_atlas_16_bits)
	var env := load(DisplaySettings.ENV_PATH) as Environment
	DisplaySettings.apply_room_scale(Vector2(room.shell.width, room.shell.depth))
	_expect("the booted renderer reserves the 58 m large-arena SDFGI range",
		env != null and is_equal_approx(env.sdfgi_max_distance, 58.0),
		"(%.1f m)" % (env.sdfgi_max_distance if env != null else 0.0))
	DisplaySettings.apply_room_scale(Vector2(40.0, 30.0))
	_expect("40x30 arena grows SDFGI and fog coverage",
		env != null and env.sdfgi_max_distance >= 58.0
		and env.volumetric_fog_length >= 58.0)
	DisplaySettings.apply_room_scale(Vector2(room.shell.width, room.shell.depth))


func _check_combat() -> void:
	print("\n-- combat --")
	# The save may have kept a .45 or 10mm selection from an earlier session;
	# these checks are about the starter 9mm stat path, so load that round.
	GameState.selected_ammo = &"9mm"
	main.player.weapon.equip(main.player.weapon.build, GameState.catalog)
	var weapon: Weapon = main.player.weapon
	var before := weapon.magazine
	var muzzle: Marker3D = weapon._muzzle
	var muzzle_world := muzzle.global_position if muzzle != null else Vector3.ZERO
	var camera_world: Vector3 = main.player.camera.global_position
	var fired := weapon.try_fire()
	_expect("trigger fires", fired)
	var first_shot: Projectile = null
	for child in _room_projectiles(main.dungeon.current_room):
		if child is Projectile and child.from_player and child.visible:
			first_shot = child
			break
	_expect("shot is born at the authored muzzle",
		first_shot != null and first_shot.global_position.distance_to(muzzle_world) < 0.05,
		"(shot=%s)" % str(first_shot != null))
	_expect("shot is not born at the camera",
		first_shot != null and first_shot.global_position.distance_to(camera_world) > 0.25)
	var flash_world: Vector3 = weapon._muzzle_flash.global_position if weapon._muzzle_flash != null else Vector3.ZERO
	_expect("muzzle flash sits on the barrel",
		weapon._muzzle_flash != null and flash_world.distance_to(muzzle_world) < 0.03,
		"(flash %.3f m from muzzle)" % flash_world.distance_to(muzzle_world))
	var firearm := weapon._parts.get_child(0) as Node3D
	var tip_z := 0.0
	if firearm != null:
		tip_z = GunAssembler.visual_bounds(firearm, Transform3D.IDENTITY).position.z
	_expect("muzzle marker is at the rendered barrel tip",
		firearm != null and absf(weapon._muzzle.position.z - tip_z) < 0.003,
		"(marker %.3f, tip %.3f)" % [weapon._muzzle.position.z, tip_z])
	# The viewmodel is the printed grid, not a whole-gun mesh chosen by stats.
	var placement_nodes := GunAssembler.placement_nodes(firearm) if firearm != null else []
	_expect("viewmodel assembles one part per placement",
		firearm != null and placement_nodes.size() == weapon.build.placements.size(),
		"(%d nodes, %d placements)" % [placement_nodes.size(), weapon.build.placements.size()])
	var assembled_box := GunAssembler.visual_bounds(firearm) if firearm != null else AABB()
	var grip_anchor: Vector3 = firearm.get_meta(&"grip", Vector3.INF) if firearm != null else Vector3.INF
	var foregrip_anchor: Vector3 = firearm.get_meta(&"foregrip", Vector3.INF) if firearm != null else Vector3.INF
	_expect("grip anchor is finite and on the assembly",
		grip_anchor.is_finite() and assembled_box.grow(0.003).has_point(grip_anchor),
		str(grip_anchor))
	_expect("foregrip anchor is finite and on the assembly",
		foregrip_anchor.is_finite() and assembled_box.grow(0.003).has_point(foregrip_anchor),
		str(foregrip_anchor))
	# Inspect the shot at birth. A 70 m/s projectile can reach a nearby wall and
	# free itself inside the first physics tick; waiting a frame before reading
	# its tracer makes the test depend on where the player happens to be facing.
	var projectiles: int = 0
	for child in _room_projectiles(main.dungeon.current_room):
		if child is Projectile and child.visible:
			projectiles += 1
	_expect("a projectile exists", projectiles > 0, "(%d)" % projectiles)
	# The capsule tracer was replaced by the pack's rifle bullet GLB, so read the
	# first mesh under Tracer instead of assuming a CapsuleMesh on the root.
	var tracer_mesh: MeshInstance3D = null
	if first_shot != null:
		for node in first_shot.get_node("Tracer").find_children("*", "MeshInstance3D", true, false):
			if (node as MeshInstance3D).mesh != null:
				tracer_mesh = node as MeshInstance3D
				break
	var tracer_size := (tracer_mesh.get_aabb().size * tracer_mesh.global_transform.basis.get_scale()
		if tracer_mesh != null else Vector3.ZERO)
	_expect("tracer is a small bullet model",
		tracer_mesh != null and tracer_size.length() > 0.005 and tracer_size.length() <= 0.16,
		"(size %s)" % str(tracer_size))
	var shot_clear := false
	if first_shot != null:
		var query := PhysicsRayQueryParameters3D.create(muzzle_world,
			muzzle_world + first_shot.velocity.normalized() * 0.15, 1 | 4)
		query.exclude = [(main.player as CollisionObject3D).get_rid()]
		shot_clear = main.player.get_world_3d().direct_space_state.intersect_ray(query).is_empty()
	_expect("shot starts clear of world geometry", shot_clear)
	await get_tree().process_frame
	_expect("magazine decreased", weapon.magazine == before - 1,
		"(%d -> %d)" % [before, weapon.magazine])
	var enemy_probe := load("res://scenes/entities/projectile.tscn").instantiate() as Projectile
	main.dungeon.current_room.add_child(enemy_probe)
	enemy_probe.set_physics_process(false)
	enemy_probe.setup(Vector3.FORWARD, 10.0, 9.0, false)
	await get_tree().process_frame
	var enemy_tracer := enemy_probe.get_node("Tracer") as Node3D
	var enemy_glow := enemy_probe.get_node("Glow") as OmniLight3D
	_expect("enemy tracer stays readable at range",
		enemy_tracer.scale.x >= 3.0 and enemy_tracer.scale.y >= 1.5
			and enemy_glow.omni_range >= 2.0,
		"(scale %s, glow %.1f)" % [str(enemy_tracer.scale), enemy_glow.omni_range])
	var tracer_static := 0
	for node in enemy_probe.get_node("Tracer").find_children("*", "MeshInstance3D", true, false):
		if (node as MeshInstance3D).gi_mode != GeometryInstance3D.GI_MODE_DISABLED:
			tracer_static += 1
	_expect("projectile tracer receives GI without injecting it", tracer_static == 0,
		"(%d static tracer meshes)" % tracer_static)
	_expect("projectile glow is transient and not a fog source",
		enemy_glow.light_bake_mode == Light3D.BAKE_DISABLED
		and is_zero_approx(enemy_glow.light_volumetric_fog_energy))
	enemy_probe.queue_free()

	# Kill an enemy through the real damage path.
	var enemy := Enemy.spawn()
	enemy.configure("thrall", 1, 0)
	enemy.target = main.player
	main.dungeon.current_room.add_child(enemy)
	enemy.global_position = main.player.global_position + Vector3(3, 0, 0)
	main.dungeon.current_room.register_enemy(enemy)
	await get_tree().physics_frame
	var static_rig_meshes := 0
	for node in enemy.find_children("*", "MeshInstance3D", true, false):
		if (node as MeshInstance3D).gi_mode != GeometryInstance3D.GI_MODE_DISABLED:
			static_rig_meshes += 1
	_expect("enemy rig receives GI without injecting it", static_rig_meshes == 0,
		"(%d static rig meshes)" % static_rig_meshes)
	var died := [false]
	enemy.died.connect(func(_e: Node3D, _p: Vector3) -> void: died[0] = true)

	# I-12 is off by default; turn it on and drive one real projectile impact.
	GameState.settings["damage_numbers"] = true
	var probe := load("res://scenes/entities/projectile.tscn").instantiate() as Projectile
	main.dungeon.current_room.add_child(probe)
	probe.global_position = enemy.global_position
	probe.damage = 1.0
	probe._impact({"collider": enemy, "position": enemy.global_position})
	await get_tree().process_frame
	_expect("damage numbers can be enabled", get_tree().get_nodes_in_group(&"damage_number").size() > 0)
	GameState.settings["damage_numbers"] = false

	# A player who already owns every part has nothing new left to drop, so the
	# guarantee is checked against a known-empty blueprint set.
	var owned := GameState.blueprints.duplicate()
	GameState.blueprints.clear()
	enemy.take_damage(9999.0, enemy.global_position, Vector3.FORWARD)
	await get_tree().process_frame
	_expect("enemy dies from damage", died[0])
	var gibs: int = get_tree().get_nodes_in_group(&"gib").size()
	_expect("death spawned gibs", gibs > 0, "(%d gibs)" % gibs)
	_expect("kills counted", GameState.kills > 0)
	var part_drop := false
	for child in main.dungeon.current_room.get_children():
		if child is Pickup and child.kind == Pickup.Kind.PART:
			part_drop = true
	_expect("first corpse guarantees a new part", part_drop)
	GameState.blueprints.assign(owned)

	# J-09/J-13: press the real fire action and inspect the projectile the weapon
	# spawned. Then drive the same projectile impact path against armour.
	weapon._cooldown = 0.0
	Input.action_press("fire")
	await get_tree().process_frame
	await get_tree().physics_frame
	Input.action_release("fire")
	var player_shot: Projectile = null
	for child in _room_projectiles(main.dungeon.current_room):
		if child is Projectile and child.from_player and child.visible:
			player_shot = child
			break
	_expect("J-09 player shot carries barrel falloff",
		player_shot != null and player_shot.falloff_end > player_shot.falloff_start,
		"(shot=%s)" % str(player_shot != null))
	_expect("J-13 player shot carries barrel penetration",
		player_shot != null and player_shot.penetration > 0.0)
	if player_shot != null:
		var near_damage: float = player_shot.damage_at_distance(player_shot.falloff_start)
		var far_damage: float = player_shot.damage_at_distance(player_shot.falloff_end)
		_expect("range falloff lowers damage at distance", far_damage < near_damage,
			"(%.1f -> %.1f)" % [near_damage, far_damage])
		player_shot.queue_free()

	# J-13/J-11: equip a .45 barrel through the same Weapon.equip path the bench
	# print uses, then fire through the real input action at a stationary armoured
	# thrall. The projectile's collision/impact path applies both the armour
	# subtraction and the barrel's burn/stagger package.
	var build_before: BuildDef = GameState.build
	var status_build: BuildDef = GameState.build.duplicate(true)
	for i in status_build.placements.size():
		if status_build.part_id_at(i) == &"barrel_9mm_short":
			status_build.placements[i]["part"] = &"barrel_45"
		elif status_build.part_id_at(i) == &"feed_9mm_mag":
			status_build.placements[i]["part"] = &"feed_45"
	weapon.equip(status_build, GameState.catalog)
	_expect("J-11 equip exposes burn in the live weapon",
		float(weapon.stats.get("burn_dps", 0.0)) > 0.0,
		"(burn %.1f)" % float(weapon.stats.get("burn_dps", 0.0)))
	# Prior combat checks may still have tracers in flight; clear them so the
	# armour assertion measures exactly one shot.
	_clear_room_projectiles(main.dungeon.current_room)
	await get_tree().physics_frame
	await get_tree().process_frame

	var armored := Enemy.spawn()
	armored.configure("thrall", 1, 0)
	armored.armor = 10.0
	armored.health = 100.0
	armored.max_health = 100.0
	# Keep the exact armour assertion free of an early DoT tick; turn the normal
	# tick back on for the burn check below.
	armored.burn_tick_seconds = 100.0
	armored.target = main.player
	main.dungeon.current_room.add_child(armored)
	var shot_forward: Vector3 = -weapon.global_transform.basis.z
	armored.global_position = main.player.global_position + shot_forward * 3.5 + Vector3(0, 0.7, 0)
	# Let the real status tick/label update run; null the target so it does not
	# chase the player while the shot lands.
	armored.target = null
	await get_tree().physics_frame
	# Aim down at the target like a player would: the new muzzle convergence
	# uses the camera crosshair ray, so a level shot is not a valid test.
	_look_at_point(armored.global_position + Vector3(0, 0.7, 0))
	await get_tree().physics_frame
	weapon._cooldown = 0.0
	weapon.magazine = maxi(weapon.magazine, 4)
	Input.action_press("fire")
	await get_tree().physics_frame
	Input.action_release("fire")
	await get_tree().process_frame
	await get_tree().create_timer(0.25).timeout
	var expected_hit: float = maxf(float(weapon.stats["damage"]) * 0.1,
		float(weapon.stats["damage"]) - maxf(0.0, armored.armor - float(weapon.stats.get("penetration", 0.0))))
	_expect("J-13 real shot applies armour and penetration",
		is_equal_approx(armored.health, 100.0 - expected_hit),
		"(health %.1f, expected %.1f)" % [armored.health, 100.0 - expected_hit])
	_expect("J-11 real shot applies burn", armored.burn_timer > 0.0 and armored.burn_dps > 0.0)
	_expect("J-11 real shot interrupts with stagger", armored.stagger_timer > 0.0)
	_expect("J-11 status is readable above the enemy",
		armored._status_label != null and armored._status_label.visible)
	armored.burn_tick_seconds = 0.5
	var burn_before: float = armored.health
	await get_tree().create_timer(armored.burn_tick_seconds + 0.05).timeout
	_expect("J-11 burn ticks damage", armored.health < burn_before,
		"(%.1f -> %.1f)" % [burn_before, armored.health])
	armored.queue_free()
	main.player._pitch = 0.0
	await get_tree().physics_frame
	weapon.equip(build_before, GameState.catalog)
	await _check_crosshair_convergence()

	# The combat tuning target: one tier past the authored ascension ladder (the
	# first endless tier) should need eight starter hits for a thrall and six for
	# a wasp. Keep the check in memory only; the save guard owns the on-disk meta.
	var saved_ascension := GameState.ascension_level
	var target_level := GameState.ascension_tuning.modifiers.size() + 1
	GameState.ascension_level = target_level
	var shot_damage := float(weapon.stats["damage"])
	var rat := Enemy.spawn()
	rat.configure("thrall", 0, 0)
	var wasp := Enemy.spawn()
	wasp.configure("archer", 0, 0)
	_expect("high-ascension thrall takes eight starter hits",
		ceili(rat.max_health / shot_damage) == 8,
		"(level %d: %.1f hp / %.1f dmg = %d)" % [target_level, rat.max_health, shot_damage,
			ceili(rat.max_health / shot_damage)])
	_expect("high-ascension wasp takes six starter hits",
		ceili(wasp.max_health / shot_damage) == 6,
		"(level %d: %.1f hp / %.1f dmg = %d)" % [target_level, wasp.max_health, shot_damage,
			ceili(wasp.max_health / shot_damage)])
	rat.free()
	wasp.free()
	GameState.ascension_level = saved_ascension

	var health: float = main.player.health
	main.player.take_damage(10.0, Vector3.ZERO, Vector3.FORWARD)
	_expect("player takes damage", main.player.health == health - 10.0,
		"(%.1f -> %.1f)" % [health, main.player.health])
	main.player.heal(10.0)
	_expect("player heals", main.player.health == health)


## Pack sidearms, end to end: a grenade picked up from loot, thrown and
## detonating through the enemy damage path, and the knife at zero ammo. Both
## must show the pack mesh in the viewmodel, not a blockout.
## The one-shot FX pools must be prewarmed, bounded and recycled. A hit is a
## restart of an existing node, never a fresh particle allocation.
func _check_fx_pool() -> void:
	print("\n-- pooled FX --")
	ImpactFx.prewarm()
	Gore.prewarm_fx()
	var room: Room = main.dungeon.current_room
	var origin: Vector3 = main.player.global_position + Vector3(0, 1.0, -2.0)

	var spark_before := FxPool.stats(FxPool.KIND_SPARK)
	for i in 96:
		ImpactFx.spark(room, origin, Vector3.UP)
	var spark_after := FxPool.stats(FxPool.KIND_SPARK)
	_expect("spark pool prewarms to its bound",
		int(spark_before["created"]) == ImpactFx.SPARK_CAPACITY
		and int(spark_before["capacity"]) == ImpactFx.SPARK_CAPACITY)
	_expect("steady-state sparks allocate no new particle nodes",
		int(spark_after["created"]) == int(spark_before["created"]),
		"(%d -> %d)" % [spark_before["created"], spark_after["created"]])
	_expect("spark pool stays bounded and recycles",
		int(spark_after["active"]) <= ImpactFx.SPARK_CAPACITY
		and int(spark_after["recycled"]) > 0)
	var spark_node := FxPool.last(FxPool.KIND_SPARK) as CPUParticles3D
	_expect("pooled spark is excluded from SDFGI",
		spark_node != null and spark_node.gi_mode == GeometryInstance3D.GI_MODE_DISABLED)

	var blast_before := FxPool.stats(FxPool.KIND_BLAST)
	for i in 24:
		ImpactFx.blast(room, origin, 3.0)
	var blast_after := FxPool.stats(FxPool.KIND_BLAST)
	_expect("blast pool prewarms to its bound",
		int(blast_before["created"]) == ImpactFx.BLAST_CAPACITY)
	_expect("steady-state blasts allocate no new particle nodes",
		int(blast_after["created"]) == int(blast_before["created"]),
		"(%d -> %d)" % [blast_before["created"], blast_after["created"]])
	_expect("blast pool stays bounded and recycles",
		int(blast_after["active"]) <= ImpactFx.BLAST_CAPACITY
		and int(blast_after["recycled"]) > 0)
	var blast_node := FxPool.last(FxPool.KIND_BLAST) as CPUParticles3D
	_expect("pooled blast is excluded from SDFGI",
		blast_node != null and blast_node.gi_mode == GeometryInstance3D.GI_MODE_DISABLED)

	var blood_before := FxPool.stats(FxPool.KIND_BLOOD)
	for i in 64:
		Gore.spawn_blood(room, origin, Color(0.65, 0.06, 0.05), 14)
	var blood_after := FxPool.stats(FxPool.KIND_BLOOD)
	_expect("blood pool prewarms to its bound",
		int(blood_before["created"]) == Gore.MAX_BLOOD_BURSTS)
	_expect("steady-state blood allocates no new particle nodes",
		int(blood_after["created"]) == int(blood_before["created"]),
		"(%d -> %d)" % [blood_before["created"], blood_after["created"]])
	_expect("blood pool stays bounded and recycles",
		int(blood_after["active"]) <= Gore.MAX_BLOOD_BURSTS
		and int(blood_after["recycled"]) > 0)
	var blood_node := FxPool.last(FxPool.KIND_BLOOD) as GPUParticles3D
	_expect("pooled blood is excluded from SDFGI",
		blood_node != null and blood_node.gi_mode == GeometryInstance3D.GI_MODE_DISABLED)
	# The old burst was an untextured quad that held full size and brightness and
	# then vanished. Both halves of that are now testable, so nobody can quietly
	# put the red squares back.
	var spray_material: StandardMaterial3D = null
	var blood_process: ParticleProcessMaterial = null
	if blood_node != null:
		var spray := blood_node.draw_pass_1 as QuadMesh
		if spray != null:
			spray_material = spray.material as StandardMaterial3D
		blood_process = blood_node.process_material as ParticleProcessMaterial
	_expect("blood spray is a textured sprite that fades and shrinks",
		spray_material != null and spray_material.albedo_texture != null
		and blood_process != null and blood_process.color_ramp != null
		and blood_process.scale_curve != null,
		"(texture %s, ramp %s, curve %s)" % [spray_material != null
			and spray_material.albedo_texture != null, blood_process != null
			and blood_process.color_ramp != null, blood_process != null
			and blood_process.scale_curve != null])
	await get_tree().create_timer(1.6).timeout
	_expect("blood bursts recycle after their lifetime",
		int(FxPool.stats(FxPool.KIND_BLOOD)["active"]) == 0)

	for i in 80:
		Gore.add_decal(room, origin, Color(0.65, 0.06, 0.05))
	var decal_batch := room.get_node_or_null("BloodDecals") as MeshInstance3D
	var decal_splat: StandardMaterial3D = null
	if decal_batch != null:
		decal_splat = decal_batch.material_override as StandardMaterial3D
	_expect("blood decals use the vendored splat texture",
		decal_splat != null and decal_splat.albedo_texture != null)
	_expect("blood decals are one merged mesh, not per-hit nodes",
		decal_batch != null and decal_batch.mesh is ArrayMesh
		and decal_batch.mesh.get_surface_count() == 1
		and (decal_batch.mesh as ArrayMesh).surface_get_array_len(0) > 0)
	var decal_material: StandardMaterial3D = null
	if decal_batch != null:
		decal_material = decal_batch.material_override as StandardMaterial3D
	_expect("batched blood decals keep per-instance tint",
		decal_material != null and decal_material.vertex_color_use_as_albedo)

	# World-space callers must still batch into a translated room's local space.
	var shifted := Node3D.new()
	shifted.position = Vector3(1000.0, 0.0, 1000.0)
	main.add_child(shifted)
	var shifted_world := Vector3(1003.0, 0.0, 1004.0)
	Gore.spawn_blood(shifted, shifted_world, Color(0.65, 0.06, 0.05), 8)
	var shifted_blood := FxPool.last(FxPool.KIND_BLOOD) as GPUParticles3D
	_expect("blood bursts keep world positions in a translated room",
		shifted_blood != null and shifted_blood.global_position.is_equal_approx(shifted_world))
	Gore.add_decal(shifted, shifted_world, Color(0.65, 0.06, 0.05))
	await get_tree().process_frame
	var shifted_batch := shifted.get_node_or_null("BloodDecals") as MeshInstance3D
	var shifted_center := shifted_batch.mesh.get_aabb().get_center() if shifted_batch != null else Vector3.INF
	_expect("merged decals convert world positions into room-local space",
		absf(shifted_center.x - 3.0) < 0.2 and absf(shifted_center.z - 4.0) < 0.2,
		"(center=%s)" % str(shifted_center))
	Gore.spawn_gibs(shifted_world, Color(0.6, 0.08, 0.06), 2)
	await get_tree().process_frame
	# The ring is owned by the scene now, not the room, so check the world
	# position it was spawned at rather than its parent.
	var shifted_gib: Node3D = null
	for candidate in get_tree().get_nodes_in_group(&"gib"):
		var body := candidate as Node3D
		if body != null and body.global_position.distance_to(shifted_world) < 1.0:
			shifted_gib = body
			break
	_expect("gibs keep world positions in a translated room",
		shifted_gib != null,
		"(gib=%s)" % str(shifted_gib.global_position if shifted_gib != null else Vector3.INF))
	shifted.queue_free()


func _check_sidearms() -> void:
	print("\n-- sidearms --")
	var room: Room = main.dungeon.current_room
	var player: Player = main.player
	# 1. Loot: spawn the real pickup away from the player, then drive the same
	# handler its Area3D uses, so the stack change is the pickup's own path.
	var before: int = GameState.grenades
	var loot := Pickup.spawn()
	loot.kind = Pickup.Kind.GRENADE
	loot.amount = 1
	loot.position = player.global_position + Vector3(0, 0.5, -2.0)
	room.add_child(loot)
	await get_tree().physics_frame
	_expect("pickup visual is dynamic GI and its glow is transient",
		(loot._visual.get_node("Core") as GeometryInstance3D).gi_mode
		== GeometryInstance3D.GI_MODE_DISABLED
		and loot._glow.light_bake_mode == Light3D.BAKE_DISABLED
		and is_zero_approx(loot._glow.light_volumetric_fog_energy))
	loot._on_body_entered(player)
	_expect("grenade loot adds exactly one to the stack", GameState.grenades == before + 1,
		"(%d -> %d)" % [before, GameState.grenades])
	await get_tree().process_frame

	# 2. Throw: enemy 3 m ahead, short fuse, blast through Enemy.take_damage.
	var target := Enemy.spawn()
	target.configure("thrall", 0, 0)
	target.health = 80.0
	target.max_health = 80.0
	target.target = null
	target.set_physics_process(false)
	room.add_child(target)
	target.global_position = player.global_position + Vector3(0, 0.4, -3.0)
	await get_tree().physics_frame
	var stack: int = GameState.grenades
	var threw := player.throw_grenade()
	await get_tree().process_frame
	var grenade: Grenade = null
	for child in room.get_children():
		if child is Grenade:
			grenade = child
			break
	_expect("throwing spawns the pack grenade", threw and grenade != null)
	_expect("grenade shows the pack mesh in flight",
		grenade != null and _mesh_count(grenade) > 0,
		"(%d meshes)" % (_mesh_count(grenade) if grenade != null else 0))
	_expect("the throw consumes exactly one grenade", GameState.grenades == stack - 1,
		"(%d -> %d)" % [stack, GameState.grenades])
	if grenade != null:
		grenade.global_position = target.global_position + Vector3(0, 0.6, 0.4)
		grenade.velocity = Vector3.ZERO
		grenade.fuse = 0.05
	var health_before: float = target.health
	await get_tree().create_timer(0.35).timeout
	_expect("the blast damages the nearby enemy",
		target.health < health_before or not target.is_alive(),
		"(%.1f -> %.1f)" % [health_before, target.health])
	var decals := room.get_node_or_null("Decals") as DecalPool
	_expect("the grenade leaves a floor scorch",
		decals != null and decals.scorch_marks > 0,
		"(%d scorch marks)" % (decals.scorch_marks if decals != null else 0))
	var blast_fx := FxPool.last(FxPool.KIND_BLAST) as CPUParticles3D
	_expect("the grenade blast creates a one-shot ember burst",
		blast_fx != null and blast_fx.one_shot)

	# The projectile effect is the same builder, but test it directly so a silent
	# failure cannot hide behind the grenade assertion above.
	var spark_host := Node3D.new()
	room.add_child(spark_host)
	spark_host.global_position = player.global_position + Vector3(0, 1.0, -2.0)
	ImpactFx.spark(spark_host, spark_host.global_position, Vector3.UP)
	await get_tree().process_frame
	var sparks := FxPool.last(FxPool.KIND_SPARK) as CPUParticles3D
	_expect("a projectile impact creates a one-shot spark burst",
		sparks != null and sparks.one_shot)
	var spark_material: StandardMaterial3D = null
	if sparks != null and sparks.mesh is QuadMesh:
		spark_material = (sparks.mesh as QuadMesh).material as StandardMaterial3D
	_expect("the spark mesh is neutral so the particle colour is the only tint",
		spark_material != null and spark_material.albedo_color.is_equal_approx(Color.WHITE))
	await get_tree().create_timer(0.75).timeout
	_expect("the spark burst returns to the reusable pool",
		sparks == null or not sparks.visible)
	spark_host.queue_free()
	if is_instance_valid(target):
		target.queue_free()
	await get_tree().process_frame

	# 3. Knife with no ammo at all. The enemy is close enough for the same
	# camera ray the player swings and the damage goes through take_damage.
	var knife_target := Enemy.spawn()
	knife_target.configure("thrall", 0, 0)
	knife_target.health = 200.0
	knife_target.max_health = 200.0
	knife_target.target = null
	knife_target.set_physics_process(false)
	room.add_child(knife_target)
	knife_target.global_position = player.global_position + Vector3(0, 0.0, -1.5)
	player.weapon.magazine = 0
	player.weapon.reserve = 0
	await get_tree().physics_frame
	_look_at_point(knife_target.global_position + Vector3(0, 0.8, 0))
	await get_tree().physics_frame
	player._melee_cooldown = 0.0
	var knife_before: float = knife_target.health
	var swung := player.melee()
	_expect("knife swings with no ammo", swung)
	_expect("knife hand shows the pack mesh in the viewmodel",
		player._knife_hand.visible and _mesh_count(player._knife_hand) > 0,
		"(%d meshes)" % _mesh_count(player._knife_hand))
	_expect("knife damages the close enemy", knife_target.health < knife_before,
		"(%.1f -> %.1f)" % [knife_before, knife_target.health])

	# 3b. The dedicated melee action, not just the method it calls: a V key press
	# has to reach the same swing through _unhandled_input.
	player._melee_cooldown = 0.0
	var melee_press := InputEventKey.new()
	melee_press.keycode = KEY_V
	melee_press.physical_keycode = KEY_V
	melee_press.pressed = true
	Input.parse_input_event(melee_press)
	await get_tree().process_frame
	await get_tree().physics_frame
	var melee_release := InputEventKey.new()
	melee_release.keycode = KEY_V
	melee_release.physical_keycode = KEY_V
	melee_release.pressed = false
	Input.parse_input_event(melee_release)
	_expect("V swings the knife through the melee action", player._melee_cooldown > 0.0,
		"(cooldown %.2f)" % player._melee_cooldown)

	# 4. The empty-gun fallback rides the existing fire action. A parsed mouse
	# event is the same path a real click takes; action_press alone does not
	# carry just_pressed across the frame boundary the player polls on.
	player._melee_cooldown = 0.0
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	Input.parse_input_event(click)
	await get_tree().process_frame
	await get_tree().physics_frame
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	Input.parse_input_event(release)
	_expect("an empty gun falls back to the knife", player._melee_cooldown > 0.0,
		"(cooldown %.2f, mag %d, reserve %d)" % [
			player._melee_cooldown, player.weapon.magazine, player.weapon.reserve])

	knife_target.queue_free()
	player.weapon.restore_ammo(10, 90)
	player._pitch = 0.0
	await _frames(2)


## The pack attachments in a real build: a legal gun carrying the muzzle, grip,
## light and optic at once, the plan's flat deltas on the live weapon, the LIGHT
## class lit only in the player's hands, and a suppressor that removes the flash
## without touching damage. Every step uses the shipped BuildValidator,
## GunAssembler and Weapon paths, not fixtures.
func _check_pack_builds() -> void:
	print("\n-- polygonal pack builds --")
	var catalog: Array[PartDef] = GameState.catalog
	var build := _pack_build(&"muzzle_comp_pack", &"scope_pack_1")
	var errors := BuildValidator.validate(build, catalog)
	_expect("a gun with a pack muzzle, grip, light and optic is legal", errors.is_empty(), str(errors))
	var totals := BuildValidator.totals(build, catalog)
	_expect("pack spread deltas sum to -0.80",
		is_equal_approx(float(totals["stats"].get("spread", 0.0)), -0.80),
		"(%.3f)" % float(totals["stats"].get("spread", 0.0)))
	_expect("pack handling deltas sum to -0.16",
		is_equal_approx(float(totals["stats"].get("handling", 0.0)), -0.16),
		"(%.3f)" % float(totals["stats"].get("handling", 0.0)))
	_expect("pack recoil deltas sum to -0.045",
		is_equal_approx(float(totals["stats"].get("recoil", 0.0)), -0.045),
		"(%.3f)" % float(totals["stats"].get("recoil", 0.0)))
	_expect("the seven pack-dressed parts total 22 cells", int(totals["cells"]) == 22,
		"(%d)" % int(totals["cells"]))
	_expect("the dressed gun weighs 1.85 kg", is_equal_approx(float(totals["mass_kg"]), 1.85),
		"(%.3f kg)" % float(totals["mass_kg"]))

	var weapon: Weapon = main.player.weapon
	var original: BuildDef = weapon.build
	weapon.equip(build, catalog)
	var base: Dictionary = GameState.weapon_tuning.base
	var clamps: Dictionary = GameState.weapon_tuning.clamps
	var drift := ""
	for key in totals["stats"]:
		var want := float(base.get(String(key), 0.0)) + float(totals["stats"][key])
		if clamps.has(String(key)):
			var limits: Vector2 = clamps[String(key)]
			want = clampf(want, limits.x, limits.y)
		var got := float(weapon.stats.get(String(key), 0.0))
		if absf(want - got) > 0.0001:
			drift += "%s %.3f != %.3f; " % [key, got, want]
	_expect("the equipped gun applies every pack delta through the stat path", drift.is_empty(), drift)

	var model: Node = weapon._parts.get_child(0) if weapon._parts.get_child_count() > 0 else null
	var slots := GunAssembler.placement_nodes(model) if model != null else []
	_expect("the held gun renders one visual per placement", slots.size() == build.placements.size(),
		"(%d nodes, %d placements)" % [slots.size(), build.placements.size()])
	var joints := {}
	for slot in slots:
		var id := String(slot.get_meta(&"part_id", &""))
		var joint := ""
		for joint_name in ["ThreadCollar", "RailClamp", "RailBlock"]:
			if slot.find_child(joint_name, true, false) != null:
				joint = joint_name
		joints[id] = joint
	_expect("every pack attachment carries its join in the held gun",
		joints.get("muzzle_comp_pack", "") == "ThreadCollar"
			and joints.get("grip_vertical_pack", "") == "RailBlock"
			and joints.get("light_tactical", "") == "RailBlock"
			and joints.get("scope_pack_1", "") == "RailClamp", str(joints))

	var held_light := _find_light(weapon._parts)
	var held_lit := held_light != null and held_light.visible
	_expect("the tactical light is lit in the player's hands", held_lit)
	main.bench.working = build
	main.bench._refresh_preview()
	await get_tree().process_frame
	var bench_light := _find_light(main.bench._preview_root)
	_expect("the bench preview keeps that same lamp switched off",
		bench_light != null and not bench_light.visible and held_lit,
		"(bench lit %s, held lit %s)" % [str(bench_light != null and bench_light.visible), str(held_lit)])

	var damage_comp := float(weapon.stats["damage"])
	var silenced := _pack_build(&"silencer_pack", &"sight_pack_3")
	_expect("the suppressed build is legal too",
		BuildValidator.validate(silenced, catalog).is_empty())
	weapon.equip(silenced, catalog)
	weapon.reloading = 0.0
	weapon.jamming = 0.0
	weapon._cooldown = 0.0
	weapon._flash_time = 0.0
	weapon._flash.light_energy = 0.0
	weapon.magazine = 3
	_expect("the weapon resolves the mounted suppressor", weapon._suppressed)
	_expect("the suppressor is not a damage buff",
		is_equal_approx(float(weapon.stats["damage"]), damage_comp),
		"(%.1f vs %.1f)" % [float(weapon.stats["damage"]), damage_comp])
	var cues: Array[String] = []
	var cue_probe := func(cue: String) -> void: cues.append(cue)
	Sfx.cue_played.connect(cue_probe)
	var fired_silent := weapon.try_fire()
	Sfx.cue_played.disconnect(cue_probe)
	_expect("a suppressed shot fires", fired_silent)
	_expect("a suppressed shot shows no muzzle flash or flash light",
		weapon._flash_time == 0.0 and weapon._flash.light_energy == 0.0,
		"(time %.2f, energy %.2f)" % [weapon._flash_time, weapon._flash.light_energy])
	_expect("the suppressed shot plays the quiet gun cue", cues.has("shot_light"), str(cues))

	weapon.equip(build, catalog)
	weapon.reloading = 0.0
	weapon.jamming = 0.0
	weapon._cooldown = 0.0
	weapon._flash_time = 0.0
	weapon._flash.light_energy = 0.0
	weapon.magazine = 3
	var fired_loud := weapon.try_fire()
	_expect("the ported comp still flashes",
		fired_loud and weapon._flash_time > 0.0 and weapon._flash.light_energy > 0.0,
		"(time %.2f, energy %.2f)" % [weapon._flash_time, weapon._flash.light_energy])

	# Put the player's own gun back before the later checks run.
	weapon.equip(original, catalog)
	weapon.restore_ammo(10, 90)
	await _frames(2)


## Seven placements that mount the four pack classes in one legal gun: receiver,
## long barrel, one muzzle device, magazine, vertical grip, underbarrel lamp and
## one optic on the receiver's rail.
## The plan's headline requirement: both hands have to read on the gun at fire.
## Measured on the live player viewmodel -- the firing palm on the grip, the
## support palm reaching the fore-end ahead of it, both inside the camera
## frustum, and the gloves proportional to the printed grip. Run for the starter
## pistol and for the pack build with a handguard.
func _check_viewmodel_hands() -> void:
	print("\n-- viewmodel hands --")
	var catalog: Array[PartDef] = GameState.catalog
	var weapon: Weapon = main.player.weapon
	var original: BuildDef = weapon.build
	var starter := load("res://data/builds/preset_starter.tres") as BuildDef
	weapon.equip(starter, catalog)
	await _frames(3)
	_hand_numbers("starter", weapon, "")
	weapon.equip(_pack_build(&"muzzle_comp_pack", &"scope_pack_1"), catalog)
	await _frames(3)
	_hand_numbers("pack", weapon, "fore-end")
	weapon.equip(original, catalog)
	weapon.restore_ammo(10, 90)
	await _frames(2)


func _hand_numbers(label: String, weapon: Weapon, expect_style: String) -> void:
	var model: Node3D = weapon._parts.get_child(0)
	var viewmodel: Node3D = weapon.get_node("Viewmodel")
	var arms: ViewmodelArms = weapon._arms
	var camera := weapon.get_parent() as Camera3D
	var presented := float(model.get_meta(&"view_length", 0.0)) * viewmodel.scale.x
	var to_view := viewmodel.global_transform
	var grip_anchor := to_view * Vector3.ZERO
	var support_anchor := to_view * Vector3(model.get_meta(&"support", Vector3.ZERO))
	var right_palm := arms.get_node("RightArm/RightHand/Palm") as MeshInstance3D
	var left_palm := arms.get_node("LeftArm/LeftHand/Palm") as MeshInstance3D
	var right_box := GunAssembler.visual_bounds(right_palm)
	var left_box := GunAssembler.visual_bounds(left_palm)
	var right_centre := (right_palm.get_parent() as Node3D).global_transform * right_box.get_center()
	var left_centre := (left_palm.get_parent() as Node3D).global_transform * left_box.get_center()
	var right_size := (right_palm.mesh as BoxMesh).size * right_palm.global_transform.basis.get_scale()
	var grip_width := 0.0
	for slot in GunAssembler.placement_nodes(model):
		if String(slot.get_meta(&"part_id", &"")).begins_with("receiver"):
			var grip := slot.find_child("Grip", true, false) as Node3D
			if grip != null:
				var box := (grip.get_parent() as Node3D).global_transform \
					* GunAssembler.visual_bounds(grip)
				grip_width = minf(box.size.x, box.size.z)
	var palm := maxf(maxf(right_size.x, right_size.y), right_size.z)
	_expect("%s: the gun presents 0.30+ m in hand" % label,
		presented > 0.295 and presented < 0.56, "(%.3f m)" % presented)
	_expect("%s: the firing palm sits on the grip" % label,
		right_centre.distance_to(grip_anchor) < 0.06,
		"(%.3f m)" % right_centre.distance_to(grip_anchor))
	_expect("%s: the support palm reaches the fore-end" % label,
		left_centre.distance_to(support_anchor) < 0.06,
		"(%.3f m)" % left_centre.distance_to(support_anchor))
	# The fitted barrels sit ~15 mm further back than the wrapper was modelled, so
	# the pack build's barrel-root support anchor is 8.6 cm ahead of the foregrip
	# hand instead of 10.1. The band's job is to keep the hands from overlapping
	# and the support arm reading as a second hand, not to demand a millimetre; a
	# fitted compact build still clears that at 8 cm.
	_expect("%s: the support hand is 0.08 m ahead of the firing hand" % label,
		right_centre.z - left_centre.z > 0.08,
		"(%.3f m)" % (right_centre.z - left_centre.z))
	_expect("%s: both palms are inside the camera frustum" % label,
		camera != null and camera.is_position_in_frustum(right_centre)
			and camera.is_position_in_frustum(left_centre))
	_expect("%s: the glove palm is 2.0-3.2 grips across" % label,
		grip_width > 0.0 and palm / grip_width > 2.0 and palm / grip_width < 3.2,
		"(%.2fx, grip %.1f mm)" % [palm / maxf(grip_width, 0.001), grip_width * 1000.0])
	if expect_style == "fore-end":
		var style := String(model.get_meta(&"support_style", ""))
		_expect("%s: the support hand is anchored on the fore-end (%s)" % [label, style],
			style in ["handguard", "barrel"], "(%s)" % style)


func _pack_build(muzzle: StringName, optic: StringName) -> BuildDef:
	var build := BuildDef.new()
	build.id = &"smoke_pack"
	build.display_name = "Pack smoke build"
	build.grid_width = 14
	build.grid_height = 6
	build.add(&"receiver_basic", Vector2i(2, 2), false, &"pla_basic")
	build.add(&"barrel_9mm_long", Vector2i(5, 2))
	build.add(muzzle, Vector2i(10, 2))
	build.add(&"feed_9mm_mag", Vector2i(2, 0))
	build.add(&"grip_vertical_pack", Vector2i(3, 0))
	build.add(&"light_tactical", Vector2i(4, 1))
	build.add(optic, Vector2i(2, 4))
	return build


func _find_light(node: Node) -> Light3D:
	if node is Light3D:
		return node as Light3D
	for child in node.get_children():
		var found := _find_light(child)
		if found != null:
			return found
	return null


func _mesh_count(node: Node) -> int:
	var total := 1 if node is MeshInstance3D and (node as MeshInstance3D).mesh != null else 0
	for child in node.get_children():
		total += _mesh_count(child)
	return total


func _look_at_point(point: Vector3) -> void:
	var eye: Vector3 = main.player.camera.global_position
	var delta := point - eye
	main.player._pitch = clampf(atan2(delta.y, Vector2(delta.x, delta.z).length()),
		deg_to_rad(-89.0), deg_to_rad(89.0))


## Independent convergence proof: a target the size of a coin at eye height is
## hit by a shot that leaves the (lower/right) muzzle. Parallel camera-forward
## fire necessarily misses it, so this catches the old bug rather than merely
## checking that the spawn point is near the muzzle.
func _check_crosshair_convergence() -> void:
	# Use a guaranteed clear test arena: a prop in the live start room must not
	# turn a convergence failure into an accidental line-of-sight test.
	var lane_room := (load("res://scenes/dungeon/room.tscn") as PackedScene).instantiate() as Room
	lane_room.kind = Room.Kind.START
	lane_room.zone = 0
	lane_room.depth = 2
	lane_room.position = Vector3(1000.0, 0.0, 0.0)
	lane_room.size_cells = Vector2i(12, 9)
	lane_room.doors = []
	lane_room.prop_count_base = 0
	lane_room.prop_count_step = 0
	lane_room.kaykit_dressing = false
	lane_room.player = main.player
	main.add_child(lane_room)
	lane_room.build()
	await _frames(2)
	main.player.global_position = lane_room.global_position + Vector3(6.0, 0.1, 9.0)
	main.player.rotation.y = 0.0
	main.player.velocity = Vector3.ZERO
	main.player._pitch = 0.0
	main.player.weapon.projectile_parent = lane_room
	main.player.projectile_parent = lane_room
	# Let the capsule/camera settle after the teleport before measuring eye height.
	await _frames(6)

	var weapon: Weapon = main.player.weapon
	var forward: Vector3 = -weapon.global_transform.basis.z
	var target := Enemy.spawn()
	target.configure("thrall", 0, 0)
	target.health = 100.0
	target.max_health = 100.0
	target.target = null
	target.set_physics_process(false)
	lane_room.add_child(target)
	target.global_position = main.player.global_position + forward * 5.0
	await get_tree().physics_frame
	var coin := SphereShape3D.new()
	coin.radius = 0.09
	target._collision.shape = coin
	# Place the coin exactly on the camera's horizontal crosshair line. The
	# player capsule settles a few centimetres, so a hard-coded eye height can
	# miss by more than the coin's radius and turn this into a wall test.
	target._collision.position = Vector3(0,
		main.player.camera.global_position.y - target.global_position.y, 0)
	# Collision shape changes are queued to the physics server; let that flush or
	# the camera ray can pass through the new coin shape on this frame.
	await get_tree().physics_frame
	weapon._cooldown = 0.0
	weapon.jamming = 0.0
	weapon.reloading = 0.0
	weapon.heat = 0.0
	weapon.magazine = maxi(weapon.magazine, 1)
	var before: float = target.health
	# A coin-sized target needs deterministic fire: random spread is allowed to
	# miss by design and would make this convergence test flaky rather than red.
	var saved_spread: float = float(weapon.stats.get("spread", 0.0))
	weapon.stats["spread"] = 0.0
	var fired := weapon.try_fire()
	weapon.stats["spread"] = saved_spread
	await get_tree().create_timer(0.3).timeout
	_expect("shot converges on the crosshair target", fired and target.health < before,
		"(health %.1f -> %.1f)" % [before, target.health])
	target.queue_free()

	# A wall between the camera and the muzzle makes the camera hit point sit
	# behind the muzzle. The shot must still travel out of the gun, not backward.
	var close_wall := StaticBody3D.new()
	close_wall.collision_layer = 1
	close_wall.collision_mask = 0
	var wall_shape := CollisionShape3D.new()
	var wall_box := BoxShape3D.new()
	wall_box.size = Vector3(4.0, 3.0, 0.1)
	wall_shape.shape = wall_box
	close_wall.add_child(wall_shape)
	lane_room.add_child(close_wall)
	close_wall.global_position = main.player.camera.global_position + forward * 0.3
	await get_tree().physics_frame
	weapon._cooldown = 0.0
	weapon.jamming = 0.0
	weapon.reloading = 0.0
	weapon.magazine = maxi(weapon.magazine, 1)
	weapon.stats["spread"] = 0.0
	var close_fired := weapon.try_fire()
	weapon.stats["spread"] = saved_spread
	var close_shot: Projectile = null
	for child in _room_projectiles(lane_room):
		if child is Projectile and child.from_player and child.visible:
			close_shot = child
			break
	_expect("point-blank shot stays pointed out of the gun",
		close_fired and close_shot != null and close_shot.velocity.normalized().dot(forward) > 0.9,
		"(fired=%s)" % str(close_fired))
	close_wall.queue_free()
	var actual: Room = main.dungeon.current_room
	lane_room.queue_free()
	if actual != null:
		actual.place_player(main.player, -1)
		main.player.weapon.projectile_parent = actual
		main.player.projectile_parent = actual
	main.player._pitch = 0.0
	await _frames(2)


func _check_bench() -> void:
	print("\n-- bench --")
	GameState.selected_ammo = &"9mm"
	main.player.weapon.loaded_ammo = &"9mm"
	main.player.weapon.recompute()
	# C-03/C-05 use a blueprint the player can find in a run; grant it through
	# the same unlock API a corpse/chest drop uses before opening the real bench.
	GameState.unlock_part(&"handguard_long")
	main._open_bench()
	await get_tree().process_frame
	_expect("bench opens", main.bench.visible)
	_expect("bench has a working copy", main.bench.working != null)
	var grid: Control = main.bench._grid
	var palette: Control = main.bench._palette
	await get_tree().process_frame
	# The bench is a container layout now, so the checks are about the laid-out
	# rects: nothing may overlap the bed and nothing may leave the window.
	var palette_rect := palette.get_global_rect()
	var grid_rect := grid.get_global_rect()
	var bed_origin: Vector2 = grid._bed_origin()
	var bed_size := Vector2(main.bench.working.grid_width * grid.cell_px,
		main.bench.working.grid_height * grid.cell_px)
	var bed_rect := Rect2(grid.global_position + bed_origin, bed_size)
	var covering := PackedStringArray()
	for button in palette.find_children("*", "Button", true, false):
		if (button as Control).get_global_rect().intersects(bed_rect):
			covering.append(str(button.name))
	_expect("palette cannot cover the print bed", covering.is_empty(),
		"(palette %s, grid %s, covering %s)" % [str(palette_rect), str(grid_rect),
			str(covering)])
	var window: Rect2 = main.bench.get_viewport_rect()
	var outside := PackedStringArray()
	for panel in main.bench.get_node("Margin/Layout/Body").get_children():
		var rect := (panel as Control).get_global_rect()
		if rect.position.x < 0.0 or rect.position.y < 0.0 \
				or rect.end.x > window.size.x + 0.5 or rect.end.y > window.size.y + 0.5:
			outside.append("%s %s" % [panel.name, str(rect)])
	_expect("bench panels stay inside the window", outside.is_empty(), str(outside))
	var buttons := palette.find_children("*", "Button", true, false)
	var last := buttons.back() as Control if not buttons.is_empty() else null
	_expect("blueprint list scrolls instead of spilling",
		last != null and (last.get_global_rect().end.y <= window.size.y
			or palette.get_parent() is ScrollContainer),
		"(last item ends %.1f)" % (last.get_global_rect().end.y if last != null else -1.0))
	# The bed is centred in its column, so the mapping is measured from the bed
	# origin rather than from the control's corner.
	var bed: Vector2 = bed_origin
	_expect("grid maps its top-left pixel to cell (0, 5)",
		grid._cell_at(bed + Vector2(4, 4)) == Vector2i(0, 5),
		str(grid._cell_at(bed + Vector2(4, 4))))
	_expect("grid maps its bottom-right pixel to cell (13, 0)",
		grid._cell_at(bed + bed_size - Vector2(4, 4)) == Vector2i(13, 0),
		str(grid._cell_at(bed + bed_size - Vector2(4, 4))))
	_expect("the print bed fits inside the grid panel",
		bed_size.x <= grid.size.x + 0.5 and bed_size.y <= grid.size.y + 0.5,
		"(bed %s, panel %s)" % [str(bed_size), str(grid.size)])
	_expect("bench starts valid", main.bench._errors.is_empty(), str(main.bench._errors))
	var stats_panel: Control = main.bench._stats_panel
	var stats_label: Control = main.bench._stats
	_expect("bench stat sheet fits its panel",
		stats_label.get_combined_minimum_size().y <= stats_panel.size.y + 0.5,
		"(label %.1f, panel %.1f)" % [stats_label.get_combined_minimum_size().y, stats_panel.size.y])
	_expect("bench reports handling", main.bench._stats_text().contains("Handling"))
	# Prove the inspector-authored tuning resource is the one both paths use.
	var tuning_before: WeaponTuning = GameState.weapon_tuning
	var custom_tuning := tuning_before.duplicate(true) as WeaponTuning
	custom_tuning.base["damage"] = 123.0
	GameState.weapon_tuning = custom_tuning
	main.player.weapon.tuning = custom_tuning
	main.player.weapon.recompute()
	var mod_totals := BuildValidator.totals(main.bench.working, GameState.catalog)
	var expected_damage := clampf(123.0 + float(mod_totals["stats"].get("damage", 0.0)), 1.0, 400.0)
	_expect("tuning resource reaches the live gun",
		is_equal_approx(float(main.player.weapon.stats["damage"]), expected_damage),
		"(got %.1f, expected %.1f)" % [float(main.player.weapon.stats["damage"]), expected_damage])
	_expect("tuning resource reaches the bench preview",
		main.bench._stats_text().contains("%.1f" % expected_damage))
	GameState.weapon_tuning = tuning_before
	main.player.weapon.tuning = tuning_before
	main.player.weapon.recompute()
	main.bench._on_auto_name()
	_expect("auto-name derives a readable name", main.bench.working.display_name != "Untitled build",
		"(got '%s')" % main.bench.working.display_name)
	var filament_before: StringName = main.bench.working.filament_at(0)
	var slot_before := GameState.preset(0)
	var save_event := InputEventMouseButton.new()
	save_event.button_index = MOUSE_BUTTON_RIGHT
	save_event.pressed = true
	main.bench._on_preset_input(save_event, 0)
	var preset_ok := GameState.preset(0) != null
	var slot_after := GameState.preset(0)
	_expect("build preset round-trips", preset_ok and slot_after != null
		and slot_after.placements.size() == main.bench.working.placements.size()
		and slot_after.filament_at(0) == filament_before)
	var load_event := InputEventMouseButton.new()
	load_event.button_index = MOUSE_BUTTON_LEFT
	load_event.pressed = true
	main.bench._on_preset_input(load_event, 0)
	_expect("preset load restores the working copy", main.bench.working != null
		and main.bench.working.display_name == slot_after.display_name
		and main.bench.working.filament_at(0) == filament_before)
	if slot_before != null:
		GameState.save_preset(0, slot_before)
	else:
		GameState.presets[0] = {}
		GameState.save_meta()

	var receiver: PartDef = null
	for part in GameState.known_parts():
		if part.part_class == PartDef.PartClass.RECEIVER:
			receiver = part
			break
	_expect("a receiver blueprint is known", receiver != null)
	if receiver != null:
		main.bench.selected = receiver
		var before: int = main.bench.working.placements.size()
		main.bench._place_at(Vector2i(9, 0))
		_expect("placing a part adds a placement",
			main.bench.working.placements.size() == before + 1)
		_expect("second receiver is rejected", not main.bench._errors.is_empty())
		main.bench._remove_at(Vector2i(9, 0))
		_expect("removing restores validity", main.bench._errors.is_empty(),
			str(main.bench._errors))
	# The compensator's one job is the barrel tip. Drive the real palette button
	# and grid input so the seat cannot regress to "not attached".
	if _press_palette(&"muzzle_comp"):
		var before_tip: int = main.bench.working.placements.size()
		_click_bench_cell(Vector2i(6, 2))
		_expect("compensator mounts on the barrel tip",
			main.bench.working.placements.size() == before_tip + 1
			and main.bench._errors.is_empty(),
			str(main.bench._errors))
		_click_bench_cell(Vector2i(6, 2), true)
		_expect("removing the tip compensator leaves a valid build",
			main.bench.working.placements.size() == before_tip
			and main.bench._errors.is_empty(),
			str(main.bench._errors))
	# C-03/C-05 go through the real palette button, mirror checkbox and grid input.
	_expect("C-05 mirror assist is on when the bench opens", main.bench.mirror_enabled)
	main.bench._mirror.button_pressed = false
	main.bench._mirror.toggled.emit(false)
	var handguard := GameState.part_by_id(&"handguard_long")
	_expect("C-03 handguard is a known blueprint", handguard != null
		and GameState.has_blueprint(&"handguard_long"))
	if handguard != null and _press_palette(&"handguard_long"):
		var before_grid := Vector2i(main.bench.working.grid_width, main.bench.working.grid_height)
		_click_bench_cell(Vector2i(3, 3))
		_expect("C-03 handguard expands the bed to 20x8",
			main.bench.working.grid_width == 20 and main.bench.working.grid_height == 8,
			"(%dx%d)" % [main.bench.working.grid_width, main.bench.working.grid_height])
		_click_bench_cell(Vector2i(3, 3), true)
		_expect("C-03 removing the handguard restores the bed",
			main.bench.working.grid_width == before_grid.x and main.bench.working.grid_height == before_grid.y,
			"(%dx%d)" % [main.bench.working.grid_width, main.bench.working.grid_height])

	main.bench._mirror.button_pressed = true
	main.bench._mirror.toggled.emit(true)
	if handguard != null and _press_palette(&"handguard_long"):
		var before_mirror: int = main.bench.working.placements.size()
		_click_bench_cell(Vector2i(3, 3))
		_expect("C-05 mirror is stored on a normal placement",
			main.bench.working.placements.size() == before_mirror + 1
			and main.bench.working.mirrored_at(before_mirror),
			"(%d -> %d)" % [before_mirror, main.bench.working.placements.size()])
		_click_bench_cell(Vector2i(3, 3), true)
	main.bench._mirror.button_pressed = false
	main.bench._mirror.toggled.emit(false)
	if handguard != null and _press_palette(&"handguard_long"):
		_click_bench_cell(Vector2i(3, 3))
		_expect("C-05 mirror opt-out leaves the placement asymmetric",
			not main.bench.working.mirrored_at(main.bench.working.placements.size() - 1))
		_click_bench_cell(Vector2i(3, 3), true)
	main.bench._mirror.button_pressed = false
	main.bench._mirror.toggled.emit(false)

	# C-05's default matters for ordinary symmetric parts too, not just the
	# handguard used by the bed-extension proof.
	(main.bench._clear as Button).pressed.emit()
	main.bench._mirror.button_pressed = true
	main.bench._mirror.toggled.emit(true)
	if _press_palette(&"receiver_basic"):
		_click_bench_cell(Vector2i(0, 2))
	if _press_palette(&"barrel_9mm_short"):
		_click_bench_cell(Vector2i(3, 2))
	_expect("C-05 receiver and barrel default to mirrored",
		main.bench.working.placements.size() >= 2
		and main.bench.working.mirrored_at(0)
		and main.bench.working.mirrored_at(1))
	var mirror_grid: Control = main.bench._grid
	_expect("C-05 grid states the depth side without moving the footprint",
		mirror_grid.side_badge_text(true) == "L" and mirror_grid.side_badge_text(false) == "R")
	var mirrored_gun := GunAssembler.assemble(main.bench.working, GameState.catalog,
		GameState.filaments)
	var mirrored_slots := GunAssembler.placement_nodes(mirrored_gun)
	var mirrored_ok := mirrored_slots.size() >= 2
	if mirrored_ok:
		for slot in mirrored_slots:
			mirrored_ok = mirrored_ok and (
				(slot as Node3D).scale.z < 0.0 and (slot as Node3D).scale.x > 0.0)
	_expect("C-05 assembler mirrors on the depth axis, not front-to-back", mirrored_ok)
	mirrored_gun.free()

	main._close_bench()
	await get_tree().process_frame
	_expect("bench closes", not main.bench.visible)
	_expect("play resumes", main.state == main.State.PLAY)


func _press_palette(part_id: StringName) -> bool:
	var palette: Control = main.bench._palette
	# The catalog is grouped into section VBoxes; walking direct children would
	# silently press nothing for every part except a section header.
	for child in palette.find_children("*", "Button", true, false):
		if child.get_meta(&"part_id", &"") == part_id:
			(child as Button).pressed.emit()
			return true
	return false


func _click_bench_cell(cell: Vector2i, right_click := false) -> void:
	var grid: Control = main.bench._grid
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT if right_click else MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = grid._bed_origin() + Vector2((cell.x + 0.5) * grid.cell_px,
		(main.bench.working.grid_height - cell.y - 0.5) * grid.cell_px)
	grid._gui_input(event)


func _check_boss_adds() -> void:
	print("
-- boss adds --")
	GameState.floor_index = 1
	main.dungeon.build_floor(1, main.player)
	await get_tree().process_frame
	var cell := Vector2i(-1, -1)
	for candidate in main.dungeon.plan.get("kinds", {}).keys():
		if int(main.dungeon.plan["kinds"][candidate]) == FloorplanGenerator.Kind.BOSS:
			cell = candidate
			break
	_expect("boss room exists on the boss floor", cell.x >= 0)
	if cell.x < 0:
		return
	main.dungeon.enter_room(cell, 0)
	await _frames(4)
	var room: Room = main.dungeon.current_room
	var boss: Boss = null
	for child in room.get_children():
		if child is Boss:
			boss = child
	_expect("boss spawned", boss != null)
	if boss == null:
		return
	var rim_light: Light3D = null
	for child in boss.get_children():
		if child is Light3D:
			rim_light = child as Light3D
			break
	_expect("boss rim light follows the moving-light policy",
		rim_light != null and rim_light.light_bake_mode == Light3D.BAKE_DISABLED)
	# A void fall recovers with place_player(-1); a boss owns the room centre,
	# so that recovery must land at a doorway instead of inside the boss.
	room.place_player(main.player, -1)
	await _frames(1)
	_expect("a boss-room fall recovery lands clear of the boss",
		main.player.global_position.distance_to(boss.global_position) > 5.0,
		"(%.1f m away)" % main.player.global_position.distance_to(boss.global_position))
	# Put the boss on a landing before the summon: relative adds would then land
	# in the player's entry pocket, which is exactly what the shared policy must
	# prevent. Door 1 is away from the fall-recovery landing tested above.
	var add_door: int = room.doors[1] if room.doors.size() > 1 else 0
	boss.global_position = room.global_position + room.shell.arrival_position(add_door)
	boss.health = boss.max_health * 0.49
	boss._think(0.01)
	var adds := 0
	var add_breaches := 0
	for enemy in room.content.enemies:
		if enemy != boss and enemy is Enemy:
			adds += 1
			var add_local: Vector3 = (enemy as Node3D).global_position - room.global_position
			if not room.shell.is_enemy_spawn_safe(add_local):
				add_breaches += 1
	_expect("phase two summons two thralls", adds == 2, "(got %d)" % adds)
	_expect("boss phase-two adds obey the ring and landing policy", add_breaches == 0,
		"(%d breach)" % add_breaches)
	await _frames(2)
	_expect("summoned thralls are room-owned", room.content.enemies.size() >= 3,
		"(room has %d)" % room.content.enemies.size())
	boss.health = boss.max_health * 0.5
	await _frames(2)
	_expect("boss bar reflects damage", main.hud._boss_fill.size.x < main.hud._boss_track * 0.8,
		"(fill %.1f of %.1f)" % [main.hud._boss_fill.size.x, main.hud._boss_track])
	boss.take_damage(99999.0, boss.global_position, Vector3.FORWARD)
	await _frames(3)
	_expect("boss death leaves living adds owned by the room",
		room.content.enemies.size() >= 2,
		"(room has %d)" % room.content.enemies.size())
	_expect("boss bar hides after the boss dies", not main.hud._boss_panel.visible)
	for enemy in room.content.enemies.duplicate():
		enemy.take_damage(99999.0, enemy.global_position, Vector3.FORWARD)
	await _frames(3)
	_expect("room clears only after the adds die", room.content.enemies.is_empty(),
		"(room has %d)" % room.content.enemies.size())


func _check_boss_variants() -> void:
	print("\n-- boss variants --")
	var expected := {0: "boss_stone", 1: "boss_crypt", 2: "boss_forge"}
	for zone in [0, 1, 2]:
		GameState.floor_index = zone * 2 + 1
		main.dungeon.build_floor(GameState.floor_index, main.player)
		await get_tree().process_frame
		var cell := Vector2i(-1, -1)
		for candidate in main.dungeon.plan.get("kinds", {}).keys():
			if int(main.dungeon.plan["kinds"][candidate]) == FloorplanGenerator.Kind.BOSS:
				cell = candidate
				break
		if cell.x < 0:
			_expect("boss room exists in zone %d" % zone, false)
			continue
		main.dungeon.enter_room(cell, 0)
		await get_tree().process_frame
		var room: Room = main.dungeon.current_room
		var boss: Boss = null
		for child in main.dungeon.current_room.get_children():
			if child is Boss:
				boss = child
		_expect("G-12 boss zone %d uses %s" % [zone, expected[zone]],
			boss != null and boss.type_id == expected[zone],
			"(got %s)" % (boss.type_id if boss != null else "none"))
		if boss != null:
			_expect("G-12 boss zone %d starts outside the arrival pockets" % zone,
				room.shell.is_enemy_spawn_safe(boss.global_position - room.global_position),
				"(boss at %s)" % str(boss.global_position - room.global_position))
			await _check_boss_patterns(boss, zone)
	GameState.floor_index = 1
	main.dungeon.build_floor(1, main.player)
	await get_tree().process_frame


func _check_boss_patterns(boss: Boss, zone: int) -> void:
	var room: Room = main.dungeon.current_room
	_clear_room_projectiles(room)
	await _frames(2)
	# First prove the real brain reaches an attack from its authored range.
	boss.target = main.player
	main.player.global_position = boss.global_position + Vector3(0, 0, maxf(1.8, boss.attack_range * 0.55))
	boss._state = Enemy.State.CHASE
	boss._cooldown = 0.0
	var health_before: float = main.player.health
	var attacked := false
	for i in 150:
		await get_tree().physics_frame
		if zone == 2:
			if boss._slam_cooldown > 0.0:
				attacked = true
				break
		elif _projectile_count(room) > 0 or main.player.health < health_before:
			attacked = true
			break
	_expect("G-12 zone %d boss attacks from live AI" % zone, attacked)
	var ai_wave := _shockwave_in_room(room)
	_clear_room_projectiles(room)
	if ai_wave != null:
		ai_wave.queue_free()
	await _frames(1)
	boss._cooldown = 0.0
	boss._slam_cooldown = 0.0
	boss._state = Enemy.State.CHASE
	main.player.health = main.player.max_health
	main.player.dead = false
	boss._attack()
	await _frames(1)
	var shots := 0
	shots = _projectile_count(room)
	var expected_shots := 0
	match zone:
		0:
			expected_shots = boss._def.boss_volley_count
		1:
			expected_shots = boss._def.boss_radial_count - boss._def.boss_radial_gap
		2:
			expected_shots = 0
	_expect("G-12 zone %d special fires its own pattern only" % zone,
		shots == expected_shots, "(got %d, expected %d)" % [shots, expected_shots])
	if zone == 2:
		var wave := _shockwave_in_room(room)
		_expect("G-12 forge slam owns its shockwave at the boss",
			wave != null and wave.global_position.distance_to(boss.global_position) < 1.5)
		var wave_mesh := wave.get_child(0) as MeshInstance3D if wave != null else null
		_expect("boss shockwave does not inject SDFGI",
			wave_mesh != null and wave_mesh.gi_mode == GeometryInstance3D.GI_MODE_DISABLED)
		var health_at_slam: float = main.player.health
		boss._slam_cooldown = 0.0
		boss._attack()
		await _frames(1)
		_expect("G-12 forge slam damages a nearby player",
			main.player.health < health_at_slam)
	if zone == 1:
		boss.health = boss.max_health * 0.4
		boss._think(0.01)
		await _frames(1)
		_expect("G-12 crypt phase two uses authored timing",
			is_equal_approx(boss.windup_time, boss._def.boss_phase_two_windup)
			and is_equal_approx(boss.attack_range, boss._def.boss_phase_two_range))
		_clear_room_projectiles(room)
		await _frames(1)
		boss._attack()
		await _frames(1)
		var phase_two_shots := 0
		for child in _room_projectiles(room):
			if child is Projectile and child.visible:
				phase_two_shots += 1
		_expect("G-12 crypt phase-two ring keeps its gap",
			phase_two_shots == boss._def.boss_radial_phase_two_count - boss._def.boss_radial_gap,
			"(got %d)" % phase_two_shots)
	var min_y := INF
	var max_y := -INF
	var meshes := 0
	for node in boss.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.mesh == null:
			continue
		var bounds := mesh.global_transform * mesh.get_aabb()
		min_y = minf(min_y, bounds.position.y)
		max_y = maxf(max_y, bounds.end.y)
		meshes += 1
	_expect("G-12 zone %d boss silhouette matches its body" % zone,
		meshes > 0 and max_y - min_y >= boss._def.body_size.y * 0.5
		and min_y > -0.8, "(height %.2f vs body %.2f, min %.2f)" % [
			max_y - min_y, boss._def.body_size.y, min_y])


func _projectile_count(room: Room) -> int:
	var count := 0
	for child in _room_projectiles(room):
		if child is Projectile and child.visible:
			count += 1
	return count


## Pooled tracers live under the room's ProjectilePool node, so room-child
## counts must search recursively; idle pool entries stay hidden and uncounted.
func _room_projectiles(room: Node) -> Array:
	var found: Array = []
	if room == null:
		return found
	# Tracers live in the persistent pool under the scene root now, and probes
	# still instantiate one under a room directly; search both.
	var roots: Array[Node] = [room]
	# The pool lives under the SceneTree root now, outside the room and the
	# harness's current scene.
	if room.is_inside_tree():
		roots.append(room.get_tree().root)
	for root in roots:
		for node in root.find_children("*", "", true, false):
			if node is Projectile and not found.has(node):
				found.append(node)
	return found


func _clear_room_projectiles(room: Node) -> void:
	for node in _room_projectiles(room):
		(node as Projectile).release()


func _shockwave_in_room(room: Room) -> Node3D:
	for child in room.get_children():
		if not (child is Node3D) or child is MeshInstance3D:
			continue
		for node in child.find_children("*", "MeshInstance3D", true, false):
			var mesh := node as MeshInstance3D
			if mesh.mesh is SphereMesh and child.get_child_count() == 1:
				return child
	return null


func _check_ascension() -> void:
	print("\n-- ascension --")
	# Boss/slam tests can legitimately kill the test player; ascension is about a
	# completed run, so establish a live run before measuring the win.
	if main.player == null or not is_instance_valid(main.player) or main.player.dead or not GameState.run_active:
		main._start_run(919191)
		await _frames(3)
	var before := GameState.ascension_level
	main._finish_run(true)
	await get_tree().process_frame
	_expect("E-15 a win unlocks the next ascension",
		GameState.ascension_level == before + 1,
		"(%d -> %d)" % [before, GameState.ascension_level])
	_expect("E-15 the end card names the new modifier",
		main.end_screen.visible and main.end_screen.get_node("Ascension").text.contains("ASCENSION"),
		"(text '%s')" % main.end_screen.get_node("Ascension").text)
	var saved_level := GameState.ascension_level
	GameState.ascension_level = 7
	_expect("E-15 a seventh win keeps escalating",
		GameState.ascension_health_multiplier()
		> GameState.ascension_tuning.health_multiplier(6))
	_expect("E-15 the end card names the endless tier",
		GameState.ascension_description().contains("ENDLESS"))
	GameState.ascension_level = saved_level
	var ascension_label: Control = main.end_screen.get_node("Ascension")
	var again_button: Control = main.end_screen.get_node("AgainButton")
	_expect("E-15 ascension line does not overlap NEW RUN",
		ascension_label.position.y + ascension_label.size.y <= again_button.position.y)
	var level_before_reload := GameState.ascension_level
	GameState.load_meta()
	_expect("E-15 ascension survives a meta reload",
		GameState.ascension_level == level_before_reload,
		"(%d -> %d)" % [level_before_reload, GameState.ascension_level])
	(main.end_screen.get_node("AgainButton") as Button).pressed.emit()
	await get_tree().process_frame
	_expect("E-15 NEW RUN carries the ascension into the next run",
		GameState.run_active and main.end_screen.visible == false and
		GameState.ascension_health_multiplier() > 1.0)


func _check_floor_progress() -> void:
	print("\n-- floor progress --")
	var old_cell: Vector2i = main.dungeon.current_cell
	var doors: Array = main.dungeon.current_room.doors
	_expect("start room has a door", doors.size() > 0)
	if doors.size() > 0:
		main.dungeon.current_room._on_door_touched(main.player, doors[0])
		await get_tree().process_frame
		await get_tree().physics_frame
		_expect("door moves to a new room", main.dungeon.current_cell != old_cell,
			"(%s -> %s)" % [old_cell, main.dungeon.current_cell])
		_expect("new room exists", main.dungeon.current_room != null)
		_expect("F-04 every entered room carries an authored template",
			main.dungeon.current_room != null and main.dungeon.current_room.template != null)
		_expect("F-04 room templates select by zone",
			main.dungeon.current_room != null and main.dungeon.current_room.template.zone == GameState.zone_index())


	var floor_before: int = GameState.floor_index
	GameState.floor_index = mini(GameState.floor_index + 1, GameState.run_tuning.floors_per_run - 1)
	main.dungeon.build_floor(GameState.floor_index, main.player)
	await get_tree().process_frame
	_expect("a second floor builds", main.dungeon.current_room != null)
	_expect("floor index advanced", GameState.floor_index == floor_before + 1,
		"(%d -> %d)" % [floor_before, GameState.floor_index])
	var rooms: Array = main.dungeon.plan.get("rooms", [])
	_expect("floor has rooms", rooms.size() >= 6, "(%d)" % rooms.size())
	print("     floor %d: %d rooms, hub at %s" % [
		GameState.floor_index + 1, rooms.size(), str(main.dungeon.hub_cell)])


## The way out of a room must be the way back in: same neighbour, same doorway,
## same spot on the wall. A run that wanders between rooms has to be able to
## retrace a doorway, not bounce between doors that never line up.
func _check_door_round_trip() -> void:
	print("\n-- door round trip --")
	GameState.floor_index = 0
	var start: Vector2i = main.dungeon.plan.get("start", Vector2i(-1, -1))
	main.dungeon.enter_room(start, -1)
	await _frames(3)
	var start_room: Room = main.dungeon.current_room
	_expect("round trip needs a start doorway", start_room != null and not start_room.doors.is_empty())
	if start_room == null or start_room.doors.is_empty():
		return
	var out_direction: int = start_room.doors[0]
	start_room._on_door_touched(main.player, out_direction)
	await _frames(3)
	var middle: Vector2i = main.dungeon.current_cell
	var middle_room: Room = main.dungeon.current_room
	_expect("door A leads to the neighbouring plan cell",
		middle == start + Dungeon.DIRS[out_direction], "(%s)" % str(middle))
	var back_direction := (out_direction + 2) % 4
	_expect("the room you arrive in has the doorway back",
		middle_room != null and middle_room.doors.has(back_direction))
	_expect("you are marked as having come in through that doorway",
		main.dungeon.arrival_direction == back_direction,
		"(%d)" % main.dungeon.arrival_direction)
	var lateral: float = main.player.global_position.x if back_direction == Room.Dir.NORTH \
		or back_direction == Room.Dir.SOUTH else main.player.global_position.z
	var expected_lateral: float = middle_room.shell.door_center_x() if back_direction == Room.Dir.NORTH \
		or back_direction == Room.Dir.SOUTH else middle_room.shell.door_center_z()
	_expect("you arrive at the doorway opposite the one you used",
		absf(lateral - expected_lateral) < 0.01,
		"(%.2f vs %.2f)" % [lateral, expected_lateral])
	_expect("arriving leaves room to stand clear of the doorway",
		main.player.global_position.x > 0.0
		and main.player.global_position.x < middle_room.shell.width
		and main.player.global_position.z > 0.0
		and main.player.global_position.z < middle_room.shell.depth)
	if middle_room == null:
		return
	middle_room._set_cleared()
	await _frames(2)
	middle_room._on_door_touched(main.player, back_direction)
	await _frames(3)
	_expect("walking back returns to the room you came from",
		main.dungeon.current_cell == start, "(%s)" % str(main.dungeon.current_cell))
	_expect("returning lands at the doorway you left through",
		main.dungeon.arrival_direction == out_direction,
		"(%d vs %d)" % [main.dungeon.arrival_direction, out_direction])


## A doorway is an Area3D, so its body_entered handler runs inside the physics
## step. Retiring the old room there must not disable its CollisionObjects
## synchronously or Godot rejects it. The direct _on_door_touched calls that
## other door checks use bypass that context entirely, which is how the
## synchronous version survived earlier campaigns; this drives the real
## overlap instead.
func _check_door_physics_transition() -> void:
	print("\n-- door physics transition --")
	GameState.floor_index = 0
	var start: Vector2i = main.dungeon.plan.get("start", Vector2i(-1, -1))
	main.dungeon.enter_room(start, -1)
	await _frames(3)
	var room: Room = main.dungeon.current_room
	_expect("physics door test has a start doorway",
		room != null and room.shell != null and not room.doors.is_empty())
	if room == null or room.shell == null or room.doors.is_empty():
		return
	var before: Vector2i = main.dungeon.current_cell
	var direction: int = room.doors[0]
	room._set_cleared()
	await get_tree().physics_frame

	# Sample the old room from inside the transition itself: the deferred set
	# lands after the physics step, so a synchronous one would already read
	# PROCESS_MODE_DISABLED here.
	var observed := [-1]
	var probe := func(_cell, _kind) -> void:
		observed[0] = room.process_mode
	main.dungeon.room_changed.connect(probe)

	var shell: RoomShell = room.shell
	var origin: Vector3 = room.global_position
	var door: Vector3 = origin + shell.door_center(direction) + Vector3(0.0, 0.2, 0.0)
	main.player.teleport_to(door,
		origin + Vector3(shell.width * 0.5, 0.2, shell.depth * 0.5))
	for i in 6:
		await get_tree().physics_frame
	await get_tree().process_frame
	if main.dungeon.room_changed.is_connected(probe):
		main.dungeon.room_changed.disconnect(probe)

	_expect("a real doorway overlap moves rooms from the physics callback",
		main.dungeon.current_cell != before,
		"(%s -> %s)" % [before, main.dungeon.current_cell])
	_expect("the retiring room is not disabled inside the physics callback",
		observed[0] == Node.PROCESS_MODE_INHERIT, "(observed %d)" % observed[0])
	# Leave the floor where the following checks expect it.
	main.dungeon.enter_room(start, -1)
	await _frames(2)


## Dressing must collide where it is drawn. The horse statue is authored metres
## from its own origin, so a box at the anchor used to leave an invisible wall on
## empty floor while the statue stood through the room; the table had no box at
## all, so the player walked through it.
func _check_prop_collision() -> void:
	print("\n-- prop collision --")
	for model in ["Table_Small", "Statue_Horse"]:
		# Prop placement is random and some seeds legitimately find no free spot
		# for a lone prop, so try a few until one is actually built and check that.
		var room: Room = null
		for attempt in 16:
			var candidate := (load("res://scenes/dungeon/room.tscn") as PackedScene).instantiate() as Room
			candidate.kind = Room.Kind.START
			candidate.size_cells = Vector2i(12, 9)
			candidate.doors = [Room.Dir.NORTH]
			candidate.prop_count_base = 1
			candidate.prop_count_step = 0
			candidate.kaykit_dressing = false
			candidate.prop_models = [model]
			candidate.rng.seed = 1000 + attempt
			candidate.position = Vector3(2000.0 if model == "Table_Small" else 2100.0, 0.0, 0.0)
			main.add_child(candidate)
			candidate.build()
			await _frames(1)
			if not candidate.find_children("Prop", "Node3D", true, false).is_empty():
				room = candidate
				break
			candidate.queue_free()
			await _frames(1)
		_expect("%s gets a prop pivot" % model, room != null)
		if room != null:
			var pivot: Node3D = room.find_children("Prop", "Node3D", true, false)[0]
			var visual := _mesh_bounds(pivot)
			var solid := _collider_bounds(pivot)
			_expect("%s is solid" % model, solid.size != Vector3.ZERO)
			_expect("%s collider sits on its mesh" % model,
				visual.size != Vector3.ZERO and solid.size != Vector3.ZERO
				and absf(solid.get_center().x - visual.get_center().x) < 0.2
				and absf(solid.get_center().z - visual.get_center().z) < 0.2
				and absf(solid.position.y - visual.position.y) < 0.2,
				"(mesh %s vs collider %s)" % [str(visual), str(solid)])
			_expect("%s stands on the floor" % model, absf(visual.position.y) < 0.15,
				"(base y=%.2f)" % visual.position.y)
			_expect("%s fits under the ceiling" % model, visual.end.y <= room.shell.wall_height,
				"(top %.2f vs %.2f)" % [visual.end.y, room.shell.wall_height])
		if room != null:
			room.queue_free()
		await _frames(2)


func _mesh_bounds(node: Node3D) -> AABB:
	var bounds := AABB()
	var first := true
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		if instance.mesh == null:
			continue
		var box: AABB = instance.global_transform * instance.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	return bounds


func _collider_bounds(node: Node3D) -> AABB:
	for child in node.find_children("*", "CollisionShape3D", true, false):
		var collision := child as CollisionShape3D
		if collision.shape is BoxShape3D:
			var size := (collision.shape as BoxShape3D).size
			return collision.global_transform * AABB(-size * 0.5, size)
	return AABB()


## Treasure and secret rooms hold a chest and no enemies, so nothing in them
## could ever report the last kill: their gates stayed shut behind an empty
## room and the player was locked in with no way out.
func _check_empty_rooms_open() -> void:
	print("\n-- empty rooms open --")
	var kinds := {
		"treasure": Room.Kind.TREASURE,
		"secret": Room.Kind.SECRET,
		"bench": Room.Kind.BENCH,
		"shop": Room.Kind.SHOP,
		"start": Room.Kind.START,
	}
	for label in kinds.keys():
		var room := (load("res://scenes/dungeon/room.tscn") as PackedScene).instantiate() as Room
		room.kind = int(kinds[label])
		room.size_cells = Vector2i(12, 9)
		room.doors = [Room.Dir.NORTH, Room.Dir.SOUTH]
		room.prop_count_base = 0
		room.kaykit_dressing = false
		room.player = main.player
		room.position = Vector3(3000.0, 0.0, 0.0)
		main.add_child(room)
		room.build()
		await _frames(2)
		_expect("a %s room has no fight" % label, room.content.enemies.is_empty(),
			"(%d enemies)" % room.content.enemies.size())
		_expect("a %s room's doors open without a kill" % label,
			room.find_children("DoorGate", "Node3D", true, false).is_empty(),
			"(%d gates)" % room.shell.door_blocks.size())
		room.queue_free()
		await _frames(1)


## Rooms are rebuilt on every visit, so the cleared state has to travel with
## them: walking back into a cleared room used to respawn its fight and put the
## barred gates back, which reads as a door that has locked behind you.
func _check_cleared_revisit() -> void:
	print("\n-- cleared rooms stay cleared --")
	GameState.floor_index = 0
	main.dungeon.build_floor(0, main.player)
	await _frames(3)
	var combat_cell := Vector2i(-1, -1)
	for cell in main.dungeon.kind_of.keys():
		if int(main.dungeon.kind_of[cell]) == Room.Kind.COMBAT:
			combat_cell = cell
			break
	_expect("revisit check needs a combat room", combat_cell.x >= 0)
	if combat_cell.x < 0:
		return
	main.dungeon.enter_room(combat_cell, -1)
	await _frames(4)
	var room: Room = main.dungeon.current_room
	_expect("a combat room starts locked behind its gates",
		not room.content.enemies.is_empty()
		and room.shell.door_blocks.size() == room.doors.size(),
		"(%d enemies, %d gates)" % [room.content.enemies.size(),
			room.shell.door_blocks.size()])
	var fitted := true
	var gate_detail := ""
	for gate in room.find_children("DoorGate", "Node3D", true, false):
		var bounds := _mesh_bounds(gate)
		# The arch bars are authored 3.4 m tall and floated a metre up; a gate has
		# to stand on the floor and fit inside the two-metre opening it closes.
		if absf(bounds.position.y) > 0.05 \
				or bounds.size.y > RoomShell.DOOR_GAP_HEIGHT + 0.05 \
				or bounds.size.x > RoomShell.DOOR_GAP_WIDTH + 0.05:
			fitted = false
			gate_detail += " %s" % str(bounds)
	_expect("door gates fill the opening from the floor up", fitted, gate_detail)
	room._set_cleared()
	await _frames(2)
	_expect("clearing a room removes its gate meshes",
		room.find_children("DoorGate", "Node3D", true, false).is_empty())

	var neighbour: Vector2i = combat_cell
	for direction in 4:
		var cell: Vector2i = combat_cell + Dungeon.DIRS[direction]
		if main.dungeon.plan.get("kinds", {}).has(cell):
			neighbour = cell
			break
	_expect("the cleared room has somewhere to walk to", neighbour != combat_cell)
	if neighbour == combat_cell:
		return
	main.dungeon.enter_room(neighbour, -1)
	await _frames(3)
	main.dungeon.enter_room(combat_cell, -1)
	await _frames(3)
	var revisit: Room = main.dungeon.current_room
	_expect("a cleared room does not respawn its fight", revisit.content.enemies.is_empty(),
		"(%d enemies)" % revisit.content.enemies.size())
	_expect("a cleared room's gates stay open",
		revisit.find_children("DoorGate", "Node3D", true, false).is_empty())
	main.dungeon.enter_room(main.dungeon.plan["start"], -1)
	await _frames(2)
	var revisited_hub: Room = main.dungeon.current_room
	_expect("the revisited hub keeps its printer",
		revisited_hub != null and revisited_hub.get_node_or_null("Printer") != null)
	_expect("the revisited hub keeps its shop",
		revisited_hub != null and revisited_hub.get_node_or_null("Shop") != null)


## Regression: the room that is being built shares the world origin with the room
## the player just left, so its doorway triggers saw the player still standing in
## the old doorway one step after the teleport. In a cleared room that phantom
## overlap fired the door and threw the player a whole room further on, which is
## why a revisited room could not be entered at all.
func _check_revisit_arrival() -> void:
	print("\n-- revisit arrival --")
	var start: Vector2i = main.dungeon.plan["start"]
	var doors: Array = main.dungeon.doors_for(start)
	_expect("start room has a door to revisit", not doors.is_empty())
	if doors.is_empty():
		return
	main.dungeon.enter_room(start, -1)
	await _frames(3)
	var direction: int = doors[0]
	var target: Vector2i = start + Dungeon.DIRS[direction]
	# Both rooms count as cleared, so every gate is open and the only thing that
	# can move the player is a door trigger.
	main.dungeon.cleared[start] = true
	main.dungeon.cleared[target] = true
	var room: Room = main.dungeon.current_room
	var doorway := Vector3(room.shell.door_center_x(), 0.2, room.shell.door_center_z())
	match direction:
		Room.Dir.NORTH:
			doorway.z = 0.8
		Room.Dir.SOUTH:
			doorway.z = room.shell.depth - 0.8
		Room.Dir.WEST:
			doorway.x = 0.8
		Room.Dir.EAST:
			doorway.x = room.shell.width - 0.8
	# Leave the player in the doorway for a frame, as a real walk out does.
	main.player.global_position = room.global_position + doorway
	await _frames(1)
	main.dungeon.enter_room(target, (direction + 2) % 4)
	await _frames(8)
	_expect("a cleared room does not bounce the player on arrival",
		main.dungeon.current_cell == target,
		"(arrived in %s, expected %s)" % [str(main.dungeon.current_cell), str(target)])
	main.dungeon.cleared.erase(start)
	main.dungeon.cleared.erase(target)
	main.dungeon.enter_room(start, -1)
	await _frames(2)


## The map used to freeze on the start room because nothing dirtied the control
## as the player moved, so it never agreed with the room on screen.
func _check_minimap() -> void:
	print("\n-- minimap --")
	var minimap: Control = main.hud.get_node("Minimap")
	_expect("minimap repaints itself while the run moves", minimap.is_processing())
	var start: Vector2i = main.dungeon.plan.get("start", Vector2i(-1, -1))
	main.dungeon.enter_room(start, -1)
	await _frames(2)
	_expect("minimap is bound to the live dungeon", minimap.get("dungeon") == main.dungeon)
	var shown: Dungeon = minimap.get("dungeon")
	_expect("minimap highlights the room you are standing in",
		shown != null and shown.current_cell == main.dungeon.current_cell)


## The hornet's rig floats around its flight centre, so the old floor-sized
## capsule left its hitbox a metre under the body and shots passed beneath it.
func _check_flying_hitbox() -> void:
	print("\n-- hornet hitbox --")
	var wasp := Enemy.spawn()
	wasp.configure("archer", 3, 1)
	wasp.target = main.player
	wasp.position = Vector3(0.0, 0.2, -40.0)
	main.world.add_child(wasp)
	await _frames(2)
	var body := wasp._model_bounds()
	var capsule := wasp._collision.shape as CapsuleShape3D
	var collider_center := wasp._collision.position.y
	_expect("hornet collider is fitted to the body it renders",
		capsule != null and absf(collider_center - body.get_center().y) < 0.35,
		"(capsule %.2f vs body %.2f)" % [collider_center, body.get_center().y])
	_expect("hornet collider reaches the top of the body",
		capsule != null and collider_center + capsule.height * 0.5 >= body.end.y - 0.4,
		"(top %.2f vs body %.2f)" % [collider_center + capsule.height * 0.5, body.end.y])
	_expect("a hovering rig keeps its altitude", wasp._flying and wasp.velocity.y == 0.0)
	wasp.queue_free()
	await _frames(2)


func _check_room_geometry() -> void:
	print("\n-- room geometry --")
	GameState.floor_index = 0
	main.dungeon.build_floor(0, main.player)
	await _frames(6)
	var room: Room = main.dungeon.current_room
	var aligned := true
	var details := ""
	for area in room.shell.door_areas:
		var direction := int(area.get_meta(&"direction", -1))
		# Independent expected value: the skipped wall index is the floor half of
		# the footprint, so its two-metre gap is centred one metre later.
		var expected := (float(int(room.size_cells.x / 2)) + 0.5) * 2.0 if direction == Room.Dir.NORTH or direction == Room.Dir.SOUTH else (float(int(room.size_cells.y / 2)) + 0.5) * 2.0
		var actual := area.global_position.x if direction == Room.Dir.NORTH or direction == Room.Dir.SOUTH else area.global_position.z
		if not is_equal_approx(actual, expected):
			aligned = false
			details += " dir %d %.2f!=%.2f" % [direction, actual, expected]
	_expect("door triggers are centred in their gaps", aligned, details)

	# The kit wall panel is 2.005 m tall, not half of the 5 m wall height. A two-
	# panel stack spaced by wall_height / 2 opened a 25 cm band at the floor and
	# two slots above it while the collider stayed a solid 5 m box. Measure the
	# built panels, not the constants: the shell has to start on the floor and
	# reach the ceiling for every wall height the tuning can carry.
	var wall_span: Vector2 = room.shell.wall_visual_span()
	_expect("wall panels cover the floor to the ceiling and fill door headers",
		absf(wall_span.x) < 0.02 and wall_span.y >= room.shell.wall_height - 0.01
			and room.shell.door_fillers_match(),
		"(panel rows %d x %.3f m, built y %.3f..%.3f, wall %.2f, door fillers %d/%d)" % [
			room.shell.wall_rows, room.shell.wall_panel_height,
			wall_span.x, wall_span.y, room.shell.wall_height,
			room.shell.door_filler_origins.size(), room.shell.door_areas.size()])

	# The safety net is a backstop; the threshold collision is what should make
	# this unreachable in normal play.
	main.player.global_position = Vector3(room.shell.width * 0.5, -5.0, room.shell.depth * 0.5)
	main.player.velocity = Vector3.ZERO
	for i in 4:
		await get_tree().physics_frame
	_expect("void fall recovers into the room", main.player.global_position.y > -1.0,
		"(y=%.2f)" % main.player.global_position.y)
	await _check_all_door_directions()

	var combat_cell := Vector2i(-1, -1)
	for cell in main.dungeon.kind_of.keys():
		if int(main.dungeon.kind_of[cell]) == Room.Kind.COMBAT:
			combat_cell = cell
			break
	_expect("a combat room exists", combat_cell.x >= 0)
	if combat_cell.x >= 0:
		var exits: Array = main.dungeon.doors_for(combat_cell)
		var entry_direction: int = int(exits[0]) if not exits.is_empty() else -1
		main.dungeon.enter_room(combat_cell, entry_direction)
		var combat_room: Room = main.dungeon.current_room
		# Read the production transition before a physics step: this is the exact
		# state a door trigger hands to the player, with the wave still at spawn.
		var entry_nearest := INF
		for enemy in combat_room.content.enemies:
			entry_nearest = minf(entry_nearest,
				(enemy as Node3D).global_position.distance_to(main.player.global_position))
			(enemy as Node).set_physics_process(false)
		_expect("entering a combat room leaves the landing clear of spawns",
			entry_nearest >= combat_room.shell.enemy_entry_clearance - 0.01,
			"(nearest %.2f m)" % entry_nearest)
		await _frames(6)
		_expect("combat room is populated", main.dungeon.current_room.content.enemies.size() > 0,
			"(%d enemies)" % main.dungeon.current_room.content.enemies.size())

	# A real input walk from two metres inside the gap, not a direct signal call.
	var start: Vector2i = main.dungeon.plan.get("start", Vector2i(-1, -1))
	main.dungeon.enter_room(start, -1)
	await _frames(3)
	room = main.dungeon.current_room
	_expect("start room has a door to walk through", not room.doors.is_empty())
	if not room.doors.is_empty():
		var direction: int = room.doors[0]
		var yaw := 0.0
		var start_position := Vector3.ZERO
		match direction:
			Room.Dir.NORTH:
				start_position = Vector3(room.shell.door_center_x(), 0.2, 2.0)
				yaw = 0.0
			Room.Dir.SOUTH:
				start_position = Vector3(room.shell.door_center_x(), 0.2, room.shell.depth - 2.0)
				yaw = PI
			Room.Dir.WEST:
				start_position = Vector3(2.0, 0.2, room.shell.door_center_z())
				yaw = PI * 0.5
			Room.Dir.EAST:
				start_position = Vector3(room.shell.width - 2.0, 0.2, room.shell.door_center_z())
				yaw = -PI * 0.5
		main.player.global_position = start_position
		main.player.rotation.y = yaw
		main.player.velocity = Vector3.ZERO
		var old_cell: Vector2i = main.dungeon.current_cell
		Input.action_press("move_forward")
		for i in 90:
			await get_tree().physics_frame
		Input.action_release("move_forward")
		_expect("walking through a doorway changes rooms", main.dungeon.current_cell != old_cell,
			"(%s -> %s)" % [str(old_cell), str(main.dungeon.current_cell)])
		_expect("door traversal keeps the player on the floor", main.player.global_position.y > -1.0,
			"(y=%.2f)" % main.player.global_position.y)


## The perimeter ring is the player's arrival safety net: enemies must never
## spawn in the wall band or inside a door's landing pocket. These are the
## tightest authored templates (11x9 with four or five props), all four doors,
## their own dressing and a full wave. Three fixed seeds keep the gate
## deterministic while still exercising more than one prop/enemy layout.
func _check_enemy_spawn_ring() -> void:
	print("\n-- enemy spawn safety --")
	var cases := [
		{"template": "stone_vault", "seed": 7},
		{"template": "crypt_ossuary", "seed": 19},
		{"template": "forge_pit", "seed": 31},
	]
	var rooms: Array[Room] = []
	for i in cases.size():
		var spec: Dictionary = cases[i]
		var room := (load("res://scenes/dungeon/room.tscn") as PackedScene).instantiate() as Room
		room.kind = Room.Kind.COMBAT
		room.zone = 0
		room.depth = 0
		var template := load("res://data/rooms/%s.tres" % spec["template"]) as RoomTemplate
		room.template = template
		room.size_cells = template.size_cells
		room.doors = [Room.Dir.NORTH, Room.Dir.EAST, Room.Dir.SOUTH, Room.Dir.WEST]
		room.kaykit_dressing = true
		room.combat_enemy_base = 12
		room.player = main.player
		room.rng.seed = int(spec["seed"])
		room.position = Vector3(2500.0 + i * 40.0, 0.0, 0.0)
		main.add_child(room)
		room.build()
		# The spatial-hash degree count must match the old all-pairs definition
		# exactly. This is the packer's ordering input, so a silent mismatch would
		# change every sparse-first placement.
		var candidates := room.shell._enemy_scan_candidates(0.0)
		var fast := room.shell._candidate_degrees(candidates, 2.0)
		var exact: Array[int] = []
		for ci in candidates.size():
			var degree := 0
			for cj in candidates.size():
				if candidates[ci].distance_squared_to(candidates[cj]) < 4.0:
					degree += 1
			exact.append(degree)
		_expect("packer degree set is exact (%s)" % spec["template"], fast == exact)
		# Freeze the wave before its first physics step: this check is about spawn
		# positions, and a chasing enemy would otherwise walk out of the sample.
		for enemy in room.content.enemies:
			(enemy as Node).set_physics_process(false)
		rooms.append(room)
	await _frames(1)

	var ring: float = rooms[0].shell.enemy_ring_band
	var landing: float = rooms[0].shell.enemy_entry_clearance
	var landings_excluded := true
	var boss_safe := true
	for room in rooms:
		var ring_breaches := 0
		var landing_breaches := 0
		for enemy in room.content.enemies:
			var local: Vector3 = (enemy as Node3D).global_position - room.global_position
			if local.x < ring - 0.01 or local.x > room.shell.width - ring + 0.01 \
					or local.z < ring - 0.01 or local.z > room.shell.depth - ring + 0.01:
				ring_breaches += 1
			for direction in room.doors:
				if local.distance_to(room.shell.arrival_position(direction)) < landing - 0.01:
					landing_breaches += 1
					break
		var template_id: StringName = room.template.id
		_expect("the full authored wave fits %s" % template_id,
			room.content.enemies.size() == 12,
			"(%d enemies)" % room.content.enemies.size())
		_expect("%s enemies never spawn inside the perimeter ring" % template_id,
			ring_breaches == 0, "(%d breach)" % ring_breaches)
		_expect("%s enemies never spawn on a doorway landing" % template_id,
			landing_breaches == 0, "(%d breach)" % landing_breaches)
		var packed_spacing: float = room.shell.last_enemy_spacing
		var spacing_ok := true
		for a in range(room.content.enemies.size()):
			for b in range(a + 1, room.content.enemies.size()):
				var first := room.content.enemies[a] as Node3D
				var second := room.content.enemies[b] as Node3D
				if first.global_position.distance_to(second.global_position) < packed_spacing - 0.01:
					spacing_ok = false
		_expect("%s enemies keep the packed spacing" % template_id, spacing_ok,
			"(spacing %.2f m)" % packed_spacing)
		var prop_clear := true
		for child in room.get_children():
			if not child is Node3D or child.name != "Prop":
				continue
			var prop_position: Vector3 = (child as Node3D).global_position - room.global_position
			prop_position.y = 0.0
			for enemy in room.content.enemies:
				var enemy_position: Vector3 = (enemy as Node3D).global_position - room.global_position
				enemy_position.y = 0.0
				if prop_position.distance_to(enemy_position) < RoomShell.SPAWN_CLEARANCE - 0.01:
					prop_clear = false
		_expect("%s enemies keep clear of kit props" % template_id, prop_clear)
		for direction in room.doors:
			if room.shell.is_enemy_spawn_safe(room.shell.arrival_position(direction)):
				landings_excluded = false
		if not room.shell.is_enemy_spawn_safe(room.shell.boss_spawn_position()):
			boss_safe = false
	_expect("every doorway landing is outside the spawn area", landings_excluded)
	_expect("every boss point obeys the safe-spawn policy", boss_safe)

	# Put the player on a real door landing and prove the nearest spawn is still
	# outside the landing pocket. Enemies are frozen, so this measures spawns.
	var sample_room: Room = rooms[0]
	sample_room.place_player(main.player, Room.Dir.SOUTH)
	await _frames(1)
	var arrival_breaches := 0
	for enemy in sample_room.content.enemies:
		if (enemy as Node3D).global_position.distance_to(main.player.global_position) < landing - 0.01:
			arrival_breaches += 1
	_expect("a door landing is clear of every enemy spawn", arrival_breaches == 0,
		"(%d breach)" % arrival_breaches)

	# A void fall in a fight must not recover into the centre of that fight.
	sample_room.place_player(main.player, -1)
	await _frames(1)
	var on_landing := false
	var flat_player: Vector3 = (main.player.global_position as Vector3) - sample_room.global_position
	flat_player.y = 0.0
	for direction in sample_room.doors:
		var flat_arrival: Vector3 = sample_room.shell.arrival_position(direction)
		flat_arrival.y = 0.0
		if flat_player.distance_to(flat_arrival) < 0.05:
			on_landing = true
	var recovery_breaches := 0
	for enemy in sample_room.content.enemies:
		if (enemy as Node3D).global_position.distance_to(main.player.global_position) < landing - 0.01:
			recovery_breaches += 1
	_expect("a combat-room fall recovery uses a doorway landing", on_landing)
	_expect("a combat-room fall recovery lands clear of every spawn", recovery_breaches == 0,
		"(%d breach)" % recovery_breaches)

	for test_room in rooms:
		test_room.queue_free()
	await _frames(2)
	main.dungeon.enter_room(main.dungeon.plan["start"], -1)
	await _frames(2)


## A standalone four-door room proves that every gap has a working trigger,
## not only the first direction returned by the current floor plan.
func _check_all_door_directions() -> void:
	var test_room := (load("res://scenes/dungeon/room.tscn") as PackedScene).instantiate() as Room
	test_room.kind = Room.Kind.START
	test_room.zone = 0
	test_room.depth = 2
	test_room.size_cells = Vector2i(12, 9)
	# A clean floor: this probe is about the four doorway triggers, and a random
	# prop ring could stand in the walking lane and hide a real regression.
	test_room.prop_count_base = 0
	test_room.kaykit_dressing = false
	test_room.doors = [Room.Dir.NORTH, Room.Dir.EAST, Room.Dir.SOUTH, Room.Dir.WEST]
	test_room.player = main.player
	# Off to the side: the live dungeon room is also at the origin, and its props
	# would stand in the walking lanes of this probe.
	test_room.position = Vector3(1000.0, 0.0, 0.0)
	main.add_child(test_room)
	test_room.build()
	await _frames(3)
	var heard: Array[int] = []
	test_room.door_requested.connect(func(direction: int) -> void: heard.append(direction))
	for direction in [Room.Dir.NORTH, Room.Dir.EAST, Room.Dir.SOUTH, Room.Dir.WEST]:
		test_room.place_player(main.player, direction)
		var yaw := 0.0
		match direction:
			Room.Dir.NORTH: yaw = 0.0
			Room.Dir.SOUTH: yaw = PI
			Room.Dir.WEST: yaw = PI * 0.5
			Room.Dir.EAST: yaw = -PI * 0.5
		main.player.rotation.y = yaw
		main.player.velocity = Vector3.ZERO
		var before := heard.size()
		Input.action_press("move_forward")
		# Arrival now starts 2.7 m back from the wall so a player cannot step
		# straight back into the doorway, so the walk needs a little longer.
		for i in 48:
			await get_tree().physics_frame
		Input.action_release("move_forward")
		_expect("door direction %d triggers from a real walk" % direction,
			heard.size() > before and heard.has(direction),
			"(heard %s)" % str(heard))
		_expect("door direction %d keeps the player above the void" % direction,
			main.player.global_position.y > -1.0,
			"(y=%.2f)" % main.player.global_position.y)
	test_room.queue_free()
	await _frames(2)
	# Put the live player back in the dungeon; the standalone test room is gone.
	main.dungeon.enter_room(main.dungeon.plan["start"], -1)
	await _frames(2)


## The single seed used by the main run cannot prove the floor-plan guarantee.
## Build the real Dungeon across several independent seeds and depths, then put
## the live run back where it was.
func _check_start_combat_seeds() -> void:
	var old_seed: int = GameState.seed_value
	var old_floor: int = GameState.floor_index
	var probe := Dungeon.new()
	main.add_child(probe)
	var misses := 0
	var built := 0
	for depth in [0, 1, 2, 3]:
		for seed in [101, 202, 404, 808]:
			GameState.seed_value = seed
			GameState.floor_index = depth
			probe.build_floor(depth, main.player)
			built += 1
			var start: Vector2i = probe.plan.get("start", Vector2i(-1, -1))
			if not probe._adjacent_combat(start):
				misses += 1
				printerr("    seed %d depth %d has no combat room beside start" % [seed, depth])
			if probe.current_room != null:
				probe.current_room.queue_free()
				probe.current_room = null
	probe.queue_free()
	GameState.seed_value = old_seed
	GameState.floor_index = old_floor
	await _frames(2)
	main.dungeon.enter_room(main.dungeon.plan["start"], -1)
	await _frames(2)
	_expect("first door is a fight across independent seeds and depths", misses == 0,
		"(%d/%d missed)" % [misses, built])


func _check_editor_preview() -> void:
	var preview := (load("res://scenes/dungeon/room.tscn") as PackedScene).instantiate() as Room
	main.add_child(preview)
	preview._build_editor_preview()
	await _frames(2)
	_expect("editor room preview builds a doorway", preview.shell.door_areas.size() >= 1,
		"(%d doors)" % preview.shell.door_areas.size())
	_expect("editor room preview includes the shell and dressing", preview.get_child_count() > 20,
		"(%d nodes)" % preview.get_child_count())
	preview.queue_free()
	await _frames(2)


func _check_room_template_zones() -> void:
	print("\n-- room templates: crypt and forge --")
	var old_floor := GameState.floor_index
	for floor_number in [2, 4]:
		GameState.floor_index = floor_number
		main.dungeon.build_floor(floor_number, main.player)
		await get_tree().process_frame
		var kinds: Dictionary = main.dungeon.plan.get("kinds", {})
		var entered := false
		for cell in kinds.keys():
			if int(kinds[cell]) == FloorplanGenerator.Kind.ROOM:
				main.dungeon.enter_room(cell, 0)
				entered = true
				break
		_expect("F-04 enters a normal room in zone %d" % GameState.zone_index(), entered)
		await get_tree().process_frame
		# A normal room is dressed by its zone template, unless the floor's one
		# authored blueprint claimed this cell: then the blueprint owns the space.
		var normal: Room = main.dungeon.current_room
		var dressed: bool = normal != null and normal.template != null \
			and normal.template.zone == GameState.zone_index()
		var authored: bool = normal != null and normal.blueprint != null
		_expect("F-04 zone %d uses a matching authored template" % GameState.zone_index(),
			entered and (dressed or authored),
			"(template %s, blueprint %s)" % [normal != null and normal.template != null,
				normal != null and normal.blueprint != null])
	GameState.floor_index = old_floor
	main.dungeon.build_floor(old_floor, main.player)
	await get_tree().process_frame
