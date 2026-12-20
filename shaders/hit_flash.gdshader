shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never;

uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);

void fragment() {
	float fresnel = pow(1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 1.6);
	float intensity = clamp(flash_amount, 0.0, 1.0) * (0.68 + 0.55 * fresnel);
	ALBEDO = flash_color.rgb * intensity;
	ALPHA = intensity;
}
