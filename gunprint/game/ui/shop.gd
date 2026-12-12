extends Control
## D-12 default: three items, always the same shape. Layout lives in
## `scenes/ui/shop.tscn`; bought with scrap so filament stays interesting.
##
## The full heal is deliberately not a flat price. Every purchase in a run makes
## the next one dearer (`GameState.heal_price()` reads the authored curve on
## RunTuning), so the row stays buyable and the number in front of the player
## climbs. That is the decision the shop exists to ask: heal now, or push on and
## pay more later.

signal closed
signal purchased(text: String)

@export_group("Prices")
@export var filament_price := 18
@export var part_price := 40

var _items: Array[Dictionary] = []


func _ready() -> void:
	for index in 3:
		var row: Label = get_node("Row%d" % index)
		var button: Button = get_node("Buy%d" % index)
		row.set_meta(&"index", index)
		button.pressed.connect(_buy.bind(index))
	$Hint.text = "bought with scrap · full heal costs more each time"
	$LeaveButton.pressed.connect(close_shop)


func open_shop() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = GameState.seed_value + GameState.floor_index * 31 + GameState.rooms_cleared
	var unknown: Array[StringName] = []
	for part in GameState.catalog:
		if not GameState.has_blueprint(part.id):
			unknown.append(part.id)
	var part_id: StringName = unknown[rng.randi_range(0, unknown.size() - 1)] if not unknown.is_empty() else &""
	_items = [
		{"key": "filament", "label": "20 filament", "cost": filament_price, "part": &""},
		{"key": "health", "label": "Full heal", "cost": GameState.heal_price(), "part": &""},
		{"key": "part", "label": "Blueprint: %s" % _part_name(part_id), "cost": part_price, "part": part_id},
	]
	_refresh()
	visible = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _part_name(part_id: StringName) -> String:
	var part := GameState.part_by_id(part_id)
	return part.display_name if part != null else "nothing left"


## The heal's price is derived every refresh, never cached in the item list, so a
## purchase made at this counter immediately shows the next price.
func _refresh() -> void:
	$Scrap.text = "SCRAP  %d" % GameState.coins
	var at_full_health := _player_at_full_health()
	for index in _items.size():
		var item: Dictionary = _items[index]
		if item["key"] == "health":
			item["cost"] = GameState.heal_price()
		(get_node("Row%d" % index) as Label).text = String(item["label"])
		(get_node("Price%d" % index) as Label).text = "%d" % int(item["cost"])
		var button: Button = get_node("Buy%d" % index)
		# The label and the disabled state are decided here and nowhere else, so a
		# refresh can never overwrite the SOLD it just set on a retired row.
		var sold_out: bool = item["key"] == "part" and item["part"] == &""
		var nothing_to_heal: bool = item["key"] == "health" and at_full_health
		var bought: bool = bool(item.get("bought", false))
		button.text = "SOLD" if bought else "BUY"
		button.disabled = bought or sold_out or nothing_to_heal


## The player is the only source of truth for whether a heal would do anything.
## Healing at full health would burn scrap for nothing, so the row is refused
## rather than silently wasted.
func _player_at_full_health() -> bool:
	for node in get_tree().get_nodes_in_group(&"player"):
		if node is Player:
			return (node as Player).health >= (node as Player).max_health - 0.01
	return true


func _buy(index: int) -> void:
	if index < 0 or index >= _items.size():
		return
	var item: Dictionary = _items[index]
	if not GameState.spend_coins(int(item["cost"])):
		Sfx.play("dry_fire", -6.0)
		return
	match item["key"]:
		"filament":
			GameState.add_filament(20)
		"health":
			for node in get_tree().get_nodes_in_group(&"player"):
				if node is Player:
					(node as Player).heal(999.0)
			GameState.register_heal()
		"part":
			GameState.unlock_part(item["part"])
	Sfx.play("purchase", -3.0)
	purchased.emit(String(item["label"]))
	# Filament and blueprints are one per visit, so they retire as SOLD. The heal
	# does not: it comes back at its new, higher price (or disabled at full HP).
	item["bought"] = item["key"] != "health"
	_refresh()


func close_shop() -> void:
	visible = false
	if GameState.mouse_capture:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	closed.emit()
