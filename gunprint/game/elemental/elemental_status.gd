class_name ElementalStatus
extends Node
## Elemental effects on the player: burn and poison tick, chill slows, shock
## jolts. One node under the player holds every active effect.

var _effects := {} # id -> {def, time, acc}
var _player: Node3D
var _base_speed := -1.0
var _last_notice := {}


static func apply(player: Node, def: ElementDef) -> void:
	if player == null or not is_instance_valid(player) or def == null or def.on_hit == "none":
		return
	var status := player.get_node_or_null("ElementalStatus") as ElementalStatus
	if status == null:
		status = ElementalStatus.new()
		status.name = "ElementalStatus"
		player.add_child(status)
		status._player = player as Node3D
	status._add(def)


static func active_on(player: Node) -> Array:
	var status := player.get_node_or_null("ElementalStatus") as ElementalStatus if player != null else null
	return status._effects.keys() if status != null else []


func _add(def: ElementDef) -> void:
	var key := def.on_hit
	var e: Dictionary = _effects.get(key, {"def": def, "time": 0.0, "acc": 0.0})
	e["def"] = def
	e["time"] = maxf(float(e["time"]), def.on_hit_seconds)
	_effects[key] = e
	if key == "shock":
		_player.call("take_damage", def.on_hit_strength, _player.global_position, Vector3.ZERO)
		if "_shake" in _player:
			_player.set("_shake", maxf(float(_player.get("_shake")), 0.6))
	if key == "chill" and "move_speed" in _player:
		if _base_speed < 0.0:
			_base_speed = float(_player.get("move_speed"))
		_player.set("move_speed", _base_speed * (1.0 - def.on_hit_strength))
	var now := Time.get_ticks_msec()
	if now - int(_last_notice.get(key, -99999)) > 4000:
		_last_notice[key] = now
		var words := {"burn": "Burning!", "chill": "Chilled — slowed", "shock": "Shocked!", "poison": "Poisoned!"}
		_player.emit_signal("notice", words.get(key, key))


func _process(delta: float) -> void:
	if _player == null or not is_instance_valid(_player) or bool(_player.get("dead")):
		return
	for key in _effects.keys():
		var e: Dictionary = _effects[key]
		e["time"] = float(e["time"]) - delta
		var def: ElementDef = e["def"]
		if key == "burn" or key == "poison":
			e["acc"] = float(e["acc"]) + delta
			if float(e["acc"]) >= 0.5:
				e["acc"] = float(e["acc"]) - 0.5
				_player.call("take_damage", def.on_hit_strength * 0.5, _player.global_position, Vector3.ZERO)
		if float(e["time"]) <= 0.0:
			_effects.erase(key)
			if key == "chill" and _base_speed > 0.0:
				_player.set("move_speed", _base_speed)
				_base_speed = -1.0
