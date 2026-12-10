shader_type spatial;
render_mode cull_disabled, diffuse_burley;

// Subcutaneous muscle/fat wall (`is_lining = true`) and retained cut caps
// (`is_lining = false`, `wound_count = 0`).
//
// When `is_lining = true`:
// - Front faces sit 4-6 mm under the outer garment facing outward through wounds.
// - Stage 1 wounds (`inner_ratio == 0`) keep the muscle wall solid and shade a
//   layered fat-margin -> striated red muscle -> dark puncture center directly
//   behind the outer cloth/skin opening.
// - Stage 2+ wounds (`inner_ratio > 0`) scissor an inner opening inside the
//   front muscle wall so a beveled rim of fat + muscle frames the bone/organs
//   behind, while the far back wall (`!FRONT_FACING`) stays dark interior flesh.

uniform vec4 tissue_color : source_color = vec4(0.50, 0.035, 0.026, 1.0);
uniform vec4 tissue_deep : source_color = vec4(0.21, 0.009, 0.007, 1.0);
uniform vec4 fat_color : source_color = vec4(0.78, 0.50, 0.32, 1.0);
uniform vec4 clot_color : source_color = vec4(0.13, 0.004, 0.004, 1.0);
uniform float grime = 0.24;
uniform float wetness : hint_range(0.0, 1.0) = 0.92;
uniform float wet_boost : hint_range(0.0, 1.0) = 1.0;
uniform float fat_amount : hint_range(0.0, 1.0) = 0.50;

uniform bool is_lining = false;
uniform int wound_count = 0;
uniform sampler2D wound_data_tex : filter_nearest, repeat_disable;

varying vec3 v_bind_pos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float total = 0.0;
	float amplitude = 0.5;
	for (int i = 0; i < 4; i++) {
		total += value_noise(p) * amplitude;
		p = p * 2.03 + vec2(17.1, 9.7);
		amplitude *= 0.5;
	}
	return total;
}

void vertex() {
	v_bind_pos = CUSTOM0.xyz;
}

void fragment() {
	float min_outer = 4.0;
	float min_inner = 4.0;
	float wound_depth_shade = 0.0;
	float fat_ring = 0.0;

	int count = min(wound_count, 16);
	if (is_lining && count > 0) {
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
			if (sx * sx + sy * sy + sz * sz > 4.0) {
				continue;
			}

			vec2 plane = vec2(sx, sy);
			float ang = atan(plane.y, abs(plane.x) < 1e-5 ? 1e-5 : plane.x);
			float seed = r3.w;
			float jag = (value_noise(vec2(ang * 3.2 + seed * 7.1, seed * 3.7)) - 0.5) * 0.30;
			float d = length(vec3(plane * (1.0 + jag), sz));
			if (d < min_outer) {
				min_outer = d;
			}

			// Subcutaneous fat border near the outer cut margin, deepening into
			// dark striated muscle and cavity core toward the center.
			float inner_ratio = r1.w;
			float margin = smoothstep(max(inner_ratio + 0.04, 0.54), 0.94, d) * (1.0 - smoothstep(0.94, 1.18, d));
			fat_ring = max(fat_ring, margin);
			float center_dark = 1.0 - smoothstep(0.0, max(inner_ratio + 0.35, 0.62), d);
			wound_depth_shade = max(wound_depth_shade, center_dark);

			if (inner_ratio > 0.02) {
				float inner_d = d / inner_ratio;
				if (inner_d < min_inner) {
					min_inner = inner_d;
				}
			}
		}
	}

	vec2 p = (UV - vec2(0.5)) * 2.0;
	float d = clamp(length(p), 0.0, 1.0);
	float angle = atan(p.y, p.x);
	float coarse = is_lining
		? fbm(v_bind_pos.xy * 26.0 + vec2(v_bind_pos.z * 19.0, 3.7))
		: fbm(vec2(angle * 2.1, d * 7.5) + vec2(3.7, 8.1));
	float fine = is_lining
		? fbm(v_bind_pos.yz * 58.0 + vec2(v_bind_pos.x * 41.0, 5.0))
		: fbm(UV * 23.0 + vec2(5.0, 2.0));
	float bundles = is_lining
		? fbm(vec2(v_bind_pos.y * 74.0, (v_bind_pos.x + v_bind_pos.z) * 28.0))
		: fbm(vec2(angle * 5.4, d * 17.0) + vec2(12.0, 4.0));

	float rim = is_lining ? 0.0 : smoothstep(0.86, 1.0, d);
	float recess = is_lining ? wound_depth_shade : (1.0 - smoothstep(0.0, 0.78, d));
	float dark = smoothstep(0.42, 0.80, coarse * 0.60 + bundles * 0.50);

	vec3 color = mix(tissue_color.rgb, tissue_deep.rgb, recess * 0.52 + dark * 0.28);
	float fat_marbling = smoothstep(0.42, 0.68, coarse * 0.58 + bundles * 0.44 + fine * 0.24);
	float fat_mask = is_lining
		? clamp(fat_ring * 0.78 + fat_marbling * fat_amount * 0.28, 0.0, 0.85)
		: fat_marbling * smoothstep(0.06, 0.34, d) * (1.0 - rim) * fat_amount * 0.32;
	color = mix(color, fat_color.rgb, fat_mask);
	color = mix(color, clot_color.rgb, rim * 0.82);
	if (is_lining && min_inner < 1.35) {
		float inner_lip = (1.0 - smoothstep(0.95, 1.32, min_inner)) * smoothstep(0.75, 1.0, min_inner);
		color = mix(color, clot_color.rgb, inner_lip * 0.75);
	}
	if (is_lining && !FRONT_FACING) {
		// Interior cavity backing: deeper shadowed meat behind bones/organs.
		color = mix(color, tissue_deep.rgb, 0.55);
	}
	color *= mix(1.0, 0.82, grime * (0.5 + dark * 0.5));

	float film = clamp(
		wetness * (0.56 + recess * 0.28 + (1.0 - rim) * 0.18) * (1.0 - rim * 0.55),
		0.0,
		1.0
	);
	film = clamp(film * (1.0 + wet_boost * 0.16), 0.0, 1.0);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);

	ALBEDO = color * mix(1.0, 0.70, film);
	ROUGHNESS = mix(0.40, 0.18, film);
	SPECULAR = mix(0.32, 0.46, film);
	float varnish = clamp(wet_boost * film, 0.0, 1.0);
	ROUGHNESS = mix(ROUGHNESS, 0.06, varnish * 0.52);
	SPECULAR = mix(SPECULAR, 0.72, varnish * 0.52);
	float interior_dim = (is_lining && !FRONT_FACING) ? 0.35 : 1.0;
	// Subtle dark-crimson wet bounce only — avoid orange/peach plastic glow.
	EMISSION = (tissue_color.rgb * 0.08 * film
		+ tissue_color.rgb * fres * 0.05 * film
		+ vec3(0.35, 0.05, 0.04) * pow(fres, 2.5) * 0.06 * varnish) * interior_dim;

	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALPHA = (is_lining && min_inner < 1.0) ? 0.0 : 1.0;
}
