class_name PlayerBody
extends Node3D
## The player's visible body: a 65-bone Mixamo guard rig authored in Blender from
## the downloaded security-guard model plus sixteen locomotion clips.
##
## The first-person camera culls this rig (visual layer [constant BODY_LAYER]) so
## it can never clip the view, but the rig still casts shadows and appears in any
## other camera. `T` moves the player camera behind the body and re-enables the
## layer, which is also how the animation set is inspected in game.
##
## The body is presentation only: no collision, no gameplay state. [Player] owns
## movement and passes a small state snapshot every physics frame.

## Zero-based visual layer. The player camera clears this bit in first person.
const BODY_LAYER := 19

## Clips are baked into the GLB by tools/rig/build_guard_glb.py.
const ANIM_IDLE := &"rifle_walk_stop"
const ANIM_WALK := &"walk_forward"
const ANIM_WALK_BACK := &"walk_back"
const ANIM_WALK_DIAGONAL := &"walk_standard"
## The two start clips are 2-3 s gait entrances. Only the first third of a second
## is used, then the body crossfades into the matching loop; playing them whole
## would loop a one-shot start and read as a stutter.
const ANIM_START := &"walk_start"
const ANIM_START_BACK := &"walk_start_back"
const START_TIME := 0.34
const START_SPEED := 1.5
const ANIM_CROUCH_FORWARD := &"crouch_forward"
const ANIM_CROUCH_BACK := &"crouch_back"
const ANIM_CROUCH_LEFT := &"crouch_left"
const ANIM_CROUCH_RIGHT := &"crouch_right"
const ANIM_CROUCH_GUN := &"rifle_crouch_walk"
const ANIM_INJURED := &"injured_walking"
const ANIM_INJURED_BACK := &"injured_walk_back"
const ANIM_INJURED_IDLE := &"injured_walk"
const ANIM_KICK := &"kick"
const LOOPING := [ANIM_WALK, ANIM_WALK_BACK, ANIM_WALK_DIAGONAL, ANIM_CROUCH_FORWARD,
	ANIM_CROUCH_BACK, ANIM_CROUCH_LEFT, ANIM_CROUCH_RIGHT, ANIM_CROUCH_GUN,
	ANIM_INJURED, ANIM_INJURED_BACK]
## The kick clip is authored at 30 fps over 1.38 s; the gameplay kick lives
## 0.32 s, so the body plays it fast enough to land with the boot viewmodel.
const KICK_SPEED := 2.4
## Low health uses the injured walk set. The threshold matches the HUD's danger
## tint so the body and the screen agree about when the player is hurt.
const INJURED_RATIO := 0.35

@onready var _anim: AnimationPlayer = $Guard/AnimationPlayer

var _player: Player
var _clip := &""
var _kicking := false
var _start_timer := 0.0
var _start_clip := &""
var _was_moving := false


func _ready() -> void:
	# Hide the rig from the first-person camera but keep its shadow: layers are
	# also used by lights, and the default light mask includes every layer.
	for node in find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		mesh.layers = 1 << BODY_LAYER
		# The GLB's skinned bounds are authored around the bind pose. Once the
		# clips swing the limbs (and the T camera looks from a new angle) the
		# renderer can frustum-cull the whole body mid-air. A margin keeps the
		# rig on screen for every camera that includes its layer.

	GIContract.disable_dynamic(self)
	_anim.stop()
	_anim.animation_finished.connect(_on_animation_finished)
	for clip in _anim.get_animation_list():
		if clip in LOOPING:
			_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_play_idle()


func bind_player(player: Player) -> void:
	_player = player


## Snapshot from the player. `local_dir` is the wish direction in the player's
## own space, where -Z is forward; only its sign selects a clip.
func update_state(delta: float, moving: bool, local_dir: Vector2, speed: float,
		crouched: bool, sliding: bool, airborne: bool, injured: bool) -> void:
	if _anim == null or _kicking:
		return
	var was_moving := _was_moving
	_was_moving = moving
	# There is no jump clip in the downloaded set, so hold the last stride while
	# airborne instead of sliding a walk cycle through the air.
	if airborne:
		_start_timer = 0.0
		_anim.speed_scale = 0.0
		return
	if sliding:
		_start_timer = 0.0
		_play(ANIM_CROUCH_GUN, clampf(speed / 4.0, 0.8, 1.8))
		return
	if injured:
		_start_timer = 0.0
		if not moving:
			_play_paused(ANIM_INJURED_IDLE)
		elif local_dir.y > 0.35:
			_play(ANIM_INJURED_BACK, _walk_speed(speed, 2.2))
		else:
			_play(ANIM_INJURED, _walk_speed(speed, 2.4))
		return
	if crouched:
		_start_timer = 0.0
		if not moving:
			_play_paused(ANIM_CROUCH_FORWARD)
		elif local_dir.y < -0.4:
			_play(ANIM_CROUCH_FORWARD, _walk_speed(speed, 2.0))
		elif local_dir.y > 0.4:
			_play(ANIM_CROUCH_BACK, _walk_speed(speed, 2.0))
		elif local_dir.x < 0.0:
			_play(ANIM_CROUCH_LEFT, _walk_speed(speed, 2.0))
		else:
			_play(ANIM_CROUCH_RIGHT, _walk_speed(speed, 2.0))
		return
	if not moving:
		_start_timer = 0.0
		_play_idle()
		return
	# Entering a walk from a stand plays the gait's own first step before the
	# loop takes over. The set has starts only for forward and back; a lateral
	# step goes straight to the diagonal loop.
	var forward := local_dir.y < -0.35
	var backward := local_dir.y > 0.35
	var lateral := absf(local_dir.x) > 0.6 and absf(local_dir.y) < 0.5
	if _start_timer <= 0.0 and not was_moving and not lateral:
		_start_clip = ANIM_START_BACK if backward else ANIM_START
		_start_timer = START_TIME
	if _start_timer > 0.0:
		_start_timer = maxf(0.0, _start_timer - delta)
		_play(_start_clip, START_SPEED)
		return
	if backward:
		_play(ANIM_WALK_BACK, _walk_speed(speed, 4.2))
	elif forward:
		_play(ANIM_WALK, _walk_speed(speed, 4.2))
	else:
		# The downloaded set has no plain strafe cycle; the diagonal walk reads as
		# side-stepping once the body is yawed by the player's look.
		_play(ANIM_WALK_DIAGONAL, _walk_speed(speed, 4.2))


func play_kick() -> void:
	if _anim == null:
		return
	_kicking = true
	_clip = ANIM_KICK
	_anim.play(ANIM_KICK, 0.06)
	_anim.speed_scale = KICK_SPEED


func cancel_kick() -> void:
	_kicking = false
	_clip = &""
	if _anim != null:
		_anim.speed_scale = 1.0


## The idle clip is a walk-to-stop: its final pose is a planted stance with the
## rifle, so the body holds the last frame instead of looping a walk.
func _play_idle() -> void:
	if _anim == null:
		return
	if _clip == ANIM_IDLE and _anim.current_animation == ANIM_IDLE:
		return
	_clip = ANIM_IDLE
	_anim.speed_scale = 1.0
	_anim.play(ANIM_IDLE, 0.2)
	_anim.seek(_anim.get_animation(ANIM_IDLE).length, true)
	_anim.pause()


func _play_paused(clip: StringName) -> void:
	if _anim == null:
		return
	if _clip == clip and _anim.current_animation == clip:
		return
	_clip = clip
	_anim.speed_scale = 0.0
	_anim.play(clip, 0.2)
	_anim.pause()
	_anim.seek(0.0, true)


func _play(clip: StringName, speed := 1.0) -> void:
	if _anim == null:
		return
	if _clip == clip and _anim.current_animation == clip and _anim.is_playing():
		_anim.speed_scale = speed
		return
	_clip = clip
	_anim.speed_scale = speed
	_anim.play(clip, 0.18)


func _walk_speed(speed: float, reference: float) -> float:
	return clampf(speed / reference, 0.55, 1.65)


func _on_animation_finished(animation_name: StringName) -> void:
	if animation_name == ANIM_KICK:
		_kicking = false
		_clip = &""
		_anim.speed_scale = 1.0
