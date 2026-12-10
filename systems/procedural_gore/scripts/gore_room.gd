class_name GoreRoom
extends Node3D

## Minimal lab wrapper. It owns no gore logic; it connects the dummy's outward
## signals to a HUD and exposes a single reset entry point.

@export var dummy: GoreDummy
@export var player: GorePlayer
@export var status_label: Label
@export var health_bar: ProgressBar
@export var hit_marker: Label
@export var help_panel: Control
@export var weapon_label: Label
@export var gun_wall: GoreGunWall
@export var arsenal: GoreArsenal

const HIT_MARKER_SECONDS := 0.26
## Keys 5-8, in order.
const GORE_KEY_STYLES: Array[StringName] = [&"current", &"left4dead", &"happy_wheels", &"tanky"]

var _help_visible := true
var _hit_marker_time := 0.0
var _hit_marker_pulse := 0.0


func _ready() -> void:
	# Overlapping automatic reports are four voices at 0 dB each; without a
	# limiter the Master mix peaked at 2.31 (clipped). The limiter keeps the
	# tails distinct instead of letting the sum hard-clip into a retrigger click.
	_install_audio_guard()
	if dummy:
		dummy.ragdoll_started.connect(_on_ragdoll_started)
		dummy.hit_received.connect(_on_hit_received)
		dummy.limb_severed.connect(_on_limb_severed)
		dummy.target_eliminated.connect(_on_target_eliminated)
		dummy.dummy_reset.connect(_on_dummy_reset)
		if health_bar:
			health_bar.max_value = dummy.get_max_total_health()
			health_bar.value = dummy.get_total_health()
	if status_label:
		status_label.text = "TARGET READY\nLMB fire  ·  G burst  ·  R reset"
	if help_panel:
		help_panel.visible = true
	if hit_marker:
		hit_marker.modulate.a = 0.0
		hit_marker.scale = Vector2.ONE
		hit_marker.pivot_offset = hit_marker.size * 0.5
		if hit_marker.pivot_offset == Vector2.ZERO:
			hit_marker.pivot_offset = Vector2(30.0, 30.0)
	if arsenal:
		arsenal.weapon_changed.connect(_on_weapon_changed)
		_refresh_weapon_label()


func _install_audio_guard() -> void:
	for index in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, index) is AudioEffectLimiter:
			return
	var limiter := AudioEffectLimiter.new()
	limiter.ceiling_db = -0.5
	limiter.threshold_db = -3.0
	limiter.soft_clip_db = 2.0
	limiter.soft_clip_ratio = 0.5
	AudioServer.add_bus_effect(0, limiter)


func _process(delta: float) -> void:
	if _hit_marker_time > 0.0 and hit_marker:
		_hit_marker_time -= delta
		var fade := clampf(_hit_marker_time / HIT_MARKER_SECONDS, 0.0, 1.0)
		hit_marker.modulate.a = fade
		# A damage-scaled pulse that shrinks back to rest, not just an alpha
		# fade. A shotgun blast or a grenade reads heavier than one rifle hit.
		hit_marker.scale = Vector2.ONE * (1.0 + _hit_marker_pulse * fade)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		if key_event.keycode == KEY_R:
			reset_lab()
		elif key_event.keycode == KEY_G:
			trigger_g_burst()
		elif key_event.keycode == KEY_H:
			_help_visible = not _help_visible
			if help_panel:
				help_panel.visible = _help_visible
		elif key_event.keycode == KEY_E:
			_take_from_rack()
		elif key_event.keycode == KEY_V:
			_cycle_gore_style()
		elif key_event.keycode >= KEY_5 and key_event.keycode <= KEY_8:
			_pick_gore_style(GORE_KEY_STYLES[key_event.keycode - KEY_5])
		elif key_event.keycode == KEY_L:
			_toggle_gore_logging()


## Lab keys only. The gore runtime does not read the keyboard. The harness
## calls `GoreDummy.set_gore_style` directly.
func _cycle_gore_style() -> void:
	if dummy == null or not dummy.has_method("cycle_gore_style"):
		return
	_show_gore_style(String(dummy.cycle_gore_style()))


func _pick_gore_style(style: StringName) -> void:
	if dummy == null or not dummy.has_method("set_gore_style"):
		return
	_show_gore_style(String(dummy.set_gore_style(style)))


func _show_gore_style(label: String) -> void:
	reset_lab()
	_refresh_weapon_label()
	if status_label:
		status_label.text = "STYLE %s\nLMB fire  ·  5-8 or V style  ·  R reset" % label


func _toggle_gore_logging() -> void:
	if dummy == null:
		return
	dummy.debug_gore_log = not dummy.debug_gore_log
	if dummy.blood != null:
		dummy.blood.debug_log = dummy.debug_gore_log
	var state := "ON" if dummy.debug_gore_log else "OFF"
	print("[GORE ROOM] diagnostic logging -> %s" % state)
	if status_label:
		status_label.text = "GORE LOGS %s\nLMB fire  ·  L toggle logs  ·  R reset" % state


## The room-level G action. The keyboard handler and the `gburst` harness both
## enter through here, so a measurement cannot accidentally bypass the gameplay
## branch by calling GoreDummy directly.
func trigger_g_burst() -> void:
	if dummy:
		dummy.force_gib_burst()


## Reset entry point for a button, an integration hook, or a context-menu action.
func reset_lab() -> void:
	# Stop and free the transient effects before the target is restored. A
	# queue_free alone still lets a round resolve in this physics step, which
	# would damage the just-reset body.
	for group in [&"gore_projectile", &"gore_shell", &"gore_grenade", &"gore_impact"]:
		for node in get_tree().get_nodes_in_group(group):
			node.set_physics_process(false)
			node.set_process(false)
			node.queue_free()
	if dummy:
		dummy.reset_dummy()
	if arsenal:
		arsenal.equip_weapon(0)
	# Props that own state (the lemonade stand's clip and its clone) reset
	# themselves through a public `reset` rather than the room knowing them.
	for child in get_children():
		if child.has_method("reset"):
			child.call("reset")


func _on_ragdoll_started() -> void:
	if status_label:
		status_label.text = "RAGDOLL ACTIVE\nLMB fire  ·  G burst  ·  R reset"


func _on_hit_received(region: StringName, damage: float, region_damage: float, total_health: float, severed: bool) -> void:
	if health_bar:
		health_bar.value = total_health
	if status_label:
		if health_bar != null and health_bar.value <= 0.0:
			status_label.text = "TARGET ELIMINATED\nG burst  ·  R to reset"
		else:
			var region_text := String(region).replace("_", " ").to_upper()
			status_label.text = "%s  -%.0f\nREGION %.0f  ·  TOTAL %.0f" % [region_text, damage, region_damage, total_health]
	if hit_marker:
		hit_marker.modulate = Color(1.0, 0.58, 0.46, 1.0)
		hit_marker.modulate.a = 1.0
		_hit_marker_pulse = clampf(damage / 120.0, 0.15, 0.5)
		hit_marker.scale = Vector2.ONE * (1.0 + _hit_marker_pulse)
		_hit_marker_time = HIT_MARKER_SECONDS


func _on_limb_severed(region: StringName) -> void:
	# A lethal torso burst severs the remaining limbs after elimination. Do
	# not append those events over the final TARGET ELIMINATED status.
	if status_label and (health_bar == null or health_bar.value > 0.0):
		status_label.text += "\nSEVERED: " + String(region).replace("_", " ").to_upper()


func _on_target_eliminated() -> void:
	if health_bar:
		health_bar.value = 0.0
	if status_label:
		status_label.text = "TARGET ELIMINATED\nG burst  ·  R to reset"


## The room's weapon entry point: the rack and the harness both use it, so a
## test cannot bypass the manager by reaching the arsenal directly.
func equip_weapon(index: int) -> bool:
	if arsenal == null:
		return false
	return arsenal.equip_weapon(index)


func _take_from_rack() -> void:
	if gun_wall == null or player == null:
		return
	var slot := gun_wall.slot_under_aim(player.camera)
	if slot >= 0:
		equip_weapon(slot)


func _on_weapon_changed(_index: int, _weapon_name: String) -> void:
	_refresh_weapon_label()


func _refresh_weapon_label() -> void:
	if weapon_label == null:
		return
	var gun := ""
	if arsenal:
		gun = arsenal.active_weapon_name()
	var gore := ""
	if dummy and dummy.has_method("style_label"):
		var key := GORE_KEY_STYLES.find(dummy.get_gore_style())
		gore = "%d  %s" % [5 + maxi(key, 0), dummy.style_label()]
	if gore == "":
		weapon_label.text = gun
	else:
		weapon_label.text = gun + "\n" + gore


func _on_dummy_reset() -> void:
	if health_bar:
		health_bar.max_value = dummy.get_max_total_health()
		health_bar.value = dummy.get_total_health()
	if status_label:
		status_label.text = "TARGET RESET\nTARGET READY  ·  LMB fire  ·  G burst"
	if hit_marker:
		hit_marker.modulate.a = 0.0
		hit_marker.scale = Vector2.ONE
		_hit_marker_time = 0.0
		_hit_marker_pulse = 0.0
