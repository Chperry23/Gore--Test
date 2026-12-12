class_name FilamentPrinter
extends Node3D
## The central hub's filament printer, authored as scenes/props/printer.tscn.
##
## Geometry and collision live in the scene; this script only forwards the
## interaction and runs the idle print motion. The travel distances and speeds
## are exported so the station can be retuned without touching room geometry.

signal used(player)

## Metres the head travels either side of its rest position.
@export var head_travel := 0.2
## Seconds for one side of the head sweep.
@export var head_seconds := 1.6
## Metres the bed rises and falls around its rest position.
@export var bed_rise := 0.04
## Seconds for one side of the bed rise.
@export var bed_seconds := 1.1

@onready var _head: MeshInstance3D = $PrinterBody/Head
@onready var _bed: MeshInstance3D = $PrinterBody/Bed
@onready var _hum: AudioStreamPlayer3D = $Hum
@onready var _interactable: Interactable = $Interactable


func _ready() -> void:
	# Headless runs have no mixer. Starting the loop there still creates an
	# AudioStreamPlaybackWAV that the audio server never reclaims, and it was
	# reported as a leaked instance plus a still-referenced WAV at every exit.
	if AudioServer.get_driver_name() == "Dummy":
		_hum.stream = null
	else:
		# The imported WAV is a one-shot by default; the printer needs a bed
		# that never drops out while the player is standing at the bench.
		if _hum.stream is AudioStreamWAV:
			(_hum.stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
		_hum.play()
	_interactable.used.connect(_on_interactable_used)
	_start_motion()


func _exit_tree() -> void:
	# Stop the loop before the stream and node are torn down so the audio server
	# does not keep a playback alive past the scene.
	_hum.stop()
	_hum.stream = null


func _on_interactable_used(player: Node) -> void:
	used.emit(player)


func _start_motion() -> void:
	if head_travel > 0.0 and head_seconds > 0.0:
		var head_origin := _head.position
		var sweep := create_tween().set_loops()
		sweep.tween_property(_head, "position:x", head_origin.x + head_travel, head_seconds) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		sweep.tween_property(_head, "position:x", head_origin.x - head_travel, head_seconds) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	if bed_rise > 0.0 and bed_seconds > 0.0:
		var bed_origin := _bed.position
		var rise := create_tween().set_loops()
		rise.tween_property(_bed, "position:y", bed_origin.y + bed_rise, bed_seconds) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		rise.tween_property(_bed, "position:y", bed_origin.y - bed_rise, bed_seconds) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
