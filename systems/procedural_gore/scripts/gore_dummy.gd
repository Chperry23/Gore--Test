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
const GARMENT_SHADER := preload("res://systems/procedural_gore/shaders/garment_inside.gdshader")
## Lab styles, selected with keys 5-8. 0 is the gate path: headless checks
## leave `gore_style` here. 1 opens two shirt holes. 2 spews and flops on a
## break. 3 keeps the target up until the scaled region limit.
const GORE_STYLE_NAMES := ["CURRENT", "LEFT 4 DEAD", "HAPPY WHEELS", "TANKY"]
const GORE_STYLE_CURRENT := 0
const GORE_STYLE_LEFT_4_DEAD := 1
const GORE_STYLE_HAPPY_WHEELS := 2
const GORE_STYLE_TANKY := 3
## A rifle hit stays a wound. The limb leaves once region damage reaches this
## multiple of the exported limit.
const TANKY_SEVER_SCALE := 2.5
## Shirt opening for style 1, metres. Two holes, then later hits only mark.
const STYLE_HOLE_RADIUS := 0.10
const STYLE_HOLE_CAP := 2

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
const INJURED_ANIMATION := &"guard/injured_walk"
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

const PUSH_REFERENCE_IMPULSE := 7.0
const PUSH_REFERENCE_DAMAGE := 38.0
const PUSH_BUDGET_FLOOR := 0.25
const PUSH_BUDGET_RECOVERY := 1.0
const SEVER_LAUNCH_MULTIPLIER := 1.6
const BURST_LAUNCH_MULTIPLIER := 2.2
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
@export_range(0, 8, 1) var secondary_chunks_min: int = 4
@export_range(0, 8, 1) var secondary_chunks_max: int = 7
@export_range(0, 12, 1) var burst_chunks: int = 8
@export var lethal_torso_burst: bool = true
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
## See GORE_STYLE_* . The lab sets this; a reset keeps it so the next life
## uses the same style.
var gore_style: int = GORE_STYLE_CURRENT
var _style_wounds: Array[Dictionary] = []
var _cavity_root: BoneAttachment3D
var _organ_source: GoreGibBuilder

func _ready() -> void:
	_adopt_profile()
	_rng.randomize()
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

func get_total_health() -> float:
	return _total_health

func get_max_total_health() -> float:
	return _max_total_health

func is_ragdoll_active() -> bool:
	return _ragdoll_active


## Scripted knockdown: starts the ragdoll without a cut. The room and the
## harness gates call it where a target is knocked down on purpose; a shot only
## reaches it through a cut, a kill or a burst.
func collapse() -> void:
	if _ragdoll_active:
		return
	_settle.release_lock()
	_injured_left = 0.0
	_start_ragdoll()


## A wound: the target keeps its feet and plays the injured clip for
## `injured_reaction_seconds`, then returns to its standing pose. The AI reads
## hit_received for its own stagger; this owns the clip.
func react_injured() -> void:
	if _ragdoll_active or animation_player == null:
		return
	if not animation_player.has_animation(INJURED_ANIMATION):
		return
	_injured_left = injured_reaction_seconds
	animation_player.play(INJURED_ANIMATION)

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
			_rng.randf() > 0.35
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
		# Happy Wheels: the piece that already left can break again. Health
		# stays ignored so a missing region does not take a second dose.
		if gore_style == GORE_STYLE_HAPPY_WHEELS and _is_limb_region(region):
			_break_loose_piece(hit_position, hit_normal, direction, impulse, region)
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
	var sever_limit := float(region_health.get(String(region), 100.0))
	if gore_style == GORE_STYLE_TANKY:
		sever_limit *= TANKY_SEVER_SCALE
	var should_sever: bool = get_region_damage(region) >= sever_limit
	var was_ragdolled := _ragdoll_active
	var severed: bool = false
	if should_sever:
		severed = _sever_region(
			region,
			hit_position,
			hit_normal,
			direction,
			_launch_speed(SEVER_LAUNCH_MULTIPLIER, impulse)
		)
	_settle.release_lock()
	# A cut, a kill and a burst put the body down; a wound does not. The hit
	# that leaves the target standing plays the injured clip, and the ragdoll
	# starts only through `collapse()`. Tanky keeps a limb-loss target on its
	# feet until the head, the torso or the last health point goes.
	var stays_up := (
		gore_style == GORE_STYLE_TANKY
		and severed
		and region != &"head"
		and region != &"torso"
		and _total_health > 0.0
	)
	if (severed or _total_health <= 0.0) and not stays_up:
		collapse()
	else:
		react_injured()
	_apply_bullet_push(
		region, bone_name, hit_position, direction, impulse, applied_damage, not was_ragdolled
	)
	# A wound is a short directional puff plus the bone-space mark. A floor
	# pool and the bleed window belong to a sever or an elimination. One pool
	# per serious hit: a burst that is about to run already emits its own.
	var torso_limit := float(region_health.get("torso", 190.0))
	if gore_style == GORE_STYLE_TANKY:
		torso_limit *= TANKY_SEVER_SCALE
	var torso_crossed := get_region_damage(&"torso") >= torso_limit
	var health_after := 0.0 if torso_crossed else _total_health
	var becomes_dead := (
		not _dead and (health_after <= 0.0 or (region == &"head" and severed))
	)
	var will_burst := (
		becomes_dead
		and lethal_torso_burst
		and region == &"torso"
		and health_after <= 0.0
		and not _burst_triggered
	)
	var serious := severed or becomes_dead
	if blood:
		if gore_style == GORE_STYLE_LEFT_4_DEAD:
			# Blood stays on the body until the target dies. The hole is the hit.
			if not severed:
				blood.spawn_directional_puff(hit_position, hit_normal, direction, applied_damage)
			if becomes_dead:
				blood.start_bleeding(_bleed_anchor())
				if not will_burst:
					blood.spawn_pool_below(hit_position, severed)
		elif gore_style == GORE_STYLE_HAPPY_WHEELS:
			# A large break lays its own pool inside the sever effect.
			if not severed:
				blood.spawn_directional_puff(hit_position, hit_normal, direction, applied_damage)
			if severed or becomes_dead:
				blood.start_bleeding(_bleed_anchor())
			if becomes_dead and not severed and not will_burst:
				blood.spawn_pool_below(hit_position, severed)
		else:
			if not severed:
				blood.spawn_directional_puff(hit_position, hit_normal, direction, applied_damage)
			if serious:
				blood.start_bleeding(_bleed_anchor())
				if not will_burst:
					blood.spawn_pool_below(hit_position, severed)
		if world_surface:
			blood.spawn_world_splat(hit_position, hit_normal, _rng.randf_range(0.3, 0.6), direction)
	if not world_surface and not severed and wound_enabled and blood:
		var mark_cap := max_bullet_wounds
		var mark_radius := wound_radius
		if gore_style == GORE_STYLE_LEFT_4_DEAD:
			mark_cap = mini(STYLE_HOLE_CAP, max_bullet_wounds)
			mark_radius = maxf(wound_radius, STYLE_HOLE_RADIUS * 0.55)
		elif gore_style == GORE_STYLE_TANKY:
			mark_radius = wound_radius * 1.25
		blood.add_bullet_wound(
			skeleton,
			Callable(self, "_current_bone_pose"),
			hit_position,
			hit_normal,
			region,
			bone_name,
			mark_radius,
			mark_cap
		)
		if gore_style == GORE_STYLE_LEFT_4_DEAD:
			_open_style_hole(hit_position, hit_normal, region, bone_name)
	if get_region_damage(&"torso") >= torso_limit:
		_total_health = 0.0
	var was_dead := _dead
	if not _dead and (_total_health <= 0.0 or region == &"head" and severed):
		_dead = true
	if not was_dead:
		hit_received.emit(
			region, applied_damage, get_region_damage(region), _total_health, severed
		)
	if not was_dead and _dead:
		target_eliminated.emit()
	if (
		not was_dead
		and lethal_torso_burst
		and region == &"torso"
		and _total_health <= 0.0
		and not _burst_triggered
	):
		force_gib_burst()
	return {
		"region": region,
		"damage": applied_damage,
		"region_damage": get_region_damage(region),
		"total_health": _total_health,
		"severed": severed,
		"dead": _dead,
	}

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
		for child in debris_root.get_children():
			child.free()
	_burst_in_progress = false
	_burst_triggered = false
	_injured_left = 0.0
	_push_budget = 1.0
	_pending_pushes.clear()
	mesh_instance.mesh = _original_mesh
	_style_wounds.clear()
	if _cavity_root != null and is_instance_valid(_cavity_root):
		_cavity_root.free()
	_cavity_root = null
	_write_hole_uniforms(0, Vector3.ZERO, Vector3.ZERO)
	_region_damage.clear()
	_severed.clear()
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
		"tissue_color", Color(blood_color.r * 1.8, blood_color.g * 1.15, blood_color.b * 1.15, 1.0).lerp(lining_tint, 0.20)
	)
	_lining_material.set_shader_parameter("fat_color", Color(0.68, 0.42, 0.24, 1.0))
	_lining_material.set_shader_parameter("clot_color", Color(0.20, 0.008, 0.006, 1.0))
	_lining_material.set_shader_parameter("grime", 0.20)
	_lining_material.set_shader_parameter("wetness", 0.65)
	_lining_material.set_shader_parameter("wet_boost", 1.0)
	_meat_material = ShaderMaterial.new()
	_meat_material.shader = GorePaths.SHADER_MEAT_CROSS_SECTION
	_meat_material.set_shader_parameter(
		"muscle_color", Color(blood_color.r * 2.0, blood_color.g * 1.35, blood_color.b * 1.35, 1.0)
	)
	_meat_material.set_shader_parameter("fat_color", Color(0.56, 0.28, 0.14, 1.0))
	_meat_material.set_shader_parameter("wetness", gib_cut_wetness)
	_meat_material.set_shader_parameter("wet_boost", 1.0)

	_inner_tissue_material = ShaderMaterial.new()
	_inner_tissue_material.shader = GorePaths.SHADER_INNER_TISSUE
	_inner_tissue_material.set_shader_parameter(
		"tissue_color", Color(blood_color.r * 1.9, blood_color.g * 1.28, blood_color.b * 1.28, 1.0)
	)
	_inner_tissue_material.set_shader_parameter("fat_color", Color(0.64, 0.34, 0.19, 1.0))
	_inner_tissue_material.set_shader_parameter("clot_color", Color(0.13, 0.004, 0.004, 1.0))
	_inner_tissue_material.set_shader_parameter("grime", 0.24)
	_inner_tissue_material.set_shader_parameter("wetness", gib_wetness)
	_inner_tissue_material.set_shader_parameter("wet_boost", 1.0)

	_chunk_material = ShaderMaterial.new()
	_chunk_material.shader = GorePaths.SHADER_MEAT_CROSS_SECTION
	_chunk_material.set_shader_parameter(
		"muscle_color", Color(blood_color.r * 2.35, blood_color.g * 1.78, blood_color.b * 1.78, 1.0)
	)
	_chunk_material.set_shader_parameter("fat_color", Color(0.50, 0.23, 0.12, 1.0))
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
				if String(uniform.get("name", "")) == "roughness":
					wet_shader.set_shader_parameter("roughness", WET_SKIN_ROUGHNESS)
					break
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
	for surface in mesh_instance.mesh.get_surface_count():
		var source := mesh_instance.mesh.surface_get_material(surface) as StandardMaterial3D
		if source == null:
			continue
		if source.albedo_texture != null:
			var inside := ShaderMaterial.new()
			inside.shader = GARMENT_SHADER
			inside.set_shader_parameter("albedo_tex", source.albedo_texture)
			inside.set_shader_parameter("albedo_tint", source.albedo_color)
			inside.set_shader_parameter("roughness", source.roughness)
			inside.set_shader_parameter("emission_energy", 0.05)
			mesh_instance.mesh.surface_set_material(surface, inside)
			continue
		var tuned := source.duplicate() as StandardMaterial3D
		if tuned.albedo_texture == null:
			tuned.albedo_color = Color(0.66, 0.52, 0.46, 1.0)
			tuned.roughness = 0.72
			tuned.metallic_specular = 0.30
			tuned.emission_enabled = true
			tuned.emission = Color(0.06, 0.045, 0.04)
		else:
			tuned.emission_enabled = true
			tuned.emission = Color(0.05, 0.055, 0.065)
		tuned.cull_mode = BaseMaterial3D.CULL_DISABLED
		mesh_instance.mesh.surface_set_material(surface, tuned)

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
	var share: float = payload.get("share", 0.0)
	var offset: Vector3 = payload.get("offset", Vector3.ZERO)
	var lead := instance_from_id(int(payload.get("lead", 0))) as GoreBone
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

func _sever_region(
	region: StringName,
	hit_position: Vector3,
	hit_normal: Vector3,
	direction: Vector3,
	launch_speed: float,
	with_secondary: bool = true
) -> bool:
	var root_name := String(sever_root_bones.get(String(region), ""))
	var root_idx := skeleton.find_bone(root_name)
	if root_idx < 0:
		return false
	var bone_set := _collect_bone_subtree(root_idx)
	var fallback_idx := skeleton.get_bone_parent(root_idx)
	# The splitter needs the sever plane before it can cut; the dish then reuses
	# that same plane, so the cap and the mesh edge are one opening.
	# A limb leaves whole: its joint plane slices across the torso, so a
	# positional cut would take a diagonal slab of the body with the arm or
	# leg. The head and the torso keep the plane; on a head cut a surface
	# more than 0.12 m below the cut goes by whole-triangle ownership, while a
	# collar wholly above that line can still ride the head (open close-up).
	var ownership := region != &"head" and region != &"torso"
	var plane := _stump_geometry.cut_frame(region, root_idx)
	var cap_radius_limit := HEAD_GIB_CAP_RADIUS if region == &"head" else 0.0
	var extracted := _geometry.extract(
		bone_set, _meat_material, fallback_idx, _inner_tissue_material, plane,
		ownership, cap_radius_limit, region == &"head"
	)
	if extracted.is_empty():
		return false
	_severed[String(region)] = true
	# A piece can take the sockets of the parts that already left with it: the
	# chest carries the neck and shoulder openings, so those covers move out
	# with it instead of staying at the pose the chest had.
	_stump_geometry.drop_stumps_in_bone_set(bone_set)
	if region == &"torso":
		# The torso's own sever is the gib burst: the whole upper body leaves,
		# so a follow-up burst of the head and limbs would read nothing.
		_burst_triggered = true
	# The splitter's plane loops are the real opening the cut left. Feed them to
	# the dish so a head cut is sized from the neck hole instead of the 5 cm
	# Neck collider, and hide the meat cores the opening looks down at.
	var stump_loops: Array = extracted.get("cut_loops", [])
	if stump_loops.is_empty():
		stump_loops = extracted.get("body_fallback_loops", [])
	var cut_frame := _stump_geometry.retained_cut_frame(region, root_idx, stump_loops, plane)
	var body_mesh := extracted["body_mesh"] as ArrayMesh
	# The lining is rebuilt from the mesh the cut kept: it is the inner surface
	# of the body that is still there, so an opening shows solid meat under
	# the skin instead of a sheet of red kept from before the cut.
	var relined := _geometry.append_lining(body_mesh, _lining_material, lining_inset_meters)
	if relined != null:
		body_mesh = relined
	mesh_instance.mesh = body_mesh
	_stump_geometry.clip_interior_fill(cut_frame)
	var gib_mesh: ArrayMesh = extracted["gib_mesh"]
	var gib_before := 0
	if debris_root:
		gib_before = debris_root.get_child_count()
	if gib_mesh.get_surface_count() > 0:
		var details := {
			"mass": float(mass_by_region.get(String(region), 4.0)),
			"center_of_mass": extracted.get("center_of_mass", Vector3.ZERO),
			"has_measure": bool(extracted.get("has_measure", false)),
			"collision_points": extracted.get("collision_points", PackedVector3Array()),
			"region": String(region),
		}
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
	if gore_style == GORE_STYLE_HAPPY_WHEELS:
		_loosen_new_gibs(gib_before)
	var body_cap_mesh: ArrayMesh = extracted.get("body_cap_mesh") as ArrayMesh
	var use_skinned_cap := (
		body_cap_mesh != null and bool(_stump_geometry.stump_policy(region).get("skinned_cap", true))
	)
	if use_skinned_cap:
		_stump_geometry.add_skinned_body_cap(body_cap_mesh, region)
	if not use_skinned_cap or not stump_loops.is_empty():
		_stump_geometry.add_stump(region, root_idx, stump_loops, cut_frame)
	if blood and wound_enabled:
		var attachment_bone := String(stump_attachment_bones.get(String(region), ""))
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
		blood.apply_body_overlay(mesh_instance)
	_free_severed_physical_bones(bone_set)
	var cut_velocity := direction * 1.7
	if blood:
		var spray := cut_velocity.normalized()
		if gore_style == GORE_STYLE_HAPPY_WHEELS:
			# A large part leaving is the spew. The other styles keep the
			# short socket puff; the shot lays the one floor pool.
			blood.spawn_sever_effect(hit_position, hit_normal, spray)
		else:
			blood.spawn_cut_puff(hit_position, hit_normal, spray)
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

func set_gore_style(index: int) -> void:
	gore_style = posmod(index, GORE_STYLE_NAMES.size())
	_sync_style_holes()


func gore_style_name() -> String:
	return "%d  %s" % [5 + gore_style, GORE_STYLE_NAMES[gore_style]]


func _process(delta: float) -> void:
	if gore_style == GORE_STYLE_LEFT_4_DEAD and not _style_wounds.is_empty():
		_sync_style_holes()
	if _push_budget < 1.0:
		_push_budget = minf(1.0, _push_budget + delta * PUSH_BUDGET_RECOVERY)
	if _ragdoll_active:
		_pose.sync_visual_skeleton()
		_stump_geometry.sync_interior_fill()
	elif _hitbox != null:
		# A walking target no longer stands in its rest pose; refreshing the
		# capsules from the animated pose is what makes a shot land on the
		# body the player sees instead of on where it stood.
		_ragdoll_builder.refresh_hitbox(_hitbox)
	if _injured_left > 0.0:
		_injured_left -= delta
		if _injured_left <= 0.0:
			_pose.idle()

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

func _on_gib_trail(position: Vector3, normal: Vector3, size: float, effect_stamp: int) -> void:
	call_deferred("_apply_gib_trail", position, normal, size, effect_stamp)

func _apply_gib_trail(position: Vector3, normal: Vector3, size: float, effect_stamp: int) -> void:
	if effect_stamp != _effect_stamp or blood == null:
		return
	blood.spawn_trail_splat(position, normal, size)


func _is_limb_region(region: StringName) -> bool:
	var name := String(region)
	return name.ends_with("arm") or name.ends_with("leg")


## A second shot on a limb that already left. Impact only: no sever cloud.
func _break_loose_piece(
	hit_position: Vector3,
	hit_normal: Vector3,
	direction: Vector3,
	impulse: float,
	region: StringName
) -> void:
	if blood:
		blood.spawn_impact(hit_position, hit_normal, direction, 28.0, false, true)
	if _gib_presentation == null or debris_root == null:
		return
	var before := debris_root.get_child_count()
	_gib_presentation.spawn_secondary_chunks(
		hit_position,
		direction,
		_launch_speed(0.7, impulse),
		region
	)
	_loosen_new_gibs(before)


## Detached pieces from this break use a soft hinge feel: low damp, capped spin.
func _loosen_new_gibs(previous_count: int) -> void:
	if debris_root == null:
		return
	for index in range(previous_count, debris_root.get_child_count()):
		var gib := debris_root.get_child(index) as GoreGib
		if gib == null:
			continue
		gib.linear_damp = 0.08
		gib.angular_damp = 0.05
		gib.angular_velocity += Vector3(
			_rng.randf_range(-4.0, 4.0),
			_rng.randf_range(-4.0, 4.0),
			_rng.randf_range(-4.0, 4.0)
		)


func _open_style_hole(
	hit_position: Vector3,
	hit_normal: Vector3,
	region: StringName,
	bone_name: StringName
) -> void:
	if _style_wounds.size() < STYLE_HOLE_CAP:
		var bone_idx := _style_bone_index(bone_name, region)
		if bone_idx >= 0:
			var bone_xform := skeleton.global_transform * _current_bone_pose(bone_idx)
			_style_wounds.append({
				"bone": bone_idx,
				"local": bone_xform.affine_inverse() * hit_position,
			})
	if region == &"torso":
		_seat_cavity(hit_position, hit_normal, bone_name)
	_sync_style_holes()


func _style_bone_index(bone_name: StringName, region: StringName) -> int:
	if skeleton == null:
		return -1
	var idx := skeleton.find_bone(String(bone_name))
	if idx >= 0:
		return idx
	idx = skeleton.find_bone(String(sever_root_bones.get(String(region), "")))
	if idx >= 0:
		return idx
	return skeleton.find_bone(String(torso_segment()[0]))


func _seat_cavity(hit_position: Vector3, hit_normal: Vector3, bone_name: StringName) -> void:
	if _cavity_root != null or skeleton == null:
		return
	var bone_idx := _style_bone_index(bone_name, &"torso")
	if bone_idx < 0:
		return
	if _organ_source == null:
		_organ_source = GoreGibBuilder.new()
	var attach := BoneAttachment3D.new()
	attach.name = "CavityOrgans"
	attach.bone_name = skeleton.get_bone_name(bone_idx)
	skeleton.add_child(attach)
	var bone_xform := skeleton.global_transform * _current_bone_pose(bone_idx)
	var into := bone_xform.affine_inverse().basis * (-hit_normal)
	if into.length_squared() < 0.0001:
		into = Vector3(0.0, 0.0, 1.0)
	into = into.normalized()
	var seat := bone_xform.affine_inverse() * hit_position + into * 0.06
	_add_seated_organ(attach, _organ_source.build_heart(), seat)
	_add_seated_organ(attach, _organ_source.build_lungs(), seat + into * 0.03 + Vector3(0.0, 0.04, 0.0))
	_cavity_root = attach


func _add_seated_organ(parent: Node3D, built: Dictionary, local_position: Vector3) -> void:
	var mesh: Mesh = built.get("mesh")
	if mesh == null:
		return
	var organ := MeshInstance3D.new()
	organ.mesh = mesh
	organ.position = local_position
	organ.material_override = _organ_material
	organ.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(organ)


func _sync_style_holes() -> void:
	var count := 0
	var center_0 := Vector3.ZERO
	var center_1 := Vector3.ZERO
	if gore_style == GORE_STYLE_LEFT_4_DEAD and skeleton != null:
		count = mini(_style_wounds.size(), STYLE_HOLE_CAP)
		if count > 0:
			center_0 = _wound_world(_style_wounds[0])
		if count > 1:
			center_1 = _wound_world(_style_wounds[1])
	_write_hole_uniforms(count, center_0, center_1)
	if _cavity_root != null and is_instance_valid(_cavity_root):
		_cavity_root.visible = gore_style == GORE_STYLE_LEFT_4_DEAD and count > 0


func _wound_world(wound: Dictionary) -> Vector3:
	var bone_idx := int(wound.get("bone", -1))
	var local: Vector3 = wound.get("local", Vector3.ZERO)
	if bone_idx < 0:
		return global_position
	return skeleton.global_transform * _current_bone_pose(bone_idx) * local


func _write_hole_uniforms(count: int, center_0: Vector3, center_1: Vector3) -> void:
	if mesh_instance != null and mesh_instance.mesh != null:
		for surface in mesh_instance.mesh.get_surface_count():
			var mat := mesh_instance.mesh.surface_get_material(surface) as ShaderMaterial
			if mat == null or mat.shader != GARMENT_SHADER:
				continue
			_set_hole_params(mat, count, center_0, center_1)
	if _lining_material != null:
		_set_hole_params(_lining_material, count, center_0, center_1)


func _set_hole_params(mat: ShaderMaterial, count: int, center_0: Vector3, center_1: Vector3) -> void:
	mat.set_shader_parameter("wound_count", count)
	mat.set_shader_parameter("wound_center_0", center_0)
	mat.set_shader_parameter("wound_center_1", center_1)
	mat.set_shader_parameter("wound_hole_radius", STYLE_HOLE_RADIUS)
