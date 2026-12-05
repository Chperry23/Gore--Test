class_name GoreSettleConfig
extends RefCounted

## One dummy's settle values. GoreDummy owns the only copy; its flat exported
## properties proxy these fields, so the scene keeps its old override names and
## there is no second set of defaults to drift.
var enabled := true
var speed_threshold := 0.5
var spin_threshold := 1.8
var quiet_seconds := 0.35
var ramp_seconds := 0.40
var decay_rate := 12.0
var damp_peak := 14.0
var joint_bias := 0.04
var spin_ceiling := 120.0
var speed_ceiling := 8.0
var sleep_speed := 0.02
var sleep_spin := 0.06
var hold_seconds := 2.5
var airborne_height := 0.25
var max_push_speed := 7.0
var max_push_spin := 9.0
