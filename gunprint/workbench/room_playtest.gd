extends Node3D
## Walk a saved room blueprint without starting a run.
##
## F6 on `workbench/room_playtest.tscn` builds the real RoomShell, the authored
## platforms and placements through RoomDressing, the room's lights and the
## production player controller. Point `blueprint_path` at the file the workshop
## saved, press F6, and walk the route you just laid out.
##
## The scene is deliberately not a Room: there is no fight, no gates and no
## content phase, so the only thing on the floor is what the blueprint says.

const TUNING_PATH := "res://data/balance/room_tuning.tres"

@export_file("*.tres") var blueprint_path := "res://data/room_blueprints/authored_example.tres"
@export var zone := 0
## Doorway walls to build for the walk. The blueprint does not store doors; the
## dungeon derives them from the floor plan.
@export var doors: Array[int] = [RoomTypes.Dir.NORTH]
@export var playtest_seed := 20261204

var shell: RoomShell
var player: Player


func _ready() -> void:
	var blueprint := load(blueprint_path) as RoomBlueprint
	if blueprint == null:
		push_error("[RoomPlaytest] no blueprint at %s" % blueprint_path)
		return
	var rules := load(TUNING_PATH) as RoomTuning
	if rules == null:
		push_error("[RoomPlaytest] missing %s" % TUNING_PATH)
		return
	shell = RoomShell.new(self, rules, zone, blueprint.size_cells, doors.duplicate(),
		playtest_seed)
	shell.build()

	var rng := RandomNumberGenerator.new()
	rng.seed = playtest_seed
	var dressing := RoomDressing.new(self, shell, rng)
	dressing.kind = RoomTypes.Kind.COMBAT
	dressing.zone = zone
	dressing.depth = 0
	dressing.kaykit_dressing = true
	dressing.blueprint = blueprint
	dressing.compose_layout = true
	dressing.build()

	player = Player.spawn()
	add_child(player)
	# The weapon spawns its projectiles under this parent in a real run; the
	# playtest has no World node, so the room root owns them.
	player.projectile_parent = self
	player.weapon.projectile_parent = self
	var center := Vector3(shell.width * 0.5, 0.2, shell.depth * 0.5)
	var start := center
	if not doors.is_empty():
		start = shell.arrival_position(doors[0])
	player.teleport_to(start, center + Vector3(0.0, 0.8, 0.0))
	_add_hint()
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


## The playtest has no PauseMenu, so Esc releases the captured mouse instead of
## trapping a non-coder in a first-person view. Clicking recaptures it.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	elif event is InputEventMouseButton and event.pressed \
			and Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _add_hint() -> void:
	var layer := CanvasLayer.new()
	layer.name = "PlaytestHint"
	add_child(layer)
	var label := Label.new()
	label.text = "Room playtest  ·  WASD move  ·  mouse look  ·  Esc releases the mouse  ·  click to look again"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.modulate = Color(1.0, 1.0, 1.0, 0.8)
	label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	label.offset_top = 14
	layer.add_child(label)
