class_name GoreArsenal
extends Node3D

## Holds the lab's weapons and swaps the active one under the player's camera.
## Each weapon is its own scene (its exported values and its own view model and
## muzzle marker), so a weapon is tuned in one place and the manager only has to
## instance it, wire it to the camera/effects and forward the fire and equip
## calls. Weapon 0 is the assault rifle, so an R reset returns to it.

signal weapon_changed(index: int, weapon_name: String)

@export var weapons: Array[PackedScene] = []
@export var weapon_names: PackedStringArray = PackedStringArray()
@export var start_index: int = 0

var aim_camera: Camera3D
var effect_parent: Node3D

var _active: GoreGun
var _index := -1
var _camera_rest := Vector3.ZERO
var _camera_ready := false
var _shake_left := 0.0
var _shake_strength := 0.0


func _process(delta: float) -> void:
	_tick_camera_shake(delta)


## Called by GorePlayer after its own _ready, because the player is the node
## that owns the camera and the world effects parent. The arsenal's _ready runs
## earlier (children ready first), so it cannot reliably find the room itself.
func setup(camera: Camera3D, effects: Node3D) -> void:
	aim_camera = camera
	effect_parent = effects
	if camera != null and not _camera_ready:
		_camera_rest = camera.position
		_camera_ready = true
	equip_weapon(start_index)


func equip_weapon(index: int) -> bool:
	if weapons.is_empty():
		return false
	index = clampi(index, 0, weapons.size() - 1)
	var scene := weapons[index]
	if scene == null:
		return false
	if aim_camera != null and _camera_ready:
		# A previous gun may have been freed while its recoil shake was still
		# offsetting the view; recentre it before the new gun reads the camera.
		aim_camera.h_offset = 0.0
		aim_camera.v_offset = 0.0
	_shake_left = 0.0
	_shake_strength = 0.0
	if _active != null and is_instance_valid(_active):
		remove_child(_active)
		_active.queue_free()
	_active = null
	var gun := scene.instantiate() as GoreGun
	if gun == null:
		push_warning("GoreArsenal weapon scene is not a GoreGun: %s" % scene.resource_path)
		return false
	gun.aim_camera = aim_camera
	gun.effect_parent = effect_parent
	add_child(gun)
	_active = gun
	_index = index
	weapon_changed.emit(index, active_weapon_name())
	return true


func get_active_gun() -> GoreGun:
	return _active


func get_spread_bloom() -> float:
	if _active == null or not is_instance_valid(_active):
		return 0.0
	return _active.get_spread_bloom()


func try_fire() -> bool:
	if _active == null or not is_instance_valid(_active):
		return false
	return _active.try_fire()


func can_fire() -> bool:
	if _active == null or not is_instance_valid(_active):
		return false
	return _active.can_fire()


func is_automatic() -> bool:
	if _active == null or not is_instance_valid(_active):
		return false
	# The gun owns the definition (an automatic gun with a grenade scene is
	# still a throwable), so the manager must not read the raw flag.
	return _active.is_automatic()


func is_grenade() -> bool:
	if _active == null or not is_instance_valid(_active):
		return false
	return _active.grenade_scene != null


func active_weapon_index() -> int:
	return _index


func active_weapon_name() -> String:
	if _index >= 0 and _index < weapon_names.size():
		return weapon_names[_index]
	if _active != null:
		var scene := weapons[_index] if _index >= 0 and _index < weapons.size() else null
		if scene != null:
			return scene.resource_path.get_file().get_basename().to_upper()
	return "UNARMED"


func active_gun() -> GoreGun:
	return _active


## A small eye shake on firing. It uses the camera's view offsets rather than its
## transform, so it never fights mouse look or the camera rig and never moves
## the point rounds are fired from.
func add_camera_shake(strength: float) -> void:
	if not _camera_ready or aim_camera == null:
		return
	_shake_strength = maxf(_shake_strength, strength)
	_shake_left = maxf(_shake_left, 0.14)


func _tick_camera_shake(delta: float) -> void:
	if not _camera_ready or aim_camera == null:
		return
	if _shake_left <= 0.0:
		return
	_shake_left -= delta
	if _shake_left <= 0.0:
		_shake_left = 0.0
		_shake_strength = 0.0
		aim_camera.h_offset = 0.0
		aim_camera.v_offset = 0.0
		return
	var falloff := clampf(_shake_left / 0.14, 0.0, 1.0)
	var amount := _shake_strength * falloff * falloff
	aim_camera.h_offset = randf_range(-1.0, 1.0) * amount
	aim_camera.v_offset = randf_range(-1.0, 1.0) * amount
