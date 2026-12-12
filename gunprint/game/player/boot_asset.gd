class_name BootAsset
extends Node3D

## The boot is a single CC0 leather work boot. The source model is authored in
## arbitrary units, so the wrapper normalises it to a first-person foot size and
## lets the authored Pivot animation own the motion. No shader cutting or
## material override is needed now that the asset is one complete boot.

@export var model: PackedScene
@export var model_scale := 0.18


func _ready() -> void:
	if model == null:
		return
	var instance := model.instantiate()
	instance.scale = Vector3.ONE * model_scale
	add_child(instance)
	for node in instance.find_children("*", "MeshInstance3D", true, false):
		var mesh_node := node as MeshInstance3D
		mesh_node.cast_shadow = 0
