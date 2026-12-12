extends Node
## Save/Continue proof. Every phase is a separate OS process, so the round trip
## genuinely crosses a restart rather than staying in memory:
##
##   godot --headless --path . res://tools/persistence_test.tscn -- --phase=save
##   godot --headless --path . res://tools/persistence_test.tscn -- --phase=load
##   godot --headless --path . res://tools/persistence_test.tscn -- --phase=corrupt
##   godot --headless --path . res://tools/persistence_test.tscn -- --phase=clear
##
## `save` plays to floor 2, mutates the run, saves and writes what it expects to
## find. `load` boots cold, presses Continue, and compares.

const EXPECTED_PATH := "user://persist_expected.json"
const SAVE_PATH := "user://gunprint_run.json"
const META_PATH := "user://gunprint_meta.json"

var checks := 0
var failures := 0
var phase := ""
var main: Node
var _guard := TestSaveGuard.new()


func _ready() -> void:
	_guard.backup()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--phase="):
			phase = arg.trim_prefix("--phase=")
	match phase:
		"save":
			await _phase_save()
		"load":
			await _phase_load()
		"corrupt":
			await _phase_corrupt()
		"clear":
			await _phase_clear()
		_:
			_fail_all("unknown phase '%s'" % phase)
	# The save phase is the fixture handoff: keep its checkpoint for `load`, but
	# restore the player's real meta immediately. Every other phase restores both.
	_guard.restore(phase == "save")
	print("=== persistence[%s]: %d checks, %d failures ===" % [phase, checks, failures])
	if failures > 0:
		printerr("PERSISTENCE FAILED (%s)" % phase)
	get_tree().quit(0 if failures == 0 else 1)


# ---------------------------------------------------------------- phases

func _phase_save() -> void:
	_reset_files()
	await _boot()
	_ok(not _menu_continue().visible, "no save: Continue is hidden")
	# The settings pane is glass, so the title furniture has to step aside or it
	# reads through the form. Checked here because no gated suite covers it.
	main.menu._toggle_settings()
	_ok(not (main.menu.get_node("Title") as Label).visible,
		"settings hides the wordmark behind the glass pane")
	main.menu._toggle_settings()
	_ok((main.menu.get_node("Title") as Label).visible,
		"closing settings brings the wordmark back")
	main._start_run(424242)
	await _settle()
	_ok(GameState.has_saved_run(), "run start writes a checkpoint")
	_ok(_on_disk().get("floor", -1) == 0, "checkpoint is for floor 1")

	# Advance a floor through the real transition path.
	await main._on_floor_cleared()
	await _settle()
	_ok(GameState.floor_index == 1, "floor advanced to 2 before saving (%d)" % GameState.floor_index)
	_ok(_on_disk().get("floor", -1) == 1, "floor transition rewrote the save")

	# Play on: damage, spend, unlock, print, and shoot a little.
	main.player.restore_state(63.0, 140.0)
	GameState.coins = 41
	GameState.filament = 77
	GameState.kills = 9
	GameState.rooms_cleared = 4
	# The heal row through the real counter: it must charge the first price, stay
	# on the shelf, and come back dearer. A flat price left it SOLD forever, which
	# is why this is asserted here rather than by calling register_heal() directly.
	main.player.restore_state(20.0, 140.0)
	GameState.coins = 200
	main.shop.open_shop()
	var first_price := GameState.heal_price()
	_ok(first_price == 12, "first heal costs the base price (%d)" % first_price)
	(main.shop.get_node("Buy1") as Button).pressed.emit()
	_ok(GameState.heals_bought == 1, "buying the heal recorded one purchase")
	_ok(GameState.coins == 200 - first_price, "the heal took its price in scrap (%d)" % GameState.coins)
	_ok(GameState.heal_price() == 20, "the next heal costs more (%d)" % GameState.heal_price())
	var heal_button := main.shop.get_node("Buy1") as Button
	_ok(heal_button.disabled and heal_button.text == "BUY",
		"the heal row greys out at full health rather than selling nothing")
	# Wounded again, at the new price: the row has to come back, not stay SOLD.
	main.player.restore_state(60.0, 140.0)
	main.shop.open_shop()
	heal_button = main.shop.get_node("Buy1") as Button
	_ok(not heal_button.disabled and heal_button.text == "BUY",
		"the heal row is buyable again once wounded (%s, %s)" % [heal_button.text, str(heal_button.disabled)])
	_ok((main.shop.get_node("Price1") as Label).text == "20",
		"the row shows the raised price (%s)" % (main.shop.get_node("Price1") as Label).text)
	main.shop.close_shop()
	# Two more purchases so the saved checkpoint carries a mid-ladder count.
	for i in 2:
		GameState.register_heal()
	GameState.unlock_part(&"full_auto")
	GameState.build.add(&"barrel_9mm_short", Vector2i(9, 0), true, &"abs")
	GameState.build.display_name = "Saved splicer"
	main.player.weapon.restore_ammo(7, 33)
	main._save_checkpoint()

	var data := {
		"seed": GameState.seed_value,
		"floor": GameState.floor_index,
		"health": main.player.health,
		"max_health": main.player.max_health,
		"coins": GameState.coins,
		"heals": GameState.heals_bought,
		"heal_price": GameState.heal_price(),
		"filament": GameState.filament,
		"kills": GameState.kills,
		"rooms_cleared": GameState.rooms_cleared,
		"magazine": main.player.weapon.magazine,
		"reserve": main.player.weapon.reserve,
		"blueprints": _string_list(GameState.blueprints),
		"build": GameState.build.to_dict(),
		"layout": _layout_sig(main.dungeon),
		"hub": "%d,%d" % [main.dungeon.hub_cell.x, main.dungeon.hub_cell.y],
		"state": int(main.state),
	}
	var file := FileAccess.open(EXPECTED_PATH, FileAccess.WRITE)
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	_ok(FileAccess.file_exists(EXPECTED_PATH), "expected-state file written")
	_ok(_layout_sig(main.dungeon).length() > 20, "layout signature is meaningful")


func _phase_load() -> void:
	var expected := _load_expected()
	if expected.is_empty():
		_fail_all("no expected-state file; run the save phase first")
		return
	await _boot()
	var button := _menu_continue()
	_ok(button.visible, "cold boot with a save: Continue is visible")
	_ok(not button.disabled, "cold boot with a save: Continue is enabled")
	_ok(GameState.has_saved_run(), "has_saved_run() sees the file from the previous process")

	# Press the real button, exactly as a player would.
	button.pressed.emit()
	await _settle()

	_ok(GameState.seed_value == int(expected["seed"]), "same seed")
	_ok(GameState.floor_index == int(expected["floor"]), "same floor (%d)" % GameState.floor_index)
	_ok(is_equal_approx(main.player.health, float(expected["health"])), "same health (%.1f)" % main.player.health)
	_ok(is_equal_approx(main.player.max_health, float(expected["max_health"])), "same max health")
	_ok(GameState.coins == int(expected["coins"]), "same coins (%d)" % GameState.coins)
	_ok(GameState.filament == int(expected["filament"]), "same filament (%d)" % GameState.filament)
	_ok(GameState.heals_bought == int(expected["heals"]), "same heals bought (%d)" % GameState.heals_bought)
	_ok(GameState.heal_price() == int(expected["heal_price"]),
		"heal price resumed at %d, not reset to the first-heal price" % GameState.heal_price())
	_ok(GameState.kills == int(expected["kills"]), "same kills")
	_ok(GameState.rooms_cleared == int(expected["rooms_cleared"]), "same rooms cleared")
	_ok(main.player.weapon.magazine == int(expected["magazine"]), "same magazine (%d)" % main.player.weapon.magazine)
	_ok(main.player.weapon.reserve == int(expected["reserve"]), "same reserve ammo")
	_ok(not main.menu.visible, "menu closed after Continue")
	_ok(main.hud.visible, "HUD visible after Continue")
	_ok(int(main.state) == int(expected["state"]), "main is back in the playing state")
	_ok(main.bench.visible == false and main.shop.visible == false, "no overlay opened by the resume")

	var unlocked := false
	for id in expected["blueprints"]:
		if not GameState.blueprints.has(StringName(str(id))):
			_fail_all("missing blueprint %s after load" % id)
			return
		if StringName(str(id)) == &"full_auto":
			unlocked = true
	_ok(unlocked, "purchased blueprint survived (%s)" % str(expected["blueprints"]))

	var build := GameState.build
	var expected_build: Dictionary = expected["build"]
	_ok(build != null and build.placements.size() == int(expected_build["placements"].size()),
		"build has the same part count (%d)" % (build.placements.size() if build != null else -1))
	var build_ok := true
	for index in int(expected_build["placements"].size()):
		var want: Dictionary = expected_build["placements"][index]
		var cell = want["cell"]
		if String(build.part_id_at(index)) != str(want["part"]):
			build_ok = false
		if build.cell_at(index) != Vector2i(int(cell[0]), int(cell[1])):
			build_ok = false
		if build.mirrored_at(index) != bool(want["mirrored"]):
			build_ok = false
	_ok(build_ok, "bench placements, cells and mirrors match")
	_ok(String(build.display_name) == String(expected_build["display_name"]), "build name matches")

	_ok(_layout_sig(main.dungeon) == String(expected["layout"]),
		"floor regenerated from its seed with the same layout")
	_ok(_layout_sig(main.dungeon).length() == String(expected["layout"]).length(), "layout size matches")
	_ok("%d,%d" % [main.dungeon.hub_cell.x, main.dungeon.hub_cell.y] == String(expected["hub"]),
		"same hub room on the resumed floor")

	# Audio volumes live in the meta file with the other options: write them,
	# wipe the in-memory copy, reload, and check both settings and live buses.
	GameState.settings["master"] = 0.33
	GameState.settings["music"] = 0.44
	GameState.settings["sfx"] = 0.0
	GameState.save_meta()
	for key in ["master", "music", "sfx"]:
		GameState.settings[key] = 1.0
	GameState.load_meta()
	_ok(is_equal_approx(float(GameState.settings["master"]), 0.33), "master volume survived save/load")
	_ok(is_equal_approx(float(GameState.settings["music"]), 0.44), "music volume survived save/load")
	_ok(is_equal_approx(float(GameState.settings["sfx"]), 0.0), "effects volume survived save/load")
	var sfx_bus := AudioServer.get_bus_index("SFX")
	var music_bus := AudioServer.get_bus_index("Music")
	var master_bus := AudioServer.get_bus_index("Master")
	_ok(sfx_bus >= 0 and AudioServer.is_bus_mute(sfx_bus), "a muted effects bus stays muted after load")
	_ok(music_bus >= 0 and is_equal_approx(AudioServer.get_bus_volume_db(music_bus), linear_to_db(0.44)),
		"music bus volume matches the saved setting")
	_ok(master_bus >= 0 and is_equal_approx(AudioServer.get_bus_volume_db(master_bus), linear_to_db(0.33)),
		"master bus volume matches the saved setting")
	var ambience_bus := AudioServer.get_bus_index("Ambience")
	_ok(ambience_bus >= 0 and not AudioServer.is_bus_mute(ambience_bus),
		"ambience stays audible while music is audible")
	GameState.settings["music"] = 0.0
	Sfx.apply_volumes()
	_ok(music_bus >= 0 and AudioServer.is_bus_mute(music_bus)
		and ambience_bus >= 0 and AudioServer.is_bus_mute(ambience_bus),
		"muting music also mutes the ambience bed")
	# Leave the machine's own settings as they were.
	GameState.settings["master"] = 0.85
	GameState.settings["music"] = 0.8
	GameState.settings["sfx"] = 0.9
	GameState.save_meta()

	# Frame pacing shares the meta file: a chosen cap, Unlimited, and an off
	# vsync must survive a cold restart, not just the in-memory dictionary.
	GameState.settings["fps_limit"] = 120
	GameState.settings["vsync"] = false
	GameState.save_meta()
	GameState.settings["fps_limit"] = DisplaySettings.FPS_LIMIT
	GameState.settings["vsync"] = true
	GameState.load_meta()
	_ok(int(GameState.settings["fps_limit"]) == 120, "chosen frame cap survived save/load")
	_ok(not bool(GameState.settings["vsync"]), "vsync choice survived save/load")
	GameState.settings["fps_limit"] = 0
	GameState.save_meta()
	GameState.settings["fps_limit"] = DisplaySettings.FPS_LIMIT
	GameState.load_meta()
	_ok(int(GameState.settings["fps_limit"]) == 0
		and DisplaySettings.fps_cap(0) == 0, "unlimited frame cap survived save/load")
	# Leave the machine's own settings as they were.
	GameState.settings["fps_limit"] = DisplaySettings.FPS_LIMIT
	GameState.settings["vsync"] = true
	GameState.save_meta()


func _phase_corrupt() -> void:
	_reset_files()
	var broken := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	broken.store_string("{ this is not json")
	broken.close()
	await _boot()
	_ok(not _menu_continue().visible, "garbage save: Continue hidden")
	_ok(not GameState.has_saved_run(), "garbage save: has_saved_run() false")
	main._continue_run()
	await _settle()
	_ok(int(main.state) == int(_play_state()), "garbage save: Continue falls back to a new run")
	_ok(GameState.floor_index == 0, "garbage save: fallback starts on floor 1")
	_ok(GameState.has_saved_run(), "garbage save: fallback overwrote it with a real run")

	# A save from an older build must be refused, not half-read.
	_reset_files()
	var old := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	old.store_string(JSON.stringify({"version": 1, "seed": 5, "floor": 3, "health": 50.0,
		"max_health": 100.0, "build": {"id": "x", "grid": [14, 6],
		"placements": [{"part": "barrel_9mm_short", "cell": [0, 0]}]}}))
	old.close()
	_ok(not GameState.has_saved_run(), "version 1 save is rejected")
	await _boot()
	_ok(not _menu_continue().visible, "version 1 save: Continue hidden")


func _phase_clear() -> void:
	_reset_files()
	await _boot()
	main._start_run(9090)
	await _settle()
	_ok(GameState.has_saved_run(), "fresh run has a save to clear")

	main._finish_run(false)
	await _settle()
	_ok(not GameState.has_saved_run(), "death clears the save")
	main._to_menu()
	await _settle()
	_ok(not _menu_continue().visible, "death: Continue hidden back at the menu")

	main._start_run(9091)
	await _settle()
	_ok(GameState.has_saved_run(), "second run saved again")
	main._finish_run(true)
	await _settle()
	_ok(not GameState.has_saved_run(), "win clears the save")
	main._to_menu()
	await _settle()
	_ok(not _menu_continue().visible, "win: Continue hidden back at the menu")

	# Abandoning from the pause menu must not leave a resumable ghost.
	main._start_run(9092)
	await _settle()
	_ok(GameState.has_saved_run(), "third run saved")
	main._to_menu()
	await _settle()
	_ok(not GameState.has_saved_run(), "abandoning clears the save")
	# The settings panel toggles button visibility; closing it must not conjure
	# a Continue for a run that no longer exists.
	main.menu._toggle_settings()
	main.menu._toggle_settings()
	await _settle()
	_ok(not _menu_continue().visible, "settings round trip does not resurrect Continue")


# ---------------------------------------------------------------- helpers

func _boot() -> void:
	main = load("res://game/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame


func _settle() -> void:
	for _i in 3:
		await get_tree().process_frame


func _play_state() -> int:
	return int(main.state)


func _menu_continue() -> Button:
	return main.menu.get_node("ContinueButton") as Button


func _on_disk() -> Dictionary:
	return GameState.peek_save()


func _reset_files() -> void:
	for path in [SAVE_PATH, EXPECTED_PATH]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _load_expected() -> Dictionary:
	if not FileAccess.file_exists(EXPECTED_PATH):
		return {}
	var file := FileAccess.open(EXPECTED_PATH, FileAccess.READ)
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed


## Stable fingerprint of a floor's generated plan: every room and its kind, plus
## the chosen bench cell.
func _layout_sig(dungeon: Node) -> String:
	var plan: Dictionary = dungeon.get("plan")
	var kinds = plan.get("kinds", {})
	if typeof(kinds) != TYPE_DICTIONARY:
		return ""
	var parts: Array[String] = []
	for cell in kinds.keys():
		parts.append("%s=%d" % [str(cell), int(kinds[cell])])
	parts.sort()
	return "|".join(parts)


func _string_list(values: Array[StringName]) -> Array:
	var out := []
	for value in values:
		out.append(String(value))
	return out


func _ok(condition: bool, label: String) -> void:
	checks += 1
	if condition:
		print("  PASS  %s" % label)
	else:
		failures += 1
		printerr("  FAIL  %s" % label)


func _fail_all(label: String) -> void:
	checks += 1
	failures += 1
	printerr("  FAIL  %s" % label)
