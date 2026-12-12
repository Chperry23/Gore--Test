extends Node
## Windowed live probe for the F-key kick. It boots the real main scene, drives
## the production Player/Enemy code, and retains evidence under
## `screenshots/kick_probe/`.
##
##   ./tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . --resolution 1280x720 res://tools/kick_probe.tscn
##
## This is deliberately windowed: the PNG frames are the point. It exits 1 when
## a gameplay assertion fails, and writes `readout.json` alongside the frames.

const MAIN_SCENE := preload("res://game/main.tscn")
const OUT_DIR := "res://screenshots/kick_probe"
const SEED := 424242

var main: Node
var player: Player
var room: Room
var face_forward := Vector3(0.0, 0.0, -1.0)
var center := Vector3.ZERO
var checks: int = 0
var failures: int = 0
var readout: Dictionary = {}
var frames: Dictionary = {}
var _watch_impact := false
var _min_recoil := 0.0
var _max_shake := 0.0
var _min_forward := 999.0
var _max_vertical := -999.0
var _audio_seen := false
var _feedback_recoil := 0.0
var _feedback_shake := 0.0
var _feedback_hit := false
var _feedback_forward := 0.0


func _ready() -> void:
	# The probe keeps running while it freezes the tree for a pose-accurate
	# screenshot. Without this, pausing would strand the capture coroutine.
	process_mode = Node.PROCESS_MODE_ALWAYS
	var absolute := ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(absolute)
	readout = {
		"engine": Engine.get_version_info()["string"],
		"seed": SEED,
		"audio_driver": AudioServer.get_driver_name(),
		"checks": [],
		"frames": frames,
	}
	await _run()
	_finish()


func _on_kick_feedback(recoil_pitch: float, shake: float, hit_enemy: bool) -> void:
	_feedback_recoil = recoil_pitch
	_feedback_shake = shake
	_feedback_hit = hit_enemy
	_feedback_forward = player.velocity.dot(face_forward)


func _process(_delta: float) -> void:
	if not _watch_impact or player == null:
		return
	_min_recoil = minf(_min_recoil, player._recoil_pitch)
	_max_shake = maxf(_max_shake, player._shake)
	_min_forward = minf(_min_forward, player.velocity.dot(face_forward))
	_max_vertical = maxf(_max_vertical, player.velocity.y)
	if _playing_2d() + _playing_3d() > 0:
		_audio_seen = true


func _run() -> void:
	main = MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	main._start_run(SEED)
	await _physics(10)
	player = main.player
	var hub: Room = main.dungeon.current_room
	if player == null or hub == null:
		_record_check("probe booted the real game", false, "missing player or room")
		return
	main.menu.visible = false
	main.hud.visible = false
	main.pause_menu.visible = false
	# Use a clean measure-only room. The hub has a printer, shop and a tall
	# altar on the camera axis that hide both the boot and the enemy.
	var probe_room := (load("res://scenes/dungeon/room.tscn") as PackedScene).instantiate() as Room
	probe_room.kind = Room.Kind.COMBAT
	probe_room.zone = 0
	probe_room.depth = 1
	probe_room.size_cells = Vector2i(12, 9)
	probe_room.doors = []
	probe_room.prop_count_base = 0
	probe_room.prop_count_step = 0
	probe_room.combat_enemy_base = 0
	probe_room.combat_enemy_step = 0
	probe_room.kaykit_dressing = false
	probe_room.compose_layout = false
	probe_room.player = player
	probe_room.position = Vector3(4000.0, 0.0, 0.0)
	main.add_child(probe_room)
	probe_room.build()
	# RoomContent clamps a combat room to at least one enemy even at a zero
	# population. The probe brings its own targets, so remove that ambient wasp
	# or rat: otherwise it wanders into the evidence frames.
	for ambient in probe_room.content.enemies:
		if is_instance_valid(ambient):
			ambient.queue_free()
	probe_room.content.enemies.clear()
	probe_room.fall_recovery_y = -1000.0
	hub.visible = false
	room = probe_room
	await _physics(6)
	center = room.global_position + Vector3(room.shell.width * 0.5, 0.2, room.shell.depth * 0.5)
	# The probe room is darker than the hub's lit centre. A short warm fill
	# keeps the boot materials readable without changing the shipped scene.
	var fill := OmniLight3D.new()
	fill.light_color = Color(0.98, 0.92, 0.82, 1.0)
	fill.light_energy = 1.2
	fill.omni_range = 9.0
	fill.position = center + Vector3(0.0, 2.6, -1.0)
	room.add_child(fill)
	player.teleport_to(center, center + face_forward)
	await _wait_floor()
	readout["viewport"] = [get_viewport().get_visible_rect().size.x,
		get_viewport().get_visible_rect().size.y]

	await _check_boot_frames()
	await _check_ground_kick()
	await _check_ledge_shove()
	await _check_air_kick()
	await _check_wall_kick()
	await _check_cover_rejection()
	await _check_boss_nudge()
	await _check_final_state()


func _check_ground_kick() -> void:
	player.teleport_to(center, center + face_forward)
	await _wait_floor()
	player.velocity = Vector3.ZERO
	player._kick_cooldown = 0.0
	player._air_kicks = 0
	player._melee_cooldown = 0.0
	var enemy := _spawn_enemy("thrall",
		center + face_forward * 1.35 + Vector3(0.55, 0.0, 0.0), false)
	await _physics(2)
	var health_before := enemy.health
	var enemy_start := enemy.global_position
	# The nearby thrall can nudge the capsule during its idle cycle. Measure
	# the kick's own recoil from rest, not from that drift.
	player.velocity = Vector3.ZERO
	var animation := _kick_animation()
	_watch_impact = true
	_min_recoil = 0.0
	_max_shake = 0.0
	_min_forward = 999.0
	_max_vertical = -999.0
	_audio_seen = false
	_feedback_recoil = 0.0
	_feedback_shake = 0.0
	_feedback_hit = false
	_feedback_forward = 0.0
	if not player.kick_feedback.is_connected(_on_kick_feedback):
		player.kick_feedback.connect(_on_kick_feedback)
	await _press_f()
	var impact_snapshot: Dictionary = {}
	if animation != null:
		# Slow the clip for this first enemy kick so a load/frame hitch cannot
		# skip the authored strike pose before the screenshot lands.
		animation.speed_scale = 0.35
		impact_snapshot = await _capture_anim("02_ground_impact", animation, 0.15)
		animation.speed_scale = 1.0
	else:
		await _shot("02_ground_impact")
	var impact := {
		"health_before": health_before,
		"health_after": enemy.health,
		"enemy_start": _vec(enemy_start),
		"enemy_at_impact": _vec(enemy.global_position),
		"shove_timer": enemy._shove_timer,
		"shove_velocity": _vec(enemy._shove_velocity),
		"player_velocity": _vec(impact_snapshot.get("velocity", player.velocity)),
		"recoil_pitch": impact_snapshot.get("recoil", player._recoil_pitch),
		"min_recoil": _min_recoil,
		"min_forward": _min_forward,
		"max_vertical": _max_vertical,
		"feedback_recoil": _feedback_recoil,
		"feedback_forward": _feedback_forward,
		"shake": impact_snapshot.get("shake", player._shake),
		"max_shake": _max_shake,
		"feedback_shake": _feedback_shake,
		"feedback_hit": _feedback_hit,
		"audio_seen": _audio_seen,
		"boot_visible": _boot_visible(),
		"gun_hidden": _gun_hidden(),
		"audio_2d": impact_snapshot.get("audio_2d", _playing_2d()),
		"audio_3d": impact_snapshot.get("audio_3d", _playing_3d()),
		"anim_pos": impact_snapshot.get("anim_pos", -1.0),
		"boot_global": _vec(impact_snapshot.get("boot_global", Vector3.ZERO)),
	}
	readout["ground_impact"] = impact
	var kicked_live: bool = bool(impact_snapshot.get("kicking", player._kicking))
	_record_check("ground kick starts from the real F input", kicked_live, "")
	_record_check("ground kick shows the boot and hides the gun",
		bool(impact_snapshot.get("boot_visible", _boot_visible()))
		and bool(impact_snapshot.get("gun_hidden", _gun_hidden())),
		"(boot %s, gun hidden %s)" % [impact_snapshot.get("boot_visible", _boot_visible()),
			impact_snapshot.get("gun_hidden", _gun_hidden())])
	_record_check("ground kick damages and shoves the real enemy",
		enemy.health < health_before and enemy._shove_timer > 0.0
		and enemy._shove_velocity.z < -1.0,
		"(hp %.1f -> %.1f, timer %.2f, v %s)" % [health_before, enemy.health,
			enemy._shove_timer, str(enemy._shove_velocity)])
	var impact_velocity: Vector3 = impact_snapshot.get("velocity", player.velocity)
	var snapshot_forward := impact_velocity.dot(face_forward)
	# The probe watches the camera every frame, because screenshot I/O can land
	# a few frames after the strike while the recoil is decaying. The snapshot
	# at the strike is the second independent sample of the same impulse.
	var measured_forward := minf(_min_forward, minf(snapshot_forward, _feedback_forward))
	var impact_recoil: float = minf(_min_recoil, _feedback_recoil)
	var impact_shake: float = maxf(_max_shake, _feedback_shake)
	_watch_impact = false
	_record_check("ground kick recoils backward without lift and shakes the camera",
		measured_forward < -0.5 and _max_vertical <= 0.2
		and absf(impact_recoil) > 0.1 and impact_shake > 0.05,
		"(peak forward %.2f, strike forward %.2f, snapshot forward %.2f, peak vertical %.2f, min recoil %.2f, max shake %.2f)" % [
			_min_forward, _feedback_forward, snapshot_forward, _max_vertical,
			impact_recoil, impact_shake])
	_record_check("ground impact reaches the audio mixer",
		_audio_seen or int(impact_snapshot.get("audio_2d", 0)) + int(impact_snapshot.get("audio_3d", 0)) > 0,
		"(driver %s, seen %s, 2d %d, 3d %d)" % [AudioServer.get_driver_name(),
			_audio_seen, impact_snapshot.get("audio_2d", 0), impact_snapshot.get("audio_3d", 0)])
	for i in 60:
		if not player._kicking:
			break
		await get_tree().process_frame
	await _wait(0.10)
	var enemy_after := enemy.global_position
	var shove_distance := enemy_after.distance_to(enemy_start)
	_record_check("the ground shove carries the enemy visibly",
		shove_distance > 0.5, "(moved %.2f m)" % shove_distance)
	_record_check("the live arc restores the gun and hides the boot",
		not _boot_visible() and not _gun_hidden(),
		"(boot %s, gun hidden %s)" % [_boot_visible(), _gun_hidden()])
	readout["ground_shove"] = {
		"start": _vec(enemy_start),
		"after": _vec(enemy_after),
		"distance": shove_distance,
		"health_before": health_before,
		"health_after": enemy.health,
	}
	_release_f()
	enemy.queue_free()
	await _physics(3)


## Three separate live F-input kicks, one per pose. A fresh kick means no
## screenshot I/O sits between the input and the pose. The clip speed is frozen
## at the target; it is never seeked, so these remain production-path frames.
func _check_boot_frames() -> void:
	player.teleport_to(center, center + face_forward)
	await _wait_floor()
	var frames: Array[Dictionary] = []
	var poses := [["01_boot_windup", 0.06], ["02_boot_impact", 0.15],
		["03_boot_retract", 0.22]]
	for entry in poses:
		player._cancel_kick()
		player.velocity = Vector3.ZERO
		player._kick_cooldown = 0.0
		player._air_kicks = 0
		await _press_f()
		var animation := _kick_animation()
		var frame := {"name": entry[0], "target": entry[1], "boot": false,
			"anim_pos": -1.0, "kicking": player._kicking}
		if animation != null:
			await _wait_for_anim(animation, float(entry[1]))
			var previous_speed := animation.speed_scale
			animation.speed_scale = 0.0
			frame["boot"] = _boot_visible()
			frame["anim_pos"] = animation.current_animation_position
			await _shot(entry[0])
			animation.speed_scale = previous_speed
		else:
			await _shot(entry[0])
		frames.append(frame)
		await _wait(0.38)
		player._cancel_kick()
		player._kick_cooldown = 0.0
		await _wait(0.05)
	var all_visible := true
	for frame in frames:
		all_visible = all_visible and bool(frame["boot"])
	readout["boot_frames"] = frames
	_record_check("boot silhouette reads in live wind-up, impact and retract frames",
		all_visible, str(frames))


func _wait_for_anim(animation: AnimationPlayer, target: float) -> void:
	var deadline := Time.get_ticks_msec() + 3000
	while animation.is_playing() and animation.current_animation_position < target \
			and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame


func _check_ledge_shove() -> void:
	var platform := StaticBody3D.new()
	platform.collision_layer = 1
	platform.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.8, 0.28, 2.8)
	shape.shape = box
	platform.add_child(shape)
	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = box.size
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.34, 0.31, 0.27, 1.0)
	material.roughness = 0.86
	mesh.material = material
	mesh_instance.mesh = mesh
	platform.add_child(mesh_instance)
	room.add_child(platform)
	platform.global_position = center + Vector3(3.6, 1.15, 0.0)
	var top := platform.global_position.y + 0.14
	# Both actors stand on the platform, not a metre above it. The enemy is
	# inside kick range and 0.6 m from the front lip, so the shove can leave.
	var player_spot := Vector3(platform.global_position.x, top + 0.08,
		platform.global_position.z + 0.25)
	player.teleport_to(player_spot, player_spot + face_forward)
	await _physics(5)
	player.velocity = Vector3.ZERO
	player._kick_cooldown = 0.0
	player._air_kicks = 0
	var enemy := _spawn_enemy("thrall",
		Vector3(platform.global_position.x, top + 0.08, platform.global_position.z - 0.8), false)
	await _physics(3)
	var start := enemy.global_position
	await _shot("04_ledge_before")
	await _press_f()
	var kicked := player._kicking
	var ledge_anim := _kick_animation()
	if ledge_anim != null:
		await _capture_anim("05_ledge_impact", ledge_anim, 0.16)
	else:
		await _wait(0.16)
		await _shot("05_ledge_impact")
	var airborne_after := false
	for i in 45:
		await get_tree().physics_frame
		if enemy.global_position.y < top - 0.5:
			airborne_after = true
			break
	# A side evidence camera makes the platform lip and the falling enemy
	# readable; the player camera at the edge would show only the gun/horizon.
	var player_camera := player.get_node("Camera") as Camera3D
	var kick_view := player.get_node("Camera/KickViewmodel") as Node3D
	var gun_view := player.get_node("Camera/Weapon/Viewmodel") as Node3D
	var side := Camera3D.new()
	side.fov = 68.0
	room.add_child(side)
	# Stand beyond the front lip, not behind the platform: the falling enemy is
	# between this camera and the platform instead of being occluded by it.
	side.global_position = platform.global_position + Vector3(2.7, 2.2, -5.5)
	side.look_at(platform.global_position + Vector3(0.0, 0.2, -1.0), Vector3.UP)
	if kick_view != null:
		kick_view.hide()
	if gun_view != null:
		gun_view.hide()
	side.current = true
	await _physics(1)
	await _shot("06_ledge_fall")
	side.current = false
	side.queue_free()
	player_camera.current = true
	if gun_view != null:
		gun_view.show()
	_record_check("a shoved enemy leaves the ledge and falls",
		kicked and airborne_after and enemy.global_position.y < top - 0.5,
		"(kicked %s, floor %s, y %.2f -> %.2f, top %.2f)" % [kicked,
			player.is_on_floor(), start.y, enemy.global_position.y, top])
	readout["ledge_shove"] = {
		"start": _vec(start),
		"after": _vec(enemy.global_position),
		"top_y": top,
		"kicked": kicked,
	}
	player._cancel_kick()
	enemy.queue_free()
	platform.queue_free()
	await _physics(3)
	player.teleport_to(center, center + face_forward)
	await _wait_floor()


func _check_air_kick() -> void:
	player.teleport_to(center + Vector3(0.0, 2.1, 0.0), center + face_forward)
	await _physics(4)
	player.velocity = Vector3.ZERO
	player._kick_cooldown = 0.0
	player._air_kicks = 0
	await _press_f()
	var kicked := player._kicking
	var air_anim := _kick_animation()
	if air_anim != null:
		await _capture_anim("07_air_windup", air_anim, 0.06)
		await _capture_anim("08_air_impact", air_anim, 0.16)
	else:
		await _wait(0.16)
		await _shot("08_air_impact")
	var airborne := not player.is_on_floor()
	var air_velocity := player.velocity
	_record_check("air kick fires one air charge, recoils back and gives no lift",
		kicked and airborne and player._air_kicks == 1
		and air_velocity.dot(face_forward) < -2.0 and air_velocity.y <= 0.2,
		"(kicked %s, airborne %s, air %d, v %s)" % [kicked, airborne,
			player._air_kicks, str(air_velocity)])
	readout["air_kick"] = {
		"kicked": kicked,
		"air_charges": player._air_kicks,
		"velocity": _vec(air_velocity),
		"airborne": airborne,
	}
	player._cancel_kick()
	player.teleport_to(center, center + face_forward)
	await _wait_floor()


func _check_wall_kick() -> void:
	var wall_spot := room.global_position + Vector3(room.shell.width - 0.55, 2.0,
		room.shell.depth * 0.5)
	# Look diagonally into the wall so the retained frame shows both the boot
	# and the real wall it is pushing off. Straight-on, the wall fills the frame.
	var wall_face := Vector3(1.0, 0.0, 1.8).normalized()
	player.teleport_to(wall_spot, wall_spot + wall_face)
	await _physics(3)
	player.velocity = Vector3.ZERO
	# Do not synthetic-fill wall state here. The player must detect the real
	# room wall through its own coyote/ray path before the kick is allowed.
	var wall_coyote := player._wall_coyote
	var wall_normal := player._wall_normal
	player._kick_cooldown = 0.0
	player._air_kicks = 0
	player._wish_dir = Vector3.ZERO
	await _press_f()
	var kicked := player._kicking
	var wall_mode := player._kick_wall
	var wall_anim := _kick_animation()
	if wall_anim != null:
		# At the wall the camera is close enough that the extended boot is
		# inside the stone; keep the wind-up frame as the silhouette read.
		await _capture_anim("09a_wall_windup", wall_anim, 0.06)
		await _capture_anim("09_wall_impact", wall_anim, 0.16)
	else:
		await _wait(0.16)
		await _shot("09_wall_impact")
	var wall_velocity := player.velocity
	_record_check("a wall kick uses the real wall and launches away and upward",
		wall_coyote > 0.0 and wall_normal.x < -0.5
		and kicked and wall_mode and wall_velocity.x < -1.0 and wall_velocity.y > 3.5,
		"(coyote %.2f, normal %s, kicked %s, wall %s, v %s)" % [wall_coyote,
			str(wall_normal), kicked, wall_mode, str(wall_velocity)])
	readout["wall_kick"] = {
		"kicked": kicked,
		"wall_mode": wall_mode,
		"wall_coyote": wall_coyote,
		"wall_normal": _vec(wall_normal),
		"velocity": _vec(wall_velocity),
	}
	player._cancel_kick()
	player.teleport_to(center, center + face_forward)
	await _wait_floor()


func _check_cover_rejection() -> void:
	player.teleport_to(center, center + face_forward)
	await _wait_floor()
	player._kick_cooldown = 0.0
	player._air_kicks = 0
	var cover := StaticBody3D.new()
	cover.collision_layer = 1
	cover.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.2, 2.4, 0.12)
	shape.shape = box
	cover.add_child(shape)
	room.add_child(cover)
	cover.global_position = center + Vector3(0.0, 1.2, -0.9)
	await _physics(2)
	# A closed portcullis rather than a solid slab: the bars make the barrier
	# unmistakable and leave the rejected enemy visible behind it.
	var cover_material := StandardMaterial3D.new()
	cover_material.albedo_color = Color(0.4, 0.43, 0.4, 1.0)
	cover_material.metallic = 0.25
	cover_material.roughness = 0.68
	cover_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var gate_parts := [
		[Vector3(2.2, 0.14, 0.14), Vector3(0.0, 1.08, 0.0)],
		[Vector3(2.2, 0.14, 0.14), Vector3(0.0, -1.08, 0.0)],
		[Vector3(0.15, 2.3, 0.14), Vector3(-1.02, 0.0, 0.0)],
		[Vector3(0.15, 2.3, 0.14), Vector3(1.02, 0.0, 0.0)],
		[Vector3(0.12, 2.3, 0.14), Vector3(0.0, 0.0, 0.0)],
		[Vector3(2.2, 0.12, 0.14), Vector3(0.0, 0.55, 0.0)],
		[Vector3(2.2, 0.12, 0.14), Vector3(0.0, -0.55, 0.0)],
	]
	for part in gate_parts:
		var part_mesh := MeshInstance3D.new()
		var part_box := BoxMesh.new()
		var part_size: Vector3 = part[0]
		var part_position: Vector3 = part[1]
		part_box.size = part_size
		part_box.material = cover_material
		part_mesh.mesh = part_box
		part_mesh.position = part_position
		cover.add_child(part_mesh)
	var enemy := _spawn_enemy("thrall", center + Vector3(0.45, 0.0, -1.4), false)
	await _physics(2)
	var health_before := enemy.health
	await _press_f()
	var cover_anim := _kick_animation()
	if cover_anim != null:
		await _capture_anim("10_cover_rejected", cover_anim, 0.16)
	else:
		await _wait(0.16)
		await _shot("10_cover_rejected")
	_record_check("a wall between player and enemy rejects the kick",
		enemy.health == health_before and enemy._shove_timer <= 0.0,
		"(hp %.1f -> %.1f, shove %.2f)" % [health_before, enemy.health,
			enemy._shove_timer])
	readout["cover"] = {
		"health_before": health_before,
		"health_after": enemy.health,
		"shove_timer": enemy._shove_timer,
	}
	_release_f()
	player._cancel_kick()
	enemy.queue_free()
	cover.queue_free()
	await _physics(3)
	player.teleport_to(center, center + face_forward)
	await _wait_floor()


func _check_boss_nudge() -> void:
	player.teleport_to(center, center + face_forward)
	await _wait_floor()
	player._kick_cooldown = 0.0
	player._air_kicks = 0
	var boss := _spawn_enemy("boss_forge",
		center + Vector3(0.28, 0.0, -1.35), true)
	await _physics(2)
	boss._state = Enemy.State.WINDUP
	boss._timer = 0.6
	boss._windup_glow = true
	var start := boss.global_position
	var health_before := boss.health
	var timer_before := boss._timer
	# The forge boss is tank-sized and clips the first-person camera at kick
	# range. Put the evidence camera beside the pair so the WINDUP glow and the
	# boot contact are both legible; the kick itself is still the live F path.
	var player_camera := player.get_node("Camera") as Camera3D
	var gun_view := player.get_node("Camera/Weapon/Viewmodel") as Node3D
	var side := Camera3D.new()
	side.fov = 66.0
	room.add_child(side)
	side.global_position = center + Vector3(3.6, 2.1, 2.6)
	side.look_at(center + Vector3(0.0, 1.15, -1.15), Vector3.UP)
	if gun_view != null:
		gun_view.hide()
	side.current = true
	await _physics(1)
	await _shot("11_boss_windup")
	await _press_f()
	var boss_anim := _kick_animation()
	if boss_anim != null:
		await _capture_anim("12_boss_nudge", boss_anim, 0.16)
	else:
		await _wait(0.16)
		await _shot("12_boss_nudge")
	side.current = false
	side.queue_free()
	player_camera.current = true
	if gun_view != null:
		gun_view.show()
	var moved := boss.global_position.distance_to(start)
	_record_check("the boss stays in wind-up and only nudges under the boot",
		boss.health < health_before and moved > 0.01
		and boss._state == Enemy.State.WINDUP and boss._windup_glow
		and boss._timer < timer_before - 0.02,
		"(hp %.1f -> %.1f, moved %.2f, state %d, glow %s, timer %.2f -> %.2f)" % [
			health_before, boss.health, moved, boss._state, boss._windup_glow,
			timer_before, boss._timer])
	readout["boss"] = {
		"health_before": health_before,
		"health_after": boss.health,
		"moved": moved,
		"state": boss._state,
		"windup_glow": boss._windup_glow,
		"timer_before": timer_before,
		"timer_after": boss._timer,
	}
	_release_f()
	player._cancel_kick()
	boss.queue_free()


func _check_final_state() -> void:
	await _wait(0.4)
	_record_check("the gun and boot return to their resting visibility",
		not _boot_visible() and not _gun_hidden(), "")
	_record_check("the probe rendered every requested frame set",
		frames.has("01_boot_windup") and frames.has("02_boot_impact")
		and frames.has("03_boot_retract") and frames.has("02_ground_impact")
		and frames.has("05_ledge_impact")
		and frames.has("06_ledge_fall") and frames.has("08_air_impact")
		and frames.has("09_wall_impact") and frames.has("09a_wall_windup")
		and frames.has("10_cover_rejected")
		and frames.has("12_boss_nudge"), str(frames.keys()))


func _spawn_enemy(kind: String, position: Vector3, target_player: bool) -> Enemy:
	var enemy := Enemy.spawn()
	enemy.configure(kind, 0, 0)
	enemy.target = player if target_player else null
	room.add_child(enemy)
	enemy.global_position = position
	enemy.velocity = Vector3.ZERO
	return enemy


func _press_f() -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_F
	event.physical_keycode = KEY_F
	event.pressed = true
	Input.parse_input_event(event)
	await get_tree().process_frame
	await get_tree().physics_frame


func _release_f() -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_F
	event.physical_keycode = KEY_F
	event.pressed = false
	Input.parse_input_event(event)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _kick_animation() -> AnimationPlayer:
	var kick := player.get_node_or_null("Camera/KickViewmodel")
	return kick.get_node_or_null("AnimationPlayer") as AnimationPlayer if kick != null else null


## Waits on the authored clip's own clock, then freezes the tree for the draw.
## A fixed sleep plus screenshot I/O can let the 0.32 s clip finish before the
## frame is read, which made the old probe capture the restored gun instead of
## the boot. Pausing also keeps physics from moving the enemy during capture.
func _capture_anim(name: String, animation: AnimationPlayer, target: float) -> Dictionary:
	var deadline := Time.get_ticks_msec() + 3000
	while animation.is_playing() and animation.current_animation_position < target \
			and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	# Snapshot motion and mixer state on the same frame as the pose, before
	# pausing or screenshot I/O can decay the camera recoil.
	var snapshot := {
		"anim_pos": animation.current_animation_position,
		"boot_global": player.get_node("Camera/KickViewmodel").get_node("Pivot/AssetBoot").global_position,
		"velocity": player.velocity,
		"recoil": player._recoil_pitch,
		"shake": player._shake,
		"kicking": player._kicking,
		"boot_visible": _boot_visible(),
		"gun_hidden": _gun_hidden(),
		"audio_2d": _playing_2d(),
		"audio_3d": _playing_3d(),
	}
	get_tree().paused = true
	await _shot(name)
	get_tree().paused = false
	return snapshot


func _physics(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _wait_floor() -> void:
	for i in 30:
		await get_tree().physics_frame
		if player.is_on_floor():
			return


func _boot_visible() -> bool:
	var viewmodel := player.get_node_or_null("Camera/KickViewmodel") as Node3D
	if viewmodel == null or not viewmodel.visible or not viewmodel.is_visible_in_tree():
		return false
	# Root visibility alone is not evidence: an empty or hidden model would
	# pass. Require the instantiated leather boot and its mesh to be visible.
	var asset := viewmodel.get_node_or_null("Pivot/AssetBoot") as BootAsset
	if asset == null or not asset.visible or not asset.is_visible_in_tree():
		return false
	return not asset.find_children("*", "MeshInstance3D", true, false).is_empty()


func _gun_hidden() -> bool:
	var viewmodel := player.get_node_or_null("Camera/Weapon/Viewmodel") as Node3D
	return viewmodel != null and not viewmodel.visible


func _playing_2d() -> int:
	var count := 0
	for audio in Sfx._players_2d:
		if audio.playing:
			count += 1
	return count


func _playing_3d() -> int:
	var count := 0
	for audio in Sfx._players_3d:
		if audio.playing:
			count += 1
	return count


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [OUT_DIR, name]
	var error := image.save_png(path)
	if error != OK:
		_record_check("screenshot %s saved" % name, false, "error %d" % error)
		return
	frames[name] = path
	print("  frame  %s" % path)


func _record_check(label: String, condition: bool, detail: String) -> void:
	checks += 1
	var entry := {"label": label, "ok": condition}
	if detail != "":
		entry["detail"] = detail
	readout["checks"].append(entry)
	if condition:
		print("  PASS  %s" % label)
	else:
		failures += 1
		printerr("  FAIL  %s %s" % [label, detail])


func _finish() -> void:
	readout["checks_total"] = checks
	readout["checks_failed"] = failures
	readout["frames"] = frames
	var path := "%s/readout.json" % OUT_DIR
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(readout, "\t"))
		file.close()
		print("  readout %s" % path)
	else:
		printerr("  FAIL  could not write %s" % path)
		failures += 1
	print("=== KICK PROBE: %d checks, %d failures ===" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)


func _vec(value: Vector3) -> Array:
	return [snappedf(value.x, 0.001), snappedf(value.y, 0.001), snappedf(value.z, 0.001)]
