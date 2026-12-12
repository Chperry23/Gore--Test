extends Node
## Full-run test: start a run, use the bench and the shop, then clear all six
## floors through the same signals the game uses, and check the win screen.
##
##   godot --headless --path . res://tools/playthrough_test.tscn

var main: Node
var checks := 0
var failures := 0
var _guard := TestSaveGuard.new()

## A5: one production room per raised-geometry archetype plus the boss floor.
## Platform tops are player-only by design, so the player stands on the floor and
## the risk under test is a ground enemy stalling on its way to a reachable
## target: a dais face, a parapet, a stair side or a crate cluster.
## Local metres (the test room is the production 24 x 18 m). Each pair is placed
## so the straight line meets that archetype's defining geometry: the dais, the
## colonnade and its centre block, the balcony stair, a cross walkway and the
## cluster ledge. The probe asserts the line really is obstructed, so if the
## layout moves the test says so instead of quietly measuring an open floor.
const REACH_CASES := [
	{"name": "dais", "layout": RoomDressing.Layout.DAIS, "kind": RoomTypes.Kind.COMBAT,
		"from": Vector2(12.0, 2.5), "to": Vector2(12.0, 15.5), "cross": true},
	{"name": "pillars", "layout": RoomDressing.Layout.PILLARS, "kind": RoomTypes.Kind.COMBAT,
		"from": Vector2(12.0, 3.0), "to": Vector2(12.0, 15.0), "cross": true},
	{"name": "balcony", "layout": RoomDressing.Layout.BALCONY, "kind": RoomTypes.Kind.COMBAT,
		"from": Vector2(16.5, 5.0), "to": Vector2(21.5, 5.0), "cross": true},
	{"name": "cross", "layout": RoomDressing.Layout.CROSS, "kind": RoomTypes.Kind.COMBAT,
		"from": Vector2(6.0, 4.0), "to": Vector2(6.0, 13.5), "cross": true},
	{"name": "cluster", "layout": RoomDressing.Layout.CLUSTER, "kind": RoomTypes.Kind.COMBAT,
		"from": Vector2(12.0, 9.0), "to": Vector2(12.0, 2.0), "cross": true},
	# The boss arena deliberately clears its centre; this case proves the finished
	# boss floor is walkable end to end, with its colonnade still in the way.
	{"name": "boss floor", "layout": RoomDressing.Layout.PILLARS, "kind": RoomTypes.Kind.BOSS,
		"from": Vector2(12.0, 3.0), "to": Vector2(12.0, 15.0), "cross": false},
]


func _ready() -> void:
	# This pass starts and wins real runs, which advances ascension and writes
	# meta. Snapshot the player's files so a gate run cannot change their save.
	_guard.backup()
	await get_tree().process_frame
	print("=== GUNPRINT PLAYTHROUGH ===")
	var scene := load("res://game/main.tscn") as PackedScene
	main = scene.instantiate()
	add_child(main)
	await _frames(3)
	main._start_run(20241130)
	await _frames(10)

	await _check_print()
	await _check_scrap()
	await _check_shop()
	await _check_player_routes()

	for floor in GameState.run_tuning.floors_per_run:
		await _clear_floor(floor)

	await _frames(10)
	_expect("win screen is showing", main.end_screen.visible and main.end_screen.won)
	# Regression: the end screen used to read "floor 7 of 6" after a win.
	_expect("win screen reports the real floor count",
		GameState.floors_reached() == GameState.run_tuning.floors_per_run,
		"(reported %d of %d)" % [GameState.floors_reached(), GameState.run_tuning.floors_per_run])
	_expect("run is closed out", not GameState.run_active)
	_expect("between-floor save was cleaned up", not GameState.has_saved_run())
	_expect("meta save exists for the next run",
		FileAccess.file_exists("user://gunprint_meta.json"))
	_expect("kills were recorded", GameState.kills >= GameState.run_tuning.floors_per_run,
		"(%d)" % GameState.kills)

	await _check_enemy_reachability()
	await _check_steer_reset()
	await _check_death()

	_guard.restore()
	print("\n=== %d checks, %d failures ===" % [checks, failures])
	if failures > 0:
		printerr("PLAYTHROUGH FAILED")
	get_tree().quit(0 if failures == 0 else 1)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


## Movement measurements are timed in fixed physics steps. A headless main loop
## runs process frames far faster than 60 Hz, so a "half second" of process
## frames can be a few physics ticks: the jump is then sampled in mid-air and a
## working route reads as broken.
func _physics_frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _expect(label: String, condition: bool, detail := "") -> void:
	checks += 1
	if condition:
		print("  PASS  %s" % label)
	else:
		failures += 1
		printerr("  FAIL  %s %s" % [label, detail])


func _check_print() -> void:
	print("\n-- bench print --")
	main._open_bench()
	await _frames(2)
	var filament_def: FilamentDef = GameState.filament_by_id(&"pla_basic")
	var saved_failure := filament_def.failure_chance
	filament_def.failure_chance = 0.0
	GameState.add_filament(300)

	var cells := 0
	for i in main.bench.working.placements.size():
		var part := GameState.part_by_id(main.bench.working.part_id_at(i))
		if part != null:
			cells += part.cell_area()
	var expected_cost: int = filament_def.print_cost(cells)
	var before: int = GameState.filament
	var placements_before: int = main.bench.working.placements.size()

	main.bench._on_print()
	await _frames(2)
	_expect("printing charges the right amount",
		GameState.filament == before - expected_cost,
		"(%d -> %d, expected -%d)" % [before, GameState.filament, expected_cost])
	_expect("printed build became the active gun",
		GameState.build != null and GameState.build.placements.size() == placements_before)
	_expect("weapon re-equipped from the build", main.player.weapon.magazine > 0)

	filament_def.failure_chance = saved_failure
	main._close_bench()
	await _frames(2)
	_expect("bench closed again", not main.bench.visible and main.state == main.State.PLAY)


## Scrap is the only currency the peddler takes, and `_drop_loot` is the only
## thing that mints it. The shop check below injects coins through `add_coins`,
## so without this a build that stopped dropping scrap would still pass every
## gate and the shop would quietly become a dead room again.
func _check_scrap() -> void:
	print("\n-- scrap drops --")
	var room: Room = main.dungeon.current_room
	_expect("current room has generated content", room != null and room.content != null)
	if room == null or room.content == null:
		return
	var before := _coins(room).size()
	var existing := room.get_children()

	# Through the death handler, not `_drop_loot` directly: the line that matters
	# to the feature is the hookup inside it, and a test that calls the drop
	# itself would keep passing if that hookup were deleted.
	room.content._on_enemy_died(null, Vector3.ZERO)
	var after_kill := _coins(room)
	_expect("an enemy kill drops scrap",
		after_kill.size() == before + 1 and after_kill[-1].amount >= 3 and after_kill[-1].amount <= 6,
		"(%d piles, amount %d)" % [after_kill.size(), after_kill[-1].amount if not after_kill.is_empty() else -1])

	room.content._drop_loot(Vector3.ZERO, true)
	var after_boss := _coins(room)
	_expect("a boss pays several rooms of scrap",
		after_boss.size() == before + 2 and after_boss[-1].amount >= 22 and after_boss[-1].amount <= 30,
		"(amount %d)" % [after_boss[-1].amount if after_boss.size() > before + 1 else -1])

	room.content._on_chest_used(null)
	var after_chest := _coins(room)
	_expect("the crate always holds scrap",
		after_chest.size() == before + 3 and after_chest[-1].amount >= 12 and after_chest[-1].amount <= 20,
		"(amount %d)" % [after_chest[-1].amount if after_chest.size() > before + 2 else -1])

	# Leave the room as it was found: the drops are real nodes the rest of the run
	# would otherwise walk over, and the crate also pays filament, a part and a
	# grenade on top of the scrap counted above.
	for child in room.get_children():
		if child is Pickup and not existing.has(child):
			child.queue_free()
	await _frames(2)


func _coins(room: Node) -> Array:
	var out: Array = []
	for child in room.get_children():
		if child is Pickup and (child as Pickup).kind == Pickup.Kind.COINS:
			out.append(child)
	return out


func _check_shop() -> void:
	print("\n-- shop --")
	GameState.add_coins(100)
	var coins: int = GameState.coins
	var filament: int = GameState.filament
	main._open_shop()
	await _frames(2)
	_expect("shop opens", main.shop.visible)
	main.shop._buy(0)
	await _frames(2)
	_expect("shop took scrap", GameState.coins == coins - 18,
		"(%d -> %d)" % [coins, GameState.coins])
	_expect("shop gave filament", GameState.filament == filament + 20,
		"(%d -> %d)" % [filament, GameState.filament])
	main._close_shop()
	await _frames(2)
	_expect("shop closes", not main.shop.visible)


func _clear_floor(index: int) -> void:
	print("\n-- floor %d --" % (index + 1))
	_expect("floor index is in step", GameState.floor_index == index,
		"(game on %d, expected %d)" % [GameState.floor_index, index])

	var kinds: Dictionary = main.dungeon.plan.get("kinds", {})
	var boss_cell := Vector2i(-1, -1)
	for cell in kinds.keys():
		if int(kinds[cell]) == FloorplanGenerator.Kind.BOSS:
			boss_cell = cell
	_expect("floor has a boss room", boss_cell.x >= 0)
	if boss_cell.x < 0:
		return

	main.dungeon.enter_room(boss_cell, 0)
	await _frames(5)
	var room: Room = main.dungeon.current_room
	_expect("boss room built", room != null)
	if room == null:
		return

	var bosses := 0
	for child in room.get_children():
		if child is Boss:
			bosses += 1
	_expect("boss floor spawns the boss" if GameState.is_boss_floor()
		else "normal floor spawns a heavy wave", bosses == (1 if GameState.is_boss_floor() else 0),
		"(%d bosses)" % bosses)

	for round_index in 120:
		if room.content.enemies.is_empty():
			break
		for enemy in room.content.enemies.duplicate():
			if is_instance_valid(enemy):
				enemy.take_damage(99999.0, enemy.global_position, Vector3.FORWARD)
		await get_tree().process_frame
	_expect("the room is cleared", room.cleared_flag)

	if not GameState.is_boss_floor():
		var exit := _find_exit(room)
		_expect("stairs appear once clear", exit != null)
		if exit != null:
			exit.interact(main.player)

	for wait in 600:
		if GameState.floor_index != index:
			break
		await get_tree().process_frame
	_expect("floor advanced", GameState.floor_index == index + 1,
		"(now %d)" % GameState.floor_index)


# ------------------------------------------------------------ throwaway rooms

## Probe rooms stand on empty ground far outside the dungeon. Each probe family
## keeps its own x band so a room still being freed cannot overlap the next
## case's measurement, and the 40 m pitch is wider than the 24 m room itself.
const ROUTE_ROOM_X := 9400.0
const REACH_ROOM_X := 8200.0
const STEER_ROOM_X := 9000.0
const PROBE_ROOM_PITCH := 40.0

## Passed as `layout` when a probe wants an empty floor. It deliberately does
## not mean what `Room.layout_override`'s -1 means ("let the seed pick"): the
## helper only ever composes a layout it was handed by name.
const MEASURE_ONLY := -1


## The one room all three probes measure in: one door, no random prop scatter,
## no fight that would move the subject, and the production 24 x 18 m footprint.
## `layout` forces one raised-geometry archetype; MEASURE_ONLY leaves the floor
## clear for a measure-only lane. The room's own wave is disabled here so it
## cannot move the subject; a probe that needs an enemy spawns exactly the one
## it measures.
##
## Returns null when the room cannot assemble, so a broken build fails the
## caller's check instead of erroring inside a measurement.
func _probe_room(kind: int, room_x: float, layout := MEASURE_ONLY) -> Room:
	var room := (load("res://scenes/dungeon/room.tscn") as PackedScene).instantiate() as Room
	room.kind = kind
	room.zone = 0
	room.depth = 1
	room.size_cells = Vector2i(12, 9)
	room.doors = [Room.Dir.NORTH]
	# Coverage is 0 so the forced archetype or the probe's own obstacles are the
	# only geometry in the way.
	room.prop_count_base = 0
	room.prop_count_step = 0
	room.combat_enemy_base = 1
	room.combat_enemy_step = 0
	room.combat_enemy_max = 1
	room.kaykit_dressing = false
	if layout == MEASURE_ONLY:
		room.compose_layout = false
	else:
		room.layout_override = layout
	room.player = main.player
	room.position = Vector3(room_x, 0.0, 0.0)
	main.add_child(room)
	room.build()
	room.fall_recovery_y = -1000.0
	await _frames(3)
	if room.shell == null or room.dressing == null or room.content == null:
		room.queue_free()
		return null
	for enemy in room.content.enemies:
		if enemy is CollisionObject3D:
			(enemy as CollisionObject3D).collision_layer = 0
			(enemy as CollisionObject3D).collision_mask = 0
		enemy.process_mode = Node.PROCESS_MODE_DISABLED
		enemy.visible = false
	return room


## The player is a CharacterBody3D with no step-up logic: a 0.45 m face is a
## wall unless a jump carries the capsule onto it, and a stair is only walkable
## if the slope really is under floor_max_angle. These cases drive the production
## controller itself in real generated rooms (real jump/move actions, fixed-step
## physics) and assert the settled capsule height, so a kit with a missing
## collider or an over-steep stair fails here instead of in a playtest.
## Local metres; the room is the production 24 x 18 m.
const PLAYER_CASES := [
	# The dais is an 8 x 8 block whose west face is x = 8 at 0.45 m. The player
	# walks into it and jumps, the one-press move the kit is sized around.
	{"name": "dais step 0.45 m", "layout": RoomDressing.Layout.DAIS,
		"from": Vector2(7.2, 9.0), "top": 0.1, "look": Vector3(1.0, 0.0, 0.0),
		"surface": 0.45, "jump": true, "walk": 36},
	# The cluster's first two slabs: 0.45 m top x 3.68-6.88, then 0.9 m top from
	# x 6.88. Start standing on the first block and jump onto the second.
	{"name": "chain 0.45 -> 0.9 m", "layout": RoomDressing.Layout.CLUSTER,
		"from": Vector2(6.2, 5.04), "top": 0.55, "look": Vector3(1.0, 0.0, 0.0),
		"surface": 0.9, "jump": true, "walk": 26},
	# The balcony's only route: the 35.3-degree stair at x = 19.2 runs north from
	# z = 7.4 and tops out at 2.55 m, 0.15 m above the 2.4 m deck. A 20.6-degree
	# bevel carries the last 0.4 m, so the capsule walks up and back down it. No
	# jump: if the ramp is unclimbable the capsule stays on the floor and the
	# assertion says so.
	{"name": "mezzanine stair 2.4 m", "layout": RoomDressing.Layout.BALCONY,
		"from": Vector2(19.2, 8.6), "top": 0.1, "look": Vector3(0.0, 0.0, -1.0),
		"surface": 2.4, "jump": false, "walk": 300},
]


func _check_player_routes() -> void:
	print("\n-- player routes --")
	var player: Player = main.player
	var origin := player.global_position
	var yaw := player.rotation.y
	player.velocity = Vector3.ZERO
	var exercised := 0
	for i in PLAYER_CASES.size():
		var spec: Dictionary = PLAYER_CASES[i]
		var room := await _probe_room(RoomTypes.Kind.COMBAT,
			ROUTE_ROOM_X + float(i) * PROBE_ROOM_PITCH, int(spec["layout"]))
		if room == null:
			_expect("%s: player mounts the surface" % spec["name"], false, "(room did not build)")
			continue
		if room.dressing.layout != int(spec["layout"]):
			_expect("%s: player mounts the surface" % spec["name"], false,
				"(built layout %s instead of the forced archetype)" % room.dressing.layout_name)
			room.queue_free()
			await _frames(2)
			continue
		var base := room.global_position
		var local: Vector2 = spec["from"]
		var start := Vector3(base.x + local.x, base.y + float(spec["top"]), base.z + local.y)
		var look: Vector3 = spec["look"]
		player.teleport_to(start, start + look)
		player.velocity = Vector3.ZERO
		await _physics_frames(8)
		# Real actions, not a velocity pulse: the jump goes through _try_jump and
		# the forward walk through the same input map a player uses.
		Input.action_press("move_forward")
		await _physics_frames(14)
		if bool(spec["jump"]):
			Input.action_press("jump")
		await _physics_frames(int(spec["walk"]))
		Input.action_release("jump")
		Input.action_release("move_forward")
		await _physics_frames(20)
		var expected := base.y + float(spec["surface"])
		var measured := player.global_position.y
		var landed := player.is_on_floor() and absf(measured - expected) <= 0.08
		var detail := "(layout %s, surface %.2f m, landed at %.2f m at (%.1f, %.1f), on floor %s)" % [
			room.dressing.layout_name, float(spec["surface"]), measured - base.y,
			player.global_position.x - base.x, player.global_position.z - base.z, player.is_on_floor()]
		_expect("%s: player mounts the surface" % spec["name"], landed, detail)
		var settled := true
		for j in 20:
			await get_tree().physics_frame
			if not player.is_on_floor() or absf(player.global_position.y - expected) > 0.08:
				settled = false
				break
		_expect("%s: player stays on the surface" % spec["name"], settled, detail)
		if not bool(spec["jump"]):
			# Walk the whole stair back down. Without a walkable descent the player
			# is stuck on the deck behind the 0.15 m stair-head lip.
			player.rotation.y += PI
			Input.action_press("move_forward")
			# The capsule crosses the 0.15 m deck-to-stair-head bevel in a single
			# physics frame at walking speed, so this walks the whole stair and
			# cannot sample the bevel itself (measured); the bevel is smoothing.
			await _physics_frames(300)
			Input.action_release("move_forward")
			await _physics_frames(10)
			var down := player.global_position.y - base.y
			# The descent only proves the stair when the ascent did: in a build
			# with no platform collider the player would walk the empty floor
			# back down and this check would pass on an impossible route.
			_expect("%s: player walks back down to the floor" % spec["name"],
				landed and player.is_on_floor() and down <= 0.1,
				"(started on the surface %s, measured %.2f m above the floor, on floor %s)" % [
					landed, down, player.is_on_floor()])
			if player.is_on_floor() and down <= 0.1:
				print("        %s walked back down to %.2f m" % [spec["name"], down])
		if landed:
			# The gate log carries the measurement, not just the verdict.
			print("        %s landed at %.2f m" % [spec["name"], measured - base.y])
		exercised += 1
		room.queue_free()
		await _frames(2)
	player.teleport_to(origin, origin + Vector3(0.0, 0.0, -1.0))
	player.rotation.y = yaw
	player.velocity = Vector3.ZERO
	_expect("player route probe exercised every raised-geometry route",
		exercised == PLAYER_CASES.size(), "(%d of %d)" % [exercised, PLAYER_CASES.size()])


## Distance from a point to a block's footprint, in metres, ignoring height.
func _block_gap(local: Vector3, center: Vector2) -> float:
	var dx := maxf(0.0, absf(local.x - center.x) - 0.6)
	var dz := maxf(0.0, absf(local.z - center.y) - 1.5)
	return sqrt(dx * dx + dz * dz)


## The steering case's three verdicts, shared with the room-build failure path so
## one case can never report one label from one branch and a different label from
## the other.
const STEER_CONTACT := "enemy threads two successive blocks (steering reset)"
const STEER_RESET := "steering reset clears side and flip on a clear line"
const STEER_CLEARANCE := "enemy rounds both blocks without entering one"


## The stale-flip case: an enemy blocked by one obstacle, then a clear lane, then
## a second obstacle. `_steer_around` resets side and flip when the direct line
## clears. Removing the reset still reaches the player (measured 2.14 m against
## 2.15 m), so contact is not the discriminator: this case asserts the reset
## itself, side and flip zero while the lane is clear. Two 1 m slabs with a
## 2.8 m lane between them is the smallest shape that produces the sequence.
func _check_steer_reset() -> void:
	print("\n-- steering reset --")
	var player: Player = main.player
	var origin := player.global_position
	var yaw := player.rotation.y
	player.set_physics_process(false)
	player.velocity = Vector3.ZERO
	var room := await _probe_room(RoomTypes.Kind.COMBAT, STEER_ROOM_X)
	if room == null:
		# Three checks, not a crash: a broken build still has to fail this case.
		_expect(STEER_CONTACT, false, "(room did not build)")
		_expect(STEER_RESET, false, "(room did not build)")
		_expect(STEER_CLEARANCE, false, "(room did not build)")
		player.set_physics_process(true)
		player.velocity = Vector3.ZERO
		return
	PlatformKit.slab(room, room.shell, Vector2(10.0, 9.0), Vector2(1.2, 3.0), 1.0, room.zone)
	PlatformKit.slab(room, room.shell, Vector2(14.0, 9.0), Vector2(1.2, 3.0), 1.0, room.zone)
	var enemy := Enemy.spawn()
	enemy.configure("thrall", 1, 0)
	enemy.target = player
	enemy.damage = 0.0
	room.add_child(enemy)
	var floor_y := room.global_position.y + 0.1
	enemy.global_position = Vector3(room.global_position.x + 5.0, floor_y, room.global_position.z + 9.0)
	player.global_position = Vector3(room.global_position.x + 19.0, floor_y, room.global_position.z + 9.0)
	await _frames(2)
	var scale_before := Engine.time_scale
	Engine.time_scale = 2.0
	var contact := enemy.attack_range + 0.35
	var closest := INF
	var steered := false
	var line_cleared := false
	var reset_seen := false
	var obstacle_gap := INF
	var space := enemy.get_world_3d().direct_space_state
	for i in 600:
		await get_tree().physics_frame
		if not is_instance_valid(enemy):
			break
		var local := enemy.global_position - room.global_position
		# The enemy's capsule radius is clamped to at least 0.3 m, so a route
		# that goes around keeps its centre off each block; a flip into a face
		# would sit inside that radius. Measured against the two 1.2 x 3 m blocks.
		obstacle_gap = minf(obstacle_gap, _block_gap(local, Vector2(10.0, 9.0)))
		obstacle_gap = minf(obstacle_gap, _block_gap(local, Vector2(14.0, 9.0)))
		if not steered:
			steered = enemy._steer_side != 0.0
		elif not line_cleared:
			# The exact predicate the reset branch uses.
			var to_target := player.global_position - enemy.global_position
			to_target.y = 0.0
			if enemy._heading_clear(space, enemy.global_position,
					to_target.normalized(), enemy.STEER_RANGE):
				line_cleared = true
		elif not reset_seen:
			# The clear frame can land between the enemy's own steering calls, so
			# poll the lane for the reset instead of sampling one instant. The side
			# is only ever zeroed by that branch once a block has been engaged.
			if is_zero_approx(enemy._steer_side) and is_zero_approx(enemy._steer_flip):
				reset_seen = true
		closest = minf(closest, enemy.global_position.distance_to(player.global_position))
		if closest <= contact:
			break
	Engine.time_scale = scale_before
	_expect(STEER_CONTACT, closest <= contact,
		"(closest %.2f m, needs <= %.2f m)" % [closest, contact])
	_expect(STEER_RESET, reset_seen,
		"(cleared %s, reset never observed inside the lane)" % line_cleared)
	_expect(STEER_CLEARANCE, obstacle_gap >= 0.35,
		"(centre came %.2f m to a block face, needs >= 0.35 m)" % obstacle_gap)
	if closest <= contact:
		print("        steering reset: cleared %s, reset seen %s, block gap %.2f m, closed to %.2f m" % [
			line_cleared, reset_seen, obstacle_gap, closest])
	room.queue_free()
	await _frames(2)
	player.teleport_to(origin, origin + Vector3(0.0, 0.0, -1.0))
	player.rotation.y = yaw
	player.velocity = Vector3.ZERO
	player.set_physics_process(true)


## A5, exercised rather than described. The live run clears rooms by killing
## their enemies instantly, which would never expose a stall, so this builds six
## real rooms with the production archetype layouts and runs one melee thrall
## from the far side of each toward a stationary player. Failure prints the
## layout, the closest approach and both positions, because the fix belongs in
## the geometry or the steering, not in this assertion.
func _check_enemy_reachability() -> void:
	print("\n-- A5 enemy reachability --")
	var player: Player = main.player
	var origin := player.global_position
	var yaw := player.rotation.y
	player.set_physics_process(false)
	player.velocity = Vector3.ZERO
	var scale_before := Engine.time_scale
	# Six full rooms at real walking speed would add minutes to the gate; 2x keeps
	# the same fixed-step physics while halving the wall-clock time.
	Engine.time_scale = 2.0
	var exercised := 0
	for i in REACH_CASES.size():
		var spec: Dictionary = REACH_CASES[i]
		var room := await _probe_room(int(spec["kind"]),
			REACH_ROOM_X + float(i) * PROBE_ROOM_PITCH, int(spec["layout"]))
		if room == null:
			_expect("%s: ground enemy reaches the player" % spec["name"], false,
				"(room did not build)")
			continue
		if room.dressing.layout != int(spec["layout"]):
			_expect("%s: ground enemy reaches the player" % spec["name"], false,
				"(built layout %s instead of the forced archetype)" % room.dressing.layout_name)
			room.queue_free()
			await _frames(2)
			continue
		var result := await _reach_check(room, spec)
		_expect("%s: ground enemy reaches the player" % spec["name"], result["ok"], result["detail"])
		if result["ok"]:
			# The gate log carries the measurement, not just the verdict.
			print("        %s %s" % [spec["name"], result["detail"]])
		exercised += 1
		room.queue_free()
		await _frames(2)
	Engine.time_scale = scale_before
	player.set_physics_process(true)
	player.teleport_to(origin, origin + Vector3(0.0, 0.0, -1.0))
	player.rotation.y = yaw
	player.velocity = Vector3.ZERO
	_expect("reachability probe exercised every raised-geometry archetype",
		exercised == REACH_CASES.size(), "(%d of %d)" % [exercised, REACH_CASES.size()])


func _reach_check(room: Room, spec: Dictionary) -> Dictionary:
	var from: Vector2 = spec["from"]
	var to: Vector2 = spec["to"]
	var floor_y := room.global_position.y + 0.1
	var start := Vector3(room.global_position.x + from.x, floor_y, room.global_position.z + from.y)
	var goal := Vector3(room.global_position.x + to.x, floor_y, room.global_position.z + to.y)
	if not _point_clear(start) or not _point_clear(goal):
		return {"ok": false, "detail": "(crossing anchors %s -> %s are inside geometry)" % [str(from), str(to)]}
	var span := start.distance_to(goal)
	var must_cross := bool(spec["cross"])
	# One ray at the same 0.32 m the steering probes: if this line is clear, the
	# enemy could walk straight and the case would not prove anything about the
	# new geometry.
	var blocked := _blocked_fraction(start, goal) > 0.0
	if must_cross and not blocked:
		return {"ok": false, "detail": "(straight %.1f m crossing is unobstructed; the case is not testing the room's geometry)" % span}
	var enemy := Enemy.spawn()
	enemy.configure("thrall", 1, 0)
	enemy.target = main.player
	# The measurement is contact, not damage: the player is a fixture here and a
	# real hit would knock it out of position and contaminate the distance.
	enemy.damage = 0.0
	room.add_child(enemy)
	enemy.global_position = start
	main.player.global_position = goal
	await _frames(2)
	var contact := enemy.attack_range + 0.35
	var closest := INF
	var stalled_at := enemy.global_position
	var path := 0.0
	var previous := enemy.global_position
	for i in 300:
		await get_tree().physics_frame
		if not is_instance_valid(enemy):
			break
		path += previous.distance_to(enemy.global_position)
		previous = enemy.global_position
		var distance := enemy.global_position.distance_to(main.player.global_position)
		if distance < closest:
			closest = distance
			stalled_at = enemy.global_position
		if closest <= contact:
			# Contact stops the enemy ~2 m short of the player's centre, so the
			# straight distance it actually had to cover is span - closest.
			var detour := path - (span - closest)
			var crossed := blocked and detour >= 0.5
			var detail := "(straight %.1f m, blocked %s, walked %.1f m, detour %.1f m, closed to %.2f m)" % [
				span, str(blocked), path, detour, closest]
			if must_cross and not crossed:
				return {"ok": false, "detail": detail + " -- the crossing did not use the room's geometry"}
			return {"ok": true, "detail": detail}
	return {"ok": false, "detail": "(layout %s, closest %.2f m, enemy %s, player %s, needs <= %.2f m)" % [
		room.dressing.layout_name, closest, str(stalled_at), str(main.player.global_position), contact]}



## True when a standing body fits at this floor point: both the ankle and chest
## samples are outside room geometry.
func _point_clear(point: Vector3) -> bool:
	for height in [0.3, 1.3]:
		var query := PhysicsPointQueryParameters3D.new()
		query.position = point + Vector3(0.0, height, 0.0)
		query.collision_mask = 1
		query.exclude = [main.player.get_rid()]
		query.collide_with_areas = false
		if not main.player.get_world_3d().direct_space_state.intersect_point(query).is_empty():
			return false
	return true


## Fraction of the straight crossing that runs through solid geometry at the
## enemy's 0.32 m probe height. Endpoint quarters are skipped because the goal
## sits beside props and the start beside the doorway ring.
func _blocked_fraction(a: Vector3, b: Vector3) -> float:
	var hits := 0
	var samples := 12
	for s in samples:
		var t := 0.15 + 0.7 * float(s) / float(samples - 1)
		var base := a.lerp(b, t)
		for height in [0.3, 0.9, 1.3]:
			var query := PhysicsPointQueryParameters3D.new()
			query.position = base + Vector3(0.0, height, 0.0)
			query.collision_mask = 1
			query.exclude = [main.player.get_rid()]
			query.collide_with_areas = false
			if not main.player.get_world_3d().direct_space_state.intersect_point(query).is_empty():
				hits += 1
				break
	return float(hits) / float(samples)


func _check_death() -> void:
	print("\n-- death --")
	main._on_new_run()
	await _frames(12)
	_expect("second run starts", GameState.run_active and main.player != null)
	main.player.take_damage(99999.0, Vector3.ZERO, Vector3.FORWARD)
	await _frames(6)
	_expect("death ends the run", main.end_screen.visible and not main.end_screen.won)
	_expect("run is inactive after death", not GameState.run_active)


func _find_exit(room: Room) -> Interactable:
	for child in room.get_children():
		if child is Interactable and (child as Interactable).prompt_text == "Descend":
			return child
	return null
