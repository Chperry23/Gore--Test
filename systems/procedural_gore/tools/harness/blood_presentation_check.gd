extends Node

## Shared presentation fixture for one guard. Seed 20261202.
## Counts are taken two physics frames after each scripted contact, before a
## bleed tick (interval 0.35 s) can add pools. The head trial resets while the
## sever's later arterial timers are still pending, then waits one second.

const SEED := 20261202
const CLUSTER_OFFSETS: Array[Vector3] = [
	Vector3(0.0, 0.0, 0.0),
	Vector3(0.08, 0.02, 0.03),
	Vector3(-0.07, 0.04, 0.02),
	Vector3(0.04, -0.03, 0.06),
	Vector3(-0.05, 0.05, -0.04),
	Vector3(0.06, 0.01, -0.05),
	Vector3(-0.03, -0.02, 0.07),
	Vector3(0.02, 0.06, 0.01),
	Vector3(-0.06, 0.03, -0.02),
]
const FAN_OFFSETS: Array[Vector3] = [
	Vector3(0.0, 0.0, 0.0),
	Vector3(1.5, 0.0, 0.0),
	Vector3(-1.5, 0.0, 0.2),
]

var _severs: Array[String] = []
var _kills := 0


func run(room: Node) -> bool:
	var dummy := room.get("dummy") as GoreDummy
	if dummy == null:
		print("BLOOD PRESENTATION FAILED: no dummy")
		return false
	var controller := room.get_node_or_null("GoreAi")
	if controller != null:
		controller.set_physics_process(false)
	dummy.position = Vector3.ZERO
	if not dummy.limb_severed.is_connected(_on_sever):
		dummy.limb_severed.connect(_on_sever)
	if not dummy.target_eliminated.is_connected(_on_kill):
		dummy.target_eliminated.connect(_on_kill)
	print("BLOOD PRESENTATION seed=%d checkpoint_frames=2" % SEED)
	var ok := true
	if not await _trial_wound(room, dummy):
		ok = false
	if not await _trial_cluster(room, dummy):
		ok = false
	if not await _trial_arm(room, dummy):
		ok = false
	if not await _trial_head(room, dummy):
		ok = false
	if not await _trial_fan(room, dummy):
		ok = false
	if not await _trial_step(room, dummy):
		ok = false
	if not await _trial_wall(room, dummy):
		ok = false
	if not await _trial_evict(room, dummy):
		ok = false
	if not await _trial_sever_cap(room, dummy):
		ok = false
	if ok:
		print("BLOOD PRESENTATION OK")
	else:
		print("BLOOD PRESENTATION FAILED")
	return ok


func _on_sever(region: StringName) -> void:
	_severs.append(String(region))


func _on_kill() -> void:
	_kills += 1


func _prepare(room: Node, dummy: GoreDummy) -> void:
	_severs.clear()
	_kills = 0
	dummy.position = Vector3.ZERO
	room.call("reset_lab")
	dummy.seed_run(SEED)
	await _wait(3)


func _trial_wound(room: Node, dummy: GoreDummy) -> bool:
	await _prepare(room, dummy)
	var before := dummy.get_total_health()
	var spine: Vector3 = dummy.physical_bone_position(&"Spine1")
	dummy.apply_shot(spine, Vector3(0, 0, 1), Vector3(0, 0, -1), 20.0, 2.0, &"torso", &"Spine1", false)
	await _wait(2)
	var counts := _measure(dummy)
	_print_line("wound", dummy, before, counts)
	var ok := (
		_near(dummy.get_total_health(), before - 20.0)
		and not dummy.is_region_severed(&"torso")
		and not dummy.is_ragdoll_active()
		and _kills == 0
		and _severs.is_empty()
	)
	if not ok:
		print("  FAIL: wound must stay a standing non-sever")
	return ok


func _trial_cluster(room: Node, dummy: GoreDummy) -> bool:
	await _prepare(room, dummy)
	var before := dummy.get_total_health()
	var spine: Vector3 = dummy.physical_bone_position(&"Spine1")
	for offset in CLUSTER_OFFSETS:
		dummy.apply_shot(
			spine + offset, Vector3(0, 0, 1), Vector3(0, 0, -1),
			18.0, 2.0, &"torso", &"Spine1", false
		)
	await _wait(2)
	var counts := _measure(dummy)
	_print_line("cluster", dummy, before, counts)
	var ok := (
		_near(dummy.get_total_health(), before - 162.0)
		and not dummy.is_region_severed(&"torso")
		and _kills == 0
		and _severs.is_empty()
	)
	if not ok:
		print("  FAIL: nine torso pellets must stay nonlethal and unsevered")
	return ok


func _trial_arm(room: Node, dummy: GoreDummy) -> bool:
	await _prepare(room, dummy)
	var before := dummy.get_total_health()
	var arm: Vector3 = dummy.physical_bone_position(&"LeftArm")
	dummy.apply_shot(arm, Vector3(1, 0, 0), Vector3(1, 0, 0), 80.0, 2.0, &"left_arm", &"LeftArm", false)
	await _wait(2)
	var counts := _measure(dummy)
	_print_line("arm", dummy, before, counts)
	var ok := (
		_near(dummy.get_total_health(), before - 76.0)
		and dummy.is_region_severed(&"left_arm")
		and not dummy.is_region_severed(&"head")
		and dummy.is_ragdoll_active()
		and _kills == 0
		and _severs.size() == 1
		and _severs[0] == "left_arm"
		and int(counts["gibs"]) >= 1
		and int(counts["caps"]) >= 1
	)
	if not ok:
		print("  FAIL: arm sever must drop one capped limb and leave the guard alive")
	return ok


func _trial_head(room: Node, dummy: GoreDummy) -> bool:
	await _prepare(room, dummy)
	var before := dummy.get_total_health()
	var head: Vector3 = dummy.physical_bone_position(&"Head")
	dummy.apply_shot(head, Vector3(0, 1, 0), Vector3(0, 0, -1), 40.0, 2.0, &"head", &"Head", false)
	await _wait(2)
	var live := _measure(dummy)
	var head_severed := dummy.is_region_severed(&"head")
	_print_line("head", dummy, before, live)
	var extra: Dictionary = dummy.apply_shot(
		head, Vector3(0, 1, 0), Vector3(0, 0, -1), 40.0, 2.0, &"head", &"Head", false
	)
	var ignored := bool(extra.get("ignored", false))
	var extra_damage := float(extra.get("damage", -1.0))
	print(
		"BLOOD head_extra ignored=%s damage=%.0f health=%.0f kills=%d"
		% [str(ignored), extra_damage, dummy.get_total_health(), _kills]
	)
	# Later arterial pulses are still queued. Reset must drop them.
	dummy.reset_dummy()
	await _wait(60)
	var cleared := _measure(dummy)
	_print_line("reset", dummy, dummy.get_total_health(), cleared)
	var ok := (
		_near(dummy.get_total_health(), dummy.get_max_total_health())
		and _kills == 1
		and ignored
		and _near(extra_damage, 0.0)
		and int(cleared["pools"]) == 0
		and int(cleared["active"]) == 0
		and int(cleared["fading"]) == 0
		and int(cleared["emitters"]) == 0
		and int(cleared["children"]) == 0
		and int(cleared["gibs"]) == 0
	)
	if _kills != 1:
		print("  FAIL: head kill must emit target_eliminated once")
	if not ignored or not _near(extra_damage, 0.0):
		print("  FAIL: a hit on the severed head must be ignored")
	if int(cleared["pools"]) != 0 or int(cleared["active"]) != 0 or int(cleared["fading"]) != 0 or int(cleared["emitters"]) != 0 or int(cleared["children"]) != 0 or int(cleared["gibs"]) != 0:
		print("  FAIL: reset left blood or gibs behind")
	if not _near(before - 96.0, before - 96.0):
		pass
	if not head_severed or not _near(float(live["health"]), before - 96.0):
		ok = false
		print("  FAIL: head shot must sever the head and leave health at 414")
	return ok


func _trial_fan(room: Node, dummy: GoreDummy) -> bool:
	await _prepare(room, dummy)
	var before := dummy.get_total_health()
	var spine: Vector3 = dummy.physical_bone_position(&"Spine1")
	for offset in FAN_OFFSETS:
		dummy.apply_shot(
			spine + offset, Vector3(0, 0, 1), Vector3(0, 0, -1),
			8.0, 2.0, &"torso", &"Spine1", false
		)
	await _wait(2)
	var counts := _measure(dummy)
	_print_line("fan", dummy, before, counts)
	var ok := int(counts["pools"]) == FAN_OFFSETS.size() and not dummy.is_region_severed(&"torso")
	if not ok:
		print("  FAIL: a fan wider than the pool neighborhood must keep one pool per landing")
	return ok


func _trial_step(room: Node, dummy: GoreDummy) -> bool:
	await _prepare(room, dummy)
	var blood := dummy.blood
	if blood == null:
		print("  FAIL: step trial has no blood")
		return false
	var step := _make_step()
	room.add_child(step)
	await _wait(2)
	# 0.25 m apart: inside the 0.40 m neighborhood, and outside the step's top.
	blood.spawn_pool_below(Vector3(2.40, 1.2, 2.5))
	blood.spawn_pool_below(Vector3(2.65, 1.2, 2.5))
	await _wait(2)
	var counts := _measure(dummy)
	var heights := _pool_heights(blood)
	_print_line("step", dummy, dummy.get_total_health(), counts)
	print("BLOOD step_heights=%s" % str(heights))
	var separated := false
	if heights.size() >= 2:
		separated = absf(float(heights[0]) - float(heights[1])) > 0.12
	var ok := int(counts["pools"]) >= 2 and separated
	if not ok:
		print("  FAIL: a step within the horizontal neighborhood must stay a second pool")
	step.queue_free()
	await _wait(1)
	return ok


func _trial_wall(room: Node, dummy: GoreDummy) -> bool:
	await _prepare(room, dummy)
	var blood := dummy.blood
	if blood == null:
		print("  FAIL: wall trial has no blood")
		return false
	blood.spawn_pool_below(Vector3(4.0, 1.2, 4.0))
	blood.spawn_world_splat(Vector3(4.05, 0.6, 4.0), Vector3.RIGHT, 0.45, Vector3.RIGHT)
	await _wait(2)
	var counts := _measure(dummy)
	_print_line("wall", dummy, dummy.get_total_health(), counts)
	var ok := int(counts["pools"]) == 1 and int(counts["active"]) >= 2
	if not ok:
		print("  FAIL: a wall splat must not merge into the floor pool")
	return ok


func _trial_evict(room: Node, dummy: GoreDummy) -> bool:
	await _prepare(room, dummy)
	var blood := dummy.blood
	if blood == null:
		print("  FAIL: evict trial has no blood")
		return false
	var cap := blood.max_blood_decals
	blood.max_blood_decals = 1
	blood.spawn_pool_below(Vector3(-4.0, 1.2, -4.0))
	await _wait(1)
	var first := _first_pool(blood)
	if first == null:
		blood.max_blood_decals = cap
		print("  FAIL: evict trial did not spawn the first pool")
		return false
	var scale_before := first.scale
	blood.spawn_pool_below(Vector3(4.0, 1.2, 4.0))
	await _wait(1)
	var retired := first.is_retiring()
	var scale_retired := first.scale
	blood.spawn_pool_below(Vector3(-4.0, 1.2, -4.0))
	await _wait(1)
	var counts := _measure(dummy)
	_print_line("evict", dummy, dummy.get_total_health(), counts)
	var scale_held := first.scale.is_equal_approx(scale_retired) and scale_retired.is_equal_approx(scale_before)
	var ok := retired and first.is_retiring() and scale_held and int(counts["fading"]) >= 1 and int(counts["pools"]) >= 1
	if not ok:
		print("  FAIL: a retired pool must fade in place and must not be revived")
	blood.max_blood_decals = cap
	dummy.reset_dummy()
	await _wait(2)
	var cleared := _measure(dummy)
	if int(cleared["pools"]) != 0 or int(cleared["fading"]) != 0 or int(cleared["emitters"]) != 0:
		ok = false
		print("  FAIL: evict reset left a pool or a fading decal")
	return ok


## Left-arm sever, then 40 floor pools far enough apart to stay distinct, with
## the active cap at 32. The sever pool must stay live inside both registries.
func _trial_sever_cap(room: Node, dummy: GoreDummy) -> bool:
	await _prepare(room, dummy)
	var blood := dummy.blood
	if blood == null:
		print("  FAIL: sever-cap trial has no blood")
		return false
	var cap := blood.max_blood_decals
	var arm: Vector3 = dummy.physical_bone_position(&"LeftArm")
	dummy.apply_shot(arm, Vector3(1, 0, 0), Vector3(1, 0, 0), 80.0, 2.0, &"left_arm", &"LeftArm", false)
	await _wait(2)
	var accent: GoreDecal = null
	for node in blood.get_children():
		var decal := node as GoreDecal
		if decal != null and decal.has_meta(&"sever_accent") and bool(decal.get_meta(&"sever_accent")):
			accent = decal
			break
	if accent == null:
		blood.max_blood_decals = cap
		print("  FAIL: sever-cap trial found no sever pool")
		return false
	blood.max_blood_decals = 32
	var spawned := 0
	for x in range(-8, 10, 2):
		for z in range(-8, 10, 2):
			var point := Vector3(float(x), 1.2, float(z))
			var flat := Vector2(point.x - accent.global_position.x, point.z - accent.global_position.z)
			if flat.length() < 1.2:
				continue
			blood.spawn_pool_below(point)
			spawned += 1
			if spawned >= 40:
				break
		if spawned >= 40:
			break
	var active: Array = blood._active_decals
	var pools: Array = blood._pool_decals
	var in_active := active.has(accent)
	var in_pools := pools.has(accent)
	print(
		"BLOOD sever_cap spawned=%d retiring=%s in_active=%s in_pools=%s active=%d pools=%d"
		% [spawned, str(accent.is_retiring()), str(in_active), str(in_pools), active.size(), pools.size()]
	)
	var ok := (
		spawned == 40
		and not accent.is_retiring()
		and in_active
		and in_pools
		and active.size() == 32
		and pools.size() == 32
		and dummy.is_region_severed(&"left_arm")
		and _kills == 0
	)
	if not ok:
		print("  FAIL: the sever pool must stay in both lists when the cap is full")
	blood.max_blood_decals = cap
	dummy.reset_dummy()
	await _wait(1)
	return ok


func _first_pool(blood: Node) -> GoreDecal:
	for node in blood.get_children():
		var decal := node as GoreDecal
		if decal != null and _is_pool(decal):
			return decal
	return null


func _print_line(label: String, dummy: GoreDummy, before: float, counts: Dictionary) -> void:
	print(
		"BLOOD %s health=%.0f->%.0f ragdoll=%s kills=%d severs=%s gibs=%d caps=%d pools=%d active=%d fading=%d emitters=%d children=%d"
		% [
			label,
			before,
			dummy.get_total_health(),
			str(dummy.is_ragdoll_active()),
			_kills,
			str(_severs),
			int(counts["gibs"]),
			int(counts["caps"]),
			int(counts["pools"]),
			int(counts["active"]),
			int(counts["fading"]),
			int(counts["emitters"]),
			int(counts["children"]),
		]
	)


func _measure(dummy: GoreDummy) -> Dictionary:
	var blood := dummy.blood
	var pools := 0
	var active := 0
	var fading := 0
	var emitters := 0
	var children := 0
	if blood != null:
		children = blood.get_child_count()
		for node in blood.find_children("*", "", true, false):
			if node is CPUParticles3D:
				emitters += 1
			var decal := node as GoreDecal
			if decal == null:
				continue
			if decal.is_retiring():
				fading += 1
			else:
				active += 1
			if _is_pool(decal):
				pools += 1
	return {
		"pools": pools,
		"active": active,
		"fading": fading,
		"emitters": emitters,
		"children": children,
		"gibs": _count_gibs(dummy),
		"caps": _count_caps(dummy),
		"health": dummy.get_total_health(),
	}


func _is_pool(decal: GoreDecal) -> bool:
	var mesh := decal.mesh as QuadMesh
	if mesh == null:
		return false
	var material := mesh.material as ShaderMaterial
	if material == null:
		return false
	# Pools draw droplets in 0.05..0.2. Sprays draw them in 0.55..0.95.
	return float(material.get_shader_parameter("droplets")) < 0.35


func _pool_heights(blood: Node) -> Array:
	var heights: Array = []
	for node in blood.find_children("*", "", true, false):
		var decal := node as GoreDecal
		if decal != null and _is_pool(decal):
			heights.append(snappedf(decal.global_position.y, 0.001))
	return heights


func _count_gibs(dummy: Node) -> int:
	var count := 0
	for child in dummy.get_children():
		if child is GoreGib:
			count += 1
	var debris := dummy.get("debris_root") as Node
	if debris != null:
		for child in debris.get_children():
			if child is GoreGib:
				count += 1
	return count


func _count_caps(dummy: Node) -> int:
	var count := 0
	for node in dummy.find_children("*", "", true, false):
		var node_name := str(node.name)
		if node_name.begins_with("Stump_") or node_name.begins_with("SkinnedCutCap_"):
			count += 1
	return count


func _make_step() -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "PresentationStep"
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	# Top sits 0.28 m above the floor (floor top is y = 0). The neighbor pool
	# is 0.15 m away horizontally, inside the merge radius, and above the
	# 0.12 m step separation.
	box.size = Vector3(0.30, 0.28, 0.80)
	shape.shape = box
	body.add_child(shape)
	body.position = Vector3(2.65, 0.14, 2.5)
	return body


func _near(value: float, expected: float) -> bool:
	return absf(value - expected) < 0.05


func _wait(count: int) -> void:
	for _i in count:
		await get_tree().physics_frame
