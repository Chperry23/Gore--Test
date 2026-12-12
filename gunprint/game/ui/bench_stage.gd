class_name BenchStage
extends Control
## The bench's weapon display: a real 3D turntable over the print bed.
##
## The grid owns legality; this node only presents the assembled gun. Orbit and
## zoom are kept across rebuilds, while the framing distance is recalculated from
## the build's bounds and the viewport aspect so a pistol and a 20-cell rifle are
## both fully visible.

const DEFAULT_YAW := -32.0
const DEFAULT_PITCH := -14.0
const MIN_ZOOM := 0.6
const MAX_ZOOM := 2.0
const PITCH_LIMIT := 70.0
## A little air around the presented silhouette; the shelf reads as a display
## rather than a cropped product shot. The wide, short stage needs a tighter pad
## than the old tall preview did, or every pistol shrinks into the middle.
const FIT_PAD := 1.10
## Half of this is the smallest framing radius. A 2x2 pistol is not blown up to
## fill the whole stage, but it is also not left as a speck: the reference is
## sized for the wide stage, not the old 260px column.
const REFERENCE_M := 0.35
const DRAG_DEG_PER_PX := 0.32
const WHEEL_STEP := 0.10

## A plain Control wrapper is deliberate: SubViewportContainer eats the mouse
## events it forwards to its viewport, so the orbit needs a sibling input layer
## above the texture instead of a script on the container itself.
@onready var viewport_container: SubViewportContainer = $ViewportContainer
@onready var sub_viewport: SubViewport = $ViewportContainer/SubViewport
@onready var camera: Camera3D = $ViewportContainer/SubViewport/Camera
@onready var turntable: Node3D = $ViewportContainer/SubViewport/World/Turntable
@onready var pitch: Node3D = $ViewportContainer/SubViewport/World/Turntable/Pitch
@onready var gun_root: Node3D = $ViewportContainer/SubViewport/World/Turntable/Pitch/Gun
@onready var input_layer: Control = get_node_or_null("Input") as Control

var orbit_yaw := DEFAULT_YAW
var orbit_pitch := DEFAULT_PITCH
var zoom := 1.0

var _bounds := AABB()
var _base_distance := 1.4
var _dragging := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	# The old 260x190 panel rendered without its own MSAA, which is what made
	# every small edge stair-step. This viewport supersamples its own slice.
	# The stage is 3D-only, so its 2D MSAA stays disabled: enabling it emits a
	# renderer warning and buys no pixels here.
	sub_viewport.msaa_3d = Viewport.MSAA_4X
	sub_viewport.msaa_2d = Viewport.MSAA_DISABLED
	sub_viewport.scaling_3d_scale = 2.0
	sub_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	sub_viewport.use_debanding = true
	sub_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	resized.connect(_on_resized)
	sub_viewport.size_changed.connect(_on_resized)
	if input_layer != null:
		input_layer.mouse_filter = Control.MOUSE_FILTER_STOP
		input_layer.mouse_default_cursor_shape = Control.CURSOR_DRAG
		input_layer.tooltip_text = "Drag to orbit, wheel to zoom, R to reset"
		input_layer.gui_input.connect(_on_overlay_input)
	else:
		mouse_filter = Control.MOUSE_FILTER_STOP
	_apply_orbit()
	_apply_distance()


## Rebuilds the display from the same placements the grid is editing. The orbit
## and zoom survive; only the distance is recalculated for the new silhouette.
func show_build(build: BuildDef, catalog: Array[PartDef],
		filaments: Array[FilamentDef] = []) -> void:
	for child in gun_root.get_children():
		gun_root.remove_child(child)
		child.queue_free()
	_bounds = AABB()
	if build == null or build.placements.is_empty() or catalog.is_empty():
		_apply_distance()
		return
	var gun := GunAssembler.assemble(build, catalog, filaments)
	# The bench must not switch on the tactical lamp: it belongs to the dungeon.
	GunAssembler.set_lights_enabled(gun, false)
	# Undo the held-gun presentation rotation so the muzzle reads left/right and
	# the grip hangs down. The turntable then gives the player the other angles.
	gun.rotation_degrees.y = -90.0
	var holder := Node3D.new()
	holder.name = "Holder"
	holder.add_child(gun)
	gun_root.add_child(holder)
	var box := GunAssembler.visual_bounds(holder)
	if box.size == Vector3.ZERO:
		_apply_distance()
		return
	# Put the bounds centre on the turntable axis. Moving the holder (not the
	# gun root) keeps the probe's hide-the-gun trick and the framing bounds
	# stable across rebuilds.
	holder.position = -box.get_center()
	# Store the bounds around the turntable origin: the holder has been moved,
	# and probes/reframe should reason about the gun where it actually renders.
	_bounds = box
	_bounds.position -= box.get_center()
	reframe()


func reset_view() -> void:
	orbit_yaw = DEFAULT_YAW
	orbit_pitch = DEFAULT_PITCH
	zoom = 1.0
	_apply_orbit()
	_apply_distance()


## Probe/API hook: set both axes at once. Pitch is always clamped.
func set_orbit(yaw_degrees: float, pitch_degrees: float) -> void:
	orbit_yaw = yaw_degrees
	orbit_pitch = clampf(pitch_degrees, -PITCH_LIMIT, PITCH_LIMIT)
	_apply_orbit()


func set_zoom(value: float) -> void:
	zoom = clampf(value, MIN_ZOOM, MAX_ZOOM)
	_apply_distance()


## Recompute the camera distance for the current bounds, orbit and viewport
## aspect. Safe to call on every resize and every drag; the user's zoom is
## preserved, and pitching a long gun upright shrinks it instead of cropping it.
func reframe() -> void:
	if _bounds.size == Vector3.ZERO:
		_base_distance = 1.4
		_apply_distance()
		return
	var aspect := 1.6
	if sub_viewport.size.y > 0:
		aspect = float(sub_viewport.size.x) / float(sub_viewport.size.y)
	var half_vertical := deg_to_rad(camera.fov * 0.5)
	var half_horizontal := atan(tan(half_vertical) * maxf(0.2, aspect))
	# Fit the bounds as they are presented right now. A plain width/height fit
	# ignores depth: at yaw 90 the barrel points straight at the camera, so its
	# near end projects much larger than its far end. Each corner therefore
	# contributes its own depth-offset requirement.
	var reference := (REFERENCE_M * 0.5) / maxf(0.06,
		sin(minf(half_vertical, half_horizontal)))
	_base_distance = maxf(_fit_distance(half_vertical, half_horizontal) * FIT_PAD,
		reference)
	_apply_distance()


## Smallest camera distance at which every transformed corner is inside both
## halves of the frustum. `z` is toward the camera, so a closer corner needs
## more distance before its own projection fits.
func _fit_distance(half_vertical: float, half_horizontal: float) -> float:
	var yaw := Basis(Vector3.UP, deg_to_rad(orbit_yaw))
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(orbit_pitch))
	var rotation := yaw * tilt
	var tan_vertical := maxf(0.04, tan(half_vertical))
	var tan_horizontal := maxf(0.04, tan(half_horizontal))
	var required := 0.0
	for i in 8:
		var corner := _bounds.position + Vector3(
			_bounds.size.x if (i & 1) else 0.0,
			_bounds.size.y if (i & 2) else 0.0,
			_bounds.size.z if (i & 4) else 0.0)
		var point := rotation * corner
		required = maxf(required, absf(point.x) / tan_horizontal + point.z)
		required = maxf(required, absf(point.y) / tan_vertical + point.z)
	return required


func _apply_orbit() -> void:
	if turntable == null or pitch == null:
		return
	turntable.rotation_degrees.y = orbit_yaw
	pitch.rotation_degrees.x = clampf(orbit_pitch, -PITCH_LIMIT, PITCH_LIMIT)
	# Keep the presented silhouette framed through the whole drag. The zoom the
	# player set is untouched; only the base distance changes.
	if _bounds.size != Vector3.ZERO:
		reframe()


func _apply_distance() -> void:
	if camera == null:
		return
	camera.position = Vector3(0.0, 0.0, _base_distance / maxf(0.01, zoom))
	camera.look_at(Vector3.ZERO, Vector3.UP)


func _on_resized() -> void:
	reframe()


func _on_overlay_input(event: InputEvent) -> void:
	_gui_input(event)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_LEFT:
			_dragging = button.pressed
			accept_event()
		elif button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_UP:
			set_zoom(zoom + WHEEL_STEP)
			accept_event()
		elif button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			set_zoom(zoom - WHEEL_STEP)
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var motion := event as InputEventMouseMotion
		orbit_yaw = fposmod(orbit_yaw - motion.relative.x * DRAG_DEG_PER_PX, 360.0)
		orbit_pitch = clampf(orbit_pitch - motion.relative.y * DRAG_DEG_PER_PX,
			-PITCH_LIMIT, PITCH_LIMIT)
		_apply_orbit()
		accept_event()
