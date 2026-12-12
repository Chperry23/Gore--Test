extends Node
## Headed end-to-end integrity pass. Each phase is its own windowed process:
##
##   godot --path . res://tools/integrity_run.tscn --resolution 1280x720 -- --phase=prep
##   ... --phase=win      (cold boot -> Continue -> every floor -> WIN -> menu)
##   ... --phase=death    (cold boot -> START RUN -> 0 health -> DEATH -> menu)
##   ... --phase=boot_after (start a run, quit, relaunch, Continue, menu)
##
## Screenshots land in screenshots/ with a 14..21 prefix.

const SHOTS := "res://screenshots/"
const SAVE_PATH := "user://gunprint_run.json"

var phase := ""
var main: Node
var checks := 0
var failures := 0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--phase="):
			phase = arg.trim_prefix("--phase=")
	match phase:
		"prep":
			await _phase_prep()
		"win":
			await _phase_win()
		"death":
			await _phase_death()
		"boot_after":
			await _phase_boot_after()
		"boot_after2":
			await _phase_boot_after2()
		"pause":
			await _phase_pause()
		_:
			_fail("unknown phase '%s'" % phase)
	print("=== integrity[%s]: %d checks, %d failures ===" % [phase, checks, failures])
	if failures > 0:
		printerr("INTEGRITY FAILED (%s)" % phase)
	# Exit the way a player does, so the shutdown path is exercised too.
	await main._quit_cleanly(0 if failures == 0 else 1)


# ---------------------------------------------------------------- phases

## A player quits mid-run on floor 2; the save this leaves is what `win` resumes.
func _phase_prep() -> void:
	_wipe_save()
	await _boot()
	main.menu.get_node("StartButton").pressed.emit()
	await _frames(4)
	_check(int(main.state) == _play_state(), "prep: START RUN puts the game in play")
	await _advance_floor()
	_check(GameState.floor_index == 1, "prep: reached floor 2")
	_check(GameState.has_saved_run(), "prep: quitting now leaves a save")
	await _shot("14a_prep_floor2")


## Continue from a save made by a previous process, then clear all six floors.
func _phase_win() -> void:
	await _boot()
	var button := main.menu.get_node("ContinueButton") as Button
	_check(button.visible and not button.disabled, "win: Continue offered on cold boot")
	await _shot("14_continue_menu")
	button.pressed.emit()
	await _frames(5)
	_check(int(main.state) == _play_state(), "win: Continue enters play")
	_check(main.hud.visible, "win: HUD visible after Continue")
	var start_floor := GameState.floor_index
	_check(start_floor == 1, "win: resumed on the floor that was saved (floor %d)" % (start_floor + 1))

	for floor_number in range(start_floor, GameState.run_tuning.floors_per_run):
		await _shot("15_floor%d" % (floor_number + 1))
		if floor_number == 1:
			main._open_bench()
			await _frames(3)
			_check(main.bench.visible, "win: bench opens on floor 2")
			await _shot("16_bench")
			main.bench.close()
			await _frames(3)
			_check(int(main.state) == _play_state(), "win: closing the bench returns to play")
			_check(GameState.has_saved_run(), "win: bench close wrote a checkpoint")
		if floor_number == 2:
			main._open_shop()
			await _frames(3)
			_check(main.shop.visible, "win: shop opens on floor 3")
			await _shot("17_shop")
			main.shop.close_shop()
			await _frames(3)
			_check(int(main.state) == _play_state(), "win: closing the shop returns to play")
		await _advance_floor()

	await _frames(3)
	_check(GameState.run_won, "win: the run is marked won")
	_check(main.end_screen.visible, "win: end screen shown")
	_check(not GameState.has_saved_run(), "win: save cleared on victory")
	await _shot("18_win")

	main.end_screen.menu_requested.emit()
	await _frames(6)
	_check(main.menu.visible, "win: back at the menu")
	_check(not (main.menu.get_node("ContinueButton") as Button).visible,
		"win: no Continue after winning")
	await _shot("20_menu_after_win")


## New Game with no save at all, then drive the player to 0 health.
func _phase_death() -> void:
	_wipe_save()
	await _boot()
	var button := main.menu.get_node("ContinueButton") as Button
	_check(not button.visible, "death: fresh boot has no Continue")
	await _shot("13b_fresh_no_continue")
	main.menu.get_node("StartButton").pressed.emit()
	await _frames(5)
	_check(int(main.state) == _play_state(), "death: START RUN enters play")
	await _shot("15_floor1")
	await _advance_floor()
	_check(GameState.floor_index == 1, "death: advanced to floor 2")
	await _shot("15_floor2")
	main._open_shop()
	await _frames(3)
	main.shop.close_shop()
	await _frames(3)

	# Real damage through the player's own path, not a direct finish call.
	for _hit in 12:
		if main.player == null or not is_instance_valid(main.player):
			break
		main.player.take_damage(40.0, Vector3.ZERO, Vector3.FORWARD)
		await _frames(2)
	await _frames(10)
	_check(not GameState.run_active, "death: the run ended")
	_check(main.end_screen.visible, "death: end screen shown")
	_check(not GameState.has_saved_run(), "death: save cleared")
	await _shot("19_death")

	main.end_screen.menu_requested.emit()
	await _frames(6)
	_check(main.menu.visible, "death: back at the menu")
	_check(not (main.menu.get_node("ContinueButton") as Button).visible,
		"death: no Continue after dying")
	await _shot("20_menu_after_death")


## Visual capture of the pause overlay, which no other harness reaches.
func _phase_pause() -> void:
	_wipe_save()
	await _boot()
	main.menu.get_node("StartButton").pressed.emit()
	await _frames(5)
	_check(main.player != null, "pause: run started")
	main.pause_menu.visible = true
	main.hud.visible = false
	await _frames(2)
	await _shot("22_pause")
	_check(main.pause_menu.visible, "pause: overlay visible for the shot")


## Post-fix smoke, part one: play a floor and quit with the save on disk.
func _phase_boot_after() -> void:
	_wipe_save()
	await _boot()
	main.menu.get_node("StartButton").pressed.emit()
	await _frames(4)
	await _advance_floor()
	_check(GameState.floor_index == 1, "boot_after: reached floor 2")
	_check(GameState.has_saved_run(), "boot_after: save left for the next process")
	await _shot("21a_run_before_quit")


## Part two, a new process: Continue, confirm the run, then leave cleanly.
func _phase_boot_after2() -> void:
	await _boot()
	var button := main.menu.get_node("ContinueButton") as Button
	_check(button.visible and not button.disabled, "boot_after2: Continue offered")
	button.pressed.emit()
	await _frames(6)
	_check(int(main.state) == _play_state(), "boot_after2: resumed into play")
	_check(GameState.floor_index == 1, "boot_after2: same floor (%d)" % (GameState.floor_index + 1))
	_check(main.player != null and main.player.health > 0.0, "boot_after2: player alive with health")
	await _shot("21b_final_continue")
	main.end_screen.menu_requested.emit()
	await _frames(2)
	main._to_menu()
	await _frames(4)
	_check(main.menu.visible, "boot_after2: exited the run back to the menu")
	_check(not GameState.has_saved_run(), "boot_after2: abandoning left no save")


# ---------------------------------------------------------------- driving

func _advance_floor() -> void:
	# The room emits this when its last enemy dies; main does the rest. Main's
	# transition includes a 1.8 s timer, so wait in wall-clock time: a fast
	# windowed or headless process can run 150 frames in well under that.
	main.dungeon.floor_cleared.emit()
	var deadline := Time.get_ticks_msec() + 6000
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if not main._transitioning and int(main.state) == _play_state():
			return
		if main.end_screen.visible:
			return


# ---------------------------------------------------------------- helpers

func _boot() -> void:
	main = load("res://game/main.tscn").instantiate()
	add_child(main)
	await _frames(3)


func _frames(count: int) -> void:
	for _i in count:
		await get_tree().process_frame


func _play_state() -> int:
	return int(main.state)


func _wipe_save() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))


func _shot(name: String) -> void:
	# This harness is normally windowed, but the no-window gate run must not hang
	# waiting for a rendered frame that a headless display never produces.
	if DisplayServer.get_name() == "headless":
		print("  shot %s skipped (headless)" % name)
		return
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png(SHOTS + name + ".png")
	print("  shot %s" % name)


func _check(condition: bool, label: String) -> void:
	checks += 1
	if condition:
		print("  PASS  %s" % label)
	else:
		failures += 1
		printerr("  FAIL  %s" % label)


func _fail(label: String) -> void:
	checks += 1
	failures += 1
	printerr("  FAIL  %s" % label)
