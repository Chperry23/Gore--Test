extends Node
## Windowed figure pass for the room and VFX work: three combat-room stills plus
## the blood still. The slide-dust still has its own measured pass in
## `tools/slide_dust_figure.gd`.
##
##   godot --path . res://tools/room_figure.tscn
##
## Writes `screenshots/26_rooms_0..2.png` and `25_blood.png` at the shipped
## 1920x1080 High/4x default. The room camera sits at the back of
## the room looking at the far wall and slightly up, which is the view that holds
## the ground plane, the walkway and the mezzanine in one frame.

const MAIN := preload("res://game/main.tscn")
const OUT := "res://screenshots"
const SHOTS := 3

var main: Node
var _guard := TestSaveGuard.new()


func _ready() -> void:
	_guard.backup()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	main = MAIN.instantiate()
	add_child(main)
	await get_tree().process_frame
	# Same capture contract as the visual pass: a real 1920x1080 framebuffer at
	# the shipped quality, not whatever the saved settings happen to be.
	GameState.settings["display_mode"] = "borderless"
	GameState.settings["resolution"] = "1920x1080"
	GameState.settings["quality"] = "high"
	GameState.settings["aa"] = "msaa4"
	DisplaySettings.apply(GameState.settings)
	await get_tree().process_frame
	main._start_run(20241130)
	await _frames(12)

	var dungeon: Dungeon = main.dungeon
	var cells: Array[Vector2i] = []
	for cell: Vector2i in dungeon.kind_of:
		if dungeon.kind_of[cell] == Room.Kind.COMBAT:
			cells.append(cell)
	cells.sort()
	var shot := 0
	for cell in cells:
		if shot >= SHOTS:
			break
		dungeon.enter_room(cell, 0)
		await _frames(10)
		var room: Room = dungeon.current_room
		if room == null:
			continue
		var origin := room.global_position
		# Look slightly down: the walkable tops are at 0.45-2.4 m and a level camera
		# hides the ground plane behind the viewmodel.
		main.player.teleport_to(
			origin + Vector3(room.shell.width * 0.5, 0.1, room.shell.depth - 3.0),
			origin + Vector3(room.shell.width * 0.5, 0.8, 3.0))
		await _frames(8)
		await _shot("26_rooms_%d" % shot)
		shot += 1

	if shot > 0:
		await _vfx_shots(dungeon.current_room)

	_guard.restore()
	get_tree().quit(0)


## The blood still uses the last room so the geometry and the spray are real
## production output rather than a test scene. The dust figure has its own
## measured pass in tools/slide_dust_figure.gd.
func _vfx_shots(room: Room) -> void:
	if room == null:
		return
	var origin := room.global_position
	var center := room.shell.width * 0.5
	main.player.teleport_to(origin + Vector3(center, 0.1, 10.0),
		origin + Vector3(center, 0.3, 4.0))
	await _frames(3)
	# Blood only: 24_slide_dust.png comes from the measured real-slide pass,
	# which would otherwise be overwritten by a staged emitter.
	Gore.spawn_blood(room, origin + Vector3(center + 1.6, 1.4, 7.4),
		Color(0.65, 0.06, 0.05), 24)
	await _frames(8)
	await _shot("25_blood")


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image.get_width() != 1920 or image.get_height() != 1080:
		push_error("[rooms] %s captured %s, expected 1920x1080" % [name, image.get_size()])
	var path := "%s/%s.png" % [OUT, name]
	var result := image.save_png(ProjectSettings.globalize_path(path))
	print("[rooms] %s -> %s (%s) %s" % [name, path, error_string(result), image.get_size()])


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame
