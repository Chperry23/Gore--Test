extends Control
## The current print-bed canvas. It draws whatever build the bench hands it, and
## reports clicks as grid cells; all the rules stay in workbench.gd.
##
## It is a node in `scenes/ui/workbench.tscn`, so its rect and cell size are
## editor values, while the cells themselves are inherently a drawing.

@export var cell_px: float = 44.0
@export var grid_line: Color = Color(0.16, 0.19, 0.23)
@export var bed_color: Color = Color(0.06, 0.07, 0.09)
@export var ghost_color: Color = Color(0.4, 0.75, 1.0, 0.18)
@export var invalid_color: Color = Color(1.0, 0.25, 0.2, 0.9)

var bench: Node
var hover := Vector2i(-1, -1)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_exited.connect(_on_mouse_exited)


func _gui_input(event: InputEvent) -> void:
	if bench == null or bench.working == null:
		return
	if event is InputEventMouseMotion:
		var cell := _cell_at(event.position)
		if cell != hover:
			hover = cell
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		var cell := _cell_at(event.position)
		if cell.x < 0:
			return
		bench._cell_clicked(cell, event.button_index == MOUSE_BUTTON_RIGHT)
		accept_event()


## The bed is square-celled, so it rarely fills the whole column. Centre it: a
## bed pinned to the top-left of a tall panel reads as a layout hole under it.
func _bed_origin() -> Vector2:
	if bench == null or bench.working == null:
		return Vector2.ZERO
	var build: BuildDef = bench.working
	var bed := Vector2(build.grid_width * cell_px, build.grid_height * cell_px)
	return ((size - bed) * 0.5).floor()


## Leaving the bench must not leave a ghost cell frozen under the cursor.
func _on_mouse_exited() -> void:
	if hover.x < 0:
		return
	hover = Vector2i(-1, -1)
	queue_redraw()


func _draw() -> void:
	if bench == null or bench.working == null:
		return
	var build: BuildDef = bench.working
	draw_set_transform(_bed_origin())
	_draw_bed(build)
	_draw_ghost()
	_draw_parts(build)
	_draw_error_border(build)
	draw_set_transform(Vector2.ZERO)


func _draw_bed(build: BuildDef) -> void:
	var width := build.grid_width * cell_px
	var height := build.grid_height * cell_px
	draw_rect(Rect2(Vector2.ZERO, Vector2(width, height)), bed_color)
	for x in build.grid_width + 1:
		draw_line(Vector2(x * cell_px, 0), Vector2(x * cell_px, height), grid_line, 1.0)
	for y in build.grid_height + 1:
		draw_line(Vector2(0, y * cell_px), Vector2(width, y * cell_px), grid_line, 1.0)


func _draw_ghost() -> void:
	var selected: PartDef = bench.selected
	if hover.x < 0 or selected == null:
		return
	var ghost := _cell_rect(hover, selected.footprint)
	draw_rect(ghost, ghost_color)
	_draw_bond_faces(ghost, selected)


## Placed parts are looked up through GameState's id index, so a redraw does not
## rebuild the catalog map on every mouse move.
func _draw_parts(build: BuildDef) -> void:
	var font := get_theme_default_font()
	for i in build.placements.size():
		var part := GameState.part_by_id(build.part_id_at(i))
		if part == null:
			continue
		var box := _cell_rect(build.cell_at(i), part.footprint)
		var color := PartColors.of(part.part_class)
		draw_rect(box, Color(color.r, color.g, color.b, 0.55))
		draw_rect(box, color, false, 2.0)
		var mirrored := build.mirrored_at(i)
		if part.footprint.x >= 2:
			_draw_part_name(font, box, part)
			_draw_side(font, box, mirrored)
		else:
			_draw_compact_part_name(font, box, part, mirrored)


## The bed label is a short authored name, not a hard nine-character cut. It is
## shortened only when the cell is genuinely too narrow, so a 4x2 receiver can
## read "Standard Receiver" while a 1x1 part still gets a useful tag.
func _draw_part_name(font: Font, box: Rect2, part: PartDef) -> void:
	var label_width := maxf(0.0, box.size.x - 26.0)
	if label_width < 18.0:
		return
	var text := part.shot_label()
	# 11 px in this theme averages a little over six pixels per glyph; the cap is
	# deliberately conservative so the side badge never lands on the name.
	var max_chars := maxi(3, int(label_width / 6.4))
	if text.length() > max_chars:
		text = text.substr(0, maxi(1, max_chars - 1)).strip_edges() + "…"
	draw_string(font, box.position + Vector2(4, box.size.y * 0.5 + 4),
		text, HORIZONTAL_ALIGNMENT_LEFT, label_width, 11,
		Color(0.95, 0.97, 1.0))


## A 1x1 part has room for two glyphs, not a name plus a side badge. Combine the
## authored initial with the side badge: a left front sight reads FL and a right
## rear sight reads RR, so the cell still identifies both facts.
func _draw_compact_part_name(font: Font, box: Rect2, part: PartDef, mirrored: bool) -> void:
	var text := part.shot_label().strip_edges()
	if text.is_empty():
		return
	var compact := text.substr(0, 1) + side_badge_text(mirrored)
	draw_string(font, box.position + Vector2(0, box.size.y * 0.5 + 4),
		compact, HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 11,
		Color(0.95, 0.97, 1.0))


## C-05 mirrors a part across the gun's left/right depth axis. The profile cell
## must not move front-to-back, so the badge states the side instead of drawing
## a second, misleading footprint.
func side_badge_text(mirrored: bool) -> String:
	return "L" if mirrored else "R"


func _draw_side(font: Font, box: Rect2, mirrored: bool) -> void:
	var badge := Rect2(box.position + Vector2(box.size.x - 18, 2), Vector2(16, 16))
	draw_rect(badge, Color(0.03, 0.035, 0.045, 0.82))
	draw_string(font, badge.position + Vector2(0, 12), side_badge_text(mirrored),
		HORIZONTAL_ALIGNMENT_CENTER, badge.size.x, 11,
		Color(1.0, 0.82, 0.35) if mirrored else Color(0.58, 0.68, 0.78))


func _draw_error_border(build: BuildDef) -> void:
	if bench._errors.is_empty():
		return
	var bed := Rect2(Vector2.ZERO, Vector2(build.grid_width * cell_px,
		build.grid_height * cell_px))
	draw_rect(bed, invalid_color, false, 3.0)


## The ghost carries the part's bonding edges in its colour, so "it looks
## attached" and "it bonds" are the same thing before the click.
func _draw_bond_faces(box: Rect2, part: PartDef) -> void:
	var color := PartColors.of(part.part_class).lightened(0.3)
	if part.bonds_on(PartDef.UP):
		draw_line(box.position, Vector2(box.end.x, box.position.y), color, 3.0)
	if part.bonds_on(PartDef.DOWN):
		draw_line(Vector2(box.position.x, box.end.y), box.end, color, 3.0)
	if part.bonds_on(PartDef.LEFT):
		draw_line(box.position, Vector2(box.position.x, box.end.y), color, 3.0)
	if part.bonds_on(PartDef.RIGHT):
		draw_line(Vector2(box.end.x, box.position.y), box.end, color, 3.0)


func _cell_at(local: Vector2) -> Vector2i:
	var build: BuildDef = bench.working
	if build == null:
		return Vector2i(-1, -1)
	var pixel := local - _bed_origin()
	var cx := int(pixel.x / cell_px)
	var cy := build.grid_height - 1 - int(pixel.y / cell_px)
	if cx < 0 or cy < 0 or cx >= build.grid_width or cy >= build.grid_height:
		return Vector2i(-1, -1)
	return Vector2i(cx, cy)


func _cell_rect(cell: Vector2i, footprint: Vector2i) -> Rect2:
	var origin := Vector2(cell.x * cell_px, (bench.working.grid_height - cell.y - footprint.y) * cell_px)
	return Rect2(origin, Vector2(footprint.x * cell_px, footprint.y * cell_px))

