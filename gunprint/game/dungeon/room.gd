@tool
class_name Room
extends Node3D
## One arena, assembled from the dungeon kit at its measured 2 m grid.
##
## Rooms are built rather than authored: the kit is a 2 m module set, so a room
## is floor tiles, perimeter walls with doorway gaps, a handful of props and
## whatever the room's role says lives there (docs/04 section 1).
##
## This node is the coordinator. It owns the run-facing state (role, doors,
## cleared flag and player safety) and runs the build in three phases:
##
##   RoomShell     footprint, floor, walls, ceiling, doors, gates and thresholds
##   RoomDressing  lights, kit props and authored KayKit furniture
##   RoomContent   enemies, boss, stations, chest, stairs and drops
##
## RoomShell also owns the reserved floor spots, so each phase sees the routes
## claimed by the one before it. Shared mesh and material helpers live in
## DungeonKit. The build order is the contract:
##
##   shell -> reserve hub stations -> dressing -> content
##
## Keeping the output order stable keeps the seeded layout stable too.

signal door_requested(direction: int)
signal cleared
signal bench_opened
signal shop_opened
signal exit_used

## Room's public names stay stable; the values live with the collaborators so
## those scripts do not have to reference the coordinator.
const Dir = RoomTypes.Dir
const Kind = RoomTypes.Kind

@export var tuning: RoomTuning
## F-04: assigned by Dungeon from the authored per-zone template pool. The
## fallback exports below keep room.tscn previewable on its own.
var template: RoomTemplate
@export_group("Layout")
## Authored room footprint in 2 m kit cells. The dungeon overrides it for boss
## arenas; changing this on room.tscn changes the editor preview and any room
## that is instanced without an override.
@export var size_cells := Vector2i(12, 9)
## Optional authored layout. Left empty, the room composes one of the procedural
## archetypes; pointed at a blueprint, the dressing phase places that file
## exactly. This is the hand-built platforming room path.
@export var blueprint: RoomBlueprint
## Off for a measure-only room (a movement lane, a fixture) and for authored
## rooms where the blueprint already decides the space. The archetypes are the
## default because a run needs twenty rooms, not because every room wants one.
@export var compose_layout := true
## Force one archetype instead of letting the seed pick, or -1 for the seeded
## choice. A designer uses it to guarantee a specific space; the A5 reachability
## probe uses it to get one room of every raised-geometry archetype.
@export_range(-1, 4) var layout_override := -1

@export_group("Dressing")
@export var prop_count_base := 3
@export var prop_count_step := 1
@export var preview_doors: Array[int] = [0]
@export var torch_energy := 2.0
@export var torch_range := 11.0
@export var center_fill_energy := 1.1

@export_group("KayKit dressing")
## CC0 KayKit props are authored as normal scenes under scenes/props/, so they
## can be opened, posed and replaced in the editor rather than assembled by code.
@export var kaykit_dressing := true
@export var kaykit_braziers := 2
@export var kaykit_banners := 2
@export var kaykit_barrels := 1
## The rubble pile is 8 m wide at source scale; it is available as a prefab for
## special rooms but off by default because it can dominate a normal arena.
@export var kaykit_rubble := 0

@export_group("Population")
## A normal room is an arena, not a corridor. These counts are deliberately
## exported so a designer can tune the pressure per depth without code.
@export var combat_enemy_base := 6
@export var combat_enemy_step := 1
@export var combat_enemy_max := 12

@export_tool_button("Rebuild editor preview", "Reload") var rebuild_preview_action = _rebuild_editor_preview

@export_group("Safety")
## Last-resort net for a bad doorway/teleport; the floor threshold should mean
## a player never reaches this, but a run must never end in the void.
@export var fall_recovery_y := -3.0

## Prop family used when no authored template supplies one. Templates own the
## normal choice, so this stays out of the inspector.
var prop_models: Array[String] = ["Column", "Column2", "Crate", "Barrel",
	"Vase", "Skull", "Table_Small", "Statue_Horse"]

var doors: Array[int] = []
## The outgoing room shares the world origin with the one replacing it for a
## frame, so its doorway triggers are disarmed the moment it is retired.
var door_enabled := true
var kind := Kind.COMBAT
var zone := 0
var depth := 1
var player: Player
var rng := RandomNumberGenerator.new()
var cleared_flag := false
## Set by Dungeon when this cell was already cleared: the room still gets its
## furniture, but not its fight or its barred doors.
var starts_cleared := false

## The three construction phases. Kept as named collaborators so a maintainer
## can open the one that owns the behaviour instead of scrolling this file.
var shell: RoomShell
var dressing: RoomDressing
var content: RoomContent


func _ready() -> void:
	if Engine.is_editor_hint():
		_build_editor_preview()


# ---------------------------------------------------------------- build

## The runtime still assembles one room per visit, but an editor preview makes
## the room visible when room.tscn is opened. The generated nodes are
## intentionally unowned, so they are a preview and are not saved into the scene.
func _build_editor_preview() -> void:
	if not get_children().is_empty():
		return
	var rules := load("res://data/balance/room_tuning.tres") as RoomTuning
	if rules == null:
		return
	# A default north doorway makes the preview show the threshold, opening and
	# barred gate. Runtime rooms replace this with the real floor-plan doors.
	if doors.is_empty():
		doors = preview_doors.duplicate()
	if doors.is_empty():
		doors = [Dir.NORTH]
	_make_shell(rules)
	_make_dressing(prop_models, prop_count_base, prop_count_step,
		torch_energy, torch_range, center_fill_energy)
	dressing.blueprint = blueprint
	dressing.compose_layout = compose_layout
	dressing.layout_override = layout_override
	dressing.build()


func _rebuild_editor_preview() -> void:
	if not Engine.is_editor_hint():
		return
	for child in get_children():
		remove_child(child)
		child.free()
	# The old collaborators point at nodes that no longer exist; let the next
	# preview create fresh ones.
	shell = null
	dressing = null
	content = null
	_build_editor_preview()


func build() -> void:
	# Fog is part of the zone's identity; apply it before the shell and lights so
	# the first visible frame already belongs to this floor.
	if not Engine.is_editor_hint():
		DisplaySettings.apply_zone(zone)
	var rules := _room_rules()
	var models := prop_models
	var base_count := prop_count_base
	var count_step := prop_count_step
	var energy := torch_energy
	var light_range := torch_range
	var fill_energy := center_fill_energy
	if template != null:
		models = template.prop_models
		base_count = template.prop_count_base
		count_step = template.prop_count_step
		energy = template.torch_energy
		light_range = template.torch_range
		fill_energy = template.center_fill_energy

	_make_shell(rules)
	# SDFGI and volumetric coverage follow the actual footprint. The current
	# 24x18 room stays on 48 m; larger arenas are the only rooms that pay for
	# a longer range.
	if not Engine.is_editor_hint():
		DisplaySettings.apply_room_scale(Vector2(shell.width, shell.depth))
	_make_content()
	content.blueprint = blueprint
	# The hub's printer and shop are built after dressing, so their footprints
	# have to be claimed first. Content owns the anchors and reserves both in
	# one call so build() cannot claim one station with a different anchor.
	if kind == Kind.START:
		content.reserve_hub_stations()
	_make_dressing(models, base_count, count_step, energy, light_range, fill_energy)
	dressing.blueprint = blueprint
	dressing.compose_layout = compose_layout
	dressing.layout_override = layout_override
	dressing.build()

	if starts_cleared:
		# A room is rebuilt from scratch on every visit, so backtracking must
		# carry the cleared state: the old bar/exit state cannot survive a fresh
		# node, and respawning the fight behind the player re-bars the doorway.
		cleared_flag = true
		shell.open_doors()
		content.build_revisit()
	else:
		content.build()
	set_physics_process(true)
	# A room with nothing to kill has to open its own doors. Treasure and secret
	# rooms spawn a chest and no enemies, so nothing could ever kill the last
	# enemy and call _set_cleared: their bars stayed shut with an empty room
	# behind them, which is a permanent soft-lock. The central hub and the two
	# station roles are never fights either, and a player must never be locked
	# into the room the floor begins in.
	if content.is_depleted() or kind == Kind.START or kind == Kind.BENCH \
			or kind == Kind.SHOP:
		_set_cleared()


func _room_rules() -> RoomTuning:
	if tuning != null:
		return tuning
	if GameState.room_tuning != null:
		return GameState.room_tuning
	return RoomTuning.new()


func _make_shell(rules: RoomTuning) -> void:
	shell = RoomShell.new(self, rules, zone, size_cells, doors, rng.seed)
	shell.door_entered.connect(_on_door_entered)
	shell.build()


func _make_dressing(models: Array[String], base_count: int, count_step: int,
		energy: float, light_range: float, fill_energy: float) -> void:
	dressing = RoomDressing.new(self, shell, rng)
	dressing.kind = kind
	dressing.zone = zone
	dressing.depth = depth
	dressing.prop_models = models
	dressing.prop_count_base = base_count
	dressing.prop_count_step = count_step
	dressing.torch_energy = energy
	dressing.torch_range = light_range
	dressing.center_fill_energy = fill_energy
	dressing.kaykit_dressing = kaykit_dressing
	dressing.kaykit_braziers = kaykit_braziers
	dressing.kaykit_banners = kaykit_banners
	dressing.kaykit_barrels = kaykit_barrels
	dressing.kaykit_rubble = kaykit_rubble


func _make_content() -> void:
	content = RoomContent.new(self, shell, rng, player)
	content.kind = kind
	content.zone = zone
	content.depth = depth
	content.enemy_base = combat_enemy_base
	content.enemy_step = combat_enemy_step
	content.enemy_max = combat_enemy_max
	content.bench_used.connect(func() -> void: bench_opened.emit())
	content.shop_used.connect(func() -> void: shop_opened.emit())
	content.exit_used.connect(func() -> void: exit_used.emit())
	content.depleted.connect(_on_content_depleted)


func _on_content_depleted() -> void:
	_set_cleared()


# ---------------------------------------------------------------- lifecycle

func place_player(target: Player, entry_direction: int) -> void:
	if shell == null:
		return
	var center := Vector3(shell.width * 0.5, 0.2, shell.depth * 0.5)
	var position := center
	# The doorway trigger reaches 1.6 m into the room; arriving 2.7 m from the
	# wall leaves a player radius of clearance, so stepping back through the
	# door you had just used cannot fire it again and bounce the run around.
	if entry_direction >= 0 and entry_direction <= Dir.WEST:
		position = shell.arrival_position(entry_direction)
	elif (kind == Kind.COMBAT or kind == Kind.BOSS) and not doors.is_empty():
		# A fight owns the room interior. Recovering at the centre would put the
		# player inside the boss or within a brute's reach, so use a doorway
		# landing: the enemy spawn policy keeps every fight away from it.
		position = shell.arrival_position(doors[0])
	target.teleport_to(global_position + position, global_position + center)


func _physics_process(_delta: float) -> void:
	if player == null or not is_instance_valid(player) or player.dead:
		return
	if player.global_position.y < fall_recovery_y:
		place_player(player, -1)
		player.emit_signal("notice", "Recovered to the room")


func _on_door_entered(body: Node3D, direction: int) -> void:
	_on_door_touched(body, direction)


func _on_door_touched(body: Node3D, direction: int) -> void:
	if not door_enabled:
		return
	if not body is Player:
		return
	if not cleared_flag:
		# The gate is the room lock, but a doorway that silently refuses to open
		# reads as a bug, so the room says why it is still shut.
		(body as Player).emit_signal("notice", "The door is barred \u2014 clear the room")
		return
	Sfx.play("door", -8.0)
	emit_signal("door_requested", direction)


## A boss phase-two add asks the room for a safe local position. RoomShell owns
## the ring, landing and prop policy, so a boss standing near a door cannot put
## an add on the player's arrival spot.
func enemy_add_position(near_global: Vector3) -> Vector3:
	if shell == null:
		return near_global - global_position
	return shell.safe_enemy_add_position(near_global - global_position)


## Adds spawned by a boss still belong to the room: they must keep the room
## from clearing and report their own death/loot like any other enemy.
func register_enemy(enemy: Enemy) -> void:
	if content != null:
		content.register_enemy(enemy)


func _set_cleared() -> void:
	if cleared_flag:
		return
	cleared_flag = true
	if shell != null:
		shell.open_doors()
	if kind == Kind.BOSS and not GameState.is_boss_floor() and content != null:
		content.spawn_exit()
	cleared.emit()
