// Procedural Blood Splatter Decal for Godot 4
// MIT License. Copyright (c) 2026 gennai (https://gennai.itch.io)
// Source: https://godotshaders.com/shader/blood-splatter-decal-shader
//
// A blood splatter for floors and walls: a ragged central blob, long streaks that end in a
// round drop, and many small satellite drops around it. Put it on a MeshInstance3D with a
// flat PlaneMesh or QuadMesh (for example 2 x 2) and lay it on the surface, just in front
// of it. The shader pushes the mesh a little along its normal, so it does not flicker
// against the surface. Use a new seed for every splatter and rotate the node for variety.
//
// Animate progress from 0 to 1 for a hit: the splash shoots out and settles within about
// a quarter of a second. dry goes from 0 (fresh and glossy) to 1 (dark and matte) over time.
// stretch pulls the splatter into an ellipse along stretch_angle, for a hit at an angle.
// No textures: the pattern is computed in the shader with sin-free hashes, so it looks
// the same on every renderer.
//
// Local modifications for Procedural Gore Lab: added the `opacity` uniform so the decal
// manager can fade the oldest splatter out before freeing it, and toned down the wet
// specular so a flat pool does not turn into a mirror-white hotspot under a ceiling light.
// The MIT notice is included in shaders/LICENSE-blood-splatter.md.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

group_uniforms splash;
// 0 = nothing yet, 1 = the finished splatter. Animate this for a hit.
uniform float progress : hint_range(0.0, 1.0) = 1.0;
// Changes the pattern. Use a different value for every splatter.
uniform float seed : hint_range(0.0, 100.0) = 1.0;
// Size of the central blob, as a fraction of the plane.
uniform float blob_size : hint_range(0.05, 0.6) = 0.22;
// Number of long streaks.
uniform int streak_count : hint_range(3, 24) = 12;
// How many small drops are around the splatter.
uniform float droplets : hint_range(0.0, 1.0) = 0.6;
// Pulls the splatter into an ellipse. 0 = round.
uniform float stretch : hint_range(0.0, 2.0) = 0.0;
// Direction of the stretch, in degrees on the plane.
uniform float stretch_angle : hint_range(-180.0, 180.0) = 0.0;

group_uniforms look;
// 0 = fresh, red and glossy. 1 = dry, dark brown and matte.
uniform float dry : hint_range(0.0, 1.0) = 0.0;
uniform vec4 color_fresh : source_color = vec4(0.5, 0.055, 0.048, 1.0);
uniform vec4 color_dry : source_color = vec4(0.18, 0.045, 0.035, 1.0);
// How far the mesh is pushed along its normal, in metres.
uniform float lift : hint_range(0.0, 0.05) = 0.004;
// Fade multiplier used by the decal manager when it retires old splatters.
uniform float opacity : hint_range(0.0, 1.0) = 1.0;
// Direction a run drips in, as an angle in the decal's own plane (the
// manager computes it from world down). 0 disables the run for floors.
uniform float drip_angle : hint_range(-3.1416, 3.1416) = 0.0;
uniform float drip_strength : hint_range(0.0, 1.0) = 0.0;

float bs_hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float bs_hash1(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float bs_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(bs_hash(i), bs_hash(i + vec2(1.0, 0.0)), f.x),
			mix(bs_hash(i + vec2(0.0, 1.0)), bs_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	VERTEX += NORMAL * lift;
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float ca = cos(radians(stretch_angle));
	float sa = sin(radians(stretch_angle));
	p = vec2(ca * p.x + sa * p.y, -sa * p.x + ca * p.y);
	p.x /= 1.0 + stretch;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float s = seed * 3.17;
	// The splash shoots out fast and then settles.
	float g = 1.0 - pow(1.0 - clamp(progress, 0.0, 1.0), 3.0);
	float aa = max(fwidth(r) * 1.5, 0.004);

	// central blob with a ragged edge
	vec2 dir = vec2(cos(ang), sin(ang));
	float rag = bs_noise(dir * 3.0 + s) * 0.7 + bs_noise(dir * 7.0 + s * 2.0) * 0.3;
	float blob_r = blob_size * g * (0.65 + 0.7 * rag);
	float blob = 1.0 - smoothstep(blob_r - aa, blob_r + aa, r);

	// streaks that end in a drop
	float n = float(streak_count);
	float sect = (ang / TAU + 0.5) * n + bs_hash1(s) * 10.0;
	float id = floor(sect);
	float f = abs(fract(sect) - 0.5) * 2.0;
	float h0 = bs_hash1(id * 1.31 + s);
	float h1 = bs_hash1(id * 2.17 + s + 4.0);
	float len = (0.35 + 0.6 * h0 * h0) * g;
	float tfrac = clamp((r - blob_r * 0.5) / max(len, 0.01), 0.0, 1.0);
	float lat = f * PI * r / n;
	float wd = 0.004 + 0.03 * (1.0 - tfrac) * (0.5 + h1);
	float streak = (1.0 - smoothstep(wd * 0.5, wd, lat)) * step(r, len) * step(h1, 0.78);
	streak *= smoothstep(0.0, 0.1, r);
	// round drop at the end of a streak
	float dist_tip = length(vec2(r - len, lat));
	float drop_r = 0.012 + 0.02 * h1;
	float tip = (1.0 - smoothstep(drop_r - aa, drop_r + aa, dist_tip)) * step(h1, 0.78) * step(0.12, h0) * step(0.6, g);

	// small satellite drops in a grid, thinning out with distance
	float dsum = 0.0;
	vec2 q = p * 11.0;
	vec2 qi = floor(q);
	vec2 qf = fract(q);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 gc = vec2(float(x), float(y));
			vec2 cid = qi + gc + s;
			vec2 o = vec2(bs_hash(cid), bs_hash(cid + 19.1));
			float present = bs_hash(cid + 7.7);
			float rr = length((qi + gc + o) / 11.0);
			float prob = droplets * smoothstep(1.0, 0.25, rr) * smoothstep(blob_r * 0.8, blob_r * 1.6, rr);
			float sz = 0.1 + 0.28 * bs_hash(cid + 3.3);
			float dd = length(gc + o - qf);
			float on = step(present, prob * 0.55) * step(rr, g * 1.05);
			dsum = max(dsum, on * (1.0 - smoothstep(sz * 0.7, sz, dd)));
		}
	}

	float m = max(max(blob, max(streak, tip)), dsum);
	// A pooled blob is deep enough to stay wet for longer, while a thin streak
	// dries inward from its edges, so dryness leads where the film is thin.
	float thick = clamp(blob * 1.0 + 0.2, 0.0, 1.0);
	float dryness = clamp(dry * (1.0 + (1.0 - thick) * 0.9), 0.0, 1.0);
	// Gravity runs. A splash on a vertical surface is not a round stamp: blood
	// gathers under the blob and tears a thin channel down the wall, ending in a
	// hanging bead. The manager passes the plane-space down direction; the run
	// lengthens while fresh and fades with the same dryness as the pool.
	float drip = 0.0;
	if (drip_strength > 0.001) {
		vec2 drip_dir = vec2(cos(drip_angle), sin(drip_angle));
		float along = dot(p, drip_dir);
		float across = dot(p, vec2(-drip_dir.y, drip_dir.x));
		float start = blob_r * 0.55;
		float reach = start + (0.30 + 0.55 * bs_hash1(s + 2.7)) * drip_strength;
		float run = step(start, along) * (1.0 - smoothstep(start, reach, along));
		float t = clamp((along - start) / max(reach - start, 0.01), 0.0, 1.0);
		float width = mix(0.036, 0.008, t);
		float wobble = bs_noise(vec2(along * 9.0, s)) * 0.5 + 0.5;
		float channel = 1.0 - smoothstep(width * 0.4, width, abs(across + (wobble - 0.5) * 0.02));
		drip = run * channel;
		float bead = 1.0 - smoothstep(0.010, 0.020, length(vec2(along - reach, across)));
		drip = max(drip, bead * step(start, along));
		drip *= (1.0 - dryness * 0.75);
		m = max(m, drip);
	}
	float edge_fade = smoothstep(1.0, 0.85, length((UV - 0.5) * 2.0));
	// A deep pool reads as dark venous red; a thin fresh film reflects more and
	// reads as the brighter arterial red.
	vec3 fresh = mix(color_fresh.rgb * 1.1, color_fresh.rgb * 0.64, thick);
	vec3 col = mix(fresh, color_dry.rgb, dryness);
	// Wet blood on a floor keeps a tight highlight; the dry crust goes matte.
	float gloss = (1.0 - dryness) * mix(0.35, 1.0, thick);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	// A pool is not one flat sheet. Thickness mottles the colour, and the rim
	// that meets the floor dries first: it goes darker and browner while the
	// centre stays wet, which is what keeps a puddle from reading as red paint.
	float mottle = bs_noise(p * 6.5 + s * 1.7);
	col *= mix(0.84, 1.06, mottle);
	float rim = (1.0 - smoothstep(0.0, blob_r * 0.55, blob_r - r)) * (1.0 - dryness);
	col = mix(col, color_dry.rgb * 0.85, rim * 0.35);
	// Serum separation. As a drop dries, the cells clot in the middle and a
	// thin straw-coloured serum rim is left around them; that pale ring is one
	// of the clearest "this is blood, not red paint" cues at close range.
	float serum_band = smoothstep(blob_r * 0.70, blob_r * 0.94, r)
		* (1.0 - smoothstep(blob_r * 0.94, blob_r * 1.06, r));
	serum_band *= (1.0 - dryness) * step(0.03, blob);
	col = mix(
		col,
		col * vec3(1.42, 1.22, 0.80) + vec3(0.010, 0.003, 0.0),
		serum_band * 0.30
	);
	// A fresh run is thinner than the pool, so it dries to a browner, more
	// translucent edge instead of the same deep red as the centre.
	col = mix(col, color_dry.rgb * 1.05, clamp(drip, 0.0, 1.0) * 0.22);
	ALBEDO = col;
	// A free liquid surface is close to a mirror: n = 1.39, F0 about 0.027, and
	// almost no roughness. 0.085/0.62 in the real room's three ceiling lights was
	// a blown-out white hotspot, 0.20/0.42 read matte; 0.13 keeps a tight, bright
	// glint without clipping.
	ROUGHNESS = mix(0.66, 0.10, gloss);
	SPECULAR = mix(0.12, 0.42, gloss);
	// Grazing-angle sheen: the film reflects the room at the silhouette of a
	// pool long before the specular lobe itself is visible.
	EMISSION = color_fresh.rgb * fres * 0.16 * gloss
		+ vec3(0.70, 0.50, 0.42) * pow(fres, 1.8) * 0.22 * gloss;
	ALPHA = clamp(m, 0.0, 1.0) * edge_fade * mix(0.96, 0.9, dryness) * opacity;
	// A run is a thinner film than a pool, so its alpha is lower than the
	// blob it grew out of; a single solid red band would read as paint.
	ALPHA *= mix(1.0, 0.72, clamp(drip, 0.0, 1.0) * (1.0 - blob));
}
