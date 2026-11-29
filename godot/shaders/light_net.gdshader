shader_type spatial;
// High-tech light-curtain net: additive glowing mesh grid with a scanning sheen.
// flash (0..1) and hit_pos (local x/y in metres) are driven from script on Events.drone_net.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec2 size = vec2(7.2, 1.85);
uniform float cell = 0.075;
uniform float wire = 0.006;
uniform vec3 tint : source_color = vec3(0.45, 0.85, 1.0);
uniform vec3 flash_tint : source_color = vec3(1.0, 0.35, 0.3);
uniform float intensity = 1.0;
uniform float flash = 0.0;
uniform float flash_age = 10.0;
uniform vec2 hit_pos = vec2(0.0, 1.0);

void fragment() {
	vec2 p = vec2((UV.x - 0.5) * size.x, (1.0 - UV.y) * size.y); // x across, y up from bottom
	vec2 g = p / cell;
	vec2 fw = max(fwidth(g), vec2(1e-4));
	vec2 d = abs(fract(g) - 0.5);
	float w = wire / cell;
	vec2 lines2 = clamp((w * 0.5 - (0.5 - d)) / fw + 0.5, 0.0, 1.0);
	float grid = max(lines2.x, lines2.y);
	// Fade toward the mean density when cells get sub-pixel (no moire).
	float far = smoothstep(0.25, 0.7, max(fw.x, fw.y));
	grid = mix(grid, w * 2.0, far);

	float h = p.y / size.y;
	float top_band = smoothstep(0.9, 1.0, h);
	float body = mix(0.35, 1.0, smoothstep(0.0, 0.85, h));
	float sweep = pow(0.5 + 0.5 * sin(p.x * 1.4 - TIME * 2.2), 6.0) * 0.5;
	float scan = exp(-pow((fract(TIME * 0.35) * 1.3 - h) * 9.0, 2.0)) * 0.6;
	float sheet = 0.035 + 0.05 * top_band;

	float r = length(p - hit_pos);
	float ripple = exp(-pow((r - flash_age * 6.0) * 2.2, 2.0)) * exp(-flash_age * 2.0);
	float local = exp(-r * 1.4);

	vec3 base = tint * (grid * (0.55 + sweep + scan) * body + sheet) * intensity;
	vec3 fl = flash_tint * flash * (grid * (1.5 + 3.0 * local) + 0.12 + 0.5 * local) + flash_tint * ripple * 2.0;
	vec3 col = base + fl;
	// Fade out the very bottom edge.
	col *= smoothstep(0.0, 0.06, h);
	ALBEDO = col;
	ALPHA = 1.0;
}
