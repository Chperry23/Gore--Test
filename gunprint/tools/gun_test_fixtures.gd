extends RefCounted
## Shared builds for the editor capture and its headless gates. Keeping one
## fixture means the screenshot and the check cannot drift into different guns.


static func catalog() -> Array[PartDef]:
	var out: Array[PartDef] = []
	var dir := DirAccess.open("res://data/parts")
	if dir == null:
		return out
	var names := dir.get_files()
	names.sort()
	for name in names:
		if not name.ends_with(".tres"):
			continue
		var part := load("res://data/parts/" + name) as PartDef
		if part != null:
			out.append(part)
	return out


static func starter_9mm() -> BuildDef:
	var build := BuildDef.new()
	build.id = &"preset_starter"
	build.display_name = "Starter 9mm"
	build.grid_width = 14
	build.grid_height = 6
	build.add(&"receiver_basic", Vector2i(0, 2), false, &"pla_basic")
	build.add(&"fire_control_auto", Vector2i(0, 1), false, &"pla_basic")
	build.add(&"feed_9mm_mag", Vector2i(1, 0), false, &"pc_hightemp")
	build.add(&"barrel_9mm_short", Vector2i(3, 2), false, &"pc_hightemp")
	return build


## The starter frame with a handguard and a real iron-sight pair on the top rail.
## Used by the anatomy probe so the sights are measured on an assembled gun.
static func irons_9mm() -> BuildDef:
	var build := BuildDef.new()
	build.id = &"build_irons_9mm"
	build.display_name = "9mm Irons"
	build.grid_width = 14
	build.grid_height = 6
	build.add(&"receiver_basic", Vector2i(0, 2), false, &"pla_basic")
	build.add(&"fire_control_auto", Vector2i(0, 1), false, &"pla_basic")
	build.add(&"feed_9mm_mag", Vector2i(1, 0), false, &"pc_hightemp")
	build.add(&"barrel_9mm_short", Vector2i(3, 2), false, &"pc_hightemp")
	build.add(&"handguard_long", Vector2i(3, 3), false, &"pla_basic")
	build.add(&"sight_rear", Vector2i(1, 4), false, &"pc_hightemp")
	build.add(&"sight_front", Vector2i(4, 4), false, &"pc_hightemp")
	return build


static func stocked_12ga() -> BuildDef:
	var build := BuildDef.new()
	build.display_name = "12ga Breacher"
	build.add(&"stock_brace", Vector2i(1, 2), true, &"pla_basic")
	build.add(&"receiver_basic", Vector2i(3, 2), true, &"pla_basic")
	build.add(&"fire_control_auto", Vector2i(3, 1), true, &"pla_basic")
	build.add(&"feed_12ga", Vector2i(6, 1), true, &"pc_hightemp")
	build.add(&"barrel_12ga", Vector2i(6, 2), true, &"pc_hightemp")
	build.add(&"muzzle_comp", Vector2i(9, 2), true, &"pc_hightemp")
	return build


## A stock, feed and barrel placed on the receiver's top row, the way the bench screenshots
## showed it: its cell shares the receiver's top edge, so the stock's centre is
## half a cell above the receiver's stock line. The assembler's vertical seat
## must pull it down onto the line instead of leaving it high.
static func stocked_12ga_top() -> BuildDef:
	var build := BuildDef.new()
	build.display_name = "12ga Top Stock"
	build.add(&"stock_brace", Vector2i(1, 3), true, &"pla_basic")
	build.add(&"receiver_basic", Vector2i(3, 2), true, &"pla_basic")
	build.add(&"fire_control_auto", Vector2i(3, 1), true, &"pla_basic")
	build.add(&"feed_12ga", Vector2i(6, 2), true, &"pc_hightemp")
	build.add(&"barrel_12ga", Vector2i(6, 3), true, &"pc_hightemp")
	build.add(&"muzzle_comp", Vector2i(9, 3), true, &"pc_hightemp")
	return build


## The collapsible buffer stock, placed on the top row like the brace above.
static func stocked_12ga_buffer() -> BuildDef:
	var build := BuildDef.new()
	build.display_name = "12ga Buffer Stock"
	build.add(&"stock_buffer", Vector2i(1, 3), true, &"pla_basic")
	build.add(&"receiver_basic", Vector2i(3, 2), true, &"pla_basic")
	build.add(&"fire_control_auto", Vector2i(3, 1), true, &"pla_basic")
	build.add(&"feed_12ga", Vector2i(6, 2), true, &"pc_hightemp")
	build.add(&"barrel_12ga", Vector2i(6, 3), true, &"pc_hightemp")
	build.add(&"muzzle_comp", Vector2i(9, 3), true, &"pc_hightemp")
	return build


static func long_20x8() -> BuildDef:
	var build := BuildDef.new()
	build.display_name = "Starter 9mm + handguard"
	build.grid_width = 20
	build.grid_height = 8
	build.add(&"receiver_basic", Vector2i(0, 2), false, &"pla_basic")
	build.add(&"fire_control_auto", Vector2i(0, 1), false, &"pla_basic")
	build.add(&"feed_9mm_mag", Vector2i(1, 0), false, &"pc_hightemp")
	build.add(&"barrel_9mm_short", Vector2i(3, 2), false, &"pc_hightemp")
	build.add(&"handguard_long", Vector2i(3, 3), false, &"pla_basic")
	return build


## Large-frame rifle: heavy receiver, 20-unit magazine, 5.56 barrel, short
## handguard and a foregrip. Used by the anatomy and bench probes.
static func rifle_556() -> BuildDef:
	var build := BuildDef.new()
	build.display_name = "5.56 Rifle"
	build.grid_width = 20
	build.grid_height = 8
	build.add(&"stock_rifle", Vector2i(0, 3), false, &"pla_basic")
	build.add(&"receiver_large", Vector2i(3, 3), false, &"pla_basic")
	build.add(&"fire_control_auto", Vector2i(3, 2), false, &"pla_basic")
	build.add(&"feed_rifle", Vector2i(4, 1), false, &"pc_hightemp")
	build.add(&"barrel_rifle", Vector2i(7, 3), false, &"pc_hightemp")
	build.add(&"handguard_short", Vector2i(7, 4), false, &"pla_basic")
	build.add(&"grip_rifle", Vector2i(8, 2), false, &"pla_basic")
	return build


## The siege receiver and the long .308 barrel: the largest legal frame.
static func sniper_308() -> BuildDef:
	var build := BuildDef.new()
	build.display_name = "Siege .308"
	build.grid_width = 24
	build.grid_height = 8
	build.add(&"stock_rifle", Vector2i(0, 4), false, &"pla_basic")
	build.add(&"receiver_xlarge", Vector2i(3, 3), false, &"pla_basic")
	build.add(&"fire_control_auto", Vector2i(3, 2), false, &"pla_basic")
	build.add(&"feed_rifle_short", Vector2i(5, 1), false, &"pc_hightemp")
	build.add(&"barrel_rifle_heavy", Vector2i(9, 4), false, &"pc_hightemp")
	build.add(&"handguard_short", Vector2i(9, 5), false, &"pla_basic")
	build.add(&"grip_angled", Vector2i(10, 3), false, &"pla_basic")
	return build


## A compact double-action revolver: no fire-control group, a 2x1 cylinder.
static func revolver_9mm() -> BuildDef:
	var build := BuildDef.new()
	build.display_name = "9mm Revolver"
	build.add(&"receiver_compact", Vector2i(0, 2), false, &"pla_basic")
	build.add(&"feed_revolver", Vector2i(0, 1), false, &"pc_hightemp")
	build.add(&"barrel_9mm_short", Vector2i(2, 2), false, &"pc_hightemp")
	return build


## Ballistic pistol plus an RPG tube seated under its barrel.
static func rpg_launcher() -> BuildDef:
	var build := BuildDef.new()
	build.display_name = "9mm + RPG"
	build.grid_width = 16
	build.grid_height = 8
	build.add(&"receiver_basic", Vector2i(0, 3), false, &"pla_basic")
	build.add(&"fire_control_auto", Vector2i(0, 2), false, &"pla_basic")
	build.add(&"feed_9mm_mag", Vector2i(1, 1), false, &"pc_hightemp")
	build.add(&"barrel_9mm_short", Vector2i(3, 3), false, &"pc_hightemp")
	build.add(&"barrel_rpg", Vector2i(3, 2), false, &"pc_hightemp")
	return build


## Two barrels on one receiver, the smallest legal volley gun.
static func twin_9mm() -> BuildDef:
	var build := BuildDef.new()
	build.display_name = "Twin 9mm"
	build.add(&"receiver_basic", Vector2i(0, 2), false, &"pla_basic")
	build.add(&"fire_control_auto", Vector2i(0, 1), false, &"pla_basic")
	build.add(&"feed_9mm_mag", Vector2i(1, 0), false, &"pc_hightemp")
	build.add(&"barrel_9mm_short", Vector2i(3, 2), false, &"pc_hightemp")
	build.add(&"barrel_9mm_short", Vector2i(3, 3), false, &"pc_hightemp")
	return build


## Pistol frame with the 24-round drum. The bench stage shows this one from
## four angles so the drum is judged in the display, not only side-on.
static func drum_9mm() -> BuildDef:
	var build := BuildDef.new()
	build.display_name = "9mm Drum"
	build.grid_width = 16
	build.add(&"receiver_compact", Vector2i(1, 2), false, &"pla_basic")
	build.add(&"fire_control_auto", Vector2i(1, 1), false, &"pla_basic")
	build.add(&"feed_9mm_drum", Vector2i(2, 0), false, &"pc_hightemp")
	build.add(&"barrel_9mm_short", Vector2i(3, 2), false, &"pc_hightemp")
	build.add(&"optic_ring", Vector2i(1, 4), false, &"pc_hightemp")
	return build
