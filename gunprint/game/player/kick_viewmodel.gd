class_name KickViewmodel
extends Node3D
## Authored first-person boot used by the player's kick.
##
## The animation is a Godot AnimationPlayer clip, not a code tween: a short
## wind-up, the boot entering the lower centre of the frame, an impact method
## track, then a retract. The player hides the gun while this plays and restores
## it when `finished` fires.
##
## The geometry is one CC0 leather work boot loaded by BootAsset. Source,
## licence and texture provenance are recorded in THIRD-PARTY.md.

signal impact
signal finished

@onready var _anim: AnimationPlayer = $AnimationPlayer
@onready var _fill: OmniLight3D = $Fill


func _ready() -> void:
	_anim.animation_finished.connect(_on_animation_finished)
	# The boot is a viewmodel: it receives GI but must never inject into SDFGI.
	GIContract.disable_dynamic(self)
	GIContract.configure_transient_light(_fill)
	hide()


## Starts the kick from its rest pose. The player owns cooldown and hit state;
## this node only owns the presentation.
func play_kick() -> void:
	show()
	_anim.stop()
	_anim.play(&"kick")


## Stops the clip without emitting `finished`, for death/controls-lock/teleport.
func cancel() -> void:
	_anim.stop()
	hide()


## Called by the animation method track at the strike frame.
func _on_animation_impact() -> void:
	impact.emit()


func _on_animation_finished(_animation_name: StringName) -> void:
	hide()
	finished.emit()
