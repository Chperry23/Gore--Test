extends Node3D
## Renders the standalone editor demo through its own authored camera. This is
## the proof that the scene a designer opens is the scene in the screenshot,
## rather than a harness that supplies a camera the scene does not have.

const GunTestFixtures := preload("res://tools/gun_test_fixtures.gd")


func _ready() -> void:
	var bench := (load("res://workbench/gun_workbench_demo.tscn") as PackedScene).instantiate() as GunWorkbench
	add_child(bench)
	await _frames(3)
	await _shot("editor_workbench")

	# Prove the editor preview is no longer limited to the demo's four starter
	# parts: assemble a stocked 12ga build from the project catalog.
	var shotgun := GunTestFixtures.stocked_12ga()
	bench.build = shotgun
	await _frames(4)
	var shotgun_errors := bench.errors()
	print("[editor] 12ga errors: %s" % str(shotgun_errors))
	if not shotgun_errors.is_empty():
		get_tree().quit(1)
		return
	await _shot("editor_workbench_12ga")

	# The longest legal bed is 20x8. The demo camera must frame that too, not
	# only the 14x6 starter bed it was authored around.
	var long_build := GunTestFixtures.long_20x8()
	bench.build = long_build
	await _frames(4)
	var long_errors := bench.errors()
	print("[editor] 20x8 errors: %s" % str(long_errors))
	if not long_errors.is_empty():
		get_tree().quit(1)
		return
	await _shot("editor_workbench_20x8")
	bench.free()

	# The calibration scene is another authored editor surface: verify its own
	# camera shows the grid plus the AABB/scale report for a 3x2 receiver.
	var calibration := (load("res://workbench/part_calibration.tscn") as PackedScene).instantiate() as PartCalibration
	add_child(calibration)
	await _frames(3)
	await _shot("editor_calibration")
	calibration.free()
	await _frames(2)
	get_tree().quit()


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "res://screenshots/%s.png" % shot_name
	print("[editor] %s -> %s" % [path, error_string(image.save_png(ProjectSettings.globalize_path(path)))])


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame
