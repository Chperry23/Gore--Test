shader_type spatial;
render_mode cull_disabled, diffuse_burley;

// Creature skin with wounds, ported from Gore--Test's visceral outer shell.
// Wounds live in the mesh's rest space (CUSTOM0 = rest vertex position), so a
// hole stays on the same patch of hide while the creature runs and twists.
// Layers, outside in: blood soak and gravity drips -> torn lip -> wet flesh ->
// the hole itself, through which the internals and the cavity wall show.

uniform vec4 albedo_tint : source_color = vec4(1.0);
uniform float roughness_amt : hint_range(0.0, 1.0) = 0.7;
uniform float metallic_amt : hint_range(0.0, 1.0) = 0.0;
uniform float slime : hint_range(0.0, 1.0) = 0.0;
// Layered bodies: the suit tears at 1.0, the muscle under it narrower, bone 0.
uniform float hole_scale = 1.0;
uniform vec3 base_emission : source_color = vec3(0.0);

uniform vec3 blood_color : source_color = vec3(0.4, 0.01, 0.02);
uniform float blood_glow = 0.0;
uniform vec3 flesh_color : source_color = vec3(0.66, 0.16, 0.15);
uniform vec3 cavity_color : source_color = vec3(0.17, 0.02, 0.02);

// Elemental buff: a pulsing fresnel rim plus a faint body glow.
uniform vec3 element_color : source_color = vec3(0.0);
uniform float element_energy = 0.0;
uniform float element_pulse = 2.0;
// 0 none, 1 fire (cracks of magma), 2 frost (rime), 3 storm (crawling veins), 4 venom (blotches)
uniform int element_pattern = 0;

uniform vec3 gravity_v = vec3(0.0, -1.0, 0.0);
uniform float rest_unit = 1.0; // rest-space units per metre, for noise scale
uniform int wound_count = 0;
uniform vec4 wound_a[12]; // xyz centre, w radius
uniform vec4 wound_b[12]; // xyz slash axis (length = elongation), w seed
uniform vec4 wound_c[12]; // x hole fraction, y soak reach, z age seconds at upload, w kind (0 hole, 1 bruise, 2 slash)

varying vec3 v_rest;

void vertex() {
	v_rest = CUSTOM0.xyz;
}

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise3(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x),
			mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x),
			mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void fragment() {
	vec3 base = albedo_tint.rgb;
	float rough = mix(roughness_amt, 0.12, slime);
	float spec = mix(0.5, 0.9, slime);
	vec3 emit = base_emission;
	vec3 p_m = v_rest * rest_unit; // metres

	float blood = 0.0;
	float flesh = 0.0;
	float bruise = 0.0;
	bool cut = false;
	vec3 g = normalize(gravity_v);
	vec3 side = normalize(cross(g, vec3(0.31, 0.71, 0.23)));

	for (int i = 0; i < 12; i++) {
		if (i >= wound_count) {
			break;
		}
		vec3 c = wound_a[i].xyz;
		float r = wound_a[i].w;
		vec3 d = v_rest - c;
		vec3 ax = wound_b[i].xyz;
		float el = length(ax);
		if (el > 0.001) {
			vec3 an = ax / el;
			float along = dot(d, an);
			d = d - an * along + an * (along / (1.0 + el));
		}
		float dist = length(d) / r;
		if (dist > 6.0) {
			continue;
		}
		float seed = wound_b[i].w;
		float n = noise3(d / r * 1.7 + seed * 7.0) * 0.6 + noise3(d / r * 5.0 - seed * 3.0) * 0.4;
		float hole = wound_c[i].x * hole_scale;
		float soak = wound_c[i].y;
		float kind = wound_c[i].w;
		float hole_edge = hole * (0.6 + 0.6 * n);
		if (kind < 1.5 && kind > 0.5) {
			// Blunt: a dark, wet bruise with a split in the middle, no hole.
			bruise = max(bruise, 1.0 - smoothstep(0.6, 1.4 + n * 0.5, dist));
			flesh = max(flesh, 1.0 - smoothstep(0.12, 0.28, dist + (n - 0.5) * 0.2));
		} else {
			if (dist < hole_edge) {
				cut = true;
			}
			// Bone and the deep layers show a wet ring, not a torn lip.
			float lip = hole_scale > 0.0 ? 0.45 + n * 0.25 : 0.25;
			flesh = max(flesh, (1.0 - smoothstep(hole_edge, hole_edge + lip, dist)) * (hole_scale > 0.0 ? 1.0 : 0.3));
		}
		float soak_r = soak * (0.75 + 0.6 * n);
		blood = max(blood, 1.0 - smoothstep(soak_r * 0.7, soak_r, dist));
		// Gravity drips: lanes that run down from the wound.
		float down = dot(v_rest - c, g) / r;
		float lane = noise3(vec3(dot(v_rest - c, side) / r * 3.2, seed * 11.0, 0.0));
		float reach = soak * 3.5 * lane;
		if (down > 0.0 && down < reach) {
			float lane_w = smoothstep(0.52, 0.7, lane) * (1.0 - smoothstep(reach * 0.7, reach, down));
			blood = max(blood, lane_w);
		}
	}

	if (cut) {
		discard;
	}

	vec3 col = base;
	// Elemental surface pattern, under the blood.
	if (element_pattern > 0 && element_energy > 0.0) {
		float pulse = 0.65 + 0.35 * sin(TIME * element_pulse + p_m.y * 3.0);
		float pat = 0.0;
		if (element_pattern == 1) {
			float cr = noise3(p_m * 9.0 + vec3(0.0, -TIME * 0.4, 0.0));
			pat = smoothstep(0.47, 0.5, cr) * (1.0 - smoothstep(0.5, 0.53, cr));
			col = mix(col, col * 0.35, 0.5);
		} else if (element_pattern == 2) {
			float fr = noise3(p_m * 14.0);
			col = mix(col, vec3(0.75, 0.9, 1.0), smoothstep(0.45, 0.8, fr) * 0.6);
			rough = mix(rough, 0.08, 0.5);
			pat = smoothstep(0.75, 0.9, fr) * 0.5;
		} else if (element_pattern == 3) {
			float v = noise3(p_m * 7.0 + vec3(TIME * 1.7, 0.0, TIME * 0.9));
			pat = smoothstep(0.48, 0.5, v) * (1.0 - smoothstep(0.5, 0.52, v)) * 1.6;
		} else if (element_pattern == 4) {
			float b = noise3(p_m * 6.0 + vec3(0.0, TIME * 0.2, 0.0));
			col = mix(col, element_color * 0.5, smoothstep(0.55, 0.7, b) * 0.7);
			pat = smoothstep(0.62, 0.72, b) * 0.4;
			rough = mix(rough, 0.15, 0.4);
		}
		emit += element_color * pat * element_energy * 2.0 * pulse;
	}

	col = mix(col, col * vec3(0.32, 0.12, 0.2), bruise * 0.85);
	col = mix(col, flesh_color * (0.75 + 0.4 * noise3(p_m * 40.0)), flesh);
	col = mix(col, blood_color, blood * 0.92);
	rough = mix(rough, 0.1, max(blood, flesh * 0.8));
	emit += blood_color * blood_glow * max(blood, flesh * 0.6) * 0.6;

	if (!FRONT_FACING) {
		// Through a hole: the far wall of the body cavity, wet and dark.
		float cav = noise3(p_m * 25.0);
		col = cavity_color * (0.6 + 0.7 * cav);
		rough = 0.2;
		emit = blood_color * blood_glow * 0.25 * cav;
	}

	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	emit += element_color * element_energy * fres * (0.7 + 0.3 * sin(TIME * element_pulse));

	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metallic_amt;
	SPECULAR = spec;
	EMISSION = emit;
}
