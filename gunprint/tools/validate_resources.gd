extends SceneTree
## Headless verification for the scaffold. Exit code 0 means everything passed.
##
##   godot --headless --path . -s res://tools/validate_resources.gd
##
## Checks, in order:
##  1. every PartDef / FilamentDef / BlueprintDef / LootTableDef / RoomDef on
##     disk passes its own validate()
##  2. no duplicate part ids
##  3. the saved preset loads back from disk and validates with zero errors
##  4. a deliberately broken build is caught (the validator is not a no-op)
##  5. the floorplan generator produces legal floors for 200 seeds

var failures := 0
var checks := 0
const GunTestFixtures := preload("res://tools/gun_test_fixtures.gd")
const GunMaterialContract := preload("res://game/player/gun_material_contract.gd")


func _initialize() -> void:
	print("=== Gunprint scaffold verification ===")
	print("engine: %s" % Engine.get_version_info()["string"])
	print("renderer requested: %s" % ProjectSettings.get_setting("rendering/renderer/rendering_method"))
	print("physics: %s" % ProjectSettings.get_setting("physics/3d/physics_engine"))

	_check_parts()
	_check_part_visuals()
	_check_pack_parts()
	_check_gun_assembler()
	_check_editor_preview()
	_check_calibration_controls()
	_check_filaments()
	_check_shared_palette()
	_check_blueprints()
	_check_loot()
	_check_sidearms()
	_check_weapon_tuning()
	_check_run_tuning()
	_check_room_tuning()
	_check_room_templates()
	_check_enemies()
	_check_ascension_tuning()
	_check_preset()
	_check_ui_assets()
	_check_audio()
	_check_validator_catches_errors()
	_check_muzzle_seat()
	_check_floorplan()

	print("=== %d checks, %d failures ===" % [checks, failures])
	if failures > 0:
		printerr("VERIFICATION FAILED")
	quit(0 if failures == 0 else 1)


func _expect(label: String, condition: bool, detail := "") -> void:
	checks += 1
	if condition:
		print("  PASS  %s" % label)
	else:
		failures += 1
		printerr("  FAIL  %s %s" % [label, detail])


func _load_dir(path: String) -> Array[Resource]:
	var out: Array[Resource] = []
	var dir := DirAccess.open(path)
	if dir == null:
		return out
	var names := dir.get_files()
	names.sort()
	for name in names:
		if not name.ends_with(".tres"):
			continue
		var resource := ResourceLoader.load(path + "/" + name)
		if resource == null:
			failures += 1
			printerr("  FAIL  load %s/%s" % [path, name])
			continue
		out.append(resource)
		print("  loaded %s/%s -> %s" % [path, name, resource.get_class()])
	return out


func _check_parts() -> void:
	print("\n-- parts --")
	var parts := _load_dir("res://data/parts")
	_expect("at least 15 part resources on disk", parts.size() >= 15, "(got %d)" % parts.size())
	var classes := {}
	for resource in parts:
		if resource is PartDef:
			classes[(resource as PartDef).part_class] = true
	_expect("every buildable class is represented", classes.size() >= 9, "(%d classes)" % classes.size())
	var seen := {}
	var handguard_extensions := 0
	var mirror_exceptions := 0
	var mirror_defaults := 0
	var has_light := false
	var has_suppressed := false
	for resource in parts:
		var part := resource as PartDef
		if part == null:
			_expect("resource is a PartDef", false, resource.resource_path)
			continue
		if part.grid_extension.x >= 20 and part.grid_extension.y >= 8:
			handguard_extensions += 1
		if not part.mirrorable:
			mirror_exceptions += 1
		else:
			mirror_defaults += 1
		if part.part_class == PartDef.PartClass.LIGHT:
			has_light = true
		if part.suppressed:
			has_suppressed = true
		var errors := part.validate()
		_expect("PartDef %s valid" % part.id, errors.is_empty(), str(errors))
		_expect("PartDef %s id unique" % part.id, not seen.has(part.id), "(duplicate)")
		seen[part.id] = true
		print("        %s [%s] %dx%d cells=%d caliber=%s mirror=%s" % [
			part.id, PartDef.PartClass.keys()[part.part_class],
			part.footprint.x, part.footprint.y, part.cell_area(), part.caliber, part.mirrorable])
	_expect("C-03 handguard extends the bed to 20x8", handguard_extensions >= 1)
	_expect("C-05 asymmetric parts can opt out of mirroring", mirror_exceptions >= 2)
	_expect("C-05 mirroring is the default for most parts",
		mirror_defaults > mirror_exceptions, "(%d default, %d opt-out)" % [mirror_defaults, mirror_exceptions])
	_expect("a LIGHT part is authored", has_light)
	_expect("a suppressed MUZZLE part is authored", has_suppressed)


## Every part must have a visual contract, and the wrapper must actually
## instantiate into geometry. A missing scene is allowed in code as a blockout
## fallback, but shipping a part without one is an art regression.
func _check_part_visuals() -> void:
	print("\n-- part visuals --")
	var missing := PackedStringArray()
	var broken := PackedStringArray()
	var bad_scale := PackedStringArray()
	var outside := PackedStringArray()
	for part in _catalog():
		if part.visual_scene == null:
			missing.append(String(part.id))
			continue
		if part.visual_scale.x <= 0.0 or part.visual_scale.y <= 0.0 or part.visual_scale.z <= 0.0:
			bad_scale.append(String(part.id))
		var instance := part.visual_scene.instantiate()
		if not instance is Node3D:
			broken.append(String(part.id))
			instance.free()
			continue
		var box := GunAssembler.visual_bounds(instance)
		if box.size == Vector3.ZERO:
			broken.append(String(part.id))
		else:
			# visual_scale and visual_offset are applied after the fit. Check the
			# final fitted AABB, not just the raw wrapper, so an oversized offset
			# cannot ship a part that hangs outside its cell.
			GunFit.fit_visual(instance as Node3D, part)
			var fitted := GunAssembler.visual_bounds(instance)
			# Depth is the part's declared print envelope, not the bed's default:
			# a rotated drum is 84 mm deep and says so on its PartDef.
			var half := Vector3(part.footprint.x * BuildDef.CELL_M,
				part.footprint.y * BuildDef.CELL_M, GunFit.part_depth(part)) * 0.5
			# Authored overhangs are declared per part: a handguard wraps the
			# barrel row under it, an optic mount bridges to the rail, a stock's
			# buttpad reaches back. Everything else stays inside its cells.
			var low := Vector3(-half.x - part.overhang_back_m, -half.y - part.overhang_down_m, -half.z)
			# overhang_up_m is the mirror of overhang_down_m and is honoured by
			# GunMounts.confine_to_cells and the anatomy probe; leaving it out here
			# failed every magazine whose feed lips seat up into the receiver.
			var high := Vector3(half.x + part.overhang_forward_m, half.y + part.overhang_up_m, half.z)
			var slack := 0.0015
			if fitted.position.x < low.x - slack or fitted.position.y < low.y - slack \
					or fitted.position.z < low.z - slack or fitted.end.x > high.x + slack \
					or fitted.end.y > high.y + slack or fitted.end.z > high.z + slack:
				outside.append("%s %s..%s outside %s..%s" % [part.id, str(fitted.position), str(fitted.end), str(low), str(high)])
		instance.free()
	_expect("every part has a visual wrapper", missing.is_empty(), str(missing))
	_expect("every part wrapper contains mesh geometry", broken.is_empty(), str(broken))
	_expect("every visual scale is positive", bad_scale.is_empty(), str(bad_scale))
	_expect("every fitted wrapper stays inside its footprint", outside.is_empty(), str(outside))
	# Mounts are authored data, not a class-default invented at render time. The
	# assembler still has a fallback for old resources, but shipping content must
	# carry the sockets the docs and the bench hint talk about.
	var socket_classes := [
		PartDef.PartClass.RECEIVER, PartDef.PartClass.BARREL,
		PartDef.PartClass.HANDGUARD, PartDef.PartClass.FEED,
		PartDef.PartClass.STOCK, PartDef.PartClass.GRIP,
		PartDef.PartClass.MUZZLE, PartDef.PartClass.OPTIC,
		PartDef.PartClass.LIGHT,
	]
	var unmounted := PackedStringArray()
	for part in _catalog():
		if part.part_class in socket_classes and part.mounts.is_empty():
			unmounted.append(String(part.id))
	_expect("every structural part authors its sockets", unmounted.is_empty(), str(unmounted))


## What the approved polygonal intake promises, checked against disk: the 15
## meshes, the CC-BY-SA text, the manifest wording, and every attachment's
## footprint, class, stat deltas, measured triangle budget and joint hardware.
## Keyed by part id; "mount" is the authored join the wrapper must carry.
const PACK_ATTACHMENTS := {
	"muzzle_comp_pack": {
		"mesh": "compensator_1", "part_class": PartDef.PartClass.MUZZLE,
		"footprint": Vector2i(1, 1), "connect_faces": PartDef.LEFT,
		"mass_kg": 0.09, "tris": 556, "mount": "ThreadCollar",
		"stat_mods": {"recoil": -0.03, "spread": -0.10, "handling": -0.02},
		"suppressed": false,
	},
	"silencer_pack": {
		"mesh": "silencer_1", "part_class": PartDef.PartClass.MUZZLE,
		"footprint": Vector2i(2, 1), "connect_faces": PartDef.LEFT,
		"mass_kg": 0.28, "tris": 252, "mount": "ThreadCollar",
		"stat_mods": {"recoil": -0.015, "spread": -0.08, "handling": -0.12},
		"suppressed": true,
	},
	"grip_vertical_pack": {
		"mesh": "grip_1", "part_class": PartDef.PartClass.GRIP,
		"footprint": Vector2i(1, 2), "connect_faces": PartDef.UP,
		"mass_kg": 0.12, "tris": 256, "mount": "RailBlock",
		"stat_mods": {"handling": 0.10, "recoil": -0.015},
		"suppressed": false,
	},
	"light_tactical": {
		"mesh": "flashlight_1", "part_class": PartDef.PartClass.LIGHT,
		"footprint": Vector2i(2, 1), "connect_faces": PartDef.UP,
		"mass_kg": 0.14, "tris": 672, "mount": "RailBlock",
		"stat_mods": {"handling": 0.02},
		"suppressed": false,
	},
	"scope_pack_1": {
		"mesh": "scope_1", "part_class": PartDef.PartClass.OPTIC,
		"footprint": Vector2i(4, 1), "connect_faces": PartDef.DOWN,
		"mass_kg": 0.32, "tris": 792, "mount": "RailClamp",
		"stat_mods": {"spread": -0.55, "handling": -0.04},
		"suppressed": false,
	},
	"scope_pack_4": {
		"mesh": "scope_4", "part_class": PartDef.PartClass.OPTIC,
		"footprint": Vector2i(3, 2), "connect_faces": PartDef.DOWN,
		"mass_kg": 0.52, "tris": 1226, "mount": "RailClamp",
		"stat_mods": {"spread": -0.70, "handling": -0.08},
		"suppressed": false,
	},
	"sight_pack_1": {
		"mesh": "sight_1", "part_class": PartDef.PartClass.OPTIC,
		"footprint": Vector2i(1, 1), "connect_faces": PartDef.DOWN,
		"mass_kg": 0.05, "tris": 526, "mount": "RailClamp",
		"stat_mods": {"spread": -0.28},
		"suppressed": false,
	},
	"sight_pack_2": {
		"mesh": "sight_2", "part_class": PartDef.PartClass.OPTIC,
		"footprint": Vector2i(1, 1), "connect_faces": PartDef.DOWN,
		"mass_kg": 0.07, "tris": 874, "mount": "RailClamp",
		"stat_mods": {"spread": -0.38},
		"suppressed": false,
	},
	"sight_pack_3": {
		"mesh": "sight_3", "part_class": PartDef.PartClass.OPTIC,
		"footprint": Vector2i(1, 1), "connect_faces": PartDef.DOWN,
		"mass_kg": 0.06, "tris": 832, "mount": "RailClamp",
		"stat_mods": {"spread": -0.32},
		"suppressed": false,
	},
}


func _check_pack_parts() -> void:
	print("\n-- polygonal pack --")
	var meshes := _files_under("res://assets/guns/polygonal", ".glb")
	_expect("the pack ships exactly the 15 planned meshes", meshes.size() == 15,
		"(%d: %s)" % [meshes.size(), str(meshes)])
	var licence := FileAccess.get_file_as_string(
		"res://assets/guns/polygonal/LICENCE-CC-BY-SA-3.0.txt")
	_expect("the unmodified CC-BY-SA 3.0 text ships beside the meshes",
		licence.length() > 1000 and licence.to_lower().contains("attribution-sharealike"),
		"(%d chars)" % licence.length())
	var readme := FileAccess.get_file_as_string("res://assets/guns/polygonal/README.md")
	var undocumented := PackedStringArray()
	for path in meshes:
		var stem := path.get_file().get_basename()
		if not readme.contains(stem):
			undocumented.append(path)
	_expect("the pack README documents every shipped mesh", undocumented.is_empty(),
		str(undocumented))
	var manifest := FileAccess.get_file_as_string("res://THIRD-PARTY.md")
	_expect("THIRD-PARTY.md credits Aligned Games and CC-BY-SA 3.0",
		manifest.contains("Aligned Games") and manifest.contains("CC-BY-SA 3.0"))
	var excluded_at := manifest.find("## Deliberately excluded")
	var excluded := manifest.substr(excluded_at) if excluded_at >= 0 else ""
	_expect("the pack is shipped, not listed as deliberately excluded",
		not excluded.to_lower().contains("polygonal"))

	for id in PACK_ATTACHMENTS:
		_check_pack_attachment(id, PACK_ATTACHMENTS[id])
	_check_rail_continuity()
	_check_lamp_face()
	_check_material_language()
	_check_joint_continuity()
	_check_viewmodel_ratio()


## The lamp's lens and SpotLight3D were re-authored from the pack's decimetre
## coordinates into metres with the model. If they drift, the visible lens and
## the throw of the light separate from the housing.
func _check_lamp_face() -> void:
	var part := load("res://data/parts/light_tactical.tres") as PartDef
	if part == null or part.visual_scene == null:
		_expect("light_tactical loads for the lamp check", false)
		return
	var root := part.visual_scene.instantiate() as Node3D
	var lens := root.find_child("Lens", true, false) as MeshInstance3D
	var lamp := root.find_child("Lamp", true, false) as SpotLight3D
	GunFit.fit_visual(root, part)
	var front := GunAssembler.visual_bounds(root).end.x
	var lens_box := root.transform * GunAssembler.visual_bounds(lens) if lens != null else AABB()
	_expect("the tactical light lens sits on its front face",
		lens != null and absf(lens_box.get_center().x - front) < 0.012
			and lens_box.size.y > 0.008 and lens_box.size.y < 0.045,
		"(lens %.3f, front %.3f, diameter %.0f mm)" % [
			lens_box.get_center().x, front, lens_box.size.y * 1000.0])
	_expect("the tactical light spot is mounted in the housing, aimed forward",
		lamp != null and lamp.position.x > 0.01 and absf(lamp.rotation_degrees.y + 90.0) < 1.0,
		"(x %.3f, yaw %.1f)" % [lamp.position.x if lamp != null else -1.0,
			lamp.rotation_degrees.y if lamp != null else 0.0])
	root.free()


## The shared top rail: an optic's clamp has to land on a rail that runs along
## the top face, and the receiver and handguard must both put theirs there, or a
## scoped build floats its glass above a gap.
func _check_rail_continuity() -> void:
	for id in ["receiver_basic", "handguard_long"]:
		var part := load("res://data/parts/%s.tres" % id) as PartDef
		if part == null or part.visual_scene == null:
			_expect("%s loads for the rail check" % id, false)
			continue
		var root := part.visual_scene.instantiate() as Node3D
		var rail := root.find_child("TopRail", true, false) as MeshInstance3D
		GunFit.fit_visual(root, part)
		var full := GunAssembler.visual_bounds(root)
		var rail_box := root.transform * GunAssembler.visual_bounds(rail) if rail != null else AABB()
		_expect("%s top rail runs along its top face" % id,
			rail != null and absf(rail_box.end.y - full.end.y) < 0.004
				and rail_box.size.x > part.footprint.x * BuildDef.CELL_M * 0.6,
			"(rail top %.3f, part top %.3f, length %.3f)" % [rail_box.end.y, full.end.y, rail_box.size.x])
		root.free()


## One attachment end to end: the .tres matches the approved numbers, the mesh
## is the planned one, its triangle count is the recorded budget, and the
## wrapper carries a dark, real-sized join at the face that meets the host.
func _check_pack_attachment(id: String, spec: Dictionary) -> void:
	var part := load("res://data/parts/%s.tres" % id) as PartDef
	_expect("pack part %s loads" % id, part != null)
	if part == null:
		return
	_expect("%s is a %s" % [id, PartDef.PartClass.keys()[spec["part_class"]]],
		part.part_class == spec["part_class"], "(got %s)" % PartDef.PartClass.keys()[part.part_class])
	_expect("%s footprint is %s" % [id, str(spec["footprint"])],
		part.footprint == spec["footprint"], "(got %s)" % str(part.footprint))
	_expect("%s mounts on the %s face" % [id, _face_name(spec["connect_faces"])],
		part.connect_faces == spec["connect_faces"], "(got %d)" % part.connect_faces)
	_expect("%s mass is %.2f kg" % [id, spec["mass_kg"]],
		is_equal_approx(part.mass_kg, spec["mass_kg"]), "(got %.3f)" % part.mass_kg)
	# The stat deltas are the plan's balance numbers; a copied part that drifts
	# silently would change every loadout that mounts it.
	var stat_errors := PackedStringArray()
	for key in spec["stat_mods"]:
		var want := float(spec["stat_mods"][key])
		var got := float(part.stat_mods.get(key, 0.0))
		if absf(want - got) > 0.0001:
			stat_errors.append("%s %.3f != %.3f" % [key, got, want])
	for key in part.stat_mods:
		if not spec["stat_mods"].has(String(key)):
			stat_errors.append("unplanned stat %s" % key)
	_expect("%s stat deltas match the plan" % id, stat_errors.is_empty(), str(stat_errors))
	_expect("%s suppression flag is %s" % [id, spec["suppressed"]],
		part.suppressed == spec["suppressed"])

	var instance := part.visual_scene.instantiate() if part.visual_scene != null else null
	_expect("%s has a visual wrapper" % id, instance is Node3D)
	if not instance is Node3D:
		if instance != null:
			instance.free()
		return
	var root := instance as Node3D
	var model := root.get_node_or_null("Model")
	_expect("%s wrapper imports the planned pack mesh" % id,
		model != null and String(model.scene_file_path).ends_with("%s.glb" % spec["mesh"]),
		"(got %s)" % (String(model.scene_file_path) if model != null else "no Model"))
	_expect("%s poly_budget is the measured %d triangles" % [id, spec["tris"]],
		part.poly_budget == spec["tris"] and _triangle_count(model) == spec["tris"],
		"(budget %d, mesh %d)" % [part.poly_budget, _triangle_count(model)])

	# The join contract: a dark collar/clamp/block on the wrapper, at the face
	# that meets the host, sized in real metres after the assembler's fit.
	var mount := root.find_child(spec["mount"], true, false) as MeshInstance3D
	_expect("%s carries its %s" % [id, spec["mount"]], mount != null)
	if mount == null or mount.mesh == null:
		root.free()
		return
	var surface := mount.mesh.surface_get_material(0)
	_expect("%s %s uses the dark joint material" % [id, spec["mount"]],
		surface != null and surface.resource_path.ends_with("gun_mat_dark.tres"),
		"(got %s)" % (surface.resource_path if surface != null else "no material"))
	GunFit.fit_visual(root, part)
	var full := GunAssembler.visual_bounds(root)
	var joint := root.transform * GunAssembler.visual_bounds(mount)
	var joint_size := joint.size
	var aligned := false
	var band := ""
	if part.part_class == PartDef.PartClass.MUZZLE:
		aligned = absf(joint.position.x - full.position.x) < 0.008
		band = "length %.0f mm" % (joint_size.x * 1000.0)
		_expect("%s collar is %.0f mm long at the barrel face" % [id, joint_size.x * 1000.0],
			aligned and joint_size.x > 0.008 and joint_size.x < 0.035
				and joint_size.y > 0.012 and joint_size.y < 0.05, "(%s)" % band)
	elif part.part_class == PartDef.PartClass.OPTIC:
		aligned = absf(joint.position.y - full.position.y) < 0.008
		_expect("%s rail clamp sits on the underside of the optic" % id,
			aligned and joint_size.y > 0.004 and joint_size.y < 0.02,
			"(offset %.3f m, height %.0f mm)" % [joint.position.y - full.position.y, joint_size.y * 1000.0])
	else:
		aligned = absf(joint.end.y - full.end.y) < 0.012
		_expect("%s rail block sits on top of the part" % id,
			aligned and joint_size.y > 0.004 and joint_size.y < 0.02,
			"(offset %.3f m, height %.0f mm)" % [joint.end.y - full.end.y, joint_size.y * 1000.0])
	root.free()


func _face_name(face: int) -> String:
	var names := PackedStringArray()
	if face & PartDef.UP:
		names.append("up")
	if face & PartDef.RIGHT:
		names.append("right")
	if face & PartDef.DOWN:
		names.append("down")
	if face & PartDef.LEFT:
		names.append("left")
	return "/".join(names) if not names.is_empty() else "none"


## Every file under [param root] with [param suffix], sorted, so asset-count
## checks do not depend on directory order.
func _files_under(root: String, suffix: String) -> PackedStringArray:
	var found := PackedStringArray()
	var dir := DirAccess.open(root)
	if dir == null:
		return found
	for name in dir.get_files():
		if name.ends_with(suffix):
			found.append(root + "/" + name)
	for name in dir.get_directories():
		found.append_array(_files_under(root + "/" + name, suffix))
	found.sort()
	return found


## Meshes only: the joint hardware ("JointCollar" etc.) is authored geometry and
## must not be counted against the imported mesh's measured budget.
func _triangle_count(node: Node) -> int:
	var total := 0
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mesh: Mesh = (node as MeshInstance3D).mesh
		for surface in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface)
			var indices = arrays[Mesh.ARRAY_INDEX]
			if indices != null and indices.size() > 0:
				total += int(indices.size() / 3)
			else:
				var vertices = arrays[Mesh.ARRAY_VERTEX]
				if vertices != null:
					total += int(vertices.size() / 3)
	for child in node.get_children():
		total += _triangle_count(child)
	return total


## One material language across packs. A build that mixes a Quaternius barrel, a
## grid-native receiver and the polygonal attachments must show only the three
## project materials, each tinted by that part's own filament. An imported grey
## surviving into the build is what makes it read as separate objects.
func _check_material_language() -> void:
	print("\n-- material language --")
	var catalog := _catalog()
	var filaments := _filaments()
	var build := BuildDef.new()
	build.grid_width = 14
	build.grid_height = 6
	build.add(&"receiver_basic", Vector2i(2, 2), false, &"pla_basic")
	build.add(&"barrel_9mm_long", Vector2i(5, 2), false, &"pla_basic")
	build.add(&"muzzle_comp_pack", Vector2i(10, 2), false, &"pla_basic")
	build.add(&"feed_9mm_mag", Vector2i(2, 0), false, &"pla_basic")
	build.add(&"grip_vertical_pack", Vector2i(3, 0), false, &"pla_basic")
	build.add(&"light_tactical", Vector2i(4, 1), false, &"pla_basic")
	build.add(&"scope_pack_1", Vector2i(2, 4), false, &"pla_basic")
	var gun := GunAssembler.assemble(build, catalog, filaments)
	var slots := GunAssembler.placement_nodes(gun)
	_expect("the mixed build assembles every placement", slots.size() == build.placements.size(),
		"(%d of %d)" % [slots.size(), build.placements.size()])
	var stray := PackedStringArray()
	var missing := PackedStringArray()
	var bodies := {}
	var emissive := 0
	for index in slots.size():
		var filament := _filament_by_id(build.filament_at(index), filaments)
		var allowed: Array[Color] = [
			GunAssembler.tinted_color(GunMaterialContract.PALETTE_BODY.albedo_color, filament),
			GunAssembler.tinted_color(GunMaterialContract.PALETTE_DARK.albedo_color, filament),
			GunAssembler.tinted_color(GunMaterialContract.PALETTE_ACCENT.albedo_color, filament),
		]
		bodies[allowed[0]] = true
		for mesh in _meshes(slots[index]):
			var material := mesh.material_override
			if material == null:
				missing.append("%s/%s" % [slots[index].name, mesh.name])
				continue
			var standard := material as StandardMaterial3D
			if standard == null:
				stray.append("%s/%s is not a StandardMaterial3D" % [slots[index].name, mesh.name])
				continue
			if standard.emission_enabled and standard.emission_energy_multiplier > 0.0:
				emissive += 1
				continue

			var matched := false
			for colour in allowed:
				if standard.albedo_color.is_equal_approx(colour):
					matched = true
			if not matched:
				stray.append("%s/%s %s" % [slots[index].name, mesh.name,
					standard.albedo_color.to_html(false)])
			var rough := standard.roughness
			if absf(rough - 0.66) > 0.002 and absf(rough - 0.8) > 0.002 and absf(rough - 0.6) > 0.002:
				stray.append("%s/%s roughness %.2f" % [slots[index].name, mesh.name, rough])
	_expect("no part mesh is left without a material", missing.is_empty(), str(missing))
	_expect("every part surface is on the project palette", stray.is_empty(), str(stray))
	_expect("the shared body colour is one value across packs", bodies.size() == 1, str(bodies.keys()))
	_expect("the tactical light keeps its one authored emissive lens", emissive == 1,
		"(%d emissive surfaces)" % emissive)
	gun.free()


## Barrel -> receiver and stock -> receiver have to read as continuous
## hardware. The barrel's dark collar must sit on its rear face and plug into
## the receiver's BarrelSocket; the stock's mount must meet StockMount. Measured
## from the shipped scene nodes in assembly space.
func _check_joint_continuity() -> void:
	print("\n-- joint continuity --")
	var catalog := _catalog()
	for id in ["barrel_9mm_short", "barrel_9mm_long", "barrel_45", "barrel_12ga"]:
		var part := load("res://data/parts/%s.tres" % id) as PartDef
		var root := part.visual_scene.instantiate() as Node3D
		var collar := root.find_child("JointCollar", true, false) as MeshInstance3D
		# A gas tube is internal plumbing: it legitimately runs past the barrel's
		# rear face into the receiver's gas key. The collar still owns the visible
		# joint, so the rear-face measurement ignores the tube.
		var gas_tube := root.find_child("GasTube", true, false)
		GunFit.fit_visual(root, part)
		var full := GunAssembler.visual_bounds(root, Transform3D.IDENTITY, gas_tube)
		var collar_box := root.transform * GunAssembler.visual_bounds(collar)
		_expect("%s collar is 20 mm of dark hardware on the rear face" % id,
			collar != null and absf(collar_box.position.x - full.position.x) < 0.004
				and collar_box.size.x > 0.016 and collar_box.size.x < 0.026,
			"(offset %.4f m, length %.1f mm)" % [collar_box.position.x - full.position.x,
				collar_box.size.x * 1000.0])
		root.free()

	var build := BuildDef.new()
	build.grid_width = 14
	build.grid_height = 6
	build.add(&"receiver_basic", Vector2i(2, 2))
	build.add(&"barrel_9mm_short", Vector2i(5, 2))
	build.add(&"stock_brace", Vector2i(0, 2))
	var gun := GunAssembler.assemble(build, catalog, [], {"view_space": false})
	var socket := AABB()
	var collar := AABB()
	var receiver_mount := AABB()
	var stock_mount := AABB()
	for slot in GunAssembler.placement_nodes(gun):
		var id := String(slot.get_meta(&"part_id", &""))
		if id == "receiver_basic":
			socket = _slot_child_box(slot, "BarrelSocket")
			receiver_mount = _slot_child_box(slot, "StockMount")
		elif id.begins_with("barrel"):
			collar = _slot_child_box(slot, "JointCollar")
		elif id.begins_with("stock"):
			stock_mount = _slot_child_box(slot, "Mount")
	_expect("the barrel collar plugs into the receiver's BarrelSocket",
		collar.has_volume() and socket.has_volume() and collar.intersects(socket),
		"(collar %.3f..%.3f, socket %.3f..%.3f)" % [collar.position.x, collar.end.x,
			socket.position.x, socket.end.x])
	_expect("the stock mount meets the receiver's rear mount",
		stock_mount.has_volume() and receiver_mount.has_volume()
			and (stock_mount.intersects(receiver_mount)
				or absf(stock_mount.end.x - receiver_mount.position.x) < 0.012),
		"(stock end %.3f, receiver rear %.3f)" % [stock_mount.end.x, receiver_mount.position.x])
	gun.free()


## The plan's headline number: the presented gun against the printed hands.
## A grip a hand can close on, palms that match it, and a gun that is not a toy
## next to them. Values are measured from the shipped scenes and constants, so
## changing an arm scale or the viewmodel grip without re-measuring fails here.
func _check_viewmodel_ratio() -> void:
	print("\n-- viewmodel ratio --")
	var weapon_scene := (load("res://scenes/entities/weapon.tscn") as PackedScene).instantiate()
	var viewmodel_scale := (weapon_scene.get_node("Viewmodel") as Node3D).scale.x
	weapon_scene.free()
	var arms := (load("res://scenes/entities/viewmodel_arms.tscn") as PackedScene).instantiate()
	var right_palm := ((arms.get_node("RightArm/RightHand/Palm") as MeshInstance3D).mesh as BoxMesh).size
	var left_palm := ((arms.get_node("LeftArm/LeftHand/Palm") as MeshInstance3D).mesh as BoxMesh).size
	arms.free()
	var right_box := right_palm * ViewmodelArms.RIGHT_ARM_SCALE * viewmodel_scale
	var left_box := left_palm * ViewmodelArms.LEFT_ARM_SCALE * viewmodel_scale

	var catalog := _catalog()
	var filaments := _filaments()
	var starter := load("res://data/builds/preset_starter.tres") as BuildDef
	var gun := GunAssembler.assemble(starter, catalog, filaments)
	var presented := float(gun.get_meta(&"view_length", 0.0)) * viewmodel_scale
	var factor := presented / maxf(0.001, float(gun.get_meta(&"length_m", 1.0))) / viewmodel_scale
	gun.free()

	var receiver_part := load("res://data/parts/receiver_basic.tres") as PartDef
	var root := receiver_part.visual_scene.instantiate() as Node3D
	GunFit.fit_visual(root, receiver_part)
	var grip := root.find_child("Grip", true, false) as MeshInstance3D
	var grip_box := (grip.mesh as BoxMesh).size
	var grip_width := grip_box.z * root.scale.z * factor * viewmodel_scale
	var grip_height := grip_box.y * root.scale.y * factor * viewmodel_scale
	root.free()
	var right_breadth := maxf(right_box.x, right_box.y)
	var left_breadth := maxf(left_box.x, left_box.y)
	print("        presented %.3f m, grip %.3f x %.3f m, palms R %.3f / L %.3f m" % [
		presented, grip_width, grip_height, right_breadth, left_breadth])
	# The fitted barrels pull the printed starter in by ~13 mm, so the 0.30 m
	# presentation scale lifts this 29 mm grip to 34 mm. The band is a human-scale
	# check (a toy grip or a plank), not a millimetre claim, so it admits the
	# fitted gun; the height and palm-ratio checks still pin the proportions.
	_expect("the printed grip is 24-35 mm across", grip_width > 0.024 and grip_width < 0.035,
		"(%.1f mm)" % (grip_width * 1000.0))
	_expect("the grip is 42-56 mm tall", grip_height > 0.042 and grip_height < 0.056,
		"(%.1f mm)" % (grip_height * 1000.0))
	_expect("the firing palm is 2.0-3.2 grips across",
		right_breadth / grip_width > 2.0 and right_breadth / grip_width < 3.2,
		"(%.2fx)" % (right_breadth / grip_width))
	_expect("the support palm is 2.0-3.2 grips across",
		left_breadth / grip_width > 2.0 and left_breadth / grip_width < 3.2,
		"(%.2fx)" % (left_breadth / grip_width))
	_expect("the starter gun is 3-8 palm lengths long",
		presented / maxf(right_box.x, right_box.z) > 3.0
			and presented / maxf(right_box.x, right_box.z) < 8.0,
		"(%.2f)" % (presented / maxf(right_box.x, right_box.z)))
	_expect("the starter gun presents 0.30-0.40 m", presented > 0.295 and presented < 0.40,
		"(%.3f m)" % presented)

	# The old 0.52 m clamp squeezed a full rifle into pistol size; the raised
	# ceiling has to actually reach the hands.
	var full := BuildDef.new()
	full.grid_width = 14
	full.grid_height = 6
	full.add(&"stock_brace", Vector2i(0, 2))
	full.add(&"receiver_basic", Vector2i(2, 2))
	full.add(&"barrel_9mm_long", Vector2i(5, 2))
	full.add(&"silencer_pack", Vector2i(10, 2))
	var long_gun := GunAssembler.assemble(full, catalog, filaments)
	var long_presented := float(long_gun.get_meta(&"view_length", 0.0)) * viewmodel_scale
	_expect("a 14-cell rifle presents at least 0.55 m, past the old 0.52 clamp",
		long_presented >= 0.55, "(%.3f m)" % long_presented)
	long_gun.free()


## A child's box in slot space: visual_bounds() is in the child's parent space,
## so every transform between the slot and that parent has to be applied.
func _slot_child_box(slot: Node, child_name: String) -> AABB:
	var node := slot.find_child(child_name, true, false) as Node3D
	if node == null or not slot is Node3D:
		return AABB()
	var xform := Transform3D.IDENTITY
	var current: Node = node.get_parent()
	while current != null and current != slot:
		if current is Node3D:
			xform = (current as Node3D).transform * xform
		current = current.get_parent()
	if current == null:
		return AABB()
	return (slot as Node3D).transform * xform * GunAssembler.visual_bounds(node)


func _meshes(node: Node) -> Array[MeshInstance3D]:
	var found: Array[MeshInstance3D] = []
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		found.append(node as MeshInstance3D)
	for child in node.get_children():
		found.append_array(_meshes(child))
	return found


func _filaments() -> Array[FilamentDef]:
	var out: Array[FilamentDef] = []
	for resource in _load_dir_quiet("res://data/filaments"):
		if resource is FilamentDef:
			out.append(resource as FilamentDef)
	return out


func _filament_by_id(id: StringName, filaments: Array[FilamentDef]) -> FilamentDef:
	for filament in filaments:
		if filament != null and filament.id == id:
			return filament
	return filaments[0] if not filaments.is_empty() else null


## The full grid-to-3D path: one visual per placement, anchors that sit on the
## assembly, the 12ga's own barrel, a depth-axis mirror and the blockout fallback.
func _check_gun_assembler() -> void:
	print("\n-- gun assembler --")
	var catalog := _catalog()
	var filaments: Array[FilamentDef] = []
	for resource in _load_dir_quiet("res://data/filaments"):
		if resource is FilamentDef:
			filaments.append(resource as FilamentDef)
	var starter := load("res://data/builds/preset_starter.tres") as BuildDef
	_expect("starter build loads for the assembler", starter != null)
	if starter == null:
		return
	var gun := GunAssembler.assemble(starter, catalog, filaments)
	var slots := GunAssembler.placement_nodes(gun)
	var bounds := GunAssembler.visual_bounds(gun)
	var muzzle: Vector3 = gun.get_meta(&"muzzle", Vector3.INF)
	var grip: Vector3 = gun.get_meta(&"grip", Vector3.INF)
	var foregrip: Vector3 = gun.get_meta(&"foregrip", Vector3.INF)
	_expect("assembler emits one visual per placement",
		slots.size() == starter.placements.size(), "(%d nodes, %d placements)" % [slots.size(), starter.placements.size()])
	var map := BuildValidator.catalog_map(catalog)
	var grid_low := INF
	var grid_high := -INF
	for index in starter.placements.size():
		var part: PartDef = map.get(starter.part_id_at(index), null)
		if part == null:
			continue
		grid_low = minf(grid_low, starter.cell_at(index).x * BuildDef.CELL_M)
		grid_high = maxf(grid_high, (starter.cell_at(index).x + part.footprint.x) * BuildDef.CELL_M)
	var expected_span := maxf(0.0, grid_high - grid_low)
	_expect("assembler follows the occupied grid span",
		is_equal_approx(float(gun.get_meta(&"view_length", 0.0)), expected_span),
		"(view %.3f, grid %.3f)" % [float(gun.get_meta(&"view_length", 0.0)), expected_span])
	_expect("muzzle anchor is at the rendered front",
		muzzle.is_finite() and absf(muzzle.z - bounds.position.z) < 0.006,
		"(muzzle %.3f, front %.3f)" % [muzzle.z, bounds.position.z])
	_expect("grip and foregrip anchors sit inside the assembly",
		grip.is_finite() and foregrip.is_finite()
			and bounds.grow(0.003).has_point(grip) and bounds.grow(0.003).has_point(foregrip),
		"(grip %s, fore %.3f)" % [grip, foregrip.z])
	gun.free()

	var shotgun := BuildDef.new()
	shotgun.add(&"receiver_basic", Vector2i(0, 2))
	shotgun.add(&"fire_control_auto", Vector2i(0, 1))
	shotgun.add(&"feed_12ga", Vector2i(1, 0))
	shotgun.add(&"barrel_12ga", Vector2i(3, 2))
	shotgun.add(&"muzzle_comp", Vector2i(6, 2))
	var shotgun_gun := GunAssembler.assemble(shotgun, catalog, filaments)
	var shotgun_slots := GunAssembler.placement_nodes(shotgun_gun)
	var has_12ga_barrel := false
	var has_12ga_feed := false
	for slot in shotgun_slots:
		has_12ga_barrel = has_12ga_barrel or (slot as Node3D).get_meta(&"part_id", &"") == &"barrel_12ga"
		has_12ga_feed = has_12ga_feed or (slot as Node3D).get_meta(&"part_id", &"") == &"feed_12ga"
	_expect("12ga build assembles its own barrel and shell tube",
		shotgun_slots.size() == 5 and has_12ga_barrel and has_12ga_feed)
	shotgun_gun.free()

	var mirror_build := starter.duplicate(true) as BuildDef
	for placement in mirror_build.placements:
		placement["mirrored"] = true
	var mirror_gun := GunAssembler.assemble(mirror_build, catalog, filaments)
	var mirror_ok := true
	for slot in GunAssembler.placement_nodes(mirror_gun):
		mirror_ok = mirror_ok and (slot as Node3D).scale.z < 0.0
	_expect("mirror is a depth-side reflection", mirror_ok)
	mirror_gun.free()

	var fake := PartDef.new()
	fake.id = &"visual_fallback"
	fake.display_name = "Visual fallback"
	fake.part_class = PartDef.PartClass.RECEIVER
	fake.footprint = Vector2i(1, 1)
	var fake_build := BuildDef.new()
	fake_build.add(fake.id, Vector2i(0, 0))
	var fake_catalog: Array[PartDef] = [fake]
	var empty_filaments: Array[FilamentDef] = []
	var fallback := GunAssembler.assemble(fake_build, fake_catalog, empty_filaments)
	var fallback_box := GunAssembler.visual_bounds(fallback)
	_expect("a part without a visual falls back to a blockout",
		GunAssembler.placement_nodes(fallback).size() == 1 and fallback_box.size != Vector3.ZERO)
	fallback.free()


## The standalone editor demo must discover the same catalog as the game, and
## its longest legal build must assemble inside the bed. This is the headless
## guard for the old four-part demo scene.
func _check_editor_preview() -> void:
	print("\n-- editor preview --")
	var packed := load("res://workbench/gun_workbench_demo.tscn") as PackedScene
	_expect("standalone editor scene loads", packed != null)
	if packed == null:
		return
	var bench := packed.instantiate() as GunWorkbench
	_expect("standalone editor scene is a GunWorkbench", bench != null)
	if bench == null:
		return
	var active := bench._active_catalog()
	var all_parts := _catalog()
	_expect("editor preview auto-loads every project part",
		active.size() == all_parts.size() and active.size() >= 17,
		"(%d of %d)" % [active.size(), all_parts.size()])
	var shotgun := GunTestFixtures.stocked_12ga()
	var errors := BuildValidator.validate(shotgun, active)
	_expect("stocked 12ga editor build is valid", errors.is_empty(), str(errors))
	var empty_filaments: Array[FilamentDef] = []
	var gun := GunAssembler.assemble(shotgun, active, empty_filaments, {"view_space": false})
	var slots := GunAssembler.placement_nodes(gun)
	var expected_ids: Array[StringName] = [
		&"stock_brace", &"receiver_basic", &"fire_control_auto",
		&"feed_12ga", &"barrel_12ga", &"muzzle_comp",
	]
	var ids: Array[StringName] = []
	var indices_ok := true
	for index in slots.size():
		ids.append(StringName(slots[index].get_meta(&"part_id", &"")))
		indices_ok = indices_ok and int(slots[index].get_meta(&"placement_index", -1)) == index
	_expect("stocked 12ga editor build assembles six expected nodes",
		slots.size() == 6 and ids == expected_ids and indices_ok,
		"(ids %s, indices_ok %s)" % [str(ids), str(indices_ok)])
	var box := GunAssembler.visual_bounds(gun)
	var bed := AABB(Vector3(-shotgun.grid_width * BuildDef.CELL_M * 0.5,
		-shotgun.grid_height * BuildDef.CELL_M * 0.5, -GunFit.DEFAULT_DEPTH_M * 0.5),
		Vector3(shotgun.grid_width * BuildDef.CELL_M, shotgun.grid_height * BuildDef.CELL_M,
			GunFit.DEFAULT_DEPTH_M))
	_expect("stocked 12ga editor geometry stays inside the bed",
		box.position.x >= bed.position.x - 0.001 and box.position.y >= bed.position.y - 0.001
			and box.end.x <= bed.end.x + 0.001 and box.end.y <= bed.end.y + 0.001,
		"(box %s, bed %s)" % [box, bed])
	gun.free()
	bench.free()

	# The demo must also load through the *dummy* headless renderer without
	# engine errors. The dummy pass logs a null material for imported meshes that
	# have no override, even though their GLB surfaces carry materials; that
	# showed up only here, not in the windowed capture. Make the child output part
	# of the gate, and require a positive completion marker so an early exit with
	# no output cannot pass.
	_run_headless_case(PackedStringArray(["--starter"]),
		"[headless-starter] errors=[]",
		"editor demo loads headless with zero engine errors")
	_run_headless_case(PackedStringArray(),
		"[headless-12ga] errors=[]",
		"stocked 12ga editor loads headless with zero engine errors")
	_run_headless_case(PackedStringArray(["--no-filament"]),
		"[headless-no-filament] ok",
		"no-filament assembly loads headless with zero engine errors")


func _run_headless_case(user_args: PackedStringArray, marker: String, label: String) -> void:
	var args := PackedStringArray([
		"--headless", "--path", ProjectSettings.globalize_path("res://"),
		"res://tools/editor_headless_case.tscn", "--quit-after", "6", "--",
	])
	for arg in user_args:
		args.append(arg)
	var output: Array = []
	var code := OS.execute(OS.get_executable_path(), args, output, true)
	var text := "\n".join(output)
	var clean := code == 0 and not text.contains("ERROR:") and text.contains(marker)
	_expect(label, clean, "(exit %d, marker %s)\n%s" % [code, marker, text.left(600)])


## The calibration scene is an authoring tool, not a viewer: changing its
## exported scale/offset must write through to the PartDef and change the fitted
## mesh, or a designer cannot actually calibrate anything.
func _check_calibration_controls() -> void:
	print("\n-- calibration controls --")
	var packed := load("res://workbench/part_calibration.tscn") as PackedScene
	var calibration := packed.instantiate() as PartCalibration
	var part := (calibration.part as PartDef).duplicate(true) as PartDef
	calibration.part = part
	root.add_child(calibration)
	calibration.visual_scale = Vector3(0.5, 0.5, 0.5)
	calibration.visual_offset = Vector3(0.01, 0.0, 0.0)
	_expect("calibration scale/offset write through to PartDef",
		part.visual_scale.is_equal_approx(Vector3(0.5, 0.5, 0.5))
			and part.visual_offset.is_equal_approx(Vector3(0.01, 0.0, 0.0)))
	# Exercise this through PartCalibration.rebuild(), not just fit_visual().
	# A regression that stops rebuild from consuming the live fields would slip
	# past a pure-fit test even though the scene a designer uses is broken.
	calibration.rebuild()
	var scaled_visual := calibration.get_node_or_null("Visual") as Node3D
	var scaled_box := GunAssembler.visual_bounds(calibration.get_node("Visual"))
	_expect("calibration rebuilds its Visual node",
		scaled_visual != null and scaled_box.size.x > 0.001)
	_expect("calibration report fits inside the camera",
		calibration.report_fits_view())
	calibration.visual_scale = Vector3.ONE
	calibration.visual_offset = Vector3.ZERO
	calibration.rebuild()
	var normal_box := GunAssembler.visual_bounds(calibration.get_node("Visual"))
	_expect("calibration scale changes the fitted mesh",
		scaled_box.size.x < normal_box.size.x - 0.01)
	_expect("calibration offset shifts the fitted mesh",
		absf(scaled_box.get_center().x - normal_box.get_center().x) > 0.005)
	var barrel_part := (load("res://data/parts/barrel_9mm_short.tres") as PartDef).duplicate(true) as PartDef
	calibration.part = barrel_part
	calibration.rebuild()
	var pack_visual := calibration.get_node_or_null("Visual")
	_expect("calibration prepares imported pack wrapper materials",
		pack_visual != null and _missing_material_overrides(pack_visual) == 0)
	calibration.free()


func _missing_material_overrides(node: Node) -> int:
	var missing := 0
	if node is MeshInstance3D:
		var instance := node as MeshInstance3D
		if instance.mesh != null and instance.material_override == null:
			missing += 1
	for child in node.get_children():
		missing += _missing_material_overrides(child)
	return missing


func _check_filaments() -> void:
	print("\n-- filaments --")
	var filaments := _load_dir("res://data/filaments")
	_expect("at least 6 filaments on disk", filaments.size() >= 6, "(got %d)" % filaments.size())
	for resource in filaments:
		var filament := resource as FilamentDef
		if filament == null:
			_expect("resource is a FilamentDef", false, resource.resource_path)
			continue
		_expect("FilamentDef %s valid" % filament.id, filament.validate().is_empty())
		print("        %s strength=%.2f heat=%.2f flex=%.2f cost/cell=%d" % [
			filament.id, filament.strength, filament.heat, filament.flex, filament.cost_per_cell])

	# The receiver's source palette is deliberately two-tone. A plain tint that
	# maps every surface through one bright factor erases that split under the
	# bench/viewmodel lights, so gate the tint contract itself, not just the
	# authored .tscn colours.
	var pla := ResourceLoader.load("res://data/filaments/pla_basic.tres") as FilamentDef
	var body_mat := ResourceLoader.load("res://assets/materials/gun_mat_body.tres") as StandardMaterial3D
	var dark_mat := ResourceLoader.load("res://assets/materials/gun_mat_dark.tres") as StandardMaterial3D
	var accent_mat := ResourceLoader.load("res://assets/materials/gun_mat_accent.tres") as StandardMaterial3D
	if pla != null and body_mat != null and dark_mat != null:
		var light_tint := GunAssembler.tinted_color(body_mat.albedo_color, pla)
		var dark_tint := GunAssembler.tinted_color(dark_mat.albedo_color, pla)
		var ratio := dark_tint.get_luminance() / maxf(light_tint.get_luminance(), 0.001)
		_expect("filament tint preserves light/dark wrapper palette", ratio < 0.70,
			"dark/light tinted luminance ratio %.2f" % ratio)
		print("        pla tint light=%.2f dark=%.2f ratio=%.2f" % [
			light_tint.get_luminance(), dark_tint.get_luminance(), ratio])
		if accent_mat != null:
			var accent_tint := GunAssembler.tinted_color(accent_mat.albedo_color, pla)
			_expect("filament tint leaves orange accent unchanged",
				accent_tint.is_equal_approx(accent_mat.albedo_color), str(accent_tint))


func _check_shared_palette() -> void:
	print("\n-- shared gun palette --")
	var custom: Array[String] = []
	var local_materials: Array[String] = []
	var bad_meshes: Array[String] = []
	var dir := DirAccess.open("res://scenes/parts")
	if dir == null:
		_expect("part scene directory is readable", false)
		return
	for file_name in dir.get_files():
		if not file_name.ends_with(".tscn"):
			continue
		var path := "res://scenes/parts/" + file_name
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			bad_meshes.append(path + " (unreadable)")
			continue
		var text := file.get_as_text()
		# Anything that instantiates a modular GLB is a pack wrapper; the
		# remainder are the in-house primitive scenes covered by this palette.
		if text.contains("res://assets/guns/modular/"):
			continue
		# Polygonal pack imports keep their own surface unless a PartDef names a
		# shared material; they are inspected by _check_part_visuals instead.
		if text.contains("res://assets/guns/polygonal/"):
			continue
		custom.append(path)
		if text.contains("[sub_resource type=\"StandardMaterial3D\""):
			local_materials.append(path)
		var scene := load(path) as PackedScene
		if scene == null:
			bad_meshes.append(path + " (not a PackedScene)")
			continue
		var instance := scene.instantiate()
		_meshes_with_bad_palette(instance, bad_meshes)
		instance.free()
	print("        %d in-house part scenes" % custom.size())
	_expect("at least eleven in-house part scenes discovered", custom.size() >= 11,
		"(got %d)" % custom.size())
	_expect("in-house part scenes declare no local StandardMaterial3D",
		local_materials.is_empty(), str(local_materials))
	_expect("in-house part meshes use shared gun palette resources",
		bad_meshes.is_empty(), str(bad_meshes))


func _meshes_with_bad_palette(node: Node, bad: Array[String]) -> void:
	if node is MeshInstance3D:
		var instance := node as MeshInstance3D
		var mesh: Mesh = instance.mesh
		if mesh == null:
			bad.append(str(instance.name) + " (no mesh)")
		else:
			for surface in mesh.get_surface_count():
				var material: Material = mesh.surface_get_material(surface)
				var path := material.resource_path if material != null else ""
				if not path.begins_with("res://assets/materials/gun_mat_"):
					bad.append("%s surface %d -> %s" % [instance.name, surface, path])
	for child in node.get_children():
		_meshes_with_bad_palette(child, bad)


func _check_blueprints() -> void:
	print("\n-- blueprints --")
	var blueprints := _load_dir("res://data/blueprints")
	_expect("a blueprint exists for every part", blueprints.size() >= 15, "(got %d)" % blueprints.size())
	for resource in blueprints:
		var blueprint := resource as BlueprintDef
		if blueprint == null:
			continue
		_expect("BlueprintDef %s valid" % blueprint.part_id, blueprint.validate().is_empty())


func _check_loot() -> void:
	print("\n-- loot --")
	var tables := _load_dir("res://data/loot")
	_expect("1 loot table on disk", tables.size() == 1, "(got %d)" % tables.size())
	for resource in tables:
		var table := resource as LootTableDef
		if table == null:
			continue
		_expect("LootTableDef %s valid" % table.id, table.validate().is_empty())
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		var rolls := {}
		for i in 200:
			var picked := table.roll(rng, 3)
			rolls[picked] = int(rolls.get(picked, 0)) + 1
		_expect("loot table rolls 200 times", rolls.size() >= 2, str(rolls))
		print("        floor 3 distribution over 200 rolls: %s" % str(rolls))
		var low_floor: Array[Dictionary] = table.candidates(0)
		_expect("floor 0 pool is the shallow set",
			low_floor.size() == 3, "(floor 0 pool had %d)" % low_floor.size())
		# candidates() returns entry dictionaries, not part ids: comparing a
		# StringName against a typed Array[Dictionary] is an engine error and
		# always false, so the gating check has to read the "part" key.
		var low_parts: Array[StringName] = []
		var shape_ok := not low_floor.is_empty()
		for entry in low_floor:
			if not entry.has("part"):
				shape_ok = false
			low_parts.append(StringName(str(entry.get("part", ""))))
		# Regression: candidates() yields entry dictionaries, never part ids.
		_expect("floor 0 pool entries are part dictionaries", shape_ok)
		_expect("fire_control_auto is gated past floor 0", not low_parts.has(&"fire_control_auto"),
			str(low_parts))


## The two pack props that became gameplay. A wrapper that loses its mesh, a
## prop fitted to the wrong size, or a throw/melee path disconnected from the
## player would all otherwise ship silently.
func _check_sidearms() -> void:
	print("\n-- sidearms --")
	var props := {
		"grenade": ["res://scenes/props/grenade_prop.tscn", 0.10, 0.20],
		"knife": ["res://scenes/props/knife_prop.tscn", 0.26, 0.45],
	}
	for key in props.keys():
		var entry: Array = props[key]
		var scene := load(String(entry[0])) as PackedScene
		_expect("%s prop scene loads" % key, scene != null)
		if scene == null:
			continue
		var prop := scene.instantiate()
		var meshes := _mesh_count(prop)
		var length := float(prop.get("target_length"))
		var handle := int(prop.get("handle_end"))
		_expect("%s prop carries the pack mesh" % key, meshes > 0, "(%d meshes)" % meshes)
		_expect("%s prop is fitted to a hand-sized length" % key,
			length >= float(entry[1]) and length <= float(entry[2]), "(%.2f m)" % length)
		if key == "knife":
			_expect("knife hangs from its grip end", handle != 0)
		prop.free()

	var grenade_script := load("res://game/combat/grenade.gd") as GDScript
	_expect("grenade script loads", grenade_script != null)
	if grenade_script != null:
		var grenade = grenade_script.new()
		_expect("grenade has a fuse, a blast radius and damage",
			float(grenade.fuse) > 0.0 and float(grenade.radius) > 1.0 and float(grenade.damage) > 0.0,
			"(fuse %.1f, radius %.1f, damage %.0f)" % [grenade.fuse, grenade.radius, grenade.damage])
		grenade.free()

	var player_script := load("res://game/player/player.gd") as GDScript
	var probe = player_script.new() if player_script != null else null
	_expect("player owns the throw and melee paths",
		probe != null and probe.has_method("throw_grenade") and probe.has_method("melee"))
	if probe != null:
		probe.free()

	# The loot half is covered by smoke_test's real Pickup.Kind.GRENADE pickup;
	# loading pickup.gd here would resolve its cyclic pickup.tscn preload and
	# print a spurious ext_resource error.


func _mesh_count(node: Node) -> int:
	var total := 1 if node is MeshInstance3D and (node as MeshInstance3D).mesh != null else 0
	for child in node.get_children():
		total += _mesh_count(child)
	return total


func _check_weapon_tuning() -> void:
	print("\n-- weapon tuning --")
	var tuning = ResourceLoader.load("res://data/balance/weapon_tuning.tres")
	_expect("weapon tuning resource loads", tuning is WeaponTuning)
	if not (tuning is WeaponTuning):
		return
	var tuning_errors: PackedStringArray = (tuning as WeaponTuning).validate()
	_expect("weapon tuning values validate", tuning_errors.is_empty(), str(tuning_errors))
	var broken_tuning: WeaponTuning = (tuning as WeaponTuning).duplicate(true)
	broken_tuning.recoil_patterns["9mm"] = []
	_expect("weapon tuning rejects an empty recoil pattern",
		not broken_tuning.validate().is_empty(), str(broken_tuning.validate()))
	var base: Dictionary = (tuning as WeaponTuning).base
	var clamps: Dictionary = (tuning as WeaponTuning).clamps
	var needed := ["damage", "fire_rate", "spread", "velocity", "capacity", "reload", "handling", "heat", "recoil"]
	var base_ok := true
	var clamp_ok := true
	for key in needed:
		if not base.has(key):
			base_ok = false
		if not clamps.has(key):
			clamp_ok = false
	_expect("weapon base stats are complete", base_ok, str(base.keys()))
	_expect("weapon clamps are complete", clamp_ok, str(clamps.keys()))
	_expect("every caliber has a recoil pattern",
		(tuning as WeaponTuning).recoil_patterns.has("9mm")
		and (tuning as WeaponTuning).recoil_patterns.has(".45")
		and (tuning as WeaponTuning).recoil_patterns.has("12ga"))
	_expect("weapon clamps include J-13 penetration", clamps.has("penetration"))


func _check_run_tuning() -> void:
	print("\n-- run tuning --")
	var tuning = ResourceLoader.load("res://data/balance/run_tuning.tres")
	_expect("run tuning resource loads", tuning is RunTuning)
	if tuning is RunTuning:
		var errors: PackedStringArray = (tuning as RunTuning).validate()
		_expect("run tuning values validate", errors.is_empty(), str(errors))


func _check_room_tuning() -> void:
	print("\n-- room tuning --")
	var tuning = ResourceLoader.load("res://data/balance/room_tuning.tres")
	_expect("room tuning resource loads", tuning is RoomTuning)
	if tuning is RoomTuning:
		var errors: PackedStringArray = (tuning as RoomTuning).validate()
		_expect("room tuning values validate", errors.is_empty(), str(errors))



func _check_room_templates() -> void:
	print("\n-- room templates (F-04) --")
	var templates := _load_dir("res://data/rooms")
	_expect("nine authored room templates", templates.size() == 9, "(got %d)" % templates.size())
	var zones := {0: 0, 1: 0, 2: 0}
	var seen := {}
	for resource in templates:
		var template := resource as RoomTemplate
		if template == null:
			_expect("resource is a RoomTemplate", false, resource.resource_path)
			continue
		var errors := template.validate()
		_expect("RoomTemplate %s valid" % template.id, errors.is_empty(), str(errors))
		_expect("RoomTemplate %s id unique" % template.id, not seen.has(template.id), "(duplicate)")
		seen[template.id] = true
		zones[template.zone] = int(zones.get(template.zone, 0)) + 1
	for zone in zones:
		_expect("three room templates in zone %d" % zone, int(zones[zone]) == 3,
			"(got %d)" % int(zones[zone]))


func _check_enemies() -> void:
	print("\n-- enemies --")
	var defs := _load_dir("res://data/enemies")
	_expect("enemy definitions on disk", defs.size() >= 6, "(got %d)" % defs.size())
	var bosses := {}
	var regular := 0
	for resource in defs:
		var def := resource as EnemyDef
		if def == null:
			_expect("resource is an EnemyDef", false, resource.resource_path)
			continue
		var errors := def.validate()
		_expect("EnemyDef %s valid" % def.id, errors.is_empty(), str(errors))
		if def.is_boss:
			bosses[def.boss_zone] = def
		else:
			regular += 1
	_expect("three regular archetypes", regular >= 3, "(got %d)" % regular)
	_expect("G-12 one boss per zone", bosses.size() == 3, "(got %d zones)" % bosses.size())
	for zone in [0, 1, 2]:
		_expect("boss zone %d authored" % zone, bosses.has(zone))
	if bosses.size() == 3:
		var styles := {}
		for zone in bosses:
			styles[bosses[zone].boss_style] = true
		_expect("three distinct boss attack kits", styles.size() == 3, str(styles))


func _check_ascension_tuning() -> void:
	print("\n-- ascension (E-15) --")
	var tuning = ResourceLoader.load("res://data/balance/ascension_tuning.tres")
	_expect("ascension tuning resource loads", tuning is AscensionTuning)
	if tuning is AscensionTuning:
		var errors: PackedStringArray = (tuning as AscensionTuning).validate()
		_expect("ascension modifiers validate", errors.is_empty(), str(errors))
		_expect("ascension has a ladder", (tuning as AscensionTuning).modifiers.size() >= 3)
		_expect("ascension level one scales enemy health",
			(tuning as AscensionTuning).health_multiplier(1) > 1.0)
		_expect("ascension has room for repeated wins", (tuning as AscensionTuning).modifiers.size() >= 6)
		_expect("ascension level six is harsher than level one",
			(tuning as AscensionTuning).health_multiplier(6)
			> (tuning as AscensionTuning).health_multiplier(1))
		_expect("ascension keeps escalating past the authored tiers",
			(tuning as AscensionTuning).health_multiplier(7)
			> (tuning as AscensionTuning).health_multiplier(6)
			and (tuning as AscensionTuning).damage_multiplier(9)
			> (tuning as AscensionTuning).damage_multiplier(6))
		_expect("the end card names the endless tier",
			String((tuning as AscensionTuning).modifier_for_level(7).get("name", "")) == "ENDLESS")


func _check_preset() -> void:
	print("\n-- build preset --")
	var path := "res://data/builds/preset_starter.tres"
	_expect("preset file exists", FileAccess.file_exists(path))
	var preset := ResourceLoader.load(path) as BuildDef
	_expect("preset is a BuildDef", preset != null)
	if preset == null:
		return
	_expect("preset has 4 placements", preset.placements.size() == 4,
		"(got %d)" % preset.placements.size())
	var catalog := _catalog()
	var errors := BuildValidator.validate(preset, catalog)
	_expect("preset validates", errors.is_empty(), str(errors))
	print("  %s" % BuildValidator.describe(preset, catalog))

	# Round-trip: save a copy, reload it, validate again.
	var copy_path := "user://preset_roundtrip.tres"
	_expect("preset re-saves", ResourceSaver.save(preset, copy_path) == OK)
	var reloaded := ResourceLoader.load(copy_path) as BuildDef
	_expect("reloaded copy is a BuildDef", reloaded != null)
	if reloaded != null:
		_expect("reloaded copy has 4 placements", reloaded.placements.size() == 4)
		_expect("reloaded copy validates",
			BuildValidator.validate(reloaded, catalog).is_empty())


## The UI is only as good as the assets behind it: every download must exist,
## the theme must resolve its type roles, and no icon may be shipped unused.
func _check_ui_assets() -> void:
	print("\n-- ui assets --")
	for font_file in ["BarlowCondensed-Bold.ttf", "ChakraPetch-Regular.ttf", "IBMPlexMono-Medium.ttf"]:
		_expect("font on disk: %s" % font_file,
			FileAccess.file_exists("res://assets/fonts/%s" % font_file))
	for licence in ["barlow-condensed-OFL.txt", "chakra-petch-OFL.txt", "ibm-plex-mono-OFL.txt"]:
		_expect("licence kept next to fonts: %s" % licence,
			FileAccess.file_exists("res://assets/fonts/%s" % licence))
	_expect("Lucide licence kept next to icons",
		FileAccess.file_exists("res://assets/icons/LUCIDE-LICENSE.txt"))

	var theme := load("res://assets/ui/theme.tres") as Theme
	_expect("ui theme loads", theme != null)
	if theme != null:
		_expect("theme has a default font", theme.default_font != null)
		for role in ["DisplayXL", "DisplayL", "DisplayM", "Mono", "MonoSmall", "HUDLabel"]:
			_expect("theme type role: %s" % role, theme.has_font("font", role))
	for variation_file in ["font_display", "font_label", "font_mono"]:
		var variation := load("res://assets/ui/%s.tres" % variation_file) as FontVariation
		_expect("%s resolves a base font" % variation_file,
			variation != null and variation.base_font != null)

	# Every icon must be referenced by an authored UI scene: a downloaded asset
	# that nothing uses is dead weight in the export.
	var ui_text := ""
	var dir := DirAccess.open("res://scenes/ui")
	for file in dir.get_files():
		if file.ends_with(".tscn"):
			var handle := FileAccess.open("res://scenes/ui/%s" % file, FileAccess.READ)
			if handle != null:
				ui_text += handle.get_as_text()
				handle.close()
	var unused: Array[String] = []
	var icons := DirAccess.open("res://assets/icons")
	var used := 0
	for file in icons.get_files():
		if file.ends_with(".svg"):
			var icon_name := file.trim_suffix(".svg")
			if ui_text.contains("icons/%s.svg" % icon_name):
				used += 1
			else:
				unused.append(icon_name)
	_expect("every downloaded icon is used by a scene", unused.is_empty(), str(unused))
	_expect("icon set is wired up", used >= 10, "(%d in use)" % used)

	# Same rule for fonts: a weight nothing references is dead weight in the
	# export, so it should not be sitting in assets/ at all.
	var font_sources := ui_text
	for resource_file in ["theme.tres", "font_display.tres", "font_label.tres", "font_mono.tres"]:
		var handle := FileAccess.open("res://assets/ui/%s" % resource_file, FileAccess.READ)
		if handle != null:
			font_sources += handle.get_as_text()
			handle.close()
	var stray_fonts: Array[String] = []
	var font_dir := DirAccess.open("res://assets/fonts")
	for font_file_name in font_dir.get_files():
		if font_file_name.ends_with(".ttf") and not font_sources.contains(font_file_name):
			stray_fonts.append(font_file_name)
	_expect("no unreferenced font files shipped", stray_fonts.is_empty(), str(stray_fonts))
	var orphan_imports: Array[String] = []
	for import_file in font_dir.get_files():
		if import_file.ends_with(".import") and not FileAccess.file_exists(
				"res://assets/fonts/%s" % import_file.trim_suffix(".import")):
			orphan_imports.append(import_file)
	_expect("no import files left behind by deleted fonts", orphan_imports.is_empty(), str(orphan_imports))


## The audio contract: the mixer layout loads, every bus the game routes into
## exists, every cue the code asks for resolves to a real stream, and no sample
## sits on disk unreferenced.
func _check_audio() -> void:
	print("
-- audio --")
	var layout_path := "res://assets/audio/default_bus_layout.tres"
	_expect("mixer layout on disk", FileAccess.file_exists(layout_path))
	_expect("mixer layout loads", ResourceLoader.load(layout_path) is AudioBusLayout)
	for bus_name in ["Master", "Music", "SFX", "Ambience"]:
		_expect("audio bus exists: %s" % bus_name, AudioServer.get_bus_index(bus_name) >= 0)

	var sfx_script := load("res://game/autoload/sfx.gd") as GDScript
	_expect("sfx director loads", sfx_script != null)
	if sfx_script == null:
		return
	var constants := sfx_script.get_script_constant_map()
	var library: Dictionary = constants.get("LIBRARY", {})
	var music: Dictionary = constants.get("MUSIC", {})
	_expect("cue library is populated", library.size() >= 20, "(%d cues)" % library.size())
	_expect("music library is populated", music.size() >= 3, "(%d tracks)" % music.size())

	var broken: Array[String] = []
	for cue in library.keys():
		var stream = library[cue]
		if not (stream is AudioStream) or (stream as AudioStream).resource_path == "":
			broken.append(String(cue))
	_expect("every cue resolves to a stream", broken.is_empty(), str(broken))
	var broken_music: Array[String] = []
	for track in music.keys():
		var stream = music[track]
		if not (stream is AudioStream) or (stream as AudioStream).resource_path == "":
			broken_music.append(String(track))
	_expect("every music track resolves to a stream", broken_music.is_empty(), str(broken_music))

	# Every call the game makes must exist in the libraries.
	var calls: Array[String] = []
	for path in _scanned_scripts("res://game"):
		var text := FileAccess.get_file_as_string(path)
		for verb in ["Sfx.play(", "Sfx.play_at(", "Sfx.play_music("]:
			var cursor := 0
			while true:
				var at := text.find(verb, cursor)
				if at < 0:
					break
				var quote := text.find("\"", at)
				var close := text.find("\"", quote + 1) if quote >= 0 else -1
				# Only literal first arguments: a cue held in a variable
				# (the projectile's _hit_sound) is checked by the library test.
				if quote == at + verb.length() and close > quote:
					calls.append(text.substr(quote + 1, close - quote - 1))
				cursor = at + verb.length()
	var unresolved: Array[String] = []
	for cue in calls:
		if not library.has(cue) and not music.has(cue):
			unresolved.append(cue)
	_expect("every wired cue resolves (firing, UI, damage, death, victory...)",
		unresolved.is_empty(), str(unresolved))
	_expect("shot cue is wired", library.has("shot_medium") and library.has("shot_heavy"))
	_expect("music is wired for menu, dungeon and boss",
		music.has("menu") and music.has("dungeon") and music.has("boss"))

	# No sample may ship unused, and no deleted sample may leave an import.
	var referenced := {}
	for cue in library.keys():
		referenced[(library[cue] as AudioStream).resource_path] = true
	for track in music.keys():
		referenced[(music[track] as AudioStream).resource_path] = true
	var ambience: AudioStream = constants.get("AMBIENCE")
	if ambience != null:
		referenced[ambience.resource_path] = true
	# The printer hum is owned by the scene, not by Sfx. Count the scene's
	# external resource so a real ambience asset is not reported as stray.
	var printer_scene := FileAccess.get_file_as_string("res://scenes/props/printer.tscn")
	var hum_path := "res://assets/audio/ambience/printer_hum.wav"
	if printer_scene.contains(hum_path):
		referenced[hum_path] = true
	var stray: Array[String] = []
	var stray_imports: Array[String] = []
	for folder in ["res://assets/audio/sfx", "res://assets/audio/music", "res://assets/audio/ambience"]:
		var dir := DirAccess.open(folder)
		if dir == null:
			continue
		for file in dir.get_files():
			if file.ends_with(".wav") or file.ends_with(".ogg"):
				if not referenced.has(folder + "/" + file):
					stray.append(file)
			elif file.ends_with(".import") and not FileAccess.file_exists(
					folder + "/" + file.trim_suffix(".import")):
				stray_imports.append(file)
	_expect("every audio sample is wired", stray.is_empty(), str(stray))
	_expect("no orphan audio imports", stray_imports.is_empty(), str(stray_imports))


func _scanned_scripts(root: String) -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(root)
	if dir == null:
		return out
	for file in dir.get_files():
		if file.ends_with(".gd"):
			out.append(root + "/" + file)
	for sub in dir.get_directories():
		out.append_array(_scanned_scripts(root + "/" + sub))
	return out


func _check_validator_catches_errors() -> void:
	print("\n-- validator is not a no-op --")
	var catalog := _catalog()
	var broken := BuildDef.new()
	broken.display_name = "Broken"
	broken.add(&"receiver_basic", Vector2i(0, 2))
	broken.add(&"barrel_9mm_short", Vector2i(20, 0))
	var errors := BuildValidator.validate(broken, catalog)
	_expect("off-grid part is rejected", not errors.is_empty(), str(errors))
	print("        reported: %s" % str(errors))

	var floating := BuildDef.new()
	floating.add(&"receiver_basic", Vector2i(0, 2))
	floating.add(&"feed_9mm_mag", Vector2i(10, 0))
	var float_errors := BuildValidator.validate(floating, catalog)
	_expect("disconnected part is rejected", not float_errors.is_empty(), str(float_errors))
	print("        reported: %s" % str(float_errors))

	var two_barrels := BuildDef.new()
	two_barrels.add(&"receiver_basic", Vector2i(0, 2))
	two_barrels.add(&"barrel_9mm_short", Vector2i(3, 2))
	two_barrels.add(&"barrel_9mm_short", Vector2i(3, 3))
	var barrel_errors := BuildValidator.validate(two_barrels, catalog)
	_expect("two connected same-family barrels are legal", barrel_errors.is_empty(), str(barrel_errors))
	print("        reported: %s" % str(barrel_errors))
	# Count from the catalog, not Weapon: this SceneTree validator runs without
	# autoloads, so referencing Weapon would fail to compile and silently skip
	# this assertion. The shipping cost path is exercised by ammo_probe.
	var barrel_map := BuildValidator.catalog_map(catalog)
	var volley_cost := 0
	for placement in two_barrels.placements:
		var barrel := barrel_map.get(placement.get("part", &""), null) as PartDef
		if barrel != null and barrel.part_class == PartDef.PartClass.BARREL 				and not barrel.launcher:
			volley_cost += maxi(1, barrel.ammo_cost)
	_expect("a two-barrel volley costs two pistol units", volley_cost == 2,
		"cost %d" % volley_cost)

	var mixed_family := BuildDef.new()
	mixed_family.add(&"receiver_basic", Vector2i(0, 2))
	mixed_family.add(&"barrel_9mm_short", Vector2i(3, 2))
	mixed_family.add(&"barrel_12ga", Vector2i(3, 3))
	var mixed_errors := BuildValidator.validate(mixed_family, catalog)
	var family_rule := false
	for message in mixed_errors:
		family_rule = family_rule or message.contains("share one family")
	_expect("mixed-family volley rejected", family_rule, str(mixed_errors))

	var wrong_feed := BuildDef.new()
	wrong_feed.add(&"receiver_basic", Vector2i(0, 2))
	wrong_feed.add(&"barrel_12ga", Vector2i(3, 2))
	wrong_feed.add(&"feed_9mm_mag", Vector2i(1, 0))
	var feed_errors := BuildValidator.validate(wrong_feed, catalog)
	var feed_rule := false
	for message in feed_errors:
		feed_rule = feed_rule or message.contains("does not fit")
	_expect("a pistol magazine cannot feed a shotgun", feed_rule, str(feed_errors))

	var asymmetric := BuildDef.new()
	asymmetric.add(&"receiver_basic", Vector2i(0, 2))
	asymmetric.add(&"optic_ring", Vector2i(0, 4), true)
	var mirror_errors := BuildValidator.validate(asymmetric, catalog)
	var mirror_rule := false
	for message in mirror_errors:
		mirror_rule = mirror_rule or message.contains("not mirrorable")
	_expect("mirroring an asymmetric part is rejected", mirror_rule, str(mirror_errors))


## Regression guards around the barrel-tip seat: the compensator must mount at
## the tip, a handguard still cannot hang off the barrel's front, and the
## barrel's own LEFT-only mount still refuses a backwards placement.
func _check_muzzle_seat() -> void:
	print("\n-- muzzle seat --")
	var catalog := _catalog()

	var tipped := BuildDef.new()
	tipped.display_name = "Tipped"
	tipped.add(&"receiver_basic", Vector2i(0, 2))
	tipped.add(&"barrel_9mm_short", Vector2i(3, 2))
	tipped.add(&"muzzle_comp", Vector2i(6, 2))
	var tip_errors := BuildValidator.validate(tipped, catalog)
	_expect("compensator mounts on the barrel tip", tip_errors.is_empty(), str(tip_errors))

	var furnished := BuildDef.new()
	furnished.add(&"receiver_basic", Vector2i(0, 2))
	furnished.add(&"barrel_9mm_short", Vector2i(3, 2))
	furnished.add(&"handguard_long", Vector2i(6, 2))
	var furniture_errors := BuildValidator.validate(furnished, catalog)
	_expect("the muzzle seat accepts only a muzzle device",
		str(furniture_errors).contains("handguard_long")
		and str(furniture_errors).contains("not attached"),
		str(furniture_errors))

	var backwards := BuildDef.new()
	backwards.add(&"barrel_9mm_short", Vector2i(0, 2))
	backwards.add(&"receiver_basic", Vector2i(3, 2))
	var backwards_errors := BuildValidator.validate(backwards, catalog)
	_expect("a barrel still cannot mount backwards",
		str(backwards_errors).contains("barrel_9mm_short")
		and str(backwards_errors).contains("not attached"),
		str(backwards_errors))


func _check_floorplan() -> void:
	print("\n-- floorplan generator --")
	var bad := 0
	var min_rooms := 999
	var max_rooms := 0
	var min_plain := 999
	for seed_value in range(1, 201):
		var plan := FloorplanGenerator.generate(seed_value, 3)
		var rooms: Array = plan["rooms"]
		var kinds: Dictionary = plan["kinds"]
		var distances: Dictionary = plan["distances"]
		min_rooms = mini(min_rooms, rooms.size())
		max_rooms = maxi(max_rooms, rooms.size())
		var plain := 0
		for cell in kinds.keys():
			if int(kinds[cell]) == FloorplanGenerator.Kind.ROOM:
				plain += 1
		min_plain = mini(min_plain, plain)
		if rooms.size() < 2:
			bad += 1
		if kinds.get(plan["boss"], -1) != FloorplanGenerator.Kind.BOSS:
			bad += 1
		if not rooms.has(plan["start"]):
			bad += 1
		if distances.size() != rooms.size():
			bad += 1  # floor is not fully connected
		if plan["secret"] != Vector2i(-1, -1) and rooms.has(plan["secret"]):
			bad += 1  # a secret room must be outside the floor, not inside it
		for cell in rooms:
			if cell.x < 0 or cell.y < 0 or cell.x >= FloorplanGenerator.GRID_W or cell.y >= FloorplanGenerator.GRID_H:
				bad += 1
	_expect("200 seeds produce legal floors", bad == 0, "(%d violations)" % bad)
	_expect("room counts stay in range", min_rooms >= 2 and max_rooms <= 22,
		"(min %d max %d)" % [min_rooms, max_rooms])
	_expect("every floor leaves at least three plain rooms", min_plain >= 3,
		"(min %d)" % min_plain)
	print("        rooms per floor: min %d, max %d (target curve 8..22 at depth 3)" % [min_rooms, max_rooms])
	print(FloorplanGenerator.to_ascii(FloorplanGenerator.generate(1, 3)))
	var deep := FloorplanGenerator.generate(42, 6)
	print("        depth 6 seed 42 -> %d rooms" % Array(deep["rooms"]).size())


func _catalog() -> Array[PartDef]:
	var out: Array[PartDef] = []
	for resource in _load_dir_quiet("res://data/parts"):
		if resource is PartDef:
			out.append(resource)
	return out


func _load_dir_quiet(path: String) -> Array[Resource]:
	var out: Array[Resource] = []
	var dir := DirAccess.open(path)
	if dir == null:
		return out
	for name in dir.get_files():
		if name.ends_with(".tres"):
			out.append(ResourceLoader.load(path + "/" + name))
	return out
