extends SceneTree
## Developer harness for the visceral lab's wound model. Not part of the game.
##
##   godot --headless --path . -s res://systems/procedural_gore/tools/harness/visceral_wound_check.gd -- wounds
##   godot --path . -s res://systems/procedural_gore/tools/harness/visceral_wound_check.gd -- stills <dir>
##
## `wounds` drives the damage dummy through the public `apply_hit` and checks
## that repeated rounds in one hole erode deeper, that kinds shape the wound,
## that more than 24 holes stay on the body, and that each zone's slot mask
## holds its own wounds. `stills` needs a window: it photographs the dummy's
## chest before and after a pierce burst, a shotgun shred and a repeated
## pierce, and the arm, so the shaders compile and the look can be judged.

const LAB := "res://systems/visceral_gore/scenes/visceral_lab.tscn"

var _lab: Node
var _dummy: Node3D
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var mode := args[0] if args.size() > 0 else "wounds"
	_lab = (load(LAB) as PackedScene).instantiate()
	root.add_child(_lab)
	for i in 20:
		await physics_frame
	_dummy = _lab.find_child("VisceralDummy", true, false) as Node3D
	if _dummy == null:
		print("VWOUND FAILED: no VisceralDummy in the lab")
		quit(1)
		return
	if mode == "stills":
		await _stills(args[1] if args.size() > 1 else "user://visceral_stills")
		quit(0)
		return
	await _wounds()
	if _failures.is_empty():
		print("VWOUND OK")
		quit(0)
	else:
		for failure in _failures:
			print("  FAIL: " + failure)
		print("VWOUND FAILED")
		quit(1)


func _chest_hit(offset: Vector3 = Vector3.ZERO) -> Dictionary:
	var ragdoll: Object = _dummy.get("ragdoll")
	var chest: Vector3 = ragdoll.call("bone_world_position", "Spine1")
	var forward := _dummy.global_transform.basis.z.normalized()
	return {
		"pos": chest + forward * 0.16 + offset,
		"nrm": forward,
		"dir": -forward,
	}


func _shoot(hit: Dictionary, zone: StringName, bone: String, kind: StringName, damage := 38.0) -> void:
	_dummy.call(
		"apply_hit", hit["pos"], hit["nrm"], hit["dir"], damage, 7.0, zone, bone, kind
	)


func _wounds() -> void:
	var wounds: Array = _dummy.get("_wounds")
	var hit := _chest_hit()
	# 1. Five rounds into one hole: depth and stage only ever grow.
	var last_depth := -1.0
	var last_stage := 0
	for round in 5:
		_shoot(hit, &"upper_torso", "Spine2", &"pierce")
		await physics_frame
		var w: Dictionary = _entries(wounds)[0]
		var depth := float(w.get("depth", 0.0))
		print(
			"VWOUND pierce round=%d wounds=%d depth=%.4f stage=%d radii=%s"
			% [round + 1, wounds.size(), depth, int(w["stage"]), w["radii"]]
		)
		if depth < last_depth or int(w["stage"]) < last_stage:
			_failures.append("repeated pierce lost depth or stage")
		last_depth = depth
		last_stage = int(w["stage"])
	if _entries(wounds).size() != 1:
		_failures.append("five rounds in one hole made %d entry wounds" % _entries(wounds).size())
	if last_stage < 3:
		_failures.append("five rounds in one hole did not reach the bone (stage %d)" % last_stage)
	# 2. Kinds: a shred is wider and shallower than a pierce, a blunt bruises.
	_dummy.call("reset_character")
	await physics_frame
	wounds = _dummy.get("_wounds")
	_shoot(_chest_hit(Vector3(-0.09, 0.0, 0.0)), &"upper_torso", "Spine2", &"pierce")
	_shoot(_chest_hit(Vector3(0.09, -0.12, 0.0)), &"upper_torso", "Spine2", &"shred")
	await physics_frame
	var entries := _entries(wounds)
	if entries.size() == 2:
		var pierce: Dictionary = entries[0]
		var shred: Dictionary = entries[1]
		print(
			"VWOUND kinds pierce depth=%.4f rag=%.2f bruise=%.2f | shred depth=%.4f rag=%.2f bruise=%.2f"
			% [pierce["depth"], pierce["rag"], pierce["bruise"], shred["depth"], shred["rag"], shred["bruise"]]
		)
		if float(shred["depth"]) >= float(pierce["depth"]) or float(shred["rag"]) <= float(pierce["rag"]):
			_failures.append("shred is not shallower and more ragged than pierce")
	else:
		_failures.append("two kinds at two spots made %d entry wounds" % entries.size())
	# 3. A blade cut is long and narrow, deep, and takes a forearm off in
	# fewer strokes than rifle rounds do.
	_dummy.call("reset_character")
	await physics_frame
	wounds = _dummy.get("_wounds")
	_shoot(_chest_hit(Vector3(0.0, -0.1, 0.0)), &"upper_torso", "Spine2", &"blade", 46.0)
	await physics_frame
	var cuts := _entries(wounds)
	if cuts.size() >= 1:
		var r: Vector3 = cuts[0]["radii"]
		print("VWOUND blade radii=%s depth=%.4f" % [r, cuts[0]["depth"]])
		if r.x < r.y * 2.0:
			_failures.append("a blade cut is not long and narrow (%s)" % r)
	else:
		_failures.append("a blade stroke left no wound")
	print("VWOUND sever blade=%d pierce=%d" % [
		await _strokes_to_sever(&"blade", 46.0), await _strokes_to_sever(&"pierce", 46.0)
	])
	# 4. The machete through the player's own weapon path: Q's slot, one swing
	# from arm's length lands a blade wound on the dummy.
	_dummy.call("reset_character")
	await physics_frame
	var player := _lab.get("player") as Node3D
	var arsenal: Object = _lab.get("arsenal")
	if player == null or arsenal == null:
		_failures.append("the lab has no player or arsenal")
	else:
		var front := _dummy.global_transform.basis.z.normalized()
		var chest: Vector3 = (_dummy.get("ragdoll") as Object).call("bone_world_position", "Spine1")
		var eye_height := 0.64
		player.global_position = chest + front * 1.15 - Vector3(0.0, eye_height, 0.0)
		player.look_at(Vector3(chest.x, player.global_position.y, chest.z), Vector3.UP)
		player.set("_pitch", 0.0)
		player.reset_physics_interpolation()
		player.call("_sync_aim")
		player.call("equip_weapon", 4)
		for i in 3:
			await physics_frame
		var swung := bool(arsenal.call("try_fire"))
		for i in 30:
			await physics_frame
		wounds = _dummy.get("_wounds")
		var cut := wounds.filter(func(w: Dictionary) -> bool: return w.get("kind", &"") == &"blade")
		print("VWOUND machete swung=%s active=%s blade_wounds=%d" % [swung, arsenal.call("active_weapon_name"), cut.size()])
		if not swung or cut.is_empty():
			_failures.append("a machete swing at the dummy left no blade wound")
		# The sledgehammer from the same spot: an overhead blow leaves a blunt wound.
		_dummy.call("reset_character")
		await physics_frame
		player.call("equip_weapon", 5)
		for i in 3:
			await physics_frame
		var smashed := bool(arsenal.call("try_fire"))
		for i in 50:
			await physics_frame
		wounds = _dummy.get("_wounds")
		var dents := wounds.filter(func(w: Dictionary) -> bool: return w.get("kind", &"") == &"blunt")
		print("VWOUND sledge swung=%s active=%s blunt_wounds=%d stages=%s" % [smashed, arsenal.call("active_weapon_name"), dents.size(), str(wounds.map(func(w: Dictionary) -> String: return "%s:%d" % [w.get("kind", &""), int(w["stage"])]))])
		if not smashed or dents.is_empty():
			_failures.append("a sledgehammer blow at the dummy left no blunt wound")
		player.call("equip_weapon", 0)
	# 5. More than 24 holes stay on the body, and each zone mask holds its own.
	_dummy.call("reset_character")
	await physics_frame
	wounds = _dummy.get("_wounds")
	var placed := 0
	for row in 6:
		for column in 6:
			var offset := Vector3(-0.15 + column * 0.06, -0.30 + row * 0.08, 0.0)
			_shoot(_chest_hit(offset), &"upper_torso", "Spine2", &"pierce", 12.0)
			placed += 1
	await physics_frame
	var masks: Vector2i = _dummy.call("_zone_wound_masks", &"upper_torso")
	var arm_masks: Vector2i = _dummy.call("_zone_wound_masks", &"left_forearm")
	var bits := _bit_count(masks.x) + _bit_count(masks.y)
	print(
		"VWOUND spread placed=%d wounds=%d torso_mask_bits=%d forearm_mask_bits=%d"
		% [placed, wounds.size(), bits, _bit_count(arm_masks.x) + _bit_count(arm_masks.y)]
	)
	if wounds.size() <= 24:
		_failures.append("only %d wounds kept from %d spread hits" % [wounds.size(), placed])
	if bits < wounds.size() / 2:
		_failures.append("the torso mask holds %d of %d wounds" % [bits, wounds.size()])
	if _bit_count(arm_masks.x) + _bit_count(arm_masks.y) >= bits:
		_failures.append("the forearm mask is not narrower than the torso's")


## Strokes of `kind` into the left forearm until it comes off, at most 12.
func _strokes_to_sever(kind: StringName, damage: float) -> int:
	_dummy.call("reset_character")
	await physics_frame
	var ragdoll: Object = _dummy.get("ragdoll")
	var forward := _dummy.global_transform.basis.z.normalized()
	for stroke in 12:
		var arm: Vector3 = ragdoll.call("bone_world_position", "LeftForeArm")
		_dummy.call(
			"apply_hit", arm + forward * 0.05, forward, -forward, damage, 4.0,
			&"left_forearm", "LeftForeArm", kind
		)
		await physics_frame
		if bool((_dummy.get("_zone_severed") as Dictionary).get(&"left_forearm", false)):
			return stroke + 1
	return 99


## Entry wounds only: an exit wound is capped at stage 1.
func _entries(wounds: Array) -> Array:
	return wounds.filter(func(w: Dictionary) -> bool: return int(w["max_stage"]) > 1)


func _bit_count(value: int) -> int:
	var count := 0
	for i in 24:
		count += (value >> i) & 1
	return count


func _stills(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.fov = 40.0
	var hit := _chest_hit()
	var forward: Vector3 = hit["nrm"]
	var chest: Vector3 = hit["pos"] - forward * 0.16
	cam.global_position = chest + forward * 1.1 + Vector3(0.0, 0.05, 0.0)
	cam.look_at(chest, Vector3.UP)
	cam.make_current()
	await _save(dir, "00_before")
	for round in 3:
		_shoot(_chest_hit(Vector3(-0.08, 0.06, 0.0)), &"upper_torso", "Spine2", &"pierce")
		await physics_frame
	await _save(dir, "01_pierce_x3_same_hole")
	_shoot(_chest_hit(Vector3(0.09, -0.10, 0.0)), &"upper_torso", "Spine2", &"shred")
	_shoot(_chest_hit(Vector3(0.12, -0.06, 0.0)), &"upper_torso", "Spine2", &"shred")
	_shoot(_chest_hit(Vector3(0.06, -0.14, 0.0)), &"upper_torso", "Spine2", &"shred")
	await physics_frame
	await _save(dir, "02_plus_shotgun_shred")
	_shoot(_chest_hit(Vector3(0.0, 0.22, -0.02)), &"upper_torso", "Spine2", &"blunt", 30.0)
	await physics_frame
	await _save(dir, "03_plus_blunt_bruise")
	cam.global_position = chest + forward * 0.55 + Vector3(-0.08, 0.04, 0.0)
	cam.look_at(chest + Vector3(-0.08, 0.04, 0.0) - forward * 0.0, Vector3.UP)
	await _save(dir, "04_close_repeated_hole")
	# Rounds at the collar: their blood must not climb onto the chin and face.
	_dummy.call("reset_character")
	await physics_frame
	var ragdoll: Object = _dummy.get("ragdoll")
	var collar: Vector3 = ragdoll.call("bone_world_position", "Spine2")
	for round in 3:
		_shoot(
			{"pos": collar + forward * 0.16 + Vector3(-0.08, 0.06, 0.0), "nrm": forward, "dir": -forward},
			&"upper_torso", "Spine2", &"pierce"
		)
		await physics_frame
	cam.global_position = collar + forward * 1.1 + Vector3(0.0, 0.05, 0.0)
	cam.look_at(collar, Vector3.UP)
	await _save(dir, "05_collar_rounds")
	# The machete from the player's eye, mid-swing, then the cuts up close.
	_dummy.call("reset_character")
	await physics_frame
	var player := _lab.get("player") as Node3D
	var arsenal: Object = _lab.get("arsenal")
	var chest_mid: Vector3 = ragdoll.call("bone_world_position", "Spine1")
	player.global_position = chest_mid + forward * 1.15 - Vector3(0.0, 0.64, 0.0)
	player.look_at(Vector3(chest_mid.x, player.global_position.y, chest_mid.z), Vector3.UP)
	player.set("_pitch", -0.1)
	player.reset_physics_interpolation()
	player.call("_sync_aim")
	player.call("equip_weapon", 4)
	(player.get("camera") as Camera3D).make_current()
	for swing in 3:
		player.set("_pitch", -0.1 - 0.12 * swing)
		player.call("_sync_aim")
		arsenal.call("try_fire")
		for i in 40:
			await physics_frame
	arsenal.call("try_fire")
	for i in 5:
		await process_frame
	await _save(dir, "06_machete_swing")
	for i in 40:
		await physics_frame
	cam.global_position = chest_mid + forward * 0.8 + Vector3(0.0, -0.05, 0.0)
	cam.look_at(chest_mid - Vector3(0.0, 0.1, 0.0), Vector3.UP)
	cam.make_current()
	await _save(dir, "07_machete_cuts")
	# The sledgehammer: mid-swing from the eye, then the bruised dents up close.
	_dummy.call("reset_character")
	await physics_frame
	player.call("equip_weapon", 5)
	(player.get("camera") as Camera3D).make_current()
	for blow in 3:
		player.set("_pitch", -0.05 - 0.15 * blow)
		player.call("_sync_aim")
		arsenal.call("try_fire")
		for i in 60:
			await physics_frame
	arsenal.call("try_fire")
	for i in 14:
		await process_frame
	await _save(dir, "08_sledge_swing")
	print("VWOUND sledge stills wounds=%s health=%s" % [str((_dummy.get("_wounds") as Array).map(func(w: Dictionary) -> String: return "%s:%d" % [w.get("kind", &""), int(w["stage"])])), str(_dummy.get("_health"))])
	for i in 60:
		await physics_frame
	cam.global_position = chest_mid + forward * 0.8 + Vector3(0.0, -0.05, 0.0)
	cam.look_at(chest_mid - Vector3(0.0, 0.1, 0.0), Vector3.UP)
	cam.make_current()
	await _save(dir, "09_sledge_marks")
	print("VWOUND stills dir=%s" % ProjectSettings.globalize_path(dir))


func _save(dir: String, name: String) -> void:
	for i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [ProjectSettings.globalize_path(dir), name]
	image.save_png(path)
	print("VWOUND still %s" % path)
