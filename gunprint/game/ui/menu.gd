extends Control
## Title screen. Layout lives in `scenes/ui/menu.tscn`; this only wires it up,
## pushes the saved settings into the controls and hands intent back to main.

signal start_requested
## The Elemental Keys level: one procedural floor, three keys, a sealed boss.
signal elemental_requested
signal continue_requested
signal settings_closed
signal quit_requested

@onready var _continue: Button = $ContinueButton
@onready var _start: Button = $StartButton
@onready var _settings: Button = $SettingsButton
@onready var _quit: Button = $QuitButton
@onready var _footer: Label = $Footer
@onready var _panel: Control = $SettingsPanel
@onready var _sensitivity: HSlider = $SettingsPanel/Sensitivity
@onready var _fov: HSlider = $SettingsPanel/Fov
@onready var _shake: HSlider = $SettingsPanel/Shake
@onready var _volume: HSlider = $SettingsPanel/Volume
@onready var _music: HSlider = $SettingsPanel/Music
@onready var _sfx_slider: HSlider = $SettingsPanel/Sfx
@onready var _gore: CheckButton = $SettingsPanel/Gore
@onready var _bob: HSlider = $SettingsPanel/Bob
@onready var _damage_numbers: CheckButton = $SettingsPanel/DamageNumbers
@onready var _post_fx: CheckButton = $SettingsPanel/PostFx
@onready var _invert_y: CheckButton = $SettingsPanel/InvertY
@onready var _frame_limit: HSlider = $SettingsPanel/FrameLimit
@onready var _frame_limit_value: Label = $SettingsPanel/FrameLimitValue
@onready var _vsync: CheckButton = $SettingsPanel/VSync
@onready var _quality: OptionButton = $SettingsPanel/Quality
@onready var _display: OptionButton = $SettingsPanel/Display
@onready var _resolution: OptionButton = $SettingsPanel/Resolution
@onready var _aa: OptionButton = $SettingsPanel/Aa
@onready var _seed: LineEdit = $SettingsPanel/SeedEdit
@onready var _back: Button = $SettingsPanel/BackButton
@onready var _background: TextureRect = $Background
@onready var _melt_rim: ColorRect = $MeltRim

var _from_pause := false
## True while the title is burning away, so a second click cannot start two
## runs and the settings panel cannot open over the melt.
var _melting := false

## The plate burns off first; the furniture follows it into embers.
const MELT_SECONDS := 1.15
const MELT_FURNITURE_SECONDS := 0.5
## The burn pattern, owned here rather than twice in the scene. The background and
## the rim quad read the same threshold, so if these drifted apart the glow would
## appear where the plate had not burned - a desync nothing on screen would
## explain. `_apply_melt_style()` pushes all three to both materials at boot.
const MELT_NOISE_SCALE := 15.0
const MELT_EDGE_WIDTH := 0.04
const MELT_DRIP := 2.2
## A slider fires value_changed on every pixel of a drag. Writing the meta file
## on each one is pointless I/O; the timer coalesces a drag into one save.
var _save_timer: Timer

## Menu order is presentation order; the parallel value arrays are what gets
## saved. Keeping them together means a relabel cannot silently change a save
## value.
const QUALITY_LABELS := ["Low", "Medium", "High", "Ultra"]
const QUALITY_VALUES := ["low", "medium", "high", "ultra"]
const DISPLAY_LABELS := ["Windowed", "Borderless", "Fullscreen"]
const DISPLAY_VALUES := ["windowed", "borderless", "fullscreen"]
const RESOLUTION_LABELS := ["1280 x 720", "1600 x 900", "1920 x 1080", "2560 x 1440"]
const RESOLUTION_VALUES := ["1280x720", "1600x900", "1920x1080", "2560x1440"]
const AA_LABELS := ["Off", "4x MSAA", "TAA"]
const AA_VALUES := ["off", "msaa4", "taa"]


func _ready() -> void:
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 0.35
	_save_timer.timeout.connect(GameState.save_meta)
	add_child(_save_timer)
	_continue.pressed.connect(func() -> void: continue_requested.emit())
	_start.pressed.connect(_on_start)
	_elemental = _start.duplicate(Node.DUPLICATE_GROUPS) as Button
	_elemental.name = "ElementalButton"
	_elemental.text = "ELEMENTAL KEYS"
	_elemental.offset_left = _start.offset_right + 20.0
	_elemental.offset_right = _start.offset_right + 20.0 + (_start.offset_right - _start.offset_left)
	_elemental.tooltip_text = "A fresh procedural floor of elemental creatures. Find three keys to open the boss chamber."
	add_child(_elemental)
	_elemental.pressed.connect(_on_elemental)
	_settings.pressed.connect(_toggle_settings)
	_quit.pressed.connect(_on_quit)
	_back.pressed.connect(_toggle_settings)
	_apply_glass()
	_apply_melt_style()

	_sensitivity.value = float(GameState.settings.get("sensitivity", 0.0028))
	_fov.value = float(GameState.settings.get("fov", 90.0))
	_shake.value = float(GameState.settings.get("shake", 1.0))
	_volume.value = float(GameState.settings.get("master", 0.85))
	_music.value = float(GameState.settings.get("music", 0.8))
	_sfx_slider.value = float(GameState.settings.get("sfx", 0.9))
	_gore.button_pressed = bool(GameState.settings.get("gore", true))
	_bob.value = float(GameState.settings.get("bob", 1.0))
	_damage_numbers.button_pressed = bool(GameState.settings.get("damage_numbers", false))
	_post_fx.button_pressed = bool(GameState.settings.get("post_fx", true))
	_invert_y.button_pressed = bool(GameState.settings.get("invert_y", false))
	var saved_cap := int(GameState.settings.get("fps_limit", DisplaySettings.FPS_LIMIT))
	_frame_limit.value = DisplaySettings.fps_slider_value(saved_cap)
	_frame_limit_value.text = DisplaySettings.fps_label(saved_cap)
	_vsync.button_pressed = bool(GameState.settings.get("vsync", true))
	_fill_choices(_quality, QUALITY_LABELS, QUALITY_VALUES,
		str(GameState.settings.get("quality", "high")))
	_fill_choices(_display, DISPLAY_LABELS, DISPLAY_VALUES,
		str(GameState.settings.get("display_mode", "borderless")))
	_fill_choices(_resolution, RESOLUTION_LABELS, RESOLUTION_VALUES,
		str(GameState.settings.get("resolution", "1920x1080")))
	_fill_choices(_aa, AA_LABELS, AA_VALUES,
		DisplaySettings.normalise_aa(str(GameState.settings.get("aa", "msaa4"))))
	_resolution.disabled = str(GameState.settings.get("display_mode", "borderless")) == "fullscreen"

	_sensitivity.value_changed.connect(_on_sensitivity)
	_fov.value_changed.connect(_on_fov)
	_shake.value_changed.connect(_on_setting.bind("shake"))
	_volume.value_changed.connect(_on_audio.bind("master"))
	_music.value_changed.connect(_on_audio.bind("music"))
	_sfx_slider.value_changed.connect(_on_audio.bind("sfx"))
	_gore.toggled.connect(_on_gore)
	_bob.value_changed.connect(_on_bob)
	_damage_numbers.toggled.connect(_on_bool.bind("damage_numbers"))
	_post_fx.toggled.connect(_on_bool.bind("post_fx"))
	_invert_y.toggled.connect(_on_bool.bind("invert_y"))
	_frame_limit.value_changed.connect(_on_frame_limit)
	_vsync.toggled.connect(_on_vsync)
	_quality.item_selected.connect(_on_choice.bind(_quality))
	_display.item_selected.connect(_on_choice.bind(_display))
	_resolution.item_selected.connect(_on_choice.bind(_resolution))
	_aa.item_selected.connect(_on_choice.bind(_aa))
	_panel.visible = false


## Both arrays must be the same length; a shorter value list would leave an
## option with no save value and a silently broken choice.
func _fill_choices(button: OptionButton, labels: Array, values: Array,
		current: String) -> void:
	button.clear()
	assert(labels.size() == values.size(), "choice labels and values must pair up")
	for i in labels.size():
		button.add_item(String(labels[i]), i)
		button.set_item_metadata(i, String(values[i]))
	button.select(maxi(0, values.find(current)))


## Quality, display, resolution and AA all apply immediately, including from
## Pause -> Settings. The window resize is guarded for headless test runs inside
## DisplaySettings so a gate never tries to move a dummy window.
func _on_choice(index: int, button: OptionButton) -> void:
	var key := ""
	match String(button.name):
		"Quality":
			key = "quality"
		"Display":
			key = "display_mode"
		"Resolution":
			key = "resolution"
		"Aa":
			key = "aa"
	if key == "":
		return
	var value := str(button.get_item_metadata(index))
	GameState.settings[key] = value
	if key == "display_mode":
		_resolution.disabled = value == "fullscreen"
	DisplaySettings.apply(GameState.settings)
	_queue_meta_save()


func _on_sensitivity(value: float) -> void:
	GameState.settings["sensitivity"] = value
	_queue_meta_save()


func _on_fov(value: float) -> void:
	GameState.settings["fov"] = value
	for node in get_tree().get_nodes_in_group(&"player"):
		if node is Player and node.camera != null:
			node.camera.fov = value
	_queue_meta_save()


func _on_setting(value: float, key: String) -> void:
	GameState.settings[key] = value
	_queue_meta_save()


## The bus is the single owner of loudness; the slider only writes the setting
## and hands it to Sfx, which re-applies all three buses at once.
func _on_audio(value: float, key: String) -> void:
	Sfx.set_volume(key, value)
	_queue_meta_save()


func _on_gore(pressed: bool) -> void:
	GameState.settings["gore"] = pressed
	GameState.save_meta()


func _on_bob(value: float) -> void:
	GameState.settings["bob"] = value
	_queue_meta_save()


func _on_bool(pressed: bool, key: String) -> void:
	GameState.settings[key] = pressed
	GameState.save_meta()


## The slider's top step is Unlimited. Stored as 0 so Engine.max_fps carries
## the meaning directly and a save never records the UI sentinel.
func _on_frame_limit(value: float) -> void:
	var step := int(value)
	var saved := 0 if step >= DisplaySettings.FPS_UNLIMITED else step
	GameState.settings["fps_limit"] = saved
	_frame_limit_value.text = DisplaySettings.fps_label(saved)
	DisplaySettings.apply_frame_rate(saved)
	_queue_meta_save()


func _on_vsync(pressed: bool) -> void:
	GameState.settings["vsync"] = pressed
	DisplaySettings.apply_vsync(pressed)
	_queue_meta_save()


func _toggle_settings() -> void:
	if _melting:
		return
	if _from_pause:
		_flush_meta_save()
		_from_pause = false
		visible = false
		settings_closed.emit()
		return
	var opening := not _panel.visible
	if not opening:
		_flush_meta_save()
	_panel.visible = opening
	_refresh_continue()
	_set_intro_visible(not opening)


## Pause -> Settings reuses the authored panel instead of duplicating the
## controls. Back (or Esc in main) returns to the pause screen, never to a
## title screen that could start a second run.
func open_settings_from_pause() -> void:
	_from_pause = true
	visible = true
	_panel.visible = true
	_set_intro_visible(false)
	_continue.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


## The settings pane is glass, so anything still drawn behind it shows through
## the form. Wordmark, tagline, control legend, rule and footer all step aside
## with the title buttons while the panel is open.
func _set_intro_visible(shown: bool) -> void:
	for node in _intro():
		if is_instance_valid(node):
			node.visible = shown
	for button in [_start, _settings, _quit]:
		button.visible = shown
	# Continue is not touched here: `_refresh_continue()` owns it, and every
	# caller of this already ran it.


func _intro() -> Array[CanvasItem]:
	var nodes: Array[CanvasItem] = [$Rule, $Title, $Tagline, $Controls, $Footer]
	return nodes


## Single source of truth for the Continue button: it exists only while a valid
## save is on disk and the settings panel is closed.
func _refresh_continue() -> void:
	var has_save := GameState.has_saved_run() and not _panel.visible
	_continue.visible = has_save
	_continue.disabled = not has_save


var _elemental: Button


func _on_elemental() -> void:
	if _melting:
		return
	_flush_meta_save()
	await _play_melt()
	elemental_requested.emit()


func _on_start() -> void:
	if _melting:
		return
	_flush_meta_save()
	var seed_override := 0
	var seed_text := _seed.text.strip_edges()
	if seed_text != "" and seed_text.is_valid_int():
		seed_override = int(seed_text)
	await _play_melt()
	start_requested.emit(seed_override)


# ---------------------------------------------------------------- glass + melt

## The title screen wears the liquid-glass shader. It samples the screen behind
## the control, so the theme's opaque button plates have to go first - otherwise
## the shader would just blur its own button. The glass supplies the fill and the
## edge highlight, and hover brightens the pane instead of swapping a StyleBox.
func _apply_glass() -> void:
	var clear := StyleBoxEmpty.new()
	for button in _glass_buttons():
		for slot in ["normal", "hover", "pressed", "disabled", "focus"]:
			button.add_theme_stylebox_override(slot, clear)
		button.mouse_entered.connect(_set_glass_lit.bind(button, true))
		button.mouse_exited.connect(_set_glass_lit.bind(button, false))


func _glass_buttons() -> Array[Button]:
	var buttons: Array[Button] = [_continue, _start, _settings, _quit]
	if _elemental != null:
		buttons.append(_elemental)
	return buttons


func _set_glass_lit(button: Button, lit: bool) -> void:
	var glass := button.get_node_or_null("Glass") as ColorRect
	if glass == null or _melting:
		return
	var target := Color(1.35, 1.3, 1.22, 1.0) if lit else Color.WHITE
	var tween := create_tween()
	tween.tween_property(glass, "modulate", target, 0.12)


## The Doom melt: the background burns away through the noise threshold in
## `melt_transition.gdshader`, a rim quad above the menu carries the same burn
## over the furniture, and the controls themselves tint to ember and fade on a
## short staggered tween so no text outlives the plate it sits on.
func _play_melt() -> void:
	if _melting:
		return
	_melting = true
	for button in _glass_buttons():
		button.disabled = true
	Sfx.play("melt_debris", -4.0)
	_set_melt_progress(0.0)
	_melt_rim.visible = true
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_method(_set_melt_progress, 0.0, 1.0, MELT_SECONDS).set_trans(Tween.TRANS_SINE)
	var index := 0
	for node in _furniture():
		if not is_instance_valid(node):
			continue
		tween.tween_property(node, "modulate", Color(1.0, 0.45, 0.18, 0.0),
			MELT_FURNITURE_SECONDS).set_delay(0.04 * float(index))
		index += 1
	await tween.finished
	_reset_melt()


## One writer for the pattern the two melt materials must share.
func _apply_melt_style() -> void:
	for material in [_background.material, _melt_rim.material]:
		var shader := material as ShaderMaterial
		if shader == null:
			continue
		shader.set_shader_parameter("noise_scale", MELT_NOISE_SCALE)
		shader.set_shader_parameter("edge_width", MELT_EDGE_WIDTH)
		shader.set_shader_parameter("drip", MELT_DRIP)


func _set_melt_progress(value: float) -> void:
	for material in [_background.material, _melt_rim.material]:
		if material is ShaderMaterial:
			(material as ShaderMaterial).set_shader_parameter("progress", value)


## Everything the burn covers, in draw order. The background and the rim layer
## carry the shader; these are the things that fade with it.
func _furniture() -> Array[CanvasItem]:
	# The scrim goes first: it is the plate the rest sits on, and burning it away
	# is what lets the melted holes show the room behind instead of staying dark.
	var nodes: Array[CanvasItem] = [$Scrim]
	nodes.append_array(_intro())
	nodes.append(_panel)
	for button in _glass_buttons():
		nodes.append(button)
	return nodes


## Restores the title before it can be shown again - a death or a win comes back
## here, and a half-burned menu must not stick around.
func _reset_melt() -> void:
	_melting = false
	for node in _furniture():
		if is_instance_valid(node):
			node.modulate = Color.WHITE
	_set_melt_progress(0.0)
	_melt_rim.visible = false
	_start.disabled = false
	_settings.disabled = false
	_quit.disabled = false
	_refresh_continue()


func close_settings_from_pause() -> void:
	_flush_meta_save()
	_from_pause = false
	visible = false


func _on_quit() -> void:
	if _melting:
		return
	_flush_meta_save()
	quit_requested.emit()


## Stop waiting for the drag to settle and persist now. Used on close, start and
## quit so a fast click can never lose the last slider position.
func _queue_meta_save() -> void:
	_save_timer.start()


func _flush_meta_save() -> void:
	if _save_timer != null and not _save_timer.is_stopped():
		_save_timer.stop()
		GameState.save_meta()


func _exit_tree() -> void:
	_flush_meta_save()


func show_menu() -> void:
	visible = true
	_from_pause = false
	_reset_melt()
	_panel.visible = false
	_refresh_continue()
	_set_intro_visible(true)
	var ascension := ""
	if GameState.ascension_level > 0:
		ascension = "   ·   ascension %d" % GameState.ascension_level
	if GameState.blueprints.size() > 0:
		_footer.text = "%d blueprints known   ·   best depth reached floor %d%s" % [
			GameState.blueprints.size(), maxi(1, GameState.best_floor + 1), ascension]
	elif GameState.ascension_level > 0:
		_footer.text = "ascension %d   ·   %s" % [GameState.ascension_level, GameState.ascension_description()]
	else:
		_footer.text = ""
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
