extends Node
var failures := 0
func _ok(cond: bool, label: String) -> void:
	if cond:
		print("PASS ", label)
	else:
		failures += 1
		print("FAIL ", label)
func _ready() -> void:
	var scene: PackedScene = load("res://scenes/props/printer.tscn")
	var p = scene.instantiate()
	# The station starts its own hum from _ready, never from scene autoplay: the
	# headless audio driver retains a playback past process exit, so the script
	# releases the stream instead of starting one there.
	var hum := p.get_node_or_null("Hum") as AudioStreamPlayer3D
	add_child(p)
	await get_tree().process_frame
	_ok(p.name == "Printer", "root is Printer")
	_ok(p.get_child_count() == 6, "root children: table, body, light, hum, collision, interactable")
	_ok(hum != null and hum.max_distance >= 8.0,
		"printer has a room hum with a room-sized falloff")
	if AudioServer.get_driver_name() == "Dummy":
		# The leak fix: with no mixer, the station must not retain the stream it
		# was handed by the scene, or the playback shows up at exit.
		_ok(hum != null and hum.stream == null and not hum.playing,
			"printer hum stays silent and releases its stream without an audio device")
	else:
		var looped := hum != null and hum.stream is AudioStreamWAV \
			and (hum.stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD
		_ok(hum != null and hum.playing, "printer hum starts with the station")
		_ok(looped, "printer hum loops instead of stopping after one pass")
	var table := p.get_node("Table") as MeshInstance3D
	_ok(table != null and table.mesh != null, "table mesh loaded")
	var body := p.get_node("Body") as StaticBody3D
	_ok(body != null and body.get_child_count() == 2, "two collision shapes")
	_ok((body.get_node("TableShape") as CollisionShape3D).shape.size == Vector3(1.65, 0.8, 1.05), "table collision size")
	_ok((body.get_node("PrinterShape") as CollisionShape3D).shape.size == Vector3(0.95, 1.3, 0.75), "printer collision size")
	var it: Interactable = p.get_node("Interactable")
	_ok(it.prompt_text == "Use the printer", "prompt text")
	var used := [false]
	p.used.connect(func(_player): used[0] = true)
	it.interact(null)
	_ok(used[0], "used signal forwarded")
	var head := p.get_node("PrinterBody/Head") as Node3D
	var bed := p.get_node("PrinterBody/Bed") as Node3D
	var hx := head.position.x
	var by := bed.position.y
	for i in 30:
		await get_tree().process_frame
	_ok(head.position.x != hx, "head sweeps")
	_ok(bed.position.y != by, "bed rises")
	print("printer check failures=", failures)
	p.free()
	# The audio server retires a stopped playback on its next mix; quitting in
	# the same frame keeps the WAV and its playback in ObjectDB at exit.
	for i in 8:
		await get_tree().process_frame
	get_tree().quit(0 if failures == 0 else 1)
