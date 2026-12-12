class_name ElementalHud
extends Control
## Top-centre key tracker for the Elemental Keys level: three sockets that fill
## with each key's colour (or its icon), plus the objective line.

var _sockets: Array[Panel] = []
var _icons: Array[TextureRect] = []
var _label: Label


func _ready() -> void:
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.0
	anchor_bottom = 0.0
	offset_left = -150.0
	offset_right = 150.0
	offset_top = 58.0
	offset_bottom = 142.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.position = Vector2(0, 0)
	row.size = Vector2(300, 44)
	row.add_theme_constant_override("separation", 18)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	for i in 3:
		var socket := Panel.new()
		socket.custom_minimum_size = Vector2(40, 40)
		socket.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(socket)
		var icon := TextureRect.new()
		icon.set_anchors_preset(Control.PRESET_FULL_RECT)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		socket.add_child(icon)
		_sockets.append(socket)
		_icons.append(icon)
	_label = Label.new()
	_label.position = Vector2(0, 50)
	_label.size = Vector2(300, 26)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 15)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 6)
	add_child(_label)
	ElementalRun.events.changed.connect(_refresh)
	_refresh()


func _exit_tree() -> void:
	if ElementalRun.events.changed.is_connected(_refresh):
		ElementalRun.events.changed.disconnect(_refresh)


func _refresh() -> void:
	visible = ElementalRun.active
	if not visible or _label == null:
		return
	for i in 3:
		var def: ElementDef = ElementalRun.key_elements[i] if i < ElementalRun.key_elements.size() else null
		var have := ElementalRun.has_key(def)
		var style := StyleBoxFlat.new()
		var c := def.glow_color if def != null else Color.GRAY
		style.bg_color = Color(c, 0.9) if have else Color(0.05, 0.05, 0.07, 0.7)
		style.border_color = c
		style.set_border_width_all(3)
		style.set_corner_radius_all(20)
		style.shadow_color = Color(c, 0.6 if have else 0.0)
		style.shadow_size = 10 if have else 0
		_sockets[i].add_theme_stylebox_override("panel", style)
		_icons[i].texture = def.key_icon if def != null else null
		_icons[i].modulate = Color.WHITE if have else Color(1, 1, 1, 0.35)
		_sockets[i].tooltip_text = def.key_name if def != null else ""
	if ElementalRun.has_all_keys():
		_label.text = "ALL KEYS — BREAK THE SEAL"
		_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.5))
	else:
		_label.text = "ELEMENTAL KEYS  %d / %d" % [ElementalRun.collected.size(), maxi(3, ElementalRun.keys_needed())]
		_label.add_theme_color_override("font_color", Color(0.9, 0.9, 1.0))
