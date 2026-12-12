@tool
class_name RoomShell
extends RefCounted
## Builds the static architecture of one room: floor, perimeter walls, ceiling,
## doorway triggers, thresholds and barred gates.
##
## The shell also owns the room footprint and the reserved floor spots. Doorways
## reserve their approach lanes before dressing or population choose positions,
## so no prop can block a route the player must walk to leave.
##
## All generated nodes are added to the host room without an owner, so opening
## room.tscn in the editor shows a preview rather than baking the result in.

signal door_entered(body: Node3D, direction: int)

## The doorway is a two-cell gap under a two-metre lintel. The gate has to fill
## that opening and stand on the floor.
const DOOR_GAP_WIDTH := 2.0
const DOOR_GAP_HEIGHT := 1.96
## How far inside the wall a player is placed when a door drops them into the
## room, and how close to the wall they must really be for a doorway to answer.
const ARRIVAL_INSET := 2.7
const DOOR_TRIGGER_REACH := 1.6
## The trigger volume covers the whole two-cell gap and sits just outside the
## wall face. Named so the door builder reads as assembly, not magic numbers.
const DOOR_TRIGGER_SIZE := Vector3(2.6, 2.4, 2.4)
const DOOR_TRIGGER_HEIGHT := 1.1
const DOOR_TRIGGER_OUTSET := 0.05
## The threshold slab bridges the gap under the doorway.
const THRESHOLD_SIZE := Vector3(3.0, 0.6, 1.8)
const THRESHOLD_TURNED_SIZE := Vector3(1.8, 0.6, 3.0)
const THRESHOLD_OUTSET := 0.45
const THRESHOLD_TOP := -0.3
const GATE_BLOCKER_DEPTH := 0.3
## Placement search: how many tries, how far from the end of the room, and how
## close a prop or enemy may sit to another reserved spot.
const PLACEMENT_ATTEMPTS := 12
const PLACEMENT_EDGE_MARGIN := 1.6
const SPAWN_CLEARANCE := 2.0
## Enemy packing works on a finer grid than prop placement: a room with props,
## torches and four doorway pockets still has to fit its whole authored wave.
## The tighter tiers are only tried when a room cannot fit the wave at 2 m
## separation. The ring and landing filters apply at every tier, so relaxing
## enemy-to-enemy spacing can never put a body in the player's entry pocket.
const ENEMY_SCAN_STEP := 0.5
const ENEMY_SPACING_TIERS: Array[float] = [2.0, 1.75, 1.5, 1.25, 1.0, 0.75]
## Guard against a pathological exhaustive search. A sparse-first greedy pack
## runs before this, so the backtracking only has to repair a near miss; a room
## that needs a tighter spacing tier must not stall the doorway transition.
const ENEMY_PACK_SEARCH_BUDGET := 4000
## The shell used to give every floor tile and wall segment its own material
## (about 200 per room). A handful of jittered variants looks the same, batches
## into a few MultiMeshes and stops the per-room material churn.
const FLOOR_MATERIAL_VARIANTS := 4
const WALL_MATERIAL_VARIANTS := 3
## Ceiling coffer grid. The bare slab filled the top third of every frame with
## one flat gradient; whole beams give torchlight a profile to catch and make
## the room read as built rather than as a box with a lid.
const CEILING_BEAM_SPACING := 4.5
const CEILING_BEAM_HEIGHT := 0.24
const CEILING_BEAM_WIDTH := 0.24
## Wall dressing. A plinth, a cornice, pilasters every third kit cell and a
## framed doorway all share one unit-box MultiMesh and one material, so the
## whole architectural language costs one draw call per room.
const TRIM_PLINTH_HEIGHT := 0.55
const TRIM_PLINTH_DEPTH := 0.10
const TRIM_CORNICE_HEIGHT := 0.22
const TRIM_CORNICE_DEPTH := 0.14
const TRIM_PILASTER_WIDTH := 0.55
const TRIM_PILASTER_DEPTH := 0.09
const TRIM_DOOR_JAMB_WIDTH := 0.44
const TRIM_DOOR_JAMB_DEPTH := 0.20
const DOOR_FRAME_HEIGHT := 2.62
const TRIM_DOOR_LINTEL_HEIGHT := 0.44
const TRIM_DOOR_LINTEL_DEPTH := 0.18
## The kit wall panel is 0.438 m deep and centred on the wall plane, so its
## inner face sits 0.219 m into the room. Trim placed on the plane itself was
## embedded in the wall and invisible; every dressed-stone piece starts from
## this face instead.
const WALL_FACE_DEPTH := 0.22
## The collision threshold already bridged the doorway, but the drawn floor
## stopped at the wall face, so every exit read as a black hole into the void.
const TRIM_SILL_DEPTH := 1.70
## A short visual passage behind every opening. The rooms are built one at a
## time at the same origin, so without it the doorway looked out into raw black;
## the tunnel gives the eye a receding surface without adding collision outside
## the room or changing where the door trigger fires.
const DOOR_TUNNEL_WIDTH := 2.40
const DOOR_TUNNEL_HEIGHT := 2.60
const DOOR_TUNNEL_DEPTH := 3.20

var width := 0.0
var depth := 0.0
var wall_height := 4.0
## Hub station anchors, copied from RoomTuning; `x` is the printer's left-side
## fraction and the shop mirrors it to the right.
var hub_station_ratio := Vector2(0.30, 0.34)
## Enemy spawn safety, copied from RoomTuning so a designer can tune the band
## without touching the placement code.
var enemy_ring_band := 3.0
var enemy_entry_clearance := 5.0
var enemy_center_clearance := 2.5
## The separation the last successful wave pack actually used; exposed so the
## smoke test can assert the real packing contract rather than a guessed tier.
var last_enemy_spacing := 0.0
## Number of legal 0.5 m candidates the last wave packer ranked. Exposed for
## the scale probe; it is the value that used to be squared by the old packer.
## The spatial hash keeps this exact candidate set at every footprint.
var last_enemy_candidates := 0
## Visible wall panel size and row count, filled by _build_walls. The kit panel
## is 2.005 m tall, not 2.0 and not half the wall height; the shell stacks whole
## panels and lets the ceiling slab hide the last partial one.
var wall_panel_height := 0.0
var wall_rows := 0
## Lowest and highest visible wall panel edge the build produced, in room-local
## metres. The headless dummy renderer does not retain MultiMesh instance
## transforms, so the smoke test measures these recorded edges instead of
## reading them back from the render resource.
var wall_visual_bottom := 0.0
var wall_visual_top := 0.0
## One thin filler per doorway closes the gap between the 1.96 m header and the
## first whole panel above it. Recorded for the smoke test.
var door_filler_origins: Array[Vector3] = []
var door_filler_height := 0.0
var door_areas: Array[Area3D] = []
## Gates are freed when the room opens, so they stay separate from the shell body.
var door_blocks: Array[Node3D] = []
## Floor points claimed by doors, torches, braziers and earlier props/enemies.
var _reserved_spots: Array[Vector3] = []
## Prop centres, kept out of the enemy packer on purpose: the wave was authored
## against the existing prop set and must keep its full count. The exit well's
## clear-square search reads this list so it never lands in a crate or column.
var _exit_spots: Array[Vector3] = []

var _host: Node3D
var _cell := 2.0
var _size_cells := Vector2i(12, 9)
var _doors: Array[int] = []
var _rng_seed := 0
var _palette: Dictionary = {}
var _zone := 0
var _shell_body: StaticBody3D
var _floor_materials: Array[StandardMaterial3D] = []
var _wall_materials: Array[StandardMaterial3D] = []
var _trim_material: StandardMaterial3D
var _beam_material: StandardMaterial3D
var _pack_search_visits := 0


func _init(host: Node3D, rules: RoomTuning, zone_index: int, footprint: Vector2i,
		planned_doors: Array[int], rng_seed: int) -> void:
	_host = host
	_cell = rules.cell_size
	wall_height = rules.wall_height
	hub_station_ratio = rules.hub_station_ratio
	enemy_ring_band = rules.enemy_ring_band
	enemy_entry_clearance = rules.enemy_entry_clearance
	enemy_center_clearance = rules.enemy_center_clearance
	_size_cells = footprint
	width = float(footprint.x) * _cell
	depth = float(footprint.y) * _cell
	_doors = planned_doors.duplicate()
	_rng_seed = rng_seed
	_zone = clampi(zone_index, 0, 2)
	_palette = {
		"floor": rules.zone_floor_colors[_zone],
		"wall": rules.zone_wall_colors[_zone],
	}


func build() -> void:
	_prepare_materials()
	_create_body()
	_build_floor()
	_build_walls()
	_build_wall_trim()
	_build_door_tunnels()
	_build_ceiling()
	_build_doors()


## Builds the handful of materials the shell shares. The triplanar factory owns
## the per-variant colour offsets, so a shared material can still make a
## hand-laid floor without rolling a new material per tile or per room.
func _prepare_materials() -> void:
	_floor_materials.clear()
	_wall_materials.clear()
	for i in FLOOR_MATERIAL_VARIANTS:
		_floor_materials.append(DungeonMaterials.floor_material(
			_zone, i, _palette["floor"]))
	for i in WALL_MATERIAL_VARIANTS:
		_wall_materials.append(DungeonMaterials.wall_material(
			_zone, i, _palette["wall"]))
	_trim_material = DungeonMaterials.trim_material(_zone, _palette["wall"])
	_beam_material = DungeonMaterials.beam_material(_zone, _palette["wall"])


## One body owns the floor, every wall segment and every threshold: the old
## build made about 50 single-shape bodies, all on the same collision layer, for
## the broadphase to track. Gate blockers stay separate because they are freed
## when the room opens.
func _create_body() -> void:
	_shell_body = StaticBody3D.new()
	_shell_body.name = "Shell"
	# The shell is world geometry on layer 1. Layer 2 was only for the removed
	# wall-detail probe; keeping it would leave door/pickup masks detecting the
	# architecture as if it were an actor.
	_shell_body.collision_layer = 1
	_shell_body.collision_mask = 0
	_host.add_child(_shell_body)


## One box builder for the shell's non-wall seals. The ceiling, door headers
## and future apertures share the same collision setup instead of each keeping
## a copy of the BoxShape3D/CollisionShape3D dance.
func _add_shell_box(size: Vector3, position: Vector3, yaw_degrees := 0.0) -> CollisionShape3D:
	if _shell_body == null:
		return null
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = position
	shape.rotation_degrees.y = yaw_degrees
	_shell_body.add_child(shape)
	return shape


func _build_floor() -> void:
	var floor_shape := CollisionShape3D.new()
	var floor_box := BoxShape3D.new()
	floor_box.size = Vector3(width, 0.6, depth)
	floor_shape.shape = floor_box
	floor_shape.position = Vector3(width * 0.5, -0.3, depth * 0.5)
	_shell_body.add_child(floor_shape)

	var floor_mesh := DungeonKit.mesh("Floor_Modular")
	if floor_mesh == null:
		var fallback := BoxMesh.new()
		fallback.size = Vector3(_cell, 0.25, _cell)
		floor_mesh = fallback
	# One MultiMesh per material variant. The old loop created 108 separate
	# meshes and 108 nearly identical materials for a normal arena; this keeps
	# the same mottled floor in four draw items.
	var buckets := _variant_buckets(FLOOR_MATERIAL_VARIANTS)
	for x in _size_cells.x:
		for z in _size_cells.y:
			var variant := (x * 7 + z * 11) % FLOOR_MATERIAL_VARIANTS
			buckets[variant].append(Transform3D(Basis(),
				Vector3((x + 0.5) * _cell, -0.125, (z + 0.5) * _cell)))
	for i in buckets.size():
		_add_multimesh(floor_mesh, buckets[i], _floor_materials[i], "FloorTiles%d" % i)


func _build_walls() -> void:
	var wall_mesh := DungeonKit.mesh("Wall_Modular")
	var panel_height := _cell
	if wall_mesh == null:
		var fallback := BoxMesh.new()
		fallback.size = Vector3(_cell, _cell, 0.44)
		wall_mesh = fallback
	else:
		# The kit panel is 2.005 m tall and centred on its origin. The old build
		# spaced two panels by wall_height / 2, which opened a 25 cm band at the
		# floor, a 50 cm slot at 2.25-2.75 m and another band under the ceiling
		# as soon as the mezzanine raised the wall to 5 m.
		panel_height = maxf(wall_mesh.get_aabb().size.y, 0.01)
	# Whole panels from the floor up. The opaque ceiling slab spans the room, so
	# the last panel's excess above wall_height is hidden behind it.
	wall_panel_height = panel_height
	wall_rows = maxi(1, ceili(wall_height / panel_height))
	wall_visual_bottom = INF
	wall_visual_top = -INF
	door_filler_origins.clear()
	door_filler_height = maxf(0.0, panel_height - DOOR_GAP_HEIGHT)
	# A segment is the same box rotated; sharing the shape lets every wall in
	# the room live on the one shell body with a single collision resource.
	var wall_shape := BoxShape3D.new()
	wall_shape.size = Vector3(_cell, wall_height, 0.5)
	var buckets := _variant_buckets(WALL_MATERIAL_VARIANTS)
	var fillers: Array = []
	_collect_wall_side(RoomTypes.Dir.NORTH, _size_cells.x, buckets, fillers, wall_shape)
	_collect_wall_side(RoomTypes.Dir.SOUTH, _size_cells.x, buckets, fillers, wall_shape)
	_collect_wall_side(RoomTypes.Dir.WEST, _size_cells.y, buckets, fillers, wall_shape)
	_collect_wall_side(RoomTypes.Dir.EAST, _size_cells.y, buckets, fillers, wall_shape)
	for i in buckets.size():
		_add_multimesh(wall_mesh, buckets[i], _wall_materials[i], "WallTiles%d" % i)
	if not fillers.is_empty():
		# The whole panel above a door starts at 2.005 m, 4.5 cm above the 1.96 m
		# header. This strip closes that band so the opening reads as a doorway
		# with stone over it, not a slit into the void.
		var filler_mesh := BoxMesh.new()
		filler_mesh.size = Vector3(_cell, door_filler_height, 0.44)
		_add_multimesh(filler_mesh, fillers, _wall_materials[0], "DoorFillers")


## Walks one wall, collecting a stack of whole panels per segment and one
## collision shape for the whole segment. The direction supplies the fixed
## coordinate and whether the row runs along X or Z, so the four sides share
## one loop.
##
## A doorway skips only the bottom panel. The opening is 1.96 m, so the next
## panel starts a few centimetres above it and a thin filler closes the gap; the
## old build dropped the whole 5 m column and drew one 2 m lintel from 3 m up,
## which read as a 3 m opening while the header stopped the player at 1.96 m.
func _collect_wall_side(direction: int, cells: int, buckets: Array, fillers: Array,
		wall_shape: BoxShape3D) -> void:
	var horizontal := direction == RoomTypes.Dir.NORTH or direction == RoomTypes.Dir.SOUTH
	var offset := _wall_offset(direction)
	for index in cells:
		var along := (float(index) + 0.5) * _cell
		var base := Vector3(along, 0.0, offset) if horizontal else Vector3(offset, 0.0, along)
		var yaw := 0.0 if horizontal else 90.0
		var basis := Basis(Vector3.UP, deg_to_rad(yaw))
		var first_row := 0
		if _has_door(direction, index, horizontal):
			# The doorway owns the bottom panel's space. Everything above it is
			# still wall; the collidable header spans the opening to the ceiling.
			first_row = 1
			var header_height := maxf(0.05, wall_height - DOOR_GAP_HEIGHT)
			_add_shell_box(Vector3(_cell, header_height, 0.5),
				base + Vector3(0.0, DOOR_GAP_HEIGHT + header_height * 0.5, 0.0), yaw)
			if door_filler_height > 0.001:
				var filler := base + Vector3(0.0,
					DOOR_GAP_HEIGHT + door_filler_height * 0.5, 0.0)
				fillers.append(Transform3D(basis, filler))
				door_filler_origins.append(filler)
		for level in range(first_row, wall_rows):
			var variant := (index + level + direction) % WALL_MATERIAL_VARIANTS
			var origin := base + Vector3(0.0, wall_panel_height * (float(level) + 0.5), 0.0)
			buckets[variant].append(Transform3D(basis, origin))
			wall_visual_bottom = minf(wall_visual_bottom,
				origin.y - wall_panel_height * 0.5)
			wall_visual_top = maxf(wall_visual_top,
				origin.y + wall_panel_height * 0.5)
		if first_row == 0:
			var collision := CollisionShape3D.new()
			collision.shape = wall_shape
			collision.position = base + Vector3(0.0, wall_height * 0.5, 0.0)
			collision.rotation_degrees.y = yaw
			_shell_body.add_child(collision)


## Vertical span of the built wall panels in room-local metres, from the edges
## recorded as the panels were added. This is a measurement of what the build
## produced, not a constant: the smoke test uses it to prove the visible wall
## starts on the floor and reaches the ceiling after a kit or wall-height change.
func wall_visual_span() -> Vector2:
	if wall_visual_bottom == INF or wall_visual_top == -INF:
		return Vector2.ZERO
	return Vector2(wall_visual_bottom, wall_visual_top)


## True when every doorway has a filler that spans exactly from the 1.96 m
## header to the first whole panel. Kept next to the geometry so the smoke
## assertion reads one contract instead of re-deriving it.
func door_fillers_match() -> bool:
	if door_filler_height <= 0.001:
		return door_filler_origins.is_empty() or door_areas.is_empty()
	if door_filler_origins.size() != door_areas.size():
		return false
	for origin in door_filler_origins:
		var bottom := origin.y - door_filler_height * 0.5
		var top := origin.y + door_filler_height * 0.5
		if absf(bottom - DOOR_GAP_HEIGHT) > 0.001 \
				or absf(top - wall_panel_height) > 0.001:
			return false
	return true


## One empty list per material variant. Building the buckets from the variant
## count keeps the arrays and the palette from drifting apart.
func _variant_buckets(count: int) -> Array:
	var buckets := []
	for i in count:
		buckets.append([])
	return buckets


## Fixed coordinate of a wall: west and north sit on zero, south and east on the
## far edge of the footprint.
func _wall_offset(direction: int) -> float:
	match direction:
		RoomTypes.Dir.SOUTH:
			return depth
		RoomTypes.Dir.EAST:
			return width
	return 0.0


## Packs identical mesh instances into one MultiMesh. Shell geometry is static
## and shares a material per bucket, so this is the cheapest draw representation.
## `cast_shadow` is explicit: the floor and walls must occlude the torch pools,
## but the dressed trim, coffer beams and door recesses are shallow relief that
## would add a shadow pass per torch without changing a silhouette.
func _add_multimesh(mesh: Mesh, transforms: Array, material: Material,
		node_name: String, cast_shadow := true, gi_static := true) -> void:
	if transforms.is_empty():
		return
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = transforms.size()
	for i in transforms.size():
		multimesh.set_instance_transform(i, transforms[i])
	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = multimesh
	instance.material_override = material
	instance.cast_shadow = (GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	if not gi_static:
		GIContract.disable_dynamic(instance)
	_host.add_child(instance)


## A door exists on this segment if the floor plan has a neighbour that way and
## this segment is the middle one.
func _door_gap_index(horizontal: bool) -> int:
	var cells := _size_cells.x if horizontal else _size_cells.y
	return int(cells) / 2


func _door_gap_center(horizontal: bool) -> float:
	return (float(_door_gap_index(horizontal)) + 0.5) * _cell


func _has_door(direction: int, index: int, horizontal: bool) -> bool:
	if not _doors.has(direction):
		return false
	return index == _door_gap_index(horizontal)


## The kit has no ceiling pieces, so the room gets a dark slab: it closes the
## black void overhead and keeps the eye on the floor where the fight is.
func _build_ceiling() -> void:
	var instance := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(width + 1.0, 0.3, depth + 1.0)
	instance.mesh = box
	instance.material_override = DungeonMaterials.ceiling_material(
		_zone, _palette["wall"])
	instance.position = Vector3(width * 0.5, wall_height, depth * 0.5)
	_host.add_child(instance)
	# The slab used to be visual only. Wall kicks can reach it, and leaving
	# through the ceiling would drop the player into the void, so the same
	# slab gets a matching collision shape on the shell body.
	_add_shell_box(Vector3(width + 1.0, 0.3, depth + 1.0),
		Vector3(width * 0.5, wall_height, depth * 0.5))
	_add_ceiling_beams()


## A coffer grid of whole beams under the slab. The beams stop before the wall
## so the cornice, not a cut beam end, meets the perimeter. One unit box and one
## MultiMesh keep the whole ceiling at a single draw call.
func _add_ceiling_beams() -> void:
	var unit := BoxMesh.new()
	unit.size = Vector3.ONE
	var transforms: Array = []
	var y := wall_height - 0.15 - CEILING_BEAM_HEIGHT * 0.5
	var step := CEILING_BEAM_SPACING
	var z := step
	while z < depth - 0.6:
		transforms.append(Transform3D(
			Basis().scaled(Vector3(width, CEILING_BEAM_HEIGHT, CEILING_BEAM_WIDTH)),
			Vector3(width * 0.5, y, z)))
		z += step
	var x := step
	while x < width - 0.6:
		# Cross beams sit a little lower so the two directions overlap as
		# joinery instead of z-fighting on the same centre plane.
		transforms.append(Transform3D(
			Basis().scaled(Vector3(CEILING_BEAM_WIDTH, CEILING_BEAM_HEIGHT, depth)),
			Vector3(x, y - 0.04, depth * 0.5)))
		x += step
	if not transforms.is_empty():
		_add_multimesh(unit, transforms, _beam_material, "CeilingBeams", false, false)


## Dressed stone around the room: plinth, cornice, pilasters and door frames.
## Geometry only; wall collision stays the one solid segment per cell the shell
## already built, so the trim can never change a route.
func _build_wall_trim() -> void:
	var unit := BoxMesh.new()
	unit.size = Vector3.ONE
	var transforms: Array = []
	var door_transforms: Array = []
	for direction in [RoomTypes.Dir.NORTH, RoomTypes.Dir.SOUTH,
			RoomTypes.Dir.WEST, RoomTypes.Dir.EAST]:
		_add_wall_trim_side(direction, transforms)
	for direction in _doors:
		_add_door_frame(direction, door_transforms)
	if not transforms.is_empty():
		_add_multimesh(unit, transforms, _trim_material, "WallTrim", false, false)
	if not door_transforms.is_empty():
		_add_multimesh(unit, door_transforms,
			DungeonMaterials.door_trim_material(_zone, _palette["wall"]), "DoorFrames", false, false)


## One side is a plinth split around its doorway, a continuous cornice and a
## row of pilasters that stops short of the opening.
func _add_wall_trim_side(direction: int, transforms: Array) -> void:
	var horizontal := direction == RoomTypes.Dir.NORTH or direction == RoomTypes.Dir.SOUTH
	var span := width if horizontal else depth
	var gap_center := _door_gap_center(horizontal)
	var has_door := _doors.has(direction)
	var gap_half := DOOR_GAP_WIDTH * 0.5 + 0.12
	var segments: Array[Vector2] = []
	if has_door:
		segments.append(Vector2(0.0, gap_center - gap_half))
		segments.append(Vector2(gap_center + gap_half, span))
	else:
		segments.append(Vector2(0.0, span))
	for segment in segments:
		var length := segment.y - segment.x
		if length <= 0.3:
			continue
		_add_trim_piece(transforms, direction, (segment.x + segment.y) * 0.5,
			TRIM_PLINTH_HEIGHT * 0.5,
			Vector3(length, TRIM_PLINTH_HEIGHT, TRIM_PLINTH_DEPTH))
	# The wall above a doorway is still wall, so the cornice is continuous.
	_add_trim_piece(transforms, direction, span * 0.5,
		wall_height - TRIM_CORNICE_HEIGHT * 0.5,
		Vector3(span, TRIM_CORNICE_HEIGHT, TRIM_CORNICE_DEPTH))
	var pilaster_height := wall_height - TRIM_PLINTH_HEIGHT - TRIM_CORNICE_HEIGHT
	var step := _cell * 3.0
	var along := step
	while along < span - 0.8:
		if not has_door or absf(along - gap_center) > DOOR_GAP_WIDTH * 0.5 + 1.4:
			_add_trim_piece(transforms, direction, along,
				TRIM_PLINTH_HEIGHT + pilaster_height * 0.5,
				Vector3(TRIM_PILASTER_WIDTH, pilaster_height, TRIM_PILASTER_DEPTH))
		along += step


## A doorway gets jambs just outside the two-metre opening, a lintel that hides
## the 4.5 cm filler seam, and a sill that closes the black gap under the gate.
func _add_door_frame(direction: int, transforms: Array) -> void:
	var horizontal := direction == RoomTypes.Dir.NORTH or direction == RoomTypes.Dir.SOUTH
	var center := _door_gap_center(horizontal)
	var jamb_offset := DOOR_GAP_WIDTH * 0.5 + TRIM_DOOR_JAMB_WIDTH * 0.5
	for side: float in [-1.0, 1.0]:
		_add_trim_piece(transforms, direction, center + side * jamb_offset,
			DOOR_FRAME_HEIGHT * 0.5,
			Vector3(TRIM_DOOR_JAMB_WIDTH, DOOR_FRAME_HEIGHT, TRIM_DOOR_JAMB_DEPTH))
	_add_trim_piece(transforms, direction, center,
		DOOR_GAP_HEIGHT + TRIM_DOOR_LINTEL_HEIGHT * 0.5,
		Vector3(DOOR_GAP_WIDTH + TRIM_DOOR_JAMB_WIDTH * 2.0,
			TRIM_DOOR_LINTEL_HEIGHT, TRIM_DOOR_LINTEL_DEPTH))
	# Two centimetres proud of the room floor: enough to catch a highlight as a
	# sill, too little for the capsule to notice because it carries no collider.
	var sill := door_center(direction)
	transforms.append(Transform3D(
		Basis(Vector3.UP, deg_to_rad(door_yaw(direction))).scaled(
			Vector3(DOOR_GAP_WIDTH + TRIM_DOOR_JAMB_WIDTH * 1.4, 0.30, TRIM_SILL_DEPTH)),
		sill + Vector3(0.0, -0.13, 0.0)))


## Dark stone passage behind every doorway. Visual only: the shell's threshold
## collision still ends 1.35 m out and the trigger still fires inside the room,
## so this can never become walkable geometry.
func _build_door_tunnels() -> void:
	var unit := BoxMesh.new()
	unit.size = Vector3.ONE
	var transforms: Array = []
	var glow_transforms: Array = []
	for direction in _doors:
		_add_door_tunnel(direction, transforms, glow_transforms)
	if transforms.is_empty():
		return
	_add_multimesh(unit, transforms,
		DungeonMaterials.tunnel_material(_zone, _palette["wall"]), "DoorTunnels", false, false)
	_add_multimesh(unit, glow_transforms,
		DungeonMaterials.passage_material(_zone), "DoorGlow", false, false)


func _add_door_tunnel(direction: int, transforms: Array, glow_transforms: Array) -> void:
	var axis := door_axis(direction)
	var horizontal := not is_zero_approx(axis.z)
	var yaw := 0.0 if horizontal else 90.0
	var basis := Basis(Vector3.UP, deg_to_rad(yaw))
	var middle := door_center(direction) + axis * (DOOR_TUNNEL_DEPTH * 0.5)
	transforms.append(Transform3D(
		basis.scaled(Vector3(DOOR_TUNNEL_WIDTH, 0.30, DOOR_TUNNEL_DEPTH)),
		middle + Vector3(0.0, -0.19, 0.0)))
	transforms.append(Transform3D(
		basis.scaled(Vector3(DOOR_TUNNEL_WIDTH, 0.30, DOOR_TUNNEL_DEPTH)),
		middle + Vector3(0.0, DOOR_TUNNEL_HEIGHT + 0.15, 0.0)))
	for side: float in [-1.0, 1.0]:
		var offset := basis * Vector3(side * (DOOR_TUNNEL_WIDTH * 0.5 - 0.15), 0.0, 0.0)
		transforms.append(Transform3D(
			basis.scaled(Vector3(0.30, DOOR_TUNNEL_HEIGHT, DOOR_TUNNEL_DEPTH)),
			middle + offset + Vector3(0.0, DOOR_TUNNEL_HEIGHT * 0.5, 0.0)))
	transforms.append(Transform3D(
		basis.scaled(Vector3(DOOR_TUNNEL_WIDTH, DOOR_TUNNEL_HEIGHT, 0.30)),
		door_center(direction) + axis * (DOOR_TUNNEL_DEPTH + 0.15)
			+ Vector3(0.0, DOOR_TUNNEL_HEIGHT * 0.5, 0.0)))
	# A lit slit on the far wall, offset from centre so the back wall shows beside
	# it, plus a thin spill on the threshold floor. Together they read as a lit
	# door beyond the passage rather than a lamp panel filling the opening.
	var far := door_center(direction) + axis * (DOOR_TUNNEL_DEPTH - 0.02)
	glow_transforms.append(Transform3D(
		basis.scaled(Vector3(0.50, 1.80, 0.04)),
		far + basis * Vector3(0.30, 0.0, 0.0) + Vector3(0.0, 0.94, 0.0)))
	glow_transforms.append(Transform3D(
		basis.scaled(Vector3(0.90, 0.03, 0.34)),
		door_center(direction) + axis * (DOOR_TUNNEL_DEPTH - 0.20)
			+ Vector3(0.0, 0.02, 0.0)))


## Places one dressed-stone piece against a wall side. The local +X axis always
## runs along the wall, so one unit box serves both wall orientations.
func _add_trim_piece(transforms: Array, direction: int, along: float, y: float,
		size: Vector3) -> void:
	var axis := door_axis(direction)
	var inward := -axis
	var horizontal := not is_zero_approx(axis.z)
	var yaw := 0.0 if horizontal else 90.0
	var wall := _wall_offset(direction)
	var basis := Basis(Vector3.UP, deg_to_rad(yaw)).scaled(size)
	var depth := WALL_FACE_DEPTH + size.z * 0.5
	var point: Vector3
	if horizontal:
		point = Vector3(along, y, wall + inward.z * depth)
	else:
		point = Vector3(wall + inward.x * depth, y, along)
	transforms.append(Transform3D(basis, point))


func _build_doors() -> void:
	for direction in _doors:
		_build_door(direction)


## One doorway is three independent pieces: the trigger the player walks into,
## the threshold that keeps them off the void and the barred gate that locks the
## room. All three derive their position from door_center/door_axis instead of
## carrying their own copy of the direction match.
func _build_door(direction: int) -> void:
	var inward := -door_axis(direction)
	var center := door_center(direction)

	var area := Area3D.new()
	area.collision_layer = 0
	area.collision_mask = 2
	area.monitoring = true
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	# A doorway is a two-cell-wide gap. A narrow trigger parked on the wall
	# centre used to leave half the opening as a hole into the void.
	box.size = DOOR_TRIGGER_SIZE
	shape.shape = box
	area.add_child(shape)
	area.position = center - inward * DOOR_TRIGGER_OUTSET \
		+ Vector3(0.0, DOOR_TRIGGER_HEIGHT, 0.0)
	_host.add_child(area)
	area.body_entered.connect(_on_door_body_entered.bind(direction))
	door_areas.append(area)
	area.set_meta(&"direction", direction)

	# Reserve the approach lane inside the door so props and enemies cannot
	# crowd a route the player must use to leave; the arrival spot is a little
	# further in, where the player is actually put down.
	_reserved_spots.append(center + inward * _cell * 1.1)
	_reserved_spots.append(center + inward * ARRIVAL_INSET)
	_build_threshold(direction)
	_build_gate(direction)


## Barred gate shown while the room is locked (B-15 default). The kit's arch bars
## are 2.5 m wide and 3.4 m tall, so at source scale they floated off the floor
## and poked through the lintel: fit the mesh to the opening it closes.
func _build_gate(direction: int) -> void:
	var block := Node3D.new()
	block.name = "DoorGate"
	block.position = door_center(direction)
	block.rotation_degrees.y = door_yaw(direction)
	block.add_child(_make_gate_bars())
	block.add_child(_make_gate_blocker())
	_host.add_child(block)
	door_blocks.append(block)


## The bars read as a gate only when they fill the opening they close. The kit
## piece is larger than the doorway, so its mesh is scaled to the gap and
## re-anchored by its own AABB (each piece has a different origin offset).
func _make_gate_bars() -> MeshInstance3D:
	var bars := MeshInstance3D.new()
	var bars_mesh := DungeonKit.mesh("Arch_bars")
	if bars_mesh != null:
		var bounds := bars_mesh.get_aabb()
		var bars_scale := Vector3(
			DOOR_GAP_WIDTH / maxf(bounds.size.x, 0.01),
			DOOR_GAP_HEIGHT / maxf(bounds.size.y, 0.01),
			1.0)
		bars.mesh = bars_mesh
		bars.scale = bars_scale
		bars.position = Vector3(
			-bounds.get_center().x * bars_scale.x,
			-bounds.position.y * bars_scale.y,
			-bounds.position.z * bars_scale.z)
	else:
		var box_mesh := BoxMesh.new()
		box_mesh.size = Vector3(DOOR_GAP_WIDTH, DOOR_GAP_HEIGHT, 0.2)
		bars.mesh = box_mesh
		bars.position = Vector3(0.0, DOOR_GAP_HEIGHT * 0.5, 0.0)
	bars.material_override = DungeonMaterials.gate_material(_zone)
	# Gates are freed when the room opens; they must never be baked into the
	# static SDFGI probe volume or leave a ghost gate behind the opening.
	GIContract.disable_dynamic(bars)
	return bars


## A locked room must physically stop the player across the whole gap and up to
## the lintel, so nobody squeezes past the bars into the void.
func _make_gate_blocker() -> StaticBody3D:
	var blocker := StaticBody3D.new()
	blocker.collision_layer = 1
	blocker.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(DOOR_GAP_WIDTH, DOOR_GAP_HEIGHT, GATE_BLOCKER_DEPTH)
	shape.shape = box
	shape.position = Vector3(0.0, DOOR_GAP_HEIGHT * 0.5, 0.0)
	blocker.add_child(shape)
	return blocker


## A little floor under the doorway closes the physical gap even on a frame where
## the trigger has not fired yet: walk into a room, never off the world.
func _build_threshold(direction: int) -> void:
	var axis := door_axis(direction)
	var horizontal := not is_zero_approx(axis.z)
	var box := BoxShape3D.new()
	box.size = THRESHOLD_SIZE if horizontal else THRESHOLD_TURNED_SIZE
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position = door_center(direction) + axis * THRESHOLD_OUTSET \
		+ Vector3(0.0, THRESHOLD_TOP, 0.0)
	_shell_body.add_child(shape)


## Outward unit vector from the room centre through the given wall.
func door_axis(direction: int) -> Vector3:
	match direction:
		RoomTypes.Dir.NORTH:
			return Vector3(0.0, 0.0, -1.0)
		RoomTypes.Dir.EAST:
			return Vector3(1.0, 0.0, 0.0)
		RoomTypes.Dir.SOUTH:
			return Vector3(0.0, 0.0, 1.0)
		RoomTypes.Dir.WEST:
			return Vector3(-1.0, 0.0, 0.0)
	return Vector3.ZERO


## Middle of the doorway, on the floor. The gap is one kit cell off the geometric
## centre, so this uses the same gap index the walls skip.
func door_center(direction: int) -> Vector3:
	match direction:
		RoomTypes.Dir.NORTH:
			return Vector3(door_center_x(), 0.0, 0.0)
		RoomTypes.Dir.EAST:
			return Vector3(width, 0.0, door_center_z())
		RoomTypes.Dir.SOUTH:
			return Vector3(door_center_x(), 0.0, depth)
		RoomTypes.Dir.WEST:
			return Vector3(0.0, 0.0, door_center_z())
	return Vector3(door_center_x(), 0.0, door_center_z())


## Yaw that turns a north-facing node to point out of this doorway.
func door_yaw(direction: int) -> float:
	var axis := door_axis(direction)
	return rad_to_deg(atan2(-axis.x, -axis.z))


func door_center_x() -> float:
	return _door_gap_center(true)


func door_center_z() -> float:
	return _door_gap_center(false)


## Distance from the centre of the player to the wall a door sits in, measured
## along the doorway's inward normal (negative when outside the room).
func wall_distance(direction: int, local: Vector3) -> float:
	return (local - door_center(direction)).dot(-door_axis(direction))


## The trigger volume is the door's ears; this is where a stale overlap is
## filtered out. A room is built around the player while they are still standing
## in the doorway of the room they just left: both rooms share the origin, so the
## new room's own doors see that overlap one step after arrival. Only a player
## genuinely in the opening gets to use a door.
func _on_door_body_entered(body: Node3D, direction: int) -> void:
	if not body is Player:
		return
	if wall_distance(direction, body.global_position - _host.global_position) > DOOR_TRIGGER_REACH:
		return
	door_entered.emit(body, direction)


## Where a door puts the player down inside this room.
func arrival_position(direction: int) -> Vector3:
	return door_center(direction) + Vector3(0.0, 0.2, 0.0) \
		- door_axis(direction) * ARRIVAL_INSET


## Claims a floor point that later placement must keep clear.
func reserve_spot(position: Vector3) -> void:
	_reserved_spots.append(position)


func reserve_exit_spot(position: Vector3) -> void:
	_exit_spots.append(position)


## Public probe for fixed dressing spots (a 26% brazier) that must not land
## inside an authored platform.
func is_reserved_near(position: Vector3, clearance: float) -> bool:
	var flat := Vector3(position.x, 0.2, position.z)
	for used in _reserved_spots:
		if used.distance_squared_to(flat) < clearance * clearance:
			return true
	return false


## A clear floor footprint for a post-fight prop such as the exit stairwell.
## Platform footprints and props reserve sampled points, so any reserved point
## inside the rectangle rejects it; doorway landings get an extra margin. Tries
## the point nearest `preferred` first, so the exit stays near the room centre
## whenever the layout leaves it clear. Returns Vector3.INF when nothing fits.
func clear_floor_spot(size: Vector2, preferred: Vector3, clearance := 0.5) -> Vector3:
	var half := size * 0.5
	var candidates: Array[Vector3] = []
	var step := 0.5
	var x := half.x + clearance
	while x <= width - half.x - clearance + 0.001:
		var z := half.y + clearance
		while z <= depth - half.y - clearance + 0.001:
			candidates.append(Vector3(x, 0.0, z))
			z += step
		x += step
	candidates.sort_custom(func(a: Vector3, b: Vector3) -> bool:
		return a.distance_squared_to(preferred) < b.distance_squared_to(preferred))
	var best := Vector3.INF
	var best_blocked := 1 << 30
	for candidate in candidates:
		var blocked := _blocked_spot_count(candidate, half, clearance)
		if blocked == 0:
			return candidate
		if blocked < best_blocked:
			best_blocked = blocked
			best = candidate
	# A tight boss room may have no fully clear 4.6 m square. Returning the least
	# obstructed candidate is still better than the old centre-2 fallback, which
	# was always inside the dais/pillar block.
	return best


func _clear_of_reserved(center: Vector3, half: Vector2, clearance: float) -> bool:
	return _blocked_spot_count(center, half, clearance) == 0


func _blocked_spot_count(center: Vector3, half: Vector2, clearance: float) -> int:
	var count := 0
	for used in _reserved_spots:
		if absf(used.x - center.x) < half.x + clearance \
				and absf(used.z - center.z) < half.y + clearance:
			count += 1
	for used in _exit_spots:
		if absf(used.x - center.x) < half.x + clearance + 1.0 \
				and absf(used.z - center.z) < half.y + clearance + 1.0:
			count += 1
	for direction in _doors:
		var landing := arrival_position(direction)
		if absf(landing.x - center.x) < half.x + clearance + 0.8 \
				and absf(landing.z - center.z) < half.y + clearance + 0.8:
			count += 1
	return count


## Picks a free point on the floor a minimum distance from the arena centre and
## from an optional protected point. The protected test runs before the spot is
## reserved, so a rejected prop cannot leave a phantom occupied tile behind.
## Returns Vector3.INF when every try was too crowded, so callers can skip the
## piece instead of stacking it on top of the player's route.
func random_floor_position(rng: RandomNumberGenerator,
		minimum_distance_from_center: float, protected_point: Vector3 = Vector3.INF,
		protected_clearance: float = 0.0) -> Vector3:
	var center := Vector3(width * 0.5, 0.2, depth * 0.5)
	for attempt in PLACEMENT_ATTEMPTS:
		var x := rng.randf_range(PLACEMENT_EDGE_MARGIN, width - PLACEMENT_EDGE_MARGIN)
		var z := rng.randf_range(PLACEMENT_EDGE_MARGIN, depth - PLACEMENT_EDGE_MARGIN)
		var candidate := Vector3(x, 0.2, z)
		if candidate.distance_to(center) < minimum_distance_from_center:
			continue
		if protected_clearance > 0.0 \
				and candidate.distance_to(protected_point) < protected_clearance:
			continue
		if _too_close_to_reserved(candidate):
			continue
		_reserved_spots.append(candidate)
		return candidate
	return Vector3.INF


## A visual-only floor point: it avoids existing reserved spots but does not
## claim one. Decals must never consume an enemy slot or a door landing.
func random_decor_position(rng: RandomNumberGenerator,
		minimum_distance_from_center: float) -> Vector3:
	var center := Vector3(width * 0.5, 0.2, depth * 0.5)
	for attempt in PLACEMENT_ATTEMPTS:
		var candidate := Vector3(
			rng.randf_range(PLACEMENT_EDGE_MARGIN, width - PLACEMENT_EDGE_MARGIN),
			0.2,
			rng.randf_range(PLACEMENT_EDGE_MARGIN, depth - PLACEMENT_EDGE_MARGIN))
		if candidate.distance_to(center) < minimum_distance_from_center:
			continue
		if _too_close_to_reserved(candidate):
			continue
		return candidate
	return Vector3.INF


## True when a point is outside the perimeter ring and clear of every door
## landing. The ring is the safe band the player walks through on entry; the
## landing pocket gives a little more room around the spot they are placed on.
func is_enemy_spawn_safe(local: Vector3) -> bool:
	if local.x < enemy_ring_band or local.x > width - enemy_ring_band:
		return false
	if local.z < enemy_ring_band or local.z > depth - enemy_ring_band:
		return false
	for direction in _doors:
		if local.distance_squared_to(arrival_position(direction)) \
				< enemy_entry_clearance * enemy_entry_clearance:
			return false
	return true


## Every enemy position for one room, all obeying the perimeter ring, the
## doorway landing pockets and the props already placed. A random one-at-a-time
## walk can paint itself into a corner and leave a twelve-enemy room with seven
## bodies, so the wave is packed as a whole with a backtracking search. Failed
## spacing tiers are never committed, so they cannot leave phantom spots behind.
func enemy_spawn_positions(rng: RandomNumberGenerator, count: int) -> Array[Vector3]:
	if count <= 0:
		return []
	var legal: Array[Vector3] = []
	for candidate in _enemy_scan_candidates(enemy_center_clearance):
		if not _too_close_to_reserved(candidate):
			legal.append(candidate)
	var picked: Array[Vector3] = []
	last_enemy_spacing = 0.0
	last_enemy_candidates = legal.size()
	for spacing in ENEMY_SPACING_TIERS:
		picked = _pack_enemy_positions(legal, rng, count, spacing)
		if picked.size() == count:
			last_enemy_spacing = spacing
			break
	if picked.size() < count:
		# Keep the prop and landing contracts rather than forcing a body through
		# a crate. A custom room too small for its wave is reported, not hidden.
		push_warning("Only %d of %d enemies fit the safe spawn area" % [picked.size(), count])
	_reserved_spots.append_array(picked)
	return picked


## Backtracking independent-set search. Candidates are visited sparsest-first
## so corners and open edges are claimed before the middle; that ordering finds
## a full wave without the retry lottery the old random packer relied on.
func _pack_enemy_positions(candidates: Array[Vector3], rng: RandomNumberGenerator,
		count: int, spacing: float) -> Array[Vector3]:
	if count <= 0 or candidates.size() < count:
		return []
	# Ranking every candidate against every other is O(n^2). At the 40x30
	# footprint that is millions of distance checks before a single body is
	# placed. An exact spatial hash gives the same degree counts and the same
	# ranked order, but only visits the 3x3 neighbouring cells at this spacing.
	var degrees := _candidate_degrees(candidates, spacing)
	# The old comparator built a three-field Array per candidate and ran a
	# GDScript lambda over all of them. A native float sort with a unique
	# degree+tie key is materially cheaper at 40x30 while preserving the exact
	# degree order and the original RNG tie-break order.
	var keys := PackedFloat64Array()
	var index_by_key := {}
	for i in candidates.size():
		var tie := rng.randf()
		var key := float(degrees[i]) + tie * 0.999999999
		while index_by_key.has(key):
			tie = rng.randf()
			key = float(degrees[i]) + tie * 0.999999999
		keys.append(key)
		index_by_key[key] = i
	keys.sort()
	var ordered: Array[Vector3] = []
	for key in keys:
		ordered.append(candidates[int(index_by_key[key])])
	# Sparse-first greedy is the common path and stays in the tens of candidates.
	var greedy: Array[Vector3] = []
	for candidate in ordered:
		if _too_close_to_picked(candidate, greedy, spacing):
			continue
		greedy.append(candidate)
		if greedy.size() == count:
			return greedy
	# A near miss is repaired with a bounded search rather than a long retry loop.
	_pack_search_visits = 0
	var picked: Array[Vector3] = []
	if _search_pack(ordered, count, spacing, 0, picked):
		return picked
	return []


func _search_pack(candidates: Array[Vector3], count: int, spacing: float,
		start: int, picked: Array[Vector3]) -> bool:
	if picked.size() == count:
		return true
	_pack_search_visits += 1
	if _pack_search_visits > ENEMY_PACK_SEARCH_BUDGET:
		return false
	if candidates.size() - start < count - picked.size():
		return false
	for i in range(start, candidates.size()):
		var candidate := candidates[i]
		if _too_close_to_picked(candidate, picked, spacing):
			continue
		picked.append(candidate)
		if _search_pack(candidates, count, spacing, i + 1, picked):
			return true
		picked.pop_back()
		if _pack_search_visits > ENEMY_PACK_SEARCH_BUDGET:
			return false
	return false


## Exact neighbour count for the packer's sparse-first order. The bucket size is
## the spacing itself, so any point closer than `spacing` is guaranteed to be in
## one of the candidate's 3x3 cells. Order is not changed: the caller still
## appends one random tie-break per candidate in array order.
func _candidate_degrees(candidates: Array[Vector3], spacing: float) -> Array[int]:
	# Every legal candidate lies on the packer's 0.5 m scan grid. Put occupancy
	# on that grid, then count the precomputed in-radius offsets for each point.
	# This is the exact same neighbour set as the old all-pairs distance test,
	# including the point itself, but it removes a distance check per neighbour
	# and visits a disk instead of a 2 m cell's full 3x3 neighbourhood.
	#
	# The grid is padded by the offset radius so the hot loop is an unguarded
	# PackedByteArray read. Dictionary keys and per-neighbour bounds checks both
	# turned this into a 40x30 transition hitch; the array does not.
	var step := ENEMY_SCAN_STEP
	var radius := ceili(spacing / step)
	var cols := int(round(width / step)) + 1 + radius * 2
	var rows := int(round(depth / step)) + 1 + radius * 2
	var occupancy := PackedByteArray()
	occupancy.resize(cols * rows)
	var bases := PackedInt32Array()
	bases.resize(candidates.size())
	for i in candidates.size():
		var point := candidates[i]
		var base := roundi(point.x / step) + radius \
			+ (roundi(point.z / step) + radius) * cols
		bases[i] = base
		occupancy[base] = 1
	var offsets := PackedInt32Array()
	var spacing_sq := spacing * spacing
	for dx in range(-radius, radius + 1):
		for dz in range(-radius, radius + 1):
			var ox := float(dx) * step
			var oz := float(dz) * step
			if ox * ox + oz * oz < spacing_sq:
				offsets.append(dx + dz * cols)
	var degrees: Array[int] = []
	degrees.resize(candidates.size())
	for i in candidates.size():
		var base := bases[i]
		var degree := 0
		for offset in offsets:
			degree += occupancy[base + offset]
		degrees[i] = degree
	return degrees


func _too_close_to_picked(candidate: Vector3, picked: Array[Vector3],
		spacing: float) -> bool:
	var spacing_sq := spacing * spacing
	for used in picked:
		if used.distance_squared_to(candidate) < spacing_sq:
			return true
	return false


## Half-metre interior grid used by the enemy packer. Doorway pockets and the
## perimeter ring are filtered here so every candidate is already legal.
func _enemy_scan_candidates(minimum_distance_from_center: float) -> Array[Vector3]:
	var center := Vector3(width * 0.5, 0.2, depth * 0.5)
	var out: Array[Vector3] = []
	var center_clearance_sq := minimum_distance_from_center * minimum_distance_from_center
	var x := enemy_ring_band
	while x <= width - enemy_ring_band + 0.001:
		var z := enemy_ring_band
		while z <= depth - enemy_ring_band + 0.001:
			var candidate := Vector3(x, 0.2, z)
			if candidate.distance_squared_to(center) >= center_clearance_sq \
					and is_enemy_spawn_safe(candidate):
				out.append(candidate)
			z += ENEMY_SCAN_STEP
		x += ENEMY_SCAN_STEP
	return out


## A later wave (boss phase-two adds) still obeys the same ring, landing and prop
## reservations. The nearest legal point to the desired spot keeps the add
## visually attached to the boss without letting it appear on the player.
func safe_enemy_add_position(near: Vector3) -> Vector3:
	var best := Vector3.INF
	var best_distance := INF
	for candidate in _enemy_scan_candidates(0.0):
		if _too_close_to_reserved(candidate):
			continue
		var distance := candidate.distance_to(near)
		if distance < best_distance:
			best_distance = distance
			best = candidate
	if best == Vector3.INF:
		# No prop-clear tile remains: keep the entry-safety contract and report
		# the crowding rather than dropping an add into the player's landing.
		for candidate in _enemy_scan_candidates(0.0):
			var distance := candidate.distance_to(near)
			if distance < best_distance:
				best_distance = distance
				best = candidate
		push_warning("No prop-clear boss-add position remained")
	if best == Vector3.INF:
		return near
	best.y = 0.0
	_reserved_spots.append(best)
	return best


## Bosses use the same safe-spawn policy as the wave. The centre is the point
## furthest from every landing; routing it through this method means a future
## door layout cannot silently drop a boss into a landing pocket.
func boss_spawn_position() -> Vector3:
	var center := Vector3(width * 0.5, 0.0, depth * 0.5)
	if is_enemy_spawn_safe(center):
		return center
	var best := center
	var best_margin := -INF
	for candidate in _enemy_scan_candidates(0.0):
		var margin := INF
		for direction in _doors:
			margin = minf(margin, candidate.distance_to(arrival_position(direction)))
		if margin > best_margin:
			best_margin = margin
			best = Vector3(candidate.x, 0.0, candidate.z)
	return best


func _too_close_to_reserved(candidate: Vector3) -> bool:
	var clearance_sq := SPAWN_CLEARANCE * SPAWN_CLEARANCE
	for used in _reserved_spots:
		if used.distance_squared_to(candidate) < clearance_sq:
			return true
	return false


## Lifts every gate in the room. Kept separate from Room._set_cleared() so a
## revisit can open the doors without re-emitting `cleared` (which would count
## the room twice and could end a boss floor a second time).
func open_doors() -> void:
	for block in door_blocks:
		if is_instance_valid(block):
			block.queue_free()
	door_blocks.clear()
