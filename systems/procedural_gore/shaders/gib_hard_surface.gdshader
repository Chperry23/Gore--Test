shader_type spatial;
render_mode cull_disabled, diffuse_burley;

// Procedural hard-surface film for the imported bone and organ gibs. The meshes
// are untextured, so every pore, seam and sheen patch is computed here. The one
// StandardMaterial3D gloss this replaces covered a whole piece evenly, which is
// what made a femur or a heart read as a plastic prop under the room light.
// The base colours start from the StandardMaterial3D values this replaced; the
// deep shadow and fat tones are new.

uniform vec4 base_color : source_color = vec4(0.83, 0.74, 0.55, 1.0);
uniform vec4 deep_color : source_color = vec4(0.58, 0.47, 0.31, 1.0);
uniform vec4 tissue_color : source_color = vec4(0.38, 0.052, 0.046, 1.0);
uniform vec4 tissue_deep : source_color = vec4(0.13, 0.006, 0.005, 1.0);
uniform vec4 fat_color : source_color = vec4(0.66, 0.38, 0.24, 1.0);
// 0 = dry bone, 1 = wet organ tissue. The film model is shared so the two read
// as one anatomy instead of as two unrelated props.
uniform float tissue_amount : hint_range(0.0, 1.0) = 0.0;
// Serum on the surface: how much fluid is left, and how much of it is the extra
// fresh-cut varnish the controlled look A/B adds on top.
uniform float wetness : hint_range(0.0, 1.0) = 0.62;
uniform float wet_boost : hint_range(0.0, 1.0) = 1.0;
uniform float grime : hint_range(0.0, 1.0) = 0.16;
// The matte roughness of the pre-pass still. Gameplay runs the wet value; the
// capture switch also flips the gib skin material beside it.
uniform float base_roughness : hint_range(0.0, 1.0) = 0.27;

// Object space: some imported pieces ship without usable UVs, so the noise
// cannot depend on a texture channel. Thickness and grain come from position.
varying vec3 local_pos;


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


void vertex() {
	local_pos = VERTEX;
}


void fragment() {
	vec3 p = local_pos;
	float coarse = fbm(p.xz * 13.0 + p.y * 6.0);
	float fine = fbm(p.xz * 37.0 + p.y * 21.0 + vec2(3.7, 8.1));
	// One extra low-frequency field is what the sheen breaks into islands on;
	// without it the serum film is another even coat.
	float patch = fbm(p.xy * 8.1 + p.z * 5.3 + vec2(5.7, 2.9));
	// Bone grain runs long: stretch one axis and keep the other tight instead
	// of leaving round blobs over the shaft.
	float grain = fbm(vec2(p.x * 46.0, (p.y + p.z) * 15.0) + vec2(1.3, 7.7));
	// A pore is the top of the fine noise, not a painted pattern: each one is
	// darkened and left rougher than the ivory around it.
	float pore = smoothstep(0.70, 0.84, fine);

	vec3 bone = mix(base_color.rgb, deep_color.rgb, coarse * 0.06 + grain * 0.04);
	bone *= mix(1.0, 0.90, pore * 0.45);
	// Organ: darker tissue with fat marbling and a thin lighter vein. The
	// darkening is kept light; the serum reflection, not a black pigment, is
	// what makes a fresh organ read glossy.
	float vein = smoothstep(0.56, 0.72, coarse * 0.8 + grain * 0.4);
	vec3 tissue = mix(tissue_color.rgb, tissue_deep.rgb, clamp(grain * 0.45, 0.0, 1.0));
	tissue = mix(tissue, fat_color.rgb, vein * 0.28 * (1.0 - grain));
	vec3 color = mix(bone, tissue, tissue_amount);
	color *= mix(0.82, 1.0, 1.0 - grime * (0.35 + grain * 0.4));

	// The film pools unevenly: the patch field is what turns one flat gloss
	// into wet and dry faces, so the highlight breaks up across a piece.
	float film = wetness * mix(0.35, 1.15, patch);
	// Bone carries more of its film than the first pass allowed: at 55% it read
	// duller than the pre-change still instead of a little shinier.
	film *= mix(0.90, 1.0, tissue_amount);
	// The A/B gate: the pre-pass still is a matte surface and gameplay is the
	// glazed one. Scaling the extra varnish by 0.30 was too small to see; the
	// switch has to remove the film, not merely thin it.
	film *= mix(0.10, 1.0, wet_boost);
	film = clamp(film, 0.0, 1.0);

	float rough = base_roughness + (grain - 0.5) * 0.16 + (coarse - 0.5) * 0.10;
	rough += pore * 0.10;
	rough = clamp(rough, 0.10, 0.80);
	// A broad wet reflection, not a mirror dot: the sharpest highlight covers
	// only a few pixels at character distance, so the film keeps a usable
	// spread and lets the patch field decide where it glints.
	float wet_rough = mix(0.28, 0.13, tissue_amount);
	ROUGHNESS = mix(rough, wet_rough, film);

	float spec = mix(0.42, 0.55, tissue_amount);
	SPECULAR = mix(spec, mix(0.85, 0.84, tissue_amount), film);

	// A clearcoat is a broad film reflection, not a mirror dot: it is what
	// brightens the whole upper surface under the room lights, which is how a
	// freshly cut piece reads wet from a standing eye.
	CLEARCOAT = film * 0.70;
	CLEARCOAT_ROUGHNESS = 0.28;

	// A wet surface reflects more at glancing angles, not head-on; the glint
	// alone vanishes from a standing eye, so a broad grazing sheen carries the
	// "freshly wet" read on the silhouette of the piece.
	float fres = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = pow(fres, 1.6);
	vec3 sheen = mix(vec3(0.92, 0.86, 0.70), vec3(0.88, 0.58, 0.48), tissue_amount);
	EMISSION = sheen * film * (0.20 + rim * 0.75)
		* 0.80 * mix(0.55, 1.25, patch);
	// The film refracts some of the diffuse away, which is what separates wet
	// bone from chalk and wet tissue from clay.
	ALBEDO = color * mix(1.0, mix(0.99, 0.90, tissue_amount), film);
}
