shader_type canvas_item;

// Liquid Glass UI Shader v2 - by sentinelcmd
//
// Project note: the reference shader frosted with `textureLod(screen_texture,
// uv, blur)`. This renderer does not produce a usable mip chain for the 2D
// screen texture (2D MSAA is on), so every blurred read came back flat grey and
// the panes rendered as opaque slabs. The frost is now a fixed tap blur of the
// base level instead: same look, no mip dependency. `blur` is a radius in
// pixels rather than a LOD index.

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;

uniform float blur : hint_range(0.0, 8.0) = 1.2;
uniform float warp_intensity : hint_range(0.0, 1.0) = 0.4;
uniform float strength_x : hint_range(0.0, 50.0) = 12.0;
uniform float strength_y : hint_range(0.0, 50.0) = 12.0;
uniform float offset_x : hint_range(-1.0, 1.0) = 0.0;
uniform float offset_y : hint_range(-1.0, 1.0) = 0.0;

uniform float corner_radius : hint_range(0.0, 1.0) = 0.3;
uniform float edge_smoothness : hint_range(0.5, 3.0) = 1.0;

uniform vec4 tint : source_color = vec4(0.95, 0.97, 1.0, 0.12);
uniform vec4 edge_highlight : source_color = vec4(1.0, 1.0, 1.0, 0.3);
uniform float edge_width : hint_range(0.0, 10.0) = 1.5;
uniform float chromatic_strength : hint_range(0.0, 5.0) = 5.0;

float rounded_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + r;
	return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

// Nine taps of the base level, weighted to a normalised 3x3 kernel. `radius` is
// in pixels, so the frost scales with the pane rather than with resolution.
// SCREEN_PIXEL_SIZE is only injected into fragment(), so it is passed in.
vec3 sample_frosted(vec2 uv, float radius, vec2 screen_pixel) {
	vec2 px = screen_pixel * radius;
	vec3 sum = texture(screen_texture, uv).rgb * 0.25;
	sum += texture(screen_texture, uv + vec2(px.x, 0.0)).rgb * 0.125;
	sum += texture(screen_texture, uv - vec2(px.x, 0.0)).rgb * 0.125;
	sum += texture(screen_texture, uv + vec2(0.0, px.y)).rgb * 0.125;
	sum += texture(screen_texture, uv - vec2(0.0, px.y)).rgb * 0.125;
	sum += texture(screen_texture, uv + px).rgb * 0.0625;
	sum += texture(screen_texture, uv - px).rgb * 0.0625;
	sum += texture(screen_texture, uv + vec2(px.x, -px.y)).rgb * 0.0625;
	sum += texture(screen_texture, uv + vec2(-px.x, px.y)).rgb * 0.0625;
	return sum;
}

void fragment() {
	float dx = dFdx(UV.x);
	float dy = dFdy(UV.y);

	dx = sign(dx) * max(abs(dx), 0.0001);
	dy = sign(dy) * max(abs(dy), 0.0001);

	vec2 size = abs(vec2(1.0 / dx, 1.0 / dy));

	size = clamp(size, vec2(1.0), vec2(4096.0));

	vec2 half_size = size * 0.5;
	vec2 pixel = UV * size;
	vec2 centered = pixel - half_size;

	float max_r = min(half_size.x, half_size.y);
	float r = corner_radius * max_r;

	float sdf = rounded_box(centered, half_size, r);
	float alpha = 1.0 - smoothstep(-edge_smoothness, edge_smoothness, sdf);

	if (alpha < 0.001) {
		discard;
	}

	float max_dist = min(half_size.x, half_size.y) * 0.5;
	float w = clamp(-sdf / max_dist, 0.0, 1.0);

	vec2 uv_dir = length(centered) > 0.001 ? normalize(centered) : vec2(0.0, 1.0);

	float exp_x = exp(-strength_x * pow(w + offset_x, 2.0));
	float exp_y = exp(-strength_y * pow(w + offset_y, 2.0));
	vec2 warp_offset = uv_dir * vec2(exp_x, exp_y) * warp_intensity / 10.0;
	vec2 warped_uv = SCREEN_UV - warp_offset;

	float edge_proximity = 1.0 - w;
	vec2 chroma_offset = uv_dir * edge_proximity * chromatic_strength * SCREEN_PIXEL_SIZE;

	// Chromatic split costs three frosted samples, so a material that asks for
	// none (the full-screen settings pane) pays for one instead.
	vec3 bg;
	if (chromatic_strength > 0.001) {
		float bg_r = sample_frosted(warped_uv - chroma_offset, blur, SCREEN_PIXEL_SIZE).r;
		float bg_g = sample_frosted(warped_uv, blur, SCREEN_PIXEL_SIZE).g;
		float bg_b = sample_frosted(warped_uv + chroma_offset, blur, SCREEN_PIXEL_SIZE).b;
		bg = vec3(bg_r, bg_g, bg_b);
	} else {
		bg = sample_frosted(warped_uv, blur, SCREEN_PIXEL_SIZE);
	}

	vec3 color = mix(bg, tint.rgb, tint.a);

	float edge = 1.0 - smoothstep(0.0, edge_width, -sdf);
	edge *= step(sdf, 0.0);
	color = mix(color, edge_highlight.rgb, edge * edge_highlight.a);

	color += vec3(smoothstep(0.4, 0.0, UV.y) * 0.08 * w);

	COLOR = vec4(color, alpha);
}
