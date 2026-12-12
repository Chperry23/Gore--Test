@tool
class_name PartDef
extends Resource
## One printable gun part.
##
## Design rule for the whole project: every number a designer tunes lives on a
## .tres of this type. Adding a part is adding a resource file, never editing
## game code. See docs/02-weapon-part-spec.md for the grid and face rules.

enum PartClass {
	RECEIVER,
	HANDGUARD,
	BARREL,
	FIRE_CONTROL,
	ACTION,
	FEED,
	MUZZLE,
	STOCK,
	GRIP,
	OPTIC,
	## Underbarrel lamp. Illumination only; no stealth/awareness system yet.
	LIGHT,
}

## Edge bits used by [member connect_faces].
const UP := 1
const RIGHT := 2
const DOWN := 4
const LEFT := 8
const ALL_FACES := 15

@export var id: StringName = &""
@export var display_name: String = ""
## Short label drawn inside a placed part on the print bed. Empty falls back to
## the display name.
@export var cell_label: String = ""
@export var part_class: PartClass = PartClass.RECEIVER
@export_multiline var description: String = ""

@export_group("Grid")
## Footprint in 5 cm cells. The receiver anchors the build; everything else
## must physically touch it, directly or through another part.
@export var footprint: Vector2i = Vector2i.ONE
## Which of this part's own edges may bond. A bond needs both touching faces
## to be enabled, except that a MUZZLE part bonds to a BARREL's front edge
## without the barrel enabling that face (see [BuildValidator]).
@export_flags("Up:1", "Right:2", "Down:4", "Left:8") var connect_faces: int = ALL_FACES
## Largest legal footprint, in cells. Small parts stay at the original 6-cell
## limit; receiver tiers raise it instead of the limit being global.
@export var max_cells := 6

@export_group("Stats")
## Display/loot tag. Compatibility is decided by [member ammo_family], so a
## 9mm drum can chamber a .45 or 10mm pistol round.
@export var caliber: StringName = &""
## Explicit ammo family. Empty infers one from [member caliber]. Barrels that
## fire together must share a family; the launcher is exempt.
@export var ammo_family: StringName = &""
## Units the barrel spends per trigger pull (volley), and the units a magazine
## holds. A shotgun barrel costs 3; a pistol barrel costs 1.
@export var ammo_cost := 1
## A launcher barrel fires from alt-fire as a separate grenade, not as part of
## the ballistic volley.
@export var launcher := false
## Flat modifiers keyed by stat name. Valid keys are listed in
## docs/02-weapon-part-spec.md ("stat vocabulary").
@export var stat_mods: Dictionary = {}
@export_group("Build rules")
## C-05: most parts can be mirrored across the bed centreline. Asymmetric
## exceptions (angled grips, offset optics, the single receiver/barrel) opt out
## in their .tres file.
@export var mirrorable := true
## C-03: a handguard widens the print bed when mounted. Zero means no change.
@export var grid_extension: Vector2i = Vector2i.ZERO
## An internal part lives **inside** the receiver instead of beside it: the bolt
## carrier group shares the receiver's own cells. Internal parts skip the bond
## flood fill (the receiver already hosts them) and never claim cells, so the
## receiver stays one part. See [BuildValidator].
@export var internal := false

@export_group("Mounts")
## Explicit sockets. Empty means the assembler derives class-default sockets
## from the authored visual (barrel collar, rail, magwell lip, and so on).
@export var mounts: Array[MountDef] = []

@export_group("Ballistics")
## J-09: damage is full until falloff_start_m, then falls linearly to the
## multiplier at falloff_end_m. Barrels own the curve, so long barrels trade
## close-range punch for reach.
@export var falloff_start_m: float = 0.0
@export var falloff_end_m: float = 0.0
@export_range(0.05, 1.0, 0.01) var falloff_min: float = 1.0
## J-13: flat armour is subtracted after penetration. Barrels carry the stat.
@export var penetration: float = 0.0
## J-11: a hit can set a burn and/or stagger package on the target.
@export var burn_dps: float = 0.0
@export var burn_seconds: float = 0.0
@export var stagger_force: float = 0.0

@export var mass_kg: float = 0.0

@export_group("Presentation")
@export var poly_budget: int = 400
## Optional authored part visual. The wrapper root lives at the footprint centre
## in canonical part space (+X forward, +Y up, +Z right, metres). The assembler
## centres and fits its mesh inside the footprint and 5 cm print depth. A part
## without a scene falls back to a class-coloured blockout.
@export var visual_scene: PackedScene
## Keep the wrapper's authored proportions instead of stretching each axis until
## it fills the cell. Switch it on for any part whose silhouette must survive the
## fit - a round drum that must stay round, a brake that must not widen, sights,
## scopes, grips, lights. Leave it off for parts that must meet a neighbour at a
## cell face (receiver, barrel, handguard, fire control): per-axis fitting is
## what makes those faces touch, and a uniform fit would leave a seam instead.
@export var uniform_fit := false
## Leave the wrapper at its authored size and only centre it in the footprint.
## Structural parts are modelled to their real dimensions inside the cells, so
## scaling them at all is what used to make a 19 mm barrel fill a 5 cm cell.
@export var authored_fit := false
## Metres of authored overhang the validator allows. Down: a handguard wraps the
## barrel row beneath it and an optic's mount reaches down to the rail. Back: a
## stock's receiver extension and buttpad. Zero for parts that stay in their
## cells.
@export var overhang_down_m := 0.0
## Upward allowance for an under-barrel package that seats into the host cell.
@export var overhang_up_m := 0.0
@export var overhang_back_m := 0.0
## Forward overhang: a stock's mount spigot reaches into the receiver it bolts to.
@export var overhang_forward_m := 0.0
## Post-fit multiplier for the wrapper mesh. One is the calibrated silhouette;
## use small values to clear a neighbouring part without changing the footprint.
@export var visual_scale: Vector3 = Vector3.ONE
## Post-fit nudge in metres, applied in canonical part space after centring.
@export var visual_offset: Vector3 = Vector3.ZERO
## How deep the wrapper may be, in metres. The grid has no depth axis, so this
## is the only way a suppressor, optic or lamp reads round instead of as a 5 cm
## slab. The default is the print bed's depth; accessories raise it.
@export_range(0.03, 0.09, 0.001) var visual_depth_m: float = 0.05
## Optional material for an imported wrapper's meshes (the child named
## "Model"). Pack imports ship one flat grey surface; this puts them on the
## shared gun palette so they read as the same weapon family.
@export var visual_material: Material
## A suppressor removes the muzzle flash and drops the shot cue. It is not a
## damage buff; see game/player/weapon.gd.
@export var suppressed := false
## True for optics that magnify. A build may carry two sighting parts (front and
## rear irons) but only one magnified optic; see BuildValidator.
@export var magnified := false

## Cells the part eats on the print bed and on the gun.
func cell_area() -> int:
	return maxi(1, footprint.x) * maxi(1, footprint.y)

func bonds_on(face: int) -> bool:
	return (connect_faces & face) != 0

## The ammo family this part belongs to. An explicit value wins; otherwise the
## caliber decides (9mm/.45/10mm are one pistol family). Parts that do not
## fire or feed report an empty family.
func family() -> StringName:
	if ammo_family != &"":
		return AmmoDef.family_of(ammo_family)
	return AmmoDef.family_from_caliber(caliber)


func shot_label() -> String:
	return cell_label if not cell_label.strip_edges().is_empty() else display_name


## The socket with [param socket_id], or null.
func mount(socket_id: StringName) -> MountDef:
	for entry in mounts:
		if entry != null and entry.id == socket_id:
			return entry
	return null

func stat(name: String) -> float:
	return float(stat_mods.get(name, 0.0))

## Returns an empty array when the resource is usable.
func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if id == &"":
		errors.append("id is empty")
	if display_name.strip_edges().is_empty():
		errors.append("display_name is empty")
	if footprint.x < 1 or footprint.y < 1:
		errors.append("footprint must be at least 1x1, got %s" % str(footprint))
	if max_cells < 1:
		errors.append("max_cells must be positive")
	if cell_area() > max_cells:
		errors.append("footprint %s exceeds the %d-cell limit" % [str(footprint), max_cells])
	if ammo_cost < 1:
		errors.append("ammo_cost must be at least 1")
	if poly_budget <= 0:
		errors.append("poly_budget must be positive")
	for key in stat_mods.keys():
		if typeof(key) != TYPE_STRING and typeof(key) != TYPE_STRING_NAME:
			errors.append("stat key %s is not a string" % str(key))
		elif typeof(stat_mods[key]) != TYPE_FLOAT and typeof(stat_mods[key]) != TYPE_INT:
			errors.append("stat %s must be a number" % str(key))
	if part_class == PartClass.BARREL and caliber == &"":
		errors.append("barrel has no caliber")
	if not ammo_family.is_empty() and AmmoDef.FAMILY_NAMES.values().has(ammo_family) == false:
		errors.append("ammo_family '%s' is not a known family" % ammo_family)
	for entry in mounts:
		if entry == null:
			errors.append("mounts contains a null entry")
		elif entry.id == &"":
			errors.append("a mount has no id")
		elif entry.normal.length_squared() < 0.5:
			errors.append("mount '%s' has no normal" % entry.id)
	if grid_extension.x < 0 or grid_extension.y < 0:
		errors.append("grid_extension cannot be negative")
	if grid_extension.x > 0 and (grid_extension.x < footprint.x or grid_extension.x > 24):
		errors.append("grid_extension width out of range")
	if grid_extension.y > 0 and (grid_extension.y < footprint.y or grid_extension.y > 12):
		errors.append("grid_extension height out of range")
	if falloff_start_m < 0.0 or falloff_end_m < 0.0:
		errors.append("falloff distances cannot be negative")
	if falloff_end_m > 0.0 and falloff_end_m <= falloff_start_m:
		errors.append("falloff_end_m must be greater than falloff_start_m")
	if falloff_min < 0.0 or falloff_min > 1.0:
		errors.append("falloff_min must be 0..1")
	if penetration < 0.0:
		errors.append("penetration cannot be negative")
	if burn_dps < 0.0 or burn_seconds < 0.0:
		errors.append("burn values cannot be negative")
	if burn_dps > 0.0 and burn_seconds <= 0.0:
		errors.append("burn_dps needs burn_seconds")
	if stagger_force < 0.0:
		errors.append("stagger_force cannot be negative")
	if visual_depth_m < 0.03 or visual_depth_m > 0.09:
		errors.append("visual_depth_m must be 0.03..0.09 m, got %.3f" % visual_depth_m)
	return errors
