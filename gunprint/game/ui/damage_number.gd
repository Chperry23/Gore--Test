extends Label3D
## A short, readable number on the receiving end of a hit.
##
## The default is off: the satisfaction study is clear that feedback should be
## legible and earned, not a wall of numbers. Players can turn it on in Settings.

@export var lifetime := 0.65
@export var rise := 0.55
@export var normal_color := Color(1.0, 0.93, 0.74)
@export var kill_color := Color(1.0, 0.62, 0.22)
@export var normal_size := 42
@export var kill_size := 58


func _ready() -> void:
	add_to_group(&"damage_number")


func setup(amount: float, killed: bool) -> void:
	text = "%d" % int(round(amount))
	if killed:
		text += "  KILL"
	font_size = kill_size if killed else normal_size
	modulate = kill_color if killed else normal_color
	outline_modulate = Color(0, 0, 0, 0.92)
	scale = Vector3.ONE * (0.72 if killed else 0.9)
	var start := global_position
	var tween := create_tween().set_parallel(true)
	tween.tween_property(self, "global_position", start + Vector3(0, rise, 0), lifetime) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "modulate:a", 0.0, lifetime) \
		.set_ease(Tween.EASE_IN)
	tween.tween_property(self, "scale", Vector3.ONE, lifetime * 0.35) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.chain().tween_callback(queue_free)
