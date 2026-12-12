shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled;

// Billboarded particle sprite. COLOR comes from the particle colour ramp.
uniform sampler2D sprite : source_color, filter_linear;
uniform bool use_sprite = false;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
}

void fragment() {
	float a;
	if (use_sprite) {
		vec4 t = texture(sprite, UV);
		a = t.a;
		ALBEDO = COLOR.rgb * t.rgb * 3.0;
	} else {
		float d = length(UV * 2.0 - 1.0);
		a = pow(clamp(1.0 - d, 0.0, 1.0), 1.8);
		ALBEDO = COLOR.rgb * 3.0;
	}
	ALPHA = a * COLOR.a;
}
