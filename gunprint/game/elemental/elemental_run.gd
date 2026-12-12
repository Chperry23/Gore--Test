class_name ElementalRun
extends RefCounted
## The Elemental Keys level. One procedural floor, new every run:
##
##   * every combat room belongs to an elemental region (fire, frost, storm,
##     venom): its creatures carry that buff, its light and air take the colour
##   * three rooms, spread as far apart as the plan allows, are key vaults. A
##     larger Keybearer guards each one and drops its key when it dies
##   * the boss chamber is sealed until all three keys are carried to it; the
##     seal on its door shows which keys are still missing
##   * the boss is prismatic, cycling through every element, and killing it wins
##
## State is static because a run has exactly one floor of it; Main resets it
## when a run starts.

signal changed

const ROOM_TARGET := 14
const ELEMENT_SHARE := 0.8
const KEYBEARER_SCALE := 1.4
const KEYBEARER_HEALTH := 3.0
const SPRITE_SHADER := preload("res://game/elemental/glow_sprite.gdshader")

static var active := false
static var events := ElementalRun.new()
static var key_elements: Array[ElementDef] = []
## cell -> ElementDef for the three key vaults.
static var key_cells := {}
## cell -> ElementDef, the region each combat room belongs to.
static var region := {}
static var collected: Array[StringName] = []
static var boss_cell := Vector2i(-999, -999)
static var current_cell := Vector2i(-999, -999)
static var _rng := RandomNumberGenerator.new()
static var _keybearer_pending := false
static var _sprite_materials := {}


static func start() -> void:
	active = true
	collected.clear()
	key_cells.clear()
	region.clear()
	key_elements.clear()
	events.changed.emit()


static func stop() -> void:
	active = false
	collected.clear()
	key_cells.clear()
	region.clear()
	events.changed.emit()


static func keys_needed() -> int:
	return key_cells.size()


static func has_all_keys() -> bool:
	return key_cells.size() > 0 and collected.size() >= key_cells.size()


static func has_key(def: ElementDef) -> bool:
	return def != null and collected.has(def.id)


## Called by Dungeon right after the plan is generated.
static func setup_floor(plan: Dictionary, seed_value: int) -> void:
	_rng.seed = seed_value ^ 0x5E1E
	key_cells.clear()
	region.clear()
	boss_cell = plan.get("boss", Vector2i(-999, -999))
	var kinds: Dictionary = plan.get("kinds", {})
	var distances: Dictionary = plan.get("distances", {})
	var start_cell: Vector2i = plan.get("start", Vector2i.ZERO)
	var combat: Array[Vector2i] = []
	for cell: Vector2i in kinds.keys():
		var k := int(kinds[cell])
		if cell == start_cell or cell == boss_cell:
			continue
		if k == FloorplanGenerator.Kind.ROOM or k == FloorplanGenerator.Kind.SHOP:
			combat.append(cell)
	combat.sort()
	# Guarded keys: authored models first, shuffled so their vaults move every
	# run. Any element left over becomes a wild region with no key.
	var guarded := ElementDef.guarded_elements()
	var pool: Array[ElementDef] = []
	for i in mini(3, guarded.size()):
		pool.append(guarded[i])
	for i in range(pool.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp := pool[i]
		pool[i] = pool[j]
		pool[j] = tmp
	key_elements.clear()
	key_elements.append_array(pool)
	for def in guarded:
		if not pool.has(def):
			pool.append(def)
	# Spread the vaults: the first is the farthest room from the start, each
	# next one maximises its distance to the start and to the vaults chosen.
	var chosen: Array[Vector2i] = []
	for def in key_elements:
		var best := Vector2i(-999, -999)
		var best_score := -INF
		for cell in combat:
			if chosen.has(cell) or _adjacent(cell, boss_cell) and combat.size() > 5:
				continue
			var score := float(distances.get(cell, 0)) * 1.0
			for other in chosen:
				score += float(absi(cell.x - other.x) + absi(cell.y - other.y)) * 1.5
			score += _rng.randf() * 0.9
			if score > best_score:
				best_score = score
				best = cell
		if best.x == -999:
			break
		chosen.append(best)
		key_cells[best] = def
	# Every combat room belongs to the nearest vault's element; the fourth
	# element, not guarding a key, shows up as a wild region.
	var wild: ElementDef = pool[3] if pool.size() > 3 else null
	for cell in combat:
		var nearest: ElementDef = null
		var nearest_d := 99999
		for vault: Vector2i in key_cells.keys():
			var d := absi(cell.x - vault.x) + absi(cell.y - vault.y)
			if d < nearest_d:
				nearest_d = d
				nearest = key_cells[vault]
		if wild != null and nearest_d >= 2 and _rng.randf() < 0.3:
			nearest = wild
		region[cell] = nearest
	events.changed.emit()


static func _adjacent(a: Vector2i, b: Vector2i) -> bool:
	return absi(a.x - b.x) + absi(a.y - b.y) == 1


## Before a room builds, so its spawns know where they are.
static func enter_cell(cell: Vector2i, starts_cleared: bool) -> void:
	current_cell = cell
	_keybearer_pending = key_cells.has(cell) and not has_key(key_cells[cell]) and not starts_cleared


static func element_for_room(cell: Vector2i) -> ElementDef:
	if key_cells.has(cell):
		return key_cells[cell]
	return region.get(cell, null)


## RoomContent calls this for every enemy before it enters the tree.
static func prepare_enemy(enemy: Enemy) -> void:
	if not active:
		return
	var home := element_for_room(current_cell)
	var def: ElementDef = home
	if def == null or _rng.randf() > ELEMENT_SHARE:
		var all := ElementDef.key_elements()
		def = all[_rng.randi_range(0, all.size() - 1)] if not all.is_empty() else null
	if _keybearer_pending and home != null:
		def = home
		enemy.set_meta(&"keybearer", home)
		_keybearer_pending = false
	_apply_element(enemy, def)


static func prepare_boss(boss: Enemy) -> void:
	if not active:
		return
	var prism := ElementDef.by_id(&"prismatic")
	if prism != null:
		_apply_element(boss, prism)


static func _apply_element(enemy: Enemy, def: ElementDef) -> void:
	if def == null:
		return
	enemy.element = def
	var scale := def.health_scale
	if enemy.has_meta(&"keybearer"):
		scale *= KEYBEARER_HEALTH
	enemy.max_health *= scale
	enemy.health = enemy.max_health
	enemy.speed *= def.speed_scale
	enemy.damage *= def.damage_scale


## After the enemy is in the tree: grow the Keybearer and hang its key over it.
static func finish_enemy(enemy: Enemy) -> void:
	if not enemy.has_meta(&"keybearer"):
		return
	var def: ElementDef = enemy.get_meta(&"keybearer")
	var visual := enemy.get_node_or_null("Visual") as Node3D
	if visual != null:
		visual.scale *= KEYBEARER_SCALE
	var shape := enemy.get_node_or_null("Collision") as CollisionShape3D
	var top := 2.0
	if shape != null and shape.shape is CapsuleShape3D:
		var cap := (shape.shape as CapsuleShape3D).duplicate() as CapsuleShape3D
		cap.radius *= KEYBEARER_SCALE
		cap.height *= KEYBEARER_SCALE
		shape.shape = cap
		shape.position *= KEYBEARER_SCALE
		top = shape.position.y + cap.height * 0.5
	var key := KeyPickup.make_model(def)
	key.name = "CarriedKey"
	key.position = Vector3(0, top + 0.7, 0)
	key.scale = Vector3.ONE * 0.75
	enemy.add_child(key)
	var tag := Label3D.new()
	tag.text = "KEYBEARER · %s" % def.display_name.to_upper()
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.font_size = 26
	tag.outline_size = 8
	tag.modulate = def.glow_color.lightened(0.3)
	tag.position = Vector3(0, top + 1.35, 0)
	enemy.add_child(tag)
	enemy.died.connect(func(_e: Node3D, at: Vector3) -> void: _drop_key(enemy, def, at))
	Sfx.play("boss_roar", -10.0, 1.4)


static func _drop_key(enemy: Enemy, def: ElementDef, at: Vector3) -> void:
	var room := enemy.get_parent() as Node3D
	if room == null:
		return
	var pickup := KeyPickup.spawn(def)
	room.add_child(pickup)
	pickup.global_position = at + Vector3.UP * 1.0
	pickup.target = enemy.target


## A cleared vault whose key was left on the floor gives it back on revisit.
static func on_room_built(room: Room, cell: Vector2i) -> void:
	if not active:
		return
	var def := element_for_room(cell)
	if def != null and room.kind == Room.Kind.COMBAT:
		_dress_room(room, def, key_cells.has(cell))
	if key_cells.has(cell) and room.starts_cleared and not has_key(key_cells[cell]):
		var pickup := KeyPickup.spawn(key_cells[cell])
		room.add_child(pickup)
		pickup.position = Vector3(room.shell.width * 0.5, 1.2, room.shell.depth * 0.5)
		pickup.target = room.player
	# Seal every doorway that leads into the boss chamber.
	if room.kind != Room.Kind.BOSS:
		for direction in room.doors:
			if cell + Dungeon.DIRS[direction] == boss_cell:
				var seal := BossSeal.new()
				room.add_child(seal)
				seal.setup(room.shell.door_center(direction), room.shell.door_axis(direction))


static func _dress_room(room: Room, def: ElementDef, vault: bool) -> void:
	var w := room.shell.width
	var d := room.shell.depth
	var light := OmniLight3D.new()
	light.name = "ElementLight"
	light.light_color = def.light_color
	light.light_energy = 2.6 if vault else 1.4
	light.omni_range = maxf(w, d) * 0.75
	light.position = Vector3(w * 0.5, 3.2, d * 0.5)
	room.add_child(light)
	# Drifting motes across the whole room: embers, snow, sparks or spores.
	var motes := GPUParticles3D.new()
	motes.name = "ElementMotes"
	motes.amount = 90 if vault else 50
	motes.lifetime = 6.0
	motes.preprocess = 4.0
	motes.visibility_aabb = AABB(Vector3(-w, -2, -d), Vector3(w * 2, 10, d * 2))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(w * 0.45, 1.6, d * 0.45)
	pm.direction = Vector3(0, signf(def.particle_gravity) if def.particle_gravity != 0.0 else 1.0, 0)
	pm.spread = 60.0
	pm.initial_velocity_min = 0.1
	pm.initial_velocity_max = 0.5 + def.particle_speed * 0.2
	pm.gravity = Vector3(0, def.particle_gravity * 0.25, 0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	var ramp := Gradient.new()
	ramp.set_color(0, Color(def.particle_color, 0.0))
	ramp.add_point(0.2, Color(def.particle_color, 0.9))
	ramp.set_color(ramp.get_point_count() - 1, Color(def.particle_color, 0.0))
	var tex := GradientTexture1D.new()
	tex.gradient = ramp
	pm.color_ramp = tex
	motes.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * def.particle_size * 0.8
	quad.material = glow_sprite_material(def.particle_texture)
	motes.draw_pass_1 = quad
	motes.position = Vector3(w * 0.5, 2.0, d * 0.5)
	room.add_child(motes)
	if vault:
		# The vault's altar: a ring of light on the floor in the key's colour.
		var ring := MeshInstance3D.new()
		ring.name = "VaultRing"
		var torus := TorusMesh.new()
		torus.inner_radius = 2.2
		torus.outer_radius = 2.45
		ring.mesh = torus
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = def.glow_color
		mat.emission_enabled = true
		mat.emission = def.glow_color
		mat.emission_energy_multiplier = 3.0
		ring.material_override = mat
		ring.scale = Vector3(1, 0.05, 1)
		ring.position = Vector3(w * 0.5, 0.05, d * 0.5)
		room.add_child(ring)


static func collect(def: ElementDef, player: Node) -> void:
	if def == null or collected.has(def.id):
		return
	collected.append(def.id)
	Sfx.play("print_done", -2.0, 1.2)
	if player != null and player.has_signal("notice"):
		if has_all_keys():
			player.emit_signal("notice", "%s claimed — all keys found! The boss chamber is open" % def.key_name)
		else:
			player.emit_signal("notice", "%s claimed (%d/%d)" % [def.key_name, collected.size(), keys_needed()])
	events.changed.emit()


## Door gate: true when the player may walk into `target`.
static func may_enter(target: Vector2i, player: Node) -> bool:
	if not active or target != boss_cell or has_all_keys():
		return true
	if player != null:
		var missing: Array[String] = []
		for def in key_elements:
			if not has_key(def):
				missing.append(def.key_name)
		player.emit_signal("notice", "Sealed — missing: %s" % ", ".join(missing))
	Sfx.play("jam", -4.0, 0.7)
	return false


## Soft additive sprite for aura particles, keyed by texture (or the default glow).
static func glow_sprite_material(texture: Texture2D) -> ShaderMaterial:
	var key := texture.get_rid().get_id() if texture != null else 0
	if _sprite_materials.has(key):
		return _sprite_materials[key]
	var m := ShaderMaterial.new()
	m.shader = SPRITE_SHADER
	if texture != null:
		m.set_shader_parameter("sprite", texture)
		m.set_shader_parameter("use_sprite", true)
	_sprite_materials[key] = m
	return m
