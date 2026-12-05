shader_type spatial;
render_mode cull_back;

// The character is a one-face shell. The garment is the outermost surface, so
// it renders its outside only: the inside of the shirt/trousers is the body
// `GoreBodyGeometry.flesh_lining` builds just under it, which is what a cut
// opening shows. Rendering the shell double-sided put a dark backface over that
// body and read as a flat paper plate inside the corpse.
//
// A torso hit does not boolean the shirt. Bind position is stamped once into
// CUSTOM0. Two flattened ellipsoids, in that same space, scissor a hole. The
// depth axis is short so the far side of the shirt stays.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo_tint : source_color = vec4(1.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.82;
uniform float emission_energy = 0.05;

// 0 keeps every surface that shares this file solid, including a gib copy
// made before any wound. Axes are unit directions divided by the radii.
uniform int wound_count = 0;
uniform vec3 wound0_center = vec3(0.0);
uniform vec3 wound0_side = vec3(1.0, 0.0, 0.0);
uniform vec3 wound0_up = vec3(0.0, 1.0, 0.0);
uniform vec3 wound0_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 wound1_center = vec3(0.0);
uniform vec3 wound1_side = vec3(1.0, 0.0, 0.0);
uniform vec3 wound1_up = vec3(0.0, 1.0, 0.0);
uniform vec3 wound1_forward = vec3(0.0, 0.0, 1.0);

// Extra shell bites. Current leaves the count at 0, so only the two ellipsoids
// above open the shirt. Named uniforms, not an array: the compatibility
// renderer does not dynamically index a uniform array.
uniform int spray_count = 0;
uniform vec3 bite0_center = vec3(0.0, -20.0, 0.0);
uniform vec3 bite0_side = vec3(1.0, 0.0, 0.0);
uniform vec3 bite0_up = vec3(0.0, 1.0, 0.0);
uniform vec3 bite0_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 bite1_center = vec3(0.0, -20.0, 0.0);
uniform vec3 bite1_side = vec3(1.0, 0.0, 0.0);
uniform vec3 bite1_up = vec3(0.0, 1.0, 0.0);
uniform vec3 bite1_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 bite2_center = vec3(0.0, -20.0, 0.0);
uniform vec3 bite2_side = vec3(1.0, 0.0, 0.0);
uniform vec3 bite2_up = vec3(0.0, 1.0, 0.0);
uniform vec3 bite2_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 bite3_center = vec3(0.0, -20.0, 0.0);
uniform vec3 bite3_side = vec3(1.0, 0.0, 0.0);
uniform vec3 bite3_up = vec3(0.0, 1.0, 0.0);
uniform vec3 bite3_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 bite4_center = vec3(0.0, -20.0, 0.0);
uniform vec3 bite4_side = vec3(1.0, 0.0, 0.0);
uniform vec3 bite4_up = vec3(0.0, 1.0, 0.0);
uniform vec3 bite4_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 bite5_center = vec3(0.0, -20.0, 0.0);
uniform vec3 bite5_side = vec3(1.0, 0.0, 0.0);
uniform vec3 bite5_up = vec3(0.0, 1.0, 0.0);
uniform vec3 bite5_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 bite6_center = vec3(0.0, -20.0, 0.0);
uniform vec3 bite6_side = vec3(1.0, 0.0, 0.0);
uniform vec3 bite6_up = vec3(0.0, 1.0, 0.0);
uniform vec3 bite6_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 bite7_center = vec3(0.0, -20.0, 0.0);
uniform vec3 bite7_side = vec3(1.0, 0.0, 0.0);
uniform vec3 bite7_up = vec3(0.0, 1.0, 0.0);
uniform vec3 bite7_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 bite8_center = vec3(0.0, -20.0, 0.0);
uniform vec3 bite8_side = vec3(1.0, 0.0, 0.0);
uniform vec3 bite8_up = vec3(0.0, 1.0, 0.0);
uniform vec3 bite8_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 bite9_center = vec3(0.0, -20.0, 0.0);
uniform vec3 bite9_side = vec3(1.0, 0.0, 0.0);
uniform vec3 bite9_up = vec3(0.0, 1.0, 0.0);
uniform vec3 bite9_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 bite10_center = vec3(0.0, -20.0, 0.0);
uniform vec3 bite10_side = vec3(1.0, 0.0, 0.0);
uniform vec3 bite10_up = vec3(0.0, 1.0, 0.0);
uniform vec3 bite10_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 bite11_center = vec3(0.0, -20.0, 0.0);
uniform vec3 bite11_side = vec3(1.0, 0.0, 0.0);
uniform vec3 bite11_up = vec3(0.0, 1.0, 0.0);
uniform vec3 bite11_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 bite12_center = vec3(0.0, -20.0, 0.0);
uniform vec3 bite12_side = vec3(1.0, 0.0, 0.0);
uniform vec3 bite12_up = vec3(0.0, 1.0, 0.0);
uniform vec3 bite12_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 bite13_center = vec3(0.0, -20.0, 0.0);
uniform vec3 bite13_side = vec3(1.0, 0.0, 0.0);
uniform vec3 bite13_up = vec3(0.0, 1.0, 0.0);
uniform vec3 bite13_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 bite14_center = vec3(0.0, -20.0, 0.0);
uniform vec3 bite14_side = vec3(1.0, 0.0, 0.0);
uniform vec3 bite14_up = vec3(0.0, 1.0, 0.0);
uniform vec3 bite14_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 bite15_center = vec3(0.0, -20.0, 0.0);
uniform vec3 bite15_side = vec3(1.0, 0.0, 0.0);
uniform vec3 bite15_up = vec3(0.0, 1.0, 0.0);
uniform vec3 bite15_forward = vec3(0.0, 0.0, 1.0);

varying float v_hole;
varying vec2 v_hole_xy;

float _ellipsoid(vec3 bind_pos, vec3 center, vec3 side, vec3 up_axis, vec3 forward, out vec2 plane) {
	vec3 local = bind_pos - center;
	plane = vec2(dot(local, side), dot(local, up_axis));
	float jag = sin(plane.x * 47.0) * sin(plane.y * 31.0) * 0.08;
	return length(vec3(plane * (1.0 + jag), dot(local, forward)));
}

vec3 _bite_eval(vec3 bind_pos, vec3 center, vec3 side, vec3 up_axis, vec3 forward) {
	vec2 plane = vec2(0.0);
	float next = _ellipsoid(bind_pos, center, side, up_axis, forward, plane);
	return vec3(next, plane);
}

void vertex() {
	vec3 bind_pos = CUSTOM0.xyz;
	v_hole = 2.0;
	v_hole_xy = vec2(0.0);
	if (wound_count > 0) {
		vec2 plane = vec2(0.0);
		v_hole = _ellipsoid(bind_pos, wound0_center, wound0_side, wound0_up, wound0_forward, plane);
		v_hole_xy = plane;
	}
	if (wound_count > 1) {
		vec2 plane = vec2(0.0);
		float next = _ellipsoid(bind_pos, wound1_center, wound1_side, wound1_up, wound1_forward, plane);
		if (next < v_hole) {
			v_hole = next;
			v_hole_xy = plane;
		}
	}
	vec3 hit = vec3(2.0, 0.0, 0.0);
	if (spray_count > 0) { hit = _bite_eval(bind_pos, bite0_center, bite0_side, bite0_up, bite0_forward); if (hit.x < v_hole) { v_hole = hit.x; v_hole_xy = hit.yz; } }
	if (spray_count > 1) { hit = _bite_eval(bind_pos, bite1_center, bite1_side, bite1_up, bite1_forward); if (hit.x < v_hole) { v_hole = hit.x; v_hole_xy = hit.yz; } }
	if (spray_count > 2) { hit = _bite_eval(bind_pos, bite2_center, bite2_side, bite2_up, bite2_forward); if (hit.x < v_hole) { v_hole = hit.x; v_hole_xy = hit.yz; } }
	if (spray_count > 3) { hit = _bite_eval(bind_pos, bite3_center, bite3_side, bite3_up, bite3_forward); if (hit.x < v_hole) { v_hole = hit.x; v_hole_xy = hit.yz; } }
	if (spray_count > 4) { hit = _bite_eval(bind_pos, bite4_center, bite4_side, bite4_up, bite4_forward); if (hit.x < v_hole) { v_hole = hit.x; v_hole_xy = hit.yz; } }
	if (spray_count > 5) { hit = _bite_eval(bind_pos, bite5_center, bite5_side, bite5_up, bite5_forward); if (hit.x < v_hole) { v_hole = hit.x; v_hole_xy = hit.yz; } }
	if (spray_count > 6) { hit = _bite_eval(bind_pos, bite6_center, bite6_side, bite6_up, bite6_forward); if (hit.x < v_hole) { v_hole = hit.x; v_hole_xy = hit.yz; } }
	if (spray_count > 7) { hit = _bite_eval(bind_pos, bite7_center, bite7_side, bite7_up, bite7_forward); if (hit.x < v_hole) { v_hole = hit.x; v_hole_xy = hit.yz; } }
	if (spray_count > 8) { hit = _bite_eval(bind_pos, bite8_center, bite8_side, bite8_up, bite8_forward); if (hit.x < v_hole) { v_hole = hit.x; v_hole_xy = hit.yz; } }
	if (spray_count > 9) { hit = _bite_eval(bind_pos, bite9_center, bite9_side, bite9_up, bite9_forward); if (hit.x < v_hole) { v_hole = hit.x; v_hole_xy = hit.yz; } }
	if (spray_count > 10) { hit = _bite_eval(bind_pos, bite10_center, bite10_side, bite10_up, bite10_forward); if (hit.x < v_hole) { v_hole = hit.x; v_hole_xy = hit.yz; } }
	if (spray_count > 11) { hit = _bite_eval(bind_pos, bite11_center, bite11_side, bite11_up, bite11_forward); if (hit.x < v_hole) { v_hole = hit.x; v_hole_xy = hit.yz; } }
	if (spray_count > 12) { hit = _bite_eval(bind_pos, bite12_center, bite12_side, bite12_up, bite12_forward); if (hit.x < v_hole) { v_hole = hit.x; v_hole_xy = hit.yz; } }
	if (spray_count > 13) { hit = _bite_eval(bind_pos, bite13_center, bite13_side, bite13_up, bite13_forward); if (hit.x < v_hole) { v_hole = hit.x; v_hole_xy = hit.yz; } }
	if (spray_count > 14) { hit = _bite_eval(bind_pos, bite14_center, bite14_side, bite14_up, bite14_forward); if (hit.x < v_hole) { v_hole = hit.x; v_hole_xy = hit.yz; } }
	if (spray_count > 15) { hit = _bite_eval(bind_pos, bite15_center, bite15_side, bite15_up, bite15_forward); if (hit.x < v_hole) { v_hole = hit.x; v_hole_xy = hit.yz; } }
}

void fragment() {
	vec3 base = texture(albedo_tex, UV).rgb * albedo_tint.rgb;
	// Blood sits in the ellipsoid's xy, on the lip the scissor leaves.
	float ring = smoothstep(0.45, 0.92, length(v_hole_xy));
	ring *= 1.0 - smoothstep(0.92, 1.2, v_hole);
	vec3 blood = vec3(0.45, 0.02, 0.012);
	ALBEDO = mix(base, blood, clamp(ring, 0.0, 0.85));
	ROUGHNESS = mix(roughness, 0.28, clamp(ring, 0.0, 1.0));
	METALLIC = 0.0;
	EMISSION = base * emission_energy;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALPHA = v_hole < 1.0 ? 0.0 : 1.0;
}
