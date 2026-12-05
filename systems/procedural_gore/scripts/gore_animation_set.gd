class_name GoreAnimationSet
extends RefCounted

## Merges the guard's sixteen Mixamo clip files into one AnimationLibrary and
## adds it to a target AnimationPlayer. The clips are keyed by file stem and
## their track paths are rebuilt against the target rig by plain bone name, so
## the player body, the standing targets and the seated clone all play from one
## set. Hips/Root position tracks are stripped: the gait runs in place and the
## node's own transform owns where the body stands.

const LIBRARY := &"guard"
const CLIP_DIR := "res://systems/procedural_gore/assets/character/guard/animations"

## Stem -> loops. A walk repeats; a start, a stop, a kick and a stumble play
## once and hold their last frame.
const CLIPS := {
	"standard_walk": true,
	"walk_forward": true,
	"walking_backwards": true,
	"walk_in_circle": true,
	"crouch_walk_forward": true,
	"crouch_walk_back": true,
	"crouch_walk_left": true,
	"crouch_walk_right": true,
	"rifle_crouch_walk": true,
	"injured_walk": true,
	"injured_walking": true,
	"injured_walk_backwards": true,
	"start_walking": false,
	"start_walking_backwards": false,
	"rifle_walk_to_stop": false,
	"kicking": false,
}

## Bones whose position track is root motion rather than a pose.
const ROOT_BONES := ["Hips", "Root"]

## A built library is immutable once its tracks are resolved against one rig
## layout, so it is kept for the next player instead of being merged again.
static var _cache: Dictionary = {}


## Adds the merged library to `player` and returns the report the harness
## prints: each clip's length, tracks whose bone the target does not have, clips
## that carried more than one take, and how many position tracks were stripped.
static func attach(skeleton: Skeleton3D, player: AnimationPlayer) -> Dictionary:
	# An imported body can have an empty AnimationPlayer: the guard FBX has no
	# baked take of its own because the sixteen clips carry it. Bailing on that
	# empty list left the player's body with no library, so its stand clip never
	# played and looking down showed a frozen body.
	if skeleton == null or player == null:
		return {}
	var root := player.get_node_or_null(player.root_node)
	if root == null:
		root = player.get_parent()
	if root == null or not root.is_ancestor_of(skeleton):
		return {"path": "", "attached": false}
	var skeleton_path := String(root.get_path_to(skeleton))
	if _cache.has(skeleton_path):
		var built: Dictionary = _cache[skeleton_path]
		_add(player, built["library"])
		return built["report"]
	var library := AnimationLibrary.new()
	var missing: Dictionary = {}
	var stripped := 0
	var lengths: Dictionary = {}
	var extra_takes: Dictionary = {}
	for stem in CLIPS:
		var clip := read_clip(stem)
		if clip.is_empty():
			continue
		var animation := clip["animation"] as Animation
		stripped += _remap_tracks(animation, skeleton_path, skeleton, missing)
		animation.loop_mode = (
			Animation.LOOP_LINEAR if bool(CLIPS[stem]) else Animation.LOOP_NONE
		)
		library.add_animation(StringName(stem), animation)
		lengths[stem] = animation.length
		if int(clip.get("takes", 1)) > 1:
			extra_takes[stem] = int(clip["takes"])
	_cache[skeleton_path] = {"library": library, "report": {
		"skeleton_path": skeleton_path,
		"lengths": lengths,
		"missing": missing,
		"extra_takes": extra_takes,
		"stripped": stripped,
	}}
	_add(player, library)
	return _cache[skeleton_path]["report"]


static func _add(player: AnimationPlayer, library: AnimationLibrary) -> void:
	if player.has_animation_library(LIBRARY):
		return
	player.add_animation_library(LIBRARY, library)


## One clip scene's own animation, duplicated so remapping it does not edit the
## imported resource. `takes` counts the usable takes the file carried. The
## harness reads a clip through here too, so a still and a merge measure the
## same import.
static func read_clip(stem: String) -> Dictionary:
	var path := CLIP_DIR + "/" + stem + ".fbx"
	if not ResourceLoader.exists(path):
		return {}
	var packed := load(path) as PackedScene
	if packed == null:
		return {}
	var root := packed.instantiate()
	if root == null:
		return {}
	var player: AnimationPlayer = null
	for found in root.find_children("*", "AnimationPlayer", true, false):
		player = found as AnimationPlayer
		if player != null:
			break
	var result := {}
	if player != null:
		var take := StringName()
		var takes := 0
		for name in player.get_animation_list():
			if String(name).is_empty():
				continue
			takes += 1
			if take == &"":
				take = name
		if take != &"":
			var source := player.get_animation(take)
			result = {
				"animation": source.duplicate(true),
				"length": source.length,
				"takes": takes,
			}
	root.free()
	return result


## Points every track at the target rig's own skeleton path and plain bone
## name, strips the root motion and returns how many tracks were dropped.
static func _remap_tracks(
	animation: Animation,
	skeleton_path: String,
	skeleton: Skeleton3D,
	missing: Dictionary
) -> int:
	var stripped := 0
	for track in range(animation.get_track_count() - 1, -1, -1):
		var parts := String(animation.track_get_path(track)).split(":", true, 1)
		if parts.size() < 2:
			continue
		var bone := GorePoseSync.normalize_bone_name(parts[1])
		if bone.is_empty():
			continue
		if skeleton.find_bone(bone) < 0:
			missing[bone] = int(missing.get(bone, 0)) + 1
		if bone in ROOT_BONES and animation.track_get_type(track) == Animation.TYPE_POSITION_3D:
			animation.remove_track(track)
			stripped += 1
			continue
		animation.track_set_path(track, NodePath(skeleton_path + ":" + bone))
	return stripped
