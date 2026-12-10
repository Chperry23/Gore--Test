class_name VisceralLab
extends Node3D

## Clean-sheet playable arena for Visceral Gore v2.
## Reuses the room, lighting, FPS controller, and 4 weapons (Assault Rifle,
## Pump Shotgun, Frag Grenade, MAC-10) while running 100% on the brand-new
## VisceralCharacter / VisceralRagdoll / VisceralGib / VisceralBloodSystem stack.

@export var player: GorePlayer
@export var arsenal: GoreArsenal
@export var gun_wall: GoreGunWall
@export var blood_system: VisceralBloodSystem
@export var world_debris: Node3D
@export var status_label: Label
@export var health_bar: ProgressBar
@export var hit_marker: Label
@export var weapon_label: Label
@export var event_feed_label: Label
@export var help_panel: Control

const SKELETON_GORE_SCRIPT := preload("res://systems/visceral_gore/scripts/skeleton_gore_body.gd")

var targets: Array[VisceralCharacter] = []
var primary_target: VisceralCharacter
var skeleton_gore: Node3D

var _hit_marker_t: float = 0.0
var _events: Array[String] = []
var _help_visible: bool = true
var _warmup_node: Node3D
var _warmup_frames: int = 0


func _ready() -> void:
	_install_audio_limiter()
	if world_debris != null:
		world_debris.top_level = true
		world_debris.global_transform = Transform3D.IDENTITY

	_spawn_targets()

	if arsenal != null:
		arsenal.weapon_changed.connect(_on_weapon_changed)
		_refresh_weapon_label()
	if hit_marker != null:
		hit_marker.modulate.a = 0.0
	if status_label != null:
		status_label.text = "VISCERAL GORE v2 READY\n1-4 Weapons · LMB Fire · R Reset"
	if event_feed_label != null:
		event_feed_label.text = ""
	_start_shader_warmup()


func _process(delta: float) -> void:
	if _hit_marker_t > 0.0 and hit_marker != null:
		_hit_marker_t = maxf(0.0, _hit_marker_t - delta)
		var f := _hit_marker_t / 0.24
		hit_marker.modulate.a = f
		hit_marker.scale = Vector2.ONE * (1.0 + 0.35 * f)
	if _warmup_node != null:
		_warmup_frames += 1
		if _warmup_frames >= 3:
			_warmup_node.queue_free()
			_warmup_node = null


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var kc := (event as InputEventKey).keycode
	if kc == KEY_R:
		reset_lab()
	elif kc == KEY_G:
		if primary_target != null and is_instance_valid(primary_target):
			primary_target.explode_body(Vector3.ZERO, 1.1)
	elif kc == KEY_B:
		if primary_target != null and is_instance_valid(primary_target):
			var fwd := Vector3.BACK
			if player != null and is_instance_valid(player):
				fwd = (primary_target.global_position - player.global_position).normalized()
				fwd.y = 0.0
			primary_target.bisect_at_waist(fwd)
	elif kc == KEY_T:
		if primary_target != null and is_instance_valid(primary_target):
			primary_target.patrol_enabled = not primary_target.patrol_enabled
			var st := "PATROL ON" if primary_target.patrol_enabled else "STATIONARY"
			_push_event("AI MODE", st)
	elif kc == KEY_H:
		_help_visible = not _help_visible
		if help_panel != null:
			help_panel.visible = _help_visible
	elif kc == KEY_E:
		_take_from_gun_wall()
	elif kc == KEY_BRACKETLEFT or kc == KEY_BRACKETRIGHT:
		var step := 0.25 if kc == KEY_BRACKETRIGHT else -0.25
		VisceralGoreSettings.intensity = clampf(VisceralGoreSettings.intensity + step, 0.5, 2.0)
		_apply_gore_settings()
		_push_event("GORE INTENSITY", "x%.2f" % VisceralGoreSettings.intensity)
	elif kc == KEY_C:
		VisceralGoreSettings.blood_preset = (VisceralGoreSettings.blood_preset + 1) % VisceralGoreSettings.BLOOD_PRESETS.size()
		_apply_gore_settings()
		_push_event("BLOOD COLOR", VisceralGoreSettings.blood_name())
	elif kc == KEY_F:
		VisceralGoreSettings.fat_enabled = not VisceralGoreSettings.fat_enabled
		_apply_gore_settings()
		_push_event("FAT LAYER", "ON" if VisceralGoreSettings.fat_enabled else "OFF")
	elif kc == KEY_V:
		var on := not VisceralGoreSettings.soak_enabled
		VisceralGoreSettings.soak_enabled = on
		VisceralGoreSettings.streaks_enabled = on
		_apply_gore_settings()
		_push_event("BLOOD SOAK & STREAKS", "ON" if on else "OFF")


func _apply_gore_settings() -> void:
	for t in targets:
		if is_instance_valid(t):
			t.apply_gore_settings()
	if blood_system != null:
		blood_system.apply_settings()


func reset_lab() -> void:
	for group in [&"gore_projectile", &"gore_shell", &"gore_grenade", &"gore_impact"]:
		for n in get_tree().get_nodes_in_group(group):
			n.set_physics_process(false)
			n.set_process(false)
			n.queue_free()
	VisceralGib.clear_all_world_gibs()
	if world_debris != null:
		for ch in world_debris.get_children():
			ch.queue_free()
	if blood_system != null:
		blood_system.clear_all()
	for t in targets:
		if is_instance_valid(t):
			t.reset_character()
	if skeleton_gore != null and is_instance_valid(skeleton_gore):
		skeleton_gore.call("reset_body")
	_events.clear()
	if event_feed_label != null:
		event_feed_label.text = ""
	if status_label != null:
		status_label.text = "VISCERAL GORE v2 READY\n1-4 Weapons · LMB Fire · R Reset"


func _spawn_targets() -> void:
	# Target 01: Primary Patrol Guard in center arena.
	var t1 := VisceralCharacter.new()
	t1.name = "VisceralGuard_01"
	t1.display_name = "GUARD 01"
	t1.position = Vector3(0.0, 0.0, 0.0)
	t1.patrol_enabled = true
	t1.patrol_points = [Vector3(-3.4, 0.0, 1.8), Vector3(3.4, 0.0, 1.8)]
	t1.blood_system = blood_system
	t1.world_debris = world_debris
	t1.player_ref = player
	add_child(t1)
	t1.gore_event.connect(_on_gore_event)
	t1.status_changed.connect(_on_status_changed)
	targets.append(t1)
	primary_target = t1

	# Target 02: Stationary Guard slightly to the left for close-up wound testing!
	var t2 := VisceralCharacter.new()
	t2.name = "VisceralGuard_02"
	t2.display_name = "GUARD 02"
	t2.position = Vector3(-2.6, 0.0, -2.4)
	t2.rotation.y = 0.25
	t2.patrol_enabled = false
	t2.freeze_pose = true
	t2.blood_system = blood_system
	t2.world_debris = world_debris
	t2.player_ref = player
	add_child(t2)
	t2.gore_event.connect(_on_gore_event)
	t2.status_changed.connect(_on_status_changed)
	targets.append(t2)

	# Target 03: Second still guard on the right.
	var t3 := VisceralCharacter.new()
	t3.name = "VisceralGuard_03"
	t3.display_name = "GUARD 03"
	t3.position = Vector3(2.4, 0.0, -2.4)
	t3.rotation.y = -0.25
	t3.patrol_enabled = false
	t3.freeze_pose = true
	t3.blood_system = blood_system
	t3.world_debris = world_debris
	t3.player_ref = player
	add_child(t3)
	t3.gore_event.connect(_on_gore_event)
	t3.status_changed.connect(_on_status_changed)
	targets.append(t3)

	# Target 04: Damage dummy in the middle. Never collapses, so every wound,
	# stripped patch, exposed rib and amputation stays visible while you shoot.
	var t4 := VisceralCharacter.new()
	t4.name = "VisceralDummy"
	t4.display_name = "DUMMY"
	t4.position = Vector3(0.0, 0.0, -3.2)
	t4.rotation.y = 0.0
	t4.patrol_enabled = false
	t4.freeze_pose = true
	t4.no_collapse = true
	t4.blood_system = blood_system
	t4.world_debris = world_debris
	t4.player_ref = player
	add_child(t4)
	t4.gore_event.connect(_on_gore_event)
	t4.status_changed.connect(_on_status_changed)
	targets.append(t4)

	var gore: Node3D = SKELETON_GORE_SCRIPT.new()
	gore.name = "SkeletonGoreBody"
	gore.position = Vector3(0.0, 0.0, 3.15)
	gore.blood_system = blood_system
	add_child(gore)
	skeleton_gore = gore

	if health_bar != null:
		health_bar.max_value = t1.max_health
		health_bar.value = t1.max_health


func _on_status_changed(health: float, max_hp: float, last_zone: String, alive: bool) -> void:
	if health_bar != null:
		health_bar.max_value = max_hp
		health_bar.value = health
	if status_label != null:
		if not alive:
			status_label.text = "ELIMINATED (%s)\nG explode · B bisect · R reset" % last_zone
		else:
			status_label.text = "%s  ·  HP %.0f / %.0f" % [last_zone, health, max_hp]
	if last_zone != "READY":
		_hit_marker_t = 0.24


func _on_gore_event(title: String, detail: String) -> void:
	_push_event(title, detail)


func _push_event(title: String, detail: String) -> void:
	_events.push_front("• %s — %s" % [title, detail])
	if _events.size() > 5:
		_events.resize(5)
	if event_feed_label != null:
		event_feed_label.text = "\n".join(_events)


func _on_weapon_changed(_idx: int, _label: String) -> void:
	_refresh_weapon_label()


func _refresh_weapon_label() -> void:
	if weapon_label == null or arsenal == null:
		return
	var names := ["1 ASSAULT RIFLE", "2 PUMP SHOTGUN", "3 FRAG GRENADE", "4 MAC-10"]
	var active: int = int(arsenal.call("get_active_index")) if arsenal.has_method("get_active_index") else 0
	var out: Array[String] = []
	for i in names.size():
		out.append("[%s]" % names[i] if i == active else names[i])
	weapon_label.text = "   ".join(out)


func _take_from_gun_wall() -> void:
	if gun_wall == null or arsenal == null or player == null:
		return
	var cam := player.get_node_or_null("Camera3D") as Camera3D
	if cam == null:
		return
	if gun_wall.has_method("slot_under_crosshair"):
		var slot: int = int(gun_wall.call("slot_under_crosshair", cam))
		if slot >= 0:
			arsenal.equip_weapon(slot)


func _install_audio_limiter() -> void:
	for i in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, i) is AudioEffectLimiter:
			return
	var lim := AudioEffectLimiter.new()
	lim.ceiling_db = -0.5
	lim.threshold_db = -3.0
	AudioServer.add_bus_effect(0, lim)


## Pre-compiles all 4 Visceral Gore shaders during the first 3 rendered frames
## so the very first gunshot / dismemberment / blood decal has zero GPU hitch.
func _start_shader_warmup() -> void:
	if DisplayServer.get_name() == "headless":
		return
	# A shader compiles on its first draw call, and only objects inside the
	# camera frustum are drawn: the quads sit just past the near plane of the
	# player's camera, too small to cover a pixel.
	var view := player.camera if player != null else null
	if view == null:
		return
	_warmup_node = Node3D.new()
	_warmup_node.name = "ShaderWarmup"
	_warmup_node.position = Vector3(0.0, 0.0, -0.3)
	view.add_child(_warmup_node)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.0005, 0.0005)
	for sh in [
		VisceralCharacter.SHADER_OUTER,
		VisceralCharacter.SHADER_MUSCLE,
		VisceralCharacter.SHADER_ANATOMY,
		VisceralCharacter.SHADER_ANATOMY_MODEL,
		VisceralBloodSystem.SHADER_DECAL,
		VisceralBloodSystem.SHADER_MIST,
	]:
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		var sm := ShaderMaterial.new()
		sm.shader = sh
		mi.material_override = sm
		_warmup_node.add_child(mi)
	# Loose flesh debris uses a triplanar StandardMaterial3D, its own pipeline.
	var flesh := MeshInstance3D.new()
	flesh.mesh = quad
	flesh.material_override = VisceralAnatomyModel.flesh_chunk_material()
	_warmup_node.add_child(flesh)
