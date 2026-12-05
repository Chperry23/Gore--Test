class_name GoreSystem
extends RefCounted

## The one entry point for another skinned model. A game builds its own dummy
## from this system with `GoreSystem.attach(parent, skeleton, mesh, profile)`:
## the profile names that rig's bones, health, radii and sever roots, and the
## lab's `gore_test_room.tscn` keeps its exported scene values instead.
##
## The returned `GoreDummy` is the same facade the lab uses. It reads the rig's
## skinned arrays, builds the hitbox and ragdoll from the live pose, and exposes
## `apply_shot`, `apply_blast`, `force_gib_burst`, `reset_dummy` and
## `seed_run`, so a game only connects its own damage and spawns.


## `parent` receives the dummy; `skeleton` and `mesh` are already part of the
## model's tree (Godot resolves a node's skeleton to the closest Skeleton3D in
## its ancestry when `mesh.skeleton` is unset). `profile` is required: the
## Mixamo defaults are the lab's, not another rig's. `debris_root` is optional.
static func attach(
	parent: Node,
	skeleton: Skeleton3D,
	mesh: MeshInstance3D,
	profile: GoreProfile,
	debris_root: Node3D = null
) -> GoreDummy:
	if parent == null or skeleton == null or mesh == null or profile == null:
		return null
	# Build the script's node instead of instancing the lab scene. The scene's
	# exported node paths would be resolved on entering the tree and overwrite
	# the rig this call was given.
	var dummy := GoreDummy.new()
	dummy.name = "GoreDummy"
	dummy.skeleton = skeleton
	dummy.mesh_instance = mesh
	dummy.profile = profile
	if debris_root != null:
		dummy.debris_root = debris_root
	parent.add_child(dummy)
	return dummy
