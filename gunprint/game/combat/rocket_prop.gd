extends Node3D
## Visual root for the RPG rocket in flight. The grenade owner moves and orients
## this node; the script only keeps the model a moving (not SDFGI-injecting)
## piece of geometry, matching every other projectile prop.

func _ready() -> void:
	GIContract.disable_dynamic(self)
