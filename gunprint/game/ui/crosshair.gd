extends Control
## Crosshair widget. Spread is pushed in by the HUD from the weapon stats, so the
## reticle is honest about accuracy without the HUD knowing how to draw.

@export var color: Color = Color(0.95, 0.98, 1.0, 0.85)
@export var line_length: float = 6.0
@export var thickness: float = 2.0

var hit_flash := 0.0
var _spread := 6.0

## The HUD pushes spread every frame from the weapon; only a real change needs a
## repaint. Keeping that in the property means callers cannot forget it.
var spread: float:
	get:
		return _spread
	set(value):
		if is_equal_approx(_spread, value):
			return
		_spread = value
		queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Nothing animates until a hit confirms.
	set_process(false)


## Screen-space hit confirmation: four diagonal ticks that fade out.
func flash_hit() -> void:
	hit_flash = 1.0
	queue_redraw()
	set_process(true)


func _process(delta: float) -> void:
	hit_flash = maxf(0.0, hit_flash - delta * 4.5)
	queue_redraw()
	if hit_flash <= 0.0:
		set_process(false)


func _draw() -> void:
	var center := size * 0.5
	var gap := spread
	draw_line(center + Vector2(-gap - line_length, 0), center + Vector2(-gap, 0), color, thickness)
	draw_line(center + Vector2(gap, 0), center + Vector2(gap + line_length, 0), color, thickness)
	draw_line(center + Vector2(0, -gap - line_length), center + Vector2(0, -gap), color, thickness)
	draw_line(center + Vector2(0, gap), center + Vector2(0, gap + line_length), color, thickness)
	draw_circle(center, 1.6, color)
	if hit_flash > 0.0:
		var mark := Color(1.0, 0.86, 0.45, hit_flash)
		var inner := 5.0
		var outer := 10.0
		for direction in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_line(center + direction * inner, center + direction * outer, mark, 2.0)
