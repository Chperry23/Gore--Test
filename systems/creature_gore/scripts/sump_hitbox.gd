extends StaticBody3D
## One bone's hitbox on Sump07; forwards lab hits to SumpGoreTarget.

var target: Node


func receive_visceral_hit(hit_pos: Vector3, _hit_normal: Vector3, shot_dir: Vector3, damage: float,
		_impulse: float, kind: StringName = &"pierce") -> void:
	if target != null and is_instance_valid(target):
		target.call("hit", hit_pos, shot_dir, damage, kind)
