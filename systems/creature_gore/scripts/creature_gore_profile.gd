@tool
class_name CreatureGoreProfile
extends Resource
## How one creature bleeds, tears and comes apart: blood, flesh, internals and
## which bones can be severed. One file per archetype in data/gore, looked up by
## the EnemyDef id; species defaults live in [method for_id] so a missing file
## still gives the right animal.

## mammal | amphibian | arachnid | insect. Picks the internals CreatureAnatomy builds.
## layered: the model carries its own Suit__/Muscle__/Bone__ meshes, so no
## organs are generated.
@export_enum("mammal", "amphibian", "arachnid", "insect", "layered") var anatomy := "mammal"
@export_group("Blood")
@export var blood_color := Color(0.42, 0.02, 0.03)
## Emission on blood, droplets and splats. 0 is plain blood, 2+ reads as glowing ichor.
@export_range(0.0, 6.0) var blood_glow := 0.0
## Droplet stretch along velocity: 1 is round drops, 3 is stringy mucus.
@export_range(1.0, 4.0) var blood_stretch := 1.4
## Multiplier on every droplet count, so a heavy bleeder sprays more.
@export_range(0.2, 3.0) var blood_amount := 1.0
@export_group("Flesh")
@export var flesh_color := Color(0.62, 0.16, 0.16)
@export var cavity_color := Color(0.16, 0.02, 0.03)
## Shell colour for exoskeleton shards (insects and spiders) and the stump ring.
@export var shell_color := Color(0.12, 0.1, 0.08)
## Wet, glossy skin. Frogs use this; mammals keep fur dry.
@export_range(0.0, 1.0) var slime := 0.0
## World radius of a single bullet wound, before kind multipliers.
@export_range(0.02, 0.3) var wound_radius := 0.07
## Vertebrates show bone in a stump; arthropods show a hollow shell ring.
@export var has_bones := true
@export var bone_color := Color(0.92, 0.88, 0.76)
@export_group("Dismemberment")
## Bone names that can be severed. The bone and everything under it comes off.
@export var limb_bones: PackedStringArray = []
## Severed only by a killing blow (a creature does not walk around headless).
@export var head_bone := "Head"
## Damage a limb absorbs, as a fraction of max health, before it tears off.
@export_range(0.05, 1.0) var limb_toughness := 0.35
## A killing blow this far over the remaining health bursts the whole body.
@export_range(0.1, 2.0) var burst_overkill := 0.45


static var _cache := {}


## The profile for an enemy id: data/gore/<id>.tres if present, else the
## species default built here.
static func for_id(id: String) -> CreatureGoreProfile:
	if _cache.has(id):
		return _cache[id]
	var path := "res://systems/creature_gore/profiles/%s.tres" % id
	var profile: CreatureGoreProfile = null
	if ResourceLoader.exists(path):
		profile = load(path) as CreatureGoreProfile
	if profile == null:
		profile = default_for(id)
	_cache[id] = profile
	return profile


static func default_for(id: String) -> CreatureGoreProfile:
	var p := CreatureGoreProfile.new()
	match id:
		"brute", "boss_forge":
			# Frog: no ribs, glossy mucus skin, toxic green ichor, eggs and fat bodies inside.
			p.anatomy = "amphibian"
			p.blood_color = Color(0.45, 0.95, 0.12)
			p.blood_glow = 1.2
			p.blood_stretch = 3.0
			p.flesh_color = Color(0.86, 0.62, 0.52)
			p.cavity_color = Color(0.22, 0.12, 0.08)
			p.slime = 0.85
			p.wound_radius = 0.09
			p.limb_bones = PackedStringArray(["FrontUpLeg.L", "FrontUpLeg.R", "BackUpLeg.L", "BackUpLeg.R"])
			p.limb_toughness = 0.3
			if id == "boss_forge":
				p.blood_color = Color(1.0, 0.42, 0.05)
				p.blood_glow = 3.0
				p.flesh_color = Color(0.5, 0.16, 0.08)
				p.limb_toughness = 0.6
		"archer", "boss_crypt":
			# Wasp: amber hemolymph, chitin, flight muscle, a glowing venom sac.
			p.anatomy = "insect"
			p.blood_color = Color(1.0, 0.68, 0.06)
			p.blood_glow = 1.8
			p.blood_stretch = 1.8
			p.flesh_color = Color(0.92, 0.82, 0.55)
			p.cavity_color = Color(0.25, 0.18, 0.05)
			p.shell_color = Color(0.1, 0.08, 0.02)
			p.has_bones = false
			p.wound_radius = 0.06
			p.limb_bones = PackedStringArray(["Wing.L", "Wing.R", "Abdomen2", "TopLeg1.L",
				"TopLeg1.R", "MidLeg1.L", "MidLeg1.R", "BottomLeg1.L", "BottomLeg1.R"])
			p.limb_toughness = 0.2
			p.burst_overkill = 0.3
			if id == "boss_crypt":
				p.blood_color = Color(0.62, 0.2, 1.0)
				p.blood_glow = 3.2
				p.limb_toughness = 0.45
		"boss_stone":
			# Spider: real spiders bleed blue (haemocyanin).
			p.anatomy = "arachnid"
			p.blood_color = Color(0.08, 0.5, 1.0)
			p.blood_glow = 2.2
			p.blood_stretch = 2.0
			p.flesh_color = Color(0.72, 0.78, 0.7)
			p.cavity_color = Color(0.05, 0.1, 0.18)
			p.shell_color = Color(0.08, 0.07, 0.07)
			p.has_bones = false
			p.wound_radius = 0.1
			p.limb_bones = PackedStringArray(["FrontLeg.L", "FrontLeg.R", "MidFrontLeg.L",
				"MidFrontLeg.R", "MidBackLeg.L", "MidBackLeg.R", "BackLeg.L", "BackLeg.R"])
			p.limb_toughness = 0.12
		"sump":
			# Sump07: a man in a rubber hazard suit. The model brings its own
			# suit, muscle and bone layers; blood is human, thinned by the sludge.
			p.anatomy = "layered"
			p.blood_color = Color(0.48, 0.03, 0.02)
			p.blood_glow = 0.0
			p.blood_stretch = 1.5
			p.blood_amount = 1.4
			p.flesh_color = Color(0.62, 0.12, 0.1)
			p.cavity_color = Color(0.2, 0.03, 0.02)
			p.wound_radius = 0.06
			p.limb_bones = PackedStringArray(["UpperArm_L", "UpperArm_R", "Forearm_L", "Forearm_R",
				"Thigh_L", "Thigh_R", "Shin_L", "Shin_R"])
			p.limb_toughness = 0.3
			p.burst_overkill = 0.6
		_:
			# Rat (thrall) and anything unknown: thick dark crimson, ribs and gut.
			p.anatomy = "mammal"
			p.blood_color = Color(0.4, 0.01, 0.02)
			p.blood_glow = 0.0
			p.blood_stretch = 1.4
			p.blood_amount = 1.3
			p.flesh_color = Color(0.66, 0.16, 0.15)
			p.cavity_color = Color(0.17, 0.02, 0.02)
			p.limb_bones = PackedStringArray(["FrontUpLeg.L", "FrontUpLeg.R", "BackUpLeg.L",
				"BackUpLeg.R", "Tail2"])
			p.limb_toughness = 0.3
	return p
