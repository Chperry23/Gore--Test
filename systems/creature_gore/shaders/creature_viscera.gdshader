shader_type spatial;
render_mode diffuse_burley;

// Wet internals: veined, glossy, with optional glow for venom sacs and ichor.
uniform vec3 base_color : source_color = vec3(0.6, 0.1, 0.1);
uniform vec3 vein_color : source_color = vec3(0.25, 0.02, 0.05);
uniform float vein_amount : hint_range(0.0, 1.0) = 0.5;
uniform float roughness_amt : hint_range(0.0, 1.0) = 0.18;
uniform float metallic_amt : hint_range(0.0, 1.0) = 0.0;
uniform vec3 glow_color : source_color = vec3(0.0);
uniform float glow = 0.0;
uniform float throb = 0.0; // a heartbeat pulse on the glow

varying vec3 v_obj;

void vertex() {
	v_obj = VERTEX;
}

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise3(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x),
			mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x),
			mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void fragment() {
	float n = noise3(v_obj * 9.0);
	float v = noise3(v_obj * 4.0 + vec3(n));
	float vein = smoothstep(0.47, 0.5, v) * (1.0 - smoothstep(0.5, 0.54, v)) * vein_amount;
	vec3 col = base_color * (0.8 + 0.35 * n);
	col = mix(col, vein_color, vein);
	ALBEDO = col;
	ROUGHNESS = roughness_amt * (0.7 + 0.6 * n);
	METALLIC = metallic_amt;
	SPECULAR = 0.8;
	float beat = 1.0 + throb * max(0.0, sin(TIME * 7.0)) * max(0.0, sin(TIME * 3.5));
	EMISSION = glow_color * glow * (0.6 + 0.4 * n) * beat;
}
