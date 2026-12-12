@tool
class_name DungeonKit
extends RefCounted
## The shared pieces every generated room builds from.
##
## Meshes are cached once per run because a room is rebuilt on every visit, but
## the source resources are loaded uncached so clearing the cache actually
## releases their render resources at shutdown.
##
## Materials stay per-room: their colours come from the room's zone palette and
## jitter, so two rooms should not share them.

static var _mesh_cache := {}


## Tests and clean shutdowns release the shared kit meshes; the cache is
## rebuilt on demand, so this never affects gameplay.
static func clear_mesh_cache() -> void:
	_mesh_cache.clear()


static func mesh(model: String) -> Mesh:
	if _mesh_cache.has(model):
		return _mesh_cache[model]
	var loaded: Mesh = null
	var path := "res://assets/dungeon/kit/%s.obj" % model
	if ResourceLoader.exists(path):
		var resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if resource is Mesh:
			loaded = resource
	_mesh_cache[model] = loaded
	return loaded


static func emissive(color: Color, energy: float) -> StandardMaterial3D:
	var made := StandardMaterial3D.new()
	# Albedo stays dark so the emissive term, not the room lights, gives the
	# colour: a white-albedo flame clips to paper under four torches.
	made.albedo_color = color.darkened(0.7)
	made.emission_enabled = true
	made.emission = color
	made.emission_energy_multiplier = energy
	return made


## Every room light registers with the quality profile. The role decides whether
## that profile is allowed to spend a shadow map on it: braziers and the
## perimeter torches are the only candidates.
static func add_omni_light(parent: Node3D, position: Vector3, color: Color,
		energy: float, omni_range: float, attenuation: float,
		role: String = "prop") -> OmniLight3D:
	var light := OmniLight3D.new()
	light.position = position
	light.light_color = color
	light.light_energy = energy
	light.omni_range = omni_range
	light.omni_attenuation = attenuation
	light.shadow_enabled = false
	# A room fixture is spawned once and never moves, so its SDFGI contribution
	# can be cached instead of making the probe volume refresh every frame.
	GIContract.configure_static_light(light)
	parent.add_child(light)
	DisplaySettings.register_light(light, role)
	return light
