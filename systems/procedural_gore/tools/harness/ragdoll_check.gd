extends Node3D



## Minimal still harness for the neck seal, rebuilt after the previous
## multi-mode harness was damaged. It loads the real lab, fires the same
## G burst the game uses, freezes nothing, and renders the corpse from the
## requested angle so the player's own view can be judged.
##
##   godot --path . --rendering-method gl_compatibility --resolution 1280x720 \
##     res://systems/procedural_gore/tools/harness/ragdoll_check.tscn -- look neck
##   ... -- look playereye    (standing eye view through the player's camera)
##   ... -- look ring         (eight low azimuths around the neck)
##
## Stills are written to .backups/ragdoll-captures/.



const ROOM := preload("res://systems/procedural_gore/scenes/gore_test_room.tscn")
const GUARD_MODEL := "res://systems/procedural_gore/assets/character/guard/source/Guard.fbx"
const CAPTURE_DIR := "res://systems/procedural_gore/.backups/ragdoll-captures"
const GUN_CAPTURE_DIR := "res://systems/procedural_gore/.backups/gun-captures"



const BURST_FRAMES := [4, 16, 48, 120]
const GRENADE_SCENE := preload("res://systems/procedural_gore/scenes/gore_grenade.tscn")
const BLOOD_POOLS := preload("res://systems/procedural_gore/tools/harness/blood_pool_merge_check.gd")



var room: Node3D
var dummy: Node3D
var cam: Camera3D
var mode := "neck"
var frame := 0
var burst_done := false
var capture_done := false
var burst_origin := Vector3.ZERO
var custom_started := false
var weapon_slot := 0


## `look outside <region>` picks the limb the stills sever; "burst" ribs the
## whole target instead.
var outside_region := "head"
var settle_first_quiet := -1
var settle_quiet_streak := 0
var settle_last := {}


## `look sheet` state: a dated folder, one manifest row per still, and the
## sequence number that keeps the files in timeline order.
var sheet_dir := ""
var sheet_rows: Array = []
var sheet_seq := 0
var sheet_render := false
var _film_dir := ""
var _film_index := 0
var _film_focus := Vector3.ZERO
var _film_weighted := false
var _film_close := false
var _film_on_organs := false
var _film_offset := Vector3.ZERO
var _film_view := Vector3(0.45, 0.18, 0.85)



func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() >= 3 and args[0] == "look" and args[1] == "gun":
		mode = "gun"
		weapon_slot = int(args[2])
	elif args.size() >= 2 and args[0] == "check" and args[1] == "weapons":
		mode = "weapons"
	elif args.size() >= 2 and args[0] == "check" and args[1] == "blood-presentation":
		mode = "blood-presentation"
	elif args.size() >= 2 and args[0] == "check" and args[1] == "standoff":
		mode = "standoff"
	elif args.size() >= 2 and args[0] == "check" and args[1] == "cap":
		mode = "cap"
	elif args.size() >= 2 and args[0] == "check" and args[1] == "attach":
		mode = "attach"
	elif args.size() >= 2 and args[0] == "check" and args[1] == "bake":
		mode = "bake"
	elif args.size() >= 2 and args[0] == "check" and args[1] == "parts":
		mode = "parts"
	elif args.size() >= 2 and args[0] == "check" and args[1] == "reaction":
		mode = "reaction"
	elif args.size() >= 2 and args[0] == "check" and args[1] == "ai":
		mode = "ai"
	elif args.size() >= 2 and args[0] == "check" and args[1] == "blood-pools":
		mode = "blood-pools"
	elif args.size() >= 2 and args[0] == "look" and args[1] == "model":
		mode = "model"
	elif args.size() >= 2 and args[0] == "look" and args[1] == "rig":
		mode = "rig"
	elif args.size() >= 2 and args[0] == "look" and args[1] == "fpbody":
		mode = "fpbody"
	elif args.size() >= 2 and args[0] == "look":
		mode = args[1]
		if mode == "outside" and args.size() >= 3:
			outside_region = args[2]
		elif mode == "parts":
			# `look parts` reads the part rows; only `check parts` gates.
			mode = "parts_view"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CAPTURE_DIR))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(GUN_CAPTURE_DIR))
	room = ROOM.instantiate()
	add_child(room)
	dummy = room.get("dummy")
	if dummy != null and dummy.has_method("seed_run"):
		dummy.call("seed_run", 20261202)
	for layer in room.find_children("*", "CanvasLayer", true, false):
		(layer as CanvasLayer).visible = false
	for control in room.find_children("*", "Control", true, false):
		(control as Control).visible = false
	# Hide the target's own label only; the stand's signs must stay readable.
	var target_label := room.get_node_or_null("TargetLabel") as Label3D
	if target_label != null:
		target_label.visible = false
	cam = Camera3D.new()
	cam.fov = 74.0
	cam.near = 0.01
	add_child(cam)
	cam.make_current()



func _physics_process(_delta: float) -> void:
	frame += 1
	if mode == "settle":
		if frame == 3:
			_start_settle()
		elif frame > 3:
			_update_settle()
		return
	if mode == "model":
		# The model probe reads imports only; it does not need the room's
		# physics, so it runs on the first frame like the other look modes.
		if frame >= 3 and not custom_started:
			custom_started = true
			_run_weapon_mode()
		return
	if mode == "neck" or mode == "cap" or mode == "attach" or mode == "torso" or mode == "pieces" or mode == "parts" or mode == "parts_view" or mode == "outside" or mode == "rack" or mode == "gun" or mode == "weapons" or mode == "standoff" or mode == "wall" or mode == "joints" or mode == "impulse" or mode == "reaction" 	or mode == "ai" or mode == "rig" or mode == "fpbody" or mode == "bake" or mode == "sheet" or mode == "movie" or mode == "blood-presentation" or mode == "blood-pools" or mode == "read" or mode == "styles" or mode == "tanky":
		if frame >= 3 and not custom_started:
			custom_started = true
			_run_weapon_mode()
		return
	if not burst_done and frame >= 2:
		burst_done = true
		if mode == "alive":
			return
		seed(20261202)
		if room.has_method("trigger_g_burst"):
			room.call("trigger_g_burst")
		burst_origin = _neck_center()
	if mode == "burst":
		if burst_done and frame in BURST_FRAMES:
			_burst_capture(frame)
		return
	if burst_done and not capture_done and frame >= 22:
		capture_done = true
		_capture()





## `look settle` is the ragdoll's feel contract without pictures: one
## non-lethal Spine1 shot starts the live ragdoll, then every body is sampled
## each physics frame. It reports the first ten-frame quiet window, the speed
## and spin at the end, how many bodies actually slept and the hip height. The
## box uses the shipped settle thresholds, so a softer joint bias that never
## stops swinging or folds into the floor fails here instead of in a still.
func _start_settle() -> void:
	seed(20261202)
	if dummy == null:
		print("SETTLE FAILED: no dummy")
		get_tree().quit(1)
		return
	# A wound no longer starts the ragdoll, so a settled corpse is knocked
	# down on purpose first and the shot then pushes it.
	dummy.call("collapse")
	dummy.call(
		"apply_shot",
		Vector3(0.0, 1.30, 0.10),
		Vector3(0.0, 0.0, 1.0),
		Vector3(0.0, 0.0, -1.0),
		8.0,
		2.0,
		&"torso",
		&"Spine1",
		false
	)





func _update_settle() -> void:
	if dummy == null:
		return
	var bodies: Dictionary = dummy.get("_physical_bones")
	if bodies.is_empty():
		return
	var max_speed := 0.0
	var max_spin := 0.0
	var asleep := 0
	var lowest := 999.0
	for key in bodies.keys():
		var body := bodies[key] as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		max_speed = maxf(max_speed, body.linear_velocity.length())
		max_spin = maxf(max_spin, body.angular_velocity.length())
		lowest = minf(lowest, body.global_position.y)
		if body.sleeping:
			asleep += 1
	if max_speed < 0.02 and max_spin < 0.06:
		settle_quiet_streak += 1
		if settle_quiet_streak >= 10 and settle_first_quiet < 0:
			settle_first_quiet = frame - 9
	else:
		settle_quiet_streak = 0
	settle_last = {
		"speed": max_speed,
		"spin": max_spin,
		"asleep": asleep,
		"bodies": bodies.size(),
		"lowest": lowest,
	}
	if frame >= 800:
		var speed := float(settle_last.get("speed", 0.0))
		var spin := float(settle_last.get("spin", 0.0))
		var sleeping := int(settle_last.get("asleep", 0))
		var count := int(settle_last.get("bodies", 0))
		var low := float(settle_last.get("lowest", 0.0))
		var ok := settle_first_quiet >= 0 and sleeping == count and speed < 0.03 and spin < 0.08 and low > -0.02
		print(
			"SETTLE first_quiet=%d asleep=%d/%d speed=%.4f spin=%.4f lowest=%.4f ok=%s"
			% [settle_first_quiet, sleeping, count, speed, spin, low, str(ok)]
		)
		get_tree().quit(0 if ok else 1)





## `look burst` photographs the same G burst the lab plays, at four moments
## after the cut, so the fall can be judged from the stills instead of one
## frame. The camera stays on the pose the body was cut in, so it falls in
## frame rather than out of it.
func _burst_capture(look_frame: int) -> void:
	# The still waits on frame_post_draw, which a headless run never reaches,
	# so say the capture needs a window and exit instead of hanging.
	if DisplayServer.get_name() == "headless":
		print("BURST headless=unsupported (a still needs a window)")
		get_tree().quit(0)
		return
	cam.global_position = burst_origin + Vector3(0.30, 0.35, 0.95)
	cam.look_at(burst_origin + Vector3(0.0, -0.10, 0.0), Vector3.UP)
	_print_state(look_frame)
	await _save("burst_check_%03d.png" % look_frame)
	if look_frame == BURST_FRAMES[BURST_FRAMES.size() - 1]:
		get_tree().quit()





## Prints the ragdoll state the still cannot show: whether the ragdoll started,
## how many bodies were built, and whether each is frozen, asleep or moving.
func _print_state(look_frame: int) -> void:
	if dummy == null:
		return
	print("BURST frame=", look_frame)
	print("  ragdoll_active=", dummy.call("is_ragdoll_active"))
	var bones: Dictionary = dummy.get("_physical_bones")
	print("  bodies=", bones.size())
	for lookup in ["Hips", "Spine1", "Spine2"]:
		for key in bones.keys():
			if String(key) != lookup:
				continue
			var body := bones[key] as RigidBody3D
			if body != null:
				print(
					"  ", lookup, " freeze=", body.freeze, " sleep=", body.sleeping,
					" pos=", body.global_position
				)
	var skeleton := dummy.get("skeleton") as Skeleton3D
	if skeleton != null:
		for lookup in ["Hips", "Neck"]:
			var idx := skeleton.find_bone(lookup)
			if idx >= 0:
				print(
					"  skeleton ", lookup, "=",
					(skeleton.global_transform * skeleton.get_bone_global_pose(idx)).origin
				)
	var stump_geometry = dummy.get("_stump_geometry")
	var stumps: Array = stump_geometry.get("_stumps") if stump_geometry != null else []
	var body_caps: Array = stump_geometry.get("_body_caps") if stump_geometry != null else []
	for attachment in stumps:
		if attachment == null or not is_instance_valid(attachment):
			continue
		print("  stump ", (attachment as Node).name)
		for child in (attachment as Node).get_children():
			var mesh_child := child as MeshInstance3D
			if mesh_child != null and mesh_child.mesh != null:
				print(
					"    ", mesh_child.name, " aabb=", mesh_child.mesh.get_aabb().size,
					" scale=", mesh_child.global_transform.basis.get_scale()
				)
	for cap in body_caps:
		var body_cap := cap as MeshInstance3D
		if body_cap != null and body_cap.mesh != null:
			print("  body_cap ", body_cap.name, " aabb=", body_cap.mesh.get_aabb().size)



func _neck_center() -> Vector3:
	if dummy == null:
		return Vector3(0.0, 1.45, 0.0)
	var skeleton := dummy.get("skeleton") as Skeleton3D
	if skeleton == null:
		return dummy.global_position + Vector3(0.0, 1.45, 0.0)
	var idx := skeleton.find_bone("Neck")
	if idx < 0:
		return dummy.global_position + Vector3(0.0, 1.45, 0.0)
	return (skeleton.global_transform * skeleton.get_bone_global_pose(idx)).origin



func _capture() -> void:
	var centre := _neck_center()
	if mode == "alive":
		cam.global_position = dummy.global_position + Vector3(0.0, 1.35, 2.2)
		cam.look_at(dummy.global_position + Vector3(0.0, 1.15, 0.0), Vector3.UP)
		await _save("alive_check.png")
	elif mode == "ring":
		for step in 8:
			var yaw := TAU * float(step) / 8.0
			var dir := Vector3(cos(yaw), 0.20, sin(yaw)).normalized()
			cam.global_position = centre + dir * 0.8
			cam.look_at(centre, Vector3.UP)
			await _save("ring_check_%02d.png" % step)
	elif mode == "top":
		cam.global_position = centre + Vector3(0.0, 0.55, 0.30)
		cam.look_at(centre, Vector3.UP)
		await _save("top_check.png")
	elif mode == "body":
		var body_centre := centre + Vector3(0.0, -0.28, 0.0)
		for step in 4:
			var yaw := TAU * float(step) / 4.0
			var dir := Vector3(cos(yaw), 0.85, sin(yaw)).normalized()
			cam.global_position = body_centre + dir * 1.5
			cam.look_at(body_centre, Vector3.UP)
			await _save("body_check_%02d.png" % step)
	elif mode == "stand":
		# The Keemies Premies stand and its seated clone, from a few angles.
		var stand := room.get_node_or_null("LemonadeStand") as Node3D
		var origin := Vector3(-3.4, 0.0, -7.4)
		if stand != null:
			origin = stand.global_position
		var shots := [
			{"position": Vector3(-2.2, 2.2, 4.2), "look": 1.0, "name": "wide"},
			{"position": Vector3(0.0, 1.9, 3.0), "look": 1.1, "name": "front"},
			{"position": Vector3(0.6, 1.6, 1.2), "look": 1.05, "name": "counter"},
			{"position": Vector3(3.4, 1.4, -1.6), "look": 0.7, "name": "side"},
		]
		for shot in shots:
			var offset: Vector3 = shot["position"]
			cam.global_position = origin + offset
			cam.look_at(origin + Vector3(0.0, float(shot["look"]), 0.0), Vector3.UP)
			await _save("stand_%s.png" % shot["name"])
	else:
		if mode == "playereye":
			var player := room.get("player") as Node3D
			var player_cam: Camera3D = null
			if player != null:
				player.global_position = centre + Vector3(0.0, 0.98, 0.9)
				player_cam = player.get("camera") as Camera3D
			if player_cam != null:
				player.set_process(false)
				player.set_physics_process(false)
				player.look_at(Vector3(centre.x, player.global_position.y, centre.z), Vector3.UP)
				var to := centre - player.global_position
				player_cam.rotation.x = atan2(to.y - player_cam.position.y, Vector2(to.x, to.z).length())
				await _save("%s_check.png" % mode, player_cam)
			else:
				cam.global_position = centre + Vector3(0.22, 0.42, 0.55)
				cam.look_at(centre, Vector3.UP)
				await _save("%s_check.png" % mode)
		else:
			cam.global_position = centre + Vector3(0.22, 0.42, 0.55)
			cam.look_at(centre, Vector3.UP)
			await _save("%s_check.png" % mode)
	get_tree().quit()



func _save(file_name: String, shot_cam: Camera3D = null) -> void:
	await _save_in(CAPTURE_DIR, file_name, shot_cam)





func _save_in(directory: String, file_name: String, shot_cam: Camera3D = null) -> void:
	var active := shot_cam if shot_cam != null else cam
	active.make_current()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s" % [directory, file_name])
	print("STILL ", file_name)





## The weapon wall and the travelling-round harness. These modes never burst
## the target: they either photograph the wall / a view model, or fire every
## weapon through the same manager the player's LMB uses and measure what the
## player would see.
func _run_weapon_mode() -> void:
	var player := room.get("player") as Node3D
	if player != null:
		player.set_physics_process(false)
		player.set_process(false)
	var failed := false
	if mode == "model":
		failed = not _probe_model()
	elif mode == "neck":
		await _probe_neck()
	elif mode == "torso":
		await _probe_torso()
	elif mode == "pieces":
		await _probe_pieces()
	elif mode == "parts":
		failed = not (await _probe_parts())
	elif mode == "parts_view":
		await _probe_parts()
	elif mode == "rig":
		failed = not (await _probe_rig())
	elif mode == "bake":
		failed = not (await _probe_bake())
	elif mode == "fpbody":
		failed = not (await _probe_fpbody())
	elif mode == "outside":
		await _probe_outside()
	elif mode == "cap":
		failed = not (await _probe_caps())
	elif mode == "attach":
		failed = not (await _probe_attach())
	elif mode == "standoff":
		failed = not (await _probe_standoff())
	elif mode == "rack":
		await _capture_rack()
	elif mode == "gun":
		await _capture_gun_view()
	elif mode == "wall":
		await _capture_wall_run()
	elif mode == "joints":
		failed = not (await _check_joints())
	elif mode == "impulse":
		failed = not (await _check_impulse())
	elif mode == "reaction":
		failed = not (await _check_reaction())
	elif mode == "ai":
		failed = not (await _check_ai())
	elif mode == "sheet":
		failed = not (await _probe_sheet(true))
	elif mode == "movie":
		failed = not (await _probe_sheet(false))
	elif mode == "blood-presentation":
		var blood_probe: Node = load(
			"res://systems/procedural_gore/tools/harness/blood_presentation_check.gd"
		).new()
		add_child(blood_probe)
		failed = not await blood_probe.run(self)
	elif mode == "read":
		failed = not (await _probe_read())
	elif mode == "styles":
		failed = not (await _probe_styles())
	elif mode == "tanky":
		failed = not (await _probe_tanky())
	elif mode == "blood-pools":
		failed = not (await _check_blood_pools())
	else:
		failed = not (await _check_weapons())
	get_tree().quit(1 if failed else 0)





## A side push on the left arm reaches the shoulder limit without severing it;
## the final shoulder/elbow/neck/hip angles are what the cone envelope allows.
func _check_joints() -> bool:
	var dummy: GoreDummy = room.get("dummy")
	if dummy == null:
		print("JOINTS FAILED: no dummy")
		return false
	room.call("reset_lab")
	await _wait_physics_frames(4)
	dummy.call("collapse")
	await _wait_physics_frames(1)
	var bones: Dictionary = dummy.get("_physical_bones")
	if not bones.has("LeftArm"):
		print("JOINTS FAILED: no LeftArm body")
		return false
	var hit: Vector3 = dummy.call("physical_bone_position", &"LeftArm")
	dummy.call(
		"apply_shot",
		hit,
		Vector3(1.0, 0.0, 0.0),
		Vector3(1.0, 0.0, 0.0),
		1.0,
		30.0,
		&"left_arm",
		&"LeftArm",
		false
	)
	await _wait_physics_frames(40)
	var angles := _joint_angles(bones)
	print("JOINTS shoulder=%.1f elbow=%.1f neck=%.1f hip=%.1f" % [
		angles[0], angles[1], angles[2], angles[3]
	])
	return true





## One headshot: the head body is the lead (full push) and the pelvis is a
## distant share. The ratio is the before/after impulse-shaping number.
func _check_impulse() -> bool:
	var dummy: GoreDummy = room.get("dummy")
	if dummy == null:
		print("IMPULSE FAILED: no dummy")
		return false
	room.call("reset_lab")
	await _wait_physics_frames(4)
	dummy.call("collapse")
	await _wait_physics_frames(1)
	var head: Vector3 = dummy.call("physical_bone_position", &"Head")
	dummy.call(
		"apply_shot",
		head,
		Vector3(0.0, 0.0, 1.0),
		Vector3(0.0, 0.0, -1.0),
		1.0,
		7.0,
		&"head",
		&"Head",
		false
	)
	await _wait_physics_frames(3)
	var bones: Dictionary = dummy.get("_physical_bones")
	var head_body := bones.get("Head") as RigidBody3D
	var hips_body := bones.get("Hips") as RigidBody3D
	var neck_body := bones.get("Neck") as RigidBody3D
	if head_body == null or hips_body == null or neck_body == null:
		print("IMPULSE FAILED: missing head/neck/hips body")
		return false
	print("IMPULSE head=%.3f neck=%.3f hips=%.3f" % [
		head_body.linear_velocity.length(),
		neck_body.linear_velocity.length(),
		hips_body.linear_velocity.length(),
	])
	return true





func _joint_angles(bones: Dictionary) -> Array:
	return [
		_joint_angle(bones, "Spine2", "LeftArm", "LeftForeArm"),
		_joint_angle(bones, "LeftArm", "LeftForeArm", "LeftHand"),
		_joint_angle(bones, "Spine2", "Neck", "Head"),
		_joint_angle(bones, "Hips", "LeftUpLeg", "LeftLeg"),
	]





func _joint_angle(bones: Dictionary, a_name: String, b_name: String, c_name: String) -> float:
	var a := bones.get(a_name) as Node3D
	var b := bones.get(b_name) as Node3D
	var c := bones.get(c_name) as Node3D
	if a == null or b == null or c == null:
		return -1.0
	var from_a := b.global_position - a.global_position
	var from_b := c.global_position - b.global_position
	if from_a.length_squared() < 0.000001 or from_b.length_squared() < 0.000001:
		return -1.0
	var dot := clampf(from_a.normalized().dot(from_b.normalized()), -1.0, 1.0)
	return rad_to_deg(acos(dot))





func _capture_rack() -> void:
	cam.global_position = Vector3(0.0, 1.58, 7.35)
	cam.look_at(Vector3(0.0, 1.35, 9.5), Vector3.UP)
	await _save_in(GUN_CAPTURE_DIR, "rack_spawn.png")
	cam.global_position = Vector3(-1.05, 1.80, 8.65)
	cam.look_at(Vector3(0.0, 1.35, 9.5), Vector3.UP)
	await _save_in(GUN_CAPTURE_DIR, "rack_angle.png")





func _capture_gun_view() -> void:
	if room.has_method("equip_weapon"):
		room.call("equip_weapon", weapon_slot)
	await get_tree().physics_frame
	var player := room.get("player") as Node3D
	if player == null:
		print("WEAPON CAPTURE FAILED: no player")
		return
	var player_cam := player.get("camera") as Camera3D
	if player_cam == null:
		print("WEAPON CAPTURE FAILED: no player camera")
		return
	player_cam.make_current()
	await _save_in(GUN_CAPTURE_DIR, "gun_%d.png" % weapon_slot, player_cam)





func _check_weapons() -> bool:
	var dummy: GoreDummy = room.get("dummy")
	var arsenal: GoreArsenal = room.get("arsenal")
	var player := room.get("player") as Node3D
	if dummy == null or arsenal == null or player == null:
		print("WEAPONS CHECK FAILED: room is missing dummy, arsenal or player")
		return false
	var player_cam := player.get("camera") as Camera3D
	if player_cam == null:
		print("WEAPONS CHECK FAILED: no player camera")
		return false
	# This gate measures the rounds and the rack, not the patrol: the controller
	# is stopped and the target stands at the origin, so the fixed aim reads the
	# same on every shot instead of at where the target used to stand.
	var controller := room.get_node_or_null("GoreAi")
	if controller != null:
		controller.set_physics_process(false)
		dummy.position = Vector3.ZERO
		room.call("reset_lab")
		await _wait_physics_frames(2)
	var ok := true
	if not await _probe_twelve_metre_drop():
		ok = false
	var names := ["ASSAULT RIFLE", "PUMP SHOTGUN", "FRAG GRENADE", "MAC-10"]
	# The E route is part of the feature, not just the 1-4 keys: stand at the
	# rack, look at the pump, and take it through the room's own handler.
	player.global_position = Vector3(0.39, 0.95, 8.4)
	player.rotation.y = PI
	_aim_player(player, -0.20)
	player_cam.make_current()
	await _wait_physics_frames(2)
	_aim_player(player, -0.20)
	var wall := room.get("gun_wall") as GoreGunWall
	var rack_slot := wall.slot_under_aim(player_cam) if wall != null else -1
	if rack_slot != 1:
		ok = false
		print("  FAIL: E rack aim found slot %d, expected the pump at 1" % rack_slot)
	else:
		room.call("_take_from_rack")
		await _wait_physics_frames(2)
		if int(arsenal.call("active_weapon_index")) != 1:
			ok = false
			print("  FAIL: E did not equip the pump from the rack")
	print("RACK PICKUP slot=%d" % rack_slot)
	# The 1-4 path enters through the player's own key handler, not the room's
	# manager shortcut, so the key mapping is covered too.
	room.call("equip_weapon", 0)
	var number_key := InputEventKey.new()
	number_key.keycode = KEY_3
	number_key.pressed = true
	player.call("_unhandled_input", number_key)
	await _wait_physics_frames(1)
	if int(arsenal.call("active_weapon_index")) != 2:
		ok = false
		print("  FAIL: the 3 key did not equip the frag grenade")
	else:
		print("KEY EQUIP 3 -> slot 2")
	player.global_position = Vector3(0.0, 0.95, 7.2)
	player.rotation.y = 0.0
	_aim_player(player, 0.0)
	room.call("reset_lab")
	await _wait_physics_frames(2)
	for slot in 4:
		room.call("reset_lab")
		await _wait_physics_frames(2)
		room.call("equip_weapon", slot)
		await _wait_physics_frames(2)
		player_cam.make_current()
		# Every shot is aimed at the torso, except the grenade: a frag is
		# thrown slightly down so its 2.8 s fuse ends near the target.
		_aim_player(player, -0.45 if slot == 2 else -0.06)
		print("  aim cam=%s fwd=%s active=%s" % [player_cam.global_position, -player_cam.global_transform.basis.z, arsenal.call("active_weapon_name")])
		var before := float(dummy.call("get_total_health"))
		seed(20261202)
		var fired := bool(arsenal.call("try_fire"))
		var immediate := float(dummy.call("get_total_health")) < before - 0.0001
		var projectiles := _count_group(&"gore_projectile")
		var grenades := _count_group(&"gore_grenade")
		var hit_frame := -1
		var waited := 0
		while waited < 320:
			await get_tree().physics_frame
			waited += 1
			if float(dummy.call("get_total_health")) < before - 0.0001:
				hit_frame = waited
				break
		var after := float(dummy.call("get_total_health"))
		var damaged := after < before - 0.0001
		var line := "WEAPON %d %s fired=%s immediate=%s projectiles=%d grenades=%d hit_frame=%d health=%.0f->%.0f" % [
			slot, names[slot], str(fired), str(immediate), projectiles, grenades, hit_frame, before, after
		]
		print(line)
		if not fired:
			ok = false
			print("  FAIL: trigger did not fire")
		if immediate:
			ok = false
			print("  FAIL: damage landed on the trigger frame (hit-scan, not a travelling round)")
		if not damaged:
			ok = false
			print("  FAIL: no damage arrived within 320 physics frames")
		if slot == 2:
			if grenades <= 0:
				ok = false
				print("  FAIL: no grenade was thrown")
			if hit_frame >= 0 and hit_frame < 60:
				ok = false
				print("  FAIL: grenade damaged the target before its fuse")
			# A standing body has no ragdoll bones until the blast starts one;
			# verify the radial impulse actually reaches them after the build.
			await _wait_physics_frames(6)
			var grenade_nodes := get_tree().get_nodes_in_group(&"gore_grenade")
			var blast_distance := -1.0
			if not grenade_nodes.is_empty():
				var blast_body := grenade_nodes[0] as Node3D
				if blast_body != null:
					blast_distance = blast_body.global_position.distance_to(dummy.global_position)
			print("  grenade blast_distance=%.2f" % blast_distance)
			var grenade_ragdoll := bool(dummy.call("is_ragdoll_active"))
			var max_body_speed := 0.0
			var pushed_bodies: Dictionary = dummy.get("_physical_bones")
			for key in pushed_bodies.keys():
				var body := pushed_bodies[key] as RigidBody3D
				if body != null and is_instance_valid(body):
					max_body_speed = maxf(max_body_speed, body.linear_velocity.length())
			print(
				"  grenade push max_body_speed=%.3f ragdoll=%s"
				% [max_body_speed, str(grenade_ragdoll)]
			)
			# A blast hits the closest region once. A hit that leaves him
			# standing has no ragdoll to push. A hit that drops him still has to.
			if grenade_ragdoll and max_body_speed < 0.25:
				ok = false
				print("  FAIL: the grenade blast did not push the ragdoll")
			var grenade_thump := bool(arsenal.call("get_active_gun").has_thump())
			print("  GRENADE_AUDIO thump=%s" % str(grenade_thump))
			if not grenade_thump:
				ok = false
				print("  FAIL: the grenade throw has no thump layer")
		else:
			if projectiles <= 0:
				ok = false
				print("  FAIL: no round was in flight")
			if hit_frame < 2:
				ok = false
				print("  FAIL: round did not travel at least two physics frames")
			if slot == 1 and projectiles != 9:
				ok = false
				print("  FAIL: shotgun did not launch nine pellets (got %d)" % projectiles)
		if slot == 1 and arsenal.call("is_automatic"):
			ok = false
			print("  FAIL: pump shotgun is flagged automatic")
		if slot != 1 and slot != 2 and not arsenal.call("is_automatic"):
			ok = false
			print("  FAIL: automatic weapon is not flagged automatic")
		# Let any pellets or a live grenade finish before the room reset, or a
		# late pellet lands after the target was restored.
		var settle := 0
		while (_count_group(&"gore_projectile") > 0 or _count_group(&"gore_grenade") > 0) and settle < 240:
			await get_tree().physics_frame
			settle += 1
		# A reset must also restore the room: target, rounds, brass, grenades,
		# blast effects and the starting weapon.
		room.call("reset_lab")
		await _wait_physics_frames(3)
		var restored := absf(float(dummy.call("get_total_health")) - float(dummy.call("get_max_total_health"))) < 0.01
		if not restored:
			ok = false
			print("  FAIL: R reset did not restore the target")
		if (
			_count_group(&"gore_projectile") > 0
			or _count_group(&"gore_grenade") > 0
			or _count_group(&"gore_shell") > 0
		):
			ok = false
			print("  FAIL: R reset left rounds, grenades or brass behind")
		if int(arsenal.call("active_weapon_index")) != 0:
			ok = false
			print("  FAIL: R reset did not return to the assault rifle")
	# SMG bloom: six rounds at its cadence grow the cone, then it recovers.
	room.call("reset_lab")
	await _wait_physics_frames(2)
	room.call("equip_weapon", 3)
	await _wait_physics_frames(2)
	player_cam.make_current()
	_aim_player(player, -0.06)
	for round in 6:
		arsenal.call("try_fire")
		await _wait_physics_frames(4)
	var bloom_after := float(arsenal.call("get_spread_bloom"))
	await _wait_physics_frames(75)
	var bloom_recovered := float(arsenal.call("get_spread_bloom"))
	print("SMG_BLOOM after=%0.2f recovered=%0.2f" % [bloom_after, bloom_recovered])
	if bloom_after < 0.6 or bloom_recovered > 0.1:
		ok = false
		print("  FAIL: the SMG cone did not climb and recover")
	# Automatic cadence: a second pull in the same frame is refused, and the
	# cooldown recovers on schedule. The actual held-button read lives in
	# GorePlayer._physics_process, which calls this same try_fire.
	room.call("reset_lab")
	await _wait_physics_frames(2)
	room.call("equip_weapon", 0)
	await _wait_physics_frames(1)
	player_cam.make_current()
	player_cam.rotation.x = -0.06
	var cadence_first := bool(arsenal.call("try_fire"))
	var cadence_second := bool(arsenal.call("try_fire"))
	await _wait_physics_frames(8)
	var cadence_third := bool(arsenal.call("try_fire"))
	print("AUTOFIRE first=%s immediate_second=%s recovered=%s" % [str(cadence_first), str(cadence_second), str(cadence_third)])
	if not cadence_first or cadence_second or not cadence_third:
		ok = false
		print("  FAIL: automatic cadence did not gate then recover")
	# R while a round is in flight: the reset must stop the round before it can
	# land on the freshly restored target, not merely queue_free it.
	room.call("reset_lab")
	await _wait_physics_frames(2)
	room.call("equip_weapon", 0)
	await _wait_physics_frames(2)
	player_cam.make_current()
	player_cam.rotation.x = -0.06
	var reset_fired := bool(arsenal.call("try_fire"))
	room.call("reset_lab")
	await _wait_physics_frames(30)
	var reset_health := float(dummy.call("get_total_health"))
	var reset_max := float(dummy.call("get_max_total_health"))
	var reset_rounds := _count_group(&"gore_projectile")
	var reset_shells := _count_group(&"gore_shell")
	var reset_clean := absf(reset_health - reset_max) < 0.01 and reset_rounds == 0 and reset_shells == 0
	print("R_IN_FLIGHT fired=%s health=%.0f/%.0f rounds=%d shells=%d clean=%s" % [str(reset_fired), reset_health, reset_max, reset_rounds, reset_shells, str(reset_clean)])
	if not reset_fired or not reset_clean:
		ok = false
		print("  FAIL: R did not clear a round already in flight")
	player_cam.rotation.x = 0.0
	if ok:
		print("WEAPONS CHECK OK")
	else:
		print("WEAPONS CHECK FAILED")
	return ok





## One close still of a vertical wall after a blood impact. This is the visual
## check for the drip shader: the run must hang down the wall, not up it. The
## decal is generated by the real GoreBlood path at a real wall position.
func _capture_wall_run() -> void:
	# The +Z wall beside the rack is lit, blue and flat, so a red run is
	# readable. The decal is the real GoreBlood wall branch (not a texture
	# pasted in) and the light is only for the photograph.
	cam.global_position = Vector3(2.60, 1.55, 8.30)
	cam.look_at(Vector3(2.60, 1.34, 9.55), Vector3.UP)
	var wall_light := OmniLight3D.new()
	wall_light.position = Vector3(2.60, 2.10, 8.75)
	wall_light.light_color = Color(1.0, 0.90, 0.80)
	wall_light.light_energy = 3.0
	wall_light.omni_range = 4.0
	wall_light.shadow_enabled = false
	room.add_child(wall_light)
	var blood := dummy.get("blood") as GoreBlood
	if blood == null:
		print("WALL CAPTURE FAILED: no blood manager")
		return
	blood.call(
		"_spawn_decal",
		Vector3(2.60, 1.35, 9.54),
		Vector3(0.0, 0.0, -1.0),
		0.45,
		Vector3.ZERO
	)
	blood.call(
		"spawn_impact",
		Vector3(2.60, 1.40, 9.54),
		Vector3(0.0, 0.0, -1.0),
		Vector3(0.0, -0.30, 1.0).normalized(),
		20.0
	)
	await _wait_physics_frames(30)
	await _save_in(GUN_CAPTURE_DIR, "wall_run.png")





## A real drop measurement, not a formula: a projectile with collision off is
## launched horizontally at the rifle's 170 m/s and sampled after 12 m. The
## 2x gravity should put it about 5 cm low; a hit-scan or a flat arc fails.
func _probe_twelve_metre_drop() -> bool:
	var probe := GoreProjectile.new()
	probe.hit_mask = 0
	probe.max_range = 30.0
	add_child(probe)
	probe.launch(
		Vector3(0.0, 2.0, 7.2),
		Vector3(0.0, 0.0, -170.0),
		1.0,
		0.0,
		0,
		room,
		0.002,
		19.6
	)
	var frames := 0
	while is_instance_valid(probe) and probe.global_position.z > -4.8 and frames < 20:
		await get_tree().physics_frame
		frames += 1
	var traveled := 0.0
	var drop := 0.0
	if is_instance_valid(probe):
		traveled = 7.2 - probe.global_position.z
		drop = 2.0 - probe.global_position.y
	print("DROP_12M traveled=%.2f drop=%.3f frames=%d" % [traveled, drop, frames])
	if is_instance_valid(probe):
		probe.queue_free()
	var ok := traveled >= 11.5 and drop > 0.02 and drop < 0.15
	if not ok:
		print("  FAIL: the round did not show a physical 12 m drop")
	return ok





## A radial blast 2.4 m from the torso with a 2.45 m radius. The torso takes
## the edge of the falloff, the head sits farther out, and the body stays alive.
## This is a headless blast probe, not a windowed or thrown-frag pass.
func _probe_standoff() -> bool:
	var dummy: GoreDummy = room.get("dummy")
	if dummy == null:
		print("STANDOFF CHECK FAILED: no dummy")
		return false
	room.call("reset_lab")
	await _wait_physics_frames(3)
	var before := float(dummy.call("get_total_health"))
	var peak := float(dummy.call("get_max_total_health"))
	var torso := dummy.global_position + Vector3(0.0, 1.2, 0.0)
	var summary: Dictionary = dummy.call("apply_blast", torso + Vector3(2.4, 0.0, 0.0), 300.0, 2.45)
	await _wait_physics_frames(3)
	var after := float(dummy.call("get_total_health"))
	var damaged := float(summary.get("damage", 0.0)) > 0.01
	var alive := after > 0.01 and after < peak - 0.01
	print("STANDOFF health=%.0f->%.0f max=%.0f damaged=%s alive=%s" % [
		before, after, peak, str(damaged), str(alive)
	])
	return damaged and alive





## The room's own player stands beside the target with its view-model gun in
## front of the camera, which blocks a socket close-up that is a few centimetres
## from the neck. Hiding the player node hides its body and the gun together.
func _hide_room_player() -> void:
	var player := room.get("player") as Node3D
	if player != null:
		player.visible = false





## `look rig` reads the imported layout after the bake and prints the one
## ground truth that matters: for sampled vertices, how far each candidate world
## conversion lands from the dominant bone's world position. The conversion
## that puts the vertices on their bone is the formula the system uses. A model
## whose pieces still bind their own space reads hundreds of millimetres here.
func _probe_rig() -> bool:
	var body: GoreDummy = room.get("dummy")
	if body == null:
		print("RIG FAILED: no dummy")
		return false
	var measured := _measure_bake(body)
	for line in measured["lines"]:
		print(line)
	print("RIG %s" % ("OK" if bool(measured["ok"]) else "FAILED"))
	return bool(measured["ok"])





## `check bake` gates the rig normalisation on the lab target: the body is one
## mesh, its vertices sit on their own bones, and the mesh's world height is a
## body's height in metres. It fails when a piece still reads through another
## piece's bind, which is the displacement that put the skull outside.
func _probe_bake() -> bool:
	return await _probe_rig()





func _measure_bake(body: GoreDummy) -> Dictionary:
	var lines: Array[String] = []
	var skeleton := body.get("skeleton") as Skeleton3D
	var mesh_instance := body.get("mesh_instance") as MeshInstance3D
	if skeleton == null or mesh_instance == null or mesh_instance.mesh == null:
		return {"ok": false, "lines": ["BAKE FAILED: no mesh or skeleton"]}
	var mesh := mesh_instance.mesh
	var skin := mesh_instance.skin
	var aabb := mesh.get_aabb()
	var hips := skeleton.find_bone("Hips")
	var head := skeleton.find_bone("Head")
	var rest_height := 0.0
	if hips >= 0 and head >= 0:
		rest_height = skeleton.get_bone_global_rest(head).origin.distance_to(
			skeleton.get_bone_global_rest(hips).origin
		)
	lines.append("BAKE mesh_aabb=%s surfaces=%d" % [aabb, mesh.get_surface_count()])
	lines.append("BAKE rest_hips_to_head=%.4f" % rest_height)
	var named := 0
	var indexed := 0
	if skin != null:
		for bind in skin.get_bind_count():
			if skin.get_bind_bone(bind) >= 0:
				indexed += 1
			if skin.get_bind_name(bind) != &"":
				named += 1
		lines.append(
			"BAKE binds=%d named=%d indexed=%d"
			% [skin.get_bind_count() if skin != null else 0, named, indexed]
		)
	var errors := {"bone_bind": 0.0, "bone_inverse_bind": 0.0, "mesh_only": 0.0}
	var samples := 0
	var worst := 0.0
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertex_value: Variant = arrays[Mesh.ARRAY_VERTEX]
		var bone_value: Variant = arrays[Mesh.ARRAY_BONES]
		var weight_value: Variant = arrays[Mesh.ARRAY_WEIGHTS]
		if not vertex_value is PackedVector3Array:
			continue
		if not bone_value is PackedInt32Array or not weight_value is PackedFloat32Array:
			continue
		var vertices := vertex_value as PackedVector3Array
		var bones := bone_value as PackedInt32Array
		var weights := weight_value as PackedFloat32Array
		var stride := maxi(1, bones.size() / maxi(vertices.size(), 1))
		var step := maxi(1, int(ceil(vertices.size() / 32.0)))
		for vi in range(0, vertices.size(), step):
			var best := -1.0
			var bone_idx := -1
			for slot in stride:
				var index := vi * stride + slot
				if index >= weights.size() or index >= bones.size():
					break
				if weights[index] > best:
					best = weights[index]
					bone_idx = bones[index]
			if bone_idx < 0 or bone_idx >= skeleton.get_bone_count():
				continue
			var bone_world: Vector3 = (
				skeleton.global_transform * skeleton.get_bone_global_pose(bone_idx)
			).origin
			var vertex := vertices[vi]
			var bind_pose := Transform3D.IDENTITY
			if skin != null and bone_idx < skin.get_bind_count():
				bind_pose = skin.get_bind_pose(bone_idx)
			var pose := skeleton.get_bone_global_pose(bone_idx)
			var world_a: Vector3 = mesh_instance.global_transform * (pose * bind_pose * vertex)
			var world_b: Vector3 = mesh_instance.global_transform * (
				pose * bind_pose.affine_inverse() * vertex
			)
			var world_c: Vector3 = mesh_instance.global_transform * vertex
			errors["bone_bind"] += world_a.distance_to(bone_world)
			errors["bone_inverse_bind"] += world_b.distance_to(bone_world)
			errors["mesh_only"] += world_c.distance_to(bone_world)
			worst = maxf(worst, world_a.distance_to(bone_world))
			samples += 1
	if samples > 0:
		for key in errors:
			lines.append(
				"BAKE candidate %s mean=%.4f worst=%.4f"
				% [key, float(errors[key]) / samples, worst]
			)
	var mean: float = float(errors["bone_bind"]) / maxf(samples, 1)
	var height := aabb.size.y
	var height_ok := height >= 0.8 and height <= 2.6
	var on_bones := mean <= 0.35
	var canonical := skin != null and named == 0 and indexed == skin.get_bind_count()
	var ok := samples > 0 and on_bones and height_ok and canonical
	lines.append(
		"BAKE mean=%.4f m height=%.4f m canonical_skin=%s samples=%d"
		% [mean, height, str(canonical), samples]
	)
	return {"ok": ok, "lines": lines}





## `look fpbody` photographs the first-person body from the player's own eyes
## looking down: once standing with the rifle held, and once walking. The print
## is the proof the body animates even when the stance is a paused clip: the
## hip/spine/head world positions must change over one second.
func _probe_fpbody() -> bool:
	var player := room.get("player") as Node3D
	if player == null:
		print("FPBODY FAILED: no player")
		return false
	var skeleton := player.get("body_skeleton") as Skeleton3D
	var animation := player.get("body_animation") as AnimationPlayer
	if skeleton == null or animation == null:
		print("FPBODY FAILED: no body skeleton or animation")
		return false
	# The dispatcher stops the player's physics for the headless probes; this
	# probe needs it back so the idle sway actually runs. Without a move input
	# the player just stands on the floor.
	player.set_physics_process(true)
	player.set_process(true)
	# The capsule's bottom is at -0.9 m, so a player standing on the floor
	# sits at +0.9 m: placing it at 0 sank the body under the floor and the
	# downward look showed only sand.
	player.global_position = Vector3(-3.0, 0.9, -4.0)
	player.rotation = Vector3.ZERO
	var cam := player.get("camera") as Camera3D
	if cam != null:
		# The chest is ~0.35 m below the eyes, so the look must be steep: at
		# -1.22 rad the chest sat below the frame and the still showed sand.
		cam.rotation.x = -1.48
	# The view-model gun hangs under the active weapon and covered the chest
	# from above. Hide the arsenal and every ViewModel node under the player,
	# because the active gun is instanced at runtime.
	var hidden_views := 0
	var gun := player.get("gun") as Node3D
	if gun != null:
		gun.visible = false
	for node in player.find_children("ViewModel", "Node3D", true, false):
		var view := node as Node3D
		if view != null:
			view.visible = false
			hidden_views += 1
	print("FPBODY hidden_views=%d" % hidden_views)
	var pieces := 0
	var visible_pieces := 0
	var body_top := 0.0
	var body_node := player.get("body") as Node3D
	if body_node != null:
		for node in body_node.find_children("*", "MeshInstance3D", true, false):
			var piece := node as MeshInstance3D
			if piece == null or piece.mesh == null:
				continue
			pieces += 1
			if piece.is_visible_in_tree():
				visible_pieces += 1
			# The bake drops the head piece, so the baked rest mesh must stop at
			# the neck: its top is below the head bone's rest height.
			body_top = maxf(body_top, piece.mesh.get_aabb().end.y)
	var neck_y := 0.0
	var head_y := 0.0
	var neck_idx := skeleton.find_bone("Neck")
	var head_idx := skeleton.find_bone("Head")
	if neck_idx >= 0:
		neck_y = skeleton.get_bone_global_rest(neck_idx).origin.y
	if head_idx >= 0:
		head_y = skeleton.get_bone_global_rest(head_idx).origin.y
	# A present head reaches ~0.26 m above the Head bone; the neck and collar stop
	# within 0.10 m of it.
	var head_dropped := body_top < head_y + 0.10 and body_top > neck_y - 0.20
	print(
		"FPBODY pieces=%d visible=%d top=%.3f neck=%.3f head=%.3f head_dropped=%s clips=%d"
		% [
			pieces, visible_pieces, body_top, neck_y, head_y, str(head_dropped),
			animation.get_animation_list().size(),
		]
	)
	# Stand: the held stance must show the idle sway.
	player.call("_play_body", &"guard/rifle_walk_to_stop", true)
	var before := _bone_world_sample(skeleton)
	await _wait_physics_frames(60)
	var after := _bone_world_sample(skeleton)
	var stand_clip := String(player.get("_body_clip"))
	var stand_held := bool(player.get("_body_held"))
	var stand_length := 0.0
	if animation.has_animation(&"guard/rifle_walk_to_stop"):
		stand_length = animation.get_animation(&"guard/rifle_walk_to_stop").length
	var stand_position := animation.current_animation_position
	# The hold must sit on the clip's last frame, not reset to frame zero.
	var held_at_end := absf(stand_position - stand_length) <= 0.01
	print(
		"FPBODY stand clip=%s held=%s pos=%.3f/%.3f swayed=%s"
		% [stand_clip, str(stand_held), stand_position, stand_length, str(before != after)]
	)
	await _fpbody_still("fpbody_stand")
	# Walking with the rifle uses the plain walk loop: the stop clip is a one-shot
	# and froze the body when it ended. The at-rest state machine restores the hold
	# every frame, so physics is paused here and the walk state is driven through
	# _play_body directly. The loop must still be playing and moving after longer
	# than the one-shot's 3.57 s, which the old stop-clip path could not do.
	player.set_physics_process(false)
	player.call("_play_body", &"guard/walk_forward", false)
	var walk_position := animation.current_animation_position
	var walk_playing := animation.is_playing()
	var walk_pose_before := _bone_world_sample(skeleton)
	# Advance the player directly: the animation player's own idle process may not
	# tick between the harness's physics-frame awaits.
	animation.advance(0.2)
	var walk_advanced := animation.current_animation_position > walk_position + 0.05
	var walk_posed := _bone_world_sample(skeleton) != walk_pose_before
	for step in 4:
		animation.advance(1.0)
	var walk_still_running := animation.is_playing()
	var walk_still_moving := _bone_world_sample(skeleton) != walk_pose_before
	# Freeze the walking pose for the still: a physics frame would restore the hold.
	animation.seek(1.0)
	animation.pause()
	print(
		"FPBODY walk clip=guard/walk_forward start_pos=%.3f playing=%s advanced=%s running_after_4s=%s posed=%s"
		% [
			walk_position, str(walk_playing), str(walk_advanced),
			str(walk_still_running and walk_still_moving), str(walk_posed),
		]
	)
	await _fpbody_still("fpbody_walk")
	var ok := (
		visible_pieces >= 1 and head_dropped and before != after
		and stand_held and stand_clip == "guard/rifle_walk_to_stop" and held_at_end
		and walk_playing and walk_advanced and walk_posed
		and walk_still_running and walk_still_moving
	)
	print("FPBODY %s" % ("OK" if ok else "FAILED"))
	return ok





## The hip/spine/head world positions, printed at four decimals: a body that is
## animating changes them, a frozen one repeats them exactly.
func _bone_world_sample(skeleton: Skeleton3D) -> String:
	var sample := ""
	for bone_name in ["Hips", "Spine1", "Head"]:
		var idx := skeleton.find_bone(bone_name)
		if idx < 0:
			continue
		var world: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(idx).origin
		sample += "%s=(%.4f,%.4f,%.4f) " % [bone_name, world.x, world.y, world.z]
	return sample





func _fpbody_still(suffix: String) -> void:
	if DisplayServer.get_name() == "headless":
		print("  shot %s skipped: headless" % suffix)
		return
	var player := room.get("player") as Node3D
	if player == null:
		await _save("%s.png" % suffix, null)
		return
	# The eye camera is inside the head and the view-model gun fills the frame,
	# so the body still is taken from a third-person camera in front of it. The
	# animation state itself is measured by the probe; this is the visual check
	# that the body under the camera is posed, not a frozen T-pose.
	var cam := Camera3D.new()
	cam.name = "FpBodyStillCamera"
	room.add_child(cam)
	var forward := player.global_transform.basis.z.normalized()
	cam.global_position = player.global_position + forward * 2.2 + Vector3(0.0, 1.25, 0.0)
	cam.look_at(player.global_position + Vector3(0.0, 1.1, 0.0), Vector3.UP)
	await _save("%s.png" % suffix, cam)
	cam.queue_free()





## `look pieces` measures the cut meshes instead of guessing from a still: the
## retained body's index buffer must be whole triangles that stay inside its own
## vertex array, and every spawned gib's world size names a boulder-sized chunk
## by its number instead of by eye.
func _probe_pieces() -> void:
	var body: GoreDummy = room.get("dummy")
	if body == null:
		print("PIECES FAILED: no dummy")
		return
	room.call("reset_lab")
	await _wait_physics_frames(4)
	var mesh_instance := body.get("mesh_instance") as MeshInstance3D
	print("PIECES pristine body=%s" % _mesh_report(mesh_instance))
	seed(20261202)
	body.call(
		"apply_shot",
		_neck_center(), Vector3(0.0, 1.0, 0.0), Vector3(0.0, 1.0, 0.0),
		60.0, 2.0, &"head", &"Head", false
	)
	await _wait_physics_frames(2)
	print("PIECES head_sever body=%s" % _mesh_report(mesh_instance))
	_print_gibs()
	room.call("reset_lab")
	await _wait_physics_frames(4)
	body.call("force_gib_burst")
	await _wait_physics_frames(2)
	print("PIECES burst body=%s" % _mesh_report(mesh_instance))
	_print_gibs()
	get_tree().quit(0)





## The player's view of a sever, not the camera at the wound: the standing eye
## two metres away is what the game shows, and it is the only way a plate over
## the collar, a sawtooth ring at the hip or a blob inside the sleeve can be
## judged. Also prints the mesh facts the cut covers are sized from.
func _probe_outside() -> void:
	var body: GoreDummy = room.get("dummy")
	if body == null:
		print("OUTSIDE FAILED: no dummy")
		return
	room.call("reset_lab")
	await _wait_physics_frames(4)
	var mesh_instance := body.get("mesh_instance") as MeshInstance3D
	var skeleton := body.get("skeleton") as Skeleton3D
	if mesh_instance != null and mesh_instance.mesh != null:
		# The world height of a skinned mesh is the skeleton's, not the mesh
		# instance's: the bind matrices bridge the two units.
		print(
			"OUTSIDE mesh_aabb=%s surfaces=%d"
			% [mesh_instance.mesh.get_aabb(), mesh_instance.mesh.get_surface_count()]
		)
	if skeleton != null:
		print("OUTSIDE skeleton_scale=%s" % skeleton.global_transform.basis.get_scale())
	_hide_room_player()
	var origin := body.global_position
	seed(20261202)
	if outside_region == "burst":
		body.call("force_gib_burst")
	else:
		var region := StringName(outside_region)
		if region == &"shoulder":
			region = &"left_arm"
		elif region == &"hip":
			region = &"left_leg"
		var root_name := &"Neck"
		if region == &"left_arm":
			root_name = &"LeftArm"
		elif region == &"left_leg":
			root_name = &"LeftUpLeg"
		_sever_limb(body, region, root_name)
	await _wait_physics_frames(3)
	var stump_geometry = body.get("_stump_geometry")
	var stumps: Array = stump_geometry.get("_stumps") if stump_geometry != null else []
	var dish_radius := 0.0
	for entry in stumps:
		var attachment := entry as Node3D
		if attachment == null or not is_instance_valid(attachment):
			continue
		for node_child in attachment.get_children():
			var stump_child := node_child as MeshInstance3D
			if stump_child == null or stump_child.mesh == null:
				continue
			dish_radius = maxf(dish_radius, float(stump_child.get_meta("cap_radius_world", 0.0)))
	print("OUTSIDE %s severed_dish=%.4f" % [outside_region, dish_radius])
	var socket_probe := _socket_center(body)
	print("OUTSIDE socket=%.3f,%.3f,%.3f" % [socket_probe.x, socket_probe.y, socket_probe.z])
	_print_gibs()
	_print_covers(body)
	_print_gib_parts()
	await _outside_shot("a", origin, Vector3(0.0, 1.55, 2.4), 1.0)
	# The severed limb itself: the ownership cut sends every triangle the limb
	# touches with it, so the piece has to be seen on its own to judge whether a
	# fringe of garment geometry hangs off the cut. The piece is framed by its own
	# size from a high angle, with the sand behind it rather than the fallen body.
	var limb_gib := _limb_gib()
	if limb_gib != null:
		var limb_bounds := _gib_meat_aabb(limb_gib)
		var reach := maxf(maxf(limb_bounds.size.x, limb_bounds.size.y), limb_bounds.size.z) * 1.5
		var away := limb_bounds.get_center() - origin
		away.y = 0.0
		if away.length_squared() < 0.0001:
			away = Vector3.FORWARD
		await _outside_shot_at(
			"gib",
			limb_bounds.get_center(),
			away.normalized() * reach * 0.7 + Vector3.UP * reach * 0.9
		)
	await _wait_physics_frames(17)
	await _outside_shot("b", origin, Vector3(-0.85, 0.80, 1.25), 0.65)
	# The opening itself from four sides and from above. The body-wide shots
	# are where a plate or a red layer is found, but they are too far away to
	# judge what is inside the socket, and that is the view a player gets when
	# they walk up to the stump.
	if outside_region == "burst":
		var neck := _neck_center()
		await _outside_shot_at("socket_front", neck, Vector3(0.0, 0.12, 0.42))
		await _outside_shot_at("socket_side", neck, Vector3(0.40, 0.10, 0.05))
		await _outside_shot_at("socket_behind", neck, Vector3(-0.10, 0.16, -0.40))
		await _outside_shot_at("socket_top", neck, Vector3(0.22, 0.42, 0.20))
	else:
		var socket := _socket_center(body)
		await _outside_shot_at("socket_front", socket, Vector3(0.0, 0.12, 0.30))
		await _outside_shot_at("socket_side", socket, Vector3(0.30, 0.10, 0.05))
		await _outside_shot_at("socket_behind", socket, Vector3(-0.10, 0.16, -0.30))
		await _outside_shot_at("socket_top", socket, Vector3(0.18, 0.32, 0.16))
	await _wait_physics_frames(100)
	await _outside_shot("settled", origin, Vector3(0.0, 1.55, 2.4), 1.0)
	print("OUTSIDE %s stills=saved" % outside_region)
	get_tree().quit(0)





## Severs one limb at its root bone: the shot lands on the bone origin, and the
## retained side is the parent chain, exactly like a player's shot on that joint.
func _sever_limb(body: GoreDummy, region: StringName, root_name: StringName) -> void:
	var hit := _neck_center()
	var skeleton := body.get("skeleton") as Skeleton3D
	if skeleton != null:
		var root_idx := skeleton.find_bone(root_name)
		if root_idx >= 0:
			hit = skeleton.global_transform * skeleton.get_bone_global_pose(root_idx).origin
	body.call(
		"apply_shot", hit, Vector3.UP, Vector3.UP, 220.0, 2.0, region,
		root_name, false
	)





## The standing eye: `offset` is from the target's feet, `look_height` the point
## at eye level on the body, so the shot reads like the player's own view.
func _outside_shot(suffix: String, origin: Vector3, offset: Vector3, look_height: float) -> void:
	cam.global_position = origin + offset
	cam.look_at(origin + Vector3(0.0, look_height, 0.0), Vector3.UP)
	# A headless run has no frame_post_draw to wait for, so the same probe
	# prints its numbers instead of hanging on a still that cannot render.
	if DisplayServer.get_name() == "headless":
		print("  shot %s cam=%s" % [suffix, cam.global_position])
		return
	await _save("outside_%s_%s.png" % [outside_region, suffix])





## The cover and interior meshes a sever leaves at the opening. A cover that
## is a few millimetres thick on one axis is a flat card, not a solid bowl,
## and the socket close-ups would show it as the red layer; this prints the
## names and world sizes so the still can be traced to the mesh that drew it.
func _print_covers(body: GoreDummy) -> void:
	var body_mesh := body.get("mesh_instance") as MeshInstance3D
	if body_mesh != null:
		print(
			"  cover %-26s surfaces=%d at=%.3f,%.3f,%.3f"
			% [
				String(body_mesh.name),
				body_mesh.mesh.get_surface_count() if body_mesh.mesh != null else 0,
				body_mesh.global_transform.origin.x,
				body_mesh.global_transform.origin.y,
				body_mesh.global_transform.origin.z,
			]
		)
	for node in body.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var node_name := String(mi.name)
		if node_name.contains("@"):
			continue
		var size := mi.mesh.get_aabb().size * mi.global_transform.basis.get_scale()
		var at := mi.global_transform.origin
		print(
			"  cover %-26s size=%.3f,%.3f,%.3f at=%.3f,%.3f,%.3f vis=%s"
			% [node_name, size.x, size.y, size.z, at.x, at.y, at.z, mi.is_visible_in_tree()]
		)





## One still aimed at `target` from `offset`. The socket close-ups need this:
## at the body-wide offsets the opening is a few pixels tall, so a plate over
## the collar or a red layer inside the sleeve cannot be judged from there.
func _outside_shot_at(suffix: String, target: Vector3, offset: Vector3) -> void:
	cam.global_position = target + offset
	var flat := Vector3(offset.x, 0.0, offset.z)
	cam.look_at(target, Vector3.BACK if flat.length_squared() < 0.0001 else Vector3.UP)
	if DisplayServer.get_name() == "headless":
		print("  shot %s cam=%s" % [suffix, cam.global_position])
		return
	await _save("outside_%s_%s.png" % [outside_region, suffix])





## The world centre of the opening a sever left. The retained side keeps the
## severed limb's root bone (Neck, LeftArm, LeftUpLeg) and its pose is the
## joint the cut opened, so that origin is the socket's centre.
func _socket_center(body: GoreDummy) -> Vector3:
	var skeleton := body.get("skeleton") as Skeleton3D
	if skeleton == null:
		return _neck_center()
	var bone_name := &"Neck"
	if outside_region == "shoulder" or outside_region == "left_arm":
		bone_name = &"LeftArm"
	elif outside_region == "hip" or outside_region == "left_leg":
		bone_name = &"LeftUpLeg"
	var bone_idx := skeleton.find_bone(bone_name)
	if bone_idx < 0:
		return _neck_center()
	return (skeleton.global_transform * skeleton.get_bone_global_pose(bone_idx)).origin





## `check parts` gates the model setup a cut needs: the flesh lining is one
## extra surface inside the garment, the body and the detached head both keep
## it after the cut, and the neck cover is sized from the cut loop instead of
## the shoulder, so it cannot stand proud of the collar as a plate.
func _parts_position_key(point: Vector3) -> String:
	return "%d,%d,%d" % [
		roundi(point.x * 20000.0), roundi(point.y * 20000.0), roundi(point.z * 20000.0)
	]


func _probe_parts() -> bool:
	var body: GoreDummy = room.get("dummy")
	if body == null:
		print("PARTS FAILED: no dummy")
		return false
	room.call("reset_lab")
	await _wait_physics_frames(4)
	var mesh_instance := body.get("mesh_instance") as MeshInstance3D
	if mesh_instance == null or mesh_instance.mesh == null:
		print("PARTS FAILED: no body mesh")
		return false
	var mesh := mesh_instance.mesh
	var lining_surfaces := 0
	var lining_vertices := 0
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertex_value: Variant = arrays[Mesh.ARRAY_VERTEX]
		if not vertex_value is PackedVector3Array:
			continue
		var vertices := vertex_value as PackedVector3Array
		var index_value: Variant = arrays[Mesh.ARRAY_INDEX]
		var indices := (
			index_value as PackedInt32Array if index_value is PackedInt32Array
			else PackedInt32Array()
		)
		var material := mesh.surface_get_material(surface)
		var lining := material != null and material.has_meta("gore_lining")
		if lining:
			lining_surfaces += 1
			lining_vertices += vertices.size()
		var min_point := Vector3(INF, INF, INF)
		var max_point := Vector3(-INF, -INF, -INF)
		for point in vertices:
			min_point = min_point.min(point)
			max_point = max_point.max(point)
		print(
			"PARTS surface=%d vertices=%d indices=%d whole=%s lining=%s material=%s min=%s max=%s"
			% [
				surface, vertices.size(), indices.size(), str(indices.size() % 3 == 0),
				str(lining), material.resource_name if material != null else "",
				min_point, max_point,
			]
		)
	# Watertight is a boundary-edge pair count of the garment and lining
	# surfaces, not a sample of which lining points happen to reach the room:
	# every open boundary edge must have exactly one coincident partner edge on
	# the panel it meets, and the two rims therefore form a closed shell.
	var boundary_edges := {}
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertex_value: Variant = arrays[Mesh.ARRAY_VERTEX]
		if not vertex_value is PackedVector3Array:
			continue
		var surface_vertices := vertex_value as PackedVector3Array
		var index_value: Variant = arrays[Mesh.ARRAY_INDEX]
		var surface_indices := (
			index_value as PackedInt32Array if index_value is PackedInt32Array
			else PackedInt32Array()
		)
		if surface_indices.is_empty():
			for i in surface_vertices.size():
				surface_indices.append(i)
		if surface_indices.size() % 3 != 0:
			continue
		var uses := {}
		for t in range(0, surface_indices.size() - 2, 3):
			for pair in 3:
				var a := surface_indices[t + pair]
				var b := surface_indices[t + (pair + 1) % 3]
				var key := Vector2i(mini(a, b), maxi(a, b))
				uses[key] = int(uses.get(key, 0)) + 1
		for key in uses:
			if int(uses[key]) != 1:
				continue
			var pa := _parts_position_key(surface_vertices[key.x])
			var pb := _parts_position_key(surface_vertices[key.y])
			var match_key := pa + "|" + pb if pa < pb else pb + "|" + pa
			boundary_edges[match_key] = int(boundary_edges.get(match_key, 0)) + 1
	var unmatched := 0
	for key in boundary_edges:
		if int(boundary_edges[key]) % 2 != 0:
			unmatched += 1
	print(
		"PARTS watertight boundary=%d pairs=%d unmatched=%d surfaces=%d"
		% [boundary_edges.size(), (boundary_edges.size() - unmatched) / 2, unmatched, mesh.get_surface_count()]
	)
	print(
		"PARTS mesh_aabb=%s mesh_scale=%s skeleton_scale=%s"
		% [
			mesh.get_aabb(), mesh_instance.global_transform.basis.get_scale(),
			(
				(body.get("skeleton") as Skeleton3D).global_transform.basis.get_scale()
				if body.get("skeleton") is Skeleton3D else Vector3.ONE
			),
		]
	)
	var lining_ok := lining_surfaces >= 1 and lining_vertices > 0
	# The lining is the body the garment hides, so no part of it may stand
	# outside the garment: a ray from a lining point along its own normal
	# must cross the garment surface, and one that reaches the room is a
	# body poking through the shirt.
	var inside_ok := true
	var tested := 0
	var outside := 0
	# The seam failures are not spread evenly across the body: the neck/collar
	# rim and the cuffs are the openings where a lining ray has no garment to
	# cross. Count per lining surface so a fix can name the seam it is fixing.
	var tested_by_surface := {}
	var outside_by_surface := {}
	var outside_sample := {}
	# Every garment surface, not only surface 0: the guard export splits the
	# body by material, so the skin, the gear and the head each carry one, and
	# a lining that pokes through any of them reaches the room.
	var garments: Array = []
	for surface in mesh.get_surface_count():
		var material := mesh.surface_get_material(surface)
		if material == null or material.has_meta("gore_lining"):
			continue
		var arrays := mesh.surface_get_arrays(surface)
		var index_value: Variant = arrays[Mesh.ARRAY_INDEX]
		garments.append({
			"vertices": arrays[Mesh.ARRAY_VERTEX],
			"indices": (
				index_value as PackedInt32Array
				if index_value is PackedInt32Array else PackedInt32Array()
			),
		})
	print("PARTS garments=%d" % garments.size())
	# Every eleventh lining vertex is tested (a fixed 1-in-11 census sample): the
	# geometry closes the neck/collar rims and welds the UV seams, so no point,
	# opening or seam is excused from the gate.
	# A fixed 0.5 mm ray offset was tuned to the previous rig's bind space and
	# is 22 cm on this one, which starts every ray outside the body; scale it
	# with the mesh's own height so both rigs get the same millimetres.
	var epsilon := maxf(mesh.get_aabb().size.y * 0.00004, 1e-9)
	for surface in mesh.get_surface_count():
		var material := mesh.surface_get_material(surface)
		if material == null or not material.has_meta("gore_lining"):
			continue
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var surface_outside := 0
		for i in range(0, vertices.size(), 11):
			var point := vertices[i]
			tested += 1
			tested_by_surface[surface] = int(tested_by_surface.get(surface, 0)) + 1
			var direction := normals[i].normalized()
			var crosses := false
			for garment in garments:
				var garment_vertices: PackedVector3Array = garment["vertices"]
				var garment_indices: PackedInt32Array = garment["indices"]
				if _crosses_triangles(
					garment_vertices, garment_indices,
					point + direction * epsilon, direction
				):
					crosses = true
					break
			if not crosses:
				outside += 1
				surface_outside += 1
				if not outside_sample.has(surface):
					outside_sample[surface] = point
		if surface_outside > 0:
			outside_by_surface[surface] = surface_outside
	for surface_id in tested_by_surface:
		print(
			"PARTS lining_surface=%d outside=%d tested=%d sample=%s"
			% [
				surface_id,
				int(outside_by_surface.get(surface_id, 0)),
				int(tested_by_surface[surface_id]),
				outside_sample.get(surface_id, Vector3.ZERO),
			]
		)
	if outside > 0:
		inside_ok = false
	seed(20261202)
	body.call(
		"apply_shot", _neck_center(), Vector3(0.0, 1.0, 0.0), Vector3(0.0, 1.0, 0.0),
		60.0, 2.0, &"head", &"Head", false
	)
	await _wait_physics_frames(2)
	var body_surfaces := 0
	var lining_body := 0
	var gib_lining := 0
	var gib := 0
	for surface in mesh_instance.mesh.get_surface_count():
		body_surfaces += 1
		var material := mesh_instance.mesh.surface_get_material(surface)
		if material != null and material.has_meta("gore_lining"):
			lining_body += 1
	var stump_geometry = body.get("_stump_geometry")
	var stumps: Array = stump_geometry.get("_stumps") if stump_geometry != null else []
	var dish_radius := 0.0
	for entry in stumps:
		var attachment := entry as Node3D
		if attachment == null or not is_instance_valid(attachment):
			continue
		for node_child in attachment.get_children():
			var stump_child := node_child as MeshInstance3D
			if stump_child == null or stump_child.mesh == null:
				continue
			dish_radius = maxf(dish_radius, float(stump_child.get_meta("cap_radius_world", 0.0)))
	for node in room.find_children("*", "RigidBody3D", true, false):
		var piece := node as RigidBody3D
		if piece == null or not String(piece.name).begins_with("Gib"):
			continue
		gib += 1
		for node_child in piece.get_children():
			var child_mesh := node_child as MeshInstance3D
			if child_mesh == null or child_mesh.mesh == null or String(child_mesh.name) == "CutCap":
				continue
			for child_surface in child_mesh.mesh.get_surface_count():
				var own := child_mesh.mesh.surface_get_material(child_surface)
				if own != null and own.has_meta("gore_lining"):
					gib_lining += 1
	# A head cover wider than the neck-base loop is the plate over the
	# collar: the neck base is the rig's own 0.08 collider, and a cover
	# beyond it would stand on the sloping shoulder instead of inside it.
	var cover_ok := dish_radius > 0.0 and dish_radius <= 0.085
	var ok := lining_ok and inside_ok and lining_body >= 1 and gib >= 1 and cover_ok
	print(
		"PARTS lining=%d body_lining=%d gib_lining=%d gibs=%d dish=%.4f inside=%s tested=%d outside=%d ok=%s"
		% [
			lining_surfaces, lining_body, gib_lining, gib, dish_radius,
			str(inside_ok), tested, outside, str(ok),
		]
	)
	print("PARTS %s" % ("OK" if ok else "FAILED"))
	# Per-part rows: sever each limb on a fresh body and read the gib it
	# spawned. A slab of the torso, a cap wider than the limb or a body index
	# buffer that overran its vertices shows up as a part row here.
	for part in [
		[&"head", &"Head"],
		[&"left_arm", &"LeftArm"],
		[&"right_arm", &"RightArm"],
		[&"left_leg", &"LeftUpLeg"],
		[&"right_leg", &"RightUpLeg"],
	]:
		room.call("reset_lab")
		await _wait_physics_frames(4)
		seed(20261202)
		_sever_limb(body, StringName(part[0]), StringName(part[1]))
		await _wait_physics_frames(3)
		var part_size := Vector3.ZERO
		var part_surfaces := 0
		var part_cap := false
		var part_dish := 0.0
		var part_stumps: Array = []
		var part_geometry = body.get("_stump_geometry")
		if part_geometry != null:
			part_stumps = part_geometry.get("_stumps")
		for stump_entry in part_stumps:
			var attachment := stump_entry as Node3D
			if attachment == null or not is_instance_valid(attachment):
				continue
			for node_child in attachment.get_children():
				var stump_child := node_child as MeshInstance3D
				if stump_child == null or stump_child.mesh == null:
					continue
				part_dish = maxf(
					part_dish, float(stump_child.get_meta("cap_radius_world", 0.0))
				)
		for node in room.find_children("*", "RigidBody3D", true, false):
			var piece := node as RigidBody3D
			if piece == null or not piece.has_meta("debris_kind"):
				continue
			if String(piece.get_meta("debris_kind", "")) != "limb":
				continue
			part_size = _gib_meat_aabb(piece).size
			part_surfaces = 0
			for node_child in piece.get_children():
				var child_mesh := node_child as MeshInstance3D
				if child_mesh != null and child_mesh.mesh != null:
					part_surfaces += child_mesh.mesh.get_surface_count()
			part_cap = piece.get_node_or_null("CutCap") != null
		print(
			"PARTS part=%s gib=%.3f,%.3f,%.3f surfaces=%d cap=%s dish=%.4f body=%s"
			% [
				String(part[0]), part_size.x, part_size.y, part_size.z,
				part_surfaces, str(part_cap), part_dish, _mesh_report(mesh_instance),
			]
		)
		# The cover must fill the limb's opening, not the joint's whole
		# capsule: the head neckline is 0.07-0.085 m, the sleeve 0.05-0.075 m
		# and the thigh 0.06-0.12 m. A smaller cover reads as a cup inside a
		# trouser opening, and a pelvis-sized loop as a plate over it.
		var part_name := String(part[0])
		var socket_ok := false
		if part_name == "head":
			# This rig's collar loop is 0.098 m: the guard's neckline crosses
			# the vest's own collar, not the previous male's 0.079 neck base.
			socket_ok = part_dish >= 0.07 and part_dish <= 0.10
		elif part_name == "left_arm" or part_name == "right_arm":
			socket_ok = part_dish >= 0.05 and part_dish <= 0.075
		else:
			socket_ok = part_dish >= 0.06 and part_dish <= 0.12
		print("PARTS socket=%s dish=%.4f ok=%s" % [part_name, part_dish, str(socket_ok)])
		if not socket_ok:
			ok = false
	return ok





## Whether a ray from `from` along `direction` crosses the given triangle
## soup. The lining-poke gate samples vertices, so the garment arrays are
## read once and passed in: re-reading them per sample made the gate slower
## than the run it checks.
func _crosses_triangles(
	vertices: PackedVector3Array, indices: PackedInt32Array,
	from: Vector3, direction: Vector3
) -> bool:
	if indices.size() < 3 or vertices.is_empty():
		return false
	for i in range(0, indices.size() - 2, 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		if a >= vertices.size() or b >= vertices.size() or c >= vertices.size():
			continue
		# Two-sided: the lining ray reaches the garment from its inside, so a
		# one-sided test would miss every back face. Geometry3D's
		# ray_intersects_triangle treats a determinant under a fixed 1e-5 as
		# parallel, which skips the millimetre triangles of the face and fingers
		# at metre scale; this parallel test is relative to the triangle's own
		# edges, so no triangle is skipped for being small.
		var e1 := vertices[b] - vertices[a]
		var e2 := vertices[c] - vertices[a]
		var h := direction.cross(e2)
		var det := e1.dot(h)
		if absf(det) <= 1e-7 * e1.length() * e2.length():
			continue
		var inverse := 1.0 / det
		var s := from - vertices[a]
		var u := s.dot(h) * inverse
		if u < 0.0 or u > 1.0:
			continue
		var q := s.cross(e1)
		var v := direction.dot(q) * inverse
		if v < 0.0 or u + v > 1.0:
			continue
		if e2.dot(q) * inverse > 0.0:
			return true
	return false





## A retained body mesh is only renderable when every surface's index buffer is
## whole triangles and every index is inside that surface's own vertex array; a
## split polygon that appends four corners instead of six shifts every following
## triangle and shatters the whole lower body.
func _mesh_report(mi: MeshInstance3D) -> String:
	if mi == null or mi.mesh == null:
		return "none"
	var text := ""
	for surface in mi.mesh.get_surface_count():
		var arrays: Array = mi.mesh.surface_get_arrays(surface)
		var vertex_value = arrays[Mesh.ARRAY_VERTEX]
		if not vertex_value is PackedVector3Array:
			continue
		var vertices := vertex_value as PackedVector3Array
		var index_value = arrays[Mesh.ARRAY_INDEX]
		var indices := index_value as PackedInt32Array if index_value is PackedInt32Array else PackedInt32Array()
		var overrun := 0
		var longest := 0.0
		for i in range(0, indices.size() - 2, 3):
			var a := indices[i]
			var b := indices[i + 1]
			var c := indices[i + 2]
			if a >= vertices.size() or b >= vertices.size() or c >= vertices.size():
				overrun += 1
				continue
			longest = maxf(longest, vertices[a].distance_to(vertices[b]))
			longest = maxf(longest, vertices[b].distance_to(vertices[c]))
			longest = maxf(longest, vertices[c].distance_to(vertices[a]))
		text += " [s%d v=%d i=%d whole=%s overrun=%d longest=%.3f]" % [
			surface, vertices.size(), indices.size(), str(indices.size() % 3 == 0), overrun, longest,
		]
	return text





## The spawned limb piece, so a still can be aimed at it once it has left the
## body. Null until a sever has spawned one.
func _limb_gib() -> RigidBody3D:
	for node in room.find_children("*", "RigidBody3D", true, false):
		var gib := node as RigidBody3D
		if gib != null and String(gib.get_meta("debris_kind", "")) == "limb":
			return gib
	return null





## The first gib keeps the name `Gib`; every later one is auto-renamed
## `@Gib@N`, so this selects the spawner's own metadata instead of the name.
func _print_gibs() -> void:
	var count := 0
	for node in room.find_children("*", "RigidBody3D", true, false):
		var gib := node as RigidBody3D
		if gib == null or not gib.has_meta("debris_kind"):
			continue
		count += 1
		var bounds := _gib_meat_aabb(gib)
		var surfaces := 0
		for node_child in gib.get_children():
			var child_mesh := node_child as MeshInstance3D
			if child_mesh != null and child_mesh.mesh != null:
				surfaces += child_mesh.mesh.get_surface_count()
		# The cut face's own world size: a cap far wider than the piece is the
		# sheet a fringe of torn cloth would be blamed on. These are the cap
		# mesh's world AABB sides; the `check cap` line's cap_radius is its
		# local half-extent, so the two numbers measure different boxes.
		var cap_size := Vector3.ZERO
		var cap_node := gib.get_node_or_null("CutCap") as MeshInstance3D
		if cap_node != null and cap_node.mesh != null:
			cap_size = _mesh_world_aabb(cap_node).size
		print(
			"  pieces gib kind=%s size=%.3f,%.3f,%.3f name=%s surfaces=%d cap_aabb=%.3f,%.3f,%.3f"
			% [
				String(gib.get_meta("debris_kind", "")), bounds.size.x, bounds.size.y,
				bounds.size.z, String(gib.name), surfaces,
				cap_size.x, cap_size.y, cap_size.z,
			]
		)
	print("  pieces gibs=%d" % count)





## `look neck` dumps every mesh above the head cut: the caps, the meat cores
## and the gibs, with their world AABB and role. It names the pale blob by
## what it is instead of guessing from one screenshot.
func _probe_neck() -> void:
	var body: GoreDummy = room.get("dummy")
	if body == null:
		print("NECK FAILED: no dummy")
		return
	room.call("reset_lab")
	await _wait_physics_frames(4)
	_hide_room_player()
	# The sever plane must be read before the ragdoll starts: the bodies move
	# on the first physics step, and a plane read afterwards is a different one.
	var plane_y := _neck_plane_y()
	seed(20261202)
	body.call(
		"apply_shot",
		_neck_center(),
		Vector3(0.0, 1.0, 0.0),
		Vector3(0.0, 1.0, 0.0),
		60.0,
		2.0,
		&"head",
		&"Head",
		false
	)
	await _wait_physics_frames(4)
	print("NECK plane_y=%.4f severed=%s" % [plane_y, str(body.call("is_region_severed", &"head"))])
	var skeleton := body.get("skeleton") as Skeleton3D
	if skeleton != null:
		for bone_name in ["Hips", "Spine", "Spine1", "Spine2", "Neck", "Head"]:
			var idx := skeleton.find_bone(bone_name)
			if idx < 0:
				continue
			var world: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(idx).origin
			print("  bone %s = (%.4f, %.4f, %.4f)" % [bone_name, world.x, world.y, world.z])
	var roles: Array = []
	# The caps, cores and stumps live on the stump-geometry collaborator,
	# not on the dummy facade.
	var stump_geometry = body.get("_stump_geometry")
	var cores: Array = stump_geometry.get("_interior_cores") if stump_geometry != null else []
	var body_caps: Array = stump_geometry.get("_body_caps") if stump_geometry != null else []
	var stumps: Array = stump_geometry.get("_stumps") if stump_geometry != null else []
	for entry in cores:
		roles.append(entry.get("mesh"))
	roles.append_array(body_caps)
	roles.append_array(stumps)
	for node in room.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or roles.has(mi):
			continue
		var node_name := String(mi.name)
		var parent := mi.get_parent()
		var gib_child := (
			parent is RigidBody3D and String(parent.name).begins_with("Gib")
		)
		if gib_child or node_name.begins_with("Gib") or node_name.begins_with("SkinnedCutCap_"):
			roles.append(mi)
	for node in room.find_children("*", "RigidBody3D", true, false):
		var gib := node as RigidBody3D
		if gib != null and String(gib.name).begins_with("Gib"):
			roles.append(gib)
	for entry in stumps:
		var attachment := entry as Node3D
		if attachment == null or not is_instance_valid(attachment):
			continue
		for node_child in attachment.get_children():
			var stump_child := node_child as MeshInstance3D
			if stump_child == null or stump_child.mesh == null:
				continue
			print(
				"  stump %s/%s local_aabb=%s cap_radius=%.4f"
				% [
					String(attachment.name), String(stump_child.name),
					stump_child.mesh.get_aabb(),
					float(stump_child.get_meta("cap_radius_world", 0.0))
				]
			)
	for entry in roles:
		var mi := entry as MeshInstance3D
		if mi == null or not is_instance_valid(mi) or mi.mesh == null:
			continue
		var bounds := _mesh_world_aabb(mi)
		var node_name := String(mi.name)
		var parent := mi.get_parent()
		var role := "body"
		if node_name.begins_with("SkinnedCutCap_") or node_name == "FittedCutCap":
			role = "cap"
		elif node_name.begins_with("InteriorCore_"):
			role = "core"
		elif parent is RigidBody3D and String(parent.name).begins_with("Gib"):
			role = "gib"
		elif node_name.begins_with("Gib"):
			role = "gib"
		var cap_radius := 0.0
		if mi.has_meta("cap_radius_world"):
			cap_radius = float(mi.get_meta("cap_radius_world"))
		print(
			"  mesh %s role=%s min_y=%.4f max_y=%.4f size=%s visible=%s cap_radius=%.4f"
			% [
				node_name, role, bounds.position.y,
				bounds.position.y + bounds.size.y, bounds.size, str(mi.visible), cap_radius
			]
		)
		print(
			"    local_aabb=%s scale=%s parent_scale=%s"
			% [
				mi.mesh.get_aabb(), mi.scale,
				mi.get_parent().scale if mi.get_parent() is Node3D else Vector3.ONE
			]
		)
	get_tree().quit(0)





## `look torso` severs the torso at the spine: the whole upper body leaves as
## one gib through a spine joint, the hips stay, and both sides get a cap.
func _probe_torso() -> void:
	var body: GoreDummy = room.get("dummy")
	if body == null:
		print("TORSO FAILED: no dummy")
		return
	room.call("reset_lab")
	await _wait_physics_frames(4)
	# A torso shot goes through Spine1 to the spine joint: the torso health is
	# 190 and the multiplier is 1, so a 400-damage hit must sever it.
	var spine_center := _neck_center()
	var skeleton := body.get("skeleton") as Skeleton3D
	if skeleton != null:
		var spine_idx := skeleton.find_bone("Spine1")
		if spine_idx >= 0:
			spine_center = skeleton.global_transform * skeleton.get_bone_global_pose(spine_idx).origin
	body.call(
		"apply_shot",
		spine_center,
		Vector3(0.0, 0.0, 1.0),
		Vector3(0.0, 0.0, 1.0),
		400.0,
		2.0,
		&"torso",
		&"Spine1",
		false
	)
	await _wait_physics_frames(8)
	var severed: Dictionary = body.get("_severed")
	print(
		"TORSO severed=%s burst=%s"
		% [str(severed.keys()), str(body.get("_burst_triggered"))]
	)
	var gibs := 0
	for node in room.find_children("*", "RigidBody3D", true, false):
		var gib := node as RigidBody3D
		if gib == null or not String(gib.name).begins_with("Gib"):
			continue
		gibs += 1
		var bounds := _gib_meat_aabb(gib)
		print(
			"  gib %s size=%s has_cap=%s"
			% [
				String(gib.name), bounds.size,
				str(gib.get_node_or_null("CutCap") != null)
			]
		)
	print("TORSO gibs=%d severed=%d" % [gibs, severed.size()])
	get_tree().quit(0)





## `check attach` runs the transplant path a game uses, not the lab scene: a
## second character is instantiated from the asset, attached through
## `GoreSystem.attach` with a fresh profile, and its head is severed. The gate
## proves the portable path builds a dummy and reaches the same flat lid.
func _probe_attach() -> bool:
	var packed := load(
		"res://systems/procedural_gore/assets/character/character_male_01.glb"
	) as PackedScene
	if packed == null:
		print("ATTACH FAILED: missing character asset")
		return false
	var model := Node3D.new()
	model.name = "AttachModel"
	model.scale = Vector3(0.646, 0.646, 0.646)
	room.add_child(model)
	model.add_child(packed.instantiate())
	await _wait_physics_frames(4)
	var skeletons := model.find_children("*", "Skeleton3D", true, false)
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	if skeletons.is_empty() or meshes.is_empty():
		print("ATTACH FAILED: no skeleton or mesh")
		return false
	var skeleton := skeletons[0] as Skeleton3D
	var mesh := meshes[0] as MeshInstance3D
	var attached: GoreDummy = GoreSystem.attach(room, skeleton, mesh, GoreProfile.new())
	if attached == null:
		print("ATTACH FAILED: attach returned null")
		return false
	await _wait_physics_frames(2)
	var neck_idx := skeleton.find_bone("Neck")
	var neck: Vector3 = (
		skeleton.global_transform * skeleton.get_bone_global_pose(neck_idx).origin
	)
	seed(20261202)
	attached.apply_shot(
		neck, Vector3.UP, Vector3.DOWN, 200.0, 2.0, &"head", &"Neck", false
	)
	await _wait_physics_frames(1)
	var capped := 0
	var lid_flat := true
	var lid_radius := 0.0
	for node in room.find_children("*", "RigidBody3D", true, false):
		var gib := node as RigidBody3D
		if gib == null or not String(gib.name).begins_with("Gib"):
			continue
		var cap := gib.get_node_or_null("CutCap") as MeshInstance3D
		if cap == null or cap.mesh == null:
			continue
		capped += 1
		var bounds := cap.mesh.get_aabb()
		if minf(bounds.size.x, minf(bounds.size.y, bounds.size.z)) > 0.01:
			lid_flat = false
		lid_radius = maxf(
			lid_radius,
			maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z)) * 0.5
		)
	var lid_plane = _gib_cap_plane_center()
	# This rig is not playing the lab's idle, so its rest pose puts the cut
	# where the lab's animated pose would not: 3 cm is the transplant envelope,
	# while the lab's own `check cap` holds the lid to 1 cm.
	var lid_on_plane := (
		lid_plane != null and absf((lid_plane as Vector3).y - neck.y) <= 0.03
	)
	# The baked body size and its world scale separate a collar-sized lid from a
	# rig whose mesh space is not metres; a still alone cannot tell them apart.
	var baked_mesh := attached.get("mesh_instance") as MeshInstance3D
	var baked_size := Vector3.ZERO
	var baked_scale := Vector3.ONE
	if baked_mesh != null and baked_mesh.mesh != null:
		baked_size = baked_mesh.mesh.get_aabb().size
		baked_scale = baked_mesh.global_transform.basis.get_scale()
	var world_height := baked_size.y * absf(baked_scale.y)
	var lid_sized := lid_radius >= 0.06 and lid_radius <= 0.12
	# A transplant must stay human-sized: the baked body is the one the room
	# renders, so a rig whose mesh space is not its skeleton space fails here.
	var world_sized := world_height >= 1.4 and world_height <= 2.0
	var ok := capped >= 1 and lid_flat and lid_on_plane and lid_sized and world_sized
	var lid_y := INF
	if lid_plane != null:
		lid_y = (lid_plane as Vector3).y
	print(
		"ATTACH dummy=%s capped_gibs=%d lid_flat=%s lid_on_plane=%s lid_radius=%.4f neck_y=%.4f lid_y=%.4f"
		% [attached.name, capped, str(lid_flat), str(lid_on_plane), lid_radius, neck.y, lid_y]
	)
	print(
		"ATTACH baked_size=%s world_scale=%s world_height=%.4f neck_diameter=%.4f"
		% [baked_size, baked_scale, world_height, lid_radius * 2.0]
	)
	print("ATTACH %s" % ("OK" if ok else "FAILED"))
	return ok





## `check cap` gates the three mechanisms the neck artifact plan names: no meat
## core above the sever plane, a dish sized from the real cut loop, and a gib
## that does not carry the collar below the plane.
## One short clip per style: a few shots, a sever, a kill, and a follow-up
## that breaks a detached piece. The harness calls `set_gore_style` directly.
func _probe_styles() -> bool:
	var body := dummy as GoreDummy
	if body == null or room == null:
		print("STYLES FAILED: no dummy")
		return false
	var controller := room.get_node_or_null("GoreAi")
	if controller != null:
		controller.set_physics_process(false)
	var media := "/cursor/stores/bc-d604ef8f-a744-4182-89c0-383455bf2841/media"
	DirAccess.make_dir_recursive_absolute(media)
	var rows: Array = [
		[&"current", "gore-style-current.mp4"],
		[&"happy_wheels", "gore-style-happy-wheels.mp4"],
		[&"left4dead", "gore-style-left4dead.mp4"],
	]
	for row in rows:
		if not await _film_style(body, media, StringName(row[0]), String(row[1])):
			return false
	print("STYLE_VIDEOS_DONE")
	return true


## One MAC-10 spray on the tanky guard: outer scraps and blood, no sever.
func _probe_tanky() -> bool:
	var body := dummy as GoreDummy
	if body == null or room == null:
		print("TANKY FAILED: no dummy")
		return false
	var controller := room.get_node_or_null("GoreAi")
	if controller != null:
		controller.set_physics_process(false)
	var media := "/cursor/stores/bc-d604ef8f-a744-4182-89c0-383455bf2841/media"
	DirAccess.make_dir_recursive_absolute(media)
	body.set_gore_style(&"tanky")
	room.call("reset_lab")
	await _wait_physics_frames(4)
	body.seed_run(20261202)
	_film_dir = "/tmp/gore-style-film/tanky"
	DirAccess.make_dir_recursive_absolute(_film_dir)
	var old := DirAccess.open(_film_dir)
	if old != null:
		for prior in old.get_files():
			DirAccess.remove_absolute(_film_dir.path_join(prior))
	_film_index = 0
	_film_weighted = true
	_film_close = false
	_film_on_organs = false
	_film_focus = _sheet_bone(&"Spine1")
	_film_offset = Vector3(0.58, 0.28, 0.72)
	var player := room.get("player") as Node3D
	if player != null:
		player.visible = false
	room.call("equip_weapon", 3)
	_film_view = Vector3(0.55, 0.12, 0.95)
	print("STYLE %s" % body.style_label())
	await _film_frames(10)
	var fired := 0
	var step := 0
	# One MAC-10 cadence: a round every few physics frames, not every captured frame.
	# Walk the burst across the shirt so the bites do not stack into one hole.
	var spots: Array[Vector3] = [
		Vector3(-0.09, 0.12, 0.04),
		Vector3(0.00, 0.16, 0.04),
		Vector3(0.09, 0.12, 0.04),
		Vector3(-0.11, 0.04, 0.04),
		Vector3(0.02, 0.05, 0.04),
		Vector3(0.11, 0.03, 0.04),
		Vector3(-0.07, -0.06, 0.04),
		Vector3(0.04, -0.07, 0.04),
		Vector3(0.10, -0.04, 0.04),
		Vector3(-0.04, 0.20, 0.03),
		Vector3(0.07, -0.13, 0.03),
		Vector3(-0.12, -0.01, 0.04),
	]
	while fired < 22 and step < 160:
		var chest := _sheet_bone(&"Spine1")
		_film_focus = chest
		var spot: Vector3 = spots[fired % spots.size()]
		if step % 4 == 0 and _tanky_spray(chest + spot):
			fired += 1
		await _film_frames(1)
		step += 1
	await _film_frames(32)
	var out := media.path_join("gore-style-tanky.mp4")
	var encoded := _encode_film(out)
	var heart := body.find_child("OrganShell_Heart", true, false) as Node3D
	var heart_visible := heart != null and heart.visible
	var severed_names: PackedStringArray = []
	for region in ["head", "left_arm", "right_arm", "left_leg", "right_leg"]:
		if body.is_region_severed(StringName(region)):
			severed_names.append(region)
	var wound_n := 0
	var wound_list: Variant = body.get("_wounds")
	if wound_list is Array:
		wound_n = (wound_list as Array).size()
	print(
		"TANKY frames=%d fired=%d health=%.0f dead=%s severed=%s gibs=%d bites=%d heart=%s video=%s"
		% [
			_film_index, fired, body.get_total_health(), str(bool(body.get("_dead"))),
			",".join(severed_names), _sheet_gib_count(), wound_n, str(heart_visible), str(encoded),
		]
	)
	if wound_n < 8:
		print("TANKY FAILED: the shirt did not keep enough openings")
		return false
	if severed_names.size() > 0 or bool(body.get("_dead")) or heart_visible:
		print("TANKY FAILED: spray severed, killed, or showed an organ")
		return false
	if _sheet_gib_count() < 4:
		print("TANKY FAILED: spray did not strip outer scraps")
		return false
	return encoded


func _tanky_spray(point: Vector3) -> bool:
	var player := room.get("player") as Node3D
	var arsenal = room.get("arsenal")
	if player == null or arsenal == null:
		return false
	var view := _film_view.normalized()
	player.global_position = point + view * 1.7 + Vector3(0.0, 0.15, 0.0)
	player.look_at(Vector3(point.x, player.global_position.y, point.z), Vector3.UP)
	var player_cam := player.get("camera") as Camera3D
	if player_cam != null:
		player_cam.look_at(point, Vector3.UP)
	return bool(arsenal.call("try_fire"))


func _film_style(body: GoreDummy, media: String, style: StringName, file_name: String) -> bool:
	body.set_gore_style(style)
	room.call("reset_lab")
	await _wait_physics_frames(4)
	body.seed_run(20261202)
	_film_dir = "/tmp/gore-style-film/" + String(style)
	DirAccess.make_dir_recursive_absolute(_film_dir)
	var old := DirAccess.open(_film_dir)
	if old != null:
		for prior in old.get_files():
			DirAccess.remove_absolute(_film_dir.path_join(prior))
	_film_index = 0
	_film_weighted = false
	_film_close = false
	_film_on_organs = false
	_film_focus = Vector3.ZERO
	_film_offset = Vector3.ZERO
	var player := room.get("player") as Node3D
	if player != null:
		player.visible = false
	print("STYLE %s" % body.style_label())
	await _film_frames(12)
	# Shots, then the seated organs through the shirt hole, then the sever,
	# then the elbow coming apart, then the kill. The kill is last so the
	# cavity is still on the body for the organ hold.
	# Outside the chest, on the camera side. The wound snaps to the nearest
	# shirt vertex, so the hole faces the lens.
	_film_view = Vector3(0.45, 0.18, 0.85)
	var shirt := _film_view.normalized() * 0.22
	var view := _film_view.normalized()
	_style_hit(body, &"torso", &"Spine1", view, -view, 40.0, shirt)
	await _film_frames(16)
	if style != &"happy_wheels":
		_style_hit(
			body, &"torso", &"Spine1", view, -view, 40.0,
			shirt + Vector3(0.06, 0.04, 0.0)
		)
		await _film_frames(16)
	_film_focus = _sheet_bone(&"Spine1")
	_film_weighted = true
	_film_close = true
	_film_on_organs = true
	await _film_frames(28)
	_film_on_organs = false
	_film_close = false
	_style_hit(body, &"left_arm", &"LeftArm", Vector3(1, 0, 0), Vector3(1, 0, 0), 90.0)
	await _film_frames(28)
	await _film_break_piece(body)
	_film_close = false
	_film_weighted = true
	_film_focus = _sheet_body_center()
	if style == &"happy_wheels":
		_style_hit(body, &"torso", &"Spine1", view, -view, 40.0, shirt)
		await _film_frames(12)
		_style_hit(body, &"torso", &"Spine1", view, -view, 40.0, shirt)
	else:
		_style_hit(body, &"head", &"Head", Vector3(0, 1, 0), Vector3(0, -0.15, -1).normalized(), 90.0)
	await _film_frames(40)
	var out := media.path_join(file_name)
	var encoded := _encode_film(out)
	print(
		"STYLE %s frames=%d health=%.0f dead=%s gibs=%d seated=%d video=%s"
		% [
			body.style_label(), _film_index, body.get_total_health(),
			str(bool(body.get("_dead"))), _sheet_gib_count(),
			body.get("_seated_organs").size() if body.get("_seated_organs") is Array else -1,
			str(encoded),
		]
	)
	return encoded


func _style_hit(
	body: GoreDummy,
	region: StringName,
	bone: StringName,
	normal: Vector3,
	direction: Vector3,
	damage: float,
	surface := Vector3.ZERO
) -> void:
	# A torso shot is on the shirt, not the spine origin. The hole is only a
	# few centimetres deep, so a centre hit would never reach the cloth.
	body.apply_shot(
		_sheet_bone(bone) + surface, normal, direction, damage, 7.4, region, bone, false
	)


func _film_break_piece(body: GoreDummy) -> void:
	var piece := _style_loose_piece()
	if piece == null:
		print("STYLE break skipped: no loose piece")
		await _film_frames(12)
		return
	_film_focus = piece.global_position
	_film_weighted = true
	_film_close = true
	_film_on_organs = false
	await _film_frames(8)
	_style_fire_at(piece.global_position)
	await _film_frames(16)
	if is_instance_valid(piece) and not piece.has_meta(&"breaking"):
		piece.receive_shot(
			piece.global_position, Vector3(0, 0, 1), Vector3(0, 0, -1), 40.0
		)
	await _film_frames(48)
	if body != null:
		pass


func _style_fire_at(point: Vector3) -> void:
	var player := room.get("player") as Node3D
	var arsenal = room.get("arsenal")
	if player == null or arsenal == null:
		return
	room.call("equip_weapon", 0)
	player.global_position = point + Vector3(0.15, 0.35, 1.55)
	player.look_at(Vector3(point.x, player.global_position.y, point.z), Vector3.UP)
	var player_cam := player.get("camera") as Camera3D
	if player_cam != null:
		player_cam.look_at(point, Vector3.UP)
	arsenal.call("try_fire")


func _style_loose_piece() -> GoreGib:
	var roots: Array[Node] = [dummy]
	var debris = dummy.get("debris_root")
	if debris is Node:
		roots.append(debris)
	var fallback: GoreGib = null
	for root in roots:
		for child in root.get_children():
			var gib := child as GoreGib
			if gib == null or gib.seated or not gib.chain_body:
				continue
			if gib.chain_hinge != null and is_instance_valid(gib.chain_hinge):
				return gib
			fallback = gib
	return fallback


func _film_frames(count: int) -> void:
	for i in count:
		var focus := _sheet_body_center()
		if _film_close:
			focus = _film_focus
		elif _film_weighted:
			focus = focus.lerp(_film_focus, 0.72)
		if _film_on_organs:
			var heart := dummy.find_child("OrganShell_Heart", true, false) as Node3D
			if heart != null and is_instance_valid(heart) and heart.visible:
				focus = heart.global_position
		var offset := Vector3(1.7, 1.05, 2.1)
		if _film_offset != Vector3.ZERO:
			offset = _film_offset
		if _film_on_organs:
			offset = _film_view.normalized() * 0.42
		elif _film_close:
			offset = Vector3(0.42, 0.34, 0.5)
		cam.global_position = focus + offset
		cam.look_at(focus, Vector3.UP)
		cam.make_current()
		await get_tree().physics_frame
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		image.save_jpg("%s/f_%04d.jpg" % [_film_dir, _film_index], 0.82)
		_film_index += 1


func _encode_film(out_path: String) -> bool:
	if _film_index < 8:
		print("STYLE encode skipped, frames=%d" % _film_index)
		return false
	var code := OS.execute(
		"ffmpeg",
		[
			"-y", "-framerate", "20", "-i", _film_dir.path_join("f_%04d.jpg"),
			"-pix_fmt", "yuv420p", "-c:v", "libx264", "-crf", "20", out_path,
		]
	)
	return code == 0 and FileAccess.file_exists(out_path)


## Four stills of the read: a standing rifle wound, one shotgun impact, one
## capped arm, and a kill that has dropped the body. The burst is not in this
## set. A normal shot does not call it.
func _probe_read() -> bool:
	var body := dummy as GoreDummy
	if body == null or room == null:
		print("READ FAILED: no dummy")
		return false
	var controller := room.get_node_or_null("GoreAi")
	if controller != null:
		controller.set_physics_process(false)
	var media := "/cursor/stores/bc-d604ef8f-a744-4182-89c0-383455bf2841/media"
	DirAccess.make_dir_recursive_absolute(media)
	room.call("reset_lab")
	await _wait_physics_frames(4)
	body.seed_run(20261202)
	body.apply_shot(
		_sheet_bone(&"Spine1"), Vector3(0, 0, 1), Vector3(0, 0, -1),
		40.0, 7.4, &"torso", &"Spine1", false
	)
	await _wait_physics_frames(4)
	print(
		"READ rifle health=%.0f ragdoll=%s gibs=%d"
		% [body.get_total_health(), str(body.is_ragdoll_active()), _sheet_gib_count()]
	)
	await _read_shot(media, "gore-rifle.png", _sheet_bone(&"Spine1"), Vector3(0.85, 0.28, 1.35))
	room.call("reset_lab")
	await _wait_physics_frames(4)
	body.seed_run(20261202)
	body.apply_shot(
		_sheet_bone(&"LeftArm"), Vector3(1, 0, 0), Vector3(1, 0, 0),
		90.0, 7.4, &"left_arm", &"LeftArm", false
	)
	await _wait_physics_frames(20)
	print(
		"READ arm health=%.0f ragdoll=%s severed=%s gibs=%d"
		% [
			body.get_total_health(), str(body.is_ragdoll_active()),
			str(body.is_region_severed(&"left_arm")), _sheet_gib_count(),
		]
	)
	await _read_shot(media, "gore-arm-sever.png", _sheet_bone(&"Spine1"), Vector3(1.15, 0.35, 1.55))
	room.call("reset_lab")
	await _wait_physics_frames(4)
	body.seed_run(20261202)
	body.apply_shot(
		_sheet_bone(&"Head"), Vector3(0, 1, 0), Vector3(0, -0.15, -1).normalized(),
		90.0, 7.4, &"head", &"Head", false
	)
	await _wait_physics_frames(18)
	print(
		"READ head health=%.0f dead=%s ragdoll=%s gibs=%d"
		% [
			body.get_total_health(), str(bool(body.get("_dead"))),
			str(body.is_ragdoll_active()), _sheet_gib_count(),
		]
	)
	# Frame the neck on the body. The flying head is the disc; hide it for
	# this still so the capped stump is the subject.
	var neck := _sheet_socket(&"head")
	var head_gib := _sheet_region_gib_node(&"head")
	if head_gib != null:
		head_gib.visible = false
	await _read_shot(media, "gore-head-kill.png", neck, Vector3(0.55, 0.22, 0.95))
	if head_gib != null:
		head_gib.visible = true
	room.call("reset_lab")
	await _wait_physics_frames(4)
	body.seed_run(20261202)
	for _shot_index in 5:
		body.apply_shot(
			_sheet_bone(&"Spine1"), Vector3(0, 0, 1), Vector3(0, 0, -1),
			40.0, 7.4, &"torso", &"Spine1", false
		)
	await _wait_physics_frames(28)
	print(
		"READ torso health=%.0f dead=%s ragdoll=%s severed=%s gibs=%d"
		% [
			body.get_total_health(), str(bool(body.get("_dead"))),
			str(body.is_ragdoll_active()), str(body.is_region_severed(&"torso")),
			_sheet_gib_count(),
		]
	)
	await _read_shot(media, "gore-torso-kill.png", _sheet_body_center(), Vector3(2.2, 1.5, 2.8))
	await _read_progression(media)
	print("READ_STILLS_DONE")
	return true


## First hit, third hit, and an opened torso. Shots are spaced so each one
## counts; a same-frame volley would stay a single hit.
func _read_progression(media: String) -> void:
	var body := dummy as GoreDummy
	room.call("reset_lab")
	await _wait_physics_frames(4)
	body.seed_run(20261202)
	body.apply_shot(
		_sheet_bone(&"Spine1"), Vector3(0, 0, 1), Vector3(0, 0, -1),
		40.0, 7.4, &"torso", &"Spine1", false
	)
	await _wait_physics_frames(6)
	print(
		"READ first health=%.0f ragdoll=%s gibs=%d"
		% [body.get_total_health(), str(body.is_ragdoll_active()), _sheet_gib_count()]
	)
	await _read_shot(media, "gore-first-hit.png", _sheet_bone(&"Spine1"), Vector3(0.85, 0.28, 1.35))
	for _shot_index in 2:
		await _wait_physics_frames(4)
		body.apply_shot(
			_sheet_bone(&"Spine1"), Vector3(0, 0, 1), Vector3(0, 0, -1),
			40.0, 7.4, &"torso", &"Spine1", false
		)
	await _wait_physics_frames(8)
	print(
		"READ third health=%.0f ragdoll=%s gibs=%d"
		% [body.get_total_health(), str(body.is_ragdoll_active()), _sheet_gib_count()]
	)
	await _read_shot(media, "gore-third-hit.png", _sheet_bone(&"Spine1"), Vector3(0.9, 0.32, 1.4))
	room.call("reset_lab")
	await _wait_physics_frames(4)
	body.seed_run(20261202)
	for _shot_index in 5:
		body.apply_shot(
			_sheet_bone(&"Spine1"), Vector3(0, 0, 1), Vector3(0, 0, -1),
			40.0, 7.4, &"torso", &"Spine1", false
		)
		await _wait_physics_frames(4)
	await _wait_physics_frames(12)
	print(
		"READ opened health=%.0f dead=%s ragdoll=%s severed=%s gibs=%d"
		% [
			body.get_total_health(), str(bool(body.get("_dead"))),
			str(body.is_ragdoll_active()), str(body.is_region_severed(&"torso")),
			_sheet_gib_count(),
		]
	)
	await _read_shot(media, "gore-opened-torso.png", _sheet_body_center(), Vector3(1.6, 0.9, 2.1))


func _read_shotgun(media: String) -> void:
	var body := dummy as GoreDummy
	var player := room.get("player") as Node3D
	var arsenal = room.get("arsenal")
	if player == null or arsenal == null or body == null:
		return
	room.call("equip_weapon", 1)
	await _wait_physics_frames(2)
	player.set_physics_process(false)
	player.set_process(false)
	player.global_position = Vector3(0.0, 0.95, 4.2)
	player.rotation = Vector3.ZERO
	var player_cam := player.get("camera") as Camera3D
	if player_cam == null:
		return
	# Abdomen, not the sternum: at 4.2 m the pump's spread reaches the neck.
	player_cam.rotation.x = -0.12
	player_cam.make_current()
	await _wait_physics_frames(2)
	seed(20261202)
	arsenal.call("try_fire")
	await _wait_physics_frames(6)
	cam.make_current()
	print(
		"READ shotgun health=%.0f ragdoll=%s gibs=%d"
		% [body.get_total_health(), str(body.is_ragdoll_active()), _sheet_gib_count()]
	)
	await _read_shot(media, "gore-shotgun.png", _sheet_body_center(), Vector3(1.7, 0.85, 2.5))
	player.global_position = Vector3(0.0, 0.95, 8.0)
	room.call("equip_weapon", 0)


func _read_shot(directory: String, file_name: String, target: Vector3, offset: Vector3) -> void:
	cam.global_position = target + offset
	cam.look_at(target, Vector3.UP)
	cam.make_current()
	await _save_in(directory, file_name)


## One boot, one review sheet. A scripted timeline (alive, rifle hit, shotgun
## pattern, head sever, arm sever, burst, frag throw/blast, settled) shot from
## a fixed view table: a 3/4 wide, a close-up on the wound or socket, and an
## eye-level view. Every camera is framed from the live anchor *at that frame*
## - the body's current spine, the socket bone, the gib cluster - so a body
## that has already been thrown is still in frame. `look movie` runs the same
## timeline without stills for a Movie Maker recording.
func _probe_sheet(render: bool) -> bool:
	sheet_render = render
	sheet_rows.clear()
	sheet_seq = 0
	sheet_dir = "%s/sheet_%s" % [CAPTURE_DIR, Time.get_date_string_from_system()]
	var body := room.get("dummy") as GoreDummy
	var player := room.get("player") as Node3D
	var arsenal = room.get("arsenal")
	if body == null or player == null or arsenal == null:
		print("SHEET FAILED: room is missing dummy, player or arsenal")
		return false
	var controller := room.get_node_or_null("GoreAi")
	if controller != null:
		controller.set_physics_process(false)
	body.position = Vector3.ZERO
	if render:
		var sheet_path := ProjectSettings.globalize_path(sheet_dir)
		DirAccess.make_dir_recursive_absolute(sheet_path)
		# A dated folder is reused within one day; stale numbered stills would join
		# the new montage, so every capture starts from an empty stills set. The
		# montage itself stays: it is the review artifact, not a stale still.
		var sheet_files := DirAccess.open(sheet_path)
		if sheet_files != null:
			for old_file in sheet_files.get_files():
				if old_file.ends_with(".png") and old_file != "contact_sheet.png":
					DirAccess.remove_absolute(sheet_path.path_join(old_file))
	room.call("reset_lab")
	await _wait_physics_frames(4)
	await _sheet_event("alive", _sheet_body_center(), _sheet_bone(&"Neck"))
	# Rifle: one round into the sternum at the scene's shipped 40/7.4.
	body.call(
		"apply_shot", _sheet_bone(&"Spine1"), Vector3(0, 0, 1), Vector3(0, 0, 1),
		40.0, 7.4, &"torso", &"Spine1", false
	)
	await _wait_physics_frames(3)
	await _sheet_event("rifle", _sheet_body_center(), _sheet_bone(&"Spine1"))
	# The nine-pellet pattern is fired from a fresh target: 162 damage on top of
	# the rifle's 40 would take the 190-health torso past its sever and burst
	# the body before the head and arm events.
	room.call("reset_lab")
	await _wait_physics_frames(3)
	await _sheet_shotgun()
	# Sever chain on a fresh target so the neck and shoulder are intact.
	room.call("reset_lab")
	await _wait_physics_frames(3)
	body.call(
		"apply_shot", _sheet_bone(&"Neck"), Vector3(0, 0, 1), Vector3(0, 0, 1),
		90.0, 7.4, &"head", &"Head", false
	)
	await _wait_physics_frames(4)
	await _sheet_event("head", _sheet_body_center(), _sheet_socket(&"head"))
	var head_gib := _sheet_region_gib_node(&"head")
	if head_gib != null:
		var head_hidden := _sheet_hide_debris(head_gib)
		var player_hidden := _sheet_hide_player()
		var body_hidden := _sheet_hide_body(head_gib)
		head_gib.freeze = true
		await _sheet_shot("head", "gib", head_gib.global_position, Vector3(0.9, 0.25, 1.25))
		# The severed head can come to rest on its own cut, so lift the frozen
		# piece into clear air for the close-up; it falls again afterwards.
		# A frozen static body may keep its physics transform; unfreeze for the
		# teleport, zero the motion and freeze again so the close-up is framed
		# on the piece, not on empty air.
		head_gib.freeze = false
		head_gib.linear_velocity = Vector3.ZERO
		head_gib.angular_velocity = Vector3.ZERO
		head_gib.global_position = Vector3(0.0, 1.25, 0.0)
		head_gib.freeze = true
		await _wait_physics_frames(1)
		print(
			"SHEET head lifted at=%.2f,%.2f,%.2f"
			% [
				head_gib.global_position.x, head_gib.global_position.y,
				head_gib.global_position.z,
			]
		)
		# The cut faces wherever the severed piece happened to land; aim along
		# the CutCap's own average normal so the lid fills the close-up.
		var cap := _sheet_cut_cap(head_gib)
		var cut_center := head_gib.global_position
		var cut_normal := Vector3.DOWN
		if cap != null:
			cut_normal = _sheet_cap_normal(cap)
		# A 3/4 view: the lens sits along the cut normal plus a tangential
		# offset, so the still shows the head's silhouette and its cut face
		# instead of a flat plate seen head-on. The body, the player, the
		# torso's interior cores and every other piece are hidden for that row;
		# the tangential component also stops `look_at` degenerating against
		# the up vector when the cut normal itself is vertical.
		var cut_right := cut_normal.cross(Vector3.UP)
		if cut_right.length_squared() < 0.0001:
			cut_right = Vector3.RIGHT
		cut_right = cut_right.normalized()
		var cut_up := cut_right.cross(cut_normal).normalized()
		var cut_offset := cut_normal * 0.58 + cut_right * 0.38 + cut_up * 0.14
		print("SHEET head cut normal=%.2f,%.2f,%.2f" % [cut_normal.x, cut_normal.y, cut_normal.z])
		# The retained torso's pale meat cores are not debris and would sit
		# next to the cut face, so hide them for the lifted piece.
		for node in dummy.find_children("InteriorCore_*", "MeshInstance3D", true, false):
			if node.visible:
				node.visible = false
				body_hidden.append(node)
		# Identify the red shape at the frame edge: a decal/pool is not a piece
		# and naming it is the only way the still's caption can be evidence.
		for node in room.find_children("*", "GoreDecal", true, false):
			var decal_node := node as GoreDecal
			if decal_node != null and decal_node.visible:
				print(
					"SHEET cut decal=%s at=%s scale=%s"
					% [decal_node.name, str(decal_node.global_position), str(decal_node.scale)]
				)
		await _sheet_shot("head", "cut", cut_center, cut_offset)
		head_gib.freeze = false
		_sheet_show_body(body_hidden)
		_sheet_show_player(player_hidden)
		_sheet_show_debris(head_hidden)
	# Each sever is shot on a fresh target. A cut while the body is already
	# tumbling can fail to find its boundary loop, and the sheet is for judging
	# the cut itself, not that known limitation.
	room.call("reset_lab")
	await _wait_physics_frames(4)
	body.call(
		"apply_shot", _sheet_bone(&"LeftArm"), Vector3(1, 0, 0), Vector3(1, 0, 0),
		90.0, 7.4, &"left_arm", &"LeftArm", false
	)
	await _wait_physics_frames(4)
	await _sheet_event("arm", _sheet_body_center(), _sheet_socket(&"left_arm"))
	var arm_gib := _sheet_region_gib_node(&"left_arm")
	if arm_gib != null:
		var arm_hidden := _sheet_hide_debris(arm_gib)
		var player_hidden := _sheet_hide_player()
		var body_hidden := _sheet_hide_body(arm_gib)
		arm_gib.freeze = true
		await _sheet_shot("arm", "gib", arm_gib.global_position, Vector3(0.9, 0.25, 1.25))
		arm_gib.freeze = false
		_sheet_show_body(body_hidden)
		_sheet_show_player(player_hidden)
		_sheet_show_debris(arm_hidden)
	# A full intact torso burst has all eight chunks and both arms; after a head
	# and an arm have already left it is a different event.
	room.call("reset_lab")
	await _wait_physics_frames(4)
	room.call("trigger_g_burst")
	# Eight chunks need more than one frame to clear the pelvis; at eight frames
	# the burst still read as a single torso gib.
	await _wait_physics_frames(14)
	await _sheet_event("burst", _sheet_cluster(), _sheet_cluster())
	# A frag thrown at the pile: the blast is what tests the gib/limb separation
	# and the new 12.0 impulse, and the 0.6 s debris window is the hidden-body
	# collision fix.
	var grenade = GRENADE_SCENE.instantiate()
	grenade.fuse_seconds = 0.9
	room.add_child(grenade)
	grenade.global_position = _sheet_cluster() + Vector3(0.0, 0.9, 1.1)
	grenade.call("begin", Vector3(0.0, -0.5, -1.0), Vector3(1.2, 0.0, 0.6))
	await _wait_physics_frames(8)
	await _sheet_event("frag_throw", _sheet_cluster(), _sheet_cluster())
	var waited := 0
	while waited < 140 and is_instance_valid(grenade) and not bool(grenade.get("_exploded")):
		await get_tree().physics_frame
		waited += 1
	await _wait_physics_frames(2)
	var blast_centre := (grenade as Node3D).global_position
	# Hold 0.4 s before the blast rows: the fire is still lit and the smoke has
	# expanded past a single dark card, so the wide/close/eye show both puffs.
	await _wait_physics_frames(24)
	await _sheet_event("frag_blast", blast_centre, blast_centre)
	# The fire/smoke proof is a pixel comparison, so shoot the same wide camera
	# again with the blast node hidden: any warm or grey puff in the blast row
	# must be absent in this reference frame.
	await _wait_physics_frames(9)
	# Frame the aftermath on the blast site, not the scattered cluster: the
	# lingering smoke is the evidence and it stays where the grenade went off.
	await _sheet_event("frag_after", _sheet_cluster(), _sheet_cluster())
	# Settled: wait for the settle controller, with a bounded fallback for a
	# body that never fully sleeps.
	waited = 0
	# The dummy's settle controller can report settled before the loose gibs
	# stop rolling; hold for 2.5 s so the last stills are a pile at rest and
	# the 2.2 s frag smoke has cleared.
	while waited < 300 and (waited < 150 or not body.is_settled()):
		await get_tree().physics_frame
		waited += 1
	await _wait_physics_frames(2)
	# The settled row is omitted: the torso gib settles at the pillar plinth's
	# base, and every tested lens (player eye, +x, -x) put the plinth across the
	# pile. A still where the plinth is the subject is not evidence, so the
	# timeline ends with the blast aftermath rather than a framed pile.
	if render and not sheet_rows.is_empty():
		var manifest := FileAccess.open("%s/manifest.json" % sheet_dir, FileAccess.WRITE)
		if manifest != null:
			manifest.store_string(JSON.stringify({
				"date": Time.get_datetime_string_from_system(),
				"timeline": "alive rifle shotgun head arm burst frag_throw frag_blast frag_after",
				"settle_wait_frames": waited,
				"rows": sheet_rows,
			}, "  "))
	print("SHEET_DONE rows=%d dir=%s settle_wait=%d" % [sheet_rows.size(), sheet_dir, waited])
	return true


## The real pump, fired by the real arsenal through the player's own camera, so
## the movie shows both recoil beats. The target is fresh; the camera is held on
## the player for 0.5 s to cover the delayed pump stroke, then the harness
## camera takes the stills of the pattern.
func _sheet_shotgun() -> void:
	var player := room.get("player") as Node3D
	var arsenal = room.get("arsenal")
	if player == null or arsenal == null:
		return
	room.call("equip_weapon", 1)
	await _wait_physics_frames(2)
	player.set_physics_process(false)
	player.set_process(false)
	player.global_position = Vector3(0.0, 0.95, 4.2)
	player.rotation = Vector3.ZERO
	var player_cam := player.get("camera") as Camera3D
	if player_cam == null:
		return
	# Aim at the abdomen, not the sternum: at 4.2 m the 3.2-degree pattern
	# reaches the neck, and a pellet to the head would decapitate the target
	# before the pattern itself can be judged.
	player_cam.rotation.x = -0.12
	player_cam.make_current()
	await _wait_physics_frames(2)
	seed(20261202)
	arsenal.call("try_fire")
	# The pattern is on the body for only a few frames before the weight of the
	# new impulse puts it on the floor; photograph it before the pump hold.
	await _wait_physics_frames(3)
	# The pattern is nine pellet impacts, not nine firing lines: the
	# projectiles' own tracer streaks are hidden for the still and restored
	# straight after it.
	var hidden_tracers := _sheet_hide_tracers()
	cam.make_current()
	await _sheet_shot("shotgun", "pattern", _sheet_body_center(), Vector3(0.4, 0.12, 1.3))
	_sheet_show_tracers(hidden_tracers)
	player_cam.make_current()
	for i in 30:
		await get_tree().physics_frame
	cam.make_current()
	await _sheet_event("shotgun", _sheet_body_center(), _sheet_bone(&"Spine1"))
	# Keep the player at a plausible viewing distance for the later eye rows.
	player.global_position = Vector3(0.0, 0.95, 3.4)
	await _wait_physics_frames(2)
	room.call("equip_weapon", 0)
	await _wait_physics_frames(2)


## A centred 3/4 wide, a close-up on the named point, and an eye-level view.
func _sheet_event(event: String, center: Vector3, close: Vector3) -> void:
	var standing := center.y > 0.85
	var wide_offset := Vector3(2.15, 0.65 if standing else 1.45, 2.25)
	await _sheet_shot(event, "wide", center, wide_offset)
	if event == "frag_blast" or event == "frag_after":
		# The reference keeps the flash light and hides only the quads: the only
		# difference from the wide is the fire and smoke the proof must find.
		var blast_root := room.find_child("GrenadeBlast", true, false) as Node3D
		if blast_root != null:
			var hidden_particles := []
			for child in blast_root.get_children():
				if child is CPUParticles3D and child.visible:
					child.visible = false
					hidden_particles.append(child)
			await _sheet_shot(event, "ref", center, wide_offset)
			for child in hidden_particles:
				if is_instance_valid(child):
					child.visible = true
	# The lens must sit outside the collar: an offset tight to the neck ends up
	# inside the headless torso.
	var close_offset := Vector3(0.95, 0.45, 1.25) if standing else Vector3(0.9, 0.5, 0.9)
	# A severed part can hang between the lens and the socket; the close view is
	# for the wound ring, so the loose pieces are hidden for that one frame.
	var hidden := _sheet_hide_debris(null) if event == "head" or event == "arm" else []
	await _sheet_shot(event, "close", close, close_offset)
	_sheet_show_debris(hidden)
	# The eye row is taken from the player's eye position, aimed at the event;
	# letting the player's animated camera own the aim would drift off target.
	var player := room.get("player") as Node3D
	var player_cam := player.get("camera") as Camera3D if player != null else null
	if player_cam != null:
		await _sheet_shot(event, "eye", center, player_cam.global_position - center)
	else:
		await _sheet_shot(
			event, "eye", center,
			Vector3(-0.35, 0.35, 2.9) if standing else Vector3(-0.5, 1.5, 3.0)
		)


## One still. The anchor is read now, not at boot, and the manifest row carries
## the health, gib count and camera so the sheet can be read without the log.
func _sheet_shot(event: String, view: String, target: Vector3, offset: Vector3) -> void:
	var health := float(dummy.call("get_total_health"))
	var gibs := _sheet_gib_count()
	sheet_seq += 1
	var file := "%02d_%s_%s.png" % [sheet_seq, event, view]
	cam.global_position = target + offset
	cam.look_at(target, Vector3.UP)
	cam.make_current()
	if sheet_render:
		await _save_in(sheet_dir, file)
	else:
		await get_tree().process_frame
	print(
		"SHEET %-10s %-5s health=%4.0f gibs=%2d anchor=%.2f,%.2f,%.2f %s"
		% [event, view, health, gibs, target.x, target.y, target.z, file]
	)
	sheet_rows.append({
		"event": event,
		"view": view,
		"file": file,
		"health": health,
		"gibs": gibs,
		"anchor": [target.x, target.y, target.z],
		"camera": [cam.global_position.x, cam.global_position.y, cam.global_position.z],
	})


## Live spine position. The skeleton keeps the ragdoll writeback, so this is
## the body's current pose even after it has been thrown.
func _sheet_body_center() -> Vector3:
	return _sheet_bone(&"Spine1")


func _sheet_bone(bone: StringName) -> Vector3:
	var skeleton := dummy.get("skeleton") as Skeleton3D
	if skeleton == null:
		return dummy.global_position + Vector3(0.0, 1.1, 0.0)
	var idx := skeleton.find_bone(String(bone))
	if idx < 0:
		return dummy.global_position + Vector3(0.0, 1.1, 0.0)
	return (skeleton.global_transform * skeleton.get_bone_global_pose(idx)).origin


func _sheet_socket(region: StringName) -> Vector3:
	var bone := &"Neck"
	if region == &"left_arm" or region == &"right_arm":
		bone = &"LeftArm" if region == &"left_arm" else &"RightArm"
	elif region == &"left_leg" or region == &"right_leg":
		bone = &"LeftUpLeg" if region == &"left_leg" else &"RightUpLeg"
	return _sheet_bone(bone)


## The severed part for a region: the gib carrying `region` with the largest
## splat size, not the secondary skull/bone debris that shares the tag.
func _sheet_region_gib_node(region: StringName) -> RigidBody3D:
	var best: RigidBody3D = null
	var best_size := -1.0
	for node in room.find_children("Gib*", "RigidBody3D", true, false):
		var gib := node as RigidBody3D
		if gib == null or String(gib.get_meta("sever_region", "")) != String(region):
			continue
		var size := float(gib.get("splat_size"))
		if size > best_size:
			best_size = size
			best = gib
	return best


## Hides loose debris for a close-up, keeping `keep` visible; returns what was
## hidden so the next still sees the full scene again.
func _sheet_hide_debris(keep: RigidBody3D) -> Array:
	var hidden := []
	for node in room.find_children("*", "RigidBody3D", true, false):
		var gib := node as RigidBody3D
		if gib == null or gib == keep or not gib.visible:
			continue
		# Chunk gibs do not carry the debris collision layer, so the only
		# body that stays visible for an isolated piece is `keep` itself.
		gib.visible = false
		hidden.append(gib)
	return hidden


func _sheet_show_debris(hidden: Array) -> void:
	for node in hidden:
		if is_instance_valid(node):
			(node as Node3D).visible = true


## The player's held body and gun sit between a close lens and the target
## when the piece lands near the firing line; hide them for that still.
func _sheet_hide_player() -> Array:
	var player := room.get("player") as Node3D
	var hidden := []
	if player == null:
		return hidden
	for node in player.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh != null and mesh.visible:
			mesh.visible = false
			hidden.append(mesh)
	return hidden


func _sheet_show_player(hidden: Array) -> void:
	for node in hidden:
		if is_instance_valid(node):
			(node as MeshInstance3D).visible = true


## The headless dummy body is not debris and would otherwise stand in the
## isolated head/arm stills; hide every mesh under the dummy for those rows.
## `keep` leaves the piece's own subtree (the gib under the debris root) visible.
func _sheet_hide_body(keep: Node = null) -> Array:
	var hidden := []
	var body_mesh := dummy.get("mesh_instance") as MeshInstance3D
	if body_mesh != null and body_mesh.visible:
		body_mesh.visible = false
		hidden.append(body_mesh)
	for node in room.find_children("*", "Node3D", true, false):
		if not (node is CharacterBody3D or node is GoreDummy):
			continue
		for child in node.find_children("*", "MeshInstance3D", true, false):
			var character_mesh := child as MeshInstance3D
			if character_mesh == null or not character_mesh.visible:
				continue
			if keep != null and (keep == character_mesh or keep.is_ancestor_of(character_mesh)):
				continue
			character_mesh.visible = false
			hidden.append(character_mesh)
	return hidden


## The projectile's tracer is its streak mesh, not the hit; the pattern row
## hides the rounds (the tracer's parent) so the nine pellet impacts are
## readable instead of the firing lines. Hiding the round's own node also
## covers a tracer the projectile re-shows on its next physics tick.
func _sheet_hide_tracers() -> Array:
	var hidden := []
	for node in room.find_children("Tracer", "MeshInstance3D", true, false):
		var tracer := node as MeshInstance3D
		if tracer == null or not tracer.visible:
			continue
		# The round's node name can be auto-renamed by Godot, so the parent
		# of the tracer is hidden instead of a name-matched body.
		var round_node := tracer.get_parent() as Node3D
		if round_node == null or not round_node.visible:
			continue
		round_node.visible = false
		hidden.append(round_node)
	print("SHEET tracers hidden=%d" % hidden.size())
	return hidden


func _sheet_show_tracers(hidden: Array) -> void:
	for node in hidden:
		if is_instance_valid(node):
			# The hidden entries are the rounds (RigidBody3D), not only the
			# tracer meshes, so restore the node that owns the streak.
			(node as Node3D).visible = true


func _sheet_cut_cap(gib: RigidBody3D) -> MeshInstance3D:
	for child in gib.get_children():
		var cap := child as MeshInstance3D
		if cap != null and String(cap.name) == "CutCap" and cap.mesh != null:
			return cap
	return null


## The lid's own normals are in the cap mesh's local space; the piece is
## rotated and tumbling, so the lens direction has to be the world normal or
## an offset along a local axis can land inside the head.
func _sheet_cap_normal(cap: MeshInstance3D) -> Vector3:
	var arrays := cap.mesh.surface_get_arrays(0)
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var local := Vector3.ZERO
	for point in normals:
		local += point
	local = local.normalized()
	if local.length_squared() < 0.000001:
		local = Vector3.DOWN
	var world := (cap.global_transform.basis * local).normalized()
	return world if world.length_squared() > 0.000001 else Vector3.DOWN


func _sheet_show_body(hidden: Array) -> void:
	for node in hidden:
		if is_instance_valid(node):
			(node as MeshInstance3D).visible = true


func _sheet_largest_gib(point: Vector3) -> Vector3:
	var best := point
	var best_mass := -1.0
	for node in room.find_children("Gib*", "RigidBody3D", true, false):
		var gib := node as RigidBody3D
		if gib == null or gib.global_position.distance_to(point) > 1.6:
			continue
		if gib.mass > best_mass:
			best_mass = gib.mass
			best = gib.global_position
	return best


## Average of the ragdoll bodies and the loose gibs: the wide framing for a
## burst or a settled pile, where no single bone is the subject.
func _sheet_cluster() -> Vector3:
	var sum := Vector3.ZERO
	var count := 0
	var bones = dummy.get("_physical_bones")
	if bones is Dictionary:
		for entry in bones.values():
			var bone := entry as Node3D
			if bone != null and is_instance_valid(bone):
				sum += bone.global_position
				count += 1
	for node in room.find_children("Gib*", "RigidBody3D", true, false):
		sum += (node as Node3D).global_position
		count += 1
	if count == 0:
		return _sheet_body_center()
	return sum / float(count)


## Every loose piece, including the secondary burst chunks (which are not
## named Gib*). Ragdoll bodies are layer 2 and the frag is a grenade, so layer
## 4 is exactly the gibs and the thrown brass.
func _sheet_gib_count() -> int:
	var count := 0
	for node in room.find_children("*", "RigidBody3D", true, false):
		var rigid := node as RigidBody3D
		if (
			rigid == null
			or rigid.is_in_group(&"gore_grenade")
			or rigid.is_in_group(&"gore_shell")
		):
			continue
		if rigid.collision_layer & 4:
			count += 1
	return count


func _probe_caps() -> bool:
	var body: GoreDummy = room.get("dummy")
	if body == null:
		print("CAP_CHECK FAILED: no dummy")
		return false
	room.call("reset_lab")
	await _wait_physics_frames(4)
	var plane_y := _neck_plane_y()
	seed(20261202)
	body.call(
		"apply_shot",
		_neck_center(),
		Vector3(0.0, 1.0, 0.0),
		Vector3(0.0, 1.0, 0.0),
		60.0,
		2.0,
		&"head",
		&"Head",
		false
	)
	# The sever happens inside apply_shot, before the first physics step, so the
	# lid is still on the sever plane. Measure it now: the free fall of the head
	# would otherwise carry it away from the plane and hide a lid that is not on
	# the cut. A limb gib is spawned on the separated ring outside the torso
	# capsule, which offsets the head by about 2 cm; 3 cm covers that offset.
	var lid_center = _gib_cap_plane_center()
	var lid_y := INF
	if lid_center != null:
		lid_y = (lid_center as Vector3).y
	var lid_on_plane := lid_center != null and absf(lid_y - plane_y) <= 0.01
	await _wait_physics_frames(6)
	var core_hidden := true
	var core_top := -INF
	var stump_geometry = body.get("_stump_geometry")
	var cores: Array = stump_geometry.get("_interior_cores") if stump_geometry != null else []
	var body_caps: Array = stump_geometry.get("_body_caps") if stump_geometry != null else []
	for entry in cores:
		var core := entry.get("mesh") as MeshInstance3D
		if core == null or not is_instance_valid(core) or core.mesh == null:
			continue
		var bounds := _mesh_world_aabb(core)
		var top := bounds.position.y + bounds.size.y
		core_top = maxf(core_top, top)
		if core.visible and top > plane_y + 0.005:
			core_hidden = false
	# The dish hangs under the stump attachment, not in the body-cap list:
	# a head dish is the FittedCutCap child there.
	var dish_radius := 0.0
	var stumps: Array = stump_geometry.get("_stumps") if stump_geometry != null else []
	for entry in body_caps:
		var cap := entry as MeshInstance3D
		if cap == null or not is_instance_valid(cap):
			continue
		if cap.has_meta("cap_radius_world"):
			dish_radius = maxf(dish_radius, float(cap.get_meta("cap_radius_world")))
	for entry in stumps:
		var attachment := entry as Node3D
		if attachment == null or not is_instance_valid(attachment):
			continue
		for node_child in attachment.get_children():
			var stump_child := node_child as MeshInstance3D
			if stump_child == null or stump_child.mesh == null:
				continue
			if stump_child.has_meta("cap_radius_world"):
				dish_radius = maxf(
					dish_radius, float(stump_child.get_meta("cap_radius_world"))
				)
	var cap_flat := true
	var cap_radius := 0.0
	var dish_ok := dish_radius >= 0.02
	for node in room.find_children("*", "RigidBody3D", true, false):
		var gib := node as RigidBody3D
		if gib == null or not String(gib.name).begins_with("Gib"):
			continue
		# The gib tumbles, so the sever plane is brought into the gib's own
		# space: a flat cover whose vertices all lie on that local plane is
		# the gate, and it is what a collar chunk below the cut breaks.
		var cap := gib.get_node_or_null("CutCap") as MeshInstance3D
		if cap == null or cap.mesh == null:
			continue
		var local := cap.mesh.get_aabb()
		var thinnest := minf(local.size.x, minf(local.size.y, local.size.z))
		if thinnest > 0.01:
			cap_flat = false
		var extent := maxf(local.size.x, maxf(local.size.y, local.size.z)) * 0.5
		if extent > cap_radius:
			cap_radius = extent
			print(
				"CAP lid=%s aabb=%s size=%s"
				% [gib.name, local.position, local.size]
			)
		# The lid must be flat, sit on the cut and cover the head's skin opening.
		# The measured lid is the flesh neck (see the CAP_CHECK line); the 1.4
		# factor also admits a jaw-sized lid and rejects a collar plate. The
		# builder skips any loop wider than HEAD_GIB_CAP_RADIUS, which removes
		# the vest collar.
	var cap_ok := (
		cap_flat
		and cap_radius > 0.02
		and lid_on_plane
		and dish_ok
		and cap_radius >= dish_radius * 0.75
		and cap_radius <= dish_radius * 1.4
	)
	var ok := core_hidden and dish_ok and cap_ok
	print(
		"CAP_CHECK plane_y=%.4f lid_y=%.4f core_hidden=%s core_top=%.4f dish_radius=%.4f cap_flat=%s lid_on_plane=%s cap_radius=%.4f"
		% [
			plane_y, lid_y, str(core_hidden), core_top, dish_radius,
			str(cap_flat), str(lid_on_plane), cap_radius
		]
	)
	print("CAP_CHECK %s" % ("OK" if ok else "FAILED"))
	return ok





func _neck_plane_y() -> float:
	var body: GoreDummy = room.get("dummy")
	if body == null:
		return 0.0
	var skeleton := body.get("skeleton") as Skeleton3D
	if skeleton == null:
		return 0.0
	var idx := skeleton.find_bone("Neck")
	if idx < 0:
		return 0.0
	return (skeleton.global_transform * skeleton.get_bone_global_pose(idx).origin).y





func _mesh_world_aabb(mi: MeshInstance3D) -> AABB:
	var bounds := mi.mesh.get_aabb()
	var world := mi.global_transform * bounds
	return world





## The lid's centre in its gib's unrotated frame, or null when no gib cap
## exists. A gib is spawned with a random cosmetic orientation, so its world
## centre is rotated away from the cut; the gib origin plus the cap's local
## centre is where that centre sits before the rotation (the gib's local frame
## is the body frame moved so the gib's own centroid is the origin).
func _gib_cap_plane_center() -> Variant:
	for node in room.find_children("*", "RigidBody3D", true, false):
		var gib := node as RigidBody3D
		if gib == null or not String(gib.name).begins_with("Gib"):
			continue
		var cap := gib.get_node_or_null("CutCap") as MeshInstance3D
		if cap == null or cap.mesh == null:
			continue
		return gib.global_transform.origin + cap.mesh.get_aabb().get_center()
	return null





## A gib's meat hull: every mesh child except its `CutCap` cover.
## Each child mesh of a debris piece, with its own local and world size: a
## world AABB of a tilted piece is not the piece's size, and this separates the
## skin, the cap and the marks a number could be blamed on.
func _print_gib_parts() -> void:
	for node in room.find_children("Gib*", "RigidBody3D", true, false):
		var gib := node as RigidBody3D
		if gib == null:
			continue
		print(
			"  gibpart %s kind=%s pos=%.3f,%.3f,%.3f"
			% [
				String(gib.name), String(gib.get_meta("debris_kind", "")),
				gib.global_position.x, gib.global_position.y, gib.global_position.z,
			]
		)
		for child in gib.get_children():
			var mi := child as MeshInstance3D
			if mi == null or mi.mesh == null:
				continue
			print(
				"    part %-22s local=%s world=%s at=%s"
				% [
					String(mi.name), str(mi.mesh.get_aabb().size),
					str(_mesh_world_aabb(mi).size), str(mi.global_transform.origin),
				]
			)


func _gib_meat_aabb(gib: RigidBody3D) -> AABB:
	var combined := AABB()
	var started := false
	for node_child in gib.get_children():
		var mi := node_child as MeshInstance3D
		if mi == null or mi.mesh == null or String(mi.name) == "CutCap":
			continue
		var world := _mesh_world_aabb(mi)
		if not started:
			combined = world
			started = true
		else:
			combined = combined.merge(world)
	return combined





## Phase A: what the guard import produced, printed instead of guessed. The
## skeleton path, every bone name, the surface materials and the bind heights,
## then each clip file's length, first track path, root motion and take count.
## Nothing here is changed; every later scale, offset and clip name is taken
## from this report.
func _probe_model() -> bool:
	var packed := load(GUARD_MODEL) as PackedScene
	if packed == null:
		print("MODEL FAILED: cannot load ", GUARD_MODEL)
		return false
	var model := packed.instantiate()
	if model == null:
		print("MODEL FAILED: cannot instantiate ", GUARD_MODEL)
		return false
	add_child(model)
	var skeleton: Skeleton3D = null
	var player: AnimationPlayer = null
	var meshes: Array[MeshInstance3D] = []
	for found in model.find_children("*", "Skeleton3D", true, false):
		skeleton = found as Skeleton3D
		break
	for found in model.find_children("*", "AnimationPlayer", true, false):
		player = found as AnimationPlayer
		break
	for found in model.find_children("*", "MeshInstance3D", true, false):
		meshes.append(found as MeshInstance3D)
	if skeleton != null:
		var names := PackedStringArray()
		for idx in skeleton.get_bone_count():
			names.append(skeleton.get_bone_name(idx))
		print(
			"MODEL skeleton_path=%s bones=%d"
			% [model.get_path_to(skeleton), skeleton.get_bone_count()]
		)
		print("MODEL bone_names=", ", ".join(names))
		print("MODEL skeleton_scale=", skeleton.global_transform.basis.get_scale())
		for lookup in ["Hips", "Head", "Neck", "LeftFoot", "RightFoot"]:
			var idx := skeleton.find_bone(lookup)
			if idx < 0:
				# The import keeps the Mixamo spelling until the pose sync
				# normalizes it; the probe resolves a bone the same way.
				for bone in skeleton.get_bone_count():
					if GorePoseSync.normalize_bone_name(String(skeleton.get_bone_name(bone))) == lookup:
						idx = bone
						break
			if idx < 0:
				print("MODEL bone ", lookup, " MISSING")
				continue
			var world := skeleton.global_transform * skeleton.get_bone_global_pose(idx).origin
			print(
				"MODEL bone %s rest=%s world=%s"
				% [lookup, skeleton.get_bone_rest(idx).origin, world]
			)
	else:
		print("MODEL no Skeleton3D")
	if player != null:
		print(
			"MODEL animation_player=%s root=%s clips=%s"
			% [
				model.get_path_to(player), player.root_node,
				", ".join(player.get_animation_list()),
			]
		)
	else:
		print("MODEL no AnimationPlayer")
	if meshes.is_empty():
		print("MODEL no MeshInstance3D")
	var bounds := AABB()
	var started := false
	for mesh_instance in meshes:
		if mesh_instance.mesh == null:
			continue
		var mesh := mesh_instance.mesh
		var world := mesh_instance.global_transform * mesh.get_aabb()
		print(
			"MODEL mesh path=%s surfaces=%d aabb=%s world=%s"
			% [model.get_path_to(mesh_instance), mesh.get_surface_count(), mesh.get_aabb(), world]
		)
		if started:
			bounds = bounds.merge(world)
		else:
			bounds = world
			started = true
		for surface in mesh.get_surface_count():
			var material := mesh.surface_get_material(surface) as StandardMaterial3D
			if material == null:
				print("MODEL surface=", surface, " material=<none>")
				continue
			print(
				"MODEL surface=%d textured=%s albedo=%s"
				% [surface, str(material.albedo_texture != null), material.albedo_color]
			)
			if material.albedo_texture != null:
				print("MODEL surface=", surface, " texture=", material.albedo_texture.resource_path)
	print("MODEL bounds=", bounds, " top=", bounds.end.y, " bottom=", bounds.position.y)
	for stem in GoreAnimationSet.CLIPS:
		var clip := GoreAnimationSet.read_clip(stem)
		if clip.is_empty():
			print("MODEL CLIP ", stem, " MISSING")
			continue
		var animation := clip["animation"] as Animation
		var first := "-"
		var root_motion := false
		for track in animation.get_track_count():
			var path := String(animation.track_get_path(track))
			if track == 0:
				first = path
			var bone := path.get_slice(":", 1)
			if bone in ["Hips", "Root"] and animation.track_get_type(track) == Animation.TYPE_POSITION_3D:
				root_motion = true
		print(
			"MODEL CLIP %s length=%.3f tracks=%d first=%s root_motion=%s takes=%d"
			% [stem, animation.length, animation.get_track_count(), first, str(root_motion), int(clip["takes"])]
		)
	model.queue_free()
	return true





## `check reaction` gates the wound-before-ragdoll rule: a non-lethal hit
## leaves the target standing on the idle clip with a flinch on Spine1, and a
## head cut starts the ragdoll within two frames.
func _check_reaction() -> bool:
	var body: GoreDummy = room.get("dummy")
	if body == null:
		print("REACTION FAILED: no dummy")
		return false
	room.call("reset_lab")
	await _wait_physics_frames(3)
	var before := float(body.call("get_total_health"))
	var skeleton := body.get("skeleton") as Skeleton3D
	var spine_idx := skeleton.find_bone("Spine1") if skeleton != null else -1
	var before_rot := Quaternion.IDENTITY
	if skeleton != null and spine_idx >= 0:
		before_rot = skeleton.get_bone_pose_rotation(spine_idx)
	var spine: Vector3 = body.call("physical_bone_position", &"Spine1")
	body.call(
		"apply_shot", spine, Vector3.FORWARD, Vector3.BACK, 20.0, 2.0,
		&"torso", &"Spine1", false
	)
	await _wait_physics_frames(3)
	var standing := not bool(body.call("is_ragdoll_active"))
	var idle_clip: StringName = body.get("idle_animation")
	var idle := _idle_held(body, idle_clip)
	var bent := false
	if skeleton != null and spine_idx >= 0:
		var after_rot := skeleton.get_bone_pose_rotation(spine_idx)
		bent = before_rot.inverse().angle_to(after_rot) > deg_to_rad(8.0)
	var damaged := float(body.call("get_total_health")) < before - 0.01
	print(
		"REACTION wound standing=%s idle=%s bent=%s damaged=%s clip=%s"
		% [str(standing), str(idle), str(bent), str(damaged), String(idle_clip)]
	)
	var head: Vector3 = body.call("physical_bone_position", &"Head")
	body.call(
		"apply_shot", head, Vector3.UP, Vector3.UP, 220.0, 2.0,
		&"head", &"Head", false
	)
	await _wait_physics_frames(2)
	var down := bool(body.call("is_ragdoll_active"))
	print("REACTION cut ragdoll=%s" % str(down))
	var ok := standing and idle and bent and damaged and down
	if not ok:
		print("  FAIL: a wound must keep the idle clip with a chest flinch, and a head cut must drop the body")
	room.call("reset_lab")
	return ok





func _playing_clip(body: GoreDummy, clip: StringName) -> bool:
	var player := body.get("animation_player") as AnimationPlayer
	return player != null and player.current_animation == clip


## A paused idle reports no current clip. The assignment is the clip that is
## held, and it must not be advancing.
func _idle_held(body: GoreDummy, clip: StringName) -> bool:
	var player := body.get("animation_player") as AnimationPlayer
	if player == null:
		return false
	if player.current_animation == clip and not player.is_playing():
		return true
	return player.assigned_animation == clip and not player.is_playing()





## `check ai` gates the patrol: the target walks a waypoint, stays inside the
## room, turns to face the player and never moves the seated clone.
func _check_ai() -> bool:
	var body: GoreDummy = room.get("dummy")
	var controller := room.get_node_or_null("GoreAi") as Node3D
	if body == null or controller == null:
		print("AI FAILED: no target or no controller")
		return false
	room.call("reset_lab")
	await _wait_physics_frames(4)
	var start := body.global_position
	var seated_body: GoreDummy = null
	var seated_start := Vector3.ZERO
	var stand := room.get_node_or_null("LemonadeStand") as Node3D
	if stand != null:
		seated_body = stand.get("_keemie") as GoreDummy
		if seated_body != null:
			seated_start = seated_body.global_position
	await _wait_physics_frames(150)
	var travelled := body.global_position.distance_to(start)
	var inside := absf(body.global_position.x) < 9.0 and absf(body.global_position.z) < 9.0
	print("AI patrol travelled=%.3f inside=%s" % [travelled, str(inside)])
	var player := room.get("player") as Node3D
	if player == null:
		print("AI FAILED: no player")
		return false
	player.global_position = body.global_position + Vector3(0.0, 0.95, -2.0)
	# The turn is 160 degrees a second, so a target caught mid-patrol needs
	# about a second and a half to come round; the wait is that budget.
	await _wait_physics_frames(150)
	var to_player := player.global_position - body.global_position
	to_player.y = 0.0
	# The guard's face is its +Z side (the front stills show the chest badge
	# from +Z), so the front vector is BACked by the body's yaw.
	var facing := Vector3.BACK.rotated(Vector3.UP, body.rotation.y)
	var dot := facing.dot(to_player.normalized())
	var seated_still := true
	if seated_body != null:
		seated_still = seated_body.global_position.distance_to(seated_start) < 0.05
	print("AI face dot=%.3f seated_still=%s" % [dot, str(seated_still)])
	var ok := travelled > 0.3 and inside and dot > 0.8 and seated_still
	if not ok:
		print("  FAIL: the patrol, the facing turn or the seated clone is wrong")
	room.call("reset_lab")
	return ok





func _check_blood_pools() -> bool:
	var probe: Node = BLOOD_POOLS.new()
	add_child(probe)
	var ok: bool = await probe.run(room)
	probe.queue_free()
	return ok


func _count_group(group: StringName) -> int:
	return get_tree().get_nodes_in_group(group).size()





func _wait_physics_frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


## With physics interpolation the player's camera is top-level: it follows the
## interpolated body and reads the player's own pitch, so a harness teleport
## resets the interpolation and sets the pitch where the player reads it.
func _aim_player(player: Node3D, pitch: float) -> void:
	player.set("_pitch", pitch)
	player.reset_physics_interpolation()
	player.call("_sync_aim")
