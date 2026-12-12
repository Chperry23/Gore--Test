@tool
class_name ElementDef
extends Resource
## One elemental buff for the Elemental Keys level: how it looks, how it bleeds,
## what it does to you, and the key it guards. Every art hook is a plain export
## so final art can be dropped in without code: leave a texture or scene empty
## and the built-in placeholder is used.

@export var id: StringName = &"fire"
@export var display_name := "Fire"
@export_group("Look")
## Body colour the creature is pushed toward, and how far.
@export var tint := Color(1.0, 0.4, 0.15)
@export_range(0.0, 1.0) var tint_strength := 0.35
## Rim glow and skin pattern colour.
@export var glow_color := Color(1.0, 0.45, 0.1)
@export_range(0.0, 4.0) var rim_energy := 1.4
## 1 magma cracks, 2 rime, 3 crawling lightning, 4 toxic blotches.
@export_enum("none", "magma", "rime", "lightning", "toxic") var skin_pattern := 1
@export_group("Blood")
@export var blood_color := Color(1.0, 0.35, 0.05)
@export_range(0.0, 6.0) var blood_glow := 2.5
## How much the element overrides the creature's own blood (0 keep, 1 replace).
@export_range(0.0, 1.0) var blood_mix := 0.6
@export_group("Particles and light")
@export var particle_color := Color(1.0, 0.55, 0.15)
## Optional sprite for the aura particles. Empty uses a soft round glow.
@export var particle_texture: Texture2D
## Aura drift: positive rises (embers), negative falls (snow, drips).
@export_range(-4.0, 4.0) var particle_gravity := 1.6
@export_range(0.0, 8.0) var particle_speed := 0.6
@export_range(0, 64) var particle_amount := 18
@export_range(0.02, 0.4) var particle_size := 0.08
@export var light_color := Color(1.0, 0.5, 0.2)
@export_range(0.0, 6.0) var light_energy := 1.4
## Cycles through these colours instead of a fixed glow (the prismatic boss).
@export var cycle_colors: Array[Color] = []
@export_group("Gameplay")
@export_range(0.5, 3.0) var health_scale := 1.0
@export_range(0.5, 2.0) var speed_scale := 1.0
@export_range(0.5, 2.0) var damage_scale := 1.0
## What a hit does to the player: burn and poison tick damage, chill slows, shock jolts.
@export_enum("none", "burn", "chill", "shock", "poison") var on_hit := "burn"
@export_range(0.0, 30.0) var on_hit_strength := 4.0
@export_range(0.0, 10.0) var on_hit_seconds := 3.0
## What dying does: explode, frost nova, lightning arc or a toxic pool.
@export_enum("none", "explode", "nova", "arc", "pool") var on_death := "explode"
@export_range(0.0, 60.0) var on_death_damage := 14.0
@export_range(0.5, 8.0) var on_death_radius := 3.0
@export_group("Key")
@export var key_name := "Ember Key"
## Optional authored key model. Empty uses assets/keys/key_placeholder.tscn.
@export var key_scene: PackedScene
## Optional HUD icon. Empty draws a coloured socket.
@export var key_icon: Texture2D


const PATH := "res://data/elements"
static var _all: Array[ElementDef] = []


static func all() -> Array[ElementDef]:
	if _all.is_empty():
		for resource in ContentFiles.load_all(PATH):
			var def := resource as ElementDef
			if def != null:
				_all.append(def)
		_all.sort_custom(func(a: ElementDef, b: ElementDef) -> bool: return String(a.id) < String(b.id))
	return _all


static func by_id(id: StringName) -> ElementDef:
	for def in all():
		if def.id == id:
			return def
	return null


## The buffs that can sit on ordinary enemies and guard keys.
static func key_elements() -> Array[ElementDef]:
	var out: Array[ElementDef] = []
	for def in all():
		if def.cycle_colors.is_empty():
			out.append(def)
	return out


## The elements whose keys are guarded this run: the ones with authored key
## models first, so every run shows the real keys; placeholders fill any gap.
static func guarded_elements() -> Array[ElementDef]:
	var authored: Array[ElementDef] = []
	var rest: Array[ElementDef] = []
	for def in key_elements():
		if def.key_scene != null:
			authored.append(def)
		else:
			rest.append(def)
	return authored + rest
