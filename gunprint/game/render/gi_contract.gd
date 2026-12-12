class_name GIContract
extends RefCounted
## Explicit SDFGI policy for generated content.
##
## Godot defaults a new MeshInstance3D to GI_MODE_STATIC and a new Light3D to
## BAKE_DYNAMIC. That default is correct for a baked level, but wrong for a room
## that is built at runtime around SDFGI: enemies, the viewmodel and transient
## effects would all contribute probes they can never keep static. This helper
## makes the intent visible at the call site.
##
## Dynamic geometry still *receives* SDFGI; it simply does not inject into the
## probe volume. Static shell, props and torches keep the default STATIC mode.

const LIGHT_UPDATE_FRAMES := 16


static func disable_dynamic(root: Node) -> void:
	if root == null:
		return
	_walk_geometry(root)


static func _walk_geometry(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	for child in node.get_children():
		_walk_geometry(child)


## A level fixture that never moves: SDFGI may cache its contribution.
static func configure_static_light(light: Light3D) -> void:
	if light == null:
		return
	light.light_bake_mode = Light3D.BAKE_STATIC


## A moving or short-lived light: it still lights the scene, but it must not
## force SDFGI to keep refreshing its probes or inject a moving fog volume.
static func configure_transient_light(light: Light3D, keep_fog := false) -> void:
	if light == null:
		return
	light.light_bake_mode = Light3D.BAKE_DISABLED
	if not keep_fog:
		light.light_volumetric_fog_energy = 0.0


static func configure_dynamic_lights(root: Node, keep_fog := false) -> void:
	if root == null:
		return
	if root is Light3D:
		configure_transient_light(root as Light3D, keep_fog)
	for child in root.get_children():
		configure_dynamic_lights(child, keep_fog)
