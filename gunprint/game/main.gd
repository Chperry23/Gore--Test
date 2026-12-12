extends Node
## The loop: menu -> run -> floors -> bench/shop -> win or die.
##
## Keeps the wiring in one place so the pieces stay independent: Dungeon knows
## nothing about UI, the bench knows nothing about floors, and every number they
## share lives in GameState or in a resource.

enum State { MENU, PLAY, BENCH, SHOP, PAUSED, DEAD, WON }

@onready var world: Node3D = $World
@onready var dungeon: Dungeon = $World/Dungeon
@onready var ui_layer: CanvasLayer = $UI

@onready var hud: Control = $UI/HUD
@onready var bench: Control = $UI/Workbench
@onready var menu: Control = $UI/Menu
@onready var pause_menu: Control = $UI/PauseMenu
@onready var end_screen: Control = $UI/EndScreen
@onready var shop: Control = $UI/Shop

var player: Player
var state := State.MENU
var _transitioning := false
var _pause_settings_open := false
var _elemental_hud: ElementalHud
## Set by levels/elemental_keys/elemental_keys.tscn to launch the level directly.
var autostart_elemental := false

@export_group("Run pacing")
## The beat between floors: long enough to read the notice, short enough to
## keep a good run moving.
@export var floor_transition_seconds := 1.8
@export var floor_clear_heal := 15.0


func _ready() -> void:
	# A saved window/quality choice must be in force before the title appears.
	# DisplaySettings owns the shipped 58 m SDFGI/volumetric range and reserves it
	# at boot; main must not introduce a second source of truth for it.
	DisplaySettings.apply(GameState.settings)
	# Allocate and configure the bounded one-shot FX pools before gameplay. A
	# hit only restarts an existing particle node; it never allocates one. The
	# pool root cannot be added while the scene root is still setting up its
	# children, so defer boot by one idle call.
	call_deferred("_prewarm_fx")
	dungeon.bench_opened.connect(_open_bench)
	dungeon.shop_opened.connect(_open_shop)
	dungeon.floor_cleared.connect(_on_floor_cleared)
	dungeon.room_changed.connect(_on_room_changed)

	menu.start_requested.connect(_start_run)
	menu.elemental_requested.connect(start_elemental_run)
	_elemental_hud = ElementalHud.new()
	_elemental_hud.name = "ElementalHud"
	ui_layer.add_child(_elemental_hud)
	menu.continue_requested.connect(_continue_run)
	menu.quit_requested.connect(_quit_cleanly)
	menu.settings_closed.connect(_close_pause_settings)
	# Quitting mid-run must not cut the audio thread off mid-mix: let the window
	# close request come through our own orderly shutdown instead.
	get_tree().auto_accept_quit = false
	bench.closed.connect(_close_bench)
	shop.closed.connect(_close_shop)
	shop.purchased.connect(func(text: String) -> void:
		if player != null:
			player.emit_signal("notice", "Bought " + text))
	pause_menu.resume_requested.connect(_resume)
	pause_menu.settings_requested.connect(_open_pause_settings)
	pause_menu.quit_requested.connect(_to_menu)
	end_screen.new_run_requested.connect(_on_new_run)
	end_screen.menu_requested.connect(_to_menu)

	menu.show_menu()
	Sfx.play_music("menu")
	# `godot --path . -- --elemental` (or the levels/elemental_keys scene) skips
	# the title and drops straight into the Elemental Keys level.
	if "--elemental" in OS.get_cmdline_user_args() or autostart_elemental:
		start_elemental_run.call_deferred()


# ---------------------------------------------------------------- run lifecycle

func _prewarm_fx() -> void:
	ImpactFx.prewarm()
	Gore.prewarm_fx()
	CreatureBlood.prewarm()


func _exit_tree() -> void:
	# The FX pool lives under the SceneTree root so it survives room rebuilds;
	# main owns its lifetime and releases it when the game scene leaves.
	FxPool.clear()
	ProjectilePool.clear()
	Gore.clear()
	CreatureBlood.clear()


## The Elemental Keys level: a single procedural boss floor in a random zone.
## The floor index is set to that zone's boss floor so the boss chamber holds the
## real boss; the three keys gate the door to it.
func start_elemental_run(seed_override := 0) -> void:
	ElementalRun.start()
	_start_run(seed_override, true)


func _start_run(seed_override := 0, elemental := false) -> void:
	if not elemental:
		ElementalRun.stop()
	_pause_settings_open = false
	menu.visible = false
	end_screen.visible = false
	pause_menu.visible = false
	bench.visible = false
	shop.visible = false
	_transitioning = false

	GameState.new_run(seed_override)
	if elemental:
		var per_zone: int = GameState.run_tuning.floors_per_zone
		var zone := randi_range(0, 2)
		GameState.floor_index = zone * per_zone + per_zone - 1
	_spawn_player()
	dungeon.build_floor(GameState.floor_index, player)
	hud.bind(player, dungeon)
	hud.visible = true
	state = State.PLAY
	if GameState.mouse_capture:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	Sfx.start_ambience()
	_play_floor_music()
	_save_checkpoint()
	if elemental:
		player.emit_signal("notice", "Find the three elemental keys")


## Continue: rebuild the run from the validated save, then regenerate the floor
## from its stored seed so the layout is the one the player left.
func _continue_run() -> void:
	_pause_settings_open = false
	if not GameState.load_run():
		_start_run(0)
		return
	menu.visible = false
	end_screen.visible = false
	pause_menu.visible = false
	bench.visible = false
	shop.visible = false
	_transitioning = false
	_spawn_player()
	dungeon.build_floor(GameState.floor_index, player)
	_apply_restored_state()
	hud.bind(player, dungeon)
	hud.visible = true
	state = State.PLAY
	if GameState.mouse_capture:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	player.emit_signal("notice", "Floor %d resumed" % (GameState.floor_index + 1))
	Sfx.start_ambience()
	_play_floor_music()
	_save_checkpoint()


func _apply_restored_state() -> void:
	if GameState.restore.is_empty():
		return
	player.restore_state(float(GameState.restore.get("health", player.max_health)),
		float(GameState.restore.get("max_health", player.max_health)))
	if player.weapon != null:
		player.weapon.restore_ammo(int(GameState.restore.get("magazine", 0)),
			int(GameState.restore.get("reserve", 0)))
	if GameState.restore.has("grenades"):
		GameState.grenades = clampi(int(GameState.restore["grenades"]), 0, 9)
		GameState.grenades_changed.emit(GameState.grenades)
	GameState.kills = int(GameState.restore.get("kills", GameState.kills))
	GameState.rooms_cleared = int(GameState.restore.get("rooms_cleared", GameState.rooms_cleared))
	GameState.restore = {}


## The one place the run is written to disk, called at floor starts, floor
## transitions and after a bench or shop visit.
func _save_checkpoint() -> void:
	# The elemental level is one sitting; it never overwrites a normal run's save.
	if ElementalRun.active:
		return
	if player == null or not is_instance_valid(player) or not GameState.run_active:
		return
	var weapon: Weapon = player.weapon
	GameState.save_run({
		"health": player.health,
		"max_health": player.max_health,
		"magazine": weapon.magazine if weapon != null else 0,
		"reserve": weapon.reserve if weapon != null else 0,
	})


func _spawn_player() -> void:
	if player != null and is_instance_valid(player):
		player.queue_free()
	player = Player.spawn()
	player.name = "Player"
	player.add_to_group(&"player")
	player.died.connect(_on_player_died)
	world.add_child(player)
	dungeon.player = player


func _on_new_run() -> void:
	if ElementalRun.active:
		start_elemental_run(0)
	else:
		_start_run(0)


## Boss floors get their own bed; everywhere else shares the dungeon theme.
func _play_floor_music() -> void:
	if ElementalRun.active:
		Sfx.play_music("dungeon")
		return
	Sfx.play_music("boss" if GameState.is_boss_floor() else "dungeon")


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_quit_cleanly()


## Orderly exit: silence playback and let one frame retire the playbacks before
## the engine tears the audio server down, otherwise the stream and its playback
## can be reported as leaked instances.
func _quit_cleanly(code := 0) -> void:
	Sfx.stop_all()
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit(code)


func _to_menu() -> void:
	ElementalRun.stop()
	state = State.MENU
	_pause_settings_open = false
	GameState.run_active = false
	GameState.clear_save()
	pause_menu.visible = false
	end_screen.visible = false
	bench.visible = false
	shop.visible = false
	hud.visible = false
	if player != null and is_instance_valid(player):
		player.queue_free()
		player = null
	if dungeon.current_room != null:
		dungeon.current_room.queue_free()
		dungeon.current_room = null
	menu.show_menu()
	Sfx.stop_ambience()
	Sfx.play_music("menu")


func _on_room_changed(_cell: Vector2i, _kind: int) -> void:
	if hud != null:
		hud.dungeon = dungeon


func _on_floor_cleared() -> void:
	if _transitioning or state != State.PLAY:
		return
	_transitioning = true
	if player != null:
		player.set_controls_locked(true)
		player.emit_signal("notice", "Floor cleared")
	await get_tree().create_timer(floor_transition_seconds).timeout
	if state == State.DEAD:
		return
	if ElementalRun.active:
		# The boss chamber was the whole level: killing it wins.
		_finish_run(true)
		return
	var continues := GameState.advance_floor()
	if not continues:
		_finish_run(true)
		return
	player.heal(floor_clear_heal)
	dungeon.build_floor(GameState.floor_index, player)
	player.set_controls_locked(false)
	player.emit_signal("notice", "Floor %d" % (GameState.floor_index + 1))
	Sfx.play("floor_transition", -6.0)
	_play_floor_music()
	_transitioning = false
	_save_checkpoint()


func _on_player_died() -> void:
	if state == State.DEAD or state == State.WON:
		return
	state = State.DEAD
	_finish_run(false)


func _finish_run(won: bool) -> void:
	state = State.WON if won else State.DEAD
	hud.visible = false
	bench.visible = false
	shop.visible = false
	var stats := {
		"floors": GameState.floors_reached(),
		"rooms": GameState.rooms_cleared,
		"kills": GameState.kills,
		"blueprints": GameState.blueprints.size(),
		"filament": GameState.filament,
		"ascension": GameState.ascension_level,
	}
	GameState.finish_run(won)
	stats["ascension"] = GameState.ascension_level
	stats["ascension_text"] = GameState.ascension_description()
	Sfx.stop_ambience(0.6)
	Sfx.stop_music(0.6)
	Sfx.play("win" if won else "lose", -2.0)
	end_screen.show_result(won, stats)


# ---------------------------------------------------------------- benches and shops

func _open_bench() -> void:
	if state != State.PLAY:
		return
	state = State.BENCH
	player.set_controls_locked(true)
	hud.visible = false
	bench.open(player)


func _close_bench() -> void:
	bench.visible = false
	if state != State.BENCH:
		return
	state = State.PLAY
	hud.visible = true
	if GameState.mouse_capture:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	player.set_controls_locked(false)
	_save_checkpoint()


func _open_shop() -> void:
	if state != State.PLAY:
		return
	state = State.SHOP
	player.set_controls_locked(true)
	hud.visible = false
	shop.open_shop()


func _close_shop() -> void:
	shop.visible = false
	if state != State.SHOP:
		return
	state = State.PLAY
	hud.visible = true
	if GameState.mouse_capture:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	player.set_controls_locked(false)
	_save_checkpoint()


# ---------------------------------------------------------------- input

func _resume() -> void:
	if state != State.PAUSED or _pause_settings_open:
		return
	state = State.PLAY
	pause_menu.visible = false
	player.set_controls_locked(false)


func _open_pause_settings() -> void:
	if state != State.PAUSED or _pause_settings_open:
		return
	_pause_settings_open = true
	pause_menu.visible = false
	menu.open_settings_from_pause()


func _close_pause_settings() -> void:
	if not _pause_settings_open:
		return
	_pause_settings_open = false
	menu.close_settings_from_pause()
	pause_menu.visible = true


func _input(event: InputEvent) -> void:
	if not event.is_action_pressed("pause"):
		return
	match state:
		State.PLAY:
			state = State.PAUSED
			pause_menu.visible = true
			player.set_controls_locked(true)
			get_viewport().set_input_as_handled()
		State.PAUSED:
			if _pause_settings_open:
				_close_pause_settings()
			else:
				_resume()
			get_viewport().set_input_as_handled()
