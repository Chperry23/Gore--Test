extends Node
## Headed proof that Continue works across a real quit and relaunch. Two separate
## windowed processes, screenshots of the menu and the resumed run:
##
##   godot --path . res://tools/persist_demo.tscn --resolution 1280x720 -- --phase=save
##   godot --path . res://tools/persist_demo.tscn --resolution 1280x720 -- --phase=load

const EXPECTED := "user://demo_expected.json"
const SHOTS := "res://screenshots/"

var phase := ""
var main: Node
var failures := 0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--phase="):
			phase = arg.trim_prefix("--phase=")
	match phase:
		"save":
			await _save_phase()
		"load":
			await _load_phase()
		"fresh":
			await _fresh_phase()
		_:
			printerr("  FAIL  unknown phase '%s'" % phase)
	print("=== demo[%s]: %d failures ===" % [phase, failures])
	get_tree().quit(0 if failures == 0 else 1)


func _save_phase() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://gunprint_run.json"))
	await _boot()
	main.menu.get_node("StartButton").pressed.emit()
	for _i in 4:
		await get_tree().process_frame
	print("  run started, seed %d floor %d" % [GameState.seed_value, GameState.floor_index])

	await main._on_floor_cleared()
	for _i in 4:
		await get_tree().process_frame
	# Play a little so the save has non-default numbers in it.
	main.player.restore_state(71.0, 100.0)
	GameState.coins = 38
	main.player.weapon.restore_ammo(5, 21)
	main._save_checkpoint()
	await _shot("10_floor2_before_quit")

	var data := {
		"seed": GameState.seed_value,
		"floor": GameState.floor_index,
		"health": main.player.health,
		"coins": GameState.coins,
		"magazine": main.player.weapon.magazine,
		"reserve": main.player.weapon.reserve,
		"hub": "%d,%d" % [main.dungeon.hub_cell.x, main.dungeon.hub_cell.y],
		"layout": _layout_sig(main.dungeon),
	}
	var file := FileAccess.open(EXPECTED, FileAccess.WRITE)
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	print("  saved floor %d hp %.0f coins %d" % [GameState.floor_index + 1, main.player.health, GameState.coins])
	# Quitting here is the point: the process ends with a save on disk.


func _load_phase() -> void:
	if not FileAccess.file_exists(EXPECTED):
		printerr("  FAIL  no demo save; run the save phase first")
		failures += 1
		return
	var file := FileAccess.open(EXPECTED, FileAccess.READ)
	var expected: Dictionary = JSON.parse_string(file.get_as_text())
	file.close()

	await _boot()
	var button := main.menu.get_node("ContinueButton") as Button
	_check(button.visible and not button.disabled, "relaunch shows an enabled Continue")
	await _shot("11_continue_menu")

	button.pressed.emit()
	for _i in 5:
		await get_tree().process_frame
	await _shot("12_continued_run")

	_check(GameState.seed_value == int(expected["seed"]), "same seed (%d)" % GameState.seed_value)
	_check(GameState.floor_index == int(expected["floor"]),
		"same floor (%d)" % (GameState.floor_index + 1))
	_check(is_equal_approx(main.player.health, float(expected["health"])),
		"same health (%.0f)" % main.player.health)
	_check(GameState.coins == int(expected["coins"]), "same coins (%d)" % GameState.coins)
	_check(main.player.weapon.magazine == int(expected["magazine"]), "same magazine")
	_check(main.player.weapon.reserve == int(expected["reserve"]), "same reserve")
	_check(_layout_sig(main.dungeon) == String(expected["layout"]), "same floor layout")
	_check("%d,%d" % [main.dungeon.hub_cell.x, main.dungeon.hub_cell.y] == String(expected["hub"]),
		"same hub room")
	_check(not main.menu.visible and main.hud.visible, "playing again, HUD up")

	# Quit cleanly from the resumed run, then the caller can inspect the save.
	main._to_menu()
	for _i in 2:
		await get_tree().process_frame
	_check(not GameState.has_saved_run(), "abandoning the resumed run clears the save")


## A player with no save at all: the menu must offer only START RUN.
func _fresh_phase() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://gunprint_run.json"))
	await _boot()
	var button := main.menu.get_node("ContinueButton") as Button
	_check(not GameState.has_saved_run(), "fresh profile has no save")
	_check(not button.visible, "fresh boot: Continue hidden")
	_check(main.menu.get_node("StartButton").visible, "fresh boot: START RUN offered")
	await _shot("13_fresh_menu")


func _boot() -> void:
	main = load("res://game/main.tscn").instantiate()
	add_child(main)
	for _i in 3:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png(SHOTS + name + ".png")
	print("  shot %s" % name)


func _layout_sig(dungeon: Node) -> String:
	var plan: Dictionary = dungeon.get("plan")
	var kinds = plan.get("kinds", {})
	var parts: Array[String] = []
	for cell in kinds.keys():
		parts.append("%s=%d" % [str(cell), int(kinds[cell])])
	parts.sort()
	return "|".join(parts)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  PASS  %s" % label)
	else:
		failures += 1
		printerr("  FAIL  %s" % label)
