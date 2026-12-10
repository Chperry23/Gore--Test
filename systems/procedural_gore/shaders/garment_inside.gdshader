shader_type spatial;
render_mode cull_back;

// Outer character shell (cloth and bare skin). Bind position is baked once into
// CUSTOM0 so skinning never stretches or detaches wounds. Up to 16 oriented
// ellipsoids packed in `wound_data_tex` (16x4 RGBAF) scissor crisp per-pixel
// holes with torn rims and downward blood-soak streaking.
//
// Texture layout per column i in [0..15]:
//   row 0: (center.x,  center.y,  center.z,  active)
//   row 1: (side.x,    side.y,    side.z,    inner_ratio)   // side = unit / rx
//   row 2: (up.x,      up.y,      up.z,      soak_length)   // up   = unit / ry
//   row 3: (forward.x, forward.y, forward.z, seed)          // fwd  = unit / rz

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_albedo_tex = true;
uniform vec4 albedo_tint : source_color = vec4(1.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.82;
uniform float emission_energy = 0.05;

uniform int wound_count = 0;
uniform sampler2D wound_data_tex : filter_nearest, repeat_disable;

varying vec3 v_bind_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	v_bind_pos = CUSTOM0.xyz;
}

void fragment() {
	vec3 base = use_albedo_tex
		? texture(albedo_tex, UV).rgb * albedo_tint.rgb
		: albedo_tint.rgb;

	float min_hole = 4.0;
	float soak = 0.0;
	float lip_clot = 0.0;

	int count = min(wound_count, 16);
	for (int i = 0; i < count; i++) {
		vec4 r0 = texelFetch(wound_data_tex, ivec2(i, 0), 0);
		if (r0.w < 0.5) {
			continue;
		}
		vec4 r1 = texelFetch(wound_data_tex, ivec2(i, 1), 0);
		vec4 r2 = texelFetch(wound_data_tex, ivec2(i, 2), 0);
		vec4 r3 = texelFetch(wound_data_tex, ivec2(i, 3), 0);

		vec3 local = v_bind_pos - r0.xyz;
		float sx = dot(local, r1.xyz);
		float sy = dot(local, r2.xyz);
		float sz = dot(local, r3.xyz);

		// Fast bounding reject before noise evaluation.
		float rough_dist2 = sx * sx + sy * sy + sz * sz;
		if (rough_dist2 > 14.0) {
			continue;
		}

		vec2 plane = vec2(sx, sy);
		float ang = atan(plane.y, abs(plane.x) < 1e-5 ? 1e-5 : plane.x);
		float seed = r3.w;
		float jag = (noise2d(vec2(ang * 3.2 + seed * 7.1, seed * 3.7)) - 0.5) * 0.34
			+ (noise2d(vec2(ang * 8.5 - seed * 4.3, seed * 11.3)) - 0.5) * 0.16;
		float d = length(vec3(plane * (1.0 + jag), sz));

		if (d < min_hole) {
			min_hole = d;
		}

		// Wet coagulated lip directly around the torn edge + wider soaked halo.
		float edge_band = (1.0 - smoothstep(0.95, 1.78, d)) * smoothstep(0.55, 0.96, d);
		float clot_band = (1.0 - smoothstep(0.95, 1.24, d)) * smoothstep(0.75, 0.96, d);
		soak = max(soak, edge_band * 0.96);
		lip_clot = max(lip_clot, clot_band);

		// Downward gravity blood soak in bind-Y (rivulets running below the wound).
		float soak_len = r2.w;
		if (soak_len > 0.01 && abs(sz) < 1.35) {
			float drop_y = r0.y - v_bind_pos.y;
			if (drop_y > -0.01 && drop_y < soak_len) {
				float lateral = length(vec2(v_bind_pos.x - r0.x, v_bind_pos.z - r0.z));
				float stream_w = mix(0.036, 0.014, clamp(drop_y / max(soak_len, 0.01), 0.0, 1.0));
				float wobble = (noise2d(vec2(drop_y * 28.0 + seed * 5.0, lateral * 36.0)) - 0.5) * 0.014;
				float rivulet = 1.0 - smoothstep(stream_w * 0.45, stream_w + abs(wobble), lateral + wobble);
				float fade_down = 1.0 - smoothstep(soak_len * 0.55, soak_len, drop_y);
				float fade_top = smoothstep(-0.01, 0.012, drop_y);
				float depth_gate = 1.0 - smoothstep(0.9, 1.35, abs(sz));
				soak = max(soak, rivulet * fade_down * fade_top * depth_gate * 0.85);
			}
		}
	}

	vec3 fresh_blood = vec3(0.28, 0.012, 0.010);
	vec3 dark_clot = vec3(0.09, 0.004, 0.004);
	vec3 soaked_cloth = mix(base * vec3(0.26, 0.05, 0.05), fresh_blood, 0.68);
	vec3 final_col = mix(base, soaked_cloth, clamp(soak, 0.0, 0.96));
	final_col = mix(final_col, dark_clot, clamp(lip_clot, 0.0, 0.90));

	ALBEDO = final_col;
	ROUGHNESS = mix(roughness, 0.20, clamp(soak * 0.85 + lip_clot * 0.5, 0.0, 1.0));
	SPECULAR = mix(0.35, 0.65, clamp(soak, 0.0, 1.0));
	METALLIC = 0.0;
	EMISSION = final_col * emission_energy;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALPHA = min_hole < 1.0 ? 0.0 : 1.0;
}
