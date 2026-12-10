class_name GoreGibBudget
extends RefCounted

## Tracks the big gibs and secondary chunks that currently belong to one dummy.
## The budget is intentionally presentation-only: freeing the oldest piece never
## changes health or damage state, and reset clears the registry before the scene
## frees the matching debris root.

var limit: int = 32

var _active: Array[GoreGib] = []
## Limb pieces are the readable evidence that a sever happened. They are
## spawned before the filler chunks in a full burst, so plain oldest-first
## eviction used to delete them first and leave a detached limb with no meat.
## Keep them until their own lifetime expires.
var _protected: Array[GoreGib] = []


func track(gib: GoreGib, protected: bool = false) -> void:
	if gib == null:
		return
	_active.append(gib)
	if protected:
		_protected.append(gib)
	prune()


func slots_free() -> int:
	prune()
	return maxi(0, limit - _active.size())


func prune() -> void:
	for i in range(_active.size() - 1, -1, -1):
		if not is_instance_valid(_active[i]):
			_active.remove_at(i)
	for i in range(_protected.size() - 1, -1, -1):
		if not is_instance_valid(_protected[i]):
			_protected.remove_at(i)
	while _active.size() > maxi(limit, 0):
		var evict_index := -1
		for i in _active.size():
			if not _protected.has(_active[i]):
				evict_index = i
				break
		if evict_index < 0:
			# A burst made entirely of protected limbs is not a normal state;
			# keeping them beats silently deleting a limb to satisfy the cap.
			# The normal path has at most five protected pieces, so this can
			# exceed the filler cap by at most five, never unbounded.
			break
		var oldest: GoreGib = _active[evict_index]
		_active.remove_at(evict_index)
		if is_instance_valid(oldest):
			oldest.free()


func clear() -> void:
	_active.clear()
	_protected.clear()
