class_name ViewmodelArms
extends Node3D
## Authored printed gauntlets for the first-person viewmodel. The right glove
## holds the pistol grip, the left supports the fore-end; both sleeves run back
## toward the lower corners of the camera. GunAssembler supplies both hand anchors.
##
## The reload clip is an authored rotation of the left arm around its elbow, so
## the sleeve and glove stay connected while the hand clears the magazine well.

const RELOAD_LENGTH := 1.4
## The grid guns have thinner barrels than the old whole-gun meshes. The support
## forearm was the worst offender: its sleeve sat between the camera and the
## barrel, hiding the front half of every short build. Scale the whole arm, not
## only the glove, and solve the hand position through that scale so the anchors
## still land on the printed part.
## The gun is now presented at ~1.02 in the viewmodel (was 0.9). Trim the arms
## so the receiver fills the firing hand and the support glove is not a claw
## wrapped around a pistol-sized grip.
const RIGHT_ARM_SCALE := 0.78
const LEFT_ARM_SCALE := 0.72

@onready var _right: Node3D = $RightArm
@onready var _left: Node3D = $LeftArm
@onready var _right_hand: Node3D = $RightArm/RightHand
@onready var _left_hand: Node3D = $LeftArm/LeftHand
@onready var _anim: AnimationPlayer = $AnimationPlayer


## [param support] is the underside of the fore-end, not the barrel axis. The
## style tells the left glove whether it is cupping a handguard or wrapping a
## bare barrel.
func set_anchors(grip: Vector3, support: Vector3, style := "handguard") -> void:
	_anim.stop()
	_right.scale = Vector3.ONE * RIGHT_ARM_SCALE
	_left.scale = Vector3.ONE * LEFT_ARM_SCALE
	_right_hand.scale = Vector3.ONE
	_left_hand.scale = Vector3.ONE
	# The hand nodes are the authored grip anchors. Their local offset is scaled
	# with the arm node, so subtract that scaled offset to land the glove on the
	# gun instead of duplicating constants here and in the scene.
	# Small presentation offsets: pull both gloves toward the camera and slightly
	# down so the palm and fingers sit on the outside of the printed surfaces
	# instead of intersecting them.
	_right.position = grip - _right_hand.position * RIGHT_ARM_SCALE + Vector3(0.0, -0.008, 0.014)
	_left.position = support - _left_hand.position * LEFT_ARM_SCALE + Vector3(0.0, -0.012, 0.016)
	_right.rotation_degrees = Vector3.ZERO
	_left.rotation_degrees = Vector3.ZERO
	# Show the glove instead of the back of the wrist: roll the firing hand
	# slightly and turn the support hand so its thumb rides the top of the
	# fore-end while the fingers wrap underneath.
	_right_hand.rotation_degrees = Vector3(0.0, -9.0, 4.0)
	if style == "barrel":
		_left_hand.rotation_degrees = Vector3(10.0, 0.0, -22.0)
	elif style == "receiver":
		_left_hand.rotation_degrees = Vector3(4.0, 0.0, -14.0)
	elif style == "foregrip":
		# A bolted-on grip is close to vertical, so the wrist rolls further over
		# than it does cupping a flat handguard rail.
		_left_hand.rotation_degrees = Vector3(6.0, 0.0, -30.0)
	else:
		_left_hand.rotation_degrees = Vector3(2.0, 0.0, -8.0)


func play_reload(duration: float) -> void:
	_right.rotation_degrees = Vector3.ZERO
	_left.rotation_degrees = Vector3.ZERO
	_anim.play(&"reload", 0.08)
	_anim.speed_scale = RELOAD_LENGTH / maxf(0.3, duration)


func cancel_reload() -> void:
	_anim.stop()
	_right.rotation_degrees = Vector3.ZERO
	_left.rotation_degrees = Vector3.ZERO
	_right_hand.rotation_degrees = Vector3(0.0, -9.0, 4.0)
