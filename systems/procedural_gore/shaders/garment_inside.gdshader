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

void fragment() {
	vec3 base = texture(albedo_tex, UV).rgb * albedo_tint.rgb;
	ALBEDO = base;
	ROUGHNESS = roughness;
	METALLIC = 0.0;
	EMISSION = base * emission_energy;
}
