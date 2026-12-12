@tool
class_name AscensionTuning
extends Resource
## E-15: every won run unlocks the next modifier. Modifiers are cumulative, while
## the HUD/end card names the newest one so the player can see what changed.

@export var modifiers: Array[Dictionary] = []
## After the authored tiers, every extra win still raises the stakes instead of
## silently clamping. These are resource-backed so the ladder stays editable.
@export var overflow_health_mult := 1.08
@export var overflow_damage_mult := 1.05


func modifier_for_level(level: int) -> Dictionary:
	if modifiers.is_empty() or level <= 0:
		return {}
	if level <= modifiers.size():
		return modifiers[clampi(level - 1, 0, modifiers.size() - 1)]
	return {
		"id": "endless",
		"name": "ENDLESS",
		"description": "Each extra win adds %d%% enemy health and %d%% damage." % [
			roundi((overflow_health_mult - 1.0) * 100.0),
			roundi((overflow_damage_mult - 1.0) * 100.0),
		],
	}


func health_multiplier(level: int) -> float:
	var result := 1.0
	for i in mini(maxi(level, 0), modifiers.size()):
		result *= float(modifiers[i].get("enemy_health_mult", 1.0))
	result *= pow(overflow_health_mult, maxi(0, level - modifiers.size()))
	return result


func damage_multiplier(level: int) -> float:
	var result := 1.0
	for i in mini(maxi(level, 0), modifiers.size()):
		result *= float(modifiers[i].get("enemy_damage_mult", 1.0))
	result *= pow(overflow_damage_mult, maxi(0, level - modifiers.size()))
	return result


func describe(level: int) -> String:
	var entry := modifier_for_level(level)
	if entry.is_empty():
		return ""
	return "%s — %s" % [String(entry.get("name", "ASCENSION")), String(entry.get("description", ""))]


func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if modifiers.is_empty():
		errors.append("ascension needs at least one modifier")
	var seen := {}
	for i in modifiers.size():
		var entry = modifiers[i]
		if typeof(entry) != TYPE_DICTIONARY:
			errors.append("modifier %d is not a dictionary" % i)
			continue
		var id := String(entry.get("id", ""))
		if id.is_empty():
			errors.append("modifier %d has no id" % i)
		elif seen.has(id):
			errors.append("duplicate ascension id %s" % id)
		seen[id] = true
		if String(entry.get("name", "")).strip_edges().is_empty():
			errors.append("modifier %s has no name" % id)
		for key in ["enemy_health_mult", "enemy_damage_mult"]:
			if not entry.has(key) or typeof(entry[key]) != TYPE_FLOAT and typeof(entry[key]) != TYPE_INT:
				errors.append("modifier %s missing numeric %s" % [id, key])
			elif float(entry[key]) < 1.0 or float(entry[key]) > 3.0:
				errors.append("modifier %s %s outside 1..3" % [id, key])
	for key in ["overflow_health_mult", "overflow_damage_mult"]:
		if float(get(key)) < 1.0 or float(get(key)) > 2.0:
			errors.append("%s outside 1..2" % key)
	return errors
