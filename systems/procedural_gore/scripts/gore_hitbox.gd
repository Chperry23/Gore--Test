class_name GoreHitbox
extends StaticBody3D

## Invisible standing collider used before the ragdoll wakes up. Each shape has
## one region so weapons can identify a body part from a raycast.

var gore_owner: GoreDummy
var _shape_regions: Array[StringName] = []
var _shape_bones: Array[StringName] = []


func add_region_shape(shape: Shape3D, local_transform: Transform3D, region: StringName, bone: StringName) -> void:
	var collision_shape := CollisionShape3D.new()
	collision_shape.shape = shape
	collision_shape.transform = local_transform
	add_child(collision_shape)
	_shape_regions.append(region)
	_shape_bones.append(bone)


func get_region_for_shape(shape_index: int) -> StringName:
	if shape_index < 0 or shape_index >= _shape_regions.size():
		return &"torso"
	return _shape_regions[shape_index]


func get_bone_for_shape(shape_index: int) -> StringName:
	if shape_index < 0 or shape_index >= _shape_bones.size():
		return &""
	return _shape_bones[shape_index]
