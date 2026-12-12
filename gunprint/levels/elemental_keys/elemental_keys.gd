extends Node
## Open this scene and press F6 (Run Current Scene) to play the Elemental Keys
## level straight away. It is the full game scene with the title skipped, so
## the HUD, pause menu, bench and shop all work as in a normal run.

const MAIN := preload("res://game/main.tscn")


func _ready() -> void:
	var game := MAIN.instantiate()
	game.set("autostart_elemental", true)
	add_child(game)
