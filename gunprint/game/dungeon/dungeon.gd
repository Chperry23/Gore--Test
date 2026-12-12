class_name Dungeon
extends Node3D
## Runs one floor of the Isaac-shaped plan: which room you are in, which are
## cleared, and what a door leads to (docs/03 section 3). The central start room
## is the floor hub: the printer and the shop are always there.
##
## One room exists at a time (F-06 default), so memory stays flat and lock-in is
## trivial: entering a room frees the last one.

signal room_changed(cell: Vector2i, kind: int)
signal floor_cleared
signal bench_opened
signal shop_opened

const DIRS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
const ROOM_SCENE := preload("res://scenes/dungeon/room.tscn")
const ROOM_TEMPLATE_PATH := "res://data/rooms"
const BLUEPRINT_PATH := "res://data/room_blueprints"
@export_group("Room sizing")
## The old 8x6 rooms were 16x12 m: a 5 m/s player crossed one in under three
## seconds and a boss filled the whole screen. These are 24x18 m arenas.
@export var room_size := Vector2i(12, 9)
@export var boss_size := Vector2i(16, 12)
@export_group("Authored rooms")
## Hand-built blueprints in data/rooms take over one combat room per floor. The
## cell is chosen from the seed, so backtracking rebuilds the same room and a new
## run can put it somewhere else.
@export var use_authored_rooms := true

var plan := {}
var current_cell := Vector2i(-1, -1)
var current_room: Room
var player: Player
var visited := {}
var cleared := {}
## The central start cell. Hub content (printer and shop) lives here, and the
## minimap marks it from the start of the floor.
var hub_cell := Vector2i(-1, -1)
var kind_of := {}
## Wall the player came in through, or -1 for a room they were placed in. The
## minimap marks it so the way back is never a guess.
var arrival_direction := -1
## The one combat cell on this floor that uses a hand-built blueprint. Chosen
## when the floor is generated, so a floor cannot fill up with authored rooms.
var _authored_cell := Vector2i(-999, -999)
var _door_callable := Callable()
static var _template_cache: Array[RoomTemplate] = []
static var _blueprint_cache: Array[RoomBlueprint] = []


func build_floor(floor_index: int, player_ref: Player) -> void:
	player = player_ref
	# Load the three creature rigs once, before the first room transition. Model
	# loads otherwise happen inside the synchronous room build, where each new
	# archetype is a visible doorway hitch.
	EnemyModels.prewarm()
	# The zone's PBR sets and authored prop scenes are one-time loads. Pay them
	# here, behind the floor transition, instead of in the first room's build.
	_prewarm_zone_assets()
	if ElementalRun.active:
		plan = FloorplanGenerator.generate(GameState.seed_value + floor_index * 977, floor_index,
			ElementalRun.ROOM_TARGET)
		ElementalRun.setup_floor(plan, GameState.seed_value)
	else:
		plan = FloorplanGenerator.generate(GameState.seed_value + floor_index * 977, floor_index)
	visited.clear()
	cleared.clear()
	kind_of.clear()
	hub_cell = plan.get("start", Vector2i(-1, -1))
	# Resolve every room's final role now. The minimap uses this to mark the
	# central hub from the start of the floor, not only after the player has
	# already found it.
	for cell in plan.get("kinds", {}).keys():
		kind_of[cell] = _kind_for(cell)
	_authored_cell = _pick_authored_cell()

	var start_cell: Vector2i = plan["start"]
	_ensure_start_has_combat(start_cell)
	enter_room(start_cell, -1)


func _prewarm_zone_assets() -> void:
	RoomDressing.prewarm()
	var rules = GameState.room_tuning
	if rules == null:
		return
	if rules.zone_floor_colors.is_empty() or rules.zone_wall_colors.is_empty():
		return
	var zone := clampi(GameState.zone_index(), 0, rules.zone_floor_colors.size() - 1)
	var wall_zone := mini(zone, rules.zone_wall_colors.size() - 1)
	DungeonMaterials.prewarm_zone(zone, rules.zone_floor_colors[zone],
		rules.zone_wall_colors[wall_zone])


static func templates() -> Array[RoomTemplate]:
	if _template_cache.is_empty():
		for resource in ContentFiles.load_all(ROOM_TEMPLATE_PATH):
			var template := resource as RoomTemplate
			if template != null:
				_template_cache.append(template)
	return _template_cache


func _template_for(cell: Vector2i) -> RoomTemplate:
	var pool: Array[RoomTemplate] = []
	for template in templates():
		if template.zone == GameState.zone_index():
			pool.append(template)
	if pool.is_empty():
		return null
	return pool[absi(hash(cell) ^ (GameState.seed_value * 17 + GameState.floor_index * 131)) % pool.size()]


func _ensure_start_has_combat(start: Vector2i) -> void:
	if _adjacent_combat(start):
		return
	# Degenerate small floors can put every neighbour in a special role. Convert
	# the first non-boss neighbour into a normal room; a playable first door is
	# more important than preserving a second treasure room.
	for direction in 4:
		if _demote_special_neighbour(start + DIRS[direction]):
			return


## Turns a shop/treasure/secret neighbour back into an ordinary room. The plan's
## named cell is cleared too, so the minimap does not keep a stale landmark.
func _demote_special_neighbour(cell: Vector2i) -> bool:
	var plan_kind: int = int(plan.get("kinds", {}).get(cell, FloorplanGenerator.Kind.EMPTY))
	if not plan_kind in [FloorplanGenerator.Kind.SHOP, FloorplanGenerator.Kind.TREASURE,
			FloorplanGenerator.Kind.SECRET, FloorplanGenerator.Kind.SUPER_SECRET]:
		return false
	plan["kinds"][cell] = FloorplanGenerator.Kind.ROOM
	_clear_special_landmark(cell)
	kind_of[cell] = Room.Kind.COMBAT
	return true


## The plan keeps named cells for the minimap and content pickers; clear the
## name when that cell stops being that special room.
func _clear_special_landmark(cell: Vector2i) -> void:
	for key in ["shop", "treasure", "super_secret", "secret"]:
		if plan.get(key, Vector2i(-1, -1)) == cell:
			plan[key] = Vector2i(-1, -1)


func _adjacent_combat(start: Vector2i) -> bool:
	for direction in 4:
		if kind_of.get(start + DIRS[direction], -1) == Room.Kind.COMBAT:
			return true
	return false


func _kind_for(cell: Vector2i) -> int:
	var kinds: Dictionary = plan.get("kinds", {})
	var kind: int = kinds.get(cell, FloorplanGenerator.Kind.EMPTY)
	match kind:
		FloorplanGenerator.Kind.START:
			return Room.Kind.START
		FloorplanGenerator.Kind.BOSS:
			return Room.Kind.BOSS
		FloorplanGenerator.Kind.SHOP:
			# The shop lives in the central hub; a legacy plan shop cell is a fight.
			return Room.Kind.COMBAT
		FloorplanGenerator.Kind.TREASURE, FloorplanGenerator.Kind.SUPER_SECRET:
			return Room.Kind.TREASURE
		FloorplanGenerator.Kind.SECRET:
			return Room.Kind.SECRET
		_:
			return Room.Kind.COMBAT


func doors_for(cell: Vector2i) -> Array[int]:
	var out: Array[int] = []
	var filled: Dictionary = plan.get("kinds", {})
	for direction in 4:
		if filled.has(cell + DIRS[direction]):
			out.append(direction)
	return out


func enter_room(cell: Vector2i, entry_direction: int) -> void:
	_enter_room(cell, entry_direction, Vector2i.ZERO, 0)


## Explicit probe seam: the live gate needs the production transition at a
## stress footprint that the floor plan does not contain. The normal game calls
## enter_room(), so no test-only parameters pollute that API.
func enter_room_for_probe(cell: Vector2i, entry_direction: int, size: Vector2i,
		enemies: int) -> void:
	_enter_room(cell, entry_direction, size, enemies)


func _enter_room(cell: Vector2i, entry_direction: int, size_override: Vector2i,
		enemy_override: int) -> void:
	_retire_current_room()

	var kind := _kind_for(cell)
	kind_of[cell] = kind
	var room := _make_room(cell, kind)
	# Focused live probes need to exercise this exact transition at a larger
	# footprint than the floor plan's authored template. The normal game never
	# passes an override, so room selection and door wiring stay production.
	if size_override != Vector2i.ZERO:
		room.template = null
		room.size_cells = size_override
	if enemy_override > 0:
		room.combat_enemy_base = enemy_override
		room.combat_enemy_step = 0
		room.combat_enemy_max = enemy_override
	add_child(room)
	_connect_room(room, cell)
	if ElementalRun.active:
		ElementalRun.enter_cell(cell, room.starts_cleared)
	room.build()
	if ElementalRun.active:
		ElementalRun.on_room_built(room, cell)

	current_room = room
	current_cell = cell
	arrival_direction = entry_direction
	visited[cell] = true
	room.place_player(player, entry_direction)
	player.weapon.projectile_parent = room
	player.projectile_parent = room
	room_changed.emit(cell, kind)


## The old room is still alive at the same origin until the frame ends. If its
## doors could still answer, a player who arrived inside one of its trigger
## volumes would be sent on to a third room instead of staying put.
func _retire_current_room() -> void:
	if current_room == null:
		return
	current_room.door_enabled = false
	# The next room is built synchronously at the same origin, so hide this one
	# and lock its doors now. Suspension is deferred because a door request
	# arrives from an Area3D body_entered callback and disabling a
	# CollisionObject inside a physics callback is an engine error; the set
	# flushes later this frame, before the queued free.
	current_room.visible = false
	current_room.set_deferred(&"process_mode", Node.PROCESS_MODE_DISABLED)
	if _door_callable.is_valid() and current_room.door_requested.is_connected(_door_callable):
		current_room.door_requested.disconnect(_door_callable)
	# The pools outlive the room now, so clear in-flight rounds and park the
	# gibs before this room is freed; nothing may leak into the next room.
	ProjectilePool.release_all()
	Gore.retire_room()
	CreatureBlood.retire_room()
	current_room.queue_free()
	current_room = null


func _make_room(cell: Vector2i, kind: int) -> Room:
	var room := ROOM_SCENE.instantiate() as Room
	room.kind = kind
	room.zone = GameState.zone_index()
	room.depth = GameState.floor_index
	room.player = player
	room.template = _template_for(cell)
	var blueprint := _blueprint_for(cell) if use_authored_rooms and kind == Room.Kind.COMBAT else null
	if blueprint != null:
		# A blueprint owns the whole space: its own footprint, its own props and
		# its own spawn points, so the zone template's prop list must not also
		# dress it.
		room.template = null
		room.blueprint = blueprint
	if kind == Room.Kind.BOSS:
		room.size_cells = boss_size
	elif room.template != null:
		room.size_cells = room.template.size_cells
	elif blueprint != null:
		# An authored room declares its own footprint; falling through to the
		# 12x9 default would silently clip any larger blueprint.
		room.size_cells = blueprint.size_cells
	else:
		room.size_cells = room_size
	room.doors = doors_for(cell)
	# Rooms are rebuilt on every visit, so the cleared set has to carry the fight
	# state across: without it a cleared room respawns its enemies and puts the
	# bars back, trapping the player behind a door they already opened.
	room.starts_cleared = cleared.has(cell)
	room.rng.seed = hash(cell) ^ (GameState.seed_value * 31 + GameState.floor_index * 7919)
	return room


## The authored pool is every RoomBlueprint in its own folder, loaded once. The
## zone RoomTemplates live in data/rooms; the cast is the filter either way.
func _authored_blueprints() -> Array[RoomBlueprint]:
	if _blueprint_cache.is_empty():
		for resource in ContentFiles.load_all(BLUEPRINT_PATH):
			var blueprint := resource as RoomBlueprint
			if blueprint != null:
				_blueprint_cache.append(blueprint)
	return _blueprint_cache


## Exactly one authored room per floor. Picking per cell would let several cells
## pass the hash and turn a floor into a showcase of hand-built rooms.
func _blueprint_for(cell: Vector2i) -> RoomBlueprint:
	if cell != _authored_cell:
		return null
	var pool := _authored_blueprints()
	if pool.is_empty():
		return null
	return pool[absi(hash(cell) ^ (GameState.seed_value * 31 + GameState.floor_index * 7919)) % pool.size()]


## Pick the floor's authored cell up front from its combat rooms, so the choice
## is stable for every visit and depends on the run seed, not build order.
func _pick_authored_cell() -> Vector2i:
	var combat: Array[Vector2i] = []
	for cell: Vector2i in kind_of:
		if kind_of[cell] == Room.Kind.COMBAT:
			combat.append(cell)
	if combat.is_empty():
		return Vector2i(-999, -999)
	combat.sort()
	var pick := absi(hash(combat[0]) ^ (GameState.seed_value * 31 + GameState.floor_index * 7919))
	return combat[pick % combat.size()]


func _connect_room(room: Room, cell: Vector2i) -> void:
	_door_callable = _on_door_requested.bind(room)
	room.door_requested.connect(_door_callable)
	room.cleared.connect(_on_room_cleared.bind(cell))
	room.bench_opened.connect(func() -> void: bench_opened.emit())
	room.shop_opened.connect(func() -> void: shop_opened.emit())
	room.exit_used.connect(func() -> void: floor_cleared.emit())


func _on_door_requested(direction: int, source: Room = null) -> void:
	if current_room == null:
		return
	# Only the room the player is standing in may move them; anything else is a
	# doorway from the room that was just retired.
	if source != null and source != current_room:
		return
	var target: Vector2i = current_cell + DIRS[direction]
	var filled: Dictionary = plan.get("kinds", {})
	if not filled.has(target):
		return
	if not ElementalRun.may_enter(target, player):
		return
	# You come in through the opposite wall.
	enter_room(target, (direction + 2) % 4)


func _on_room_cleared(cell: Vector2i) -> void:
	cleared[cell] = true
	GameState.rooms_cleared += 1
	var kind := _kind_for(cell)
	# A boss floor ends when the boss dies; other floors end at the stairs, which
	# the room spawns once it is clear.
	if kind == Room.Kind.BOSS and GameState.is_boss_floor():
		floor_cleared.emit()


func plan_cells() -> Array:
	return plan.get("kinds", {}).keys()


func kind_at(cell: Vector2i) -> int:
	return kind_of.get(cell, -1)


func distance_to_boss() -> int:
	var distances: Dictionary = plan.get("distances", {})
	var boss: Vector2i = plan.get("boss", current_cell)
	return int(distances.get(boss, 0))


func is_boss_floor() -> bool:
	return GameState.is_boss_floor()
