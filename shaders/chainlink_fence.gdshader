shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

uniform vec4 wire_color : source_color = vec4(0.66, 0.71, 0.76, 1.0);
uniform float tiling_x = 18.0;
uniform float tiling_y = 10.5;
uniform float wire_thickness = 0.13;
uniform float metallic_val = 0.85;
uniform float roughness_val = 0.34;

void fragment() {
	vec2 uv = UV * vec2(tiling_x, tiling_y);

	// Rotated diamond lattice coordinates
	float d1 = abs(fract(uv.x + uv.y) - 0.5);
	float d2 = abs(fract(uv.x - uv.y) - 0.5);
	float dist = min(d1, d2);

	// Distance-safe anti-moiré adaptive wire width
	float fw = max(fwidth(uv.x + uv.y), fwidth(uv.x - uv.y));
	float safe_thickness = max(wire_thickness, fw * 0.95);

	// Subtle twist thickening at diamond crossings
	float crossing = 1.0 - smoothstep(0.0, safe_thickness * 1.45, max(d1, d2));
	float half_w = safe_thickness * 0.5 + crossing * 0.025;

	float aa = max(fw * 0.45, 0.015);
	float wire_mask = 1.0 - smoothstep(half_w - aa, half_w + aa, dist);

	// Subtle highlight along wire spine
	float spine = 1.0 - smoothstep(0.0, max(half_w, 0.01), dist);
	vec3 col = wire_color.rgb * (0.78 + 0.30 * spine);

	// Slight fade at extreme distance to prevent harsh moiré shimmer
	float dist_factor = clamp(fw * 0.65, 0.0, 0.32);
	ALBEDO = mix(col, wire_color.rgb * 0.88, dist_factor);
	METALLIC = metallic_val;
	ROUGHNESS = clamp(roughness_val + dist_factor * 0.25, 0.15, 0.8);
	SPECULAR = 0.65;
	ALPHA = wire_mask;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
