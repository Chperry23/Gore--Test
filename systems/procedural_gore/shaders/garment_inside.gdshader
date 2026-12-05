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

varying float v_hole;
varying vec2 v_hole_xy;

float _ellipsoid(vec3 bind_pos, vec3 center, vec3 side, vec3 up_axis, vec3 forward, out vec2 plane) {
	vec3 local = bind_pos - center;
	plane = vec2(dot(local, side), dot(local, up_axis));
	float jag = sin(plane.x * 47.0) * sin(plane.y * 31.0) * 0.08;
	return length(vec3(plane * (1.0 + jag), dot(local, forward)));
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
