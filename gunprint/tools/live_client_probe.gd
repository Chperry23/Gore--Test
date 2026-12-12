extends Node
## Live-client evidence: boots the real `game/main.tscn` (HUD, menu flow, actual
## dungeon rooms), starts a run, drives production input, and keeps 1280x720
## frames under `screenshots/live_client/`.
##
##   ./tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . \
##     --resolution 1280x720 --position 60,60 res://tools/live_client_probe.tscn
##
## The window must be real: the frames are captured from the running viewport,
## not from a headless renderer. The shipped dungeon is deliberately dark at
## the wall edges, so the probe adds one warm evidence light near the subject
## (the kick probe does the same) instead of changing the game's lighting.
## Checks:
##   a) the rigged body is visible in the T third-person view,
##   b) Space fires a wall jump off a real room wall,
##   c) the lengthened boot reaches and shoves an enemy at 1.9 m.

const MAIN_SCENE := preload("res://game/main.tscn")
const OUT_DIR := "res://screenshots/live_client"
const SEED := 919191

var main: Node
var player: Player
var room: Room
var checks: int = 0
var failures: int = 0
var readout: Dictionary = {}
var frames: Dictionary = {}
var _finished := false
var _light: OmniLight3D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	readout = {"checks": [], "frames": frames, "seed": SEED}
	# The probe must never leave a client running if a wait is missed.
	get_tree().create_timer(120.0, true).timeout.connect(_watchdog)
	await _run()
	_finish()


func _watchdog() -> void:
	if _finished:
		return
	print("LIVE CLIENT watchdog: probe did not finish")
	_record("the probe finishes without a watchdog timeout", false, "")
	_finish()


func _run() -> void:
	main = MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	main._start_run(SEED)
	await _physics(12)
	player = main.player
	print("LIVE step: run started, player ", player)
	room = await _current_room()
	if player == null or room == null:
		_record("the live main scene starts a run with a player and a room", false,
			"(player %s, room %s)" % [player, room])
		return
	var center := _room_center()
	player.teleport_to(center, center + Vector3(0.0, 0.0, -1.0))
	await _wait_floor()
	await _physics(10)
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.9, 0.78, 1.0)
	_light.light_energy = 3.2
	_light.omni_range = 7.0
	main.add_child(_light)

	# (a) Third person: the real T view, real HUD, real dungeon.
	player._set_third_person(true)
	await _physics(30)
	_light.global_position = player.global_position + Vector3(1.0, 2.0, 1.4)
	await _physics(4)
	print("LIVE step: third person")
	await _capture("a_third_person_body")
	var body := player.get_node_or_null("Body") as PlayerBody
	var body_meshes := body.find_children("*", "MeshInstance3D", true, false) if body != null else []
	var body_visible := false
	for node in body_meshes:
		var mesh := node as MeshInstance3D
		if mesh.is_visible_in_tree() and (mesh.layers & (1 << PlayerBody.BODY_LAYER)) != 0:
			body_visible = true
			break
	var body_point := player.global_position + Vector3(0.0, 1.0, 0.0)
	var on_screen := player.camera.is_position_in_frustum(body_point)
	_record("third person shows the rigged body on screen in the live game",
		body_visible and on_screen and player.camera.position.z > 1.5,
		"(meshes %d, on screen %s, camera z %.2f)" % [body_meshes.size(), on_screen,
			player.camera.position.z])
	player._set_third_person(false)
	await _physics(8)

	# (b) Wall jump off a real room wall, through the production jump action.
	# Use a clean combat room built by the same Room scene at the far side of
	# the level. The hub's east wall sits on a balcony and the T camera caught
	# only masonry; a floor-level wall, the body and the HUD read together here.
	var arena := (load("res://scenes/dungeon/room.tscn") as PackedScene).instantiate() as Room
	arena.kind = Room.Kind.COMBAT
	arena.zone = 0
	arena.depth = 1
	arena.size_cells = Vector2i(12, 9)
	arena.doors = []
	arena.prop_count_base = 0
	arena.prop_count_step = 0
	arena.combat_enemy_base = 0
	arena.combat_enemy_step = 0
	arena.kaykit_dressing = false
	arena.compose_layout = false
	arena.player = player
	arena.position = Vector3(4000.0, 0.0, 0.0)
	main.add_child(arena)
	arena.build()
	for ambient in arena.content.enemies:
		if is_instance_valid(ambient):
			ambient.queue_free()
	arena.content.enemies.clear()
	arena.fall_recovery_y = -1000.0
	room = arena
	print("LIVE step: wall jump setup")
	# Start high enough that the capsule is still in the air when the wall
	# contact registers; at floor height the fall lands before Space is pressed.
	var wall_spot := room.global_position + Vector3(room.shell.width - 0.55, 1.8,
		room.shell.depth * 0.55)
	player._set_third_person(true)
	# Face north along the east wall and push right into it. The T camera stays
	# south of the player, so the frame holds the room, the wall and the body
	# arcing away from it; facing the wall would put the camera against stone.
	player.teleport_to(wall_spot, wall_spot + Vector3(0.0, 0.0, -1.0))
	Input.action_press("move_right")
	var touched := false
	for i in 16:
		await get_tree().physics_frame
		if player._wall_coyote > 0.0 and player._wall_touching and not player.is_on_floor():
			touched = true
			break
	var normal_before := player._wall_normal
	var coyote_before := player._wall_coyote
	var jumps_before := player._wall_jumps
	var locked_before := player.controls_locked
	var dead_before := player.dead
	var kicking_before := player._kicking
	var floor_before := player.is_on_floor()
	# Press the production jump action and poll like the smoke test does: the
	# polled jump can pick the action up a physics tick after the press.
	Input.action_press("jump")
	var launched := false
	var launch := player.velocity
	var frames_to_launch := 0
	for i in 20:
		await get_tree().physics_frame
		if player.velocity.y > 3.0 and player.velocity.x < -1.0:
			launched = true
			launch = player.velocity
			frames_to_launch = i + 1
			break
	Input.action_release("jump")
	await get_tree().physics_frame
	launched = launched and player._wall_jumps == 1
	Input.action_release("move_right")
	# A side camera at body height frames the wall, the airborne body and the HUD
	# together. The T camera behind the player has no headroom this close to a
	# floor-level ceiling and would clip into the slab.
	var side := Camera3D.new()
	side.fov = 62.0
	side.cull_mask = 0xFFFFFFFF
	main.add_child(side)
	side.global_position = player.global_position + Vector3(-4.2, 1.1, 1.8)
	side.look_at(player.global_position + Vector3(0.0, 0.8, 0.0), Vector3.UP)
	_light.global_position = player.global_position + Vector3(-1.0, 1.6, 1.2)
	side.current = true
	await _wait(0.12)
	print("LIVE step: wall jump captured, v ", launch, " jumps ", player._wall_jumps,
		" player ", player.global_position, " cam z ", player.camera.position.z,
		" tp ", player._third_person, " blend ", player._tp_blend)
	await _capture("b_wall_jump")
	side.current = false
	side.queue_free()
	player.camera.current = true
	_record("Space wall-jumps off a real room wall in the live game",
		touched and not locked_before and not dead_before and not kicking_before
		and not floor_before and launched and frames_to_launch <= 3,
		"(touched %s, locked %s, dead %s, kicking %s, floor %s, normal %s, coyote %.2f, jumps %d -> %d, v %s, frames %d)" % [
			touched, locked_before, dead_before, kicking_before, floor_before,
			normal_before, coyote_before, jumps_before, player._wall_jumps, launch,
			frames_to_launch])
	readout["wall_jump"] = {
		"touched": touched,
		"locked": locked_before,
		"normal": _vec(normal_before),
		"coyote": coyote_before,
		"velocity": _vec(launch),
		"jumps": player._wall_jumps,
		"frames_to_launch": frames_to_launch,
	}
	player._set_third_person(false)
	player._reset_movement_state()
	await _physics(4)

	# (c) The extended kick lands on a real thrall at 1.9 m. The old 1.25 m
	# range plus 0.55 m boot could not reach this far; the sphere now does.
	room = await _current_room()
	if room == null:
		_record("the live room is available for the kick", false, "")
		return
	print("LIVE step: kick setup, room ", room.name)
	player.teleport_to(_room_center(), _room_center() + Vector3(0.0, 0.0, -1.0))
	await _wait_floor()
	player._kick_cooldown = 0.0
	player._air_kicks = 0
	var enemy := Enemy.spawn()
	enemy.configure("thrall", 0, 0)
	enemy.target = null
	room.add_child(enemy)
	enemy.global_position = player.global_position + Vector3(0.0, 0.0, -1.9)
	enemy.velocity = Vector3.ZERO
	_light.global_position = enemy.global_position + Vector3(1.0, 1.8, 0.8)
	_light.light_energy = 2.2
	await _physics(4)
	var start := enemy.global_position
	var health_before := enemy.health
	_send_key(KEY_F, true)
	await get_tree().process_frame
	await get_tree().physics_frame
	var kick_started := player._kicking
	_send_key(KEY_F, false)
	await _wait(0.18)
	print("LIVE step: kick started ", kick_started, " hp ", enemy.health,
		" shove ", enemy._shove_timer)
	await _capture("c_kick_shove")
	var hit_health := enemy.health
	var kicked := kick_started and health_before - hit_health > 1.0
	var shoved_start := enemy._shove_timer > 0.0 or enemy._shove_velocity.length() > 0.5
	await _wait(0.45)
	var travel := enemy.global_position.distance_to(start)
	await _capture("c_kick_after")
	_record("the extended kick lands and shoves an enemy at 1.9 m",
		kicked and shoved_start and travel > 0.4,
		"(hp %.1f -> %.1f, shove %s, travel %.2f)" % [health_before, hit_health,
			shoved_start, travel])
	readout["kick"] = {
		"kicked": kicked,
		"kick_started": kick_started,
		"health_before": health_before,
		"health_after": hit_health,
		"shove_started": shoved_start,
		"shove_velocity": _vec(enemy._shove_velocity),
		"travel": travel,
		"range": player.kick_range,
		"radius": player.kick_radius,
	}
	enemy.queue_free()


func _current_room() -> Room:
	for i in 20:
		var candidate: Room = main.dungeon.current_room
		if candidate != null and is_instance_valid(candidate):
			return candidate
		await get_tree().physics_frame
	return null


func _room_center() -> Vector3:
	var current: Room = main.dungeon.current_room
	if current == null or not is_instance_valid(current):
		return Vector3.ZERO
	return current.global_position + Vector3(current.shell.width * 0.5, 0.08,
		current.shell.depth * 0.5)


func _send_key(key: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)


func _capture(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path(OUT_DIR + "/" + name + ".png")
	image.save_png(path)
	frames[name] = path
	print("LIVE CLIENT frame ", name, " -> ", path)


func _physics(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _wait_floor() -> void:
	for i in 40:
		await get_tree().physics_frame
		if player.is_on_floor():
			return


func _vec(value: Vector3) -> Array:
	return [snappedf(value.x, 0.01), snappedf(value.y, 0.01), snappedf(value.z, 0.01)]


func _record(label: String, passed: bool, detail := "") -> void:
	checks += 1
	if not passed:
		failures += 1
	print(("PASS " if passed else "FAIL "), label, " ", detail)
	readout["checks"].append({"label": label, "ok": passed, "detail": detail})


func _finish() -> void:
	if _finished:
		return
	_finished = true
	readout["checks_run"] = checks
	readout["failures"] = failures
	var file := FileAccess.open(OUT_DIR + "/readout.json", FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(readout, "  "))
		file.close()
	print("=== LIVE CLIENT PROBE: %d checks, %d failures ===" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
