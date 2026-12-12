extends Node
## Headless cases for the editor preview. The parent validator captures the
## dummy renderer's stderr; this scene prints a positive marker and exits
## non-zero when the build itself is invalid.
##
##   --starter       load the real workbench demo with the starter build
##   --no-filament   assemble through GunAssembler with an empty filament list
##   (default)       load the workbench demo with the stocked 12ga build

const GunTestFixtures := preload("res://tools/gun_test_fixtures.gd")


func _ready() -> void:
	var mode := "12ga"
	for arg in OS.get_cmdline_user_args():
		if arg == "--starter":
			mode = "starter"
		elif arg == "--no-filament":
			mode = "no-filament"
	match mode:
		"starter":
			await _run_starter()
		"no-filament":
			await _run_no_filament()
		_:
			await _run_12ga()


func _run_starter() -> void:
	await _run_bench(GunTestFixtures.starter_9mm(), "[headless-starter]")


func _run_12ga() -> void:
	await _run_bench(GunTestFixtures.stocked_12ga(), "[headless-12ga]")


func _run_bench(build: BuildDef, marker: String) -> void:
	var bench := (load("res://workbench/gun_workbench_demo.tscn") as PackedScene).instantiate() as GunWorkbench
	bench.build = build
	add_child(bench)
	await _frames(3)
	var errors := bench.errors()
	print("%s errors=%s" % [marker, str(errors)])
	bench.free()
	get_tree().quit(0 if errors.is_empty() else 1)


func _run_no_filament() -> void:
	var catalog := GunTestFixtures.catalog()
	var build := GunTestFixtures.starter_9mm()
	var gun := GunAssembler.assemble(build, catalog, [], {"view_space": false})
	add_child(gun)
	var camera := Camera3D.new()
	camera.position = Vector3(0.0, 0.0, 0.8)
	camera.current = true
	add_child(camera)
	var light := DirectionalLight3D.new()
	add_child(light)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	add_child(world)
	await _frames(3)
	var missing := _missing_overrides(gun)
	if missing > 0:
		print("[headless-no-filament] missing_overrides=%d" % missing)
		gun.free()
		get_tree().quit(1)
		return
	print("[headless-no-filament] ok")
	gun.free()
	get_tree().quit(0)


func _missing_overrides(node: Node) -> int:
	var missing := 0
	if node is MeshInstance3D:
		var instance := node as MeshInstance3D
		if instance.mesh != null and instance.material_override == null:
			missing += 1
	for child in node.get_children():
		missing += _missing_overrides(child)
	return missing


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame
