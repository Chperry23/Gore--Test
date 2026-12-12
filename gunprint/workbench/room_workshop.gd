@tool
class_name RoomWorkshop
extends Node3D
## Build a room by hand in the Godot editor and save it as a RoomBlueprint.
##
## The shell is the production RoomShell, built from the same tuning resource and
## the same kit the game uses. Pieces dragged in from `workbench/room_kit/` are
## RoomKitPiece previews; **Save room blueprint** walks them in floor order and
## writes `data/room_blueprints/<id>.tres` in the existing schema.
##
## The generated shell and the piece previews are unowned nodes, so they never
## bake into this scene. Only the exports on this node and the placed pieces are
## saved.
##
## Doors are a preview choice: the dungeon derives real doorways from the floor
## plan, and the blueprint stores only the footprint and the layout. Size is
## authored because a hand-built room owns its footprint.
##
## See docs/11-editor-guide.md for the walkthrough.

const TUNING_PATH := "res://data/balance/room_tuning.tres"
const BLUEPRINT_DIR := "res://data/room_blueprints"
## Authored positions are rounded to 5 cm; smaller nudges are invisible at kit
## scale and would make the saved file noisy.
const ROUNDING := 0.05
const ZONE := 0
const PREVIEW_SEED := 20261204

@export_group("Room")
## File name for the saved blueprint. Letters, numbers, `-` and `_` only.
@export var blueprint_id := "my_room"
## Footprint in 2 m kit cells.
@export var size_cells := Vector2i(12, 9):
	set(value):
		size_cells = value
		_rebuild_soon()
## Doorway walls to preview. The dungeon still derives real doors from its floor
## plan; this only changes what you see while building.
@export var doors: Array[int] = [RoomTypes.Dir.NORTH]:
	set(value):
		doors = value
		_rebuild_soon()
## Allow replacing an existing file. Off by default so opening the workshop
## cannot overwrite `authored_example.tres` by accident.
@export var overwrite_existing := false

@export_tool_button("Rebuild room shell", "Reload") var action_rebuild = rebuild
@export_tool_button("Save room blueprint", "Save") var action_save = save_blueprint
@export_tool_button("Frame camera", "Camera3D") var action_frame = frame_camera

var shell: RoomShell


func _ready() -> void:
	rebuild()
	# Framing on load would dirty the scene in the editor; the camera node is
	# already placed for the default 24 x 18 m room, and the button reframes it.
	if not Engine.is_editor_hint():
		frame_camera()


func _rebuild_soon() -> void:
	if is_inside_tree():
		rebuild.call_deferred()


## Clears the unowned shell preview and builds it again from the current exports.
func rebuild() -> void:
	var preview := get_node_or_null("ShellPreview") as Node3D
	if preview == null:
		return
	for child in preview.get_children():
		preview.remove_child(child)
		child.free()
	var rules := load(TUNING_PATH) as RoomTuning
	if rules == null:
		push_error("[RoomWorkshop] missing %s" % TUNING_PATH)
		return
	shell = RoomShell.new(preview, rules, ZONE, size_cells, doors.duplicate(),
		PREVIEW_SEED)
	shell.build()


## Puts the scene camera at the back of the room looking in, the same view the
## figure pass uses. Reframing after a size change is why this is a button.
func frame_camera() -> void:
	var camera := get_node_or_null("Camera") as Camera3D
	if camera == null:
		return
	var rules := load(TUNING_PATH) as RoomTuning
	var cell := rules.cell_size if rules != null else 2.0
	var width := float(size_cells.x) * cell
	var depth := float(size_cells.y) * cell
	camera.position = Vector3(width * 0.5, 4.2, depth - 1.0)
	camera.look_at(Vector3(width * 0.5, 1.2, depth * 0.35), Vector3.UP)


## Bakes the placed pieces into a RoomBlueprint and writes it to
## `data/room_blueprints/<id>.tres`. Refuses while validate() reports an error, so
## a broken room cannot silently fall back to a procedural layout at runtime.
func save_blueprint() -> bool:
	var room_id := blueprint_id.strip_edges()
	if not _valid_id(room_id):
		push_error("[RoomWorkshop] blueprint id '%s' must use letters, numbers, '-' or '_'" % room_id)
		return false
	var path := "%s/%s.tres" % [BLUEPRINT_DIR, room_id]
	if FileAccess.file_exists(path) and not overwrite_existing:
		push_error("[RoomWorkshop] %s already exists; enable Overwrite existing to replace it" % path)
		return false
	var pieces := get_node_or_null("Pieces")
	if pieces == null:
		push_error("[RoomWorkshop] the scene is missing its Pieces node")
		return false
	var all_pieces := _pieces_under(self)
	var placed_pieces := _pieces_under(pieces)
	if all_pieces.size() != placed_pieces.size():
		push_error("[RoomWorkshop] move every kit piece into the Pieces node before saving (%d outside)" % (all_pieces.size() - placed_pieces.size()))
		return false
	var blueprint := _collect(room_id)
	var errors := blueprint.validate()
	if not errors.is_empty():
		for message in errors:
			push_error("[RoomWorkshop] " + message)
			print("[RoomWorkshop] ERROR: " + message)
		return false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(BLUEPRINT_DIR))
	var result := ResourceSaver.save(blueprint, path)
	if result != OK:
		push_error("[RoomWorkshop] could not save %s: %s" % [path, error_string(result)])
		return false
	print("[RoomWorkshop] saved %s (%d platforms, %d placements, %d spawns)" % [
		path, blueprint.platforms.size(), blueprint.placements.size(),
		blueprint.enemy_spawns.size()])
	return true


func _collect(room_id: String) -> RoomBlueprint:
	var blueprint := RoomBlueprint.new()
	blueprint.id = room_id
	blueprint.size_cells = size_cells
	var pieces := get_node_or_null("Pieces")
	if pieces != null:
		# Read every transform relative to the workshop, not Pieces: moving Pieces
		# is a normal scene-tree action and must move the saved room with the
		# preview. Folders inside Pieces still bake their own rotation/offset.
		_collect_pieces(pieces, blueprint, self)
	return blueprint


## Recurses through folders (and piece children) inside Pieces, so a grouped
## piece cannot disappear from the save. Every transform is read relative to
## Pieces, not to the immediate parent: moving or turning a folder must move
## the baked positions, yaw and ramp direction with it. A piece outside Pieces
## is refused in save_blueprint instead of being silently ignored.
func _collect_pieces(node: Node, blueprint: RoomBlueprint, root: Node3D) -> void:
	for child in node.get_children():
		if child is RoomKitPiece:
			_add_piece(child as RoomKitPiece, blueprint, root)
		_collect_pieces(child, blueprint, root)


func _add_piece(piece: RoomKitPiece, blueprint: RoomBlueprint, root: Node3D) -> void:
	var relative := root.global_transform.affine_inverse() * piece.global_transform
	var spot := relative.origin
	var position := Vector3(_round(spot.x), 0.0, _round(spot.z))
	var placement := Vector3(_round(spot.x), _round(spot.y), _round(spot.z))
	var yaw := _round(rad_to_deg(relative.basis.get_euler().y))
	match piece.kind:
		RoomKitPiece.Kind.SLAB, RoomKitPiece.Kind.DECK:
			blueprint.platforms.append({
				"kind": "slab" if piece.kind == RoomKitPiece.Kind.SLAB else "deck",
				"position": position,
				"size": Vector2(_round(piece.size.x), _round(piece.size.y)),
				"height": _round(piece.height),
			})
		RoomKitPiece.Kind.RAMP, RoomKitPiece.Kind.STAIR:
			# Local +Z is the ramp's up-slope, the same convention PlatformKit
			# uses, so the arrow the author sees is the baked direction.
			var forward := relative.basis.z
			blueprint.platforms.append({
				"kind": "ramp" if piece.kind == RoomKitPiece.Kind.RAMP else "stair",
				"position": position,
				"direction": Vector3(forward.x, 0.0, forward.z).normalized(),
				"size": Vector2(_round(piece.size.x), _round(piece.size.x)),
				"run": _round(piece.run),
				"height": _round(piece.height),
			})
		RoomKitPiece.Kind.PROP:
			blueprint.placements.append({
				"mesh": piece.model,
				"position": placement,
				"yaw": yaw,
			})
		RoomKitPiece.Kind.KAYKIT:
			blueprint.placements.append({
				"scene": piece.scene_id,
				"position": placement,
				"yaw": yaw,
			})
		RoomKitPiece.Kind.SPAWN:
			blueprint.enemy_spawns.append(Vector3(_round(spot.x), 0.2, _round(spot.z)))


func _pieces_under(node: Node) -> Array:
	var found := []
	for child in node.find_children("*", "Node3D", true, false):
		if child is RoomKitPiece:
			found.append(child)
	return found


static func _round(value: float) -> float:
	return snappedf(value, ROUNDING)


static func _valid_id(room_id: String) -> bool:
	if room_id.is_empty():
		return false
	const ALLOWED := "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"
	for character in room_id:
		if not ALLOWED.contains(character):
			return false
	return true
