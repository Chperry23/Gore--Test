class_name GunMounts
extends RefCounted
## The seat pass: which two authored sockets meet, and how far a bonded child may
## move to close the seam.
##
## The grid owns legality; this file only owns presentation. The correction is
## clamped and then confined to the child's cells, so a mount can close a seam
## but never teleport a part off the cells that produced it.
##
## Tuning a seat means reading this file, not the assembler.

## A socket pass may close a seam, not teleport a part off its cells. The grid
## stays authoritative; this is the largest visual correction a mount can make.
const MOUNT_CLAMP_M := 0.03
## Stocks and a lone barrel are one cell high while a receiver is two or three
## cells, so a top-row placement needs a full half-cell seat to reach the
## receiver's socket. The other joins still use the tighter seam clamp.
const DEEP_SEAT_CLAMP_M := 0.06


## One visual correction per bonded child. The grid owns which cells touch, so
## the pass only closes the lateral seam the grid cannot see: the component
## along the socket normal is removed (a barrel would otherwise be dragged into
## the receiver). Optics are the exception: their whole job is to sit down on the
## rail, so their vertical seat is kept.
static func snap_mounts(slots: Array[Node3D], boxes: Array[AABB], parts: Array[PartDef],
		graph: Array, build: BuildDef = null) -> void:
	if slots.is_empty() or graph.is_empty():
		return
	var by_placement := {}
	var receiver_pi := -1
	for i in slots.size():
		var pi := int(slots[i].get_meta(&"placement_index", -1))
		by_placement[pi] = i
		if parts[i] != null and parts[i].part_class == PartDef.PartClass.RECEIVER and receiver_pi < 0:
			receiver_pi = pi
	if receiver_pi < 0:
		return
	var depth := {receiver_pi: 0}
	var queue: Array[int] = [receiver_pi]
	var order: Array[int] = [receiver_pi]
	var ballistic_barrels := 0
	for part in parts:
		if part != null and part.part_class == PartDef.PartClass.BARREL and not part.launcher:
			ballistic_barrels += 1
	while not queue.is_empty():
		var current: int = queue.pop_front()
		for neighbour in graph[current]:
			if depth.has(neighbour):
				continue
			depth[neighbour] = int(depth[current]) + 1
			queue.append(neighbour)
			order.append(neighbour)
	for pi in order:
		if pi == receiver_pi or not by_placement.has(pi):
			continue
		var child_i: int = by_placement[pi]
		var child := parts[child_i]
		if child == null or bool(slots[child_i].get_meta(&"internal", false)):
			continue
		# These two live entirely inside their cells: the trigger group is authored
		# against the receiver floor and a handguard wraps the barrel row, so a
		# mount nudge would push their silhouette outside the grid that placed
		# them. Their seams are already closed by the cell faces.
		if child.part_class == PartDef.PartClass.FIRE_CONTROL \
				or child.part_class == PartDef.PartClass.HANDGUARD:
			continue
		var child_mounts := derived_mounts(slots[child_i], child, boxes[child_i])
		var best := Vector3.INF
		var best_score := INF
		var best_seat := {}
		var best_parent := -1
		for neighbour in graph[pi]:
			if not depth.has(neighbour) or int(depth[neighbour]) >= int(depth[pi]):
				continue
			var parent_i: int = by_placement.get(neighbour, -1)
			if parent_i < 0 or parts[parent_i] == null:
				continue
			var parent_mounts := derived_mounts(slots[parent_i], parts[parent_i], boxes[parent_i])
			var preferred := build.mount_at(child_i) if build != null else &""
			var seat := _chosen_seat(child, child_mounts, parent_mounts, preferred)
			if seat.is_empty():
				continue
			var delta: Vector3 = seat["delta"]
			# A single barrel follows its receiver's bore vertically. Two or more
			# barrels on separate rows keep their authored separation; zeroing Y
			# is what kept twins parallel but also kept a lone top-row barrel high.
			if child.part_class == PartDef.PartClass.BARREL and not child.launcher \
					and ballistic_barrels > 1:
				delta.y = 0.0
			# Only the receiver owns the bore datum. A barrel chained onto a
			# handguard or another barrel follows that host instead of dropping
			# out of the shell it was placed in.
			if child.part_class == PartDef.PartClass.BARREL and not child.launcher \
					and parts[parent_i].part_class != PartDef.PartClass.RECEIVER:
				delta.y = 0.0
			var score := delta.length()
			if score < best_score:
				best_score = score
				best = delta
				best_seat = seat
				best_parent = parent_i
		if best_score == INF:
			continue
		# Record the pair before clamping: the attachment rig reads this to show
		# the seat the game actually used, not a second guess at it.
		slots[child_i].set_meta(&"seat_partner_index",
			int(slots[best_parent].get_meta(&"placement_index", -1)))
		slots[child_i].set_meta(&"seat_child_mount", StringName(best_seat["child"].id))
		slots[child_i].set_meta(&"seat_parent_mount", StringName(best_seat["parent"].id))
		var clamp_m := DEEP_SEAT_CLAMP_M if deep_seat(child) else MOUNT_CLAMP_M
		var move := best.limit_length(clamp_m)
		# The grid still owns the silhouette: a mount may close a seam, but it
		# may not drag a magazine, stock or sight out of the cells the player
		# placed. Authored overhangs widen the allowance where the art needs it.
		move = confine_to_cells(slots[child_i], child, boxes[child_i], move)
		# The rig reads these: the correction the sockets asked for and the part of
		# it the clamp and the cell actually allowed.
		slots[child_i].set_meta(&"seat_gap_m", best.length())
		slots[child_i].set_meta(&"seat_move_m", move.length())
		if move.length_squared() < 0.0000005:
			continue
		slots[child_i].position += move
		boxes[child_i] = GunFit.visual_bounds(slots[child_i])


## The socket pair a bonded child actually seats on, with the raw (unclamped)
## correction that would bring the two sockets together. Empty when nothing in
## reach faces the other way.
##
## [param preferred] is the socket id saved on the placement. It is a preference,
## not a hard failure: an old preset may name a socket that was renamed, and the
## grid bond is still legal, so the search falls back to the full set rather than
## leaving the seam open.
static func _chosen_seat(child: PartDef, child_mounts: Array[MountDef],
		parent_mounts: Array[MountDef], preferred := &"") -> Dictionary:
	var best := {}
	var best_score := INF
	var saw_preferred := false
	for cm in child_mounts:
		if preferred != &"" and cm.id == preferred:
			saw_preferred = true
		if preferred != &"" and cm.id != preferred:
			continue
		for pm in parent_mounts:
			if not cm.faces(pm):
				continue
			var delta: Vector3 = pm.position - cm.position
			# A feed seats up into the well/barrel underside, a grip into the
			# rail or barrel above it, and a launcher under its host. Optics seat
			# down onto a rail for the same reason. Every other join closes only
			# the lateral seam.
			var rail_accessory := child.part_class == PartDef.PartClass.GRIP \
					or child.part_class == PartDef.PartClass.LIGHT
			var vertical_seat := child.part_class == PartDef.PartClass.FEED \
					or rail_accessory \
					or child.part_class == PartDef.PartClass.MUZZLE \
					or (child.part_class == PartDef.PartClass.BARREL and child.launcher)
			if child.part_class != PartDef.PartClass.OPTIC and not vertical_seat:
				var axis := cm.normal.normalized()
				delta -= axis * delta.dot(axis)
			# Same-kind seats are the intended pair; a cross-kind seat is a
			# fallback only when nothing else is in reach. Contact width breaks
			# ties between equally close sockets, so a wide rail does not win
			# over a narrow collar at the same distance.
			var score := delta.length() + absf(cm.width - pm.width) \
					+ (0.0 if cm.kind == pm.kind else 0.02)
			if child.launcher and cm.kind == MountDef.Kind.UNDERBARREL:
				score -= 0.08
			if child.launcher or rail_accessory:
				# A launcher and a rail accessory choose a point along their host,
				# not a bore line: the grid already owns their horizontal spot.
				delta.x = 0.0
				delta.z = 0.0
			if score < best_score:
				best_score = score
				best = {"child": cm, "parent": pm, "delta": delta}
	if best.is_empty() and preferred != &"" and saw_preferred:
		return _chosen_seat(child, child_mounts, parent_mounts)
	return best


static func deep_seat(part: PartDef) -> bool:
	return part.part_class == PartDef.PartClass.FEED \
			or part.part_class == PartDef.PartClass.STOCK \
			or part.part_class == PartDef.PartClass.MUZZLE \
			or (part.part_class == PartDef.PartClass.BARREL and not part.launcher)


## Trims a mount correction so the moved visual stays inside its grid footprint
## plus the overhang the part declares. Axes where the authored mesh is already
## wider than the cell are left alone rather than squeezed.
static func confine_to_cells(slot: Node3D, part: PartDef, box: AABB,
		move: Vector3) -> Vector3:
	if box.size == Vector3.ZERO:
		return move
	var half := Vector3(part.footprint.x, part.footprint.y, 0) * GunFit.CELL_M * 0.5
	var depth := GunFit.part_depth(part) * 0.5
	var low := Vector3(slot.position.x - half.x - part.overhang_back_m,
		slot.position.y - half.y - part.overhang_down_m,
		slot.position.z - depth)
	var high := Vector3(slot.position.x + half.x + part.overhang_forward_m,
		slot.position.y + half.y + part.overhang_up_m,
		slot.position.z + depth)
	var out := move
	var vertical_seat := part.part_class == PartDef.PartClass.FEED \
			or part.part_class == PartDef.PartClass.GRIP \
			or part.part_class == PartDef.PartClass.LIGHT \
			or part.part_class == PartDef.PartClass.STOCK \
			or part.part_class == PartDef.PartClass.MUZZLE \
			or part.part_class == PartDef.PartClass.BARREL
	for axis in 3:
		# A tube seats up onto the visual underside of its barrel, so it may
		# overlap the last few millimetres of the host cell; the grid still owns
		# its footprint. Everything else stays inside its own cell.
		if axis == 1 and vertical_seat:
			continue
		var lo := low[axis] - box.position[axis]
		var hi := high[axis] - box.end[axis]
		if lo <= hi:
			out[axis] = clampf(out[axis], lo, hi)
	return out


## Class-default sockets measured from the authored visual. Named marker meshes
## (the receiver's BarrelSocket, a barrel's JointCollar and MuzzleRing) carry the
## exact datum the artist modelled; every other part falls back to its bounds.
static func derived_mounts(slot: Node3D, part: PartDef, box: AABB) -> Array[MountDef]:
	var out: Array[MountDef] = []
	if not part.mounts.is_empty():
		for authored in part.mounts:
			if authored == null:
				continue
			var copy := MountDef.new()
			copy.id = authored.id
			copy.kind = authored.kind
			copy.position = authored.position + slot.position
			copy.normal = authored.normal
			copy.width = authored.width
			copy.accepts = authored.accepts
			out.append(copy)
		return out
	if box.size == Vector3.ZERO:
		return out
	var centre := box.get_center()
	match part.part_class:
		PartDef.PartClass.RECEIVER:
			var socket := marker_local(slot, [&"BarrelSocket"])
			var bore := centre.y - box.size.y * 0.18
			var front_x := box.end.x
			if socket != Vector3.INF:
				bore = slot.position.y + socket.y
				front_x = slot.position.x + socket.x
			add_mount(out, &"front", MountDef.Kind.BARREL,
				Vector3(front_x, bore, centre.z), Vector3.RIGHT,
				[&"barrel", &"rail", &"underbarrel"])
			var stock := marker_local(slot, [&"StockMount"])
			var stock_pos := Vector3(box.position.x, centre.y, centre.z)
			if stock != Vector3.INF:
				stock_pos = Vector3(slot.position.x + stock.x, slot.position.y + stock.y, centre.z)
			add_mount(out, &"rear", MountDef.Kind.STOCK, stock_pos, Vector3.LEFT, [])
			add_mount(out, &"top", MountDef.Kind.RAIL,
				Vector3(centre.x, box.end.y, centre.z), Vector3.UP, [])
			var mag := marker_local(slot, [&"MagWell"])
			var mag_x := (slot.position.x + mag.x) if mag != Vector3.INF else centre.x
			add_mount(out, &"bottom", MountDef.Kind.MAGWELL,
				Vector3(mag_x, box.position.y, centre.z), Vector3.DOWN, [&"magwell"])
			add_mount(out, &"grip", MountDef.Kind.GRIP,
				Vector3(box.position.x + box.size.x * 0.22, box.position.y, centre.z),
				Vector3.DOWN, [&"grip"])
		PartDef.PartClass.BARREL:
			var collar := marker_local(slot, [&"JointCollar"])
			var bore := (slot.position.y + collar.y) if collar != Vector3.INF else centre.y
			var rear_x := (slot.position.x + collar.x) if collar != Vector3.INF else box.position.x
			var ring := marker_local(slot, [&"MuzzleRing"])
			var front_x := (slot.position.x + ring.x) if ring != Vector3.INF else box.end.x
			add_mount(out, &"rear", MountDef.Kind.BARREL,
				Vector3(rear_x, bore, centre.z), Vector3.LEFT, [])
			add_mount(out, &"front", MountDef.Kind.MUZZLE,
				Vector3(front_x, bore, centre.z), Vector3.RIGHT, [])
			add_mount(out, &"under", MountDef.Kind.UNDERBARREL,
				Vector3(centre.x, box.position.y, centre.z), Vector3.DOWN,
				[&"underbarrel", &"magwell"])
			add_mount(out, &"top", MountDef.Kind.RAIL,
				Vector3(centre.x, box.end.y, centre.z), Vector3.UP, [])
			# A launcher tube is an underside package, not a second bore: it
			# carries a top socket so the snap seats it under the host barrel
			# instead of pulling it up onto the receiver's bore line.
			if part.launcher:
				add_mount(out, &"top_under", MountDef.Kind.UNDERBARREL,
					Vector3(centre.x, box.end.y, centre.z), Vector3.UP, [])
		PartDef.PartClass.HANDGUARD:
			add_mount(out, &"rear", MountDef.Kind.RAIL,
				Vector3(box.position.x, centre.y, centre.z), Vector3.LEFT,
				[&"rail", &"barrel"])
			add_mount(out, &"top", MountDef.Kind.RAIL,
				Vector3(centre.x, box.end.y, centre.z), Vector3.UP, [])
			add_mount(out, &"bottom", MountDef.Kind.GRIP,
				Vector3(centre.x, box.position.y, centre.z), Vector3.DOWN,
				[&"grip", &"underbarrel"])
		PartDef.PartClass.FEED:
			add_mount(out, &"top", MountDef.Kind.MAGWELL,
				Vector3(centre.x, box.end.y, centre.z), Vector3.UP, [])
		PartDef.PartClass.STOCK:
			add_mount(out, &"front", MountDef.Kind.STOCK,
				Vector3(box.end.x, centre.y, centre.z), Vector3.RIGHT, [])
		PartDef.PartClass.GRIP, PartDef.PartClass.LIGHT:
			add_mount(out, &"top", MountDef.Kind.GRIP,
				Vector3(centre.x, box.end.y, centre.z), Vector3.UP, [])
		PartDef.PartClass.MUZZLE:
			add_mount(out, &"rear", MountDef.Kind.MUZZLE,
				Vector3(box.position.x, centre.y, centre.z), Vector3.LEFT, [])
		PartDef.PartClass.OPTIC:
			add_mount(out, &"bottom", MountDef.Kind.RAIL,
				Vector3(centre.x, box.position.y, centre.z), Vector3.DOWN, [])
		PartDef.PartClass.FIRE_CONTROL:
			add_mount(out, &"top", MountDef.Kind.MAGWELL,
				Vector3(centre.x, box.end.y, centre.z), Vector3.UP, [])
	return out


static func add_mount(out: Array[MountDef], id: StringName, kind: MountDef.Kind,
		position: Vector3, normal: Vector3, accepts: Array) -> void:
	var mount := MountDef.new()
	mount.id = id
	mount.kind = kind
	mount.position = position
	mount.normal = normal
	for entry in accepts:
		mount.accepts.append(StringName(entry))
	out.append(mount)


## Position of the first matching marker under [param slot], in slot-local
## space, or Vector3.INF when the part does not carry that datum.
static func marker_local(slot: Node3D, names: Array) -> Vector3:
	for marker_name in names:
		var node := slot.find_child(String(marker_name), true, false) as Node3D
		if node == null:
			continue
		var point := node.position
		var parent := node.get_parent()
		while parent != null and parent != slot:
			if parent is Node3D:
				point = (parent as Node3D).transform * point
			parent = parent.get_parent()
		return point if parent == slot else Vector3.INF
	return Vector3.INF
