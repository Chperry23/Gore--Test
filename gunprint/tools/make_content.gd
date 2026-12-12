extends SceneTree
## Adds the rest of the launch part list as pure data.
##
##   godot --headless --path . -s res://tools/make_content.gd
##
## Idempotent: existing ids are skipped, so running it twice changes nothing.
## Every part here obeys docs/02: footprint <= 6 cells, directional connect
## faces, and any barrel declares a caliber.

const PARTS := "res://data/parts"
const FILAMENTS := "res://data/filaments"
const BLUEPRINTS := "res://data/blueprints"
const LOOT := "res://data/loot"

var failures := 0


func _initialize() -> void:
	for path in [PARTS, FILAMENTS, BLUEPRINTS, LOOT]:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path))

	# Receivers
	_part("receiver_compact", "Compact Receiver", PartDef.PartClass.RECEIVER, Vector2i(2, 2),
		PartDef.ALL_FACES, &"", Vector3(0.10, 0.10, 0.045),
		{"handling": 0.10, "damage": -1.5, "capacity": -2.0}, 0.42,
		Color(0.60, 0.62, 0.66), "Half the frame, twice the hands. Fast to swing, light on rounds.", 0)

	# Barrels
	_part("barrel_9mm_long", "9mm Barrel (Long)", PartDef.PartClass.BARREL, Vector2i(5, 1),
		PartDef.LEFT, &"9mm", Vector3(0.25, 0.03, 0.03),
		{"damage": 4.0, "velocity": 0.35, "spread": -0.15, "handling": -0.12}, 0.40,
		Color(0.33, 0.35, 0.39), "Reaches out. Slower to bring around, and it shows.", 1)
	_part("barrel_45", ".45 Barrel", PartDef.PartClass.BARREL, Vector2i(3, 1),
		PartDef.LEFT, &".45", Vector3(0.15, 0.04, 0.035),
		{"damage": 6.0, "velocity": 0.05, "recoil": 0.010}, 0.34,
		Color(0.40, 0.33, 0.30), "Fat rounds. Everything in front of it notices.", 2)
	_part("barrel_12ga", "12ga Barrel", PartDef.PartClass.BARREL, Vector2i(3, 1),
		PartDef.LEFT, &"12ga", Vector3(0.15, 0.05, 0.05),
		{"damage": 2.0, "velocity": -0.20, "spread": 2.5, "recoil": 0.020, "heat": 0.12}, 0.46,
		Color(0.36, 0.28, 0.24), "Six pellets, one promise: nothing survives the doorway.", 3)

	# Feeds
	_part("feed_45", ".45 Magazine", PartDef.PartClass.FEED, Vector2i(1, 2),
		PartDef.UP, &".45", Vector3(0.05, 0.10, 0.038),
		{"capacity": 16.0, "reload": 0.10}, 0.18,
		Color(0.42, 0.44, 0.40), "Eight fat rounds, and you will count every one.", 1)
	_part("feed_12ga", "12ga Shell Tube", PartDef.PartClass.FEED, Vector2i(3, 1),
		PartDef.UP, &"12ga", Vector3(0.15, 0.05, 0.045),
		{"capacity": 18.0, "reload": 0.25}, 0.26,
		Color(0.38, 0.36, 0.30), "Eighteen shells in a tube under the barrel. Reloading is a commitment.", 2)
	_part("feed_9mm_drum", "9mm Drum Magazine", PartDef.PartClass.FEED, Vector2i(2, 2),
		PartDef.UP, &"9mm", Vector3(0.10, 0.10, 0.05),
		{"capacity": 24.0, "reload": 0.30, "handling": -0.15}, 0.34,
		Color(0.44, 0.46, 0.42), "Twenty-four rounds and the balance of a bag of hammers.", 2)

	# Fire control
	_part("fire_control_match", "Match Trigger", PartDef.PartClass.FIRE_CONTROL, Vector2i(1, 1),
		PartDef.UP, &"", Vector3(0.05, 0.05, 0.036),
		{"fire_rate": -1.4, "damage": 2.0, "spread": -0.2, "recoil": -0.004}, 0.10,
		Color(0.70, 0.52, 0.30), "Slow, clean break. Rewards the player who aims.", 2)

	# Muzzle and furniture
	_part("muzzle_comp", "Compensator", PartDef.PartClass.MUZZLE, Vector2i(1, 1),
		PartDef.LEFT, &"", Vector3(0.05, 0.035, 0.035),
		{"recoil": -0.010, "spread": -0.25}, 0.08,
		Color(0.30, 0.36, 0.42), "Pushes the muzzle down. Makes the room louder.", 1)
	_part("stock_brace", "Wire Brace", PartDef.PartClass.STOCK, Vector2i(2, 1),
		PartDef.RIGHT, &"", Vector3(0.10, 0.05, 0.03),
		{"recoil": -0.012, "handling": 0.12}, 0.22,
		Color(0.55, 0.46, 0.34), "Two rods and a prayer. It works better than it looks.", 1)
	_part("grip_angled", "Angled Grip", PartDef.PartClass.GRIP, Vector2i(1, 1),
		PartDef.UP, &"", Vector3(0.04, 0.05, 0.032),
		{"handling": 0.14, "recoil": -0.004}, 0.07,
		Color(0.60, 0.52, 0.38), "Prints in two minutes. Changes the whole gun.", 0)
	_part("optic_ring", "Ring Sight", PartDef.PartClass.OPTIC, Vector2i(1, 1),
		PartDef.DOWN, &"", Vector3(0.035, 0.04, 0.030),
		{"spread": -0.45, "handling": 0.05}, 0.05,
		Color(0.78, 0.72, 0.34), "A ring and a post. Suddenly you can hit things.", 1)
	_part("handguard_long", "Long Handguard", PartDef.PartClass.HANDGUARD, Vector2i(3, 1),
		PartDef.LEFT | PartDef.RIGHT, &"", Vector3(0.15, 0.05, 0.045),
		{"spread": -0.30, "handling": -0.06}, 0.26,
		Color(0.52, 0.44, 0.60), "Extends the frame and steadies the barrel. The answer to 'can I build bigger'.", 1)

	# Filaments: trade-offs, never a ladder (D-06).
	_filament("abs_cheap", "Scrap ABS", 0.30, 0.20, 0.40, 1, 1.0, 0.12,
		Color(0.72, 0.66, 0.55), "Recycled, unpredictable, nearly free. Expect failures.")
	_filament("nylon_glass", "Glass Nylon", 0.85, 0.60, 0.25, 4, 2.4, 0.08,
		Color(0.80, 0.78, 0.70), "Tough as anything you can print. Costly and slow.")
	_filament("pc_hightemp", "Polycarbonate", 0.60, 0.95, 0.30, 5, 3.0, 0.05,
		Color(0.55, 0.60, 0.66), "Laughs at heat. Brittle if you drop it.")

	_blueprints()
	_loot_table()
	print("[content] done, %d failures" % failures)
	quit(0 if failures == 0 else 1)


func _part(id: StringName, name: String, klass: int, footprint: Vector2i, faces: int,
		caliber: StringName, size: Vector3, stats: Dictionary, mass: float,
		tint: Color, description: String, min_floor: int) -> void:
	var path := "%s/%s.tres" % [PARTS, id]
	if FileAccess.file_exists(path):
		print("[content] skip existing %s" % id)
		return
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
	_save(part, path)
	part.set_meta(&"min_floor", min_floor)


func _filament(id: StringName, name: String, strength: float, heat: float, flex: float,
		cost: int, seconds: float, failure: float, tint: Color, description: String) -> void:
	var path := "%s/%s.tres" % [FILAMENTS, id]
	if FileAccess.file_exists(path):
		return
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
	_save(filament, path)


func _blueprints() -> void:
	var dir := DirAccess.open(PARTS)
	if dir == null:
		return
	for file in dir.get_files():
		if not file.ends_with(".tres"):
			continue
		var part := ResourceLoader.load(PARTS + "/" + file) as PartDef
		if part == null:
			continue
		var path := "%s/%s.tres" % [BLUEPRINTS, part.id]
		if FileAccess.file_exists(path):
			continue
		var blueprint := BlueprintDef.new()
		blueprint.part_id = part.id
		blueprint.unlocked_by_default = false
		blueprint.zone = &"dungeon"
		_save(blueprint, path)


func _loot_table() -> void:
	var table := LootTableDef.new()
	table.id = &"parts_dungeon"
	var gates := {
		&"barrel_9mm_short": 0, &"feed_9mm_mag": 0, &"grip_angled": 0,
		&"fire_control_auto": 1, &"muzzle_comp": 1, &"stock_brace": 1,
		&"barrel_9mm_long": 1, &"optic_ring": 1, &"handguard_long": 1,
		&"barrel_45": 2, &"feed_45": 2, &"receiver_compact": 2,
		&"fire_control_match": 2, &"feed_9mm_drum": 2,
		&"barrel_12ga": 3, &"feed_12ga": 3,
		# Free-pack content. Pistol parts join the early pool; rifle kits and
		# the launcher wait until the player has a receiver that can carry them.
		&"barrel_pistol_long": 1, &"feed_pistol_long": 1,
		&"feed_revolver": 2, &"handguard_short": 1, &"grip_rifle": 1,
		&"receiver_large": 2, &"barrel_rifle": 2, &"feed_rifle": 2,
		&"feed_rifle_short": 3, &"stock_rifle": 2,
		&"barrel_rifle_heavy": 3, &"receiver_xlarge": 3, &"barrel_rpg": 3,
		&"feed_12ga_ext": 2,
	}
	for part_id in gates.keys():
		var min_floor: int = gates[part_id]
		table.entries.append({
			"part": part_id,
			"weight": maxf(0.35, 3.0 - float(min_floor) * 0.55),
			"min_floor": min_floor,
			"max_floor": 99,
		})
	_save(table, LOOT + "/parts_dungeon.tres")


func _save(resource: Resource, path: String) -> void:
	var result := ResourceSaver.save(resource, path)
	if result != OK:
		failures += 1
		printerr("[content] FAILED %s: %s" % [path, error_string(result)])
	else:
		print("[content] wrote %s" % path)
