class_name EnemyModels
extends RefCounted
## Creature meshes for the six dungeon archetypes, from Quaternius' CC0 Easy
## Enemies pack (`assets/enemies`, see THIRD-PARTY.md).
##
## Each model is scaled by its EnemyDef's `model_scale`, then by the authored
## body size, so the collision, reach and silhouette all describe the same
## animal and every silhouettes value lives with the archetype resource.

## Paths, not preloaded scenes: preloading all four creatures kept every rig's
## meshes and materials alive for the whole session, even when that archetype
## never spawned. The scene cache is filled on first use and warmed once per
## floor, so a room transition never performs a cold GLB load.
const MODEL_PATHS := {
	&"thrall": "res://assets/enemies/Rat.glb",
	&"brute": "res://assets/enemies/Frog.glb",
	&"archer": "res://assets/enemies/Wasp.glb",
	&"boss_stone": "res://assets/enemies/Spider.glb",
	&"boss_crypt": "res://assets/enemies/Wasp.glb",
	&"boss_forge": "res://assets/enemies/Frog.glb",
	&"sump": "res://assets/enemies/Sump07.glb",
}

## The body sizes the scale table was tuned against. An EnemyDef edit scales the
## creature proportionally, so collision and silhouette stay together.
const BASE_SIZE := {
	&"thrall": 1.45,
	&"brute": 2.0,
	&"archer": 1.7,
	&"boss_stone": 3.4,
	&"boss_crypt": 2.6,
	&"boss_forge": 3.0,
	&"sump": 1.9,
}

const HOVER := {&"archer": 0.65}


static var _scene_cache := {}
static var _gore_warmed := {}


## Load the four creature resources once. Called at floor build so the first
## room of a new floor, not every doorway, pays for the cold resource load.
static func prewarm() -> void:
	for path in MODEL_PATHS.values():
		var packed := _load_scene(str(path))
		if packed != null and not _gore_warmed.has(path):
			_gore_warmed[path] = true
			var model := packed.instantiate()
			CreatureBody.prewarm_model(model)
			model.free()


## Process-scoped cache; probes call this after the world is gone. Normal room
## transitions deliberately reuse the loaded PackedScenes.
static func clear_scene_cache() -> void:
	_scene_cache.clear()


static func _load_scene(path: String) -> PackedScene:
	if _scene_cache.has(path):
		return _scene_cache[path] as PackedScene
	var packed := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_REUSE) as PackedScene
	_scene_cache[path] = packed
	return packed


## A hovering rig is authored around its flight centre rather than its feet, so
## its collider has to follow the rendered body instead of standing on the floor.
static func is_flying(type_id: String) -> bool:
	return HOVER.has(StringName(type_id))


static func spawn(type_id: String, body_size: Vector3, model_scale: float = 1.0) -> Node3D:
	var key := StringName(type_id)
	var path: String = MODEL_PATHS.get(key, MODEL_PATHS[&"thrall"])
	var packed := _load_scene(path)
	var model: Node3D = packed.instantiate() as Node3D if packed != null else Node3D.new()
	var holder := Node3D.new()
	holder.name = "Creature"
	holder.add_child(model)

	var base: float = BASE_SIZE.get(key, 1.45)
	var size_factor := body_size.y / maxf(0.01, base)
	model.scale = Vector3.ONE * size_factor * model_scale
	# The pack faces +Z; the enemy's forward is -Z.
	model.rotation_degrees.y = 180.0
	holder.position.y = float(HOVER.get(key, 0.0))

	# Enemy.gd owns animation state: it picks Idle/Walk/Run/Flying/Attack/Death
	# from the brain and movement, instead of freezing on the first clip.
	return holder
