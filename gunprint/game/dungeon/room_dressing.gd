@tool
class_name RoomDressing
extends RefCounted
## Adds the non-structural life to a room: corner torches, the centre fill,
## solid kit props and the authored KayKit prefabs.
##
## Dressing never builds architecture or population. It reads the shell's
## footprint and reserved spots, and claims a spot before it places anything so
## the next phase cannot put an enemy inside a brazier.

const KAYKIT_BRAZIER := preload("res://scenes/props/kaykit_brazier.tscn")
const KAYKIT_BANNER := preload("res://scenes/props/kaykit_banner.tscn")
const KAYKIT_BARREL := preload("res://scenes/props/kaykit_barrel.tscn")
const KAYKIT_RUBBLE := preload("res://scenes/props/kaykit_rubble.tscn")
const FLAME_SCENE := preload("res://scenes/vfx/torch_flame.tscn")
const ROOM_ATMOSPHERE := preload("res://scenes/vfx/room_atmosphere.tscn")


## Instantiate and free the authored prop scenes once per floor so their meshes,
## materials and particle resources are imported before the first room build.
## Nothing is kept: the point is the resource load, not a second cache.
static func prewarm() -> void:
	for scene in [KAYKIT_BRAZIER, KAYKIT_BANNER, KAYKIT_BARREL, KAYKIT_RUBBLE,
			FLAME_SCENE, ROOM_ATMOSPHERE]:
		var node := (scene as PackedScene).instantiate()
		if node != null:
			node.free()

## Props worth colliding with. Floor scraps (skulls, cobwebs) stay walk-over so
## a cluttered room never becomes a minefield of tiny blockers.
const SOLID_PROPS := ["Column", "Column2", "Crate", "Barrel", "Table_Small",
	"Vase", "Statue_Horse"]
## Kit dressing is authored at wildly different scales; anything taller than this
## is fitted down so it cannot grow through the ceiling.
const PROP_MAX_HEIGHT := 2.6
## A prop collider is a hair inside its visible mesh so sliding past it does not
## snag on a box wider than the wood.
const PROP_COLLIDER_INSET := 0.92
const PROP_CENTER_CLEARANCE := 2.5
const BARREL_CENTER_CLEARANCE := 5.0
## Bosses spawn at the shell's safe centre point, not the old 75% mark. Keep
## props out of that actual reveal area instead of protecting a stale spot.
const BOSS_REVEAL_CLEARANCE := 3.5
## Props use a bounded palette instead of per-prop jitter. The old jitter made a
## fresh material for every crate, and the material cache then retained one per
## room for the rest of the run. Three authored tints keep the variation while
## keeping the material set finite.
const PROP_TINTS: Array[Color] = [
	Color(0.42, 0.30, 0.18),
	Color(0.46, 0.32, 0.19),
	Color(0.50, 0.35, 0.22),
]

## These defaults mirror Room's exported knobs. Room overwrites them from the
## inspector (or the room template) before calling build().
var kind := RoomTypes.Kind.COMBAT
var zone := 0
var depth := 1
var prop_models: Array[String] = ["Column", "Column2", "Crate", "Barrel",
	"Vase", "Skull", "Table_Small", "Statue_Horse"]
var prop_count_base := 3
var prop_count_step := 1
var torch_energy := 2.0
var torch_range := 11.0
var center_fill_energy := 1.1
var kaykit_dressing := true
var kaykit_braziers := 2
var kaykit_banners := 2
var kaykit_barrels := 1
## The rubble pile is 8 m wide at source scale; it is available as a prefab for
## special rooms but off by default because it can dominate a normal arena.
var kaykit_rubble := 0
## Set by Room from its authored blueprint. When present, the layout phase places
## exactly this instead of composing an archetype.
var blueprint: RoomBlueprint
## False for a measure-only room: the floor stays clear so a movement test is
## measuring physics instead of the current archetype's geometry.
var compose_layout := true
## -1 lets the seed pick. A non-negative value is Room's forced archetype.
var layout_override := -1

## Textured stone is darker than the old flat colours, and SDFGI removes some
## of the flat ambient lift. A small uniform gain restores the torch pools
## without turning every room into a daylight box.
const LIGHT_GAIN := 1.18
## The flame sprite and the torch's real light must sit at the same height, or
## the pool visibly comes from above the fire.
const TORCH_FLAME_HEIGHT := 0.23

var _host: Node3D
var _shell: RoomShell
var _rng: RandomNumberGenerator
var _torch_material: StandardMaterial3D
var _flicker_lights: Array[Light3D] = []
var _brazier_spots: Array[Vector3] = []
var _decal_pool: DecalPool


func _init(host: Node3D, shell: RoomShell, rng: RandomNumberGenerator) -> void:
	_host = host
	_shell = shell
	_rng = rng


## Lights first, then KayKit, then ordinary props. The collidable KayKit pieces
## must be in the reservation map before regular props choose spots.
func build() -> void:
	# Authored spawns are pinned before any procedural prop picks a spot, so a
	# barrel or brazier cannot land on one while the blueprint's own props are
	# still being built.
	_reserve_blueprint_spawns()
	_build_lights()
	if blueprint != null:
		# Authored pieces go down first so the procedural ambient pass can see and
		# avoid them. Placing this after the ambient pass made _place() silently drop
		# an authored crate that happened to sit near a procedural brazier.
		_build_blueprint()
		_build_kaykit_dressing()
	else:
		_build_kaykit_dressing()
		_build_layout()
	_add_atmosphere()
	_add_ground_detail()
	_add_flicker()


func _build_lights() -> void:
	# One post material for every corner: four identical torches should not mean
	# four draw materials.
	_torch_material = DungeonMaterials.wood_material(Color(0.24, 0.19, 0.14), 0.75)
	var corners := [
		Vector3(1.4, 0.0, 1.4),
		Vector3(_shell.width - 1.4, 0.0, 1.4),
		Vector3(1.4, 0.0, _shell.depth - 1.4),
		Vector3(_shell.width - 1.4, 0.0, _shell.depth - 1.4),
	]
	# A dim centre fill keeps props legible between the corner pools without
	# flattening the room: torches still own the mood.
	var fill := DungeonKit.add_omni_light(_host,
		Vector3(_shell.width * 0.5, _shell.wall_height * 0.7, _shell.depth * 0.5),
		_torch_color().lerp(Color(1.0, 0.9, 0.8), 0.5), center_fill_energy * LIGHT_GAIN,
		maxf(16.0, maxf(_shell.width, _shell.depth) * 0.8), 1.2, "fill")
	fill.light_volumetric_fog_energy = 0.55

	for corner in corners:
		# Keep spawns and props out of the torch posts.
		_shell.reserve_spot(corner)
		var torch := DungeonKit.add_omni_light(_host,
			corner + Vector3(0, _shell.wall_height * TORCH_FLAME_HEIGHT + 0.22, 0),
			_torch_color(), torch_energy * LIGHT_GAIN, torch_range, 1.4, "torch")
		torch.light_volumetric_fog_energy = 2.2
		_flicker_lights.append(torch)
		_add_torch_post(corner)
		_add_torch_flame(corner)
	_add_chandelier()


## A kit post. Four posts are cheap enough as individual static instances;
## merging them changed the SDFGI contribution and the lighting reads, so the
## draw-call experiment kept only the shadow-caster trims.
func _add_torch_post(corner: Vector3) -> void:
	var post := MeshInstance3D.new()
	var post_mesh := DungeonKit.mesh("Torch")
	if post_mesh != null:
		post.mesh = post_mesh
		post.material_override = _torch_material
		post.position = corner + Vector3(0, 0.02, 0)
		post.rotation_degrees.y = rad_to_deg(atan2(-corner.x, -corner.z))
		post.scale = Vector3.ONE * 1.1
		_host.add_child(post)


## A kit post's animated flame. The sprite, not a lit cone, is what reads as
## fire from every angle.
func _add_torch_flame(corner: Vector3) -> void:
	var flame := FLAME_SCENE.instantiate() as AnimatedSprite3D
	flame.position = corner + Vector3(0, _shell.wall_height * TORCH_FLAME_HEIGHT, 0)
	# The light pool was reading well but the fire itself was a pinprick at room
	# distance; the sprite, not the light, is what says "torch" from across an
	# arena.
	flame.scale = Vector3.ONE * _rng.randf_range(1.05, 1.30)
	_host.add_child(flame)


func _torch_color() -> Color:
	match zone:
		1:
			return Color(0.45, 0.85, 0.75)
		2:
			return Color(1.0, 0.55, 0.25)
		_:
			# A little less red than the old lamp: with the albedo desaturated, the
			# fire keeps the room warm without turning every wall the same orange.
			return Color(1.0, 0.76, 0.50)


## The centre fill light used to hang on nothing. An iron ring of four candles
## gives it a visible source and lights the coffer beams from below, which is
## the only angle that makes a beam read as a beam. Uses the existing fill
## light; the fixture itself adds no light to the room.
func _add_chandelier() -> void:
	var root := Node3D.new()
	root.name = "Chandelier"
	root.position = Vector3(_shell.width * 0.5, 0.0, _shell.depth * 0.5)
	_host.add_child(root)
	var ring_y := _shell.wall_height * 0.67
	var chain_top := _shell.wall_height - 0.16
	var iron := DungeonMaterials.iron_material()
	var wax := DungeonMaterials.wax_material()
	var chain := _chandelier_mesh(CylinderMesh.new(), iron)
	var chain_mesh := chain.mesh as CylinderMesh
	chain_mesh.top_radius = 0.018
	chain_mesh.bottom_radius = 0.018
	chain_mesh.height = chain_top - ring_y
	chain_mesh.radial_segments = 6
	chain_mesh.rings = 1
	chain.position = Vector3(0.0, ring_y + (chain_top - ring_y) * 0.5, 0.0)
	root.add_child(chain)
	var hub := _chandelier_mesh(CylinderMesh.new(), iron)
	var hub_mesh := hub.mesh as CylinderMesh
	hub_mesh.top_radius = 0.07
	hub_mesh.bottom_radius = 0.07
	hub_mesh.height = 0.10
	hub_mesh.radial_segments = 8
	hub_mesh.rings = 1
	hub.position = Vector3(0.0, ring_y, 0.0)
	root.add_child(hub)
	var ring := _chandelier_mesh(TorusMesh.new(), iron)
	var ring_mesh := ring.mesh as TorusMesh
	ring_mesh.inner_radius = 0.66
	ring_mesh.outer_radius = 0.74
	ring_mesh.rings = 24
	ring_mesh.ring_segments = 8
	ring.position = Vector3(0.0, ring_y, 0.0)
	root.add_child(ring)
	# Four spokes, four candles and four flames: one MultiMesh each for the
	# iron and the wax, and the flame scene the torches already use.
	var spoke_transforms: Array = []
	var candle_transforms: Array = []
	var candle_mesh := CylinderMesh.new()
	candle_mesh.top_radius = 0.035
	candle_mesh.bottom_radius = 0.042
	candle_mesh.height = 0.18
	candle_mesh.radial_segments = 8
	candle_mesh.rings = 1
	for i in 4:
		var angle := TAU * (float(i) / 4.0) + PI * 0.25
		var direction := Vector3(cos(angle), 0.0, sin(angle))
		spoke_transforms.append(Transform3D(
			Basis(Vector3.UP, -angle).scaled(Vector3(0.70, 0.035, 0.035)),
			direction * 0.35 + Vector3(0.0, ring_y, 0.0)))
		candle_transforms.append(Transform3D(
			Basis(), direction * 0.70 + Vector3(0.0, ring_y + 0.11, 0.0)))
		var flame := FLAME_SCENE.instantiate() as AnimatedSprite3D
		flame.position = direction * 0.70 + Vector3(0.0, ring_y + 0.24, 0.0)
		flame.scale = Vector3.ONE * 0.55
		flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(flame)
	var spokes := MultiMesh.new()
	spokes.transform_format = MultiMesh.TRANSFORM_3D
	spokes.mesh = BoxMesh.new()
	spokes.instance_count = spoke_transforms.size()
	for i in spoke_transforms.size():
		spokes.set_instance_transform(i, spoke_transforms[i])
	var spoke_instance := MultiMeshInstance3D.new()
	spoke_instance.name = "Spokes"
	spoke_instance.multimesh = spokes
	spoke_instance.material_override = iron
	spoke_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spoke_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	root.add_child(spoke_instance)
	var candles := MultiMesh.new()
	candles.transform_format = MultiMesh.TRANSFORM_3D
	candles.mesh = candle_mesh
	candles.instance_count = candle_transforms.size()
	for i in candle_transforms.size():
		candles.set_instance_transform(i, candle_transforms[i])
	var candle_instance := MultiMeshInstance3D.new()
	candle_instance.name = "Candles"
	candle_instance.multimesh = candles
	candle_instance.material_override = wax
	candle_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	candle_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	root.add_child(candle_instance)


## A chandelier is small, still geometry; its shadow-map cost is pure overhead
## from four distant torches, so it never casts.
func _chandelier_mesh(mesh: Mesh, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	return instance


## Which composition a combat room uses. Deterministic from the room seed, and
## named so a test can assert that a floor really produces authored space.
enum Layout { DAIS, PILLARS, BALCONY, CROSS, CLUSTER }

var layout := Layout.DAIS
var layout_name := "dais"


## Composed layouts instead of a random prop field. A room is a place with a
## route through it: three floor planes at most (0 / 0.45 / 0.9 / 2.4 m), cover
## where a fight needs it, and exactly one readable way up. The old scatter of
## three random props in a 24x18 box read as an empty square with furniture in
## it, because it was one.
func _build_layout() -> void:
	if not compose_layout:
		return
	if blueprint != null:
		_build_blueprint()
		return
	if kind in [RoomTypes.Kind.START, RoomTypes.Kind.SHOP]:
		# The hub is a workshop, not an arena: the stations own the floor space.
		_scatter_cover(1)
		return
	layout = _pick_layout()
	layout_name = Layout.keys()[layout].to_lower()
	match layout:
		Layout.PILLARS:
			_layout_pillars()
		Layout.BALCONY:
			_layout_balcony()
		Layout.CROSS:
			_layout_cross()
		Layout.CLUSTER:
			_layout_cluster()
		_:
			_layout_dais()
	_scatter_cover(prop_count_base + (depth % 3) * prop_count_step)


## Hand-authored rooms. Placement is a list, not a composition, because the
## author already made every compositional decision in the file.
func _build_blueprint() -> void:
	for entry in blueprint.platforms:
		var position: Vector3 = entry.get("position", Vector3.ZERO)
		var size: Vector2 = entry.get("size", Vector2(4.0, 4.0))
		var height := float(entry.get("height", PlatformKit.STEP_HEIGHT))
		match String(entry.get("kind", "slab")):
			"ramp":
				PlatformKit.ramp(_host, _shell, position,
					entry.get("direction", Vector3.FORWARD), float(entry.get("run", 4.0)),
					size.x, height, zone)
			"stair":
				PlatformKit.stair_run(_host, _shell, position,
					entry.get("direction", Vector3.FORWARD), float(entry.get("run", 4.0)),
					size.x, height, zone)
			"deck":
				PlatformKit.deck(_host, _shell, Vector2(position.x, position.z), size,
					height, zone)
			_:
				PlatformKit.slab(_host, _shell, Vector2(position.x, position.z), size,
					height, zone)
	for entry in blueprint.placements:
		var spot: Vector3 = entry.get("position", Vector3.ZERO)
		var yaw := float(entry.get("yaw", 0.0))
		var scene_id := String(entry.get("scene", ""))
		if not scene_id.is_empty():
			_place_kaykit(scene_id, spot, yaw)
			continue
		var model := String(entry.get("mesh", ""))
		if model.is_empty():
			continue
		_place(model, spot.x, spot.z, yaw, spot.y)
		# Claim the authored prop so procedural barrels and the exit search avoid it.
		# Authored rooms do not run the enemy packer (their spawns are pinned), so
		# this does not shrink a wave.
		_shell.reserve_spot(Vector3(spot.x, 0.2, spot.z))


## Authored KayKit pieces reuse the same prefabs the procedural dressing uses.
## The blueprint stores an id, not a path, so a file can only name the shipped
## prefab set. A brazier is a real light source, so it also joins the flicker
## list and claims its floor spot like a procedural one.
func _place_kaykit(scene_id: String, spot: Vector3, yaw: float) -> void:
	var scene: PackedScene = null
	match scene_id:
		"brazier":
			scene = KAYKIT_BRAZIER
		"banner":
			scene = KAYKIT_BANNER
		"barrel":
			scene = KAYKIT_BARREL
	if scene == null:
		push_warning("blueprint %s names unknown KayKit scene '%s'" % [blueprint.id, scene_id])
		return
	var piece := scene.instantiate() as Node3D
	piece.position = spot
	piece.rotation_degrees.y = yaw
	if scene_id == "banner":
		_set_shadow_casting(piece, false)
	_host.add_child(piece)
	_shell.reserve_spot(Vector3(spot.x, 0.2, spot.z))
	if scene_id == "brazier":
		_brazier_spots.append(spot)
		var light := piece.get_node_or_null("Light") as Light3D
		if light != null:
			light.light_energy *= LIGHT_GAIN
			light.light_volumetric_fog_energy = 1.8
			GIContract.configure_static_light(light)
			DisplaySettings.register_light(light, "brazier")
			_flicker_lights.append(light)


## Bosses need their centre and reveal lane empty, so a boss room gets the
## colonnade: columns break sightlines without a raised centre to hide behind.
## Treasure rooms get the crate chain, which turns a small room into a climb.
func _pick_layout() -> int:
	if layout_override >= 0 and layout_override < Layout.size():
		return layout_override
	if kind == RoomTypes.Kind.BOSS:
		return Layout.PILLARS
	if kind in [RoomTypes.Kind.TREASURE, RoomTypes.Kind.SECRET]:
		return Layout.CLUSTER
	return _rng.randi_range(0, Layout.size() - 1)


## A 0.45 m centre dais: one jump from the floor, cover around the rim, and a
## second ring of columns that breaks the long diagonal sightline.
func _layout_dais() -> void:
	var center := Vector2(_shell.width * 0.5, _shell.depth * 0.5)
	PlatformKit.slab(_host, _shell, center, Vector2(8.0, 8.0),
		PlatformKit.STEP_HEIGHT, zone)
	for i in 4:
		var angle := TAU * (float(i) / 4.0) + 0.35
		# Outside the 8x8 block's 4 m half-extent, with room for a ~1 m prop: at
		# (4.6, 4.0) the rim crates sat 0.2-0.3 m inside the stone.
		# 1.5 m out from the 8x8 block, not 0.7: a rim crate tighter than an
		# enemy's 0.76 m capsule turned the north face into a trap with no way past.
		var rim := center + Vector2(cos(angle), sin(angle)) * Vector2(6.3, 5.9)
		_place("Crate" if i % 2 == 0 else "Barrel", rim.x, rim.y, rad_to_deg(angle))
	for i in 4:
		var angle := TAU * (float(i + 1) / 4.0) - 0.5
		var post := center + Vector2(cos(angle), sin(angle)) * Vector2(9.0, 6.6)
		_place("Column", post.x, post.y, 0.0)


## The colonnade: six columns on a grid, plus a low centre block so the middle
## of the arena is contested rather than empty. No route above 0.45 m, which is
## what keeps a boss fight readable.
func _layout_pillars() -> void:
	for i in 3:
		var x := _shell.width * (0.28 + 0.22 * float(i))
		for j in 2:
			var z := _shell.depth * (0.34 + 0.32 * float(j))
			if _near_brazier(x, z):
				z += 2.2
			_place("Column2" if j == 0 else "Column", x, z, 0.0)
	# A boss needs its reveal lane: the centre block and its crates would put the
	# boss inside a plinth before the fight starts.
	if kind == RoomTypes.Kind.BOSS:
		return
	PlatformKit.slab(_host, _shell,
		Vector2(_shell.width * 0.5, _shell.depth * 0.5), Vector2(4.4, 4.4),
		PlatformKit.STEP_HEIGHT, zone)
	# Clear of the 4.4 m centre block by 3.0 m. At +-3.4 the crates left a 0.74 m
	# slot against the block, which is narrower than the enemy capsule.
	_place("Crate", _shell.width * 0.5 - 5.2, _shell.depth * 0.5, 0.0)
	_place("Crate", _shell.width * 0.5 + 5.2, _shell.depth * 0.5, 0.0)


## A mezzanine on the z = 0 wall, reached by one stair run at the far end, with
## cover underneath it. This is the room's third floor plane: the balcony is a
## vantage point, the stair is the only way up, and both are lit by the existing
## braziers instead of new signage.
func _layout_balcony() -> void:
	var depth := 3.6
	var height := PlatformKit.MEZZANINE_HEIGHT
	var inset := 1.2
	var stair_x := _shell.width * 0.80
	var stair_width := 2.4
	PlatformKit.balcony(_host, _shell, 0, height, depth, _shell.width - 2.4, zone)
	# The parapet is split around the stair arrival. It has no collider, but a lip
	# across the stair opening would read as a wall at the top of the only route.
	var left := stair_x - stair_width * 0.5
	var right := stair_x + stair_width * 0.5
	var west_size := left - inset
	var east_size := _shell.width - inset - right
	PlatformKit.parapet(_host, Vector3(inset + west_size * 0.5, height, depth + 0.2),
		Vector2(west_size, 0.3), zone)
	PlatformKit.parapet(_host, Vector3(right + east_size * 0.5, height, depth + 0.2),
		Vector2(east_size, 0.3), zone)
	# The deck is inset 0.2 m from the wall, so its front face is at depth + 0.2.
	# The stair has to meet that face, not the nominal depth, or the last 0.2 m is
	# a wall (the capsule stalled at 1.64 m against it, measured).
	var face := depth + 0.2
	# The player is a capsule with no step-up, so any vertical face at the deck's
	# edge is a wall: a stair that ends level with the deck stalled at 2.09 m and
	# a flush landing at 2.08 m (both measured). The stair therefore tops out
	# 0.15 m above the deck at its face, so the capsule walks up and over the
	# 20.6-degree bevel below. A drop needs no clearance, only a rise does.
	var run := 3.6
	var overshoot := 0.15
	PlatformKit.stair_run(_host, _shell,
		Vector3(stair_x, 0.0, face + run), Vector3(0.0, 0.0, -1.0),
		run, stair_width, height + overshoot, zone)
	# A 20.6-degree bevel smooths the step from the deck up to the stair head.
	# The 0.15 m head is already climbable by the capsule's rounded bottom: with
	# the bevel removed the descent still walked down (measured), so the bevel is
	# a smoothing detail, not what makes the descent possible.
	PlatformKit.ramp(_host, _shell, Vector3(stair_x, height, face - 0.4),
		Vector3(0.0, 0.0, 1.0), 0.4, stair_width, overshoot, zone)
	for i in 3:
		_place("Crate", _shell.width * (0.2 + 0.22 * float(i)), 1.9, 0.0)


## Two raised walkways crossing at the middle. Each arm is reached by a 0.45 m
## step at its end, so the route is: floor -> step -> walkway. The second arm
## sits 2 cm lower so the crossing does not z-fight the first.
func _layout_cross() -> void:
	var center := Vector2(_shell.width * 0.5, _shell.depth * 0.5)
	# Three segments per arm with 2 m gaps, not one 20 m wall: a ground enemy has
	# to be able to walk through the cross, and the gaps read as the places the
	# player drops through. A solid arm splits the enemy population in two.
	# The span comes from the shell, not from a 24 m assumption: the same function
	# has to fit a 20x14 template without poking through a wall.
	var gap := 2.0
	# 3 m end margins, not 2 m: a 1.4 m gap to the wall left the enemy capsule
	# 0.3 m of clearance and the steering could not thread it, so the arm became
	# a trap at its end. 2.4 m is a proper walk-through gap.
	var run_x := _shell.width - 6.0
	var segment_x := (run_x - 2.0 * gap) / 3.0
	for i in 3:
		var x := 3.0 + segment_x * 0.5 + float(i) * (segment_x + gap)
		PlatformKit.slab(_host, _shell, Vector2(x, center.y), Vector2(segment_x, 3.0),
			PlatformKit.LOW_HEIGHT, zone)
	# The vertical arms meet the horizontal walkway flush, at the same 0.9 m, so the
	# cross is one continuous platform. Leaving a gap at the junction made each arm
	# a dead-end island: the player could see the crossing and not reach it.
	var band := 1.5  # half the horizontal walkway's 3 m depth
	var near_end := 2.0
	var near_join := center.y - band
	if near_join - near_end > 1.0:
		PlatformKit.slab(_host, _shell, Vector2(center.x, (near_end + near_join) * 0.5),
			Vector2(3.0, near_join - near_end), PlatformKit.LOW_HEIGHT, zone)
	var far_join := center.y + band
	var far_end := _shell.depth - 2.0
	if far_end - far_join > 1.0:
		PlatformKit.slab(_host, _shell, Vector2(center.x, (far_join + far_end) * 0.5),
			Vector2(3.0, far_end - far_join), PlatformKit.LOW_HEIGHT, zone)
	# One 0.45 m step at each arm end: the walkway is 0.9 m, which is one jump
	# from a step and unreachable from the floor (apex 0.59 m). Each step is flush
	# with the measured arm end, never 10 cm into the wall.
	PlatformKit.slab(_host, _shell, Vector2(1.0, center.y), Vector2(2.0, 2.2),
		PlatformKit.STEP_HEIGHT, zone)
	PlatformKit.slab(_host, _shell, Vector2(_shell.width - 1.0, center.y),
		Vector2(2.0, 2.2), PlatformKit.STEP_HEIGHT, zone)
	PlatformKit.slab(_host, _shell, Vector2(center.x, 1.0), Vector2(2.2, 2.0),
		PlatformKit.STEP_HEIGHT, zone)
	PlatformKit.slab(_host, _shell, Vector2(center.x, _shell.depth - 1.0),
		Vector2(2.2, 2.0), PlatformKit.STEP_HEIGHT, zone)


## Crates as a staircase: 0.45 -> 0.9 -> 1.35, each step one jump from the last,
## ending on a ledge that looks over the room. The only route to the top is the
## chain, which makes the corner a small platforming puzzle instead of clutter.
func _layout_cluster() -> void:
	var base := Vector2(_shell.width * 0.22, _shell.depth * 0.28)
	PlatformKit.slab(_host, _shell, base, Vector2(3.2, 3.2),
		PlatformKit.STEP_HEIGHT, zone)
	PlatformKit.slab(_host, _shell, base + Vector2(3.0, 0.0), Vector2(2.8, 2.8),
		PlatformKit.LOW_HEIGHT, zone)
	PlatformKit.slab(_host, _shell, base + Vector2(6.6, 0.0), Vector2(4.6, 3.4),
		PlatformKit.HIGH_HEIGHT, zone)
	# The lip sits on the outer edge of the ledge, not across its middle: in the
	# middle it reads as a wall the player walks through (the parapet is a
	# silhouette with no collider).
	PlatformKit.parapet(_host, Vector3(base.x + 8.85, PlatformKit.HIGH_HEIGHT,
		base.y), Vector2(0.3, 3.4), zone)
	_place("Barrel", base.x - 1.8, base.y + 2.4, 0.0)
	_place("Barrel", base.x + 3.0, base.y + 2.4, 0.0)
	_place("Table_Small", base.x + 6.6, base.y + 2.6, 0.0)


## Loose dress pieces. Placement avoids the braziers, which are claimed before a
## layout runs; platform footprints are reserved in the shell, so content that
## spawns through it is filtered by the packer rather than here.
## This is what keeps two rooms with the same layout from being identical
## without returning to a random field of furniture.
func _scatter_cover(count: int) -> void:
	var boss_point := Vector3.INF
	if kind == RoomTypes.Kind.BOSS:
		boss_point = _shell.boss_spawn_position()
	for i in count:
		if prop_models.is_empty():
			return
		var model: String = prop_models[_rng.randi_range(0, prop_models.size() - 1)]
		var mesh := DungeonKit.mesh(model)
		if mesh == null:
			continue
		var position := _shell.random_floor_position(_rng, PROP_CENTER_CLEARANCE,
			boss_point, BOSS_REVEAL_CLEARANCE if kind == RoomTypes.Kind.BOSS else 0.0)
		if position == Vector3.INF:
			return
		_add_prop(model, mesh, position)


## Deterministic placement helper for the composed layouts. It skips a spot that
## would clip a brazier or a platform, because those already claimed their floor.
func _place(model: String, x: float, z: float, yaw_degrees := -1.0,
		height := 0.0) -> void:
	if _near_brazier(x, z):
		return
	var mesh := DungeonKit.mesh(model)
	if mesh == null:
		return
	_add_prop(model, mesh, Vector3(x, 0.0, z), yaw_degrees, height)


func _near_brazier(x: float, z: float, clearance := 1.8) -> bool:
	for spot in _brazier_spots:
		if Vector2(spot.x - x, spot.z - z).length() < clearance:
			return true
	return false


## Authored spawns are pinned before the procedural dressing runs. A fixed
## brazier spot that would cover one is skipped rather than dropping the enemy
## inside a collidable prop.
## True when a fixed procedural spot would overlap an authored placement.
func _authored_placement_near(spot: Vector3, clearance := 1.8) -> bool:
	if blueprint == null:
		return false
	for entry in blueprint.placements:
		var p: Vector3 = entry.get("position", Vector3.ZERO)
		if Vector2(p.x - spot.x, p.z - spot.z).length() < clearance:
			return true
	return false


func _authored_spawn_near(spot: Vector3, clearance := 1.8) -> bool:
	if blueprint == null:
		return false
	for spawn in blueprint.enemy_spawns:
		if Vector2(spawn.x - spot.x, spawn.z - spot.z).length() < clearance:
			return true
	return false


func _reserve_blueprint_spawns() -> void:
	if blueprint == null:
		return
	for spawn in blueprint.enemy_spawns:
		_shell.reserve_spot(spawn)


## Places one kit prop and, for the solid set, a collider that follows the mesh
## exactly. Some pieces are authored metres from their own origin (the horse
## statue starts 4 m down +z), so the mesh and the box are both anchored by the
## AABB instead of the empty pivot.
func _add_prop(model: String, mesh: Mesh, position: Vector3, yaw_degrees := -1.0,
		base_height := 0.0) -> void:
	var aabb := mesh.get_aabb()
	var fit := minf(1.0, PROP_MAX_HEIGHT / maxf(aabb.size.y, 0.01))
	var offset := Vector3(
		-aabb.get_center().x * fit,
		-aabb.position.y * fit,
		-aabb.get_center().z * fit)
	var pivot := Node3D.new()
	pivot.name = "Prop"
	# The AABB offset already lands the prop base at its origin; base_height is 0
	# for procedural floor props and the platform top for an authored raised prop.
	pivot.position = Vector3(position.x, base_height, position.z)
	pivot.rotation_degrees.y = (yaw_degrees if yaw_degrees >= 0.0
		else _rng.randf_range(0.0, 360.0))
	_host.add_child(pivot)
	# The exit well searches this list so it cannot land inside a crate or
	# column. It stays out of the enemy packer: the authored wave was built
	# against the existing prop set and reserving every prop shrank it.
	_shell.reserve_exit_spot(Vector3(position.x, 0.2, position.z))

	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = DungeonMaterials.prop_material(model,
		PROP_TINTS[_rng.randi_range(0, PROP_TINTS.size() - 1)], 0.8, zone)
	instance.position = offset
	instance.scale = Vector3.ONE * fit
	# Skulls, cobwebs and other walk-over scraps do not need a shadow pass; the
	# silhouette-critical solid props keep theirs.
	if not model in SOLID_PROPS:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pivot.add_child(instance)
	if model in SOLID_PROPS:
		_add_prop_collision(pivot, aabb, fit)


## A box that follows the rendered mesh: same pivot, same rotation, same
## footprint. Reusing the AABB is what keeps a rotated table from leaving an
## invisible corner in the floor and a visible plank you can walk through.
func _add_prop_collision(pivot: Node3D, aabb: AABB, fit: float) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	# A hair inside the visual bounds so sliding past a barrel does not snag on
	# a collider wider than the wood.
	box.size = Vector3(aabb.size.x * fit * PROP_COLLIDER_INSET, aabb.size.y * fit,
		aabb.size.z * fit * PROP_COLLIDER_INSET)
	shape.shape = box
	shape.position = Vector3(0.0, aabb.size.y * fit * 0.5, 0.0)
	body.add_child(shape)
	pivot.add_child(body)


func _build_kaykit_dressing() -> void:
	if not kaykit_dressing:
		return
	# Ambient stays procedural in authored rooms too; each fixed brazier/banner
	# skips a spot that would overlap an authored prop or an authored platform.
	_build_braziers()
	_build_banners()
	# Keep the boss reveal clear; barrels and rubble would break the silhouette.
	if kind == RoomTypes.Kind.BOSS:
		return
	_scatter_kaykit(KAYKIT_BARREL, kaykit_barrels, BARREL_CENTER_CLEARANCE)
	_scatter_kaykit(KAYKIT_RUBBLE, kaykit_rubble, RoomShell.SPAWN_CLEARANCE)


## Standing torches in the middle third of the arena: corner torches alone left
## a 24 m room with a dark centre. Their bases are reserved so props and enemies
## cannot spawn inside the stone. The hub skips them: the two stations own that
## floor space, and a brazier at 26% would grow through the printer table.
func _build_braziers() -> void:
	if kind == RoomTypes.Kind.START:
		return
	var spots := [
		Vector3(_shell.width * 0.26, 0.0, _shell.depth * 0.26),
		Vector3(_shell.width * 0.74, 0.0, _shell.depth * 0.74),
	]
	for i in mini(kaykit_braziers, spots.size()):
		if _authored_spawn_near(spots[i]) or _authored_placement_near(spots[i], 1.8) \
				or _shell.is_reserved_near(spots[i], 1.5):
			continue
		var brazier := KAYKIT_BRAZIER.instantiate() as Node3D
		brazier.position = spots[i]
		brazier.rotation_degrees.y = _rng.randf_range(0.0, 360.0)
		_host.add_child(brazier)
		_brazier_spots.append(Vector3(spots[i].x, 0.0, spots[i].z))
		var brazier_light := brazier.get_node_or_null("Light") as Light3D
		if brazier_light != null:
			brazier_light.light_energy *= LIGHT_GAIN
			brazier_light.light_volumetric_fog_energy = 1.8
			GIContract.configure_static_light(brazier_light)
			DisplaySettings.register_light(brazier_light, "brazier")
			_flicker_lights.append(brazier_light)
		_shell.reserve_spot(Vector3(brazier.position.x, 0.0, brazier.position.z))


## Banners are pure wall dressing; they sit off the doorway centre line.
func _build_banners() -> void:
	var spots := [
		[Vector3(_shell.width * 0.28, 0.0, 0.02), 0.0],
		[Vector3(_shell.width * 0.72, 0.0, _shell.depth - 0.02), 180.0],
	]
	for i in mini(kaykit_banners, spots.size()):
		if _authored_spawn_near(spots[i][0], 1.5) \
				or _authored_placement_near(spots[i][0], 1.0):
			continue
		var banner := KAYKIT_BANNER.instantiate() as Node3D
		banner.position = spots[i][0]
		banner.rotation_degrees.y = spots[i][1]
		# Banners hang flat on the wall; their tiny shadow adds a shadow-pass
		# draw without changing the room silhouette.
		_set_shadow_casting(banner, false)
		_host.add_child(banner)


## Dust, embers and (in Crypt) low mist. The emitters are cosmetic and seeded by
## the room layout, so they never touch the gameplay RNG.
func _set_shadow_casting(root: Node, enabled: bool) -> void:
	for child in root.get_children():
		if child is GeometryInstance3D:
			(child as GeometryInstance3D).cast_shadow = (
				GeometryInstance3D.SHADOW_CASTING_SETTING_ON if enabled
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		_set_shadow_casting(child, enabled)


func _add_atmosphere() -> void:
	if Engine.is_editor_hint():
		return
	var atmosphere := ROOM_ATMOSPHERE.instantiate() as RoomAtmosphere
	if atmosphere == null:
		return
	_host.add_child(atmosphere)
	atmosphere.configure(Vector3(_shell.width, _shell.wall_height, _shell.depth),
		zone, _brazier_spots)


## Floor grime is common; Crypt gets reflective puddles and Forge gets soot
## scars. `random_decor_position` never reserves a spot, so a stain cannot
## shrink the room's legal enemy area.
func _add_ground_detail() -> void:
	if Engine.is_editor_hint():
		return
	_decal_pool = DecalPool.new()
	_decal_pool.name = "Decals"
	_host.add_child(_decal_pool)
	for i in 6:
		var spot := _shell.random_decor_position(_rng, 2.0)
		if spot != Vector3.INF:
			_decal_pool.add_ground("grime", spot, _rng.randf_range(1.1, 2.2))
	if zone == 1:
		for i in 3:
			var puddle := _shell.random_decor_position(_rng, 2.0)
			if puddle != Vector3.INF:
				_decal_pool.add_ground("puddle", puddle, _rng.randf_range(1.6, 2.9))
	elif zone == 2:
		for i in 3:
			var scorch := _shell.random_decor_position(_rng, 2.0)
			if scorch != Vector3.INF:
				_decal_pool.add_ground("scorch", scorch, _rng.randf_range(1.2, 2.1))


## The flicker is added after props so its phase seed cannot shift the seeded
## layout stream that enemies and props share.
func _add_flicker() -> void:
	if Engine.is_editor_hint() or _flicker_lights.is_empty():
		return
	var flicker := LightFlicker.new()
	flicker.name = "LightFlicker"
	_host.add_child(flicker)
	var phase_seed := fmod(_shell.width * 17.0 + _shell.depth * 7.0, 6.28)
	flicker.setup(_flicker_lights, phase_seed)


## Barrels and rubble follow the same scatter rule; keeping it in one function
## is why adding a new kit prop does not mean copying the loop again.
func _scatter_kaykit(scene: PackedScene, count: int, clearance: float) -> void:
	for i in count:
		var spot := _shell.random_floor_position(_rng, clearance)
		if spot == Vector3.INF:
			break
		var piece := scene.instantiate() as Node3D
		piece.position = Vector3(spot.x, 0.0, spot.z)
		piece.rotation_degrees.y = _rng.randf_range(0.0, 360.0)
		_host.add_child(piece)
