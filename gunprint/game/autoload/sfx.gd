extends Node
## Sampled sound. Autoload: Sfx.
##
## Every cue is a real recording in `assets/audio/` (all CC0, see
## THIRD-PARTY.md), routed through the authored mixer layout in
## `assets/audio/default_bus_layout.tres`:
##
##   Master  <- Music, SFX, Ambience
##
## Emits the name of every cue a real session asks for. Only the audio probe
## listens; it lets a headless run prove that gameplay reaches the mixer.
signal cue_played(cue: String)

## Volumes live in `GameState.settings` (`master`, `music`, `sfx`) so they save
## with the rest of the options and are re-applied on load. Nothing here ever
## multiplies a linear master into per-shot volume: the bus is the single owner,
## which is what stops a muted player from being blasted.

const BUS_NAMES := {"master": "Master", "music": "Music", "sfx": "SFX"}

const LIBRARY := {
	"shot_light": preload("res://assets/audio/sfx/gun_light.wav"),
	"shot_medium": preload("res://assets/audio/sfx/gun_medium.wav"),
	"shot_heavy": preload("res://assets/audio/sfx/gun_heavy.wav"),
	"shot_shotgun": preload("res://assets/audio/sfx/gun_unknown.wav"),
	"dry_fire": preload("res://assets/audio/sfx/dry_fire.wav"),
	"reload": preload("res://assets/audio/sfx/reload.ogg"),
	"hit_flesh": preload("res://assets/audio/sfx/hit_flesh.ogg"),
	"hit_stone": preload("res://assets/audio/sfx/hit_stone.ogg"),
	"hit_marker": preload("res://assets/audio/sfx/ui_click.wav"),
	"enemy_hit": preload("res://assets/audio/sfx/enemy_hit.ogg"),
	"enemy_die": preload("res://assets/audio/sfx/enemy_die.ogg"),
	"gib": preload("res://assets/audio/sfx/gib.ogg"),
	"enemy_shot": preload("res://assets/audio/sfx/enemy_shot.ogg"),
	"windup": preload("res://assets/audio/sfx/windup.ogg"),
	"hurt": preload("res://assets/audio/sfx/hurt.ogg"),
	"dash": preload("res://assets/audio/sfx/breath.ogg"),
	"pickup": preload("res://assets/audio/sfx/pickup.wav"),
	"purchase": preload("res://assets/audio/sfx/purchase.wav"),
	"heal": preload("res://assets/audio/sfx/pickup.wav"),
	"ui_click": preload("res://assets/audio/sfx/ui_click.wav"),
	"print_done": preload("res://assets/audio/sfx/print_done.wav"),
	"print_fail": preload("res://assets/audio/sfx/print_fail.wav"),
	"overheat": preload("res://assets/audio/sfx/overheat.ogg"),
	"door": preload("res://assets/audio/sfx/door.ogg"),
	"floor_transition": preload("res://assets/audio/sfx/floor_transition.ogg"),
	"boss_roar": preload("res://assets/audio/sfx/boss_roar.ogg"),
	"jam": preload("res://assets/audio/sfx/hit_stone.ogg"),
	"lose": preload("res://assets/audio/sfx/lose.ogg"),
	"win": preload("res://assets/audio/music/victory.wav"),
	## The title screen burning off: rubble sliding as the menu melts.
	"melt_debris": preload("res://assets/audio/sfx/melt_debris.mp3"),
	## The player's own slide. Synthesised by `tools/make_slide_loop.py`, not cut
	## from the title screen's debris recording: reusing that take made every
	## slide sound like the intro. A loop-ready Ogg, because an MP3 seam clicks.
	"slide_loop": preload("res://assets/audio/sfx/slide_loop.ogg"),
}

## One trigger pull is one report. These are the longest accepted lengths for
## the gun cues; a longer file is a multi-take recording whose extra bangs would
## sound seconds after the shot. `smoke_test` reads this map.
const ONE_SHOT_MAX_SECONDS := {
	"shot_light": 0.60,
	"shot_medium": 1.00,
	"shot_heavy": 0.70,
	"shot_shotgun": 0.60,
	"dry_fire": 0.40,
}

const MUSIC := {
	"menu": preload("res://assets/audio/music/menu_theme_v2.mp3"),
	"dungeon": preload("res://assets/audio/music/dungeon_theme.ogg"),
	"boss": preload("res://assets/audio/music/boss_theme.ogg"),
}

const AMBIENCE := preload("res://assets/audio/ambience/dungeon_ambient.ogg")
## H-15: the printer's room hum is a 3D loop owned by `scenes/props/printer.tscn`;
## it is deliberately not preloaded here, so the autoload does not hold a second
## owner for one ambience stream.

var _players_2d: Array[AudioStreamPlayer] = []
var _players_3d: Array[AudioStreamPlayer3D] = []
var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _ambience: AudioStreamPlayer
var _music_active := 0
var _current_music := ""

## Speed-mapped slide loop. Pitch alone turns a rumble into a chipmunk, so a
## lowpass on a dedicated bus under SFX opens with speed: the SFX slider stays
## the single owner of loudness, and the filter owns brightness.
const SLIDE_PITCH_LOW := 0.90
const SLIDE_PITCH_HIGH := 1.30
const SLIDE_SPEED_LOW := 2.0
const SLIDE_SPEED_HIGH := 14.0
const SLIDE_VOLUME_LOW := -12.0
const SLIDE_VOLUME_HIGH := -2.0
const SLIDE_CUTOFF_LOW := 700.0
const SLIDE_CUTOFF_HIGH := 6000.0
## Alpha for the smoothing step. The loop is updated on the physics tick, so a
## fixed fraction per call is a fixed time constant; a raw speed-to-pitch write
## would step audibly every frame the speed changed.
const SLIDE_SMOOTH := 0.22

var _slide_player: AudioStreamPlayer
var _slide_filter: AudioEffectLowPassFilter
## The in-flight start or stop fade, so a new slide can cancel it.
var _slide_fade: Tween
var _slide_bus := -1
## Readable state so a headless run can prove the slide reached the audio path:
## the Dummy driver never mixes, so a `playing` check would be meaningless.
var slide_active := false
var slide_pitch := 1.0
var slide_cutoff := SLIDE_CUTOFF_LOW
var _rng := RandomNumberGenerator.new()
var _silent_output := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# The headless Dummy driver never mixes, so playbacks started there are never
	# reclaimed and the engine reports streams as leaked at exit.
	_silent_output = AudioServer.get_driver_name() == "Dummy"
	_rng.seed = 20261130
	for i in 12:
		var player := AudioStreamPlayer.new()
		player.bus = &"SFX"
		add_child(player)
		_players_2d.append(player)
	for i in 24:
		var player3d := AudioStreamPlayer3D.new()
		player3d.bus = &"SFX"
		player3d.max_distance = 45.0
		player3d.unit_size = 6.0
		player3d.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(player3d)
		_players_3d.append(player3d)
	_setup_slide_bus()
	_music_a = _make_bus_player(&"Music")
	_music_b = _make_bus_player(&"Music")
	_ambience = _make_bus_player(&"Ambience")
	_loop(AMBIENCE)
	for track in MUSIC.values():
		_loop(track)
	apply_volumes()


## One dedicated voice for the slide. The bus is created at runtime rather than
## authored into the mixer layout so the existing three-layer routing document
## stays true: this is a leaf under SFX, not a fourth layer.
func _setup_slide_bus() -> void:
	var stream := LIBRARY.get("slide_loop") as AudioStream
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	if AudioServer.get_bus_index(&"Slide") < 0:
		AudioServer.add_bus()
		_slide_bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(_slide_bus, "Slide")
		AudioServer.set_bus_send(_slide_bus, &"SFX")
	else:
		_slide_bus = AudioServer.get_bus_index(&"Slide")
	_slide_filter = AudioEffectLowPassFilter.new()
	_slide_filter.cutoff_hz = SLIDE_CUTOFF_LOW
	if AudioServer.get_bus_effect_count(_slide_bus) == 0:
		AudioServer.add_bus_effect(_slide_bus, _slide_filter)
	else:
		_slide_filter = AudioServer.get_bus_effect(_slide_bus, 0) as AudioEffectLowPassFilter
	_slide_player = AudioStreamPlayer.new()
	_slide_player.bus = &"Slide"
	_slide_player.stream = stream
	_slide_player.volume_db = -60.0
	_slide_player.pitch_scale = SLIDE_PITCH_LOW
	add_child(_slide_player)


## The slide loop starts once per slide. It fades in over 80 ms: a hard start of
## a mid-file loop is an audible click, and the player is already moving.
func slide_start() -> void:
	if slide_active:
		return
	slide_active = true
	cue_played.emit("slide_loop")
	# A stop fade from a slide that ended inside the last 120 ms would call stop()
	# on the loop we are starting now, leaving slide_active true over silence.
	if _slide_fade != null and _slide_fade.is_valid():
		_slide_fade.kill()
	slide_pitch = SLIDE_PITCH_LOW
	if _slide_filter != null:
		_slide_filter.cutoff_hz = SLIDE_CUTOFF_LOW
	if _silent_output or _slide_player == null:
		return
	_slide_player.volume_db = -60.0
	_slide_player.pitch_scale = SLIDE_PITCH_LOW
	_slide_player.play()
	_slide_fade = create_tween()
	_slide_fade.tween_property(_slide_player, "volume_db", SLIDE_VOLUME_LOW, 0.08)


## Called every physics frame while sliding. `speed` is horizontal m/s.
func slide_update(speed: float) -> void:
	var t := clampf((speed - SLIDE_SPEED_LOW) / (SLIDE_SPEED_HIGH - SLIDE_SPEED_LOW),
		0.0, 1.0)
	slide_pitch = lerpf(slide_pitch, lerpf(SLIDE_PITCH_LOW, SLIDE_PITCH_HIGH, t), SLIDE_SMOOTH)
	slide_cutoff = lerpf(slide_cutoff, lerpf(SLIDE_CUTOFF_LOW, SLIDE_CUTOFF_HIGH, t), SLIDE_SMOOTH)
	if _slide_filter != null:
		_slide_filter.cutoff_hz = slide_cutoff
	if _silent_output or _slide_player == null or not _slide_player.playing:
		return
	_slide_player.pitch_scale = slide_pitch
	_slide_player.volume_db = lerpf(_slide_player.volume_db,
		lerpf(SLIDE_VOLUME_LOW, SLIDE_VOLUME_HIGH, t), SLIDE_SMOOTH)


## Stopping is a 120 ms fade for the same reason as the start, and the state flag
## drops immediately: the next slide must be able to start on its first frame.
func slide_stop() -> void:
	if not slide_active:
		return
	slide_active = false
	if _slide_player == null or not _slide_player.playing:
		return
	if _slide_fade != null and _slide_fade.is_valid():
		_slide_fade.kill()
	_slide_fade = create_tween()
	_slide_fade.tween_property(_slide_player, "volume_db", -60.0, 0.12)
	# Stop only if no new slide claimed the player while the fade ran.
	_slide_fade.finished.connect(func() -> void:
		if not slide_active and _slide_player != null:
			_slide_player.stop())


func _make_bus_player(bus: StringName) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = bus
	add_child(player)
	return player


## Music is authored as a single take, so the stream has to carry the loop
## itself. Both shipped music formats need their own branch: an MP3 without the
## flag plays once and stops, which would silence the title screen after one pass.
func _loop(stream: AudioStream) -> void:
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true


# ---------------------------------------------------------------- volumes

## Writes the three saved linear volumes onto their buses. Called once at boot
## and again whenever a slider moves, so a saved 0% is 0% on the very first shot.
func apply_volumes() -> void:
	for key in ["master", "music", "sfx"]:
		var linear := clampf(float(GameState.settings.get(key, 1.0)), 0.0, 1.0)
		var bus_name := StringName(BUS_NAMES.get(key, key))
		var index := AudioServer.get_bus_index(bus_name)
		if index < 0:
			continue
		AudioServer.set_bus_mute(index, linear <= 0.001)
		AudioServer.set_bus_volume_db(index, linear_to_db(maxf(linear, 0.001)))
	# The ambience is a Music-bed layer, not a fourth slider: muting Music must
	# silence the dungeon room tone too.
	var ambience := AudioServer.get_bus_index("Ambience")
	if ambience >= 0:
		var music := clampf(float(GameState.settings.get("music", 1.0)), 0.0, 1.0)
		AudioServer.set_bus_mute(ambience, music <= 0.001)
		AudioServer.set_bus_volume_db(ambience, linear_to_db(maxf(music, 0.001)))


func set_volume(key: String, linear: float) -> void:
	GameState.settings[key] = clampf(linear, 0.0, 1.0)
	apply_volumes()


# ---------------------------------------------------------------- playback

func play(sound: String, volume_db := 0.0, pitch := 1.0) -> void:
	cue_played.emit(sound)
	if _silent_output:
		return
	var stream := _stream_for(sound)
	var player := _take_free_2d()
	if stream == null or player == null:
		return
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.play()


func play_at(sound: String, position: Vector3, volume_db := 0.0, pitch := 1.0) -> void:
	cue_played.emit(sound)
	if _silent_output:
		return
	var stream := _stream_for(sound)
	var player := _take_free_3d()
	if stream == null or player == null:
		return
	player.stream = stream
	player.global_position = position
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.play()


## Both play() and play_at() resolve and report a cue the same way.
func _stream_for(sound: String) -> AudioStream:
	var stream: AudioStream = LIBRARY.get(sound)
	if stream == null:
		push_warning("Sfx: unknown cue '%s'" % sound)
	return stream


## The first idle player in each pool, or null when every slot is busy. Reusing
## slots keeps the node count flat during a fight.
func _take_free_2d() -> AudioStreamPlayer:
	for player in _players_2d:
		if not player.playing:
			return player
	return null


func _take_free_3d() -> AudioStreamPlayer3D:
	for player in _players_3d:
		if not player.playing:
			return player
	return null


## A gunshot picked by the printed build, so two builds never sound identical.
func play_shot(position: Vector3, caliber: StringName, fire_rate: float, heavy: bool) -> void:
	var base := "shot_medium"
	if heavy:
		base = "shot_shotgun"
	elif fire_rate >= 9.0:
		base = "shot_light"
	elif fire_rate <= 3.5:
		base = "shot_heavy"
	var pitch := 1.0
	match caliber:
		&"9mm":
			pitch = 1.08
		&".45":
			pitch = 0.92
		&"12ga":
			pitch = 0.78
	play_at(base, position, -2.0, pitch * _rng.randf_range(0.97, 1.03))


# ---------------------------------------------------------------- music

func play_music(track: String) -> void:
	cue_played.emit("music:%s" % track)
	if _silent_output or track == _current_music:
		return
	var stream: AudioStream = MUSIC.get(track)
	if stream == null:
		push_warning("Sfx: unknown music '%s'" % track)
		return
	var next: AudioStreamPlayer = _music_b if _music_active == 0 else _music_a
	var previous: AudioStreamPlayer = _music_a if _music_active == 0 else _music_b
	next.stream = stream
	next.volume_db = -40.0
	next.play()
	var fade := create_tween()
	fade.tween_property(next, "volume_db", 0.0, 1.2)
	if previous.playing:
		var out := create_tween()
		out.tween_property(previous, "volume_db", -40.0, 0.9)
		out.finished.connect(previous.stop)
	_music_active = 1 - _music_active
	_current_music = track


func stop_music(fade := 0.8) -> void:
	if _current_music == "":
		return
	var player: AudioStreamPlayer = _music_a if _music_active == 0 else _music_b
	if player.playing:
		var tween := create_tween()
		tween.tween_property(player, "volume_db", -40.0, fade)
		tween.finished.connect(player.stop)
	_current_music = ""


func start_ambience() -> void:
	cue_played.emit("ambience")
	if _silent_output or _ambience.playing:
		return
	_ambience.stream = AMBIENCE
	_ambience.volume_db = -14.0
	_ambience.play()


func stop_ambience(fade := 0.8) -> void:
	if not _ambience.playing:
		return
	var tween := create_tween()
	tween.tween_property(_ambience, "volume_db", -40.0, fade)
	tween.finished.connect(_ambience.stop)


# ---------------------------------------------------------------- shutdown

func stop_all() -> void:
	for player in _players_2d:
		player.stop()
		player.stream = null
	for player in _players_3d:
		player.stop()
		player.stream = null
	for player in [_music_a, _music_b, _ambience, _slide_player]:
		if player != null:
			player.stop()
			player.stream = null
	slide_active = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_PREDELETE:
		stop_all()
