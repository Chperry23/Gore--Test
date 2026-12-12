class_name DisplaySettings
extends RefCounted
## One owner for the player-facing graphics state: window mode and resolution,
## anti-aliasing, and the quality profile that drives SDFGI, screen-space
## effects, shadows and fog.
##
## The title screen and Pause -> Settings both write `GameState.settings` and
## call `apply()`, so a change is live in either place. `main.gd` calls it once
## at boot so a saved resolution is honoured before the title appears.
##
## Room lights opt into the quality profile through `register_light()` instead
## of each builder deciding for itself. That is what lets Quality switch torch
## shadows on for Ultra without rebuilding a room.

const ENV_PATH := "res://assets/environment/env_dungeon.tres"
const LIGHT_GROUP := &"quality_lights"
const ROLE_META := &"quality_role"
## Frame pacing. The panel is 165 Hz, so the default cap is half refresh
## (ceil(165 / 2) = 83): every frame lands on the same two-refresh cadence
## instead of alternating between one and two refreshes in a 130-150 fps
## free-run. The settings panel exposes any cap from 40 to 250 fps plus
## Unlimited; this constant stays the default. Vsync is requested explicitly,
## though the D3D12 borderless path on the reference RX 6650 XT does not gate
## presentation; the cap owns pacing. A single-client probe reads p95
## 12.91-13.20 ms at the default against the plan's 13.25 ms budget (1.10x the
## 12.05 ms interval); a second game instance raises that to 13.30-13.64 ms.
## The old 165 ceiling reads p95 8.73-9.99 ms against its 6.67 ms budget, and
## the Phase 3 SSR/torch-shadow cuts moved it by at most 0.22 ms, so the faster
## ceiling cannot meet the plan's criterion.
const FPS_LIMIT := 83
const FPS_MIN := 40
const FPS_MAX := 250
## Slider-only sentinel above FPS_MAX. Saved settings use Godot's own 0 for
## unlimited, so a save never depends on this UI detail.
const FPS_UNLIMITED := FPS_MAX + 1


## Torch shadows cost six faces per omni. Medium spends its atlas on the two
## braziers next to the fight; High adds the four perimeter torches; Ultra raises
## the atlas further. SDFGI is the only GI that survives rooms generated during
## play; the cascade range is short because a room is at most about 24 m across.
const QUALITY_PRESETS := {
	"low": {
		"ssao": false, "ssil": false, "sdfgi": false, "ssr": false,
		"volumetric": false, "brazier_shadows": false, "torch_shadows": false,
		"shadow_atlas": 2048, "shadow_blur": 1.0, "fog": 0.75,
	},
	"medium": {
		"ssao": true, "ssil": true, "sdfgi": false, "ssr": false,
		"volumetric": false, "brazier_shadows": true, "torch_shadows": false,
		"shadow_atlas": 4096, "shadow_blur": 1.2, "fog": 0.85,
	},
	"high": {
		"ssao": true, "ssil": true, "sdfgi": true, "ssr": true,
		"volumetric": true, "brazier_shadows": true, "torch_shadows": true,
		"shadow_atlas": 4096, "shadow_blur": 1.4, "fog": 1.0,
		# Two cascades, measured: a rebuilt room re-injects its static geometry
		# into SDFGI, and the third cascade made that single frame cost 32-58 ms
		# at a door. Two cascades bring the recurring door frame to 19-28 ms and
		# skip the distant bounce a 24 m room barely uses. Ultra keeps the extra
		# cascade for captures and larger arenas.
		"sdfgi_cascades": 2,
	},
	"ultra": {
		"ssao": true, "ssil": true, "sdfgi": true, "ssr": true,
		"volumetric": true, "brazier_shadows": true, "torch_shadows": true,
		"shadow_atlas": 8192, "shadow_blur": 1.6, "fog": 1.1,
		"sdfgi_cascades": 4,
	},
}

## Fog is part of the zone identity, not a global grade: warm dust in Stone,
## cold standing mist in Crypt, soot and ember haze in Forge.
const ZONE_ATMOSPHERE: Array[Dictionary] = [
	{
		"ambient": 0.36,
		"ambient_color": Color(0.38, 0.43, 0.54),
		"fog": Color(0.072, 0.069, 0.063),
		"density": 0.020,
		"vol_color": Color(0.64, 0.58, 0.50),
		"vol_density": 0.012,
		"anisotropy": 0.60,
	},
	{
		"ambient": 0.28,
		"ambient_color": Color(0.30, 0.46, 0.50),
		"fog": Color(0.045, 0.075, 0.078),
		"density": 0.030,
		"vol_color": Color(0.42, 0.60, 0.58),
		"vol_density": 0.016,
		"anisotropy": 0.65,
	},
	{
		"ambient": 0.30,
		"ambient_color": Color(0.50, 0.34, 0.28),
		"fog": Color(0.105, 0.060, 0.040),
		"density": 0.028,
		"vol_color": Color(0.72, 0.40, 0.22),
		"vol_density": 0.021,
		"anisotropy": 0.75,
	},
]

static var quality := "high"
static var zone_index := 0
## Diagonal of the room currently being rendered. The room builders call
## apply_room_scale(); 0 means no room is active, so the shipped 58 m range stays
## in place for menus and the editor preview.
static var room_diagonal := 0.0
## DisplaySettings is the only owner of the shipped SDFGI/volumetric range. The
## value is reserved at boot and only grows for a larger room; normal gameplay
## must never fall back to the old 48 m tuning. Tools that need a comparison may
## set this explicitly, but no scene or environment resource re-declares it.
const SHIPPED_RANGE := 58.0
static var range_floor := SHIPPED_RANGE


## Entry point used by the menus and by main at boot.
static func apply(settings: Dictionary) -> void:
	quality = normalise_quality(str(settings.get("quality", "high")))
	var aa := normalise_aa(str(settings.get("aa", "msaa4")))
	settings["aa"] = aa
	# Window first: a mode or monitor change can replace the swapchain and its
	# vsync state, so re-assert the cap after the final window exists.
	apply_window(settings)
	apply_frame_limit(settings)
	apply_anti_aliasing(aa)
	apply_environment()


## Cap and vsync travel together in the saved settings, but the menu applies
## them separately: dragging the cap slider must not re-request vsync on every
## step. Headless gates must not be throttled: they measure logic, not the
## renderer, and their timeouts assume an uncapped loop.
static func apply_frame_limit(settings: Dictionary) -> void:
	apply_frame_rate(int(settings.get("fps_limit", FPS_LIMIT)))
	apply_vsync(bool(settings.get("vsync", true)))


static func apply_frame_rate(saved: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	Engine.max_fps = fps_cap(saved)


static func apply_vsync(enabled: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var want := DisplayServer.VSYNC_ENABLED if enabled else DisplayServer.VSYNC_DISABLED
	if DisplayServer.window_get_vsync_mode() != want:
		DisplayServer.window_set_vsync_mode(want)


## Settings store the cap in fps, with 0 meaning unlimited (Godot's convention
## for Engine.max_fps). Values above FPS_MAX are only the slider's top step.
static func fps_cap(saved: int) -> int:
	if saved <= 0 or saved > FPS_MAX:
		return 0
	return clampi(saved, FPS_MIN, FPS_MAX)


## Where the slider sits for a saved cap: Unlimited is the top step.
static func fps_slider_value(saved: int) -> int:
	var cap := fps_cap(saved)
	return FPS_UNLIMITED if cap == 0 else cap


static func fps_label(saved: int) -> String:
	var cap := fps_cap(saved)
	return "Unlimited" if cap == 0 else "%d fps" % cap


## Godot 4.7's 2x MSAA path breaks SSAO/SSIL/SSR/SDFGI on AMD Vulkan
## (godotengine/godot#108602), so it is not offered. Older saves that still
## contain it are promoted to the safe 4x path instead of rendering a broken
## screen-space pass.
static func normalise_aa(value: String) -> String:
	return "msaa4" if value == "msaa2" else value


static func normalise_quality(value: String) -> String:
	return value if QUALITY_PRESETS.has(value) else "high"


static func preset() -> Dictionary:
	# Editor tool scripts can run before a freshly parsed static variable has a
	# value. Fall back to High instead of failing the preview build.
	var key := quality if QUALITY_PRESETS.has(quality) else "high"
	return QUALITY_PRESETS[key]


## Windowed mode restores the chosen resolution and centres it in the usable
## screen. Borderless keeps the chosen size but lets it cover the taskbar, which
## is the only way a 1920x1080 client fits on a 1920x1080 desktop; a decorated
## window loses the title bar and letterboxes the 16:9 render. Fullscreen uses
## the desktop mode, so Resolution is disabled there.
static func apply_window(settings: Dictionary) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var mode := str(settings.get("display_mode", "borderless"))
	if mode == "fullscreen":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	var borderless := mode == "borderless"
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, borderless)
	var screen_index := DisplayServer.window_get_current_screen()
	var size := parse_resolution(str(settings.get("resolution", "1920x1080")))
	var screen := DisplayServer.screen_get_usable_rect(screen_index)
	if borderless:
		screen = Rect2i(DisplayServer.screen_get_position(screen_index),
			DisplayServer.screen_get_size(screen_index))
	size.x = mini(size.x, screen.size.x)
	size.y = mini(size.y, screen.size.y)
	DisplayServer.window_set_size(size)
	DisplayServer.window_set_position(screen.position + (screen.size - size) / 2)


static func parse_resolution(value: String) -> Vector2i:
	var parts := value.split("x")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return Vector2i(1920, 1080)
	return Vector2i(int(parts[0]), int(parts[1]))


## Runtime AA. 2D MSAA stays at 2x: the HUD is vector-crisp, and 4x 2D MSAA is
## pure cost at 1080p. TAA is selectable but off by default because its ghosting
## is visible behind this game's fast viewmodel.
##
## 3D render scale rides the existing Quality preset instead of adding another
## settings row to the fixed-offset panel. High stays native: the measured
## shipped_83 p95 at 1.25 was 13.53 ms against the 13.25 ms budget, so the
## supersample moved to Ultra. Low/Medium stay native too.
const RENDER_SCALE := {
	"low": 1.0,
	"medium": 1.0,
	"high": 1.0,
	"ultra": 1.25,
}


static func apply_anti_aliasing(mode: String) -> void:
	var root := _root()
	if root == null:
		return
	root.msaa_2d = Viewport.MSAA_2X
	root.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	root.use_taa = false
	root.scaling_3d_scale = float(RENDER_SCALE.get(quality, 1.0))
	match mode:
		"off":
			root.msaa_3d = Viewport.MSAA_DISABLED
		"taa":
			root.msaa_3d = Viewport.MSAA_DISABLED
			root.use_taa = true
		_:
			root.msaa_3d = Viewport.MSAA_4X


## Environment quality plus the shadow atlas and every registered room light.
static func apply_environment() -> void:
	var env := _environment()
	if env == null:
		return
	var p := preset()
	env.ssao_enabled = bool(p["ssao"])
	env.ssil_enabled = bool(p["ssil"])
	env.sdfgi_enabled = bool(p["sdfgi"])
	env.sdfgi_cascades = int(p.get("sdfgi_cascades", 2))
	env.sdfgi_use_occlusion = true
	env.sdfgi_read_sky_light = false
	env.sdfgi_energy = 1.35
	env.sdfgi_bounce_feedback = 0.45
	env.sdfgi_min_cell_size = 0.12
	env.sdfgi_cascade0_distance = 10.0
	env.sdfgi_max_distance = SHIPPED_RANGE
	env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_100_PERCENT
	env.ssr_enabled = bool(p["ssr"])
	env.ssr_max_steps = 48
	env.ssr_fade_in = 0.1
	env.ssr_fade_out = 1.5
	env.glow_enabled = true
	env.glow_intensity = 0.40
	env.glow_bloom = 0.08
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.glow_hdr_threshold = 1.0
	env.set("glow_levels/1", 1.0)
	env.set("glow_levels/2", 0.6)
	env.set("glow_levels/3", 0.12)
	env.set("glow_levels/4", 0.0)
	env.set("glow_levels/5", 0.0)
	env.set("glow_levels/6", 0.0)
	env.set("glow_levels/7", 0.0)
	_apply_fog(env, p)
	var root := _root()
	if root != null:
		root.positional_shadow_atlas_size = int(p["shadow_atlas"])
		# 16-bit positional shadows keep the same six-face omni maps at half the
		# atlas bandwidth. High has no banding in the capture gate; Ultra keeps
		# the 8192 atlas for a larger room's light count.
		root.positional_shadow_atlas_16_bits = true
	# Static room fixtures still flicker their direct energy, but with all
	# SDFGI-contributing lights static there is no reason to refresh probes at
	# the default two-frame cadence. 16 frames is the documented quiet-room
	# value; transient lights use BAKE_DISABLED and never enter this path.
	RenderingServer.environment_set_sdfgi_frames_to_update_light(
		GIContract.LIGHT_UPDATE_FRAMES)
	_apply_scaled_range(env)
	_apply_all_lights()


## Called when a room is built. Fog changes with the zone, and a later Quality
## change re-applies the same zone value.
static func apply_zone(index: int) -> void:
	zone_index = clampi(index, 0, ZONE_ATMOSPHERE.size() - 1)
	var env := _environment()
	if env != null:
		_apply_fog(env, preset())


## Room sizes are authored in metres. The shipped floor is 58 m for every arena;
## a larger room can grow further, but a later small room never shrinks it.
static func apply_room_scale(size: Vector2) -> void:
	room_diagonal = size.length()
	var env := _environment()
	if env != null:
		_apply_scaled_range(env)


static func _scaled_distance() -> float:
	if room_diagonal <= 0.0:
		return range_floor
	return clampf(maxf(room_diagonal + 8.0, range_floor), range_floor, 72.0)


static func _apply_scaled_range(env: Environment) -> void:
	# The shipped 58 m floor is applied here, never left to the .tres. A larger
	# room can expand it; a smaller room cannot shrink it below 58 m.
	env.sdfgi_max_distance = _scaled_distance()
	env.volumetric_fog_length = _scaled_distance()


static func _apply_fog(env: Environment, p: Dictionary) -> void:
	var atmosphere: Dictionary = ZONE_ATMOSPHERE[zone_index]
	var multiplier := float(p.get("fog", 1.0))
	env.ambient_light_energy = float(atmosphere["ambient"])
	# Cool skyless fill against the warm firelight: the contrast is what gives
	# the upper walls and the coffer ceiling a readable second tone instead of
	# one brown field from floor to lid.
	env.ambient_light_color = atmosphere["ambient_color"]
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = atmosphere["fog"]
	env.fog_density = float(atmosphere["density"]) * multiplier
	env.fog_height = 1.2
	env.fog_height_density = 0.1
	env.volumetric_fog_enabled = bool(p["volumetric"])
	env.volumetric_fog_density = float(atmosphere["vol_density"]) * multiplier
	env.volumetric_fog_albedo = atmosphere["vol_color"]
	env.volumetric_fog_anisotropy = float(atmosphere["anisotropy"])
	env.volumetric_fog_ambient_inject = 0.25
	env.volumetric_fog_gi_inject = 0.5
	env.volumetric_fog_length = _scaled_distance()


## Room builders call this for every light they create. The role decides
## whether the current Quality profile is allowed to cast a shadow from it.
static func register_light(light: Light3D, role: String) -> void:
	light.add_to_group(LIGHT_GROUP)
	light.set_meta(ROLE_META, role)
	apply_light_quality(light, role)


static func apply_light_quality(light: Light3D, role: String) -> void:
	var p := preset()
	var shadows := false
	if role == "brazier":
		shadows = bool(p["brazier_shadows"])
	elif role == "torch":
		shadows = bool(p["torch_shadows"])
	light.shadow_enabled = shadows
	if not shadows:
		return
	light.omni_shadow_mode = OmniLight3D.SHADOW_DUAL_PARABOLOID
	light.shadow_blur = float(p["shadow_blur"])
	light.shadow_opacity = 0.9
	light.shadow_bias = 0.05
	light.shadow_normal_bias = 2.0


static func _apply_all_lights() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	for node in tree.get_nodes_in_group(LIGHT_GROUP):
		if node is Light3D and is_instance_valid(node):
			apply_light_quality(node, str(node.get_meta(ROLE_META, "prop")))


static func _root() -> Window:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root if tree != null else null


static func _environment() -> Environment:
	return load(ENV_PATH) as Environment
