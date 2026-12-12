class_name GunFit
extends RefCounted
## Where a part's mesh sits inside its cells: the fit, the print-depth room and
## the authored nudge.
##
## [method fit_visual] sizes and centres a wrapper, then applies
## [member PartDef.visual_scale] and [member PartDef.visual_offset]. The seat
## pass in [GunMounts] may move the whole slot afterwards, but it never touches
## the offset inside it, so a nudge authored here survives every assembly.
##
## Tuning a render offset means reading this file, not the assembler.

const CELL_M := BuildDef.CELL_M
## Parts are fitted to the full cell so adjacent modules meet at the same face.
## A margin smaller than one cell opens visible gaps between a receiver, barrel
## and magazine even though their grid rectangles touch; the receiver's barrel
## socket and the magazine's top now overlap those faces instead.
const FIT_MARGIN := 1.0
## Wrapper depth room when a part does not author its own.
const DEFAULT_DEPTH_M := 0.05
const MIN_DEPTH_M := 0.03
const MAX_DEPTH_M := 0.09


## The depth room a part is fitted into: its own authored `visual_depth_m` when
## set, clamped so a typo cannot turn a part into a plank.
static func part_depth(part: PartDef) -> float:
	if part == null:
		return DEFAULT_DEPTH_M
	return clampf(part.visual_depth_m, MIN_DEPTH_M, MAX_DEPTH_M)


## The cell block a part is fitted into: its footprint cells and the print depth
## room. Default-fit parts are sized into it; authored-fit parts keep their real
## size and may overhang it. Public so the attachment rig draws the same cube the
## fit uses, instead of re-deriving the room and drifting from it.
static func part_room(part: PartDef, depth: float = -1.0) -> Vector3:
	var footprint := Vector2i(maxi(1, part.footprint.x), maxi(1, part.footprint.y))
	var room_depth := depth if depth > 0.0 else part_depth(part)
	return Vector3(
		footprint.x * CELL_M * FIT_MARGIN,
		footprint.y * CELL_M * FIT_MARGIN,
		room_depth * FIT_MARGIN)


## Fits a wrapper mesh inside its part footprint and the print depth. Public so
## the calibration scene uses the exact same transform the game does.
##
## [param apply_offset] is false while the assembler is seating, so sockets and
## cell confinement are measured on the neutral mesh; the nudge is added back
## afterwards. Measuring it here would let the seat's clamp eat part of a depth
## nudge, which reads as "the number changed and the gun did not".
##
## Two fitting policies, chosen per part:
## - default, per-axis: every axis is stretched until it fills the room. This is
##   what lets a barrel's face meet a receiver's face, so a structural part keeps
##   it.
## - [member PartDef.uniform_fit]: one factor for all three axes, the smallest of
##   the per-axis ones. An accessory is a shape sitting inside its cell, not a
##   box filling it, so stretching it independently (a 2.3:1 brake stretched 2.2x
##   across its section becomes a 1:1 blob) was what made the drum read as an
##   ellipse and the compensators as the wrong shape entirely.
static func fit_visual(visual: Node3D, part: PartDef, depth: float = -1.0,
		apply_offset := true) -> void:
	var box := visual_bounds(visual)
	if box.size == Vector3.ZERO:
		return
	var room := part_room(part, depth)
	if part.authored_fit:
		# The wrapper is already modelled in metres at its real size. Only the
		# authored nudge and scale apply, so a 19 mm tube stays 19 mm.
		visual.scale = part.visual_scale
		# No re-centring: the wrapper is authored around the cell centre, so the
		# origin of the scene is the middle of its footprint and every part joins
		# its neighbours on exact authored coordinates.
		visual.position = part.visual_offset if apply_offset else Vector3.ZERO
		return
	var scale: Vector3
	if part.uniform_fit:
		var factor := minf(
			room.x / maxf(box.size.x, 0.0001),
			minf(room.y / maxf(box.size.y, 0.0001), room.z / maxf(box.size.z, 0.0001)))
		scale = Vector3.ONE * factor
	else:
		scale = Vector3(
			room.x / maxf(box.size.x, 0.0001),
			room.y / maxf(box.size.y, 0.0001),
			room.z / maxf(box.size.z, 0.0001))
	scale *= part.visual_scale
	visual.scale = scale
	var nudge := part.visual_offset if apply_offset else Vector3.ZERO
	visual.position = -box.get_center() * scale + nudge


## Bounds of every mesh under [param node], in [param node]'s parent space.
## [param skip] drops that subtree; the anatomy validator uses it to measure the
## barrel's visible body without the internal gas tube that runs past its face.
static func visual_bounds(node: Node, parent_xform := Transform3D.IDENTITY,
		skip: Node = null) -> AABB:
	if skip != null and node == skip:
		return AABB()
	var bounds := AABB()
	var found := false
	var xform := parent_xform
	if node is Node3D:
		xform *= (node as Node3D).transform
	if node is MeshInstance3D:
		var mesh := (node as MeshInstance3D).mesh
		if mesh != null:
			bounds = xform * mesh.get_aabb()
			found = true
	for child in node.get_children():
		var child_bounds := visual_bounds(child, xform, skip)
		if child_bounds.size == Vector3.ZERO:
			continue
		bounds = bounds.merge(child_bounds) if found else child_bounds
		found = true
	return bounds
