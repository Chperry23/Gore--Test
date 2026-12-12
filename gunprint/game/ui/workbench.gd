extends Control
## The bench (C-09 default: full-screen 2.5D grid over a dimmed scene).
##
## Layout and copy live in `scenes/ui/workbench.tscn`. The grid is the one thing
## that stays drawn: it is a canvas of cells whose rect and cell size are
## editor values on the node, so the drawing and the clicks cannot drift apart.

signal closed
signal printed

var player: Player
var working: BuildDef
var selected: PartDef
var selected_filament: FilamentDef
var _errors: PackedStringArray = PackedStringArray()
var _hover := Vector2i(-1, -1)
var _message_time := 0.0
## C-05: mirrored is the default for every mirrorable part. The checkbox is
## an explicit opt-out for builds that want asymmetry.
var mirror_enabled := true
## The preview rebuild is coalesced to one per frame: editing a name calls
## _refresh several times, but geometry only changes when the build changes.
var _preview_dirty := false

@export_group("Bed")
## C-03: the default bed before a handguard widens it.
@export var base_grid := Vector2i(14, 6)
## Validation sentences the panel can show before it summarises the rest.
@export var validation_lines := 3

const BODY := "Margin/Layout/Body"
const MAIN := BODY + "/Main"
const CATALOG := BODY + "/Catalog"
const SIDE := BODY + "/Side"

@onready var _grid: Control = get_node(MAIN + "/Bed/Grid")
@onready var _name_edit: LineEdit = get_node(MAIN + "/Bed/NameRow/NameEdit")
@onready var _auto_name: Button = get_node(MAIN + "/Bed/NameRow/AutoNameButton")
@onready var _subtitle: Label = get_node("Margin/Layout/Header/Subtitle")
@onready var _palette: VBoxContainer = get_node(CATALOG + "/PaletteScroll/Palette")
@onready var _stats_panel: PanelContainer = get_node(SIDE + "/StatsPanel")
@onready var _stats: Label = get_node(SIDE + "/StatsPanel/Stats")
@onready var _errors_label: Label = get_node(MAIN + "/Bed/Errors")
@onready var _message: Label = get_node(MAIN + "/Bed/Message")
@onready var _print: Button = get_node(MAIN + "/Bed/Actions/PrintButton")
@onready var _clear: Button = get_node(MAIN + "/Bed/Actions/ClearButton")
@onready var _filament_button: Button = get_node(SIDE + "/FilamentButton")
@onready var _stage: BenchStage = get_node(MAIN + "/Stage")
@onready var _preset_buttons: Array = [
	get_node(CATALOG + "/Preset1"),
	get_node(CATALOG + "/Preset2"),
	get_node(CATALOG + "/Preset3"),
]
@onready var _mirror: CheckButton = get_node(CATALOG + "/MirrorCheck")
## Kept as named handles because the smoke test and the framing probe reach the
## gun and camera through the bench. They now live in the stage.
var _preview_root: Node3D


func _ready() -> void:
	_grid.bench = self
	# The bed fills its column, so its size is only known once the container has
	# laid out. Recompute the cell scale on every resize instead of trusting the
	# size it had when the bench opened.
	_grid.resized.connect(_fit_grid)
	_print.pressed.connect(_on_print)
	_clear.pressed.connect(_on_clear)
	_name_edit.text_changed.connect(_on_name_changed)
	_auto_name.pressed.connect(_on_auto_name)
	for i in _preset_buttons.size():
		_preset_buttons[i].gui_input.connect(_on_preset_input.bind(i))
	get_node(SIDE + "/CloseButton").pressed.connect(close)
	_filament_button.pressed.connect(_on_cycle_filament)
	_filament_button.tooltip_text = "Build-wide material: printing stamps every cell with this filament."
	get_node(MAIN + "/StageHeader/ResetButton").pressed.connect(_stage.reset_view)
	_preview_root = _stage.gun_root
	_mirror.tooltip_text = "New parts mount on the gun's left/depth side instead of the right."
	_mirror.toggled.connect(_on_mirror_toggled)
	_mirror.button_pressed = true
	mirror_enabled = true


func open(player_ref: Player) -> void:
	player = player_ref
	working = GameState.build.duplicate(true) if GameState.build != null else BuildDef.new()
	selected_filament = GameState.filament_by_id(&"pla_basic")
	if selected_filament == null and not GameState.filaments.is_empty():
		selected_filament = GameState.filaments[0]
	## A resumed/continued build keeps its own filament intent.
	_sync_filament_from(working)
	var known := GameState.known_parts()
	selected = known[0] if not known.is_empty() else null
	_recompute_grid()
	_errors = BuildValidator.validate(working, GameState.catalog)
	_message_time = 0.0
	_name_edit.text = working.display_name
	visible = true
	_refresh_presets()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_build_palette()
	_stage.reset_view()
	_refresh()
	_grid.queue_redraw()
	# E-18: one quiet, one-time explanation instead of a modal tutorial. It
	# repeats only if the meta file is cleared.
	if not bool(GameState.settings.get("bench_tutorial_seen", false)):
		_flash("Place parts on the grid. Print & equip once the build is VALID.")
		GameState.settings["bench_tutorial_seen"] = true
		GameState.save_meta()


func close() -> void:
	if not visible:
		return
	visible = false
	if GameState.mouse_capture:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	closed.emit()


# ---------------------------------------------------------------- palette

## The list is grouped by class so forty parts never read as one wall. Headers
## and buttons share the same scroll column; keeping buttons as direct children
## also keeps the existing palette probes working without a special tree walk.
func _build_palette() -> void:
	for child in _palette.get_children():
		_palette.remove_child(child)
		child.queue_free()
	for section in PartCatalog.sections(GameState.known_parts()):
		var klass := int(section["class"])
		var header := Label.new()
		header.name = "Section%d" % klass
		header.text = "%s   %d" % [section["label"], int(section["count"])]
		header.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header.add_theme_font_size_override("font_size", 11)
		header.add_theme_color_override("font_color", PartColors.of(klass).lightened(0.15))
		header.custom_minimum_size = Vector2(0, 18)
		_palette.add_child(header)
		var parts: Array = section["parts"]
		for part in parts:
			_palette.add_child(_palette_button(part as PartDef))
	_refresh_palette_text()


func _palette_button(part: PartDef) -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(0, 26)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.clip_text = true
	button.add_theme_font_size_override("font_size", 12)
	button.add_theme_color_override("font_color", PartColors.of(part.part_class))
	button.set_meta(&"part_id", part.id)
	# The grid only accepts a bond where both faces point at each other, so a
	# part that hangs off the wrong side of the receiver is rejected even though
	# it looks attached. Say the side before the player builds it.
	var hint := BuildValidator.mount_hint(part)
	button.tooltip_text = part.description if hint.is_empty() else "%s\nPlace it %s." % [part.description, hint]
	button.pressed.connect(_select_part.bind(part.id))
	return button


## Compact spec tag: size, family (for barrels/feeds), volley cost, mount side.
func _part_tag(part: PartDef) -> String:
	# The formatter lives on PartColors so the attachment rig's catalogue
	# shows the same line without a second copy that can drift.
	return PartColors.palette_tag(part)


func _refresh_palette_text() -> void:
	# Sections are VBox children now; a direct-child walk would leave the
	# selected highlight and tag text frozen on the first button of each group.
	for child in _palette.find_children("*", "Button", true, false):
		var button := child as Button
		var part := GameState.part_by_id(button.get_meta(&"part_id", &""))
		if part == null:
			continue
		var chosen := selected != null and selected.id == part.id
		var marker := "> " if chosen else ""
		button.text = "%s%s   %s" % [marker, part.display_name, _part_tag(part)]
		button.add_theme_color_override("font_color",
			Color(1, 0.701961, 0.278431) if chosen else Color(0.78, 0.83, 0.87))


func _select_part(part_id: StringName) -> void:
	selected = GameState.part_by_id(part_id)
	_refresh_palette_text()
	_grid.queue_redraw()


# ---------------------------------------------------------------- editing

func _refresh() -> void:
	_fit_grid()
	_subtitle.text = "Filament %d   Scrap %d   GRID %dx%d   %s" % [
		GameState.filament, GameState.coins,
		working.grid_width, working.grid_height,
		working.display_name if working != null else ""]
	_print.disabled = not _errors.is_empty()
	_filament_button.text = "%s  (%d/cell)" % [
		selected_filament.display_name if selected_filament != null else "-",
		selected_filament.cost_per_cell if selected_filament != null else 0]
	_errors_label.text = _error_text()
	_errors_label.add_theme_color_override("font_color",
		Color(1, 0.6, 0.5) if not _errors.is_empty() else Color(0.4, 0.9, 0.6))
	_stats.text = _stats_text()
	_preview_dirty = true


## The panel is a fixed slice of the bench, so a build with many unattached
## parts cannot push the print button off the screen. The grid's red border and
## the "and N more" line still say the rest is there.
func _error_text() -> String:
	if _errors.is_empty():
		return "VALID"
	var shown := PackedStringArray()
	for i in mini(_errors.size(), validation_lines):
		shown.append(_errors[i])
	if _errors.size() > validation_lines:
		shown.append("...and %d more" % (_errors.size() - validation_lines))
	return "\n".join(shown)


func _stats_text() -> String:
	var totals := BuildValidator.totals(working, GameState.catalog)
	var cells: int = totals["cells"]
	var cost := selected_filament.print_cost(cells) if selected_filament != null else 0
	var family := Weapon.ammo_family(working, GameState.catalog)
	var ammo := GameState.ammo_def(GameState.selected_ammo)
	if ammo == null or ammo.family_name() != family:
		ammo = GameState.ammo_def(GameState.first_ammo_for_family(family))
	var stats := Weapon.preview_stats(working, GameState.catalog, _live_tuning(), totals,
		null, ammo)
	var lines := PackedStringArray()
	lines.append("BUILD")
	lines.append("%d cells   %.2f kg" % [cells, totals["mass_kg"]])
	lines.append("Cost %d filament" % cost)
	lines.append("Bed %dx%d" % [working.grid_width, working.grid_height])
	var left := 0
	var right := 0
	for index in working.placements.size():
		if working.mirrored_at(index):
			left += 1
		else:
			right += 1
	lines.append("Sides   %dL  %dR" % [left, right])
	# A volley fires every ballistic barrel at once, so the bench has to show the
	# barrel count and what one trigger pull costs before the player prints it.
	var ballistic := Weapon.ballistic_barrels(working, GameState.catalog)
	var launchers := Weapon.launcher_barrels(working, GameState.catalog)
	var volley := Weapon.volley_cost_for(working, GameState.catalog)
	lines.append("VOLUME   %d %s%s" % [ballistic.size(),
		"barrel" if ballistic.size() == 1 else "barrels",
		("  (+%d launcher)" % launchers.size()) if not launchers.is_empty() else ""])
	lines.append("COST     %d unit%s/volley" % [volley, "" if volley == 1 else "s"])
	lines.append("AMMO     %s  ·  %s" % [ammo.display_name if ammo != null else "-",
		String(family)])
	lines.append("")
	for row in [
		["Damage", "%.1f" % stats["damage"]],
		["Fire rate", "%.1f /s" % stats["fire_rate"]],
		["Spread", "%.1f deg" % stats["spread"]],
		["Velocity", "%.0f m/s" % stats["velocity"]],
		["Magazine", "%d" % int(stats["capacity"])],
		["Reload", "%.2f s" % stats["reload"]],
		["Heat", "%.2f" % stats["heat"]],
		["Recoil", "%.3f" % stats["recoil"]],
		["Handling", "%.2f" % stats["handling"]],
		["Falloff", _falloff_text(stats)],
		["Penetration", "%.1f" % float(stats.get("penetration", 0.0))],
	]:
		lines.append("%s   %s" % [row[0], row[1]])
	if float(stats.get("burn_dps", 0.0)) > 0.0:
		lines.append("Burn   %.1f/s %.1fs" % [float(stats.get("burn_dps", 0.0)),
			float(stats.get("burn_seconds", 0.0))])
	if float(stats.get("stagger_force", 0.0)) > 0.0:
		lines.append("Stagger   %.1f" % float(stats.get("stagger_force", 0.0)))
	return "\n".join(lines)


## The live weapon owns the assigned tuning resource; GameState's copy is the
## fallback for a bench opened before a player/weapon exists. This prevents an
## editor from assigning a different tuning to the Weapon node and silently
## getting a different number in the bench.
func _falloff_text(stats: Dictionary) -> String:
	var end := float(stats.get("falloff_end_m", 0.0))
	if end <= 0.0:
		return "-"
	return "%.0f-%.0fm x%.2f" % [float(stats.get("falloff_start_m", 0.0)), end,
		float(stats.get("falloff_min", 1.0))]


## C-03: recompute the bed from the parts actually mounted. A handguard can
## widen it; removing the last extension shrinks it back to the authored base.
func _recompute_grid() -> void:
	if working == null:
		return
	var target := base_grid
	for index in working.placements.size():
		var part := GameState.part_by_id(working.part_id_at(index))
		if part == null:
			continue
		target.x = maxi(target.x, part.grid_extension.x)
		target.y = maxi(target.y, part.grid_extension.y)
	working.grid_width = clampi(target.x, 4, 24)
	working.grid_height = clampi(target.y, 2, 12)


func _fit_grid() -> void:
	if working == null or _grid == null:
		return
	# The bed fills the middle column; change the cell scale so a 20x8 handguard
	# bed remains fully visible without moving the bench layout. The first frame
	# after `visible = true` can still report a zero-sized column, and a zero
	# cell size would make every click divide by zero.
	var px := floorf(minf(_grid.size.x / float(working.grid_width),
		_grid.size.y / float(working.grid_height)))
	_grid.cell_px = maxf(12.0, px)


func _live_tuning() -> WeaponTuning:
	if player != null and player.weapon != null and player.weapon.tuning != null:
		return player.weapon.tuning
	return GameState.weapon_tuning


func _validate() -> void:
	_errors = BuildValidator.validate(working, GameState.catalog)
	_refresh()


## Load the first filament actually used by the build. The bench has one
## filament selector, so a preset must not silently print with the previous
## selection instead of the material it was saved with.
func _sync_filament_from(build: BuildDef) -> void:
	if build == null:
		return
	for placement in build.placements:
		var filament := GameState.filament_by_id(StringName(str(placement.get("filament", ""))))
		if filament != null:
			selected_filament = filament
			return


func _on_mirror_toggled(pressed: bool) -> void:
	mirror_enabled = pressed
	_flash("New parts mount on the left/depth side" if pressed else "New parts mount on the right/depth side")


func _on_cycle_filament() -> void:
	if GameState.filaments.is_empty():
		return
	var index := GameState.filaments.find(selected_filament)
	index = (index + 1) % GameState.filaments.size()
	selected_filament = GameState.filaments[index]
	_refresh()
	_grid.queue_redraw()


## C-19: the player names the gun they built. The field edits the working copy
## immediately so the subtitle and print message agree with what is typed.
func _on_name_changed(text: String) -> void:
	if working != null:
		working.display_name = text.strip_edges()
		_refresh()


func _clean_name() -> String:
	var name := _name_edit.text.strip_edges()
	return name if not name.is_empty() else "Untitled build"


func _on_auto_name() -> void:
	if working == null:
		return
	_name_edit.text = BuildDef.suggest_name(working, GameState.catalog)
	working.display_name = _name_edit.text


func _refresh_presets() -> void:
	for i in _preset_buttons.size():
		var build := GameState.preset(i)
		_preset_buttons[i].text = "P%d  %s" % [i + 1, build.display_name if build != null else "empty"]


## C-20: click a slot to load it, right-click to save the current working copy.
func _on_preset_input(event: InputEvent, index: int) -> void:
	if not (event is InputEventMouseButton) or not event.pressed:
		return
	if event.button_index == MOUSE_BUTTON_LEFT:
		var build := GameState.preset(index)
		if build == null:
			_flash("Preset P%d is empty" % (index + 1))
			return
		working = build.duplicate(true)
		_name_edit.text = working.display_name
		_sync_filament_from(working)
		_recompute_grid()
		_validate()
		_grid.queue_redraw()
		_flash("Loaded preset P%d" % (index + 1))
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		working.display_name = _clean_name()
		if GameState.save_preset(index, working):
			_refresh_presets()
			_flash("Saved preset P%d" % (index + 1))
		else:
			_flash("Cannot save an empty build")


func _on_clear() -> void:
	if working == null:
		return
	working.clear()
	_recompute_grid()
	_validate()
	_grid.queue_redraw()


func _on_print() -> void:
	if working == null or selected_filament == null:
		return
	_validate()
	if not _errors.is_empty():
		_flash("Cannot print: fix the errors first")
		return
	var cells := _count_cells(working)
	var cost := selected_filament.print_cost(cells)
	if GameState.filament < cost:
		_flash("Not enough filament (%d needed, %d held)" % [cost, GameState.filament])
		return
	GameState.spend_filament(cost)
	if randf() < selected_filament.failure_chance:
		_fail_print(cost)
		return
	_stamp_filament(working, selected_filament)
	working.display_name = _clean_name()
	GameState.build = working.duplicate(true)
	if player != null and player.weapon != null:
		player.weapon.equip(GameState.build, GameState.catalog)
	_flash("Printed: %s, %d cells, %d filament" % [working.display_name, cells, cost])
	Sfx.play("print_done", -4.0)
	printed.emit()
	_refresh()
	queue_redraw()


func _count_cells(build: BuildDef) -> int:
	var cells := 0
	for placement in build.placements:
		var part := GameState.part_by_id(placement.get("part", &""))
		if part != null:
			cells += part.cell_area()
	return cells


## A warped print refunds half, so a bad roll costs time and material but never
## the whole run.
func _fail_print(cost: int) -> void:
	var refund := int(cost * 0.5)
	GameState.add_filament(refund)
	_flash("Print failed - %s warped. Refunded %d." % [selected_filament.display_name, refund])
	Sfx.play("print_fail", -3.0)


## Filament is deliberately a build-wide choice: one selector, one price, one
## material stamped across the print. Presets save and restore that material,
## not a mixed set of per-cell materials.
func _stamp_filament(build: BuildDef, filament: FilamentDef) -> void:
	for placement in build.placements:
		placement["filament"] = filament.id


func _flash(text: String) -> void:
	_message.text = text
	_message_time = 3.0
	queue_redraw()


func _process(delta: float) -> void:
	if _message_time > 0.0:
		_message_time -= delta
		if _message_time <= 0.0:
			_message.text = ""
	if _preview_dirty and visible:
		_preview_dirty = false
		_refresh_preview()


## The stage owns assembly, framing, orbit and presentation. The bench only
## hands it the working build, so a name edit cannot reset the player's view.
func _refresh_preview() -> void:
	if _stage == null:
		return
	_stage.show_build(working, GameState.catalog, GameState.filaments)


# ---------------------------------------------------------------- editing
# The grid widget reports cells; the rules stay here.

func _place_at(cell: Vector2i) -> void:
	if selected == null:
		_flash("Pick a part from the list first")
		return
	var part := selected
	if cell.x + part.footprint.x > working.grid_width or cell.y + part.footprint.y > working.grid_height:
		_flash("Does not fit there")
		return
	## C-05 is a depth-side choice, not a front/back flip. The grid keeps the
	## footprint in its cell and the assembler reflects the part on Z.
	working.add(part.id, cell, mirror_enabled and part.mirrorable,
		selected_filament.id if selected_filament else &"")
	_recompute_grid()
	_validate()
	_grid.queue_redraw()


func _remove_at(cell: Vector2i) -> void:
	# An internal part shares the receiver's cells, so a click on the receiver can
	# land on two placements. Take the internal part out first, otherwise one
	# right-click would delete the core of the gun with the bolt carrier.
	var pick := -1
	for i in working.placements.size():
		var part := GameState.part_by_id(working.part_id_at(i))
		if part == null:
			continue
		var covered := Rect2i(working.cell_at(i), part.footprint)
		if not covered.has_point(cell):
			continue
		if part.internal:
			pick = i
			break
		if pick < 0:
			pick = i
	if pick < 0:
		return
	working.placements.remove_at(pick)
	_recompute_grid()
	_validate()
	_grid.queue_redraw()


func _cell_clicked(cell: Vector2i, right_click: bool) -> void:
	if working == null:
		return
	if right_click:
		_remove_at(cell)
	else:
		_place_at(cell)


func _input(event: InputEvent) -> void:
	if not visible:
		return
	# R is the display reset, but it must not swallow a typed gun name.
	if event is InputEventKey and event.pressed and not event.echo \
			and ((event as InputEventKey).keycode == KEY_R \
				or (event as InputEventKey).physical_keycode == KEY_R) \
			and not _name_edit.has_focus():
		_stage.reset_view()
		accept_event()
		return
	if event.is_action_pressed("pause"):
		close()
		accept_event()
