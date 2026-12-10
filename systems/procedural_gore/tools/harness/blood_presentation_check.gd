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
const HEAD_DAMAGE := 40.0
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
	await _frames(host, 45)
	_snap(dummy, blood, "pellets_t47", severed_regions)
	_expect_clean("pellets_t47", dummy, blood, 326.0)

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
	if dummy.is_ragdoll_active() == false:
		_fails.append("arm_t0 ragdoll did not start")
	if _pools(blood) < before_arm_pools + 1:
		_fails.append("arm_t0 sever did not add a floor pool")
	if float(blood.get("_bleed_time_left")) <= 0.0:
		_fails.append("arm_t0 sever did not start bleeding")
	if _gibs(dummy) < 1:
		_fails.append("arm_t0 no gib")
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
	var head_pools := _pools(blood)
	# The kill lays a pool under the body. Within 0.85 m of the arm pool it
	# reuses that pool instead of adding a second one.
	if head_pools < maxi(arm_pools, 1):
		_fails.append("head_t2 kill left no floor pool")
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

	if _fails.is_empty():
		print("BLOOD PRESENTATION OK")
		return true
	for reason in _fails:
		print("  FAIL: %s" % reason)
	print("BLOOD PRESENTATION FAILED")
	return false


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
