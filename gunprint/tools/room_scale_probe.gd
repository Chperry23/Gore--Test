extends Node
## Headless scale probe for the room shell and the enemy packer.
##
##   godot --headless --path . res://tools/room_scale_probe.tscn
##
## This is not a render benchmark. It measures the synchronous part of a room
## transition that grew quadratically with arena size: the 0.5 m candidate scan
## and the enemy packing pass. The 24x18, 32x24 and 40x30 footprints are the
## three sizes the renderer plan is required to scale to.

const SIZES := [
	{"label": "24x18", "cells": Vector2i(12, 9)},
	{"label": "32x24", "cells": Vector2i(16, 12)},
	{"label": "40x30", "cells": Vector2i(20, 15)},
]
const ENEMY_COUNT := 12
const SAMPLES := 5
const ROOM_SCENE := preload("res://scenes/dungeon/room.tscn")
const ROOM_SAMPLES := 10
## A 24x18 combat room's normal content is 6 + one depth step = 7 enemies. The
## 12-enemy pack above is the stress case, not the transition the player sees
## every doorway.
const FULL_ENEMY_COUNT := 7


func _ready() -> void:
	print("=== ROOM SCALE PROBE ===")
	var rules := load("res://data/balance/room_tuning.tres") as RoomTuning
	if rules == null:
		printerr("room tuning missing")
		get_tree().quit(1)
		return
	for entry in SIZES:
		var builds := PackedFloat32Array()
		var packs := PackedFloat32Array()
		var cold_ms := 0.0
		var candidates := 0
		var placed := 0
		var spacing := 0.0
		var width := 0.0
		var depth := 0.0
		for sample in SAMPLES:
			var host := Node3D.new()
			add_child(host)
			var shell := RoomShell.new(host, rules, 0, entry["cells"], [0], 424242)
			var t0 := Time.get_ticks_usec()
			shell.build()
			var build_ms := float(Time.get_ticks_usec() - t0) / 1000.0
			builds.append(build_ms)
			if sample == 0:
				cold_ms = build_ms
			var rng := RandomNumberGenerator.new()
			rng.seed = 424242
			t0 = Time.get_ticks_usec()
			var positions := shell.enemy_spawn_positions(rng, ENEMY_COUNT)
			packs.append(float(Time.get_ticks_usec() - t0) / 1000.0)
			candidates = shell.last_enemy_candidates
			placed = positions.size()
			spacing = shell.last_enemy_spacing
			width = shell.width
			depth = shell.depth
			host.free()
		var warm := _slice(builds, 1, builds.size())
		print("%s: %.1f x %.1f m, build cold %.2f / warm p50 %.2f p95 %.2f ms, pack p50 %.2f p95 %.2f ms, candidates %d, placed %d, spacing %.2f" % [
			entry["label"], width, depth, cold_ms, _pct(warm, 0.50), _pct(warm, 0.95),
			_pct(packs, 0.50), _pct(packs, 0.95), candidates, placed, spacing])
	_measure_full_rooms(rules)
	get_tree().quit(0)


## The shell/packer probe is not the whole transition: dressing, content, lights
## and stations are built by Room. Measure a full warm build, with one
## throwaway build first so the first-load texture/model cost is not counted as
## the p95 of a repeat transition.
func _measure_full_rooms(rules: RoomTuning) -> void:
	print("--- full Room build (warm, normal 7-enemy content) ---")
	for entry in SIZES:
		_free_full_room(_build_full_room(rules, entry))
		var builds := PackedFloat32Array()
		for _sample in ROOM_SAMPLES:
			var t0 := Time.get_ticks_usec()
			var room := _build_full_room(rules, entry)
			builds.append(float(Time.get_ticks_usec() - t0) / 1000.0)
			_free_full_room(room)
		print("%s: full build p50 %.2f p95 %.2f ms (%d warm samples, %d enemies)" % [
			entry["label"], _pct(builds, 0.50), _pct(builds, 0.95), ROOM_SAMPLES, FULL_ENEMY_COUNT])


func _build_full_room(rules: RoomTuning, entry: Dictionary) -> Room:
	var host := Node3D.new()
	add_child(host)
	var room := ROOM_SCENE.instantiate() as Room
	room.kind = Room.Kind.COMBAT
	room.zone = 0
	room.depth = 1
	room.size_cells = entry["cells"]
	room.doors = [Room.Dir.NORTH]
	room.combat_enemy_base = FULL_ENEMY_COUNT
	room.combat_enemy_step = 0
	room.combat_enemy_max = FULL_ENEMY_COUNT
	# One controlled composition for every sample: a changing random enemy mix
	# would turn per-archetype shader/model first-use into a fake p95 spike.
	room.rng.seed = 424242
	room.position = Vector3(5000.0, 0.0, 0.0)
	room.tuning = rules
	room.player = null
	host.add_child(room)
	room.build()
	return room


func _free_full_room(room: Room) -> void:
	var host := room.get_parent()
	room.free()
	if host != null:
		host.free()


func _slice(values: PackedFloat32Array, from: int, to: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in range(from, to):
		out.append(values[i])
	return out


func _pct(values: PackedFloat32Array, fraction: float) -> float:
	var sorted := PackedFloat32Array(values)
	sorted.sort()
	return sorted[clampi(int(sorted.size() * fraction), 0, sorted.size() - 1)]
