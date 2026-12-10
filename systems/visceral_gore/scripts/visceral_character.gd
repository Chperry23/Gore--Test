class_name VisceralCharacter
extends Node3D

## Complete clean-sheet Visceral Gore v2 character controller.
##
## Combines:
##   1. Load-time pre-partitioned 11-zone skinned outer meshes (0ms dismemberment)
##   2. Watertight solid 3D muscle cores + dark dorsal cavity backs (ZERO voids)
##   3. Real 3D internal skeleton & organs (ribcage, spine, heart, lungs, liver,
##      coiled viscera, cranium, brain, limb bone shafts)
##   4. 24-slot GPU bind-space wound cutouts + downward blood soak
##   5. Full head explosions ("watermelon pop"), decapitations, 2-part hinged
##      detached limbs, true 2-half ragdoll
##      waist bisection, and full-body catastrophic blast obliterations!
##   6. 100% world-space decoupled debris (WorldDebris) & blood (VisceralBloodSystem)

signal gore_event(title: String, detail: String)
signal status_changed(health: float, max_health: float, last_zone: String, alive: bool)

const SHADER_OUTER := preload("res://systems/visceral_gore/shaders/visceral_outer.gdshader")
const SHADER_MUSCLE := preload("res://systems/visceral_gore/shaders/visceral_muscle.gdshader")
const SHADER_ANATOMY := preload("res://systems/visceral_gore/shaders/visceral_anatomy.gdshader")
const SHADER_ANATOMY_MODEL := preload("res://systems/visceral_gore/shaders/visceral_anatomy_model.gdshader")

const MAX_WOUNDS := 48
## Rows of `wound_tex`: 0-3 are the oriented ellipsoid (layout in
## visceral_outer.gdshader); row 4 is (flesh depth 0-1 where 1 reaches the
## bone, edge rag 0-1, bruise reach in wound radii, dent in metres).
const WOUND_ROWS := 5
## Per damage kind: radius scale, flesh eroded per hit in metres, extra edge
## rag, bruise reach past the torn edge (wound radii), dent at full depth in
## metres, extra tear chance on a hit, the wound's stretch along / across the
## stroke, and the multiplier on the limb or head damage that counts toward a
## sever. Pierce is a rifle or SMG round, shred a shotgun pellet, blast grenade
## trauma, blade a machete cut, blunt a club.
const WOUND_KINDS := {
	&"pierce": {"radius": 1.0, "depth": 0.014, "rag": 0.0, "bruise": 0.5, "dent": 0.004, "tear": 0.0, "stretch": Vector2(1.0, 1.0), "sever": 1.0},
	&"shred": {"radius": 1.35, "depth": 0.008, "rag": 0.55, "bruise": 0.9, "dent": 0.006, "tear": 0.2, "stretch": Vector2(1.0, 1.0), "sever": 1.0},
	&"blast": {"radius": 1.6, "depth": 0.02, "rag": 0.8, "bruise": 1.6, "dent": 0.010, "tear": 0.0, "stretch": Vector2(1.0, 1.0), "sever": 1.0},
	&"blade": {"radius": 1.0, "depth": 0.03, "rag": 0.1, "bruise": 0.15, "dent": 0.002, "tear": 0.5, "stretch": Vector2(2.6, 0.38), "sever": 1.8},
	&"blunt": {"radius": 0.8, "depth": 0.005, "rag": 0.15, "bruise": 2.2, "dent": 0.012, "tear": 0.0, "stretch": Vector2(1.0, 1.0), "sever": 0.6},
	# A shotgun at arm's length: on the torso the pellets punch clean through.
	&"tunnel": {"radius": 1.25, "depth": 0.06, "rag": 0.7, "bruise": 1.0, "dent": 0.008, "tear": 0.0, "stretch": Vector2(1.0, 1.0), "sever": 1.3},
}
## Half-length in metres of a through wound's tube along its normal: enough to
## reach the far side of the torso from the entry.
const THROUGH_DEPTH := 0.42
## Whether a close shotgun blast opens a tube you can see the arena through.
## Off: the blast still tears a wide stage-3 hole, but the body behind it stays
## closed, so a wound never shows the background or the far side's anatomy.
const SEE_THROUGH_TUNNELS := false
const GROUP_VISCERAL_TARGET := &"visceral_target"

@export var display_name: String = "GUARD"
@export var max_health: float = 420.0
@export var patrol_enabled: bool = false
@export var patrol_points: Array[Vector3] = []
@export var walk_speed: float = 0.88
@export var face_player_range: float = 3.6
@export var idle_animation: StringName = &"guard/rifle_walk_to_stop"
@export var walk_animation: StringName = &"guard/standard_walk"
@export var seated_mode: bool = false
## Holds a single frame of the idle pose and ignores hit stagger, so damage can
## be inspected on a perfectly still body.
@export var freeze_pose: bool = false
## Damage dummy: takes every wound, amputation and head pop but never dies,
## never ragdolls, and never gets bisected or obliterated.
@export var no_collapse: bool = false
@export var model_scene: PackedScene
## Mounts the textured anatomy model (ribcage, gut, skull, brain, limb muscle and
## bone) inside the body in place of the procedural ribcage, spine, cranium and
## long bones. Off falls back to the procedural insides only.
@export var use_anatomy_model: bool = true
## A long gun carried in the right hand; dropped when that arm is lost or the
## body goes down. None leaves the hands empty.
@export var held_weapon: PackedScene

var blood_system: VisceralBloodSystem
var world_debris: Node3D
var player_ref: Node3D

var skeleton: Skeleton3D
var animation_player: AnimationPlayer
var ragdoll: VisceralRagdoll

var _spawn_transform: Transform3D
var _model_root: Node3D
var _partition: Dictionary = {}
var _inv_rests: Array[Transform3D] = []
var _zone_meshes: Dictionary = {}      # zone -> MeshInstance3D
var _zone_materials: Dictionary = {}   # zone -> Array[ShaderMaterial]
var _zone_damage: Dictionary = {}      # zone -> float
var _zone_hits: Dictionary = {}        # zone -> int
var _zone_severed: Dictionary = {}     # zone -> bool
var _zone_blood_stain: Dictionary = {} # zone -> float
var _zone_bone_idx: Dictionary = {}    # zone -> skeleton bone index, -1 if missing

var _muscle_mat_carve: ShaderMaterial
## The anatomy model's skinned parts, wounded along each round's track.
var _anatomy_model_mat: ShaderMaterial
var _muscle_mat_solid: ShaderMaterial
var _cavity_back_mat: ShaderMaterial
var _cross_section_mat: ShaderMaterial
var _neck_section_mat: ShaderMaterial
var _waist_section_mat: ShaderMaterial
var _fat_mat: ShaderMaterial
var _rib_mat: ShaderMaterial
var _bone_anchors: Dictionary = {}
var _lining_meshes: Dictionary = {}
var _flinch: VisceralFlinchModifier
var _bone_mat: ShaderMaterial
var _organ_mat: ShaderMaterial
var _brain_mat: ShaderMaterial
var _gut_mat: ShaderMaterial

var _muscle_nodes: Array[Dictionary] = []
var _anatomy_nodes: Dictionary = {}    # organ_key -> Dictionary
var _stump_nodes: Array[Node3D] = []
var _eviscerated_set: Dictionary = {}

var _wound_image: Image
var _wound_tex: ImageTexture
var _wounds: Array[Dictionary] = []
## Damage kind of the hit being applied; a key of WOUND_KINDS.
var _hit_kind: StringName = &"pierce"
var _zone_bind_aabb: Dictionary = {}  # zone -> AABB of its shell in bind space

var _health: float = 420.0
var _dead: bool = false
var _bisected: bool = false
var _obliterated: bool = false
var _patrol_idx: int = 0
var _stagger_time: float = 0.0
var _stagger_vel: Vector3 = Vector3.ZERO
var _heartbeat_t: float = 0.0
var _shader_time: float = 0.0
var _corpse_bleeder_started: bool = false
var _rng := RandomNumberGenerator.new()

## Damage thresholds per zone.
const ZONE_SEVER_THRESHOLD := {
	&"head": 110.0,
	&"left_forearm": 52.0,
	&"right_forearm": 52.0,
	&"left_upper_arm": 70.0,
	&"right_upper_arm": 70.0,
	&"left_shin": 56.0,
	&"right_shin": 56.0,
	&"left_thigh": 76.0,
	&"right_thigh": 76.0,
	&"upper_torso": 260.0, # triggers waist bisection when torso cavity is already opened
	&"lower_torso": 220.0,
}

const ZONE_MASS := {
	&"head": 4.2,
	&"left_forearm": 2.1,
	&"right_forearm": 2.1,
	&"left_upper_arm": 3.0,
	&"right_upper_arm": 3.0,
	&"left_shin": 4.2,
	&"right_shin": 4.2,
	&"left_thigh": 6.5,
	&"right_thigh": 6.5,
}


func _ready() -> void:
	add_to_group(GROUP_VISCERAL_TARGET)
	_rng.randomize()
	_spawn_transform = global_transform
	_init_wound_texture()
	_init_materials()
	_setup_model()
	reset_character()


func _process(delta: float) -> void:
	_flush_wounds()
	_heartbeat_t += delta
	_shader_time += delta
	if not _wounds.is_empty():
		for z in _zone_materials:
			for sm in (_zone_materials[z] as Array):
				(sm as ShaderMaterial).set_shader_parameter("u_time", _shader_time)
		_sync_wound_gravity()
	if ragdoll != null and ragdoll.is_active():
		ragdoll.sync_to_skeleton()
	_sync_anatomy_and_muscles()


func _physics_process(delta: float) -> void:
	if _obliterated:
		return
	if ragdoll != null:
		if not ragdoll.is_active():
			_tick_locomotion(delta)
		elif _crawl_time > 0.0:
			_tick_crawl(delta)
		ragdoll.sync_standing_hitboxes()


func get_health() -> float:
	return _health


func is_alive() -> bool:
	return not _dead


func reset_character() -> void:
	global_transform = _spawn_transform
	reset_physics_interpolation()
	_health = max_health
	_dead = false
	_bisected = false
	_set_wound_gating(true)
	_obliterated = false
	_corpse_bleeder_started = false
	_shader_time = 0.0
	_eviscerated_set.clear()
	_stagger_time = 0.0
	_stagger_vel = Vector3.ZERO
	_limping = false
	_crawl_time = 0.0
	if held_weapon != null and skeleton != null:
		_mount_weapon_when_posed()
	_clear_wounds()
	_clear_stumps()

	for z in VisceralMeshPartitioner.ZONES:
		_zone_damage[z] = 0.0
		_zone_hits[z] = 0
		_zone_severed[z] = false
		_zone_blood_stain[z] = 0.0
		if _zone_meshes.has(z):
			(_zone_meshes[z] as MeshInstance3D).visible = true
		_update_zone_blood_uniform(z, 0.0)

	# Keep solid muscle cores & internal organs hidden while intact so intact clothes
	# NEVER suffer any bleed-through or wasted draw cost; reveal per-zone on first wound!
	for entry in _muscle_nodes:
		entry["revealed"] = false
		var mi: MeshInstance3D = entry["mesh"]
		if is_instance_valid(mi):
			mi.visible = false
	for key in _anatomy_nodes:
		var entry: Dictionary = _anatomy_nodes[key]
		entry["eviscerated"] = false
		entry["revealed"] = false
		var mi: MeshInstance3D = entry["mesh"]
		if is_instance_valid(mi):
			mi.visible = false

	if skeleton != null:
		skeleton.reset_bone_poses()
	if animation_player != null:
		animation_player.stop()
		if animation_player.has_animation(idle_animation):
			animation_player.play(idle_animation)
			if seated_mode or freeze_pose:
				animation_player.seek(0.2, true)
				animation_player.pause()
	if ragdoll != null:
		ragdoll.setup(self, skeleton, animation_player)
	if _flinch != null:
		_flinch.clear_kicks()
		_flinch.active = true
	apply_gore_settings()
	_sync_anatomy_and_muscles()
	status_changed.emit(_health, max_health, "READY", true)


## Main ballistic entry point called by GoreProjectile via hitbox or ragdoll bone!
func apply_hit(
	hit_pos: Vector3,
	hit_normal: Vector3,
	shot_dir: Vector3,
	damage: float,
	impulse: float,
	zone: StringName,
	bone_short: String,
	kind: StringName = &"pierce"
) -> void:
	_hit_kind = kind if WOUND_KINDS.has(kind) else &"pierce"
	# Find the exit before the hit changes the body, so the spray knows whether
	# the round left it and where.
	var exit := _find_exit(hit_pos, shot_dir, damage, zone)
	_apply_hit_impl(hit_pos, hit_normal, shot_dir, damage, impulse, zone, bone_short, exit)
	_try_exit_wound(exit, shot_dir, damage)
	_hit_kind = &"pierce"
	_apply_flinch(hit_pos, shot_dir, damage, zone, bone_short)
	if no_collapse:
		# The dummy keeps every wound but always stays standing and alive.
		_dead = false
		_health = max_health
		_stagger_time = 0.0
		status_changed.emit(_health, max_health, "DUMMY · " + String(zone).replace("_", " ").to_upper(), true)


## Where a round with enough energy leaves the part it entered: cast back from
## beyond the body against the same zone's own hit shape. Returns {} when the
## round stays in the body. A shape of another zone or body on that line is
## skipped, so an arm shot never opens an exit wound on the torso behind it.
## Keys: position, normal, zone, bone_short.
func _find_exit(hit_pos: Vector3, shot_dir: Vector3, damage: float, entry_zone: StringName) -> Dictionary:
	if _obliterated or _zone_severed.get(entry_zone, false):
		return {}
	# A limb or skull is thin enough for a pistol round or a pellet to pass through;
	# a torso needs a rifle round.
	var is_torso := entry_zone == &"upper_torso" or entry_zone == &"lower_torso"
	if damage < (24.0 if is_torso else 12.0):
		return {}
	if not is_inside_tree():
		return {}
	var space := get_world_3d().direct_space_state
	if space == null:
		return {}
	var dir := shot_dir.normalized() if shot_dir.length_squared() > 0.0001 else Vector3.FORWARD
	var far := hit_pos + dir * 0.75
	var q := PhysicsRayQueryParameters3D.create(far, hit_pos + dir * 0.02, VisceralRagdoll.HITBOX_LAYER | VisceralRagdoll.RAGDOLL_LAYER)
	q.collide_with_areas = false
	var excluded: Array[RID] = []
	for _attempt in 6:
		q.exclude = excluded
		var res := space.intersect_ray(q)
		if res.is_empty():
			return {}
		var col: Object = res["collider"]
		if col != null and col.get("owner_char") == self and col.get("zone") == entry_zone:
			return {
				"position": res["position"],
				"normal": res["normal"],
				"zone": entry_zone,
				"bone_short": col.get("bone_short"),
			}
		excluded.append(res["rid"])
	return {}


## Opens the ragged exit wound `_find_exit` found, and keeps it bleeding. The
## exit spray itself comes from `VisceralBloodSystem.spawn_bullet_impact`.
func _try_exit_wound(exit: Dictionary, shot_dir: Vector3, damage: float) -> void:
	if exit.is_empty() or _obliterated:
		return
	var exit_zone: StringName = exit["zone"]
	if _zone_severed.get(exit_zone, false):
		return
	var dir := shot_dir.normalized() if shot_dir.length_squared() > 0.0001 else Vector3.FORWARD
	var exit_pos: Vector3 = exit["position"]
	var exit_nrm: Vector3 = exit["normal"]
	var exit_bone: String = exit["bone_short"]
	_reveal_zone_muscles(exit_zone)
	# Exit wounds tear wider and rawer than the entry, but stay a surface wound so
	# front and back holes never line up into a see-through tunnel. The shot
	# direction is reversed: the exit face looks along the round, not against it.
	var stage := _add_wound(exit_zone, exit_bone, exit_pos, exit_nrm, minf(damage * 1.3, 58.0), 1, -dir)
	if blood_system != null and is_instance_valid(blood_system):
		blood_system.spawn_bits(exit_pos, (dir + Vector3(0, 0.1, 0)).normalized(), 2 + stage, 2.5, 5.5)
		var anchor := _bone_anchor(exit_bone)
		if anchor != null:
			var local_off := anchor.global_transform.affine_inverse() * exit_pos
			blood_system.add_active_bleeder(anchor, local_off.limit_length(0.22), 9.0, 1.0, false)


func _apply_flinch(hit_pos: Vector3, shot_dir: Vector3, damage: float, zone: StringName, bone_short: String) -> void:
	if _flinch == null or not _flinch.active or skeleton == null or _obliterated:
		return
	if ragdoll != null and ragdoll.is_active():
		return
	var dir := shot_dir.normalized() if shot_dir.length_squared() > 0.0001 else Vector3.FORWARD
	var power := clampf(damage / 40.0, 0.6, 1.8)
	var chain: Array = []
	match zone:
		&"head":
			chain = [["Head", 0.32], ["Neck", 0.16], ["Spine2", 0.05]]
		&"upper_torso":
			chain = [["Spine2", 0.16], ["Spine1", 0.09], ["Spine", 0.05]]
		&"lower_torso":
			chain = [["Spine", 0.14], ["Hips", 0.05], ["Spine1", 0.06]]
		_:
			chain = [[bone_short, 0.38]]
	var skel_basis := skeleton.global_transform.basis
	for entry in chain:
		var b_idx := VisceralMeshPartitioner.find_bone_clean(skeleton, entry[0])
		if b_idx < 0:
			continue
		var bone_w := skeleton.global_transform * skeleton.get_bone_global_pose(b_idx)
		# Rotate the bone the way a push at the hit point would turn it about its joint.
		var axis_w := (hit_pos - bone_w.origin).cross(dir)
		if axis_w.length_squared() < 0.00001:
			axis_w = dir.cross(Vector3.UP)
		var local_axis := (skel_basis * skeleton.get_bone_global_pose(b_idx).basis).inverse() * axis_w.normalized()
		_flinch.kick(b_idx, local_axis, float(entry[1]) * power)


func _apply_hit_impl(
	hit_pos: Vector3,
	hit_normal: Vector3,
	shot_dir: Vector3,
	damage: float,
	impulse: float,
	zone: StringName,
	bone_short: String,
	exit: Dictionary = {}
) -> void:
	if _obliterated or _zone_severed.get(zone, false):
		return
	var dir := shot_dir.normalized() if shot_dir.length_squared() > 0.0001 else Vector3.FORWARD
	var nrm := hit_normal.normalized() if hit_normal.length_squared() > 0.0001 else -dir

	# Zone damage multipliers (headshots hurt brutally!).
	var mult := 1.0
	if zone == &"head":
		mult = 2.4
	elif zone == &"upper_torso" or zone == &"lower_torso":
		mult = 1.05
	else:
		mult = 0.92
	var applied := damage * mult

	var prev_z_dmg := float(_zone_damage.get(zone, 0.0))
	# A blade takes a limb or head off in fewer strokes; a club rarely does.
	var sever_mul := 1.0 if (zone == &"upper_torso" or zone == &"lower_torso") else float(WOUND_KINDS[_hit_kind]["sever"])
	var new_z_dmg := prev_z_dmg + applied * sever_mul
	_zone_damage[zone] = new_z_dmg
	var hits := int(_zone_hits.get(zone, 0)) + 1
	_zone_hits[zone] = hits
	_health = maxf(0.0, _health - applied)

	# Stain the hit zone garment with blood.
	var stain := minf(1.0, float(_zone_blood_stain.get(zone, 0.0)) + clampf(applied / 90.0, 0.14, 0.55))
	_zone_blood_stain[zone] = stain
	_update_zone_blood_uniform(zone, stain)

	# Record GPU bind-space progressive wound & reveal solid muscle core + 3D anatomy!
	_reveal_zone_muscles(zone)
	# Some rounds tear flesh instead of leaving a clean puncture. Chest shots do
	# this most often so the cavity actually opens.
	var tear := false
	if zone == &"upper_torso":
		tear = _rng.randf() < 0.48
	elif zone == &"lower_torso":
		tear = _rng.randf() < 0.30
	elif zone == &"head":
		tear = _rng.randf() < 0.14
	else:
		# Limbs tear open often enough that the muscle and bone under the
		# sleeve show; their caps keep the tears smaller than the torso's.
		tear = _rng.randf() < 0.36
	if not tear and _rng.randf() < float(WOUND_KINDS[_hit_kind]["tear"]):
		tear = true
	var stage := _add_wound(zone, bone_short, hit_pos, nrm, applied, 3, dir, tear)
	if tear:
		_spawn_impact_meat_chunk(hit_pos, nrm, dir, false)
	if stage >= 2 or applied >= 55.0 or ((zone == &"upper_torso" or zone == &"lower_torso") and new_z_dmg >= 75.0):
		_reveal_zone_anatomy(zone)

	# Directional entry mist + ballistic blood droplets + wall/floor exit streaks!
	if blood_system != null and is_instance_valid(blood_system):
		var exits := not exit.is_empty()
		var exit_pos: Vector3 = exit["position"] if exits else Vector3.INF
		blood_system.spawn_bullet_impact(hit_pos, nrm, dir, applied, stage, exits, exit_pos)
		# Attach a continuous dripping wound bleeder on Stage 2+ hits so wounded
		# guards actively leave blood drip trails as they walk or stumble!
		if stage >= 2:
			var anchor := _bone_anchor(bone_short)
			if anchor != null:
				var local_off := anchor.global_transform.affine_inverse() * hit_pos
				blood_system.add_active_bleeder(anchor, local_off.limit_length(0.20), 8.5, 0.8 + 0.35 * stage, false)

	# Stagger standing target slightly away from shot.
	if ragdoll != null and not ragdoll.is_active() and not seated_mode and not freeze_pose and not no_collapse:
		var flat := Vector3(dir.x, 0.0, dir.z)
		if flat.length_squared() > 0.0001:
			_stagger_vel = flat.normalized() * clampf(impulse * 0.22, 0.55, 2.0)
			_stagger_time = 0.26

	# 1) HEAD: lethal on first rifle hit, FULL WATERMELON HEAD EXPLOSION on heavy/2nd hit!
	if zone == &"head":
		# A club crushes the skull; only an edge or a round takes the head off at the neck.
		var neck_cut := _is_neck_level_hit(hit_pos) and damage < 80.0 and new_z_dmg < 130.0 and _hit_kind != &"blunt"
		if new_z_dmg >= float(ZONE_SEVER_THRESHOLD[&"head"]):
			_dead = true
			_health = 0.0
			_enter_ragdoll(bone_short, dir * clampf(impulse * 0.65, 3.0, 10.0), hit_pos)
			if neck_cut:
				_sever_zone(&"head", dir, impulse, false)
			else:
				_explode_head(hit_pos, dir, impulse)
			status_changed.emit(0.0, max_health, "HEAD", false)
			return
		elif new_z_dmg >= 55.0:
			_dead = true
			_health = 0.0
			_reveal_zone_anatomy(&"head")
			_enter_ragdoll(bone_short, dir * clampf(impulse * 0.72, 3.2, 11.0), hit_pos)
			gore_event.emit("LETHAL HEADSHOT", "Cranium breached — follow-up shot pops head")
			status_changed.emit(0.0, max_health, "HEAD", false)
			return

	# 2) LIMBS: instant 0ms pre-partitioned amputation (+ articulated 2-part limb)!
	if zone != &"upper_torso" and zone != &"lower_torso" and zone != &"head":
		var thresh := float(ZONE_SEVER_THRESHOLD.get(zone, 65.0))
		var is_leg := zone == &"left_thigh" or zone == &"right_thigh" or zone == &"left_shin" or zone == &"right_shin"
		var leg_side := 1.0 if (zone == &"left_thigh" or zone == &"left_shin") else -1.0
		# The dummy keeps its legs (wounds only) so it can stay believably upright.
		if new_z_dmg >= thresh and not (no_collapse and is_leg):
			var was_standing := not ragdoll.is_active()
			if is_leg and was_standing:
				_dead = true
				_enter_ragdoll(bone_short, dir * clampf(impulse * 0.45, 2.0, 6.5), hit_pos)
			# Losing a leg with the torso and head whole: they drag themselves on.
			if is_leg and was_standing and _health > 0.0:
				_crawl_time = CRAWL_SECONDS
				_crawl_pulse = 0.6
			# A limb that only just gave way hangs by skin and tendon for a moment.
			_hang_next_sever = new_z_dmg < thresh * 1.4 and _rng.randf() < HANG_CHANCE
			_sever_zone(zone, dir, impulse, true, hit_pos if _hit_kind != &"blunt" else Vector3.INF)
			_hang_next_sever = false
			if is_leg and was_standing and ragdoll.is_active():
				ragdoll.add_collapse_variety(&"leg", leg_side, dir)
			if _health <= 0.0:
				_dead = true
				_enter_ragdoll(bone_short, dir * clampf(impulse * 0.55, 2.5, 8.0), hit_pos)
			status_changed.emit(_health, max_health, String(zone).replace("_", " ").to_upper(), not _dead)
			return
		# A shredded leg can give out before it comes off: the knee buckles and they go down.
		# A club breaks the bone: one heavy blow buckles the knee every time.
		var bone_broken := _hit_kind == &"blunt" and new_z_dmg >= thresh * 0.5
		if is_leg and not no_collapse and not ragdoll.is_active() and (bone_broken or (hits >= 2 and new_z_dmg >= thresh * 0.6 and _rng.randf() < 0.55)):
			_dead = true
			_enter_ragdoll(bone_short, dir * clampf(impulse * 0.35, 1.5, 4.0), hit_pos)
			if ragdoll.is_active():
				ragdoll.add_collapse_variety(&"leg", leg_side, dir)
			gore_event.emit("LEG GAVE OUT", "Shattered leg buckled under the body")
			status_changed.emit(_health, max_health, String(zone).replace("_", " ").to_upper(), false)
			return
		if is_leg and new_z_dmg >= thresh * LIMP_AT and not _limping:
			_limping = true
			gore_event.emit("LIMPING", "Wounded leg drags")
		if hits >= 2:
			_spawn_impact_meat_chunk(hit_pos, nrm, dir, zone == &"head" and stage >= 2)

	# 3) TORSO: wounds tear into the cavity. A killing shot opens the chest or
	# belly in place — the body stays one ragdoll. Waist bisection is only the B key.
	if zone == &"upper_torso" or zone == &"lower_torso":
		if _health <= 0.0 and not _dead:
			_dead = true
			_enter_ragdoll(bone_short, dir * clampf(impulse * 0.65, 3.0, 9.5), hit_pos)
			_open_torso_cavity(zone, bone_short, hit_pos, nrm, dir, hits)
			status_changed.emit(0.0, max_health, "TORSO OPENED", false)
			return
		elif ragdoll.is_active():
			ragdoll.apply_bone_impulse(bone_short, dir * clampf(impulse * 0.48, 1.5, 7.5), hit_pos)

		# Eviscerate real internal organs once cavity is open!
		if stage >= 2 or hits >= 2:
			_eviscerate_torso(zone, bone_short, hit_pos, nrm, dir, hits, stage)

	if _health <= 0.0 and not _dead:
		_dead = true
		_enter_ragdoll(bone_short, dir * clampf(impulse * 0.6, 2.5, 9.0), hit_pos)
	elif ragdoll.is_active():
		ragdoll.apply_bone_impulse(bone_short, dir * clampf(impulse * 0.45, 1.5, 7.0), hit_pos)

	status_changed.emit(_health, max_health, String(zone).replace("_", " ").to_upper(), not _dead)


func _enter_ragdoll(bone_short: String, impulse_vec: Vector3, hit_pos: Vector3) -> void:
	if ragdoll == null or no_collapse:
		return
	_drop_weapon(impulse_vec * 0.15)
	if _flinch != null:
		_flinch.active = false
		_flinch.clear_kicks()
	if not ragdoll.is_active():
		ragdoll.activate(bone_short, impulse_vec, hit_pos)
		var push_dir := impulse_vec.normalized() if impulse_vec.length_squared() > 0.0001 else Vector3.FORWARD
		if bone_short == "Head" or bone_short == "Neck":
			ragdoll.add_collapse_variety(&"head", 0.0, push_dir)
		elif bone_short.begins_with("Spine") or bone_short == "Hips":
			ragdoll.add_collapse_variety(&"torso", 0.0, push_dir)
	elif impulse_vec.length_squared() > 0.0001:
		ragdoll.apply_bone_impulse(bone_short, impulse_vec, hit_pos)
	if not _corpse_bleeder_started and blood_system != null and is_instance_valid(blood_system):
		_corpse_bleeder_started = true
		var anchor := ragdoll.get_bone_body("Spine1")
		if anchor == null:
			anchor = ragdoll.get_bone_body("Hips")
		if anchor != null:
			blood_system.add_active_bleeder(anchor, Vector3.ZERO, 12.0, 1.35, true)


## Radial explosive blast handler called by GoreGrenade!
func apply_blast(center: Vector3, blast_damage: float, blast_radius: float) -> void:
	if _obliterated:
		return
	var torso_pos := ragdoll.bone_world_position("Spine1") if ragdoll != null else global_position + Vector3(0, 1.1, 0)
	var dist := torso_pos.distance_to(center)
	if dist > blast_radius:
		return
	var falloff := clampf(1.0 - dist / maxf(blast_radius, 0.1), 0.0, 1.0)
	var dir := (torso_pos - center).normalized()
	if dir.length_squared() < 0.0001:
		dir = Vector3.UP

	# Close-range grenade (< 2.8m) -> TOTAL CATASTROPHIC FULL-BODY OBLITERATION!
	if dist < 2.8 and blast_damage * falloff >= 145.0 and not no_collapse:
		explode_body(center, 1.15)
		return

	# Mid-range blast: knock into ragdoll, blow off blast-side limbs/head, bisect or spill guts!
	_dead = true
	_health = 0.0
	_enter_ragdoll("Spine1", (dir + Vector3(0, 0.45, 0)).normalized() * (11.0 * falloff), torso_pos)

	if blood_system != null and is_instance_valid(blood_system):
		blood_system.spawn_catastrophic_burst(torso_pos, 0.95 * falloff, dir)

	# Tear open torso + spill viscera/organs.
	_reveal_zone_muscles(&"upper_torso")
	_reveal_zone_muscles(&"lower_torso")
	_reveal_zone_anatomy(&"upper_torso")
	_reveal_zone_anatomy(&"lower_torso")
	_hit_kind = &"blast"
	_add_wound(&"upper_torso", "Spine2", torso_pos + Vector3(0, 0.12, 0), -dir, 95.0)
	_add_wound(&"lower_torso", "Spine", torso_pos - Vector3(0, 0.08, 0), -dir, 95.0)
	_hit_kind = &"pierce"
	for organ_key in ["Heart", "VisceraMass", "Rib"]:
		_pop_organ_out(organ_key, dir, 3.2 * falloff)

	# Sever blast-facing limbs!
	var limb_candidates: Array[StringName] = [&"left_upper_arm", &"right_upper_arm", &"left_shin", &"right_shin"]
	for lz in limb_candidates:
		if _zone_severed.get(lz, false):
			continue
		var bone_key := _primary_bone_for_zone(lz)
		var lpos := ragdoll.bone_world_position(bone_key)
		if lpos.distance_to(center) < blast_radius * 0.62:
			_sever_zone(lz, (lpos - center).normalized(), 9.0 * falloff, true)

	if falloff > 0.52 and not _bisected and not no_collapse:
		bisect_at_waist(dir)
	elif falloff > 0.42 and not _zone_severed.get(&"head", false):
		_explode_head(ragdoll.bone_world_position("Head"), dir, 9.5)

	gore_event.emit("BLAST TRAUMA", "Shrapnel dismemberment & evisceration")
	if no_collapse:
		_dead = false
		_health = max_health
		status_changed.emit(_health, max_health, "DUMMY · BLASTED", true)
		return
	status_changed.emit(0.0, max_health, "BLASTED", false)


## Splits the character cleanly in half at the waist into TWO independent
## articulated ragdolls with wet spine cross-sections!
func bisect_at_waist(push_dir: Vector3 = Vector3.FORWARD) -> void:
	if _bisected or _obliterated or no_collapse:
		return
	_bisected = true
	_set_wound_gating(false)
	_set_zone_interior(&"upper_torso", true, true)
	_set_zone_interior(&"lower_torso", true, true)
	_reveal_zone_muscles(&"upper_torso")
	_reveal_zone_muscles(&"lower_torso")
	_dead = true
	_health = 0.0
	var dir := push_dir.normalized() if push_dir.length_squared() > 0.0001 else Vector3.FORWARD

	if ragdoll != null:
		ragdoll.bisect_waist(dir)
		if blood_system != null and is_instance_valid(blood_system):
			var up_b := ragdoll.get_bone_body("Spine1")
			var lo_b := ragdoll.get_bone_body("Hips")
			if up_b != null:
				blood_system.add_active_bleeder(up_b, Vector3.ZERO, 12.0, 1.4, true)
			if lo_b != null:
				blood_system.add_active_bleeder(lo_b, Vector3.ZERO, 12.0, 1.2, true)

	# Reveal waist anatomical cross-sections on BOTH halves (`Spine` top & `Spine1` bottom)!
	var waist_pos := ragdoll.bone_world_position("Spine1") if ragdoll != null else global_position + Vector3(0, 1.15, 0)
	_attach_stump_on_bone("Spine", Vector3.UP, 0.112, true, true, 1.35, Vector3.ZERO, 2)
	_attach_stump_on_bone("Spine1", Vector3.DOWN, 0.112, true, true, 1.25, Vector3.ZERO, 2)

	# Pop loose viscera + liver + wet meat chunks out of the split waist!
	_pop_organ_out("VisceraMass", (dir + Vector3(0, 0.3, 0)).normalized(), 2.2)
	_pop_organ_out("Liver", (dir + Vector3(-0.4, 0.4, 0)).normalized(), 2.4)
	for i in 4:
		_spawn_impact_meat_chunk(waist_pos, Vector3.UP, dir, true)

	if blood_system != null and is_instance_valid(blood_system):
		blood_system.spawn_catastrophic_burst(waist_pos, 1.05, dir)

	gore_event.emit("WAIST BISECTED", "Split into 2 independent ragdoll halves + trailing viscera")
	status_changed.emit(0.0, max_health, "BISECTED", false)


## Full catastrophic gib obliteration (close Frag Grenade or `G` key)!
func explode_body(origin: Vector3 = Vector3.ZERO, power: float = 1.0) -> void:
	if _obliterated or no_collapse:
		return
	var center := ragdoll.bone_world_position("Spine1") if ragdoll != null else global_position + Vector3(0, 1.1, 0)
	var blast_from := origin if origin != Vector3.ZERO else center - Vector3(0, 0.25, 0)
	_obliterated = true
	_dead = true
	_health = 0.0

	# Snapshot current skeleton poses BEFORE hiding everything so every flying
	# limb launches from its exact real pose!
	var poses := _capture_current_poses()

	# 1) Explode head into skull shards + brain chunks.
	if not _zone_severed.get(&"head", false):
		var hpos := ragdoll.bone_world_position("Head") if ragdoll != null else center + Vector3(0, 0.5, 0)
		_spawn_head_explosion_debris(hpos, (hpos - blast_from).normalized(), 5.5 * power)

	# 2) Launch every remaining outer limb zone as independent world-space gibs!
	var detach_list: Array[StringName] = [
		&"left_upper_arm", &"left_forearm", &"right_upper_arm", &"right_forearm",
		&"left_thigh", &"left_shin", &"right_thigh", &"right_shin",
	]
	for z in detach_list:
		if _zone_severed.get(z, false):
			continue
		_zone_severed[z] = true
		var baked := VisceralMeshPartitioner.bake_posed_gib(
			_partition, z, skeleton, poses, _inv_rests, _cross_section_mat
		)
		if not baked.is_empty() and _debris_parent() != null:
			var c: Vector3 = baked["centroid"]
			var out := (c - blast_from)
			out = (out.normalized() + Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf_range(0.45, 0.95), _rng.randf_range(-0.3, 0.3))).normalized()
			var spd := _rng.randf_range(2.6, 5.2) * power
			var limb_gib := VisceralGib.create_from_baked_zone(
				_debris_parent(),
				baked,
				out * spd,
				Vector3(_rng.randf_range(-9, 9), _rng.randf_range(-9, 9), _rng.randf_range(-9, 9)),
				float(ZONE_MASS.get(z, 3.0)),
				&"limb",
				blood_system,
				_bone_mat,
				_brain_mat
			)
			# Randomly shred some limbs into extra pieces along a random cut.
			if limb_gib != null and _rng.randf() < 0.5 * clampf(power, 0.5, 1.5):
				limb_gib.call_deferred("slice_at", c + Vector3(_rng.randf_range(-0.05, 0.05), _rng.randf_range(-0.05, 0.05), _rng.randf_range(-0.05, 0.05)), out, 6.0)

	# 3) Eject ALL internal organs, ribs, vertebrae, dangling intestines & wet meat slabs!
	for organ_key in ["Heart", "LeftLung", "RightLung", "Liver", "VisceraMass", "Stomach", "Spleen", "KidneyL", "KidneyR"]:
		if not _eviscerated_set.has(organ_key):
			var rdir := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0.35, 1.0), _rng.randf_range(-1, 1)).normalized()
			_pop_organ_out(organ_key, rdir, _rng.randf_range(2.4, 4.6) * power, center + rdir * 0.08)
	if _debris_parent() != null:
		for i in 6:
			var rdir := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0.4, 1.1), _rng.randf_range(-1, 1)).normalized()
			VisceralGib.create_simple(
				_debris_parent(), VisceralAnatomyMeshes.single_rib(), _bone_mat,
				center + rdir * 0.10, rdir * _rng.randf_range(2.8, 5.4) * power,
				0.18, &"bone", blood_system
			)
		for i in 3:
			var rdir := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0.4, 1.0), _rng.randf_range(-1, 1)).normalized()
			VisceralGib.create_simple(
				_debris_parent(), VisceralAnatomyMeshes.vertebra(), _bone_mat,
				center + rdir * 0.08, rdir * _rng.randf_range(2.2, 4.4) * power,
				0.22, &"bone", blood_system
			)
		for i in 2:
			var rdir := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0.2, 0.8), _rng.randf_range(-1, 1)).normalized()
			VisceralGib.create_simple(
				_debris_parent(), VisceralAnatomyMeshes.flat_bone_shard(i), _bone_mat,
				center + Vector3(0, -0.15, 0) + rdir * 0.08, rdir * _rng.randf_range(2.0, 4.0) * power,
				0.25, &"bone", blood_system
			)
		for i in 8:
			var rdir := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0.35, 1.15), _rng.randf_range(-1, 1)).normalized()
			VisceralGib.create_simple(
				_debris_parent(), VisceralAnatomyMeshes.meat_slab(i), _muscle_mat_solid,
				center + rdir * 0.12, rdir * _rng.randf_range(2.2, 5.5) * power,
				0.30, &"chunk", blood_system
			)
		for i in 6:
			var rdir := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0.35, 1.2), _rng.randf_range(-1, 1)).normalized()
			VisceralGib.create_simple(
				_debris_parent(), VisceralAnatomyMeshes.muscle_strip(i), _muscle_mat_solid,
				center + rdir * 0.12, rdir * _rng.randf_range(2.4, 5.8) * power,
				0.14, &"chunk", blood_system
			)
		for i in 5:
			var rdir := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0.3, 1.0), _rng.randf_range(-1, 1)).normalized()
			VisceralGib.create_simple(
				_debris_parent(), VisceralAnatomyMeshes.fat_chunk(i), _fat_mat,
				center + rdir * 0.10, rdir * _rng.randf_range(2.0, 4.8) * power,
				0.10, &"chunk", blood_system
			)
		# Two loose intestine ropes tumbling out in different directions.
		var g_dir := Vector3(_rng.randf_range(-1, 1), 0.2, _rng.randf_range(-1, 1)).normalized()
		VisceralGib.spawn_intestine_chain(_debris_parent(), null, center, g_dir, _gut_mat, blood_system, 6)
		VisceralGib.spawn_intestine_chain(_debris_parent(), null, center - Vector3(0, 0.1, 0), -g_dir, _gut_mat, blood_system, 5)

	# 4) Hide all remaining character meshes, anatomy, stumps & clear ragdoll!
	for z in _zone_meshes:
		(_zone_meshes[z] as MeshInstance3D).visible = false
		_zone_severed[z] = true
	for entry in _muscle_nodes:
		var mi: MeshInstance3D = entry["mesh"]
		if is_instance_valid(mi):
			mi.visible = false
	for k in _anatomy_nodes:
		var mi: MeshInstance3D = _anatomy_nodes[k]["mesh"]
		if is_instance_valid(mi):
			mi.visible = false
	_clear_stumps()
	if ragdoll != null:
		ragdoll.clear()

	if blood_system != null and is_instance_valid(blood_system):
		blood_system.spawn_catastrophic_burst(center, 1.55 * power, Vector3.UP)

	gore_event.emit("OBLITERATED", "Full-body explosive gib burst — all organs & limbs ejected")
	status_changed.emit(0.0, max_health, "OBLITERATED", false)


## Watermelon head explosion: skull shards + brain chunks + crimson mist + neck geyser!
func _explode_head(hit_pos: Vector3, shot_dir: Vector3, impulse: float) -> void:
	if _zone_severed.get(&"head", false):
		return
	_zone_severed[&"head"] = true
	_open_parent_interior(&"head")
	if _zone_meshes.has(&"head"):
		(_zone_meshes[&"head"] as MeshInstance3D).visible = false
	_hide_anatomy_for_zone(&"head")
	_hide_muscles_for_zone(&"head")

	var head_pos := ragdoll.bone_world_position("Head") if ragdoll != null else hit_pos
	if ragdoll != null:
		ragdoll.remove_zone(&"head")

	# Wet neck stump + jagged cervical spine + vertical pulsing arterial geyser!
	_attach_stump_on_bone("Spine2", Vector3.UP, 0.060, true, true, 1.35, Vector3(0.0, 0.135, -0.008), 1)

	_spawn_head_explosion_debris(head_pos, shot_dir, clampf(impulse * 0.45, 2.8, 5.2))
	if blood_system != null and is_instance_valid(blood_system):
		blood_system.spawn_catastrophic_burst(head_pos, 0.95, shot_dir)
		var cone_dir := (shot_dir.normalized() + Vector3.UP * 0.35).normalized()
		blood_system.spawn_directional_spray(head_pos, cone_dir, 420, 4.0, 12.5, 0.42, 1.25)
		_add_neck_bleeder()

	gore_event.emit("HEAD OBLITERATED", "Skull shattered + brain matter ejected + arterial geyser")


func _add_neck_bleeder() -> void:
	if ragdoll == null or blood_system == null or not is_instance_valid(blood_system):
		return
	var neck_body := ragdoll.get_bone_body("Spine2")
	if neck_body != null:
		blood_system.add_active_bleeder(neck_body, Vector3(0.0, 0.10, 0.0), 14.0, 1.15, true)


func _spawn_head_explosion_debris(head_pos: Vector3, shot_dir: Vector3, speed: float) -> void:
	var parent := _debris_parent()
	if parent == null:
		return
	var dir := shot_dir.normalized() if shot_dir.length_squared() > 0.0001 else Vector3.UP
	for i in 5:
		var spread := Vector3(_rng.randf_range(-0.85, 0.85), _rng.randf_range(0.35, 1.15), _rng.randf_range(-0.85, 0.85))
		var v := (dir * 0.55 + spread).normalized() * _rng.randf_range(speed * 0.7, speed * 1.25)
		VisceralGib.create_simple(
			parent, VisceralAnatomyMeshes.skull_shard(i), _bone_mat,
			head_pos + spread * 0.05, v, 0.16, &"skull_shard", blood_system
		)
	for i in 4:
		var spread := Vector3(_rng.randf_range(-0.75, 0.75), _rng.randf_range(0.25, 0.95), _rng.randf_range(-0.75, 0.75))
		var v := (dir * 0.45 + spread).normalized() * _rng.randf_range(speed * 0.5, speed * 0.95)
		VisceralGib.create_simple(
			parent, VisceralAnatomyMeshes.brain_chunk(i), _brain_mat,
			head_pos + spread * 0.04, v, 0.22, &"brain", blood_system
		)
	for i in 3:
		var spread := Vector3(_rng.randf_range(-0.7, 0.7), _rng.randf_range(0.2, 0.9), _rng.randf_range(-0.7, 0.7))
		var v := (dir * 0.4 + spread).normalized() * _rng.randf_range(speed * 0.45, speed * 0.85)
		VisceralGib.create_simple(
			parent, VisceralAnatomyMeshes.meat_slab(i), _muscle_mat_solid,
			head_pos + spread * 0.04, v, 0.28, &"chunk", blood_system
		)


## Instant 0ms pre-partitioned sever! If detaching an upper limb whose lower
## segment is still attached, spawns a TRUE 2-part articulated hinged limb!
## `hit_world` is where the blow landed; inside the middle of a limb segment the
## limb comes off there (the near part stays on the body), otherwise at the joint.
func _sever_zone(zone: StringName, shot_dir: Vector3, impulse: float, with_bone_stub: bool, hit_world: Vector3 = Vector3.INF) -> void:
	if _zone_severed.get(zone, false):
		return
	var poses := _capture_current_poses()

	# Check if a child limb segment (e.g., forearm on upper arm, shin on thigh) is also attached!
	var child_zones: Array[StringName] = []
	for cz in VisceralMeshPartitioner.ZONE_CHILDREN.get(zone, []):
		if not _zone_severed.get(cz, false):
			child_zones.append(cz)

	var parent_debris := _debris_parent()
	var launch_dir := (shot_dir.normalized() * 0.65 + Vector3(_rng.randf_range(-0.25, 0.25), 0.35, _rng.randf_range(-0.25, 0.25))).normalized()
	var launch_spd := clampf(1.5 + impulse * 0.14, 1.5, 3.2)

	if zone == &"right_forearm" or zone == &"right_upper_arm" or zone == &"upper_torso":
		_drop_weapon(shot_dir.normalized() * 0.8)
	# Hide primary zone + bake its independent world-space gib!
	_zone_severed[zone] = true
	_open_parent_interior(zone)
	if _zone_meshes.has(zone):
		(_zone_meshes[zone] as MeshInstance3D).visible = false
	_hide_anatomy_for_zone(zone)
	_hide_muscles_for_zone(zone)
	var vel_info := ragdoll.remove_zone(zone) if ragdoll != null else {}
	var base_vel: Vector3 = vel_info.get("linear_velocity", Vector3.ZERO)

	var primary_gib: VisceralGib = null
	var mid_cut: Dictionary = {}
	if parent_debris != null:
		var baked := VisceralMeshPartitioner.bake_posed_gib(
			_partition, zone, skeleton, poses, _inv_rests, _neck_section_mat if zone == &"head" else _cross_section_mat
		)
		if not baked.is_empty() and hit_world.is_finite():
			mid_cut = _split_baked_at_hit(zone, baked, hit_world, shot_dir, poses)
			if not mid_cut.is_empty():
				baked = mid_cut["distal"]
		if not baked.is_empty():
			var kind := &"head" if zone == &"head" else &"limb"
			primary_gib = VisceralGib.create_from_baked_zone(
				parent_debris,
				baked,
				base_vel + launch_dir * launch_spd,
				Vector3(_rng.randf_range(-4.5, 4.5), _rng.randf_range(-4.5, 4.5), _rng.randf_range(-4.5, 4.5)),
				float(ZONE_MASS.get(zone, 3.0)),
				kind,
				blood_system,
				_bone_mat,
				_brain_mat
			)

	if _hang_next_sever and primary_gib != null and zone != &"head":
		_hang_gib_from_stump(primary_gib, zone, mid_cut, poses, base_vel)

	# Also detach attached distal child zone (forearm/shin) and HINGE it to the upper limb!
	for cz in child_zones:
		_zone_severed[cz] = true
		if _zone_meshes.has(cz):
			(_zone_meshes[cz] as MeshInstance3D).visible = false
		_hide_anatomy_for_zone(cz)
		_hide_muscles_for_zone(cz)
		if ragdoll != null:
			ragdoll.remove_zone(cz)
		if parent_debris != null:
			var baked_c := VisceralMeshPartitioner.bake_posed_gib(
				_partition, cz, skeleton, poses, _inv_rests, _cross_section_mat
			)
			if not baked_c.is_empty():
				var child_gib := VisceralGib.create_from_baked_zone(
					parent_debris,
					baked_c,
					base_vel + launch_dir * (launch_spd * 1.05),
					Vector3(_rng.randf_range(-3.5, 3.5), _rng.randf_range(-3.5, 3.5), _rng.randf_range(-3.5, 3.5)),
					float(ZONE_MASS.get(cz, 2.2)),
					&"limb",
					blood_system,
					_bone_mat,
					_brain_mat
				)
				if primary_gib != null and child_gib != null and baked_c.has("cap_world_pos"):
					var hinge := Generic6DOFJoint3D.new()
					hinge.name = "LimbHinge_" + String(cz)
					hinge.top_level = true
					parent_debris.add_child(hinge)
					hinge.global_position = baked_c["cap_world_pos"]
					hinge.node_a = primary_gib.get_path()
					hinge.node_b = child_gib.get_path()
					var sw := deg_to_rad(56.0)
					var tw := deg_to_rad(25.0)
					hinge.set_param_x(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, -sw)
					hinge.set_param_x(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, sw)
					hinge.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, -tw)
					hinge.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, tw)
					hinge.set_param_z(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, -sw)
					hinge.set_param_z(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, sw)
					hinge.exclude_nodes_from_collision = true
					primary_gib.break_joint = hinge
					primary_gib.partner_gib = child_gib
					child_gib.break_joint = hinge
					child_gib.partner_gib = primary_gib

	# Seat recessed wet meat socket + jagged bone stub + arterial jet on the parent bone!
	var cut_info: Dictionary = _partition.get("zone_cut_planes", {}).get(zone, {})
	if not mid_cut.is_empty():
		_attach_mid_cut_stump(mid_cut, with_bone_stub, poses, launch_dir)
	elif not cut_info.is_empty():
		var p_idx := int(cut_info["parent_bone"])
		var p_short := VisceralMeshPartitioner._strip_prefix(skeleton.get_bone_name(p_idx))
		var p_rest := skeleton.get_bone_global_rest(p_idx)
		var local_pos := p_rest.affine_inverse() * (cut_info["origin"] as Vector3)
		var local_nrm := (p_rest.basis.inverse() * (cut_info["normal"] as Vector3)).normalized()
		# Oversize the socket so it seals the garment hole (partition radius alone
		# leaves a hollow collar of see-through mesh around the stump).
		var rad := float(cut_info.get("radius", 0.055)) * 1.45
		_attach_stump_on_bone(p_short, local_nrm, rad, with_bone_stub, true, 1.0, local_pos, 1 if zone == &"head" else 0)
		if zone == &"head":
			_add_neck_bleeder()
		var cut_world := skeleton.global_transform * (poses[p_idx] * local_pos)
		if blood_system != null and is_instance_valid(blood_system):
			blood_system.spawn_catastrophic_burst(cut_world, 0.55, launch_dir)

	var label := String(zone).replace("_", " ").to_upper()
	gore_event.emit(label + " SEVERED", "Detached cleanly into independent world physics")


## Walk clip once a leg is badly hurt (and the speed it limps at).
const LIMP_ANIMATION := &"guard/injured_walk"
const LIMP_SPEED_SCALE := 0.55
## A leg this damaged (share of its sever threshold) makes the guard limp.
const LIMP_AT := 0.35
## Seconds a guard who lost a leg keeps dragging itself before it stops.
const CRAWL_SECONDS := 9.0
## Bodies hauled forward on each crawl pulse.
const CRAWL_HAUL := ["Hips", "Spine", "Spine1", "Spine2", "Neck", "Head", "LeftShoulder", "RightShoulder", "LeftArm", "RightArm"]
## Seconds of pull after each reach, and its strength in m/s² (floor friction
## is about 9).
const CRAWL_HAUL_SECONDS := 0.38
const CRAWL_PULL := 15.0
var _crawl_haul := 0.0
var _crawl_dir := Vector3.ZERO
var _crawl_vigour := 1.0
var _wound_tex_dirty := false
var _wound_uniforms_dirty := false
var _limping := false
var _held: VisceralHeldWeapon
var _crawl_time := 0.0
var _crawl_pulse := 0.0


## Share of limb severs that leave the part hanging by tissue first.
const HANG_CHANCE := 0.7
## Seconds a hanging limb holds before the last tissue tears, unless shot or yanked.
const HANG_SECONDS := Vector2(1.6, 4.2)
var _hang_next_sever := false


## The bone at the far end of each limb segment, for placing a cut along it.
const ZONE_DISTAL_BONE := {
	&"left_upper_arm": "LeftForeArm",
	&"left_forearm": "LeftHand",
	&"right_upper_arm": "RightForeArm",
	&"right_forearm": "RightHand",
	&"left_thigh": "LeftLeg",
	&"left_shin": "LeftFoot",
	&"right_thigh": "RightLeg",
	&"right_shin": "RightFoot",
}
## A hit this far along a segment (0 at its joint, 1 at the next) cuts there;
## outside it the limb comes off at the joint as before.
const MID_CUT_RANGE := Vector2(0.2, 0.86)


## Splits a baked limb at the hit. Returns {} when the hit is near a joint or the
## slice fails; otherwise "distal" (a baked dict for the flying part), "near_mesh"
## and "near_center" (the part that stays, in world space), the cut "point",
## "normal" (pointing down the limb), "radius" and the "parent_bone" it hangs on.
func _split_baked_at_hit(
	zone: StringName, baked: Dictionary, hit_world: Vector3, shot_dir: Vector3, poses: Array[Transform3D]
) -> Dictionary:
	if not ZONE_DISTAL_BONE.has(zone):
		return {}
	var cut_info: Dictionary = _partition.get("zone_cut_planes", {}).get(zone, {})
	if cut_info.is_empty():
		return {}
	var root_idx := int(cut_info.get("child_bone", -1))
	var tip_idx := VisceralMeshPartitioner.find_bone_clean(skeleton, ZONE_DISTAL_BONE[zone])
	if root_idx < 0 or tip_idx < 0:
		return {}
	var skel := skeleton.global_transform
	var a := skel * poses[root_idx].origin
	var b := skel * poses[tip_idx].origin
	var seg := b - a
	var seg_len2 := seg.length_squared()
	if seg_len2 < 0.0004:
		return {}
	var t := (hit_world - a).dot(seg) / seg_len2
	if t < MID_CUT_RANGE.x or t > MID_CUT_RANGE.y:
		return {}
	var axis := seg.normalized()
	var point := a + seg * t
	# An edge or a round crossing the limb at a slant leaves a slanted face.
	var across := shot_dir - axis * shot_dir.dot(axis)
	var normal := axis
	if across.length_squared() > 0.0001:
		normal = (axis + across.normalized() * _rng.randf_range(0.12, 0.38)).normalized()
	var centroid: Vector3 = baked["centroid"]
	var res := VisceralMeshSlicer.slice(baked["mesh"], point - centroid, normal, _cross_section_mat)
	if res.is_empty():
		return {}
	var distal := {
		"mesh": res["pos_mesh"],
		"centroid": centroid + (res["pos_centroid"] as Vector3),
		"collision_points": res["pos_points"],
		"cap_world_pos": point,
		"cap_world_normal": -normal,
		"cap_radius": float(res["cap_radius"]),
	}
	return {
		"distal": distal,
		"near_mesh": res["neg_mesh"],
		"near_center": centroid + (res["neg_centroid"] as Vector3),
		"point": point,
		"normal": normal,
		"radius": float(res["cap_radius"]),
		"parent_bone": int(cut_info["parent_bone"]),
	}


## Pins a just-severed limb to the stump by its cut end: it dangles and swings
## with the body until the hang times out or the limb is shot.
func _hang_gib_from_stump(gib: VisceralGib, zone: StringName, mid_cut: Dictionary, poses: Array[Transform3D], base_vel: Vector3) -> void:
	var cut_point := gib.global_position
	var p_idx := -1
	if not mid_cut.is_empty():
		cut_point = mid_cut["point"]
		p_idx = int(mid_cut["parent_bone"])
	else:
		var cut_info: Dictionary = _partition.get("zone_cut_planes", {}).get(zone, {})
		if cut_info.is_empty():
			return
		p_idx = int(cut_info["parent_bone"])
		var p_rest := skeleton.get_bone_global_rest(p_idx)
		cut_point = skeleton.global_transform * (poses[p_idx] * (p_rest.affine_inverse() * (cut_info["origin"] as Vector3)))
	var ba := BoneAttachment3D.new()
	ba.name = "VisceralHang_" + String(zone)
	ba.bone_name = skeleton.get_bone_name(p_idx)
	skeleton.add_child(ba)
	ba.transform = skeleton.get_bone_global_pose(p_idx)
	_stump_nodes.append(ba)
	# A shapeless kinematic body that rides the stump; the limb is pinned to it.
	var anchor := AnimatableBody3D.new()
	anchor.name = "HangAnchor"
	anchor.collision_layer = 0
	anchor.collision_mask = 0
	anchor.sync_to_physics = false
	ba.add_child(anchor)
	anchor.transform = (skeleton.global_transform * poses[p_idx]).affine_inverse() * Transform3D(Basis.IDENTITY, cut_point)
	var pin := PinJoint3D.new()
	pin.name = "HangPin_" + String(zone)
	pin.top_level = true
	_debris_parent().add_child(pin)
	pin.global_position = cut_point
	pin.node_a = anchor.get_path()
	pin.node_b = gib.get_path()
	pin.exclude_nodes_from_collision = true
	_stump_nodes.append(pin)
	gib.break_joint = pin
	gib.hang_seconds = _rng.randf_range(HANG_SECONDS.x, HANG_SECONDS.y)
	gib.hold_without_collision(gib.hang_seconds + 0.2)
	# It sags off the stump instead of flying.
	gib.linear_velocity = base_vel * 0.5 + Vector3.DOWN * 0.3
	gib.angular_velocity = gib.angular_velocity * 0.25
	gore_event.emit(String(zone).replace("_", " ").to_upper() + " HANGING", "Held by skin and tendon")


## Hangs the near half of a mid-limb cut on the parent bone, so the stump ends
## where the hit landed, and seats the wet bone end and the bleeder at that face.
func _attach_mid_cut_stump(mid_cut: Dictionary, with_bone_stub: bool, poses: Array[Transform3D], launch_dir: Vector3) -> void:
	var p_idx := int(mid_cut["parent_bone"])
	var p_short := VisceralMeshPartitioner._strip_prefix(skeleton.get_bone_name(p_idx))
	var bone_world := skeleton.global_transform * poses[p_idx]
	var to_bone := bone_world.affine_inverse()
	var ba := BoneAttachment3D.new()
	ba.name = "VisceralCutLimb_" + p_short
	ba.bone_name = skeleton.get_bone_name(p_idx)
	skeleton.add_child(ba)
	ba.transform = skeleton.get_bone_global_pose(p_idx)
	_stump_nodes.append(ba)
	var near := MeshInstance3D.new()
	near.name = "NearPart"
	near.mesh = mid_cut["near_mesh"]
	near.extra_cull_margin = 2.0
	near.transform = to_bone * Transform3D(Basis.IDENTITY, mid_cut["near_center"])
	ba.add_child(near)
	var point: Vector3 = mid_cut["point"]
	var local_pos := to_bone * point
	var local_nrm := (to_bone.basis * (mid_cut["normal"] as Vector3)).normalized()
	_attach_stump_on_bone(p_short, local_nrm, float(mid_cut["radius"]) * 1.05, with_bone_stub, true, 1.0, local_pos, 0)
	if blood_system != null and is_instance_valid(blood_system):
		blood_system.spawn_catastrophic_burst(point, 0.45, launch_dir)


## Killing torso shot: rip the wall open over the hit so ribs and organs show,
## and spill guts from a belly hit. The spine stays attached.
func _open_torso_cavity(
	zone: StringName,
	bone_short: String,
	hit_pos: Vector3,
	hit_normal: Vector3,
	shot_dir: Vector3,
	hits: int
) -> void:
	_set_zone_interior(&"upper_torso", true, true)
	_set_zone_interior(&"lower_torso", true, true)
	_reveal_zone_muscles(&"upper_torso")
	_reveal_zone_muscles(&"lower_torso")
	_reveal_zone_anatomy(&"upper_torso")
	_reveal_zone_anatomy(&"lower_torso")
	_blow_open_wound(zone)
	var side := hit_normal.cross(Vector3.UP)
	if side.length_squared() < 0.0001:
		side = Vector3.RIGHT
	side = side.normalized()
	_add_wound(zone, bone_short, hit_pos + side * 0.055, hit_normal, 80.0, 3, shot_dir, true)
	_add_wound(zone, bone_short, hit_pos - side * 0.04 + Vector3.UP * 0.03, hit_normal, 70.0, 3, shot_dir, true)
	_spawn_impact_meat_chunk(hit_pos, hit_normal, shot_dir, true)
	_spawn_impact_meat_chunk(hit_pos + side * 0.04, hit_normal, shot_dir, false)
	_eviscerate_torso(zone, bone_short, hit_pos, hit_normal, shot_dir, maxi(hits, 3), 3)
	var where := "Chest" if zone == &"upper_torso" else "Belly"
	gore_event.emit(where.to_upper() + " OPENED", "Cavity torn open — body stayed in one piece")


func _blow_open_wound(zone: StringName) -> void:
	var idx := -1
	for i in range(_wounds.size() - 1, -1, -1):
		if _wounds[i]["zone"] == zone:
			idx = i
			break
	if idx < 0:
		return
	var w: Dictionary = _wounds[idx]
	w["stage"] = 3
	w["max_stage"] = 3
	w["inner_ratio"] = 0.82
	var max_r := _max_wound_radii(zone)
	w["radii"] = Vector3(max_r.x * 0.92, max_r.y * 0.88, max_r.z * 0.96)
	w["soak_len"] = maxf(float(w["soak_len"]), 0.24)
	_upload_wound_slot(idx, w)
	_sync_wound_uniforms()


func _eviscerate_torso(
	zone: StringName,
	bone_short: String,
	hit_pos: Vector3,
	hit_normal: Vector3,
	shot_dir: Vector3,
	hits: int,
	stage: int
) -> void:
	# Ordinary shots never throw loose organs, ribs or vertebrae: those are
	# separate procedural meshes, not the anatomy model the wound shows, and
	# read as props popping out of an intact body. Only the full explosion
	# (explode_body) ejects them. The impact meat chunk is spawned by the
	# caller, so this adds nothing beyond marking the cavity as worked.
	if hits >= 3 or stage >= 3:
		_eviscerated_set["Opened_" + String(zone)] = true


func _pop_organ_out(
	organ_key: String, out_dir: Vector3, speed: float, fallback_pos: Vector3 = Vector3.ZERO
) -> void:
	var parent := _debris_parent()
	if parent == null:
		return
	var spawn_pos := fallback_pos
	var spawn_rot := Basis.IDENTITY
	if _anatomy_nodes.has(organ_key):
		var entry: Dictionary = _anatomy_nodes[organ_key]
		var mi: MeshInstance3D = entry["mesh"]
		if is_instance_valid(mi):
			spawn_pos = mi.global_position
			spawn_rot = mi.global_transform.basis.orthonormalized()
			if organ_key != "VisceraMass":
				entry["eviscerated"] = true
				mi.visible = false
	elif spawn_pos == Vector3.ZERO and ragdoll != null:
		spawn_pos = ragdoll.bone_world_position("Spine1")
	_eviscerated_set[organ_key] = true

	var mesh: Mesh
	var mat: Material
	var mass_v := 0.35
	var kind := &"organ"
	match organ_key:
		"Heart":
			mesh = VisceralAnatomyMeshes.heart(); mat = _organ_mat; mass_v = 0.34
		"LeftLung":
			mesh = VisceralAnatomyMeshes.lung(1.0); mat = _organ_mat; mass_v = 0.42
		"RightLung":
			mesh = VisceralAnatomyMeshes.lung(-1.0); mat = _organ_mat; mass_v = 0.42
		"Liver":
			mesh = VisceralAnatomyMeshes.liver(); mat = _organ_mat; mass_v = 0.52
		"VisceraMass":
			mesh = VisceralAnatomyMeshes.viscera_mass(); mat = _gut_mat; mass_v = 0.58
		"Rib":
			mesh = VisceralAnatomyMeshes.single_rib(); mat = _rib_mat; mass_v = 0.16; kind = &"bone"
		"Vertebra":
			mesh = VisceralAnatomyMeshes.vertebra(); mat = _bone_mat; mass_v = 0.22; kind = &"bone"
		"Stomach":
			mesh = VisceralAnatomyMeshes.stomach(); mat = _gut_mat; mass_v = 0.40
		"Spleen":
			mesh = VisceralAnatomyMeshes.spleen(); mat = _organ_mat; mass_v = 0.18
		"KidneyL":
			mesh = VisceralAnatomyMeshes.kidney(1.0); mat = _organ_mat; mass_v = 0.16
		"KidneyR":
			mesh = VisceralAnatomyMeshes.kidney(-1.0); mat = _organ_mat; mass_v = 0.16
		"Fat":
			mesh = VisceralAnatomyMeshes.fat_chunk(_rng.randi()); mat = _fat_mat; mass_v = 0.10; kind = &"chunk"
		"Strip":
			mesh = VisceralAnatomyMeshes.muscle_strip(_rng.randi()); mat = _muscle_mat_solid; mass_v = 0.14; kind = &"chunk"
		_:
			mesh = VisceralAnatomyMeshes.meat_slab(_rng.randi()); mat = _muscle_mat_solid; mass_v = 0.30; kind = &"chunk"

	var dir := (out_dir.normalized() + Vector3(_rng.randf_range(-0.22, 0.22), _rng.randf_range(0.15, 0.45), _rng.randf_range(-0.22, 0.22))).normalized()
	VisceralGib.create_simple(parent, mesh, mat, spawn_pos + dir * 0.05, dir * speed, mass_v, kind, blood_system, spawn_rot)


func _spawn_impact_meat_chunk(hit_pos: Vector3, hit_normal: Vector3, shot_dir: Vector3, with_bone: bool) -> void:
	var parent := _debris_parent()
	if parent == null:
		return
	var dir := (hit_normal * 0.65 + shot_dir * 0.35 + Vector3(_rng.randf_range(-0.25, 0.25), 0.32, _rng.randf_range(-0.25, 0.25))).normalized()
	var roll := _rng.randf()
	var chunk_mesh: Mesh = VisceralAnatomyMeshes.meat_slab(_rng.randi())
	# Torn meat matches the anatomy model's muscle; a thin strip now and then,
	# since a lot of them read as worms on the floor.
	var chunk_mat: Material = VisceralAnatomyModel.flesh_chunk_material()
	if roll < 0.12:
		chunk_mesh = VisceralAnatomyMeshes.muscle_strip(_rng.randi())
	elif roll < 0.30:
		chunk_mesh = VisceralAnatomyMeshes.fat_chunk(_rng.randi())
		chunk_mat = _fat_mat
	VisceralGib.create_simple(
		parent, chunk_mesh, chunk_mat,
		hit_pos + dir * 0.06, dir * _rng.randf_range(1.2, 2.4), 0.20, &"chunk", blood_system
	)
	if with_bone:
		VisceralGib.create_simple(
			parent, VisceralAnatomyMeshes.skull_shard(_rng.randi()), _bone_mat,
			hit_pos + dir * 0.05, dir * _rng.randf_range(1.8, 3.2), 0.12, &"bone", blood_system,
			Basis.IDENTITY, Vector3(0.6, 0.6, 0.6)
		)


func _attach_stump_on_bone(
	bone_short: String,
	local_axis: Vector3,
	radius: float,
	with_bone_stub: bool,
	with_blood_jet: bool,
	jet_strength: float = 1.0,
	local_offset: Vector3 = Vector3.ZERO,
	style: int = 0
) -> void:
	if skeleton == null:
		return
	var b_idx := VisceralMeshPartitioner.find_bone_clean(skeleton, bone_short)
	if b_idx < 0:
		return
	var ba := BoneAttachment3D.new()
	ba.name = "VisceralStump_" + bone_short
	ba.bone_name = skeleton.get_bone_name(b_idx)
	skeleton.add_child(ba)
	ba.transform = skeleton.get_bone_global_pose(b_idx)

	# Stump frame: +Y = cut normal, +Z = the body's front, so neck and waist
	# cross-sections put the trachea forward and the spine at the back.
	var ax := local_axis.normalized() if local_axis.length_squared() > 0.0001 else Vector3.UP
	var fwd := Vector3.BACK - ax * Vector3.BACK.dot(ax)
	if fwd.length_squared() < 0.0001:
		fwd = Vector3.RIGHT - ax * Vector3.RIGHT.dot(ax)
	fwd = fwd.normalized()
	var rot := Basis(ax.cross(fwd).normalized(), ax, fwd)

	var section_mat: Material = _cross_section_mat
	if style == 1:
		section_mat = _neck_section_mat
	elif style == 2:
		section_mat = _waist_section_mat

	# Deep recessed wet cross-section socket bowl (the "inside of the bowl" fill).
	var bowl_depth := clampf(radius * 0.72, 0.028, 0.070)
	var bowl := MeshInstance3D.new()
	bowl.mesh = VisceralAnatomyMeshes.stump_socket(radius, bowl_depth)
	bowl.material_override = section_mat
	bowl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bowl.extra_cull_margin = 4.0
	bowl.transform = Transform3D(rot, local_offset)
	ba.add_child(bowl)

	# Inward flesh sleeve so looking into the stump shows meat walls, not void.
	var sleeve := MeshInstance3D.new()
	sleeve.mesh = VisceralAnatomyMeshes.stump_flesh_sleeve(radius * 0.92, bowl_depth * 1.35)
	sleeve.material_override = _muscle_mat_solid
	sleeve.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sleeve.extra_cull_margin = 4.0
	sleeve.transform = Transform3D(rot, local_offset - ax * (bowl_depth * 0.15))
	ba.add_child(sleeve)

	if style == 1:
		# Neck: cervical vertebra pokes out at the back, trachea ring at the front.
		var vert := MeshInstance3D.new()
		vert.mesh = VisceralAnatomyMeshes.vertebra()
		vert.material_override = _bone_mat
		vert.extra_cull_margin = 4.0
		vert.transform = Transform3D(rot.scaled_local(Vector3(0.75, 0.9, 0.75)), local_offset + rot * Vector3(0.0, 0.010, -radius * 0.42))
		ba.add_child(vert)
		var trach := MeshInstance3D.new()
		trach.mesh = VisceralAnatomyMeshes.trachea_stub()
		trach.material_override = _bone_mat
		trach.extra_cull_margin = 4.0
		trach.transform = Transform3D(rot, local_offset + rot * Vector3(0.0, 0.0, radius * 0.46))
		ba.add_child(trach)
	elif style == 2:
		# Waist: broken lumbar vertebra at the back of the cut.
		var lv := MeshInstance3D.new()
		lv.mesh = VisceralAnatomyMeshes.vertebra()
		lv.material_override = _bone_mat
		lv.extra_cull_margin = 4.0
		lv.transform = Transform3D(rot.scaled(Vector3(1.1, 1.1, 1.1)), local_offset + rot * Vector3(0.0, 0.012, -radius * 0.55))
		ba.add_child(lv)
	elif with_bone_stub:
		var stub := MeshInstance3D.new()
		stub.mesh = VisceralAnatomyMeshes.broken_bone_stub()
		stub.material_override = _bone_mat
		stub.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stub.extra_cull_margin = 4.0
		var br := clampf(radius * 0.24, 0.009, 0.022)
		var bl := clampf(radius * 0.62, 0.024, 0.050)
		stub.transform = Transform3D(rot.scaled_local(Vector3(br, bl, br)), local_offset - ax * (bl * 0.35))
		ba.add_child(stub)

	if with_blood_jet and blood_system != null and is_instance_valid(blood_system):
		blood_system.add_arterial_jet(ba, local_offset + ax * 0.015, ax, 6.5, jet_strength)

	# Torn muscle hanging out of the stump.
	VisceralGib.add_tissue_strands(ba, local_offset, ax, radius)

	_stump_nodes.append(ba)


## Cached BoneAttachment3D that follows a bone through animation AND ragdoll,
## used as a moving anchor for wound bleeders.
func _bone_anchor(bone_short: String) -> Node3D:
	if _bone_anchors.has(bone_short) and is_instance_valid(_bone_anchors[bone_short]):
		return _bone_anchors[bone_short]
	var b_idx := VisceralMeshPartitioner.find_bone_clean(skeleton, bone_short)
	if b_idx < 0:
		return null
	var ba := BoneAttachment3D.new()
	ba.name = "VisceralAnchor_" + bone_short
	ba.bone_name = skeleton.get_bone_name(b_idx)
	skeleton.add_child(ba)
	ba.transform = skeleton.get_bone_global_pose(b_idx)
	_bone_anchors[bone_short] = ba
	return ba


## Snaps world hit onto the hit zone's exact bind-space mesh surface, records
## or escalates a progressive layered wound in the 24x4 RGBAF wound texture.
func _add_wound(
	zone: StringName, bone_short: String, hit_pos: Vector3, hit_normal: Vector3, damage: float, max_stage: int = 3, shot_dir: Vector3 = Vector3.ZERO, tear: bool = false
) -> int:
	var snap := _snap_hit_to_surface(zone, hit_pos, hit_normal, shot_dir)
	zone = snap["zone"]
	_set_zone_interior(zone, true)
	var best_bind: Vector3 = snap["bind"]
	var best_nrm: Vector3 = snap["nrm"]
	if best_nrm.length_squared() < 0.0001:
		best_nrm = Vector3.FORWARD

	# Only stack a second round into an existing hole when it actually lands in
	# that hole. A wider merge used to rewind the blood every time you shot nearby.
	var is_torso := zone == &"upper_torso" or zone == &"lower_torso"
	var merge_r := 0.028 if is_torso else 0.020
	var existing_idx := -1
	var min_dist := merge_r
	for i in _wounds.size():
		if _wounds[i]["zone"] != zone:
			continue
		var offset := best_bind - (_wounds[i]["center"] as Vector3)
		var d := offset.length()
		# A round inside the torn outline of an open hole lands in that hole,
		# however wide the hole has grown.
		var r: Vector3 = _wounds[i]["radii"]
		var across := Vector2(
			offset.dot(_wounds[i]["side"]) / maxf(r.x, 0.002),
			offset.dot(_wounds[i]["up"]) / maxf(r.y, 0.002)
		).length()
		# Only on the same face: a round leaving through the back is its own hole.
		var same_face := (best_nrm.dot(_wounds[i]["forward"]) > 0.3
			and absf(offset.dot(_wounds[i]["forward"])) < maxf(r.z, merge_r))
		if across < 1.0 and same_face:
			d = minf(d, across * merge_r * 0.99)
		if d < min_dist:
			min_dist = d
			existing_idx = i

	var heavy := damage >= 60.0
	var kind: Dictionary = WOUND_KINDS[_hit_kind]
	# A blunt blow splits the skin and crushes what is under it; it never opens
	# the cavity, so a club wound stops at the torn-muscle stage.
	if _hit_kind == &"blunt":
		max_stage = mini(max_stage, 2)
		heavy = false
	var flesh_depth := _zone_flesh_depth(zone)
	if existing_idx >= 0:
		var w: Dictionary = _wounds[existing_idx]
		var next_stage := mini(mini(3, int(w.get("max_stage", 3))), int(w["stage"]) + 1)
		# Each round in the same hole erodes the next layer: skin, fat, muscle,
		# then bone once the depth reaches the zone's flesh thickness.
		w["depth"] = minf(float(w.get("depth", 0.0)) + float(kind["depth"]), flesh_depth)
		w["rag"] = maxf(float(w.get("rag", 0.0)), float(kind["rag"]))
		# The shader reads a bruise reach above 2 as a blunt wound; a club on an
		# existing hole bruises it wider without closing it into a split.
		var bruise_cap := 1.95 if w.get("kind", &"") != &"blunt" else 4.0
		w["bruise"] = minf(maxf(float(w.get("bruise", 0.0)), float(kind["bruise"])), bruise_cap)
		w["dent"] = maxf(float(w.get("dent", 0.0)), float(kind["dent"]))
		next_stage = maxi(next_stage, mini(int(w.get("max_stage", 3)), _depth_stage(float(w["depth"]) / flesh_depth)))
		if tear and max_stage >= 2:
			var torn_stage := 3 if (is_torso and zone == &"upper_torso" and max_stage >= 3) else 2
			next_stage = mini(max_stage, maxi(next_stage, torn_stage))
		if _hit_kind == &"tunnel" and is_torso:
			w["through"] = SEE_THROUGH_TUNNELS
			next_stage = mini(3, int(w.get("max_stage", 3)))
		w["stage"] = next_stage
		w["center"] = (w["center"] as Vector3).lerp(best_bind, 0.35)
		var max_r := _max_wound_radii(zone)
		var grow := 1.85 if tear else 1.28
		var r: Vector3 = w["radii"]
		r.x = minf(r.x * grow, max_r.x)
		r.y = minf(r.y * grow, max_r.y)
		r.z = minf(r.z * (1.15 if tear else 1.08), max_r.z)
		if bool(w.get("through", false)):
			r.z = THROUGH_DEPTH
		w["radii"] = r
		w["inner_ratio"] = 0.0 if next_stage <= 1 else (0.64 if next_stage == 2 else 0.80)
		w["soak_len"] = minf(float(w["soak_len"]) + 0.04, 0.30 if is_torso else 0.22)
		# Keep the original birth so soak, drips and the rim do not rewind.
		_upload_wound_slot(existing_idx, w)
		_sync_wound_uniforms()
		return next_stage

	var init_r := _initial_wound_radii(zone, damage)
	var stretch: Vector2 = kind["stretch"]
	init_r.x *= float(kind["radius"]) * stretch.x
	init_r.y *= float(kind["radius"]) * stretch.y
	var depth := minf(float(kind["depth"]) * (1.6 if heavy else 1.0), flesh_depth)
	var stage := 2 if heavy and max_stage >= 2 else 1
	stage = maxi(stage, mini(max_stage, _depth_stage(depth / flesh_depth)))
	if tear and max_stage >= 2:
		stage = 3 if (is_torso and zone == &"upper_torso" and max_stage >= 3 and _rng.randf() < 0.55) else 2
		stage = mini(stage, max_stage)
	var inner_ratio := 0.0 if stage <= 1 else (0.64 if stage == 2 else 0.80)
	var side := best_nrm.cross(Vector3.UP)
	if side.length_squared() < 0.0001:
		side = best_nrm.cross(Vector3.RIGHT)
	side = side.normalized()
	var up := side.cross(best_nrm).normalized()
	var tw := _rng.randf_range(-0.5, 0.5)
	var rot_s := (side * cos(tw) + up * sin(tw)).normalized()
	var rot_u := (up * cos(tw) - side * sin(tw)).normalized()
	# Every wound gets its own shape; a round arriving at an angle stretches the
	# entry along its path (oblique entries are elliptical, square-on ones round).
	var obliquity := 0.0
	if shot_dir.length_squared() > 0.0001:
		var bind_dir: Vector3 = _hit_in_zone_bind(zone, hit_pos, shot_dir)["nrm"]
		obliquity = clampf(1.0 - absf(bind_dir.dot(best_nrm)), 0.0, 1.0)
		var along := bind_dir - best_nrm * bind_dir.dot(best_nrm)
		if along.length_squared() > 0.0004:
			rot_s = along.normalized()
			rot_u = rot_s.cross(best_nrm).normalized()
	# Irregular ellipse: stretch one axis, squash the other, then spin a bit so
	# no two entry holes share the same silhouette.
	init_r.x *= (1.0 + obliquity * 0.75) * _rng.randf_range(0.72, 1.18)
	init_r.y *= _rng.randf_range(0.68, 1.12)
	# A stretched kind (a blade's cut) keeps its long axis along the stroke.
	if stretch == Vector2.ONE and _rng.randf() > 0.45:
		var swap := init_r.x
		init_r.x = init_r.y * _rng.randf_range(0.85, 1.25)
		init_r.y = swap * _rng.randf_range(0.75, 1.05)
	if tear and max_stage >= 2:
		var rip_mul := 2.25 if zone == &"upper_torso" else (1.9 if is_torso else 1.6)
		init_r.x *= rip_mul
		init_r.y *= rip_mul
	elif stage == 2:
		init_r.x *= 1.28
		init_r.y *= 1.28
	var cap_r := _max_wound_radii(zone)
	init_r.x = minf(init_r.x, cap_r.x)
	init_r.y = minf(init_r.y, cap_r.y)
	init_r.z = minf(init_r.z, cap_r.z)
	var tunnel := _hit_kind == &"tunnel" and is_torso and max_stage >= 3
	var through := tunnel and SEE_THROUGH_TUNNELS
	if tunnel:
		stage = 3
		inner_ratio = 0.80
	if through:
		init_r.z = THROUGH_DEPTH

	var entry := {
		"zone": zone,
		"center": best_bind,
		"side": rot_s,
		"up": rot_u,
		"forward": best_nrm,
		"radii": init_r,
		"inner_ratio": inner_ratio,
		"soak_len": _rng.randf_range(0.10, 0.17) * (1.35 if heavy else 1.0),
		"seed": _rng.randf_range(1.0, 95.0),
		"stage": stage,
		"max_stage": max_stage,
		"birth_time": _shader_time,
		"kind": _hit_kind,
		"depth": depth,
		"rag": float(kind["rag"]),
		"bruise": float(kind["bruise"]),
		"dent": float(kind["dent"]),
		"through": through,
	}
	var slot := _wounds.size()
	if slot < MAX_WOUNDS:
		_wounds.append(entry)
	else:
		slot = 0
		for i in _wounds.size():
			if int(_wounds[i]["stage"]) <= 1:
				slot = i
				break
		_wounds[slot] = entry
	_upload_wound_slot(slot, entry)
	_sync_wound_uniforms()
	return stage


## Skin-to-bone flesh thickness of a zone in metres: row 4's depth 1.0.
func _zone_flesh_depth(zone: StringName) -> float:
	if zone == &"upper_torso" or zone == &"lower_torso":
		return 0.06
	if zone == &"head":
		return 0.02
	if zone == &"left_thigh" or zone == &"right_thigh":
		return 0.045
	return 0.03


## Wound stage a flesh depth (0-1 of the zone's thickness) has reached: skin
## and fat are stage 1, muscle stage 2, bone stage 3.
func _depth_stage(depth01: float) -> int:
	if depth01 >= 0.9:
		return 3
	if depth01 >= 0.45:
		return 2
	return 1


func _initial_wound_radii(zone: StringName, damage: float) -> Vector3:
	# Small clean punctures. Depth (z) stays long enough to cut the shell even
	# when the ray hits the capsule a couple of centimetres off the cloth.
	var sc := clampf(0.92 + damage / 220.0, 0.92, 1.12)
	if zone == &"upper_torso" or zone == &"lower_torso":
		return Vector3(0.020 * sc, 0.022 * sc, 0.075)
	if zone == &"head":
		return Vector3(0.015 * sc, 0.016 * sc, 0.055)
	return Vector3(0.016 * sc, 0.018 * sc, 0.060)


## Places the hole on the cloth under the bullet, not on whichever capsule
## happened to be closest. Falls back to the raw hit if no surface is near.
func _snap_hit_to_surface(zone: StringName, hit_pos: Vector3, hit_normal: Vector3, shot_dir: Vector3) -> Dictionary:
	var prefer := _closest_zone_sample(zone, hit_pos, hit_normal, shot_dir)
	var best: Dictionary = prefer
	if float(prefer.get("dist", 99.0)) > 0.045:
		for z in _zone_meshes:
			if z == zone:
				continue
			var alt := _closest_zone_sample(z, hit_pos, hit_normal, shot_dir)
			if float(alt.get("dist", 99.0)) < float(best.get("dist", 99.0)):
				best = alt
	if float(best.get("dist", 99.0)) > 0.07:
		# Stay on the bullet. A far vertex snap is what made holes show up
		# somewhere other than the crosshair.
		var local := _hit_in_zone_bind(zone, hit_pos, hit_normal)
		return {
			"zone": zone,
			"bind": local["bind"],
			"nrm": local["nrm"],
			"dist": 0.0,
		}
	return best


func _hit_in_zone_bind(zone: StringName, hit_pos: Vector3, hit_normal: Vector3) -> Dictionary:
	var bone := _primary_bone_for_zone(zone)
	var b_idx := VisceralMeshPartitioner.find_bone_clean(skeleton, bone)
	if b_idx < 0:
		b_idx = VisceralMeshPartitioner.find_bone_clean(skeleton, "Spine1")
	var bone_world := skeleton.global_transform * skeleton.get_bone_global_pose(b_idx)
	var bone_to_bind := _inv_rests[b_idx].affine_inverse() * bone_world.affine_inverse()
	var nrm := (bone_to_bind.basis * hit_normal).normalized()
	if nrm.length_squared() < 0.0001:
		nrm = Vector3.FORWARD
	return {"bind": bone_to_bind * hit_pos, "nrm": nrm}


func _closest_zone_sample(zone: StringName, hit_pos: Vector3, hit_normal: Vector3, shot_dir: Vector3) -> Dictionary:
	var local := _hit_in_zone_bind(zone, hit_pos, hit_normal)
	var approx: Vector3 = local["bind"]
	var fallback_nrm: Vector3 = local["nrm"]
	var samples: Dictionary = _partition.get("zone_samples", {}).get(zone, {})
	var pts: PackedVector3Array = samples.get("positions", PackedVector3Array())
	var nrms: PackedVector3Array = samples.get("normals", PackedVector3Array())
	var best_bind := approx
	var best_nrm := fallback_nrm
	var best_d := 99.0
	var shot := shot_dir.normalized() if shot_dir.length_squared() > 0.0001 else -hit_normal
	var bind_shot: Vector3 = _hit_in_zone_bind(zone, hit_pos, shot)["nrm"]
	# Only samples within SAMPLE_REACH can win, so look in the grid cells around
	# the hit instead of scanning every vertex of the zone.
	for i in _zone_samples_near(zone, pts, approx):
		var d := pts[i].distance_to(approx)
		if d > best_d:
			continue
		var n := fallback_nrm
		if i < nrms.size() and nrms[i].length_squared() > 0.01:
			n = nrms[i].normalized()
		# Prefer the face the round actually struck. The back of a sleeve is
		# often the nearest vertex when the capsule sits inside the cloth.
		if bind_shot.dot(n) > 0.15 and d > 0.012:
			continue
		best_d = d
		best_bind = pts[i]
		best_nrm = n
	if best_d > SAMPLE_REACH:
		best_bind = approx
		best_nrm = fallback_nrm
	return {"zone": zone, "bind": best_bind, "nrm": best_nrm, "dist": best_d}


## Bind-space distance within which a surface sample can stand in for a hit.
const SAMPLE_REACH := 0.035
## zone -> {Vector3i cell: PackedInt32Array of sample indices}, cell = SAMPLE_REACH.
var _sample_grids: Dictionary = {}


## Indices of the zone's samples in the 27 cells around `p`: every sample within
## SAMPLE_REACH of it is among them.
func _zone_samples_near(zone: StringName, pts: PackedVector3Array, p: Vector3) -> PackedInt32Array:
	if not _sample_grids.has(zone):
		var grid := {}
		for i in pts.size():
			var key := Vector3i((pts[i] / SAMPLE_REACH).floor())
			var cell: PackedInt32Array = grid.get(key, PackedInt32Array())
			cell.append(i)
			grid[key] = cell
		_sample_grids[zone] = grid
	var g: Dictionary = _sample_grids[zone]
	var c := Vector3i((p / SAMPLE_REACH).floor())
	var out := PackedInt32Array()
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for dz in range(-1, 2):
				var key := c + Vector3i(dx, dy, dz)
				if g.has(key):
					out.append_array(g[key])
	return out


func _max_wound_radii(zone: StringName) -> Vector3:
	if zone == &"upper_torso" or zone == &"lower_torso":
		return Vector3(0.078, 0.082, 0.100)
	if zone == &"head":
		return Vector3(0.046, 0.050, 0.056)
	return Vector3(0.042, 0.050, 0.036)


func _setup_model() -> void:
	if model_scene == null:
		model_scene = load("res://systems/procedural_gore/assets/character/guard/source/Guard.fbx") as PackedScene
	_model_root = model_scene.instantiate()
	_model_root.name = "Model"
	add_child(_model_root)

	skeleton = _model_root.find_child("Skeleton3D", true, false) as Skeleton3D
	animation_player = _model_root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if skeleton == null:
		push_error("VisceralCharacter: model has no Skeleton3D")
		return

	# Ensure guard animations are loaded into AnimationPlayer if present in project.
	_ensure_animations_loaded()

	var orig_pieces: Array = []
	for child in skeleton.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi != null and mi.mesh != null and mi.skin != null:
			orig_pieces.append(mi)
			mi.visible = false

	_partition = VisceralMeshPartitioner.build_partition(skeleton, orig_pieces)
	if _partition.is_empty():
		push_error("VisceralCharacter: failed to partition model")
		return

	var bc := skeleton.get_bone_count()
	_inv_rests.resize(bc)
	for b in bc:
		_inv_rests[b] = skeleton.get_bone_global_rest(b).affine_inverse()

	# Spawn all 11 pre-partitioned skinned zone meshes with our outer wound shader!
	var shared_skin: Skin = _partition["skin"]
	var z_meshes: Dictionary = _partition["zone_meshes"]
	for z in VisceralMeshPartitioner.ZONES:
		var zmesh: ArrayMesh = z_meshes.get(z) as ArrayMesh
		if zmesh == null or zmesh.get_surface_count() == 0:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Zone_" + String(z)
		mi.mesh = zmesh
		mi.skin = shared_skin
		mi.extra_cull_margin = 16384.0
		skeleton.add_child(mi)
		mi.skeleton = NodePath("..")
		var mats: Array[ShaderMaterial] = []
		for s in zmesh.get_surface_count():
			var orig_m := zmesh.surface_get_material(s)
			var sm := _make_outer_material(orig_m)
			sm.set_shader_parameter("rib_zone", z == &"upper_torso")
			sm.set_shader_parameter("raw_edge", 0.0 if (z == &"upper_torso" or z == &"lower_torso" or z == &"head") else 1.0)
			mi.set_surface_override_material(s, sm)
			mats.append(sm)
		_zone_meshes[z] = mi
		_zone_materials[z] = mats

	# Layer 2 (inner flesh shell under the skin) & Layer 3 (3D skeleton & organs).
	_build_inner_lining(shared_skin)
	_build_internal_anatomy()
	_build_model_anatomy()
	# Sync anatomy & muscle cores right when Skeleton3D finishes updating poses (zero lag!).
	if not skeleton.skeleton_updated.is_connected(_sync_anatomy_and_muscles):
		skeleton.skeleton_updated.connect(_sync_anatomy_and_muscles)

	ragdoll = VisceralRagdoll.new()
	ragdoll.name = "VisceralRagdoll"
	add_child(ragdoll)

	_flinch = VisceralFlinchModifier.new()
	_flinch.name = "VisceralFlinch"
	skeleton.add_child(_flinch)


func _build_inner_lining(shared_skin: Skin) -> void:
	var linings := VisceralMeshPartitioner.build_linings(_partition, skeleton)
	for z in _zone_meshes:
		var lmesh: ArrayMesh = linings.get(z) as ArrayMesh
		if lmesh == null or lmesh.get_surface_count() == 0:
			continue
		var outer: MeshInstance3D = _zone_meshes[z]
		var li := MeshInstance3D.new()
		li.name = "Lining_" + String(z)
		li.mesh = lmesh
		li.skin = shared_skin
		# Limbs use a solid (non-carve) shell so through-shots never punch a
		# see-through tunnel; torso still carves open into the ribcage/organs.
		var is_limb: bool = z != &"upper_torso" and z != &"lower_torso" and z != &"head"
		li.material_override = _muscle_mat_solid if is_limb else _muscle_mat_carve
		li.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		li.extra_cull_margin = 16384.0
		li.visible = false
		# Child of the outer zone mesh so severing/hiding the zone hides its lining too.
		outer.add_child(li)
		li.skeleton = li.get_path_to(skeleton)
		_lining_meshes[z] = li


func _build_solid_muscle_underbody() -> void:
	# Anterior torso muscle cores (carve beveled Stage 2+ openings into ribs/organs)
	# + Solid dorsal cavity backs (NEVER carve — guarantees ZERO invisible/hollow voids!).
	var specs := [
		["NeckCore", "Neck", &"head", Vector3(0.0, 0.025, 0.0), Vector3(0.054, 0.075, 0.052), _cavity_back_mat],
		["ChestFrontMuscle", "Spine2", &"upper_torso", Vector3(0.0, 0.005, 0.052), Vector3(0.136, 0.120, 0.058), _muscle_mat_carve],
		["DorsalBackUpper", "Spine2", &"upper_torso", Vector3(0.0, 0.020, -0.045), Vector3(0.136, 0.165, 0.068), _cavity_back_mat],
		["BellyFrontMuscle", "Spine", &"lower_torso", Vector3(0.0, 0.042, 0.048), Vector3(0.122, 0.100, 0.056), _muscle_mat_carve],
		["DorsalBackLower", "Spine", &"lower_torso", Vector3(0.0, 0.032, -0.042), Vector3(0.120, 0.115, 0.062), _cavity_back_mat],
		["PelvisCore", "Hips", &"lower_torso", Vector3(0.0, -0.020, 0.0), Vector3(0.125, 0.095, 0.088), _cavity_back_mat],
		# Limb solid muscle cores — sized to fill the garment sleeve so through-shots
		# and stump openings always hit solid red flesh (never arena background).
		["Muscle_LeftUpperArm", "LeftArm", &"left_upper_arm", Vector3(0.0, 0.10, 0.0), Vector3(0.052, 0.115, 0.052), _muscle_mat_solid],
		["Muscle_LeftForeArm", "LeftForeArm", &"left_forearm", Vector3(0.0, 0.11, 0.0), Vector3(0.042, 0.125, 0.042), _muscle_mat_solid],
		["Muscle_RightUpperArm", "RightArm", &"right_upper_arm", Vector3(0.0, 0.10, 0.0), Vector3(0.052, 0.115, 0.052), _muscle_mat_solid],
		["Muscle_RightForeArm", "RightForeArm", &"right_forearm", Vector3(0.0, 0.11, 0.0), Vector3(0.042, 0.125, 0.042), _muscle_mat_solid],
		["Muscle_LeftThigh", "LeftUpLeg", &"left_thigh", Vector3(0.0, 0.20, 0.0), Vector3(0.074, 0.210, 0.074), _muscle_mat_solid],
		["Muscle_LeftShin", "LeftLeg", &"left_shin", Vector3(0.0, 0.19, 0.0), Vector3(0.054, 0.200, 0.054), _muscle_mat_solid],
		["Muscle_RightThigh", "RightUpLeg", &"right_thigh", Vector3(0.0, 0.20, 0.0), Vector3(0.074, 0.210, 0.074), _muscle_mat_solid],
		["Muscle_RightShin", "RightLeg", &"right_shin", Vector3(0.0, 0.19, 0.0), Vector3(0.054, 0.200, 0.054), _muscle_mat_solid],
	]
	for sp in specs:
		var b_idx := VisceralMeshPartitioner.find_bone_clean(skeleton, sp[1])
		if b_idx < 0:
			continue
		var rest_x := skeleton.get_bone_global_rest(b_idx)
		var mesh := VisceralAnatomyMeshes.muscle_core_ellipsoid(rest_x, sp[3] as Vector3, sp[4] as Vector3)
		var mi := MeshInstance3D.new()
		mi.name = sp[0]
		mi.mesh = mesh
		mi.material_override = sp[5]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 4.0
		mi.visible = false
		add_child(mi)
		_muscle_nodes.append({
			"mesh": mi,
			"bone_idx": b_idx,
			"zone": sp[2],
			"offset": sp[3],
			"revealed": false,
		})


func _build_internal_anatomy() -> void:
	# Torso & head 3D skeleton + organs (hidden until revealed by deep wounds so
	# intact characters pay zero overdraw and NEVER poke through clothes!).
	var organ_specs := [
		["Ribcage", "Spine2", &"upper_torso", VisceralAnatomyMeshes.ribcage(), _rib_mat, Vector3(0.0, -0.015, 0.008), Vector3(0.96, 0.94, 0.90)],
		["SpineColumn", "Spine1", &"upper_torso", VisceralAnatomyMeshes.spine_column(), _bone_mat, Vector3(0.0, 0.025, -0.005), Vector3(0.95, 0.95, 0.95)],
		["Heart", "Spine2", &"upper_torso", VisceralAnatomyMeshes.heart(), _organ_mat, Vector3(-0.022, 0.012, 0.032), Vector3(0.78, 0.78, 0.78)],
		["LeftLung", "Spine2", &"upper_torso", VisceralAnatomyMeshes.lung(1.0), _organ_mat, Vector3(0.046, 0.015, 0.016), Vector3(0.84, 0.82, 0.76)],
		["RightLung", "Spine2", &"upper_torso", VisceralAnatomyMeshes.lung(-1.0), _organ_mat, Vector3(-0.048, 0.015, 0.016), Vector3(0.84, 0.82, 0.76)],
		["Liver", "Spine1", &"upper_torso", VisceralAnatomyMeshes.liver(), _organ_mat, Vector3(-0.036, -0.032, 0.032), Vector3(0.88, 0.84, 0.82)],
		["VisceraMass", "Spine", &"lower_torso", VisceralAnatomyMeshes.viscera_mass(), _gut_mat, Vector3(0.0, 0.036, 0.030), Vector3(1.02, 0.96, 0.92)],
		["Stomach", "Spine1", &"upper_torso", VisceralAnatomyMeshes.stomach(), _gut_mat, Vector3(0.040, -0.030, 0.030), Vector3(0.95, 0.95, 0.95)],
		["Spleen", "Spine1", &"upper_torso", VisceralAnatomyMeshes.spleen(), _organ_mat, Vector3(0.075, -0.020, -0.005), Vector3(1.0, 1.0, 1.0)],
		["KidneyL", "Spine", &"lower_torso", VisceralAnatomyMeshes.kidney(1.0), _organ_mat, Vector3(0.050, 0.060, -0.035), Vector3(1.0, 1.0, 1.0)],
		["KidneyR", "Spine", &"lower_torso", VisceralAnatomyMeshes.kidney(-1.0), _organ_mat, Vector3(-0.050, 0.055, -0.035), Vector3(1.0, 1.0, 1.0)],
		["Cranium", "Head", &"head", VisceralAnatomyMeshes.cranium(), _bone_mat, Vector3(0.0, 0.132, 0.018), Vector3(0.76, 0.78, 0.80)],
		["BrainDome", "Head", &"head", VisceralAnatomyMeshes.brain_dome(), _brain_mat, Vector3(0.0, 0.145, 0.012), Vector3(0.72, 0.74, 0.76)],
	]
	for sp in organ_specs:
		var b_idx := VisceralMeshPartitioner.find_bone_clean(skeleton, sp[1])
		if b_idx < 0:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Anatomy_" + String(sp[0])
		mi.mesh = sp[3]
		mi.material_override = sp[4]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 4.0
		mi.visible = false
		add_child(mi)
		_anatomy_nodes[sp[0]] = {
			"mesh": mi,
			"bone_idx": b_idx,
			"zone": sp[2],
			"offset": sp[5],
			"scale": sp[6],
			"segment": false,
			"revealed": false,
			"eviscerated": false,
		}

	# Real 3D limb bone shafts down every arm & leg segment!
	var limb_bones := [
		["Humerus_L", "LeftArm", "LeftForeArm", &"left_upper_arm", 0.014, false],
		["RadiusUlna_L", "LeftForeArm", "LeftHand", &"left_forearm", 0.011, true],
		["Humerus_R", "RightArm", "RightForeArm", &"right_upper_arm", 0.014, false],
		["RadiusUlna_R", "RightForeArm", "RightHand", &"right_forearm", 0.011, true],
		["Femur_L", "LeftUpLeg", "LeftLeg", &"left_thigh", 0.020, false],
		["TibiaFibula_L", "LeftLeg", "LeftFoot", &"left_shin", 0.016, true],
		["Femur_R", "RightUpLeg", "RightLeg", &"right_thigh", 0.020, false],
		["TibiaFibula_R", "RightLeg", "RightFoot", &"right_shin", 0.016, true],
	]
	for lb in limb_bones:
		var f_idx := VisceralMeshPartitioner.find_bone_clean(skeleton, lb[1])
		var t_idx := VisceralMeshPartitioner.find_bone_clean(skeleton, lb[2])
		if f_idx < 0 or t_idx < 0:
			continue
		var seg_len := clampf(
			skeleton.get_bone_global_rest(f_idx).origin.distance_to(skeleton.get_bone_global_rest(t_idx).origin) * 0.84,
			0.08, 0.44
		)
		var mi := MeshInstance3D.new()
		mi.name = "Anatomy_" + String(lb[0])
		mi.mesh = VisceralAnatomyMeshes.long_bone(seg_len, float(lb[4]), bool(lb[5]))
		mi.material_override = _bone_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 4.0
		mi.visible = false
		add_child(mi)
		_anatomy_nodes[lb[0]] = {
			"mesh": mi,
			"bone_idx": f_idx,
			"child_idx": t_idx,
			"zone": lb[3],
			"segment": true,
			"revealed": false,
			"eviscerated": false,
		}


## Mounts the fitted anatomy model parts: limb muscle joins the zone muscles
## (shown on the zone's first wound), bone and organ parts join the anatomy
## (shown on deep wounds). Every procedural anatomy part is then kept hidden;
## the procedural organs still serve as the organs that get knocked out.
func _build_model_anatomy() -> void:
	if not use_anatomy_model:
		return
	var parts := VisceralAnatomyModel.fit(skeleton, _partition.get("zone_samples", {}))
	if parts.is_empty():
		return
	# Skinned like the shell, a part bends with the body and stays inside the
	# clothes in every pose instead of riding one bone rigidly.
	VisceralAnatomyModel.skin_to_shell(parts, skeleton, _partition.get("zone_raw", {}))
	var shared_skin: Skin = _partition.get("skin") as Skin
	for key in _anatomy_nodes:
		(_anatomy_nodes[key] as Dictionary)["model_hidden"] = true
	for part in parts:
		var skinned := part.has("skinned_mesh") and shared_skin != null
		var mi := MeshInstance3D.new()
		mi.name = String(part["name"])
		mi.mesh = part["skinned_mesh"] if skinned else part["mesh"]
		if skinned and part["material"] is BaseMaterial3D:
			mi.material_override = _anatomy_model_material(part["material"])
		elif part["material"] != null:
			mi.material_override = part["material"]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		if skinned:
			mi.skin = shared_skin
			mi.extra_cull_margin = 16384.0
			skeleton.add_child(mi)
			mi.skeleton = NodePath("..")
		else:
			mi.extra_cull_margin = 4.0
			add_child(mi)
		var entry := {
			"mesh": mi,
			"bone_idx": int(part["bone_idx"]),
			"zone": part["zone"],
			"offset": Vector3.ZERO,
			"revealed": false,
		}
		if skinned:
			entry["skinned"] = true
		else:
			entry["local_xf"] = part["local_xf"]
		if String(part["kind"]) == "muscle":
			_muscle_nodes.append(entry)
		else:
			entry["scale"] = Vector3.ONE
			entry["segment"] = false
			entry["eviscerated"] = false
			_anatomy_nodes[String(part["name"])] = entry
	# With real muscle and bone under a limb's sleeve, its lining opens at deep
	# wounds like the torso's does, so the tear shows the anatomy underneath.
	for entry in _muscle_nodes:
		if entry.get("skinned", false) and _lining_meshes.has(entry["zone"]):
			(_lining_meshes[entry["zone"]] as MeshInstance3D).material_override = _muscle_mat_carve


## One wound-aware material per guard for the skinned anatomy model, built from
## the model's own textures. The model uses a single texture set.
func _anatomy_model_material(src: BaseMaterial3D) -> ShaderMaterial:
	if _anatomy_model_mat != null:
		return _anatomy_model_mat
	_anatomy_model_mat = ShaderMaterial.new()
	_anatomy_model_mat.shader = SHADER_ANATOMY_MODEL
	_anatomy_model_mat.set_shader_parameter("albedo_tex", src.albedo_texture)
	if src.normal_enabled and src.normal_texture != null:
		_anatomy_model_mat.set_shader_parameter("normal_tex", src.normal_texture)
		_anatomy_model_mat.set_shader_parameter("use_normal_tex", true)
	_anatomy_model_mat.set_shader_parameter("roughness", src.roughness)
	_anatomy_model_mat.set_shader_parameter("wound_tex", _wound_tex)
	_anatomy_model_mat.set_shader_parameter("wound_count", _wounds.size())
	_anatomy_model_mat.set_shader_parameter("blood_tint", VisceralGoreSettings.blood_tint())
	return _anatomy_model_mat


func _sync_anatomy_and_muscles() -> void:
	if skeleton == null or _obliterated:
		return
	var skel_x := skeleton.global_transform
	for entry in _muscle_nodes:
		var mi: MeshInstance3D = entry["mesh"]
		if not is_instance_valid(mi) or not mi.visible:
			continue
		if entry.get("skinned", false):
			continue
		var pose := skeleton.get_bone_global_pose(int(entry["bone_idx"]))
		var w := skel_x * pose
		if entry.has("local_xf"):
			mi.global_transform = w * (entry["local_xf"] as Transform3D)
			continue
		var b := w.basis.orthonormalized()
		mi.global_transform = Transform3D(b, w.origin + b * (entry["offset"] as Vector3))

	for key in _anatomy_nodes:
		var entry: Dictionary = _anatomy_nodes[key]
		var mi: MeshInstance3D = entry["mesh"]
		if not is_instance_valid(mi):
			continue
		if not bool(entry["revealed"]) or bool(entry["eviscerated"]) or _zone_severed.get(entry["zone"], false):
			mi.visible = false
			continue
		# A procedural part the anatomy model replaces still tracks its bone, so
		# an organ knocked out of the body leaves from the right place.
		mi.visible = not bool(entry.get("model_hidden", false))
		if entry.get("skinned", false):
			continue
		var pose := skeleton.get_bone_global_pose(int(entry["bone_idx"]))
		var w := skel_x * pose
		if entry.has("local_xf"):
			mi.global_transform = w * (entry["local_xf"] as Transform3D)
			continue
		if bool(entry["segment"]):
			var cw := skel_x * skeleton.get_bone_global_pose(int(entry["child_idx"]))
			var seg := cw.origin - w.origin
			if seg.length_squared() < 0.00001:
				continue
			var sb := Basis(Quaternion(Vector3.UP, seg.normalized()))
			mi.global_transform = Transform3D(sb, w.origin + seg * 0.08)
		else:
			var b := w.basis.orthonormalized()
			var sc: Vector3 = entry["scale"]
			# Subtle live heartbeat throb on the exposed heart while alive!
			if key == "Heart" and not _dead:
				var pulse := 1.0 + 0.06 * pow(maxf(0.0, sin(_heartbeat_t * TAU * 1.45)), 3.0)
				sc *= pulse
			mi.global_transform = Transform3D(b.scaled_local(sc), w.origin + b * (entry["offset"] as Vector3))


func _reveal_zone_muscles(zone: StringName) -> void:
	var reveal_torso := zone == &"upper_torso" or zone == &"lower_torso"
	for entry in _muscle_nodes:
		var ez: StringName = entry["zone"]
		if _zone_severed.get(ez, false):
			continue
		if ez == zone or (reveal_torso and (ez == &"upper_torso" or ez == &"lower_torso" or entry["mesh"].name == "NeckCore")):
			entry["revealed"] = true
			var mi: MeshInstance3D = entry["mesh"]
			if is_instance_valid(mi):
				mi.visible = true
	_sync_anatomy_and_muscles()


func _reveal_zone_anatomy(zone: StringName) -> void:
	var reveal_torso := zone == &"upper_torso" or zone == &"lower_torso"
	for key in _anatomy_nodes:
		var entry: Dictionary = _anatomy_nodes[key]
		if bool(entry["eviscerated"]):
			continue
		var ez: StringName = entry["zone"]
		if ez == zone or (reveal_torso and (ez == &"upper_torso" or ez == &"lower_torso")):
			entry["revealed"] = true
	_sync_anatomy_and_muscles()


func _hide_anatomy_for_zone(zone: StringName) -> void:
	for key in _anatomy_nodes:
		var entry: Dictionary = _anatomy_nodes[key]
		if entry["zone"] == zone:
			entry["eviscerated"] = true
			var mi: MeshInstance3D = entry["mesh"]
			if is_instance_valid(mi):
				mi.visible = false


func _hide_muscles_for_zone(zone: StringName) -> void:
	for entry in _muscle_nodes:
		if entry["zone"] == zone:
			var mi: MeshInstance3D = entry["mesh"]
			if is_instance_valid(mi):
				mi.visible = false


func _clear_stumps() -> void:
	for s in _stump_nodes:
		if is_instance_valid(s):
			s.queue_free()
	_stump_nodes.clear()


func _tick_locomotion(delta: float) -> void:
	if seated_mode or freeze_pose or _dead:
		return
	if _stagger_time > 0.0:
		_stagger_time = maxf(0.0, _stagger_time - delta)
		position += _stagger_vel * delta
		_stagger_vel *= exp(-delta * 10.0)
		return
	if not patrol_enabled:
		if animation_player != null and animation_player.has_animation(idle_animation) and animation_player.current_animation != String(idle_animation):
			animation_player.play(idle_animation, 0.22)
		return
	if player_ref != null and is_instance_valid(player_ref):
		var to_p := player_ref.global_position - global_position
		to_p.y = 0.0
		if to_p.length() <= face_player_range and to_p.length_squared() > 0.001:
			var target_yaw := atan2(to_p.x, to_p.z)
			rotation.y = lerp_angle(rotation.y, target_yaw, clampf(delta * 5.0, 0.0, 1.0))
			if animation_player != null and animation_player.has_animation(idle_animation) and animation_player.current_animation != String(idle_animation):
				animation_player.play(idle_animation, 0.22)
			return
	if patrol_points.is_empty():
		return
	var goal := patrol_points[_patrol_idx % patrol_points.size()]
	var to_g := goal - position
	to_g.y = 0.0
	if to_g.length() < 0.16:
		_patrol_idx += 1
		return
	var step_dir := to_g.normalized()
	var limp := _limping and animation_player != null and animation_player.has_animation(LIMP_ANIMATION)
	position += step_dir * walk_speed * (LIMP_SPEED_SCALE if _limping else 1.0) * delta
	rotation.y = lerp_angle(rotation.y, atan2(step_dir.x, step_dir.z), clampf(delta * 6.5, 0.0, 1.0))
	var walk := LIMP_ANIMATION if limp else walk_animation
	if animation_player != null and animation_player.has_animation(walk) and animation_player.current_animation != String(walk):
		animation_player.play(walk, 0.22)


## On the floor without a leg: every pulse one arm reaches ahead and claws, the
## chest is dragged after it and the head lifts, alternating arms, toward the
## player when there is one. Weaker each pulse; stops when time runs out, both
## arms are gone, or the head or body is destroyed.
func _tick_crawl(delta: float) -> void:
	if _obliterated or _bisected or _zone_severed.get(&"head", false):
		_crawl_time = 0.0
		return
	_crawl_time -= delta
	_crawl_pulse -= delta
	if _crawl_haul > 0.0:
		_crawl_haul -= delta
		_haul_body(delta)
	if _crawl_pulse > 0.0:
		return
	_crawl_pulse = _rng.randf_range(0.75, 1.05)
	var chest := ragdoll.get_bone_body("Spine2")
	if chest == null:
		_crawl_time = 0.0
		return
	var goal := chest.global_position + global_transform.basis.z
	if player_ref != null and is_instance_valid(player_ref):
		goal = player_ref.global_position
	var ahead := goal - chest.global_position
	ahead.y = 0.0
	if ahead.length_squared() < 0.04:
		return
	ahead = ahead.normalized()
	var vigour := clampf(_crawl_time / CRAWL_SECONDS, 0.25, 1.0)
	var arms: Array[String] = []
	if not _zone_severed.get(&"left_forearm", false) and not _zone_severed.get(&"left_upper_arm", false):
		arms.append("LeftHand")
	if not _zone_severed.get(&"right_forearm", false) and not _zone_severed.get(&"right_upper_arm", false):
		arms.append("RightHand")
	if arms.is_empty():
		_crawl_time = 0.0
		return
	var hand := arms[int(_crawl_time * 3.0) % arms.size()]
	# The reaching hand goes first and plants; the body is hauled after it as a
	# whole (a velocity change on every remaining piece), chest and head lifted.
	var hand_body := ragdoll.get_bone_body(hand)
	if hand_body is RigidBody3D:
		(hand_body as RigidBody3D).apply_central_impulse((ahead * 2.2 + Vector3.UP * 1.2) * (hand_body as RigidBody3D).mass * vigour)
	_crawl_dir = ahead
	_crawl_vigour = vigour
	_crawl_haul = CRAWL_HAUL_SECONDS


## The haul after a reach: a steady pull on the torso, head and shoulders that
## beats floor friction, with the chest and head lifted a little.
func _haul_body(_delta: float) -> void:
	for b_name in CRAWL_HAUL:
		var body := ragdoll.get_bone_body(b_name) as RigidBody3D
		if body == null:
			continue
		body.sleeping = false
		var lift := 6.0 if (b_name == "Spine2" or b_name == "Neck" or b_name == "Head") else 1.5
		body.apply_central_force((_crawl_dir * CRAWL_PULL + Vector3.UP * lift) * body.mass * _crawl_vigour)


## The grip is placed from the idle pose, so mounting waits until the idle clip
## has posed the hands.
func _mount_weapon_when_posed() -> void:
	if not is_inside_tree():
		await ready
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_instance_valid(self) or skeleton == null or _dead:
		return
	if _held == null:
		_held = VisceralHeldWeapon.new()
		_held.setup(skeleton, held_weapon, global_transform.basis.z)
	else:
		_held.restore(global_transform.basis.z)


func _drop_weapon(velocity: Vector3) -> void:
	if _held != null and _held.is_held():
		_held.drop(_debris_parent(), velocity + Vector3.UP * 0.4)
		gore_event.emit("WEAPON DROPPED", "Lost the grip")


func _capture_current_poses() -> Array[Transform3D]:
	var poses: Array[Transform3D] = []
	var bc := skeleton.get_bone_count()
	poses.resize(bc)
	for b in bc:
		poses[b] = skeleton.get_bone_global_pose(b)
	return poses


func _is_neck_level_hit(hit_pos: Vector3) -> bool:
	var neck_idx := VisceralMeshPartitioner.find_bone_clean(skeleton, "Neck")
	var head_idx := VisceralMeshPartitioner.find_bone_clean(skeleton, "Head")
	if neck_idx < 0 or head_idx < 0:
		return false
	var neck_w := (skeleton.global_transform * skeleton.get_bone_global_pose(neck_idx)).origin
	var head_w := (skeleton.global_transform * skeleton.get_bone_global_pose(head_idx)).origin
	return hit_pos.distance_to(neck_w) < hit_pos.distance_to(head_w) * 0.85


func _primary_bone_for_zone(z: StringName) -> String:
	match z:
		&"head": return "Head"
		&"upper_torso": return "Spine2"
		&"lower_torso": return "Spine"
		&"left_upper_arm": return "LeftArm"
		&"left_forearm": return "LeftForeArm"
		&"right_upper_arm": return "RightArm"
		&"right_forearm": return "RightForeArm"
		&"left_thigh": return "LeftUpLeg"
		&"left_shin": return "LeftLeg"
		&"right_thigh": return "RightUpLeg"
		&"right_shin": return "RightLeg"
	return "Spine1"


func _debris_parent() -> Node3D:
	if world_debris != null and is_instance_valid(world_debris):
		return world_debris
	return get_parent() as Node3D


func _init_wound_texture() -> void:
	_wound_image = Image.create(MAX_WOUNDS, WOUND_ROWS, false, Image.FORMAT_RGBAF)
	_wound_image.fill(Color(0, 0, 0, 0))
	_wound_tex = ImageTexture.create_from_image(_wound_image)


## When a zone comes off, the body part it was attached to is left open at the
## joint: show that part's inner shell + muscle so the opening reads as a flesh
## bowl, not a hollow void you can see the arena through.
func _open_parent_interior(zone: StringName) -> void:
	var parent_zone: StringName = VisceralMeshPartitioner.ZONE_PARENT.get(zone, &"")
	if parent_zone == &"":
		return
	_set_zone_interior(parent_zone, true, true)
	_reveal_zone_muscles(parent_zone)


func _set_zone_interior(zone: StringName, on: bool, full: bool = false) -> void:
	if _lining_meshes.has(zone):
		(_lining_meshes[zone] as MeshInstance3D).visible = on
	if not _zone_materials.has(zone):
		return
	for sm in (_zone_materials[zone] as Array):
		(sm as ShaderMaterial).set_shader_parameter("show_interior", on)
		(sm as ShaderMaterial).set_shader_parameter("full_interior", full and on)


func _clear_wounds() -> void:
	for z in _zone_materials:
		_set_zone_interior(z, false, false)
	_wounds.clear()
	_wound_image.fill(Color(0, 0, 0, 0))
	_wound_tex.update(_wound_image)
	for z in _zone_materials:
		for sm in (_zone_materials[z] as Array):
			(sm as ShaderMaterial).set_shader_parameter("u_time", 0.0)
	_sync_wound_uniforms()


func _upload_wound_slot(slot: int, w: Dictionary) -> void:
	var c: Vector3 = w["center"]
	var r: Vector3 = w["radii"]
	var s: Vector3 = (w["side"] as Vector3) / maxf(r.x, 0.002)
	var u: Vector3 = (w["up"] as Vector3) / maxf(r.y, 0.002)
	var f: Vector3 = (w["forward"] as Vector3) / maxf(r.z, 0.002)
	var birth := float(w.get("birth_time", _shader_time))
	_wound_image.set_pixel(slot, 0, Color(c.x, c.y, c.z, birth + 1.0))
	_wound_image.set_pixel(slot, 1, Color(s.x, s.y, s.z, float(w["inner_ratio"])))
	_wound_image.set_pixel(slot, 2, Color(u.x, u.y, u.z, float(w["soak_len"])))
	_wound_image.set_pixel(slot, 3, Color(f.x, f.y, f.z, float(w["seed"])))
	var depth01 := float(w.get("depth", 0.0)) / _zone_flesh_depth(w["zone"])
	# Row 4's depth reads 2.0 for a wound that goes right through (the shaders
	# open a tube along the normal for it instead of a pit).
	_wound_image.set_pixel(slot, 4, Color(
		2.0 if bool(w.get("through", false)) else clampf(depth01, 0.0, 1.0), float(w.get("rag", 0.0)),
		float(w.get("bruise", 0.0)), float(w.get("dent", 0.0))
	))
	_wound_tex_dirty = true


## Marks the wound texture and uniforms for upload. Every hit of a shotgun blast
## lands in one frame; they all go to the GPU once, in `_flush_wounds`.
func _sync_wound_uniforms() -> void:
	_wound_uniforms_dirty = true


## Uploads the wound texture and the per-zone counts and masks if a hit changed
## them since the last frame.
func _flush_wounds() -> void:
	if _wound_tex_dirty:
		_wound_tex_dirty = false
		_wound_tex.update(_wound_image)
	if not _wound_uniforms_dirty:
		return
	_wound_uniforms_dirty = false
	var cnt := _wounds.size()
	if _muscle_mat_carve != null:
		_muscle_mat_carve.set_shader_parameter("wound_count", cnt)
		_muscle_mat_carve.set_shader_parameter("wound_tex", _wound_tex)
	if _cavity_back_mat != null:
		_cavity_back_mat.set_shader_parameter("wound_count", cnt)
		_cavity_back_mat.set_shader_parameter("wound_tex", _wound_tex)
	if _anatomy_model_mat != null:
		_anatomy_model_mat.set_shader_parameter("wound_count", cnt)
		_anatomy_model_mat.set_shader_parameter("wound_tex", _wound_tex)
	for z in _zone_materials:
		var masks := _zone_wound_masks(z)
		for sm in (_zone_materials[z] as Array):
			(sm as ShaderMaterial).set_shader_parameter("wound_count", cnt)
			(sm as ShaderMaterial).set_shader_parameter("wound_tex", _wound_tex)
			(sm as ShaderMaterial).set_shader_parameter("wound_mask_lo", masks.x)
			(sm as ShaderMaterial).set_shader_parameter("wound_mask_hi", masks.y)


## Gated, the carved lining and the anatomy model draw only near a wound, so
## neither can clip out through intact clothes. A body cut open end to end
## (waist bisection) turns it off: its cut faces show both everywhere.
func _set_wound_gating(on: bool) -> void:
	for sm in [_muscle_mat_carve, _anatomy_model_mat]:
		if sm != null:
			(sm as ShaderMaterial).set_shader_parameter("wound_gated", on)


## Which wound slots can touch a zone's shell: bits 0-23 of x are slots 0-23,
## bits 0-23 of y slots 24-47. A wound reaches 4.5 radii (the outer shader's
## reject distance) plus its rivulet length, so a zone's shader skips every
## wound outside that reach instead of fetching it.
func _zone_wound_masks(zone: StringName) -> Vector2i:
	if not _zone_bind_aabb.has(zone):
		var pts: PackedVector3Array = _partition.get("zone_samples", {}).get(zone, {}).get("positions", PackedVector3Array())
		var box := AABB()
		for i in pts.size():
			box = AABB(pts[i], Vector3.ZERO) if i == 0 else box.expand(pts[i])
		_zone_bind_aabb[zone] = box
	var zone_box: AABB = _zone_bind_aabb[zone]
	var lo := 0
	var hi := 0
	for i in _wounds.size():
		var w: Dictionary = _wounds[i]
		var r: Vector3 = w["radii"]
		var reach := maxf(r.x, maxf(r.y, r.z)) * 4.5 + float(w.get("soak_len", 0.0))
		if zone_box.size == Vector3.ZERO or zone_box.grow(reach).has_point(w["center"]):
			if i < 24:
				lo |= 1 << i
			else:
				hi |= 1 << (i - 24)
	return Vector2i(lo, hi)


## Gives each zone's shell the world down direction in bind space, from that
## zone's primary bone, so wound rivulets follow gravity in any pose.
func _sync_wound_gravity() -> void:
	if skeleton == null or not skeleton.is_inside_tree():
		return
	var skel_inv := skeleton.global_transform.basis.inverse()
	for z in _zone_materials:
		var b_idx := int(_zone_bone_idx.get(z, -2))
		if b_idx == -2:
			b_idx = VisceralMeshPartitioner.find_bone_clean(skeleton, _primary_bone_for_zone(z))
			_zone_bone_idx[z] = b_idx
		if b_idx < 0:
			continue
		var to_bind := skeleton.get_bone_global_rest(b_idx).basis * skeleton.get_bone_global_pose(b_idx).basis.inverse() * skel_inv
		var g := to_bind * Vector3.DOWN
		if g.length_squared() < 0.000001:
			continue
		g = g.normalized()
		for sm in (_zone_materials[z] as Array):
			(sm as ShaderMaterial).set_shader_parameter("gravity_bind", g)


func _update_zone_blood_uniform(zone: StringName, val: float) -> void:
	if not _zone_materials.has(zone):
		return
	for sm in (_zone_materials[zone] as Array):
		(sm as ShaderMaterial).set_shader_parameter("zone_blood", val)


## Pushes VisceralGoreSettings into this character's wound shaders.
func apply_gore_settings() -> void:
	for z in _zone_materials:
		for sm in (_zone_materials[z] as Array):
			var m := sm as ShaderMaterial
			m.set_shader_parameter("flesh_scale", VisceralGoreSettings.flesh_scale())
			m.set_shader_parameter("fat_amount", 1.0 if VisceralGoreSettings.fat_enabled else 0.0)
			m.set_shader_parameter("soak_enabled", VisceralGoreSettings.soak_enabled)
			m.set_shader_parameter("streaks_enabled", VisceralGoreSettings.streaks_enabled)
			m.set_shader_parameter("blood_tint", VisceralGoreSettings.blood_tint())
	if _anatomy_model_mat != null:
		_anatomy_model_mat.set_shader_parameter("blood_tint", VisceralGoreSettings.blood_tint())


func _make_outer_material(orig: Material) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = SHADER_OUTER
	if orig is StandardMaterial3D:
		var std := orig as StandardMaterial3D
		if std.albedo_texture != null:
			sm.set_shader_parameter("albedo_tex", std.albedo_texture)
			# The guard's head texture is bare skin; body and gear are clothing.
			var tex_name := (std.resource_name + " " + std.albedo_texture.resource_path.get_file()).to_lower()
			sm.set_shader_parameter("under_cloth", not tex_name.contains("head"))
			sm.set_shader_parameter("use_albedo_tex", true)
		else:
			sm.set_shader_parameter("use_albedo_tex", false)
		sm.set_shader_parameter("albedo_tint", std.albedo_color)
		sm.set_shader_parameter("roughness", clampf(std.roughness, 0.45, 0.92))
	else:
		sm.set_shader_parameter("use_albedo_tex", false)
	sm.set_shader_parameter("wound_count", 0)
	sm.set_shader_parameter("wound_tex", _wound_tex)
	sm.set_shader_parameter("zone_blood", 0.0)
	return sm


func _init_materials() -> void:
	_muscle_mat_carve = ShaderMaterial.new()
	_muscle_mat_carve.shader = SHADER_MUSCLE
	_muscle_mat_carve.set_shader_parameter("carve_cavities", true)
	_muscle_mat_carve.set_shader_parameter("wound_gated", true)
	_muscle_mat_carve.set_shader_parameter("wound_count", 0)
	_muscle_mat_carve.set_shader_parameter("wound_tex", _wound_tex)

	_muscle_mat_solid = ShaderMaterial.new()
	_muscle_mat_solid.shader = SHADER_MUSCLE
	_muscle_mat_solid.set_shader_parameter("carve_cavities", false)

	_cavity_back_mat = ShaderMaterial.new()
	_cavity_back_mat.shader = SHADER_MUSCLE
	_cavity_back_mat.set_shader_parameter("is_cavity_back", true)
	# The back wall closes every wound but one that goes right through.
	_cavity_back_mat.set_shader_parameter("carve_cavities", true)
	_cavity_back_mat.set_shader_parameter("through_only", true)
	_cavity_back_mat.set_shader_parameter("wound_count", 0)
	_cavity_back_mat.set_shader_parameter("wound_tex", _wound_tex)

	_cross_section_mat = ShaderMaterial.new()
	_cross_section_mat.shader = SHADER_MUSCLE
	_cross_section_mat.set_shader_parameter("is_cross_section", true)
	VisceralGib.cut_material = _cross_section_mat

	_neck_section_mat = _cross_section_mat.duplicate() as ShaderMaterial
	_neck_section_mat.set_shader_parameter("section_style", 1)
	_waist_section_mat = _cross_section_mat.duplicate() as ShaderMaterial
	_waist_section_mat.set_shader_parameter("section_style", 2)
	_fat_mat = ShaderMaterial.new()
	_fat_mat.shader = SHADER_ANATOMY
	_fat_mat.set_shader_parameter("surface_kind", 4)

	# Ribs inside an open chest sit in blood: heavier coat than loose bone shards.
	_rib_mat = ShaderMaterial.new()
	_rib_mat.shader = SHADER_ANATOMY
	_rib_mat.set_shader_parameter("surface_kind", 0)
	_rib_mat.set_shader_parameter("blood_coat", 0.75)

	_bone_mat = ShaderMaterial.new()
	_bone_mat.shader = SHADER_ANATOMY
	_bone_mat.set_shader_parameter("surface_kind", 0)
	_bone_mat.set_shader_parameter("blood_coat", 0.35)

	_organ_mat = ShaderMaterial.new()
	_organ_mat.shader = SHADER_ANATOMY
	_organ_mat.set_shader_parameter("surface_kind", 1)

	_brain_mat = ShaderMaterial.new()
	_brain_mat.shader = SHADER_ANATOMY
	_brain_mat.set_shader_parameter("surface_kind", 2)

	_gut_mat = ShaderMaterial.new()
	_gut_mat.shader = SHADER_ANATOMY
	_gut_mat.set_shader_parameter("surface_kind", 3)


func _ensure_animations_loaded() -> void:
	if animation_player == null:
		return
	var lib_name := &"guard"
	if animation_player.has_animation_library(lib_name):
		return
	var lib := AnimationLibrary.new()
	var clips := {
		"rifle_walk_to_stop": "res://systems/procedural_gore/assets/character/guard/animations/rifle_walk_to_stop.fbx",
		"standard_walk": "res://systems/procedural_gore/assets/character/guard/animations/standard_walk.fbx",
		"injured_walk": "res://systems/procedural_gore/assets/character/guard/animations/injured_walk.fbx",
	}
	for cname in clips:
		var path: String = clips[cname]
		if not ResourceLoader.exists(path):
			continue
		var ps := load(path) as PackedScene
		if ps == null:
			continue
		var tmp := ps.instantiate()
		var ap := tmp.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if ap != null:
			for an in ap.get_animation_list():
				if an == "RESET":
					continue
				var anim := ap.get_animation(an).duplicate() as Animation
				if cname == "standard_walk":
					anim.loop_mode = Animation.LOOP_LINEAR
				lib.add_animation(cname, anim)
				break
		tmp.free()
	animation_player.add_animation_library(lib_name, lib)
