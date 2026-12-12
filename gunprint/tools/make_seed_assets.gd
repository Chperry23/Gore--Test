extends SceneTree
## One-shot seed data generator for the P1 scaffold.
##
## Writes the starter .tres content (parts, filaments, blueprints, loot table,
## a build preset and two demo scenes) so that every value lives on disk and is
## editable in the inspector afterwards. Run with:
##   godot --headless --path . -s res://tools/make_seed_assets.gd
##
## This is a bootstrap, not a build step: once the files exist, editing them in
## the editor is the workflow. Part four (fire_control_auto.tres) is
## hand-authored on purpose, to prove data-only content works.

const PARTS := "res://data/parts"
const FILAMENTS := "res://data/filaments"
const BLUEPRINTS := "res://data/blueprints"
const LOOT := "res://data/loot"
const BUILDS := "res://data/builds"

var failures := 0


func _initialize() -> void:
	for path in [PARTS, FILAMENTS, BLUEPRINTS, LOOT, BUILDS]:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path))

	var receiver := _part("receiver_basic", "Standard Receiver", PartDef.PartClass.RECEIVER,
		Vector2i(3, 2), PartDef.ALL_FACES, &"", Vector3(0.15, 0.10, 0.045),
		{"handling": -0.10, "heat": 0.10}, 0.62, Color(0.55, 0.56, 0.60),
		"The frame everything else bolts to. Prints flat, no supports.")
	var barrel := _part("barrel_9mm_short", "9mm Barrel (Short)", PartDef.PartClass.BARREL,
		Vector2i(3, 1), PartDef.LEFT, &"9mm", Vector3(0.15, 0.03, 0.03),
		{"damage": 3.0, "velocity": 0.20, "spread": -0.05}, 0.28, Color(0.32, 0.33, 0.36),
		"Short barrel: fast to swing, poor at range.")
	var feed := _part("feed_9mm_mag", "9mm Stick Magazine", PartDef.PartClass.FEED,
		Vector2i(1, 2), PartDef.UP, &"9mm", Vector3(0.045, 0.10, 0.035),
		{"capacity": 20.0, "reload": -0.05}, 0.16, Color(0.40, 0.42, 0.45),
		"Straight box magazine. Prints as a tube plus a follower.")

	var filament_pla := _filament("pla_basic", "Basic PLA", 0.45, 0.30, 0.35, 1, 1.2, 0.02,
		Color(0.85, 0.85, 0.82), "Cheap and everywhere. Cracks when it gets hot.")
	var filament_petg := _filament("petg_carbon", "Carbon PETG", 0.70, 0.65, 0.20, 3, 2.0, 0.06,
		Color(0.18, 0.19, 0.21), "Stiff and heat-tolerant. Brittle under recoil.")
	var filament_tpu := _filament("tpu_rubber", "Rubberised TPU", 0.35, 0.20, 0.95, 2, 2.6, 0.10,
		Color(0.22, 0.30, 0.26), "Soaks recoil, slumps when it warms up.")

	var unlocked := [receiver, barrel, feed]
	for part in [receiver, barrel, feed]:
		_blueprint(part.id, true, "dungeon")
	_blueprint(&"fire_control_auto", false, "forge")

	var table := LootTableDef.new()
	table.id = &"parts_dungeon"
	table.entries = [
		{"part": &"barrel_9mm_short", "weight": 3.0, "min_floor": 0, "max_floor": 99},
		{"part": &"feed_9mm_mag", "weight": 3.0, "min_floor": 0, "max_floor": 99},
		{"part": &"fire_control_auto", "weight": 1.0, "min_floor": 2, "max_floor": 99},
	]
	_save(table, LOOT + "/parts_dungeon.tres")

	var preset := BuildDef.new()
	preset.id = &"preset_starter"
	preset.display_name = "Starter 9mm"
	preset.grid_width = 14
	preset.grid_height = 6
	preset.add(&"receiver_basic", Vector2i(0, 2), false, &"pla_basic")
	preset.add(&"fire_control_auto", Vector2i(0, 1), false, &"pla_basic")
	preset.add(&"feed_9mm_mag", Vector2i(1, 0), false, &"petg_carbon")
	preset.add(&"barrel_9mm_short", Vector2i(3, 2), false, &"petg_carbon")
	_save(preset, BUILDS + "/preset_starter.tres")

	_write_workbench_scene(preset, [receiver, barrel, feed, load(PARTS + "/fire_control_auto.tres")])

	print("[seed] done, %d failures" % failures)
	quit(0 if failures == 0 else 1)


func _part(id: StringName, name: String, klass: int, footprint: Vector2i, faces: int,
		caliber: StringName, size: Vector3, stats: Dictionary, mass: float,
		tint: Color, description: String) -> PartDef:
	var part := PartDef.new()
	part.id = id
	part.display_name = name
	part.part_class = klass
	part.footprint = footprint
	part.connect_faces = faces
	part.caliber = caliber
	part.stat_mods = stats
	part.mass_kg = mass
	part.description = description
	part.poly_budget = 240
	_save(part, "%s/%s.tres" % [PARTS, id])
	return part


func _filament(id: StringName, name: String, strength: float, heat: float, flex: float,
		cost: int, seconds: float, failure: float, tint: Color, description: String) -> FilamentDef:
	var filament := FilamentDef.new()
	filament.id = id
	filament.display_name = name
	filament.strength = strength
	filament.heat = heat
	filament.flex = flex
	filament.cost_per_cell = cost
	filament.print_seconds_per_cell = seconds
	filament.failure_chance = failure
	filament.tint = tint
	filament.description = description
	_save(filament, "%s/%s.tres" % [FILAMENTS, id])
	return filament


func _blueprint(part_id: StringName, unlocked: bool, zone: StringName) -> void:
	var blueprint := BlueprintDef.new()
	blueprint.part_id = part_id
	blueprint.unlocked_by_default = unlocked
	blueprint.zone = zone
	_save(blueprint, "%s/%s.tres" % [BLUEPRINTS, part_id])


func _save(resource: Resource, path: String) -> void:
	var result := ResourceSaver.save(resource, path)
	if result != OK:
		failures += 1
		printerr("[seed] FAILED %s: %s" % [path, error_string(result)])
	else:
		print("[seed] wrote %s" % path)


func _write_workbench_scene(preset: BuildDef, catalog: Array) -> void:
	var workbench := GunWorkbench.new()
	workbench.name = "GunWorkbench"
	workbench.build = preset
	var typed: Array[PartDef] = []
	for part in catalog:
		if part is PartDef:
			typed.append(part)
	workbench.catalog = typed
	workbench.preset_path = BUILDS + "/preset_starter.tres"
	var packed := PackedScene.new()
	var result := packed.pack(workbench)
	if result != OK:
		failures += 1
		printerr("[seed] pack failed: %s" % error_string(result))
		return
	_save(packed, "res://workbench/gun_workbench_demo.tscn")
	workbench.free()

	var floorplan := FloorplanGenerator.new()
	floorplan.name = "FloorplanGenerator"
	floorplan.seed_value = 1
	floorplan.depth = 3
	var packed_floor := PackedScene.new()
	if packed_floor.pack(floorplan) != OK:
		failures += 1
		printerr("[seed] floorplan pack failed")
		return
	_save(packed_floor, "res://levels/floorplan/floorplan_demo.tscn")
	floorplan.free()
