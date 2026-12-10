shader_type spatial;
render_mode cull_disabled, diffuse_burley;

// Visceral Gore v2 — Solid watertight anatomical muscle core & cut cross-section.
// Modes:
//   carve_cavities = true  -> Anterior chest/abdomen muscle wall: solid on Stage 1
//                             hits (exposing fat + striated red muscle directly
//                             behind torn clothing), scissors inner opening on
//                             Stage 2+ hits (`inner_ratio > 0`) to look cleanly
//                             into the 3D ribcage & organs with zero void behind.
//   is_cross_section = true -> Severed stump / detached limb cut cap with radial
//                              subcutaneous fat cuff, striated muscle bundles,
//                              and central bone marrow ring.
//   is_cavity_back = true  -> Deep shadowed clotted crimson dorsal cavity wall
//                             behind the ribcage & organs (never carves holes).

uniform vec4 muscle_bright : source_color = vec4(0.42, 0.028, 0.022, 1.0);
uniform vec4 muscle_deep : source_color = vec4(0.14, 0.007, 0.006, 1.0);
uniform vec4 fat_color : source_color = vec4(0.74, 0.48, 0.30, 1.0);
uniform vec4 clot_color : source_color = vec4(0.08, 0.003, 0.003, 1.0);
uniform vec4 bone_marrow : source_color = vec4(0.78, 0.68, 0.50, 1.0);

uniform bool carve_cavities = false;
uniform bool is_cross_section = false;
uniform bool is_cavity_back = false;
// Cross-section layout: 0 = limb (central bone), 1 = neck (trachea, oesophagus,
// carotids, cervical spine), 2 = waist (lumbar spine + packed bowel loops),
// 3 = torn skin flap (skin tone at base -> bloody tip).
uniform int section_style = 0;
uniform vec4 skin_tone : source_color = vec4(0.40, 0.25, 0.19, 1.0);
uniform float wetness : hint_range(0.0, 1.0) = 0.88;

uniform int wound_count = 0;
// Carve only wounds that go right through (row 4 depth 2): the cavity's back
// wall stays shut behind an ordinary wound.
uniform bool through_only = false;
// The carved lining is an inset copy of the clothes, tie and collar included,
// so away from a wound it can poke out where the clothes fold (the collar's V,
// the tie's edges). Gated, it draws only within `gate_reach` radii of a
// wound's axis, which covers every hole the shell can open.
uniform bool wound_gated = false;
uniform float gate_reach = 1.9;
uniform sampler2D wound_tex : filter_nearest, repeat_disable;

varying vec3 v_bind_pos;
varying vec3 v_local_pos;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

float fbm(vec2 p) {
	float total = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		total += value_noise(p) * amp;
		p = p * 2.03 + vec2(17.1, 9.7);
		amp *= 0.5;
	}
	return total;
}

void vertex() {
	v_bind_pos = CUSTOM0.xyz;
	v_local_pos = VERTEX;
}

void fragment() {
	float min_inner = 4.0;
	float fat_ring = 0.0;
	float depth_shade = 0.0;
	float near = 99.0;

	if (carve_cavities && wound_count > 0) {
		int count = min(wound_count, 48);
		for (int i = 0; i < count; i++) {
			vec4 r0 = texelFetch(wound_tex, ivec2(i, 0), 0);
			if (r0.w < 0.5) {
				continue;
			}
			vec4 r1 = texelFetch(wound_tex, ivec2(i, 1), 0);
			vec4 r2 = texelFetch(wound_tex, ivec2(i, 2), 0);
			vec4 r3 = texelFetch(wound_tex, ivec2(i, 3), 0);
			if (through_only && texelFetch(wound_tex, ivec2(i, 4), 0).x < 1.5) {
				continue;
			}

			vec3 local = v_bind_pos - r0.xyz;
			float sx = dot(local, r1.xyz);
			float sy = dot(local, r2.xyz);
			float sz = dot(local, r3.xyz);
			if (abs(sz) < 2.5) {
				near = min(near, length(vec2(sx, sy)));
			}
			if (sx * sx + sy * sy + sz * sz > 4.0) {
				continue;
			}

			vec2 plane = vec2(sx, sy);
			float ang = atan(plane.y, abs(plane.x) < 1e-5 ? 1e-5 : plane.x);
			float seed = r3.w;
			float jag = (value_noise(vec2(ang * 3.4 + seed * 7.1, seed * 3.7)) - 0.5) * 0.30;
			float d = length(vec3(plane * (1.0 + jag), sz));

			float inner_ratio = r1.w;
			float margin = smoothstep(max(inner_ratio + 0.04, 0.55), 0.92, d)
				* (1.0 - smoothstep(0.92, 1.16, d));
			fat_ring = max(fat_ring, margin);
			depth_shade = max(depth_shade, 1.0 - smoothstep(0.0, max(inner_ratio + 0.35, 0.65), d));

			if (inner_ratio > 0.02) {
				// Cut a crisp anatomical tunnel along the wound normal (r3) so anterior
				// muscle walls open cleanly into the 3D organs without shrinking away
				// from depth offset behind the outer jacket, while still bounding depth.
				// Deeper erosion (row 4's depth) carries the tunnel further in.
				float depth01 = texelFetch(wound_tex, ivec2(i, 4), 0).x;
				float inner_d = length(vec3(plane * (1.0 + jag), sz * mix(0.55, 0.30, depth01))) / inner_ratio;
				if (inner_d < min_inner) {
					min_inner = inner_d;
				}
			}
		}
	}

	if (wound_gated && near > gate_reach) {
		discard;
	}

	vec3 sample_p = is_cross_section ? vec3(UV * 2.0 - 1.0, 0.0) : (carve_cavities ? v_bind_pos * 10.0 : v_local_pos * 10.0);
	float coarse = fbm(sample_p.xy * 2.6 + vec2(sample_p.z * 1.9, 3.7));
	float fibers = fbm(vec2(sample_p.y * 8.5, (sample_p.x + sample_p.z) * 3.1));
	float patch_n = fbm(sample_p.xz * 2.2 + vec2(5.1, 1.9));

	vec3 col = mix(muscle_bright.rgb, muscle_deep.rgb, clamp(depth_shade * 0.55 + fibers * 0.45, 0.0, 1.0));

	if (is_cavity_back) {
		col = mix(muscle_deep.rgb * 0.65, clot_color.rgb, 0.55 + coarse * 0.35);
	} else if (is_cross_section) {
		vec2 p0 = (UV - vec2(0.5)) * 2.0;
		// Warp the layout so fat rim, muscle and bone are never neat circles.
		vec2 p = p0 + (vec2(fbm(p0 * 2.3 + vec2(3.1, 1.7)), fbm(p0 * 2.3 + vec2(8.4, 5.2))) - 0.5) * 0.38;
		float r = clamp(length(p), 0.0, 1.0);
		float radial = fbm(vec2(atan(p.y, p.x) * 2.5, r * 8.0) + vec2(2.1, 6.3));
		// Muscle bundles separated by dark fascia seams.
		float cells = value_noise(p * 7.5 + vec2(1.3, 4.7));
		float fascia = 1.0 - smoothstep(0.0, 0.07, abs(cells - 0.5));
		float bundle_tone = value_noise(p * 3.1 + vec2(9.2, 2.6));
		col = mix(muscle_bright.rgb * 1.1, muscle_deep.rgb, clamp(bundle_tone * 0.7 + coarse * 0.3, 0.0, 1.0));
		col = mix(col, clot_color.rgb, fascia * 0.55);
		float rim_fat = smoothstep(0.62, 0.80, r) * (1.0 - smoothstep(0.84, 0.97, r));
		float rim_clot = smoothstep(0.86, 1.0, r);
		col = mix(col, fat_color.rgb, rim_fat * 0.60 * (0.4 + radial * 0.6));
		col = mix(col, clot_color.rgb, rim_clot * 0.75);
		// Clotted dark blobs and bright fresh blood pooling on the cut.
		float clots = smoothstep(0.58, 0.78, fbm(p0 * 4.2 + vec2(7.7, 3.3)));
		float fresh = smoothstep(0.62, 0.82, fbm(p0 * 3.0 + vec2(1.9, 9.6)));
		col = mix(col, clot_color.rgb * 0.8, clots * 0.65);
		col = mix(col, vec3(0.50, 0.02, 0.015), fresh * 0.55);
		// Torn fibre speckle.
		col *= 0.82 + 0.36 * value_noise(p0 * 38.0);
		if (section_style == 3) {
			float tip = UV.y;
			col = mix(skin_tone.rgb, muscle_bright.rgb * 0.8, smoothstep(0.15, 0.85, tip + (radial - 0.5) * 0.3));
			col = mix(col, clot_color.rgb, smoothstep(0.75, 1.0, tip) * 0.6);
		} else if (section_style == 1) {
			// Neck: trachea ring at the front, oesophagus behind, carotids at the sides, vertebra at the back.
			float trach = length(p - vec2(0.0, 0.46));
			float trach_ring = smoothstep(0.10, 0.14, trach) * (1.0 - smoothstep(0.20, 0.25, trach));
			float trach_hole = 1.0 - smoothstep(0.08, 0.11, trach);
			float eso = length((p - vec2(0.0, 0.16)) * vec2(1.0, 1.6));
			float eso_m = 1.0 - smoothstep(0.10, 0.15, eso);
			float car_l = 1.0 - smoothstep(0.05, 0.08, length(p - vec2(0.40, 0.22)));
			float car_r = 1.0 - smoothstep(0.05, 0.08, length(p - vec2(-0.40, 0.22)));
			float vert = length((p - vec2(0.0, -0.40)) * vec2(1.0, 1.25));
			float vert_bone = 1.0 - smoothstep(0.20, 0.25, vert);
			float cord = 1.0 - smoothstep(0.06, 0.09, length(p - vec2(0.0, -0.33)));
			col = mix(col, vec3(0.86, 0.74, 0.66), trach_ring * 0.9);
			col = mix(col, vec3(0.03, 0.002, 0.002), trach_hole);
			col = mix(col, vec3(0.50, 0.16, 0.14), eso_m * 0.85);
			col = mix(col, vec3(0.62, 0.02, 0.015), max(car_l, car_r));
			col = mix(col, bone_marrow.rgb, vert_bone * 0.92);
			col = mix(col, vec3(0.78, 0.66, 0.58), cord * 0.8);
		} else if (section_style == 2) {
			// Waist: lumbar vertebra at the back, packed glossy bowel loops in front.
			float vert = length((p - vec2(0.0, -0.55)) * vec2(1.0, 1.3));
			float vert_bone = 1.0 - smoothstep(0.17, 0.22, vert);
			float loops = abs(sin(p.x * 11.0 + sin(p.y * 7.0) * 1.6) * cos(p.y * 10.0 + p.x * 3.0));
			float gut = smoothstep(0.25, 0.55, loops) * smoothstep(-0.35, 0.0, p.y) * (1.0 - smoothstep(0.70, 0.85, r));
			col = mix(col, vec3(0.56, 0.18, 0.15), gut * 0.85);
			col = mix(col, vec3(0.18, 0.02, 0.02), (1.0 - smoothstep(0.15, 0.35, loops)) * smoothstep(-0.35, 0.0, p.y) * 0.6);
			col = mix(col, bone_marrow.rgb, vert_bone * 0.92);
		} else {
			// Off-centre broken bone: ivory cortex ring around dark red marrow.
			vec2 bp = p - vec2(0.10, -0.06);
			float br = length(bp * vec2(1.0, 1.2)) + (radial - 0.5) * 0.05;
			float cortex = (1.0 - smoothstep(0.17, 0.21, br)) * smoothstep(0.08, 0.11, br);
			float marrow = 1.0 - smoothstep(0.08, 0.11, br);
			col = mix(col, bone_marrow.rgb, cortex * 0.95);
			col = mix(col, vec3(0.32, 0.05, 0.04), marrow * 0.9);
		}
	} else {
		float marbling = smoothstep(0.46, 0.72, coarse * 0.6 + fibers * 0.4);
		float fat_mask = clamp(fat_ring * (carve_cavities ? 0.30 : 0.72) + marbling * 0.18, 0.0, 0.80);
		col = mix(col, fat_color.rgb, fat_mask);
		if (carve_cavities && min_inner < 1.32) {
			float inner_lip = (1.0 - smoothstep(0.95, 1.30, min_inner)) * smoothstep(0.75, 1.0, min_inner);
			col = mix(col, clot_color.rgb, inner_lip * 0.80);
		}
	}

	float film = is_cavity_back ? 0.25 : clamp(wetness * mix(0.55, 1.15, patch_n), 0.0, 1.0);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);

	ALBEDO = col * mix(1.0, 0.74, film);
	ROUGHNESS = is_cavity_back ? 0.62 : mix(0.42, 0.10, film);
	SPECULAR = is_cavity_back ? 0.18 : mix(0.32, 0.76, film);
	CLEARCOAT = is_cavity_back ? 0.0 : film * 0.68;
	CLEARCOAT_ROUGHNESS = 0.22;
	METALLIC = 0.0;
	// Subtle dark crimson bounce only so shadows stay rich without glowing orange.
	EMISSION = is_cavity_back
		? vec3(0.0)
		: (muscle_bright.rgb * 0.05 * film + vec3(0.30, 0.03, 0.025) * fres * 0.07 * film);

	if (carve_cavities) {
		// Inner flesh shell: softer wet sheen (no foil-like glare at grazing angles).
		ROUGHNESS = mix(0.45, 0.22, film);
		SPECULAR = 0.45;
		CLEARCOAT = film * 0.30;
		if (!FRONT_FACING) {
			// Far wall of an opened cavity: gets little direct light, so give it a
			// faint blood-red bounce instead of reading as a black void.
			ALBEDO = mix(muscle_deep.rgb, muscle_bright.rgb, 0.35 + coarse * 0.3);
			EMISSION = muscle_bright.rgb * 0.14;
		}
	}

	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALPHA = (carve_cavities && min_inner < 1.0) ? 0.0 : 1.0;
}
