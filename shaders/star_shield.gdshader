shader_type spatial;
render_mode blend_add, cull_disabled, unshaded, depth_draw_never;

uniform float shield_intensity : hint_range(0.0, 2.0) = 1.0;
uniform float cycle_speed = 3.2;
uniform bool blink_fast = false;

varying vec3 v_local_pos;
varying vec3 v_world_normal;

vec3 hsv2rgb(vec3 c) {
	vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
	vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
	return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

void vertex() {
	v_local_pos = VERTEX;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	// Subtle living energy bubble ripple
	float t = TIME * cycle_speed;
	float ripple = sin(VERTEX.y * 8.0 - t * 2.2) * sin(VERTEX.x * 6.0 + t * 1.4) * 0.012;
	VERTEX += NORMAL * ripple;
}

void fragment() {
	float t = TIME * cycle_speed;
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);

	// Crisp Fresnel rim energy shell
	float fresnel = pow(1.0 - clamp(abs(dot(n, v)), 0.0, 1.0), 2.15);

	// Sweeping Mario-style rainbow + golden shimmer waves
	float wave_a = v_local_pos.y * 0.55 + v_local_pos.x * 0.35 + v_local_pos.z * 0.25;
	float hue = fract(wave_a * 0.9 - t * 0.28);
	vec3 rainbow = hsv2rgb(vec3(hue, 0.85, 1.0));
	vec3 gold = vec3(1.0, 0.84, 0.16);
	float gold_mix = 0.28 + 0.22 * sin(t * 1.7 + v_local_pos.y * 4.5);
	vec3 base_col = mix(rainbow, gold, gold_mix);

	// Sweeping kinetic sparkle energy bands
	float band = pow(max(0.0, sin(v_local_pos.y * 12.0 - t * 4.2 + v_local_pos.x * 3.0)), 4.0);
	float sparkle = pow(max(0.0, sin(v_local_pos.x * 16.0 + t * 3.5) * sin(v_local_pos.z * 16.0 - t * 2.8)), 6.0);

	// Rapid warning pulse during final 2 seconds
	float blink = blink_fast ? (0.38 + 0.62 * step(0.0, sin(TIME * 22.0))) : (0.90 + 0.10 * sin(TIME * 6.5));

	float energy = (fresnel * 1.15 + 0.14 + band * 0.34 + sparkle * 0.55) * shield_intensity * blink;
	vec3 final_col = mix(base_col, vec3(1.0, 0.98, 0.88), clamp(sparkle * 0.7 + fresnel * 0.32, 0.0, 1.0));

	ALBEDO = final_col * energy * 1.15;
	ALPHA = clamp(energy * 0.78, 0.0, 0.92);
}
