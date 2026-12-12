class_name Interactable
extends Node3D
## Anything the player can press E on. Lives in the "interactable" group so the
## player can find it without a hardcoded list.

signal used(player)

const SCENE := preload("res://scenes/entities/interactable.tscn")


## Spawns the authored marker; set prompt_text before adding it.
static func spawn() -> Interactable:
	return SCENE.instantiate() as Interactable

@export var prompt_text: String = "Use"
@export var one_shot: bool = false
@export var disabled: bool = false

var _consumed := false


func _ready() -> void:
	add_to_group(&"interactable")


func interact(player: Node) -> void:
	if disabled or (_consumed and one_shot):
		return
	_consumed = true
	Sfx.play("ui_click", -10.0)
	emit_signal("used", player)


func consume() -> void:
	_consumed = true
	disabled = true
