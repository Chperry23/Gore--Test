shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, shadows_disabled, diffuse_burley;

// One instanced quad per splat. COLOR carries the blood colour and opacity;
// INSTANCE_CUSTOM: x seed, y shape (0 splat, 1 streak, 2 pool), z glow, w unused.
varying float v_seed;
varying float v_shape;
varying float v_glow;

void vertex() {
	v_seed = INSTANCE_CUSTOM.x;
	v_shape = INSTANCE_CUSTOM.y;
	v_glow = INSTANCE_CUSTOM.z;
}

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1, 0)), f.x),
		mix(hash2(i + vec2(0, 1)), hash2(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float s = v_seed * 37.0;
	float a = 0.0;
	if (v_shape > 1.5) {
		// Pool: a smooth, lobed blob.
		float ang = atan(uv.y, uv.x);
		float edge = 0.72 + 0.12 * sin(ang * 3.0 + s) + 0.08 * sin(ang * 7.0 - s) + 0.1 * (noise2(uv * 3.0 + s) - 0.5);
		a = 1.0 - smoothstep(edge - 0.04, edge, length(uv));
	} else if (v_shape > 0.5) {
		// Streak: a thin run down the wall with drip fingers.
		float w = 0.22 + 0.25 * noise2(vec2(uv.y * 2.0, s));
		float fingers = smoothstep(0.55, 0.75, noise2(vec2(uv.x * 9.0, s)));
		float len = mix(0.55, 1.0, fingers);
		a = (1.0 - smoothstep(w - 0.05, w, abs(uv.x))) * (1.0 - smoothstep(len - 0.05, len, -uv.y)) * step(-1.0, uv.y);
		a = max(a, (1.0 - smoothstep(0.35, 0.42, length(uv - vec2(0.0, 0.55)))));
		a *= 1.0 - smoothstep(0.85, 1.0, uv.y);
	} else {
		// Splat: ragged core, spikes and satellite drops.
		float ang = atan(uv.y, uv.x);
		float spikes = pow(noise2(vec2(ang * 4.0, s)), 3.0) * 0.55;
		float edge = 0.38 + 0.12 * noise2(uv * 4.0 + s) + spikes;
		a = 1.0 - smoothstep(edge - 0.03, edge, length(uv));
		vec2 cell = floor(uv * 6.0 + s);
		vec2 f = fract(uv * 6.0 + s) - 0.5;
		float drop = step(0.8, hash2(cell)) * (1.0 - smoothstep(0.12, 0.2, length(f)));
		a = max(a, drop * step(length(uv), 0.95));
	}
	float n = noise2(uv * 6.0 + s);
	if (a < 0.02) {
		discard;
	}
	ALBEDO = COLOR.rgb * (0.45 + 0.3 * n);
	ALPHA = a * COLOR.a;
	ROUGHNESS = 0.08 + 0.2 * n;
	SPECULAR = 0.9;
	EMISSION = COLOR.rgb * v_glow * (0.5 + 0.5 * n);
}
