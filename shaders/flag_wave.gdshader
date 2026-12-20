shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec4 flag_color : source_color = vec4(0.078, 0.494, 0.984, 1.0);
uniform vec4 accent_color : source_color = vec4(0.133, 0.827, 0.933, 1.0);
uniform sampler2D emblem_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform bool use_emblem = false;
uniform float wind_speed = 4.2;
uniform float wave_amplitude = 0.22;

varying float v_wave;

float sample_wave(float u, float v, float t) {
	float pin = pow(clamp(u, 0.0, 1.0), 1.25);
	float primary = sin(u * 5.8 - t * wind_speed + v * 1.15);
	float secondary = sin(u * 10.7 - t * (wind_speed * 1.65) - v * 2.1) * 0.36;
	float gust = sin(t * (wind_speed * 0.42) + u * 2.4) * 0.22;
	return (primary + secondary + gust) * wave_amplitude * pin;
}

void vertex() {
	float u = clamp(UV.x, 0.0, 1.0);
	float v = clamp(UV.y, 0.0, 1.0);
	float t = TIME;

	float w = sample_wave(u, v, t);
	float w_du = sample_wave(u + 0.02, v, t);
	float w_dv = sample_wave(u, v + 0.02, t);

	// Displace along local Z (pole edge u=0 pinned) with tiny natural flutter & foreshortening
	VERTEX.z += w;
	VERTEX.y += sin(u * 7.2 - t * (wind_speed * 1.25) + v * 2.4) * wave_amplitude * 0.14 * pow(u, 1.4);
	VERTEX.x -= abs(w) * 0.12 * u;

	// Recompute cloth normal from partial derivatives so sunlight catches ripples
	vec3 tangent_u = normalize(vec3(2.1 * 0.02, 0.0, w_du - w));
	vec3 tangent_v = normalize(vec3(0.0, 1.15 * 0.02, w_dv - w));
	NORMAL = normalize(cross(tangent_u, tangent_v));
	v_wave = w;
}

void fragment() {
	vec2 uv = UV;
	vec3 col;

	if (use_emblem) {
		vec4 tex = texture(emblem_texture, uv);
		col = mix(flag_color.rgb, tex.rgb, tex.a);
	} else {
		// Clean bold competitive banner stripe pattern fallback
		float diag = fract(uv.x * 1.4 + (uv.y - 0.5) * 0.45);
		float stripe = smoothstep(0.42, 0.46, diag) * (1.0 - smoothstep(0.60, 0.64, diag));
		float border = step(uv.y, 0.08) + step(0.92, uv.y) + step(0.95, uv.x);
		col = mix(flag_color.rgb, accent_color.rgb, stripe);
		col = mix(col, vec3(0.97, 0.98, 1.0), clamp(border, 0.0, 1.0) * 0.85);
	}

	// Subtle cloth weave micro-variation & ripple shading
	float weave = 0.96 + 0.04 * sin(uv.x * 180.0) * sin(uv.y * 120.0);
	float fold_shade = 0.92 + 0.16 * clamp(v_wave / max(wave_amplitude, 0.01) * 0.5 + 0.5, 0.0, 1.0);

	ALBEDO = col * weave * fold_shade;
	ROUGHNESS = 0.72;
	METALLIC = 0.0;
	SPECULAR = 0.25;
	RIM = 0.24;
	RIM_TINT = 0.35;
	BACKLIGHT = col * 0.28;
}
