class_name LightFlicker
extends Node
## One manager for every open flame in a room.
##
## A per-light script would mean six _process callbacks and six copies of the
## same maths; the room already owns its lights, so it owns their wobble too.
## Two detuned sines read as fire without the random walk that makes a light
## feel like a failing bulb.

const AMPLITUDE := 0.08

var _lights: Array[Light3D] = []
var _base_energy := PackedFloat32Array()
var _phase := PackedFloat32Array()
var _elapsed := 0.0


## `phase_offset` keeps every room's fire out of lockstep without consuming the
## room RNG, which must stay dedicated to layout.
func setup(lights: Array[Light3D], phase_offset: float) -> void:
	_lights = lights
	_base_energy.resize(lights.size())
	_phase.resize(lights.size())
	for i in lights.size():
		_base_energy[i] = lights[i].light_energy
		_phase[i] = phase_offset + float(i) * 1.37


func _process(delta: float) -> void:
	_elapsed += delta
	for i in _lights.size():
		var light := _lights[i]
		if not is_instance_valid(light):
			continue
		var phase := _phase[i]
		var wobble := sin(_elapsed * 3.1 + phase) * 0.65 \
			+ sin(_elapsed * 7.3 + phase * 1.7) * 0.35
		light.light_energy = _base_energy[i] * (1.0 + wobble * AMPLITUDE)
