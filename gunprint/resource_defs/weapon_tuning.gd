@tool
class_name WeaponTuning
extends Resource
## The weapon's base curve and recoil climb, authored as a resource so a
## designer can tune the gun without touching `weapon.gd`.
##
## `base` and `clamps` are deliberately dictionaries: every stat is a named
## float and every clamp is a Vector2(min, max). `recoil_patterns` maps each
## caliber to a list of yaw steps. The live weapon and the bench preview read
## this one object, so the stat sheet cannot disagree with the shot.

@export_group("Base stats")
@export var base: Dictionary = {
	"damage": 9.0,
	"fire_rate": 4.0,
	"spread": 2.0,
	"velocity": 70.0,
	"capacity": 0.0,
	"reload": 1.8,
	"handling": 1.0,
	"heat": 0.22,
	"recoil": 0.020,
	"penetration": 0.0,
}

@export_group("Clamps")
@export var clamps: Dictionary = {
	"damage": Vector2(1.0, 400.0),
	"fire_rate": Vector2(0.5, 20.0),
	"spread": Vector2(0.01, 20.0),
	"velocity": Vector2(20.0, 260.0),
	"capacity": Vector2(1.0, 200.0),
	"reload": Vector2(0.3, 6.0),
	"handling": Vector2(0.4, 1.6),
	"heat": Vector2(0.0, 5.0),
	"recoil": Vector2(0.0, 5.0),
	"penetration": Vector2(0.0, 40.0),
}

@export_group("Recoil")
@export var recoil_patterns: Dictionary = {
	"9mm": [0.0, -0.35, 0.45, -0.22, 0.60, -0.50, 0.30, -0.65, 0.50, -0.40],
	".45": [0.0, -0.60, 0.75, -0.40, 0.90, -0.70, 0.50, -0.95],
	"12ga": [0.0, -0.90, 1.10, -0.60, 1.30, -1.00],
}


## Values are authored in the Inspector, so validate them like any other
## designer-facing resource. Returns an empty array when safe.
func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	var required := ["damage", "fire_rate", "spread", "velocity", "capacity",
		"reload", "handling", "heat", "recoil", "penetration"]
	for key in required:
		if not base.has(key):
			errors.append("base missing %s" % key)
		elif not (typeof(base[key]) in [TYPE_FLOAT, TYPE_INT]):
			errors.append("base.%s is not a number" % key)
		if not clamps.has(key):
			errors.append("clamps missing %s" % key)
		elif typeof(clamps[key]) != TYPE_VECTOR2:
			errors.append("clamps.%s is not a Vector2" % key)
		else:
			var limits: Vector2 = clamps[key]
			if limits.x > limits.y:
				errors.append("clamps.%s min > max" % key)
	for caliber in ["9mm", ".45", "12ga"]:
		if not recoil_patterns.has(caliber):
			errors.append("recoil pattern missing %s" % caliber)
			continue
		var pattern = recoil_patterns[caliber]
		if typeof(pattern) != TYPE_ARRAY or pattern.is_empty():
			errors.append("recoil pattern %s is empty" % caliber)
			continue
		for step in pattern:
			if not (typeof(step) in [TYPE_FLOAT, TYPE_INT]):
				errors.append("recoil pattern %s has a non-number step" % caliber)
				break
	return errors
