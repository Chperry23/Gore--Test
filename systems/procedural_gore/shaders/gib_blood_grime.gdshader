shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;

// Transparent overlay for a severed gib. It preserves the original skin
// material underneath and adds patchy, streaky blood rather than a flat shell.
// No textures; works on GL Compatibility.

uniform vec4 blood_color : source_color = vec4(0.32, 0.012, 0.009, 1.0);
uniform float coverage = 0.30;
uniform float streak_strength = 0.42;

varying vec3 local_position;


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
		p = p * 2.07 + vec2(5.2, 13.7);
		amplitude *= 0.5;
	}
	return total;
}


float fine_dummy(vec2 p) {
	return fbm(p * 4.9 + vec2(8.3, 2.1));
}


void vertex() {
	local_position = VERTEX;
}


void fragment() {
	vec2 grain_uv = local_position.xz * 4.2 + local_position.y * vec2(1.7, -0.4);
	float grain = fbm(grain_uv + UV * 3.0);
	float broad = fbm(grain_uv * 0.37 + vec2(3.8, 9.1));
	float vertical_drip = fbm(vec2(local_position.x * 17.0, local_position.y * 2.2));
	float drip = smoothstep(0.46, 0.74, vertical_drip) * streak_strength;
	float mask = smoothstep(0.39, 0.61, grain + broad * 0.32 + drip);
	// 0.68 was tuned against a near-white mannequin, where a thick coat still
	// left pale skin reading through. On a real character it buried the shirt and
	// trousers and every severed limb came back a flat red mass, so the film is
	// thinner on textured skin.
	mask = clamp(mask * coverage + drip * 0.14, 0.0, 0.52);

	// A thin wash dries to a dark matte crust first, while a pooled film stays
	// bright and glossy; thickness therefore drives both colour and gloss. The
	// old broad-noise gloss was unrelated to how much blood was actually there.
	float thick = clamp(mask * 1.45, 0.0, 1.0);
	vec3 color = mix(blood_color.rgb * 0.72, blood_color.rgb * 1.12, thick);
	vec3 dark = blood_color.rgb * 0.30;
	color = mix(color, dark, smoothstep(0.72, 0.94, fine_dummy(grain_uv)) * (1.0 - thick) * 0.45);
	// Mottling. One flat red over low-poly facets read as painted plastic no
	// matter how the highlight was tuned; varying the albedo with the same
	// grain gives the surface something to be meat with.
	color *= mix(0.78, 1.16, clamp(grain * 1.2, 0.0, 1.0));
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.5);

	ALBEDO = color;
	ALPHA = mask;
	// 0.14 roughness read as a glass shell on the low-poly gib facets: the
	// highlight was a hard white mirror on every triangle. A wet film still
	// glistens at 0.24, but it reads as fluid over meat instead of plastic.
	// Blood film over tissue is a dielectric coat: 0.28 roughness read matte at
	// arm's length, 0.15 gives the tight glint a fresh cut has.
	// The gib pass asked for a little more shine: the wet film now carries a
	// sharper highlight (0.075 roughness) and a brighter specular (0.60), so a
	// severed piece reads as coated in fresh blood rather than painted matte.
	ROUGHNESS = mix(0.66, 0.075, thick);
	SPECULAR = mix(0.20, 0.60, thick);
	// A wet rim, plus a warm grazing sheen so the piece still reads wet when no
	// light is hitting it head-on.
	EMISSION = blood_color.rgb * fres * 0.10 * thick
		+ vec3(0.72, 0.52, 0.42) * pow(fres, 1.6) * 0.44 * thick;
}
