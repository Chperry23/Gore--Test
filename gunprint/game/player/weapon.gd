class_name Weapon
extends Node3D
## The gun. Every number comes from the [BuildDef] + [PartDef] resources, so a
## new part changes the feel without touching this file (docs/03).
##
## Base values are the "no parts" gun; parts add flat modifiers on top (C-12),
## then the result is clamped to the ranges in docs/02.

signal trigger_pulled

## Viewmodel look lag. Pixels of mouse motion become centimetres of trailing
## offset; the clamp is what stops a fast flick from throwing the gun off-frame,
## and the settle rate is what makes the return feel like weight instead of lag.
const SWAY_PER_PIXEL := 0.02
const MAX_SWAY := 1.5
const SWAY_SETTLE := 18.0
## Titanfall cants the gun through a slide as a subconscious reminder of the
## body; the camera cannot roll this far without nausea, the viewmodel can.
const SLIDE_CANT := 30.0

const CASING_SCENE := preload("res://scenes/vfx/shotgun_casing.tscn")
const GRENADE_SCRIPT := preload("res://game/combat/grenade.gd")
const ROCKET_PROP := preload("res://scenes/props/rocket_prop.tscn")

@export var tuning: WeaponTuning

var build: BuildDef
var catalog: Array[PartDef] = []
var stats := {}
var magazine := 0
## Ammo lives in GameState's pools. `reserve` is kept as a property so the HUD,
## the save snapshot and the existing tests keep the same call shape.
var loaded_ammo: StringName = &"9mm"
var reserve: int:
	get:
		return GameState.ammo_pool(loaded_ammo)
	set(value):
		if loaded_ammo != &"":
			GameState.set_ammo_pool(loaded_ammo, value)
var heat := 0.0
var jamming := 0.0
var reloading := 0.0
var active := true
var projectile_parent: Node3D
var shooter: Node3D

@onready var _viewmodel: Node3D = $Viewmodel
@onready var _parts: Node3D = $Viewmodel/Parts
@onready var _fill: OmniLight3D = $Viewmodel/Fill
@onready var _flash: OmniLight3D = $Viewmodel/Flash
@onready var _muzzle_flash: MuzzleFlash = $Viewmodel/MuzzleFlash
@onready var _muzzle: Marker3D = $Viewmodel/Muzzle
@onready var _arms: ViewmodelArms = $Viewmodel/Arms

var _cooldown := 0.0
var _muzzle_point := Vector3(0.0, 0.0, -0.5)
var _flash_time := 0.0
var _heat_warned := false
var _kick := 0.0
var _caliber := &"9mm"
var _suppressed := false
var _viewmodel_base := Vector3.ZERO
var _viewmodel_base_rotation := Vector3.ZERO
var _heavy := false
var _pellets := 1
var _family: StringName = &"pistol"
var _barrels: Array = []
var _ballistic: Array = []
var _launcher: Dictionary = {}
var _barrel_damage: Array[float] = []
var _volley_cost := 0
var _muzzle_by_index := {}
var _launcher_cooldown := 0.0
var _bob := 0.0
var _sway := Vector2.ZERO
var _dip := 0.0
var _cant := 0.0

@export_group("Recoil")
@export var recoil_pitch_degrees := 12.0
@export var recoil_yaw_degrees := 6.0
@export var recoil_reset_time := 0.35
@export_range(0.0, 1.0, 0.05) var handling_recoil_scale := 0.65

@export_group("Viewmodel")
@export var bob_height := 0.004
@export var bob_speed := 4.0
@export var bob_idle_speed := 1.0

var _recoil_index := 0
var _since_shot := 0.0


func _ready() -> void:
	if tuning == null:
		tuning = GameState.weapon_tuning
	if _viewmodel != null:
		_viewmodel_base = _viewmodel.position
		_viewmodel_base_rotation = _viewmodel.rotation_degrees
	# Do not build a placeholder silhouette here: Player.equip() follows in the
	# same frame and would queue_free it immediately, leaving an orphaned gun
	# whose meshes outlive the scene at shutdown. Build once, when equipped.
	if build != null:
		_build_viewmodel()
	_configure_viewmodel_render()
	recompute()
	# A weapon only gets rounds through [method equip] or a reload. Filling here
	# would make a free magazine every time the node is created.
	magazine = 0


func equip(build_in: BuildDef, catalog_in: Array[PartDef]) -> void:
	var previous_ammo := loaded_ammo
	var previous_magazine := magazine
	build = build_in
	catalog = catalog_in
	recompute()
	var capacity := int(stats["capacity"])
	# Conserve rounds across a rebuild. A changed family sends the old magazine
	# back to its own pool; the same family keeps what is loaded, returns any
	# excess when the new magazine is smaller, and tops up from the pool rather
	# than inventing rounds. The initial equip therefore loads 20 from the 90-unit
	# pistol pool instead of showing 20 + 90.
	if previous_ammo != &"" and previous_ammo != loaded_ammo:
		if previous_magazine > 0:
			GameState.add_ammo(previous_magazine, previous_ammo)
		magazine = 0
	else:
		magazine = mini(previous_magazine, capacity)
		if previous_magazine > capacity:
			GameState.add_ammo(previous_magazine - capacity, loaded_ammo)
	var needed := maxi(0, capacity - magazine)
	if needed > 0:
		magazine += GameState.take_ammo(needed, loaded_ammo)
	_build_viewmodel()
	_configure_viewmodel_render()


## The held gun is moving geometry and its Fill/Flash lamps are short-lived.
## Disable SDFGI injection on the whole viewmodel and remove the fog contribution
## from those two lights; the direct projectile flash still reads normally.
func _configure_viewmodel_render() -> void:
	if _viewmodel != null:
		GIContract.disable_dynamic(_viewmodel)
	GIContract.configure_transient_light(_fill)
	GIContract.configure_transient_light(_flash)


## One source of truth for the live gun and the bench preview. Keep this
## static so the workbench never has to duplicate the base/clamp rules.
## [param totals_in] lets the bench reuse the totals it already computed for the
## grid summary. [param barrel_in] lets the live weapon reuse the barrel it just
## resolved for its caliber. Both are optional; the default is recompute.
static func preview_stats(build_in: BuildDef, catalog_in: Array[PartDef],
		tuning_in: WeaponTuning = null, totals_in: Dictionary = {},
		barrel_in: PartDef = null, ammo_in: AmmoDef = null) -> Dictionary:
	var rules := tuning_in
	if rules == null:
		rules = GameState.weapon_tuning
	if rules == null:
		rules = WeaponTuning.new()
	var result: Dictionary = rules.base.duplicate()
	if build_in != null:
		var totals := totals_in
		if totals.is_empty():
			totals = BuildValidator.totals(build_in, catalog_in)
		for key in totals["stats"].keys():
			result[key] = float(result.get(key, 0.0)) + float(totals["stats"][key])
	for key in rules.clamps.keys():
		var range_limits: Vector2 = rules.clamps[key]
		result[key] = clampf(float(result[key]), range_limits.x, range_limits.y)
	# J-09/J-11/J-13: the mounted barrel owns the range, status and penetration
	# package. Keep these as named stats so the bench and the live shot read the
	# same dictionary.
	var barrel := barrel_in
	if barrel == null:
		barrel = active_barrel(build_in, catalog_in)
	if barrel != null:
		result["falloff_start_m"] = barrel.falloff_start_m
		result["falloff_end_m"] = barrel.falloff_end_m
		result["falloff_min"] = barrel.falloff_min
		result["penetration"] = barrel.penetration
		result["burn_dps"] = barrel.burn_dps
		result["burn_seconds"] = barrel.burn_seconds
		result["stagger_force"] = barrel.stagger_force
	# The bench and the live gun must read the same ammo package. Applying the
	# selected round's multipliers here, instead of only in recompute(), stops the
	# stat sheet from disagreeing with the trigger.
	if ammo_in != null:
		result["damage"] = float(result["damage"]) * ammo_in.damage_mult
		result["velocity"] = float(result["velocity"]) * ammo_in.velocity_mult
		result["recoil"] = float(result["recoil"]) * ammo_in.recoil_mult
		result["spread"] = maxf(0.0, float(result["spread"]) + ammo_in.spread_add)
		result["penetration"] = float(result.get("penetration", 0.0)) + ammo_in.penetration_add
	return result


static func active_barrel(build_in: BuildDef, catalog_in: Array[PartDef]) -> PartDef:
	# Compatibility wrapper: the first ballistic barrel is the one whose sound,
	# recoil pattern and display caliber the rest of the gun reads.
	var ballistic := ballistic_barrels(build_in, catalog_in)
	if not ballistic.is_empty():
		return ballistic[0]["part"]
	var all := barrels(build_in, catalog_in)
	return all[0]["part"] if not all.is_empty() else null


## Every mounted barrel, in placement order, with the placement index needed to
## match it to its own muzzle. Launcher tubes are included.
static func barrels(build_in: BuildDef, catalog_in: Array[PartDef]) -> Array:
	var out: Array = []
	if build_in == null:
		return out
	var map := BuildValidator.catalog_map(catalog_in)
	for i in build_in.placements.size():
		var part: PartDef = map.get(build_in.part_id_at(i), null)
		if part != null and part.part_class == PartDef.PartClass.BARREL:
			out.append({"part": part, "index": i})
	return out


static func ballistic_barrels(build_in: BuildDef, catalog_in: Array[PartDef]) -> Array:
	var out: Array = []
	for entry in barrels(build_in, catalog_in):
		if not entry["part"].launcher:
			out.append(entry)
	return out


static func launcher_barrels(build_in: BuildDef, catalog_in: Array[PartDef]) -> Array:
	var out: Array = []
	for entry in barrels(build_in, catalog_in):
		if entry["part"].launcher:
			out.append(entry)
	return out


## Units one trigger pull spends. Every ballistic barrel in the volley pays its
## own ammo_cost; the launcher never joins this bill.
static func volley_cost_for(build_in: BuildDef, catalog_in: Array[PartDef]) -> int:
	var total := 0
	for entry in ballistic_barrels(build_in, catalog_in):
		total += maxi(1, entry["part"].ammo_cost)
	return total


static func ammo_family(build_in: BuildDef, catalog_in: Array[PartDef]) -> StringName:
	var ballistic := ballistic_barrels(build_in, catalog_in)
	return ballistic[0]["part"].family() if not ballistic.is_empty() else &"pistol"


## The mounted muzzle device, if any. A suppressor is the only part that
## changes the firing presentation (no flash, quieter cue); stats still come
## from the normal flat-sum path.
static func active_muzzle(build_in: BuildDef, catalog_in: Array[PartDef]) -> PartDef:
	if build_in == null:
		return null
	var map := BuildValidator.catalog_map(catalog_in)
	for entry in build_in.placements:
		var part: PartDef = map.get(entry.get("part", &""), null)
		if part != null and part.part_class == PartDef.PartClass.MUZZLE:
			return part
	return null


func recompute() -> void:
	if tuning == null:
		tuning = GameState.weapon_tuning
	_barrels = barrels(build, catalog)
	_ballistic.clear()
	_launcher = {}
	for entry in _barrels:
		if entry["part"].launcher:
			if _launcher.is_empty():
				_launcher = entry
		else:
			_ballistic.append(entry)
	var primary: PartDef = _ballistic[0]["part"] if not _ballistic.is_empty() else null
	_family = primary.family() if primary != null else &"pistol"
	_ensure_ammo()
	var ammo := GameState.ammo_def(loaded_ammo)
	var damage_mult := ammo.damage_mult if ammo != null else 1.0
	stats = preview_stats(build, catalog, tuning, {}, primary, ammo)
	var muzzle := active_muzzle(build, catalog)
	_suppressed = muzzle != null and muzzle.suppressed
	_caliber = primary.caliber if primary != null else &"9mm"
	_heavy = _family == &"shotgun"
	# Pellets belong to the barrel family, not the display caliber: a shotgun
	# barrel in a mixed family is rejected by the validator, so this is stable.
	_pellets = maxi(1, (6 if _heavy else 1) + (ammo.pellets_add if ammo != null else 0))
	_volley_cost = 0
	for entry in _ballistic:
		_volley_cost += maxi(1, entry["part"].ammo_cost)
	# Split the summed damage back over the barrels. The flat stat total stays
	# the source of truth, so adding a second barrel raises volley alpha without
	# each barrel secretly dealing the whole build's damage.
	_barrel_damage.clear()
	var base_total := float(stats["damage"]) / maxf(0.01, damage_mult)
	var barrel_total := 0.0
	for entry in _ballistic:
		barrel_total += entry["part"].stat("damage")
	var shared := base_total - barrel_total
	var count := maxi(1, _ballistic.size())
	for entry in _ballistic:
		var shot_damage: float = shared / float(count) + entry["part"].stat("damage")
		_barrel_damage.append(shot_damage * damage_mult)
	if magazine > int(stats["capacity"]):
		magazine = int(stats["capacity"])


## Pick a load the current family can chamber. A bench rebuild can change the
## family under a loaded magazine, so this runs on every recompute.
func _ensure_ammo() -> void:
	var ammo := GameState.ammo_def(GameState.selected_ammo)
	if ammo == null or ammo.family_name() != _family:
		var next := GameState.first_ammo_for_family(_family)
		if next != &"":
			GameState.selected_ammo = next
	loaded_ammo = GameState.selected_ammo


func has_launcher() -> bool:
	return not _launcher.is_empty()


func launcher_count() -> int:
	return GameState.grenades if has_launcher() else 0


func volley_cost() -> int:
	return _volley_cost


func _process(delta: float) -> void:
	_tick_timers(delta)
	_update_viewmodel(delta)

	if not active or shooter == null or _trigger_locked():
		return
	if Input.is_action_pressed("fire"):
		try_fire()
	elif Input.is_action_just_pressed("reload"):
		start_reload()
	if Input.is_action_just_pressed("cycle_ammo"):
		cycle_ammo()
	if Input.is_action_pressed("alt_fire"):
		try_launch()


## Cooldowns, heat, muzzle flash and recoil all settle on the same clock. Keeping
## them together makes the order obvious and leaves _process as input only.
func _tick_timers(delta: float) -> void:
	if jamming > 0.0:
		jamming -= delta
	if reloading > 0.0:
		reloading -= delta
		if reloading <= 0.0:
			_finish_reload()
	if _cooldown > 0.0:
		_cooldown -= delta
	if _launcher_cooldown > 0.0:
		_launcher_cooldown -= delta
	heat = maxf(0.0, heat - delta * 0.55)

	if _flash_time > 0.0:
		_flash_time -= delta
		if _flash_time <= 0.0 and _flash != null:
			_flash.light_energy = 0.0

	_kick = move_toward(_kick, 0.0, delta * 6.0)
	_since_shot += delta
	if _since_shot > recoil_reset_time:
		_recoil_index = 0


func _update_viewmodel(delta: float) -> void:
	if _viewmodel == null:
		return
	var handling := clampf(float(stats.get("handling", 1.0)), 0.4, 1.6)
	var bob_amount := float(GameState.settings.get("bob", 1.0))
	var horizontal_speed := 0.0
	if shooter is CharacterBody3D:
		var body := shooter as CharacterBody3D
		horizontal_speed = Vector2(body.velocity.x, body.velocity.z).length()
	var sliding := shooter is Player and (shooter as Player)._sliding
	var rate := bob_idle_speed
	if horizontal_speed > 0.5:
		# A slide carries more speed than a walk, so the bob quickens a little.
		# Clamp it so a dash-jump cannot turn the gun into a paint shaker.
		rate = bob_speed * clampf(horizontal_speed / 5.0, 0.8, 1.5)
	_bob += delta * rate
	# Figure eight: one vertical cycle per step and a half-frequency lateral
	# sway. A single sine pumps the gun straight up and down, which is exactly
	# the paint-shaker read at slide speed.
	var vertical := sin(_bob) * bob_height * bob_amount / handling
	var lateral := sin(_bob * 0.5) * bob_height * 0.55 * bob_amount / handling
	# Look lag: the gun is carried across the body, so yaw drags it harder than
	# pitch. The clamp keeps a fast flick from throwing it out of frame.
	var look := Vector2.ZERO
	if shooter is Player:
		look = (shooter as Player).consume_look_delta()
	_sway = _sway.lerp(look * SWAY_PER_PIXEL, 1.0 - exp(-SWAY_SETTLE * delta))
	_sway = _sway.limit_length(MAX_SWAY)
	# Landing dip reaches the arms too: the legs absorb the fall and the weapon
	# takes a beat to catch up.
	if shooter is Player:
		_dip = maxf(_dip, (shooter as Player)._land_dip)
	_dip = move_toward(_dip, 0.0, delta * 3.2)
	# Titanfall's slide cant: the gun rolls off-axis so the pose reads as a body
	# doing something, not a camera on a rail.
	_cant = lerpf(_cant, -SLIDE_CANT if sliding else 0.0, 1.0 - exp(-9.0 * delta))
	_viewmodel.position = _viewmodel_base + Vector3(
		lateral + _sway.x * 0.01,
		vertical + _sway.y * 0.006 - _dip * 0.05,
		_kick * 0.05)
	_viewmodel.rotation_degrees = _viewmodel_base_rotation + Vector3(
		_kick * 7.0 + _sway.y * 0.4, 0.0, _cant - _sway.x * 0.5)


func is_slide_canted() -> bool:
	return absf(_cant) > 1.0


func is_moving() -> bool:
	if shooter is CharacterBody3D:
		var body := shooter as CharacterBody3D
		return Vector2(body.velocity.x, body.velocity.z).length_squared() > 0.25
	return false


## The boot owns the whole kick clip, not just the frame that hides the gun.
## Without this, a held trigger can still spend ammo and spawn a shot while the
## receiver and muzzle flash are invisible.
func _trigger_locked() -> bool:
	return shooter is Player and (shooter as Player).is_kicking()


func try_fire() -> bool:
	if _trigger_locked():
		return false
	if _cooldown > 0.0 or reloading > 0.0 or jamming > 0.0:
		return false
	if _ballistic.is_empty():
		Sfx.play("dry_fire", -12.0)
		return false
	var cost := maxi(1, _volley_cost)
	if magazine <= 0:
		Sfx.play("dry_fire", -12.0)
		start_reload()
		return false
	# A volley is atomic: with less than the full cost loaded, the trigger does
	# not fire half a gun. This is what makes a three-unit shotgun barrel read as
	# a heavy trigger instead of three silent one-unit shots.
	if magazine < cost:
		Sfx.play("dry_fire", -12.0)
		start_reload()
		return false

	magazine -= cost
	_cooldown = 1.0 / maxf(0.5, float(stats["fire_rate"]))
	_kick = 1.0
	if _suppressed:
		_flash_time = 0.0
		if _flash != null:
			_flash.light_energy = 0.0
	else:
		_flash_time = 0.05
		if _flash != null:
			_flash.light_energy = 3.0 + float(stats["damage"]) * 0.01
		if _muzzle_flash != null:
			_muzzle_flash.pop()

	var spread := deg_to_rad(float(stats["spread"]))
	# Every ballistic barrel fires its own projectile(s) from its own muzzle. The
	# old single-barrel path put every round through one point, so a second barrel
	# was cosmetic and its ammo cost could not mean anything.
	var gun_basis := _parts.global_transform.basis if _parts != null else global_transform.basis
	var forward := -gun_basis.z
	var side := gun_basis.x
	var up := gun_basis.y
	var shot_origin := _muzzle.global_position if _muzzle != null else global_position
	for i in _ballistic.size():
		var entry: Dictionary = _ballistic[i]
		var part: PartDef = entry["part"]
		var origin := _muzzle_world(int(entry["index"]))
		# The muzzle is below/right of the camera, so parallel fire misses what
		# the crosshair is on. Converge each barrel onto the camera's hit point.
		var aim := _camera_aim_point(origin, forward)
		var base_direction := (aim - origin).normalized()
		# A camera ray can hit a wall closer than the muzzle (gun against cover).
		if base_direction.length_squared() < 0.001 or base_direction.dot(forward) < 0.05:
			base_direction = forward
		var damage := _barrel_damage[i] if i < _barrel_damage.size() \
			else float(stats["damage"]) / maxi(1, _ballistic.size())
		for shot in _pellets:
			var offset := Vector3(
				randf_range(-spread, spread),
				randf_range(-spread, spread), 0.0)
			var direction := (base_direction + side * offset.x + up * offset.y).normalized()
			var ammo := GameState.ammo_def(loaded_ammo)
			var penetration := part.penetration + (ammo.penetration_add if ammo != null else 0.0)
			_spawn(origin, direction, damage, float(stats["velocity"]),
				penetration, part.falloff_start_m, part.falloff_end_m,
				part.falloff_min, part.burn_dps, part.burn_seconds,
				part.stagger_force, _heavy)

	heat += float(stats["heat"]) * 0.22
	if heat >= 0.8 and not _heat_warned:
		_heat_warned = true
		Sfx.play("overheat", -7.0)
	elif heat < 0.5:
		_heat_warned = false
	if heat >= 1.0:
		heat = 1.0
		jamming = 1.1
		Sfx.play("jam", -4.0)

	if shooter != null and shooter.has_method("add_recoil"):
		var handling := clampf(float(stats["handling"]), 0.4, 1.6)
		var recoil_scale := clampf(1.0 - (handling - 1.0) * handling_recoil_scale, 0.6, 1.4)
		var patterns: Dictionary = tuning.recoil_patterns if tuning != null else {}
		var pattern: Array = patterns.get(String(_caliber), patterns.get("9mm", [0.0]))
		if pattern.is_empty():
			pattern = [0.0]
		var yaw_step := float(pattern[_recoil_index % pattern.size()])
		_recoil_index += 1
		_since_shot = 0.0
		shooter.add_recoil(
			float(stats["recoil"]) * recoil_pitch_degrees * recoil_scale,
			yaw_step * float(stats["recoil"]) * recoil_yaw_degrees * recoil_scale)
	if _suppressed:
		# Quieter and darker than the unsuppressed report, using the existing
		# light-shot sample. No new audio asset; the flash is already gone.
		Sfx.play_at("shot_light", shot_origin, -11.0, 0.78)
	else:
		Sfx.play_shot(shot_origin, _caliber, float(stats["fire_rate"]), _heavy)
	if _caliber == &"12ga":
		_eject_shell()
	emit_signal("trigger_pulled")
	return true


## Ray from the live camera to the first solid/enemy surface. The projectile
## then leaves the muzzle toward that point, not parallel to the camera ray.
func _camera_aim_point(origin: Vector3, fallback_forward: Vector3) -> Vector3:
	var camera := get_viewport().get_camera_3d()
	if camera == null and shooter != null:
		camera = shooter.get("camera") as Camera3D
	var from := origin
	var forward := fallback_forward
	if camera != null:
		from = camera.global_position
		forward = -camera.global_transform.basis.z
	var to := from + forward * 200.0
	var space := get_world_3d().direct_space_state
	if space != null:
		var query := PhysicsRayQueryParameters3D.create(from, to, 1 | 4)
		query.collide_with_areas = false
		query.collide_with_bodies = true
		if shooter is CollisionObject3D:
			var exclude: Array[RID] = [(shooter as CollisionObject3D).get_rid()]
			query.exclude = exclude
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			return hit["position"]
	return to


func _spawn(position: Vector3, direction: Vector3, damage: float, velocity: float,
		penetration: float, falloff_start: float, falloff_end: float, falloff_min: float,
		burn_dps: float, burn_seconds: float, stagger: float, heavy: bool) -> void:
	var parent := projectile_parent
	if parent == null:
		parent = get_tree().current_scene
	var bullet := ProjectilePool.acquire(parent as Node3D)
	if bullet == null:
		return
	bullet.tint = Color(1.0, 0.85, 0.45) if not heavy else Color(1.0, 0.62, 0.3)
	bullet.damage = damage
	bullet.set_meta(&"hit_kind", &"pellet" if _pellets > 1 else &"bullet")
	bullet.global_position = position
	bullet.setup(direction, velocity, damage, true,
		falloff_start, falloff_end, falloff_min, penetration,
		burn_dps, burn_seconds, stagger)


## Right mouse fires the launcher tube. It is deliberately a separate path from
## the ballistic volley: it spends a grenade, travels as a rocket and never asks
## the magazine for units.
func try_launch() -> bool:
	if _launcher.is_empty() or _trigger_locked():
		return false
	if _launcher_cooldown > 0.0 or reloading > 0.0 or jamming > 0.0:
		return false
	if GameState.grenades <= 0:
		Sfx.play("dry_fire", -12.0)
		_launcher_cooldown = 0.35
		return false
	GameState.add_grenade(-1)
	_launcher_cooldown = 0.95
	_kick = 1.0
	var part: PartDef = _launcher["part"]
	var origin := _muzzle_world(int(_launcher["index"]))
	var gun_basis := _parts.global_transform.basis if _parts != null else global_transform.basis
	var forward := -gun_basis.z
	var aim := _camera_aim_point(origin, forward)
	var direction := (aim - origin).normalized()
	if direction.length_squared() < 0.001 or direction.dot(forward) < 0.05:
		direction = forward
	var parent := projectile_parent
	if parent == null:
		parent = get_tree().current_scene
	var rocket: Grenade = GRENADE_SCRIPT.new()
	rocket.impact = true
	rocket.fuse = 5.0
	rocket.radius = 5.5
	rocket.damage = 140.0
	rocket.prop_scene = ROCKET_PROP
	parent.add_child(rocket)
	rocket.global_position = origin
	rocket.thrown_by = shooter
	rocket.velocity = direction * 42.0
	rocket.spin = Vector3.ZERO
	if _flash != null:
		_flash.light_energy = 5.0
		_flash_time = 0.08
	if _muzzle_flash != null:
		_muzzle_flash.pop()
	Sfx.play_shot(origin, &"12ga", 1.2, true)
	emit_signal("trigger_pulled")
	return true


## World position of the muzzle belonging to placement [param index]. The
## assembler publishes one point per barrel; anything missing falls back to the
## single legacy muzzle so a hand-built test scene still fires.
func _muzzle_world(index: int) -> Vector3:
	if _parts != null and _muzzle_by_index.has(index):
		return _parts.global_transform * Vector3(_muzzle_by_index[index])
	return _muzzle.global_position if _muzzle != null else global_position


## One cosmetic shell per trigger pull from the receiver's right side. The
## shell is not a projectile and never deals damage; it sells the 12ga's
## cycle and matches the ejection-port pattern used by Quake/Half-Life/Unreal.
func _eject_shell() -> void:
	var casing := CASING_SCENE.instantiate() as ShotgunCasing
	if casing == null:
		return
	var parent := projectile_parent
	if parent == null:
		parent = get_tree().current_scene
	parent.add_child(casing)
	var xform := global_transform.basis
	casing.global_position = global_position + xform.x * 0.22 \
		- xform.y * 0.12 - xform.z * 0.42
	casing.velocity = xform.x * randf_range(1.4, 2.2) \
		+ xform.y * randf_range(0.9, 1.5) - xform.z * randf_range(0.15, 0.45)
	casing.spin = Vector3(
		randf_range(-14.0, 14.0), randf_range(-14.0, 14.0), randf_range(-14.0, 14.0))


func start_reload() -> void:
	if _trigger_locked():
		return
	if reloading > 0.0 or magazine >= int(stats["capacity"]):
		return
	if reserve <= 0:
		return
	reloading = float(stats["reload"])
	if _arms != null:
		_arms.play_reload(reloading)
	Sfx.play("reload", -4.0)


func _finish_reload() -> void:
	if _arms != null:
		_arms.cancel_reload()
	var needed := int(stats["capacity"]) - magazine
	var taken := GameState.take_ammo(needed, loaded_ammo)
	magazine += taken


## Ammo comes back with a continued run; heat, jams and reloads are deliberately
## dropped so a resume never starts mid-malfunction.
func restore_ammo(mag: int, rest: int) -> void:
	var saved_ammo := StringName(str(GameState.restore.get("loaded_ammo", loaded_ammo)))
	if saved_ammo != &"" and GameState.ammo_def(saved_ammo) != null:
		loaded_ammo = saved_ammo
		GameState.selected_ammo = saved_ammo
	recompute()
	GameState.set_ammo_pool(loaded_ammo, rest)
	magazine = clampi(mag, 0, int(stats["capacity"]))
	heat = 0.0
	jamming = 0.0
	reloading = 0.0
	if _arms != null:
		_arms.cancel_reload()


func add_ammo(amount: int, ammo_id: StringName = &"") -> void:
	var target := ammo_id if ammo_id != &"" else loaded_ammo
	GameState.add_ammo(amount, target)


## `Q`: swap to the next compatible load. The magazine is returned to the pool it
## came from and refilled from the new one, so switching never creates or destroys
## rounds, and a shotgun cannot be loaded with pistol rounds.
func cycle_ammo() -> void:
	if reloading > 0.0 or _family == &"":
		return
	var next := GameState.cycle_ammo(_family)
	if next == &"" or next == loaded_ammo:
		return
	if magazine > 0:
		GameState.add_ammo(magazine, loaded_ammo)
	loaded_ammo = next
	recompute()
	magazine = GameState.take_ammo(int(stats["capacity"]), loaded_ammo)


## The rig (held position, scale, fill light, flash light) is authored in
## weapon.tscn; this only mounts the printed parts and puts the flash at the
## muzzle.
func _build_viewmodel() -> void:
	for child in _parts.get_children():
		# Remove before freeing: the next assembled gun is read on the same frame
		# by the smoke test and the hand-anchor pass.
		_parts.remove_child(child)
		child.queue_free()
	_muzzle_point = Vector3.ZERO
	if build == null:
		return
	# The printed parts are the viewmodel. The bench grid, the held gun and the
	# editor preview all run this assembler over the same placements, so a 12ga
	# build cannot silently become a pistol because of a stat threshold.
	var model := GunAssembler.assemble(build, catalog, GameState.filaments)
	_parts.add_child(model)
	_muzzle_by_index.clear()
	for entry in model.get_meta(&"muzzles", []):
		_muzzle_by_index[int(entry.get("placement_index", -1))] = entry.get("position", Vector3.ZERO)
	_muzzle_point = model.get_meta(&"muzzle", Vector3(0, 0, -0.4))
	if _muzzle != null:
		_muzzle.position = _muzzle_point
	if _flash != null:
		_flash.position = _muzzle_point
	if _muzzle_flash != null:
		# The sheet is centred on the flash, so the sprite belongs on the barrel
		# axis. The old -0.1 m drop put it at knuckle height on short pistols.
		_muzzle_flash.position = _muzzle_point + Vector3(0.0, 0.0, -0.015)
	if _arms != null:
		_arms.set_anchors(
			model.get_meta(&"grip", Vector3(0.0, -0.055, 0.02)),
			model.get_meta(&"support", model.get_meta(&"foregrip", Vector3(0.0, -0.052, -0.14))),
			String(model.get_meta(&"support_style", "handguard")))
	_configure_viewmodel_render()
