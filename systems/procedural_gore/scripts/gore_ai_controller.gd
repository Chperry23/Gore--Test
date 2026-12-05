class_name GoreAiController
extends Node3D

## Basic patrol for a standing target. It walks a loop of waypoints, turns to
## face the player inside `face_range`, staggers when a non-lethal hit lands and
## stops moving while the body is down. The seated clone is never listed here,
## so it keeps sitting.
##
## The controller owns motion; the target owns its own pose and its clips. It
## calls clips through the target's own AnimationPlayer, and the shot reaction
## in `GoreDummy` still decides a wound from a cut.

@export var dummy: GoreDummy
@export var player: Node3D
## World positions of the patrol loop, in walk order.
@export var patrol_points: Array[Vector3] = []

@export_range(0.0, 3.0, 0.01) var walk_speed: float = 0.85
@export_range(0.2, 12.0, 0.1) var face_range: float = 4.0
@export_range(0.0, 720.0, 1.0) var turn_speed_degrees: float = 160.0
@export_range(0.0, 1.0, 0.01) var stagger_distance: float = 0.35
@export_range(0.05, 1.0, 0.01) var stagger_seconds: float = 0.35
@export_range(0.02, 0.6, 0.01) var waypoint_reach: float = 0.12

const PATROL_CLIP := &"guard/standard_walk"
const TURN_CLIP := &"guard/walk_in_circle"
const ARRIVE_CLIP := &"guard/rifle_walk_to_stop"

var _goal: int = 0
var _clip: StringName = &""
var _arriving := false
var _stagger_left := 0.0
var _stagger_axis := Vector3.BACK
var _down := false


func _ready() -> void:
	if dummy != null:
		dummy.hit_received.connect(_on_hit_received)
		dummy.target_eliminated.connect(_on_target_eliminated)
		dummy.dummy_reset.connect(_on_dummy_reset)


func _physics_process(delta: float) -> void:
	if dummy == null or not is_instance_valid(dummy):
		return
	# No motion while the body is down: the ragdoll owns the transform once it
	# has started, and a knocked-down target must not keep patrolling.
	if _down or dummy.is_ragdoll_active():
		return
	if _stagger_left > 0.0:
		_stagger_left -= delta
		dummy.position += _stagger_axis * (stagger_distance / maxf(stagger_seconds, 0.001)) * delta
		return
	if _face_player(delta):
		return
	_patrol(delta)


## Turns to face the player and holds still inside `face_range`. The turn is a
## yaw on the spot, so the body's feet stay planted.
func _face_player(delta: float) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	var to_player := player.global_position - dummy.global_position
	to_player.y = 0.0
	if to_player.length_squared() < 0.0001 or to_player.length() > face_range:
		return false
	var yaw := atan2(to_player.x, to_player.z)
	var body_yaw := wrapf(dummy.rotation.y, -PI, PI)
	var turn := wrapf(yaw - body_yaw, -PI, PI)
	var step := deg_to_rad(turn_speed_degrees) * delta
	dummy.rotation.y = body_yaw + clampf(turn, -step, step)
	_play(TURN_CLIP)
	_arriving = false
	return true


func _patrol(delta: float) -> void:
	if patrol_points.is_empty():
		_play(PATROL_CLIP)
		return
	var to_goal := patrol_points[_goal % patrol_points.size()] - dummy.global_position
	to_goal.y = 0.0
	var distance := to_goal.length()
	if distance < waypoint_reach:
		_goal += 1
		# The arrival is a stop, not a walk: it plays once and the next
		# segment starts the walk from the pose it left.
		_arriving = true
		_play(ARRIVE_CLIP)
		return
	if _arriving and distance > 1.0:
		_arriving = false
	dummy.position += to_goal / distance * walk_speed * delta
	var yaw := atan2(to_goal.x, to_goal.z)
	dummy.rotation.y = lerp_angle(dummy.rotation.y, yaw, clampf(delta * 8.0, 0.0, 1.0))
	if not _arriving:
		_play(PATROL_CLIP)


func _play(clip: StringName) -> void:
	if _clip == clip or dummy == null:
		return
	var animation_player := dummy.animation_player
	if animation_player == null or not animation_player.has_animation(clip):
		return
	animation_player.play(clip)
	_clip = clip


## A wound is not a cut: the target keeps its feet, so the controller staggers
## it away from the player. A severing hit or a kill stops the patrol.
func _on_hit_received(
	_region: StringName,
	_damage: float,
	_region_damage: float,
	_total_health: float,
	severed: bool
) -> void:
	if severed or _down:
		return
	_stagger_left = stagger_seconds
	var away := Vector3.BACK
	if player != null and is_instance_valid(player):
		away = dummy.global_position - player.global_position
		away.y = 0.0
	if away.length_squared() > 0.0001:
		_stagger_axis = away.normalized()


func _on_target_eliminated() -> void:
	_down = true
	_stagger_left = 0.0


func _on_dummy_reset() -> void:
	_down = false
	_stagger_left = 0.0
	_arriving = false
	_clip = &""
	_goal = 0
