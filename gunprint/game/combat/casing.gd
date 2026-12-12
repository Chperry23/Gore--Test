class_name ShotgunCasing
extends Node3D
## Cosmetic 12ga shell. Spawned by [Weapon] on a shotgun shot, it gets a right/up
## impulse, tumbles, bounces off the world layer and despawns. It is never a
## projectile and never deals damage.
##
## The cap matters: automatic-fire tests can burn hundreds of rounds, and an
## uncapped casing spawn would be an unbounded node leak. Oldest shells are
## reclaimed first, the same pooling rule Quake and Half-Life use.

const GRAVITY := 9.8
const MAX_CASINGS := 12
const BOUNCE := 0.35
const FRICTION := 0.55
const REST_SPEED := 0.4

var velocity := Vector3.ZERO
var spin := Vector3.ZERO
var life := 4.0
var _resting := false


func _ready() -> void:
	add_to_group(&"shotgun_casings")
	GIContract.disable_dynamic(self)
	var live := get_tree().get_nodes_in_group(&"shotgun_casings")
	if live.size() > MAX_CASINGS:
		# Group order is insertion order, so the first entry is the oldest.
		(live[0] as Node).queue_free()


func _physics_process(delta: float) -> void:
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	if _resting:
		return

	velocity.y -= GRAVITY * delta
	var from := global_position
	var to := from + velocity * delta
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		global_position = to
	else:
		global_position = hit["position"]
		var normal: Vector3 = hit["normal"]
		velocity = velocity.bounce(normal) * BOUNCE * FRICTION
		spin *= 0.5
		if velocity.length() < REST_SPEED:
			_resting = true
	rotate_x(spin.x * delta)
	rotate_y(spin.y * delta)
	rotate_z(spin.z * delta)
