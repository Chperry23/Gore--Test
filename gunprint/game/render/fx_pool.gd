class_name FxPool
extends Node3D
## Shared, bounded one-shot particle pool.
##
## Impact sparks/blasts and blood bursts used to allocate a fresh particle node
## and a SceneTree timer per hit. On a busy Stone fight that is a steady stream
## of node churn, even though each effect only lives for about a second. The
## pool owns a fixed set of configured nodes under the scene root, prewarms them
## once, and only toggles emission/visibility afterwards.
##
## Pools are keyed by effect kind, never by room. A room can be freed while its
## last particles are still finishing; the pooled node stays alive and is
## recycled after its TTL.

const ROOT_NAME := "FxPool"
const KIND_SPARK := &"impact_spark"
const KIND_BLAST := &"impact_blast"
const KIND_BLOOD := &"blood"

static var _instance: FxPool
var _pools: Dictionary = {}
var _created: Dictionary = {}
var _recycled: Dictionary = {}
var _last: Dictionary = {}


static func prewarm(kind: StringName, factory: Callable, capacity: int) -> void:
	var pool := _ensure()
	if pool == null:
		return
	if pool._pools.has(kind):
		return
	var entries: Array[Dictionary] = []
	for i in maxi(0, capacity):
		var node := factory.call() as Node3D
		if node == null:
			continue
		node.name = "%s_%d" % [kind, i]
		node.visible = false
		if node is CPUParticles3D:
			(node as CPUParticles3D).emitting = false
		elif node is GPUParticles3D:
			(node as GPUParticles3D).emitting = false
		pool.add_child(node)
		entries.append({"node": node, "until": 0})
	pool._pools[kind] = entries
	pool._created[kind] = entries.size()


## Returns a configured, currently visible pooled node. If all entries are
## busy, the oldest is recycled instead of allocating a new one.
static func acquire(kind: StringName, factory: Callable, capacity: int,
		seconds: float) -> Node3D:
	var pool := _ensure()
	if pool == null:
		return null
	if not pool._pools.has(kind):
		prewarm(kind, factory, capacity)
	if not pool._pools.has(kind):
		return null
	var entries: Array = pool._pools[kind]
	if entries.is_empty():
		return null
	var now := Time.get_ticks_msec()
	var chosen := -1
	var oldest := INF
	for i in entries.size():
		var entry: Dictionary = entries[i]
		var until := int(entry["until"])
		if until <= now:
			chosen = i
			break
		if until < oldest:
			oldest = until
			chosen = i
	if chosen < 0:
		return null
	var entry: Dictionary = entries[chosen]
	if int(entry["until"]) > now:
		pool._recycled[kind] = int(pool._recycled.get(kind, 0)) + 1
	var node := entry["node"] as Node3D
	if node == null or not is_instance_valid(node):
		return null
	entry["until"] = now + maxi(1, int(seconds * 1000.0))
	pool.visible = true
	node.visible = true
	if node is CPUParticles3D:
		(node as CPUParticles3D).emitting = true
		(node as CPUParticles3D).restart()
	elif node is GPUParticles3D:
		(node as GPUParticles3D).emitting = true
		(node as GPUParticles3D).restart()
	pool._last[kind] = node
	return node


static func last(kind: StringName) -> Node3D:
	if _instance == null or not is_instance_valid(_instance):
		return null
	return _instance._last.get(kind) as Node3D


static func stats(kind: StringName) -> Dictionary:
	if _instance == null or not is_instance_valid(_instance):
		return {"capacity": 0, "created": 0, "active": 0, "recycled": 0}
	var entries: Array = _instance._pools.get(kind, [])
	var active := 0
	var now := Time.get_ticks_msec()
	for entry in entries:
		if int(entry["until"]) > now:
			active += 1
	return {
		"capacity": entries.size(),
		"created": int(_instance._created.get(kind, 0)),
		"active": active,
		"recycled": int(_instance._recycled.get(kind, 0)),
	}


static func clear() -> void:
	if _instance != null and is_instance_valid(_instance):
		_instance.queue_free()
	_instance = null


static func _ensure() -> FxPool:
	if _instance != null and is_instance_valid(_instance) and _instance.is_inside_tree():
		return _instance
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or not tree.root.is_node_ready():
		return null
	if _instance != null and is_instance_valid(_instance):
		_instance.queue_free()
	_instance = FxPool.new()
	_instance.name = ROOT_NAME
	_instance.visible = false
	tree.root.add_child(_instance)
	return _instance


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	var any_active := false
	for kind in _pools.keys():
		var entries: Array = _pools[kind]
		for entry in entries:
			var until := int(entry["until"])
			if until > now:
				any_active = true
				continue
			if until <= 0:
				continue
			var node := entry["node"] as Node3D
			if node != null and is_instance_valid(node):
				node.visible = false
				if node is CPUParticles3D:
					(node as CPUParticles3D).emitting = false
				elif node is GPUParticles3D:
					(node as GPUParticles3D).emitting = false
			entry["until"] = 0
	visible = any_active
