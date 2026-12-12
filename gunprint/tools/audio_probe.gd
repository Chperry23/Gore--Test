extends Node
## Runtime proof that gameplay reaches the mixer: boots a real run, performs the
## actions the mission names, records every cue Sfx is asked to play, and fails
## if a required cue never arrived. Run windowed or headless.

const MAIN := preload("res://game/main.tscn")

var heard := {}
var failures := 0


func _ready() -> void:
	Sfx.cue_played.connect(func(cue: String) -> void: heard[cue] = true)
	var main := MAIN.instantiate()
	add_child(main)
	await _frames(4)
	main._start_run(20241130)
	await _frames(10)
	var player: Player = main.player
	var weapon: Weapon = player.weapon

	weapon.try_fire()
	await _frames(1)
	if AudioServer.get_driver_name() != "Dummy":
		var live := false
		for node in Sfx.get_children():
			if node is AudioStreamPlayer and (node as AudioStreamPlayer).playing:
				live = true
		if not live:
			failures += 1
			print("  FAIL  firing never reached a live mixer voice")
	await _frames(2)
	weapon.magazine = 0
	weapon._cooldown = 0.0
	weapon.try_fire()
	await _frames(2)
	weapon.reloading = 0.0
	weapon.magazine = 4
	weapon.start_reload()
	player.take_damage(1.0, player.global_position, Vector3.FORWARD)
	await _frames(2)

	var room: Room = main.dungeon.current_room
	# The slide loop is a state, not a one-shot. A headless run cannot hear a
	# broken loop, so the probe reads the stream's loop flag and then drives the
	# stance: start it, confirm, stand up, confirm it stopped.
	var slide_stream := Sfx.LIBRARY.get("slide_loop") as AudioStreamOggVorbis
	if slide_stream == null:
		failures += 1
		print("  FAIL  slide_loop is not in the sfx library")
	elif not slide_stream.loop:
		failures += 1
		print("  FAIL  slide_loop does not loop")
	player.teleport_to(room.global_position + Vector3(6.0, 0.1, 9.0),
		room.global_position + Vector3(6.0, 0.1, 8.0))
	await _frames(10)
	player.velocity = Vector3(12.0, 0.0, 0.0)
	Input.action_press("crouch")
	await _frames(6)
	if not Sfx.slide_active:
		failures += 1
		print("  FAIL  sliding never started the slide loop")
	Input.action_release("crouch")
	# The slide has a 0.22 s minimum life, and a process frame in a headless run
	# does not map one to one onto a physics tick, so poll for the stop instead
	# of assuming a fixed frame count covers it.
	var stopped := false
	for i in 60:
		await _frames(1)
		if not Sfx.slide_active:
			stopped = true
			break
	if not stopped:
		failures += 1
		print("  FAIL  the slide loop kept running after standing up")
	room.content.spawn_enemies(1)
	await _frames(2)
	if not room.content.enemies.is_empty():
		var enemy: Enemy = room.content.enemies.back()
		enemy.take_damage(1.0, enemy.global_position, Vector3.FORWARD)
		await _frames(1)
		enemy.take_damage(999.0, enemy.global_position, Vector3.FORWARD)
	await _frames(3)

	weapon.magazine = 5
	weapon._cooldown = 0.0
	weapon.reloading = 0.0
	weapon.jamming = 0.0
	weapon.heat = 0.85
	weapon.try_fire()
	await _frames(2)

	var pickup := Pickup.spawn()
	pickup.kind = Pickup.Kind.FILAMENT
	pickup.position = player.global_position
	room.add_child(pickup)
	await _frames(4)

	GameState.add_filament(500)
	main._open_bench()
	await _frames(2)
	var filament: FilamentDef = main.bench.selected_filament
	if filament != null:
		var old_chance := filament.failure_chance
		filament.failure_chance = 1.0
		main.bench.working = GameState.build
		main.bench._on_print()
		await _frames(2)
		filament.failure_chance = 0.0
		main.bench.working = GameState.build
		main.bench._on_print()
		filament.failure_chance = old_chance
	main._close_bench()
	await _frames(2)

	GameState.add_coins(999)
	main._open_shop()
	await _frames(3)
	for i in main.shop._items.size():
		main.shop._buy(i)
		break
	main._close_shop()

	room.content.spawn_boss()
	await _frames(2)
	main._on_floor_cleared()
	await get_tree().create_timer(2.2).timeout
	main._finish_run(false)
	await _frames(3)

	main.queue_free()
	await _frames(2)
	var second := MAIN.instantiate()
	add_child(second)
	await _frames(4)
	second._start_run(777)
	await _frames(6)
	second._finish_run(true)
	await _frames(3)

	var required := [
		"music:menu", "ambience", "music:dungeon", "shot_medium", "dry_fire",
		"reload", "hurt", "enemy_hit", "enemy_die", "overheat", "pickup",
		"print_done", "print_fail", "purchase", "boss_roar", "floor_transition",
		"lose", "win",
	]
	for cue in required:
		if not heard.has(cue):
			failures += 1
			print("  FAIL  cue never fired: %s" % cue)
	print("=== audio probe: %d cues heard, %d missing ===" % [heard.size(), failures])
	print("    heard: %s" % str(heard.keys()))
	get_tree().quit(0 if failures == 0 else 1)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame
