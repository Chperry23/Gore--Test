extends Control
## Pause overlay. Layout lives in `scenes/ui/pause_menu.tscn`.

signal resume_requested
signal settings_requested
signal quit_requested


func _ready() -> void:
	$ResumeButton.pressed.connect(func() -> void: resume_requested.emit())
	$SettingsButton.pressed.connect(func() -> void: settings_requested.emit())
	$QuitButton.pressed.connect(func() -> void: quit_requested.emit())
