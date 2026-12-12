extends SceneTree
## Headless check for authored room blueprints.
##
## The resource loader catches syntax; this catches the quieter failure where a
## blueprint loads but places nothing, which would silently fall back to the
## procedural layout and make a hand-built room look like a bug.
##
## Run: godot --headless --path . --script res://tools/blueprint_check.gd

const ROOM_DIR := "res://data/room_blueprints"


func _init() -> void:
	var failures := 0
	if not DirAccess.dir_exists_absolute(ROOM_DIR):
		print("  FAIL  blueprint folder missing: %s" % ROOM_DIR)
		quit(1)
		return
	var files := DirAccess.get_files_at(ROOM_DIR)
	var checked := 0
	for file in files:
		if not file.ends_with(".tres"):
			continue
		checked += 1
		var path := ROOM_DIR + "/" + file
		# data/rooms also holds RoomTemplates (the per-zone prop pools). Only a
		# resource that declares itself a blueprint is checked here.
		var blueprint := load(path) as RoomBlueprint
		if blueprint == null:
			continue
		if blueprint.id.is_empty():
			failures += 1
			print("  FAIL  %s has no id" % file)
		var errors := blueprint.validate()
		for error in errors:
			failures += 1
			print("  FAIL  %s" % error)
		print("  ok    %s (%d platforms, %d placements, %d spawns)" % [file,
			blueprint.platforms.size(), blueprint.placements.size(),
			blueprint.enemy_spawns.size()])
	if checked == 0:
		failures += 1
		print("  FAIL  no blueprints found in %s" % ROOM_DIR)
	print("=== %d checks, %d failures ===" % [checked, failures])
	quit(0 if failures == 0 else 1)
