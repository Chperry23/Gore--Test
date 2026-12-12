@tool
class_name FilamentDef
extends Resource
## A printable material.
##
## Filaments are trade-offs, not a ladder: every axis is 0..1 and no filament is
## best at all three. This is the main lever that makes a printed gun feel like
## the player's own, so it is worth keeping small and hand-tuned.

enum Axis { STRENGTH, HEAT, FLEX }

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""

@export_group("Trade-offs")
## Damps damage falloff and keeps the receiver from cracking.
@export_range(0.0, 1.0, 0.01) var strength: float = 0.5
## How much rate of fire the part tolerates before it starts to cook.
@export_range(0.0, 1.0, 0.01) var heat: float = 0.5
## Absorbs recoil, costs accuracy.
@export_range(0.0, 1.0, 0.01) var flex: float = 0.5

@export_group("Printing")
@export var cost_per_cell: int = 2
@export var print_seconds_per_cell: float = 1.5
@export_range(0.0, 0.5, 0.001) var failure_chance: float = 0.0
@export_range(0, 3) var tier: int = 0

@export_group("Presentation")
@export var tint: Color = Color.WHITE

func axis(a: Axis) -> float:
	match a:
		Axis.STRENGTH:
			return strength
		Axis.HEAT:
			return heat
		_:
			return flex

func print_cost(cells: int) -> int:
	return maxi(0, cells) * cost_per_cell

func print_seconds(cells: int) -> float:
	return float(maxi(0, cells)) * print_seconds_per_cell

func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if id == &"":
		errors.append("id is empty")
	if display_name.strip_edges().is_empty():
		errors.append("display_name is empty")
	if cost_per_cell < 0:
		errors.append("cost_per_cell must not be negative")
	if print_seconds_per_cell < 0.0:
		errors.append("print_seconds_per_cell must not be negative")
	return errors
