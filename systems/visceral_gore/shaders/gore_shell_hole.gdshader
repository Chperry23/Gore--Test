shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform bool use_albedo_tex = true;
uniform vec4 albedo_tint : source_color = vec4(1.0);
uniform float roughness_amt : hint_range(0.0, 1.0) = 0.55;
uniform int hole_count = 0;
uniform vec3 hole_pos[8];
uniform float hole_radius[8];
uniform float hole_seed[8];

varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float ragged(vec3 dir, float seed) {
	float ang = atan(dir.y, dir.x);
	float n = sin(ang * 5.0 + seed * 13.0) * 0.28;
	n += sin(ang * 11.0 - seed * 9.0) * 0.16;
	n += sin(ang * 2.0 + dir.z * 30.0 + seed) * 0.12;
	float down = clamp(-dir.y, 0.0, 1.0);
	return n + down * down * 0.7;
}

void fragment() {
	vec3 base_col = use_albedo_tex ? texture(albedo_tex, UV).rgb * albedo_tint.rgb : albedo_tint.rgb;
	ALBEDO = base_col;
	ROUGHNESS = roughness_amt;
	float punched = 0.0;
	for (int i = 0; i < 8; i++) {
		if (i < hole_count) {
			vec3 delta = v_world - hole_pos[i];
			float dist = length(delta);
			vec3 dir = dist > 0.0001 ? delta / dist : vec3(0.0, 1.0, 0.0);
			float edge = hole_radius[i] * (0.62 + ragged(dir, hole_seed[i]));
			if (dist < edge) {
				punched = 1.0;
			}
		}
	}
	ALPHA = 1.0 - punched;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
