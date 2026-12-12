shader_type canvas_item;
// Doom-style melt for the title screen: the plate burns away in a noise
// threshold sweep and leaves a hot, dripping rim behind it.
//
// Two jobs, one shader, selected by `rim_only`:
//  - false: used on the title background. Keeps its own texture above the
//    threshold and `discard`s below it, so the dungeon behind the menu shows
//    through as the front burns off.
//  - true: used on a full-screen quad above the menu. It draws only the burning
//    edge, transparent everywhere else, so the rim also eats the title, the
//    buttons and the footer without moving a single node into a CanvasGroup.

uniform bool rim_only = false;
// 0 = untouched, 1 = fully consumed. Tweened by menu.gd.
uniform float progress : hint_range(0.0, 1.0) = 0.0;
// How fine the burn pattern is. Higher splits the screen into smaller flakes.
uniform float noise_scale : hint_range(0.5, 40.0) = 15.0;
// Thickness of the glowing edge, in threshold units, not pixels.
uniform float edge_width : hint_range(0.005, 0.25) = 0.04;
// How much the melt runs downhill: the lower screen goes last, so it drips.
uniform float drip : hint_range(0.0, 4.0) = 2.2;
uniform vec4 edge_color : source_color = vec4(1.0, 0.42, 0.06, 1.0);
uniform vec4 hot_color : source_color = vec4(1.0, 0.95, 0.76, 1.0);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	// Smoothstep the cell weights so the flakes have soft edges instead of a
	// grid, which is what makes the sweep read as burning rather than as tiles.
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		v += value_noise(p) * amp;
		p *= 2.03;
		amp *= 0.5;
	}
	return v;
}

void fragment() {
	// Screen-anchored so the rim quad and the background burn in lockstep even
	// though they are different controls with different UVs.
	vec2 uv = SCREEN_UV;
	// Normalised by its own maximum, so progress 1.0 burns everything off for
	// any `drip` value instead of leaving a residue at the top of the slider.
	float peak = 0.85 + drip * 0.18;
	float value = (fbm(uv * noise_scale) * 0.85 + (1.0 - uv.y) * drip * 0.18) / peak;
	// Ends exactly at the normalised maximum: progress 1.0 consumes the last flake
	// with no dead tail, and the sweep stays gradual through the middle.
	float threshold = mix(-0.1, 1.0, progress);
	float rim = 1.0 - smoothstep(0.0, edge_width, abs(value - threshold));

	if (rim_only) {
		vec3 burn = mix(edge_color.rgb, hot_color.rgb, rim);
		COLOR = vec4(burn, rim);
	} else {
		if (value < threshold) {
			discard;
		}
		vec4 base = texture(TEXTURE, UV);
		vec3 burned = mix(edge_color.rgb, hot_color.rgb, pow(rim, 3.0));
		COLOR = vec4(mix(base.rgb, burned, rim), base.a);
	}
}
