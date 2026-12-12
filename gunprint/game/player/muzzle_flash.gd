class_name MuzzleFlash
extends Sprite3D
## A four-frame muzzle flash drawn just ahead of the barrel. The CC0 sheet has
## been converted from white-on-black to RGBA, so a billboarded Sprite3D shows
## the flash without a custom material or depth artifacts.

@export var duration := 0.12

var _time := 0.0


func _ready() -> void:
	# The flash and its spill are transient; they must not enter SDFGI or the
	# volumetric fog volume. The direct light still reads on the barrel.
	GIContract.disable_dynamic(self)
	GIContract.configure_transient_light(get_node_or_null("Spill") as Light3D)
	visible = false
	set_process(false)


## Shows one random flash shape. Safe to spam at automatic-fire rates.
func pop() -> void:
	frame = randi() % hframes
	rotation_degrees.z = randf_range(-25.0, 25.0)
	scale = Vector3.ONE * randf_range(0.78, 1.12)
	visible = true
	_time = duration
	set_process(true)


## Hides immediately; used by deterministic screenshot runs so a held still
## cannot leak into later shots.
func cancel() -> void:
	visible = false
	_time = 0.0
	set_process(false)


func _process(delta: float) -> void:
	_time -= delta
	if _time <= 0.0:
		visible = false
		set_process(false)
