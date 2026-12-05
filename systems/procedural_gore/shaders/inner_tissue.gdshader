shader_type spatial;
render_mode cull_disabled, diffuse_burley;

// The retained-body side of a sever. Unlike the gib's cut face (which shows a
// bone core), this is the inside of the torso cavity: deep muscle, marbled fat,
// a compressed clot at the cut rim, and a serum film that catches the room light.
// No textures: every band and speck is computed from the radial cap UVs.

uniform vec4 tissue_color : source_color = vec4(0.50, 0.035, 0.026, 1.0);
uniform vec4 tissue_deep : source_color = vec4(0.21, 0.009, 0.007, 1.0);
uniform vec4 fat_color : source_color = vec4(0.78, 0.50, 0.32, 1.0);
uniform vec4 clot_color : source_color = vec4(0.13, 0.004, 0.004, 1.0);
uniform float grime = 0.24;
// 0 = dry, matte cut; 1 = freshly opened, still leaking.
uniform float wetness : hint_range(0.0, 1.0) = 0.92;
// Capture-only varnish switch, matching the gib shaders' dry/wet A/B.
uniform float wet_boost : hint_range(0.0, 1.0) = 1.0;
uniform float fat_amount : hint_range(0.0, 1.0) = 0.50;

// Same two bind-space ellipsoids as the garment. wound_count stays 0 on a
// cap, so a cut face that shares this file stays solid. The lining material
// gets a smaller radius than the shirt, which leaves a lip of meat.
uniform int wound_count = 0;
uniform vec3 wound0_center = vec3(0.0);
uniform vec3 wound0_side = vec3(1.0, 0.0, 0.0);
uniform vec3 wound0_up = vec3(0.0, 1.0, 0.0);
uniform vec3 wound0_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 wound1_center = vec3(0.0);
uniform vec3 wound1_side = vec3(1.0, 0.0, 0.0);
uniform vec3 wound1_up = vec3(0.0, 1.0, 0.0);
uniform vec3 wound1_forward = vec3(0.0, 0.0, 1.0);

varying float v_hole;
varying vec2 v_hole_xy;

float _ellipsoid(vec3 bind_pos, vec3 center, vec3 side, vec3 up_axis, vec3 forward, out vec2 plane) {
	vec3 local = bind_pos - center;
	plane = vec2(dot(local, side), dot(local, up_axis));
	float jag = sin(plane.x * 47.0) * sin(plane.y * 31.0) * 0.08;
	return length(vec3(plane * (1.0 + jag), dot(local, forward)));
}

void vertex() {
	vec3 bind_pos = CUSTOM0.xyz;
	v_hole = 2.0;
	v_hole_xy = vec2(0.0);
	if (wound_count > 0) {
		vec2 plane = vec2(0.0);
		v_hole = _ellipsoid(bind_pos, wound0_center, wound0_side, wound0_up, wound0_forward, plane);
		v_hole_xy = plane;
	}
	if (wound_count > 1) {
		vec2 plane = vec2(0.0);
		float next = _ellipsoid(bind_pos, wound1_center, wound1_side, wound1_up, wound1_forward, plane);
		if (next < v_hole) {
			v_hole = next;
			v_hole_xy = plane;
		}
	}
}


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


void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float d = clamp(length(p), 0.0, 1.0);
	float angle = atan(p.y, p.x);
	float coarse = fbm(vec2(angle * 2.1, d * 7.5) + vec2(3.7, 8.1));
	float fine = fbm(UV * 23.0 + vec2(5.0, 2.0));
	float bundles = fbm(vec2(angle * 5.4, d * 17.0) + vec2(12.0, 4.0));

	// The cut rim is compressed, already clotted and comparatively dry. The
	// recessed centre is the fresh surface, which is both darker and wetter.
	float rim = smoothstep(0.86, 1.0, d);
	float recess = 1.0 - smoothstep(0.0, 0.78, d);
	float dark = smoothstep(0.46, 0.82, coarse * 0.65 + bundles * 0.45);

	vec3 color = mix(tissue_color.rgb, tissue_deep.rgb, recess * 0.32 + dark * 0.24);
	// Fat marbles between the muscle bundles instead of forming a painted ring.
	float fat = smoothstep(0.40, 0.66, coarse * 0.62 + bundles * 0.46 + fine * 0.24);
	fat *= smoothstep(0.06, 0.34, d) * (1.0 - rim);
	color = mix(color, fat_color.rgb, fat * fat_amount * 0.32);
	color = mix(color, clot_color.rgb, rim * 0.82);
	color *= mix(1.0, 0.82, grime * (0.5 + dark * 0.5));

	// Serum pools on the fresh tissue and thins over the clot; the rim stays
	// matte so the cavity has a readable, darker edge.
	float film = clamp(
		wetness * (0.54 + recess * 0.26 + (1.0 - rim) * 0.20) * (1.0 - rim * 0.58),
		0.0,
		1.0
	);
	film = clamp(film * (1.0 + wet_boost * 0.16), 0.0, 1.0);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);

	ALBEDO = color * mix(1.0, 0.72, film);
	// The serum film tightens the highlight; it must not turn the whole facet
	// into a mirror. A cavity is usually seen at a grazing angle, so a very low
	// roughness blows the cap out to pale plastic under the room key.
	ROUGHNESS = mix(0.42, 0.20, film);
	SPECULAR = mix(0.30, 0.40, film);
	float varnish = clamp(wet_boost * film, 0.0, 1.0);
	ROUGHNESS = mix(ROUGHNESS, 0.06, varnish * 0.50);
	SPECULAR = mix(SPECULAR, 0.68, varnish * 0.50);
	// The dry pass keeps only the faint subsurface base; the wet pass adds a
	// warm Fresnel sheen on top of the serum gloss.
	// A faint wet subsurface base keeps the deep cavity from going to black in
	// the collar shadow, where the ceiling key cannot reach it.
	// A cut inside the chest sits in shadow under the shirt; without a little
	// base glow the socket read as a black hole instead of dark meat.
	EMISSION = tissue_color.rgb * 0.18 * film
		+ tissue_color.rgb * fres * 0.03 * film
		+ vec3(0.72, 0.42, 0.30) * pow(fres, 2.4) * 0.06 * film
		+ vec3(0.85, 0.50, 0.38) * pow(fres, 1.8) * 0.20 * varnish;
	float ring = smoothstep(0.45, 0.92, length(v_hole_xy));
	ring *= 1.0 - smoothstep(0.92, 1.2, v_hole);
	ALBEDO = mix(ALBEDO, vec3(0.42, 0.015, 0.01), clamp(ring, 0.0, 0.7));
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALPHA = v_hole < 1.0 ? 0.0 : 1.0;
}
