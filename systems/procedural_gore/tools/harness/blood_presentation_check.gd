extends Node

## `check blood-presentation` fixture. One standing life, then a reset while
## delayed blood can still be pending. Counts are absolute at each checkpoint
## so a baseline run and a candidate run share the same lines.
##
## Pellet damage is 16, not the pump's 18. On this body a 40 torso hit plus
## nine 18-damage pellets crosses torso health on the ninth contact. 16 keeps
## every pellet nonlethal (torso damage 184 of 190). `check weapons` still
## fires the real nine-pellet gun.


const SEED := 20261202
const TORSO_DAMAGE := 40.0
const PELLET_DAMAGE := 16.0
const ARM_DAMAGE := 90.0
# Heavy decapitation hit (65 * 2.4 = 156 >= 144 catastrophic threshold); a
# standard 40-dmg rifle headshot now kills & exposes skull without slicing off.
const HEAD_DAMAGE := 65.0
const IMPULSE := 7.4


var _fails: Array[String] = []


func run(host: Node) -> bool:
	var room: Node = host.get("room")
	var dummy: GoreDummy = host.get("dummy") as GoreDummy
	if room == null or dummy == null:
		print("BLOOD PRESENTATION FAILED: room or dummy missing")
		return false
	var controller := room.get_node_or_null("GoreAi")
	if controller != null:
		controller.set_physics_process(false)
	dummy.position = Vector3.ZERO
	if room.has_method("reset_lab"):
		room.call("reset_lab")
	await _frames(host, 4)
	dummy.seed_run(SEED)
	seed(SEED)
	print(
		"BLOOD FIXTURE seed=%d torso_damage=%.0f pellet_damage=%.0f pellets=9 arm_damage=%.0f head_damage=%.0f"
		% [SEED, TORSO_DAMAGE, PELLET_DAMAGE, ARM_DAMAGE, HEAD_DAMAGE]
	)
	var severed_regions: Array[String] = []
	if not dummy.limb_severed.is_connected(_on_severed):
		dummy.limb_severed.connect(_on_severed.bind(severed_regions))
	var blood := dummy.blood

	var torso := _shot(
		dummy, _bone(dummy, &"Spine1"), Vector3(0, 0, 1), Vector3(0, 0, -1),
		TORSO_DAMAGE, &"torso", &"Spine1"
	)
	_expect_result("torso", torso, false, false, false)
	await _frames(host, 2)
	_snap(dummy, blood, "torso_t2", severed_regions)
	_expect_clean("torso_t2", dummy, blood, 470.0)
	if _gibs(dummy) != 0:
		_fails.append("torso_t2 gibs=%d" % _gibs(dummy))
	if _emitters(blood) > 1:
		_fails.append("torso_t2 emitters=%d" % _emitters(blood))
	await _frames(host, 45)
	_snap(dummy, blood, "torso_t47", severed_regions)
	_expect_clean("torso_t47", dummy, blood, 470.0)

	var pellet_offsets: Array[Vector3] = [
		Vector3(-0.06, 0.04, 0.0),
		Vector3(0.0, 0.04, 0.0),
		Vector3(0.06, 0.04, 0.0),
		Vector3(-0.06, 0.0, 0.0),
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.06, 0.0, 0.0),
		Vector3(-0.06, -0.04, 0.0),
		Vector3(0.0, -0.04, 0.0),
		Vector3(0.06, -0.04, 0.0),
	]
	var origin := _bone(dummy, &"Spine1")
	for offset in pellet_offsets:
		var pellet := _shot(
			dummy, origin + offset, Vector3(0, 0, 1), Vector3(0, 0, -1),
			PELLET_DAMAGE, &"torso", &"Spine1"
		)
		_expect_result("pellet", pellet, false, false, false)
	await _frames(host, 2)
	_snap(dummy, blood, "pellets_t2", severed_regions)
	_expect_clean("pellets_t2", dummy, blood, 326.0)
	if dummy.get_region_damage(&"torso") >= 190.0:
		_fails.append("pellets crossed torso health")
	# The rifle puff from this life may still be alive. The nine pellets are
	# one more puff and the torso's second hit: one chunk, not nine bursts.
	if _emitters(blood) > 2:
		_fails.append("pellets_t2 emitter bursts=%d" % _emitters(blood))
	if _gibs(dummy) != 1:
		_fails.append("pellets_t2 gibs=%d, the second torso hit is one chunk" % _gibs(dummy))
	await _frames(host, 45)
	_snap(dummy, blood, "pellets_t47", severed_regions)
	if absf(dummy.get_total_health() - 326.0) > 0.05:
		_fails.append("pellets_t47 health")
	if bool(dummy.get("_dead")) or dummy.is_ragdoll_active():
		_fails.append("pellets_t47 dropped the body")
	if float(blood.get("_bleed_time_left")) > 0.0:
		_fails.append("pellets_t47 bleed")
	# The second hit's chunk may lay one pool when it lands. The shots themselves do not.
	if _pools(blood) > 1:
		_fails.append("pellets_t47 floor pools=%d" % _pools(blood))

	var before_arm_pools := _pools(blood)
	var arm := _shot(
		dummy, _bone(dummy, &"LeftArm"), Vector3(1, 0, 0), Vector3(1, 0, 0),
		ARM_DAMAGE, &"left_arm", &"LeftArm"
	)
	_expect_result("arm", arm, true, false, false)
	# Same call, before the ragdoll integrates. A neck plane taken after the
	# body has folded classifies the head as still on the torso.
	_snap(dummy, blood, "arm_t0", severed_regions)
	if not dummy.is_region_severed(&"left_arm"):
		_fails.append("arm_t0 left_arm not severed")
	if dummy.is_ragdoll_active():
		_fails.append("arm_t0 a living sever dropped the body")
	if dummy.get_total_health() <= 0.0:
		_fails.append("arm_t0 sever killed the guard")
	if _pools(blood) < before_arm_pools + 1:
		_fails.append("arm_t0 sever did not add a floor pool")
	if float(blood.get("_bleed_time_left")) <= 0.0:
		_fails.append("arm_t0 sever did not start bleeding")
	if _gibs(dummy) != 3:
		_fails.append("arm_t0 gibs=%d, a first sever adds the elbow chain to the one chunk" % _gibs(dummy))
	if not _has_cap(dummy, "left_arm"):
		_fails.append("arm_t0 no retained cap")
	var arm_pools := _pools(blood)
	# The neck plane is taken from the live pose. Cut the head before the
	# ragdoll folds the neck, or the head triangles sit on the body side.
	var head := _shot(
		dummy, _bone(dummy, &"Head"), Vector3(0, 1, 0), Vector3(0, -0.15, -1).normalized(),
		HEAD_DAMAGE, &"head", &"Head"
	)
	_expect_result("head", head, true, true, false)
	await _frames(host, 2)
	_snap(dummy, blood, "head_t2", severed_regions)
	if not bool(head.get("dead", false)):
		_fails.append("head_t2 target lived")
	if not dummy.is_region_severed(&"head"):
		_fails.append("head_t2 head stayed on")
	if not dummy.is_ragdoll_active():
		_fails.append("head_t2 kill left the body standing")
	var head_pools := _pools(blood)
	# The kill owns a pool. A landing inside the sever's neighborhood reuses
	# that pool instead of laying a second one.
	if head_pools < 1 or head_pools > arm_pools + 1:
		_fails.append("head_t2 pools=%d after arm pools=%d" % [head_pools, arm_pools])
	if _gibs(dummy) != 4:
		_fails.append("head_t2 gibs=%d, the kill adds the head to the chunk and the elbow chain" % _gibs(dummy))
	await _frames(host, 45)
	_snap(dummy, blood, "serious_t47", severed_regions)
	if float(blood.get("_bleed_time_left")) <= 0.0:
		_fails.append("serious_t47 bleed stopped")

	var pools_before_extra := _pools(blood)
	var health_before_extra := dummy.get_total_health()
	var extra := _shot(
		dummy, _bone(dummy, &"Head"), Vector3(0, 1, 0), Vector3(0, -0.15, -1).normalized(),
		HEAD_DAMAGE, &"head", &"Head"
	)
	_expect_result("extra", extra, false, true, true)
	await _frames(host, 2)
	_snap(dummy, blood, "extra_t2", severed_regions)
	if _pools(blood) != pools_before_extra:
		_fails.append("extra hit on a severed head added a floor pool")
	if absf(dummy.get_total_health() - health_before_extra) > 0.01:
		_fails.append("extra hit changed health")

	dummy.reset_dummy()
	await _frames(host, 90)
	_snap(dummy, blood, "reset_t90", severed_regions)
	if _pools(blood) != 0 or int(blood.call("active_decal_count")) != 0 or int(blood.call("total_decal_count")) != 0:
		_fails.append("reset left decals")
	if _emitters(blood) != 0:
		_fails.append("reset left emitters")
	if float(blood.get("_bleed_time_left")) > 0.0:
		_fails.append("reset left bleeding")
	if _wounds(dummy) != 0:
		_fails.append("reset left wounds")

	await _trial_fan(host, room, dummy, blood, severed_regions)
	await _trial_step(host, room, dummy, blood, severed_regions)
	await _trial_wall(host, dummy, blood, severed_regions)
	await _trial_growth(host, dummy, blood)
	await _trial_evict(host, dummy, blood, severed_regions)
	await _trial_sever_cap(host, dummy, blood)

	if _fails.is_empty():
		print("BLOOD PRESENTATION OK")
		return true
	for reason in _fails:
		print("  FAIL: %s" % reason)
	print("BLOOD PRESENTATION FAILED")
	return false


func _trial_fan(
	host: Node, room: Node, dummy: GoreDummy, blood: Node, severed_regions: Array[String]
) -> void:
	await _fresh(host, room, dummy)
	var spine := _bone(dummy, &"Spine1")
	for offset in [Vector3.ZERO, Vector3(1.5, 0.0, 0.0), Vector3(-1.5, 0.0, 0.2)]:
		_shot(dummy, spine + offset, Vector3(0, 0, 1), Vector3(0, 0, -1), 8.0, &"torso", &"Spine1")
	await _frames(host, 2)
	_snap(dummy, blood, "fan", severed_regions)
	if _pools(blood) != 0:
		_fails.append("fan laid a floor pool")
	if _emitters(blood) != 3:
		_fails.append("fan emitters=%d, landings 1.5 m apart stay separate" % _emitters(blood))
	if _gibs(dummy) != 0 or dummy.is_region_severed(&"torso"):
		_fails.append("fan became a sever")


func _trial_step(
	host: Node, room: Node, dummy: GoreDummy, blood: Node, severed_regions: Array[String]
) -> void:
	await _fresh(host, room, dummy)
	var step := _make_step()
	room.add_child(step)
	await _frames(host, 2)
	blood.spawn_pool_below(Vector3(2.40, 1.2, 2.5))
	blood.spawn_pool_below(Vector3(2.65, 1.2, 2.5))
	await _frames(host, 2)
	_snap(dummy, blood, "step", severed_regions)
	var heights := _pool_heights(blood)
	print("BLOOD step_heights=%s" % str(heights))
	var separated := heights.size() >= 2 and absf(float(heights[0]) - float(heights[1])) > 0.12
	if _pools(blood) < 2 or not separated:
		_fails.append("step merged pools heights=%s" % str(heights))
	step.queue_free()
	await _frames(host, 1)


func _trial_wall(
	host: Node, dummy: GoreDummy, blood: Node, severed_regions: Array[String]
) -> void:
	dummy.reset_dummy()
	await _frames(host, 2)
	blood.spawn_pool_below(Vector3(4.0, 1.2, 4.0))
	blood.spawn_world_splat(Vector3(4.05, 0.6, 4.0), Vector3.RIGHT, 0.45, Vector3.RIGHT)
	await _frames(host, 2)
	_snap(dummy, blood, "wall", severed_regions)
	if _pools(blood) != 1 or int(blood.call("active_decal_count")) < 2:
		_fails.append("wall splat merged into the floor pool")


func _trial_growth(host: Node, dummy: GoreDummy, blood: Node) -> void:
	dummy.reset_dummy()
	await _frames(host, 2)
	for _i in 40:
		blood.spawn_pool_below(Vector3(0.0, 1.2, 0.0))
	await _frames(host, 1)
	var pool := _first_pool(blood)
	var scale := 0.0
	if pool != null:
		scale = maxf(pool.scale.x, pool.scale.y)
	var cap := float(blood.get("blood_pool_size")) * 1.35
	print("BLOOD growth pools=%d scale=%.4f cap=%.4f" % [_pools(blood), scale, cap])
	if _pools(blood) != 1 or scale > cap + 0.001:
		_fails.append("growth pools=%d scale=%.4f cap=%.4f" % [_pools(blood), scale, cap])


func _trial_evict(
	host: Node, dummy: GoreDummy, blood: Node, severed_regions: Array[String]
) -> void:
	dummy.reset_dummy()
	await _frames(host, 2)
	var cap := int(blood.get("max_blood_decals"))
	blood.set("max_blood_decals", 1)
	blood.spawn_pool_below(Vector3(-4.0, 1.2, -4.0))
	await _frames(host, 1)
	var first := _first_pool(blood)
	if first == null:
		blood.set("max_blood_decals", cap)
		_fails.append("evict did not spawn the first pool")
		return
	var scale_before := first.scale
	blood.spawn_pool_below(Vector3(4.0, 1.2, 4.0))
	await _frames(host, 1)
	var retired := first.is_retiring()
	var scale_held := first.scale.is_equal_approx(scale_before)
	blood.spawn_pool_below(Vector3(-4.0, 1.2, -4.0))
	await _frames(host, 1)
	_snap(dummy, blood, "evict", severed_regions)
	if not retired or not first.is_retiring() or not scale_held:
		_fails.append("a retired pool was revived")
	blood.set("max_blood_decals", cap)
	dummy.reset_dummy()
	await _frames(host, 2)
	if _pools(blood) != 0 or _fading(blood) != 0 or _emitters(blood) != 0:
		_fails.append("evict reset left a pool or a fading decal")


## Living arm sever, then 40 floor pools outside the merge radius, cap 32.
## The sever pool stays in both lists and is not retiring.
func _trial_sever_cap(host: Node, dummy: GoreDummy, blood: Node) -> void:
	var room: Node = host.get("room")
	await _fresh(host, room, dummy)
	var cap := int(blood.get("max_blood_decals"))
	_shot(
		dummy, _bone(dummy, &"LeftArm"), Vector3(1, 0, 0), Vector3(1, 0, 0),
		ARM_DAMAGE, &"left_arm", &"LeftArm"
	)
	await _frames(host, 2)
	var accent: GoreDecal = null
	for node in blood.get_children():
		var decal := node as GoreDecal
		if decal != null and decal.has_meta(&"sever_accent") and bool(decal.get_meta(&"sever_accent")):
			accent = decal
			break
	if accent == null:
		blood.set("max_blood_decals", cap)
		_fails.append("sever cap found no sever pool")
		return
	blood.set("max_blood_decals", 32)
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
	var active: Array = blood.get("_active_decals")
	var pools: Array = blood.get("_pool_decals")
	var in_active := active.has(accent)
	var in_pools := pools.has(accent)
	print(
		"BLOOD sever_cap spawned=%d retiring=%s in_active=%s in_pools=%s active=%d pools=%d"
		% [spawned, str(accent.is_retiring()), str(in_active), str(in_pools), active.size(), pools.size()]
	)
	if (
		spawned != 40
		or accent.is_retiring()
		or not in_active
		or not in_pools
		or active.size() != 32
		or pools.size() != 32
	):
		_fails.append("the sever pool left the cap")
	blood.set("max_blood_decals", cap)
	dummy.reset_dummy()
	await _frames(host, 1)


func _fresh(host: Node, room: Node, dummy: GoreDummy) -> void:
	dummy.position = Vector3.ZERO
	if room != null and room.has_method("reset_lab"):
		room.call("reset_lab")
	await _frames(host, 3)
	dummy.seed_run(SEED)


func _make_step() -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "PresentationStep"
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	# Top at 0.28 m. The neighbor is 0.25 m away, inside the 0.85 m radius
	# and above the 0.12 m step separation.
	box.size = Vector3(0.30, 0.28, 0.80)
	shape.shape = box
	body.add_child(shape)
	body.position = Vector3(2.65, 0.14, 2.5)
	return body


func _pool_heights(blood: Node) -> Array:
	var heights: Array = []
	for node in blood.get_children():
		var decal := node as GoreDecal
		if decal != null and float(decal.get("_grow_seconds")) > 1.0 and not decal.is_retiring():
			heights.append(snappedf(decal.global_position.y, 0.001))
	return heights


func _first_pool(blood: Node) -> GoreDecal:
	for node in blood.get_children():
		var decal := node as GoreDecal
		if decal != null and float(decal.get("_grow_seconds")) > 1.0:
			return decal
	return null


func _on_severed(region: StringName, log: Array[String]) -> void:
	log.append(String(region))


func _shot(
	dummy: GoreDummy,
	at: Vector3,
	normal: Vector3,
	direction: Vector3,
	damage: float,
	region: StringName,
	bone: StringName
) -> Dictionary:
	return dummy.apply_shot(at, normal, direction, damage, IMPULSE, region, bone, false)


func _bone(dummy: GoreDummy, bone: StringName) -> Vector3:
	return dummy.physical_bone_position(bone)


func _snap(dummy: GoreDummy, blood: Node, step: String, severed_regions: Array[String]) -> void:
	print(
		"BLOOD %s health=%.2f dead=%s ragdoll=%s arm=%s head=%s torso=%s pools=%d active=%d fading=%d trails=%d emitters=%d bleed=%.2f gibs=%d wounds=%d cap=%s signals=%s"
		% [
			step,
			dummy.get_total_health(),
			str(bool(dummy.get("_dead"))),
			str(dummy.is_ragdoll_active()),
			str(dummy.is_region_severed(&"left_arm")),
			str(dummy.is_region_severed(&"head")),
			str(dummy.is_region_severed(&"torso")),
			_pools(blood),
			int(blood.call("active_decal_count")),
			_fading(blood),
			_trails(blood),
			_emitters(blood),
			float(blood.get("_bleed_time_left")),
			_gibs(dummy),
			_wounds(dummy),
			str(_has_cap(dummy, "left_arm")),
			",".join(severed_regions),
		]
	)


func _expect_result(step: String, result: Dictionary, severed: bool, dead: bool, ignored: bool) -> void:
	if bool(result.get("severed", false)) != severed:
		_fails.append("%s severed=%s" % [step, str(result.get("severed", false))])
	if bool(result.get("dead", false)) != dead:
		_fails.append("%s dead=%s" % [step, str(result.get("dead", false))])
	if bool(result.get("ignored", false)) != ignored:
		_fails.append("%s ignored=%s" % [step, str(result.get("ignored", false))])


func _expect_clean(step: String, dummy: GoreDummy, blood: Node, health: float) -> void:
	if absf(dummy.get_total_health() - health) > 0.05:
		_fails.append("%s health=%.2f expected %.2f" % [step, dummy.get_total_health(), health])
	if bool(dummy.get("_dead")) or dummy.is_region_severed(&"torso") or dummy.is_region_severed(&"left_arm"):
		_fails.append("%s became serious" % step)
	if _pools(blood) != 0:
		_fails.append("%s floor pools=%d" % [step, _pools(blood)])
	if float(blood.get("_bleed_time_left")) > 0.0:
		_fails.append("%s bleed=%.2f" % [step, float(blood.get("_bleed_time_left"))])


func _pools(blood: Node) -> int:
	var count := 0
	for child in blood.get_children():
		var decal := child as GoreDecal
		if decal == null or decal.is_queued_for_deletion():
			continue
		if float(decal.get("_grow_seconds")) > 1.0:
			count += 1
	return count


func _fading(blood: Node) -> int:
	var retiring: Array = blood.get("_retiring_decals")
	return retiring.size()


func _trails(blood: Node) -> int:
	var trails: Array = blood.get("_trail_decals")
	return trails.size()


func _emitters(blood: Node) -> int:
	var count := 0
	for child in blood.get_children():
		if child is CPUParticles3D and not (child as Node).is_queued_for_deletion():
			count += 1
	return count


func _gibs(dummy: GoreDummy) -> int:
	var count := 0
	var roots: Array[Node] = [dummy]
	if dummy.debris_root != null:
		roots.append(dummy.debris_root)
	for root in roots:
		for child in root.get_children():
			if child is GoreGib and not (child as Node).is_queued_for_deletion():
				count += 1
	return count


func _wounds(dummy: Node) -> int:
	var count := 0
	var stack: Array[Node] = [dummy]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node.name == "BulletWound" and not node.is_queued_for_deletion():
			count += 1
		for child in node.get_children():
			stack.append(child)
	return count


func _has_cap(dummy: Node, region: String) -> bool:
	var wanted := ["Stump_%s" % region, "SkinnedCutCap_%s" % region]
	var stack: Array[Node] = [dummy]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if String(node.name) in wanted and not node.is_queued_for_deletion():
			return true
		for child in node.get_children():
			stack.append(child)
	return false


func _frames(host: Node, count: int) -> void:
	for _i in count:
		await host.get_tree().physics_frame
