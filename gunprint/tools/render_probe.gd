extends Node
## 1920x1080 combat render probe used for the arena/quality budget.
##
##   godot --path . --resolution 1920x1080 res://tools/render_probe.tscn
##
## Builds controlled Stone combat rooms at 24x18, 32x24 and 40x30, freezes the
## fight, adds the renderer-plan stress set and measures 300 frames after a
## 30-frame warm-up. The 24x18 room sweeps all four quality presets; the larger
## rooms run High. VSync and the frame cap are disabled for the measurement, and
## the mode is printed with the result so a capped run cannot be mistaken for an
## uncapped one. This is deliberately separate from the screenshot pass.

const ROOM_SCENE := preload("res://scenes/dungeon/room.tscn")
const WARMUP := 30
const FRAMES := 300
const PRESETS := ["low", "medium", "high", "ultra"]
const DRAW_GIB_COUNT := 40
const ARENA_CELLS := {
	"24x18": Vector2i(12, 9),
	"32x24": Vector2i(16, 12),
	"40x30": Vector2i(20, 15),
}
var main: Node
var _guard := TestSaveGuard.new()
var _rooms: Array[Room] = []


func _ready() -> void:
	_guard.backup()
	main = (load("res://game/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await get_tree().process_frame
	GameState.settings["display_mode"] = "borderless"
	GameState.settings["resolution"] = "1920x1080"
	GameState.settings["quality"] = "high"
	GameState.settings["aa"] = "msaa4"
	DisplaySettings.apply(GameState.settings)
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("=== 1080p COMBAT RENDER PROBE ===")
	print("mode=uncapped vsync=%d max_fps=%d" % [
		DisplayServer.window_get_vsync_mode(), Engine.max_fps])
	main._start_run(20241130)
	for i in 45:
		await get_tree().process_frame
	# The generated dungeon is replaced by controlled probe rooms. Hide it so its
	# lights and geometry cannot contribute to the measurement.
	main.dungeon.visible = false
	main.dungeon.process_mode = Node.PROCESS_MODE_DISABLED
	if OS.get_cmdline_user_args().has("--draw-delta"):
		await _run_draw_delta()
		await _finish(0)
		return
	if OS.get_cmdline_user_args().has("--matrix"):
		await _run_matrix()
		await _finish(0)
		return

	var room := await _build_probe_room("24x18", 8, 1)
	if room == null:
		await _finish(1)
		return
	for quality in PRESETS:
		DisplaySettings.quality = quality
		DisplaySettings.apply_environment()
		for i in 60:
			await get_tree().process_frame
		var result := await _measure()
		_print_result("24x18 " + quality, room, 8, result)
		DisplaySettings.quality = "high"
		DisplaySettings.apply_environment()
	await _finish_room(room)

	var medium := await _build_probe_room("32x24", 8, 2)
	if medium == null:
		await _finish(1)
		return
	DisplaySettings.quality = "high"
	DisplaySettings.apply_environment()
	for i in 60:
		await get_tree().process_frame
	_print_result("32x24 high", medium, 8, await _measure())
	await _finish_room(medium)

	var large := await _build_probe_room("40x30", 16, 3)
	if large == null:
		await _finish(1)
		return
	DisplaySettings.quality = "high"
	DisplaySettings.apply_environment()
	for i in 60:
		await get_tree().process_frame
	_print_result("40x30 high", large, 16, await _measure())
	await _finish_room(large)

	DisplaySettings.quality = "high"
	DisplaySettings.apply_environment()
	await _finish(0)


## Phase-3 matrix. Each row is applied to the same settled 24x18 High room and
## measured after a fresh settle; the baseline is re-applied between rows, so a
## failed variant cannot leak into the next. These are engineering comparisons,
## not a replacement for the capture review.
func _run_matrix() -> void:
	var room := await _build_probe_room("24x18", 8, 1)
	if room == null:
		return
	var rows: Array[Dictionary] = [
		{"name": "baseline", "values": {}},
		{"name": "cascades4", "values": {"sdfgi_cascades": 4}},
		{"name": "max64", "values": {"sdfgi_max_distance": 64.0}},
		{"name": "cascade0_14", "values": {"sdfgi_cascade0_distance": 14.0}},
		{"name": "cell015", "values": {"sdfgi_min_cell_size": 0.15}},
		{"name": "y75", "values": {"sdfgi_y_scale": Environment.SDFGI_Y_SCALE_75_PERCENT}},
		{"name": "occlusion_off", "values": {"sdfgi_use_occlusion": false}},
		{"name": "half_res", "values": {"sdfgi_use_half_resolution": true}},
		{"name": "vol64", "values": {"volumetric_fog_length": 64.0}},
		{"name": "shadows4", "values": {}, "shadow4": true},
		{"name": "atlas8192", "values": {}, "atlas8192": true},
	]
	for row in rows:
		DisplaySettings.quality = "high"
		DisplaySettings.apply_environment()
		var env := get_viewport().world_3d.environment
		if env != null:
			for key in row["values"].keys():
				env.set(key, row["values"][key])
		if bool(row.get("shadow4", false)):
			var torches: Array[Light3D] = []
			for node in get_tree().get_nodes_in_group(DisplaySettings.LIGHT_GROUP):
				if node is Light3D \
						and str(node.get_meta(DisplaySettings.ROLE_META, "")) == "torch":
					torches.append(node as Light3D)
			for i in mini(2, torches.size()):
				torches[i].shadow_enabled = false
		if bool(row.get("atlas8192", false)):
			get_tree().root.positional_shadow_atlas_size = 8192
		for i in 60:
			await get_tree().process_frame
		var result := await _measure()
		print("matrix %-13s avg=%.3f p95=%.3f p99=%.3f ms draws=%.0f vram=%.1f MB" % [
			row["name"], result.avg, result.p95, result.p99,
			result.draw_calls, result.vram_mb])
	DisplaySettings.apply_environment()
	await _finish_room(room)


## Direct gore workload delta. The historical 510 baseline predates the gib
## coordinate correction, so the only defensible comparison is this room with
## the same pinned enemies and decals measured twice: 40 gibs present, then the
## exact same room with those gibs removed. The torch-post merge is re-measured
## on the gib-free room so its row is current, not a prior A/B.
func _run_draw_delta() -> void:
	var room := await _build_probe_room("24x18", 8, 1)
	if room == null:
		return
	DisplaySettings.quality = "high"
	DisplaySettings.apply_environment()
	for i in 60:
		await get_tree().process_frame
	var present := await _measure()
	_print_result("draw gibs present", room, 8, present)
	print("DRAW_DELTA present draws=%.0f objects=%.0f prims=%.0f" % [
		present.draw_calls, present.objects, present.primitives])
	_print_draw_dist("present", present)
	_set_prop_shadows(room, true)
	for i in 30:
		await get_tree().process_frame
	var prop_shadows := await _measure()
	_print_result("prop shadows on", room, 8, prop_shadows)
	print("DRAW_DELTA prop_shadows delta=%+.0f objects=%+.0f prims=%+.0f" % [
		prop_shadows.draw_calls - present.draw_calls,
		prop_shadows.objects - present.objects,
		prop_shadows.primitives - present.primitives])
	_set_prop_shadows(room, false)

	_set_gore_shadows(room, true)
	for i in 30:
		await get_tree().process_frame
	var gore_shadows := await _measure()
	_print_result("gore shadows on", room, 8, gore_shadows)
	print("DRAW_DELTA gore_shadows delta=%+.0f objects=%+.0f prims=%+.0f" % [
		gore_shadows.draw_calls - present.draw_calls,
		gore_shadows.objects - present.objects,
		gore_shadows.primitives - present.primitives])
	_set_gore_shadows(room, false)

	var split := _split_decals(room)
	if split != null:
		for i in 30:
			await get_tree().process_frame
		var split_decals := await _measure()
		_print_result("decals split", room, 8, split_decals)
		print("DRAW_DELTA decal_split merged=%.0f split=%.0f delta=%+.0f objects=%+.0f prims=%+.0f" % [
			present.draw_calls, split_decals.draw_calls, split_decals.draw_calls - present.draw_calls,
			split_decals.objects - present.objects, split_decals.primitives - present.primitives])
		split.queue_free()
		for i in 2:
			await get_tree().process_frame
		var batch := _find_decal_batch(room)
		if batch != null:
			batch.visible = true

	var decal := _find_decal_batch(room)
	if decal != null:
		decal.visible = false
		for i in 30:
			await get_tree().process_frame
		var no_decals := await _measure()
		_print_result("decals hidden", room, 8, no_decals)
		print("DRAW_DELTA decal_batch delta=%+.0f objects=%+.0f prims=%+.0f" % [
			present.draw_calls - no_decals.draw_calls,
			present.objects - no_decals.objects,
			present.primitives - no_decals.primitives])
		decal.visible = true

	_remove_gibs(room)
	for i in 60:
		await get_tree().process_frame
	var absent := await _measure()
	_print_result("draw gibs absent", room, 8, absent)
	print("DRAW_DELTA absent draws=%.0f objects=%.0f prims=%.0f" % [
		absent.draw_calls, absent.objects, absent.primitives])
	_print_draw_dist("absent", absent)
	print("DRAW_DELTA gib_contribution draws=%+.0f objects=%+.0f prims=%+.0f" % [
		present.draw_calls - absent.draw_calls,
		present.objects - absent.objects,
		present.primitives - absent.primitives])

	var merged := _merge_torch_posts(room)
	if merged != null:
		for i in 60:
			await get_tree().process_frame
		var torch := await _measure()
		_print_result("torch merge", room, 8, torch)
		print("TORCH_MERGE individual_draws=%.0f merged_draws=%.0f delta=%+.0f objects_delta=%+.0f" % [
			absent.draw_calls, torch.draw_calls, torch.draw_calls - absent.draw_calls,
			torch.objects - absent.objects])
	await _finish_room(room)


func _set_prop_shadows(room: Room, enabled: bool) -> void:
	for node in room.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if not _is_dressing_mesh(mesh):
			continue
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON \
			if enabled else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _is_dressing_mesh(mesh: MeshInstance3D) -> bool:
	var parent := mesh.get_parent()
	while parent != null and parent is Node3D:
		if parent.name == "Prop" or str(parent.name).contains("Banner"):
			return true
		if parent is Room:
			break
		parent = parent.get_parent()
	return false


func _set_gore_shadows(room: Room, enabled: bool) -> void:
	for gib in get_tree().get_nodes_in_group(&"gib"):
		if gib is RigidBody3D and gib.get_parent() == room:
			for child in gib.get_children():
				if child is MeshInstance3D:
					(child as MeshInstance3D).cast_shadow = (
						GeometryInstance3D.SHADOW_CASTING_SETTING_ON if enabled
						else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var decal := _find_decal_batch(room)
	if decal != null:
		decal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON \
			if enabled else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _find_decal_batch(room: Room) -> MeshInstance3D:
	for node in room.find_children("*", "MeshInstance3D", true, false):
		if node.name == "BloodDecals":
			return node as MeshInstance3D
	return null


## Reconstruct the pre-batching workload from the live records. Each decal is
## one quad node sharing the same simple material, matching the old 64-quad
## shape count; the merged batch is hidden for this measurement.
func _split_decals(room: Room) -> Node3D:
	var batch := _find_decal_batch(room)
	if batch == null:
		return null
	var records := Gore.decal_records_snapshot()
	if records.is_empty():
		return null
	var root := Node3D.new()
	root.name = "SplitBloodDecals"
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.3, 0.03, 0.02, 0.75)
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	for record in records:
		var mesh := MeshInstance3D.new()
		mesh.mesh = quad
		mesh.material_override = material
		mesh.transform = Transform3D(record["basis"], record["position"])
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mesh)
	room.add_child(root)
	GIContract.disable_dynamic(root)
	batch.visible = false
	return root


## The probe owns this workload, so the camera content must not depend on where
## the packer happened to scatter enemies. Four fixed columns keep every body
## inside the view at both 8 and 16 enemies.
func _pin_enemy_formation(room: Room) -> void:
	var enemies := room.content.enemies
	if enemies.is_empty():
		return
	var cols := 4
	var rows := ceili(float(enemies.size()) / float(cols))
	var spacing := 2.2
	var center := Vector3(room.shell.width * 0.5, 0.2, room.shell.depth * 0.5)
	for i in enemies.size():
		var col := i % cols
		var row := i / cols
		var enemy := enemies[i] as Node3D
		enemy.position = Vector3(
			center.x + (float(col) - float(cols - 1) * 0.5) * spacing,
			0.2,
			center.z + (float(row) - float(rows - 1) * 0.5) * spacing)
		enemy.rotation.y = PI
		enemy.visible = true


func _remove_gibs(room: Room) -> void:
	for gib in get_tree().get_nodes_in_group(&"gib"):
		if gib is Node and is_instance_valid(gib) and gib.get_parent() == room:
			gib.queue_free()


## Probe-only merge of the four equivalent torch posts. The shipped path keeps
## them as individual static meshes; this measurement decides whether the merge
## remains rejected or is a real draw win.
func _merge_torch_posts(room: Room) -> MeshInstance3D:
	var torch_mesh := DungeonKit.mesh("Torch")
	if torch_mesh == null:
		return null
	var posts: Array[MeshInstance3D] = []
	for node in room.find_children("*", "MeshInstance3D", true, false):
		if node is MeshInstance3D and (node as MeshInstance3D).mesh == torch_mesh:
			posts.append(node as MeshInstance3D)
	if posts.is_empty():
		return null
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var room_inv := room.global_transform.affine_inverse()
	for post in posts:
		var local := room_inv * post.global_transform
		for surface in post.mesh.get_surface_count():
			tool.append_from(post.mesh, surface, local)
		post.visible = false
	var merged := MeshInstance3D.new()
	merged.name = "MergedTorchPosts"
	merged.mesh = tool.commit()
	merged.material_override = posts[0].material_override
	merged.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	room.add_child(merged)
	return merged


func _build_probe_room(label: String, enemy_target: int, slot: int,
		with_gibs := true) -> Room:
	var room := ROOM_SCENE.instantiate() as Room
	room.kind = Room.Kind.COMBAT
	room.zone = 0
	room.depth = 1
	room.size_cells = ARENA_CELLS[label]
	room.doors = [Room.Dir.NORTH]
	room.player = main.player
	room.combat_enemy_base = enemy_target
	room.combat_enemy_step = 0
	room.combat_enemy_max = maxi(12, enemy_target)
	room.rng.seed = 20241130 + slot
	room.position = Vector3(1000.0 * slot, 0.0, 0.0)
	main.add_child(room)
	var t0 := Time.get_ticks_usec()
	room.build()
	var build_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	_rooms.append(room)
	room.set_physics_process(false)
	room.place_player(main.player, Room.Dir.NORTH)
	main.player.look_at(room.global_position + Vector3(room.shell.width * 0.5, 1.2,
		room.shell.depth * 0.5), Vector3.UP)
	main.player.weapon.visible = true

	var attempts := 0
	while room.content.enemies.size() < enemy_target and attempts < 32:
		var before := room.content.enemies.size()
		room.content.spawn_enemies(1)
		if room.content.enemies.size() == before:
			break
		attempts += 1
	for enemy in room.content.enemies:
		enemy.target = null
		enemy.set_physics_process(false)
		enemy.set_process(false)
	_pin_enemy_formation(room)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9911 + slot
	var center := room.global_position + Vector3(room.shell.width * 0.5, 0.8,
		room.shell.depth * 0.5)
	if with_gibs:
		for i in DRAW_GIB_COUNT:
			Gore.spawn_gibs(center + Vector3(rng.randf_range(-2.5, 2.5), 0.2,
				rng.randf_range(-2.5, 2.5)), Color(0.6, 0.08, 0.06), 1)
	for i in 64:
		Gore.add_decal(room, center + Vector3(rng.randf_range(-3.0, 3.0), 0.0,
			rng.randf_range(-3.0, 3.0)), Color(0.6, 0.05, 0.05))

	for gib in get_tree().get_nodes_in_group(&"gib"):
		if gib is RigidBody3D:
			(gib as RigidBody3D).freeze = true
	for i in 60:
		await get_tree().process_frame
	print("%s built %.2f ms, %d enemies, %d gibs, %d decals requested" % [
		label, build_ms, room.content.enemies.size(),
		get_tree().get_nodes_in_group(&"gib").size() if with_gibs else 0, 64])
	return room


func _finish_room(room: Room) -> void:
	room.visible = false
	room.process_mode = Node.PROCESS_MODE_DISABLED
	room.queue_free()
	_rooms.erase(room)
	await get_tree().process_frame


func _print_result(label: String, room: Room, requested_enemies: int, result: Dictionary) -> void:
	print("%-12s avg=%.3f p50=%.3f p95=%.3f p99=%.3f max=%.3f ms draws=%.0f objects=%.0f prims=%.0f vram=%.1f MB (%d/%d enemies)" % [
		label, result.avg, result.p50, result.p95, result.p99, result.max,
		result.draw_calls, result.objects, result.primitives, result.vram_mb,
		room.content.enemies.size(), requested_enemies])


func _print_draw_dist(label: String, result: Dictionary) -> void:
	print("DRAW_DIST %s median=%.0f p95=%.0f max=%.0f" % [
		label, result.draw_calls, result.draw_p95, result.draw_max])


func _measure() -> Dictionary:
	for i in WARMUP:
		await get_tree().process_frame
	var times := PackedFloat32Array()
	var draw_values := PackedFloat32Array()
	var object_values := PackedFloat32Array()
	var primitive_values := PackedFloat32Array()
	for i in FRAMES:
		var t0 := Time.get_ticks_usec()
		await get_tree().process_frame
		var t1 := Time.get_ticks_usec()
		times.append(float(t1 - t0) / 1000.0)
		# A single end-of-run monitor sample lands on one SDFGI/shadow phase
		# and changes with the frame. Accumulate every measured frame and publish
		# the median, which is the statistic that repeats exactly between runs.
		draw_values.append(Performance.get_monitor(
			Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		object_values.append(Performance.get_monitor(
			Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
		primitive_values.append(Performance.get_monitor(
			Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	var sorted := PackedFloat32Array(times)
	sorted.sort()
	var draws_sorted := PackedFloat32Array(draw_values)
	draws_sorted.sort()
	var objects_sorted := PackedFloat32Array(object_values)
	objects_sorted.sort()
	var primitives_sorted := PackedFloat32Array(primitive_values)
	primitives_sorted.sort()
	var mid := int(draws_sorted.size() * 0.50)
	var avg := 0.0
	for value in times:
		avg += value
	avg /= float(times.size())
	return {
		"avg": avg,
		"p50": sorted[clampi(int(sorted.size() * 0.50), 0, sorted.size() - 1)],
		"p95": sorted[clampi(int(sorted.size() * 0.95), 0, sorted.size() - 1)],
		"p99": sorted[clampi(int(sorted.size() * 0.99), 0, sorted.size() - 1)],
		"max": sorted[sorted.size() - 1],
		"draw_calls": draws_sorted[mid],
		"draw_p50": draws_sorted[int(draws_sorted.size() * 0.50)],
		"draw_p95": draws_sorted[clampi(int(draws_sorted.size() * 0.95), 0, draws_sorted.size() - 1)],
		"draw_max": draws_sorted[draws_sorted.size() - 1],
		"objects": objects_sorted[int(objects_sorted.size() * 0.50)],
		"primitives": primitives_sorted[int(primitives_sorted.size() * 0.50)],
		"vram_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
	}


func _finish(code: int) -> void:
	for room in _rooms:
		if is_instance_valid(room):
			room.queue_free()
	_rooms.clear()
	_guard.restore()
	if is_instance_valid(main):
		main.free()
	await get_tree().process_frame
	DungeonKit.clear_mesh_cache()
	DungeonMaterials.clear_cache()
	Enemy.clear_material_cache()
	EnemyModels.clear_scene_cache()
	get_tree().quit(code)
