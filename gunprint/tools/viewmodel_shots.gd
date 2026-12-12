extends Node
## Captures the viewmodel at the current window resolution: normal pose, held
## muzzle flash, and mid-reload. Runtime test only; not shipped.

const OUT := "res://screenshots"
const GunTestFixtures := preload("res://tools/gun_test_fixtures.gd")
var main: Node


func _ready() -> void:
	main = (load("res://game/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await get_tree().process_frame
	main._start_run(20241130)
	await _frames(36)
	var weapon: Weapon = main.player.weapon
	weapon.magazine = 5
	await _frames(2)
	await _shot("viewmodel_pose")

	var flash: MuzzleFlash = weapon._muzzle_flash
	flash.duration = 0.6
	weapon.try_fire()
	await _shot("viewmodel_fire")
	flash.duration = 0.12
	flash.cancel()

	weapon.start_reload()
	await get_tree().create_timer(0.62).timeout
	await _shot("viewmodel_reload")
	await get_tree().create_timer(1.4).timeout

	# The stock only exists on the 12ga build; capture it in the hands too, not
	# just in the editor/bench previews.
	weapon.equip(GunTestFixtures.stocked_12ga(), GameState.catalog)
	await _frames(4)
	await _shot("viewmodel_stocked_12ga")

	main.queue_free()
	weapon = null
	flash = null
	await _frames(3)
	main = null
	get_tree().quit()


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var tag := "1080" if image.get_width() > 1500 else "720"
	var path := "%s/%s_%s.png" % [OUT, name, tag]
	var result := image.save_png(ProjectSettings.globalize_path(path))
	print("[viewmodel] %s -> %s (%s)" % [name, path, error_string(result)])
