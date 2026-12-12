extends Node
## Windowed live probe for the rigged player body. It boots a small lit arena,
## spawns the production Player through its own scene, drives real input, and
## retains frames/readout under `screenshots/player_body/`.
##
##   ./tools/godot/Godot_v4.7.2-stable_win64_console.exe --path . --resolution 1280x720 res://tools/rig/body_probe.tscn
##
## The evidence camera sits in front of the player so the face, chest and legs
## are readable; the in-game third-person camera only shows the back.

const OUT_DIR := "res://screenshots/player_body"
const PLAYER_SCENE := preload("res://scenes/entities/player.tscn")

var player: Player
var body: PlayerBody
var anim: AnimationPlayer
var evidence: Camera3D
var checks: int = 0
var failures: int = 0
var readout: Dictionary = {}
var frames: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	readout = {"checks": [], "frames": frames}
	_build_arena()
	await _run()
	_finish()


func _build_arena() -> void:
	var environment := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.environment = env
	add_child(environment)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, 38.0, 0.0)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	add_child(sun)
	var fill := OmniLight3D.new()
	fill.position = Vector3(-2.0, 2.4, -3.0)
	fill.light_energy = 2.2
	fill.omni_range = 8.0
	add_child(fill)

	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(24.0, 0.2, 24.0)
	shape.shape = box
	floor_body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(24.0, 24.0)
	mesh.mesh = plane
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.28, 0.27, 0.25)
	material.roughness = 1.0
	mesh.material_override = material
	floor_body.add_child(mesh)
	add_child(floor_body)

	evidence = Camera3D.new()
	evidence.fov = 55.0
	add_child(evidence)


func _run() -> void:
	player = PLAYER_SCENE.instantiate() as Player
	add_child(player)
	player.global_position = Vector3(0.0, 0.1, 0.0)
	await _frames(6)
	body = player.get_node_or_null("Body") as PlayerBody
	anim = body.get_node_or_null("Guard/AnimationPlayer") as AnimationPlayer if body != null else null
	var clip_names: Array = anim.get_animation_list() if anim != null else []
	readout["clips"] = clip_names
	readout["body"] = body != null
	readout["clip_count"] = clip_names.size()
	readout["first_person_cull_bit"] = (player.camera.cull_mask & (1 << PlayerBody.BODY_LAYER)) != 0
	# Frame 1: idle, front three-quarter.
	await _shot("01_idle")
	# Frame 2: walking forward toward the evidence camera.
	Input.action_press("move_forward")
	await _frames(3)
	var start_clip := anim.current_animation if anim != null else &""
	await _frames(21)
	await _shot("02_walk")
	var walk_pos := anim.current_animation_position if anim != null else 0.0
	var walk_clip := anim.current_animation if anim != null else &""
	Input.action_release("move_forward")
	await _frames(6)
	# The backward entrance, from a fresh stand.
	player.velocity = Vector3.ZERO
	await _frames(6)
	Input.action_press("move_back")
	await _frames(3)
	var back_start_clip := anim.current_animation if anim != null else &""
	Input.action_release("move_back")
	await _frames(12)
	# Frame 3: crouched walk.
	Input.action_press("crouch")
	Input.action_press("move_forward")
	await _frames(24)
	await _shot("03_crouch")
	var crouch_clip := anim.current_animation if anim != null else &""
	Input.action_release("move_forward")
	Input.action_release("crouch")
	await _frames(10)
	# Frame 4: kick. The boot viewmodel is hidden by the evidence camera's angle;
	# the body's full kick clip is the point.
	player.global_position = Vector3(0.0, 0.1, 0.0)
	await _frames(6)
	player._kick_cooldown = 0.0
	player._air_kicks = 0
	var f_press := InputEventKey.new()
	f_press.keycode = KEY_F
	f_press.physical_keycode = KEY_F
	f_press.pressed = true
	Input.parse_input_event(f_press)
	await _frames(1)
	var kicked := player._kicking
	await _wait(0.28)
	await _shot("04_kick")
	var kick_clip := anim.current_animation if anim != null else &""
	await _wait(0.6)
	# Frame 5: in-game third person, behind the player, to prove the toggle shows
	# the same body without the gun.
	player._set_third_person(true)
	await _frames(20)
	await _shot_player("05_third_person")
	var cam_distance := player.camera.position.z
	var gun := player.get_node_or_null("Camera/Weapon/Viewmodel") as Node3D
	var gun_visible := gun != null and gun.visible
	player._set_third_person(false)
	await _frames(4)

	var body_mesh := body.find_children("*", "MeshInstance3D", true, false) if body != null else []
	var height := 0.0
	if not body_mesh.is_empty():
		var first := body_mesh[0] as MeshInstance3D
		height = first.get_aabb().size.y
	readout["body_meshes"] = body_mesh.size()
	readout["body_mesh_height"] = height
	readout["walk_clip"] = String(walk_clip)
	readout["walk_anim_pos"] = walk_pos
	readout["start_clip"] = String(start_clip)
	readout["back_start_clip"] = String(back_start_clip)
	readout["crouch_clip"] = String(crouch_clip)
	readout["kick_clip"] = String(kick_clip)
	readout["kick_started"] = kicked
	readout["third_person_distance"] = cam_distance
	readout["gun_hidden_third_person"] = not gun_visible

	_record("the player body exists with all sixteen downloaded clips",
		body != null and anim != null and clip_names.size() >= 16,
		"(body %s, clips %d)" % [str(body != null), clip_names.size()])
	_record("the body is culled from the first-person camera",
		not readout["first_person_cull_bit"], "")
	_record("walking plays the walk clip and the animation advances",
		String(walk_clip) == "walk_forward" and walk_pos > 0.05,
		"(clip %s, pos %.2f)" % [String(walk_clip), walk_pos])
	_record("both gait start clips drive the first step from a stand",
		String(start_clip) == "walk_start" and String(back_start_clip) == "walk_start_back",
		"(forward start %s, back start %s)" % [String(start_clip), String(back_start_clip)])
	_record("crouch movement plays a crouch clip",
		String(crouch_clip).begins_with("crouch") or String(crouch_clip) == "rifle_crouch_walk",
		"(clip %s)" % String(crouch_clip))
	_record("the kick plays the body kick clip", kicked and String(kick_clip) == "kick",
		"(started %s, clip %s)" % [kicked, String(kick_clip)])
	_record("third person pulls the camera back and hides the gun",
		cam_distance > 1.0 and readout["gun_hidden_third_person"],
		"(z %.2f, gun hidden %s)" % [cam_distance, readout["gun_hidden_third_person"]])


func _shot(name: String) -> void:
	evidence.global_position = player.global_position + Vector3(2.5, 1.75, -3.0)
	evidence.look_at(player.global_position + Vector3(0.0, 1.1, 0.0), Vector3.UP)
	evidence.current = true
	# The first-person gun and boot live in front of the player camera; from this
	# angle they would float in the frame. The body animation is the subject.
	var gun := player.get_node_or_null("Camera/Weapon/Viewmodel") as Node3D
	var boot := player.get_node_or_null("Camera/KickViewmodel") as Node3D
	var gun_was := gun.visible if gun != null else false
	var boot_was := boot.visible if boot != null else false
	if gun != null:
		gun.hide()
	if boot != null:
		boot.hide()
	await _frames(2)
	await _capture(name)
	if gun != null:
		gun.visible = gun_was
	if boot != null:
		boot.visible = boot_was
	evidence.current = false
	player.camera.current = true


func _shot_player(name: String) -> void:
	await _capture(name)


func _capture(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path(OUT_DIR + "/" + name + ".png")
	image.save_png(path)
	frames[name] = path
	print("BODY PROBE frame ", name, " -> ", path)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _record(label: String, passed: bool, detail := "") -> void:
	checks += 1
	if not passed:
		failures += 1
	print(("PASS " if passed else "FAIL "), label, " ", detail)
	readout["checks"].append({"label": label, "passed": passed, "detail": detail})


func _finish() -> void:
	readout["checks_run"] = checks
	readout["failures"] = failures
	var file := FileAccess.open(OUT_DIR + "/readout.json", FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(readout, "  "))
		file.close()
	print("=== BODY PROBE: %d checks, %d failures ===" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
