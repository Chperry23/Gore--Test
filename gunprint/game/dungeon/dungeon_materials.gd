@tool
class_name DungeonMaterials
extends RefCounted
## Triplanar PBR materials for the dungeon kit.
##
## The kit OBJs ship without UVs (no `vt` records), so a conventional texture
## import would sample one corner of every tile. Triplanar mapping needs no UVs
## and, on the shell, world-space projection makes adjacent wall and floor
## instances line up instead of repeating a tile-local seam.
##
## Textures are CC0 Poly Haven 1K sets (see THIRD-PARTY.md). The zone palette is
## multiplied over the albedo so the existing Stone/Crypt/Forge colour direction
## survives the photo texture instead of being replaced by it.

const PBR_DIR := "res://assets/dungeon/pbr"

## One floor and one wall set per zone. Crypt shares no set with Stone so the
## two floors read differently even before the lighting changes.
const ZONE_TEXTURES: Array[Dictionary] = [
	{"floor": "cobblestone_floor_04", "wall": "castle_wall_slates"},
	{"floor": "cobblestone_floor_07", "wall": "castle_wall_varriation"},
	{"floor": "metal_plate", "wall": "broken_wall"},
]
const WOOD := "wood_planks"
const STONE_PROPS := ["Column", "Column2", "Statue_Horse", "Pedestal", "Stairs_Modular"]

## Per-zone surface response. Crypt's low-roughness floor is what lets SSR show
## torchlight in the wet stone; Forge's slight metallic gives the plate floor a
## harder, hotter highlight without making it a mirror.
const ZONE_SURFACE: Array[Dictionary] = [
	{
		"floor_roughness": 0.92, "floor_metallic": 0.0, "floor_scale": 0.34,
		"wall_roughness": 0.96, "wall_metallic": 0.0, "wall_scale": 0.40,
	},
	{
		"floor_roughness": 0.32, "floor_metallic": 0.0, "floor_scale": 0.32,
		"wall_roughness": 0.86, "wall_metallic": 0.0, "wall_scale": 0.42,
	},
	{
		"floor_roughness": 0.55, "floor_metallic": 0.35, "floor_scale": 0.46,
		"wall_roughness": 0.92, "wall_metallic": 0.05, "wall_scale": 0.44,
	},
]

## Four fixed brightness variations preserve the hand-laid look the old per-tile
## jitter gave, while letting one material serve every tile in a bucket.
const FLOOR_VARIANT_GAIN: Array[float] = [1.0, 0.94, 1.06, 0.97]

static var _cache := {}


## Load one zone's floor/wall PBR sets and build every material variant the
## room shell can ask for. Called once per floor, never from the door path: a
## first room otherwise pays for the 1K JPG imports and material compilation
## inside its synchronous build.
static func prewarm_zone(zone: int, floor_palette: Color, wall_palette: Color) -> void:
	for variant in FLOOR_VARIANT_GAIN.size():
		floor_material(zone, variant, floor_palette)
		wall_material(zone, variant, wall_palette)
	ceiling_material(zone, wall_palette)
	trim_material(zone, wall_palette)
	door_trim_material(zone, wall_palette)
	tunnel_material(zone, wall_palette)
	beam_material(zone, wall_palette)
	wax_material()
	# Torch posts and the two common prop palettes. Their textures come from the
	# same wall/wood sets, so this is material creation, not another image load.
	wood_material(Color(0.24, 0.19, 0.14), 0.75)
	wood_material(Color(0.42, 0.30, 0.18), 0.80)
	prop_material("Column", Color(0.42, 0.30, 0.18), 0.8, zone)
	prop_material("Crate", Color(0.46, 0.32, 0.19), 0.8, zone)
	passage_material(zone)
	gate_material(zone)
	iron_material()
	bronze_material()


## Static caches survive scene changes on purpose: materials are shared by every
## room and tracelessly freed when no mesh references them. Probes call this
## after the world is gone; the game keeps the bounded cache for the session.
static func clear_cache() -> void:
	_cache.clear()


static func floor_material(zone: int, variant: int, palette: Color) -> StandardMaterial3D:
	var z := clampi(zone, 0, ZONE_TEXTURES.size() - 1)
	var v := posmod(variant, FLOOR_VARIANT_GAIN.size())
	var key := "floor:%d:%d:%s" % [z, v, palette.to_html(false)]
	if _cache.has(key):
		return _cache[key]
	var surface: Dictionary = ZONE_SURFACE[z]
	var made := _build(ZONE_TEXTURES[z]["floor"],
		_tint(palette) * FLOOR_VARIANT_GAIN[v],
		float(surface["floor_roughness"]), float(surface["floor_metallic"]),
		float(surface["floor_scale"]), true)
	_cache[key] = made
	return made


static func wall_material(zone: int, variant: int, palette: Color) -> StandardMaterial3D:
	var z := clampi(zone, 0, ZONE_TEXTURES.size() - 1)
	var v := posmod(variant, FLOOR_VARIANT_GAIN.size())
	var key := "wall:%d:%d:%s" % [z, v, palette.to_html(false)]
	if _cache.has(key):
		return _cache[key]
	var surface: Dictionary = ZONE_SURFACE[z]
	var made := _build(ZONE_TEXTURES[z]["wall"],
		_tint(palette) * FLOOR_VARIANT_GAIN[v],
		float(surface["wall_roughness"]), float(surface["wall_metallic"]),
		float(surface["wall_scale"]), true)
	_cache[key] = made
	return made


## The ceiling is the same stone as the walls, deliberately darker so it closes
## the room without becoming a second light source. It still takes torchlight
## and SDFGI bounce instead of reading as a black hole; the old 0.42 darkening
## crushed it to a featureless lid once the beams took the direct light.
static func ceiling_material(zone: int, palette: Color) -> StandardMaterial3D:
	var z := clampi(zone, 0, ZONE_TEXTURES.size() - 1)
	var key := "ceiling:%d:%s" % [z, palette.to_html(false)]
	if _cache.has(key):
		return _cache[key]
	var made := _build(ZONE_TEXTURES[z]["wall"],
		_tint(palette).darkened(0.28), 1.0, 0.0, 0.46, true)
	_cache[key] = made
	return made


## Dressed stone for the plinth, cornice, pilasters, door frames, ceiling beams
## and sills. The rubble-set wall texture is deliberately busy; a lighter, less
## saturated ashlar tone separates the architecture from it instead of adding
## one more orange surface to the same field.
static func trim_material(zone: int, palette: Color) -> StandardMaterial3D:
	var z := clampi(zone, 0, ZONE_TEXTURES.size() - 1)
	var key := "trim:%d:%s" % [z, palette.to_html(false)]
	if _cache.has(key):
		return _cache[key]
	var dressed := _tint(palette).lerp(Color(0.64, 0.62, 0.57), 0.58)
	var made := _build(ZONE_TEXTURES[z]["wall"], dressed, 0.88, 0.0, 0.68, true)
	# A trace of self-light keeps the plinth and cornice legible in a room lit
	# from one side; it is far below the glow threshold.
	made.emission_enabled = true
	made.emission = Color(0.035, 0.030, 0.022)
	_cache[key] = made
	return made


## The door surround is the one piece of trim that must read first at room
## distance: a lighter, warmer dressed stone with a trace of self-light so the
## opening is framed even when the torches are behind the player.
static func door_trim_material(zone: int, palette: Color) -> StandardMaterial3D:
	var z := clampi(zone, 0, ZONE_TEXTURES.size() - 1)
	var key := "door_trim:%d:%s" % [z, palette.to_html(false)]
	if _cache.has(key):
		return _cache[key]
	var dressed := _tint(palette).lerp(Color(0.72, 0.68, 0.59), 0.64)
	var made := _build(ZONE_TEXTURES[z]["wall"], dressed, 0.86, 0.0, 0.54, true)
	made.emission_enabled = true
	made.emission = Color(0.10, 0.080, 0.055)
	_cache[key] = made
	return made


## The short passage behind a doorway. A lit back wall fills the opening and
## reads as a flat gray panel, so the recess is almost black and the depth cue
## is a small warm slit at the far end instead.
static func tunnel_material(zone: int, palette: Color) -> StandardMaterial3D:
	var z := clampi(zone, 0, ZONE_TEXTURES.size() - 1)
	var key := "tunnel:%d:%s" % [z, palette.to_html(false)]
	if _cache.has(key):
		return _cache[key]
	var made := _build(ZONE_TEXTURES[z]["wall"],
		_tint(palette).darkened(0.50), 1.0, 0.0, 0.62, true)
	_cache[key] = made
	return made


## The far end of a door passage: one small emissive slit, warm in Stone and
## Forge, cold in Crypt. It spends no light and never fills the aperture the
## way an emissive back wall did; it is read as a lit corridor beyond.
static func passage_material(zone: int) -> StandardMaterial3D:
	var z := clampi(zone, 0, ZONE_TEXTURES.size() - 1)
	var key := "passage:%d" % z
	if _cache.has(key):
		return _cache[key]
	var glow := Color(1.0, 0.62, 0.32) if z != 1 else Color(0.36, 0.80, 0.74)
	var made := StandardMaterial3D.new()
	made.albedo_color = Color(0.02, 0.015, 0.01)
	made.roughness = 1.0
	made.emission_enabled = true
	made.emission = glow * 1.15
	made.emission_energy_multiplier = 1.0
	made.disable_receive_shadows = true
	_cache[key] = made
	return made


## Ceiling ribs use a finer, darker cut of the same stone. The wall texture at
## beam scale reads as timber planks; tightening the projection and keeping the
## tone near the slab makes the coffer grid read as carved stone.
static func beam_material(zone: int, palette: Color) -> StandardMaterial3D:
	var z := clampi(zone, 0, ZONE_TEXTURES.size() - 1)
	var key := "beam:%d:%s" % [z, palette.to_html(false)]
	if _cache.has(key):
		return _cache[key]
	var made := _build(ZONE_TEXTURES[z]["wall"],
		_tint(palette).darkened(0.16), 0.94, 0.0, 0.86, true)
	_cache[key] = made
	return made


## Hanging ironwork: the chandelier ring, chain and spokes. Untextured on
## purpose; a tiled stone normal map on a 3 mm bar reads as noise at eye level.
static func iron_material() -> StandardMaterial3D:
	if _cache.has("iron"):
		return _cache["iron"] as StandardMaterial3D
	var made := StandardMaterial3D.new()
	made.albedo_color = Color(0.075, 0.068, 0.060)
	made.metallic = 0.85
	made.roughness = 0.44
	made.metallic_specular = 0.60
	_cache["iron"] = made
	return made


## Banner hanger: a warm bronze that catches the torch pool. The old dark wood
## rod disappeared into the wall at room distance.
static func bronze_material() -> StandardMaterial3D:
	if _cache.has("bronze"):
		return _cache["bronze"] as StandardMaterial3D
	var made := StandardMaterial3D.new()
	made.albedo_color = Color(0.46, 0.32, 0.16)
	made.metallic = 0.65
	made.roughness = 0.38
	made.metallic_specular = 0.70
	_cache["bronze"] = made
	return made


## Candle wax for the chandelier. A little emission keeps the stubs readable
## against the dark ceiling without spending another light.
static func wax_material() -> StandardMaterial3D:
	if _cache.has("wax"):
		return _cache["wax"] as StandardMaterial3D
	var made := StandardMaterial3D.new()
	made.albedo_color = Color(0.78, 0.70, 0.55)
	made.roughness = 0.62
	made.emission_enabled = true
	made.emission = Color(0.10, 0.07, 0.035)
	_cache["wax"] = made
	return made


## Props either belong to the room's stone family (columns, statue) or to the
## shared timber set. Callers pass one of RoomDressing's fixed tints, so the
## cache is bounded by model x zone x palette rather than by prop count.
static func prop_material(model: String, color: Color, roughness: float,
		zone: int) -> StandardMaterial3D:
	var z := clampi(zone, 0, ZONE_TEXTURES.size() - 1)
	var slug: String = ZONE_TEXTURES[z]["wall"] if model in STONE_PROPS else WOOD
	var key := "prop:%s:%s:%.3f:%d" % [model, color.to_html(false), roughness, z]
	if _cache.has(key):
		return _cache[key] as StandardMaterial3D
	var made := _build(slug, _tint(color), roughness, 0.0, 0.62, false)
	_cache[key] = made
	return made


static func wood_material(color: Color, roughness: float) -> StandardMaterial3D:
	var key := "wood:%s:%.3f" % [color.to_html(false), roughness]
	if _cache.has(key):
		return _cache[key] as StandardMaterial3D
	var made := _build(WOOD, _tint(color), roughness, 0.0, 0.70, false)
	_cache[key] = made
	return made


static func gate_material(zone: int) -> StandardMaterial3D:
	var z := clampi(zone, 0, ZONE_TEXTURES.size() - 1)
	var key := "gate:%d" % z
	if _cache.has(key):
		return _cache[key]
	var made := _build(WOOD, Color(0.20, 0.15, 0.12), 0.82, 0.0, 0.80, false)
	_cache[key] = made
	return made


## Maps a flat zone colour onto the texture's mid-grey so the palette's hue is
## preserved without crushing the albedo to near-black. The photo atlas is
## already warm, so a quarter of the palette's chroma is replaced with its own
## luminance: the torches, not the albedo, carry the orange.
static func _tint(palette: Color) -> Color:
	var luma := palette.r * 0.2126 + palette.g * 0.7152 + palette.b * 0.0722
	var stone := palette.lerp(Color(luma, luma, luma), 0.26)
	var average := (stone.r + stone.g + stone.b) / 3.0
	var gain := clampf(0.50 / maxf(average, 0.05), 0.6, 2.0)
	return Color(
		clampf(stone.r * gain, 0.0, 1.0),
		clampf(stone.g * gain, 0.0, 1.0),
		clampf(stone.b * gain, 0.0, 1.0))


static func _build(slug: String, tint: Color, roughness: float, metallic: float,
		scale: float, world_triplanar: bool) -> StandardMaterial3D:
	var made := StandardMaterial3D.new()
	var albedo := _texture(slug, "diff")
	var normal := _texture(slug, "nor_gl")
	made.albedo_texture = albedo
	made.albedo_color = tint
	if normal != null:
		made.normal_enabled = true
		made.normal_texture = normal
		made.normal_scale = 0.85
	made.roughness = roughness
	made.metallic = metallic
	made.uv1_triplanar = true
	made.uv1_world_triplanar = world_triplanar
	made.uv1_scale = Vector3.ONE * scale
	made.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	made.texture_repeat = true
	return made


static func _texture(slug: String, map: String) -> Texture2D:
	var path := "%s/%s/%s_%s_1k.jpg" % [PBR_DIR, slug, slug, map]
	if not ResourceLoader.exists(path):
		return null
	return ResourceLoader.load(path, "Texture2D", ResourceLoader.CACHE_MODE_REUSE) as Texture2D
