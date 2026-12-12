extends Node
## Run + meta state. Autoload: GameState.
##
## Everything the run needs to survive a scene change lives here: the seed, the
## floor, the player's filament, which blueprints are known, the current gun, and
## the player's settings. Answers to questionnaire defaults are marked in
## comments next to the number they justify.

signal filament_changed(total: int)
signal grenades_changed(total: int)
signal hit_confirmed
signal coins_changed(total: int)
signal run_started
signal floor_advanced(index: int)
signal run_finished(won: bool)
signal blueprints_changed
signal save_changed(available: bool)

const META_PATH := "user://gunprint_meta.json"
const SAVE_PATH := "user://gunprint_run.json"
const WEAPON_TUNING_PATH := "res://data/balance/weapon_tuning.tres"
const RUN_TUNING_PATH := "res://data/balance/run_tuning.tres"
const ROOM_TUNING_PATH := "res://data/balance/room_tuning.tres"
const ASCENSION_TUNING_PATH := "res://data/balance/ascension_tuning.tres"
## Bump when the on-disk shape changes. An older file is rejected, not migrated:
## the player starts a clean run instead of loading a gun with missing fields.
const SAVE_VERSION := 3


var seed_value := 1
var floor_index := 0
var filament := 14
var coins := 0
## Full heals bought this run. The peddler's price climbs with each one, so this
## is run state and it travels in the save (an older file reads as 0).
var heals_bought := 0
## Thrown grenades carried this run. Loot and the crate add to it; every throw
## spends one. Capped so a lucky floor cannot become an endless grenade spam.
var grenades := 0
## Ammo is pooled by type, and the bench/weapon read the pool rather than a
## single reserve counter. The selected load is what the next magazine takes.
var ammo_pools := {}
var selected_ammo: StringName = &"9mm"
var blueprints: Array[StringName] = []
var build: BuildDef
var run_active := false
var run_won := false
var rooms_cleared := 0
var kills := 0
## C-24: the first ordinary kill of a run guarantees a visible new blueprint.
## It is a curiosity hook, not a power spike; it is consumed only when a new
## part actually exists to drop.
var first_kill_part_pending := false
## Deepest floor ever reached, kept across runs for the title screen.
var best_floor := 0
## Filled by load_run() with the parts of the run that live on the player and
## weapon nodes; main.tscn applies them once it has spawned those scenes.
var restore := {}
var rng := RandomNumberGenerator.new()

## Boot-loaded and treated as immutable: the id index below mirrors it. If a
## future feature appends content at runtime, it must call _index_content() or
## part_by_id() will not see the new entry.
var catalog: Array[PartDef] = []
var filaments: Array[FilamentDef] = []
## Loaded ammunition. Same contract as the parts catalog: boot-loaded, read-only
## at runtime, with an id index for the HUD and the weapon.
var ammo_defs: Array[AmmoDef] = []
## The catalog is loaded once at boot and never changes during a run, so lookups
## by id can be one dictionary probe instead of a linear scan. The arrays stay
## the public source of truth for iteration and order.
var _part_index := {}
var _filament_index := {}
var _ammo_index := {}
## E-18/C-13: the base gun curve is one inspector-authored resource shared by
## the live weapon and the bench preview.
var weapon_tuning: WeaponTuning
## Defaulted, not null until `_ready` loads the authored file: the economy
## helpers below must be answerable before boot and after a failed load, and
## a null here meant a second copy of the heal price living in this script.
var run_tuning: RunTuning = RunTuning.new()
var room_tuning: RoomTuning
## E-15: every win adds one cumulative modifier. The value survives in meta.
var ascension_tuning: AscensionTuning
var ascension_level := 0
## C-20: three named build slots, stored as plain JSON dictionaries in the meta
## file so they survive across runs and do not depend on a scene.
var presets: Array = [{}, {}, {}]

## Automated runs pass --no-capture so a windowed test never grabs the cursor.
var mouse_capture := not OS.get_cmdline_user_args().has("--no-capture")

## Settings. Exposed by the title-screen settings panel and by Pause -> Settings,
## which reuses that same authored panel.
var settings := {
	"sensitivity": 0.0028,
	"fov": 90.0,
	"shake": 1.0,
	"gore": true,
	"master": 0.85,
	"music": 0.8,
	"sfx": 0.9,
	"invert_y": false,
	"bob": 1.0,
	"damage_numbers": false,
	"post_fx": true,
	"bench_tutorial_seen": false,
	## Graphics. Values are JSON-safe primitives (strings, ints, bools) so a
	## save never depends on a DisplayServer enum or a Vector2i surviving
	## stringify.
	"display_mode": "borderless",
	"resolution": "1920x1080",
	"quality": "high",
	"aa": "msaa4",
	## Frame pacing, in fps; 0 is unlimited (Engine.max_fps convention).
	"fps_limit": DisplaySettings.FPS_LIMIT,
	"vsync": true,
}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_input()
	for resource in ContentFiles.load_all("res://data/parts"):
		if resource is PartDef:
			catalog.append(resource)
	for resource in ContentFiles.load_all("res://data/filaments"):
		if resource is FilamentDef:
			filaments.append(resource)
	for resource in ContentFiles.load_all("res://data/ammo"):
		if resource is AmmoDef:
			ammo_defs.append(resource)
	weapon_tuning = _load_tuning(WEAPON_TUNING_PATH, WeaponTuning.new()) as WeaponTuning
	run_tuning = _load_tuning(RUN_TUNING_PATH, RunTuning.new()) as RunTuning
	room_tuning = _load_tuning(ROOM_TUNING_PATH, RoomTuning.new()) as RoomTuning
	ascension_tuning = _load_tuning(ASCENSION_TUNING_PATH, AscensionTuning.new()) as AscensionTuning
	_index_content()
	_seed_default_blueprints()
	load_meta()


## The tuning files are hand-authored resources; a missing or wrong-typed file
## falls back to a fresh default so a run still boots.
func _load_tuning(path: String, fallback: Resource) -> Resource:
	var loaded := load(path)
	if loaded == null or loaded.get_script() != fallback.get_script():
		return fallback
	return loaded


func _index_content() -> void:
	_part_index.clear()
	for part in catalog:
		if part != null and part.id != &"":
			_part_index[part.id] = part
	_filament_index.clear()
	for filament in filaments:
		if filament != null and filament.id != &"":
			_filament_index[filament.id] = filament
	_ammo_index.clear()
	for ammo in ammo_defs:
		if ammo != null and ammo.id != &"":
			_ammo_index[ammo.id] = ammo


func _seed_default_blueprints() -> void:
	if not blueprints.is_empty():
		return
	for resource in ContentFiles.load_all("res://data/blueprints"):
		var blueprint := resource as BlueprintDef
		if blueprint != null and blueprint.unlocked_by_default and not blueprints.has(blueprint.part_id):
			blueprints.append(blueprint.part_id)


# ---------------------------------------------------------------- input

func _setup_input() -> void:
	_bind_keys("move_forward", [KEY_W, KEY_UP])
	_bind_keys("move_back", [KEY_S, KEY_DOWN])
	_bind_keys("move_left", [KEY_A, KEY_LEFT])
	_bind_keys("move_right", [KEY_D, KEY_RIGHT])
	_bind_keys("jump", [KEY_SPACE])
	_bind_keys("dash", [KEY_SHIFT])
	_bind_keys("crouch", [KEY_CTRL, KEY_C])
	_bind_keys("reload", [KEY_R])
	_bind_keys("interact", [KEY_E])
	_bind_keys("melee", [KEY_V])
	_bind_keys("kick", [KEY_F])
	_bind_keys("view", [KEY_T])
	_bind_keys("grenade", [KEY_G])
	_bind_keys("pause", [KEY_ESCAPE])
	_bind_keys("map", [KEY_TAB])
	_bind_keys("confirm", [KEY_ENTER, KEY_KP_ENTER])
	_bind_keys("cycle_ammo", [KEY_Q])
	_bind_mouse("fire", MOUSE_BUTTON_LEFT)
	_bind_mouse("alt_fire", MOUSE_BUTTON_RIGHT)


func _bind_keys(action: String, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for key in keys:
		var event := InputEventKey.new()
		event.physical_keycode = key
		InputMap.action_add_event(action, event)


func _bind_mouse(action: String, button: int) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var event := InputEventMouseButton.new()
	event.button_index = button
	InputMap.action_add_event(action, event)


# ---------------------------------------------------------------- run lifecycle

func new_run(seed_override := 0) -> void:
	clear_save()
	seed_value = seed_override if seed_override != 0 else int(Time.get_unix_time_from_system()) % 1000000
	floor_index = 0
	filament = run_tuning.start_filament
	coins = run_tuning.start_coins
	heals_bought = 0
	rooms_cleared = 0
	kills = 0
	# One to start so the sidearm is discoverable before the first drop.
	grenades = 1
	reset_ammo()
	first_kill_part_pending = true
	run_active = true
	run_won = false
	rng.seed = seed_value
	var preset := load("res://data/builds/preset_starter.tres") as BuildDef
	build = preset.duplicate(true) if preset != null else BuildDef.new()
	_seed_default_blueprints()
	emit_signal("run_started")
	emit_signal("filament_changed", filament)
	emit_signal("grenades_changed", grenades)
	emit_signal("coins_changed", coins)


## Human-facing floor number, clamped to the run length. On a win the index has
## already stepped past the last floor, so the raw +1 would report "floor 7" on
## a six-floor run.
func floors_reached() -> int:
	return clampi(floor_index + 1, 1, run_tuning.floors_per_run)


func advance_floor() -> bool:
	floor_index += 1
	best_floor = clampi(maxi(best_floor, floor_index), 0, run_tuning.floors_per_run - 1)
	save_meta()
	if floor_index >= run_tuning.floors_per_run:
		finish_run(true)
		return false
	emit_signal("floor_advanced", floor_index)
	return true


func finish_run(won: bool) -> void:
	var was_active := run_active
	run_active = false
	run_won = won
	first_kill_part_pending = false
	# E-15: only a completed win advances the ladder, and only once.
	if won and was_active:
		ascension_level += 1
	save_meta()
	clear_save()
	emit_signal("run_finished", won)


func zone_index() -> int:
	return clampi(floor_index / run_tuning.floors_per_zone, 0, 2)


func floor_in_zone() -> int:
	return floor_index % run_tuning.floors_per_zone


func is_boss_floor() -> bool:
	return floor_in_zone() == run_tuning.floors_per_zone - 1


func depth() -> int:
	return floor_index


# ---------------------------------------------------------------- ascension

func ascension_health_multiplier() -> float:
	return ascension_tuning.health_multiplier(ascension_level) if ascension_tuning != null else 1.0


func ascension_damage_multiplier() -> float:
	return ascension_tuning.damage_multiplier(ascension_level) if ascension_tuning != null else 1.0


func ascension_description() -> String:
	if ascension_level <= 0 or ascension_tuning == null:
		return ""
	return ascension_tuning.describe(ascension_level)


# ---------------------------------------------------------------- resources

func add_filament(amount: int) -> void:
	filament = maxi(0, filament + amount)
	emit_signal("filament_changed", filament)


func spend_filament(amount: int) -> bool:
	if filament < amount:
		return false
	filament -= amount
	emit_signal("filament_changed", filament)
	return true


func add_coins(amount: int) -> void:
	coins = maxi(0, coins + amount)
	emit_signal("coins_changed", coins)


## What the next full heal costs. Reads the authored curve so the shop never
## hard-codes an economy number (see RunTuning.heal_price).
func heal_price() -> int:
	return run_tuning.heal_price(heals_bought)


## Records a completed heal purchase so the next one costs more.
func register_heal() -> void:
	heals_bought = maxi(0, heals_bought) + 1


func add_grenade(amount: int) -> int:
	grenades = clampi(grenades + amount, 0, 9)
	emit_signal("grenades_changed", grenades)
	return grenades


# ---------------------------------------------------------------- ammunition

## Display/cycle order per family. The filesystem sorts `.45` before `9mm`, so
## without this the starter pistol would load .45 and Q would cycle in a
## lexicographic order that starts on the wrong round. 9mm and 5.56 are the
## baseline loads the starter and rifle presets are built around.
const AMMO_PREFERENCE := {
	&"pistol": [&"9mm", &".45", &"10mm"],
	&"shotgun": [&"12ga"],
	&"rifle": [&"5.56", &".308"],
	&"grenade": [&"grenade"],
}

## A fresh run starts with the authored load for every type. Pools, not the
## weapon, own the count, so a bench rebuild or a new magazine cannot duplicate
## rounds.
func reset_ammo() -> void:
	ammo_pools.clear()
	for ammo in ammo_defs:
		ammo_pools[ammo.id] = clampi(ammo.starting_units, 0, ammo.max_units)
	selected_ammo = first_ammo_for_family(&"pistol")
	if selected_ammo == &"" and not ammo_defs.is_empty():
		selected_ammo = ammo_defs[0].id


func ammo_def(ammo_id: StringName) -> AmmoDef:
	return _ammo_index.get(ammo_id, null) as AmmoDef


func ammo_pool(ammo_id: StringName) -> int:
	return maxi(0, int(ammo_pools.get(ammo_id, 0)))


func set_ammo_pool(ammo_id: StringName, total: int) -> void:
	if ammo_id == &"":
		return
	var ammo := ammo_def(ammo_id)
	var cap: int = ammo.max_units if ammo != null else 400
	var clamped := clampi(total, 0, cap)
	if int(ammo_pools.get(ammo_id, -1)) == clamped:
		return
	ammo_pools[ammo_id] = clamped


func add_ammo(amount: int, ammo_id: StringName = &"") -> int:
	var target := ammo_id if ammo_id != &"" else selected_ammo
	if target == &"":
		return 0
	set_ammo_pool(target, ammo_pool(target) + amount)
	return ammo_pool(target)


func take_ammo(amount: int, ammo_id: StringName = &"") -> int:
	var target := ammo_id if ammo_id != &"" else selected_ammo
	var taken := mini(amount, ammo_pool(target))
	if taken <= 0:
		return 0
	set_ammo_pool(target, ammo_pool(target) - taken)
	return taken


## Every type whose family fits the weapon. The HUD and the cycle action use the
## same list, so `Q` can never land on a round the gun cannot chamber.
func ammo_for_family(family: StringName) -> Array[AmmoDef]:
	var out: Array[AmmoDef] = []
	var seen := {}
	for wanted in AMMO_PREFERENCE.get(family, []):
		var preferred := ammo_def(StringName(wanted))
		if preferred != null and preferred.family_name() == family:
			out.append(preferred)
			seen[preferred.id] = true
	for ammo in ammo_defs:
		if ammo.family_name() == family and not seen.has(ammo.id):
			out.append(ammo)
	return out


func first_ammo_for_family(family: StringName) -> StringName:
	var options := ammo_for_family(family)
	return options[0].id if not options.is_empty() else &""


## Advance to the next compatible load. Returns the selected id; the weapon owns
## moving the currently loaded units back into the old pool.
func cycle_ammo(family: StringName) -> StringName:
	var options := ammo_for_family(family)
	if options.is_empty():
		return selected_ammo
	var index := -1
	for i in options.size():
		if options[i].id == selected_ammo:
			index = i
			break
	index = (index + 1) % options.size()
	selected_ammo = options[index].id
	return selected_ammo


func spend_coins(amount: int) -> bool:
	if coins < amount:
		return false
	coins -= amount
	emit_signal("coins_changed", coins)
	return true


func consume_first_kill_part() -> bool:
	if not first_kill_part_pending:
		return false
	first_kill_part_pending = false
	return true


func save_preset(index: int, build: BuildDef) -> bool:
	if index < 0 or index >= presets.size() or build == null or build.placements.is_empty():
		return false
	presets[index] = build.to_dict()
	save_meta()
	return true


func preset(index: int) -> BuildDef:
	if index < 0 or index >= presets.size():
		return null
	var data = presets[index]
	if typeof(data) != TYPE_DICTIONARY or data.is_empty():
		return null
	return BuildDef.from_dict(data)


func has_blueprint(part_id: StringName) -> bool:
	return blueprints.has(part_id)


func unlock_part(part_id: StringName) -> bool:
	if part_id == &"" or blueprints.has(part_id):
		return false
	blueprints.append(part_id)
	emit_signal("blueprints_changed")
	save_meta()
	return true


func known_parts() -> Array[PartDef]:
	var out: Array[PartDef] = []
	for part in catalog:
		if blueprints.has(part.id):
			out.append(part)
	return out


func part_by_id(part_id: StringName) -> PartDef:
	var part: PartDef = _part_index.get(part_id, null)
	return part


func filament_by_id(filament_id: StringName) -> FilamentDef:
	var filament: FilamentDef = _filament_index.get(filament_id, null)
	if filament != null:
		return filament
	# The bench always needs a material to show; an unknown id falls back to the
	# first authored filament rather than an empty selector.
	return filaments[0] if not filaments.is_empty() else null


# ---------------------------------------------------------------- persistence

func save_meta() -> void:
	var data := {
		"blueprints": _string_array(blueprints),
		"settings": settings,
		"best_floor": best_floor,
		"ascension": ascension_level,
		"presets": presets,
	}
	var file := FileAccess.open(META_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify(data, "\t"))
	file.close()


func load_meta() -> void:
	if not FileAccess.file_exists(META_PATH):
		return
	var file := FileAccess.open(META_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	for id in parsed.get("blueprints", []):
		var part_id := StringName(str(id))
		if part_id != &"" and not blueprints.has(part_id):
			blueprints.append(part_id)
	best_floor = int(parsed.get("best_floor", best_floor))
	ascension_level = maxi(0, int(parsed.get("ascension", ascension_level)))
	var saved_presets = parsed.get("presets", [])
	if typeof(saved_presets) == TYPE_ARRAY:
		presets = [{}, {}, {}]
		for i in mini(3, saved_presets.size()):
			if typeof(saved_presets[i]) == TYPE_DICTIONARY and not saved_presets[i].is_empty():
				presets[i] = saved_presets[i]
	var saved: Dictionary = parsed.get("settings", {})
	for key in saved.keys():
		if settings.has(key):
			settings[key] = saved[key]
	Sfx.apply_volumes()


## Between-floors save (E-16 default): written at floor starts, floor
## transitions and when the player finishes with a bench or the peddler, never
## mid-frame. Player and weapon values come from main so this stays a plain data
## holder with no scene references.
func save_run(snapshot: Dictionary = {}) -> void:
	if not run_active:
		return
	var data := {
		"version": SAVE_VERSION,
		"seed": seed_value,
		"floor": floor_index,
		"filament": filament,
		"coins": coins,
		"heals_bought": heals_bought,
		"grenades": grenades,
		"ammo_pools": ammo_pools.duplicate(),
		"selected_ammo": String(selected_ammo),
		"kills": kills,
		"rooms_cleared": rooms_cleared,
		"blueprints": _string_array(blueprints),
		"build": build.to_dict() if build != null else {},
		"health": float(snapshot.get("health", 100.0)),
		"max_health": float(snapshot.get("max_health", 100.0)),
		"magazine": int(snapshot.get("magazine", 0)),
		"reserve": int(snapshot.get("reserve", 0)),
	}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	emit_signal("save_changed", true)


func clear_save() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	emit_signal("save_changed", false)


## True only when a save exists *and* it is readable at the current version.
## The menu calls this once per show to decide whether Continue exists at all.
func has_saved_run() -> bool:
	return not peek_save().is_empty()


## The validated save as a dictionary, or {} when missing, corrupt or older.
## Never mutates run state, so callers can inspect before committing.
func peek_save() -> Dictionary:
	if not FileAccess.file_exists(SAVE_PATH):
		return {}
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		return {}
	var text := file.get_as_text()
	file.close()
	# JSON.new().parse() returns an error code instead of printing one: a corrupt
	# save is an expected condition, not something to spam the console about.
	var json := JSON.new()
	if json.parse(text) != OK:
		return {}
	var parsed = json.data
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var data: Dictionary = parsed
	# Version 2 stored a single reserve counter. It is still loadable: load_run
	# moves that counter into the build's family pool instead of dropping a run.
	var version := int(data.get("version", 0))
	if version != SAVE_VERSION and version != 2:
		return {}
	var floor_number := int(data.get("floor", -1))
	if floor_number < 0 or floor_number >= run_tuning.floors_per_run:
		return {}
	if int(data.get("seed", 0)) == 0:
		return {}
	if float(data.get("health", 0.0)) <= 0.0:
		return {}
	var saved_build = data.get("build", {})
	if typeof(saved_build) != TYPE_DICTIONARY or BuildDef.from_dict(saved_build) == null:
		return {}
	return data


## Applies a validated save to the run state and parks the player/weapon values
## in [member restore]. Returns false when there is nothing safe to load.
func load_run() -> bool:
	var data := peek_save()
	if data.is_empty():
		return false
	var saved_build := BuildDef.from_dict(data.get("build", {}))
	if saved_build == null:
		return false
	seed_value = int(data.get("seed", 1))
	floor_index = clampi(int(data.get("floor", 0)), 0, run_tuning.floors_per_run - 1)
	best_floor = clampi(maxi(best_floor, floor_index), 0, run_tuning.floors_per_run - 1)
	filament = maxi(0, int(data.get("filament", 0)))
	coins = maxi(0, int(data.get("coins", 0)))
	# Absent from a pre-escalation save, which must still load: it reads as zero
	# purchases, the same price a fresh run starts at.
	heals_bought = maxi(0, int(data.get("heals_bought", 0)))
	grenades = clampi(int(data.get("grenades", 0)), 0, 9)
	var version := int(data.get("version", SAVE_VERSION))
	if version >= 3:
		ammo_pools.clear()
		var saved_pools = data.get("ammo_pools", {})
		if typeof(saved_pools) == TYPE_DICTIONARY:
			for key in saved_pools.keys():
				set_ammo_pool(StringName(str(key)), int(saved_pools[key]))
		selected_ammo = StringName(str(data.get("selected_ammo", "")))
		if selected_ammo == &"" or ammo_def(selected_ammo) == null:
			selected_ammo = first_ammo_for_family(_build_family(saved_build))
	else:
		reset_ammo()
		var legacy_reserve := maxi(0, int(data.get("reserve", 0)))
		var legacy_ammo := first_ammo_for_family(_build_family(saved_build))
		if legacy_ammo == &"":
			legacy_ammo = &"9mm"
		if legacy_reserve > 0:
			ammo_pools[legacy_ammo] = mini(legacy_reserve, 400)
		selected_ammo = legacy_ammo
	kills = maxi(0, int(data.get("kills", 0)))
	rooms_cleared = maxi(0, int(data.get("rooms_cleared", 0)))
	# A resumed run has already had its opening beat; do not turn every continue
	# into a second guaranteed part.
	first_kill_part_pending = false
	build = saved_build
	rng.seed = seed_value
	run_active = true
	run_won = false
	blueprints.clear()
	for id in data.get("blueprints", []):
		var part_id := StringName(str(id))
		if part_id != &"" and not blueprints.has(part_id):
			blueprints.append(part_id)
	_seed_default_blueprints()
	# Counters that the floor build increments on entry (kills, rooms) are
	# re-asserted here so entering the restored start room cannot double-count.
	restore = {
		"health": float(data.get("health", 100.0)),
		"max_health": float(data.get("max_health", 100.0)),
		"magazine": maxi(0, int(data.get("magazine", 0))),
		"reserve": ammo_pool(selected_ammo),
		"loaded_ammo": selected_ammo,
		"grenades": grenades,
		"kills": kills,
		"rooms_cleared": rooms_cleared,
	}
	emit_signal("blueprints_changed")
	emit_signal("filament_changed", filament)
	emit_signal("grenades_changed", grenades)
	emit_signal("coins_changed", coins)
	emit_signal("run_started")
	return true


## The family the saved build chambers. Falls back to pistol when the build has
## no barrel (a corrupt or receiver-only save).
func _build_family(saved: BuildDef) -> StringName:
	if saved == null:
		return &"pistol"
	var map := BuildValidator.catalog_map(catalog)
	for entry in saved.placements:
		var part: PartDef = map.get(entry.get("part", &""), null)
		if part != null and part.part_class == PartDef.PartClass.BARREL and not part.launcher:
			return part.family()
	return &"pistol"


func _string_array(values: Array[StringName]) -> Array:
	var out := []
	for value in values:
		out.append(String(value))
	return out
