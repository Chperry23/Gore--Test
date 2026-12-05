extends SceneTree

## Import report for the guard's sixteen Mixamo clips through the runtime loader.
## One take each is what the merged library needs; this only reads the import.

const STEMS := [
	"standard_walk", "walk_forward", "walking_backwards", "walk_in_circle",
	"crouch_walk_forward", "crouch_walk_back", "crouch_walk_left",
	"crouch_walk_right", "rifle_crouch_walk", "injured_walk",
	"injured_walking", "injured_walk_backwards", "start_walking",
	"start_walking_backwards", "rifle_walk_to_stop", "kicking",
]


func _init() -> void:
	for stem in STEMS:
		var clip := GoreAnimationSet.read_clip(String(stem))
		if clip.is_empty():
			print("%s MISSING" % stem)
			continue
		print(
			"%s length=%.3f takes=%d tracks=%d"
			% [
				stem, float(clip.get("length", 0.0)), int(clip.get("takes", 0)),
				(clip.get("animation") as Animation).get_track_count(),
			]
		)
	quit(0)
