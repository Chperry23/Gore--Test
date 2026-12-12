@tool
class_name AmmoDef
extends Resource
## One loadable ammunition type.
##
## Ammo is deliberately grouped into families, not calibers: a 9mm drum can be
## loaded with any pistol-family round. `caliber` on a barrel stays the display
## and loot tag; this resource is what the weapon actually chambers.

enum Family {
	PISTOL,
	SHOTGUN,
	RIFLE,
	GRENADE,
}

const FAMILY_NAMES := {
	Family.PISTOL: &"pistol",
	Family.SHOTGUN: &"shotgun",
	Family.RIFLE: &"rifle",
	Family.GRENADE: &"grenade",
}

@export var id: StringName = &""
@export var display_name: String = ""
@export var family: Family = Family.PISTOL
@export_multiline var description: String = ""
## Units carried when a run starts. A 12ga barrel spends 3 per volley, so a
## shotgun pool is counted in the same units the magazine holds.
@export var starting_units := 90
@export var max_units := 400
@export_group("Shot")
## Multipliers applied to the build's resolved statistics when this round is
## chambered. 1.0 is the reference round.
@export_range(0.5, 2.0, 0.01) var damage_mult := 1.0
@export_range(0.5, 2.0, 0.01) var velocity_mult := 1.0
@export_range(0.25, 2.0, 0.01) var recoil_mult := 1.0
@export_range(-0.5, 0.5, 0.01) var spread_add := 0.0
@export var penetration_add := 0.0
@export var pellets_add := 0


func family_name() -> StringName:
	return FAMILY_NAMES.get(family, &"pistol")


static func family_of(value: StringName) -> StringName:
	if FAMILY_NAMES.values().has(value):
		return value
	return &"pistol"


static func family_from_caliber(caliber: StringName) -> StringName:
	match String(caliber).to_lower():
		"9mm", ".45", "10mm", ".45acp", "9x19":
			return &"pistol"
		"12ga", "10ga", "20ga":
			return &"shotgun"
		"5.56", "5.56x45", ".223", ".308", "7.62", "7.62x51":
			return &"rifle"
		"grenade", "rocket", "40mm":
			return &"grenade"
	return &"pistol"


func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if id == &"":
		errors.append("id is empty")
	if display_name.strip_edges().is_empty():
		errors.append("display_name is empty")
	if starting_units < 0:
		errors.append("starting_units cannot be negative")
	if max_units < starting_units:
		errors.append("max_units must be at least starting_units")
	if damage_mult <= 0.0 or velocity_mult <= 0.0:
		errors.append("damage and velocity multipliers must be positive")
	return errors
