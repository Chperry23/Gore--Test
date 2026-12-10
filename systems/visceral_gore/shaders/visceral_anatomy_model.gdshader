shader_type spatial;
render_mode cull_disabled, diffuse_burley;
// Visceral Gore v2: the textured anatomy model (ribs, organs, skull, limb muscle
// and bone) inside a guard, wounded by the same bind-space wound ellipsoids as
// the outer shell (`wound_tex`, layout in visceral_outer.gdshader). A round's
// track runs inward from each wound along -forward: anatomy on that track gets
// a blood-soaked bruise, and only a fully torn wound (stage 3) tears a small hole so
// the next layer in shows.
// CUSTOM0.xyz is the vertex's bind-space position.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool use_normal_tex = false;
uniform float roughness : hint_range(0.0, 1.0) = 0.38;
uniform vec3 blood_tint = vec3(1.0);
uniform int wound_count = 0;
uniform sampler2D wound_tex : filter_nearest, repeat_disable;
// How far in a round's track reaches, in units of the wound's depth radius.
uniform float track_depth = 3.5;
// How far in a stage-3 wound tears its small hole, same units. Only the near side opens, so
// an entry and an exit never line up into a see-through tunnel.
uniform float hole_depth = 0.8;
// The model only exists to be seen through a wound. Gated, a fragment more than
// `gate_reach` radii off every wound's axis is never drawn, so a part that is a
// little larger than the clothes cannot clip out through intact skin. Off for
// a body cut open end to end (waist bisection), where every cut face shows it.
uniform bool wound_gated = true;
uniform float gate_reach = 1.7;

varying vec3 v_bind_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	v_bind_pos = CUSTOM0.xyz;
}

void fragment() {
	vec3 base = texture(albedo_tex, UV).rgb;
	float coat = 0.0;
	float raw = 0.0;
	float hole = 99.0;
	float near = 99.0;
	int count = min(wound_count, 48);
	for (int i = 0; i < count; i++) {
		vec4 r0 = texelFetch(wound_tex, ivec2(i, 0), 0);
		if (r0.w < 0.5) {
			continue;
		}
		vec4 r1 = texelFetch(wound_tex, ivec2(i, 1), 0);
		vec4 r2 = texelFetch(wound_tex, ivec2(i, 2), 0);
		vec4 r3 = texelFetch(wound_tex, ivec2(i, 3), 0);
		vec3 local = v_bind_pos - r0.xyz;
		float sz = dot(local, r3.xyz);
		if (sz <= 1.2) {
			near = min(near, length(vec2(dot(local, r1.xyz), dot(local, r2.xyz))));
		}
		// Only along the track: from just outside the skin to `track_depth` in.
		if (sz > 1.2 || sz < -track_depth) {
			continue;
		}
		vec2 plane = vec2(dot(local, r1.xyz), dot(local, r2.xyz));
		float seed = r3.w;
		vec2 dir = plane / max(length(plane), 1e-4);
		float rag = (noise2d(dir * 2.3 + vec2(seed * 0.7, 1.9)) - 0.5) * 0.55
			+ (noise2d(dir * 6.1 + vec2(2.4, seed * 1.3)) - 0.5) * 0.25;
		// The track narrows with depth, as the round sheds energy.
		float narrow = mix(1.0, 0.65, clamp(-sz / track_depth, 0.0, 1.0));
		float d = length(plane) / (narrow * max(0.35, 1.0 + rag));
		coat = max(coat, 1.0 - smoothstep(1.4, 2.6, d));
		raw = max(raw, 1.0 - smoothstep(0.7, 1.3, d));
		// Bone and organ hold up: only a fully torn wound (stage 3) punches a
		// small hole, so repeated rounds do not erase the ribcage.
		float hole_r = (r1.w > 0.7 ? 0.30 : 0.0) * step(-hole_depth, sz);
		hole = min(hole, d / max(hole_r, 1e-3));
	}
	if (hole < 1.0 || (wound_gated && near > gate_reach)) {
		discard;
	}
	vec3 fresh_blood = vec3(0.40, 0.014, 0.010) * blood_tint;
	vec3 dark_clot = vec3(0.12, 0.006, 0.004) * blood_tint;
	float speck = noise2d(v_bind_pos.xy * 160.0 + vec2(v_bind_pos.z * 120.0, 0.3));
	vec3 col = base;
	// Blood tints the anatomy along the track but never paints over it: the
	// model's own muscle, organ and bone texture must stay readable in a wound.
	vec3 bloodied = base * vec3(0.78, 0.30, 0.27) + fresh_blood * 0.18;
	col = mix(col, bloodied, coat * (0.30 + 0.20 * speck));
	col = mix(col, mix(base * 0.6, dark_clot, 0.35), raw * 0.30);
	// The torn edge of a hole reads as a darker, wetter rim.
	col = mix(col, dark_clot, (1.0 - smoothstep(1.0, 1.35, hole)) * 0.55);
	ALBEDO = col;
	if (use_normal_tex) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
	}
	float wet = clamp(coat * 0.8 + raw, 0.0, 1.0);
	ROUGHNESS = mix(roughness, 0.30, wet);
	SPECULAR = mix(0.5, 0.58, wet);
	METALLIC = 0.0;
}
