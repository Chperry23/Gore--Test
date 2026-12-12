class_name ProjectilePool
extends Node3D
## Fixed pool of tracers, owned by the SceneTree root.
##
## Rooms are built and freed as a unit, so a room-owned pool would reallocate
## its tracers on every visit. The pool lives under the SceneTree root instead,
## like FxPool; `Dungeon._retire_current_room()` calls `release_all()` so a
## round cannot fly out of the old room and into the next one. Within that
## lifetime a shot reuses
## an idle tracer instead of allocating an Area3D, mesh, light and material
## lookup every time.
##
## The cap is deliberately above the live-round ceiling of a room fight: normal
## volleys cycle a handful of tracers because a 70 m/s round leaves the room in
## two or three frames. A full pool recycles its oldest slot rather than growing.

const SCENE := preload("res://scenes/entities/projectile.tscn")
const CAPACITY := 48
const POOL_NAME := "ProjectilePool"

static var _created := 0
static var _reused := 0
static var _instance: ProjectilePool

var _entries: Array[Projectile] = []
var _cursor := 0


## Return an idle projectile for `parent`'s world. The pool is owned by the
## SceneTree root, so the same tracers serve every room on the floor.
static func acquire(parent: Node3D) -> Projectile:
	if parent == null or not parent.is_inside_tree():
		return null
	var pool := _pool_for(parent)
	if pool == null:
		return null
	return pool._take()


static func release_all() -> void:
	if _instance == null or not is_instance_valid(_instance):
		_instance = null
		return
	for entry in _instance._entries:
		if entry != null and is_instance_valid(entry):
			entry.release()


static func clear() -> void:
	if _instance != null and is_instance_valid(_instance):
		_instance.queue_free()
	_instance = null


static func stats() -> Dictionary:
	return {"created": _created, "reused": _reused}


static func reset_stats() -> void:
	_created = 0
	_reused = 0


static func _pool_for(parent: Node3D) -> ProjectilePool:
	# Same lifetime owner as FxPool: the SceneTree root, outside every room and
	# outside the test harness's current scene.
	var root := parent.get_tree().root
	if _instance != null and is_instance_valid(_instance) and _instance.get_parent() == root:
		return _instance
	if _instance != null and is_instance_valid(_instance):
		_instance.queue_free()
	_instance = ProjectilePool.new()
	_instance.name = POOL_NAME
	root.add_child(_instance)
	return _instance


func _take() -> Projectile:
	for step in _entries.size():
		var index := (_cursor + step) % _entries.size()
		var entry := _entries[index]
		if entry != null and is_instance_valid(entry) and not entry.visible:
			_cursor = (index + 1) % _entries.size()
			_reused += 1
			return entry
	if _entries.size() < CAPACITY:
		var made := _make()
		if made == null:
			return null
		_entries.append(made)
		_cursor = _entries.size() % CAPACITY
		_created += 1
		return made
	# Every slot is in flight: recycle the oldest round-robin. This keeps the
	# cap hard instead of letting a pathological volley grow the tree.
	var slot := _cursor % _entries.size()
	_cursor = (slot + 1) % _entries.size()
	var recycled := _entries[slot]
	if recycled != null and is_instance_valid(recycled):
		recycled.release()
		_reused += 1
		return recycled
	var replacement := _make()
	if replacement == null:
		return null
	_entries[slot] = replacement
	_created += 1
	return replacement


func _make() -> Projectile:
	var made := SCENE.instantiate() as Projectile
	if made == null:
		return null
	made.set_pooled(true)
	add_child(made)
	# _ready has run on add_child; park it until a shot claims it.
	made.release()
	return made
