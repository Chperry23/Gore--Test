class_name RoomContent
extends RefCounted
## Populates a room and reports what happened there.
##
## The room coordinator decides *when* to build and clear; this class knows
## *what* a room's role contains. It owns the live enemy list so the cleared
## condition has one source of truth, and emits `depleted` exactly when the last
## one dies.
##
## Stations, the chest and the stairs are interaction content, not decoration,
## so they live here even though they use the same kit and interactable nodes.

signal bench_used
signal shop_used
signal exit_used
signal depleted

const PRINTER_SCENE := preload("res://scenes/props/printer.tscn")
## The same amber the HUD scrap readout and the peddler's prices use, so the
## drop reads as the thing the player spends.
const SCRAP_TINT := Color(1.0, 0.701961, 0.278431)
## The exit well is content, not a route platform: three 0.16 m stone steps from
## a 0.48 m rim to the dark cap. The collider is exactly the rim's outer box, so
## no invisible lip sticks out past the stone and the top step is the top of the
## body. A quarter-turn keeps that box axis-aligned in the clear-square test.
const EXIT_STEP_COUNT := 3
const EXIT_STEP_HEAD := 0.48
const EXIT_STEP_RISE := 0.16
const EXIT_STEP_DEPTH := 0.7
const EXIT_STEP_WIDTH := 2.4
const EXIT_RIM_WIDTH := 3.6
const EXIT_RIM_DEPTH := 4.2
const EXIT_RIM_HEIGHT := 0.48
const EXIT_CLEAR_SIZE := Vector2(4.6, 4.6)
## The central room is the floor hub. Both stations sit on the north half,
## either side of the north doorway lane, so neither blocks a route between
## doors and both are visible as the player walks in. The exact ratios live on
## RoomTuning and reach us through RoomShell.

## These defaults mirror Room's exported knobs. Room overwrites them before
## calling build().
var kind := RoomTypes.Kind.COMBAT
var zone := 0
var depth := 1
var enemy_base := 6
var enemy_step := 1
var enemy_max := 12

var enemies: Array = []

var _host: Node3D
var _shell: RoomShell
var _rng: RandomNumberGenerator
var _player: Player


func _init(host: Node3D, shell: RoomShell, rng: RandomNumberGenerator,
		player: Player) -> void:
	_host = host
	_shell = shell
	_rng = rng
	_player = player


## First visit: the room's role in full, fight and all.
func build() -> void:
	match kind:
		RoomTypes.Kind.START:
			# The spawn room is the floor hub: the printer and the shop are always
			# here, and no fight can interrupt a visit to either station.
			_spawn_hub()
		RoomTypes.Kind.COMBAT:
			spawn_enemies(_combat_count())
		RoomTypes.Kind.BOSS:
			# Only the second floor of a zone has a real boss; the earlier boss room
			# is a heavier fight with the stairs down (E-02 default).
			if GameState.is_boss_floor():
				spawn_boss()
			else:
				spawn_enemies(_combat_count())
		# Legacy standalone fixtures only; the shipped floor hub is START.
		RoomTypes.Kind.BENCH:
			_spawn_bench(_room_center())
		RoomTypes.Kind.SHOP:
			_spawn_shop(_room_center())
		RoomTypes.Kind.TREASURE, RoomTypes.Kind.SECRET:
			_spawn_chest()


## Content a cleared room still needs when it is rebuilt on a later visit. The
## fight and the bars are gone; the station, vendor, chest and stairs are not
## part of the node that was freed, so each visit rebuilds them.
func build_revisit() -> void:
	match kind:
		RoomTypes.Kind.START:
			_spawn_hub()
		# Legacy standalone fixtures only; the shipped floor hub is START.
		RoomTypes.Kind.BENCH:
			_spawn_bench(_room_center())
		RoomTypes.Kind.SHOP:
			_spawn_shop(_room_center())
		RoomTypes.Kind.TREASURE, RoomTypes.Kind.SECRET:
			_spawn_chest()
		RoomTypes.Kind.BOSS:
			if not GameState.is_boss_floor():
				spawn_exit()


## True when the room's fight is over (or it never had one). Room uses this
## rather than reading the enemy list, so ownership of the list stays here.
func is_depleted() -> bool:
	return enemies.is_empty()


## The hub's station anchors. Reserving these before dressing is what keeps a
## crate from growing through the printer or a barrel from covering the vendor.
func hub_printer_position() -> Vector3:
	return Vector3(_shell.width * _shell.hub_station_ratio.x, 0.0,
		_shell.depth * _shell.hub_station_ratio.y)


func hub_shop_position() -> Vector3:
	return Vector3(_shell.width * (1.0 - _shell.hub_station_ratio.x), 0.0,
		_shell.depth * _shell.hub_station_ratio.y)


## One call owns both station spots, so a caller cannot reserve the printer and
## forget the shop (or use a different anchor than the one build() places).
func reserve_hub_stations() -> void:
	_shell.reserve_spot(hub_printer_position())
	_shell.reserve_spot(hub_shop_position())


func _spawn_hub() -> void:
	_spawn_bench(hub_printer_position())
	_spawn_shop(hub_shop_position())


## Public for the room's own population and for the focused audio/visual probes.
## The shell owns the safety policy: this never receives a position in the
## perimeter ring or on a doorway landing.
## Authored rooms pin their own spawn points; procedural rooms leave this empty.
var blueprint: RoomBlueprint


func spawn_enemies(count: int) -> void:
	var positions := _shell.enemy_spawn_positions(_rng, count)
	# An authored room can pin its own spawn points. The shell's packer has no
	# idea where a hand-built platform route is safe, so the author owns it.
	if blueprint != null and not blueprint.enemy_spawns.is_empty():
		positions = blueprint.enemy_spawns.duplicate()
	for position in positions:
		_spawn_enemy_at(position)


func _spawn_enemy_at(position: Vector3) -> void:
	var type := Enemy.pick_type(zone, depth, _rng)
	var enemy := Enemy.spawn()
	if enemy == null:
		return
	enemy.configure(type, depth, zone)
	enemy.target = _player
	enemy.position = position
	ElementalRun.prepare_enemy(enemy)
	_host.add_child(enemy)
	if ElementalRun.active:
		ElementalRun.finish_enemy(enemy)
	enemy.died.connect(_on_enemy_died)
	enemies.append(enemy)


func _combat_count() -> int:
	return clampi(enemy_base + depth * enemy_step, 1, enemy_max)


func spawn_boss() -> void:
	var boss := Boss.spawn()
	boss.configure_boss(zone, depth)
	boss.target = _player
	ElementalRun.prepare_boss(boss)
	# The shell owns the safe-spawn policy; the centre is furthest from every
	# landing. The old 75% mark sat inside a south door's safe pocket, so a boss
	# could be in attack range before the player finished arriving. Reserving the
	# boss point also keeps phase-two adds from materialising inside the boss.
	var boss_position := _shell.boss_spawn_position()
	boss.position = boss_position
	_shell.reserve_spot(boss_position)
	_host.add_child(boss)
	boss.died.connect(_on_enemy_died)
	enemies.append(boss)
	# The reveal is its own beat: roar + boss music starts before the fight.
	Sfx.play("boss_roar", -2.0)


func _spawn_bench(origin: Vector3) -> void:
	# The station is authored at scenes/props/printer.tscn so its table, cabinet,
	# lit chamber, gantry, collision and interaction can be tuned visually.
	var printer: FilamentPrinter = PRINTER_SCENE.instantiate()
	printer.position = origin
	GIContract.configure_static_light(printer.get_node_or_null("Light") as Light3D)
	_host.add_child(printer)
	printer.used.connect(_on_bench_used)


func _on_bench_used(_player: Node) -> void:
	bench_used.emit()


func _spawn_shop(origin: Vector3) -> void:
	var position := origin
	var pedestal := _add_kit_piece("Pedestal", "", Vector3(0.8, 1.0, 0.8),
		Color(0.4, 0.36, 0.3), 0.7, position)
	pedestal.name = "ShopPedestal"

	var orb := MeshInstance3D.new()
	orb.name = "ShopOrb"
	var sphere := SphereMesh.new()
	sphere.radius = 0.22
	sphere.height = 0.44
	orb.mesh = sphere
	orb.material_override = DungeonKit.emissive(Color(1.0, 0.82, 0.3), 2.4)
	orb.position = position + Vector3(0, 1.3, 0)
	_host.add_child(orb)

	DungeonKit.add_omni_light(_host, position + Vector3(0, 1.6, 0),
		Color(1.0, 0.85, 0.4), 2.2, 7.0, 1.0)
	var interactable := _add_interactable(position + Vector3(0, 1.0, 0), "Trade")
	interactable.name = "Shop"
	interactable.used.connect(func(_p: Node) -> void: shop_used.emit())


## Local floor point at the middle of the room, used only by the legacy
## standalone station fixtures. Bosses use the safe point from RoomShell.
func _room_center() -> Vector3:
	return Vector3(_shell.width * 0.5, 0.0, _shell.depth * 0.5)


func _spawn_chest() -> void:
	var position := Vector3(_shell.width * 0.5, 0.0, _shell.depth * 0.5)
	_add_kit_piece("Chest_Gold", "Chest", Vector3(1.0, 0.7, 0.7),
		Color(0.55, 0.45, 0.2), 0.6, position)

	var interactable := _add_interactable(position + Vector3(0, 0.8, 0),
		"Open the chest", true)
	interactable.used.connect(_on_chest_used)


func _on_chest_used(_player: Node) -> void:
	for i in 3:
		var loot := Pickup.spawn()
		loot.kind = Pickup.Kind.FILAMENT
		loot.amount = _rng.randi_range(4, 7)
		loot.tint = Color(0.4, 0.95, 0.7)
		loot.position = Vector3(_shell.width * 0.5 + _rng.randf_range(-1.2, 1.2), 0.6,
			_shell.depth * 0.5 + _rng.randf_range(-1.2, 1.2))
		_host.add_child(loot)
	var part := _random_new_part()
	if part != &"":
		var loot := Pickup.spawn()
		loot.kind = Pickup.Kind.PART
		loot.part_id = part
		loot.tint = Color(1.0, 0.85, 0.4)
		loot.position = Vector3(_shell.width * 0.5, 0.9, _shell.depth * 0.5 - 1.2)
		_host.add_child(loot)
	# The crate always holds one throwable, so a player who never gets a corpse
	# drop still finds the grenade on the first three floors.
	var grenade := Pickup.spawn()
	grenade.kind = Pickup.Kind.GRENADE
	grenade.amount = 1
	grenade.tint = Color(0.95, 0.45, 0.3)
	grenade.position = Vector3(_shell.width * 0.5 - 1.0, 0.6, _shell.depth * 0.5 + 1.0)
	_host.add_child(grenade)
	# The crate always pays scrap too, so opening it is worth it even after the
	# whole catalogue is known. This is the payout the peddler's prices assume.
	var scrap := Pickup.spawn()
	scrap.kind = Pickup.Kind.COINS
	scrap.amount = _rng.randi_range(12, 20)
	scrap.tint = SCRAP_TINT
	scrap.position = Vector3(_shell.width * 0.5 + 1.0, 0.45, _shell.depth * 0.5 - 0.4)
	_host.add_child(scrap)


func _random_new_part() -> StringName:
	var candidates: Array[StringName] = []
	for part in GameState.catalog:
		if not GameState.has_blueprint(part.id):
			candidates.append(part.id)
	if candidates.is_empty():
		return &""
	return candidates[_rng.randi_range(0, candidates.size() - 1)]


## Adds spawned by a boss still belong to the room: they must keep the room
## from clearing and report their own death/loot like any other enemy.
func register_enemy(enemy: Enemy) -> void:
	if not enemies.has(enemy):
		enemies.append(enemy)
	if not enemy.died.is_connected(_on_enemy_died):
		enemy.died.connect(_on_enemy_died)


func _on_enemy_died(enemy: Node3D, position: Vector3) -> void:
	enemies.erase(enemy)
	_drop_loot(position, enemy is Boss)

	if enemies.is_empty():
		depleted.emit()


func _drop_loot(position: Vector3, from_boss: bool) -> void:
	var filament := Pickup.spawn()
	filament.kind = Pickup.Kind.FILAMENT
	filament.amount = _rng.randi_range(8, 16) if from_boss else _rng.randi_range(2, 5)
	filament.tint = Color(0.4, 0.95, 0.7)
	filament.position = position + Vector3(0, 0.4, 0)
	_host.add_child(filament)

	# Scrap is the shop currency, so every kill has to pay some or the peddler is
	# unreachable. Bosses pay a shop's worth in one go.
	var scrap := Pickup.spawn()
	scrap.kind = Pickup.Kind.COINS
	scrap.amount = _rng.randi_range(22, 30) if from_boss else _rng.randi_range(3, 6)
	scrap.tint = SCRAP_TINT
	scrap.position = position + Vector3(-0.5, 0.4, 0.35)
	_host.add_child(scrap)

	var ammo := Pickup.spawn()
	ammo.kind = Pickup.Kind.AMMO
	ammo.amount = 30 if from_boss else _rng.randi_range(6, 12)
	# Carry the actual type, not "whatever is loaded when touched". The notice,
	# the pool it fills and the save are then the same answer even if the player
	# swaps loads before walking over it.
	var family := Weapon.ammo_family(GameState.build, GameState.catalog)
	var load := GameState.ammo_def(GameState.selected_ammo)
	if load == null or load.family_name() != family:
		load = GameState.ammo_def(GameState.first_ammo_for_family(family))
	if load != null:
		ammo.ammo_id = load.id
	ammo.tint = Color(0.95, 0.8, 0.35)
	ammo.position = position + Vector3(0.4, 0.4, 0.2)
	_host.add_child(ammo)

	# Grenades are a floors 1-3 find, like the rest of the pack intake: the first
	# three floors teach the throw, later floors rely on the stack you kept.
	if depth <= 2 and (from_boss or _rng.randf() < 0.16):
		var grenade := Pickup.spawn()
		grenade.kind = Pickup.Kind.GRENADE
		grenade.amount = 1
		grenade.tint = Color(0.95, 0.45, 0.3)
		grenade.position = position + Vector3(0.7, 0.5, -0.3)
		_host.add_child(grenade)

	var guarantee := from_boss or GameState.first_kill_part_pending
	if guarantee or _rng.randf() < 0.12:
		var part := _random_new_part()
		if part != &"":
			if not from_boss:
				GameState.consume_first_kill_part()
			var loot := Pickup.spawn()
			loot.kind = Pickup.Kind.PART
			loot.part_id = part
			loot.tint = Color(1.0, 0.85, 0.4)
			loot.position = position + Vector3(-0.4, 0.6, -0.2)
			_host.add_child(loot)


## Stairs down, revealed only once the room is clear.
##
## The exit is a dark, stone-rimmed well with three solid steps descending from
## the room-side lip onto the black cap. It asks the shell for a clear square
## after the layout has run: the centre dais and the pillar block own the old
## fixed spot in three of five layouts, which buried the well under stone.
func spawn_exit() -> void:
	var center := Vector3(_shell.width * 0.5, 0.0, _shell.depth * 0.5)
	var preferred := center + Vector3(0.0, 0.0, -2.0)
	var position := _shell.clear_floor_spot(EXIT_CLEAR_SIZE, preferred)
	if position == Vector3.INF:
		position = preferred
		push_warning("No clear %.1f m square for the exit stairwell; using the room centre" % EXIT_CLEAR_SIZE.x)
	var toward := center - position
	var yaw := 0.0
	if Vector2(toward.x, toward.z).length() > 0.01:
		# The well's front is +Z; face it at the room centre so the flight always
		# descends away from the player. Quarter turns keep the collider box
		# axis-aligned for the clear-square test.
		yaw = round(rad_to_deg(atan2(toward.x, toward.z)) / 90.0) * 90.0
	_build_stairwell(position, yaw)
	_shell.reserve_spot(position)

	DungeonKit.add_omni_light(_host, position + Vector3(0, 2.0, 0),
		Color(0.5, 0.85, 1.0), 2.5, 9.0, 1.0)
	var interactable := _add_interactable(position + Vector3(0, 1.0, 0), "Descend", true)
	interactable.used.connect(func(_p: Node) -> void: exit_used.emit())


## The well under the exit: a near-black cap, three stone sides at the step
## height and three solid steps. Every collider is one of those visible pieces;
## there is deliberately no full-footprint box over the cap, because a 0.48 m
## lid would let the player jump onto an invisible surface and stand over the
## black hole. The dark band beyond the bottom step is the descent read.
func _build_stairwell(position: Vector3, yaw: float) -> void:
	var well := Node3D.new()
	well.name = "Stairwell"
	well.position = position
	well.rotation_degrees.y = yaw
	_host.add_child(well)

	var dark := MeshInstance3D.new()
	dark.name = "Darkness"
	var dark_box := BoxMesh.new()
	dark_box.size = Vector3(EXIT_STEP_WIDTH, 0.04, 3.4)
	dark.mesh = dark_box
	var dark_material := StandardMaterial3D.new()
	dark_material.albedo_color = Color(0.012, 0.011, 0.014)
	dark_material.roughness = 1.0
	dark.material_override = dark_material
	# The opening is on the +Z side, where the player stands; the dark cap and the
	# far rim run into -Z, the direction the flight descends.
	dark.position = Vector3(0.0, 0.02, -0.2)
	well.add_child(dark)

	var step_material := DungeonMaterials.prop_material("Stairs_Modular",
		Color(0.3, 0.28, 0.26), 0.9, zone)
	var nosing_material := StandardMaterial3D.new()
	nosing_material.albedo_color = Color(0.07, 0.065, 0.06)
	nosing_material.roughness = 1.0
	# The collider's front is at +1.9; the top step starts there and the rest
	# step back toward the dark cap.
	var front := EXIT_RIM_DEPTH * 0.5 - 0.2
	for index in EXIT_STEP_COUNT:
		var top := EXIT_STEP_HEAD - EXIT_STEP_RISE * float(index)
		var center_z := front - EXIT_STEP_DEPTH * (float(index) + 0.5)
		var step_height := maxf(0.04, top - 0.02)
		var step := MeshInstance3D.new()
		step.name = "Step%d" % index
		var step_box := BoxMesh.new()
		step_box.size = Vector3(EXIT_STEP_WIDTH, step_height, EXIT_STEP_DEPTH)
		step.mesh = step_box
		step.material_override = step_material
		step.position = Vector3(0.0, 0.02 + step_height * 0.5, center_z)
		well.add_child(step)
		# A descending flight shows treads, not risers, so from above the steps
		# merge into one stone plane. A dark nosing on each far edge restores the
		# step lines the eye needs, the same way a shadow under a real nosing does.
		var nosing := MeshInstance3D.new()
		nosing.name = "Nosing%d" % index
		var nosing_box := BoxMesh.new()
		nosing_box.size = Vector3(EXIT_STEP_WIDTH, 0.025, 0.05)
		nosing.mesh = nosing_box
		nosing.material_override = nosing_material
		nosing.position = Vector3(0.0, top + 0.0125,
			center_z - EXIT_STEP_DEPTH * 0.5 + 0.025)
		well.add_child(nosing)

	var rim_material := DungeonMaterials.prop_material("Column",
		Color(0.32, 0.29, 0.26), 0.92, zone)
	for spec in [
		[Vector3(EXIT_RIM_WIDTH, EXIT_RIM_HEIGHT, 0.34),
			Vector3(0.0, EXIT_RIM_HEIGHT * 0.5, -EXIT_RIM_DEPTH * 0.5 - 0.03)],
		[Vector3(0.6, EXIT_RIM_HEIGHT, EXIT_RIM_DEPTH),
			Vector3(-EXIT_STEP_WIDTH * 0.5 - 0.3, EXIT_RIM_HEIGHT * 0.5, -0.2)],
		[Vector3(0.6, EXIT_RIM_HEIGHT, EXIT_RIM_DEPTH),
			Vector3(EXIT_STEP_WIDTH * 0.5 + 0.3, EXIT_RIM_HEIGHT * 0.5, -0.2)],
	]:
		var rim := MeshInstance3D.new()
		var rim_box := BoxMesh.new()
		rim_box.size = spec[0]
		rim.mesh = rim_box
		rim.material_override = rim_material
		rim.position = spec[1]
		well.add_child(rim)

	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	# One box per visible stone piece: both side rims, the back rim and all three
	# steps. The black cap has no collider above the room floor, so the only
	# standable tops are the ones the player can see.
	var shapes: Array = [
		[Vector3(0.6, EXIT_RIM_HEIGHT, EXIT_RIM_DEPTH),
			Vector3(-EXIT_STEP_WIDTH * 0.5 - 0.3, EXIT_RIM_HEIGHT * 0.5, -0.2)],
		[Vector3(0.6, EXIT_RIM_HEIGHT, EXIT_RIM_DEPTH),
			Vector3(EXIT_STEP_WIDTH * 0.5 + 0.3, EXIT_RIM_HEIGHT * 0.5, -0.2)],
		[Vector3(EXIT_RIM_WIDTH, EXIT_RIM_HEIGHT, 0.34),
			Vector3(0.0, EXIT_RIM_HEIGHT * 0.5, -EXIT_RIM_DEPTH * 0.5 - 0.03)],
	]
	for index in EXIT_STEP_COUNT:
		var top := EXIT_STEP_HEAD - EXIT_STEP_RISE * float(index)
		shapes.append([
			Vector3(EXIT_STEP_WIDTH, top, EXIT_STEP_DEPTH),
			Vector3(0.0, top * 0.5, front - EXIT_STEP_DEPTH * (float(index) + 0.5)),
		])
	for spec in shapes:
		var shape := CollisionShape3D.new()
		var collider := BoxShape3D.new()
		collider.size = spec[0]
		shape.shape = collider
		shape.position = spec[1]
		body.add_child(shape)
	well.add_child(body)


## Stations all follow the same recipe: kit mesh, box fallback, one material,
## placed at a point. Keeping it here means a new station cannot forget the
## fallback or the material.
func _add_kit_piece(model: String, fallback_model: String, fallback_size: Vector3,
		color: Color, roughness: float, position: Vector3) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	var mesh := DungeonKit.mesh(model)
	if mesh == null and fallback_model != "":
		mesh = DungeonKit.mesh(fallback_model)
	if mesh == null:
		var box := BoxMesh.new()
		box.size = fallback_size
		mesh = box
	instance.mesh = mesh
	instance.material_override = DungeonMaterials.prop_material(model, color, roughness, zone)
	instance.position = position
	_host.add_child(instance)
	return instance


## Stations, chests and stairs all use the same prompt node; only the prompt and
## the one-shot flag differ.
func _add_interactable(position: Vector3, prompt: String,
		one_shot := false) -> Interactable:
	var interactable := Interactable.spawn()
	interactable.prompt_text = prompt
	interactable.one_shot = one_shot
	interactable.position = position
	_host.add_child(interactable)
	return interactable
