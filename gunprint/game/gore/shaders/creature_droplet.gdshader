shader_type spatial;
render_mode diffuse_burley, shadows_disabled;

// Flying blood: per-instance COLOR, INSTANCE_CUSTOM.x is glow.
varying float v_glow;

void vertex() {
	v_glow = INSTANCE_CUSTOM.x;
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.06;
	SPECULAR = 0.95;
	EMISSION = COLOR.rgb * v_glow;
}
