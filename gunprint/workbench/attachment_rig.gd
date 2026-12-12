extends Node3D
## Dev-only attachment rig. Run this scene with F6; the game never loads it.
##
## It assembles a real build with the real [GunAssembler] in real metres, over
## the build's own print bed, and lets a designer put a part exactly where it
## belongs with the mouse instead of guessing numbers. The only thing written is
## the [PartDef] `.tres`, so the game, the bench and the editor all read the same
## number afterwards.
##
##   godot --path . res://workbench/attachment_rig.tscn
##
## Drag a part to move it · arrows 1 mm · Shift 5 mm · PgUp/PgDn depth
## The orange box is the part's own cube: the mesh moves inside it, the box does not.
## Click a part in PARTS, then a bed cell, to place it · right-click a cell to remove
## Tab render offset / seat · [ ] previous/next part
## Ctrl+Z / Ctrl+Y undo/redo · Ctrl+S save · R revert · Esc quit

const STARTER_BUILD := "res://data/builds/preset_starter.tres"
const BUILD_DIR := "res://data/builds"
const PART_DIR := "res://data/parts"
const FILAMENT_DIR := "res://data/filaments"
const CELL := BuildDef.CELL_M
const STEP_FINE := 0.001
## A rail notch is a tenth of a cell; the seat tolerances live in single
## millimetres, so 5 mm is the coarse step a hand actually uses.
const STEP_COARSE := 0.005
## The bed sits a little behind the gun so the parts never z-fight with it.
const BED_Z := -0.012
## The selection cube is drawn a couple of millimetres outside the room the fit
## fills, or a mesh that fills its cube would hide the wireframe inside itself.
const HIGHLIGHT_PAD := 0.002

enum Mode { RENDER, SEAT }

@export var build: BuildDef
## The part the rig selects on open and after a reload.
@export var start_part: StringName = &"barrel_9mm_short"

var _catalog: Array[PartDef] = []
var _filaments: Array[FilamentDef] = []
var _by_id := {}
var _holder: Node3D
var _slots: Array = []
var _selected := -1
var _mode := Mode.RENDER
var _history: Array[Dictionary] = []
var _future: Array[Dictionary] = []
## Part ids whose offset was changed and not yet written. Dirty state is per
## part: saving one part must not make another part's edit look saved.
var _dirty_parts := {}
## Placement/removal edits have no file to save into, so they are tracked
## separately and only need the quit warning.
var _build_dirty := false
var _quit_warned := false
var _build_switch_warned := false
var _camera: Camera3D
var _highlight: MeshInstance3D
var _grid: Node3D
var _label: Label
var _list: ItemList
var _parts_box: VBoxContainer
var _parts_caption: Label
var _part_rows := {}
var _parts_signature := ""
var _saved_parts := {}
var _build_list: ItemList
var _list_signature := ""
var _note := ""
## The validator is run once per rebuild, not once per label refresh: a drag
## refreshes the label every mouse motion.
var _build_error := ""
var _yaw := 0.62
var _pitch := 0.24
var _distance := 0.6
## What the camera orbits: the gun, not the bed centre, so the build stays big
## while the cells around it still read.
var _target := Vector3.ZERO
var _orbiting := false
## The catalog part armed for placement; click a cell to drop it.
var _armed: PartDef
## Each entry is {label, path} for a `.tres` build or {label, preset} for one of
## the player's bench presets, so the rig can tune the guns actually in the save
## as well as the shipped ones.
var _build_entries: Array[Dictionary] = []
var _build_index := -1

# Drag state. A drag is one history entry, not one per mouse motion.
var _dragging := false
var _drag_part: PartDef
var _drag_wrapper: Node3D
var _drag_offset := Vector3.ZERO
var _drag_wrapper_start := Vector3.ZERO
var _drag_anchor := Vector2.ZERO
var _drag_depth := 0.5
var _orbit_right := false
var _right_dragged := false


func _ready() -> void:
	# A release export has no business opening a debug authoring tool.
	if not OS.is_debug_build():
		return
	# The titlebar close button must go through the same unsaved check as Esc.
	get_tree().auto_accept_quit = false
	# The game window is also "Gunprint (DEBUG)"; the tool has to be tellable
	# apart in the taskbar when both are open.
	get_window().title = "Gunprint — attachment rig"
	if build == null:
		build = load(STARTER_BUILD) as BuildDef
	_load_content()
	_make_world()
	_make_ui()
	_rebuild(true)


func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_CLOSE_REQUEST:
		return
	if _is_dirty() and not _quit_warned:
		_quit_warned = true
		_note = "UNSAVED — Ctrl+S saves the selected part, close again to discard"
		_refresh_label()
		return
	get_tree().quit()


func _load_content() -> void:
	var parts: Array[PartDef] = []
	var part_files := _tres_files(PART_DIR)
	for file in part_files:
		var part := load(PART_DIR + "/" + file) as PartDef
		if part == null:
			continue
		_by_id[part.id] = parts.size()
		parts.append(part)
	_catalog = parts
	var filaments: Array[FilamentDef] = []
	for file in _tres_files(FILAMENT_DIR):
		var filament := load(FILAMENT_DIR + "/" + file) as FilamentDef
		if filament != null:
			filaments.append(filament)
	_filaments = filaments
	_scan_builds()


## Build labels are cached: the list is not re-read on every nudge, and F5
## rescans it so a preset saved by the running game shows up without a restart.
func _scan_builds() -> void:
	var previous := ""
	if _build_index >= 0 and _build_index < _build_entries.size():
		previous = String(_build_entries[_build_index]["label"])
	_build_entries.clear()
	for file in _tres_files(BUILD_DIR):
		var path: String = BUILD_DIR + "/" + String(file)
		var loaded := load(path) as BuildDef
		if loaded == null:
			continue
		_build_entries.append({"label": "%s  (%s)" % [loaded.display_name, file],
			"path": path})
	# The gun in the player's hands is the one most worth tuning, and it lives in
	# the save rather than in data/.
	if GameState.build != null and not GameState.build.placements.is_empty():
		_build_entries.append({"label": "CURRENT  %s" % GameState.build.display_name,
			"current": true})
	# The bench's three presets live in the player's meta, not in data/. A rig that
	# can only load the starter cannot tune the gun the player actually built.
	for index in 3:
		var preset := GameState.preset(index)
		if preset == null or preset.placements.is_empty():
			continue
		_build_entries.append({"label": "P%d  %s" % [index + 1, preset.display_name],
			"preset": index})
	_build_index = -1
	for i in _build_entries.size():
		if String(_build_entries[i]["label"]) == previous:
			_build_index = i


## Sorted so the lists read the same every run; DirAccess order is arbitrary.
func _tres_files(dir_path: String) -> Array:
	var out: Array = []
	for file in DirAccess.get_files_at(dir_path):
		if file.ends_with(".tres"):
			out.append(file)
	out.sort()
	return out


func _make_world() -> void:
	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.045, 0.048, 0.056)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.62, 0.66, 0.74)
	environment.ambient_light_energy = 0.5
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = environment
	add_child(env)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-38.0, 32.0, 0.0)
	key.light_energy = 1.5
	key.shadow_enabled = true
	add_child(key)
	var fill := OmniLight3D.new()
	fill.position = Vector3(-0.4, 0.25, 0.5)
	fill.light_energy = 1.1
	fill.omni_range = 2.0
	add_child(fill)
	var rim := OmniLight3D.new()
	rim.position = Vector3(0.45, 0.1, -0.5)
	rim.light_energy = 0.8
	rim.omni_range = 2.0
	add_child(rim)

	_camera = Camera3D.new()
	_camera.fov = 38.0
	_camera.near = 0.01
	add_child(_camera)
	_camera.current = true
	_update_camera()

	_highlight = MeshInstance3D.new()
	_highlight.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_highlight)
	_grid = Node3D.new()
	add_child(_grid)


func _make_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var panel := Panel.new()
	panel.position = Vector2(12, 12)
	panel.size = Vector2(640, 196)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.024, 0.032, 0.82)
	style.border_color = Color(1.0, 1.0, 1.0, 0.14)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	panel.add_theme_stylebox_override("panel", style)
	layer.add_child(panel)

	_label = Label.new()
	_label.position = Vector2(14, 10)
	_label.size = Vector2(612, 176)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_color_override("font_color", Color(0.86, 0.9, 0.96))
	_label.add_theme_font_size_override("font_size", 13)
	panel.add_child(_label)

	_list = _make_list(layer, Vector2(12, 216), Vector2(250, 148), "PLACED")
	_list.item_selected.connect(_select_index)

	var actions := HBoxContainer.new()
	actions.position = Vector2(12, 370)
	actions.size = Vector2(250, 30)
	actions.add_theme_constant_override("separation", 8)
	layer.add_child(actions)
	var save_button := Button.new()
	save_button.text = "Save"
	save_button.focus_mode = Control.FOCUS_NONE
	save_button.custom_minimum_size = Vector2(112, 28)
	save_button.tooltip_text = "Write the selected part's offset into its .tres."
	save_button.pressed.connect(_save)
	actions.add_child(save_button)
	var revert_button := Button.new()
	revert_button.text = "Revert"
	revert_button.focus_mode = Control.FOCUS_NONE
	revert_button.custom_minimum_size = Vector2(112, 28)
	revert_button.tooltip_text = "Reload the selected part from disk."
	revert_button.pressed.connect(_revert)
	actions.add_child(revert_button)

	# The catalogue is the game's bench palette: one section per class, in the
	# same order, with the same colours, so choosing a part here reads exactly
	# like choosing one in the game. It grows to the bottom of the window; a
	# fixed height would clip the catalogue on a short screen.
	_make_parts_panel(layer)
	_build_list = _make_list(layer, Vector2(1018, 12), Vector2(250, 210),
		"BUILDS", "right")
	_build_list.item_selected.connect(_load_build)
	_refresh_builds()


## The rig's lists never take the keyboard: the arrows nudge the part.
func _make_list(parent: Node, at: Vector2, size: Vector2, title: String,
		edge := "") -> ItemList:
	var caption := Label.new()
	caption.position = at - Vector2(0, 15)
	caption.text = title
	caption.add_theme_font_size_override("font_size", 11)
	caption.add_theme_color_override("font_color", Color(0.55, 0.65, 0.7))
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(caption)
	var list := ItemList.new()
	list.position = at
	list.size = size
	list.focus_mode = Control.FOCUS_NONE
	list.add_theme_font_size_override("font_size", 12)
	parent.add_child(list)
	if edge == "right":
		for control in [caption, list]:
			control.anchor_left = 1.0
			control.anchor_right = 1.0
			control.offset_left = -262.0
			control.offset_right = -12.0
		caption.offset_top = 5.0
		caption.offset_bottom = 19.0
		list.offset_top = 20.0
		list.offset_bottom = 230.0
	return list


func _rebuild(reframe: bool) -> void:
	# An arrow pressed mid-drag rebuilds the assembly; the wrapper the drag holds
	# would be freed under it. Commit the gesture first.
	if _dragging:
		_finish_drag()
	if _holder != null:
		remove_child(_holder)
		_holder.queue_free()
		_holder = null
	if build == null:
		return
	_holder = GunAssembler.assemble(build, _catalog, _filaments, {"view_space": false})
	add_child(_holder)
	# The bed is centred on the build's grid, so assembly space already has its
	# origin at the middle of the bed. The holder stays at the origin: a nudge
	# must move the part against a fixed reference, not move it with the part.
	_holder.position = Vector3.ZERO
	if reframe:
		# Frame the gun, not the bed: the bed is a reference under it, and a wide
		# bed would shrink every pistol to a corner of the cells.
		var gun := GunFit.visual_bounds(_holder)
		_target = gun.get_center() if gun.size != Vector3.ZERO else Vector3.ZERO
		if gun.size != Vector3.ZERO:
			_distance = clampf(maxf(gun.size.x * 1.9, gun.size.y * 3.4), 0.28, 2.2)
			_update_camera()
	_slots = GunAssembler.placement_nodes(_holder)
	var errors := BuildValidator.validate(build, _catalog)
	_build_error = "OK" if errors.is_empty() else errors[0]
	if _selected < 0 or _selected >= _slots.size():
		_selected = _initial_selection()
	_update_highlight()
	_update_grid()
	_refresh_list()
	_refresh_label()


func _initial_selection() -> int:
	for i in _slots.size():
		if StringName(_slots[i].get_meta(&"part_id", &"")) == start_part:
			return i
	return 0 if not _slots.is_empty() else -1


func _selected_slot() -> Node3D:
	if _selected < 0 or _selected >= _slots.size():
		return null
	return _slots[_selected] as Node3D


func _part_for_slot(slot: Node) -> PartDef:
	var index := int(_by_id.get(StringName(slot.get_meta(&"part_id", &"")), -1))
	return _catalog[index] if index >= 0 else null


func _selected_part() -> PartDef:
	var slot := _selected_slot()
	return _part_for_slot(slot) if slot != null else null


func _slot_for_placement(placement_index: int) -> Node3D:
	for slot in _slots:
		if int(slot.get_meta(&"placement_index", -1)) == placement_index:
			return slot as Node3D
	return null


## The authored socket the assembler recorded for this placement. A part with no
## seat partner (root, internal, handguard, fire control) has nothing to edit.
## The first authored socket is only a fallback when the recorded id is gone.
func _seat_mount() -> MountDef:
	var part := _selected_part()
	var slot := _selected_slot()
	if part == null or slot == null or part.mounts.is_empty():
		return null
	if int(slot.get_meta(&"seat_partner_index", -1)) < 0:
		return null
	var wanted := StringName(slot.get_meta(&"seat_child_mount", &""))
	for mount in part.mounts:
		if mount != null and mount.id == wanted:
			return mount
	for mount in part.mounts:
		if mount != null:
			return mount
	return null


func _seat_text() -> String:
	var slot := _selected_slot()
	if slot == null:
		return ""
	var partner_index := int(slot.get_meta(&"seat_partner_index", -1))
	if partner_index < 0:
		return "seat        none (root, internal, handguard or fire control: its cells close it)"
	if _slot_for_placement(partner_index) == null:
		return "seat        partner placement %d missing" % partner_index
	var child_id := StringName(slot.get_meta(&"seat_child_mount", &""))
	var parent_id := StringName(slot.get_meta(&"seat_parent_mount", &""))
	var wanted := float(slot.get_meta(&"seat_gap_m", -1.0)) * 1000.0
	if wanted < 0.0:
		return "seat        %s -> %s (not measured)" % [child_id, parent_id]
	var moved := float(slot.get_meta(&"seat_move_m", 0.0)) * 1000.0
	# The sockets ask for one correction; the clamp and the cell may allow less,
	# and that difference is the thing worth seeing while a seat is tuned.
	var held := "  (held back)" if wanted - moved > 0.15 else ""
	return "seat        %s -> %s   wanted %.1f mm   moved %.1f mm%s" % [
		child_id, parent_id, wanted, moved, held]


func _refresh_label() -> void:
	if _label == null:
		return
	var part := _selected_part()
	var lines: Array[String] = []
	if part == null:
		_label.text = "attachment rig: no part selected"
		return
	var placement := int(_selected_slot().get_meta(&"placement_index", -1))
	lines.append("ATTACHMENT RIG   %s   placement %d   [%d/%d]" % [
		part.id, placement, _selected + 1, _slots.size()])
	if _mode == Mode.RENDER:
		var offset := part.visual_offset
		lines.append("mode RENDER    visual_offset   %+6.1f  %+6.1f  %+6.1f mm" % [
			offset.x * 1000.0, offset.y * 1000.0, offset.z * 1000.0])
	else:
		var mount := _seat_mount()
		if mount == null:
			lines.append("mode SEAT      no authored seat (root/internal/handguard, or derived)")
		else:
			lines.append("mode SEAT      %s.position   %+6.1f  %+6.1f  %+6.1f mm" % [
				mount.id, mount.position.x * 1000.0, mount.position.y * 1000.0,
				mount.position.z * 1000.0])
	lines.append(_seat_text())
	# An edit on a part that is not selected must still be visible: the label is
	# the only place a designer can see that something is unwritten.
	var unsaved := ""
	if _dirty_parts.has(part.id):
		unsaved += "   UNSAVED (Ctrl+S)"
	if _dirty_parts.size() > (1 if _dirty_parts.has(part.id) else 0):
		unsaved += "   %d parts changed" % _dirty_parts.size()
	if _build_dirty:
		unsaved += "   build edited"
	lines.append("build %s   %s%s" % [
		build.display_name if build != null else "-", _build_error, unsaved])
	if not _note.is_empty():
		lines.append(_note)
	lines.append("drag part · arrows 1 mm · Shift 5 mm · PgUp/PgDn depth · Tab render/seat")
	lines.append("click PARTS then a cell to place · right-click cell removes · Ctrl+Z undo")
	lines.append("Ctrl+S save · R revert · [ ] part · F5 builds · middle-drag orbit · wheel zoom · Esc quit")
	_label.text = "\n".join(lines)


## The selected part's cube: its footprint cells and print depth room at the
## slot's seated position. Default-fit parts are sized into it; authored-fit
## parts keep their real size and may overhang it. This is a fixed reference,
## not a box around the mesh. Measuring the mesh here made the box travel with
## every nudge, so there was nothing left to line the part up against; the offset
## moves the mesh inside this cube and the cube stays where the assembler seated
## it.
func _slot_cube(slot: Node3D) -> AABB:
	var part := _part_for_slot(slot)
	if part == null:
		return AABB()
	# The fit's own room, not a second copy of its numbers.
	var room := GunFit.part_room(part)
	# A mirrored slot carries scale (1, 1, -1); the cube is symmetric in Z, so the
	# seat translation is the whole story.
	return AABB(slot.position - room * 0.5, room)


## Rebuilt on selection changes and rebuilds, never per mouse motion: the box is
## the part's cube and does not follow the mesh a drag is moving inside it.
func _update_highlight() -> void:
	var slot := _selected_slot()
	if _holder == null or slot == null:
		_highlight.visible = false
		return
	var cube := _slot_cube(slot)
	if cube.size == Vector3.ZERO:
		_highlight.visible = false
		return
	_highlight.visible = true
	var padded := cube.grow(HIGHLIGHT_PAD)
	_highlight.mesh = _line_mesh(_box_segments(_holder.transform * padded),
		Color(1.0, 0.66, 0.18, 0.95), true)
	_highlight.position = Vector3.ZERO


## The bed the build is actually printed on: one square per cell, plus a
## brighter outline. A part dropped here lands in the cell under the cursor, so
## the grid has to be the assembler's grid, not a decorative ruler.
func _update_grid() -> void:
	_grid.position = _holder.position if _holder != null else Vector3.ZERO
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	if build == null:
		return
	var width := build.grid_width
	var height := build.grid_height
	var half := Vector3(width * CELL * 0.5, height * CELL * 0.5, 0.0)
	var minor := PackedVector3Array()
	var border := PackedVector3Array()
	for x in width + 1:
		var px := -half.x + x * CELL
		var target := border if x == 0 or x == width else minor
		target.append(Vector3(px, -half.y, BED_Z))
		target.append(Vector3(px, half.y, BED_Z))
	for y in height + 1:
		var py := -half.y + y * CELL
		var target := border if y == 0 or y == height else minor
		target.append(Vector3(-half.x, py, BED_Z))
		target.append(Vector3(half.x, py, BED_Z))
	_grid.add_child(_line_instance(minor, Color(0.4, 0.47, 0.55, 0.42), false))
	_grid.add_child(_line_instance(border, Color(0.58, 0.7, 0.82, 0.85), false))


func _corners(low: Vector3, high: Vector3) -> Array[Vector3]:
	return [
		Vector3(low.x, low.y, low.z), Vector3(high.x, low.y, low.z),
		Vector3(high.x, high.y, low.z), Vector3(low.x, high.y, low.z),
		Vector3(low.x, low.y, high.z), Vector3(high.x, low.y, high.z),
		Vector3(high.x, high.y, high.z), Vector3(low.x, high.y, high.z),
	]


func _box_segments(box: AABB) -> PackedVector3Array:
	var corners := _corners(box.position, box.end)
	var edges := [
		[0, 1], [1, 2], [2, 3], [3, 0],
		[4, 5], [5, 6], [6, 7], [7, 4],
		[0, 4], [1, 5], [2, 6], [3, 7],
	]
	var points := PackedVector3Array()
	for edge in edges:
		points.append(corners[edge[0]])
		points.append(corners[edge[1]])
	return points


func _line_mesh(points: PackedVector3Array, color: Color, on_top: bool) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.no_depth_test = on_top
	mesh.surface_set_material(0, material)
	return mesh


func _line_instance(points: PackedVector3Array, color: Color, on_top: bool) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = _line_mesh(points, color, on_top)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


func _update_camera() -> void:
	if _camera == null:
		return
	var direction := Vector3(
		sin(_yaw) * cos(_pitch),
		sin(_pitch),
		cos(_yaw) * cos(_pitch))
	_camera.position = _target + direction * _distance
	_camera.look_at(_target, Vector3.UP)


func _unhandled_input(event: InputEvent) -> void:
	if _camera == null:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		_handle_key(event as InputEventKey)
		return
	if event is InputEventMouseButton:
		_handle_button(event as InputEventMouseButton)
		return
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _dragging:
			_drag_to(motion.position)
			return
		if _orbiting:
			# A right-drag orbits; a right-click that never moved removes the part
			# under the cursor instead.
			if _orbit_right and motion.relative.length() > 0.2:
				_right_dragged = true
			_yaw -= deg_to_rad(motion.relative.x * 0.4)
			_pitch = clampf(_pitch + deg_to_rad(motion.relative.y * 0.3), -1.2, 1.2)
			_update_camera()


func _handle_button(button: InputEventMouseButton) -> void:
	match button.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			if button.pressed:
				_distance = maxf(0.12, _distance * 0.9)
				_update_camera()
		MOUSE_BUTTON_WHEEL_DOWN:
			if button.pressed:
				_distance = minf(3.0, _distance * 1.1)
				_update_camera()
		MOUSE_BUTTON_LEFT:
			if button.pressed:
				_begin_left(button.position)
			else:
				_end_drag()
		MOUSE_BUTTON_MIDDLE:
			_orbiting = button.pressed
		MOUSE_BUTTON_RIGHT:
			if button.pressed:
				_right_dragged = false
				_orbit_right = true
				_orbiting = true
			else:
				_orbiting = false
				_orbit_right = false
				if not _right_dragged:
					_remove_at_cell(_cell_at(button.position))


## A left press either grabs the part under the cursor or drops the armed
## catalog part into the cell under it.
func _begin_left(point: Vector2) -> void:
	var hit := _pick_slot(point)
	if hit >= 0:
		_select_index(hit)
		_begin_drag(point)
		return
	if _armed != null:
		_place_at(_cell_at(point))


func _begin_drag(point: Vector2) -> void:
	var part := _selected_part()
	var slot := _selected_slot()
	if part == null or slot == null:
		return
	# Tab is the seat editor; dragging a mesh there would save a render offset the
	# designer did not mean to touch.
	if _mode != Mode.RENDER:
		_note = "Tab back to render mode to drag the part"
		_refresh_label()
		return
	var wrapper := slot.get_child(0) as Node3D
	if wrapper == null:
		return
	_dragging = true
	_drag_part = part
	_drag_wrapper = wrapper
	_drag_offset = part.visual_offset
	_drag_wrapper_start = wrapper.position
	_drag_anchor = point
	# Screen-to-world scale at the depth of the grabbed part.
	var centre := _holder.transform * GunFit.visual_bounds(slot).get_center()
	_drag_depth = maxf(0.05, -_camera.global_transform.basis.z.dot(centre - _camera.position))
	_note = ""


## The part follows the cursor in the camera plane. One mouse pixel is one pixel
## of the gun at its own depth, which is the whole point of dragging it by hand.
func _drag_to(point: Vector2) -> void:
	if _drag_part == null or _drag_wrapper == null:
		return
	var delta_px := point - _drag_anchor
	_drag_anchor = point
	var viewport := get_viewport().get_visible_rect().size
	var world_per_px := 2.0 * _drag_depth * tan(deg_to_rad(_camera.fov * 0.5)) \
		/ maxf(1.0, viewport.y)
	var basis := _camera.global_transform.basis
	var world := (basis.x * delta_px.x - basis.y * delta_px.y) * world_per_px
	# The offset lives inside the slot, and a mirrored slot renders with a flipped
	# Z. Storing the world delta directly would move a mirrored part away from the
	# cursor and save the inverted number.
	var slot := _selected_slot()
	var delta: Vector3 = world
	if slot != null:
		delta = slot.global_basis.inverse() * world
	_drag_part.visual_offset += delta
	_drag_wrapper.position = _drag_wrapper_start + (_drag_part.visual_offset - _drag_offset)
	# No highlight rebuild: the box is the slot's cube, and the mesh is the thing
	# being dragged inside it.
	_refresh_label()


func _end_drag() -> void:
	if not _dragging:
		return
	var part := _drag_part
	var moved := (part.visual_offset - _drag_offset) if part != null else Vector3.ZERO
	_finish_drag()
	if moved.length_squared() > 1e-12:
		_note = "moved %.1f, %.1f, %.1f mm" % [moved.x * 1000.0, moved.y * 1000.0,
			moved.z * 1000.0]
	_rebuild(false)


## Ends a gesture once: records one history entry for the whole drag and clears
## the node references, so a later rebuild cannot free a wrapper still in use.
func _finish_drag() -> void:
	if not _dragging:
		return
	var part := _drag_part
	var moved := (part.visual_offset - _drag_offset) if part != null else Vector3.ZERO
	_dragging = false
	_drag_part = null
	_drag_wrapper = null
	if part != null and moved.length_squared() > 1e-12:
		# One history entry per drag, so Ctrl+Z undoes the whole gesture.
		_history.append({"target": part, "property": "visual_offset",
			"before": _drag_offset, "after": _drag_offset + moved})
		_future.clear()
		_dirty_parts[part.id] = true
		_refresh_part_rows()


## The bed cell under the cursor, or (-1, -1) when the ray misses the bed.
func _cell_at(point: Vector2) -> Vector2i:
	if _holder == null or build == null:
		return Vector2i(-1, -1)
	var origin := _camera.project_ray_origin(point)
	var direction := _camera.project_ray_normal(point)
	if absf(direction.z) < 0.0001:
		return Vector2i(-1, -1)
	var t := (_holder.position.z - origin.z) / direction.z
	if t <= 0.0:
		return Vector2i(-1, -1)
	var hit := origin + direction * t - _holder.position
	var x := int(floor(hit.x / CELL + build.grid_width * 0.5))
	var y := int(floor(hit.y / CELL + build.grid_height * 0.5))
	if x < 0 or y < 0 or x >= build.grid_width or y >= build.grid_height:
		return Vector2i(-1, -1)
	return Vector2i(x, y)


func _place_at(cell: Vector2i) -> void:
	if cell.x < 0 or _armed == null or build == null:
		return
	var part := _armed
	if cell.x + part.footprint.x > build.grid_width \
			or cell.y + part.footprint.y > build.grid_height:
		_note = "%s does not fit at %d,%d" % [part.id, cell.x, cell.y]
		_refresh_label()
		return
	var filament := &""
	if not build.placements.is_empty():
		filament = build.filament_at(0)
	elif not _filaments.is_empty():
		filament = _filaments[0].id
	var before := build.placements.duplicate(true)
	build.add(part.id, cell, false, filament)
	_record_build_step(before, build.placements.duplicate(true))
	_build_dirty = true
	var placed := build.placements.size() - 1
	_rebuild(false)
	_select_placement(placed)
	_note = "placed %s at %d,%d" % [part.id, cell.x, cell.y]
	_refresh_label()


func _remove_at_cell(cell: Vector2i) -> void:
	if cell.x < 0 or build == null:
		return
	# An internal part shares the receiver's cells, so it is removed first; a
	# right-click on the receiver must not delete the core of the gun.
	var pick := -1
	for i in build.placements.size():
		var part := _part_for_placement(i)
		if part == null:
			continue
		if not Rect2i(build.cell_at(i), part.footprint).has_point(cell):
			continue
		if part.internal:
			pick = i
			break
		if pick < 0:
			pick = i
	if pick < 0:
		return
	var gone := build.part_id_at(pick)
	var before := build.placements.duplicate(true)
	build.placements.remove_at(pick)
	_record_build_step(before, build.placements.duplicate(true))
	_build_dirty = true
	_rebuild(false)
	_note = "removed %s" % gone
	_refresh_label()


## Build edits are undoable too: right-click delete is destructive and used to
## leave nothing behind but a shorter list.
func _record_build_step(before: Array, after: Array) -> void:
	_history.append({"build_before": before, "build_after": after})
	if _history.size() > 256:
		_history.pop_front()
	_future.clear()


func _part_for_placement(index: int) -> PartDef:
	var part_index := int(_by_id.get(build.part_id_at(index), -1))
	return _catalog[part_index] if part_index >= 0 else null


## Hit test in screen space: the smallest projected box under the cursor wins, so
## a magazine in front of a receiver can still be grabbed.
func _pick_slot(point: Vector2) -> int:
	var best := -1
	var best_area := INF
	for i in _slots.size():
		var slot := _slots[i] as Node3D
		var box: AABB = _holder.transform * GunFit.visual_bounds(slot)
		var centre := box.get_center()
		if _camera.is_position_behind(centre):
			continue
		var low := Vector2(INF, INF)
		var high := Vector2(-INF, -INF)
		for corner in _corners(box.position, box.end):
			var screen := _camera.unproject_position(corner)
			low.x = minf(low.x, screen.x)
			low.y = minf(low.y, screen.y)
			high.x = maxf(high.x, screen.x)
			high.y = maxf(high.y, screen.y)
		if point.x < low.x or point.x > high.x or point.y < low.y or point.y > high.y:
			continue
		var area := (high.x - low.x) * (high.y - low.y)
		if area < best_area:
			best_area = area
			best = i
	return best


func _handle_key(key: InputEventKey) -> void:
	if key.keycode == KEY_ESCAPE:
		# A tool that silently throws away an un-saved nudge is a tool nobody
		# trusts: warn once, then quit on the second press.
		if (_is_dirty()) and not _quit_warned:
			_quit_warned = true
			_note = "UNSAVED — Ctrl+S saves the selected part, Esc again quits without saving"
			_refresh_label()
			return
		get_tree().quit()
		return
	if key.ctrl_pressed:
		match key.keycode:
			KEY_Z:
				_undo_step()
			KEY_Y:
				_redo_step()
			KEY_S:
				_save()
		return
	if key.keycode == KEY_TAB:
		_mode = Mode.SEAT if _mode == Mode.RENDER else Mode.RENDER
		_refresh_label()
		return
	if key.keycode == KEY_BRACKETLEFT:
		_cycle(-1)
		return
	if key.keycode == KEY_BRACKETRIGHT:
		_cycle(1)
		return
	if key.keycode == KEY_R:
		_revert()
		return
	if key.keycode == KEY_F5:
		# Presets saved by the running game appear without restarting the rig.
		_scan_builds()
		_note = "build list refreshed"
		_refresh_builds()
		_refresh_label()
		return
	var step := STEP_COARSE if key.shift_pressed else STEP_FINE
	match key.keycode:
		KEY_LEFT:
			_nudge(0, -1.0, step)
		KEY_RIGHT:
			_nudge(0, 1.0, step)
		KEY_UP:
			_nudge(1, 1.0, step)
		KEY_DOWN:
			_nudge(1, -1.0, step)
		KEY_PAGEUP:
			_nudge(2, 1.0, step)
		KEY_PAGEDOWN:
			_nudge(2, -1.0, step)


func _select_index(index: int) -> void:
	if index < 0 or index >= _slots.size() or index == _selected:
		return
	_selected = index
	_note = ""
	# History survives a selection change: it is the whole session's undo stack,
	# and a placement's snapshot used to die here the moment the new part was
	# selected. Undo focuses the part an entry belongs to instead.
	_list.select(index)
	_list.ensure_current_is_visible()
	_update_highlight()
	_refresh_label()


func _select_placement(placement_index: int) -> void:
	for i in _slots.size():
		if int(_slots[i].get_meta(&"placement_index", -1)) == placement_index:
			_selected = -1
			_select_index(i)
			return


func _cycle(direction: int) -> void:
	if _slots.is_empty():
		return
	var next := posmod(_selected + direction, _slots.size())
	_selected = -1
	_select_index(next)


func _shift(value: Vector3, axis: int, amount: float) -> Vector3:
	match axis:
		0:
			value.x += amount
		1:
			value.y += amount
		2:
			value.z += amount
	return value


func _nudge(axis: int, direction: float, step: float) -> void:
	var part := _selected_part()
	if part == null:
		return
	if _mode == Mode.RENDER:
		var amount := direction * step
		# A mirrored slot renders Z inverted; without this, PgUp moves the part
		# the wrong way on exactly the side the bench mirrors by default.
		var slot := _selected_slot()
		if axis == 2 and slot != null and bool(slot.get_meta(&"mirrored", false)):
			amount = -amount
		_author(part, "visual_offset", _shift(part.visual_offset, axis, amount))
		return
	var mount := _seat_mount()
	if mount == null:
		if int(_selected_slot().get_meta(&"seat_partner_index", -1)) < 0:
			_note = "no seat to edit: root, internal, handguard and fire control parts close by their cells"
		else:
			_note = "this part authors no socket; its seat is derived from the mesh"
		_refresh_label()
		return
	_author(mount, "position", _shift(mount.position, axis, direction * step))


## Every change goes through a small in-tool history, so a mis-typed nudge is one
## Ctrl+Z and the value that was on disk stays recoverable until Save.
func _author(target: Object, property: String, value: Variant) -> void:
	_note = ""
	_history.append({"target": target, "property": property,
			"before": target.get(property), "after": value})
	if _history.size() > 256:
		_history.pop_front()
	_future.clear()
	var owner_id: StringName = target.id if target is PartDef else _selected_part().id
	_dirty_parts[owner_id] = true
	_quit_warned = false
	target.set(property, value)
	_after_authoring()


func _undo_step() -> void:
	if _history.is_empty():
		return
	var entry: Dictionary = _history.pop_back()
	if entry.has("build_before"):
		build.placements = entry["build_before"].duplicate(true)
	else:
		entry["target"].set(entry["property"], entry["before"])
	_future.append(entry)
	_after_authoring()
	_show_target(entry)


func _redo_step() -> void:
	if _future.is_empty():
		return
	var entry: Dictionary = _future.pop_back()
	_history.append(entry)
	if entry.has("build_after"):
		build.placements = entry["build_after"].duplicate(true)
	else:
		entry["target"].set(entry["property"], entry["after"])
	_after_authoring()
	_show_target(entry)


## Undo can reach a part that is no longer selected; show it, so the label and
## the orange box describe the part that just changed.
func _show_target(entry: Dictionary) -> void:
	if not entry.has("target") or not entry["target"] is PartDef:
		return
	var id: StringName = entry["target"].id
	for i in _slots.size():
		if StringName(_slots[i].get_meta(&"part_id", &"")) == id:
			_selected = i
			_list.select(i)
			_list.ensure_current_is_visible()
			_update_highlight()
			_refresh_label()
			return


func _after_authoring() -> void:
	_rebuild(false)
	_refresh_part_rows()


func _is_dirty() -> bool:
	return not _dirty_parts.is_empty() or _build_dirty


## Persists the PartDef itself: its authored mounts are sub-resources, and the
## root resource is the only save that keeps them attached.
func _save() -> void:
	var part := _selected_part()
	if part == null:
		return
	var path := part.resource_path
	if path.is_empty():
		_note = "this part has no resource_path; nothing to save into"
		_refresh_label()
		return
	var result := ResourceSaver.save(part, path, ResourceSaver.FLAG_REPLACE_SUBRESOURCE_PATHS)
	if result != OK:
		_note = "save failed: %s" % error_string(result)
		_refresh_label()
		return
	_note = "saved %s" % path.get_file()
	_saved_parts[part.id] = true
	_dirty_parts.erase(part.id)
	_quit_warned = false
	_reload(path)
	_refresh_parts()


func _revert() -> void:
	var part := _selected_part()
	if part == null or part.resource_path.is_empty():
		return
	_note = "reverted from disk"
	_reload(part.resource_path)


## Re-reads the file with the cache ignored, so the screen shows the `.tres`
## rather than the object the editor happens to be holding.
func _reload(path: String) -> void:
	var fresh := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as PartDef
	if fresh == null:
		_note = "reload failed: %s" % path.get_file()
		_refresh_label()
		return
	var index := int(_by_id.get(fresh.id, -1))
	if index < 0:
		_note = "reloaded part id is unknown: %s" % fresh.id
		_refresh_label()
		return
	_catalog[index] = fresh
	# A reload swaps the resource for a fresh object, so history entries would
	# undo into an object the rig no longer shows. A save is the commit point.
	_history.clear()
	_future.clear()
	_dirty_parts.erase(fresh.id)
	_quit_warned = false
	_rebuild(false)
	# After the dirty set is cleared: refreshing first would paint a Revert as
	# still unsaved and leave the dot until the next unrelated refresh.
	_refresh_part_rows()


func _refresh_list() -> void:
	if _list == null:
		return
	var signature := ""
	for slot in _slots:
		signature += "%d:%s;" % [int(slot.get_meta(&"placement_index", -1)),
				StringName(slot.get_meta(&"part_id", &""))]
	if signature != _list_signature:
		_list_signature = signature
		_list.clear()
		for i in _slots.size():
			var part := _part_for_slot(_slots[i])
			var placement := int(_slots[i].get_meta(&"placement_index", -1))
			_list.add_item("%s  [%d]" % [part.id if part != null else "?", placement])
		_refresh_parts()
	if _selected >= 0 and _selected < _list.item_count:
		_list.select(_selected)
		_list.ensure_current_is_visible()


## The catalogue column: a scroll of class headers and part buttons.
func _make_parts_panel(parent: Node) -> void:
	# The catalogue sits over the 3D view, so it needs its own surface or the
	# rows read as floating text against the table.
	var panel := Panel.new()
	panel.anchor_bottom = 1.0
	panel.offset_left = 12.0
	panel.offset_right = 262.0
	panel.offset_top = 400.0
	panel.offset_bottom = -12.0
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.024, 0.032, 0.82)
	style.border_color = Color(1.0, 1.0, 1.0, 0.14)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	_parts_caption = Label.new()
	_parts_caption.position = Vector2(12, 405)
	_parts_caption.text = "PARTS · click, then a cell"
	_parts_caption.add_theme_font_size_override("font_size", 11)
	_parts_caption.add_theme_color_override("font_color", Color(0.55, 0.65, 0.7))
	_parts_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(_parts_caption)
	var scroll := ScrollContainer.new()
	scroll.anchor_bottom = 1.0
	scroll.offset_left = 12.0
	scroll.offset_right = 262.0
	scroll.offset_top = 424.0
	scroll.offset_bottom = -12.0
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(scroll)
	_parts_box = VBoxContainer.new()
	_parts_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_parts_box.add_theme_constant_override("separation", 0)
	scroll.add_child(_parts_box)


func _refresh_parts() -> void:
	if _parts_box == null:
		return
	var signature := ""
	for part in _catalog:
		signature += String(part.id) + ";"
	if signature != _parts_signature:
		_parts_signature = signature
		_rebuild_part_rows()
	_refresh_part_rows()


## The bench's own grouping, read from [PartCatalog]: class ascending, then
## smallest footprint first, then name. A new part lands in its section without
## this list knowing it exists, and the two palettes cannot drift apart.
func _rebuild_part_rows() -> void:
	for child in _parts_box.get_children():
		_parts_box.remove_child(child)
		child.queue_free()
	_part_rows.clear()
	for section in PartCatalog.sections(_catalog):
		var klass := int(section["class"])
		var header := Label.new()
		header.text = "%s   %d" % [section["label"], int(section["count"])]
		header.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header.add_theme_font_size_override("font_size", 11)
		header.add_theme_color_override("font_color", PartColors.of(klass).lightened(0.15))
		header.custom_minimum_size = Vector2(0, 18)
		_parts_box.add_child(header)
		var parts: Array = section["parts"]
		for entry in parts:
			var part := entry as PartDef
			var index := int(_by_id.get(part.id, -1))
			var button := Button.new()
			button.focus_mode = Control.FOCUS_NONE
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.clip_text = true
			button.custom_minimum_size = Vector2(0, 24)
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.add_theme_font_size_override("font_size", 12)
			button.set_meta(&"part_id", part.id)
			button.tooltip_text = String(part.id)
			button.pressed.connect(_arm_part.bind(index))
			_parts_box.add_child(button)
			_part_rows[part.id] = button


## One status per row: a tick when the part was saved in this sitting, a tilde
## when it already carried an offset before the rig opened, a dot while its edit
## is unwritten. Blank means it still has to be looked at; the caption counts
## the saves.
func _refresh_part_rows() -> void:
	var done := 0
	for part in _catalog:
		var button: Button = _part_rows.get(part.id, null)
		if button == null:
			continue
		var saved: bool = _saved_parts.has(part.id)
		if saved:
			done += 1
		var dirty: bool = _dirty_parts.has(part.id)
		var armed := _armed != null and _armed.id == part.id
		var status := ""
		if dirty:
			status = " •"
		elif saved:
			status = " ✓"
		elif _was_fitted_before(part):
			# Carried a saved offset when the rig opened: still worth a look in
			# this sitting, so it is not the same mark as a fresh save.
			status = " ~"
		# Same line as the bench's palette row, with the status right after the
		# name so a clipped tag can never hide it.
		button.text = "%s%s%s   %s" % ["> " if armed else "  ", part.display_name,
			status, PartColors.palette_tag(part)]
		button.add_theme_color_override("font_color", Color(1.0, 0.701961, 0.278431) if armed
			else Color(0.78, 0.83, 0.87))
	if _parts_caption != null:
		_parts_caption.text = "PARTS · click, then a cell · %d/%d saved" % [done, _catalog.size()]
		_parts_caption.tooltip_text = "✓ saved in this sitting · ~ already had a saved offset · • edited, not saved yet"


## True for a part that already carried an authored offset when the rig opened.
## Zero is a real authored value, so this only says "there was something here
## before this sitting", never "you have reviewed it".
func _was_fitted_before(part: PartDef) -> bool:
	return part.visual_offset != Vector3.ZERO and not _saved_parts.has(part.id)


func _arm_part(index: int) -> void:
	if index < 0 or index >= _catalog.size():
		return
	_armed = _catalog[index]
	_note = "armed %s: click a bed cell" % _armed.id
	_refresh_parts()
	_refresh_label()


func _refresh_builds() -> void:
	if _build_list == null:
		return
	_build_list.clear()
	for i in _build_entries.size():
		_build_list.add_item(String(_build_entries[i]["label"]))
		if i == _build_index:
			_build_list.select(_build_list.item_count - 1)


func _load_build(index: int) -> void:
	if index < 0 or index >= _build_entries.size():
		return
	# Switching builds throws away placements made in the rig, and the build list
	# cannot save them: warn once instead of dropping them on a single click.
	if _build_dirty and not _build_switch_warned:
		_build_switch_warned = true
		_note = "this build has unsaved placements — click it again to discard"
		if _build_index >= 0 and _build_index < _build_list.item_count:
			_build_list.select(_build_index)
		_refresh_label()
		return
	_build_switch_warned = false
	var entry := _build_entries[index]
	var loaded: BuildDef = null
	if entry.has("current"):
		loaded = GameState.build.duplicate(true)
	elif entry.has("preset"):
		# A copy: placing and removing parts in the rig must not rewrite the save.
		loaded = GameState.preset(int(entry["preset"]))
	else:
		loaded = load(String(entry["path"])) as BuildDef
	if loaded == null:
		return
	build = loaded
	_build_index = index
	_selected = -1
	_build_dirty = false
	_history.clear()
	_future.clear()
	_note = "loaded %s" % String(entry["label"])
	_rebuild(true)
	_refresh_builds()
