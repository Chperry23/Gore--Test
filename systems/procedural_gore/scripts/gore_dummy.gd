class_name GoreDummy
extends Node3D

## Procedural dismemberment target. The facade owns the rig, exported tuning,
## public signals and the shot entry point; damage, pose, settle, blast and
## cut geometry live in explicit collaborators.

signal ragdoll_started

signal hit_received(
	region: StringName, damage: float, region_damage: float, total_health: float, severed: bool
)

signal limb_severed(region: StringName)

signal target_eliminated

signal dummy_reset
const RAGDOLL_LAYER := 2
const GIB_REGISTERED_META := &"gore_landing_registered"
## A head gib's cover is the neck hole, not the shirt collar: the collar is a
## garment rung crossing the same plane at about twice the radius. Cut loops
## wider than this keep their retained-body cover but are left off the gib lid.
const HEAD_GIB_CAP_RADIUS := 0.085

## The fresh-blood film on a severed piece: one source for the shared gib skin
## material, the per-surface copy and the dry reset, so the wet look cannot
## drift between the three paths.
const WET_SKIN_ROUGHNESS := 0.17
const WET_SKIN_SPECULAR := 0.82
const WET_SKIN_CLEARCOAT := 0.45
const WET_SKIN_CLEARCOAT_ROUGHNESS := 0.12
@export_group("Rig")
## Optional portable tuning. A profile makes the sentinel's rig reads work on
## another skinned model; without one the exported scene values are used.
@export var profile: GoreProfile
@export var skeleton: Skeleton3D
@export var mesh_instance: MeshInstance3D
@export var animation_player: AnimationPlayer
@export var debris_root: Node3D

@export var blood: GoreBlood
@export var idle_animation: StringName = &"Human Armature|Idle"
@export_range(0.0, 30.0, 0.01) var idle_pose_seconds: float = 0.0
## The clip a wound plays: the target keeps its feet and limps for a moment
## before it returns to the idle stance.
@export_range(0.0, 3.0, 0.01) var injured_reaction_seconds: float = 0.8

@export_group("Body regions")

@export var bone_regions: Dictionary = {
	"head": ["Head", "Neck"],
	"torso": ["Hips", "Spine", "Spine1", "Spine2"],
	"left_arm": ["LeftShoulder", "LeftArm", "LeftForeArm", "LeftHand"],
	"right_arm": ["RightShoulder", "RightArm", "RightForeArm", "RightHand"],
	"left_leg": ["LeftUpLeg", "LeftLeg", "LeftFoot"],
	"right_leg": ["RightUpLeg", "RightLeg", "RightFoot"],
}

@export var region_health: Dictionary = {
	"head": 60.0,
	"torso": 190.0,
	"left_arm": 70.0,
	"right_arm": 70.0,
	"left_leg": 60.0,
	"right_leg": 60.0,
}
@export var damage_multiplier: Dictionary = {
	"head": 2.4,
	"torso": 1.0,
	"left_arm": 0.95,
	"right_arm": 0.95,
	"left_leg": 0.8,
	"right_leg": 0.8,
}

@export var sever_root_bones: Dictionary = {
	"head": "Neck",
	"torso": "Spine1",
	"left_arm": "LeftArm",
	"right_arm": "RightArm",
	"left_leg": "LeftUpLeg",
	"right_leg": "RightUpLeg",
}

@export var stump_attachment_bones: Dictionary = {
	"head": "Spine2",
	"torso": "Spine",
	"left_arm": "LeftShoulder",
	"right_arm": "RightShoulder",
	"left_leg": "Hips",
	"right_leg": "Hips",
}

@export var physical_bone_names: Array[StringName] = [
	&"Hips",
	&"Spine",
	&"Spine1",
	&"Spine2",
	&"Neck",
	&"Head",
	&"LeftShoulder",
	&"LeftArm",
	&"LeftForeArm",
	&"LeftHand",
	&"RightShoulder",
	&"RightArm",
	&"RightForeArm",
	&"RightHand",
	&"LeftUpLeg",
	&"LeftLeg",
	&"LeftFoot",
	&"RightUpLeg",
	&"RightLeg",
	&"RightFoot",
]

@export var collider_radius_by_region: Dictionary = {
	"head": 0.095,
	"torso": 0.125,
	"left_arm": 0.045,
	"right_arm": 0.045,
	"left_leg": 0.06,
	"right_leg": 0.06,
}

@export var collider_radius_by_bone: Dictionary = {
	"Hips": 0.125,
	"Spine": 0.115,
	"Spine1": 0.12,
	"Spine2": 0.115,
	"Neck": 0.05,
	"Head": 0.095,
	"LeftShoulder": 0.055,
	"RightShoulder": 0.055,
	"LeftArm": 0.043,
	"RightArm": 0.043,
	"LeftForeArm": 0.038,
	"RightForeArm": 0.038,
	"LeftHand": 0.034,
	"RightHand": 0.034,
	"LeftUpLeg": 0.068,
	"RightUpLeg": 0.068,
	"LeftLeg": 0.056,
	"RightLeg": 0.056,
	"LeftFoot": 0.045,
	"RightFoot": 0.045,
}
@export var mass_by_region: Dictionary = {
	"head": 4.5,
	"torso": 16.0,
	"left_arm": 2.1,
	"right_arm": 2.1,
	"left_leg": 6.4,
	"right_leg": 6.4,
}

@export_range(0.0, 90.0, 0.5) var idle_arm_drop_degrees: float = 62.0

@export_group("Ragdoll")
@export_range(0.0, 90.0, 0.1) var joint_swing_degrees: float = 48.0
@export_range(0.0, 90.0, 0.1) var joint_twist_degrees: float = 24.0
@export var anatomical_cone_limits: bool = false
@export_range(0.0, 180.0, 1.0) var elbow_flex_degrees: float = 145.0
@export_range(0.0, 180.0, 1.0) var knee_flex_degrees: float = 140.0
@export var mass_by_bone: Dictionary = {
	"Hips": 9.0,
	"Spine": 8.0,
	"Spine1": 7.0,
	"Spine2": 6.5,
	"Neck": 3.0,
	"Head": 4.0,
	"LeftShoulder": 2.6,
	"RightShoulder": 2.6,
	"LeftArm": 2.2,
	"RightArm": 2.2,
	"LeftForeArm": 1.6,
	"RightForeArm": 1.6,
	"LeftHand": 1.3,
	"RightHand": 1.3,
	"LeftUpLeg": 5.6,
	"RightUpLeg": 5.6,
	"LeftLeg": 3.8,
	"RightLeg": 3.8,
	"LeftFoot": 1.6,
	"RightFoot": 1.6,
}
@export_range(0.0, 3.0, 0.01) var distal_angular_damp: float = 1.0
@export_range(0.1, 2.0, 0.01) var ragdoll_gravity_scale: float = 0.9
@export_range(0.0, 4.0, 0.01) var impulse_scale: float = 1.0
@export_range(0.0, 30.0, 0.1) var gib_lifetime_seconds: float = 30.0
@export_range(0.5, 4.0, 0.01) var stump_radius_scale: float = 1.15
## How far the flesh body sits under the garment surface, in metres. The
## shirt and trousers of this model are 1-2 cm outside the body, so 6 mm is
## inside them without crossing into the room.
@export_range(0.001, 0.03, 0.001) var lining_inset_meters: float = 0.004
## Multiplier over `region_health["head"]` required to blow/detach the head
## completely. Crossing `region_health["head"]` kills & exposes the skull
## without cleanly slicing the head off at the neck; catastrophic overkill
## (2+ rifle headshots, shotgun blast, or grenade) decapitates.
@export_range(1.0, 5.0, 0.1) var head_sever_multiplier: float = 2.4
## Live diagnostic logging for every gore subsystem (suppressed in headless).
@export var debug_gore_log: bool = true

const PUSH_REFERENCE_IMPULSE := 7.0
const PUSH_REFERENCE_DAMAGE := 38.0
const PUSH_BUDGET_FLOOR := 0.25
const PUSH_BUDGET_RECOVERY := 1.0
## Grounded dismemberment launch: severed arms and legs shear off and drop
## beside the body under gravity rather than rocketing across the room.
const SEVER_LAUNCH_MULTIPLIER := 0.42
const MAX_FIREARM_SEVER_SPEED := 2.35
const BURST_LAUNCH_MULTIPLIER := 1.4
## A standing hit bends the chest or the struck shoulder and lets that bend
## fall back to the paused idle. A second hit inside the refresh window only
## rewrites the bend.
const FLINCH_SECONDS := 0.28
const FLINCH_REFRESH_SECONDS := 0.15
const FLINCH_TORSO_DEGREES := 18.0
const FLINCH_SHOULDER_DEGREES := 12.0
## A shot whose bone is already gone pushes the stump. The hips take a share
## of that speed so the body turns over the feet. The intact-bone push keeps
## its own cap.
const STUMP_PUSH_SPEED := 1.8
const STUMP_HIP_SHARE := 0.35
const BURST_ARTICULATION_SPIN := 0.08

var _settle_config := GoreSettleConfig.new()

@export_group("Bullet impact")
@export_range(0.0, 12.0, 0.1) var push_speed: float = 3.0
@export_range(0.0, 1.0, 0.01) var push_body_share: float = 0.32
@export_range(0.0, 4.0, 0.05) var push_distance_falloff: float = 0.0
@export_range(0.0, 1.0, 0.01) var push_up_bias: float = 0.18
@export_range(1.0, 3.0, 0.01) var push_first_hit_multiplier: float = 1.6
@export_range(0.0, 0.5, 0.01) var push_repeat_falloff: float = 0.2
@export_range(1.0, 15.0, 0.5) var max_push_speed: float = 7.0:
	get:
		return _settle_config.max_push_speed
	set(value):
		_settle_config.max_push_speed = value
@export_range(0.0, 2.0, 0.01) var push_spin_scale: float = 0.5
@export_range(0.0, 20.0, 0.5) var max_push_spin: float = 9.0:
	get:
		return _settle_config.max_push_spin
	set(value):
		_settle_config.max_push_spin = value

@export_group("Gib presentation")
@export_range(0, 64, 1) var max_active_gibs: int = 48
## A normal cut is the skinned limb only. Meat, bone and chips belong to
## `force_gib_burst` through `spawn_burst_chunks`.
@export_range(0, 8, 1) var secondary_chunks_min: int = 0
@export_range(0, 8, 1) var secondary_chunks_max: int = 0
@export_range(0, 12, 1) var burst_chunks: int = 4
## A torso shot that crosses the region's health collapses the body. It does
## not plane-cut the chest. `force_gib_burst` is the explosion.
@export var lethal_torso_burst: bool = false
@export var gib_trails_enabled: bool = true
@export_range(0.0, 1.0, 0.01) var gib_wetness: float = 0.92
@export_range(0.0, 1.0, 0.01) var gib_cut_wetness: float = 0.95

@export_group("Wounds")
@export var wound_enabled: bool = true
@export_range(0.005, 0.15, 0.001) var wound_radius: float = 0.045
@export_range(1, 48, 1) var max_bullet_wounds: int = 24

@export_group("Settle")
@export var settle_enabled: bool = true:
	get:
		return _settle_config.enabled
	set(value):
		_settle_config.enabled = value
@export_range(0.0, 2.0, 0.01) var settle_speed_threshold: float = 0.5:
	get:
		return _settle_config.speed_threshold
	set(value):
		_settle_config.speed_threshold = value
@export_range(0.0, 6.0, 0.01) var settle_spin_threshold: float = 1.8:
	get:
		return _settle_config.spin_threshold
	set(value):
		_settle_config.spin_threshold = value
@export_range(0.0, 2.0, 0.01) var settle_quiet_seconds: float = 0.35:
	get:
		return _settle_config.quiet_seconds
	set(value):
		_settle_config.quiet_seconds = value
@export_range(0.05, 2.0, 0.01) var settle_ramp_seconds: float = 0.40:
	get:
		return _settle_config.ramp_seconds
	set(value):
		_settle_config.ramp_seconds = value
@export_range(0.0, 30.0, 0.1) var settle_decay_rate: float = 12.0:
	get:
		return _settle_config.decay_rate
	set(value):
		_settle_config.decay_rate = value
@export_range(0.0, 40.0, 0.1) var settle_damp_peak: float = 14.0:
	get:
		return _settle_config.damp_peak
	set(value):
		_settle_config.damp_peak = value
@export_range(0.0, 0.6, 0.01) var settle_joint_bias: float = 0.04:
	get:
		return _settle_config.joint_bias
	set(value):
		_settle_config.joint_bias = value
@export_range(0.0, 200.0, 0.1) var settle_spin_ceiling: float = 120.0:
	get:
		return _settle_config.spin_ceiling
	set(value):
		_settle_config.spin_ceiling = value
@export_range(0.0, 20.0, 0.01) var settle_speed_ceiling: float = 8.0:
	get:
		return _settle_config.speed_ceiling
	set(value):
		_settle_config.speed_ceiling = value
@export_range(0.0, 0.2, 0.001) var settle_sleep_speed: float = 0.02:
	get:
		return _settle_config.sleep_speed
	set(value):
		_settle_config.sleep_speed = value
@export_range(0.0, 1.0, 0.001) var settle_sleep_spin: float = 0.06:
	get:
		return _settle_config.sleep_spin
	set(value):
		_settle_config.sleep_spin = value
@export_range(0.0, 5.0, 0.01) var settle_hold_seconds: float = 2.5:
	get:
		return _settle_config.hold_seconds
	set(value):
		_settle_config.hold_seconds = value
@export_range(0.0, 2.0, 0.01) var settle_airborne_height: float = 0.25:
	get:
		return _settle_config.airborne_height
	set(value):
		_settle_config.airborne_height = value
var _max_total_health: float = 0.0
var _total_health: float = 0.0
var _region_damage: Dictionary = {}
var _severed: Dictionary = {}
var _dead: bool = false
var _ragdoll_active: bool = false
var _push_budget: float = 1.0
var _pending_pushes: Array[Dictionary] = []
var _bodies_root: Node3D
var _physical_bones: Dictionary = {}
var _settle: GoreSettleController
var _pose: GorePoseSync
var _stump_geometry: GoreStumpGeometry
var _blast: GoreBlastModel
var _ragdoll_joints: Dictionary = {}
var _hitbox: GoreHitbox
var _original_mesh: ArrayMesh
var _effect_stamp: int = 0
var _rng := RandomNumberGenerator.new()
var _gib_overlay_material: ShaderMaterial
var _gib_skin_material: StandardMaterial3D
var _meat_material: ShaderMaterial
var _inner_tissue_material: ShaderMaterial
var _lining_material: ShaderMaterial
var _chunk_material: ShaderMaterial
var _bone_material: ShaderMaterial
var _organ_material: ShaderMaterial
var _geometry: GoreBodyGeometry
var _ragdoll_builder: GoreRagdollBuilder
var _gib_presentation: GoreGibPresentation
var _gib_budget := GoreGibBudget.new()
var _gib_physics_material: PhysicsMaterial
var _burst_in_progress := false
var _burst_triggered := false
var _injured_left := 0.0
var _flinch_bone := -1
var _flinch_base := Quaternion.IDENTITY
var _flinch_bend := Quaternion.IDENTITY
var _flinch_direction := Vector3.FORWARD
var _flinch_region: StringName = &"torso"
## Hits on a region, and the physics frame of the latest one. A volley that
## lands within two frames is one hit, so nine pellets do not each open the chest.
var _region_hits: Dictionary = {}
var _region_hit_frame: Dictionary = {}
## Opt-in presentation. `current` is the shipped read the gates measure.
## The other styles change thresholds only after `set_gore_style`.
var gore_style: StringName = &"current"
## Shirt/skin copy for tanky scraps. Wound count stays 0 so a scrap is solid.
var _shell_cloth_material: ShaderMaterial
## Negative leaves the ragdoll builder on its shipped constants.
var style_joint_bias := -1.0
var style_joint_softness := -1.0
var style_body_angular_damp := -1.0
var style_proximal_angular_damp := -1.0
var _flinch_torso_degrees := FLINCH_TORSO_DEGREES
var _flinch_shoulder_degrees := FLINCH_SHOULDER_DEGREES
var _style_base_health: Dictionary = {}
var _style_base_swing := 48.0
var _style_base_twist := 24.0
var _style_base_distal := 1.0
var _style_base_gravity := 0.9
var _style_base_push := 3.0
var _organs_seated := false
var _seated_organs: Array = []
## Unified per-pixel layered wound ledger (up to 16 progressive wounds across
## all body regions) and mirror list kept for diagnostics.
var _wound_ledger := GoreWoundLedger.new()
var _wound_rng := RandomNumberGenerator.new()
var _wounds: Array[Dictionary] = []
## Tracks distal elbow/knee sub-limb severs so the upper limb can still be
## severed at the shoulder/hip on subsequent hits.
var _partial_severed: Dictionary = {}
var _region_debris_count: Dictionary = {}
var _eviscerated_organs: Dictionary = {}
var _debug_force_headless := false
var _warmup_root: Node3D
var _warmup_frames_left := 0

func _ready() -> void:
	_adopt_profile()
	_cache_style_base()
	_rng.randomize()
	_wound_rng.randomize()
	add_to_group(&"gore_dummy")
	_geometry = GoreBodyGeometry.new(self)
	_ragdoll_builder = GoreRagdollBuilder.new(self)
	_settle = GoreSettleController.new(
		self,
		func() -> Dictionary: return _physical_bones,
		func() -> Dictionary: return _ragdoll_joints,
		debris_root,
		func() -> bool: return _ragdoll_active,
		_settle_config
	)
	_pose = GorePoseSync.new(
		skeleton,
		animation_player,
		idle_animation,
		idle_pose_seconds,
		idle_arm_drop_degrees,
		func() -> Dictionary: return _physical_bones,
		func() -> bool: return _ragdoll_active,
		Callable(self, "_clear_generated_ragdoll"),
		Callable(self, "_rebuild_generated_ragdoll"),
		profile.idle_root_bone if profile != null else &"Hips"
	)
	_gib_budget.limit = max_active_gibs
	if blood == null:
		blood = GoreBlood.new()
		blood.name = "Blood"
		add_child(blood)
	# Detached limbs, organs, chunks, and blood decals must live in world space
	# rather than inheriting GoreDummy's walk/turn transform.
	if debris_root != null:
		debris_root.top_level = true
		debris_root.global_transform = Transform3D.IDENTITY
	# A Mixamo export splits the body by material and gives each piece its own
	# bind, while every cut, lining, hitbox and gib here reads one mesh. Bake
	# the pieces into one rest-space mesh under one skin *before* the bones are
	# renamed: the import's named binds must still find the imported names.
	var pieces: Array[MeshInstance3D] = []
	for found in find_children("*", "MeshInstance3D", true, false):
		var piece := found as MeshInstance3D
		if piece != null and piece.mesh != null and piece.skin != null:
			pieces.append(piece)
	var baked := GoreRig.bake(skeleton, pieces)
	if baked.get("mesh") == null and not pieces.is_empty():
		# Renaming the bones would break the still-attached named binds, so an
		# unbakeable body is reported and left as imported instead of corrupted.
		push_error("GoreDummy: the skinned body did not bake; bones left unrenamed")
		return
	if baked.get("mesh") != null:
		mesh_instance.mesh = baked["mesh"]
		mesh_instance.skin = baked["skin"]
		for piece in pieces:
			if piece == mesh_instance:
				continue
			piece.visible = false
			# Freed now, not at the end of the frame: renaming the skeleton
			# later this frame must not see the merged piece's stale bind.
			piece.free()
	# The clip files and the exported bone tables name bones in plain form
	# while the import keeps the Mixamo spelling, so the skeleton is renamed
	# before the idle clip plays or any table looks a bone up by name.
	GorePoseSync.normalize_rig(self, skeleton)
	# One merged clip library serves the target: the idle stance, the injured
	# reaction and the AI's gait all play the same download.
	GoreAnimationSet.attach(skeleton, animation_player)
	_original_mesh = mesh_instance.mesh
	_build_shared_resources()
	# The one-face garment covers no body, so give it one: the lining is the
	# flesh surface an opening shows instead of the garment's backface. It is
	# built once here, so a reset and a transplant keep the same body.
	var lined := _geometry.flesh_lining(_original_mesh, _lining_material, lining_inset_meters)
	if lined != null:
		_original_mesh = lined
		mesh_instance.mesh = lined
	_stump_geometry = GoreStumpGeometry.new(
		self,
		skeleton,
		mesh_instance,
		_inner_tissue_material,
		func(bone_idx: int) -> Transform3D: return _current_bone_pose(bone_idx),
		stump_attachment_bones,
		collider_radius_by_region,
		collider_radius_by_bone,
		stump_radius_scale,
		profile.interior_fills if profile != null else [],
		profile.stump_policy if profile != null else {}
	)
	_stump_geometry.set_anatomy_materials(_organ_material, _bone_material)
	_blast = GoreBlastModel.new(
		skeleton,
		region_health,
		bone_regions,
		Callable(self, "apply_shot"),
		func() -> bool: return _ragdoll_active,
		func() -> Vector3: return global_position
	)
	_reset_health()
	_pose.idle()
	_rebuild_generated_ragdoll()
	_stump_geometry.add_interior_fill()
	_stump_geometry.seat_organ_shell(_organ_material)
	_geometry.rebuild_surface_cache()
	_wound_ledger.apply_to_materials(mesh_instance, _lining_material)
	if blood != null:
		blood.debug_log = debug_gore_log
	_start_shader_warmup()
	_log_init_state()


func _gore_log(tag: String, msg: String) -> void:
	if not debug_gore_log:
		return
	if DisplayServer.get_name() == "headless" and not _debug_force_headless:
		return
	print("[GORE %s] %s" % [tag, msg])


func _log_init_state() -> void:
	if mesh_instance == null or mesh_instance.mesh == null:
		_gore_log("INIT", "ERROR: mesh_instance or mesh is null")
		return
	var mesh := mesh_instance.mesh
	var outer_count := 0
	var lining_count := 0
	var custom0_ok := 0
	var surf_desc := PackedStringArray()
	for s in mesh.get_surface_count():
		var mat := mesh.surface_get_material(s)
		var is_lining := mat == _lining_material
		if is_lining:
			lining_count += 1
		else:
			outer_count += 1
		var arrays := mesh.surface_get_arrays(s)
		var vcount := (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() if arrays[Mesh.ARRAY_VERTEX] != null else 0
		var c0 = arrays[Mesh.ARRAY_CUSTOM0]
		var has_c0 := c0 is PackedFloat32Array and (c0 as PackedFloat32Array).size() >= vcount * 4 and vcount > 0
		if has_c0:
			custom0_ok += 1
		surf_desc.append("s%d(%s,v=%d,c0=%s)" % [s, "lining" if is_lining else "outer", vcount, "OK" if has_c0 else "MISSING"])
	_gore_log(
		"INIT",
		"surfaces=%d (outer=%d lining=%d custom0=%d/%d) cache_samples=%d style=%s head_lethal=%.0f head_sever=%.0f | %s"
		% [
			mesh.get_surface_count(),
			outer_count,
			lining_count,
			custom0_ok,
			mesh.get_surface_count(),
			_geometry.surface_cache_sample_count() if _geometry != null else 0,
			String(gore_style),
			float(region_health.get("head", 60.0)),
			float(region_health.get("head", 60.0)) * head_sever_multiplier,
			" ".join(surf_desc),
		]
	)

func get_total_health() -> float:
	return _total_health

func get_max_total_health() -> float:
	return _max_total_health

func is_ragdoll_active() -> bool:
	return _ragdoll_active


## Scripted knockdown: starts the ragdoll without a cut. The room and the
## harness gates call it where a target is knocked down on purpose. A shot
## reaches it on a kill. A living sever stays standing.
func collapse() -> void:
	if _ragdoll_active:
		return
	_settle.release_lock()
	_injured_left = 0.0
	_start_ragdoll()


## A wound: the target keeps its feet. The paused idle stays the current clip.
## The chest bends about 18° along the shot, or the struck shoulder about 12°.
## The bend decays over `FLINCH_SECONDS`, then the idle pose returns. A second
## hit while more than `FLINCH_REFRESH_SECONDS` remain only refreshes that bend.
func react_injured() -> void:
	if _ragdoll_active or skeleton == null:
		return
	var bone_name := "Spine1"
	var degrees := _flinch_torso_degrees
	if _flinch_region == &"left_arm":
		bone_name = "LeftShoulder"
		degrees = _flinch_shoulder_degrees
	elif _flinch_region == &"right_arm":
		bone_name = "RightShoulder"
		degrees = _flinch_shoulder_degrees
	var idx := skeleton.find_bone(bone_name)
	if idx < 0:
		idx = skeleton.find_bone("Spine1")
		degrees = _flinch_torso_degrees
	if idx < 0:
		return
	var refresh := _flinch_bone == idx and _injured_left > FLINCH_REFRESH_SECONDS
	if _flinch_bone >= 0 and _flinch_bone != idx:
		skeleton.set_bone_pose_rotation(_flinch_bone, _flinch_base)
	if not refresh:
		# Hold the paused idle. This does not start injured_walk, and a hit
		# that is already inside the refresh window does not call it again.
		_pose.idle()
		_flinch_base = skeleton.get_bone_pose_rotation(idx)
		_flinch_bone = idx
	_flinch_bend = _bend_along_shot(idx, _flinch_direction, degrees)
	_injured_left = FLINCH_SECONDS
	_apply_flinch(1.0)


## Parent-space bend that tips the bone's up axis along the shot.
func _bend_along_shot(bone_idx: int, direction: Vector3, degrees: float) -> Quaternion:
	var parent := skeleton.get_bone_parent(bone_idx)
	var parent_basis := skeleton.global_transform.basis
	if parent >= 0:
		parent_basis = (skeleton.global_transform * skeleton.get_bone_global_pose(parent)).basis
	var local_dir := parent_basis.inverse() * direction
	if local_dir.length_squared() < 0.000001:
		local_dir = Vector3.FORWARD
	local_dir = local_dir.normalized()
	var axis := Vector3.UP.cross(local_dir)
	if axis.length_squared() < 0.000001:
		axis = Vector3.RIGHT
	return Quaternion(axis.normalized(), deg_to_rad(degrees))


func _apply_flinch(weight: float) -> void:
	if _flinch_bone < 0 or skeleton == null or _ragdoll_active:
		return
	var bend := Quaternion.IDENTITY.slerp(_flinch_bend, clampf(weight, 0.0, 1.0))
	skeleton.set_bone_pose_rotation(_flinch_bone, bend * _flinch_base)


## The animation player can write the paused idle after `_process`. Re-apply
## the bend once that write has finished so the pose holds for the frame.
func _hold_flinch() -> void:
	if _injured_left <= 0.0 or _ragdoll_active:
		return
	_apply_flinch(clampf(_injured_left / FLINCH_SECONDS, 0.0, 1.0))

func get_region_damage(region: StringName) -> float:
	return float(_region_damage.get(String(region), 0.0))

func region_for_bone(bone_name: StringName) -> StringName:
	return _region_for_bone(bone_name)

func physical_bone_position(bone_name: StringName) -> Vector3:
	var body := _physical_bones.get(String(bone_name)) as GoreBone
	if body and is_instance_valid(body):
		return body.global_position
	if skeleton:
		var idx := skeleton.find_bone(String(bone_name))
		if idx >= 0:
			return skeleton.global_transform * skeleton.get_bone_global_pose(idx).origin
	return global_position

func is_region_severed(region: StringName) -> bool:
	return bool(_severed.get(String(region), false))

func force_gib_burst() -> void:
	if _burst_in_progress or _burst_triggered:
		return
	_burst_in_progress = true
	_burst_triggered = true
	_settle.release_lock()
	_start_ragdoll()
	_yaw_burst_ragdoll(_rng.randf_range(-0.5, 0.5))
	# The shell goes away before the burst heart, so the cavity is not two hearts.
	_stump_geometry.hide_organ_shell()
	var segment := torso_segment()
	var spine_idx := skeleton.find_bone(String(segment[0]))
	if spine_idx < 0:
		spine_idx = skeleton.find_bone(String(segment[1]))
	var center := skeleton.global_transform * _current_bone_pose(spine_idx).origin
	var regions: Array[StringName] = [
		&"head", &"left_arm", &"right_arm", &"left_leg", &"right_leg"
	]
	for i in range(regions.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var swap := regions[i]
		regions[i] = regions[j]
		regions[j] = swap
	for region in regions:
		if is_region_severed(region):
			continue
		var root_idx := skeleton.find_bone(String(sever_root_bones.get(String(region), "")))
		if root_idx < 0:
			continue
		var cut_world := skeleton.global_transform * _current_bone_pose(root_idx).origin
		var outward := cut_world - center
		if outward.length_squared() < 0.0001:
			outward = Vector3.FORWARD
		_sever_region(
			region,
			cut_world,
			Vector3.UP,
			_jitter_direction(outward.normalized(), 0.16),
			_launch_speed(BURST_LAUNCH_MULTIPLIER) * _rng.randf_range(0.88, 1.12),
			false
		)
	# The torso tears in two at the spine instead of surviving as one hollow
	# husk: the chest leaves as a big gib and the pelvis stays on the ragdoll.
	# It runs after the limbs so the chest piece is the chest alone; severed
	# first, the same plane would carry both arms and the head off with it.
	if not is_region_severed(&"torso"):
		var torso_idx := skeleton.find_bone(String(sever_root_bones.get("torso", "")))
		if torso_idx >= 0:
			var chest := skeleton.global_transform * _current_bone_pose(torso_idx).origin
			var away := chest - center
			_sever_region(
				&"torso",
				chest,
				Vector3.UP,
				_jitter_direction(away.normalized() if away.length_squared() > 0.0001 else Vector3.UP, 0.2),
				_launch_speed(BURST_LAUNCH_MULTIPLIER) * _rng.randf_range(0.7, 0.9),
				false
			)
	if blood:
		blood.spawn_sever_effect(center, Vector3.UP, Vector3.FORWARD)
		blood.spawn_gib_burst(center, Vector3.UP)
		blood.spawn_pool_below(center)
	_stir_burst_ragdoll()
	_gib_presentation.spawn_burst_chunks(center, burst_chunks)
	_total_health = 0.0
	if not _dead:
		_dead = true
		target_eliminated.emit()
	_burst_in_progress = false

func seed_run(run_seed: int) -> void:
	_rng.seed = run_seed
	_wound_rng.seed = run_seed + 3
	if blood:
		blood.seed_run(run_seed + 1)
	if _gib_presentation:
		_gib_presentation.seed_run(run_seed + 2)

func register_gib(gib: GoreGib) -> void:
	if gib == null or gib.has_meta(GIB_REGISTERED_META):
		return
	gib.set_meta(GIB_REGISTERED_META, true)
	gib.landed.connect(_on_gib_landed.bind(_effect_stamp))
	gib.trail_mark.connect(_on_gib_trail.bind(_effect_stamp))

func apply_blast(center: Vector3, blast_damage: float, radius: float) -> Dictionary:
	return _blast.apply(center, blast_damage, radius)


func apply_shot(
	hit_position: Vector3,
	hit_normal: Vector3,
	direction: Vector3,
	damage: float,
	impulse: float,
	region: StringName = &"",
	bone_name: StringName = &"",
	world_surface: bool = false
) -> Dictionary:
	if region == &"":
		region = _region_for_bone(bone_name)
	if not region_health.has(String(region)):
		region = &"torso"
	if is_region_severed(region):
		# Shots hitting an already-severed stump still splatter and jolt the
		# retained stump instead of vanishing silently, without adding pools or
		# altering health.
		if not world_surface:
			if blood:
				blood.spawn_directional_puff(
					hit_position, hit_normal, direction, maxf(damage, 12.0)
				)
			if _ragdoll_active:
				_queue_stump_push(region, direction)
		return {
			"region": region,
			"damage": 0.0,
			"region_damage": get_region_damage(region),
			"total_health": _total_health,
			"severed": false,
			"dead": _dead,
			"ignored": true,
		}
	var multiplier: float = float(damage_multiplier.get(String(region), 1.0))
	var applied_damage: float = maxf(damage, 0.0) * multiplier
	_region_damage[String(region)] = get_region_damage(region) + applied_damage
	_total_health = maxf(0.0, _total_health - applied_damage)
	var region_limit := float(region_health.get(String(region), 100.0))
	# Headshots kill cleanly at `region_health["head"]` and expose the skull
	# without guillotine-slicing the head off. Complete decapitation requires
	# catastrophic overkill (`region_health["head"] * head_sever_multiplier`).
	# Torso reaches 0 cleanly without involuntary auto-burst.
	var sever_threshold := (
		region_limit * head_sever_multiplier
		if region == &"head"
		else region_limit
	)
	var should_sever: bool = (
		region != &"torso"
		and get_region_damage(region) >= sever_threshold
	)
	var was_ragdolled := _ragdoll_active
	var severed: bool = false
	var cut_plan := _resolve_sever_cut(region, bone_name)
	if should_sever:
		severed = _sever_region(
			region,
			hit_position,
			hit_normal,
			direction,
			minf(_launch_speed(SEVER_LAUNCH_MULTIPLIER, impulse), MAX_FIREARM_SEVER_SPEED),
			false,
			String(cut_plan["root_bone"]),
			String(cut_plan["attachment_bone"]),
			bool(cut_plan["partial"])
		)
	var head_lethal := region == &"head" and get_region_damage(&"head") >= float(region_health.get("head", 60.0))
	if head_lethal:
		_total_health = 0.0
	var torso_limit := float(region_health.get("torso", 190.0))
	var torso_crossed := get_region_damage(&"torso") >= torso_limit
	if torso_crossed:
		_total_health = 0.0
		if (lethal_torso_burst or gore_style == &"happy_wheels") and not _burst_in_progress:
			_come_apart(direction)
	var was_dead := _dead
	var leg_severed := severed and (region == &"left_leg" or region == &"right_leg")
	var killing := _total_health <= 0.0 or (region == &"head" and severed) or head_lethal
	if not _dead and killing:
		_dead = true
	_settle.release_lock()
	# Lethal damage, headshots, or losing a leg drops the body immediately into
	# ragdoll so a legless target never hovers in mid-air. Living arm severs
	# and non-lethal wounds keep the target standing.
	_flinch_direction = direction
	_flinch_region = region
	if killing or leg_severed:
		collapse()
	else:
		react_injured()
	_apply_bullet_push(
		region, bone_name, hit_position, direction, impulse, applied_damage, not was_ragdolled
	)
	# Record a per-pixel progressive layered wound on ANY intact body region
	# (arms, forearms, thighs, shins, torso, head) before blood FX so exit
	# spray intensity scales cleanly with wound stage.
	var wound_stage := 1
	if not world_surface and not severed:
		wound_stage = _record_progressive_wound(
			region,
			hit_position,
			hit_normal,
			bone_name,
			applied_damage,
			gore_style != &"tanky"
		)
	_gore_log(
		"HIT",
		"region=%s bone=%s raw=%.1f applied=%.1f reg_dmg=%.1f/%.1f (sever_at=%.1f) hp=%.1f stage=%d severed=%s partial=%s head_lethal=%s ragdoll=%s"
		% [
			String(region),
			String(bone_name),
			damage,
			applied_damage,
			get_region_damage(region),
			region_limit,
			sever_threshold,
			_total_health,
			wound_stage,
			str(severed),
			str(bool(cut_plan["partial"])),
			str(head_lethal),
			str(_ragdoll_active),
		]
	)
	if blood:
		if not severed:
			blood.spawn_exit_spray(hit_position, hit_normal, direction, applied_damage, wound_stage)
		if severed:
			blood.start_bleeding(_bleed_anchor())
			blood.spawn_pool_below(hit_position, true)
			var stump_bone := StringName(String(cut_plan["attachment_bone"]))
			blood.follow_stump_pulses(
				Callable(self, "physical_bone_position").bind(stump_bone), direction
			)
		if world_surface:
			blood.spawn_world_splat(hit_position, hit_normal, _rng.randf_range(0.3, 0.6), direction)
	if gore_style == &"tanky" and not world_surface and not severed:
		_rip_outer_shell(region, hit_position, hit_normal, direction)
		if blood:
			var bleed_normal := hit_normal
			if hit_normal.length_squared() > 0.000001:
				bleed_normal = (hit_normal.normalized() * 0.45 + Vector3.UP * 0.75).normalized()
			blood.spawn_impact(hit_position, bleed_normal, bleed_normal, 42.0, false, false)
	if gore_style == &"happy_wheels" and severed:
		_spawn_happy_bits(hit_position, hit_normal, direction)
	if not world_surface:
		_spawn_progressive_debris(
			region, hit_position, hit_normal, direction, applied_damage, wound_stage, bone_name
		)
	if not was_dead:
		hit_received.emit(
			region, applied_damage, get_region_damage(region), _total_health, severed
		)
	if not was_dead and _dead:
		target_eliminated.emit()
	return {
		"region": region,
		"damage": applied_damage,
		"region_damage": get_region_damage(region),
		"total_health": _total_health,
		"severed": severed,
		"dead": _dead,
	}


## One impact on a region. Pellets that land within two physics frames share it.
## Returns the hit number, or -1 when this shot is part of a volley already counted.
func _note_region_hit(region: StringName) -> int:
	var key := String(region)
	var frame := Engine.get_physics_frames()
	var previous := int(_region_hit_frame.get(key, -999))
	if _region_hits.has(key) and frame - previous <= 2:
		return -1
	var count := int(_region_hits.get(key, 0)) + 1
	_region_hits[key] = count
	_region_hit_frame[key] = frame
	return count


## The first hit on a region is a wound. Later hits add wet meat, bone chips,
## and — once the torso cavity is opened — eviscerate the actual seated ribs,
## heart, viscera coils, lungs, and vertebra out onto the floor as independent
## world-space physics gibs (never spawning identical leg femurs out of the chest).
func _spawn_progressive_debris(
	region: StringName,
	hit_position: Vector3,
	hit_normal: Vector3,
	direction: Vector3,
	_applied_damage: float,
	wound_stage: int = 1,
	hit_bone: StringName = &""
) -> void:
	if _gib_presentation == null or gore_style == &"left4dead" or gore_style == &"tanky":
		return
	var hits := _note_region_hit(region)
	if hits <= 1:
		return
	var key := String(region)
	var emitted := int(_region_debris_count.get(key, 0))
	var max_spills := 8 if region == &"torso" else 3
	if emitted >= max_spills:
		return
	_region_debris_count[key] = emitted + 1
	var out_dir := direction
	if hit_normal.length_squared() > 0.000001:
		out_dir = hit_normal.normalized() * 0.75 + direction.normalized() * 0.35
	if out_dir.length_squared() < 0.000001:
		out_dir = Vector3.UP
	out_dir = out_dir.normalized()

	if region == &"torso":
		# Hit 2 matches the single-chunk torso progression (`blood-presentation`).
		if hits == 2:
			_gib_presentation.spawn_progressive_debris(
				hit_position, out_dir, 2.0, 1, false, false
			)
			_gore_log("DEBRIS", "region=torso hit=2 emitted=%d/%d chunks=1" % [emitted + 1, max_spills])
			return
		# Hits 3+ spill real internal anatomy out of the open chest/abdomen cavity
		# matching where the shot landed (upper chest vs lower abdomen).
		var lower_belly := hit_bone == &"Hips" or hit_bone == &"Spine"
		var organ_seq: Array[String] = ["Rib", "Heart", "Viscera", "Lungs", "Rib", "Vertebra", "Chunk"]
		if lower_belly:
			organ_seq = ["Viscera", "Rib", "Lungs", "Heart", "Rib", "Vertebra", "Chunk"]
		var chosen := "Chunk"
		for candidate in organ_seq:
			if candidate == "Rib":
				var ribs_out := int(_eviscerated_organs.get("Rib", 0))
				var want_first_rib := (not lower_belly and emitted == 1) or (lower_belly and emitted == 2)
				var want_second_rib := emitted >= 5
				if (ribs_out == 0 and want_first_rib) or (ribs_out < 2 and want_second_rib):
					chosen = "Rib"
					break
			elif candidate != "Chunk" and not _eviscerated_organs.has(candidate):
				chosen = candidate
				break
		if chosen == "Rib":
			_eviscerated_organs["Rib"] = int(_eviscerated_organs.get("Rib", 0)) + 1
		elif chosen != "Chunk":
			_eviscerated_organs[chosen] = true
		var spawn_origin := hit_position + out_dir * 0.04
		if _stump_geometry != null and (chosen == "Heart" or chosen == "Viscera" or chosen == "Lungs"):
			var ev := _stump_geometry.eviscerate_organ_shell(chosen)
			if bool(ev.get("found", false)):
				spawn_origin = (ev["position"] as Vector3) + out_dir * 0.04
		var gib := _gib_presentation.spawn_eviscerated_organ(
			chosen, spawn_origin, out_dir, 1.05
		)
		# Pair rib/vertebra knocks with a wet meat chunk for fuller visual read.
		if chosen == "Rib" or chosen == "Vertebra":
			_gib_presentation.spawn_progressive_debris(
				hit_position, out_dir, 1.15, 1, false, false
			)
		_gore_log(
			"EVISCERATE",
			"region=torso hit=%d stage=%d spilled=%s pos=(%.2f,%.2f,%.2f) top_level=%s"
			% [
				hits,
				wound_stage,
				chosen,
				spawn_origin.x,
				spawn_origin.y,
				spawn_origin.z,
				str(gib.top_level if gib != null else false),
			]
		)
		return

	# Arms, legs, and head: meat chunk + bone chip on hit 3 (or Stage 2+ head).
	var chunks := 1
	var expose_bone := hits == 3 or (region == &"head" and wound_stage >= 2)
	_gib_presentation.spawn_progressive_debris(
		hit_position, out_dir, 2.0, chunks, expose_bone, false
	)
	_gore_log(
		"DEBRIS",
		"region=%s hit=%d emitted=%d/%d chunks=%d bone_chip=%s"
		% [key, hits, emitted + 1, max_spills, chunks, str(expose_bone)]
	)


## The lab and the harness both call this. The shipped style restores the
## values the gates measure. The other styles are opt-in.
func set_gore_style(style: StringName) -> String:
	gore_style = _canon_style(style)
	_apply_gore_style()
	if is_inside_tree() and not _ragdoll_active:
		_clear_generated_ragdoll()
		_rebuild_generated_ragdoll()
	return style_label()


func get_gore_style() -> StringName:
	return gore_style


func cycle_gore_style() -> String:
	var order: Array[StringName] = [&"current", &"happy_wheels", &"left4dead", &"tanky"]
	var index := order.find(gore_style)
	if index < 0:
		index = 0
	return set_gore_style(order[(index + 1) % order.size()])


func style_label() -> String:
	match gore_style:
		&"happy_wheels":
			return "HAPPY WHEELS"
		&"left4dead":
			return "LEFT 4 DEAD"
		&"tanky":
			return "TANKY"
		_:
			return "CURRENT"


## A follow-up hit on a detached limb, organ or chunk. Blood marks the hit and
## the piece becomes smaller fragments, inside the gib cap.
func break_gib(
	gib: GoreGib,
	hit_position: Vector3,
	hit_normal: Vector3,
	direction: Vector3,
	damage: float
) -> void:
	if gib == null or not is_instance_valid(gib) or _gib_presentation == null:
		return
	_drop_seated(gib)
	if blood:
		blood.spawn_directional_puff(hit_position, hit_normal, direction, maxf(damage, 8.0))
	_gib_presentation.break_piece(gib, hit_position, direction)
	if is_instance_valid(gib):
		# The hit arrives inside the projectile's physics step, which still
		# holds this body. Hide it now and free it at the end of the frame.
		gib.visible = false
		gib.collision_layer = 0
		gib.collision_mask = 0
		gib.set_physics_process(false)
		gib.queue_free()


func _cache_style_base() -> void:
	_style_base_health = region_health.duplicate(true)
	_style_base_swing = joint_swing_degrees
	_style_base_twist = joint_twist_degrees
	_style_base_distal = distal_angular_damp
	_style_base_gravity = ragdoll_gravity_scale
	_style_base_push = push_speed


func _canon_style(style: StringName) -> StringName:
	var key := String(style).to_lower().replace(" ", "").replace("_", "").replace("-", "")
	if key == "happywheels" or key == "happy":
		return &"happy_wheels"
	if key == "left4dead" or key == "l4d":
		return &"left4dead"
	if key == "tanky":
		return &"tanky"
	return &"current"


func _apply_gore_style() -> void:
	_write_health(_style_base_health)
	joint_swing_degrees = _style_base_swing
	joint_twist_degrees = _style_base_twist
	distal_angular_damp = _style_base_distal
	ragdoll_gravity_scale = _style_base_gravity
	push_speed = _style_base_push
	style_joint_bias = -1.0
	style_joint_softness = -1.0
	style_body_angular_damp = -1.0
	style_proximal_angular_damp = -1.0
	_flinch_torso_degrees = FLINCH_TORSO_DEGREES
	_flinch_shoulder_degrees = FLINCH_SHOULDER_DEGREES
	if gore_style == &"happy_wheels":
		# Easy limbs and a body that comes apart. The standing ragdoll keeps
		# JOINT_BIAS, its damp, and its self-collision. Floppy is the chain hinge.
		_write_health({
			"head": 18.0,
			"torso": 80.0,
			"left_arm": 16.0,
			"right_arm": 16.0,
			"left_leg": 20.0,
			"right_leg": 20.0,
		})
	elif gore_style == &"left4dead":
		push_speed = 4.6
		_flinch_torso_degrees = 32.0
		_flinch_shoulder_degrees = 20.0
	elif gore_style == &"tanky":
		# Above a rifle or MAC-10 spray, so sections stay attached. A close
		# blast still crosses a limb or the head.
		_write_health({
			"head": 640.0,
			"torso": 1100.0,
			"left_arm": 270.0,
			"right_arm": 270.0,
			"left_leg": 220.0,
			"right_leg": 220.0,
		})
	_reset_health()


func _write_health(values: Dictionary) -> void:
	if _style_base_health.is_empty():
		return
	for key in _style_base_health.keys():
		var next: float = float(_style_base_health[key])
		if values.has(key):
			next = float(values[key])
		region_health[key] = next


## Happy Wheels pops the remaining limbs when the torso gives out. The organs
## stay seated; this does not call the burst.
func _come_apart(direction: Vector3) -> void:
	var regions: Array[StringName] = [
		&"head", &"left_arm", &"right_arm", &"left_leg", &"right_leg"
	]
	var outward := direction
	if outward.length_squared() < 0.000001:
		outward = Vector3.FORWARD
	outward = outward.normalized()
	for region in regions:
		if is_region_severed(region):
			continue
		var root_name := String(sever_root_bones.get(String(region), ""))
		var root_idx := skeleton.find_bone(root_name)
		if root_idx < 0:
			continue
		var cut_world: Vector3 = skeleton.global_transform * _current_bone_pose(root_idx).origin
		_sever_region(
			region,
			cut_world,
			outward,
			outward,
			_launch_speed(SEVER_LAUNCH_MULTIPLIER),
			false
		)


func _spawn_happy_bits(hit_position: Vector3, hit_normal: Vector3, direction: Vector3) -> void:
	if _gib_presentation == null:
		return
	var out_dir := direction
	if hit_normal.length_squared() > 0.000001:
		out_dir = hit_normal.normalized() * 0.75 + direction.normalized() * 0.35
	if out_dir.length_squared() < 0.000001:
		out_dir = Vector3.UP
	_gib_presentation.spawn_progressive_debris(
		hit_position, out_dir.normalized(), 1.6, 2, false, false
	)


func _seat_organs(wound_normal: Vector3) -> void:
	if _organs_seated or gore_style == &"left4dead" or _gib_presentation == null:
		return
	var chest := _physical_bones.get("Spine1") as Node3D
	if chest == null or not is_instance_valid(chest):
		chest = _physical_bones.get("Spine2") as Node3D
	_seated_organs = _gib_presentation.seat_cavity_organs(chest, wound_normal)
	_organs_seated = not _seated_organs.is_empty()


func _release_one_organ(direction: Vector3) -> void:
	if _seated_organs.is_empty():
		return
	var entry: Dictionary = _seated_organs.pop_front()
	_pull_organ(entry, direction, 0.85)


func _release_cavity(direction: Vector3, speed: float) -> void:
	if gore_style == &"left4dead":
		return
	if not _organs_seated:
		_seat_organs(direction if direction.length_squared() > 0.000001 else Vector3.FORWARD)
	var pending := _seated_organs.duplicate()
	_seated_organs.clear()
	for entry in pending:
		_pull_organ(entry, direction, speed)


func _pull_organ(entry: Dictionary, direction: Vector3, speed: float) -> void:
	var gib := entry.get("gib") as GoreGib
	if gib == null or not is_instance_valid(gib):
		return
	var dir := direction
	if dir.length_squared() < 0.000001:
		dir = Vector3.FORWARD
	# Short enough to leave the wound and drop, not to cross the room.
	gib.pull_free(dir.normalized() * clampf(speed, 0.0, 1.15))


func _drop_seated(gib: GoreGib) -> void:
	for i in range(_seated_organs.size() - 1, -1, -1):
		var entry: Dictionary = _seated_organs[i]
		if entry.get("gib") == gib:
			_seated_organs.remove_at(i)


func _sync_seated_organs() -> void:
	var chest := _physical_bones.get("Spine1") as Node3D
	if chest == null or not is_instance_valid(chest):
		chest = _physical_bones.get("Spine2") as Node3D
	if chest == null or not is_instance_valid(chest):
		return
	for entry in _seated_organs:
		var gib := entry.get("gib") as GoreGib
		if gib == null or not is_instance_valid(gib) or not gib.seated:
			continue
		var local: Transform3D = entry.get("local", Transform3D.IDENTITY)
		# Mid-torso, then just clear of the shirt on the sky side, so the
		# organs stay in the wound instead of inside the mesh or in the air.
		var mid := chest.global_position
		var hips := _physical_bones.get("Hips") as Node3D
		if hips != null and is_instance_valid(hips):
			mid = (chest.global_position + hips.global_position) * 0.5
		var origin: Vector3 = mid + chest.global_transform.basis * local.origin + Vector3.UP * 0.09
		gib.global_transform = Transform3D(chest.global_transform.basis, origin)


func reset_dummy() -> void:
	_settle.restore_settings()
	_settle.reset_state()
	_effect_stamp += 1
	if blood:
		blood.reset_effects()
		blood.restore_body_overlay(mesh_instance)
	_clear_generated_ragdoll()
	_stump_geometry.clear()
	_gib_budget.clear()
	for child in get_children():
		if child is GoreGib:
			child.free()
	if debris_root:
		debris_root.top_level = true
		debris_root.global_transform = Transform3D.IDENTITY
		for child in debris_root.get_children():
			child.free()
	_burst_in_progress = false
	_burst_triggered = false
	_injured_left = 0.0
	_flinch_bone = -1
	_region_hits.clear()
	_region_hit_frame.clear()
	_seated_organs.clear()
	_organs_seated = false
	_push_budget = 1.0
	_pending_pushes.clear()
	mesh_instance.mesh = _original_mesh
	_region_damage.clear()
	_severed.clear()
	_partial_severed.clear()
	_region_debris_count.clear()
	_eviscerated_organs.clear()
	_dead = false
	_ragdoll_active = false
	_settle.end_penetration()
	_reset_health()
	_pose.idle()
	_pose.restore_snapshot()
	_rebuild_generated_ragdoll()
	# `clear()` frees the meat cores; without rebuilding them every reset left
	# a hollow torso the cut could see straight through.
	_stump_geometry.add_interior_fill()
	_stump_geometry.seat_organ_shell(_organ_material)
	_wound_ledger.clear()
	_wounds = _wound_ledger.wounds()
	_wound_ledger.apply_to_materials(mesh_instance, _lining_material)
	_geometry.rebuild_surface_cache()
	dummy_reset.emit()

func pose_seated(drop: float) -> void:
	_pose.pose_seated(drop)

func _clear_generated_ragdoll() -> void:
	if _bodies_root and is_instance_valid(_bodies_root):
		_bodies_root.free()
	_bodies_root = null
	_physical_bones.clear()
	_ragdoll_joints.clear()
	if _hitbox:
		_hitbox.free()
		_hitbox = null

## A profile makes the same rig reads portable: it owns the region tables the
## scene used to hard-code, and `GoreSystem.attach` sets it for another model.
## The exported scene values stay the default for this lab, so a scene that
## never assigns a profile is unchanged.
func _adopt_profile() -> void:
	if profile == null:
		return
	bone_regions = profile.bone_regions
	region_health = profile.region_health
	damage_multiplier = profile.damage_multiplier
	sever_root_bones = profile.sever_root_bones
	stump_attachment_bones = profile.stump_attachment_bones
	physical_bone_names = profile.physical_bones
	collider_radius_by_region = profile.collider_radius_by_region
	collider_radius_by_bone = profile.collider_radius_by_bone
	mass_by_region = profile.mass_by_region
	mass_by_bone = profile.mass_by_bone


func _reset_health() -> void:
	_region_damage.clear()
	_severed.clear()
	_total_health = 0.0
	for region in region_health:
		_region_damage[String(region)] = 0.0
		_total_health += float(region_health[region])
	_max_total_health = _total_health

func _build_shared_resources() -> void:
	var blood_color: Color = blood.blood_color if blood else Color(0.26, 0.012, 0.009, 1.0)
	_gib_skin_material = _make_gib_skin_material()
	_apply_skin_material()
	# The body under the garment is skin, not meat: the caps and the socket
	# open meat, while an intact opening shows what the clothes hid. Its rim
	# light keeps the inside of the shirt from reading as one flat facet.
	var lining_tint := Color(
		clampf(blood_color.r * 2.2, 0.0, 1.0),
		clampf(blood_color.g * 2.6, 0.0, 1.0),
		clampf(blood_color.b * 2.6, 0.0, 1.0),
		1.0
	)
	# The lining is the inside of the skin, and a flat albedo read as a layer
	# of red paint inside the garment. The inner-tissue shader gives it the
	# marbled meat, fat and wet film that make it a solid body wall, both from
	# the cavity and from outside a torn seam the cover did not close.
	_lining_material = ShaderMaterial.new()
	_lining_material.shader = GorePaths.SHADER_INNER_TISSUE
	_lining_material.set_shader_parameter(
		"tissue_color", Color(blood_color.r * 1.45, blood_color.g * 0.70, blood_color.b * 0.65, 1.0).lerp(lining_tint, 0.14)
	)
	_lining_material.set_shader_parameter("fat_color", Color(0.46, 0.22, 0.14, 1.0))
	_lining_material.set_shader_parameter("clot_color", Color(0.14, 0.006, 0.005, 1.0))
	_lining_material.set_shader_parameter("grime", 0.22)
	_lining_material.set_shader_parameter("wetness", 0.72)
	_lining_material.set_shader_parameter("wet_boost", 1.0)
	_lining_material.set_shader_parameter("is_lining", true)
	_lining_material.set_shader_parameter("wound_count", 0)
	_lining_material.set_shader_parameter("wound_data_tex", _wound_ledger.texture())
	_meat_material = ShaderMaterial.new()
	_meat_material.shader = GorePaths.SHADER_MEAT_CROSS_SECTION
	_meat_material.set_shader_parameter(
		"muscle_color", Color(blood_color.r * 1.55, blood_color.g * 0.85, blood_color.b * 0.80, 1.0)
	)
	_meat_material.set_shader_parameter("fat_color", Color(0.42, 0.19, 0.12, 1.0))
	_meat_material.set_shader_parameter("wetness", gib_cut_wetness)
	_meat_material.set_shader_parameter("wet_boost", 1.0)

	_inner_tissue_material = ShaderMaterial.new()
	_inner_tissue_material.shader = GorePaths.SHADER_INNER_TISSUE
	_inner_tissue_material.set_shader_parameter(
		"tissue_color", Color(blood_color.r * 1.45, blood_color.g * 0.80, blood_color.b * 0.75, 1.0)
	)
	_inner_tissue_material.set_shader_parameter("fat_color", Color(0.44, 0.20, 0.13, 1.0))
	_inner_tissue_material.set_shader_parameter("clot_color", Color(0.11, 0.004, 0.004, 1.0))
	_inner_tissue_material.set_shader_parameter("grime", 0.26)
	_inner_tissue_material.set_shader_parameter("wetness", gib_wetness)
	_inner_tissue_material.set_shader_parameter("wet_boost", 1.0)

	_chunk_material = ShaderMaterial.new()
	_chunk_material.shader = GorePaths.SHADER_MEAT_CROSS_SECTION
	_chunk_material.set_shader_parameter(
		"muscle_color", Color(blood_color.r * 1.65, blood_color.g * 0.90, blood_color.b * 0.85, 1.0)
	)
	_chunk_material.set_shader_parameter("fat_color", Color(0.40, 0.18, 0.11, 1.0))
	_chunk_material.set_shader_parameter("bone_amount", 0.0)
	_chunk_material.set_shader_parameter("grime", 0.22)
	_chunk_material.set_shader_parameter("wetness", gib_cut_wetness)
	_chunk_material.set_shader_parameter("wet_boost", 1.0)

	_gib_overlay_material = ShaderMaterial.new()
	_gib_overlay_material.shader = GorePaths.SHADER_GIB_BLOOD_GRIME
	_gib_overlay_material.set_shader_parameter("blood_color", blood_color * 1.16)
	_gib_overlay_material.set_shader_parameter("coverage", 0.30)
	_gib_overlay_material.render_priority = 1

	_bone_material = ShaderMaterial.new()
	_bone_material.shader = GorePaths.SHADER_GIB_HARD_SURFACE
	_bone_material.set_shader_parameter("base_color", Color(0.83, 0.74, 0.55, 1.0))
	_bone_material.set_shader_parameter("deep_color", Color(0.55, 0.44, 0.29, 1.0))
	_bone_material.set_shader_parameter("tissue_amount", 0.0)
	_bone_material.set_shader_parameter("wetness", 0.75)
	_bone_material.set_shader_parameter("wet_boost", 1.0)
	_bone_material.set_shader_parameter("grime", 0.03)
	_bone_material.set_shader_parameter("base_roughness", 0.34)

	_organ_material = ShaderMaterial.new()
	_organ_material.shader = GorePaths.SHADER_GIB_HARD_SURFACE
	_organ_material.set_shader_parameter("tissue_color", Color(0.38, 0.052, 0.046, 1.0))
	_organ_material.set_shader_parameter("tissue_deep", Color(0.13, 0.006, 0.005, 1.0))
	_organ_material.set_shader_parameter("fat_color", Color(0.66, 0.38, 0.24, 1.0))
	_organ_material.set_shader_parameter("tissue_amount", 1.0)
	_organ_material.set_shader_parameter("wetness", 0.90)
	_organ_material.set_shader_parameter("wet_boost", 1.0)
	_organ_material.set_shader_parameter("grime", 0.14)
	_organ_material.set_shader_parameter("base_roughness", 0.26)

	_gib_physics_material = PhysicsMaterial.new()
	_gib_physics_material.friction = 0.92
	_gib_physics_material.bounce = 0.04
	_gib_presentation = GoreGibPresentation.new(
		self,
		_gib_budget,
		_rng,
		_gib_overlay_material,
		_gib_physics_material,
		_bone_material,
		_chunk_material,
		_organ_material,
		_gib_skin_material
	)

func _make_gib_skin_material() -> StandardMaterial3D:
	var source: StandardMaterial3D = null
	if mesh_instance != null and mesh_instance.mesh != null:
		for surface in mesh_instance.mesh.get_surface_count():
			var candidate := mesh_instance.mesh.surface_get_material(surface) as StandardMaterial3D
			if candidate != null:
				source = candidate
				break
	var wet: StandardMaterial3D
	if source != null:
		wet = source.duplicate() as StandardMaterial3D
	else:
		wet = StandardMaterial3D.new()
		wet.albedo_color = Color(0.66, 0.52, 0.46, 1.0)
	# A severed piece is wet skin, not dry hide: a tighter highlight and a
	# stronger clearcoat read as a film of fresh blood under the room key.
	wet.roughness = WET_SKIN_ROUGHNESS
	wet.metallic_specular = WET_SKIN_SPECULAR
	wet.clearcoat_enabled = true
	wet.clearcoat = WET_SKIN_CLEARCOAT
	wet.clearcoat_roughness = WET_SKIN_CLEARCOAT_ROUGHNESS
	wet.cull_mode = BaseMaterial3D.CULL_BACK
	return wet

## A wet copy of one surface's own material. The shared gib skin material
## carries a single atlas, so using it on every surface painted the head with
## the jacket's palette; each surface keeps its own albedo and gains only the
## blood film's highlight.
func make_wet_surface_material(source: Material) -> Material:
	if source is ShaderMaterial:
		var wet_shader := (source as ShaderMaterial).duplicate() as ShaderMaterial
		if wet_shader.shader != null:
			for uniform in wet_shader.shader.get_shader_uniform_list():
				var uname := String(uniform.get("name", ""))
				if uname == "roughness":
					wet_shader.set_shader_parameter("roughness", WET_SKIN_ROUGHNESS)
				elif uname == "wound_count":
					wet_shader.set_shader_parameter("wound_count", 0)
		return wet_shader
	if source is StandardMaterial3D:
		var wet := (source as StandardMaterial3D).duplicate() as StandardMaterial3D
		wet.roughness = WET_SKIN_ROUGHNESS
		wet.metallic_specular = WET_SKIN_SPECULAR
		wet.clearcoat_enabled = true
		wet.clearcoat = WET_SKIN_CLEARCOAT
		wet.clearcoat_roughness = WET_SKIN_CLEARCOAT_ROUGHNESS
		return wet
	return source


func set_gib_wet_look(dry: bool) -> void:
	if _gib_skin_material != null:
		_gib_skin_material.roughness = 1.0 if dry else WET_SKIN_ROUGHNESS
		_gib_skin_material.metallic_specular = 0.5 if dry else WET_SKIN_SPECULAR
		_gib_skin_material.clearcoat_enabled = not dry
		_gib_skin_material.clearcoat = 0.0 if dry else WET_SKIN_CLEARCOAT
		_gib_skin_material.clearcoat_roughness = WET_SKIN_CLEARCOAT_ROUGHNESS
	if _bone_material != null:
		_bone_material.set_shader_parameter("base_roughness", 0.46 if dry else 0.27)
		_bone_material.set_shader_parameter("wet_boost", 0.0 if dry else 1.0)
	if _organ_material != null:
		_organ_material.set_shader_parameter("base_roughness", 0.31 if dry else 0.22)
		_organ_material.set_shader_parameter("wet_boost", 0.0 if dry else 1.0)
	if _meat_material != null:
		_meat_material.set_shader_parameter("wetness", 0.55 if dry else gib_cut_wetness)
		_meat_material.set_shader_parameter("wet_boost", 0.0 if dry else 1.0)
	if _inner_tissue_material != null:
		_inner_tissue_material.set_shader_parameter("wet_boost", 0.0 if dry else 1.0)
	if _chunk_material != null:
		_chunk_material.set_shader_parameter("wet_boost", 0.0 if dry else 1.0)

func _apply_skin_material() -> void:
	if mesh_instance == null or mesh_instance.mesh == null:
		return
	var garment_shader := GorePaths.SHADER_GARMENT_INSIDE
	for surface in mesh_instance.mesh.get_surface_count():
		var source := mesh_instance.mesh.surface_get_material(surface) as StandardMaterial3D
		if source == null:
			continue
		var inside := ShaderMaterial.new()
		inside.shader = garment_shader
		inside.set_shader_parameter("wound_count", 0)
		inside.set_shader_parameter("wound_data_tex", _wound_ledger.texture())
		if source.albedo_texture != null:
			inside.set_shader_parameter("use_albedo_tex", true)
			inside.set_shader_parameter("albedo_tex", source.albedo_texture)
			inside.set_shader_parameter("albedo_tint", source.albedo_color)
			inside.set_shader_parameter("roughness", source.roughness)
			inside.set_shader_parameter("emission_energy", 0.05)
		else:
			inside.set_shader_parameter("use_albedo_tex", false)
			inside.set_shader_parameter("albedo_tint", Color(0.66, 0.52, 0.46, 1.0))
			inside.set_shader_parameter("roughness", 0.72)
			inside.set_shader_parameter("emission_energy", 0.06)
		mesh_instance.mesh.surface_set_material(surface, inside)

func _rebuild_generated_ragdoll() -> void:
	_pose.normalize_bone_names()
	_hitbox = _ragdoll_builder.build_hitbox()
	_pose.capture_snapshot()
	var built := _ragdoll_builder.build()
	_bodies_root = built["root"] as Node3D
	_physical_bones = built["bodies"]
	_ragdoll_joints = built["joints"]

## The torso's own segment: the middle pair of the torso region, so a
## profile-equipped rig bursts, bleeds and pushes around its own spine bones.
func torso_segment() -> Array:
	var bones := _torso_bones()
	if bones.size() < 2:
		return ["Spine1", "Spine2"]
	var middle := bones.size() / 2
	return [bones[middle], bones[mini(bones.size() - 1, middle + 1)]]


## The torso bones that actually have a physical body (all of them before the
## ragdoll is built), so a table that lists a helper bone first cannot make
## the burst helpers skip or pivot around the wrong body.
func _torso_bones() -> Array:
	var bones: Array = bone_regions.get("torso", [])
	if _physical_bones.is_empty():
		return bones
	var physical: Array = []
	for bone in bones:
		if _physical_bones.has(String(bone)):
			physical.append(bone)
	return physical


## The rig's root physical body: the first torso bone (`Hips` on this rig).
func _root_bone_name() -> String:
	var bones := _torso_bones()
	if bones.is_empty():
		return "Hips"
	return String(bones[0])


func _region_for_bone(bone_name: StringName) -> StringName:
	var wanted := String(bone_name)
	for region in bone_regions:
		for bone in bone_regions[region]:
			if String(bone) == wanted:
				return StringName(region)
	return &"torso"

func _stir_burst_ragdoll() -> void:
	for name in _physical_bones.keys():
		if String(name) == _root_bone_name():
			continue
		var body := _physical_bones.get(name) as GoreBone
		if body == null or not is_instance_valid(body):
			continue
		body.angular_velocity += Vector3(
			_rng.randf_range(-BURST_ARTICULATION_SPIN, BURST_ARTICULATION_SPIN),
			_rng.randf_range(-BURST_ARTICULATION_SPIN, BURST_ARTICULATION_SPIN),
			_rng.randf_range(-BURST_ARTICULATION_SPIN, BURST_ARTICULATION_SPIN)
		)

func _yaw_burst_ragdoll(angle: float) -> void:
	var hips := _physical_bones.get(_root_bone_name()) as GoreBone
	if hips == null or not is_instance_valid(hips):
		return
	var pivot := hips.global_position
	var yaw := Basis(Vector3.UP, angle)
	for entry in _physical_bones.values():
		var body := entry as GoreBone
		if body == null or not is_instance_valid(body):
			continue
		var xf := body.global_transform
		body.global_transform = Transform3D(
			yaw * xf.basis, pivot + yaw * (xf.origin - pivot)
		)
	_pose.sync_visual_skeleton()

func _start_ragdoll() -> void:
	if _ragdoll_active or _bodies_root == null:
		return
	_settle.reset_state()
	_ragdoll_active = true
	_settle.begin_penetration()
	if animation_player:
		animation_player.pause()
	if _hitbox:
		_hitbox.collision_layer = 0
		_hitbox.collision_mask = 0
	for bone in _physical_bones.values():
		var body := bone as GoreBone
		if body == null or not is_instance_valid(body):
			continue
		body.freeze = false
		body.sleeping = false
		body.collision_layer = RAGDOLL_LAYER
	_pose.sync_visual_skeleton()
	ragdoll_started.emit()

func _apply_bullet_push(
	region: StringName,
	bone_name: StringName,
	hit_position: Vector3,
	direction: Vector3,
	impulse: float,
	applied_damage: float,
	first_hit: bool
) -> void:
	if not _ragdoll_active or _physical_bones.is_empty():
		return
	# The struck bone was freed by this shot's sever. Push the stump, not the
	# spine the missing bone used to fall through to. A bone that is still
	# there keeps the capped formula below.
	if is_region_severed(region):
		_queue_stump_push(region, direction)
		return
	var lead: GoreBone = _physical_bones.get(String(bone_name))
	if lead == null:
		lead = _physical_bones.get(String(sever_root_bones.get(String(region), "")))
	if lead == null:
		lead = _physical_bones.get(String(torso_segment()[0]))
	if lead == null or not is_instance_valid(lead):
		return
	var damage_scale := clampf(applied_damage / PUSH_REFERENCE_DAMAGE, 0.25, 3.0)
	var speed := (
		push_speed
		* (maxf(impulse, 0.0) / PUSH_REFERENCE_IMPULSE)
		* impulse_scale
		* damage_scale
		* _push_budget
	)
	if first_hit:
		speed *= push_first_hit_multiplier
	speed = minf(speed, _settle_config.max_push_speed)
	_push_budget = maxf(PUSH_BUDGET_FLOOR, _push_budget - push_repeat_falloff)
	if speed <= 0.0:
		return
	var push_direction := (
		direction.normalized() + Vector3.UP * maxf(push_up_bias, 0.0)
	).normalized()
	_pending_pushes.append(
		{
			"lead": lead.get_instance_id(),
			"direction": push_direction,
			"speed": speed,
			"offset": (hit_position - lead.global_position) * push_spin_scale,
			"share": push_body_share,
			"region": region,
		}
	)

func _queue_stump_push(region: StringName, direction: Vector3) -> void:
	var stump_name := String(stump_attachment_bones.get(String(region), ""))
	var stump: GoreBone = _physical_bones.get(stump_name)
	if stump == null or not is_instance_valid(stump):
		stump = _physical_bones.get(String(torso_segment()[0]))
	if stump == null or not is_instance_valid(stump):
		return
	var hips: GoreBone = _physical_bones.get(_root_bone_name())
	var push_direction := (
		direction.normalized() + Vector3.UP * maxf(push_up_bias, 0.0)
	).normalized()
	_pending_pushes.append(
		{
			"lead": stump.get_instance_id(),
			"hips": hips.get_instance_id() if hips != null and is_instance_valid(hips) else 0,
			"direction": push_direction,
			"speed": STUMP_PUSH_SPEED,
			"offset": Vector3.ZERO,
			"share": STUMP_HIP_SHARE,
			"region": region,
			"stump_push": true,
		}
	)


func _jitter_direction(direction: Vector3, amount: float) -> Vector3:
	if direction.length_squared() <= 0.000001:
		return direction
	return (
		direction.normalized()
		+ Vector3(
			_rng.randf_range(-amount, amount),
			_rng.randf_range(-amount * 0.35, amount * 0.6),
			_rng.randf_range(-amount, amount)
		)
	).normalized()

func _physics_process(delta: float) -> void:
	_settle.update(delta)
	if _pending_pushes.is_empty():
		return
	var pending := _pending_pushes.duplicate()
	_pending_pushes.clear()
	for payload in pending:
		_apply_push_now(payload)

func _apply_push_now(payload: Dictionary) -> void:
	if not is_inside_tree():
		return
	_settle.release_lock()
	var direction: Vector3 = payload.get("direction", Vector3.ZERO)
	var speed: float = payload.get("speed", 0.0)
	if speed <= 0.0 or direction.length_squared() <= 0.0:
		return
	var lead := instance_from_id(int(payload.get("lead", 0))) as GoreBone
	if bool(payload.get("stump_push", false)):
		var stump_dir := direction.normalized()
		if lead != null and is_instance_valid(lead):
			lead.sleeping = false
			lead.apply_central_impulse(stump_dir * speed * lead.mass)
		var hips := instance_from_id(int(payload.get("hips", 0))) as GoreBone
		if hips != null and is_instance_valid(hips) and hips != lead:
			hips.sleeping = false
			hips.apply_central_impulse(stump_dir * speed * STUMP_HIP_SHARE * hips.mass)
		return
	var share: float = payload.get("share", 0.0)
	var offset: Vector3 = payload.get("offset", Vector3.ZERO)
	var launch_dir := _jitter_direction(direction, 0.11)
	var launch_speed := speed * _rng.randf_range(0.9, 1.1)
	for entry in _physical_bones.values():
		var body := entry as GoreBone
		if body == null or not is_instance_valid(body):
			continue
		body.sleeping = false
		if body == lead:
			body.apply_central_impulse(launch_dir * launch_speed * body.mass)
			var arm := offset.length()
			if arm > 0.01:
				var axis := offset.cross(direction)
				if axis.length_squared() > 0.000001:
					body.angular_velocity += (
						axis.normalized()
						* minf(launch_speed / arm * push_spin_scale, _settle_config.max_push_spin)
					)
		else:
			var local_region: StringName = payload.get("region", &"torso")
			var falloff := push_distance_falloff if local_region != &"torso" else 0.0
			var reach := body.global_position.distance_to(lead.global_position)
			var local_share := share / (1.0 + reach * falloff)
			var shared := launch_speed * local_share * _rng.randf_range(0.85, 1.15)
			body.apply_central_impulse(launch_dir * shared * body.mass)
			body.angular_velocity += Vector3(
				_rng.randf_range(-0.35, 0.35),
				_rng.randf_range(-0.35, 0.35),
				_rng.randf_range(-0.35, 0.35)
			)

func is_settled() -> bool:
	return _settle != null and _settle.is_settled()

func _current_bone_pose(bone_idx: int) -> Transform3D:
	return _pose.current_bone_pose(bone_idx)

func _launch_speed(multiplier: float, impulse: float = PUSH_REFERENCE_IMPULSE) -> float:
	return (
		push_speed
		* impulse_scale
		* (maxf(impulse, 0.0) / PUSH_REFERENCE_IMPULSE)
		* multiplier
	)


## The speed a severed limb and a freed elbow or knee are allowed to leave at.
func sever_launch_speed() -> float:
	return minf(_launch_speed(SEVER_LAUNCH_MULTIPLIER), minf(max_push_speed, MAX_FIREARM_SEVER_SPEED))


func _chain_hinge_bone(region: StringName) -> String:
	match String(region):
		"left_arm":
			return "LeftForeArm"
		"right_arm":
			return "RightForeArm"
		"left_leg":
			return "LeftLeg"
		"right_leg":
			return "RightLeg"
	return ""


## Tanky spray. One scrap of the outer shell leaves the opening. Meat, bone,
## limbs and the seated organs are not spawned from this path.
func _rip_outer_shell(
	region: StringName,
	hit_position: Vector3,
	hit_normal: Vector3,
	direction: Vector3
) -> void:
	if _gib_presentation == null:
		return
	# Off to the side and up, so a scrap stays in view instead of flying into the lens.
	var out_dir := Vector3.UP
	if hit_normal.length_squared() > 0.000001:
		var outward := hit_normal.normalized()
		var side_axis := outward.cross(Vector3.UP)
		if side_axis.length_squared() < 0.0001:
			side_axis = outward.cross(Vector3.RIGHT)
		side_axis = side_axis.normalized()
		out_dir = outward * 0.35 + Vector3.UP * 0.85 + side_axis * _rng.randf_range(-0.9, 0.9)
	if out_dir.length_squared() < 0.000001:
		out_dir = Vector3.UP
	out_dir = out_dir.normalized()
	_gib_presentation.spawn_shell_scrap(
		hit_position, out_dir, 2.2, _outer_shell_material(region)
	)


## Garment shader for clothed shell, bare skin for the head. A scrap never
## uses the meat or organ materials.
func _outer_shell_material(region: StringName) -> Material:
	if region == &"head":
		var skin := _bare_skin_material()
		if skin != null:
			return skin
	var cloth := _garment_shell_material()
	if cloth != null:
		return cloth
	var bare := _bare_skin_material()
	if bare != null:
		return bare
	return _gib_skin_material


func _garment_shell_material() -> ShaderMaterial:
	if _shell_cloth_material != null:
		return _shell_cloth_material
	if mesh_instance == null or mesh_instance.mesh == null:
		return null
	var garment: Shader = preload("res://systems/procedural_gore/shaders/garment_inside.gdshader")
	var fallback: ShaderMaterial = null
	for surface in mesh_instance.mesh.get_surface_count():
		var mat := mesh_instance.mesh.surface_get_material(surface) as ShaderMaterial
		if mat == null or mat.shader != garment:
			continue
		var tex: Texture2D = mat.get_shader_parameter("albedo_tex") as Texture2D
		var path := ""
		if tex != null:
			path = tex.resource_path
		# The body atlas is the shirt. The head atlas is skin, and a scrap of
		# it reads as a face.
		if path.find("Body") >= 0 or fallback == null:
			fallback = mat
			if path.find("Body") >= 0:
				break
	if fallback == null:
		return null
	var copy := fallback.duplicate() as ShaderMaterial
	copy.set_shader_parameter("wound_count", 0)
	_shell_cloth_material = copy
	return copy


func _bare_skin_material() -> Material:
	if mesh_instance == null or mesh_instance.mesh == null:
		return null
	for surface in mesh_instance.mesh.get_surface_count():
		var mat := mesh_instance.mesh.surface_get_material(surface) as StandardMaterial3D
		if mat != null:
			return mat
	return null


## Decides whether a limb sever should happen at the elbow/knee sub-joint
## (when the forearm/hand or shin/foot took the hit) or at the full proximal
## shoulder/hip/neck joint.
func _resolve_sever_cut(region: StringName, bone_name: StringName) -> Dictionary:
	var region_key := String(region)
	var default_root := String(sever_root_bones.get(region_key, ""))
	var default_attach := String(stump_attachment_bones.get(region_key, "Spine2"))
	if not _partial_severed.has(region_key):
		var bone := String(bone_name)
		if region == &"left_arm" and (bone == "LeftForeArm" or bone == "LeftHand"):
			return {"root_bone": "LeftForeArm", "attachment_bone": "LeftArm", "partial": true}
		if region == &"right_arm" and (bone == "RightForeArm" or bone == "RightHand"):
			return {"root_bone": "RightForeArm", "attachment_bone": "RightArm", "partial": true}
		if region == &"left_leg" and (bone == "LeftLeg" or bone == "LeftFoot"):
			return {"root_bone": "LeftLeg", "attachment_bone": "LeftUpLeg", "partial": true}
		if region == &"right_leg" and (bone == "RightLeg" or bone == "RightFoot"):
			return {"root_bone": "RightLeg", "attachment_bone": "RightUpLeg", "partial": true}
	return {"root_bone": default_root, "attachment_bone": default_attach, "partial": false}


## Snaps a bullet impact onto the cached bind-space surface mesh, clusters &
## escalates the progressive 3-stage wound in `_wound_ledger`, updates shader
## uniforms across garment & subcutaneous lining, and lazily reveals per-region
## anatomical bones/ribcage/organs once a wound reaches Stage 2+.
func _record_progressive_wound(
	region: StringName,
	hit_position: Vector3,
	hit_normal: Vector3,
	bone_name: StringName,
	applied_damage: float,
	allow_deep_anatomy: bool
) -> int:
	if _geometry == null or skeleton == null:
		return 1
	var target_bone := String(bone_name)
	if target_bone == "":
		target_bone = String(sever_root_bones.get(String(region), "Spine2"))
	var bone_idx := skeleton.find_bone(target_bone)
	if bone_idx < 0:
		target_bone = "Spine2"
		bone_idx = skeleton.find_bone(target_bone)
	if bone_idx < 0:
		return 1
	var snapped := _geometry.snap_surface_wound(bone_idx, hit_position, hit_normal)
	var bind_center: Vector3 = snapped.get("center", Vector3.ZERO)
	var bind_forward: Vector3 = snapped.get("forward", Vector3.FORWARD)
	var snapped_world: Vector3 = snapped.get("world_pos", hit_position)
	var snap_dist := hit_position.distance_to(snapped_world)
	var pose := _current_bone_pose(bone_idx)
	var local_hit := skeleton.global_transform.affine_inverse() * snapped_world
	var local_offset := pose.affine_inverse() * local_hit
	var recorded := _wound_ledger.record_hit(
		bone_idx,
		region,
		bind_center,
		bind_forward,
		local_offset,
		applied_damage,
		_wound_rng
	)
	if not allow_deep_anatomy:
		# Tanky opt-in style keeps openings shell-only without piercing the
		# subcutaneous muscle lining or revealing interior organs.
		var slot := int(recorded.get("slot", -1))
		if slot >= 0 and slot < _wound_ledger.wounds().size():
			_wound_ledger.wounds()[slot]["inner_ratio"] = 0.0
			_wound_ledger.wounds()[slot]["stage"] = 1
			_wound_ledger._rewrite_all()
	_wounds = _wound_ledger.wounds()
	_wound_ledger.apply_to_materials(mesh_instance, _lining_material)
	var stage := int(recorded.get("stage", 1))
	var revealed_names: Array[String] = []
	if allow_deep_anatomy and stage >= 2 and _stump_geometry != null:
		_stump_geometry.reveal_region_anatomy(
			region, StringName(target_bone), snapped_world, hit_normal
		)
		revealed_names = _stump_geometry.revealed_names_for_region(region)
	_gore_log(
		"WOUND",
		"slot=%d/%d region=%s bone=%s stage=%d->%d merged=%s r=%.3f inner=%.2f snapped=%s bind=(%.3f,%.3f,%.3f) snap_dist=%.3fm"
		% [
			int(recorded.get("slot", -1)),
			_wound_ledger.count(),
			String(region),
			target_bone,
			int(recorded.get("previous_stage", 0)),
			stage,
			str(bool(recorded.get("merged", false))),
			float(recorded.get("outer_radius", 0.0)),
			float(recorded.get("inner_ratio", 0.0)),
			str(bool(snapped.get("snapped", false))),
			bind_center.x,
			bind_center.y,
			bind_center.z,
			snap_dist,
		]
	)
	if not revealed_names.is_empty():
		_gore_log("ANATOMY", "region=%s revealed=[%s]" % [String(region), ", ".join(revealed_names)])
	return stage


## Pre-compiles every gore & blood shader pipeline during the first 2 rendered
## frames using tiny off-screen quads, eliminating the ~150-230 ms first-shot /
## first-sever GPU pipeline hitch without leaving nodes in headless runs.
func _start_shader_warmup() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _warmup_root != null and is_instance_valid(_warmup_root):
		_warmup_root.queue_free()
	var mats: Array[Material] = []
	for mat in [
		_lining_material,
		_meat_material,
		_inner_tissue_material,
		_chunk_material,
		_gib_overlay_material,
		_bone_material,
		_organ_material,
	]:
		if mat != null:
			mats.append(mat)
	if mesh_instance != null and mesh_instance.mesh != null and mesh_instance.mesh.get_surface_count() > 0:
		var skin_mat := mesh_instance.mesh.surface_get_material(0)
		if skin_mat != null:
			mats.append(skin_mat)
	if blood != null:
		if blood.shared_decal_material() != null:
			mats.append(blood.shared_decal_material())
		for pmat in blood.shared_particle_materials():
			mats.append(pmat)
	if mats.is_empty():
		return
	_warmup_root = Node3D.new()
	_warmup_root.name = "ShaderWarmup"
	add_child(_warmup_root)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.01, 0.01)
	for i in mats.size():
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.material_override = mats[i]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(float(i) * 0.02, -4.0, 0.0)
		mi.extra_cull_margin = 16384.0
		_warmup_root.add_child(mi)
	_warmup_frames_left = 2


func _tick_shader_warmup() -> void:
	if _warmup_frames_left <= 0:
		return
	_warmup_frames_left -= 1
	if _warmup_frames_left == 0 and _warmup_root != null and is_instance_valid(_warmup_root):
		_warmup_root.queue_free()
		_warmup_root = null


func _sever_region(
	region: StringName,
	hit_position: Vector3,
	hit_normal: Vector3,
	direction: Vector3,
	launch_speed: float,
	with_secondary: bool = false,
	root_override: String = "",
	attachment_override: String = "",
	partial_cut: bool = false
) -> bool:
	var root_name := (
		root_override
		if root_override != ""
		else String(sever_root_bones.get(String(region), ""))
	)
	var root_idx := skeleton.find_bone(root_name)
	if root_idx < 0:
		return false
	var sever_t0 := Time.get_ticks_usec()
	var bone_set := _collect_bone_subtree(root_idx)
	var fallback_idx := skeleton.get_bone_parent(root_idx)
	var ownership := region != &"head" and region != &"torso"
	var plane := _stump_geometry.cut_frame(region, root_idx, attachment_override)
	var cap_radius_limit := HEAD_GIB_CAP_RADIUS if region == &"head" else 0.0
	var extracted := _geometry.extract(
		bone_set, _meat_material, fallback_idx, _inner_tissue_material, plane,
		ownership, cap_radius_limit, region == &"head"
	)
	if extracted.is_empty():
		return false
	if partial_cut:
		_partial_severed[String(region)] = root_name
		# Partial elbow/knee cut removes the distal segment and resets excess
		# damage so follow-up shots to the upper arm/thigh can still sever at
		# the shoulder/hip.
		var region_limit := float(region_health.get(String(region), 70.0))
		_region_damage[String(region)] = region_limit * 0.45
	else:
		_severed[String(region)] = true
	_stump_geometry.drop_stumps_in_bone_set(bone_set)
	if region == &"torso":
		_burst_triggered = true
	var stump_loops: Array = extracted.get("cut_loops", [])
	if stump_loops.is_empty():
		stump_loops = extracted.get("body_fallback_loops", [])
	var cut_frame := _stump_geometry.retained_cut_frame(
		region, root_idx, stump_loops, plane, attachment_override
	)
	# `extract()` already filters the pre-built subcutaneous lining directly via
	# `GoreMeshSplitter.filter_lining_surface()` — no 48k-vertex reline spike!
	var body_mesh := extracted["body_mesh"] as ArrayMesh
	mesh_instance.mesh = body_mesh
	_wound_ledger.remove_bone_set(bone_set)
	_wounds = _wound_ledger.wounds()
	_wound_ledger.apply_to_materials(mesh_instance, _lining_material)
	_geometry.rebuild_surface_cache()
	_stump_geometry.clip_interior_fill(cut_frame, region)
	var gib_mesh: ArrayMesh = extracted["gib_mesh"]
	if gib_mesh.get_surface_count() > 0:
		var details := {
			"mass": float(mass_by_region.get(String(region), 4.0)) * (0.48 if partial_cut else 1.0),
			"center_of_mass": extracted.get("center_of_mass", Vector3.ZERO),
			"has_measure": bool(extracted.get("has_measure", false)),
			"collision_points": extracted.get("collision_points", PackedVector3Array()),
			"region": String(region),
		}
		var hinge_name := "" if partial_cut else _chain_hinge_bone(region)
		if hinge_name != "":
			var hinge_idx := skeleton.find_bone(hinge_name)
			if hinge_idx >= 0:
				var hinge_world: Vector3 = (
					skeleton.global_transform * _current_bone_pose(hinge_idx).origin
				)
				var parent_idx := skeleton.get_bone_parent(hinge_idx)
				var parent_world := hinge_world
				if parent_idx >= 0:
					parent_world = skeleton.global_transform * _current_bone_pose(parent_idx).origin
				var limb_axis := hinge_world - parent_world
				if limb_axis.length_squared() < 0.0001:
					limb_axis = Vector3.DOWN
				limb_axis = limb_axis.normalized()
				var forward := (-global_transform.basis.z).normalized()
				var flexion := limb_axis.cross(forward)
				if flexion.length_squared() < 0.0001:
					flexion = Vector3.UP
				details["hinge_position"] = hinge_world
				details["hinge_axis"] = limb_axis
				details["flexion_axis"] = flexion.normalized()
		_gib_presentation.spawn_limb(
			gib_mesh,
			extracted["centroid"],
			extracted["points"],
			direction,
			launch_speed,
			extracted.get("cap_mesh"),
			details
		)
		if with_secondary and secondary_chunks_max > 0:
			_gib_presentation.spawn_secondary_chunks(
				extracted["centroid"],
				direction,
				launch_speed * 0.82,
				region,
				cut_frame,
				float(cut_frame.get("world_radius", 0.0))
			)
	var body_cap_mesh: ArrayMesh = extracted.get("body_cap_mesh") as ArrayMesh
	var use_skinned_cap := (
		body_cap_mesh != null and bool(_stump_geometry.stump_policy(region).get("skinned_cap", true))
	)
	var attach_name := (
		attachment_override
		if attachment_override != ""
		else String(stump_attachment_bones.get(String(region), ""))
	)
	if use_skinned_cap:
		_stump_geometry.add_skinned_body_cap(body_cap_mesh, region, attach_name)
	if not use_skinned_cap or not stump_loops.is_empty():
		_stump_geometry.add_stump(region, root_idx, stump_loops, cut_frame, attachment_override)
	var sever_ms := float(Time.get_ticks_usec() - sever_t0) / 1000.0
	_gore_log(
		"SEVER",
		"region=%s root=%s attach=%s partial=%s loops=%d skinned_cap=%s launch=%.2fm/s body_surfs=%d time=%.2fms"
		% [
			String(region),
			root_name,
			attachment_override if attachment_override != "" else String(stump_attachment_bones.get(String(region), "")),
			str(partial_cut),
			stump_loops.size(),
			str(use_skinned_cap),
			launch_speed,
			body_mesh.get_surface_count(),
			sever_ms,
		]
	)
	if blood and wound_enabled:
		var attachment_bone := (
			attachment_override
			if attachment_override != ""
			else String(stump_attachment_bones.get(String(region), ""))
		)
		var torso_segment := torso_segment()
		var torso_bone := String(torso_segment[1])
		var torso_idx := skeleton.find_bone(torso_bone)
		if torso_idx < 0:
			torso_bone = String(torso_segment[0])
			torso_idx = skeleton.find_bone(torso_bone)
		var frame := cut_frame
		var stump_center: Vector3 = frame.get(
			"center_world", skeleton.global_transform * _current_bone_pose(root_idx).origin
		)
		var sever_axis: Vector3 = frame.get("axis_world", Vector3.UP)
		var cap_radius := _stump_geometry.retained_cap_radius(region, frame.get("world_radius", wound_radius))
		if sever_axis.length_squared() > 0.0001:
			stump_center += sever_axis * 0.0015
		blood.remove_body_marks_for_region(region)
		blood.add_sever_marks(
			skeleton,
			Callable(self, "_current_bone_pose"),
			get_world_3d().direct_space_state,
			region,
			torso_idx,
			attachment_bone,
			stump_center,
			hit_normal,
			bone_set,
			wound_radius,
			max_bullet_wounds,
			sever_axis,
			cap_radius * 1.25
		)
	_free_severed_physical_bones(bone_set)
	var cut_velocity := direction * 1.7
	if blood:
		blood.spawn_cut_puff(hit_position, hit_normal, cut_velocity.normalized())
	limb_severed.emit(region)
	return true

func _collect_bone_subtree(root_idx: int) -> Dictionary:
	var result := {}
	var stack: Array[int] = [root_idx]
	while not stack.is_empty():
		var idx: int = stack.pop_back()
		if result.has(idx):
			continue
		result[idx] = true
		for child in skeleton.get_bone_children(idx):
			stack.append(child)
	return result

func _free_severed_physical_bones(bone_set: Dictionary) -> void:
	var severed_names := {}
	for bone_idx in bone_set.keys():
		var idx := int(bone_idx)
		if idx >= 0 and idx < skeleton.get_bone_count():
			severed_names[skeleton.get_bone_name(idx)] = true
	var disabled_hitbox := 0
	if _hitbox != null and is_instance_valid(_hitbox):
		disabled_hitbox = _hitbox.disable_bones(severed_names)
	var freed_phys := 0
	for bone_name in _physical_bones.keys():
		var bone_idx := skeleton.find_bone(bone_name)
		if bone_idx < 0 or not bone_set.has(bone_idx):
			continue
		var joint := _ragdoll_joints.get(String(bone_name)) as Joint3D
		if joint != null and is_instance_valid(joint):
			joint.free()
		_ragdoll_joints.erase(String(bone_name))
		var physical_bone: GoreBone = _physical_bones[bone_name]
		for entry in _physical_bones.values():
			var survivor := entry as GoreBone
			if survivor != null and is_instance_valid(survivor) and survivor != physical_bone:
				survivor.remove_collision_exception_with(physical_bone)
		if is_instance_valid(physical_bone):
			physical_bone.free()
		_physical_bones.erase(bone_name)
		freed_phys += 1
	_gore_log(
		"DETACH",
		"freed_ragdoll_bones=%d disabled_hitbox_capsules=%d debris_top_level=%s"
		% [
			freed_phys,
			disabled_hitbox,
			str(debris_root.top_level if debris_root != null else true),
		]
	)

func _process(delta: float) -> void:
	_tick_shader_warmup()
	if _push_budget < 1.0:
		_push_budget = minf(1.0, _push_budget + delta * PUSH_BUDGET_RECOVERY)
	if _ragdoll_active:
		_pose.sync_visual_skeleton()
	elif _hitbox != null:
		# A walking target no longer stands in its rest pose; refreshing the
		# capsules from the animated pose is what makes a shot land on the
		# body the player sees instead of on where it stood.
		_ragdoll_builder.refresh_hitbox(_hitbox)
	# Sync solid cavity backing cores & anatomical organs AFTER skeleton pose
	# updates on EVERY frame (both standing/walking and ragdoll) so internal
	# anatomy never lags behind or stays frozen at spawn.
	_stump_geometry.sync_interior_fill()
	_stump_geometry.sync_organ_shell()
	if _injured_left > 0.0 and not _ragdoll_active:
		_injured_left -= delta
		if _injured_left <= 0.0:
			_flinch_bone = -1
			_pose.idle()
		else:
			_apply_flinch(clampf(_injured_left / FLINCH_SECONDS, 0.0, 1.0))
			call_deferred("_hold_flinch")
	if blood != null and not _wound_ledger.wounds().is_empty():
		_wound_ledger.tick_drips(
			delta, skeleton, Callable(self, "_current_bone_pose"), blood, _rng
		)

func _bleed_anchor() -> Node3D:
	var hips: GoreBone = _physical_bones.get(_root_bone_name())
	if hips != null and is_instance_valid(hips):
		return hips
	var spine: GoreBone = _physical_bones.get(String(torso_segment()[0]))
	if spine != null and is_instance_valid(spine):
		return spine
	return null

func _on_gib_landed(position: Vector3, normal: Vector3, size: float, effect_stamp: int) -> void:
	call_deferred("_apply_gib_landing", position, normal, size, effect_stamp)

func _apply_gib_landing(position: Vector3, normal: Vector3, size: float, effect_stamp: int) -> void:
	if effect_stamp != _effect_stamp or blood == null:
		return
	blood.spawn_landing_splat(position, normal, size)
	blood.spawn_pool_below(position)

func _on_gib_trail(position: Vector3, normal: Vector3, size: float, effect_stamp: int) -> void:
	call_deferred("_apply_gib_trail", position, normal, size, effect_stamp)

func _apply_gib_trail(position: Vector3, normal: Vector3, size: float, effect_stamp: int) -> void:
	if effect_stamp != _effect_stamp or blood == null:
		return
	blood.spawn_trail_splat(position, normal, size)
