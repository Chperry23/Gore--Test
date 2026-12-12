class_name Player
extends CharacterBody3D
## First-person player.
##
## B-01 default: 5.0 m/s, no sprint. B-02: one dash, 1.2 s cooldown.
## B-09 default: health with pickups only, no regeneration.

signal health_changed(current: float, maximum: float)
signal died
signal prompt_changed(text: String)
signal notice(text: String)
## Emitted at the strike frame for camera/UI feedback hooks. The probe records
## this to prove recoil and shake even when a screenshot lands a frame later.
signal kick_feedback(recoil_pitch: float, shake: float, hit_enemy: bool)

@export_group("Movement")
@export var move_speed := 5.0
@export var acceleration := 60.0
@export var air_acceleration := 16.0
@export var friction := 8.0
@export var jump_velocity := 4.6
@export var gravity := 18.0
@export var dash_speed := 13.0
@export var dash_time := 0.15
@export var dash_cooldown := 1.2
@export var interact_range := 2.8
@export var max_horizontal_speed := 18.0

@export_group("Crouch and slide")
@export var crouch_speed := 2.5
@export var stand_height := 1.75
@export var crouch_height := 1.2
@export var slide_height := 1.0
## Authored in player.tscn. Their heights are the stance source; the numeric
## exports stay as fallbacks for a player spawned without the scene resources.
@export var crouch_capsule: CapsuleShape3D
@export var slide_capsule: CapsuleShape3D
@export var stand_eye := 1.55
@export var crouch_eye := 1.05
@export var slide_eye := 0.85
@export var eye_lerp_speed := 18.0
@export var slide_min_speed := 6.0
@export var slide_stop_speed := 2.0
@export var slide_drag_early := 3.5
@export var slide_drag_late := 14.0
@export var slide_early_time := 0.6
@export var slide_steer_accel := 12.0
## The slide is a verb, not a modifier: one jump-sized push on entry, then a
## cooldown so it cannot be farmed as free speed. Apex and Titanfall both land on
## two seconds. The push is smaller than Apex's 3.8 m/s on purpose: these rooms
## are DOOM-small, and a big impulse in a small room reads as loss of control.
@export var slide_boost := 1.8
@export var slide_boost_cooldown := 2.0
## Playtest asked for 10% less: the slide carried the player too far, too fast
## for rooms this small. Scaling the entry speed is the single knob that tones
## both down, and the shorter travel distance follows from the same change.
@export var slide_speed_scale := 0.9
## A crouch tap must not produce a one-frame slide: the capsule would chatter and
## the slide loop would machine-gun. Apex's slide-jump window is 0.21 s.
@export var slide_min_time := 0.22
## Camera punctuation, both scaled by the Shake setting so 0 means perfectly
## steady. Small on purpose: tilt is the most common motion-sickness trigger.
@export var slide_fov_kick := 4.0
@export var slide_roll_max := 1.5

@export_group("Wall movement")
@export var wall_reach := 0.2
@export var wall_slide_fall := 6.0
@export var wall_slide_max_time := 1.0
@export var wall_coyote_time := 0.12
## Restored wall jump on Space. One per airtime, reset only by touching the
## floor, with the same curve the wall kick uses: holding into the wall trades
## distance for height.
@export var wall_jump_out_away := 7.0
@export var wall_jump_out_into := 3.0
@export var wall_jump_up_away := 4.6
@export var wall_jump_up_into := 5.6

@export_group("Kick")
## The boot is a forward hitbox, not a camera ray. The sphere reaches roughly
## 2.4 m from the feet and catches a crouched enemy the crosshair misses.
## Lengthened from 1.25 m after the kick read as too short to commit to.
@export var kick_range := 2.0
@export var kick_radius := 0.6
@export var kick_damage := 18.0
@export var kick_cooldown := 0.55
## Recoil is away from the contact. Ground is a small step; air is a nudge, so
## a whiffed kick cannot become an infinite air dash. Only a wall kick gives
## height, and the old wall-jump curve is preserved: holding into the wall buys
## height, holding away buys distance.
@export var kick_ground_push := 1.5
@export var kick_air_push := 3.0
@export var kick_wall_out_away := 7.0
@export var kick_wall_out_into := 3.0
@export var kick_wall_up_away := 4.6
@export var kick_wall_up_into := 5.6
@export var kick_enemy_push := 10.5
@export var kick_enemy_push_time := 0.26

@export_group("View")
## T moves the camera behind the player so the rigged body and its animations
## are visible. The offset is a chase distance, not a second aim origin: shots
## still leave the view through the crosshair.
@export var third_person_distance := 3.6
@export var third_person_shoulder := 0.6
@export var third_person_height := 0.5
@export var third_person_blend_speed := 5.0

@export_group("Game feel")
## How strongly the weapon's `handling` stat scales look speed. At 0 the stat
## does nothing; at 1.0 a 1.6-handling gun turns 60% faster than a 1.0 gun.
@export_range(0.0, 1.5, 0.05) var handling_turn_scale := 0.35
## The sighted sensitivity baseline; handling is applied on top, never saved
## into the setting, so changing guns cannot corrupt the player's preference.
@export var base_look_sensitivity := 0.0028
## Path, not a preloaded PackedScene: a static preload keeps the whole player
## (and its viewmodel meshes) alive until engine shutdown, where it showed up as
## leaked RIDs in headless/windowed runs. Load on demand instead.
const SCENE_PATH := "res://scenes/entities/player.tscn"
const GRENADE_SCRIPT := preload("res://game/combat/grenade.gd")
## Knife fallback numbers. Short enough that a ranged enemy can still punish a
## wild swing, strong enough that a zero-ammo player can clear a thrall.
const MELEE_RANGE := 2.4
const MELEE_DAMAGE := 65.0
const MELEE_COOLDOWN := 0.55


static func spawn() -> Player:
	return (ResourceLoader.load(SCENE_PATH, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene).instantiate() as Player

enum Stance { STAND, CROUCH, SLIDE }

@onready var camera: Camera3D = $Camera
@onready var _collision: CollisionShape3D = $Collision
@onready var weapon: Weapon = $Camera/Weapon
@onready var _grenade_hand: Node3D = $Camera/GrenadeHand
@onready var _knife_hand: Node3D = $Camera/KnifeHand
@onready var _weapon_viewmodel: Node3D = $Camera/Weapon/Viewmodel
@onready var _kick_viewmodel: KickViewmodel = $Camera/KickViewmodel
@onready var _body: PlayerBody = $Body

var max_health := 100.0
var health := 100.0
var projectile_parent: Node3D
var dead := false
var controls_locked := false

var _pitch := 0.0
var _dash_timer := 0.0
var _dash_cooldown := 0.0
var _dash_direction := Vector3.ZERO
var _recoil_pitch := 0.0
var _recoil_yaw := 0.0
var _shake := 0.0
var _hurt_flash := 0.0
var _current_prompt := ""
var _spawn_point := Vector3.ZERO
var _melee_cooldown := 0.0
var _hand_tween: Tween
var _grenade_rest := Vector3.ZERO
var _grenade_rest_rotation := Vector3.ZERO
var _knife_rest := Vector3.ZERO
var _knife_rest_rotation := Vector3.ZERO

var _stand_shape: CapsuleShape3D
var _crouch_shape: CapsuleShape3D
var _slide_shape: CapsuleShape3D
var _stance := Stance.STAND
var _crouched := false
var _sliding := false
var _slide_time := 0.0
var _slide_entry_speed := 0.0
var _target_eye := 1.55
var _camera_eye := 1.55
var _dash_from_floor := false
var _jump_grace := 0.0
## Space wall jump budget. One per airtime; floor contact is the only reset.
## The kick keeps its own separate air budget, so both verbs stay available.
var _wall_jumps := 0
var _wish_dir := Vector3.ZERO
var _wall_normal := Vector3.ZERO
var _wall_coyote := 0.0
var _wall_touching := false
var _wall_slide_time := 0.0
## One air kick per airtime, reset only by touching the floor. A pause or a
## controls lock must not refresh it; otherwise a menu could become a double jump.
var _air_kicks := 0
var _kick_cooldown := 0.0
var _kicking := false
var _kick_airborne := false
var _kick_wall := false
var _kick_normal := Vector3.ZERO
var _kick_forward := Vector3.ZERO
var _slide_boost_timer := 0.0
var _third_person := false
var _tp_distance := 0.0
var _tp_blend := 0.0
var _slide_dust: SlideDust
var _fall_speed := 0.0
var _land_dip := 0.0
var _active_fov := 90.0
var _roll := 0.0
var _look_delta := Vector2.ZERO


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	floor_snap_length = 0.4
	floor_max_angle = deg_to_rad(50.0)
	# The authored stand shape is the source for all three stances. Crouching
	# and sliding reuse its radius so the capsule can never change width under a
	# doorway or a crate.
	var base_shape := _collision.shape as CapsuleShape3D
	if base_shape == null:
		base_shape = CapsuleShape3D.new()
		base_shape.radius = 0.35
		base_shape.height = stand_height
	_stand_shape = base_shape.duplicate() as CapsuleShape3D
	# All three stance heights come from the authored scene resources; the
	# numeric exports are only fallbacks for a player built without them.
	stand_height = _stand_shape.height
	_crouch_shape = _stance_shape(crouch_capsule, crouch_height)
	_slide_shape = _stance_shape(slide_capsule, slide_height)
	crouch_height = _crouch_shape.height
	slide_height = _slide_shape.height
	_stance = Stance.STAND
	_collision.shape = _stand_shape
	_collision.position.y = stand_height * 0.5
	_camera_eye = stand_eye
	_target_eye = stand_eye
	camera.position.y = stand_eye
	camera.fov = float(GameState.settings.get("fov", 90.0))
	_active_fov = camera.fov
	_slide_dust = SlideDust.spawn()
	add_child(_slide_dust)
	weapon.shooter = self
	weapon.projectile_parent = projectile_parent
	weapon.equip(GameState.build, GameState.catalog)
	if _kick_viewmodel != null:
		_kick_viewmodel.impact.connect(_kick_impact)
		_kick_viewmodel.finished.connect(_kick_finished)
	if _body != null:
		_body.bind_player(self)
	# The body rig is culled from the first-person camera; T restores the bit.
	camera.cull_mask &= ~(1 << PlayerBody.BODY_LAYER)

	# Sidearms are plain viewmodel nodes so they do not depend on the current
	# build. Their rest poses are authored in player.tscn; a throw or swing
	# animates from that pose and returns to it.
	_grenade_rest = _grenade_hand.position
	_grenade_rest_rotation = _grenade_hand.rotation
	_knife_rest = _knife_hand.position
	_knife_rest_rotation = _knife_hand.rotation
	_grenade_hand.visible = false
	_knife_hand.visible = false
	# Sidearms are viewmodel geometry too: they receive GI but never inject it.
	GIContract.disable_dynamic(_grenade_hand)
	GIContract.disable_dynamic(_knife_hand)

	if GameState.mouse_capture:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _unhandled_input(event: InputEvent) -> void:
	if dead or controls_locked:
		return
	# Sidearms are event-driven, not polled: a click or key press is dispatched
	# once, and firing a completely dry gun falls through to the knife so zero
	# ammo is never a dead end. Weapon keeps polling `fire` for automatic fire.
	if event.is_action_pressed("grenade"):
		throw_grenade()
		return
	if event.is_action_pressed("melee"):
		melee()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("kick"):
		kick()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("view"):
		_set_third_person(not _third_person)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("fire") and can_melee_fallback():
		melee()
		return
	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		# The viewmodel lags behind the view; it reads the same motion the camera
		# just consumed, so the lag is a physical consequence, not a second input.
		_look_delta += event.relative
		var sensitivity := float(GameState.settings.get("sensitivity", base_look_sensitivity))
		rotate_y(-event.relative.x * sensitivity * look_handling())
		var invert := -1.0 if bool(GameState.settings.get("invert_y", false)) else 1.0
		_pitch = clampf(_pitch - event.relative.y * sensitivity * invert, deg_to_rad(-89.0), deg_to_rad(89.0))


func _physics_process(delta: float) -> void:
	if dead:
		velocity.y -= gravity * delta
		move_and_slide()
		Sfx.slide_stop()
		if _slide_dust != null:
			_slide_dust.update_speed(0.0, false)
		return

	if _dash_cooldown > 0.0:
		_dash_cooldown -= delta
	if _melee_cooldown > 0.0:
		_melee_cooldown = maxf(0.0, _melee_cooldown - delta)
	if _jump_grace > 0.0:
		_jump_grace = maxf(0.0, _jump_grace - delta)
	if _kick_cooldown > 0.0:
		_kick_cooldown = maxf(0.0, _kick_cooldown - delta)
	if _slide_boost_timer > 0.0:
		_slide_boost_timer = maxf(0.0, _slide_boost_timer - delta)
	# Coyote time outlives the wall contact itself. The normal is kept until the
	# window closes, while _wall_touching stops the slide from using it.
	if _wall_coyote > 0.0:
		_wall_coyote = maxf(0.0, _wall_coyote - delta)

	var input_direction := Vector3.ZERO
	if not controls_locked:
		input_direction = Vector3(
			Input.get_action_strength("move_right") - Input.get_action_strength("move_left"),
			0.0,
			Input.get_action_strength("move_back") - Input.get_action_strength("move_forward"))
		if input_direction.length() > 1.0:
			input_direction = input_direction.normalized()
	var wish := transform.basis * input_direction
	wish.y = 0.0
	if wish.length_squared() > 1.0:
		wish = wish.normalized()
	_wish_dir = wish

	var crouch_held := not controls_locked and Input.is_action_pressed("crouch")
	_update_stance(crouch_held, delta)

	# Jump before the movement step. The jump frame must not run ground
	# friction: a dash-jump would otherwise lose 1.7 m/s before it left the
	# floor, and a slide-jump would shed momentum on the same frame.
	var jumped := false
	if not controls_locked:
		if Input.is_action_just_pressed("dash") and not _kicking and _dash_cooldown <= 0.0:
			_start_dash(input_direction)
		if Input.is_action_just_pressed("jump"):
			jumped = _try_jump()

	if _dash_timer > 0.0:
		_dash_timer -= delta
		velocity.x = _dash_direction.x * dash_speed
		velocity.z = _dash_direction.z * dash_speed
		velocity.y = maxf(velocity.y, -1.0)
	elif not controls_locked:
		if _sliding:
			_apply_slide(delta)
		elif is_on_floor() and not jumped and _jump_grace <= 0.0:
			_apply_ground_friction(delta)
			var target_speed := crouch_speed if _crouched else move_speed
			_accelerate(_wish_dir, target_speed, acceleration, delta)
		else:
			_accelerate(_wish_dir, move_speed, air_acceleration, delta)

	if not is_on_floor():
		velocity.y -= gravity * delta
		if _wall_slide_active():
			velocity.y = maxf(velocity.y, -wall_slide_fall)
			_wall_slide_time += delta

	_clamp_horizontal_speed()
	_fall_speed = velocity.y
	var was_on_floor := is_on_floor()
	move_and_slide()
	_note_landing(was_on_floor)
	_update_slide_feedback()
	_update_wall_contact()
	_update_camera(delta)
	_update_body(delta)
	_update_interaction()


## True when the gun has nothing left to shoot, which is what turns the fire
## action into a knife swing.
func can_melee_fallback() -> bool:
	return weapon != null and weapon.magazine <= 0 and weapon.reserve <= 0


## A public read of the kick lockout for the weapon and future actions. The
## movement code still owns the state; consumers must not toggle it.
func is_kicking() -> bool:
	return _kicking


## Consumes one grenade from the stack and throws the pack mesh from the camera
## into the world, where [Grenade] owns the arc, fuse and blast.
func throw_grenade() -> bool:
	if dead or controls_locked or _kicking:
		return false
	if GameState.grenades <= 0:
		emit_signal("notice", "No grenades")
		Sfx.play("ui_click", -16.0, 0.9)
		return false
	var parent := projectile_parent
	if parent == null or not is_instance_valid(parent):
		parent = get_tree().current_scene
	if parent == null:
		return false
	GameState.add_grenade(-1)
	var grenade: Grenade = GRENADE_SCRIPT.new()
	parent.add_child(grenade)
	var basis := camera.global_transform.basis
	grenade.global_position = camera.global_position - basis.z * 0.55 - basis.y * 0.12
	grenade.thrown_by = self
	grenade.velocity = -basis.z * 12.0 + Vector3.UP * 2.6
	grenade.spin = Vector3(randf_range(-9.0, 9.0), randf_range(-7.0, 7.0),
		randf_range(-11.0, 11.0))
	_play_grenade_throw()
	emit_signal("notice", "Grenade out (%d left)" % GameState.grenades)
	Sfx.play("dash", -12.0, 0.85)
	return true


## A short camera ray, damage through the enemy's own take_damage entry point.
func melee() -> bool:
	if dead or controls_locked or _kicking or _melee_cooldown > 0.0:
		return false
	_melee_cooldown = MELEE_COOLDOWN
	var forward := -camera.global_transform.basis.z
	var query := PhysicsRayQueryParameters3D.create(camera.global_position,
		camera.global_position + forward * MELEE_RANGE, 1 | 4)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var struck := false
	if not hit.is_empty():
		var body = hit.get("collider")
		if body != null and body.has_method("take_damage"):
			if body is Enemy:
				(body as Enemy).next_hit_kind = &"slash"
			body.take_damage(MELEE_DAMAGE, hit["position"], forward)
			struck = true
	if struck:
		Sfx.play("hit_flesh", -3.0, randf_range(0.9, 1.1))
	else:
		Sfx.play("hit_stone", -8.0, 1.2)
	_play_knife_swing()
	return true


func _play_grenade_throw() -> void:
	_stop_hand_tween()
	# The throw replaces the gun for the moment the grenade is in the hand, for
	# the same reason as the knife swing: the gun occupies that screen corner.
	_weapon_viewmodel.visible = false
	_grenade_hand.visible = true
	_grenade_hand.position = _grenade_rest
	_hand_tween = create_tween()
	_hand_tween.tween_property(_grenade_hand, "position",
		_grenade_rest + Vector3(-0.06, 0.10, -0.32), 0.18) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hand_tween.tween_callback(func() -> void:
		_grenade_hand.visible = false
		_grenade_hand.position = _grenade_rest
		_refresh_weapon_visibility())


func _play_knife_swing() -> void:
	_stop_hand_tween()
	# The swing replaces the gun for its duration, so the pack knife is not
	# hidden behind the receiver in the same screen corner.
	_weapon_viewmodel.visible = false
	_knife_hand.visible = true
	_knife_hand.position = _knife_rest
	_knife_hand.rotation = _knife_rest_rotation
	# The blade rests yawed across the frame, then slashes down and across. A roll
	# about Z would spin the blade on its own axis and read as no swing at all.
	_hand_tween = create_tween()
	_hand_tween.tween_property(_knife_hand, "rotation:y",
		_knife_rest_rotation.y - 0.75, 0.10) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hand_tween.parallel().tween_property(_knife_hand, "rotation:x",
		_knife_rest_rotation.x + 0.55, 0.10)
	_hand_tween.parallel().tween_property(_knife_hand, "position",
		_knife_rest + Vector3(-0.06, 0.03, -0.02), 0.10)
	_hand_tween.tween_property(_knife_hand, "rotation:y", _knife_rest_rotation.y, 0.12)
	_hand_tween.parallel().tween_property(_knife_hand, "rotation:x", _knife_rest_rotation.x, 0.12)
	_hand_tween.parallel().tween_property(_knife_hand, "position", _knife_rest, 0.12)
	_hand_tween.tween_callback(func() -> void:
		_knife_hand.visible = false
		_knife_hand.rotation = _knife_rest_rotation
		_refresh_weapon_visibility())


func _stop_hand_tween() -> void:
	if _hand_tween != null and _hand_tween.is_valid():
		_hand_tween.kill()
	_refresh_weapon_visibility()


func _start_dash(input_direction: Vector3) -> void:
	if _kicking:
		return
	var direction := input_direction
	if direction.length() < 0.1:
		direction = Vector3(0, 0, -1)
	_dash_direction = (transform.basis * direction).normalized()
	_dash_direction.y = 0.0
	_dash_timer = dash_time
	_dash_cooldown = dash_cooldown
	_dash_from_floor = is_on_floor()
	Sfx.play("dash", -8.0)


## Crouch and slide are one stance machine: a slide is a crouch that keeps the
## speed it entered with. The capsule shrinks before the movement step so the
## lower camera never sits outside the collider for a frame.
func _update_stance(crouch_held: bool, delta: float) -> void:
	# The jump frame and a short grace after it belong to the jump, not to a
	# crouch/slide transition. Without this a hold-crouch input can re-slide on
	# the frame after a slide jump and undo the stand-up.
	if _jump_grace > 0.0:
		return
	var speed := _horizontal_speed()
	if _sliding:
		_slide_time += delta
		# A slide has a minimum life. Releasing crouch on frame one used to end
		# it instantly, which made a tap look like a stumble.
		if _slide_time >= slide_min_time and (not crouch_held or not is_on_floor()
				or speed < slide_stop_speed):
			_sliding = false
	if not _sliding and crouch_held and is_on_floor() and speed >= slide_min_speed:
		_sliding = true
		_slide_time = 0.0
		_slide_entry_speed = minf(speed, max_horizontal_speed) * slide_speed_scale
		velocity.x *= slide_speed_scale
		velocity.z *= slide_speed_scale
		_start_slide_boost()
	if _sliding:
		_crouched = true
		_set_stance(Stance.SLIDE)
		return
	if crouch_held:
		_crouched = true
		# A low ceiling can make the 1.2 m crouch too tall; the 1.0 m slide
		# capsule is the safe duck in that case.
		if _stance == Stance.STAND and not _can_fit(crouch_height) \
				and _can_fit(slide_height):
			_set_stance(Stance.SLIDE)
		else:
			_set_stance(Stance.CROUCH)
		return
	_crouched = false
	if _stance == Stance.STAND:
		return
	if _can_fit(stand_height):
		_set_stance(Stance.STAND)
	else:
		# Stay low until the obstruction clears; popping the capsule up here
		# would push the player through the very ceiling they are under.
		_crouched = true
		if not _can_fit(crouch_height):
			_set_stance(Stance.SLIDE)


func _set_stance(stance: int) -> void:
	_apply_stance(stance)


## The only owner of stance shape/camera selection. `force` re-applies the same
## stance when a reset must guarantee the collision shape matches the state.
func _apply_stance(stance: int, force := false) -> bool:
	if not force and stance == _stance:
		return true
	var target_height := _height_for(stance)
	# Shrinking is always safe. Growing has to clear the standing capsule.
	if target_height > _current_height() + 0.001 and not _can_fit(target_height):
		return false
	_stance = stance
	var target_shape := _shape_for(stance)
	if _collision != null and target_shape != null:
		_collision.shape = target_shape
		_collision.position.y = target_height * 0.5
	_target_eye = _eye_for(stance)
	# Lowering the eye is a shrink: snap it so the camera cannot sit above a
	# crouch/slide capsule for a few frames. Standing still eases back up.
	if _target_eye < _camera_eye:
		_camera_eye = _target_eye
		if camera != null:
			camera.position.y = _camera_eye
	return true


## The crouch/slide resources are authored beside the stand capsule. Reusing
## the stand radius keeps every stance the same width; a missing resource still
## falls back cleanly for a player instantiated without the scene.
func _stance_shape(authored: CapsuleShape3D, fallback_height: float) -> CapsuleShape3D:
	var shape: CapsuleShape3D
	if authored != null:
		shape = authored.duplicate() as CapsuleShape3D
	else:
		shape = _stand_shape.duplicate() as CapsuleShape3D
		shape.height = fallback_height
	shape.radius = _stand_shape.radius
	return shape


func _height_for(stance: int) -> float:
	match stance:
		Stance.CROUCH:
			return crouch_height
		Stance.SLIDE:
			return slide_height
	return stand_height


func _shape_for(stance: int) -> CapsuleShape3D:
	match stance:
		Stance.CROUCH:
			return _crouch_shape
		Stance.SLIDE:
			return _slide_shape
	return _stand_shape


func _eye_for(stance: int) -> float:
	match stance:
		Stance.CROUCH:
			return crouch_eye
		Stance.SLIDE:
			return slide_eye
	return stand_eye


func _current_height() -> float:
	var shape := _collision.shape as CapsuleShape3D
	return shape.height if shape != null else stand_height


## Exact headroom test for a capsule of the requested height at the current
## feet position. The player's own collider is excluded, so the query only
## reports world geometry.
func _can_fit(height: float) -> bool:
	if _stand_shape == null or not is_inside_tree():
		return true
	var probe := _stand_shape.duplicate() as CapsuleShape3D
	probe.height = height
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = probe
	params.collision_mask = 1
	params.collide_with_bodies = true
	params.collide_with_areas = false
	params.exclude = [get_rid()]
	params.transform = Transform3D(Basis(),
		global_position + Vector3(0.0, height * 0.5 + 0.005, 0.0))
	return get_world_3d().direct_space_state.intersect_shape(params, 1).is_empty()


func _horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func _apply_ground_friction(delta: float) -> void:
	var speed := _horizontal_speed()
	if speed <= 0.0001:
		return
	# Source-style friction: the drop scales with current speed, with a floor
	# near the stop speed so the last centimetres do not crawl.
	var drop := maxf(speed, 2.0) * friction * delta
	var scale := maxf(0.0, speed - drop) / speed
	velocity.x *= scale
	velocity.z *= scale


func _accelerate(wish_dir: Vector3, wish_speed: float, accel: float, delta: float) -> void:
	if wish_dir.length_squared() < 0.0001:
		return
	var current := velocity.x * wish_dir.x + velocity.z * wish_dir.z
	var add := wish_speed - current
	if add <= 0.0:
		return
	var step := minf(accel * delta, add)
	velocity.x += wish_dir.x * step
	velocity.z += wish_dir.z * step


## Ground-only slide. The low-friction window keeps the entry momentum, then
## the late drag brings the player down to walking speed. Steering can redirect
## the slide but never raise it above the speed it entered with.
func _apply_slide(delta: float) -> void:
	if is_on_floor():
		var normal := get_floor_normal()
		var slope := Vector3.DOWN - normal * Vector3.DOWN.dot(normal)
		if slope.length_squared() > 0.0001:
			velocity += slope * gravity * 0.6 * delta
	var speed := _horizontal_speed()
	if speed > 0.0001:
		var drag := slide_drag_early if _slide_time < slide_early_time else slide_drag_late
		var new_speed := maxf(0.0, speed - drag * delta)
		var scale := new_speed / speed
		velocity.x *= scale
		velocity.z *= scale
	if _wish_dir.length_squared() > 0.001:
		var speed_now := _horizontal_speed()
		if speed_now > 0.1:
			var current := velocity.x * _wish_dir.x + velocity.z * _wish_dir.z
			var add := minf(slide_steer_accel * delta, maxf(0.0, speed_now - current))
			velocity.x += _wish_dir.x * add
			velocity.z += _wish_dir.z * add
	var cap := maxf(_slide_entry_speed, 1.0)
	var horizontal := Vector2(velocity.x, velocity.z)
	if horizontal.length() > cap:
		horizontal = horizontal.normalized() * cap
		velocity.x = horizontal.x
		velocity.z = horizontal.y


func _clamp_horizontal_speed() -> void:
	var horizontal := Vector2(velocity.x, velocity.z)
	if horizontal.length() > max_horizontal_speed:
		horizontal = horizontal.normalized() * max_horizontal_speed
		velocity.x = horizontal.x
		velocity.z = horizontal.y


func _try_jump() -> bool:
	# A jump inside a grounded dash cancels the dash but keeps its horizontal
	# speed. This is the readable form of Deadlock's dash-jump.
	if _dash_timer > 0.0 and _dash_from_floor:
		_dash_timer = 0.0
		# The dash owns horizontal velocity; carry that exact speed into the
		# jump instead of leaving a standing dash-jump with no horizontal push.
		velocity.x = _dash_direction.x * dash_speed
		velocity.z = _dash_direction.z * dash_speed
		_prepare_standing_jump()
		velocity.y = jump_velocity
		_jump_grace = 0.12
		return true
	if is_on_floor():
		_prepare_standing_jump()
		velocity.y = jump_velocity
		_jump_grace = 0.12
		return true
	if _wall_coyote > 0.0 and _wall_normal.length_squared() > 0.01:
		return _wall_jump()
	return false


## Wall jump: preserve the speed along the wall, add an outward impulse and a
## vertical one. Pressing into the wall trades distance for height, exactly the
## Deadlock rule. One wall jump per airtime; the kick has its own separate air
## charge, so a wall jump and a wall kick can chain.
func _wall_jump() -> bool:
	if _wall_jumps >= 1:
		return false
	var input_into := clampf(_wish_dir.dot(-_wall_normal), 0.0, 1.0)
	var tangent := Vector3(velocity.x, 0.0, velocity.z)
	tangent -= _wall_normal * tangent.dot(_wall_normal)
	var outward := lerpf(wall_jump_out_away, wall_jump_out_into, input_into)
	var upward := lerpf(wall_jump_up_away, wall_jump_up_into, input_into)
	velocity.x = tangent.x * 0.85 + _wall_normal.x * outward
	velocity.z = tangent.z * 0.85 + _wall_normal.z * outward
	velocity.y = upward
	# A wall jump takes priority over an air dash; otherwise the dash branch in
	# _physics_process would overwrite the outward impulse on this same frame.
	_dash_timer = 0.0
	_dash_from_floor = false
	_wall_jumps += 1
	_wall_coyote = 0.0
	_wall_touching = false
	_wall_slide_time = 0.0
	_wall_normal = Vector3.ZERO
	_prepare_standing_jump()
	_jump_grace = 0.12
	Sfx.play("dash", -12.0, 0.9)
	return true


func _prepare_standing_jump() -> void:
	_sliding = false
	if _apply_stance(Stance.STAND):
		_crouched = false
		return
	_crouched = true
	if not _apply_stance(Stance.CROUCH):
		_apply_stance(Stance.SLIDE)


## A kick is a movement verb first and a hit second. It always recoils the
## player away from the contact, shoves an enemy if one is in the boot's short
## forward sphere, and becomes a wall kick when the player is airborne on or just
## off a wall. One air kick per airtime; only landing refreshes it.
func kick() -> bool:
	if dead or controls_locked or _kicking or _kick_cooldown > 0.0:
		return false
	var airborne := not is_on_floor()
	if airborne and _air_kicks >= 1:
		return false
	_kick_forward = -camera.global_transform.basis.z
	_kick_forward.y = 0.0
	if _kick_forward.length_squared() < 0.0001:
		_kick_forward = -global_transform.basis.z
		_kick_forward.y = 0.0
	_kick_forward = _kick_forward.normalized()
	_kick_airborne = airborne
	# The boot has to be facing the wall; brushing past it should not turn a
	# normal air kick into a free wall launch.
	_kick_wall = airborne and _wall_coyote > 0.0 \
		and _wall_normal.length_squared() > 0.01 \
		and _kick_forward.dot(-_wall_normal) > 0.2
	_kick_normal = _wall_normal.normalized() if _kick_wall else Vector3.ZERO
	if airborne:
		_air_kicks += 1
	_kick_cooldown = kick_cooldown
	_kicking = true
	# The kick owns the frame. A dash would otherwise overwrite the recoil in
	# the movement branch before the animation reaches its impact frame.
	_dash_timer = 0.0
	_dash_from_floor = false
	_stop_hand_tween()
	_grenade_hand.visible = false
	_knife_hand.visible = false
	_weapon_viewmodel.visible = false
	if _kick_viewmodel != null:
		_kick_viewmodel.play_kick()
		# The boot is part of the first-person viewmodel. In third person the
		# animation still runs (its method track owns the hit), but the boot is
		# hidden; the body rig plays the full-body kick instead.
		if _third_person:
			_kick_viewmodel.hide()
	if _body != null:
		_body.play_kick()
	Sfx.play("dash", -10.0, 0.8)
	return true


## The animation method track calls this at the strike frame. The query is a
## sphere at hip height, so the boot can hit a crouched enemy that a camera ray
## would sail over. One enemy per kick: the nearest to the boot's centre.
func _kick_impact() -> void:
	if not _kicking or dead or controls_locked:
		return
	var center := _kick_query_center()
	var best_enemy: Enemy = null
	var best_distance := INF
	var hit_world := false
	for hit in _kick_shape_hits(center):
		var collider = hit.get("collider")
		if collider is Enemy:
			var enemy := collider as Enemy
			if not enemy.is_alive():
				continue
			# The sphere is wider than the player's body, so it can overlap an
			# enemy on the far side of a thin wall or a closed gate. A chest ray
			# rejects that target without turning the kick into a camera ray.
			if not _kick_path_clear(enemy):
				hit_world = true
				continue
			var distance := enemy.global_position.distance_squared_to(center)
			if distance < best_distance:
				best_distance = distance
				best_enemy = enemy
		elif collider is CollisionObject3D:
			hit_world = true
	if best_enemy != null:
		best_enemy.next_hit_kind = &"blunt"
		best_enemy.take_damage(kick_damage, center, _kick_forward)
		if best_enemy.is_alive():
			# Push away from the player, not merely along the camera. An enemy
			# caught on the edge of the boot should still fly outward.
			var shove_direction := best_enemy.global_position - global_position
			shove_direction.y = 0.0
			if shove_direction.length_squared() < 0.0001:
				shove_direction = _kick_forward
			else:
				shove_direction = shove_direction.normalized()
			best_enemy.apply_shove(shove_direction, kick_enemy_push,
				kick_enemy_push_time)
		Sfx.play("hit_flesh", -3.0, randf_range(0.9, 1.1))
	elif hit_world:
		Sfx.play("hit_stone", -8.0, 1.2)
	_apply_self_kick()
	add_recoil(-2.0, 0.0)
	add_shake(0.28)
	emit_signal("kick_feedback", _recoil_pitch, _shake, best_enemy != null)


func _kick_query_center() -> Vector3:
	return global_position + Vector3.UP + _kick_forward * (kick_range * 0.7)


## Level geometry has its own mask so the enemy capsule does not count as a
## blocker. The small tolerance covers a ray that lands on the candidate's own
## collision skin before its centre.
func _kick_path_clear(enemy: Enemy) -> bool:
	var from := global_position + Vector3.UP
	var to := enemy.global_position + Vector3.UP * 0.9
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	query.collide_with_areas = false
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return true
	return from.distance_to(hit["position"]) >= from.distance_to(to) - 0.08


func _kick_shape_hits(center: Vector3) -> Array:
	var sphere := SphereShape3D.new()
	sphere.radius = kick_radius
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = sphere
	params.transform = Transform3D(Basis(), center)
	params.collision_mask = 1 | 4
	params.collide_with_bodies = true
	params.collide_with_areas = false
	params.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(params, 8)


## The wall kick reuses the old wall-jump impulse curve. Preserve the tangent
## speed, push out along the wall normal and add the vertical impulse. Holding
## into the wall trades distance for height; holding away does the reverse.
func _apply_self_kick() -> void:
	if _kick_wall and _kick_normal.length_squared() > 0.01:
		var input_into := clampf(_wish_dir.dot(-_kick_normal), 0.0, 1.0)
		var tangent := Vector3(velocity.x, 0.0, velocity.z)
		tangent -= _kick_normal * tangent.dot(_kick_normal)
		var outward := lerpf(kick_wall_out_away, kick_wall_out_into, input_into)
		var upward := lerpf(kick_wall_up_away, kick_wall_up_into, input_into)
		velocity.x = tangent.x * 0.85 + _kick_normal.x * outward
		velocity.z = tangent.z * 0.85 + _kick_normal.z * outward
		velocity.y = upward
		_dash_timer = 0.0
		_dash_from_floor = false
		_wall_coyote = 0.0
		_wall_touching = false
		_wall_slide_time = 0.0
		_wall_normal = Vector3.ZERO
		_prepare_standing_jump()
		_jump_grace = 0.12
		return
	# A whiffed kick is a nudge, not an air dash. Only wall contact gives lift.
	var push := kick_air_push if _kick_airborne else kick_ground_push
	_dash_timer = 0.0
	_dash_from_floor = false
	velocity.x -= _kick_forward.x * push
	velocity.z -= _kick_forward.z * push
	_clamp_horizontal_speed()


func _kick_finished() -> void:
	_kicking = false
	if not dead and not controls_locked:
		_refresh_weapon_visibility()


## The kick and sidearms own the screen during their clips, and third person
## hides the first-person gun entirely. One owner of that decision.
func _refresh_weapon_visibility() -> void:
	if _weapon_viewmodel == null:
		return
	if _third_person or _kicking:
		_weapon_viewmodel.visible = false
		return
	if _grenade_hand != null and _grenade_hand.visible:
		return
	if _knife_hand != null and _knife_hand.visible:
		return
	_weapon_viewmodel.visible = true


func _cancel_kick() -> void:
	var was_kicking := _kicking
	_kicking = false
	if _kick_viewmodel != null:
		_kick_viewmodel.cancel()
	if _body != null:
		_body.cancel_kick()
	if was_kicking:
		_refresh_weapon_visibility()


func _wall_slide_active() -> bool:
	if not _wall_touching or is_on_floor() \
			or _wall_normal.length_squared() < 0.01 or _wall_coyote <= 0.0:
		return false
	if _wall_slide_time >= wall_slide_max_time or velocity.y >= 0.0:
		return false
	return _wish_dir.dot(-_wall_normal) > 0.15


func _update_wall_contact() -> void:
	if is_on_floor():
		_wall_normal = Vector3.ZERO
		_wall_coyote = 0.0
		_wall_touching = false
		_wall_slide_time = 0.0
		_air_kicks = 0
		_wall_jumps = 0
		return
	var normal := Vector3.ZERO
	if is_on_wall():
		var candidate := get_wall_normal()
		if absf(candidate.y) < 0.5:
			normal = candidate
	if normal.length_squared() < 0.01:
		normal = _probe_wall_normal()
	if normal.length_squared() < 0.01:
		_wall_touching = false
		_wall_slide_time = 0.0
		# Keep the last normal while the coyote window is open; the kick uses it.
		if _wall_coyote <= 0.0:
			_wall_normal = Vector3.ZERO
		return
	_wall_normal = normal.normalized()
	_wall_coyote = wall_coyote_time
	_wall_touching = true


## Four horizontal rays cover the 0.2 m gap beyond the capsule. This is the
## Deadlock wall-detection skin (8 hu) scaled to our metre-sized body.
func _probe_wall_normal() -> Vector3:
	var from := global_position + Vector3(0.0, 0.95, 0.0)
	var reach := 0.35 + wall_reach
	var directions: Array[Vector3] = [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]
	var best := Vector3.ZERO
	var best_distance := reach
	for direction in directions:
		var query := PhysicsRayQueryParameters3D.create(from, from + direction * reach, 1)
		query.collide_with_areas = false
		query.exclude = [get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			continue
		var normal: Vector3 = hit.get("normal", Vector3.ZERO)
		if absf(normal.y) >= 0.5:
			continue
		var distance := from.distance_to(hit.get("position", from))
		if distance < best_distance:
			best_distance = distance
			best = normal
	return best


func _reset_movement_state() -> void:
	_sliding = false
	_crouched = false
	_dash_timer = 0.0
	_dash_from_floor = false
	_jump_grace = 0.0
	_slide_time = 0.0
	_slide_entry_speed = 0.0
	Sfx.slide_stop()
	if _slide_dust != null:
		_slide_dust.update_speed(0.0, false)
	_cancel_kick()
	_wish_dir = Vector3.ZERO
	_wall_normal = Vector3.ZERO
	_wall_coyote = 0.0
	_wall_touching = false
	_wall_slide_time = 0.0
	# Do not clear _air_kicks or _wall_jumps here. Floor contact in
	# _update_wall_contact is the only owner: pause/menu/controls-lock resets
	# must not refresh either air budget.
	# A reset can happen under a bench awning or a low doorway, so only return
	# to the stand capsule when it actually fits; otherwise stay low. The
	# stance helper owns the shape choice, so this path cannot drift from
	# _set_stance or _prepare_standing_jump.
	var target := Stance.STAND
	if not _can_fit(stand_height):
		target = Stance.CROUCH if _can_fit(crouch_height) else Stance.SLIDE
	_crouched = target != Stance.STAND
	_apply_stance(target, true)
	_camera_eye = _eye_for(target)
	_target_eye = _camera_eye
	if camera != null:
		camera.position.y = _camera_eye


func _update_camera(delta: float) -> void:
	_camera_eye = move_toward(_camera_eye, _target_eye, eye_lerp_speed * delta)
	_recoil_pitch = move_toward(_recoil_pitch, 0.0, delta * 60.0)
	_recoil_yaw = move_toward(_recoil_yaw, 0.0, delta * 60.0)
	_shake = move_toward(_shake, 0.0, delta * 4.0)
	_hurt_flash = move_toward(_hurt_flash, 0.0, delta * 2.0)
	# Landing dip: depth comes from the fall, and it springs out in about a third
	# of a second. Titanfall's Vinson called the equivalent "the cheapest thing
	# we've ever done" that made landing feel real.
	_land_dip = move_toward(_land_dip, 0.0, delta * 2.8)
	var shake_setting := float(GameState.settings.get("shake", 1.0))
	var shake_amount := _shake * shake_setting
	var jitter := Vector2(
		randf_range(-shake_amount, shake_amount),
		randf_range(-shake_amount, shake_amount)) * 0.01
	# FOV and lean are the slide's punctuation and both obey the Shake slider, so
	# a player who zeroed it gets a perfectly steady slide.
	var want_fov := _active_fov + (slide_fov_kick if _sliding else 0.0) * shake_setting
	camera.fov = move_toward(camera.fov, want_fov, 45.0 * delta)
	var lean := 0.0
	if _sliding:
		var lateral := _wish_dir.dot(transform.basis.x)
		lean = -clampf(lateral, -1.0, 1.0) * deg_to_rad(slide_roll_max) * shake_setting
	_roll = lerpf(_roll, lean, 1.0 - exp(-10.0 * delta))
	camera.rotation = Vector3(
		_pitch + deg_to_rad(_recoil_pitch) + jitter.y,
		deg_to_rad(_recoil_yaw) + jitter.x,
		_roll)
	_update_view_offset(delta)


## First person keeps the eye at the head. Third person pulls the same camera
## back along its own view axis, so there is no second aim origin: shots still
## leave through the crosshair. The pull-back is clamped by level geometry.
func _update_view_offset(delta: float) -> void:
	var target_blend := 1.0 if _third_person else 0.0
	_tp_blend = move_toward(_tp_blend, target_blend, third_person_blend_speed * delta)
	var distance := _third_person_clear_distance() if _third_person else 0.0
	_tp_distance = lerpf(_tp_distance, distance, 1.0 - exp(-10.0 * delta))
	camera.position = Vector3(third_person_shoulder * _tp_blend,
		_camera_eye - _land_dip * 0.14 + third_person_height * _tp_blend,
		_tp_distance * _tp_blend)


func _third_person_clear_distance() -> float:
	var head := global_position + Vector3.UP * (_camera_eye + third_person_height)
	var back := camera.global_transform.basis.z.normalized()
	var query := PhysicsRayQueryParameters3D.create(head, head + back * third_person_distance, 1)
	query.exclude = [get_rid()]
	query.collide_with_areas = false
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return third_person_distance
	return clampf(head.distance_to(hit["position"]) - 0.25, 0.4, third_person_distance)


func _set_third_person(on: bool) -> void:
	_third_person = on
	if camera != null:
		if on:
			camera.cull_mask |= 1 << PlayerBody.BODY_LAYER
		else:
			camera.cull_mask &= ~(1 << PlayerBody.BODY_LAYER)
	if _kick_viewmodel != null and on:
		_kick_viewmodel.hide()
	_refresh_weapon_visibility()


## The body is presentation only; it reads a snapshot rather than the player's
## private state, so the animation layer can never affect movement.
func _update_body(delta: float) -> void:
	if _body == null:
		return
	var local := Vector2(
		_wish_dir.dot(global_transform.basis.x),
		_wish_dir.dot(global_transform.basis.z))
	var speed := _horizontal_speed()
	var injured := max_health > 0.0 and health / max_health < 0.35
	_body.update_state(delta, speed > 0.4, local, speed, _crouched, _sliding,
		not is_on_floor(), injured)


## One push per slide, on cooldown. The cap is the entry speed plus the push, so
## a fast dash-slide still cannot exceed the player's own speed ceiling.
func _start_slide_boost() -> void:
	if _slide_boost_timer > 0.0:
		return
	_slide_boost_timer = slide_boost_cooldown
	var speed := _horizontal_speed()
	if speed <= 0.01:
		return
	var boosted := minf(speed + slide_boost, max_horizontal_speed)
	var scale := boosted / speed
	velocity.x *= scale
	velocity.z *= scale
	_slide_entry_speed = boosted


func _note_landing(was_on_floor: bool) -> void:
	if was_on_floor or not is_on_floor() or _fall_speed >= -4.0:
		return
	_land_dip = clampf(-_fall_speed / 16.0, 0.0, 1.0)


## Dust and the slide loop are both driven from one place so they can never
## disagree about whether the player is sliding.
func _update_slide_feedback() -> void:
	# One place reconciles the loop with the state, so a jump-out, a ceiling lock
	# or a reset cannot leave a slide sound running after the slide is over.
	if _sliding and not Sfx.slide_active:
		Sfx.slide_start()
	elif not _sliding and Sfx.slide_active:
		Sfx.slide_stop()
	if _slide_dust != null:
		_slide_dust.update_speed(_horizontal_speed(), _sliding)
		if _sliding:
			# A feet-first slide kicks its dust up in front of the boots. Emitted at
			# the feet it sat below the first-person frustum and was never visible;
			# ~1.2 m ahead puts it in the lower frame while still reading as under
			# the player, where a 2 m lead made the plume look detached.
			var forward := -global_transform.basis.z
			forward.y = 0.0
			_slide_dust.aim_at(global_position + Vector3(0.0, 0.25, 0.0)
				+ forward.normalized() * 1.2, velocity)
	if _sliding:
		Sfx.slide_update(_horizontal_speed())


## The weapon consumes the same mouse motion the camera did, then the buffer is
## cleared so a frame that never reaches the weapon cannot replay old input.
func consume_look_delta() -> Vector2:
	var look := _look_delta
	_look_delta = Vector2.ZERO
	return look


func _update_interaction() -> void:
	if controls_locked or dead:
		_set_prompt("")
		return
	var best: Node = null
	var best_distance := interact_range
	for node in get_tree().get_nodes_in_group(&"interactable"):
		if not is_instance_valid(node) or not (node is Node3D):
			continue
		var distance := global_position.distance_to((node as Node3D).global_position)
		if distance < best_distance:
			best_distance = distance
			best = node
	if best == null:
		_set_prompt("")
		return
	var text := "E  " + String(best.get("prompt_text"))
	_set_prompt(text)
	if Input.is_action_just_pressed("interact"):
		if best.has_method("interact"):
			best.interact(self)


func _set_prompt(text: String) -> void:
	if text == _current_prompt:
		return
	_current_prompt = text
	emit_signal("prompt_changed", text)


func add_recoil(pitch_degrees: float, yaw_degrees: float) -> void:
	_recoil_pitch = clampf(_recoil_pitch + pitch_degrees, -12.0, 20.0)
	_recoil_yaw = clampf(_recoil_yaw + yaw_degrees, -10.0, 10.0)


func add_shake(amount: float) -> void:
	_shake = minf(1.5, _shake + amount)


func take_damage(amount: float, _from: Vector3, _direction: Vector3) -> void:
	if dead:
		return
	health -= amount
	_hurt_flash = 1.0
	add_shake(0.45)
	Sfx.play("hurt", -3.0, randf_range(0.92, 1.05))
	emit_signal("health_changed", health, max_health)
	if health <= 0.0:
		health = 0.0
		_die()


## Restores a continued run: max health first, then the current value clamped
## into it, so a save from a bigger pool cannot overflow the new one.
func restore_state(value: float, maximum: float) -> void:
	max_health = maxf(1.0, maximum)
	health = clampf(value, 1.0, max_health)
	emit_signal("health_changed", health, max_health)


func heal(amount: float) -> void:
	health = minf(max_health, health + amount)
	Sfx.play("heal", -6.0)
	emit_signal("health_changed", health, max_health)


func gain_ammo(amount: int, ammo_id: StringName = &"") -> void:
	if weapon != null:
		weapon.add_ammo(amount, ammo_id)


func _die() -> void:
	dead = true
	controls_locked = true
	velocity = Vector3.ZERO
	_reset_movement_state()
	emit_signal("died")
	Sfx.play("lose", -4.0)


func hurt_flash_amount() -> float:
	return _hurt_flash


func dash_ready() -> float:
	return clampf(1.0 - _dash_cooldown / dash_cooldown, 0.0, 1.0)


## C-15: handling is a real turn-speed stat. It is deliberately clamped so a
## bad build feels heavy without feeling like input lag.
func look_handling() -> float:
	if weapon == null:
		return 1.0
	var handling := clampf(float(weapon.stats.get("handling", 1.0)), 0.4, 1.6)
	return clampf(1.0 + (handling - 1.0) * handling_turn_scale, 0.7, 1.3)


func set_controls_locked(locked: bool) -> void:
	controls_locked = locked
	if locked:
		# One reset path for benches, shops and death; it also keeps a low
		# capsule low when the interaction starts under geometry.
		_reset_movement_state()
		velocity.x = 0.0
		velocity.z = 0.0
	if weapon != null:
		weapon.active = not locked
	if locked or not GameState.mouse_capture:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	else:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func teleport_to(position: Vector3, look_at_point: Vector3) -> void:
	global_position = position
	velocity = Vector3.ZERO
	_reset_movement_state()
	var flat := look_at_point - position
	flat.y = 0.0
	if flat.length() > 0.01:
		rotation.y = atan2(-flat.x, -flat.z)
	_pitch = 0.0
