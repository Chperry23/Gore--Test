class_name VisceralHeldWeapon
extends RefCounted

## A long gun a guard carries in its right hand at low ready, pointing past the
## left hand. It rides a BoneAttachment3D on the right hand while the guard
## stands, and drops as its own rigid body when the right arm is lost or the
## guard goes down.

const GRIP_ALONG := 0.08 ## metres from the model origin back to the grip
const MASS := 3.4

var _skeleton: Skeleton3D
var _scene: PackedScene
var _attach: BoneAttachment3D
var _model: Node3D
var _dropped: RigidBody3D


func setup(skeleton: Skeleton3D, scene: PackedScene, forward_world: Vector3) -> void:
	_skeleton = skeleton
	_scene = scene
	_mount(forward_world)


func is_held() -> bool:
	return _model != null and is_instance_valid(_model) and _dropped == null


## Lets go of the gun: it keeps its place and falls with `velocity`.
func drop(debris_parent: Node3D, velocity: Vector3) -> void:
	if not is_held() or debris_parent == null:
		return
	var xf := _model.global_transform
	var body := RigidBody3D.new()
	body.name = "DroppedRifle"
	body.mass = MASS
	body.collision_layer = VisceralGib.GIB_LAYER
	body.collision_mask = VisceralGib.WORLD_LAYER
	var aabb := _model_aabb()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = aabb.size.max(Vector3(0.03, 0.03, 0.03))
	shape.shape = box
	shape.position = aabb.get_center()
	body.add_child(shape)
	debris_parent.add_child(body)
	body.global_transform = xf
	_model.get_parent().remove_child(_model)
	body.add_child(_model)
	_model.transform = Transform3D.IDENTITY
	body.reset_physics_interpolation()
	body.linear_velocity = velocity
	body.angular_velocity = Vector3(randf_range(-3, 3), randf_range(-2, 2), randf_range(-3, 3))
	_dropped = body


## Back in the hand (after a reset).
func restore(forward_world: Vector3) -> void:
	if _dropped != null and is_instance_valid(_dropped):
		_dropped.queue_free()
	_dropped = null
	if _attach != null and is_instance_valid(_attach):
		_attach.queue_free()
	_attach = null
	_model = null
	_mount(forward_world)


func _mount(forward_world: Vector3) -> void:
	if _skeleton == null or _scene == null:
		return
	var rh := VisceralMeshPartitioner.find_bone_clean(_skeleton, "RightHand")
	var lh := VisceralMeshPartitioner.find_bone_clean(_skeleton, "LeftHand")
	if rh < 0:
		return
	var skel := _skeleton.global_transform
	var right_xf := skel * _skeleton.get_bone_global_pose(rh)
	var grip := right_xf.origin
	var aim := forward_world
	if lh >= 0:
		var across := (skel * _skeleton.get_bone_global_pose(lh)).origin - grip
		across.y = 0.0
		aim = (across.normalized() * 0.55 + forward_world.normalized() * 0.45)
	aim.y = -0.12
	aim = aim.normalized()
	_attach = BoneAttachment3D.new()
	_attach.name = "HeldRifle"
	_attach.bone_name = _skeleton.get_bone_name(rh)
	_skeleton.add_child(_attach)
	_attach.transform = _skeleton.get_bone_global_pose(rh)
	_model = _scene.instantiate() as Node3D
	_model.name = "Rifle"
	_attach.add_child(_model)
	# The model's barrel runs along -Z; the grip sits a little behind its origin.
	var world := Transform3D(Basis.looking_at(aim, Vector3.UP), grip + aim * GRIP_ALONG)
	_model.transform = right_xf.affine_inverse() * world
	for m in _model.find_children("*", "GeometryInstance3D", true, false):
		(m as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _model_aabb() -> AABB:
	var out := AABB()
	var first := true
	var inv := _model.global_transform.affine_inverse()
	for m in _model.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		var a := (inv * mi.global_transform) * mi.get_aabb()
		out = a if first else out.merge(a)
		first = false
	return out
