shader_type spatial;
render_mode cull_back;

// The character is a one-face shell. The garment is the outermost surface, so
// it renders its outside only: the inside of the shirt/trousers is the body
// `GoreBodyGeometry.flesh_lining` builds just under it, which is what a cut
// opening shows. Rendering the shell double-sided put a dark backface over that
// body and read as a flat paper plate inside the corpse.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo_tint : source_color = vec4(1.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.82;
uniform float emission_energy = 0.05;
// Left-4-dead style only. Count 0 leaves the shirt intact. Centres are world
// metres; the hole radius is metres. Two is the cap for that style.
uniform int wound_count = 0;
uniform vec3 wound_center_0 = vec3(0.0);
uniform vec3 wound_center_1 = vec3(0.0);
uniform float wound_hole_radius = 0.10;

varying vec3 gore_world_pos;

void vertex() {
	gore_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 base = texture(albedo_tex, UV).rgb * albedo_tint.rgb;
	ALBEDO = base;
	ROUGHNESS = roughness;
	METALLIC = 0.0;
	EMISSION = base * emission_energy;
	if (wound_count > 0) {
		float nearest = distance(gore_world_pos, wound_center_0);
		if (wound_count > 1) {
			nearest = min(nearest, distance(gore_world_pos, wound_center_1));
		}
		// The opening is a hard hole. A dark ring on the cloth is the wet edge.
		if (nearest < wound_hole_radius) {
			discard;
		}
		float ring = smoothstep(wound_hole_radius + 0.045, wound_hole_radius, nearest);
		ALBEDO = mix(ALBEDO, vec3(0.32, 0.02, 0.015), ring * 0.9);
	}
}
