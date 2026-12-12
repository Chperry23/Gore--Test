class_name GunAssembler
extends RefCounted
## Builds the gun that is in the player's hands from the same placements that
## are on the print bed.
##
## Canonical assembly space follows the grid: +X is forward, +Y is up, +Z is
## right, one unit is one metre, and the build's grid centre is the origin. Each
## visual is fitted inside its footprint and the 5 cm print depth, so a part
## cannot drift off the cells that produced it.
##
## [method assemble] can return that real-world assembly ([code]view_space[/code]
## false, used by the editor) or the normalised held-gun space (origin at the
## firing hand, forward -Z, 0.22-0.52 m long). Both consume the same placements
## and anchors; only the final presentation transform differs.

const GunMaterialContract := preload("res://game/player/gun_material_contract.gd")
const CELL_M := BuildDef.CELL_M
const MIN_VIEW_LENGTH := 0.22
## Raised from 0.52 so a fully dressed build is not shrunk to pistol size in the
## hands. A 20-cell rifle prints at 1.00 m and now presents at 0.85 m (85% of
## its printed size) instead of compressing to 0.60 m, which made the gloves and
## the receiver look toy-scaled against each other.
const MAX_VIEW_LENGTH := 0.85

## The viewmodel's existing scale band. A real build can be longer than 0.52 m
## on a 24-cell bed, so the whole assembly is scaled as one rigid object.
static func assemble(build: BuildDef, catalog: Array[PartDef],
		filaments: Array[FilamentDef] = [], options := {}) -> Node3D:
	var holder := Node3D.new()
	holder.name = "GunAssembly"
	if build == null:
		return holder
	var view_space := bool(options.get("view_space", true))
	# Diagnostic only: reproduce the pre-fix seat order (offset baked in before the
	# sockets are measured) so a harness can compare the two rendered positions.
	var legacy_offsets := bool(options.get("offset_before_seat", false))
	var map := BuildValidator.catalog_map(catalog)
	var model := Node3D.new()
	model.name = "Model"
	holder.add_child(model)

	var slots: Array[Node3D] = []
	var boxes: Array[AABB] = []
	var classes: Array[int] = []
	var part_defs: Array[PartDef] = []
	var assembly_box := AABB()
	var has_assembly_box := false
	var grid_low := INF
	var grid_high := -INF
	for index in build.placements.size():
		var part: PartDef = map.get(build.part_id_at(index), null)
		if part == null:
			continue
		var footprint := Vector2i(maxi(1, part.footprint.x), maxi(1, part.footprint.y))
		var cell := build.cell_at(index)
		grid_low = minf(grid_low, cell.x * CELL_M)
		grid_high = maxf(grid_high, (cell.x + footprint.x) * CELL_M)
		var slot := Node3D.new()
		slot.name = "%02d_%s" % [index, part.id]
		slot.position = Vector3(
			(cell.x + footprint.x * 0.5 - build.grid_width * 0.5) * CELL_M,
			(cell.y + footprint.y * 0.5 - build.grid_height * 0.5) * CELL_M,
			0.0)
		# Mirrorability is a property of the part, not only of the bench toggle.
		# A hand-authored preset or future data path must not flip an asymmetric
		# grip or sight; BuildValidator reports that case too.
		var mirrored := build.mirrored_at(index) and part.mirrorable
		slot.set_meta(&"part_id", part.id)
		slot.set_meta(&"placement_index", index)
		slot.set_meta(&"mirrored", mirrored)
		slot.set_meta(&"internal", part.internal)
		# C-05: mirror is a depth-side choice. Flipping X would move the part
		# front-to-back on the grid; a Z reflection keeps its cell footprint and
		# only turns its mount side around.
		if mirrored:
			slot.scale = Vector3(1.0, 1.0, -1.0)
		# The authored nudge is held back until the sockets have been resolved:
		# the seat and its cell confinement must see the neutral mesh, or a depth
		# nudge is partly eaten by the clamp that produced the seat.
		var visual := _make_visual(part, _filament_for(build.filament_at(index), filaments),
				legacy_offsets)
		slot.add_child(visual)
		model.add_child(slot)
		var box := GunFit.visual_bounds(slot)
		slots.append(slot)
		boxes.append(box)
		classes.append(part.part_class)
		part_defs.append(part)
		if box.size != Vector3.ZERO:
			assembly_box = assembly_box.merge(box) if has_assembly_box else box
			has_assembly_box = true

	# Sockets are resolved after placement: the grid says which parts may touch,
	# the mounts decide how they sit. Without this pass every authored part kept
	# its own origin, so a receiver socket 27 mm below the bore left a step.
	GunMounts.snap_mounts(slots, boxes, part_defs, BuildValidator.bond_graph(build, catalog), build)
	# Now that every slot has been seated, the nudge moves the mesh inside it.
	# Nothing downstream recomputes sockets from this, so the number the rig saves
	# is the number the gun shows.
	for i in slots.size():
		var nudge: Vector3 = part_defs[i].visual_offset
		if not legacy_offsets and nudge != Vector3.ZERO:
			var wrapper := slots[i].get_child(0) as Node3D
			if wrapper != null:
				wrapper.position += nudge
		# Every box is re-measured, not only the nudged ones: framing, muzzles and
		# anchors all read these, and a stale box would place the held gun wrong.
		boxes[i] = GunFit.visual_bounds(slots[i])
	assembly_box = AABB()
	has_assembly_box = false
	for box in boxes:
		if box.size != Vector3.ZERO:
			assembly_box = assembly_box.merge(box) if has_assembly_box else box
			has_assembly_box = true
	if not has_assembly_box:
		assembly_box = AABB(Vector3(-0.1, -0.05, -0.025), Vector3(0.2, 0.1, 0.05))
	var local_muzzles := _barrel_muzzles(slots, boxes, part_defs)
	var anchors := _anchors(assembly_box, boxes, classes)
	var real_length := maxf(0.001, assembly_box.size.x)
	# The fit margin makes the rendered mesh slightly shorter than the cells it
	# owns. Use the occupied cell span for the viewmodel target, so the 6-cell
	# starter reads at its real 30 cm instead of shrinking to the mesh AABB.
	var grid_span := maxf(0.0, grid_high - grid_low) if grid_low != INF else 0.0

	if view_space:
		var factor := 1.0
		if real_length > 0.0001:
			var target := clampf(grid_span, MIN_VIEW_LENGTH, MAX_VIEW_LENGTH)
			if target <= 0.0001:
				target = clampf(real_length, MIN_VIEW_LENGTH, MAX_VIEW_LENGTH)
			factor = target / real_length
		holder.set_meta(&"view_scale", factor)
		var rotation := Basis(Vector3.UP, PI * 0.5)
		var model_basis := rotation.scaled(Vector3.ONE * factor)
		# The firing hand is the holder origin. Subtract the grip after the
		# rotation and scale, so the metadata and the rendered mesh agree.
		model.transform = Transform3D(model_basis, -(rotation * anchors["grip"]) * factor)
		var grip: Vector3 = anchors["grip"]
		holder.set_meta(&"grip", Vector3.ZERO)
		holder.set_meta(&"muzzle", rotation * (anchors["muzzle"] - grip) * factor)
		holder.set_meta(&"muzzles", _to_holder_space(local_muzzles, model.transform))
		var primary: Dictionary = local_muzzles[0] if not local_muzzles.is_empty() else {}
		if not primary.is_empty():
			holder.set_meta(&"muzzle", model.transform * Vector3(primary["position"]))
		holder.set_meta(&"foregrip", rotation * (anchors["foregrip"] - grip) * factor)
		holder.set_meta(&"support", rotation * (anchors["support"] - grip) * factor)
		holder.set_meta(&"support_style", anchors["support_style"])
		holder.set_meta(&"trigger", rotation * (anchors["trigger"] - grip) * factor)
		holder.set_meta(&"length_m", real_length)
		holder.set_meta(&"grid_length", grid_span)
		holder.set_meta(&"view_length", real_length * factor)
	else:
		# Editor preview: keep real metres and grid orientation so the parts sit
		# over their own 5 cm cells. The caller centres this at the bed.
		holder.set_meta(&"muzzles", local_muzzles)
		holder.set_meta(&"grip", anchors["grip"])
		holder.set_meta(&"muzzle", anchors["muzzle"])
		holder.set_meta(&"foregrip", anchors["foregrip"])
		holder.set_meta(&"support", anchors["support"])
		holder.set_meta(&"support_style", anchors["support_style"])
		holder.set_meta(&"trigger", anchors["trigger"])
		holder.set_meta(&"length_m", real_length)
		holder.set_meta(&"grid_length", grid_span)
		holder.set_meta(&"view_length", real_length)

	holder.set_meta(&"placements", slots)
	holder.set_meta(&"assembly_bounds", assembly_box)
	# Every printed gun is moving geometry. It receives SDFGI but never injects
	# into it; the tactical lamp is a moving light and keeps only its direct beam.
	GIContract.disable_dynamic(holder)
	GIContract.configure_dynamic_lights(holder, true)
	# The flashlight wrapper owns a real SpotLight3D. It belongs on the held gun,
	# not in the bench or the editor preview where it would floodlight the room.
	if not view_space:
		_set_lights_enabled(holder, false)
	return holder


## Muzzle of every barrel, in model space, plus the part identity the weapon
## needs to give each one its own cost and projectile.
static func _barrel_muzzles(slots: Array[Node3D], boxes: Array[AABB],
		parts: Array[PartDef]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in slots.size():
		var part := parts[i]
		if part == null or part.part_class != PartDef.PartClass.BARREL:
			continue
		var mounts := GunMounts.derived_mounts(slots[i], part, boxes[i])
		var point := Vector3.ZERO
		for mount in mounts:
			if mount.id == &"front":
				point = mount.position
				break
		# The socket ring is a join datum, not the mouth: the rendered tip is the
		# actual place a projectile and its flash belong.
		point.x = boxes[i].end.x
		out.append({
			"position": point,
			"forward": Vector3.RIGHT,
			"part_id": part.id,
			"placement_index": int(slots[i].get_meta(&"placement_index", -1)),
			"ammo_cost": part.ammo_cost,
			"launcher": part.launcher,
		})
	return out


static func _to_holder_space(entries: Array[Dictionary], xform: Transform3D) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in entries:
		var copy := entry.duplicate()
		copy["position"] = xform * Vector3(entry["position"])
		copy["forward"] = (xform.basis * Vector3(entry.get("forward", Vector3.RIGHT))).normalized()
		out.append(copy)
	return out


## The measurement every tool and the smoke suite call. The implementation is
## [GunFit.visual_bounds]; this name stays as the compatibility alias because
## dozens of call sites measure a gun through the assembler.
static func visual_bounds(node: Node, parent_xform := Transform3D.IDENTITY,
		skip: Node = null) -> AABB:
	return GunFit.visual_bounds(node, parent_xform, skip)


static func placement_nodes(holder: Node) -> Array:
	return holder.get_meta(&"placements", [])


static func _make_visual(part: PartDef, filament: FilamentDef,
		apply_offset := true) -> Node3D:
	var visual: Node3D = null
	if part.visual_scene != null:
		var instance := part.visual_scene.instantiate()
		if instance is Node3D:
			visual = instance as Node3D
		else:
			instance.free()
	if visual == null:
		visual = _blockout(part, filament)
	GunFit.fit_visual(visual, part, -1.0, apply_offset)
	# Give every mesh an explicit material contract before it enters the tree.
	# This is independent of the optional filament tint and of the renderer.
	# prepare() also folds imported greys (Quaternius, polygonal pack) into the
	# three project materials, so a mixed build shares one material language.
	GunMaterialContract.prepare(visual)
	# A pack wrapper carries one flat imported surface. Put it on the shared
	# printed-gun palette before the filament tint so scopes, sights and muzzle
	# devices do not read as a different material family.
	apply_visual_material(visual, part.visual_material)
	_tint_visual(visual, filament)
	return visual


## Applies [param material] to the imported "Model" subtree, leaving authored
## joint collars and grid-native detail on their own palette. Public because the
## calibration scene uses the same contract.
static func apply_visual_material(node: Node, material: Material) -> void:
	if material == null:
		return
	var target: Node = node.get_node_or_null("Model")
	_assign_material(target if target != null else node, material)


static func _assign_material(node: Node, material: Material) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		(node as MeshInstance3D).material_override = material
	for child in node.get_children():
		_assign_material(child, material)


## Public wrapper for the overlays. The bench builds in held-gun space so its
## framing matches the gun in the player's hands, but a preview must never
## floodlight the room with the mounted lamp.
static func set_lights_enabled(node: Node, enabled: bool) -> void:
	_set_lights_enabled(node, enabled)


static func _set_lights_enabled(node: Node, enabled: bool) -> void:
	if node is Light3D:
		(node as Light3D).visible = enabled
	for child in node.get_children():
		_set_lights_enabled(child, enabled)


static func _blockout(part: PartDef, filament: FilamentDef) -> Node3D:
	var mesh := BoxMesh.new()
	var footprint := Vector2i(maxi(1, part.footprint.x), maxi(1, part.footprint.y))
	mesh.size = Vector3(
		footprint.x * CELL_M * GunFit.FIT_MARGIN,
		footprint.y * CELL_M * GunFit.FIT_MARGIN,
		GunFit.part_depth(part) * GunFit.FIT_MARGIN * 0.55)
	var material := StandardMaterial3D.new()
	material.albedo_color = PartColors.of(part.part_class)
	if filament != null:
		material.albedo_color = material.albedo_color.lerp(filament.tint, 0.35)
	material.metallic = 0.12
	material.roughness = 0.78
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.name = "Blockout"
	instance.mesh = mesh
	return instance


static func _filament_for(id: StringName, filaments: Array[FilamentDef]) -> FilamentDef:
	if id == &"":
		return null
	for filament in filaments:
		if filament != null and filament.id == id:
			return filament
	return null


## A printed frame is the filament colour; the pack's warm accent surfaces stay
## as trim. Caching the duplicated material keeps one assembly to a handful of
## surface resources instead of one copy per mesh instance.
static func _tint_visual(node: Node, filament: FilamentDef) -> void:
	if filament == null:
		return
	var cache := {}
	_tint_recursive(node, filament, cache)


static func _tint_recursive(node: Node, filament: FilamentDef, cache: Dictionary) -> void:
	if node is MeshInstance3D:
		var instance := node as MeshInstance3D
		var mesh := instance.mesh
		if mesh != null:
			var override := instance.material_override
			if override is StandardMaterial3D:
				instance.material_override = _tinted_material(override, filament, cache)
			else:
				for surface in mesh.get_surface_count():
					var source := mesh.surface_get_material(surface)
					if source is StandardMaterial3D:
						instance.set_surface_override_material(surface,
							_tinted_material(source, filament, cache))
					elif source == null:
						# Defensive: a source surface can be null. Give it the same
						# printed fallback instead of leaving a null slot for the
						# renderer to reject.
						instance.set_surface_override_material(surface,
							_fallback_material(filament, cache))
	for child in node.get_children():
		_tint_recursive(child, filament, cache)


static func _tinted_material(source: StandardMaterial3D, filament: FilamentDef,
		cache: Dictionary) -> StandardMaterial3D:
	if cache.has(source):
		return cache[source]
	# Authored glow (the tactical light's lens) is not printed plastic. Tinting
	# it would both move its colour off the palette and drop the emission flags,
	# because duplicate() does not carry StandardMaterial3D's emission block.
	if source.emission_enabled and source.emission_energy_multiplier > 0.0:
		cache[source] = source
		return source
	var copy := source.duplicate() as StandardMaterial3D
	var base := source.albedo_color
	if not _is_accent(base):
		# Preserve the pack's light/dark material split. A plain linear tint
		# lifted dark gunmetal into the same mid-grey as the upper receiver;
		# the power curve keeps the lower/grip/stock visibly darker under the
		# bright viewmodel and bench lights.
		copy.albedo_color = tinted_color(base, filament)
		copy.metallic = minf(source.metallic, 0.22)
		copy.roughness = maxf(source.roughness, 0.6)
	cache[source] = copy
	return copy


## Palette-level tint function used by the assembler and by the regression gate.
## Orange accents keep their authored colour; every other surface keeps a
## source-luminance-weighted portion of the filament tint.
static func tinted_color(base: Color, filament: FilamentDef) -> Color:
	if filament == null or _is_accent(base):
		return base
	var shade := clampf(base.get_luminance(), 0.03, 0.95)
	var tint := filament.tint * (0.14 + 0.95 * pow(shade, 1.05))
	tint.a = 1.0
	return tint


static func _fallback_material(filament: FilamentDef, cache: Dictionary) -> StandardMaterial3D:
	var key := &"__fallback"
	if cache.has(key):
		return cache[key]
	var material := StandardMaterial3D.new()
	var tint := filament.tint if filament != null else Color(0.52, 0.55, 0.6)
	material.albedo_color = tint * 0.82
	material.metallic = 0.16
	material.roughness = 0.72
	cache[key] = material
	return material


static func _is_accent(color: Color) -> bool:
	return color.s > 0.35 and color.v > 0.35 and (color.h < 0.16 or color.h > 0.88)


static func _anchors(assembly_box: AABB, boxes: Array[AABB],
		classes: Array[int]) -> Dictionary:
	var muzzle_box: AABB
	var barrel_box: AABB
	var handguard_box: AABB
	var receiver_box: AABB
	## Grips are kept apart instead of merged: the rearmost one is the pistol
	## grip the firing hand holds, any grip forward of the receiver is a foregrip
	## the support hand wraps. One merged box put the shooting hand between them.
	var grip_boxes: Array[AABB] = []
	var has_muzzle := false
	var has_barrel := false
	var has_handguard := false
	var has_receiver := false
	for index in boxes.size():
		var box := boxes[index]
		if box.size == Vector3.ZERO:
			continue
		if classes[index] == PartDef.PartClass.MUZZLE:
			muzzle_box = box if not has_muzzle else muzzle_box.merge(box)
			has_muzzle = true
		elif classes[index] == PartDef.PartClass.BARREL:
			barrel_box = box if not has_barrel else barrel_box.merge(box)
			has_barrel = true
		elif classes[index] == PartDef.PartClass.GRIP:
			grip_boxes.append(box)
		elif classes[index] == PartDef.PartClass.HANDGUARD:
			handguard_box = box if not has_handguard else handguard_box.merge(box)
			has_handguard = true
		elif classes[index] == PartDef.PartClass.RECEIVER:
			receiver_box = box if not has_receiver else receiver_box.merge(box)
			has_receiver = true

	var firing_grip := AABB()
	var has_firing_grip := false
	var fore_grip := AABB()
	var has_fore_grip := false
	for box in grip_boxes:
		if box.size == Vector3.ZERO:
			continue
		var forward := has_receiver and box.get_center().x > receiver_box.end.x - 0.001
		if forward:
			fore_grip = box if not has_fore_grip else fore_grip.merge(box)
			has_fore_grip = true
		else:
			firing_grip = box if not has_firing_grip else firing_grip.merge(box)
			has_firing_grip = true

	var muzzle := Vector3(assembly_box.end.x, assembly_box.get_center().y, 0.0)
	var muzzle_source := muzzle_box if has_muzzle else barrel_box
	if has_muzzle or has_barrel:
		muzzle = Vector3(muzzle_source.end.x, muzzle_source.get_center().y,
			muzzle_source.get_center().z)

	var grip := Vector3(assembly_box.position.x + assembly_box.size.x * 0.22,
		assembly_box.position.y + assembly_box.size.y * 0.28, 0.0)
	if has_firing_grip:
		grip = Vector3(firing_grip.get_center().x,
			firing_grip.position.y + firing_grip.size.y * 0.45,
			firing_grip.get_center().z)
	elif has_receiver:
		grip = Vector3(receiver_box.position.x + receiver_box.size.x * 0.22,
			receiver_box.position.y + receiver_box.size.y * 0.3,
			receiver_box.get_center().z)

	var foregrip := Vector3(assembly_box.position.x + assembly_box.size.x * 0.6,
		assembly_box.position.y + assembly_box.size.y * 0.4, 0.0)
	if has_fore_grip:
		# The support hand belongs on the grip the player actually bolted on.
		foregrip = fore_grip.get_center()
	elif has_handguard:
		foregrip = handguard_box.get_center()
	elif has_barrel:
		# Support the barrel at its receiver-side root, not halfway down it. A
		# glove is wider than a 5 cm barrel; anchoring it mid-barrel hides the
		# muzzle the player is supposed to be reading.
		foregrip = Vector3(barrel_box.position.x + barrel_box.size.x * 0.14,
			barrel_box.position.y + barrel_box.size.y * 0.25, barrel_box.get_center().z)

	# The support hand belongs on the underside of the fore-end, not at its
	# centreline. The old anchor sat on the barrel axis, so the glove was either
	# buried in the receiver or hidden behind the gun.
	var support := Vector3(assembly_box.position.x + assembly_box.size.x * 0.55,
		assembly_box.get_center().y, assembly_box.get_center().z)
	var support_style := "receiver"
	if has_fore_grip:
		support = Vector3(fore_grip.get_center().x,
			fore_grip.position.y - 0.02, fore_grip.get_center().z)
		support_style = "foregrip"
	elif has_handguard:
		# Drop the anchor clear of the handguard's lower face. The support glove
		# is ~9 cm tall; anchoring it on the face buries the fingers inside the
		# rail and leaves the gun looking remote-controlled.
		support = Vector3(handguard_box.get_center().x,
			handguard_box.position.y - 0.055, handguard_box.get_center().z)
		support_style = "handguard"
	elif has_barrel:
		support = Vector3(barrel_box.position.x + minf(0.045, barrel_box.size.x * 0.4),
			barrel_box.position.y - 0.05, barrel_box.get_center().z)
		support_style = "barrel"

	var trigger := Vector3(assembly_box.position.x + assembly_box.size.x * 0.34,
		assembly_box.position.y + assembly_box.size.y * 0.3, 0.0)
	if has_receiver:
		trigger = Vector3(receiver_box.position.x + receiver_box.size.x * 0.55,
			receiver_box.position.y + receiver_box.size.y * 0.22,
			receiver_box.get_center().z)

	return {
		"muzzle": _clamp_to_box(muzzle, assembly_box),
		"grip": _clamp_to_box(grip, assembly_box),
		"foregrip": _clamp_to_box(foregrip, assembly_box),
		"support": _clamp_to_box(support, assembly_box),
		"support_style": support_style,
		"trigger": _clamp_to_box(trigger, assembly_box),
	}


static func _clamp_to_box(point: Vector3, box: AABB) -> Vector3:
	return Vector3(
		clampf(point.x, box.position.x, box.end.x),
		clampf(point.y, box.position.y, box.end.y),
		clampf(point.z, box.position.z, box.end.z))
