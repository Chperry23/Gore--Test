@tool
class_name DungeonProp
extends Node3D
## Authored dungeon dressing root. The KayKit pack's albedo atlas is intentionally
## dark; this optional lift keeps it readable in the dungeon's low light without
## changing the imported source asset. Raise/lower it on each prefab in the
## Inspector, or set it to 1.0 to use the untouched import.

@export var brightness := 1.0


func _ready() -> void:
	if is_equal_approx(brightness, 1.0):
		return
	for node in find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.mesh == null:
			continue
		for surface in mesh.mesh.get_surface_count():
			var source := mesh.get_active_material(surface)
			if source is StandardMaterial3D:
				var material := (source as StandardMaterial3D).duplicate() as StandardMaterial3D
				material.albedo_color = Color(
					material.albedo_color.r * brightness,
					material.albedo_color.g * brightness,
					material.albedo_color.b * brightness,
					material.albedo_color.a)
				mesh.set_surface_override_material(surface, material)
