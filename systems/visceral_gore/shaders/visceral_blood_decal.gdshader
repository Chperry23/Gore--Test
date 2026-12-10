shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley;

// Visceral Gore v2 — Dynamic, living 4-mode glossy wet blood decal shader.
// Uses per-instance uniforms so 112 surface-conforming decals share one material:
//   u_mode = 0: Living arterial pool (organically creeps outward + subtle flow shimmer)
//   u_mode = 1: High-velocity directional whip-spray / floor smear (unfurls on impact)
//   u_mode = 2: Live gravity-running wall drips with glistening falling beads
//   u_mode = 3: Organic arterial drip & fine micro-spatter cluster

instance uniform int u_mode = 0;
instance uniform float u_seed = 1.0;
instance uniform float u_growth = 1.0;
instance uniform float u_age = 0.0;
instance uniform float u_opacity = 1.0;
uniform vec3 blood_tint = vec3(1.0);

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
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
	float t = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		t += noise2d(p) * a;
		p = p * 2.05 + vec2(11.3, 7.1);
		a *= 0.5;
	}
	return t;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float s = u_seed;
	float mask = 0.0;
	float thickness = 0.0;
	float rim_wet = 0.0;
	float shimmer = 0.0;

	if (u_mode == 0) {
		// Living organic arterial pool creeping outward with scalloped lobes + subtle surface flow!
		float g = clamp(u_growth, 0.06, 1.0);
		vec2 q = p / g;
		float ang = atan(q.y, q.x);
		float r = length(q);
		// Domain-warped organic fluid tendrils.
		float flow = min(u_age * 0.16, 1.15);
		float lobe = (noise2d(vec2(ang * 2.8 + s * 3.1, s * 1.7 + flow * 0.25)) - 0.5) * 0.34
			+ (noise2d(vec2(ang * 6.8 - s * 2.3, s * 5.9)) - 0.5) * 0.16
			+ (fbm(q * 3.2 + vec2(s * 2.1, -flow * 0.2)) - 0.5) * 0.14;
		float edge = 0.78 + lobe;
		mask = 1.0 - smoothstep(edge - 0.045, edge + 0.022, r);
		thickness = clamp(1.0 - r / max(edge, 0.01), 0.0, 1.0);
		// Brighter wet crimson leading meniscus right at the creeping pool edge.
		rim_wet = smoothstep(edge - 0.16, edge - 0.03, r) * mask;
		// Subtle slow specular ripple while actively bleeding/spreading.
		float active_bleed = clamp(1.0 - u_age * 0.09, 0.0, 1.0);
		shimmer = sin(r * 18.0 - TIME * 2.6 + s * 6.0) * 0.5 + 0.5;
		shimmer *= active_bleed * thickness * 0.16;

		// Fine satellite splatter dots outside pool perimeter.
		float sat_n = noise2d(p * 12.5 + vec2(s * 4.3, s * 2.1));
		float sat_ring = smoothstep(edge * g, edge * g + 0.16, length(p))
			* (1.0 - smoothstep(0.84, 0.99, length(p)));
		float sat = smoothstep(0.75, 0.83, sat_n) * sat_ring;
		mask = max(mask, sat);
	} else if (u_mode == 1) {
		// Dynamic directional bullet/gibs whip-spray that unfurls smoothly along +Y!
		float g = clamp(u_growth, 0.05, 1.0);
		float along = (p.y + 1.0) * 0.5;
		float active_len = along / g;
		float spread = mix(0.20, 0.68, pow(clamp(along, 0.0, 1.0), 0.68));
		float ray_n = fbm(vec2(p.x * 8.2 + s * 3.7, along * 3.6 - s * 1.9));
		float streaks = smoothstep(0.30, 0.62, ray_n);
		float core = 1.0 - smoothstep(spread * (0.38 + ray_n * 0.68), spread * (0.56 + ray_n * 0.72), abs(p.x));
		float head_env = smoothstep(0.01, 0.09, along);
		float tail_env = 1.0 - smoothstep(0.55 + ray_n * 0.42, 1.0, active_len);
		// Fine elongated directional splash teardrops at the outer spray fan.
		float drop_n = noise2d(vec2(p.x * 18.0 + s * 2.1, along * 11.0 - s * 4.7));
		float drops = smoothstep(0.67, 0.77, drop_n) * head_env * tail_env * core;
		mask = clamp(core * head_env * tail_env * streaks + drops, 0.0, 1.0);
		thickness = mask * (1.0 - along * 0.52);
		rim_wet = drops * 0.6;
	} else if (u_mode == 2) {
		// Impact blotch + staggered viscous gravity tendrils crawling down walls in real time!
		float top_r = length(vec2(p.x * 1.38, (p.y + 0.68) * 2.35));
		float top_n = (fbm(p * 6.5 + vec2(s * 2.3, s * 4.1)) - 0.5) * 0.28;
		float top_blob = 1.0 - smoothstep(0.32, 0.52, top_r + top_n);

		float g = clamp(u_growth, 0.04, 1.0);
		float down = (p.y + 0.70);
		// Layer two staggered frequencies of vertical drip lanes.
		float lane_a = noise2d(vec2(p.x * 11.5 + s * 5.3, s * 2.7));
		float lane_b = noise2d(vec2(p.x * 21.0 - s * 3.1, s * 6.4));
		float lane_mask = max(smoothstep(0.54, 0.72, lane_a), smoothstep(0.66, 0.80, lane_b) * 0.85);
		float lane_len = g * 1.66 * (0.28 + lane_a * 0.55 + lane_b * 0.25);
		float wobble = (noise2d(vec2(down * 9.5 + s, p.x * 13.0)) - 0.5) * 0.055;
		float drip = lane_mask * smoothstep(0.0, 0.07, down) * (1.0 - smoothstep(lane_len - 0.09, lane_len, down + wobble));
		// Glistening bulging droplet bead riding the front of every active gravity rivulet!
		float tip = lane_mask * (1.0 - smoothstep(0.0, 0.075, abs(down - lane_len + 0.035)));
		mask = clamp(max(top_blob, max(drip, tip * 0.95)), 0.0, 1.0);
		thickness = clamp(top_blob * 0.82 + tip * 0.96 + drip * 0.48, 0.0, 1.0);
		rim_wet = tip;
	} else {
		// Mode 3: Cohesive wet liquid droplet splash (glossy irregular center + radial satellite droplets).
		float g = clamp(u_growth, 0.18, 1.0);
		vec2 q = p / g;
		float ang = atan(q.y, q.x);
		float r = length(q);
		float lobe = (noise2d(vec2(ang * 3.8 + s * 4.1, s * 2.3)) - 0.5) * 0.36
			+ (noise2d(vec2(ang * 9.0 - s * 1.9, s * 6.7)) - 0.5) * 0.14;
		float core_edge = 0.46 + lobe;
		float core_blob = 1.0 - smoothstep(core_edge - 0.06, core_edge + 0.03, r);
		float sat_ring = smoothstep(core_edge, core_edge + 0.14, r) * (1.0 - smoothstep(0.68, 0.96, r));
		float sat_dots = smoothstep(0.68, 0.78, noise2d(q * 9.5 + vec2(s * 3.1, s * 7.3))) * sat_ring;
		mask = clamp(max(core_blob, sat_dots), 0.0, 1.0);
		thickness = clamp(core_blob * (1.0 - r * 0.9) + sat_dots * 0.65, 0.0, 1.0);
		rim_wet = clamp(smoothstep(core_edge - 0.14, core_edge - 0.02, r) * core_blob + sat_dots * 0.6, 0.0, 1.0);
	}

	float alpha = mask * u_opacity;
	if (alpha < 0.035) {
		discard;
	}

	// Realistic arterial color: rich oxygenated crimson at wet leading rims & fresh impacts,
	// coagulating dark venous crimson in thick pools & aged blood.
	float dry = clamp(u_age * 0.012, 0.0, 0.55);
	vec3 bright_arterial = vec3(0.50, 0.018, 0.013);
	vec3 deep_pool = vec3(0.24, 0.006, 0.005);
	vec3 col = mix(bright_arterial, deep_pool, clamp(thickness * 0.55 + dry * 0.55, 0.0, 1.0));
	col = mix(col, vec3(0.58, 0.03, 0.02), rim_wet * (1.0 - dry) * 0.45);

	ALBEDO = clamp(col * blood_tint, vec3(0.0), vec3(1.0));
	ROUGHNESS = clamp(mix(0.045, 0.30, dry + (1.0 - thickness) * 0.20) - shimmer * 0.03, 0.03, 0.45);
	SPECULAR = mix(0.95, 0.42, dry);
	CLEARCOAT = mix(0.95, 0.24, dry);
	CLEARCOAT_ROUGHNESS = clamp(mix(0.06, 0.30, dry) - shimmer * 0.03, 0.04, 0.4);
	METALLIC = 0.0;
	ALPHA = clamp(alpha, 0.0, 0.97);
}
