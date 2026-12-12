extends Control
## Run summary. Layout lives in `scenes/ui/end_screen.tscn`.

signal new_run_requested
signal menu_requested

var won := false
var stats := {}


func _ready() -> void:
	$AgainButton.pressed.connect(func() -> void: new_run_requested.emit())
	$MenuButton.pressed.connect(func() -> void: menu_requested.emit())


func show_result(won_run: bool, run_stats: Dictionary) -> void:
	won = won_run
	stats = run_stats
	$Title.text = "DUNGEON CLEARED" if won else "YOU DIED"
	$Title.add_theme_color_override("font_color",
		Color(0.5, 0.95, 0.7) if won else Color(0.95, 0.35, 0.3))
	$Seed.text = "seed %d" % GameState.seed_value
	$FloorsValue.text = "%d" % int(stats.get("floors", 0))
	$RoomsValue.text = "%d" % int(stats.get("rooms", 0))
	$KillsValue.text = "%d" % int(stats.get("kills", 0))
	$BlueprintsValue.text = "%d" % int(stats.get("blueprints", 0))
	$FilamentValue.text = "%d" % int(stats.get("filament", 0))
	var ascension := int(stats.get("ascension", 0))
	$Ascension.text = "ASCENSION %d   %s" % [ascension, String(stats.get("ascension_text", ""))] if ascension > 0 else ""
	visible = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
