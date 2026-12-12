class_name RunTuning
extends Resource
## Run shape and starting economy. Authored as a resource so a designer can
## change run length or the opening scavenge without touching GameState.

@export_group("Run shape")
@export_range(1, 20) var floors_per_run := 6
@export_range(1, 10) var floors_per_zone := 2
@export_group("Starting economy")
@export var start_filament := 14
@export var start_coins := 0

@export_group("Peddler")
## D-12 follow-up: a full heal is not a flat price. Each purchase in a run costs
## more than the last, so topping up is a decision instead of a formality.
## price(n) = round(heal_base_price * pow(heal_price_growth, n))
@export var heal_base_price := 12
@export_range(1.0, 3.0, 0.05) var heal_price_growth := 1.65


## What the n-th full heal of a run costs, counting from zero purchases.
func heal_price(heals_bought: int) -> int:
	var step := maxi(0, heals_bought)
	return maxi(1, roundi(float(heal_base_price) * pow(heal_price_growth, float(step))))


func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if floors_per_run <= 0:
		errors.append("floors_per_run must be positive")
	if floors_per_zone <= 0:
		errors.append("floors_per_zone must be positive")
	if floors_per_run % floors_per_zone != 0:
		errors.append("floors_per_run must divide evenly into floors_per_zone")
	if start_filament < 0 or start_coins < 0:
		errors.append("starting economy cannot be negative")
	if heal_base_price <= 0:
		errors.append("heal_base_price must be positive")
	if heal_price_growth < 1.0:
		errors.append("heal_price_growth below 1.0 would make healing cheaper each time")
	return errors
