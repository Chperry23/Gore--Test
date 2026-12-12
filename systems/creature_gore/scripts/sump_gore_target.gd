class_name SumpGoreTarget
extends Node3D
## Sump07 in the gore lab, on the creature gore model: his suit tears, the
## muscle under it tears narrower, and bone shows through; limbs come off at
## the joint and a big enough hit bursts him. The lab's rifles, shotguns,
## machete, sledge and grenades all hit him through receive_visceral_hit /
## apply_blast, like the guards.

const MODEL := preload("res://systems/creature_gore/assets/Sump07.glb")
const HITBOX_LAYER := 16
## Per bone: capsule radius in metres. Bones not listed get no hitbox.
const HITBOXES := {
	"Pelvis": 0.17, "Abdomen": 0.17, "Chest": 0.21, "Neck": 0.07, "Head": 0.13,
	"UpperArm_L": 0.075, "Forearm_L": 0.065, "Hand_L": 0.05,
	"UpperArm_R": 0.075, "Forearm_R": 0.065, "Hand_R": 0.05,
	"Thigh_L": 0.09, "Shin_L": 0.07, "Foot_L": 0.06,
	"Thigh_R": 0.09, "Shin_R": 0.07, "Foot_R": 0.06,
}
const KIND := {&"pierce": &"bullet", &"shred": &"pellet", &"tunnel": &"blast", &"blade": &"slash", &"blunt": &"blunt"}

@export var max_health := 260.0
## Stays standing however hurt he gets, so wounds can be stacked for a look.
@export var no_collapse := false

var health := 260.0
var gore_body: CreatureBody
var _model: Node3D
var _skeleton: Skeleton3D
var _anim: AnimationPlayer
var _hitboxes := {} # bone -> StaticBody3D
var _alive := true


func _ready() -> void:
	add_to_group(&"visceral_target")
	_build()


func _build() -> void:
	health = max_health
	_alive = true
	var fx := CreatureBlood.get_instance()
	_model = MODEL.instantiate() as Node3D
	_model.name = "Sump07"
	add_child(_model)
	_skeleton = _model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	_anim = _model.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	if _anim.has_animation("Idle"):
		_anim.get_animation("Idle").loop_mode = Animation.LOOP_LINEAR
		_anim.play("Idle")
	gore_body = CreatureBody.new()
	gore_body.name = "GoreBody"
	add_child(gore_body)
	gore_body.setup(self, _model, CreatureGoreProfile.for_id("sump"), Color.WHITE, max_health)
	_skeleton.force_update_all_bone_transforms()
	_build_hitboxes()


func _build_hitboxes() -> void:
	_hitboxes.clear()
	for bone_name: String in HITBOXES:
		var b := _skeleton.find_bone(bone_name)
		if b < 0:
			continue
		var head := (_skeleton.global_transform * _skeleton.get_bone_global_pose(b)).origin
		var tail := head
		var kids := _skeleton.get_bone_children(b)
		if not kids.is_empty():
			tail = (_skeleton.global_transform * _skeleton.get_bone_global_pose(kids[0])).origin
		else:
			tail = head + (_skeleton.global_transform * _skeleton.get_bone_global_pose(b)).basis.y.normalized() * 0.12
		var attach := BoneAttachment3D.new()
		_skeleton.add_child(attach)
		attach.bone_idx = b
		var body := StaticBody3D.new()
		body.collision_layer = HITBOX_LAYER
		body.collision_mask = 0
		body.set_script(load("res://systems/creature_gore/scripts/sump_hitbox.gd"))
		body.set("target", self)
		attach.add_child(body)
		var r: float = HITBOXES[bone_name]
		var shape := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = r
		cap.height = maxf(r * 2.0 + 0.01, head.distance_to(tail) + r)
		shape.shape = cap
		body.add_child(shape)
		var mid := (head + tail) * 0.5
		var up := (tail - head).normalized() if head.distance_to(tail) > 0.001 else Vector3.UP
		var x := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
		var z := x.cross(up).normalized()
		body.global_transform = Transform3D(Basis(x, up, z), mid)
		_hitboxes[b] = body


## Called by the lab's rounds and blades through each hitbox.
func hit(hit_pos: Vector3, shot_dir: Vector3, damage: float, kind: StringName) -> void:
	if not _alive and not no_collapse:
		gore_body.hit(damage, hit_pos, shot_dir, KIND.get(kind, &"bullet"), false, 0.0)
		return
	var before := health
	health -= damage
	var killing := health <= 0.0 and not no_collapse
	var overkill := maxf(0.0, damage - maxf(0.0, before)) / max_health
	gore_body.hit(damage, hit_pos, shot_dir, KIND.get(kind, &"bullet"), killing, overkill)
	if no_collapse:
		health = maxf(health, 1.0)
	_drop_severed_hitboxes()
	if killing:
		_die()
	elif _anim.has_animation("Stagger") and damage > 20.0:
		_anim.play("Stagger", 0.05)
		_anim.queue("Idle")


func apply_blast(centre: Vector3, damage: float, radius: float) -> void:
	var chest := global_position + Vector3.UP * 1.3
	var d := chest.distance_to(centre)
	if d > radius:
		return
	var falloff := clampf(1.0 - d / radius, 0.25, 1.0)
	hit(chest, (chest - centre).normalized(), damage * falloff, &"tunnel")


func _drop_severed_hitboxes() -> void:
	for b in _hitboxes.keys():
		var body: StaticBody3D = _hitboxes[b]
		if body.collision_layer == 0:
			continue
		for s in gore_body._severed.keys():
			if gore_body._is_in_subtree(b, s):
				body.collision_layer = 0
				break


func _die() -> void:
	_alive = false
	if gore_body.was_burst():
		for body in _hitboxes.values():
			(body as StaticBody3D).collision_layer = 0
		return
	if _anim.has_animation("Collapse"):
		_anim.play("Collapse", 0.08)
		await get_tree().create_timer(_anim.get_animation("Collapse").length).timeout
		_anim.pause()


## The lab's R key.
func reset_character() -> void:
	CreatureBlood.retire_room()
	if gore_body != null:
		gore_body.queue_free()
	if _model != null:
		_model.queue_free()
	await get_tree().process_frame
	_build()
