shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec2 field_size = vec2(56.0, 32.0);
uniform float stripe_count = 14.0;
uniform vec4 grass_light : source_color = vec4(0.247, 0.639, 0.302, 1.0);
uniform vec4 grass_dark : source_color = vec4(0.192, 0.541, 0.243, 1.0);
uniform vec4 line_color : source_color = vec4(0.957, 0.969, 0.949, 1.0);
uniform float base_x = 22.0;

varying vec2 v_field_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float aa_line(float dist_to_line, float half_width) {
	float fw = max(fwidth(dist_to_line), 0.008);
	return 1.0 - smoothstep(half_width - fw, half_width + fw, abs(dist_to_line));
}

void vertex() {
	v_field_pos = VERTEX.xz;
}

void fragment() {
	vec2 p = v_field_pos;
	vec2 half_size = field_size * 0.5;

	// Alternating mowed grass stripes along X with soft anti-aliased edge
	float stripe_width = field_size.x / max(stripe_count, 1.0);
	float u_stripe = (p.x + half_size.x) / stripe_width;
	float s_frac = fract(u_stripe);
	float s_idx = mod(floor(u_stripe), 2.0);
	float s_fw = max(fwidth(u_stripe), 0.006);
	float edge_blend = smoothstep(0.0, s_fw * 2.0, s_frac) * (1.0 - smoothstep(1.0 - s_fw * 2.0, 1.0, s_frac));
	float stripe_mix = mix(1.0 - s_idx, s_idx, edge_blend);

	// Subtle secondary diagonal turf sheen bands
	float cross_band = sin((p.y + half_size.y) * (PI / 16.0)) * 0.02;

	// Procedural grass grain & slight natural variation
	float macro_noise = value_noise(p * 0.22);
	float micro_grain = value_noise(p * 6.5) * 0.65 + value_noise(p * 18.0) * 0.35;
	float blade_streak = value_noise(vec2(p.x * 24.0, p.y * 5.0));

	vec3 turf_col = mix(grass_dark.rgb, grass_light.rgb, stripe_mix);
	turf_col *= (0.93 + 0.11 * macro_noise + cross_band);
	turf_col *= (0.94 + 0.10 * micro_grain);
	turf_col += vec3(0.015, 0.028, 0.01) * (blade_streak - 0.5);

	// Subtle team-side territory tint inside each base zone circle
	float dist_azure_base = length(p - vec2(-base_x, 0.0));
	float dist_crimson_base = length(p - vec2(base_x, 0.0));
	float zone_r = 4.65;
	float azure_tint = 1.0 - smoothstep(zone_r - 0.12, zone_r, dist_azure_base);
	float crimson_tint = 1.0 - smoothstep(zone_r - 0.12, zone_r, dist_crimson_base);
	turf_col = mix(turf_col, mix(turf_col, vec3(0.08, 0.49, 0.98), 0.22), azure_tint);
	turf_col = mix(turf_col, mix(turf_col, vec3(0.96, 0.25, 0.18), 0.22), crimson_tint);

	// Crisp white competitive sports field markings
	float line_hw = 0.11;
	float thin_hw = 0.08;
	float inset_x = half_size.x - 0.65;
	float inset_z = half_size.y - 0.65;
	float in_field_x = step(abs(p.x), inset_x + line_hw);
	float in_field_z = step(abs(p.y), inset_z + line_hw);

	// Outer boundary lines
	float outer_x = aa_line(abs(p.x) - inset_x, line_hw) * in_field_z;
	float outer_z = aa_line(abs(p.y) - inset_z, line_hw) * in_field_x;
	float line_mask = max(outer_x, outer_z);

	// Midfield line
	float mid_line = aa_line(p.x, line_hw) * in_field_z;
	line_mask = max(line_mask, mid_line);

	// Center circle (r = 4.2m) & center spot (r = 0.42m)
	float center_dist = length(p);
	float center_circle = aa_line(center_dist - 4.2, line_hw);
	float center_spot = 1.0 - smoothstep(0.36, 0.42, center_dist);
	line_mask = max(line_mask, max(center_circle, center_spot));

	// Base zone perimeter rings (r = 4.65m) and inner guide ring (r = 3.1m)
	float azure_ring = aa_line(dist_azure_base - zone_r, line_hw);
	float crimson_ring = aa_line(dist_crimson_base - zone_r, line_hw);
	float azure_inner = aa_line(dist_azure_base - 3.1, thin_hw) * 0.65;
	float crimson_inner = aa_line(dist_crimson_base - 3.1, thin_hw) * 0.65;
	line_mask = max(line_mask, max(azure_ring, crimson_ring));
	line_mask = max(line_mask, max(azure_inner, crimson_inner));

	// Subtle defense lane box ticks at X = +/- 14.2m
	float box_edge_x = aa_line(abs(p.x) - 14.2, thin_hw * 0.85) * smoothstep(6.2, 5.8, abs(p.y)) * smoothstep(1.8, 2.2, abs(p.y)) * 0.55;
	line_mask = max(line_mask, box_edge_x);

	// Slight paint chalk texture so lines feel painted on real turf
	float chalk_tex = 0.90 + 0.10 * micro_grain;
	vec3 final_albedo = mix(turf_col, line_color.rgb * chalk_tex, clamp(line_mask, 0.0, 1.0));

	// Subtle mowing sheen roughness differentiation
	float stripe_rough = mix(0.90, 0.80, stripe_mix);
	float grass_rough = clamp(stripe_rough + (micro_grain - 0.5) * 0.09, 0.72, 0.96);
	float final_rough = mix(grass_rough, 0.64, clamp(line_mask, 0.0, 1.0));

	ALBEDO = final_albedo;
	ROUGHNESS = final_rough;
	METALLIC = 0.0;
	SPECULAR = mix(0.24, 0.34, clamp(line_mask, 0.0, 1.0));
}
