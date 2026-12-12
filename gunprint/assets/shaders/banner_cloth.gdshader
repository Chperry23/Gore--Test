shader_type spatial;
render_mode cull_disabled, diffuse_burley;

// A hanging faction banner. The old KayKit prop was a flat red card: this
// cloth gets its folds from geometry, and the weave, worn hem and badge are
// procedural so the banner reads at room distance without another texture.

uniform vec4 cloth_color : source_color = vec4(0.44, 0.050, 0.038, 1.0);
uniform vec4 cloth_shadow : source_color = vec4(0.19, 0.015, 0.011, 1.0);
uniform vec4 trim_color : source_color = vec4(0.62, 0.48, 0.27, 1.0);
uniform vec4 emblem_color : source_color = vec4(0.80, 0.68, 0.44, 1.0);
uniform float grime : hint_range(0.0, 1.0) = 0.32;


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


void fragment() {
	vec2 uv = UV;
	// Woven vertical threads and a soft dirt gradient from the hem upward.
	// Fade the high-frequency weave as it approaches pixel size so a banner
	// read from across the room does not shimmer when the camera moves.
	float detail = clamp(1.0 - max(fwidth(uv.x), fwidth(uv.y)) * 380.0, 0.0, 1.0);
	float weave = mix(0.5, sin(uv.x * 340.0) * 0.5 + 0.5, detail);
	float mottle = mix(0.5, value_noise(uv * vec2(18.0, 9.0)), detail);
	vec3 base = mix(cloth_color.rgb, cloth_shadow.rgb, uv.y * 0.30);
	base *= 0.88 + weave * 0.10;
	base *= 0.92 + mottle * 0.16;

	// Worn grime collects at the bottom and in the fold hollows.
	float dirt = smoothstep(0.55, 1.0, uv.y) * grime
		* (0.55 + mix(0.5, value_noise(uv * 30.0), detail) * 0.45);
	base = mix(base, vec3(0.055, 0.030, 0.020), dirt);

	// Cream hems, then a diamond badge with a thin ring above the swallowtail.
	float inside = step(0.055, uv.x) * step(uv.x, 0.945)
		* step(0.045, uv.y) * step(uv.y, 0.94);
	float border = 1.0 - inside;
	vec2 p = (uv - vec2(0.5, 0.46)) * vec2(1.0, 1.5);
	float diamond = abs(p.x) + abs(p.y);
	float badge = 1.0 - smoothstep(0.135, 0.150, diamond);
	float ring = smoothstep(0.175, 0.190, diamond) * (1.0 - smoothstep(0.205, 0.220, diamond));
	float mark = max(badge * 0.35, ring);
	base = mix(base, emblem_color.rgb, mark);
	base = mix(base, trim_color.rgb, border);

	ALBEDO = base;
	ROUGHNESS = 0.82 - weave * 0.04;
	SPECULAR = 0.34;
	// A trace of bounce keeps the hem and badge from turning into a black
	// card in an unlit corner.
	EMISSION = base * 0.045;
}
