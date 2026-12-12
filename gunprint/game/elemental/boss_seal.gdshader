shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// A swirling seal with three key sockets around its rim.
uniform vec4 socket_color[3];
uniform float socket_lit[3];
uniform float open = 0.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float a = atan(uv.y, uv.x);
	float swirl = noise(vec2(a * 3.0 + TIME * 0.8 - r * 6.0, r * 4.0 - TIME * 0.5));
	float disc = (1.0 - smoothstep(0.82, 0.86, r)) * (0.18 + 0.35 * swirl);
	float ring = smoothstep(0.8, 0.84, r) * (1.0 - smoothstep(0.88, 0.92, r));
	float runes = step(0.6, noise(vec2(a * 10.0, 3.0))) * smoothstep(0.66, 0.7, r) * (1.0 - smoothstep(0.74, 0.78, r));
	vec3 col = vec3(0.55, 0.45, 1.0) * (disc + ring * 1.5 + runes * 0.8);
	for (int i = 0; i < 3; i++) {
		float ang = 1.5708 + float(i) * 2.0944;
		vec2 c = vec2(cos(ang), sin(ang)) * 0.84;
		float d = length(uv - c);
		float socket = 1.0 - smoothstep(0.09, 0.12, d);
		float halo = (1.0 - smoothstep(0.1, 0.3, d)) * socket_lit[i];
		vec3 sc = socket_color[i].rgb * (0.25 + 2.5 * socket_lit[i] * (0.8 + 0.2 * sin(TIME * 4.0)));
		col += sc * socket + socket_color[i].rgb * halo * 0.8;
	}
	float alpha = 1.0 - open;
	ALBEDO = col * alpha;
	ALPHA = clamp(max(disc, ring) * alpha, 0.0, 1.0);
}
