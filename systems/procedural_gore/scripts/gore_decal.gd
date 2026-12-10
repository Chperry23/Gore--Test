class_name GoreDecal
extends MeshInstance3D

## One procedural blood splatter using per-instance shader uniforms on a single
## shared QuadMesh + ShaderMaterial. Supports pooling via `recycle()` / `activate()`
## so rapid fire allocates zero materials or meshes.

signal finished(decal: GoreDecal)

var _age := 0.0
var _grow_seconds := 0.18
var _dry_seconds := 18.0
var _lifetime_seconds := 75.0
var _fade_seconds := 0.7
var _base_opacity := 0.9
var _style_mode := 0.0
var _fade_age := 0.0
var _retiring := false
var _finished := false
var _pooled := false


func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	top_level = true


## Configures or re-activates a pooled decal with per-instance parameters.
func configure_instance(
	grow_seconds: float,
	dry_seconds: float,
	lifetime_seconds: float,
	fade_seconds: float,
	base_opacity: float,
	style_mode: float,
	shape_vec: Vector4,
	flow_vec: Vector4
) -> void:
	_age = 0.0
	_fade_age = 0.0
	_retiring = false
	_finished = false
	_pooled = false
	_grow_seconds = maxf(grow_seconds, 0.001)
	_dry_seconds = maxf(dry_seconds, 0.001)
	_lifetime_seconds = lifetime_seconds
	_fade_seconds = maxf(fade_seconds, 0.001)
	_base_opacity = base_opacity
	_style_mode = style_mode
	set_instance_shader_parameter("shape", shape_vec)
	set_instance_shader_parameter("flow", flow_vec)
	set_instance_shader_parameter("anim", Vector4(0.0, 0.0, _base_opacity, _style_mode))
	visible = true
	set_process(true)


func _process(delta: float) -> void:
	if _pooled or _finished:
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

	if progress < 1.0 or dry < 1.0 or _retiring:
		set_instance_shader_parameter("anim", Vector4(progress, dry, alpha, _style_mode))
	else:
		# Final steady state reached; stop ticking until lifetime or retire.
		set_instance_shader_parameter("anim", Vector4(1.0, 1.0, alpha, _style_mode))


func _finish() -> void:
	if _finished:
		return
	_finished = true
	set_process(false)
	visible = false
	finished.emit(self)
	if not _pooled:
		queue_free()


func mark_pooled() -> void:
	_pooled = true
	_retiring = false
	_finished = false
	visible = false
	set_process(false)
	if has_meta(&"pool_normal"):
		remove_meta(&"pool_normal")
	if has_meta(&"sever_accent"):
		remove_meta(&"sever_accent")


func retire() -> void:
	if _retiring:
		return
	_retiring = true
	_fade_age = 0.0
	set_process(true)


func is_retiring() -> bool:
	return _retiring
