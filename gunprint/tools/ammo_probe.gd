extends Node
## Volley, ammo-pool and launcher probe.
##
##   godot --path . res://tools/ammo_probe.tscn
##
## Boots the real main scene, equips builds through the production Weapon path
## and fires them, so a cost or compatibility regression fails here before it
## reaches the bench or the HUD.

const Fixtures := preload("res://tools/gun_test_fixtures.gd")
const Guard := preload("res://tools/test_save_guard.gd")

var main: Node
var guard := Guard.new()
var checks := 0
var failures := 0


func _ready() -> void:
	guard.backup()
	main = (load("res://game/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await _frames(4)
	main._start_run(20241201)
	await _frames(20)
	var player: Player = main.player
	var weapon: Weapon = player.weapon
	print("=== AMMO PROBE ===")
	_check("ammo catalog loads", GameState.ammo_defs.size() >= 6,
		"%d types" % GameState.ammo_defs.size())

	# Fresh-run defaults. The .45 file sorts before 9mm on disk, so this is the
	# path that catches a lexicographic default and a magazine that does not draw
	# from the pool.
	GameState.reset_ammo()
	_check("fresh run defaults to 9mm", GameState.selected_ammo == &"9mm",
		"selected %s" % GameState.selected_ammo)
	_check("fresh pistol pool starts at ninety", GameState.ammo_pool(&"9mm") == 90,
		"pool %d" % GameState.ammo_pool(&"9mm"))
	weapon.magazine = 0
	weapon.loaded_ammo = &""
	await _equip(weapon, Fixtures.starter_9mm())
	_check("starter equip draws its magazine from the pool",
		weapon.magazine + weapon.reserve == 90,
		"mag %d + pool %d" % [weapon.magazine, weapon.reserve])
	_check("starter chambers 9mm", weapon.loaded_ammo == &"9mm",
		"loaded %s" % weapon.loaded_ammo)
	_check("starter volley costs one", weapon.volley_cost() == 1,
		"cost %d" % weapon.volley_cost())
	_check("starter magazine holds twenty", int(weapon.stats["capacity"]) == 20,
		"capacity %d" % int(weapon.stats["capacity"]))
	var before := weapon.magazine
	weapon._cooldown = 0.0
	_check("starter fires", weapon.try_fire(), "trigger refused")
	_check("starter spends one unit", weapon.magazine == before - 1,
		"%d -> %d" % [before, weapon.magazine])
	var total_after_shot := weapon.magazine + weapon.reserve
	await _equip(weapon, Fixtures.starter_9mm())
	_check("re-equipping the same gun does not invent rounds",
		weapon.magazine + weapon.reserve == total_after_shot,
		"%d -> %d" % [total_after_shot, weapon.magazine + weapon.reserve])

	# Two same-family barrels fire as one volley.
	var twin := BuildDef.new()
	twin.display_name = "Twin 9mm"
	twin.add(&"receiver_basic", Vector2i(0, 2), false, &"pla_basic")
	twin.add(&"fire_control_auto", Vector2i(0, 1), false, &"pla_basic")
	twin.add(&"feed_9mm_mag", Vector2i(1, 0), false, &"pla_basic")
	twin.add(&"barrel_9mm_short", Vector2i(3, 2), false, &"pc_hightemp")
	twin.add(&"barrel_9mm_short", Vector2i(3, 3), false, &"pc_hightemp")
	_check("two same-family barrels validate", BuildValidator.validate(twin, GameState.catalog).is_empty(),
		str(BuildValidator.validate(twin, GameState.catalog)))
	await _equip(weapon, twin)
	_check("twin volley costs two", weapon.volley_cost() == 2,
		"cost %d" % weapon.volley_cost())
	_check("twin has two muzzle points", weapon._muzzle_by_index.size() == 2,
		"%d muzzles" % weapon._muzzle_by_index.size())
	var damage_sum := 0.0
	for value in weapon._barrel_damage:
		damage_sum += value
	_check("volley damage is split, not duplicated",
		absf(damage_sum - float(weapon.stats["damage"])) < 0.01,
		"sum %.2f vs %.2f" % [damage_sum, float(weapon.stats["damage"])])
	before = weapon.magazine
	weapon._cooldown = 0.0
	_check("twin fires both barrels", weapon.try_fire(), "trigger refused")
	_check("twin spends two units", weapon.magazine == before - 2,
		"%d -> %d" % [before, weapon.magazine])

	# Shotgun tube: three units per shot, eighteen in the tube.
	var shotgun := Fixtures.stocked_12ga()
	var shotgun_errors := BuildValidator.validate(shotgun, GameState.catalog)
	_check("horizontal shell tube validates", shotgun_errors.is_empty(), str(shotgun_errors))
	await _equip(weapon, shotgun)
	_check("shotgun chambers 12ga", weapon.loaded_ammo == &"12ga",
		"loaded %s" % weapon.loaded_ammo)
	_check("shotgun volley costs three", weapon.volley_cost() == 3,
		"cost %d" % weapon.volley_cost())
	_check("shell tube holds eighteen units", int(weapon.stats["capacity"]) == 18,
		"capacity %d" % int(weapon.stats["capacity"]))
	_check("shell tube holds six shotgun volleys",
		int(weapon.stats["capacity"]) / weapon.volley_cost() == 6,
		"%d units / %d" % [int(weapon.stats["capacity"]), weapon.volley_cost()])
	before = weapon.magazine
	weapon._cooldown = 0.0
	weapon.try_fire()
	weapon._cooldown = 0.0
	weapon.try_fire()
	_check("two shotgun volleys spend six units", weapon.magazine == before - 6,
		"%d -> %d" % [before, weapon.magazine])

	# Two 12ga barrels are one volley: the plan's six-unit case, not just two
	# three-unit trigger pulls over time.
	var twin12 := BuildDef.new()
	twin12.display_name = "Twin 12ga"
	twin12.grid_height = 8
	twin12.add(&"receiver_basic", Vector2i(0, 2), false, &"pla_basic")
	twin12.add(&"fire_control_auto", Vector2i(0, 1), false, &"pla_basic")
	twin12.add(&"feed_12ga", Vector2i(3, 1), false, &"pc_hightemp")
	twin12.add(&"barrel_12ga", Vector2i(3, 2), false, &"pc_hightemp")
	twin12.add(&"barrel_12ga", Vector2i(3, 3), false, &"pc_hightemp")
	var twin12_errors := BuildValidator.validate(twin12, GameState.catalog)
	_check("two 12ga barrels validate", twin12_errors.is_empty(), str(twin12_errors))
	await _equip(weapon, twin12)
	_check("two 12ga barrels cost six units", weapon.volley_cost() == 6,
		"cost %d" % weapon.volley_cost())
	before = weapon.magazine
	weapon._cooldown = 0.0
	_check("twin 12ga fires one six-unit volley", weapon.try_fire(), "trigger refused")
	_check("twin 12ga spends exactly six units", weapon.magazine == before - 6,
		"%d -> %d" % [before, weapon.magazine])

	# The rifle family has two loads. A .308 magazine must draw from the .308
	# pool, not silently fall back to the 5.56 pool because the barrel exists.
	GameState.selected_ammo = &".308"
	var sniper := Fixtures.sniper_308()
	var sniper_errors := BuildValidator.validate(sniper, GameState.catalog)
	_check(".308 siege validates", sniper_errors.is_empty(), str(sniper_errors))
	await _equip(weapon, sniper)
	_check("sniper chambers .308", weapon.loaded_ammo == &".308",
		"loaded %s" % weapon.loaded_ammo)
	_check(".308 volley costs two", weapon.volley_cost() == 2,
		"cost %d" % weapon.volley_cost())
	# The short rifle magazine is ten units; the siege receiver's own capacity
	# modifier adds ten more, so the assembled .308 frame holds twenty. The
	# magazine stat is the assembled build's total, not the feed in isolation.
	_check(".308 siege holds twenty", int(weapon.stats["capacity"]) == 20,
		"capacity %d" % int(weapon.stats["capacity"]))
	before = weapon.magazine
	weapon._cooldown = 0.0
	_check("sniper fires", weapon.try_fire(), "trigger refused")
	_check("sniper spends two units", weapon.magazine == before - 2,
		"%d -> %d" % [before, weapon.magazine])

	# A pistol drum chambers a .45 barrel because both are pistol-family.
	var drum45 := BuildDef.new()
	drum45.display_name = "Drum .45"
	drum45.add(&"receiver_basic", Vector2i(0, 2), false, &"pla_basic")
	drum45.add(&"fire_control_auto", Vector2i(0, 1), false, &"pla_basic")
	drum45.add(&"feed_9mm_drum", Vector2i(1, 0), false, &"pla_basic")
	drum45.add(&"barrel_45", Vector2i(3, 2), false, &"pla_basic")
	var drum_errors := BuildValidator.validate(drum45, GameState.catalog)
	_check(".45 barrel takes the pistol drum", drum_errors.is_empty(), str(drum_errors))
	await _equip(weapon, drum45)
	GameState.selected_ammo = &".45"
	weapon.recompute()
	_check("drum chambers .45", weapon.loaded_ammo == &".45",
		"loaded %s" % weapon.loaded_ammo)
	_check(".45 magazine holds twenty-four rounds", int(weapon.stats["capacity"]) == 24,
		"capacity %d" % int(weapon.stats["capacity"]))

	# Ammo switching conserves rounds.
	var total_before := _ammo_total(weapon)
	weapon.cycle_ammo()
	_check("Q switches the load", weapon.loaded_ammo != &".45",
		"loaded %s" % weapon.loaded_ammo)
	var total_after := _ammo_total(weapon)
	_check("switching conserves the total", total_after == total_before,
		"%d -> %d" % [total_before, total_after])

	# Launcher: an extra barrel that spends a grenade, not magazine units.
	var rpg := BuildDef.new()
	rpg.display_name = "9mm + RPG"
	rpg.grid_height = 8
	rpg.add(&"receiver_basic", Vector2i(0, 2), false, &"pla_basic")
	rpg.add(&"fire_control_auto", Vector2i(0, 1), false, &"pla_basic")
	rpg.add(&"feed_9mm_mag", Vector2i(1, 0), false, &"pla_basic")
	rpg.add(&"barrel_9mm_short", Vector2i(3, 2), false, &"plasma")
	# The tube hangs from the ballistic barrel's underside, not from the receiver.
	rpg.add(&"barrel_rpg", Vector2i(3, 1), false, &"plasma")
	var rpg_errors := BuildValidator.validate(rpg, GameState.catalog)
	_check("launcher is legal beside a ballistic barrel", rpg_errors.is_empty(), str(rpg_errors))
	await _equip(weapon, rpg)
	_check("weapon sees the launcher", weapon.has_launcher(), "no launcher")
	var ballistic: Vector3 = weapon._muzzle_by_index.get(3, Vector3.ZERO)
	var tube: Vector3 = weapon._muzzle_by_index.get(4, Vector3.ZERO)
	_check("launcher seats below the ballistic bore", tube.y < ballistic.y - 0.02,
		"barrel y %.3f / launcher y %.3f" % [ballistic.y, tube.y])
	GameState.grenades = 2
	var rockets_before := _count_rockets()
	weapon._launcher_cooldown = 0.0
	var launched := weapon.try_launch()
	_check("right mouse launches", launched, "try_launch refused")
	_check("launcher spends one grenade", GameState.grenades == 1,
		"grenades %d" % GameState.grenades)
	_check("launcher does not spend magazine units",
		weapon.magazine == int(weapon.stats["capacity"]),
		"magazine %d" % weapon.magazine)
	_check("rocket spawned", _count_rockets() == rockets_before + 1,
		"%d -> %d" % [rockets_before, _count_rockets()])

	# A print/equip with an empty pool must not refill a magazine. Force the
	# pistol family so a previously cycled 10mm or .45 pool cannot mask this.
	GameState.selected_ammo = &"9mm"
	for ammo_id in [&"9mm", &".45", &"10mm"]:
		GameState.set_ammo_pool(ammo_id, 0)
	weapon.loaded_ammo = &"9mm"
	weapon.magazine = 0
	await _equip(weapon, Fixtures.starter_9mm())
	_check("equip cannot invent ammo", weapon.magazine == 0,
		"magazine %d with empty pool" % weapon.magazine)

	guard.restore()
	print("=== %d checks, %d failures ===" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)


func _equip(weapon: Weapon, build: BuildDef) -> void:
	GameState.build = build
	weapon.equip(build, GameState.catalog)
	await _frames(2)


func _ammo_total(weapon: Weapon) -> int:
	var total := weapon.magazine
	for ammo in GameState.ammo_defs:
		total += GameState.ammo_pool(ammo.id)
	return total


func _count_rockets() -> int:
	return get_tree().get_nodes_in_group(&"thrown_grenades").size()


func _check(label: String, passed: bool, detail: String) -> void:
	checks += 1
	if not passed:
		failures += 1
		print("  [FAIL] %s  (%s)" % [label, detail])
	else:
		print("  [ok] %s" % label)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame
