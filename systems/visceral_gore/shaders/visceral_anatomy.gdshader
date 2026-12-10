shader_type spatial;
render_mode cull_disabled, diffuse_burley;

// Visceral Gore v2 — Procedural 3D anatomy surface for bones, organs, and brain.
// Uses object-space noise so sculpted procedural anatomy meshes read organic,
// veined, wet, and richly detailed from any angle without UV seams.

uniform int surface_kind = 0; // 0 = ivory bone, 1 = wet crimson organ, 2 = brain tissue, 3 = glossy intestines, 4 = fat
uniform float wetness : hint_range(0.0, 1.0) = 0.85;
uniform float blood_coat : hint_range(0.0, 1.0) = 0.35;

varying vec3 v_local;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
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
	float t = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		t += vnoise(p) * a;
		p = p * 2.04 + vec2(13.7, 7.3);
		a *= 0.5;
	}
	return t;
}

void vertex() {
	v_local = VERTEX;
}

void fragment() {
	vec3 p = v_local;
	float coarse = fbm(p.xz * 14.0 + p.y * 7.0);
	float fine = fbm(p.xy * 36.0 + p.z * 24.0 + vec2(3.1, 5.7));
	float patch_n = fbm(p.xy * 9.0 + p.z * 6.0 + vec2(4.2, 8.1));

	vec3 col;
	float rough_base;
	float coat_amt;

	if (surface_kind == 0) {
		// Ivory bone with micro-pores and bloody stain patches.
		vec3 bone_light = vec3(0.86, 0.79, 0.64);
		vec3 bone_dark = vec3(0.60, 0.50, 0.36);
		float pore = smoothstep(0.68, 0.84, fine);
		col = mix(bone_light, bone_dark, coarse * 0.35 + pore * 0.25);
		float stain = smoothstep(0.46, 0.72, patch_n) * blood_coat;
		col = mix(col, vec3(0.32, 0.022, 0.018), stain * 0.72);
		rough_base = mix(0.42, 0.18, stain);
		coat_amt = wetness * (0.25 + stain * 0.65);
	} else if (surface_kind == 2) {
		// Brain tissue: pale pink-grey folded sulci grooves with dark bloody creases.
		float sulci = abs(sin((p.x * 46.0 + coarse * 6.0)) * cos((p.z * 42.0 + fine * 5.0)));
		float crease = 1.0 - smoothstep(0.08, 0.36, sulci);
		vec3 cortex = vec3(0.72, 0.44, 0.42);
		vec3 groove = vec3(0.24, 0.032, 0.030);
		col = mix(cortex, groove, crease * 0.78);
		col = mix(col, vec3(0.26, 0.014, 0.012), smoothstep(0.52, 0.80, patch_n) * 0.45);
		rough_base = 0.16;
		coat_amt = wetness * 0.88;
	} else if (surface_kind == 4) {
		// Lumpy yellow adipose tissue with bloody membranes.
		float lob = smoothstep(0.40, 0.70, fine);
		col = mix(vec3(0.80, 0.62, 0.34), vec3(0.62, 0.40, 0.20), coarse * 0.5 + lob * 0.3);
		col = mix(col, vec3(0.36, 0.03, 0.02), smoothstep(0.55, 0.78, patch_n) * 0.55);
		rough_base = 0.22;
		coat_amt = wetness * 0.80;
	} else if (surface_kind == 3) {
		// Glossy intestinal coils: warm purplish-pink slick visceral membrane + crimson blood.
		float vein = smoothstep(0.55, 0.74, fine * 0.7 + coarse * 0.4);
		vec3 gut_base = vec3(0.56, 0.17, 0.15);
		vec3 gut_deep = vec3(0.24, 0.028, 0.025);
		col = mix(gut_base, gut_deep, coarse * 0.55);
		col = mix(col, vec3(0.76, 0.36, 0.28), vein * 0.32);
		rough_base = 0.11;
		coat_amt = wetness * 0.96;
	} else {
		// Heart / lungs / liver: rich oxygenated deep crimson-maroon with fat veins.
		float vein = smoothstep(0.56, 0.74, coarse * 0.75 + fine * 0.35);
		vec3 org_base = vec3(0.36, 0.032, 0.028);
		vec3 org_deep = vec3(0.13, 0.006, 0.006);
		col = mix(org_base, org_deep, coarse * 0.50);
		col = mix(col, vec3(0.64, 0.32, 0.22), vein * 0.24);
		rough_base = 0.15;
		coat_amt = wetness * 0.88;
	}

	float film = clamp(coat_amt * mix(0.6, 1.15, patch_n), 0.0, 1.0);
	ALBEDO = col * mix(1.0, 0.82, film);
	ROUGHNESS = mix(rough_base, 0.08, film * 0.75);
	SPECULAR = mix(0.38, 0.82, film);
	CLEARCOAT = film * 0.82;
	CLEARCOAT_ROUGHNESS = 0.18;
	METALLIC = 0.0;
	EMISSION = (surface_kind == 0) ? vec3(0.0) : (col * 0.04 * film);
}
