shader_type spatial;
render_mode cull_disabled, diffuse_burley;

// Visceral Gore v2 — Outer garment & skin shell shader with layered flesh stripping.
// Reads up to 24 bind-space oriented wound ellipsoids packed in a 24x4 RGBAF
// texture (`wound_tex`) via CUSTOM0.xyz so skinning never stretches wounds.
//
// Each wound renders in layers (outside -> in):
//   blood soak + gravity rivulets -> torn cloth/skin lip -> stripped wet muscle
//   (fat marbling, fibres, exposed ribs on the chest at stage 3) -> real hole.
//
// Texture layout per column i in [0..23]:
//   row 0: (center.x,  center.y,  center.z,  birth_time + 1.0) // <0.5 = inactive
//   row 1: (side.x,    side.y,    side.z,    inner_ratio)      // side = unit / rx
//   row 2: (up.x,      up.y,      up.z,      soak_length)      // up   = unit / ry
//   row 3: (forward.x, forward.y, forward.z, seed)             // fwd  = unit / rz
//   row 4: (depth 0-1 to the bone, or 2 for a through wound; edge rag 0-1,
//           bruise reach in radii, dent m)
//   A through wound's forward radius spans the torso: within |sz| < 1 it is an
//   open tube, so the entry and the far side both open and the body is see-through.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_albedo_tex = true;
uniform vec4 albedo_tint : source_color = vec4(1.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.80;
uniform float zone_blood : hint_range(0.0, 1.0) = 0.0;
uniform float u_time = 0.0;
uniform bool rib_zone = false;
// 1 on arms and legs: smaller wounds there tear wider meat and rawer, more
// ragged edges for their size.
uniform float raw_edge : hint_range(0.0, 1.0) = 0.0;
// Gore tuning (VisceralGoreSettings).
uniform float flesh_scale = 1.0;
uniform float fat_amount = 1.0;
uniform bool soak_enabled = true;
uniform bool streaks_enabled = true;
// True where this surface is clothing: a tear then shows a ragged band of skin
// between the torn cloth and the meat. False on bare skin (head, hands).
uniform bool under_cloth = true;
uniform vec3 skin_tone : source_color = vec3(0.66, 0.46, 0.37);
// World down expressed in bind space for this zone's bone, unit length. Set
// every frame so rivulets run toward the floor on a fallen or posed body.
uniform vec3 gravity_bind = vec3(0.0, -1.0, 0.0);
uniform vec3 blood_tint = vec3(1.0);
// Set per zone once it has been wounded; until then the shell's inside stays
// hidden so clothing gaps (collar, cuffs) never show interior flesh.
uniform bool show_interior = false;
// After a child limb/head is severed (or a waist cut), render the whole inner
// shell as flesh — not just fragments near a GPU wound ellipsoid.
uniform bool full_interior = false;

uniform int wound_count = 0;
uniform sampler2D wound_tex : filter_nearest, repeat_disable;
// Slots that can reach this zone: bits 0-23 are slots 0-23, `wound_mask_hi`
// bits 0-23 are slots 24-47. A slot outside the mask is skipped unfetched.
uniform int wound_mask_lo = 16777215;
uniform int wound_mask_hi = 16777215;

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

bool wound_in_mask(int i) {
	return i < 24 ? ((wound_mask_lo >> i) & 1) == 1 : ((wound_mask_hi >> (i - 24)) & 1) == 1;
}

void vertex() {
	v_bind_pos = CUSTOM0.xyz;
	// The shell sinks into a wound as its flesh is eroded and swells a little
	// at the torn edge; deeper and blunter damage dents more.
	float push = 0.0;
	int count = min(wound_count, 48);
	for (int i = 0; i < count; i++) {
		if (!wound_in_mask(i)) {
			continue;
		}
		vec4 r0 = texelFetch(wound_tex, ivec2(i, 0), 0);
		if (r0.w < 0.5) {
			continue;
		}
		vec4 r4 = texelFetch(wound_tex, ivec2(i, 4), 0);
		if (r4.w <= 0.0) {
			continue;
		}
		vec3 local = v_bind_pos - r0.xyz;
		vec2 plane = vec2(
			dot(local, texelFetch(wound_tex, ivec2(i, 1), 0).xyz),
			dot(local, texelFetch(wound_tex, ivec2(i, 2), 0).xyz)
		);
		float d = length(plane) / (1.0 + r4.z * 0.35);
		// Only the wounded face dents, not the far side of the body behind it.
		float along = dot(local, texelFetch(wound_tex, ivec2(i, 3), 0).xyz);
		if (d > 2.4 || abs(along) > (r4.x > 1.5 ? 0.25 : 1.5)) {
			continue;
		}
		float amount = r4.w * (0.35 + 0.65 * min(r4.x, 1.0));
		float crater = 1.0 - smoothstep(0.0, 1.5, d);
		float swell = smoothstep(1.1, 1.6, d) * (1.0 - smoothstep(1.6, 2.3, d));
		push = min(push, -amount * crater * crater + amount * 0.22 * swell);
	}
	VERTEX += NORMAL * push;
}

void fragment() {
	vec3 base = use_albedo_tex
		? texture(albedo_tex, UV).rgb * albedo_tint.rgb
		: albedo_tint.rgb;

	float min_hole = 4.0;
	float soak = 0.0;
	float lip_clot = 0.0;
	float wetness = 0.0;
	float flesh = 0.0;
	float flesh_depth = 0.0;
	float fat_lip = 0.0;
	float collar = 0.0;
	float fray = 0.0;
	float skin = 0.0;
	float near_w = 99.0;

	float bruise_ring = 0.0;
	int count = min(wound_count, 48);
	for (int i = 0; i < count; i++) {
		if (!wound_in_mask(i)) {
			continue;
		}
		vec4 r0 = texelFetch(wound_tex, ivec2(i, 0), 0);
		if (r0.w < 0.5) {
			continue;
		}
		vec4 r1 = texelFetch(wound_tex, ivec2(i, 1), 0);
		vec4 r2 = texelFetch(wound_tex, ivec2(i, 2), 0);
		vec4 r3 = texelFetch(wound_tex, ivec2(i, 3), 0);
		vec4 r4 = texelFetch(wound_tex, ivec2(i, 4), 0);

		vec3 local = v_bind_pos - r0.xyz;
		float sx = dot(local, r1.xyz);
		float sy = dot(local, r2.xyz);
		float sz = dot(local, r3.xyz);
		if (r4.x > 1.5) {
			sz = abs(sz) < 1.0 ? 0.0 : 9.0;
		}

		float rough2 = sx * sx + sy * sy + sz * sz;
		if (rough2 > 20.0) {
			continue;
		}

		float age = max(0.0, u_time - (r0.w - 1.0));
		float soak_grow = 0.45 + 0.55 * (1.0 - exp(-age * 1.15));
		float drip_grow = 0.14 + 0.86 * (1.0 - exp(-age * 0.55));
		float fresh = clamp(1.0 - age * 0.035, 0.30, 1.0);
		// A fresh entry is already a hole — it only settles the last bit. Rewinding
		// this on later shots made the blood ring vanish and grow back.
		float open_from = r1.w > 0.02 ? 0.88 : 0.82;
		float open_k = mix(open_from, 1.0, 1.0 - exp(-age * 18.0));
		sx /= open_k;
		sy /= open_k;
		sz /= open_k;

		vec2 plane = vec2(sx, sy);
		float seed = r3.w;
		float inner_ratio = r1.w;
		float entry = step(inner_ratio, 0.02);
		// Direction on the wound face. Noise is sampled from this, not from the
		// angle, so the rim does not repeat the same notch all the way around
		// and does not seam where the angle wraps.
		vec2 dir = plane / max(length(plane), 1e-4);
		float e1 = noise2d(dir * 1.7 + vec2(seed * 0.13, seed * 0.37));
		float e2 = noise2d(dir * 4.1 + vec2(seed * 0.71, 2.6));
		float e3 = noise2d(dir * 9.3 + vec2(seed * 1.9, seed * 0.2));
		// Uneven outline: big bites, a finer tear, and one deep rip on a side
		// that is different for every wound.
		float bite = (e1 - 0.5) * 0.70 + (e2 - 0.5) * 0.38 + (e3 - 0.5) * 0.16;
		vec2 rip_dir = vec2(cos(seed * 1.7), sin(seed * 2.3));
		float rip = pow(clamp(dot(dir, rip_dir), 0.0, 1.0), 2.4);
		bite += rip * (0.35 + fract(seed * 0.53) * 0.45);
		// Some sectors stay almost clean cloth, so it is not a full ring.
		float gap = smoothstep(0.48, 0.74, noise2d(dir * 2.6 + vec2(seed * 3.1, 4.8)));
		bite *= 1.0 + 0.35 * raw_edge + 0.6 * r4.y;
		float radius_mul = max(0.42, 1.0 + bite);
		vec2 torn = plane * mix(radius_mul, 1.05, gap * 0.8 * entry);
		float d = length(vec3(torn, sz));
		// Outer damage uses a second, wilder radius so the meat/cloth halo is
		// not a larger copy of the same circle.
		float outer_mul = max(0.28, 0.55 + bite * 1.35 + rip * 0.6);
		float outer_d = length(plane) / outer_mul;
		outer_d = mix(outer_d, length(plane) * 1.35, gap);

		float stage_t = inner_ratio < 0.02 ? 0.0 : clamp((inner_ratio - 0.60) / 0.20, 0.0, 1.0);
		// Hole: tight ballistic puncture for a single round; wider only after tear-open.
		float hole_r = inner_ratio < 0.02 ? 0.40 : mix(0.70, (rib_zone ? 1.12 : 0.86), stage_t);
		// A bruise reach above 2 radii marks a blunt wound: a narrow split in a
		// crushed, bruised dent, not a hole ringed with torn meat.
		float crush = step(2.0, r4.z);
		hole_r *= mix(1.0, 0.32, crush);
		min_hole = min(min_hole, d / hole_r);

		// Torn meat around the hole: ragged and incomplete, not a uniform lip.
		float flesh_outer = (inner_ratio < 0.02 ? 0.78 : mix(1.55, 2.10, stage_t)) * flesh_scale * (1.0 + 0.25 * raw_edge);
		flesh_outer *= mix(1.0, 0.55, crush);
		float tear = (e2 - 0.5) * 0.35 + (e3 - 0.5) * 0.18;
		near_w = min(near_w, outer_d / max(flesh_outer, 0.5));
		float f = 1.0 - smoothstep(flesh_outer - 0.16, flesh_outer + 0.05, outer_d + tear);
		f *= mix(1.0, 0.15, gap * entry);
		// Torn meat stays near the wound: a tall wound's halo must not climb a
		// neck onto the chin, which only the soak-free hole itself may reach.
		float wound_up = 1.0 / max(length(r2.xyz), 1e-4);
		float wound_above = -dot(v_bind_pos - r0.xyz, gravity_bind);
		f *= 1.0 - smoothstep(wound_up * 1.1, wound_up * 1.8, wound_above);
		flesh = max(flesh, f);
		flesh_depth = max(flesh_depth, f * (1.0 - smoothstep(hole_r, flesh_outer, outer_d)));
		// Fat is the thin layer just under the skin, so it shows as broken
		// patches along the torn edge, never as wedges reaching into the hole.
		float fat_band = smoothstep(flesh_outer * 0.80, flesh_outer * 0.86, outer_d + tear)
			* (1.0 - smoothstep(flesh_outer * 0.90, flesh_outer * 0.97, outer_d + tear));
		float fat_patch = smoothstep(0.55, 0.75, noise2d(dir * 8.5 + vec2(seed * 5.1, 1.4)));
		fat_lip = max(fat_lip, fat_band * fat_patch * (1.0 - gap));
		// Bruise sits on one side of the entry and breaks up, not a dark collar.
		float bruise_side = pow(clamp(dot(dir, vec2(cos(seed * 0.6), sin(seed))), 0.0, 1.0), 1.6);
		float bruise = smoothstep(hole_r * 0.95, hole_r * 1.15, d) * (1.0 - smoothstep(flesh_outer * 0.7, flesh_outer * 1.35, outer_d));
		collar = max(collar, bruise * bruise_side * (0.35 + 0.65 * e3));
		// The kind's bruise spreads past the torn edge as a broken ring.
		float reach = flesh_outer * (1.0 + r4.z);
		float ring = smoothstep(flesh_outer * 0.85, flesh_outer * 1.05, outer_d)
			* (1.0 - smoothstep(reach * 0.75, reach, outer_d + tear));
		bruise_ring = max(bruise_ring, ring * (0.45 + 0.55 * e1) * clamp(r4.z, 0.0, 1.0));
		// Frayed threads in clumps past the torn cloth, missing where the gap is.
		float fray_band = smoothstep(flesh_outer * 0.75, flesh_outer * 1.05, outer_d) * (1.0 - smoothstep(flesh_outer * 1.05, flesh_outer * 1.7, outer_d));
		float threads = smoothstep(0.55, 0.82, noise2d(dir * 7.5 + vec2(seed * 2.2, e1 * 3.0)));
		fray = max(fray, fray_band * threads * (1.0 - gap) * (inner_ratio < 0.02 ? 0.55 : 1.0));
		// Skin under the cloth: a broken band at the outer edge of the meat, wider
		// on a torn wound than on a clean puncture.
		if (under_cloth) {
			float skin_in = flesh_outer * (inner_ratio < 0.02 ? 0.80 : 0.72);
			float band = smoothstep(skin_in, skin_in + flesh_outer * 0.14, outer_d + tear)
				* (1.0 - smoothstep(flesh_outer * 0.98, flesh_outer * 1.14, outer_d + tear));
			float patchy = smoothstep(0.28, 0.52, noise2d(dir * 5.3 + vec2(seed * 0.9, 7.7)));
			skin = max(skin, band * patchy * (1.0 - gap * entry * 0.8));
		}

		// Blood runs down and soaks sideways, but never climbs: above the
		// wound's own height the soak fades out within a radius, so a wound at
		// the collar does not paint the chin and face.
		float no_climb = 1.0 - smoothstep(wound_up * 0.9, wound_up * 1.8, wound_above);
		// Blood soak follows the torn outline instead of a second perfect ring.
		float soak_outer = flesh_outer * mix(1.15, 1.7, soak_grow);
		float edge_band = (1.0 - smoothstep(flesh_outer * 0.85, soak_outer, outer_d + tear)) * smoothstep(flesh_outer * 0.45, flesh_outer * 0.9, outer_d);
		edge_band *= mix(1.0, 0.25, gap * 0.65);
		float clot_band = (1.0 - smoothstep(flesh_outer * 0.7, flesh_outer * 1.15, outer_d + tear))
			* smoothstep(hole_r, flesh_outer * 0.55, outer_d);
		edge_band *= no_climb;
		clot_band *= no_climb;
		soak = max(soak, edge_band * 0.96 * (soak_enabled ? 1.0 : 0.0));
		lip_clot = max(lip_clot, clot_band);
		wetness = max(wetness, (edge_band * 0.85 + clot_band) * fresh);

		// Living gravity blood rivulets crawling downward over time.
		float soak_len = streaks_enabled ? r2.w * drip_grow : 0.0;
		if (soak_len > 0.01 && abs(sz) < 1.55) {
			vec3 rel = v_bind_pos - r0.xyz;
			float drop_y = dot(rel, gravity_bind);
			if (drop_y > -0.01 && drop_y < soak_len) {
				float lateral = length(rel - gravity_bind * drop_y);
				float frac = clamp(drop_y / max(soak_len, 0.01), 0.0, 1.0);
				float stream_w = mix(0.046, 0.013, frac);
				float wobble = (noise2d(vec2(drop_y * 26.0 + seed * 5.0, lateral * 34.0)) - 0.5) * 0.018;
				float rivulet = 1.0 - smoothstep(stream_w * 0.38, stream_w + abs(wobble), lateral + wobble);
				float fade_down = 1.0 - smoothstep(soak_len * 0.62, soak_len, drop_y);
				float fade_top = smoothstep(-0.01, 0.012, drop_y);
				float depth_gate = 1.0 - smoothstep(0.95, 1.55, abs(sz));
				float riv = rivulet * fade_down * fade_top * depth_gate * 0.92;
				soak = max(soak, riv);
				wetness = max(wetness, riv * fresh);
			}
		}
	}

	float splatter_n = noise2d(v_bind_pos.xy * 18.0 + vec2(v_bind_pos.z * 14.0, 2.3));
	float zone_stain = clamp(zone_blood * smoothstep(0.26, 0.70, splatter_n) * 0.78, 0.0, 0.78);
	// The zone's stain is one value for the whole zone, so it would end in a
	// hard line where the zone's triangles meet the next zone (the collar, the
	// shoulder seam). It fades out away from this zone's wounds instead.
	zone_stain *= 1.0 - smoothstep(1.6, 3.2, near_w);
	float total_soak = clamp(max(soak, zone_stain), 0.0, 0.97);
	float total_wet = clamp(max(wetness, zone_stain * 0.6), 0.0, 1.0);

	vec3 fresh_blood = vec3(0.40, 0.014, 0.010) * blood_tint;
	vec3 dark_clot = vec3(0.10, 0.004, 0.003) * blood_tint;
	vec3 soaked = mix(base * vec3(0.24, 0.045, 0.040), fresh_blood, 0.78);
	vec3 col = mix(base, soaked, total_soak);
	float height = 0.0;

	if (flesh > 0.001) {
		vec3 bp = v_bind_pos * 38.0;
		float fib = noise2d(vec2(bp.y * 3.2 + bp.x * 0.6, bp.z * 0.9 + bp.x * 1.3));
		float fib2 = noise2d(vec2(bp.x * 7.4 - bp.z * 2.1, bp.y * 1.1 + bp.z * 5.6));
		float coarse = noise2d(bp.xz * 0.8 + vec2(bp.y * 0.5, 1.7));
		float chunk = noise2d(bp.xy * 1.9 + vec2(4.1, bp.z));
		float blot = noise2d(bp.yz * 2.7 + vec2(bp.x * 0.4, 6.2));
		vec3 meat = mix(vec3(0.52, 0.065, 0.050), vec3(0.24, 0.022, 0.016), clamp(fib * 0.40 + fib2 * 0.25 + flesh_depth * 0.30, 0.0, 1.0));
		meat = mix(meat, vec3(0.62, 0.10, 0.07), smoothstep(0.62, 0.80, chunk) * 0.35);
		meat = mix(meat, vec3(0.28, 0.02, 0.015), smoothstep(0.55, 0.82, blot) * 0.45);
		float fat = smoothstep(0.70, 0.86, coarse) * (1.0 - flesh_depth * 0.8) * fat_amount;
		meat = mix(meat, vec3(0.72, 0.52, 0.32), clamp(fat * 0.55, 0.0, 0.8));
		height = (fib - 0.5) * 0.35 + fat * 0.4 - flesh_depth * 0.6;
		col = mix(col, meat, flesh);
		total_wet = max(total_wet, flesh);
		height *= flesh;
	}
	if (skin > 0.001) {
		// Pale skin torn back from the meat, bruised dark and smeared with blood.
		float mottle = noise2d(v_bind_pos.xz * 140.0 + vec2(v_bind_pos.y * 90.0, 3.1));
		vec3 sk = mix(skin_tone, skin_tone * vec3(0.62, 0.42, 0.40), mottle * 0.5);
		sk = mix(sk, vec3(0.40, 0.014, 0.010) * blood_tint, clamp(total_soak * 0.55 + lip_clot * 0.4, 0.0, 0.8));
		col = mix(col, sk, skin * 0.85);
		total_wet = max(total_wet, skin * 0.6);
	}
	// Cloth threads catch the light as pale frayed strands, then soak dark with blood.
	col = mix(col, mix(base * 1.35 + vec3(0.06), fresh_blood * 0.8, total_soak * 0.6), fray * (1.0 - flesh) * 0.7);
	col = mix(col, vec3(0.70, 0.52, 0.30), fat_lip * 0.75 * fat_amount);
	col = mix(col, vec3(0.13, 0.015, 0.012) * blood_tint, collar * 0.65);
	// Bruising reads purple on bare skin and only darkens cloth.
	vec3 bruise_col = mix(vec3(0.26, 0.10, 0.16), vec3(0.42, 0.36, 0.16), noise2d(v_bind_pos.xz * 60.0));
	col = mix(col, under_cloth ? col * 0.62 : bruise_col, bruise_ring * (under_cloth ? 0.55 : 0.6) * (1.0 - flesh));
	height += fat_lip * 0.5 - collar * 0.3;
	col = mix(col, dark_clot, clamp(lip_clot * 0.5, 0.0, 0.5));

	// Screen-space bump from the procedural height so ribs, fibres and fat read as relief.
	if (abs(height) > 0.0001) {
		vec3 dpdx = dFdx(VERTEX);
		vec3 dpdy = dFdy(VERTEX);
		float dhx = dFdx(height);
		float dhy = dFdy(height);
		vec3 r1 = cross(dpdy, NORMAL);
		vec3 r2 = cross(NORMAL, dpdx);
		float det = dot(dpdx, r1);
		if (abs(det) > 1e-10) {
			vec3 grad = sign(det) * (dhx * r1 + dhy * r2);
			NORMAL = normalize(abs(det) * NORMAL - grad * 0.012);
		}
	}

	ALBEDO = col;
	ROUGHNESS = mix(roughness, 0.34, clamp(total_wet * 0.92 + lip_clot * 0.55, 0.0, 1.0));
	SPECULAR = mix(0.32, 0.55, total_wet) * (1.0 - flesh * 0.35);
	CLEARCOAT = total_wet * 0.35;
	CLEARCOAT_ROUGHNESS = 0.22;
	METALLIC = 0.0;
	EMISSION = fresh_blood * 0.05 * max(lip_clot, flesh * 0.6);

	// The inside of the shell is only ever seen through a wound or open stump:
	// render it as wet underside flesh instead of leaving a hollow void.
	if (!FRONT_FACING) {
		// Wound-only: keep collar/cuff gaps cloth. Full cavity (severed limb /
		// waist cut): every backface is the inner bowl wall.
		if (!show_interior || (!full_interior && near_w > 1.8)) {
			discard;
		}
		vec3 ip = v_bind_pos * 46.0;
		float fib_i = noise2d(vec2(ip.y * 2.6 + ip.x * 0.7, ip.z * 1.1 + ip.x));
		float blot = noise2d(ip.xz * 0.6 + vec2(ip.y * 0.4, 3.3));
		vec3 inner = mix(vec3(0.30, 0.025, 0.020), vec3(0.09, 0.005, 0.004), fib_i * 0.6 + 0.25);
		inner = mix(inner, vec3(0.55, 0.40, 0.26) * 0.7, smoothstep(0.74, 0.88, blot) * 0.35 * fat_amount);
		ALBEDO = inner * blood_tint;
		ROUGHNESS = 0.22;
		SPECULAR = 0.6;
		CLEARCOAT = 0.55;
		EMISSION = vec3(0.0);
	}
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALPHA = min_hole < 1.0 ? 0.0 : 1.0;
}
