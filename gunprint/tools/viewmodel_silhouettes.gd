extends Node
## Renders representative printed builds with the real authored arms, so the
## viewmodel silhouette and both hand anchors are checked on a pistol, shotgun
## and full-length rifle rather than on the old stat-selected whole-gun meshes.
## Runtime test only; not shipped.
##
##   godot --path . res://tools/viewmodel_silhouettes.tscn -- --no-capture

const OUT := "res://screenshots"
const CASES := [
	"starter", "compact", "shotgun", "drum", "long",
]

var main: Node


func _ready() -> void:
	main = (load("res://game/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await _frames(2)
	main._start_run(20241130)
	await _frames(24)
	var weapon: Weapon = main.player.weapon
	var parts: Node3D = weapon.get_node("Viewmodel/Parts")
	var arms: ViewmodelArms = weapon.get_node("Viewmodel/Arms")
	for id in CASES:
		var build := _build(id)
		if build == null:
			continue
		for child in parts.get_children():
			parts.remove_child(child)
			child.queue_free()
		var holder := GunAssembler.assemble(build, GameState.catalog, GameState.filaments)
		parts.add_child(holder)
		arms.set_anchors(holder.get_meta(&"grip"), holder.get_meta(&"foregrip"))
		await _frames(6)
		await _shot("silhouette_%s" % id)
	# Diagnostic: the same starter with the authored arms hidden, so an
	# occluded barrel is obvious instead of being mistaken for a missing part.
	arms.visible = false
	for child in parts.get_children():
		parts.remove_child(child)
		child.queue_free()
	var bare := GunAssembler.assemble(GameState.build, GameState.catalog, GameState.filaments)
	parts.add_child(bare)
	await _frames(4)
	await _shot("silhouette_noarms")
	arms.visible = true
	main.queue_free()
	await _frames(3)
	get_tree().quit()


func _build(id: String) -> BuildDef:
	var build := BuildDef.new()
	build.display_name = id.capitalize()
	match id:
		"starter":
			build = GameState.build.duplicate(true)
		"compact":
			build.add(&"receiver_compact", Vector2i(0, 2), false, &"pla_basic")
			build.add(&"fire_control_match", Vector2i(0, 1), false, &"pla_basic")
			build.add(&"feed_9mm_mag", Vector2i(1, 0), false, &"pc_hightemp")
			build.add(&"barrel_9mm_short", Vector2i(2, 2), false, &"pc_hightemp")
			build.add(&"muzzle_comp", Vector2i(5, 2), false, &"pc_hightemp")
		"shotgun":
			build.add(&"stock_brace", Vector2i(1, 2), false, &"pla_basic")
			build.add(&"receiver_basic", Vector2i(3, 2), false, &"pla_basic")
			build.add(&"fire_control_auto", Vector2i(3, 1), false, &"pla_basic")
			build.add(&"feed_12ga", Vector2i(4, 0), false, &"pc_hightemp")
			build.add(&"barrel_12ga", Vector2i(6, 2), false, &"pc_hightemp")
			build.add(&"muzzle_comp", Vector2i(9, 2), false, &"pc_hightemp")
		"drum":
			build.grid_width = 16
			build.add(&"receiver_compact", Vector2i(1, 2), false, &"pla_basic")
			build.add(&"fire_control_auto", Vector2i(1, 1), false, &"pla_basic")
			build.add(&"feed_9mm_drum", Vector2i(2, 0), false, &"pc_hightemp")
			build.add(&"barrel_9mm_short", Vector2i(3, 2), false, &"pc_hightemp")
			build.add(&"optic_ring", Vector2i(1, 4), false, &"pc_hightemp")
		"long":
			build.grid_width = 20
			build.grid_height = 8
			build.add(&"receiver_basic", Vector2i(3, 4), true, &"pla_basic")
			build.add(&"fire_control_auto", Vector2i(3, 3), true, &"pla_basic")
			build.add(&"feed_9mm_drum", Vector2i(4, 2), true, &"pc_hightemp")
			build.add(&"barrel_9mm_long", Vector2i(6, 4), true, &"pc_hightemp")
			build.add(&"handguard_long", Vector2i(11, 4), true, &"pla_basic")
			build.add(&"stock_brace", Vector2i(1, 4), true, &"pla_basic")
			build.add(&"optic_ring", Vector2i(3, 6), false, &"pc_hightemp")
		_:
			return null
	return build


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s_720.png" % [OUT, name]
	var result := image.save_png(ProjectSettings.globalize_path(path))
	print("[silhouette] %s -> %s (%s)" % [name, path, error_string(result)])
