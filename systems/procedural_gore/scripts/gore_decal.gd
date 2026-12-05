class_name GoreDecal
extends MeshInstance3D

## One procedural blood splatter. The decal owns its short grow-in animation,
## the wet-to-dry transition, its lifetime, and the fade-out used by the
## bounded decal manager when the oldest splatter has to make room.
##
## The splat pattern itself is the textureless shader in
## res://systems/procedural_gore/shaders/blood_splatter.gdshader.

## Emitted immediately before the node frees itself. GoreBlood uses this to
## remove the decal from its active/retiring registries without polling.
signal finished(decal: GoreDecal)

var _material: ShaderMaterial
var _age := 0.0
var _grow_seconds := 0.18
var _dry_seconds := 18.0
var _lifetime_seconds := 75.0
var _fade_seconds := 0.7
var _base_opacity := 0.9
var _fade_age := 0.0
var _retiring := false
var _finished := false


func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Decals are world marks. They must stay where the blood landed even if
	# the dummy (their technical parent) is moved later.
	top_level = true


## Called by GoreBlood before the decal enters the tree.
func configure(
	material: ShaderMaterial,
	grow_seconds: float,
	dry_seconds: float,
	lifetime_seconds: float,
	fade_seconds: float,
	base_opacity: float
) -> void:
	_material = material
	_grow_seconds = maxf(grow_seconds, 0.001)
	_dry_seconds = maxf(dry_seconds, 0.001)
	_lifetime_seconds = lifetime_seconds
	_fade_seconds = maxf(fade_seconds, 0.001)
	_base_opacity = base_opacity


func _process(delta: float) -> void:
	if _material == null:
		return
	_age += delta
	var progress := clampf(_age / _grow_seconds, 0.0, 1.0)
	var dry := clampf(_age / _dry_seconds, 0.0, 1.0)
	var alpha := _base_opacity

	if _retiring:
		_fade_age += delta
		var fade_t := clampf(_fade_age / _fade_seconds, 0.0, 1.0)
		fade_t = fade_t * fade_t * (3.0 - 2.0 * fade_t)
		alpha *= 1.0 - fade_t
		if _fade_age >= _fade_seconds:
			_finish()
			return
	elif _lifetime_seconds > 0.0 and _age >= _lifetime_seconds:
		retire()

	# Once grow and dry are complete and the decal is not fading, the shader
	# values are constant. Stop writing them every frame on long-lived pools.
	if progress < 1.0 or dry < 1.0 or _retiring:
		_material.set_shader_parameter("progress", progress)
		_material.set_shader_parameter("dry", dry)
		_material.set_shader_parameter("opacity", alpha)


func _finish() -> void:
	if _finished:
		return
	_finished = true
	finished.emit(self)
	queue_free()


## Start a smooth removal. The decal manager calls this on the oldest splatter
## when spawning would exceed the visible cap.
func retire() -> void:
	if _retiring:
		return
	_retiring = true
	_fade_age = 0.0


func is_retiring() -> bool:
	return _retiring
