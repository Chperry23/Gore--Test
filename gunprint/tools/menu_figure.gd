extends Node
## Title-screen figures. Boots the real main scene, then writes
## `screenshots/00_menu.png` and `screenshots/00b_settings.png` at 1920x1080.
##
##   godot --path . --resolution 1920x1080 res://tools/menu_figure.tscn
##
## Rerun it after any change to `scenes/ui/menu.tscn`, the glass shader or the
## title layout; the figures are the only pictures of that screen in the repo.

const MAIN := preload("res://game/main.tscn")


func _ready() -> void:
	await _frames(3)
	var main := MAIN.instantiate()
	add_child(main)
	await _frames(12)
	await _shot("00_menu")
	main.menu._toggle_settings()
	await _frames(4)
	await _shot("00b_settings")
	main.menu._toggle_settings()
	print("figures written")
	get_tree().quit(0)


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "res://screenshots/%s.png" % name
	print("%s %dx%d -> %s" % [name, image.get_width(), image.get_height(),
		error_string(image.save_png(ProjectSettings.globalize_path(path)))])


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame
