shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

// Visceral Gore v2 — Soft billowing radial-FBM fluid blood aerosol mist puff.
// Replaces hard-edged translucent spheres with organic atomized crimson vapor.

instance uniform float u_seed = 1.0;
instance uniform float u_life = 0.0; // 0 = fresh burst, 1 = fully dissipated
instance uniform float u_density = 0.72;
uniform vec3 blood_tint = vec3(1.0);

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float noise2d(vec2 p) {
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
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += noise2d(p) * a;
		p = p * 2.07 + vec2(9.4, 5.1);
		a *= 0.5;
	}
	return v;
}

void vertex() {
	// Camera-facing soft billboard preserving node scale.
	vec3 sx = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	mat4 bb = mat4(
		vec4(INV_VIEW_MATRIX[0].xyz * sx.x, 0.0),
		vec4(INV_VIEW_MATRIX[1].xyz * sx.y, 0.0),
		vec4(INV_VIEW_MATRIX[2].xyz * sx.z, 0.0),
		MODEL_MATRIX[3]
	);
	MODELVIEW_MATRIX = VIEW_MATRIX * bb;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}
	float s = u_seed;
	// Gently rotate & billow the mist texture over its lifetime.
	float ang = s * 6.283 + u_life * (0.9 + fract(s * 3.7) * 0.8);
	float ca = cos(ang);
	float sa = sin(ang);
	vec2 rp = mat2(vec2(ca, -sa), vec2(sa, ca)) * p;

	float n1 = fbm(rp * 2.6 + vec2(s * 4.1, -u_life * 1.4));
	float n2 = fbm(rp * 5.2 - vec2(u_life * 1.8, s * 7.3));
	float radial = pow(clamp(1.0 - r, 0.0, 1.0), 2.4);
	float wisps = smoothstep(0.10, 0.85, n1 * 0.55 + n2 * 0.45);
	float fade = pow(clamp(1.0 - u_life, 0.0, 1.0), 1.45) * smoothstep(0.0, 0.08, u_life + 0.06);

	float alpha = radial * wisps * fade * u_density;
	if (alpha < 0.015) {
		discard;
	}

	// Rich arterial mist: deep dark core, translucent crimson edges.
	vec3 core_col = vec3(0.24, 0.008, 0.006);
	vec3 edge_col = vec3(0.58, 0.035, 0.028);
	ALBEDO = clamp(mix(edge_col, core_col, clamp(radial * 0.8 + n1 * 0.25, 0.0, 1.0)) * blood_tint, vec3(0.0), vec3(1.0));
	ALPHA = clamp(alpha, 0.0, 0.85);
}
