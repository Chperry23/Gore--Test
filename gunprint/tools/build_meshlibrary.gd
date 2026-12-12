extends SceneTree
## Builds assets/dungeon/dungeon_library.tres from the imported kit models.
##
##   godot --headless --path . -s res://tools/build_meshlibrary.gd
##
## A MeshLibrary is what GridMap needs, so this is the hand-off between "a
## folder of meshes" and "a room the generator can stamp". Item names are the
## model file names, and each item's measured AABB is printed so the 2 m kit
## grid can be checked against reality.

const KIT := "res://assets/dungeon/kit"
const OUT := "res://assets/dungeon/dungeon_library.tres"


func _initialize() -> void:
	var dir := DirAccess.open(KIT)
	if dir == null:
		printerr("kit folder missing: " + KIT)
		quit(1)
		return
	var names: Array[String] = []
	for file in dir.get_files():
		if file.ends_with(".obj"):
			names.append(file)
	names.sort()

	var library := MeshLibrary.new()
	var index := 0
	var skipped: Array[String] = []
	for file in names:
		var resource := ResourceLoader.load(KIT + "/" + file)
		var mesh := _extract_mesh(resource)
		if mesh == null:
			skipped.append(file)
			continue
		library.create_item(index)
		library.set_item_name(index, file.get_basename())
		library.set_item_mesh(index, mesh)
		var box := mesh.get_aabb()
		print("  [%02d] %-24s aabb %s" % [index, file.get_basename(), str(box.size.snapped(Vector3.ONE * 0.001))])
		index += 1

	var result := ResourceSaver.save(library, OUT)
	print("\n%d items saved to %s (%s)" % [index, OUT, error_string(result)])
	if not skipped.is_empty():
		print("skipped: %s" % str(skipped))
	quit(0 if result == OK and index > 0 else 1)


func _extract_mesh(resource: Resource) -> Mesh:
	if resource == null:
		return null
	if resource is Mesh:
		return resource
	if resource is PackedScene:
		var instance := (resource as PackedScene).instantiate()
		var found: Mesh = null
		for child in instance.find_children("*", "MeshInstance3D", true, false):
			if child.mesh != null:
				found = child.mesh
				break
		instance.free()
		return found
	return null
