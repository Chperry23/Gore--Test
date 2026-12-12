class_name BuildValidator
extends RefCounted
## Stateless rules for legal gun builds.
##
## Kept out of the workbench so the same rules run in the editor, in the game
## and in headless CI. All functions are static: there is nothing to own.

static func catalog_map(catalog: Array[PartDef]) -> Dictionary:
	var map := {}
	for part in catalog:
		if part != null and part.id != &"":
			map[part.id] = part
	return map

static func validate(build: BuildDef, catalog: Array[PartDef]) -> PackedStringArray:
	var errors := PackedStringArray()
	if build == null:
		errors.append("no build assigned")
		return errors
	var map := catalog_map(catalog)
	if map.is_empty():
		errors.append("catalog is empty")
		return errors
	if build.placements.is_empty():
		errors.append("build has no parts")
		return errors

	var width: int = build.grid_width
	var height: int = build.grid_height
	var occupied := {}
	var parts: Array[PartDef] = []
	var cells: Array[Vector2i] = []
	var internal_parts := {}
	# Internal parts are hosted by the receiver, so its rect has to be known
	# before any placement is checked.
	var receiver_rects: Array[Rect2i] = []
	for i in build.placements.size():
		var host: PartDef = map.get(build.part_id_at(i), null)
		if host != null and host.part_class == PartDef.PartClass.RECEIVER:
			receiver_rects.append(Rect2i(build.cell_at(i), host.footprint))

	for i in build.placements.size():
		var entry: Dictionary = build.placements[i]
		var pid: StringName = entry.get("part", &"")
		var cell: Vector2i = entry.get("cell", Vector2i.ZERO)
		cells.append(cell)
		if not map.has(pid):
			errors.append("placement %d: unknown part id '%s'" % [i, pid])
			parts.append(null)
			continue
		var part: PartDef = map[pid]
		parts.append(part)
		if bool(entry.get("mirrored", false)) and not part.mirrorable:
			errors.append("placement %d (%s) is not mirrorable \u2014 leave it on its authored mount side" % [i, pid])
		if cell.x < 0 or cell.y < 0:
			errors.append("placement %d (%s): negative cell %s" % [i, pid, str(cell)])
		if cell.x + part.footprint.x > width or cell.y + part.footprint.y > height:
			errors.append("placement %d (%s): footprint %s at %s leaves the %dx%d grid" % [
				i, pid, str(part.footprint), str(cell), width, height])
		if part.internal:
			# The bolt carrier group sits in the upper receiver: it shares the
			# receiver's cells instead of standing beside it, so it is contained
			# rather than adjacent. It owns no cells of its own.
			var rect := Rect2i(cell, part.footprint)
			var hosted := false
			for host_rect in receiver_rects:
				if host_rect.encloses(rect):
					hosted = true
					break
			if not hosted:
				errors.append("placement %d (%s): an internal part fits inside the receiver" % [i, pid])
			internal_parts[i] = true
		else:
			for dx in part.footprint.x:
				for dy in part.footprint.y:
					var c := cell + Vector2i(dx, dy)
					if occupied.has(c):
						errors.append("placement %d (%s) overlaps placement %d at %s" % [
							i, pid, occupied[c], str(c)])
					else:
						occupied[c] = i

	var receiver_index := -1
	var receivers := 0
	var barrels := 0
	var launchers := 0
	for i in parts.size():
		var part := parts[i]
		if part == null:
			continue
		if part.part_class == PartDef.PartClass.RECEIVER:
			receivers += 1
			if receiver_index < 0:
				receiver_index = i
		elif part.part_class == PartDef.PartClass.BARREL:
			barrels += 1
			if part.launcher:
				launchers += 1
	if receivers == 0:
		errors.append("no receiver: a build needs exactly one core")
	elif receivers > 1:
		errors.append("%d receivers: a build needs exactly one core" % receivers)
	if barrels > 0 and barrels == launchers:
		errors.append("only launcher barrels: add a ballistic barrel or the trigger has nothing to fire")

	# Sighting parts share the top rail: a front and a rear iron is a pair, not a
	# duplicate. Scopes stack badly, so at most one of the two may magnify.
	var optics := 0
	var magnified := 0
	for part in parts:
		if part != null and part.part_class == PartDef.PartClass.OPTIC:
			optics += 1
			if part.magnified:
				magnified += 1
	if optics > 2:
		errors.append("%d optics: mount at most two sighting parts" % optics)
	if magnified > 1:
		errors.append("%d magnified optics: only one scope is allowed" % magnified)

	# A volley fires every ballistic barrel at once, so they must chamber the
	# same family. The launcher is the one exception: it fires grenades from
	# alt-fire and never joins the ballistic volley. Feeds follow the same
	# family, which is what lets a 9mm drum take .45 or 10mm.
	var volley_family := &""
	var volley_barrels := 0
	for part in parts:
		if part != null and part.part_class == PartDef.PartClass.BARREL and not part.launcher:
			volley_barrels += 1
			var family := part.family()
			if volley_family == &"":
				volley_family = family
			elif family != volley_family:
				errors.append("%s barrel uses the %s family: every ballistic barrel in a volley must share one family" % [
					part.id, family])
	if volley_family != &"":
		for i in parts.size():
			var part := parts[i]
			if part == null or part.part_class != PartDef.PartClass.FEED:
				continue
			var family := part.family()
			if family != &"" and family != volley_family:
				errors.append("placement %d (%s): %s feed does not fit the %s volley" % [
					i, part.id, family, volley_family])
	# A launcher barrel is legal only with a grenade feed source (the grenade
	# stack), so it never asks the magazine for ballistic units.

	if receiver_index >= 0:
		var reached := _reachable_from(receiver_index, parts, cells, occupied)
		for i in parts.size():
			if parts[i] != null and not internal_parts.has(i) and not reached.has(i):
				# Adjacency alone is not a bond, so "it is touching" is not an
				# answer: name the side the part has to be mounted on.
				var hint := mount_hint(parts[i])
				if hint.is_empty():
					errors.append("placement %d (%s) is not attached to the receiver" % [
						i, parts[i].id])
				else:
					errors.append("placement %d (%s) is not attached \u2014 place it %s" % [
						i, parts[i].id, hint])
	return errors


## Where a part must sit relative to whatever it joins, read from the faces it
## can bond on: a part whose left edge bonds hangs off the right of its parent.
## Returns "left", "right", "above", "below", "beside" or "" when it cannot
## bond at all.
static func mount_side(part: PartDef) -> String:
	if part == null or part.connect_faces == 0:
		return ""
	if part.connect_faces == PartDef.RIGHT:
		return "left"
	if part.connect_faces == PartDef.LEFT:
		return "right"
	if part.connect_faces == PartDef.UP:
		return "below"
	if part.connect_faces == PartDef.DOWN:
		return "above"
	return "beside"


## The same side as a sentence a player can act on.
static func mount_hint(part: PartDef) -> String:
	var side := mount_side(part)
	if side == "left" or side == "right":
		return "to the %s of the part it joins" % side
	if side == "above" or side == "below" or side == "beside":
		return "%s the part it joins" % side
	return ""

## Placement-index adjacency for the visual mount pass. Uses the exact same
## bond rules as validation, so a socket can never move two parts that the grid
## does not consider attached.
static func bond_graph(build: BuildDef, catalog: Array[PartDef]) -> Array:
	var graph: Array = []
	if build == null:
		return graph
	var map := catalog_map(catalog)
	var parts: Array[PartDef] = []
	var cells: Array[Vector2i] = []
	var occupied := {}
	for i in build.placements.size():
		var part: PartDef = map.get(build.part_id_at(i), null)
		parts.append(part)
		cells.append(build.cell_at(i))
		graph.append([])
		if part == null or part.internal:
			continue
		for dx in part.footprint.x:
			for dy in part.footprint.y:
				occupied[build.cell_at(i) + Vector2i(dx, dy)] = i
	for i in parts.size():
		if parts[i] == null:
			continue
		for j in range(i + 1, parts.size()):
			if parts[j] == null:
				continue
			if _bonded(parts[i], cells[i], parts[j], cells[j], occupied):
				graph[i].append(j)
				graph[j].append(i)
	return graph


static func _reachable_from(start_index: int, parts: Array[PartDef], cells: Array[Vector2i],
		occupied: Dictionary) -> Dictionary:
	var seen := {start_index: true}
	var queue: Array[int] = [start_index]
	while not queue.is_empty():
		var current: int = queue.pop_front()
		for other in parts.size():
			if seen.has(other) or parts[other] == null or parts[current] == null:
				continue
			if _bonded(parts[current], cells[current], parts[other], cells[other], occupied):
				seen[other] = true
				queue.append(other)
	return seen

static func _bonded(a: PartDef, a_cell: Vector2i, b: PartDef, b_cell: Vector2i,
		occupied: Dictionary) -> bool:
	# A shell tube hangs under its barrel, and a second tube section hangs off
	# the first. That seat is one row and one class wide, so it cannot be used
	# to hang a magazine in mid-air.
	if _underbarrel_seat(a, a_cell, b, b_cell) or _underbarrel_seat(b, b_cell, a, a_cell):
		return true
	if _grip_seat(a, a_cell, b, b_cell) or _grip_seat(b, b_cell, a, a_cell):
		return true
	if a_cell.x + a.footprint.x == b_cell.x and _overlaps(a_cell.y, a.footprint.y, b_cell.y, b.footprint.y):
		# A barrel declares only the edge it hangs from, so the bilateral check
		# below can never reach its front. The tip is a muzzle seat instead;
		# nothing else may bolt on there (see _muzzle_seat).
		if _muzzle_seat(a, b):
			return true
		return a.bonds_on(PartDef.RIGHT) and b.bonds_on(PartDef.LEFT)
	if b_cell.x + b.footprint.x == a_cell.x and _overlaps(a_cell.y, a.footprint.y, b_cell.y, b.footprint.y):
		return a.bonds_on(PartDef.LEFT) and b.bonds_on(PartDef.RIGHT)
	if a_cell.y + a.footprint.y == b_cell.y and _overlaps(a_cell.x, a.footprint.x, b_cell.x, b.footprint.x):
		return a.bonds_on(PartDef.UP) and b.bonds_on(PartDef.DOWN)
	if b_cell.y + b.footprint.y == a_cell.y and _overlaps(a_cell.x, a.footprint.x, b_cell.x, b.footprint.x):
		return a.bonds_on(PartDef.DOWN) and b.bonds_on(PartDef.UP)
	# The handguard's underside rail, one row further down than a plain bond.
	if _handguard_seat(a, a_cell, b, b_cell, occupied) \
			or _handguard_seat(b, b_cell, a, a_cell, occupied):
		return true
	return false


## A MUZZLE device screws onto the front edge of a BARREL. This is the one
## deliberate exception to "both touching faces must be enabled": a barrel
## lists only its rear mount, leaving its front with no face bit to enable.
## The seat still requires the muzzle's own LEFT edge and horizontal adjacency,
## and it refuses every other class, so a handguard cannot hang off the barrel's
## front. Barrel directionality is unchanged: a barrel still mounts only by its
## rear LEFT face, which is what keeps it from pointing backwards.
static func _muzzle_seat(host: PartDef, device: PartDef) -> bool:
	return host.part_class == PartDef.PartClass.BARREL \
		and device.part_class == PartDef.PartClass.MUZZLE \
		and device.bonds_on(PartDef.LEFT)


## A FEED bolted to the underside of a BARREL (or to another FEED tube) is a
## shell tube, not a floating magazine. It must sit exactly one row below the
## host and declare its own UP face; the barrel does not need to enable DOWN,
## because its underside is the one surface it always exposes.
static func _underbarrel_seat(host: PartDef, host_cell: Vector2i,
		accessory: PartDef, accessory_cell: Vector2i) -> bool:
	if host.part_class != PartDef.PartClass.BARREL \
			and host.part_class != PartDef.PartClass.FEED:
		return false
	# Shell tubes and drum feed towers hang under a barrel; an RPG tube is the
	# same kind of underside package, one row and one class wide. A ballistic
	# barrel is not allowed here: a second barrel still has to reach the
	# receiver through the normal side bond so two bores cannot stack.
	var tube := accessory.part_class == PartDef.PartClass.FEED \
		or (accessory.part_class == PartDef.PartClass.BARREL and accessory.launcher)
	if not tube:
		return false
	if not accessory.bonds_on(PartDef.UP):
		return false
	if accessory_cell.y + accessory.footprint.y != host_cell.y:
		return false
	return _overlaps(accessory_cell.x, accessory.footprint.x,
		host_cell.x, host.footprint.x)


## A GRIP or LIGHT can hang directly under a BARREL. This is the same one-row
## seat as a shell tube, but for a hand stop; the barrel already exposes its
## underside, so it does not need to enable DOWN. It keeps the grip on the bore
## it actually touches instead of snapping 50 mm up to a handguard rail.
static func _grip_seat(host: PartDef, host_cell: Vector2i,
		accessory: PartDef, accessory_cell: Vector2i) -> bool:
	if host.part_class != PartDef.PartClass.BARREL:
		return false
	if accessory.part_class != PartDef.PartClass.GRIP 			and accessory.part_class != PartDef.PartClass.LIGHT:
		return false
	if not accessory.bonds_on(PartDef.UP):
		return false
	if accessory_cell.y + accessory.footprint.y != host_cell.y:
		return false
	return _overlaps(accessory_cell.x, accessory.footprint.x,
		host_cell.x, host.footprint.x)


## A GRIP or LIGHT hangs from a HANDGUARD's underside rail across exactly one
## occupied row - the row the barrel sits in. This is the second deliberate
## exception to "both touching faces enabled", and it is deliberately narrow:
## the host must be a handguard, the accessory must declare its UP face, and the
## gap must be exactly one row, so a grip cannot float two rows below the rail.
##
## Without it a foregrip is unbondable on the shipped bench layout: the barrel
## owns the handguard's neighbouring row, so there is no adjacent cell to attach
## to even though the handguard's own DOWN rail is enabled.
static func _handguard_seat(host: PartDef, host_cell: Vector2i,
		accessory: PartDef, accessory_cell: Vector2i, occupied: Dictionary) -> bool:
	if host.part_class != PartDef.PartClass.HANDGUARD:
		return false
	if accessory.part_class != PartDef.PartClass.GRIP \
			and accessory.part_class != PartDef.PartClass.LIGHT:
		return false
	if not accessory.bonds_on(PartDef.UP):
		return false
	if accessory_cell.y + accessory.footprint.y != host_cell.y - 1:
		return false
	if not _overlaps(accessory_cell.x, accessory.footprint.x,
			host_cell.x, host.footprint.x):
		return false
	# The row between must actually be occupied across the accessory's width.
	# Without this the seat certifies a part hanging in mid-air below the rail:
	# move the barrel sideways and a grip one row under the handguard still
	# "bonds", which is the floating part the attachment check exists to reject.
	for dx in accessory.footprint.x:
		if not occupied.has(Vector2i(accessory_cell.x + dx, host_cell.y - 1)):
			return false
	return true


static func _overlaps(a_start: int, a_len: int, b_start: int, b_len: int) -> bool:
	return a_start < b_start + b_len and b_start < a_start + a_len

## Sums flat stat mods and mass across the build. Unknown parts are skipped.
static func totals(build: BuildDef, catalog: Array[PartDef]) -> Dictionary:
	var map := catalog_map(catalog)
	var stats := {}
	var mass := 0.0
	var cells := 0
	if build == null:
		return {"stats": stats, "mass_kg": mass, "cells": cells}
	for entry in build.placements:
		var part: PartDef = map.get(entry.get("part", &""), null)
		if part == null:
			continue
		cells += part.cell_area()
		mass += part.mass_kg
		for key in part.stat_mods.keys():
			stats[String(key)] = float(stats.get(String(key), 0.0)) + float(part.stat_mods[key])
	return {"stats": stats, "mass_kg": mass, "cells": cells}

static func describe(build: BuildDef, catalog: Array[PartDef]) -> String:
	if build == null:
		return "no build"
	var info := totals(build, catalog)
	var keys: Array = info["stats"].keys()
	keys.sort()
	var pieces := PackedStringArray()
	for key in keys:
		pieces.append("%s %+.2f" % [key, info["stats"][key]])
	return "%s: %d parts, %d cells, %.2f kg | %s" % [
		build.display_name, build.placements.size(), info["cells"], info["mass_kg"],
		", ".join(pieces) if not pieces.is_empty() else "no stats"]
