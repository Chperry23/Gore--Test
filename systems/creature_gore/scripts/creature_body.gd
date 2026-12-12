class_name CreatureBody
extends Node
## The visceral gore model from Gore--Test, fitted to the CC0 creature rigs.
##
## One per enemy. It swaps the creature's skin for the wound shader, turns each
## hit into entry and exit wounds in rest space (so holes ride the animation),
## grows holes under repeated fire, shows the internals CreatureAnatomy builds
## for this body plan, tears limbs off at their bones, bursts the body on a big
## overkill and bakes the posed, wounded corpse when the death clip ends.
##
##   bullet   small entry hole, wider exit hole, exit spray and a wall splat
##   pellet   a ragged cluster; close pellets tear limbs
##   blast    big ragged craters, limbs rip, bursts on a kill
##   blunt    kick or slam: a split bruise, no hole, a spurt from the impact
##   slash    a long cut across the swing

const SKIN_SHADER := preload("res://systems/creature_gore/shaders/creature_skin.gdshader")
const MAX_WOUNDS := 12
const SAMPLE_BUDGET := 900
const MAX_LIMB_GIBS_PER_DEATH := 5

## mesh RID -> {mesh, samples, sample_bind, surfaces}
static var _mesh_cache := {}
static var _material_cache := {}

var profile: CreatureGoreProfile
var blood_color := Color(0.4, 0.01, 0.02)
var blood_glow := 0.0
## Element tint for the rim and skin pattern; set by the elemental level.
var element_color := Color.BLACK
var element_energy := 0.0
var element_pattern := 0

var _enemy: Node3D
var _model: Node3D
## The outer skin mesh (flash overlay target). Layered models have several.
var _mesh_instance: MeshInstance3D
var _skeleton: Skeleton3D
var _skin: Skin
## One entry per wounded mesh: {mi, data, materials: Array[ShaderMaterial], hole, outer}.
## A single-mesh creature has one outer layer. A layered body (Sump07: Suit__,
## Muscle__, Bone__ per part) has the suit tear widest, the muscle under it tear
## narrower, and the bone stay whole, so a wound reads suit -> meat -> bone.
var _layers: Array[Dictionary] = []
## Meshes that are carried but never wounded (gear, the sludge tub).
var _gear: Array[MeshInstance3D] = []
var _samples := PackedVector3Array()
var _sample_bind := PackedInt32Array()
var _bind_bone := PackedInt32Array()
var _materials: Array[ShaderMaterial] = []
var _unique := false
var _rest_unit := 1.0
var _wa := PackedVector4Array()
var _wb := PackedVector4Array()
var _wc := PackedVector4Array()
var _wound_cursor := 0
var _anatomy: Node3D
var _modifier: CreatureSeverModifier
var _limb_roots := {}       # bone index -> name
var _limb_damage := {}      # bone index -> damage
var _severed := {}          # bone index -> true
var _head_bone := -1
var _burst := false
var _last_entry_bone := -1
var _max_health := 30.0


## Call after the rig is built. `tint` is the archetype colour the enemy used
## to paint its shared StandardMaterial3D with.
func setup(enemy: Node3D, model: Node3D, gore_profile: CreatureGoreProfile, tint: Color,
		max_health: float) -> bool:
	_enemy = enemy
	_model = model
	profile = gore_profile
	_max_health = max_health
	_mix_blood()
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.skin == null or mi.mesh == null:
			continue
		var n := String(mi.name)
		if n.begins_with("Gear__"):
			_gear.append(mi)
			continue
		var hole := 1.0
		var outer := true
		if n.begins_with("Muscle__"):
			hole = 0.55
			outer = false
		elif n.begins_with("Bone__"):
			hole = 0.0
			outer = false
		if _mesh_instance == null or (outer and not _layers.is_empty() and not bool(_layers[0]["outer"])):
			_mesh_instance = mi
		var part := n.get_slice("__", 1) if n.contains("__") else ""
		_layers.append({"mi": mi, "hole": hole, "outer": outer, "part": part})
	if _mesh_instance == null:
		return false
	_skeleton = _mesh_instance.get_node_or_null(_mesh_instance.skeleton) as Skeleton3D
	_skin = _mesh_instance.skin
	if _skeleton == null:
		return false
	_bind_bone.resize(_skin.get_bind_count())
	for i in _skin.get_bind_count():
		var b := _skin.get_bind_bone(i)
		if b < 0:
			b = _skeleton.find_bone(_skin.get_bind_name(i))
		_bind_bone[i] = b
	# Rest units per metre, from the body's own bind transform.
	var m := _bind_matrix(0)
	var s_world := m.basis.get_scale().x
	_rest_unit = 1.0 / maxf(0.000001, s_world)
	for layer in _layers:
		var mi: MeshInstance3D = layer["mi"]
		var src: Array = []
		for s in mi.mesh.get_surface_count():
			src.append(mi.get_active_material(s))
		var data := _wound_mesh(mi.mesh)
		layer["data"] = data
		mi.mesh = data["mesh"]
		var mats: Array[ShaderMaterial] = []
		for s in src.size():
			var mat := _shared_skin(src[s], tint, float(layer["hole"]))
			mats.append(mat)
			mi.set_surface_override_material(s, mat)
		mi.material_override = null
		layer["materials"] = mats
		_materials.append_array(mats)
		if bool(layer["outer"]):
			_samples.append_array(data["samples"] as PackedVector3Array)
			_sample_bind.append_array(data["sample_bind"] as PackedInt32Array)
	if _samples.size() > SAMPLE_BUDGET * 3 / 2:
		var stride := ceili(float(_samples.size()) / float(SAMPLE_BUDGET))
		var ds := PackedVector3Array()
		var db := PackedInt32Array()
		for i in range(0, _samples.size(), stride):
			ds.append(_samples[i])
			db.append(_sample_bind[i])
		_samples = ds
		_sample_bind = db
	if _samples.is_empty():
		for layer in _layers:
			_samples.append_array(layer["data"]["samples"] as PackedVector3Array)
			_sample_bind.append_array(layer["data"]["sample_bind"] as PackedInt32Array)
	for name in profile.limb_bones:
		var b := _skeleton.find_bone(name)
		if b >= 0:
			_limb_roots[b] = name
	_head_bone = _skeleton.find_bone(profile.head_bone)
	_modifier = CreatureSeverModifier.new()
	_modifier.name = "SeverModifier"
	_skeleton.add_child(_modifier)
	return true


## Mesh nodes the gore model owns the materials of.
func owns_mesh(mi: MeshInstance3D) -> bool:
	for layer in _layers:
		if layer["mi"] == mi:
			return true
	return _gear.has(mi)


func set_element(color: Color, energy: float, pattern: int, element_blood: Color, element_blood_glow: float,
		blood_mix := 0.75) -> void:
	element_color = color
	element_energy = energy
	element_pattern = pattern
	_element_blood = element_blood
	_element_blood_glow = element_blood_glow
	_element_mix = blood_mix
	if profile == null:
		return
	_mix_blood()
	if not _materials.is_empty() and not _unique:
		_make_unique()
	for mat in _materials:
		_apply_common(mat)


var _element_blood := Color.BLACK
var _element_blood_glow := 0.0
var _element_mix := 0.0


func _mix_blood() -> void:
	blood_color = profile.blood_color.lerp(_element_blood, _element_mix)
	blood_glow = lerpf(profile.blood_glow, _element_blood_glow, _element_mix)


# ---------------------------------------------------------------- hits

## Enemy.take_damage calls this for every non-status hit.
func hit(amount: float, world_pos: Vector3, dir: Vector3, kind: StringName, killing: bool,
		overkill_ratio: float) -> void:
	if _mesh_instance == null or not CreatureBlood.enabled():
		return
	var fx := CreatureBlood.get_instance()
	if fx == null or not fx.is_inside_tree():
		return
	var d := dir.normalized() if dir.length_squared() > 0.0001 else -_enemy.global_basis.z
	var r := _resolve(world_pos, d, kind)
	if r.is_empty():
		return
	var entry: Vector3 = r["entry_world"]
	var entry_bind: int = r["entry_bind"]
	var base_r := profile.wound_radius
	var amount_f := profile.blood_amount
	_last_entry_bone = _bind_bone[entry_bind] if entry_bind >= 0 else -1
	match kind:
		&"pellet":
			_add_wound(r["entry_rest"], entry_bind, base_r * randf_range(0.6, 0.85), 0.5, 2.2, 0)
			_add_wound_near(r["entry_rest"], entry_bind, base_r * 0.5, 0.45, 2)
			fx.spray(entry, -d, int(5 * amount_f), 1.5, 3.5, 0.5, blood_color, blood_glow, profile.blood_stretch)
			if r.has("exit_world") and randf() < 0.5:
				_add_wound(r["exit_rest"], r["exit_bind"], base_r * 0.9, 0.55, 2.0, 0)
				fx.spray(r["exit_world"], d, int(8 * amount_f), 3.0, 6.0, 0.35, blood_color, blood_glow, profile.blood_stretch)
		&"blast":
			_add_wound(r["entry_rest"], entry_bind, base_r * 3.0, 0.75, 2.6, 0)
			_add_wound_near(r["entry_rest"], entry_bind, base_r * 1.6, 0.7, 2)
			fx.spray(entry, (d + Vector3.UP * 0.6), int(30 * amount_f), 3.0, 8.0, 0.9, blood_color, blood_glow, profile.blood_stretch)
			CreatureGoreHost.spawn_gibs(entry, profile.shell_color if not profile.has_bones else profile.flesh_color, 3)
		&"blunt":
			_add_wound(r["entry_rest"], entry_bind, base_r * 2.2, 0.0, 1.6, 1)
			fx.spray(entry, -d + Vector3.UP, int(9 * amount_f), 1.5, 3.5, 0.6, blood_color, blood_glow, profile.blood_stretch)
		&"slash":
			var axis := d.cross(Vector3.UP)
			if axis.length_squared() < 0.01:
				axis = Vector3.RIGHT
			_add_wound(r["entry_rest"], entry_bind, base_r * 0.9, 0.55, 2.4, 2, axis.normalized() * 4.0)
			fx.spray(entry, axis + Vector3.UP * 0.3, int(14 * amount_f), 2.5, 5.0, 0.4, blood_color, blood_glow, profile.blood_stretch)
		_:
			_add_wound(r["entry_rest"], entry_bind, base_r, 0.55, 2.2, 0)
			fx.spray(entry, -d, int(4 * amount_f), 1.0, 2.5, 0.5, blood_color, blood_glow, profile.blood_stretch)
			if r.has("exit_world"):
				# Exit wounds blow out wider than the entry.
				_add_wound(r["exit_rest"], r["exit_bind"], base_r * 1.5, 0.7, 2.8, 0)
				fx.spray(r["exit_world"], d, int(14 * amount_f), 3.5, 8.0, 0.25, blood_color, blood_glow, profile.blood_stretch)
	var room := _enemy.get_parent() as Node3D
	if room != null:
		CreatureGoreHost.spawn_blood(room, entry, blood_color, 10 if kind != &"blast" else 18)
	if not profile.has_bones and kind != &"blunt":
		CreatureGoreHost.spawn_gibs(entry, profile.shell_color, 1)
	# Back-spatter on whatever is behind the creature.
	var exit_pos: Vector3 = r.get("exit_world", entry)
	var wall := fx.ray(exit_pos + d * 0.05, exit_pos + d * 4.5)
	if not wall.is_empty():
		var n: Vector3 = wall["normal"]
		var p: Vector3 = wall["position"]
		var size := randf_range(0.35, 0.7) * (1.6 if kind == &"blast" else 1.0)
		fx.add_splat(p, n, size, blood_color, blood_glow * 0.5, 0)
		if absf(n.y) < 0.5:
			fx.add_splat(p + Vector3.DOWN * size * 0.5, n, size * 0.55, blood_color, blood_glow * 0.4, 1, 0.0, 2.4, Vector3.UP)
	# Limb damage and tears. The killing blow decides heads and bursts.
	var limb := _limb_for_bone(_last_entry_bone)
	if limb >= 0 and not _severed.has(limb):
		var scale := 1.0
		if kind == &"pellet":
			scale = 1.6
		elif kind == &"blast":
			scale = 2.5
		elif kind == &"blunt":
			scale = 0.4
		_limb_damage[limb] = float(_limb_damage.get(limb, 0.0)) + amount * scale
		if float(_limb_damage[limb]) >= profile.limb_toughness * _max_health:
			sever(limb, d)
	if kind == &"blast" and not killing:
		# A blast rips the limb nearest to it even when the body survives.
		var nearest := _nearest_limb(entry)
		if nearest >= 0 and amount > _max_health * 0.25:
			sever(nearest, d)
	if killing:
		_die(d, entry, kind, overkill_ratio)


# ---------------------------------------------------------------- death

func _die(dir: Vector3, at: Vector3, kind: StringName, overkill_ratio: float) -> void:
	var fx := CreatureBlood.get_instance()
	var floor_y := fx.floor_below(_enemy.global_position + Vector3.UP * 0.5)
	var ground := Vector3(_enemy.global_position.x, floor_y, _enemy.global_position.z)
	var burst := overkill_ratio >= profile.burst_overkill or (kind == &"blast" and overkill_ratio > 0.15)
	if burst:
		_burst_body(dir, at, fx, ground)
		return
	# A headshot kill with a heavy round takes the head.
	if _head_bone >= 0 and _limb_for_bone(_last_entry_bone) == _head_bone and kind != &"bullet":
		sever(_head_bone, dir)
	elif _head_bone >= 0 and _is_in_subtree(_last_entry_bone, _head_bone) and kind != &"bullet":
		sever(_head_bone, dir)
	fx.add_splat(ground, Vector3.UP, randf_range(1.0, 1.6) * _body_scale(), blood_color, blood_glow * 0.45, 2, 5.0)


func _burst_body(dir: Vector3, at: Vector3, fx: CreatureBlood, ground: Vector3) -> void:
	_burst = true
	var count := 0
	var roots := _limb_roots.keys()
	roots.shuffle()
	if _head_bone >= 0:
		roots.push_front(_head_bone)
	for limb in roots:
		if count >= MAX_LIMB_GIBS_PER_DEATH:
			break
		if not _severed.has(limb):
			sever(limb, (dir + Vector3(randf_range(-1, 1), 0.8, randf_range(-1, 1))).normalized(), 1.6)
			count += 1
	_ensure_anatomy()
	var centre := _anatomy.global_position if _anatomy != null else at
	if _anatomy != null:
		var organs := _anatomy.find_children("*", "MeshInstance3D", true, false)
		organs.shuffle()
		var flung := 0
		for organ: MeshInstance3D in organs:
			if flung >= 7:
				break
			if organ.name in ["Yolk", "Rib", "Vertebra", "BookLung", "Trachea"]:
				continue
			var gs := organ.global_transform.basis.get_scale()
			var out := (organ.global_position - centre).normalized() + dir * 0.8 + Vector3.UP * 0.9
			fx.spawn_gib(organ.mesh, Transform3D(Basis(), organ.global_position), gs * 0.5,
				out.normalized() * randf_range(3.0, 7.0),
				Vector3(randf_range(-10, 10), randf_range(-10, 10), randf_range(-10, 10)),
				blood_color, blood_glow, [organ.material_override], gs)
			flung += 1
	fx.spray(centre, Vector3.UP, int(70 * profile.blood_amount), 2.5, 9.0, 1.2, blood_color, blood_glow, profile.blood_stretch)
	fx.spray(centre, dir, int(30 * profile.blood_amount), 5.0, 11.0, 0.5, blood_color, blood_glow, profile.blood_stretch)
	var room := _enemy.get_parent() as Node3D
	if room != null:
		CreatureGoreHost.spawn_blood(room, centre, blood_color, 28)
	CreatureGoreHost.spawn_gibs(centre, profile.flesh_color if profile.has_bones else profile.shell_color, 6)
	for k in 6:
		var a := randf() * TAU
		var p := ground + Vector3(cos(a), 0, sin(a)) * randf_range(0.6, 2.2)
		fx.add_splat(p, Vector3.UP, randf_range(0.5, 1.1), blood_color, blood_glow * 0.5, 0, 0.0,
			1.6, Vector3(cos(a), 0, sin(a)))
	fx.add_splat(ground, Vector3.UP, 2.2 * _body_scale(), blood_color, blood_glow * 0.45, 2, 3.0)
	_model.visible = false


func was_burst() -> bool:
	return _burst


## The death clip has finished: leave the posed, wounded body on the floor.
## The model itself is handed to the FX root with its animation paused on the
## last frame, so wounds, internals, stumps and every layer stay exactly as
## they were, at no baking cost.
func leave_corpse() -> void:
	if _burst or _model == null or not CreatureBlood.enabled():
		return
	var fx := CreatureBlood.get_instance()
	if fx == null or not fx.is_inside_tree():
		return
	for player in _model.find_children("*", "AnimationPlayer", true, false):
		(player as AnimationPlayer).pause()
	var xf := _model.global_transform
	var holder := Node3D.new()
	holder.name = "Corpse"
	fx.add_child(holder)
	_model.get_parent().remove_child(_model)
	holder.add_child(_model)
	_model.global_transform = xf
	fx.keep_corpse(holder)


# ---------------------------------------------------------------- severing

var _stumps: Array[Node3D] = []


## Tear `bone` and everything under it off the body.
func sever(bone: int, dir: Vector3, force := 1.0) -> void:
	if bone < 0 or _severed.has(bone) or _skeleton == null:
		return
	var fx := CreatureBlood.get_instance()
	if fx == null:
		return
	var parts := _subtree(bone)
	var set := {}
	for b in parts:
		set[b] = true
	var baked := {}
	if _layers.size() > 1:
		baked = _clone_limb(set)
	else:
		baked = _bake(func(b: int) -> bool: return set.has(b), true)
	_severed[bone] = true
	_modifier.severed.append(bone)
	var joint := (_skeleton.global_transform * _skeleton.get_bone_global_pose(bone)).origin
	var parent_bone := _skeleton.get_bone_parent(bone)
	var parent_pos := (_skeleton.global_transform * _skeleton.get_bone_global_pose(parent_bone)).origin if parent_bone >= 0 else _enemy.global_position
	var out := (joint - parent_pos)
	out = out.normalized() if out.length_squared() > 0.000001 else Vector3.UP
	var radius := clampf(0.16 * _body_scale(), 0.03, 0.22)
	if not baked.is_empty():
		var half: Vector3 = (baked["aabb"] as AABB).size * 0.5
		radius = clampf(minf(half.x, minf(half.y, half.z)) * 0.9, 0.025, 0.22)
		var vel := (dir * 3.5 + out * 2.0 + Vector3.UP * 2.6) * force
		var gib := fx.spawn_gib(baked.get("mesh", null), Transform3D(Basis(), baked["origin"]), half, vel,
			Vector3(randf_range(-14, 14), randf_range(-14, 14), randf_range(-14, 14)),
			blood_color, blood_glow, baked.get("materials", []), Vector3.ONE, baked.get("node", null))
		if gib != null:
			var cap := _cap_node(radius, -out)
			gib.add_child(cap)
			cap.global_position = joint
	# Stump on the parent bone, pointing outward, with an arterial jet.
	if parent_bone >= 0:
		var attach := BoneAttachment3D.new()
		_skeleton.add_child(attach)
		attach.bone_idx = parent_bone
		var stump := _cap_node(radius, out)
		attach.add_child(stump)
		stump.global_transform = Transform3D(_frame(out), joint)
		_stumps.append(stump)
		fx.add_jet(stump, Vector3(0, 0, 1), blood_color, blood_glow, 2.8, 48.0, 3.6, profile.blood_stretch)
	fx.spray(joint, out + dir, int(24 * profile.blood_amount), 2.0, 6.0, 0.6, blood_color, blood_glow, profile.blood_stretch)
	var room := _enemy.get_parent() as Node3D
	if room != null:
		CreatureGoreHost.spawn_blood(room, joint, blood_color, 14)
	CreatureGoreHost.play_at("gib", joint, -8.0, randf_range(1.1, 1.3))


## A wet cut face: flesh disc, plus bone for vertebrates or a shell ring for
## arthropods. Faces +Z of its own frame.
func _cap_node(radius: float, facing: Vector3) -> Node3D:
	var root := Node3D.new()
	root.name = "Stump"
	var flesh := MeshInstance3D.new()
	flesh.mesh = CreatureAnatomy._sph()
	flesh.scale = Vector3(radius * 2.0, radius * 2.0, radius * 0.9)
	flesh.material_override = CreatureAnatomy.flesh_material(profile.flesh_color.lerp(blood_color, 0.35), blood_color, blood_glow)
	root.add_child(flesh)
	if profile.has_bones:
		var bone := MeshInstance3D.new()
		bone.mesh = CreatureAnatomy._cyl()
		bone.scale = Vector3(radius * 0.55, radius * 1.4, radius * 0.55)
		bone.rotation = Vector3(PI * 0.5, 0, 0)
		bone.position = Vector3(0, 0, radius * 0.45)
		bone.material_override = CreatureAnatomy._material(profile.bone_color, 0.05, 0.45, Color.BLACK, 0.0, 0.0, 0.0)
		root.add_child(bone)
	else:
		var ring := MeshInstance3D.new()
		ring.mesh = CreatureAnatomy._tor()
		ring.scale = Vector3(radius * 2.2, radius * 1.4, radius * 2.2)
		ring.rotation = Vector3(PI * 0.5, 0, 0)
		ring.material_override = CreatureAnatomy._material(profile.shell_color, 0.0, 0.25, Color.BLACK, 0.0, 0.0, 0.3)
		root.add_child(ring)
	if facing.length_squared() > 0.0001:
		root.basis = _frame(facing)
	return root


static func _frame(z: Vector3) -> Basis:
	var n := z.normalized()
	var ref := Vector3.UP if absf(n.y) < 0.95 else Vector3.RIGHT
	var x := ref.cross(n).normalized()
	var y := n.cross(x).normalized()
	return Basis(x, y, n)


func _subtree(bone: int) -> PackedInt32Array:
	var out := PackedInt32Array([bone])
	var i := 0
	while i < out.size():
		for c in _skeleton.get_bone_children(out[i]):
			out.append(c)
		i += 1
	return out


func _is_in_subtree(bone: int, root: int) -> bool:
	var b := bone
	while b >= 0:
		if b == root:
			return true
		b = _skeleton.get_bone_parent(b)
	return false


func _limb_for_bone(bone: int) -> int:
	var b := bone
	while b >= 0:
		if _limb_roots.has(b) or b == _head_bone:
			return b
		b = _skeleton.get_bone_parent(b)
	return -1


func _nearest_limb(world: Vector3) -> int:
	var best := -1
	var best_d := INF
	for b in _limb_roots.keys():
		if _severed.has(b):
			continue
		var p := (_skeleton.global_transform * _skeleton.get_bone_global_pose(b)).origin
		var dd := p.distance_squared_to(world)
		if dd < best_d:
			best_d = dd
			best = b
	return best


func _body_scale() -> float:
	var shape := _enemy.get_node_or_null("Collision") as CollisionShape3D
	if shape != null and shape.shape is CapsuleShape3D:
		return (shape.shape as CapsuleShape3D).height / 1.45
	return 1.0


# ---------------------------------------------------------------- wounds

func _add_wound(rest: Vector3, bind: int, radius_m: float, hole: float, soak: float, kind: int,
		axis_world := Vector3.ZERO) -> void:
	var r := radius_m * _rest_unit
	var axis_rest := Vector3.ZERO
	if axis_world.length_squared() > 0.0 and bind >= 0:
		var m := _bind_matrix(bind)
		axis_rest = (m.basis.inverse() * axis_world.normalized()).normalized() * axis_world.length()
	# A hit inside an existing wound widens it: repeated fire opens the body up.
	for i in _wa.size():
		var w := _wa[i]
		if Vector3(w.x, w.y, w.z).distance_to(rest) < w.w * 0.9 and int(_wc[i].w) == kind:
			w.w = minf(w.w * 1.14, r * 3.2)
			_wa[i] = w
			var c := _wc[i]
			c.x = minf(0.95, c.x + 0.08)
			c.y = minf(4.0, c.y + 0.25)
			_wc[i] = c
			_upload(bind)
			if c.x > 0.0:
				_ensure_anatomy()
			return
	var a := Vector4(rest.x, rest.y, rest.z, r)
	var b := Vector4(axis_rest.x, axis_rest.y, axis_rest.z, randf() * 10.0)
	var cc := Vector4(hole, soak, 0.0, float(kind))
	if _wa.size() < MAX_WOUNDS:
		_wa.append(a)
		_wb.append(b)
		_wc.append(cc)
	else:
		_wa[_wound_cursor] = a
		_wb[_wound_cursor] = b
		_wc[_wound_cursor] = cc
		_wound_cursor = (_wound_cursor + 1) % MAX_WOUNDS
	_upload(bind)
	if hole > 0.0:
		_ensure_anatomy()


func _add_wound_near(rest: Vector3, bind: int, radius_m: float, hole: float, n: int) -> void:
	var samples := _samples
	var binds := _sample_bind
	var reach := radius_m * _rest_unit * 4.0
	for k in n:
		for tries in 8:
			var j := randi() % samples.size()
			if samples[j].distance_to(rest) < reach and samples[j].distance_to(rest) > reach * 0.2:
				_add_wound(samples[j], binds[j], radius_m, hole, 1.8, 0)
				break


func _upload(bind: int) -> void:
	if not _unique:
		_make_unique()
	var gravity := Vector3.DOWN
	if bind >= 0:
		gravity = (_bind_matrix(bind).basis.inverse() * Vector3.DOWN).normalized()
	for mat in _materials:
		mat.set_shader_parameter("wound_count", _wa.size())
		mat.set_shader_parameter("wound_a", _wa)
		mat.set_shader_parameter("wound_b", _wb)
		mat.set_shader_parameter("wound_c", _wc)
		mat.set_shader_parameter("gravity_v", gravity)


func _make_unique() -> void:
	_unique = true
	_materials.clear()
	for layer in _layers:
		var mi: MeshInstance3D = layer["mi"]
		var mats: Array[ShaderMaterial] = layer["materials"]
		for s in mats.size():
			mats[s] = mats[s].duplicate() as ShaderMaterial
			mi.set_surface_override_material(s, mats[s])
		_materials.append_array(mats)


func _ensure_anatomy() -> void:
	if _anatomy != null or _skeleton == null:
		return
	var samples := _samples
	var binds := _sample_bind
	var mats := _all_bind_matrices()
	var inv := _enemy.global_transform.affine_inverse()
	var count := {}
	var aabb := AABB()
	var first := true
	for i in samples.size():
		var bone := _bind_bone[binds[i]]
		if _limb_for_bone(bone) >= 0:
			continue
		var w: Vector3 = mats[binds[i]] * samples[i]
		var local := inv * w
		if first:
			aabb = AABB(local, Vector3.ZERO)
			first = false
		else:
			aabb = aabb.expand(local)
		count[bone] = int(count.get(bone, 0)) + 1
	if first:
		return
	var torso := -1
	var most := -1
	for b in count.keys():
		if int(count[b]) > most:
			most = int(count[b])
			torso = b
	_anatomy = CreatureAnatomy.build(profile.anatomy, aabb.size * 0.5, blood_color, blood_glow)
	var attach := BoneAttachment3D.new()
	_skeleton.add_child(attach)
	attach.bone_idx = torso
	attach.add_child(_anatomy)
	_anatomy.global_transform = Transform3D(_enemy.global_basis.orthonormalized(), _enemy.to_global(aabb.get_center()))


# ---------------------------------------------------------------- picking

func _bind_matrix(bind: int) -> Transform3D:
	var bone := _bind_bone[bind] if bind < _bind_bone.size() else -1
	var pose := _skeleton.get_bone_global_pose(bone) if bone >= 0 else Transform3D()
	return _skeleton.global_transform * pose * _skin.get_bind_pose(bind)


func _all_bind_matrices() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var sg := _skeleton.global_transform
	for i in _bind_bone.size():
		var bone := _bind_bone[i]
		var pose := _skeleton.get_bone_global_pose(bone) if bone >= 0 else Transform3D()
		out.append(sg * pose * _skin.get_bind_pose(i))
	return out


## Where a shot along `dir` through `world_pos` enters and leaves the mesh.
## The capsule is not the animal, so the surface is found from rest samples
## posed by their dominant bone.
func _resolve(world_pos: Vector3, dir: Vector3, kind: StringName) -> Dictionary:
	var samples := _samples
	var binds := _sample_bind
	if samples.is_empty():
		return {}
	var mats := _all_bind_matrices()
	var origin := world_pos - dir * 3.0
	var tol := 0.09 * _body_scale() + (0.08 if kind == &"blast" else 0.0)
	var best_in := -1
	var t_in := INF
	var best_out := -1
	var t_out := -INF
	var closest := -1
	var closest_d := INF
	var point_mode := kind == &"blunt" or kind == &"blast"
	for i in samples.size():
		if _severed_bind(binds[i]):
			continue
		var w: Vector3 = mats[binds[i]] * samples[i]
		if point_mode:
			var dd := w.distance_squared_to(world_pos)
			if dd < closest_d:
				closest_d = dd
				closest = i
			continue
		var rel := w - origin
		var t := rel.dot(dir)
		var perp := (rel - dir * t).length()
		if perp < closest_d:
			closest_d = perp
			closest = i
		if perp < tol:
			if t < t_in:
				t_in = t
				best_in = i
			if t > t_out:
				t_out = t
				best_out = i
	if best_in < 0:
		best_in = closest
	if best_in < 0:
		return {}
	var out := {
		"entry_rest": samples[best_in], "entry_bind": binds[best_in],
		"entry_world": mats[binds[best_in]] * samples[best_in],
	}
	if not point_mode and best_out >= 0 and best_out != best_in and t_out - t_in > 0.08:
		out["exit_rest"] = samples[best_out]
		out["exit_bind"] = binds[best_out]
		out["exit_world"] = mats[binds[best_out]] * samples[best_out]
	return out


func _severed_bind(bind: int) -> bool:
	if _severed.is_empty():
		return false
	var bone := _bind_bone[bind]
	for s in _severed.keys():
		if _is_in_subtree(bone, s):
			return true
	return false


# ---------------------------------------------------------------- baking

## Poses the triangles whose vertices belong to bones `keep` accepts into a
## static mesh centred on its own origin. CUSTOM0 is carried, so the wounds
## the shader draws stay where they were.
func _bake(keep: Callable, need_two: bool) -> Dictionary:
	var mats := _all_bind_matrices()
	# One lookup per bind instead of a Callable call per vertex.
	var accept := PackedByteArray()
	accept.resize(_bind_bone.size())
	for b in _bind_bone.size():
		accept[b] = 1 if keep.call(_bind_bone[b]) else 0
	var surfaces: Array = []
	var out_materials: Array = []
	var owned: Array[bool] = []
	for layer in _layers:
		# A layered part (Suit__Shin_L) belongs to its bone: take it whole or skip it.
		var part_bone := _skeleton.find_bone(String(layer["part"])) if String(layer["part"]) != "" else -1
		if need_two and part_bone >= 0 and not keep.call(part_bone):
			continue
		for surf in layer["data"]["surfaces"]:
			surfaces.append(surf)
			owned.append(part_bone >= 0)
		out_materials.append_array(layer["materials"])
	if not need_two:
		for mi in _gear:
			if is_instance_valid(mi):
				for surf in _wound_mesh(mi.mesh)["surfaces"]:
					surfaces.append(surf)
					owned.append(false)
				for g in mi.mesh.get_surface_count():
					out_materials.append(mi.get_active_material(g))
	var out_mesh := ArrayMesh.new()
	var aabb := AABB()
	var first := true
	var posed_surfaces: Array = []
	for si in surfaces.size():
		var surf: Dictionary = surfaces[si]
		var any := false
		for b in (surf["binds"] as PackedInt32Array):
			if accept[b] == 1:
				any = true
				break
		if not any:
			posed_surfaces.append([PackedVector3Array(), PackedVector3Array(), PackedFloat32Array(),
				PackedVector2Array(), {}, PackedInt32Array(), PackedInt32Array(), need_two])
			continue
		var verts: PackedVector3Array = surf["vertex"]
		var normals: PackedVector3Array = surf["normal"]
		var bones: PackedInt32Array = surf["bones"]
		var weights: PackedFloat32Array = surf["weights"]
		var indices: PackedInt32Array = surf["index"]
		var uvs: PackedVector2Array = surf["uv"]
		var dom: PackedInt32Array = surf["dominant"]
		var stride := 4
		if weights.size() < verts.size() * 4:
			continue
		var pv := PackedVector3Array()
		var pn := PackedVector3Array()
		var pc := PackedFloat32Array()
		var puv := PackedVector2Array()
		var remap := {}
		var tri_count := indices.size() / 3
		for t in tri_count:
			var hits := 0
			if owned[si]:
				hits = 3
			else:
				hits = accept[dom[indices[t * 3]]] + accept[dom[indices[t * 3 + 1]]] + accept[dom[indices[t * 3 + 2]]]
			if hits < (2 if need_two else 3):
				continue
			for k in 3:
				var vi := indices[t * 3 + k]
				if not remap.has(vi):
					var p := Vector3.ZERO
					var n := Vector3.ZERO
					var w0 := weights[vi * stride]
					if w0 > 0.92:
						# Rigid enough: one bone is the whole answer.
						var m0: Transform3D = mats[bones[vi * stride]]
						p = m0 * verts[vi]
						n = m0.basis * normals[vi]
						stride = 0
					for j in stride:
						var wgt := weights[vi * stride + j]
						if wgt <= 0.0:
							continue
						var m: Transform3D = mats[bones[vi * stride + j]]
						p += (m * verts[vi]) * wgt
						n += (m.basis * normals[vi]) * wgt
					stride = 4
					remap[vi] = pv.size()
					pv.append(p)
					pn.append(n.normalized())
					pc.append_array([verts[vi].x, verts[vi].y, verts[vi].z, 1.0])
					if not uvs.is_empty():
						puv.append(uvs[vi])
					if first:
						aabb = AABB(p, Vector3.ZERO)
						first = false
					else:
						aabb = aabb.expand(p)
		posed_surfaces.append([pv, pn, pc, puv, remap, indices, dom, need_two])
	if first:
		return {}
	var centre := aabb.get_center()
	for s in posed_surfaces.size():
		var e: Array = posed_surfaces[s]
		var pv: PackedVector3Array = e[0]
		var remap: Dictionary = e[4]
		var indices: PackedInt32Array = e[5]
		var idx := PackedInt32Array()
		for t in indices.size() / 3:
			var ok := true
			for k in 3:
				if not remap.has(indices[t * 3 + k]):
					ok = false
					break
			if ok:
				for k in 3:
					idx.append(remap[indices[t * 3 + k]])
		for i in pv.size():
			pv[i] -= centre
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		if pv.is_empty() or idx.is_empty():
			# Keep surface indices aligned with the body's materials.
			pv = PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
			e[1] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP])
			e[2] = PackedFloat32Array([0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1])
			e[3] = PackedVector2Array()
			idx = PackedInt32Array([0, 1, 2])
		arrays[Mesh.ARRAY_VERTEX] = pv
		arrays[Mesh.ARRAY_NORMAL] = e[1]
		arrays[Mesh.ARRAY_CUSTOM0] = e[2]
		if not (e[3] as PackedVector2Array).is_empty():
			arrays[Mesh.ARRAY_TEX_UV] = e[3]
		arrays[Mesh.ARRAY_INDEX] = idx
		out_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
			Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return {"mesh": out_mesh, "origin": centre, "aabb": AABB(aabb.position - centre, aabb.size),
		"materials": out_materials}


## Layered models: copy the skeleton with only this limb's part meshes, frozen
## in the current pose. No per-vertex work, every layer and wound kept.
func _clone_limb(set: Dictionary) -> Dictionary:
	var copy := _skeleton.duplicate(0) as Skeleton3D
	var keep_count := 0
	for child in copy.get_children():
		var mi := child as MeshInstance3D
		var part := String(child.name).get_slice("__", 1) if String(child.name).contains("__") else ""
		var b := _skeleton.find_bone(part)
		if mi != null and b >= 0 and set.has(b) and not String(child.name).begins_with("Gear__"):
			mi.skeleton = NodePath("..")
			keep_count += 1
			continue
		copy.remove_child(child)
		child.free()
	if keep_count == 0:
		copy.free()
		return {}
	# Source overrides were per-node, so the duplicate already carries the
	# wounded materials; point it at the parts' current (possibly unique) ones.
	for layer in _layers:
		var src: MeshInstance3D = layer["mi"]
		var dst := copy.get_node_or_null(NodePath(src.name)) as MeshInstance3D
		if dst != null:
			var mats: Array[ShaderMaterial] = layer["materials"]
			for si in mats.size():
				dst.set_surface_override_material(si, mats[si])
	var aabb := AABB()
	var first := true
	for b in set.keys():
		var p := (_skeleton.global_transform * _skeleton.get_bone_global_pose(b)).origin
		if first:
			aabb = AABB(p, Vector3.ZERO)
			first = false
		else:
			aabb = aabb.expand(p)
	aabb = aabb.grow(0.06)
	var centre := aabb.get_center()
	var holder := Node3D.new()
	holder.add_child(copy)
	copy.transform = Transform3D(Basis(), -centre) * _skeleton.global_transform
	return {"node": holder, "origin": centre, "aabb": AABB(aabb.position - centre, aabb.size)}


# ---------------------------------------------------------------- caches

## The creature mesh again, with rest positions in CUSTOM0 for the wound
## shader, plus the downsampled surface samples used to place wounds.
static func _wound_mesh(source: Mesh) -> Dictionary:
	var key := source.get_rid().get_id()
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var mesh := ArrayMesh.new()
	var samples := PackedVector3Array()
	var sample_bind := PackedInt32Array()
	var surfaces: Array = []
	var total := 0
	for s in source.get_surface_count():
		total += (source.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var step := maxi(1, total / SAMPLE_BUDGET)
	for s in source.get_surface_count():
		var arrays := source.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES] if arrays[Mesh.ARRAY_BONES] != null else PackedInt32Array()
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS] if arrays[Mesh.ARRAY_WEIGHTS] != null else PackedFloat32Array()
		var custom := PackedFloat32Array()
		custom.resize(verts.size() * 4)
		var dominant := PackedInt32Array()
		dominant.resize(verts.size())
		var stride := 4 if verts.size() > 0 and bones.size() >= verts.size() * 4 else 0
		for i in verts.size():
			custom[i * 4] = verts[i].x
			custom[i * 4 + 1] = verts[i].y
			custom[i * 4 + 2] = verts[i].z
			custom[i * 4 + 3] = 1.0
			var best := 0
			var best_w := -1.0
			for j in stride:
				if weights[i * stride + j] > best_w:
					best_w = weights[i * stride + j]
					best = bones[i * stride + j]
			dominant[i] = best
			if i % step == 0:
				samples.append(verts[i])
				sample_bind.append(best)
		arrays[Mesh.ARRAY_CUSTOM0] = custom
		var format: int = source.surface_get_format(s) & ~Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES
		format &= ~(Mesh.ARRAY_FORMAT_CUSTOM_MASK << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		if format & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS:
			flags |= Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if indices.is_empty():
			indices.resize(verts.size())
			for i in verts.size():
				indices[i] = i
		surfaces.append({
			"vertex": verts,
			"normal": arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array(),
			"uv": arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array(),
			"bones": bones, "weights": weights, "index": indices, "dominant": dominant,
			"binds": _unique_ints(dominant),
		})
	var data := {"mesh": mesh, "samples": samples, "sample_bind": sample_bind, "surfaces": surfaces}
	_mesh_cache[key] = data
	return data


func _shared_skin(source: Material, tint: Color, hole_scale := 1.0) -> ShaderMaterial:
	var base := Color.WHITE
	var rough := 0.75
	var metal := 0.0
	var emission := Color.BLACK
	var std := source as BaseMaterial3D
	if std != null:
		base = std.albedo_color
		rough = std.roughness
		metal = std.metallic
		if std.emission_enabled:
			emission = std.emission * std.emission_energy_multiplier
	var albedo := Color(base.r * tint.r, base.g * tint.g, base.b * tint.b)
	var key := "%s|%s|%s|%.3f|%.4f|%d|%s|%.2f|%s" % [albedo.to_html(false),
		profile.resource_path if profile.resource_path != "" else profile.anatomy,
		element_color.to_html(), element_energy, _rest_unit, element_pattern, blood_color.to_html(),
		hole_scale, emission.to_html()]
	if _material_cache.has(key):
		return _material_cache[key]
	var m := ShaderMaterial.new()
	m.shader = SKIN_SHADER
	m.set_shader_parameter("albedo_tint", albedo)
	m.set_shader_parameter("roughness_amt", rough)
	m.set_shader_parameter("metallic_amt", metal)
	m.set_shader_parameter("hole_scale", hole_scale)
	m.set_shader_parameter("base_emission", Color(emission.r, emission.g, emission.b))
	_apply_common(m)
	_material_cache[key] = m
	return m


func _apply_common(m: ShaderMaterial) -> void:
	m.set_shader_parameter("slime", profile.slime)
	m.set_shader_parameter("blood_color", blood_color)
	m.set_shader_parameter("blood_glow", blood_glow)
	m.set_shader_parameter("flesh_color", profile.flesh_color)
	m.set_shader_parameter("cavity_color", profile.cavity_color)
	m.set_shader_parameter("rest_unit", 1.0 / maxf(0.000001, _rest_unit))
	m.set_shader_parameter("element_color", element_color)
	m.set_shader_parameter("element_energy", element_energy)
	m.set_shader_parameter("element_pattern", element_pattern)


## Converts every skinned mesh of a model ahead of play, so the first spawn of
## an archetype does not pay for it mid-fight.
static func prewarm_model(model: Node) -> void:
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.skin != null and mi.mesh != null and not String(mi.name).begins_with("Gear__"):
			_wound_mesh(mi.mesh)


static func _unique_ints(values: PackedInt32Array) -> PackedInt32Array:
	var seen := {}
	for v in values:
		seen[v] = true
	return PackedInt32Array(seen.keys())


static func clear_caches() -> void:
	_mesh_cache.clear()
	_material_cache.clear()
