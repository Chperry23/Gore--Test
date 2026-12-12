extends Node

## Windowed screenshot pass. Renders real frames and writes PNGs, because a
## headless run proves the logic and proves nothing about what the player sees.
##
##   godot --path . res://tools/visual_test.tscn
##
##   --frames=aa        write three AA comparison frames per preset to screenshots/aa/ and
##                      record 300-frame avg + p95 at the current preset
const OUT := "res://screenshots"
const _AA_DIR := "%s/aa" % OUT
var main: Node
var _guard := TestSaveGuard.new()
var _capture_failures := 0

## AA preset ladder. Godot 4.7 project AA settings are startup-only; runtime
## switching uses Viewport.msaa_3d / msaa_2d / screen_space_aa / use_taa /
## scaling_3d_scale. 2x MSAA is intentionally absent: on AMD Vulkan it breaks
## SSAO/SSIL/SSR/SDFGI (godot#108602), so the ladder never pairs 2x with
## screen-space AO.
const AA_PRESETS := {
	"low": {"msaa_3d": 0, "msaa_2d": 0, "ssao": false, "ssil": false, "taa": false, "ssaa": 1.0},
	"msaa4": {"msaa_3d": 2, "msaa_2d": 1, "ssao": false, "ssil": false, "taa": false, "ssaa": 1.0},
	"high": {"msaa_3d": 2, "msaa_2d": 1, "ssao": true, "ssil": true, "taa": false, "ssaa": 1.0},
	"ultra": {"msaa_3d": 2, "msaa_2d": 1, "ssao": true, "ssil": true, "taa": false, "ssaa": 1.25},
	"taa": {"msaa_3d": 2, "msaa_2d": 1, "ssao": true, "ssil": true, "taa": true, "ssaa": 1.0},
}


func _ready() -> void:
	_guard.backup()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	main = (load("res://game/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await get_tree().process_frame
	# Captures must be a real 1920x1080 framebuffer. A decorated window on a
	# 1080p desktop loses the title bar and letterboxes to 1848x1040, so the
	# harness asks for borderless explicitly instead of inheriting a saved mode.
	GameState.settings["display_mode"] = "borderless"
	GameState.settings["resolution"] = "1920x1080"
	# Captures must not inherit a saved quality or AA choice: the evidence set is
	# always the shipped High/4x-MSAA default.
	GameState.settings["quality"] = "high"
	GameState.settings["aa"] = "msaa4"
	# The evidence set is the shipped pacing default too; a player-chosen cap
	# must not decide what the capture harness measures.
	GameState.settings["fps_limit"] = DisplaySettings.FPS_LIMIT
	GameState.settings["vsync"] = true
	# The AA measurement needs an uncapped loop to time the renderer. Normal
	# captures use the shipped 83 cap, so the runtime assertion is deterministic.
	var aa_frames_arg := OS.get_cmdline_user_args().has("--frames=aa")
	# Capture-comparison seam only. Normal captures use the shipped 58 m range;
	# the 48 m pass is used to measure the superseding range change.
	DisplaySettings.range_floor = 48.0 if OS.get_cmdline_user_args().has("--range48") \
		else DisplaySettings.SHIPPED_RANGE
	DisplaySettings.apply(GameState.settings)
	if aa_frames_arg:
		Engine.max_fps = 0
	var expected_cap := 0 if aa_frames_arg else DisplaySettings.FPS_LIMIT
	if Engine.max_fps != expected_cap:
		printerr("[visual] frame cap is %d, expected %d" % [Engine.max_fps, expected_cap])
		_capture_failures += 1
	await get_tree().process_frame
	if aa_frames_arg:
		_ensure_aa_dir()
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		var preset_names := ["low", "msaa4", "high", "ultra", "taa"]
		for preset_name in preset_names:
			if not _apply_preset(preset_name):
				_capture_failures += 1
				continue
			_await_stable_frame()
			await _shot_aa("aa_%s_start" % preset_name)
			_look_at_room_feature()
			await _shot_aa("aa_%s_feature" % preset_name)
			_await_stable_frame()
			await _shot_aa("aa_%s_300avg" % preset_name)
			var avg := await _measure_300_frames()
			print("[visual] aa %s menu 300f avg=%.3f p50=%.3f p95=%.3f p99=%.3f ms draws=%.0f objects=%.0f prims=%.0f vram=%.1f MB" % [
				preset_name, avg.avg, avg.p50, avg.p95, avg.p99,
				avg.draw_calls, avg.objects, avg.primitives, avg.vram_mb])
		# Normal captures below are the shipped High/4x set, not the last AA
		# experiment. Restore the rendered state before starting the run.
		_apply_preset("high")
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
		Engine.max_fps = DisplaySettings.FPS_LIMIT
	else:
		await _shot("00_menu")
		main.menu._toggle_settings()
		await _frames(3)
		await _shot("00b_settings")
		main.menu._toggle_settings()
	main._start_run(20241130)
	await _frames(60)
	await _shot("01_start_room")
	var room: Room = main.dungeon.current_room

	# Show the room the player actually walks into, not a test-only population on
	# top of the safe start room.
	var combat_cell := Vector2i(-1, -1)
	for cell in main.dungeon.kind_of.keys():
		if int(main.dungeon.kind_of[cell]) == Room.Kind.COMBAT:
			combat_cell = cell
			break
	if combat_cell.x >= 0:
		main.dungeon.enter_room(combat_cell, -1)
		await _frames(10)
		room = main.dungeon.current_room
	else:
		room.content.spawn_enemies(3)
		await _frames(2)
	var forward: Vector3 = -main.player.global_transform.basis.z
	await _frames(12)
	await _shot("02_enemies")
	if not room.content.enemies.is_empty():
		(room.content.enemies[0] as Enemy).apply_status(12.0, 3.0, 6.0)
		await _frames(4)
		await _shot("02b_status")
	if not room.content.enemies.is_empty():
		var victim: Node3D = room.content.enemies[0]
		victim.take_damage(999.0, victim.global_position, forward)
	await _frames(8)
	await _shot("03_gore")

	# A focused floor still proves the merged blood-decal batch is visible, not
	# merely that a non-empty ArrayMesh exists in the smoke test.
	var stain_world: Vector3 = main.player.global_position + forward * 3.2
	stain_world.y = 0.0
	Gore.add_decal(room, stain_world, Color(0.68, 0.05, 0.04))
	var restore_look: Vector3 = main.player.global_position + forward * 4.0 + Vector3(0.0, 1.2, 0.0)
	main.player.look_at(stain_world + Vector3(0.0, 0.08, 0.0), Vector3.UP)
	await _frames(3)
	await _shot("03b_blood_decal")
	main.player.look_at(restore_look, Vector3.UP)

	# Hold the flash for the still: the screenshot harness spends a long frame
	# between calls, while the live effect lasts 0.12 s.
	var flash: MuzzleFlash = main.player.weapon._muzzle_flash
	flash.duration = 0.6

	# Stage the firing still at a readable range instead of letting the test
	# enemies crowd the lens while the camera settles.
	var shooters: Array = []
	for enemy in room.content.enemies:
		if enemy.is_alive():
			shooters.append(enemy)
	for i in shooters.size():
		var enemy: Node3D = shooters[i]
		var side: Vector3 = main.player.global_transform.basis.x * (float(i) - 1.0) * 2.0
		enemy.global_position = main.player.global_position + forward * 6.0 + side
	await _frames(2)
	main.player.weapon.try_fire()

	# Let the tracer leave the camera before the still; otherwise a point-blank
	# projectile cap fills the frame and reads as a giant impact polygon.
	for i in 3:
		await get_tree().physics_frame
	await _shot("04_firing")
	flash.duration = 0.12
	flash.cancel()

	# A close-up of the remaining floor detail and a real floor impact. The smoke
	# test proves the counts; this frame proves the player can still see and hit
	# floor detail at 1080p without the removed floating wall cards.
	var staged_detail := await _stage_ground_detail(room)
	if not staged_detail:
		_capture_failures += 1
		push_error("[visual] no floor Decal was available for the detail stills")

	GameState.unlock_part(&"handguard_long")
	main._open_bench()
	await _frames(6)
	await _shot("05_bench")
	if _press_palette(&"handguard_long"):
		main.bench._place_at(Vector2i(3, 3))
		await _frames(3)
		await _shot("05b_bench_20x8")

	# The 12ga is the plan's proof case: its own barrel and shell tube, not a
	# reskinned pistol. Show it in the same bench preview the player edits.
	var shotgun := BuildDef.new()
	shotgun.add(&"stock_brace", Vector2i(1, 2), false, &"pla_basic")
	shotgun.add(&"receiver_basic", Vector2i(3, 2), false, &"pla_basic")
	shotgun.add(&"fire_control_auto", Vector2i(3, 1), false, &"pla_basic")
	shotgun.add(&"feed_12ga", Vector2i(4, 0), false, &"pc_hightemp")
	shotgun.add(&"barrel_12ga", Vector2i(6, 2), false, &"pc_hightemp")
	shotgun.add(&"muzzle_comp", Vector2i(9, 2), false, &"pc_hightemp")
	main.bench.working = shotgun
	shotgun.display_name = "12ga Breacher"
	main.bench._name_edit.text = shotgun.display_name
	main.bench._recompute_grid()
	main.bench._validate()
	main.bench._refresh_preview()
	await _frames(4)
	await _shot("05c_bench_12ga")
	main._close_bench()

	# The print station is the loop's landmark; walk to the central hub and show
	# it in the world, not just through the overlay.
	main.dungeon.enter_room(main.dungeon.hub_cell, 0)
	await _frames(10)
	var printer: Node3D = main.dungeon.current_room.get_node_or_null("Printer")
	if printer != null:
		main.player.global_position = printer.global_position + Vector3(0, 0, 4.2)
		main.player.rotation = Vector3.ZERO
		var camera := main.player.get_node_or_null("Camera") as Node3D
		if camera != null:
			camera.rotation.x = 0.0
		await _frames(4)
		await _shot("05b_printer")
	GameState.add_coins(60)
	main._open_shop()
	await _frames(4)
	await _shot("06_shop")
	main._close_shop()
	var pause_event := InputEventKey.new()
	pause_event.physical_keycode = KEY_ESCAPE
	pause_event.pressed = true
	main._input(pause_event)
	await _frames(4)
	await _shot("22_pause")
	main._resume()
	main.state = main.State.DEAD
	main._finish_run(false)
	await _frames(6)
	await _shot("07_end_screen")
	GameState.ascension_level = 2
	main.end_screen.show_result(true, {
		"floors": 6, "rooms": 32, "kills": 81, "blueprints": 9,
		"filament": 54, "ascension": 2, "ascension_text": GameState.ascension_description(),
	})
	await _frames(4)
	await _shot("07b_ascension")

	# Boss check: build a boss floor and look the thing in the eye.
	main.menu.visible = false
	main.end_screen.visible = false
	main.hud.visible = true
	GameState.floor_index = 1
	main.dungeon.build_floor(1, main.player)
	var kinds: Dictionary = main.dungeon.plan.get("kinds", {})
	for cell in kinds.keys():
		if int(kinds[cell]) == FloorplanGenerator.Kind.BOSS:
			main.dungeon.enter_room(cell, 0)
			break
	await _frames(20)
	var boss: Node3D = null
	for child in main.dungeon.current_room.get_children():
		if child is Boss:
			boss = child
	if boss != null:
		main.player.look_at(Vector3(boss.global_position.x, main.player.global_position.y,
			boss.global_position.z), Vector3.UP)
	await _frames(6)
	await _shot("08_boss")
	var crypt_boss := await _show_boss(3)
	if crypt_boss != null:
		await _shot("08b_boss_crypt")
	var forge_boss := await _show_boss(5)
	if forge_boss != null:
		await _shot("08c_boss_forge")
	print("[visual] done")

	# This pass starts a real run and opens the real bench; do not leave the
	# player with a test checkpoint or a consumed one-time tip.
	_guard.restore()

	# Free the live scene before the renderer tears down: quitting with a loaded
	# gun and room leaves their meshes/materials as RID leaks at exit.
	print("[visual] capture failures=%d" % _capture_failures)
	print("[visual] freeing main, valid=", is_instance_valid(main))
	main.free()
	FxPool.clear()
	await get_tree().process_frame
	print("[visual] after free, valid=", is_instance_valid(main))

	# Let the renderer retire the freed instances before shutdown. Freeing nodes
	# and quitting in the same rendered frame leaves their RIDs in the render
	# graph, which Godot reports as leaked at exit.
	await RenderingServer.frame_post_draw
	DungeonKit.clear_mesh_cache()
	DungeonMaterials.clear_cache()
	Enemy.clear_material_cache()
	EnemyModels.clear_scene_cache()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_tree().quit(1 if _capture_failures > 0 else 0)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image.get_width() != 1920 or image.get_height() != 1080:
		_capture_failures += 1
		push_error("[visual] %s captured %s, expected 1920x1080" % [name, image.get_size()])
	var path := "%s/%s.png" % [OUT, name]
	var result := image.save_png(ProjectSettings.globalize_path(path))
	print("[visual] %s -> %s (%s) %s" % [name, path, error_string(result), image.get_size()])


func _ensure_aa_dir() -> void:
	var aa_dir := ProjectSettings.globalize_path(_AA_DIR)
	if DirAccess.dir_exists_absolute(aa_dir):
		DirAccess.remove_absolute(aa_dir)
	DirAccess.make_dir_recursive_absolute(aa_dir)


func _apply_preset(name: String) -> bool:
	var preset: Variant = AA_PRESETS.get(name)
	if preset == null:
		return false
	var viewport: Viewport = get_viewport()
	viewport.msaa_3d = preset["msaa_3d"]
	viewport.msaa_2d = preset["msaa_2d"]
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.use_taa = preset["taa"]
	viewport.scaling_3d_scale = preset["ssaa"]
	var env := get_viewport().world_3d.environment if get_viewport().world_3d != null else null
	if env != null:
		env.ssao_enabled = bool(preset["ssao"])
		env.ssil_enabled = bool(preset["ssil"])
	print("[visual] aa %s -> msaa3d=%d msaa2d=%d taa=%s ssaa=%.2f ssao=%s ssil=%s" % [
		name, preset["msaa_3d"], preset["msaa_2d"], preset["taa"], preset["ssaa"],
		preset["ssao"], preset["ssil"]])
	return true


func _await_stable_frame() -> void:
	for i in 3:
		await get_tree().process_frame


func _shot_aa(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image.get_width() != 1920 or image.get_height() != 1080:
		_capture_failures += 1
		push_error("[visual] aa %s captured %s, expected 1920x1080" % [name, image.get_size()])
	var aa_dir := ProjectSettings.globalize_path(_AA_DIR)
	var path := "%s/%s.png" % [aa_dir, name]
	var result := image.save_png(path)
	print("[visual] aa %s -> %s (%s) %s" % [name, path if result == OK else path, error_string(result), image.get_size()])


func _stage_ground_detail(room: Room) -> bool:
	if room == null or main.player == null or room.shell == null:
		return false
	var pool := room.get_node_or_null("Decals")
	if pool == null:
		return false
	var target: Decal = null
	for child in pool.get_children():
		if child is Decal and child.get_meta(&"decal_kind", &"") == &"grime":
			target = child as Decal
			break
	if target == null:
		return false
	var point := target.global_position
	# Put the camera between the decal and the room centre, then clamp it to
	# the shell footprint. Unlike a fixed world-axis offset, this cannot put
	# the visual-test camera through a wall when the chosen decal is near one.
	var shell := room.shell
	var center := Vector3(shell.width * 0.5, 0.0, shell.depth * 0.5)
	var toward_center := center - Vector3(point.x, 0.0, point.z)
	if toward_center.length_squared() < 0.25:
		toward_center = Vector3(0.0, 0.0, 1.0)
	var camera_point := Vector3(point.x, 0.0, point.z) + toward_center.normalized() * 2.8
	camera_point.x = clampf(camera_point.x, 1.5, shell.width - 1.5)
	camera_point.z = clampf(camera_point.z, 1.5, shell.depth - 1.5)
	main.player.global_position = camera_point
	main.player.look_at(Vector3(point.x, 0.0, point.z), Vector3.UP)
	# look_at sets yaw only; pitch owns the actual floor framing. Without this
	# the still points at the far wall even though the decal is underfoot.
	var eye := camera_point + Vector3(0.0, main.player._camera_eye, 0.0)
	main.player._pitch = atan2(point.y - eye.y,
		Vector2(point.x - eye.x, point.z - eye.z).length())
	# This is a surface-detail still, not a viewmodel still.
	main.player.weapon.visible = false
	await _frames(4)
	await _shot("04b_ground_detail")
	main.player.weapon._cooldown = 0.0
	if not main.player.weapon.try_fire():
		_capture_failures += 1
		push_error("[visual] floor-detail still could not fire")
	for i in 3:
		await get_tree().physics_frame
	await _shot("04c_ground_impact")
	main.player.weapon.visible = true
	main.player._pitch = 0.0
	return true


func _look_at_room_feature() -> void:
	if main == null or main.dungeon == null:
		return
	var room: Node = main.dungeon.current_room
	if room == null or room.get_node_or_null("shell") == null:
		return
	var feature: Node3D = room.get_node("shell") if room.has_node("shell") else room as Node3D
	if feature == null:
		return
	main.player.look_at(feature.global_position + Vector3(0.0, 1.2, 0.0), Vector3.UP)


func _measure_300_frames() -> Dictionary:
	# Discard warm-up frames: the first room frames include SDFGI convergence
	# and shader compilation, neither of which is steady-state gameplay.
	for i in 30:
		await get_tree().process_frame
	var times := PackedFloat32Array()
	for i in 300:
		var t0 := Time.get_ticks_usec()
		await get_tree().process_frame
		var t1 := Time.get_ticks_usec()
		times.append(float(t1 - t0) / 1000.0)
	var sorted := PackedFloat32Array(times)
	sorted.sort()
	var avg := 0.0
	for v in times:
		avg += v
	avg /= float(times.size())
	var p50 := sorted[clampi(int(sorted.size() * 0.50), 0, sorted.size() - 1)]
	var p95 := sorted[clampi(int(sorted.size() * 0.95), 0, sorted.size() - 1)]
	var p99 := sorted[clampi(int(sorted.size() * 0.99), 0, sorted.size() - 1)]
	return {
		"avg": avg, "p50": p50, "p95": p95, "p99": p99,
		"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"objects": Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		"primitives": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"vram_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
	}


func _press_palette(part_id: StringName) -> bool:
	for child in main.bench._palette.get_children():
		if child is Button and child.get_meta(&"part_id", &"") == part_id:
			(child as Button).pressed.emit()
			return true
	return false


func _show_boss(floor_index: int) -> Boss:
	GameState.floor_index = floor_index
	main.dungeon.build_floor(floor_index, main.player)
	var kinds: Dictionary = main.dungeon.plan.get("kinds", {})
	for cell in kinds.keys():
		if int(kinds[cell]) == FloorplanGenerator.Kind.BOSS:
			main.dungeon.enter_room(cell, 0)
			break
	await _frames(20)
	for child in main.dungeon.current_room.get_children():
		if child is Boss:
			var boss := child as Boss
			main.player.look_at(Vector3(boss.global_position.x, main.player.global_position.y,
				boss.global_position.z), Vector3.UP)
			await _frames(3)
			return boss
	return null
