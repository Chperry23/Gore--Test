class_name Enemy
extends CharacterBody3D
## One dungeon enemy, driven by an authored scene plus an [EnemyDef] resource.
##
## The rig (body, head, eyes, arms, collision) lives in
## `scenes/entities/enemy.tscn` so it can be posed and re-coloured in the editor;
## archetype numbers live in `data/enemies/*.tres`.
##
## G-09 default: every attack has a >= 0.3 s telegraph that is both visible
## (emissive pulse) and audible. B-06: enemy projectiles are slow (10-12 m/s) so
## they can be dodged rather than tanked.

signal died(enemy: Node3D, position: Vector3)

enum State { IDLE, CHASE, WINDUP, RECOVER }

const SCENE := preload("res://scenes/entities/enemy.tscn")
const DEF_PATH := "res://data/enemies"
const SHADOW_TEXTURE := preload("res://assets/vfx/blob_shadow.png")
## There is no navmesh, so a platform is a wall to a ground enemy. When the
## straight line to the target is blocked, the enemy commits to one side and
## follows the obstacle tangentially. A fan that merely re-picks the heading
## nearest the target each frame presses into the face, and a pocket between a
## crate and a dais can trap it; a committed side walks out of both.
const STEER_RANGE := 2.0
## How far the chosen side must be clear before the enemy commits to it.
const STEER_FOLLOW := 2.5
## The probe is a body, not an ankle. A thin balcony ramp leaves a gap underneath
## and a gap above it, so a two-ray test passed under and over the same slab the
## 1.45 m capsule could not cross. The spacing is under the 0.43 m vertical
## extent of a 35.3-degree 0.35 m slab, so no walkable height is missed. Six rays
## per probe measured no frame cost: 144.97 fps at 24x18 against 144.81 with
## three.
const STEER_BODY_HEIGHTS := [0.1, 0.4, 0.7, 1.0, 1.3, 1.4]
## Hold a chosen heading briefly so two marginal rays cannot flip it every frame.
const STEER_HOLD := 0.3
## A side that stays blocked this long is the wrong way around the obstacle.
const STEER_FLIP_TIME := 0.8
## A kick shove at or above this resistance is a nudge, not an interrupt. The
## forge boss sits at 0.8, so the boot moves it slightly but it keeps its brain.
const SHOVE_INTERRUPT_RESISTANCE := 0.5
## Extra recovery after the shove ends. It is short enough to keep a kick a
## combo opener rather than a free kill, and long enough that the enemy cannot
## instantly retaliate into the recoil.
const SHOVE_RECOVER_TIME := 0.3

## Clips in the CC0 creature pack, keyed by brain role. The frog has no walk
## cycle, so it hops; the wasp is always flying.
const ANIMATIONS := {
	&"thrall": {
		"idle": "RatArmature|Rat_Idle", "walk": "RatArmature|Rat_Walk",
		"run": "RatArmature|Rat_Run", "attack": "RatArmature|Rat_Attack",
		"death": "RatArmature|Rat_Death",
	},
	&"brute": {
		"idle": "FrogArmature|Frog_Idle", "move": "FrogArmature|Frog_Jump",
		"attack": "FrogArmature|Frog_Attack", "death": "FrogArmature|Frog_Death",
	},
	&"archer": {
		"idle": "WaspArmature|Wasp_Flying", "move": "WaspArmature|Wasp_Flying",
		"attack": "WaspArmature|Wasp_Attack", "death": "WaspArmature|Wasp_Death",
	},
	&"boss_stone": {
		"idle": "SpiderArmature|Spider_Idle", "walk": "SpiderArmature|Spider_Walk",
		"attack": "SpiderArmature|Spider_Attack", "death": "SpiderArmature|Spider_Death",
	},
	&"boss_crypt": {
		"idle": "WaspArmature|Wasp_Flying", "move": "WaspArmature|Wasp_Flying",
		"attack": "WaspArmature|Wasp_Attack", "death": "WaspArmature|Wasp_Death",
	},
	&"sump": {
		"idle": "Idle", "move": "Carry", "attack": "Hurl", "death": "Collapse",
	},
	&"boss_forge": {
		"idle": "FrogArmature|Frog_Idle", "move": "FrogArmature|Frog_Jump",
		"attack": "FrogArmature|Frog_Attack", "death": "FrogArmature|Frog_Death",
	},
}
const LOOPING_CLIPS := ["idle", "walk", "run", "move"]

static var _defs: Array[EnemyDef] = []
## Imported rig materials are shared per source surface and tint. Hit flash and
## windup use a per-enemy overlay instead of repainting the shared base, so one
## enemy's telegraph cannot light every enemy of the same archetype.
static var _material_cache := {}


## Process-scoped cache; probes call this after the world is gone. The game
## itself keeps it for the session so a doorway never re-uploads a material.
static func clear_material_cache() -> void:
	_material_cache.clear()

@onready var _collision: CollisionShape3D = $Collision
@onready var _visual: Node3D = $Visual

## The creature mesh is built per archetype from the CC0 model pack. The base
## material is shared by source surface and tint; the flash/windup material is
## an overlay owned by this enemy.
var _model: Node3D
var _mesh_nodes: Array[MeshInstance3D] = []
var _overlay_material: StandardMaterial3D
var _overlay_active := false
var _windup_glow := false
var _ambient_glow := Color.TRANSPARENT
var _ambient_glow_energy := 0.0
var _model_base_y := 0.0
## Flying rigs hover at their spawn altitude and carry their collider around the
## visible body rather than on the floor.
var _flying := false

var type_id := "thrall"
var target: Player
var max_health := 30.0
var health := 30.0
var damage := 12.0
var speed := 3.5
var attack_range := 1.9
var windup_time := 0.35
var recover_time := 0.75
var is_ranged := false
## J-13: flat armour; a player projectile subtracts its barrel penetration first.
var armor := 0.0
var stagger_resistance := 0.0
var stagger_time := 0.45
var burn_tick_seconds := 0.5
## J-11 live status state. Burn is a dot; stagger interrupts a wind-up.
var burn_dps := 0.0
var burn_timer := 0.0
var stagger_timer := 0.0
var _burn_accum := 0.0
var _status_label: Label3D

@export_group("Status")
@export var stagger_damping := 28.0
@export var stagger_cooldown := 0.35
@export var status_label_gap := 0.5
@export var status_label_font_size := 28

var _def: EnemyDef
## The visceral gore model (wounds, internals, severing) on this creature.
var gore_body: CreatureBody
## What the next take_damage was: bullet, pellet, blast, blunt or slash. Set by
## the attacker just before it calls take_damage, then reset to bullet.
var next_hit_kind: StringName = &"bullet"
## Elemental buff, or null. Assigned by the elemental level before _ready.
var element: ElementDef
var _element_aura: ElementAura
var _state := State.IDLE
var _timer := 0.0
var _cooldown := 0.0
var _shove_timer := 0.0
var _shove_velocity := Vector3.ZERO
## A resistant boss gets the nudge impulse but keeps its brain and timers.
## Normal enemies hand the body to the shove branch for its short lifetime.
var _shove_controls_brain := false
var _hit_flash := 0.0
var _strafe := 1.0
var _stuck := 0.0
var _steer_side := 0.0
var _steer_flip := 0.0
var _steer_dir := Vector3.ZERO
var _steer_hold := 0.0
var _base_color := Color.WHITE
var _eye_color := Color(1.0, 0.5, 0.3)
var _bob := 0.0
var _alive := true
var _animator: AnimationPlayer
var _anim_name := ""
## Role -> clip name, resolved once when the rig is built instead of on every
## animation decision. Values are only stored when the player actually has them.
var _clips := {}
## -1 hidden, 1 burn, 2 stagger, 3 both. The label only repaints on a change.
var _status_code := -1


# ---------------------------------------------------------------- archetypes

static func defs() -> Array[EnemyDef]:
	if _defs.is_empty():
		for resource in ContentFiles.load_all(DEF_PATH):
			var def := resource as EnemyDef
			if def != null:
				_defs.append(def)
	return _defs


## Spawns the authored rig; call configure() before adding it to the tree.
static func spawn() -> Enemy:
	return SCENE.instantiate() as Enemy


static func def_by_id(id: StringName) -> EnemyDef:
	for def in defs():
		if def.id == id:
			return def
	return null


## G-12: exactly one authored boss per zone.
static func boss_for_zone(zone: int) -> EnemyDef:
	for def in defs():
		if def.is_boss and def.boss_zone == zone:
			return def
	return null


## Weighted by tier against the zone: a tier-2 brute is common in the forge and
## absent from the first floor.
static func pick_type(zone: int, depth: int, rng: RandomNumberGenerator) -> String:
	var pool: Array[String] = []
	for def in defs():
		if def.is_boss:
			continue
		var weight := 4 - absi(def.tier - zone) * 2 + def.spawn_weight_bonus
		if depth >= 4 and def.tier >= 1:
			weight += 1
		for i in maxi(0, weight):
			pool.append(String(def.id))
	if pool.is_empty():
		return "thrall"
	return pool[rng.randi_range(0, pool.size() - 1)]


func configure(type_name: String, depth: int, zone: int) -> void:
	_def = def_by_id(StringName(type_name))
	if _def == null:
		_def = def_by_id(&"thrall")
	if _def == null:
		return
	type_id = String(_def.id)
	var depth_scale := 1.0 + float(depth) * 0.06
	max_health = _def.max_health * depth_scale * GameState.ascension_health_multiplier()
	health = max_health
	damage = _def.damage * (1.0 + float(zone) * 0.12) * GameState.ascension_damage_multiplier()
	speed = _def.speed
	attack_range = _def.attack_range
	windup_time = _def.windup
	recover_time = _def.recover
	is_ranged = _def.ranged
	armor = _def.armor
	stagger_resistance = _def.stagger_resistance
	stagger_time = _def.stagger_time
	burn_tick_seconds = _def.burn_tick_seconds
	_base_color = _def.body_color
	if zone == 1:
		_base_color = _base_color.lerp(Color(0.3, 0.55, 0.5), 0.35)
	elif zone == 2:
		_base_color = _base_color.lerp(Color(0.6, 0.3, 0.15), 0.35)
	_eye_color = _def.eye_color


func _ready() -> void:
	collision_layer = 4
	collision_mask = 1
	floor_snap_length = 0.4
	if _def == null:
		configure("thrall", 0, 0)
	_apply_rig()
	_status_label = Label3D.new()
	_status_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_status_label.no_depth_test = true
	_status_label.font_size = status_label_font_size
	_status_label.modulate = Color(1.0, 0.55, 0.2)
	_status_label.outline_size = 6
	_status_label.position = Vector3(0, _collider_top() + status_label_gap, 0)
	_status_label.visible = false
	add_child(_status_label)
	# Every geometry node under a moving enemy receives GI but must not inject
	# into SDFGI. This includes the rig, its contact shadow and the status label.
	GIContract.disable_dynamic(self)


func _apply_rig() -> void:
	var size := _def.body_size
	var capsule := CapsuleShape3D.new()
	capsule.radius = size.x * 0.45
	capsule.height = size.y
	_collision.shape = capsule
	_collision.position = Vector3(0, size.y * 0.5, 0)
	_visual.scale = Vector3.ONE

	_model = EnemyModels.spawn(type_id, size, _def.model_scale)
	_model.position.y += _def.model_offset_y
	_visual.add_child(_model)
	# A soft contact shadow grounds hovering and crouched rigs; without it the
	# wasp boss reads as a cut-out floating in the room.
	var shadow := MeshInstance3D.new()
	shadow.name = "GroundShadow"
	var shadow_quad := QuadMesh.new()
	shadow_quad.size = Vector2(size.x * 0.95, size.z * 0.95)
	var shadow_material := StandardMaterial3D.new()
	shadow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shadow_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	shadow_material.albedo_texture = SHADOW_TEXTURE
	shadow_material.albedo_color = Color(1, 1, 1, 0.8)
	shadow_quad.material = shadow_material
	shadow.mesh = shadow_quad
	shadow.rotation_degrees.x = -90.0
	shadow.position.y = 0.025
	add_child(shadow)
	_model_base_y = _model.position.y
	_setup_animations()
	_mesh_nodes.clear()
	gore_body = CreatureBody.new()
	gore_body.name = "GoreBody"
	if element != null:
		gore_body.set_element(element.glow_color, element.rim_energy, element.skin_pattern,
			element.blood_color, element.blood_glow, element.blood_mix)
	add_child(gore_body)
	var tint := _tinted()
	if element != null:
		tint = tint.lerp(element.tint, element.tint_strength)
	if not gore_body.setup(self, _model, CreatureGoreProfile.for_id(type_id), tint, max_health):
		gore_body.queue_free()
		gore_body = null
	for node in _model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if gore_body == null or not gore_body.owns_mesh(mesh):
			var source := mesh.get_active_material(0) as StandardMaterial3D
			mesh.material_override = _shared_material(source, tint)
		_mesh_nodes.append(mesh)
	if element != null:
		_element_aura = ElementAura.new()
		_element_aura.name = "ElementAura"
		add_child(_element_aura)
		_element_aura.setup(self, element, _def.body_size)
	_set_overlay(Color.WHITE, 0.0, 0.0)
	# A wasp rig is modelled around its flight centre, so the floor-sized capsule
	# left the hitbox metres below the body: shots at the hornet flew underneath
	# it. Fit the collider to the rendered mesh instead of the archetype box.
	_flying = EnemyModels.is_flying(type_id)
	if _flying:
		_fit_flying_collider()


## Fits the capsule to the visible body of a hovering rig, so what the player
## aims at is what the projectile can hit.
func _fit_flying_collider() -> void:
	var bounds := _model_bounds()
	var capsule := _collision.shape as CapsuleShape3D
	if capsule == null or bounds.size.y <= 0.01:
		return
	capsule.height = clampf(bounds.size.y, 0.8, 4.5)
	capsule.radius = clampf(minf(bounds.size.x, bounds.size.z) * 0.3, 0.3, 0.65)
	_collision.position = Vector3(0, bounds.get_center().y, 0)


## Bounds of the rendered creature in the enemy's own space, so a rig whose pivot
## is not its feet still gets a collider around the body you can see.
func _model_bounds() -> AABB:
	var bounds := AABB()
	var first := true
	var stack: Array = [[_model, _model.transform]]
	while not stack.is_empty():
		var entry: Array = stack.pop_back()
		var node: Node = entry[0]
		var xf: Transform3D = entry[1]
		if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
			var local: AABB = xf * (node as MeshInstance3D).get_aabb()
			if first:
				bounds = local
				first = false
			else:
				bounds = bounds.merge(local)
		for child in node.get_children():
			var child_xf := xf
			if child is Node3D:
				child_xf = xf * (child as Node3D).transform
			stack.append([child, child_xf])
	return bounds


func _collider_top() -> float:
	var capsule := _collision.shape as CapsuleShape3D
	if capsule == null:
		return _def.body_size.y
	return _collision.position.y + capsule.height * 0.5


## Zone and archetype colour read through the creature's own texture rather than
## replacing it: albedo multiplies the baked texture.
func _tinted() -> Color:
	return Color(1, 1, 1).lerp(_base_color.lightened(0.45), 0.25)


## One base material per source surface/tint shared across every enemy of the
## same archetype and zone. SDFGI and the renderer see one material instead of
## a duplicate per body, while the overlay below keeps flashes local.
func _shared_material(source: StandardMaterial3D, color: Color) -> StandardMaterial3D:
	var source_id := source.get_instance_id() if source != null else 0
	var key := "%d:%s" % [source_id, color.to_html(false)]
	if _material_cache.has(key):
		return _material_cache[key] as StandardMaterial3D
	var material: StandardMaterial3D
	if source != null:
		material = source.duplicate() as StandardMaterial3D
	else:
		material = StandardMaterial3D.new()
	material.albedo_color = color
	_material_cache[key] = material
	return material


func _ensure_overlay() -> StandardMaterial3D:
	if _overlay_material == null:
		_overlay_material = StandardMaterial3D.new()
		_overlay_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_overlay_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_overlay_material.albedo_color = Color(1, 1, 1, 0)
		_overlay_material.emission_enabled = true
		_overlay_material.emission = Color.WHITE
		_overlay_material.emission_energy_multiplier = 0.0
		_overlay_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _overlay_material


func _set_overlay(color: Color, alpha: float, glow: float) -> void:
	if alpha <= 0.001 and glow <= 0.001:
		if _overlay_active:
			for mesh in _mesh_nodes:
				if is_instance_valid(mesh):
					mesh.material_overlay = null
			_overlay_active = false
		return
	var overlay := _ensure_overlay()
	overlay.albedo_color = Color(color.r, color.g, color.b, alpha)
	overlay.emission = color
	overlay.emission_energy_multiplier = glow
	for mesh in _mesh_nodes:
		if is_instance_valid(mesh):
			mesh.material_overlay = overlay
	_overlay_active = true


## A hit flash wins over the windup glow; the overlay is the only thing that
## changes, so the shared base material stays stable across the whole wave.
func _refresh_overlay() -> void:
	if _hit_flash > 0.0:
		_set_overlay(Color.WHITE, 0.55 * _hit_flash, 1.6 * _hit_flash)
	elif _windup_glow:
		_set_overlay(_eye_color, 0.30, 0.45)
	elif _ambient_glow_energy > 0.0:
		_set_overlay(_ambient_glow, 0.08, _ambient_glow_energy)
	else:
		_set_overlay(Color.WHITE, 0.0, 0.0)


## Boss silhouette glow, kept on the per-enemy overlay so the shared base
## material remains common to every creature of that archetype.
func set_ambient_glow(color: Color, energy: float) -> void:
	_ambient_glow = color
	_ambient_glow_energy = energy
	_refresh_overlay()


# ---------------------------------------------------------------- brain

func _physics_process(delta: float) -> void:
	if not _alive:
		return
	_tick_burn(delta)
	if not _alive:
		return
	if stagger_timer > 0.0:
		stagger_timer = maxf(0.0, stagger_timer - delta)
	_update_status_label()
	if _cooldown > 0.0:
		_cooldown -= delta
	_tick_hit_flash(delta)

	if _flying:
		# Hovering: the collider is around the body, not standing on the floor, so
		# gravity would drag the hornet out of the air it is drawn in.
		velocity.y = 0.0
	elif not is_on_floor():
		velocity.y -= 18.0 * delta

	# A kick shove owns the body for its short lifetime. It bypasses the brain,
	# but not gravity, so a shoved enemy can be sent off a ledge and fall.
	if _shove_timer > 0.0:
		_shove_timer = maxf(0.0, _shove_timer - delta)
		if _shove_controls_brain:
			velocity.x = _shove_velocity.x
			velocity.z = _shove_velocity.z
			_animate(delta)
			move_and_slide()
			return

	if target == null or target.dead:
		_coast_to_stop(delta)
		move_and_slide()
		return

	_think(delta)
	_animate(delta)
	move_and_slide()
	_detect_stuck(delta)


## Damage-over-time ticks on the enemy's own clock, so a burn keeps killing even
## while the creature is staggered or out of sight.
func _tick_burn(delta: float) -> void:
	if burn_timer <= 0.0:
		return
	burn_timer = maxf(0.0, burn_timer - delta)
	_burn_accum += delta
	while _burn_accum >= burn_tick_seconds and _alive:
		_burn_accum -= burn_tick_seconds
		take_damage(burn_dps * burn_tick_seconds, global_position, Vector3.ZERO, true)


## BURN / STAGGER is a Label3D, and setting its text relays out the glyphs. Only
## touch it when the combination actually changes on this enemy.
func _update_status_label() -> void:
	if _status_label == null:
		return
	var code := (1 if burn_timer > 0.0 else 0) | (2 if stagger_timer > 0.0 else 0)
	if code == _status_code:
		return
	_status_code = code
	_status_label.visible = code != 0
	if code == 0:
		return
	_status_label.text = "BURN + STAGGER" if code == 3 else ("BURN" if code == 1 else "STAGGER")
	_status_label.modulate = Color(1.0, 0.45, 0.15) if (code & 1) != 0 else Color(0.65, 0.9, 1.0)


func _tick_hit_flash(delta: float) -> void:
	if _hit_flash <= 0.0:
		return
	_hit_flash = maxf(0.0, _hit_flash - delta * 4.0)
	_refresh_overlay()


func _coast_to_stop(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 20.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 20.0 * delta)


func _think(delta: float) -> void:
	if stagger_timer > 0.0:
		velocity.x = move_toward(velocity.x, 0.0, stagger_damping * delta)
		velocity.z = move_toward(velocity.z, 0.0, stagger_damping * delta)
		return
	var to_target := target.global_position - global_position
	var flat := Vector3(to_target.x, 0.0, to_target.z)
	var distance := flat.length()
	var direction := flat.normalized() if distance > 0.01 else Vector3.FORWARD
	_face(direction, delta)

	match _state:
		State.IDLE:
			if distance < 26.0:
				_state = State.CHASE
		State.CHASE:
			if _cooldown <= 0.0 and distance <= attack_range:
				_begin_windup()
			else:
				_approach(direction, distance, delta)
		State.WINDUP:
			_timer -= delta
			velocity.x = move_toward(velocity.x, 0.0, 30.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 30.0 * delta)
			if _timer <= 0.0:
				_attack()
				_state = State.RECOVER
				_timer = recover_time
		State.RECOVER:
			_timer -= delta
			# A shoved or shot enemy can enter RECOVER with real speed; bleed it
			# off instead of sliding for the whole recovery window.
			velocity.x = move_toward(velocity.x, 0.0, 18.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 18.0 * delta)
			if _timer <= 0.0:
				_state = State.CHASE


func _approach(direction: Vector3, distance: float, delta: float) -> void:
	var wish := direction
	# Only ground melee walks; ranged holds its band and flyers ignore the floor.
	if not is_ranged and is_on_floor():
		wish = _steer_around(wish)
	if is_ranged:
		# Hold a band between 6 and 9 metres and strafe while shooting.
		if distance < 6.0:
			wish = -direction
		elif distance > 9.5:
			wish = direction
		else:
			wish = direction.cross(Vector3.UP) * _strafe
	var desired := wish.normalized() * speed
	velocity.x = move_toward(velocity.x, desired.x, 22.0 * delta)
	velocity.z = move_toward(velocity.z, desired.z, 22.0 * delta)


## Returns a heading that makes progress toward [param wish] instead of into the
## first platform in the way. The fan is sampled every physics frame, which is
## cheap (nine rays) and keeps the choice current as the enemy moves.
func _steer_around(wish: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	var from := global_position
	if _heading_clear(space, from, wish, STEER_RANGE):
		_steer_side = 0.0
		_steer_flip = 0.0
		_steer_hold = 0.0
		_steer_dir = Vector3.ZERO
		return wish
	if _steer_hold > 0.0:
		_steer_hold -= get_physics_process_delta_time()
		return _steer_dir
	var left := wish.rotated(Vector3.UP, PI * 0.5)
	var right := wish.rotated(Vector3.UP, -PI * 0.5)
	if _steer_side == 0.0:
		var left_clear := _heading_clear(space, from, left, STEER_FOLLOW)
		var right_clear := _heading_clear(space, from, right, STEER_FOLLOW)
		if left_clear != right_clear:
			# Take the side with room to walk, not the side the target is on: the
			# target is behind the obstacle by definition.
			_steer_side = 1.0 if left_clear else -1.0
		else:
			# Both open, or both tight. A fixed right-hand rule is deterministic
			# and cannot oscillate between two equally good sides.
			_steer_side = -1.0
	var tangent := left if _steer_side > 0.0 else right
	if _heading_clear(space, from, tangent, STEER_FOLLOW):
		_steer_flip = 0.0
		_steer_commit(tangent)
		return tangent
	# The committed side is blocked. Widen the search on that side first, so a
	# corner is rounded instead of the enemy flipping straight back.
	var side := _steer_side
	for spread in [PI * 0.25, PI * 0.4, PI * 0.6, PI * 0.8]:
		for s in [side, -side]:
			var candidate := wish.rotated(Vector3.UP, s * spread)
			if _heading_clear(space, from, candidate, STEER_RANGE):
				_steer_commit(candidate)
				return candidate
	_steer_flip += get_physics_process_delta_time()
	if _steer_flip > STEER_FLIP_TIME:
		_steer_side = -side
		_steer_flip = 0.0
	# Boxed in on every heading: back out so the next frame can see past the
	# pocket instead of pressing into it.
	_steer_commit(-wish, 0.2)
	return -wish


func _steer_commit(direction: Vector3, hold := STEER_HOLD) -> void:
	_steer_dir = direction
	_steer_hold = hold


func _heading_clear(space: PhysicsDirectSpaceState3D, from: Vector3,
		heading: Vector3, length: float) -> bool:
	var flat := Vector3(heading.x, 0.0, heading.z)
	if flat.length_squared() < 0.0001:
		return true
	flat = flat.normalized()
	for height in STEER_BODY_HEIGHTS:
		var start := from + Vector3(0.0, height, 0.0)
		var query := PhysicsRayQueryParameters3D.create(start, start + flat * length, 1, [get_rid()])
		query.collide_with_areas = false
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		# The target is what the enemy is trying to reach, not an obstacle.
		if hit.get("collider") != target:
			return false
	return true


func _face(direction: Vector3, delta: float) -> void:
	if direction.length() < 0.01:
		return
	var target_yaw := atan2(-direction.x, -direction.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, 9.0 * delta)


func _begin_windup() -> void:
	_state = State.WINDUP
	_timer = windup_time
	Sfx.play_at("windup", global_position, -8.0, randf_range(0.9, 1.15))
	_windup_glow = true
	_refresh_overlay()


func _attack() -> void:
	_windup_glow = false
	_refresh_overlay()
	_cooldown = recover_time + 0.2
	if is_ranged:
		_fire_projectile()
	else:
		_melee()


func _melee() -> void:
	var distance := global_position.distance_to(target.global_position)
	if distance > attack_range + 0.9:
		return
	target.take_damage(damage, global_position, (target.global_position - global_position).normalized())
	if _element_aura != null:
		_element_aura.on_attack_hit(target)
	Sfx.play_at("hit_flesh", global_position, -4.0)


func _fire_projectile() -> void:
	if target == null:
		return
	var origin := global_position + Vector3(0, 1.3, 0)
	var aim := (target.global_position + Vector3(0, 1.2, 0) - origin).normalized()
	# B-06 default: slow, visible, dodgeable.
	var parent := get_parent() as Node3D
	if parent == null:
		return
	var bullet := ProjectilePool.acquire(parent)
	if bullet == null:
		return
	bullet.tint = Color(0.5, 0.9, 1.0) if type_id == "archer" else Color(1.0, 0.4, 0.2)
	if type_id == "sump":
		bullet.tint = Color(0.55, 1.0, 0.2)
	bullet.damage = damage
	if element != null:
		bullet.tint = element.glow_color
		bullet.set_meta(&"element", element)
	elif bullet.has_meta(&"element"):
		bullet.remove_meta(&"element")
	bullet.global_position = origin
	bullet.setup(aim, 11.0, damage, false)
	Sfx.play_at("enemy_shot", origin, -4.0, randf_range(0.9, 1.1))


func _animate(delta: float) -> void:
	var moving := velocity.x * velocity.x + velocity.z * velocity.z > 1.0
	_bob += delta * (9.0 if moving else 2.5)
	if _model == null:
		return
	# The skeletal clip carries locomotion now; the bob is only a light layer so
	# the creature still feels planted on the floor.
	_model.position.y = _model_base_y + absf(sin(_bob)) * (0.02 if moving else 0.008)
	_model.rotation.z = sin(_bob * 0.5) * (0.02 if moving else 0.008)
	_update_animation(moving)


func _setup_animations() -> void:
	_animator = null
	_clips.clear()
	if _model == null:
		return
	_animator = _model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _animator == null:
		return
	_animator.stop()
	_cache_clips()
	for role in LOOPING_CLIPS:
		var clip: String = _clips.get(role, "")
		if clip != "":
			_animator.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_play("idle")


## Resolve the role -> clip table once per enemy. The old version looked it up
## (and converted the type id to a StringName) on every animation change.
func _cache_clips() -> void:
	var table: Dictionary = ANIMATIONS.get(StringName(type_id), ANIMATIONS[&"thrall"])
	for role in ["idle", "walk", "run", "move", "attack", "death"]:
		var clip := String(table.get(role, ""))
		if clip != "" and _animator.has_animation(clip):
			_clips[role] = clip


func _clip(role: String) -> String:
	return String(_clips.get(role, ""))


func _play(role: String) -> void:
	if _animator == null:
		return
	var clip := _clip(role)
	if clip == "" or not _animator.has_animation(clip):
		return
	if _anim_name == clip and _animator.is_playing():
		return
	_anim_name = clip
	_animator.speed_scale = 1.0
	_animator.play(clip, 0.12)


func _update_animation(moving: bool) -> void:
	if _animator == null:
		return
	if _state == State.WINDUP:
		_play("attack")
		return
	if not moving:
		_play("idle")
		return
	if _clip("run") != "" and speed >= 4.0:
		_play("run")
	elif _clip("walk") != "":
		_play("walk")
	elif _clip("move") != "":
		_play("move")
	else:
		_play("idle")
	_animator.speed_scale = clampf(speed / 3.5, 0.65, 1.5)


func _detect_stuck(delta: float) -> void:
	if velocity.length_squared() < 1.0 and _state == State.CHASE:
		_stuck += delta
		if _stuck > 0.4:
			_stuck = 0.0
			_strafe *= -1.0
			velocity.x += randf_range(-2.0, 2.0)
			velocity.z += randf_range(-2.0, 2.0)
	else:
		_stuck = 0.0


# ---------------------------------------------------------------- damage

## The deliberate kick shove. Strength and interrupt scale with resistance: a
## normal enemy is displaced at the full 8 m/s and falls into RECOVER; the forge
## boss (0.8) only takes a 1.6 m/s nudge and keeps its wind-up. The shove owns
## horizontal motion until its timer ends, which is what makes the boot feel
## like a physical push rather than an extra damage number.
func apply_shove(direction: Vector3, strength: float, duration: float) -> void:
	if not _alive or strength <= 0.0 or duration <= 0.0:
		return
	var flat := Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() < 0.0001:
		return
	flat = flat.normalized()
	var resistance := clampf(stagger_resistance, 0.0, 1.0)
	var scale := 1.0 - resistance
	if scale <= 0.0:
		return
	_shove_velocity = flat * strength * scale
	_shove_timer = duration
	_shove_controls_brain = resistance < SHOVE_INTERRUPT_RESISTANCE
	if not _shove_controls_brain:
		# Keep the boss's wind-up and timers running. The boot is still felt as
		# a small one-off velocity change, not a 0.22 s turn skip.
		velocity.x += _shove_velocity.x
		velocity.z += _shove_velocity.z
		return
	_windup_glow = false
	_refresh_overlay()
	_state = State.RECOVER
	_timer = maxf(_timer, SHOVE_RECOVER_TIME)
	_cooldown = maxf(_cooldown, SHOVE_RECOVER_TIME)


func take_damage(amount: float, hit_position: Vector3, direction: Vector3, status_tick := false) -> void:
	if not _alive:
		return
	var before := health
	health -= amount
	var kind := next_hit_kind
	next_hit_kind = &"bullet"
	if status_tick:
		if health <= 0.0:
			_die()
		return
	_hit_flash = 1.0
	_refresh_overlay()
	var parent := get_parent()
	if gore_body != null and Gore.enabled():
		var overkill := maxf(0.0, amount - maxf(0.0, before)) / maxf(1.0, max_health)
		gore_body.hit(amount, hit_position, direction, kind, health <= 0.0, overkill)
	elif parent is Node3D:
		Gore.hit_effect(parent as Node3D, hit_position, Color(0.65, 0.08, 0.06))
	if _element_aura != null:
		_element_aura.on_hit(hit_position)
	# Knockback scales with damage, resisted by heavier enemies (G-15).
	var resist := 1.0 / maxf(1.0, health_max_ratio())
	velocity += direction.normalized() * clampf(amount * 0.06, 0.5, 4.0) * resist
	Sfx.play_at("enemy_hit", hit_position, -7.0, randf_range(0.92, 1.06))
	if health <= 0.0:
		_die()


func health_max_ratio() -> float:
	return max_health / 30.0


func armor_value() -> float:
	return armor


## J-11: called by a player projectile after the damage number is resolved.
func apply_status(burn_dps_in: float, burn_seconds_in: float, stagger_force: float) -> void:
	if burn_dps_in > 0.0 and burn_seconds_in > 0.0:
		burn_dps = maxf(burn_dps, burn_dps_in)
		burn_timer = maxf(burn_timer, burn_seconds_in)
		_burn_accum = minf(_burn_accum, burn_tick_seconds)
	if stagger_force > stagger_resistance:
		stagger_timer = maxf(stagger_timer, stagger_time)
		_state = State.CHASE
		_timer = 0.0
		_cooldown = maxf(_cooldown, stagger_cooldown)
		_hit_flash = 1.0


func _die() -> void:
	if not _alive:
		return
	_alive = false
	collision_layer = 0
	var parent := get_parent()
	if _element_aura != null:
		_element_aura.on_death()
	if gore_body != null and Gore.enabled():
		pass
	elif parent is Node3D:
		Gore.spawn_gibs(global_position + Vector3(0, 0.8, 0), Color(0.6, 0.08, 0.06), 5)
		Gore.spawn_blood(parent as Node3D, global_position + Vector3(0, 1.0, 0), Color(0.65, 0.06, 0.05), 18)
		Gore.add_decal(parent as Node3D, global_position, Color(0.6, 0.05, 0.05))
	Sfx.play_at("enemy_die", global_position, -3.0, randf_range(0.9, 1.1))
	Sfx.play_at("gib", global_position, -6.0, randf_range(0.9, 1.1))
	GameState.kills += 1
	velocity = Vector3.ZERO
	var wait := 0.45
	var death_clip := _clip("death")
	if gore_body != null and gore_body.was_burst():
		wait = 0.05
	elif _animator != null and death_clip != "" and _animator.has_animation(death_clip):
		_animator.speed_scale = 1.0
		_animator.play(death_clip, 0.08)
		wait = maxf(0.35, _animator.get_animation(death_clip).length)
	# Leave the body long enough for the death clip to read, then remove it.
	died.emit(self, global_position)
	await get_tree().create_timer(wait).timeout
	if gore_body != null and is_instance_valid(gore_body):
		gore_body.leave_corpse()
	queue_free()


func is_alive() -> bool:
	return _alive


func display_name() -> String:
	return String(_def.display_name) if _def != null else type_id.capitalize()
