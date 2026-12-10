class_name VisceralGoreSettings
extends RefCounted

## Global gore tuning shared by every character and the blood system.
## Changed at runtime from the lab hotkeys, then pushed with `VisceralLab._apply_gore_settings()`.

const BLOOD_PRESETS := [
	{"name": "CRIMSON", "tint": Vector3(1.0, 1.0, 1.0)},
	{"name": "DARK VENOUS", "tint": Vector3(0.55, 0.6, 0.6)},
	{"name": "BRIGHT", "tint": Vector3(1.45, 1.6, 1.6)},
	{"name": "ALIEN GREEN", "tint": Vector3(0.12, 14.0, 2.0)},
]

## 0.5 = restrained, 1.0 = default, 2.0 = absurd. Scales spray, pools and flesh stripping.
static var intensity: float = 1.0
static var blood_preset: int = 0
static var fat_enabled: bool = true
static var soak_enabled: bool = true
static var streaks_enabled: bool = true


static func blood_tint() -> Vector3:
	return BLOOD_PRESETS[blood_preset % BLOOD_PRESETS.size()]["tint"]


static func blood_name() -> String:
	return BLOOD_PRESETS[blood_preset % BLOOD_PRESETS.size()]["name"]


## Final albedo for blood-colored effects that bypass shaders (droplets, spray).
static func tint_color(base: Color) -> Color:
	var t := blood_tint()
	return Color(clampf(base.r * t.x, 0.0, 1.0), clampf(base.g * t.y, 0.0, 1.0), clampf(base.b * t.z, 0.0, 1.0), base.a)


static func flesh_scale() -> float:
	return clampf(0.75 + intensity * 0.25, 0.8, 1.3)
