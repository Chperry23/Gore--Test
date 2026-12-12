extends Control
## Map widget: draws the floor plan into its own rect, so the HUD scene owns the
## placement and the widget owns the drawing.

@export var cell_px: float = 12.0
@export var background: Color = Color(0.03, 0.035, 0.045, 0.72)
@export var border: Color = Color(0.24, 0.29, 0.35, 0.85)
@export var unvisited: Color = Color(0.16, 0.18, 0.22)
@export var visited: Color = Color(0.3, 0.34, 0.4)
@export var cleared: Color = Color(0.26, 0.4, 0.3)
@export var current: Color = Color(0.85, 0.92, 1.0)
@export var door_tick: Color = Color(0.95, 0.86, 0.5)
@export var arrival_tick: Color = Color(0.4, 0.95, 0.75)
## Half the length of a doorway mark, in pixels.
@export var door_tick_half: float = 2.5

var dungeon: Dungeon

## The map only changes when the floor, the visited/cleared sets, the current
## room or the arrival door changes. Remember those so a quiet frame does not
## repaint every cell; the control still processes, so it stays live.
var _last_plan_seed := -1
var _last_plan_depth := -1
var _last_visited := -1
var _last_cleared := -1
var _last_cell := Vector2i(-999, -999)
var _last_arrival := -99
var _last_room_id := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	if not visible or dungeon == null or dungeon.plan.is_empty():
		return
	if _map_changed():
		queue_redraw()


## True once per visible state change. Sizes are enough for the visited and
## cleared sets because cells are only ever added during a floor.
func _map_changed() -> bool:
	var seed_value := int(dungeon.plan.get("seed", 0))
	var plan_depth := int(dungeon.plan.get("depth", -1))
	var room_id := dungeon.current_room.get_instance_id() if dungeon.current_room != null else 0
	var changed := (
		seed_value != _last_plan_seed
		or plan_depth != _last_plan_depth
		or dungeon.visited.size() != _last_visited
		or dungeon.cleared.size() != _last_cleared
		or dungeon.current_cell != _last_cell
		or dungeon.arrival_direction != _last_arrival
		or room_id != _last_room_id)
	if not changed:
		return false
	_last_plan_seed = seed_value
	_last_plan_depth = plan_depth
	_last_visited = dungeon.visited.size()
	_last_cleared = dungeon.cleared.size()
	_last_cell = dungeon.current_cell
	_last_arrival = dungeon.arrival_direction
	_last_room_id = room_id
	return true


func _draw() -> void:
	if dungeon == null or dungeon.plan.is_empty():
		return
	var kinds: Dictionary = dungeon.plan.get("kinds", {})
	var width := FloorplanGenerator.GRID_W * cell_px
	var height := FloorplanGenerator.GRID_H * cell_px
	draw_rect(Rect2(-8, -8, width + 12, height + 12), background)
	draw_rect(Rect2(-8, -8, width + 12, height + 12), border, false, 1.0)
	for y in FloorplanGenerator.GRID_H:
		for x in FloorplanGenerator.GRID_W:
			var cell := Vector2i(x, y)
			if not kinds.has(cell):
				continue
			var rect := Rect2(x * cell_px, (FloorplanGenerator.GRID_H - 1 - y) * cell_px,
				cell_px - 2, cell_px - 2)
			draw_rect(rect, _cell_color(cell))
			if cell == dungeon.current_cell:
				# The doorways of the room you are in, so a gap on the wall in
				# front of you can be matched to an exit on the plan.
				_draw_doors(rect)
				continue
			var outline := _outline_color(cell, dungeon.kind_at(cell))
			if outline.a > 0.0:
				draw_rect(rect, outline, false, 1.0)


func _cell_color(cell: Vector2i) -> Color:
	if cell == dungeon.current_cell:
		return current
	if not dungeon.visited.has(cell):
		return unvisited
	return cleared if dungeon.cleared.has(cell) else visited


## The central hub holds the printer and the shop, so it is marked from the
## start. Standalone bench/shop roles keep their own colours for test rooms.
## Treasure and boss rooms only reveal their outline once visited.
func _outline_color(cell: Vector2i, kind: int) -> Color:
	if kind == Room.Kind.START or kind == Room.Kind.BENCH:
		return Color(0.35, 0.9, 1.0)
	if kind == Room.Kind.SHOP:
		return Color(1.0, 0.85, 0.35)
	if not dungeon.visited.has(cell):
		return Color(0, 0, 0, 0)
	if kind == Room.Kind.TREASURE or kind == Room.Kind.SECRET:
		return Color(0.8, 0.65, 1.0)
	if kind == Room.Kind.BOSS:
		return Color(1.0, 0.35, 0.3)
	return Color(0, 0, 0, 0)


## Marks each doorway on the current cell. The one the player came in through is
## tinted differently: that wall is the way back.
func _draw_doors(rect: Rect2) -> void:
	var room := dungeon.current_room
	if room == null:
		return
	var center := rect.position + rect.size * 0.5
	for direction in room.doors:
		var from := center
		var to := center
		match direction:
			Room.Dir.NORTH:
				from = Vector2(center.x - door_tick_half, rect.position.y)
				to = Vector2(center.x + door_tick_half, rect.position.y)
			Room.Dir.SOUTH:
				from = Vector2(center.x - door_tick_half, rect.end.y)
				to = Vector2(center.x + door_tick_half, rect.end.y)
			Room.Dir.WEST:
				from = Vector2(rect.position.x, center.y - door_tick_half)
				to = Vector2(rect.position.x, center.y + door_tick_half)
			Room.Dir.EAST:
				from = Vector2(rect.end.x, center.y - door_tick_half)
				to = Vector2(rect.end.x, center.y + door_tick_half)
		draw_line(from, to, arrival_tick if direction == dungeon.arrival_direction else door_tick, 2.0)
