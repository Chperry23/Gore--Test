extends SceneTree
## Developer harness for the visceral lab's wound model. Not part of the game.
##
##   godot --headless --path . -s res://systems/procedural_gore/tools/harness/visceral_wound_check.gd -- wounds
##   godot --path . -s res://systems/procedural_gore/tools/harness/visceral_wound_check.gd -- stills <dir>
##   godot --path . -s res://systems/procedural_gore/tools/harness/visceral_wound_check.gd -- guards <dir>
##   godot --headless --path . -s res://systems/procedural_gore/tools/harness/visceral_wound_check.gd -- perf
##
## `wounds` drives the damage dummy through the public `apply_hit` and checks
## that repeated rounds in one hole erode deeper, that kinds shape the wound,
## that more than 24 holes stay on the body, and that each zone's slot mask
## holds its own wounds. `stills` needs a window: it photographs the dummy's
## chest before and after a pierce burst, a shotgun shred and a repeated
## pierce, and the arm, so the shaders compile and the look can be judged.
## `guards` (windowed) photographs the armed guards: the rifle in hand, the rifle
## dropping when the right forearm goes, a limp, and a legless guard crawling;
## it prints GUARDS lines with the measured outcomes.
## `perf` (headless: script and physics time per frame; this host has only a
## software renderer, so draw cost is not measured) plays a heavy fight through the player's
## own weapons: rifle bursts, close shotgun blasts, machete and sledge swings
## and a grenade, then a second wave after a reset. It times every frame and
## fails when the 95th percentile passes PERF_P95_MS or more than
## PERF_SLOW_SHARE of frames pass 33 ms.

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
	if mode == "perf":
		await _perf()
		quit(0 if _failures.is_empty() else 1)
		return
	if mode == "guards":
		await _guards(args[1] if args.size() > 1 else "user://visceral_guards")
		quit(0)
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
	# 4b. A blade through the middle of the forearm takes it off there: the near
	# half stays on the upper arm and the flying part starts at the cut.
	var mid := await _mid_cut("LeftForeArm", "LeftHand", &"left_forearm")
	print("VWOUND midcut near_part=%s gib_from_cut=%.3f" % [mid["near"], mid["gap"]])
	if not bool(mid["near"]):
		_failures.append("a blade through mid-forearm left no near part on the arm")
	elif float(mid["gap"]) > 0.06:
		_failures.append("the forearm gib starts %.3f m from the cut" % float(mid["gap"]))
	# 4c. A limb that just gave way hangs from the stump by its cut end, then drops.
	var hang := await _hang_check()
	print("VWOUND hang tethered=%s gap_after_0.7s=%.3f released_after_6s=%s" % [hang["tethered"], hang["gap"], hang["released"]])
	if not bool(hang["tethered"]) or float(hang["gap"]) > 0.12 or not bool(hang["released"]):
		_failures.append("hanging forearm: %s" % str(hang))
	# 4d. A close shotgun blast on the chest tears a wide stage-3 hole, but the
	# body behind it stays closed: no wound shows the arena through the torso.
	_dummy.call("reset_character")
	await physics_frame
	_shoot(_chest_hit(), &"upper_torso", "Spine2", &"tunnel", 20.0)
	await physics_frame
	wounds = _dummy.get("_wounds")
	var through := wounds.filter(func(w: Dictionary) -> bool: return bool(w.get("through", false)))
	var top_stage := 0
	for w in wounds:
		top_stage = maxi(top_stage, int(w.get("stage", 0)))
	print("VWOUND tunnel through=%d stage=%d" % [through.size(), top_stage])
	if not through.is_empty() or top_stage < 3:
		_failures.append("a close shotgun hit on the chest: through=%d stage=%d" % [through.size(), top_stage])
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


## Blades the middle of a segment until it comes off; reports whether a near
## part hangs on the body and how far the nearest limb gib vertex is from the cut.
func _mid_cut(root_bone: String, tip_bone: String, zone: StringName) -> Dictionary:
	_dummy.call("reset_character")
	await physics_frame
	var ragdoll: Object = _dummy.get("ragdoll")
	var forward := _dummy.global_transform.basis.z.normalized()
	# Joint to joint on the skeleton (the ragdoll reports body centres).
	var sk := _dummy.get("skeleton") as Skeleton3D
	var a := sk.global_transform * sk.get_bone_global_pose(VisceralMeshPartitioner.find_bone_clean(sk, root_bone)).origin
	var b := sk.global_transform * sk.get_bone_global_pose(VisceralMeshPartitioner.find_bone_clean(sk, tip_bone)).origin
	var cut := a.lerp(b, 0.5)
	for stroke in 6:
		_dummy.call("apply_hit", cut + forward * 0.04, forward, -forward, 60.0, 4.0, zone, root_bone, &"blade")
		await physics_frame
		if bool((_dummy.get("_zone_severed") as Dictionary).get(zone, false)):
			break
	var near := _dummy.find_children("*VisceralCutLimb_*", "", true, false).size() > 0
	var gap := INF
	# Added gibs take engine names (@RigidBody3D@n), so find them by type.
	for g in root.find_children("*", "RigidBody3D", true, false):
		if not (g is VisceralGib) or (g as VisceralGib).gib_kind != &"limb":
			continue
		var mi := (g as Node).get("mesh_instance") as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var faces := mi.mesh.get_faces()
		for i in range(0, faces.size(), 3):
			gap = minf(gap, (mi.global_transform * faces[i]).distance_to(cut))
	return {"near": near, "gap": gap}


## Severs mid-forearm with the hang forced on; reports the gap between the
## stump point and the limb's own cut point after 0.7 s, and whether it let go.
func _hang_check() -> Dictionary:
	_dummy.call("reset_character")
	await physics_frame
	var sk := _dummy.get("skeleton") as Skeleton3D
	var a := sk.global_transform * sk.get_bone_global_pose(VisceralMeshPartitioner.find_bone_clean(sk, "LeftForeArm")).origin
	var b := sk.global_transform * sk.get_bone_global_pose(VisceralMeshPartitioner.find_bone_clean(sk, "LeftHand")).origin
	var forward := _dummy.global_transform.basis.z.normalized()
	var cut := a.lerp(b, 0.5)
	_dummy.set("_hang_next_sever", true)
	_dummy.call("_sever_zone", &"left_forearm", -forward, 4.0, true, cut)
	_dummy.set("_hang_next_sever", false)
	var gib: VisceralGib = null
	for g in root.find_children("*", "RigidBody3D", true, false):
		if g is VisceralGib and (g as VisceralGib).hang_seconds > 0.0:
			gib = g
	if gib == null:
		return {"tethered": false, "gap": INF, "released": false}
	var anchor := (gib.break_joint as Node3D)
	var on_gib := gib.global_transform.affine_inverse() * cut
	for i in 42:
		await physics_frame
	var gap := INF
	if is_instance_valid(anchor):
		var held := _dummy.find_children("HangAnchor", "", true, false)
		if not held.is_empty():
			gap = ((held[0] as Node3D).global_position - gib.global_transform * on_gib).length()
	for i in 320:
		await physics_frame
	return {"tethered": true, "gap": gap, "released": gib.break_joint == null}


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
	# Cuts where the blade lands: mid-forearm on the left, mid-upper-arm on the right.
	await _mid_cut("LeftForeArm", "LeftHand", &"left_forearm")
	var sk := _dummy.get("skeleton") as Skeleton3D
	var r_upper := sk.global_transform * sk.get_bone_global_pose(VisceralMeshPartitioner.find_bone_clean(sk, "RightArm")).origin
	var r_fore := sk.global_transform * sk.get_bone_global_pose(VisceralMeshPartitioner.find_bone_clean(sk, "RightForeArm")).origin
	var r_cut := r_upper.lerp(r_fore, 0.55)
	for stroke in 3:
		_dummy.call("apply_hit", r_cut + forward * 0.05, forward, -forward, 70.0, 4.0, &"right_upper_arm", "RightArm", &"blade")
		await physics_frame
	for i in 30:
		await physics_frame
	var l_elbow := sk.global_transform * sk.get_bone_global_pose(VisceralMeshPartitioner.find_bone_clean(sk, "LeftForeArm")).origin
	cam.global_position = l_elbow + forward * 0.75 + Vector3(0.15, 0.1, 0.0)
	cam.look_at(l_elbow, Vector3.UP)
	cam.make_current()
	await _save(dir, "10_mid_forearm_cut")
	cam.global_position = r_cut + forward * 0.75 + Vector3(-0.15, 0.1, 0.0)
	cam.look_at(r_cut, Vector3.UP)
	await _save(dir, "11_mid_upper_arm_cut")
	cam.global_position = chest_mid + forward * 2.2 + Vector3(0.0, 0.1, 0.0)
	cam.look_at(chest_mid, Vector3.UP)
	await _save(dir, "12_mid_cuts_wide")
	# A forearm that just gave way, hanging from the stump by its cut end.
	_dummy.call("reset_character")
	await physics_frame
	var ra := sk.global_transform * sk.get_bone_global_pose(VisceralMeshPartitioner.find_bone_clean(sk, "RightForeArm")).origin
	var rh := sk.global_transform * sk.get_bone_global_pose(VisceralMeshPartitioner.find_bone_clean(sk, "RightHand")).origin
	_dummy.set("_hang_next_sever", true)
	_dummy.call("_sever_zone", &"right_forearm", -forward, 4.0, true, ra.lerp(rh, 0.4))
	_dummy.set("_hang_next_sever", false)
	for i in 50:
		await physics_frame
	cam.global_position = ra + forward * 0.9 + Vector3(-0.2, 0.0, 0.0)
	cam.look_at(ra + Vector3(0.0, -0.15, 0.0), Vector3.UP)
	cam.make_current()
	await _save(dir, "13_hanging_forearm")
	# A shotgun at arm's length through the chest, seen from the shooter's side.
	_dummy.call("reset_character")
	await physics_frame
	var chest_now: Vector3 = ragdoll.call("bone_world_position", "Spine1")
	player.global_position = chest_now + forward * 1.3 - Vector3(0.0, 0.64, 0.0)
	player.look_at(Vector3(chest_now.x, player.global_position.y, chest_now.z), Vector3.UP)
	player.set("_pitch", -0.05)
	player.reset_physics_interpolation()
	player.call("_sync_aim")
	player.call("equip_weapon", 1)
	for i in 4:
		await physics_frame
	arsenal.call("try_fire")
	for i in 24:
		await physics_frame
	cam.global_position = chest_now + forward * 0.95 + Vector3(0.05, 0.02, 0.0)
	cam.look_at(chest_now - forward * 2.0, Vector3.UP)
	cam.make_current()
	await _save(dir, "14_shotgun_close_through")
	cam.global_position = chest_now + forward * 0.9 + Vector3(0.45, 0.1, 0.0)
	cam.look_at(chest_now, Vector3.UP)
	await _save(dir, "15_shotgun_close_angle")
	# The same blast placed square on the sternum, looked at along the shot.
	_dummy.call("reset_character")
	await physics_frame
	for p in [Vector3(0.0, 0.0, 0.0), Vector3(0.03, 0.02, 0.0), Vector3(-0.02, -0.03, 0.0)]:
		_shoot(_chest_hit(p), &"upper_torso", "Spine2", &"tunnel", 20.0)
	for i in 20:
		await physics_frame
	var sternum: Vector3 = _chest_hit()["pos"]
	# Along the tube, then a few degrees to the side so the wall behind shows.
	cam.global_position = sternum + forward * 0.7
	cam.look_at(sternum - forward, Vector3.UP)
	await _save(dir, "16_tunnel_square_on")
	var side := forward.cross(Vector3.UP).normalized()
	cam.global_position = sternum + forward * 0.7 + side * 0.09
	cam.look_at(sternum - forward * 0.6 - side * 0.08, Vector3.UP)
	await _save(dir, "17_tunnel_wall_behind")
	print("VWOUND stills dir=%s" % ProjectSettings.globalize_path(dir))


func _save(dir: String, name: String) -> void:
	for i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [ProjectSettings.globalize_path(dir), name]
	image.save_png(path)
	print("VWOUND still %s" % path)


func _guards(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var g2 := _lab.find_child("VisceralGuard_02", true, false) as Node3D
	var g1 := _lab.find_child("VisceralGuard_01", true, false) as Node3D
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.fov = 45.0
	for i in 10:
		await physics_frame
	var fwd2 := g2.global_transform.basis.z.normalized()
	var chest2 := g2.global_position + Vector3(0.0, 1.2, 0.0)
	cam.global_position = chest2 + fwd2 * 1.9 + Vector3(0.5, 0.1, 0.0)
	cam.look_at(chest2 - Vector3(0.0, 0.25, 0.0), Vector3.UP)
	cam.make_current()
	await _save(dir, "g1_rifle_in_hand")
	var held: Object = g2.get("_held")
	print("GUARDS rifle_held=%s" % [held != null and bool(held.call("is_held"))])
	# Off goes the right forearm: the rifle falls.
	var sk := g2.get("skeleton") as Skeleton3D
	var ra := sk.global_transform * sk.get_bone_global_pose(VisceralMeshPartitioner.find_bone_clean(sk, "RightForeArm")).origin
	var rh := sk.global_transform * sk.get_bone_global_pose(VisceralMeshPartitioner.find_bone_clean(sk, "RightHand")).origin
	for stroke in 4:
		g2.call("apply_hit", ra.lerp(rh, 0.5) + fwd2 * 0.04, fwd2, -fwd2, 70.0, 4.0, &"right_forearm", "RightForeArm", &"blade")
		await physics_frame
	for i in 70:
		await physics_frame
	await _save(dir, "g2_rifle_dropped")
	var rifle := _lab.find_child("DroppedRifle", true, false) as Node3D
	print("GUARDS rifle_dropped=%s rifle_y=%.2f" % [rifle != null, rifle.global_position.y if rifle != null else -1.0])
	# Guard 01: a thigh wound makes it limp.
	g1.call("apply_hit", g1.global_position + Vector3(0.1, 0.75, 0.12), Vector3.FORWARD, Vector3.BACK, 30.0, 3.0, &"left_thigh", "LeftUpLeg", &"pierce")
	for i in 40:
		await physics_frame
	var ap := g1.get("animation_player") as AnimationPlayer
	print("GUARDS limping=%s anim=%s" % [g1.get("_limping"), ap.current_animation if ap != null else ""])
	cam.global_position = g1.global_position + Vector3(0.0, 1.3, 2.6)
	cam.look_at(g1.global_position + Vector3(0.0, 0.9, 0.0), Vector3.UP)
	await _save(dir, "g3_limping")
	# Then the leg comes off: down, and dragging itself along.
	var start := Vector3.ZERO
	for stroke in 6:
		g1.call("apply_hit", g1.global_position + Vector3(0.1, 0.75, 0.12), Vector3.FORWARD, Vector3.BACK, 70.0, 3.0, &"left_thigh", "LeftUpLeg", &"blade")
		await physics_frame
		if bool((g1.get("_zone_severed") as Dictionary).get(&"left_thigh", false)):
			break
	for i in 60:
		await physics_frame
	var rag: Object = g1.get("ragdoll")
	start = rag.call("bone_world_position", "Spine2")
	cam.global_position = start + Vector3(1.6, 1.2, 1.6)
	cam.look_at(start, Vector3.UP)
	cam.make_current()
	for i in 240:
		if i == 100:
			await _save(dir, "g4a_crawl_reach")
		await physics_frame
	var moved: Vector3 = rag.call("bone_world_position", "Spine2") - start
	moved.y = 0.0
	print("GUARDS crawl_time_left=%.1f chest_moved=%.2f" % [g1.get("_crawl_time"), moved.length()])
	var chest1: Vector3 = rag.call("bone_world_position", "Spine2")
	cam.global_position = chest1 + Vector3(1.4, 1.1, 1.4)
	cam.look_at(chest1, Vector3.UP)
	await _save(dir, "g4b_crawled")


const PERF_P95_MS := 24.0
const PERF_SLOW_SHARE := 0.03


func _perf() -> void:
	var player := _lab.get("player") as Node3D
	var arsenal: Object = _lab.get("arsenal")
	(player.get("camera") as Camera3D).make_current()
	var times: Array[float] = []
	var worst := {"ms": 0.0, "at": ""}
	var aim_at := func(target: Vector3, from_dist: float) -> void:
		var flat := target - player.global_position
		flat.y = 0.0
		var away := -flat.normalized() if flat.length_squared() > 0.01 else Vector3.BACK
		player.global_position = Vector3(target.x, 0.0, target.z) + away * from_dist
		player.look_at(Vector3(target.x, player.global_position.y, target.z), Vector3.UP)
		var eye := player.global_position + Vector3(0.0, 1.55, 0.0)
		player.set("_pitch", atan2(target.y - eye.y, from_dist))
		player.reset_physics_interpolation()
		player.call("_sync_aim")
	var run := func(label: String, frames: int, fire_every: int) -> void:
		for f in frames:
			if fire_every > 0 and f % fire_every == 0:
				arsenal.call("try_fire")
			var t0 := Time.get_ticks_usec()
			await process_frame
			var ms := float(Time.get_ticks_usec() - t0) / 1000.0
			times.append(ms)
			if ms > float(worst["ms"]):
				worst["ms"] = ms
				worst["at"] = "%s f=%d" % [label, f]
	for wave in 2:
		_lab.call("reset_lab")
		for i in 10:
			await process_frame
		var guards: Array = _lab.get("targets")
		for g in guards:
			var body := g as Node3D
			if body == null or not is_instance_valid(body):
				continue
			var chest := body.global_position + Vector3(0.0, 1.2, 0.0)
			aim_at.call(chest, 3.0)
			player.call("equip_weapon", 0)
			await run.call("rifle", 40, 6)
			aim_at.call(chest, 1.4)
			player.call("equip_weapon", 1)
			await run.call("shotgun", 60, 30)
			aim_at.call(body.global_position + Vector3(0.0, 1.0, 0.0), 1.1)
			player.call("equip_weapon", 4)
			await run.call("machete", 50, 25)
			player.call("equip_weapon", 5)
			await run.call("sledge", 60, 59)
		aim_at.call(Vector3(0.0, 1.0, 0.0), 6.0)
		player.call("equip_weapon", 2)
		await run.call("grenade", 180, 179)
	var sorted := times.duplicate()
	sorted.sort()
	var p95: float = sorted[int(sorted.size() * 0.95)]
	var slow := sorted.filter(func(t: float) -> bool: return t > 33.0).size()
	var share := float(slow) / float(sorted.size())
	print("PERF frames=%d p50=%.1fms p95=%.1fms max=%.1fms (%s) over33=%d (%.1f%%)" % [
		sorted.size(), sorted[sorted.size() / 2], p95, worst["ms"], worst["at"], slow, share * 100.0
	])
	if p95 > PERF_P95_MS:
		_failures.append("p95 frame %.1f ms over %.1f" % [p95, PERF_P95_MS])
	if share > PERF_SLOW_SHARE:
		_failures.append("%.1f%% of frames over 33 ms" % (share * 100.0))
	print("PERF %s" % ("OK" if _failures.is_empty() else "FAILED: " + "; ".join(_failures)))
