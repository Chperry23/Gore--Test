@tool
class_name PartCalibration
extends Node3D
## Editor calibration bench for one [PartDef].
##
## It shows the wrapped mesh fitted by [GunAssembler] over a 5 cm grid. Assign a
## part, adjust the live [member visual_scale] or [member visual_offset] fields
## until the silhouette sits where the art direction wants it, then save the
## .tres. The game applies the same fit at runtime, so this is the only
## calibration view that matters. The grid is kept clear behind the part; there
## is no translucent box tinting the surfaces a designer is trying to judge.

const CELL := BuildDef.CELL_M
const GEN_META := &"part_calibration_generated"
const GunMaterialContract := preload("res://game/player/gun_material_contract.gd")

@export var part: PartDef:
	set(value):
		part = value
		_sync_visual_fields()
		_rebuild_soon()

## Zero means "the part's own visual_depth_m", so the calibration view always
## matches the game. Set a value only to try a different depth room.
@export_range(0.0, 0.12, 0.001) var depth_m := 0.0:
	set(value):
		depth_m = value
		_rebuild_soon()

## Live calibration fields. Editing these writes the values back onto the
## PartDef, so the same numbers the scene shows are the ones the assembler uses
## at runtime; Save part resource persists them. The PartDef inspector remains
## the source of truth when the scene opens.
@export_group("Visual fit")
@export var visual_scale := Vector3.ONE:
	set(value):
		visual_scale = value
		if not _syncing and part != null:
			part.visual_scale = value
			_rebuild_soon()

@export var visual_offset := Vector3.ZERO:
	set(value):
		visual_offset = value
		if not _syncing and part != null:
			part.visual_offset = value
			_rebuild_soon()

var _syncing := false


func _sync_visual_fields() -> void:
	if part == null:
		return
	_syncing = true
	visual_scale = part.visual_scale
	visual_offset = part.visual_offset
	_syncing = false

@export_tool_button("Rebuild preview") var action_rebuild = rebuild
@export_tool_button("Save part resource") var action_save = save_part


func _ready() -> void:
	_sync_visual_fields()
	rebuild()


func _rebuild_soon() -> void:
	if is_inside_tree():
		rebuild.call_deferred()


func rebuild() -> void:
	_clear()
	if part == null:
		return
	var footprint := Vector2i(maxi(1, part.footprint.x), maxi(1, part.footprint.y))
	_add_grid(footprint)
	var holder := Node3D.new()
	holder.name = "Visual"
	holder.set_meta(GEN_META, true)
	add_child(holder)
	if part.visual_scene != null:
		var visual := part.visual_scene.instantiate()
		if visual is Node3D:
			GunMaterialContract.prepare(visual)
			GunAssembler.apply_visual_material(visual, part.visual_material)
			holder.add_child(visual)
			GunFit.fit_visual(visual as Node3D, part, depth_m if depth_m > 0.0 else -1.0)
		else:
			visual.free()
	else:
		var label := Label3D.new()
		label.text = "No visual_scene: blockout fallback at runtime"
		label.font_size = 24
		label.pixel_size = 0.00055
		label.modulate = Color(1.0, 0.65, 0.45)
		label.position = Vector3(0, footprint.y * CELL * 0.5 + 0.02, 0)
		label.no_depth_test = true
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		holder.add_child(label)
	_add_report(footprint, holder)
	_frame_preview(footprint)


## Fit the 5 cm grid, the part and the report label. A fixed 0.16 m camera
## cropped a 3x2 receiver's grid and label before this.
func _frame_preview(footprint: Vector2i) -> void:
	var camera := get_node_or_null("Camera") as Camera3D
	if camera == null:
		return
	var aspect := _camera_aspect()
	var width := footprint.x * CELL
	var height := footprint.y * CELL
	var report := get_node_or_null("Report") as Label3D
	var report_width := report.get_aabb().size.x if report != null else 0.0
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	# Fit the wider of the footprint and the report. The old footprint-only
	# framing clipped the `visual_scale ... offset ...` line at the left edge.
	camera.size = maxf(0.30, maxf(height * 2.6,
		maxf(width, report_width) / maxf(aspect, 0.5) * 1.18))
	camera.position = Vector3(0.0, 0.0, 0.5)
	# look_at_from_position works for @tool scenes before they enter a tree;
	# look_at() errors in that case.
	camera.look_at_from_position(camera.position, Vector3(0.0, 0.02, 0.0), Vector3.UP)


func save_part() -> bool:
	if part == null or part.resource_path.is_empty():
		push_error("[PartCalibration] assign a saved PartDef before saving")
		return false
	var result := ResourceSaver.save(part, part.resource_path)
	if result != OK:
		push_error("[PartCalibration] %s: %s" % [part.resource_path, error_string(result)])
		return false
	print("[PartCalibration] saved %s" % part.resource_path)
	return true


func _add_grid(footprint: Vector2i) -> void:
	var vertices := PackedVector3Array()
	var width := footprint.x * CELL
	var height := footprint.y * CELL
	var effective := depth_m if depth_m > 0.0 else GunFit.part_depth(part)
	var z := -effective * 0.5 - 0.002
	var left := -maxf(CELL, width * 0.5)
	var right := maxf(CELL, width * 0.5)
	var bottom := -maxf(CELL, height * 0.5)
	var top := maxf(CELL, height * 0.5)
	var x := floorf(left / CELL) * CELL
	while x <= right + 0.0001:
		vertices.append(Vector3(x, bottom, z))
		vertices.append(Vector3(x, top, z))
		x += CELL
	var y := floorf(bottom / CELL) * CELL
	while y <= top + 0.0001:
		vertices.append(Vector3(left, y, z))
		vertices.append(Vector3(right, y, z))
		y += CELL
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var grid := ArrayMesh.new()
	grid.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(0.38, 0.62, 0.9, 0.65)
	# Keep the grid behind the part instead of drawing blue lines across the
	# surfaces being calibrated.
	material.no_depth_test = false
	# The line mesh owns no surface material; assign it as well as the override
	# so headless rendering does not ask for a null material.
	grid.surface_set_material(0, material)
	var instance := MeshInstance3D.new()
	instance.name = "Grid"
	instance.mesh = grid
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.set_meta(GEN_META, true)
	add_child(instance)


func _add_report(footprint: Vector2i, holder: Node3D) -> void:
	var fitted := GunAssembler.visual_bounds(holder)
	var lines := PackedStringArray([
		"%s   %dx%d cells" % [part.id, footprint.x, footprint.y],
		"footprint %.0f x %.0f mm   depth %.0f mm" % [
			footprint.x * CELL * 1000.0, footprint.y * CELL * 1000.0,
			(depth_m if depth_m > 0.0 else GunFit.part_depth(part)) * 1000.0],
		"AABB %.1f x %.1f x %.1f mm" % [
			fitted.size.x * 1000.0, fitted.size.y * 1000.0, fitted.size.z * 1000.0],
		"visual_scale %s   offset %s" % [part.visual_scale, part.visual_offset],
	])
	var label := Label3D.new()
	label.text = "\n".join(lines)
	label.font_size = 22
	label.pixel_size = 0.0006
	label.modulate = Color(0.86, 0.93, 1.0)
	label.outline_size = 10
	label.outline_modulate = Color(0.02, 0.03, 0.04)
	label.name = "Report"
	label.position = Vector3(0, footprint.y * CELL * 0.5 + 0.035, 0)
	label.no_depth_test = true
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.set_meta(GEN_META, true)
	add_child(label)


## Gate helper: the report is useless if its scale/offset line is clipped.
func report_fits_view() -> bool:
	var camera := get_node_or_null("Camera") as Camera3D
	var report := get_node_or_null("Report") as Label3D
	if camera == null or report == null:
		return false
	var view_width := camera.size * maxf(1.0, _camera_aspect())
	var size := report.get_aabb().size
	var half_height := camera.size * 0.5
	var label_top := report.position.y + size.y * 0.5
	var label_bottom := report.position.y - size.y * 0.5
	return size.x <= view_width * 0.94 \
		and size.y <= camera.size * 0.9 \
		and label_top <= 0.02 + half_height * 0.95 \
		and label_bottom >= 0.02 - half_height * 0.95


func _camera_aspect() -> float:
	var viewport := get_viewport()
	if viewport != null and viewport.size.y > 0:
		return float(viewport.size.x) / float(viewport.size.y)
	return 16.0 / 9.0


func _clear() -> void:
	for child in get_children():
		if child.has_meta(GEN_META):
			remove_child(child)
			child.queue_free()
