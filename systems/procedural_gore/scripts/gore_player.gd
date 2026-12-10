class_name GorePlayer
extends CharacterBody3D

## Lightweight FPS test rig. Uses physical key checks so this folder can be
## copied into another project without merging input-map actions.
##
## The body is the guard model as a visual child: first person with the body
## visible under its own head. It carries no collider and no gore: the capsule
## is still the only thing the player walks with, and a limb that is gibbed or a
## body that is down is a target's business, not the player's.

@export var camera: Camera3D
@export var gun: GoreArsenal
@export var world_effects_parent: Node3D

@export_group("Body")
@export var body: Node3D
@export var body_skeleton: Skeleton3D
@export var body_animation: AnimationPlayer
@export var collision_shape: CollisionShape3D
## The body pieces the player's own head comes from. The guard FBX splits the
## head into its own mesh, and leaving it out of the bake keeps the camera out
## of the skull without a node-name hide after the pieces are merged.
@export var hidden_pieces: PackedStringArray = PackedStringArray(["Head"])

@export_group("Movement")
@export_range(0.5, 15.0, 0.1) var move_speed: float = 5.0
@export_range(0.5, 10.0, 0.1) var jump_velocity: float = 4.8
@export_range(1.0, 60.0, 0.1) var gravity: float = 18.0
@export_range(0.001, 0.02, 0.001) var mouse_sensitivity: float = 0.0024
@export_range(0.0, 1.0, 0.01) var air_control: float = 0.45

@export_group("Crouch")
@export_range(0.5, 2.0, 0.01) var stand_height: float = 1.8
@export_range(0.5, 2.0, 0.01) var crouch_height: float = 1.2
@export_range(0.2, 1.0, 0.01) var crouch_speed_scale: float = 0.55

## The guard's own clips. The rifle set has no walk loop, so its stop clip is
## also the standing hold; the download has no idle, aim or grip clip.
const CLIP_IDLE := &"guard/rifle_walk_to_stop"
const CLIP_START := &"guard/start_walking"
const CLIP_WALK := &"guard/walk_forward"
const CLIP_START_BACK := &"guard/start_walking_backwards"
const CLIP_BACK := &"guard/walking_backwards"
const CLIP_CROUCH_FORWARD := &"guard/crouch_walk_forward"
const CLIP_CROUCH_BACK := &"guard/crouch_walk_back"
const CLIP_CROUCH_LEFT := &"guard/crouch_walk_left"
const CLIP_CROUCH_RIGHT := &"guard/crouch_walk_right"
const CLIP_RIFLE_CROUCH := &"guard/rifle_crouch_walk"

var _pitch: float = 0.0
var _mouse_captured: bool = true
var _capture_on_focus: bool = true
var _crouching: bool = false
var _was_still: bool = true
var _body_clip: StringName = &""
var _body_held := false
var _body_sway_seconds := 0.0
var _body_sway_base: Dictionary = {}
## Camera eye point in player-local space. With physics interpolation the camera
## is top-level: its position follows the interpolated body, its rotation reads
## the live yaw/pitch so mouse-look never trails a physics tick behind.
var _eye_local := Vector3(0.0, 0.64, 0.0)
var _detached_camera := false


func _ready() -> void:
	# Capture is opt-in: a click (or Escape) in the game window captures, and
	# this only releases. A game started behind the user's window can never
	# take or hold their cursor, and leaving the window releases it.
	_set_mouse_captured(false)
	if gun:
		# The arsenal owns the camera/effects wiring and instances the starting
		# weapon; the player only supplies both to it.
		gun.setup(camera, world_effects_parent)
	_attach_body()
	if camera != null and get_tree().physics_interpolation:
		_eye_local = camera.position
		camera.top_level = true
		camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		_detached_camera = true
		_update_detached_camera()


func _process(_delta: float) -> void:
	if _detached_camera:
		_update_detached_camera()


func _update_detached_camera() -> void:
	var body_xf := get_global_transform_interpolated()
	var look := Basis(Vector3.UP, rotation.y) * Basis(Vector3.RIGHT, _pitch)
	camera.global_transform = Transform3D(look, body_xf * _eye_local)


func _sync_aim() -> void:
	if _detached_camera and camera != null:
		_update_detached_camera()
	elif camera != null:
		camera.rotation.x = _pitch
		camera.rotation.z = 0.0


## The body plays the same merged clip library as the targets. Its head is its
## own mesh in the export, so it is left out of the bake: an export that keeps
## the head inside the body piece has nothing to drop, which is a rig
## limitation the report names, not a crash.
func _attach_body() -> void:
	if body_skeleton == null:
		return
	if body != null:
		var pieces: Array[MeshInstance3D] = []
		for found in body.find_children("*", "MeshInstance3D", true, false):
			var piece := found as MeshInstance3D
			if piece.mesh != null and piece.skin != null:
				pieces.append(piece)
		# The bake runs before the rename: the import's named binds must
		# still find the imported bone names.
		var baked := GoreRig.bake(body_skeleton, pieces, hidden_pieces)
		if baked.get("mesh") == null and not pieces.is_empty():
			# A renaming on top of still-attached named binds would break every
			# skinned surface, so an unbakeable body is left untouched.
			push_error("GorePlayer: the body did not bake; leaving its bones and skin untouched")
			return
		var target := baked.get("target") as MeshInstance3D
		if target != null and baked.get("mesh") != null:
			target.mesh = baked["mesh"]
			target.skin = baked["skin"]
			for piece in pieces:
				if piece == target:
					continue
				piece.visible = false
				# Freed now, not at the end of the frame: renaming the skeleton
				# later this frame must not see the merged piece's stale bind.
				piece.free()
		GorePoseSync.normalize_skeleton_bones(body_skeleton)
		if target != null:
			_trim_upper_body_for_first_person(target)
	else:
		GorePoseSync.normalize_skeleton_bones(body_skeleton)
	GoreAnimationSet.attach(body_skeleton, body_animation)
	_play_body(CLIP_IDLE, true)


## Removes upper-torso/collar/shoulder/arm triangles from the first-person
## visual body mesh so vest collars and shoulders never clip into the camera
## corners when looking down, while keeping waist, trousers, and boots visible.
func _trim_upper_body_for_first_person(target: MeshInstance3D) -> void:
	if target == null or target.mesh == null or target.skin == null or body_skeleton == null:
		return
	var cull_bones := {
		"Hips": true,
		"Spine": true,
		"Spine1": true,
		"Spine2": true,
		"Neck": true,
		"Head": true,
		"LeftShoulder": true,
		"RightShoulder": true,
		"LeftArm": true,
		"RightArm": true,
		"LeftForeArm": true,
		"RightForeArm": true,
		"LeftHand": true,
		"RightHand": true,
	}
	var culled_binds := {}
	var skin := target.skin
	for bind_idx in skin.get_bind_count():
		var bone_idx := skin.get_bind_bone(bind_idx)
		var bname := ""
		if bone_idx >= 0 and bone_idx < body_skeleton.get_bone_count():
			bname = String(body_skeleton.get_bone_name(bone_idx))
		else:
			bname = GorePoseSync.normalize_bone_name(String(skin.get_bind_name(bind_idx)))
		if cull_bones.has(bname):
			culled_binds[bind_idx] = true
	if culled_binds.is_empty():
		return
	var src := target.mesh as ArrayMesh
	if src == null:
		return
	var dst := ArrayMesh.new()
	for surface_idx in src.get_surface_count():
		var arrays := src.surface_get_arrays(surface_idx)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = (
			arrays[Mesh.ARRAY_INDEX]
			if arrays[Mesh.ARRAY_INDEX] is PackedInt32Array
			else PackedInt32Array()
		)
		var bones: PackedInt32Array = (
			arrays[Mesh.ARRAY_BONES]
			if arrays[Mesh.ARRAY_BONES] is PackedInt32Array
			else PackedInt32Array()
		)
		var weights: PackedFloat32Array = (
			arrays[Mesh.ARRAY_WEIGHTS]
			if arrays[Mesh.ARRAY_WEIGHTS] is PackedFloat32Array
			else PackedFloat32Array()
		)
		if verts.is_empty() or indices.size() < 3:
			continue
		var vcount := verts.size()
		var stride := maxi(1, bones.size() / vcount) if not bones.is_empty() else 4
		if not weights.is_empty():
			stride = mini(stride, maxi(1, weights.size() / vcount))
		var drop_vert := PackedByteArray()
		drop_vert.resize(vcount)
		for vi in vcount:
			if verts[vi].y > 0.56:
				drop_vert[vi] = 1
				continue
			var upper_w := 0.0
			for s in stride:
				var slot := vi * stride + s
				if slot >= weights.size() or slot >= bones.size():
					break
				if culled_binds.has(bones[slot]):
					upper_w += weights[slot]
			if upper_w >= 0.25:
				drop_vert[vi] = 1
		var kept := PackedInt32Array()
		var cursor := 0
		while cursor + 2 < indices.size():
			var a := indices[cursor]
			var b := indices[cursor + 1]
			var c := indices[cursor + 2]
			cursor += 3
			if drop_vert[a] != 0 or drop_vert[b] != 0 or drop_vert[c] != 0:
				continue
			kept.append(a)
			kept.append(b)
			kept.append(c)
		if kept.size() < 3:
			continue
		arrays[Mesh.ARRAY_INDEX] = kept
		var flags: int = src.surface_get_format(surface_idx)
		dst.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
		dst.surface_set_material(dst.get_surface_count() - 1, src.surface_get_material(surface_idx))
	if dst.get_surface_count() > 0:
		target.mesh = dst


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _mouse_captured:
		var motion := (event as InputEventMouseMotion)
		rotate_y(-motion.relative.x * mouse_sensitivity)
		_pitch = clampf(_pitch - motion.relative.y * mouse_sensitivity, -1.45, 1.45)
		# The viewmodel lives on the camera. Update it in the same event as the
		# look so a shot leaves the barrel you're aiming, not last frame's pose.
		_sync_aim()
	elif event is InputEventMouseButton and event.pressed:
		var mouse_button := event as InputEventMouseButton
		if mouse_button.button_index == MOUSE_BUTTON_LEFT:
			if _mouse_captured:
				_sync_aim()
				if gun:
					gun.try_fire()
			else:
				_capture_on_focus = true
				_set_mouse_captured(true)
	elif event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		if key_event.keycode == KEY_ESCAPE:
			_capture_on_focus = not _mouse_captured
			_set_mouse_captured(not _mouse_captured)
		elif key_event.keycode >= KEY_1 and key_event.keycode <= KEY_4:
			equip_weapon(key_event.keycode - KEY_1)
		elif key_event.keycode == KEY_Q:
			# Quick melee: the machete is the arsenal's fifth slot.
			equip_weapon(4)
		elif key_event.keycode == KEY_5:
			# The sledgehammer is the sixth slot.
			equip_weapon(5)


func _physics_process(delta: float) -> void:
	# The cursor belongs to whatever window the user is using: leaving this
	# one releases it, and nothing captures again until the user clicks here.
	if _mouse_captured and not DisplayServer.window_is_focused():
		_set_mouse_captured(false)
	if not is_on_floor():
		velocity.y -= gravity * delta

	var input_axis := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		input_axis.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S):
		input_axis.y += 1.0
	if Input.is_physical_key_pressed(KEY_A):
		input_axis.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D):
		input_axis.x += 1.0
	input_axis = input_axis.normalized()

	# Crouching shrinks the capsule around its own centre, so the floor has to
	# stay under the feet: the shape drops by half the lost height and the eye
	# point drops with it. The body itself is not moved: the crouch clips
	# already bend the legs, and their feet stay on the model's own floor.
	_set_crouching(Input.is_physical_key_pressed(KEY_CTRL))

	var direction := transform.basis * Vector3(input_axis.x, 0.0, input_axis.y)
	var speed := move_speed * (1.0 if is_on_floor() else air_control)
	if _crouching:
		speed *= crouch_speed_scale
	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(direction * move_speed, speed * 9.0 * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z

	if is_on_floor() and Input.is_physical_key_pressed(KEY_SPACE):
		velocity.y = jump_velocity
	move_and_slide()
	_update_body_clips()
	_update_idle_sway(delta)
	# Automatic weapons fire while the button is held. The gun's own cooldown
	# spaces the rounds, so this frame cadence is not the fire rate.
	if (
		gun != null
		and _mouse_captured
		and gun.is_automatic()
		and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	):
		_sync_aim()
		gun.try_fire()


func _set_crouching(crouching: bool) -> void:
	if crouching == _crouching:
		return
	_crouching = crouching
	var drop := (stand_height - crouch_height) * 0.5 if crouching else 0.0
	if collision_shape != null:
		var capsule := collision_shape.shape as CapsuleShape3D
		if capsule != null:
			capsule.height = stand_height - drop * 2.0
		collision_shape.position.y = -drop
	if camera != null:
		if _detached_camera:
			_eye_local.y = 0.64 - drop
		else:
			camera.position.y = 0.64 - drop


## The body's state machine. A drawn rifle has no walk loop in the download, so
## the stop clip is held on its last frame at rest and the plain walk loop plays
## while moving; the rifle is camera-side and has no IK.
func _update_body_clips() -> void:
	var speed := Vector2(velocity.x, velocity.z).length()
	var rifle := gun != null and gun.active_weapon_index() == 0
	if _crouching:
		if speed < 0.15:
			_play_body(CLIP_RIFLE_CROUCH if rifle else CLIP_CROUCH_FORWARD)
			_was_still = true
			return
		var local := global_transform.basis.inverse() * velocity
		if absf(local.z) >= absf(local.x):
			if local.z < 0.0:
				_play_body(CLIP_RIFLE_CROUCH if rifle else CLIP_CROUCH_FORWARD)
			else:
				_play_body(CLIP_CROUCH_BACK)
		else:
			_play_body(CLIP_CROUCH_LEFT if local.x < 0.0 else CLIP_CROUCH_RIGHT)
		_was_still = false
		return
	if rifle:
		if speed < 0.15:
			_play_body(CLIP_IDLE, true)
			_was_still = true
			return
		# The clip set has no rifle walk loop: the stop clip is a 3.567 s one-shot,
		# so playing it while moving froze the body once it ended. The plain walk
		# loop keeps the body animated; the rifle is camera-side and has no IK, so
		# the arms swing rather than hold it.
		_play_body(CLIP_WALK)
		_was_still = false
		return
	if speed < 0.15:
		_play_body(CLIP_IDLE, true)
		_was_still = true
		return
	if -global_transform.basis.z.dot(velocity) < -0.1:
		_play_body(CLIP_START_BACK if _was_still else CLIP_BACK)
	else:
		_play_body(CLIP_START if _was_still else CLIP_WALK)
	_was_still = false


## The state is (clip, held), not the clip alone: a hold is paused on its last
## frame and the same clip replayed from the start when the hold state changes,
## because play() on the assigned clip resumes a paused one.
func _play_body(clip: StringName, hold_end: bool = false) -> void:
	if body_animation == null or not body_animation.has_animation(clip):
		return
	if _body_clip == clip and _body_held == hold_end:
		return
	if _body_clip == clip:
		# play() on the already-assigned clip resumes it, so a held clip that
		# was paused on its last frame would finish at once when the same clip
		# switches to walking. Restart it instead.
		body_animation.stop()
	body_animation.play(clip)
	_body_clip = clip
	_body_held = hold_end
	_body_sway_base.clear()
	_body_sway_seconds = 0.0
	if hold_end:
		var animation := body_animation.get_animation(clip)
		if animation != null:
			# Hold just inside the last frame: seeking to the exact length clamps
			# to the clip end, where the held frame is not guaranteed to be the
			# last one, and the stance read as a walk's first stride.
			body_animation.seek(maxf(animation.length - 0.002, 0.0))
			body_animation.pause()


## A stood-still rifle stance holds one frame of the stop clip, so the body is
## frozen in the player's own view. A small breathing sway keeps it alive and
## works for any rig with no idle clip: it moves the spine bones by a few
## millimetres and rolls the arms by about a degree, without touching the feet
## or the walk clips the state machine plays.
func _update_idle_sway(delta: float) -> void:
	if body_skeleton == null or not _body_held:
		return
	_body_sway_seconds += delta
	var breathe := sin(_body_sway_seconds * TAU * 0.24)
	var shift := sin(_body_sway_seconds * TAU * 0.12)
	for bone_name in ["Spine", "Spine1", "Spine2"]:
		var idx := body_skeleton.find_bone(bone_name)
		if idx < 0:
			continue
		if not _body_sway_base.has(idx):
			_body_sway_base[idx] = body_skeleton.get_bone_pose_position(idx)
		var base: Vector3 = _body_sway_base[idx]
		body_skeleton.set_bone_pose_position(
			idx, base + Vector3(shift * 0.004, breathe * 0.003, 0.0)
		)
	for side in ["Left", "Right"]:
		var arm := body_skeleton.find_bone(StringName(side + "Arm"))
		if arm < 0:
			continue
		if not _body_sway_base.has(arm):
			_body_sway_base[arm] = body_skeleton.get_bone_pose_rotation(arm)
		var base_rotation: Quaternion = _body_sway_base[arm]
		var direction := 1.0 if side == "Left" else -1.0
		body_skeleton.set_bone_pose_rotation(
			arm,
			base_rotation * Quaternion(Vector3(0.0, 0.0, 1.0), shift * 0.012 * direction)
		)


func _set_mouse_captured(captured: bool) -> void:
	_mouse_captured = captured
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE


## Exposed for a room/HUD that wants to display or force the cursor state.
func set_mouse_captured(captured: bool) -> void:
	_set_mouse_captured(captured)


## The room's rack and its 1-4 keys enter here, so a weapon change is one
## public path whether it came from the wall or the keyboard. The windowed
## session probe uses the same method after its real key events.
func equip_weapon(index: int) -> bool:
	if gun == null:
		return false
	return gun.equip_weapon(index)
