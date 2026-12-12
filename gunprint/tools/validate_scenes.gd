extends SceneTree
## Proves the editor-facing half of the project: every scene under `scenes/`
## (and the main scene) loads, instantiates, and actually contains nodes, so
## opening it in the Godot editor shows a tree worth editing.
##
##   godot --headless --path . -s res://tools/validate_scenes.gd

var checks := 0
var failures := 0

## Scenes that are deliberately just a root: their contents are generated per
## floor at runtime. They still load and instantiate; they are listed here so a
## reviewer can see the exception rather than infer it from a failure.
const RUNTIME_ROOTS := {
	"res://scenes/dungeon/dungeon.tscn": "rooms are generated per floor",
	"res://scenes/dungeon/room.tscn": "geometry is built from the kit at runtime",
	"res://scenes/vfx/damage_number.tscn": "single Label3D spawned per hit",
	"res://scenes/props/kaykit_banner.tscn": "folded cloth is built by BannerFlag at runtime",
}


func _initialize() -> void:
	print("=== SCENE VALIDATION ===")
	var paths: Array[String] = []
	_collect("res://scenes", paths)
	paths.append("res://game/main.tscn")
	for path in paths:
		_check(path)
	print("=== %d checks, %d failures ===" % [checks, failures])
	if failures > 0:
		printerr("SCENE VALIDATION FAILED")
	quit(0 if failures == 0 else 1)


func _collect(root: String, out: Array[String]) -> void:
	var dir := DirAccess.open(root)
	if dir == null:
		return
	for name in dir.get_files():
		if name.ends_with(".tscn"):
			out.append(root + "/" + name)
	for sub in dir.get_directories():
		_collect(root + "/" + sub, out)


func _check(path: String) -> void:
	checks += 1
	var packed := load(path) as PackedScene
	if packed == null:
		failures += 1
		printerr("  FAIL  %s does not load as a PackedScene" % path)
		return
	var node := packed.instantiate()
	if node == null:
		failures += 1
		printerr("  FAIL  %s does not instantiate" % path)
		return
	var count := _count(node)
	var script_ok := node.get_script() != null
	# Part wrappers are deliberate art contracts: a root Node3D with a fitted
	# pack mesh (or a custom grid-native mesh) and no script. They are data for
	# GunAssembler, not runtime scenes, so they still need geometry but not code.
	var is_part_wrapper := path.begins_with("res://scenes/parts/")
	var has_mesh := is_part_wrapper and _has_mesh(node)
	# Every authored screen must wear the shared theme, or a new screen silently
	# falls back to Godot's default look and breaks the visual language.
	var themed := true
	if path.begins_with("res://scenes/ui/") and node is Control:
		themed = (node as Control).theme != null
	node.free()
	if not themed:
		failures += 1
		printerr("  FAIL  %s has no UI theme assigned" % path)
		return
	if not script_ok and not is_part_wrapper:
		failures += 1
		printerr("  FAIL  %s has no script attached" % path)
		return
	if is_part_wrapper and not has_mesh:
		failures += 1
		printerr("  FAIL  %s has no mesh geometry" % path)
		return
	if count < 2:
		if RUNTIME_ROOTS.has(path):
			print("  PASS  %s (root only: %s)" % [path, RUNTIME_ROOTS[path]])
			return
		failures += 1
		printerr("  FAIL  %s has no child nodes (%d)" % [path, count])
		return
	print("  PASS  %s (%d nodes)" % [path, count])


func _has_mesh(node: Node) -> bool:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return true
	for child in node.get_children():
		if _has_mesh(child):
			return true
	return false


func _count(node: Node) -> int:
	var total := 1
	for child in node.get_children():
		total += _count(child)
	return total
