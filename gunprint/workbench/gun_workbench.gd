@tool
class_name GunWorkbench
extends Node3D
## In-editor gun assembly preview and preset saver.
##
## Drop this on a Node3D, assign a [BuildDef] and a catalog of [PartDef]s, and
## the actual printed part meshes appear on the grid as you edit. It runs the
## same [GunAssembler] as the viewmodel and the bench preview, in real metres,
## so the editor silhouette is the gun the player will hold. The generated nodes
## are *not* given an owner, so the preview never gets baked into the saved
## scene; it is rebuilt from data every time.
##
## See docs/03-tech-architecture.md for why assembly is data + preview rather
## than a graph of scene references.

const CELL := BuildDef.CELL_M
const GEN_META := &"gunbench_generated"

@export var build: BuildDef:
	set(value):
		build = value
		_rebuild_soon()

@export var catalog: Array[PartDef] = []:
	set(value):
		catalog = value
		_rebuild_soon()

## The editor has no GameState autoload, so the demo reads the project's part
## folder directly by default. That keeps the standalone preview in step with
## data/parts instead of shipping a second, partial catalog inside the scene.
@export var use_project_catalog := true:
	set(value):
		use_project_catalog = value
		_rebuild_soon()

@export_group("Preview")
@export var show_grid := true:
	set(value):
		show_grid = value
		_rebuild_soon()

@export var grid_color := Color(0.32, 0.62, 0.95, 0.85):
	set(value):
		grid_color = value
		_rebuild_soon()

@export_group("Saving")
@export var preset_path: String = "res://data/builds/preset_starter.tres"

@export_tool_button("Rebuild preview") var action_rebuild = rebuild
@export_tool_button("Validate build") var action_validate = print_report
@export_tool_button("Save preset") var action_save = save_preset

func _ready() -> void:
	rebuild()

func _rebuild_soon() -> void:
	if is_inside_tree():
		rebuild.call_deferred()

## Clears generated nodes and re-instantiates the build from data.
func rebuild() -> void:
	_clear()
	if not is_inside_tree():
		return
	if build == null:
		return
	var active_catalog := _active_catalog()
	if show_grid:
		_add_grid(active_catalog)
	if active_catalog.is_empty():
		push_warning("[GunWorkbench] no parts found; preview is unavailable")
		return
	var holder := GunAssembler.assemble(build, active_catalog, _editor_filaments(),
		{"view_space": false})
	holder.name = "Gun"
	# The assembler centres its build on the grid origin; this node owns the
	# authored grid origin, so every part lands exactly over its cells.
	holder.position = Vector3(build.grid_width * CELL * 0.5,
		build.grid_height * CELL * 0.5, 0.0)
	holder.set_meta(GEN_META, true)
	add_child(holder)
	_frame_preview(holder)


## Frame both the bed and the assembled gun. The standalone demo used to have a
## fixed 14x6 camera, which cut off the 20x8 handguard bed and the longer builds
## the bed exists for. The in-game bench already auto-frames; the editor does too
## now.
func _frame_preview(holder: Node3D) -> void:
	var camera := get_node_or_null("Camera") as Camera3D
	if camera == null or build == null:
		return
	# Frame the gun, not the bed. The editor used to merge the 14x6/20x8 bed into
	# the framing, which shrank the assembled gun to a corner of the preview and
	# made every part read as a nick in a large empty rectangle.
	var box := GunAssembler.visual_bounds(holder)
	if box.size == Vector3.ZERO:
		box = AABB(Vector3.ZERO, Vector3(build.grid_width * CELL,
			build.grid_height * CELL, CELL))
	var centre := box.get_center()
	var aspect := 16.0 / 9.0
	var viewport := get_viewport()
	if viewport != null and viewport.size.y > 0:
		aspect = float(viewport.size.x) / float(viewport.size.y)
	var visible_height := maxf(box.size.y, box.size.x / maxf(aspect, 0.5)) * 1.18
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = maxf(0.12, visible_height)
	camera.position = centre + Vector3(0.0, 0.0, maxf(0.6, box.size.x * 1.2))
	camera.look_at(centre, Vector3.UP)


## The editor cannot read GameState (it is not a tool autoload), so load the
## same filament resources directly for the preview's printed colours.
## All project parts, or the scene-assigned subset when explicitly requested.
func _grid_point_occupied(point: Vector2, occupied: Array[Rect2]) -> bool:
	for rect in occupied:
		if rect.has_point(point):
			return true
	return false


func _active_catalog() -> Array[PartDef]:
	if not use_project_catalog:
		return catalog
	var out: Array[PartDef] = []
	var dir := DirAccess.open("res://data/parts")
	if dir == null:
		return out
	var files := dir.get_files()
	files.sort()
	for file in files:
		if not file.ends_with(".tres"):
			continue
		var resource := load("res://data/parts/" + file)
		if resource is PartDef:
			out.append(resource as PartDef)
	return out


func _editor_filaments() -> Array[FilamentDef]:
	var out: Array[FilamentDef] = []
	var dir := DirAccess.open("res://data/filaments")
	if dir == null:
		return out
	var files := dir.get_files()
	files.sort()
	for file in files:
		if not file.ends_with(".tres"):
			continue
		var resource := load("res://data/filaments/" + file)
		if resource is FilamentDef:
			out.append(resource as FilamentDef)
	return out


func errors() -> PackedStringArray:
	return BuildValidator.validate(build, _active_catalog())

## Prints the report the designer reads. Errors go through push_error so they
## surface in the editor's debugger as well as the console.
func print_report() -> bool:
	var found := errors()
	print("[GunWorkbench] %s" % BuildValidator.describe(build, _active_catalog()))
	if found.is_empty():
		print("[GunWorkbench] VALID: %d parts" % (build.placements.size() if build != null else 0))
		return true
	for message in found:
		push_error("[GunWorkbench] " + message)
		print("[GunWorkbench] ERROR: " + message)
	return false

func save_preset() -> bool:
	if build == null:
		push_error("[GunWorkbench] cannot save: no build assigned")
		return false
	if not errors().is_empty():
		push_error("[GunWorkbench] refusing to save an invalid build")
		return false
	var absolute := ProjectSettings.globalize_path(preset_path.get_base_dir())
	DirAccess.make_dir_recursive_absolute(absolute)
	var result := ResourceSaver.save(build, preset_path)
	print("[GunWorkbench] saved %s (%s, %d placements)" % [
		preset_path, error_string(result), build.placements.size()])
	return result == OK

func _clear() -> void:
	for child in get_children():
		if child.has_meta(GEN_META):
			remove_child(child)
			child.queue_free()

func _add_grid(catalog: Array[PartDef]) -> void:
	var vertices := PackedVector3Array()
	var w := build.grid_width
	var h := build.grid_height
	# Sit behind the parts and omit the segments under occupied cells. Depth
	# alone was not enough for this line pass in the editor viewport: the blue
	# bed lines still drew through the receiver. Clipping the bed keeps the gun
	# silhouette readable while preserving the grid around it.
	var z := -CELL * 0.75
	var occupied: Array[Rect2] = []
	var map := BuildValidator.catalog_map(catalog)
	for index in build.placements.size():
		var part: PartDef = map.get(build.part_id_at(index), null)
		if part == null:
			continue
		var cell := build.cell_at(index)
		occupied.append(Rect2(Vector2(cell), Vector2(part.footprint)))
	for x in w + 1:
		for y in h:
			if _grid_point_occupied(Vector2(x, y + 0.5), occupied):
				continue
			vertices.append(Vector3(x * CELL, y * CELL, z))
			vertices.append(Vector3(x * CELL, (y + 1) * CELL, z))
	for y in h + 1:
		for x in w:
			if _grid_point_occupied(Vector2(x + 0.5, y), occupied):
				continue
			vertices.append(Vector3(x * CELL, y * CELL, z))
			vertices.append(Vector3((x + 1) * CELL, y * CELL, z))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = grid_color
	# The grid is a floor under the gun; do not draw it through the assembly.
	material.no_depth_test = false
	# The line mesh has no surface material of its own. A material_override is
	# not enough for the headless dummy renderer, which still asks the surface
	# for a material and logs `Parameter "material" is null`; assign both.
	mesh.surface_set_material(0, material)

	var instance := MeshInstance3D.new()
	instance.name = "Grid"
	instance.mesh = mesh
	instance.material_override = material
	instance.set_meta(GEN_META, true)
	add_child(instance)
