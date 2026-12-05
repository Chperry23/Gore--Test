class_name LemonadeBell
extends StaticBody3D

## The desk bell of the Keemies Premies stand. It is rung by shooting it:
## `GoreGun` calls `ring()` on whatever its ray hits, which plays the whole
## clip at `audio_path` once, from the start, every time. The path is empty by
## default, so the project ships no machine's own file: point it at a local MP3.

@export var audio_path: String = ""
@export var dome: MeshInstance3D

## The stand sets this while Keemie is dead: the bell is just a bell until R
## brings him back, so the clip never plays over his corpse.
var silenced := false

var _audio: AudioStreamPlayer
var _dome_base := Vector3.ZERO
var _ring_tween: Tween


func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	_audio = AudioStreamPlayer.new()
	_audio.name = "Clip"
	_audio.stream = _load_clip()
	_audio.finished.connect(_rest_dome)
	add_child(_audio)
	if dome != null:
		_dome_base = dome.rotation
	# An empty path is the shipped state: the project carries no clip, so that
	# is not a warning. A path that is set but cannot be read is.
	if _audio.stream == null and not audio_path.is_empty():
		push_warning("Keemies Premies bell has no clip at " + audio_path)


## The clip lives outside the project, so it is read from disk rather than
## imported as a resource. Godot can decode the buffer for each format.
func _load_clip() -> AudioStream:
	if audio_path.is_empty() or not FileAccess.file_exists(audio_path):
		return null
	var bytes := FileAccess.get_file_as_bytes(audio_path)
	if bytes.is_empty():
		return null
	match audio_path.get_extension().to_lower():
		"mp3":
			var stream := AudioStreamMP3.new()
			stream.data = bytes
			return stream
		"ogg":
			return AudioStreamOggVorbis.load_from_buffer(bytes)
	return null


## Ring: always restart from the beginning, so one ring is the full clip and
## the bell's dome wobbles as it rings.
func ring() -> void:
	if silenced:
		return
	if _audio == null or _audio.stream == null:
		return
	print("Keemies Premies bell rings: ", audio_path)
	_audio.stop()
	_audio.play()
	if dome != null:
		if _ring_tween != null and _ring_tween.is_valid():
			_ring_tween.kill()
		_ring_tween = create_tween()
		_ring_tween.tween_property(
			dome, "rotation", _dome_base + Vector3(0.0, 0.0, 0.22), 0.06
		)
		_ring_tween.tween_property(dome, "rotation", _dome_base, 0.22)


## Silence the clip at once. The stand calls this when the seated clone is
## killed, so the music dies with him; a later ring still plays the full clip.
func stop() -> void:
	if _audio != null:
		_audio.stop()
	if _ring_tween != null and _ring_tween.is_valid():
		_ring_tween.kill()
	_rest_dome()


func _rest_dome() -> void:
	if dome != null:
		dome.rotation = _dome_base
