extends Node
## Headless check for the Elemental Keys level and the creature gore port.
##   godot --headless --path . res://tools/elemental_probe.tscn
## Starts the level, prints the key layout, then puts one of every creature in
## front of the player and shoots, kicks, slashes and blasts them, timing each
## gore step. Exits 0 when every check passes.

const MAIN := preload("res://game/main.tscn")
var _fail := 0


func _ready() -> void:
	var game := MAIN.instantiate()
	add_child(game)
	await _frames(5)
	game.call("start_elemental_run", 4242)
	await _frames(20)
	_check(ElementalRun.active, "level active")
	_check(ElementalRun.key_cells.size() == 3, "three key vaults (%d)" % ElementalRun.key_cells.size())
	var dungeon: Dungeon = game.get_node("World/Dungeon")
	print("zone %d floor %d boss %s rooms %d" % [GameState.zone_index(), GameState.floor_index,
		ElementalRun.boss_cell, dungeon.plan_cells().size()])
	for cell in ElementalRun.key_cells:
		print("  vault %s -> %s" % [cell, (ElementalRun.key_cells[cell] as ElementDef).key_name])
	var counts := {}
	for cell in ElementalRun.region:
		var def: ElementDef = ElementalRun.region[cell]
		counts[def.id if def != null else &"none"] = int(counts.get(def.id if def != null else &"none", 0)) + 1
	print("  regions ", counts)
	_check(not ElementalRun.may_enter(ElementalRun.boss_cell, null), "boss sealed without keys")

	var room := dungeon.current_room
	var player: Player = game.get("player")
	player.set_controls_locked(true)
	player.max_health = 999999.0
	player.health = 999999.0
	_dump_map(dungeon)
	# Clear whatever spawned so the gore targets are alone.
	for e in room.content.enemies.duplicate():
		if is_instance_valid(e):
			e.queue_free()
	room.content.enemies.clear()
	await _frames(3)

	var types := ["thrall", "brute", "archer", "sump", "boss_stone", "boss_crypt"]
	var elements := ElementDef.all()
	var i := 0
	for type in types:
		var ts := Time.get_ticks_usec()
		var enemy := Enemy.spawn()
		enemy.configure(type, 1, 0)
		enemy.element = elements[i % elements.size()]
		enemy.target = null
		var spot := player.global_position + Vector3(-4.5 + i * 1.8, 0, -4.0) - room.global_position
		enemy.position = Vector3(spot.x, 0.2, spot.z)
		room.add_child(enemy)
		i += 1
		print("  spawn %s %d us" % [type, Time.get_ticks_usec() - ts])
		await _frames(2)
		_check(enemy.gore_body != null, "%s has a gore body" % type)
		if enemy.gore_body == null:
			continue
		var body := enemy.gore_body
		var centre := enemy.global_position + Vector3(0, enemy._def.body_size.y * 0.5, 0)
		var from_player := (centre - player.global_position).normalized()
		var times := []
		for kind in [&"bullet", &"bullet", &"pellet", &"slash", &"blunt"]:
			var t0 := Time.get_ticks_usec()
			enemy.next_hit_kind = kind
			enemy.take_damage(0.5, centre, from_player)
			times.append(Time.get_ticks_usec() - t0)
		_check(body._wa.size() >= 3, "%s took wounds (%d)" % [type, body._wa.size()])
		_check(body._layers.size() > 0, "%s layers %d" % [type, body._layers.size()])
		# Tear a limb on purpose.
		var t1 := Time.get_ticks_usec()
		var limb: int = body._limb_roots.keys()[0] if not body._limb_roots.is_empty() else -1
		if limb >= 0:
			body.sever(limb, from_player)
		var sever_us := Time.get_ticks_usec() - t1
		if body._limb_roots.size() > 2:
			var t3 := Time.get_ticks_usec()
			body.sever(body._limb_roots.keys()[2], from_player)
			print("  second sever %d us" % (Time.get_ticks_usec() - t3))
		_check(limb < 0 or body._severed.has(limb), "%s severed %s" % [type, body._limb_roots.get(limb, "-")])
		print("  %s hits(us) %s sever %d us, anatomy %s, element %s, blood %s" % [type, times, sever_us,
			body._anatomy != null, enemy.element.id, body.blood_color.to_html(false)])
	await _frames(30)
	var lineup := player.global_position + Vector3(0, 0, -4.0)
	await _shot("1_wounded_lineup", lineup + Vector3(0.0, 1.6, 4.2), lineup + Vector3(0, 0.7, 0))
	await _shot("2_frog_sump_close", lineup + Vector3(-0.4, 1.4, 2.3), lineup + Vector3(-0.4, 0.8, 0))
	# Kill them: alternate an overkill burst and a normal death with a corpse.
	var k := 0
	for e in get_tree().get_nodes_in_group(&"__none"):
		pass
	for child in room.get_children():
		var e := child as Enemy
		if e == null or not e.is_alive():
			continue
		var c := e.global_position + Vector3(0, 0.8, 0)
		var t2 := Time.get_ticks_usec()
		if k % 2 == 0:
			e.next_hit_kind = &"blast"
			e.take_damage(e.health + e.max_health, c, Vector3.FORWARD)
		else:
			e.next_hit_kind = &"pellet"
			e.take_damage(e.health + 1.0, c, Vector3.FORWARD)
		print("  kill %s (%s) %d us burst=%s" % [e.type_id, "blast" if k % 2 == 0 else "pellet",
			Time.get_ticks_usec() - t2, e.gore_body.was_burst() if e.gore_body else false])
		k += 1
	await get_tree().create_timer(2.5).timeout
	for node in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi != null and mi.mesh != null:
			for si in mi.mesh.get_surface_count():
				if mi.get_active_material(si) == null:
					print("  no material: ", mi.get_path(), " surface ", si)
					break
	await _shot("3_after_kills", lineup + Vector3(0.0, 2.6, 4.5), lineup + Vector3(0, 0.0, 0))
	var fx := CreatureBlood.get_instance()
	print("  corpses %d gibs %d splats %d" % [fx._corpses.size(), fx._gibs.size(), fx._splat_used])
	_check(fx._corpses.size() >= 1, "a corpse was left")
	_check(fx._gibs.size() >= 3, "gibs flew")

	# Keys: claim all three, the seal opens.
	for def in ElementalRun.key_elements:
		ElementalRun.collect(def, player)
	_check(ElementalRun.has_all_keys(), "all keys claimed")
	_check(ElementalRun.may_enter(ElementalRun.boss_cell, null), "boss chamber opens")
	# Walk into the boss room and check the prismatic boss is there.
	dungeon.enter_room(ElementalRun.boss_cell, -1)
	await _frames(10)
	var boss_found := false
	for child in dungeon.current_room.get_children():
		if child is Boss:
			boss_found = true
			_check((child as Boss).element != null and (child as Boss).element.id == &"prismatic", "boss is prismatic")
	_check(boss_found, "boss spawned in the chamber")
	var boss_room := dungeon.current_room
	var c := boss_room.global_position + Vector3(boss_room.shell.width * 0.5, 0, boss_room.shell.depth * 0.5)
	await _shot("4_prismatic_boss", c + Vector3(0, 3.5, 7.5), c + Vector3(0, 1.2, 0))
	# A vault with its Keybearer.
	var vault: Vector2i = ElementalRun.key_cells.keys()[0]
	ElementalRun.collected.clear()
	dungeon.cleared.erase(vault)
	dungeon.enter_room(vault, -1)
	await _frames(20)
	var vr := dungeon.current_room
	var vc := vr.global_position + Vector3(vr.shell.width * 0.5, 0, vr.shell.depth * 0.5)
	for e in vr.content.enemies:
		if is_instance_valid(e) and e.has_meta(&"keybearer"):
			vc = e.global_position
			_check(true, "vault has a keybearer")
	await _shot("5_vault_keybearer", vc + Vector3(0, 2.8, 5.5), vc + Vector3(0, 1.0, 0))
	print("PROBE %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


func _shot(name: String, eye: Vector3, at: Vector3) -> void:
	var dir := OS.get_environment("PROBE_SHOTS")
	if dir == "" or DisplayServer.get_name() == "headless":
		return
	var cam := Camera3D.new()
	get_tree().root.add_child(cam)
	cam.global_position = eye
	cam.look_at(at, Vector3.UP)
	cam.fov = 70.0
	cam.make_current()
	await _frames(12)
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join(name + ".png"))
	print("  shot ", name)
	cam.queue_free()


## Writes the floor plan as JSON for tools/elemental_map.py to draw.
func _dump_map(dungeon: Dungeon) -> void:
	var dir := OS.get_environment("PROBE_SHOTS")
	if dir == "":
		return
	var cells := []
	for cell: Vector2i in dungeon.plan_cells():
		var region: ElementDef = ElementalRun.region.get(cell, null)
		var vault: ElementDef = ElementalRun.key_cells.get(cell, null)
		cells.append({"x": cell.x, "y": cell.y, "kind": dungeon.kind_at(cell),
			"region": String(region.id) if region else "", "vault": vault.key_name if vault else "",
			"vault_el": String(vault.id) if vault else "",
			"doors": dungeon.doors_for(cell)})
	var out := {"seed": GameState.seed_value, "zone": GameState.zone_index(), "start": [dungeon.hub_cell.x, dungeon.hub_cell.y],
		"boss": [ElementalRun.boss_cell.x, ElementalRun.boss_cell.y], "cells": cells}
	var f := FileAccess.open(dir.path_join("map.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(out))


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
	print(("  ok   " if ok else "  FAIL ") + what)


func _frames(n: int) -> void:
	for f in n:
		await get_tree().process_frame
