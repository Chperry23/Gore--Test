shader_type spatial;
render_mode cull_disabled, diffuse_burley;

// Procedural cross-section used on the gib's cut caps and the retained limb
// rim cap. The retained neck bowl uses inner_tissue.gdshader.
// No textures: every ring, grain and speck is computed from UV and a hash.
// The cap mesh supplies radial UVs; the shader also tolerates other UVs.

uniform vec4 muscle_color : source_color = vec4(0.30, 0.018, 0.012, 1.0);
uniform vec4 muscle_dark : source_color = vec4(0.11, 0.006, 0.005, 1.0);
uniform vec4 fat_color : source_color = vec4(0.70, 0.45, 0.27, 1.0);
uniform vec4 bone_color : source_color = vec4(0.86, 0.77, 0.59, 1.0);
uniform float grime = 0.42;
uniform float bone_amount = 1.0;
// 0 = a dried, matte cut face; 1 = a freshly cut, wet one. A fresh cut leaks
// serum into the fascial seams between muscle bundles, and that fluid film is
// what makes it glisten under a room light.
uniform float wetness : hint_range(0.0, 1.0) = 0.55;
// 0 = the shipped serum film; 1 = the extra fresh-cut varnish used by the
// controlled look A/B. Kept at 1 for gameplay.
uniform float wet_boost : hint_range(0.0, 1.0) = 0.0;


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
	float d = length(p);
	float angle = atan(p.y, p.x);
	float radial = fbm(vec2(angle * 2.7, d * 10.0) + vec2(4.2, 1.3));
	float fine = fbm(UV * 19.0 + vec2(11.0, 3.0));
	// A coarser field breaks the serum film and varnish into wet and dry
	// islands; the shipped film was even across the whole cut face.
	float patch = fbm(UV * 6.3 + vec2(5.7, 2.9));
	float bone = (1.0 - smoothstep(0.10, 0.17 + radial * 0.05, d)) * bone_amount;
	// Fat is marbling, not a painted ring: a true annulus read as a bullseye on
	// every cap. The band is wobbled and broken up by the same noise as the
	// muscle, so it looks like fat between bundles.
	float fat_band = smoothstep(0.19, 0.26, d) * (1.0 - smoothstep(0.34, 0.47, d));
	float fat = fat_band * smoothstep(0.32, 0.60, radial * 0.7 + fine * 0.55);
	float vein = smoothstep(0.56, 0.68, radial) * (1.0 - bone);
	float dark = smoothstep(0.44, 0.82, fine) * (1.0 - bone);

	vec3 muscle = mix(muscle_color.rgb, muscle_dark.rgb, dark * 0.72);
	muscle = mix(muscle, muscle_color.rgb * 1.18, vein * 0.25);
	vec3 color = mix(muscle, fat_color.rgb, fat * 0.32);
	color = mix(color, bone_color.rgb, bone);
	color *= mix(0.72, 1.0, 1.0 - grime * (0.35 + dark * 0.4));

	// The film pools in the radial seams between muscle bundles and thins over
	// the fat; bare bone and the outer ring stay comparatively dry. The patch
	// field then leaves some areas glazed and others only damp, so one cut
	// never reads as a single evenly varnished surface.
	float seam = smoothstep(0.5, 0.72, radial);
	float film = clamp(
		wetness * (0.45 + seam * 0.55) * (1.0 - bone * 0.85) * (1.0 - fat * 0.5), 0.0, 1.0
	);
	film = clamp(film * mix(0.72, 1.26, patch) * (1.0 + wet_boost * 0.22), 0.0, 1.0);
	float varnish = clamp(wet_boost * film, 0.0, 1.0);
	float base_rough = mix(
		0.44, 0.76, clamp(smoothstep(0.05, 0.9, d) + fine * 0.08, 0.0, 1.0)
	);
	base_rough += (patch - 0.5) * 0.10;
	// A wet surface reflects more at glancing angles, not head-on.
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);

	// A wet surface darkens its own diffuse (the film refracts light away) and
	// turns the reflection sharp; both are what separate fresh meat from clay.
	ALBEDO = color * mix(1.0, 0.86, film);
	ROUGHNESS = mix(mix(base_rough, 0.09, film), 0.8, bone);
	ROUGHNESS = mix(ROUGHNESS, 0.055, varnish * 0.75);
	SPECULAR = mix(mix(0.34, 0.55, film), 0.2, bone);
	SPECULAR = mix(SPECULAR, 0.68, varnish * 0.8);
	// Serum film: a sharp glint plus a broad grazing sheen. The sheen is the cue
	// that survives at the distance the player actually sees a gib from.
	// The glint alone is not enough: from a standing eye the ceiling lights
	// reflect away from the top facets, so a broad grazing sheen carries the
	// "fresh, still leaking" read on the silhouette of every cut.
	// A cut face must not read as an empty socket when it faces away from the
	// room key. A faint self-lit base keeps the meat colour in shadow, the
	// same way the retained neck dish does; the wet film still supplies the
	// highlight on top of it.
	// Keep wet meat dark oxygenated crimson without peach/orange self-glow.
	EMISSION = muscle_color.rgb * 0.06
		+ muscle_color.rgb * fres * 0.08 * film
		+ vec3(0.38, 0.06, 0.05) * pow(fres, 2.4) * 0.09 * film * mix(0.65, 1.15, patch)
		+ vec3(0.42, 0.08, 0.06) * pow(fres, 2.0) * 0.06 * varnish;
}
