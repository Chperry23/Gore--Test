// Procedural Multi-Mode Blood Splatter Decal for Godot 4
// Based on MIT blood-splatter-decal-shader (Copyright (c) 2026 gennai)
// Upgraded for Procedural Gore Lab with per-instance uniforms (one shared
// QuadMesh + ShaderMaterial across all decals) and 4 distinct physical modes:
//   mode 0: directional cast-off / exit streak
//   mode 1: smooth coalescing glossy floor pool (no spiky starburst spokes)
//   mode 2: vertical gravity wall splash & downward rivulet run
//   mode 3: organic wound micro-drop cluster

shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

// Shared material uniforms (same across all decals).
uniform vec4 color_fresh : source_color = vec4(0.46, 0.036, 0.030, 1.0);
uniform vec4 color_dry : source_color = vec4(0.16, 0.032, 0.025, 1.0);
uniform float lift : hint_range(0.0, 0.05) = 0.004;

// Per-instance packed uniforms (3 vec4 slots = 12 floats, well inside GL 3.3 limits):
//   anim:  (progress, dry, opacity, style_mode)
//   shape: (seed, blob_size, streak_count, droplets)
//   flow:  (stretch, stretch_angle_deg, drip_angle_rad, drip_strength)
instance uniform vec4 anim = vec4(1.0, 0.0, 0.92, 0.0);
instance uniform vec4 shape = vec4(1.0, 0.28, 6.0, 0.6);
instance uniform vec4 flow = vec4(0.0, 0.0, 0.0, 0.0);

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
	float progress = clamp(anim.x, 0.0, 1.0);
	float dry = clamp(anim.y, 0.0, 1.0);
	float opacity = clamp(anim.z, 0.0, 1.0);
	float mode = anim.w;

	float seed = shape.x;
	float blob_size = shape.y;
	float streak_count = max(shape.z, 1.0);
	float droplets = shape.w;

	float stretch = flow.x;
	float stretch_angle = flow.y;
	float drip_angle = flow.z;
	float drip_strength = flow.w;

	vec2 raw_p = (UV - 0.5) * 2.0;
	vec2 p = raw_p;
	float ca = cos(radians(stretch_angle));
	float sa = sin(radians(stretch_angle));
	p = vec2(ca * p.x + sa * p.y, -sa * p.x + ca * p.y);
	p.x /= 1.0 + stretch;

	float r = length(p);
	float ang = atan(p.y, abs(p.x) < 1e-5 ? 1e-5 : p.x);
	float s = seed * 3.17;
	float g = 1.0 - pow(1.0 - progress, 3.0);
	float aa = max(fwidth(r) * 1.5, 0.004);
	vec2 dir = vec2(cos(ang), sin(ang));

	float blob = 0.0;
	float blob_r = blob_size * g;
	float streak = 0.0;
	float tip = 0.0;
	float dsum = 0.0;
	float drip = 0.0;

	if (mode > 0.5 && mode < 1.5) {
		// MODE 1: Smooth coalescing glossy floor pool (organic lobes, NO spikes).
		float lobe1 = bs_noise(dir * 2.2 + s) * 0.55 + bs_noise(dir * 4.5 + s * 1.9) * 0.30 + bs_noise(dir * 9.0 + s * 3.1) * 0.15;
		float pool_r = blob_size * 1.38 * g * (0.72 + 0.52 * lobe1);
		// Secondary offset puddle lobe to break circular symmetry.
		vec2 lobe_off = vec2(cos(s * 1.7), sin(s * 2.3)) * (0.18 * g);
		float r2 = length(p - lobe_off);
		float pool_r2 = blob_size * 0.92 * g * (0.76 + 0.44 * bs_noise(dir * 3.0 + s + 5.1));
		float b1 = 1.0 - smoothstep(pool_r - aa * 2.0, pool_r + aa * 2.0, r);
		float b2 = 1.0 - smoothstep(pool_r2 - aa * 2.0, pool_r2 + aa * 2.0, r2);
		blob = max(b1, b2);
		blob_r = pool_r;
		// Just a few tiny organic splash droplets around the pool edge.
		vec2 q = p * 9.0;
		vec2 qi = floor(q);
		vec2 qf = fract(q);
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				vec2 gc = vec2(float(x), float(y));
				vec2 cid = qi + gc + s;
				vec2 o = vec2(bs_hash(cid), bs_hash(cid + 19.1));
				float present = bs_hash(cid + 7.7);
				float rr = length((qi + gc + o) / 9.0);
				float prob = droplets * 0.35 * smoothstep(0.95, 0.35, rr) * smoothstep(pool_r * 0.95, pool_r * 1.35, rr);
				float sz = 0.08 + 0.16 * bs_hash(cid + 3.3);
				float dd = length(gc + o - qf);
				dsum = max(dsum, step(present, prob) * step(rr, g * 1.05) * (1.0 - smoothstep(sz * 0.7, sz, dd)));
			}
		}
	} else if (mode > 2.5) {
		// MODE 3: Active wound drip cluster (scattered organic rounded micro-drops).
		vec2 q = p * 6.5;
		vec2 qi = floor(q);
		vec2 qf = fract(q);
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				vec2 gc = vec2(float(x), float(y));
				vec2 cid = qi + gc + s;
				vec2 o = vec2(bs_hash(cid), bs_hash(cid + 13.7));
				float present = bs_hash(cid + 5.3);
				float rr = length((qi + gc + o) / 6.5);
				float prob = smoothstep(0.88, 0.08, rr) * 0.58;
				float sz = 0.14 + 0.24 * bs_hash(cid + 2.9);
				float dd = length(gc + o - qf);
				float drop = step(present, prob) * step(rr, g * 1.02) * (1.0 - smoothstep(sz * 0.65, sz, dd));
				dsum = max(dsum, drop);
			}
		}
		// One small central drop so every drip cluster reads clearly.
		float center_r = blob_size * 0.48 * g * (0.85 + 0.3 * bs_noise(dir * 3.0 + s));
		blob = 1.0 - smoothstep(center_r - aa, center_r + aa, r);
		blob_r = center_r;
	} else {
		// MODE 0 (directional exit/cast-off streak) & MODE 2 (vertical wall splash + drips).
		float rag = bs_noise(dir * 3.0 + s) * 0.65 + bs_noise(dir * 7.0 + s * 2.0) * 0.35;
		blob_r = blob_size * g * (0.68 + 0.64 * rag);
		blob = 1.0 - smoothstep(blob_r - aa, blob_r + aa, r);

		// Directional fan bias on Mode 0 so streaks fly forward (+X) rather than forming a symmetric asterisk.
		float fwd_bias = (mode < 0.5) ? smoothstep(-0.35, 0.85, cos(ang)) : 1.0;
		float n = streak_count;
		float sect = (ang / TAU + 0.5) * n + bs_hash1(s) * 10.0;
		float id = floor(sect);
		float f = abs(fract(sect) - 0.5) * 2.0;
		float h0 = bs_hash1(id * 1.31 + s);
		float h1 = bs_hash1(id * 2.17 + s + 4.0);
		float len = (0.28 + 0.65 * h0 * h0) * g * mix(0.35, 1.0, fwd_bias);
		float tfrac = clamp((r - blob_r * 0.5) / max(len, 0.01), 0.0, 1.0);
		float lat = f * PI * r / n;
		float wd = 0.005 + 0.028 * (1.0 - tfrac) * (0.5 + h1);
		streak = (1.0 - smoothstep(wd * 0.5, wd, lat)) * step(r, len) * step(h1, 0.72 * mix(0.45, 1.0, fwd_bias));
		streak *= smoothstep(0.0, 0.1, r);

		float dist_tip = length(vec2(r - len, lat));
		float drop_r = 0.012 + 0.02 * h1;
		tip = (1.0 - smoothstep(drop_r - aa, drop_r + aa, dist_tip)) * step(h1, 0.72 * mix(0.45, 1.0, fwd_bias)) * step(0.14, h0) * step(0.55, g);

		// Satellite droplets
		vec2 q = p * 10.5;
		vec2 qi = floor(q);
		vec2 qf = fract(q);
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				vec2 gc = vec2(float(x), float(y));
				vec2 cid = qi + gc + s;
				vec2 o = vec2(bs_hash(cid), bs_hash(cid + 19.1));
				float present = bs_hash(cid + 7.7);
				vec2 cell_p = (qi + gc + o) / 10.5;
				float rr = length(cell_p);
				float dir_w = (mode < 0.5) ? smoothstep(-0.25, 0.75, cell_p.x / max(rr, 0.001)) : 1.0;
				float prob = droplets * smoothstep(1.0, 0.22, rr) * smoothstep(blob_r * 0.75, blob_r * 1.5, rr) * mix(0.35, 1.0, dir_w);
				float sz = 0.10 + 0.25 * bs_hash(cid + 3.3);
				float dd = length(gc + o - qf);
				float on = step(present, prob * 0.52) * step(rr, g * 1.05);
				dsum = max(dsum, on * (1.0 - smoothstep(sz * 0.7, sz, dd)));
			}
		}

		// MODE 2 / vertical surfaces: multiple gravity rivulets running downward.
		if (drip_strength > 0.001) {
			vec2 drip_dir = vec2(cos(drip_angle), sin(drip_angle));
			vec2 drip_side = vec2(-drip_dir.y, drip_dir.x);
			float along = dot(raw_p, drip_dir);
			float across = dot(raw_p, drip_side);
			for (int k = 0; k < 3; k++) {
				float fk = float(k);
				float offset_x = (fk - 1.0) * (blob_size * 0.42) + (bs_hash1(s + fk * 9.3) - 0.5) * 0.08;
				float start = blob_r * 0.35;
				float reach = start + (0.32 + 0.55 * bs_hash1(s + 2.7 + fk * 4.1)) * drip_strength * g;
				float run = step(start, along) * (1.0 - smoothstep(start, reach, along));
				float t = clamp((along - start) / max(reach - start, 0.01), 0.0, 1.0);
				float width = mix(0.032, 0.008, t) * (k == 1 ? 1.15 : 0.78);
				float wobble = bs_noise(vec2(along * 9.0 + fk * 3.0, s)) - 0.5;
				float local_x = across - offset_x + wobble * 0.022;
				float channel = 1.0 - smoothstep(width * 0.4, width, abs(local_x));
				float single_drip = run * channel;
				float bead = 1.0 - smoothstep(0.010, 0.022, length(vec2(along - reach, local_x)));
				single_drip = max(single_drip, bead * step(start, along));
				drip = max(drip, single_drip);
			}
			drip *= (1.0 - dry * 0.65);
		}
	}

	float m = max(max(blob, max(streak, tip)), max(dsum, drip));
	float thick = clamp(blob * 1.0 + 0.22, 0.0, 1.0);
	float dryness = clamp(dry * (1.0 + (1.0 - thick) * 0.9), 0.0, 1.0);

	float edge_fade = smoothstep(1.0, 0.85, length(raw_p));
	vec3 fresh = mix(color_fresh.rgb * 1.12, color_fresh.rgb * 0.62, thick);
	vec3 col = mix(fresh, color_dry.rgb, dryness);
	float gloss = (1.0 - dryness) * mix(0.38, 1.0, thick);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);

	float mottle = bs_noise(p * 6.5 + s * 1.7);
	col *= mix(0.84, 1.06, mottle);
	float rim = (1.0 - smoothstep(0.0, max(blob_r * 0.55, 0.01), blob_r - r)) * (1.0 - dryness);
	col = mix(col, color_dry.rgb * 0.85, rim * 0.35);

	float serum_band = smoothstep(blob_r * 0.70, blob_r * 0.94, r)
		* (1.0 - smoothstep(blob_r * 0.94, blob_r * 1.06, r));
	serum_band *= (1.0 - dryness) * step(0.03, blob);
	col = mix(
		col,
		col * vec3(1.42, 1.22, 0.80) + vec3(0.010, 0.003, 0.0),
		serum_band * 0.30
	);
	col = mix(col, color_dry.rgb * 1.05, clamp(drip, 0.0, 1.0) * 0.22);

	ALBEDO = col;
	ROUGHNESS = mix(0.66, 0.10, gloss);
	SPECULAR = mix(0.12, 0.44, gloss);
	EMISSION = color_fresh.rgb * fres * 0.16 * gloss
		+ vec3(0.70, 0.50, 0.42) * pow(fres, 1.8) * 0.22 * gloss;
	ALPHA = clamp(m, 0.0, 1.0) * edge_fade * mix(0.96, 0.90, dryness) * opacity;
	ALPHA *= mix(1.0, 0.72, clamp(drip, 0.0, 1.0) * (1.0 - blob));
}
