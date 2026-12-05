class_name GoreProfile
extends Resource

## Portable gore tuning for one skinned character. `GoreSystem.attach` assigns a
## profile to a new model, so another game transplants the system by describing
## its rig here instead of editing the Mixamo defaults in `GoreDummy`. Every
## table is the shipped Male 01 happy-path value: a model without a profile
## (the lab scene) behaves exactly as before.
##
## Bone names are the plain names after the `mixamorig:` prefix and the numeric
## suffix are stripped (see `GorePoseSync._normalize_skeleton_bone_names`). The
## capability tables here are the portable contract: the geometry, caps, ragdoll
## and blood code read them from the dummy, which adopts them from its profile.
## The lab prop's seated pose still names its own thigh and shin bones. The lab
## scene's exported copies of these tables are its default, so a scene without a
## profile is unchanged.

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
## The torso is severable at a spine joint: the whole upper body leaves as one
## gib and the hips stay, and a cap closes each side of the cut.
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
@export var physical_bones: Array[StringName] = [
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
## The joint block is rig-specific too: another model's joints are not these
## chains, so a profile replaces the builder's shipped Mixamo tables.
@export var shoulder_chain: Array[StringName] = [&"LeftShoulder", &"RightShoulder"]
@export var torso_chain: Array[StringName] = [
	&"Hips",
	&"Spine",
	&"Spine1",
	&"Spine2",
	&"Neck",
]
@export var distal_bones: Array[StringName] = [
	&"LeftShoulder",
	&"RightShoulder",
	&"LeftForeArm",
	&"RightForeArm",
	&"LeftHand",
	&"RightHand",
	&"LeftLeg",
	&"RightLeg",
	&"LeftFoot",
	&"RightFoot",
]
@export var limb_proximal_bones: Array[StringName] = [
	&"LeftArm", &"RightArm", &"LeftUpLeg", &"RightUpLeg"
]
@export var hinge_bones: Array[StringName] = [
	&"LeftForeArm", &"RightForeArm", &"LeftLeg", &"RightLeg"
]
@export var cone_limits_degrees: Dictionary = {
	&"Spine": Vector2(62.0, 48.0),
	&"Spine1": Vector2(62.0, 48.0),
	&"Spine2": Vector2(62.0, 48.0),
	&"Neck": Vector2(60.0, 50.0),
	&"Head": Vector2(60.0, 50.0),
	&"LeftShoulder": Vector2(58.0, 58.0),
	&"RightShoulder": Vector2(58.0, 58.0),
	&"LeftArm": Vector2(62.0, 48.0),
	&"RightArm": Vector2(62.0, 48.0),
	&"LeftHand": Vector2(58.0, 58.0),
	&"RightHand": Vector2(58.0, 58.0),
	&"LeftUpLeg": Vector2(62.0, 48.0),
	&"RightUpLeg": Vector2(62.0, 48.0),
	&"LeftFoot": Vector2(60.0, 48.0),
	&"RightFoot": Vector2(60.0, 48.0),
}
@export var gameplay_anatomical_bones: Array[StringName] = [&"Neck", &"Head"]
## The bone a seated clone drops: the rig's root, not a mixamo name.
@export var idle_root_bone: StringName = &"Hips"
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
## The three meat cores that block the hollow shell's far wall through a cut.
## A cut opens the chest, so `GoreStumpGeometry` hides a core above the sever
## plane and squashes one that spans it; these are the only bones written here.
@export var interior_fills: Array = [
	{
		"bone": "Spine2",
		"size": Vector3(0.110, 0.050, 0.090),
		"offset": Vector3.ZERO,
	},
	{"bone": "Spine1", "size": Vector3(0.115, 0.140, 0.095)},
	{"bone": "Hips", "size": Vector3(0.110, 0.090, 0.095)},
]
## Cut-cover overrides per region kind ("head", "limb"), with `sink`,
## `depth` and `skinned_cap` keys. Empty keeps the shipped policy owned by
## `GoreStumpGeometry`: the opening radius is measured from the cut and must not
## be re-scaled by a profile.
@export var stump_policy: Dictionary = {}
