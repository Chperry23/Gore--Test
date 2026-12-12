extends AnimatedSprite3D
## A torch flame: one looping painted sprite sheet plus a slow breathe, so the
## light and the fire never sit perfectly still.

var _base_scale := Vector3.ONE
var _phase := 0.0


func _ready() -> void:
	_base_scale = scale
	_phase = randf() * TAU
	play(&"burn")


func _process(delta: float) -> void:
	_phase += delta * 5.5
	var breathe := 1.0 + sin(_phase) * 0.035 + sin(_phase * 2.3) * 0.02
	scale = _base_scale * breathe
