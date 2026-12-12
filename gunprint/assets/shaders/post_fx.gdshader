shader_type canvas_item;
// I-08: a cheap HUD-space vignette, not a scene copy. The old shader sampled
// `hint_screen_texture`, which forced a full-screen color copy just to darken
// the corners. A transparent radial overlay produces the same darkening on top
// of the 3D view with one blended quad. There is deliberately no grain.

uniform float vignette_strength : hint_range(0.0, 1.0) = 0.22;

void fragment() {
	vec2 uv = SCREEN_UV;
	float distance_from_center = distance(uv, vec2(0.5));
	float vignette = smoothstep(0.34, 0.86, distance_from_center) * vignette_strength;
	COLOR = vec4(0.0, 0.0, 0.0, vignette);
}
