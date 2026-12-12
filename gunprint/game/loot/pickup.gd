class_name Pickup
extends Area3D
## Auto-collected loot. Bobs, glows, and applies itself to the player on touch.

enum Kind { FILAMENT, AMMO, HEALTH, COINS, PART, GRENADE }

const SCENE := preload("res://scenes/entities/pickup.tscn")


## Spawns the authored pickup; set kind/amount/tint before adding it.
static func spawn() -> Pickup:
	return SCENE.instantiate() as Pickup

static var _material_cache := {}

var kind := Kind.FILAMENT
var amount := 4
var part_id: StringName = &""
## Which pool an AMMO pickup fills. Empty means the weapon's loaded type.
var ammo_id: StringName = &""
var tint := Color(0.4, 0.9, 0.7)
@onready var _visual: Node3D = $Visual
@onready var _core: MeshInstance3D = $Visual/Core
@onready var _ring: MeshInstance3D = $Visual/Ring
@onready var _glow: OmniLight3D = $Visual/Glow
var _time := 0.0
var _base_y := 0.0


func _ready() -> void:
	collision_layer = 0
	collision_mask = 2
	monitoring = true
	_apply_tint()
	# The pickup bobs and spins; its core/ring must receive, not inject, SDFGI.
	# The glow remains a direct-light read but no longer drives GI or fog.
	GIContract.disable_dynamic(_visual)
	GIContract.configure_transient_light(_glow)
	_base_y = position.y
	body_entered.connect(_on_body_entered)


## The scene ships one emissive core, a gold ring and a light; the pickup's kind
## decides the colour and whether the ring shows.
func _apply_tint() -> void:
	var source := _core.mesh.surface_get_material(0) as StandardMaterial3D
	if source != null:
		var key := "%d:%s" % [source.get_instance_id(), tint.to_html(false)]
		var material: StandardMaterial3D = _material_cache.get(key)
		if material == null:
			material = source.duplicate()
			material.albedo_color = tint
			material.emission = tint
			_material_cache[key] = material
		_core.material_override = material
	_glow.light_color = tint
	_ring.visible = kind == Kind.PART


func _process(delta: float) -> void:
	_time += delta
	_visual.position.y = sin(_time * 2.6) * 0.06
	_visual.rotation.y += delta * 1.6


func _on_body_entered(body: Node3D) -> void:
	if not body is Player:
		return
	var player := body as Player
	match kind:
		Kind.FILAMENT:
			GameState.add_filament(amount)
			player.emit_signal("notice", "+%d filament" % amount)
		Kind.AMMO:
			player.gain_ammo(amount, ammo_id)
			var ammo := GameState.ammo_def(ammo_id) if ammo_id != &"" else GameState.ammo_def(player.weapon.loaded_ammo if player.weapon != null else &"")
			var load_name := ammo.display_name if ammo != null else "rounds"
			player.emit_signal("notice", "+%d %s" % [amount, load_name])
		Kind.HEALTH:
			player.heal(float(amount))
			player.emit_signal("notice", "+%d health" % amount)
		Kind.COINS:
			GameState.add_coins(amount)
			player.emit_signal("notice", "+%d scrap" % amount)
		Kind.PART:
			GameState.unlock_part(part_id)
			var part := GameState.part_by_id(part_id)
			player.emit_signal("notice", "Blueprint: %s" % (part.display_name if part else String(part_id)))
		Kind.GRENADE:
			GameState.add_grenade(amount)
			player.emit_signal("notice", "+%d grenade%s" % [amount, "" if amount == 1 else "s"])
	Sfx.play("pickup", -6.0, randf_range(0.95, 1.1))
	queue_free()
