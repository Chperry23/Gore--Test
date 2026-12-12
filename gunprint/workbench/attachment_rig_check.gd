extends Node
## Headless proof for the attachment rig.
##
## The rig's whole job is "move the part, save the number, the gun moves". That
## only works if an authored `visual_offset` survives the socket seat: the seat
## moves the *slot*, the offset moves the *mesh inside it*, and neither undoes
## the other. This check measures the rendered bounds of a part before and after
## a nudge, so a regression in [GunAssembler] fails here instead of looking like
## a broken tool.
##
##   godot --headless --path . res://workbench/attachment_rig_check.tscn

const BUILD := "res://data/builds/preset_starter.tres"
const RIG_SCENE := "res://workbench/attachment_rig.tscn"
const PART_DIR := "res://data/parts"
const FILAMENT_DIR := "res://data/filaments"
const MM := 0.001
## A fit/seat change is allowed to land the mesh within half a millimetre of the
## number the designer typed; anything coarser and the readout would be a lie.
const TOLERANCE_M := 0.0005

var checks := 0
var failures := 0
## A save check writes a real `.tres`; these put it back before the process ends,
## even when a check fails.
var _restore_path := ""
var _restore_bytes := PackedByteArray()


func _ready() -> void:
	print("=== ATTACHMENT RIG CHECK ===")
	var catalog := _load_parts()
	var filaments := _load_filaments()
	var build := load(BUILD) as BuildDef
	if build == null:
		_fail("build", "could not load %s" % BUILD)
		_finish()
		return
	if catalog.is_empty():
		_fail("catalog", "no part resources found")
		_finish()
		return

	# The receiver is the root: nothing seats it, so a nudge must move it by the
	# full amount. If this fails the measurement itself is wrong, not the seat.
	_check_nudge(build, catalog, filaments, 0, &"receiver_basic", "receiver (root)",
		Vector3(0.0, 10.0 * MM, 0.0), false)
	# A magazine and a foregrip are both seated by sockets; this is the case the
	# tool was built for and the one the seat used to cancel.
	_check_nudge(build, catalog, filaments, 2, &"feed_9mm_mag", "magazine (seated)",
		Vector3(0.0, 10.0 * MM, 0.0), true)

	var grip_build := _grip_build()
	_check_nudge(grip_build, catalog, filaments, 2, &"grip_angled", "foregrip (seated)",
		Vector3(0.0, 10.0 * MM, 0.0), true)
	# Depth is the axis the tool uses PgUp/PgDn for; it must move too.
	_check_nudge(build, catalog, filaments, 2, &"feed_9mm_mag", "magazine (depth)",
		Vector3(0.0, 0.0, 10.0 * MM), true)
	_check_rig()
	_finish()


## Assembles at real metres, nudges the part's `visual_offset`, and measures how
## far the rendered mesh actually travelled.
func _check_nudge(build: BuildDef, catalog: Array[PartDef], filaments: Array[FilamentDef],
		placement: int, part_id: StringName, label: String, delta: Vector3,
		expect_seat: bool) -> void:
	var part := _part(catalog, part_id)
	if part == null:
		_fail(label, "part %s is not in the catalog" % part_id)
		return
	var before := _slot_box(build, catalog, filaments, placement)
	if before.size == Vector3.ZERO:
		_fail(label, "placement %d rendered nothing" % placement)
		return
	if expect_seat:
		var seat := _seat_partner(build, catalog, filaments, placement)
		if seat < 0:
			# A nudge on an unseated part proves nothing: the seat is the thing
			# this check exists to test.
			_fail(label, "part is not seated, so the check cannot prove anything")
			return
	part.visual_offset += delta
	var after := _slot_box(build, catalog, filaments, placement)
	part.visual_offset -= delta
	var moved := after.get_center() - before.get_center()
	_check(label, moved.distance_to(delta) <= TOLERANCE_M,
		"wanted %.1f mm, moved %.1f mm" % [delta.length() / MM, moved.length() / MM])


func _slot_box(build: BuildDef, catalog: Array[PartDef], filaments: Array[FilamentDef],
		placement: int) -> AABB:
	var holder := GunAssembler.assemble(build, catalog, filaments, {"view_space": false})
	for slot in GunAssembler.placement_nodes(holder):
		if int(slot.get_meta(&"placement_index", -1)) != placement:
			continue
		return GunFit.visual_bounds(slot)
	return AABB()


func _seat_partner(build: BuildDef, catalog: Array[PartDef], filaments: Array[FilamentDef],
		placement: int) -> int:
	var holder := GunAssembler.assemble(build, catalog, filaments, {"view_space": false})
	for slot in GunAssembler.placement_nodes(holder):
		if int(slot.get_meta(&"placement_index", -1)) == placement:
			return int(slot.get_meta(&"seat_partner_index", -1))
	return -1


## Receiver and barrel with an angled grip hanging under the barrel row: the
## smallest build where the grip is seated by a socket rather than by its cells.
func _grip_build() -> BuildDef:
	var build := BuildDef.new()
	build.grid_width = 14
	build.grid_height = 6
	build.add(&"receiver_basic", Vector2i(0, 2))
	build.add(&"barrel_9mm_short", Vector2i(3, 2))
	build.add(&"grip_angled", Vector2i(3, 1))
	return build


## --- catalogue -------------------------------------------------------------

func _header_count(rig: Node) -> int:
	var count := 0
	for child in rig._parts_box.get_children():
		if child is Label:
			count += 1
	return count


func _class_count(catalog: Array[PartDef]) -> int:
	var classes := {}
	for part in catalog:
		classes[part.part_class] = true
	return classes.size()


## Every part button must sit under the header of its own class, and the header
## must spell that class the way the bench does.
func _headers_match(rig: Node) -> bool:
	var label := ""
	for child in rig._parts_box.get_children():
		if child is Label:
			label = child.text.split("   ")[0]
		elif child is Button:
			var part := _part(rig._catalog, child.get_meta(&"part_id", &""))
			if part == null or PartColors.class_label(part.part_class) != label:
				return false
	return true


## The bench lists classes in enum order; the rig has to match it or the same
## catalogue reads in a different order in the two places.
func _headers_ascending(rig: Node) -> bool:
	var last := -1
	var names := PartDef.PartClass.keys()
	for child in rig._parts_box.get_children():
		if not child is Label:
			continue
		var label: String = child.text.split("   ")[0]
		var found := -1
		for i in names.size():
			if String(names[i]).capitalize() == label:
				found = i
				break
		if found < 0 or found <= last:
			return false
		last = found
	return true


func _sections_ordered(rig: Node) -> bool:
	var section: Array[PartDef] = []
	for child in rig._parts_box.get_children():
		if child is Label:
			if not _section_ordered(section):
				return false
			section = []
		elif child is Button:
			var part := _part(rig._catalog, child.get_meta(&"part_id", &""))
			if part != null:
				section.append(part)
	return _section_ordered(section)


## The bench's sort: smallest footprint first, then display name.
func _section_ordered(parts: Array[PartDef]) -> bool:
	for i in range(1, parts.size()):
		var a := parts[i - 1]
		var b := parts[i]
		if a.footprint.x != b.footprint.x:
			if a.footprint.x > b.footprint.x:
				return false
		elif a.footprint.y != b.footprint.y:
			if a.footprint.y > b.footprint.y:
				return false
		elif a.display_name > b.display_name:
			return false
	return true


func _part(catalog: Array[PartDef], id: StringName) -> PartDef:
	for part in catalog:
		if part != null and part.id == id:
			return part
	return null


func _load_parts() -> Array[PartDef]:
	var out: Array[PartDef] = []
	var files := DirAccess.get_files_at(PART_DIR)
	files.sort()
	for file in files:
		if not file.ends_with(".tres"):
			continue
		var part := load(PART_DIR + "/" + file) as PartDef
		if part != null:
			out.append(part)
	return out


func _load_filaments() -> Array[FilamentDef]:
	var out: Array[FilamentDef] = []
	var files := DirAccess.get_files_at(FILAMENT_DIR)
	files.sort()
	for file in files:
		if not file.ends_with(".tres"):
			continue
		var filament := load(FILAMENT_DIR + "/" + file) as FilamentDef
		if filament != null:
			out.append(filament)
	return out


## The tool itself: pick, drag, place, remove, save. Driven through its own
## methods, because a headless window drops synthetic mouse buttons.
func _check_rig() -> void:
	var scene := load(RIG_SCENE) as PackedScene
	if scene == null:
		_fail("rig", "scene did not load")
		return
	var rig := scene.instantiate()
	add_child(rig)
	if rig._slots.is_empty() or rig.build == null:
		_fail("rig", "nothing assembled on open")
		return
	_check("rig shows the whole build", rig._slots.size() == rig.build.placements.size(),
		"%d slots / %d placements" % [rig._slots.size(), rig.build.placements.size()])

	var mag_index := _slot_index(rig, &"feed_9mm_mag")
	var mag_part: PartDef = _part(rig._catalog, &"feed_9mm_mag")
	if mag_index < 0 or mag_part == null:
		_fail("rig pick", "no magazine in the starter build")
		return
	var point := _screen_point(rig, mag_index)
	_check("click picks the part under the cursor", rig._pick_slot(point) == mag_index,
		"picked %d, wanted %d" % [rig._pick_slot(point), mag_index])

	# Drag: the gesture must move the mesh by the pixel it was dragged, and land
	# as one undo step.
	var before := mag_part.visual_offset
	var before_box := _rig_slot_box(rig, mag_index)
	rig._select_index(mag_index)
	var cube_at_drag_start := _drawn_highlight_box(rig)
	rig._begin_drag(point)
	rig._drag_to(point + Vector2(0.0, -40.0))
	rig._end_drag()
	var dragged := mag_part.visual_offset - before
	_check("drag moves the offset", dragged.length() > 0.001,
		"%.1f mm" % (dragged.length() / MM))
	var after_box := _rig_slot_box(rig, _slot_index(rig, &"feed_9mm_mag"))
	_check("drag moves the rendered mesh",
		(after_box.get_center() - before_box.get_center()).distance_to(dragged) <= TOLERANCE_M,
		"wanted %.1f mm, moved %.1f mm" % [dragged.length() / MM,
			(after_box.get_center() - before_box.get_center()).length() / MM])
	# The gesture the user actually makes: the mesh follows the mouse, the box
	# stays on the part's cube the whole way.
	_check("drag leaves the box where it was",
		_drawn_highlight_box(rig).is_equal_approx(cube_at_drag_start),
		"box %s -> %s" % [cube_at_drag_start.get_center(),
			_drawn_highlight_box(rig).get_center()])
	rig._undo_step()
	_check("undo restores the whole drag", mag_part.visual_offset.is_equal_approx(before),
		"offset %s" % mag_part.visual_offset)

	# The orange box is the part's cube, not a box around its mesh. It has to stay
	# where the assembler seated the slot while the mesh is nudged inside it, or
	# there is nothing fixed to line the part up against. These read the line mesh
	# that is actually drawn, so a highlight that measures the part again fails.
	rig._select_index(mag_index)
	var cube := _drawn_highlight_box(rig)
	var mag_slot: Node3D = rig._slots[mag_index]
	var pad: float = rig.HIGHLIGHT_PAD
	var wanted_size := _cube_expected(mag_part, pad)
	_check("highlight box is the part's cell cube",
		rig._highlight.visible and cube.size.distance_to(wanted_size) <= TOLERANCE_M,
		"box %s, cube %s" % [cube.size, wanted_size])
	_check("highlight box sits on the part's seated slot",
		cube.get_center().distance_to(mag_slot.position) <= TOLERANCE_M,
		"box centre %s, slot %s" % [cube.get_center(), mag_slot.position])
	var mesh_before := _rig_slot_box(rig, mag_index)
	rig._nudge(0, 1.0, 5.0 * MM)
	var mesh_after := _rig_slot_box(rig, mag_index)
	var cube_after := _drawn_highlight_box(rig)
	_check("nudge moves the mesh inside the box",
		(mesh_after.get_center() - mesh_before.get_center()).length() > 4.0 * MM,
		"moved %.1f mm" % ((mesh_after.get_center() - mesh_before.get_center()).length() / MM))
	_check("highlight box holds still while the part is nudged",
		cube_after.is_equal_approx(cube),
		"box %s -> %s" % [cube.get_center(), cube_after.get_center()])
	rig._undo_step()
	# Selecting another part must re-bind the box. Every check above measures the
	# magazine, and a box stuck on it would still pass unless this one moves.
	var receiver_index := _slot_index(rig, &"receiver_basic")
	var receiver_part: PartDef = _part(rig._catalog, &"receiver_basic")
	if receiver_index < 0 or receiver_part == null:
		_fail("highlight follows the selection", "no receiver in the starter build")
	else:
		rig._select_index(receiver_index)
		var receiver_cube := _drawn_highlight_box(rig)
		var receiver_room := _cube_expected(receiver_part, pad)
		_check("highlight follows the selection",
			rig._highlight.visible \
				and receiver_cube.get_center().distance_to(
					rig._slots[receiver_index].position) <= TOLERANCE_M \
				and receiver_cube.size.distance_to(receiver_room) <= TOLERANCE_M,
			"box %s at %s, slot %s" % [receiver_cube.size, receiver_cube.get_center(),
				rig._slots[receiver_index].position])

	# Placement: the cell under the cursor is the cell the part lands in.
	var cell_point := _bed_point(rig, Vector2i(0, 0))
	var cell: Vector2i = rig._cell_at(cell_point)
	_check("bed cell under the cursor", cell == Vector2i(0, 0), "got %s" % cell)
	var count: int = rig.build.placements.size()
	var sight := _catalog_index(rig, &"sight_front")
	if sight >= 0:
		rig._arm_part(sight)
		rig._place_at(Vector2i(0, 0))
		_check("place adds the armed part", rig.build.placements.size() == count + 1,
			"%d -> %d" % [count, rig.build.placements.size()])
		_check("place lands in the clicked cell", rig.build.cell_at(count) == Vector2i(0, 0),
			"cell %s" % rig.build.cell_at(count))
		rig._remove_at_cell(Vector2i(0, 0))
		_check("right-click removes it", rig.build.placements.size() == count,
			"%d placements" % rig.build.placements.size())

	# Save round trip: write the magazine, then prove the rig re-read it from disk.
	var mag_placement := int(rig._slots[mag_index].get_meta(&"placement_index", -1))
	rig._select_placement(mag_placement)
	_restore_path = mag_part.resource_path
	if not _restore_path.is_empty() and _restore_bytes.is_empty():
		_restore_bytes = FileAccess.get_file_as_bytes(_restore_path)
	var before_object: PartDef = rig._selected_part()
	var target: Vector3 = before_object.visual_offset + Vector3(3.0 * MM, 0.0, 0.0)
	rig._author(before_object, "visual_offset", target)
	var cube_before_save := _drawn_highlight_box(rig)
	rig._save()
	var fresh: PartDef = rig._selected_part()
	_check("save reloads the part from disk", fresh != before_object,
		"object replaced" if fresh != before_object else "same object kept")
	_check("saved offset round-trips", fresh != null and fresh.visual_offset.is_equal_approx(target),
		"disk %.1f mm" % (fresh.visual_offset.x / MM if fresh != null else 0.0))
	# A save swaps the PartDef for a fresh object; the box has to keep describing
	# the same slot afterwards.
	_check("save reload leaves the box on the part",
		_drawn_highlight_box(rig).is_equal_approx(cube_before_save),
		"box %s -> %s" % [cube_before_save.get_center(),
			_drawn_highlight_box(rig).get_center()])
	# The catalogue has to read like the game's palette and show which parts are
	# finished, otherwise the rig cannot tell a saved part from an untouched one.
	_check("catalogue has one header per class", _header_count(rig) == _class_count(rig._catalog),
		"%d headers / %d classes" % [_header_count(rig), _class_count(rig._catalog)])
	_check("catalogue groups parts under their class header", _headers_match(rig),
		"section labels or grouping mismatch")
	_check("catalogue orders each section by footprint then name", _sections_ordered(rig),
		"a section is out of order")
	var mag_row: Button = rig._part_rows.get(&"feed_9mm_mag", null)
	_check("saving ticks the part in the catalogue",
		mag_row != null and mag_row.text.contains("✓"),
		mag_row.text if mag_row != null else "no row")
	_check("catalogue caption counts the saved parts",
		rig._parts_caption.text.ends_with("/%d saved" % rig._catalog.size()),
		rig._parts_caption.text)
	_check("catalogue sections run in class order", _headers_ascending(rig),
		"a section header is out of class order")
	# The three states the user reads: saved, stale-from-earlier, unsaved. Each
	# one has to survive the click that produces it.
	var saved_part: PartDef = rig._selected_part()
	mag_row = rig._part_rows.get(&"feed_9mm_mag", null)
	if saved_part != null and mag_row != null:
		rig._author(saved_part, "visual_offset", saved_part.visual_offset + Vector3(0.0, MM, 0.0))
		_check("editing a saved part shows the unsaved dot",
			mag_row.text.contains("•") and not mag_row.text.contains("✓"), mag_row.text)
		rig._select_placement(mag_placement)
		rig._revert()
		_check("revert clears the unsaved dot", not mag_row.text.contains("•"), mag_row.text)
	var scope_row: Button = rig._part_rows.get(&"scope_pack_1", null)
	_check("a part that arrived with an offset shows the tilde",
		scope_row != null and scope_row.text.contains("~"),
		scope_row.text if scope_row != null else "no row")

	# Placement undo: the snapshot is pushed before the reselect, and the reselect
	# used to clear the whole stack milliseconds later.
	var undo_count: int = rig.build.placements.size()
	rig._arm_part(sight)
	rig._place_at(Vector2i(2, 0))
	rig._undo_step()
	_check("undo removes the placed part", rig.build.placements.size() == undo_count,
		"%d placements after undo" % rig.build.placements.size())

	# Dirty state is per part: saving the magazine must not make a sight edit look
	# saved.
	var sight_part: PartDef = _part(rig._catalog, &"sight_front")
	if sight_part != null:
		rig._author(sight_part, "visual_offset", sight_part.visual_offset + Vector3(0.0, MM, 0.0))
		_check("dirty tracks only the edited part",
			rig._dirty_parts.has(&"sight_front") \
				and not rig._dirty_parts.has(&"feed_9mm_mag"),
			"dirty %s" % rig._dirty_parts.keys())

	# Mirror is the bench default, and a mirrored slot renders with scale.z = -1:
	# a world-space gesture has to be converted into the slot before it is saved,
	# or the part travels away from the cursor and stores an inverted depth.
	var mirror_build := BuildDef.new()
	mirror_build.grid_width = 14
	mirror_build.grid_height = 6
	mirror_build.add(&"receiver_basic", Vector2i(2, 2))
	mirror_build.add(&"feed_9mm_mag", Vector2i(3, 0), true)
	rig.build = mirror_build
	rig._selected = -1
	rig._rebuild(true)
	var mirrored_index := _slot_index(rig, &"feed_9mm_mag")
	if mirrored_index < 0:
		_fail("mirrored drag", "the mirrored magazine did not assemble")
	else:
		var mirrored_slot: Node3D = rig._slots[mirrored_index]
		_check("mirror fixture is mirrored", bool(mirrored_slot.get_meta(&"mirrored", false)),
			"scale %s" % mirrored_slot.scale)
		var before_point := _rig_slot_box(rig, mirrored_index).get_center()
		var start := _screen_point(rig, mirrored_index)
		var gesture := Vector2(40.0, -20.0)
		rig._select_index(mirrored_index)
		rig._begin_drag(start)
		var depth: float = rig._drag_depth
		var viewport: Vector2 = get_viewport().get_visible_rect().size
		var world_per_px := 2.0 * depth * tan(deg_to_rad(rig._camera.fov * 0.5)) \
			/ maxf(1.0, viewport.y)
		var basis: Basis = rig._camera.global_transform.basis
		var expected: Vector3 = (basis.x * gesture.x - basis.y * gesture.y) * world_per_px
		rig._drag_to(start + gesture)
		rig._end_drag()
		var after_point := _rig_slot_box(rig, _slot_index(rig, &"feed_9mm_mag")).get_center()
		_check("mirrored drag moves the mesh with the cursor",
			(after_point - before_point).distance_to(expected) <= TOLERANCE_M,
			"wanted %s, moved %s" % [expected, after_point - before_point])
		# PgUp must move a mirrored part the same way it moves an unmirrored one;
		# the slot's Z is inverted, so the key has to compensate.
		var before_z := _rig_slot_box(rig, mirrored_index).get_center().z
		rig._nudge(2, 1.0, 5.0 * MM)
		var after_z := _rig_slot_box(rig, mirrored_index).get_center().z
		_check("mirrored depth key moves the same way as unmirrored",
			after_z - before_z > 4.0 * MM, "world dz %.1f mm" % ((after_z - before_z) / MM))

	remove_child(rig)
	rig.free()


func _slot_index(rig: Node, part_id: StringName) -> int:
	for i in rig._slots.size():
		if StringName(rig._slots[i].get_meta(&"part_id", &"")) == part_id:
			return i
	return -1


func _catalog_index(rig: Node, part_id: StringName) -> int:
	for i in rig._catalog.size():
		if rig._catalog[i].id == part_id:
			return i
	return -1


## Screen point at the lower third of a part's box: still inside it, and away
## from a neighbour that shares its top edge.
func _screen_point(rig: Node, slot_index: int) -> Vector2:
	var box: AABB = rig._holder.transform * GunFit.visual_bounds(rig._slots[slot_index])
	var point := box.get_center() - Vector3(0.0, box.size.y * 0.3, 0.0)
	return rig._camera.unproject_position(point)


func _rig_slot_box(rig: Node, slot_index: int) -> AABB:
	if slot_index < 0:
		return AABB()
	return GunFit.visual_bounds(rig._slots[slot_index])


## The cube the rig should draw for a part: its room plus the line pad.
func _cube_expected(part: PartDef, pad: float) -> Vector3:
	return GunFit.part_room(part) + Vector3.ONE * (2.0 * pad)


## The selection cube as drawn: its bounds, read back from the line mesh.
func _drawn_highlight_box(rig: Node) -> AABB:
	var mesh: Mesh = rig._highlight.mesh
	if mesh == null or mesh.get_surface_count() == 0:
		return AABB()
	var arrays: Array = mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if points.is_empty():
		return AABB()
	var box := AABB(points[0], Vector3.ZERO)
	for point in points:
		box = box.expand(point)
	return box


## World point at the centre of a bed cell, in the rig's bed frame.
func _bed_point(rig: Node, cell: Vector2i) -> Vector2:
	var build: BuildDef = rig.build
	var at := Vector3(
		(-build.grid_width * 0.5 + cell.x + 0.5) * BuildDef.CELL_M,
		(-build.grid_height * 0.5 + cell.y + 0.5) * BuildDef.CELL_M,
		0.0)
	return rig._camera.unproject_position(rig._holder.position + at)


func _check(label: String, ok: bool, detail: String) -> void:
	checks += 1
	if ok:
		print("  PASS  %s  (%s)" % [label, detail])
		return
	failures += 1
	print("  FAIL  %s  (%s)" % [label, detail])


func _fail(label: String, detail: String) -> void:
	_check(label, false, detail)


func _finish() -> void:
	if not _restore_path.is_empty() and not _restore_bytes.is_empty():
		var file := FileAccess.open(_restore_path, FileAccess.WRITE)
		if file != null:
			file.store_buffer(_restore_bytes)
			file.close()
		print("  restored %s" % _restore_path.get_file())
	print("=== %d checks, %d failures ===" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
