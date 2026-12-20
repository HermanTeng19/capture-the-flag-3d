shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform vec4 ring_color : source_color = vec4(0.133, 0.827, 0.933, 1.0);
uniform float emission_strength = 2.4;
uniform float pulse_speed = 3.0;
uniform bool show_chevron = false;

void fragment() {
	vec2 p = UV - vec2(0.5);
	float r = length(p);
	float angle = atan(p.y, p.x);

	float pulse = 0.84 + 0.16 * sin(TIME * pulse_speed);
	float fw = max(fwidth(r), 0.005);

	// Crisp primary ring + subtle soft glow halo
	float ring_radius = show_chevron ? 0.30 : 0.36;
	float ring_width = show_chevron ? 0.028 : 0.036;
	float ring_core = 1.0 - smoothstep(ring_width - fw, ring_width + fw, abs(r - ring_radius));
	float ring_halo = exp(-abs(r - ring_radius) * 18.0) * 0.42;

	// Outer subtle segmented kinetic ticks
	float outer_radius = show_chevron ? 0.365 : 0.435;
	float tick_ring = 1.0 - smoothstep(0.009 - fw, 0.009 + fw, abs(r - outer_radius));
	float seg = smoothstep(0.15, 0.35, sin(angle * (show_chevron ? 4.0 : 8.0) + TIME * (show_chevron ? 0.0 : 0.85)));
	float outer_ticks = tick_ring * seg * (show_chevron ? 0.45 : 0.55);

	// Soft inward ambient glow wash
	float inner_wash = (1.0 - smoothstep(ring_radius - 0.14, ring_radius, r)) * 0.08;

	float mask = ring_core + ring_halo * 0.72 + outer_ticks + inner_wash;

	// Forward-pointing aiming chevron toward -Z (UV.y < 0.5 -> p.y < 0.0)
	if (show_chevron) {
		float tip_y = -0.475;
		float back_y = -0.345;
		float dy = p.y - tip_y;
		float span_y = back_y - tip_y;
		float half_w_outer = dy * 0.82;
		float chevron_t = 0.028;

		float in_y = smoothstep(-0.01, 0.005, dy) * (1.0 - smoothstep(span_y - 0.01, span_y + 0.01, dy));
		float chevron_outer = 1.0 - smoothstep(half_w_outer - 0.008, half_w_outer + 0.008, abs(p.x));
		float half_w_inner = max(0.0, (dy - chevron_t * 1.45) * 0.82);
		float chevron_inner = (1.0 - smoothstep(half_w_inner - 0.008, half_w_inner + 0.008, abs(p.x))) * step(chevron_t * 1.35, dy);
		float chevron_core = clamp(chevron_outer - chevron_inner, 0.0, 1.0) * in_y;

		// Soft tip bloom accent
		float tip_glow = exp(-length(p - vec2(0.0, tip_y + 0.04)) * 12.0) * 0.55;
		// Crisp white-cyan highlight on chevron
		mask = max(mask, chevron_core * 1.18 + tip_glow * 0.45);
	}

	float final_alpha = clamp(mask * pulse, 0.0, 1.0);
	// Subtle bright core whitening on strong strokes
	vec3 boosted = mix(ring_color.rgb, vec3(0.95, 1.0, 1.0), smoothstep(0.75, 1.15, mask) * 0.55);

	ALBEDO = boosted * emission_strength * pulse;
	ALPHA = final_alpha;
}
