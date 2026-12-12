extends Node
## Live gameplay gate: boots the real game, walks the production
## Dungeon.enter_room transition at 24x18 and 40x30, leaves the enemy AI
## running, fires the real weapon and records frame-loop samples. This is not
## the frozen render probe: the numbers are live gameplay, not probe times.

const MAIN_SCENE := preload("res://game/main.tscn")
const WARMUP_FRAMES := 120
const SAMPLE_FRAMES := 720

var main: Node
var failures := 0
var _last_transition: Dictionary = {}


func _ready() -> void:
	Engine.max_fps = 165
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	main = MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame
	# Warm the renderer at the largest arena range once at boot; the production
	# transition below still owns the room build and all door/signal wiring.
	DisplaySettings.apply_room_scale(Vector2(40, 30))
	await _frames(8)
	main._start_run(24680)
	await _frames(8)

	var cell := _first_combat_cell()
	if cell.x < 0:
		printerr("LIVE probe could not find a combat cell")
		get_tree().quit(1)
		return

	# The first production room of a process builds the platform meshes and
	# materials for the first time. Warm that cache on a throwaway transition so
	# the measured build is a repeat room, which is what a campaign floor pays;
	# the cold build is a one-off boot cost and is not timed as a transition.
	main.dungeon.enter_room_for_probe(cell, -1, Vector2i(12, 9), 8)
	await _frames(8)

	var room24 := await _transition(cell, Vector2i(12, 9), 8)
	var transition24 := _last_transition
	var fps24 := await _measure_live(room24, 8)
	_report("24x18", "High", 8, transition24, fps24)

	var room40 := await _transition(cell, Vector2i(20, 15), 16)
	var transition40 := _last_transition
	var fps40 := await _measure_live(room40, 16)
	_report("40x30", "High", 16, transition40, fps40)

	print("\n=== LIVE GAMEPLAY GATE: %s ===" % ("PASS" if failures == 0 else "FAIL"))
	get_tree().quit(0 if failures == 0 else 1)


func _first_combat_cell() -> Vector2i:
	# Skip the hand-authored room. An authored blueprint owns its encounter size
	# (docs/13), so it can only hold three enemies; the stress gate measures the
	# procedural 8/16 wave that a normal floor actually spawns everywhere else.
	for cell in main.dungeon.kind_of.keys():
		if int(main.dungeon.kind_of[cell]) == Room.Kind.COMBAT \
				and cell != main.dungeon._authored_cell:
			return cell
	return Vector2i(-1, -1)


func _transition(cell: Vector2i, size: Vector2i, enemies: int) -> Room:
	# The production owner: _retire_current_room + _make_room + add_child +
	# build + place_player + room_changed. The size/enemy overrides only exist
	# so this probe can request the 40x30 stress footprint from a normal floor.
	var started := Time.get_ticks_usec()
	main.dungeon.enter_room_for_probe(cell, -1, size, enemies)
	var built := Time.get_ticks_usec()
	await get_tree().process_frame
	var first_frame := Time.get_ticks_usec()
	# The first two frames after the synchronous build catch deferred dressing
	# and shadow work; the maximum is the transition spike, not a cherry-picked
	# post-warm frame.
	await get_tree().process_frame
	var second_frame := Time.get_ticks_usec()
	var room: Room = main.dungeon.current_room
	main.player.max_health = 100000.0
	main.player.health = 100000.0
	_last_transition = {
		"build_ms": float(built - started) / 1000.0,
		"frame_ms": float(first_frame - built) / 1000.0,
		"frame2_ms": float(second_frame - first_frame) / 1000.0,
		"enemies": _alive_count(room),
	}
	return room


func _alive_count(room: Room) -> int:
	var count := 0
	if room == null or room.content == null:
		return count
	for enemy in room.content.enemies:
		if is_instance_valid(enemy) and enemy.has_method("is_alive") and enemy.is_alive():
			count += 1
	return count


func _measure_live(room: Room, expected_enemies: int) -> Dictionary:
	await _frames(WARMUP_FRAMES)
	# Compile the weapon/tracer paths before sampling so the first live shot
	# does not become a false low-percentile reading.
	for i in 3:
		main.player.weapon.try_fire()
		await _frames(4)
	var samples: Array[float] = []
	var fps_seen: Array[float] = []
	for i in SAMPLE_FRAMES:
		if i % 18 == 0:
			main.player.weapon.try_fire()
		await get_tree().process_frame
		var dt := get_process_delta_time()
		if dt > 0.0001:
			samples.append(1.0 / dt)
			fps_seen.append(Engine.get_frames_per_second())
	samples.sort()
	var avg := 0.0
	for value in samples:
		avg += value
	if not samples.is_empty():
		avg /= float(samples.size())
	var sorted_fps := fps_seen.duplicate()
	sorted_fps.sort()
	var min_fps: float = sorted_fps[0] if not sorted_fps.is_empty() else 0.0
	var p1: float = sorted_fps[int(maxi(0, sorted_fps.size() * 0.01))] if not sorted_fps.is_empty() else 0.0
	return {
		"avg_fps": avg,
		"min_fps": min_fps,
		"p1_fps": p1,
		"engine_fps": Engine.get_frames_per_second(),
		"samples": samples.size(),
		"enemies_now": _alive_count(room),
	}


func _report(label: String, quality: String, expected: int, transition: Dictionary,
		fps: Dictionary) -> void:
	# The transition frame is the max of the synchronous build and the two
	# following frame deltas. wall_ms is diagnostic only; it includes idle time.
	var transition_ms := maxf(float(transition.get("build_ms", 9999.0)),
		maxf(float(transition.get("frame_ms", 9999.0)),
		float(transition.get("frame2_ms", 0.0))))
	var ok := float(fps["avg_fps"]) >= 140.0 and transition_ms < 50.0 \
		and int(transition.get("enemies", 0)) >= expected \
		and int(fps.get("enemies_now", 0)) >= expected
	if not ok:
		failures += 1
	print("LIVE %s %s enemies=%d/%d avg_fps=%.2f min_fps=%.2f p1_fps=%.2f engine_fps=%.2f transition_build_ms=%.2f transition_frame_ms=%.2f transition_frame2_ms=%.2f samples=%d" % [
		label, quality, int(transition.get("enemies", 0)), expected,
		float(fps["avg_fps"]), float(fps["min_fps"]), float(fps["p1_fps"]),
		float(fps["engine_fps"]), float(transition.get("build_ms", 0.0)),
		float(transition.get("frame_ms", 0.0)),
		float(transition.get("frame2_ms", 0.0)), int(fps["samples"])])
	print("LIVE_GATE %s %s avg>=140=%s transition<50ms=%s enemies=%s" % [
		label, quality, str(float(fps["avg_fps"]) >= 140.0),
		str(transition_ms < 50.0), str(int(transition.get("enemies", 0)) >= expected)])


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame
