@tool
class_name EnemyDef
extends Resource
## One enemy archetype, as data you can edit in the inspector.
##
## Everything that made an enemy feel different used to be a dictionary inside
## enemy.gd; it lives here so tuning a thrall is a field, not a code change.

@export var id: StringName = &"thrall"
@export var display_name: String = "Thrall"
## Design intent, shown in the docs and the bestiary: Smasher, Emphasizer, Challenger.
@export var role: String = "Smasher"
@export_group("Combat")
@export var max_health: float = 30.0
@export var speed: float = 3.5
@export var damage: float = 12.0
@export var attack_range: float = 1.9
## Telegraph in seconds (G-09: never below 0.3).
@export var windup: float = 0.35
@export var recover: float = 0.75
@export var ranged: bool = false
@export_group("Look")
@export var body_color: Color = Color(0.60, 0.28, 0.26)
@export var eye_color: Color = Color(1.0, 0.45, 0.25)
## Bounding box in metres; the visual rig scales to it.
@export var body_size: Vector3 = Vector3(0.85, 1.45, 0.85)
@export_group("Armour and status")
## J-13: flat damage reduction. A barrel's penetration is subtracted from this.
@export var armor: float = 0.0
## J-11: a staggered hit interrupts wind-up; higher resistance ignores lighter
## impacts. Burn ticks through armour.
@export var stagger_resistance: float = 0.0
@export var stagger_time: float = 0.45
@export var burn_tick_seconds: float = 0.5
@export_group("Boss identity")
@export var is_boss := false
@export_range(-1, 2) var boss_zone := -1
## "fan" (stone), "radial" (crypt), "slam" (forge).
@export var boss_style: StringName = &"fan"
@export_group("Boss pattern")
## G-12: pattern values are per boss rather than hidden in boss.gd. Counts are
## clamped to a readable minimum of two, because a one-bullet "ring" is not a
## pattern the player can read.
@export var boss_volley_count := 3
@export var boss_volley_spread_degrees := 12.0
@export var boss_volley_speed := 12.0
@export var boss_volley_damage_scale := 0.55
@export var boss_radial_count := 8
@export var boss_radial_phase_two_count := 12
@export var boss_radial_speed := 10.5
@export var boss_radial_damage_scale := 0.42
@export var boss_radial_origin_height := 2.0
@export var boss_slam_radius := 6.5
@export var boss_slam_cooldown := 4.0
@export var boss_slam_damage_scale := 1.2
@export var boss_radial_gap := 1
@export var boss_volley_origin_height := 2.2
@export var boss_volley_target_height := 1.0
@export var boss_phase_two_speed_scale := 1.35
@export var boss_phase_two_windup := 0.5
@export var boss_phase_two_recover := 0.7
@export var boss_phase_two_range := 6.0
## Presentation offset for a rig whose mesh origin is not its feet. The Wasp
## rig used by the crypt boss is authored around its flight centre.
@export_range(-2.0, 2.0) var model_offset_y := 0.0
## Ship scale for the imported rig, separate from the collision body size.
## A crouched frog boss needs a larger render scale than a spider to read at
## the same threat size.
@export_range(0.2, 2.5) var model_scale := 1.0
@export_group("Spawning")
## 0 = earliest zones, 2 = only the deep floors.
@export_range(0, 2) var tier: int = 0
## Extra picks in the spawn pool, so a new enemy can be seen often while it is
## being tested. 0 leaves the tier curve alone.
@export_range(0, 10) var spawn_weight_bonus: int = 0
@export var ammo_drop: int = 8


func validate() -> PackedStringArray:
	var problems := PackedStringArray()
	if id == &"":
		problems.append("EnemyDef has no id")
	if model_scale < 0.2 or model_scale > 2.5:
		problems.append("%s model scale outside 0.2..2.5" % id)
	if max_health <= 0.0:
		problems.append("%s has no health" % id)
	if windup < 0.3:
		problems.append("%s telegraphs faster than 0.3 s" % id)
	if body_size.x <= 0.0 or body_size.y <= 0.0:
		problems.append("%s has an empty body size" % id)
	if armor < 0.0 or stagger_resistance < 0.0:
		problems.append("%s has negative armour/status resistance" % id)
	if stagger_time < 0.0 or burn_tick_seconds <= 0.0:
		problems.append("%s has invalid status timing" % id)
	if is_boss:
		if boss_zone < 0 or boss_zone > 2:
			problems.append("%s boss has no zone" % id)
		if not String(boss_style) in ["fan", "radial", "slam"]:
			problems.append("%s boss has unknown style '%s'" % [id, boss_style])
		if boss_volley_count < 2 or boss_radial_count < 2 or boss_radial_phase_two_count < 2:
			problems.append("%s boss pattern needs at least two shots" % id)
		if boss_volley_speed <= 0.0 or boss_radial_speed <= 0.0:
			problems.append("%s boss projectile speed must be positive" % id)
		if boss_volley_damage_scale <= 0.0 or boss_radial_damage_scale <= 0.0 or boss_slam_damage_scale <= 0.0:
			problems.append("%s boss damage scale must be positive" % id)
		if boss_slam_radius <= 0.0 or boss_slam_cooldown <= 0.0:
			problems.append("%s boss slam values must be positive" % id)
		if boss_radial_gap < 0 or boss_radial_gap > boss_radial_count - 2:
			problems.append("%s boss radial gap must leave at least two bullets" % id)
		if boss_phase_two_speed_scale <= 0.0 or boss_phase_two_windup <= 0.0 \
				or boss_phase_two_recover <= 0.0 or boss_phase_two_range <= 0.0:
			problems.append("%s boss phase-two values must be positive" % id)
	return problems
