extends SceneTree
## Prints what the converted guard GLB actually contains: animations, skeleton,
## mesh bounds and whether each surface carries an albedo texture.
## Run: godot --headless --path . --script res://tools/rig/guard_probe.gd

const GLB := "res://assets/characters/guard/security_guard.glb"


func _init() -> void:
	var scene := load(GLB) as PackedScene
	if scene == null:
		print("GUARD PROBE: cannot load ", GLB)
		quit(1)
		return
	var body := scene.instantiate()
	root.add_child(body)
	var found_mesh := false
	for node in body.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		found_mesh = true
		print("mesh ", mesh_instance.name, " aabb ", mesh_instance.get_aabb())
		for index in mesh_instance.mesh.get_surface_count():
			var material := mesh_instance.mesh.surface_get_material(index)
			var albedo := "none"
			if material is BaseMaterial3D:
				var texture := (material as BaseMaterial3D).albedo_texture
				albedo = texture.resource_path if texture != null else "NO TEXTURE"
			print("  surface ", index, " material ", material, " albedo ", albedo)
	var anim: AnimationPlayer = null
	for node in body.find_children("*", "AnimationPlayer", true, false):
		anim = node as AnimationPlayer
		break
	if anim != null:
		for name in anim.get_animation_list():
			var clip := anim.get_animation(name)
			print("anim ", name, " length ", "%.2f" % clip.length, " tracks ", clip.get_track_count())
	else:
		print("GUARD PROBE: no AnimationPlayer")
	var skeleton: Skeleton3D = null
	for node in body.find_children("*", "Skeleton3D", true, false):
		skeleton = node as Skeleton3D
		break
	if skeleton != null:
		print("skeleton bones ", skeleton.get_bone_count())
	if not found_mesh:
		print("GUARD PROBE: no meshes")
	_print_tree(body)
	print("GUARD PROBE DONE")
	quit(0)

func _print_tree(node: Node, depth := 0) -> void:
	print("  ".repeat(depth), node.name, " (", node.get_class(), ")")
	for child in node.get_children():
		_print_tree(child, depth + 1)
