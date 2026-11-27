shader_type spatial;
// Distant city blocks: dark silhouettes with procedurally lit windows.
// UV = metres on the face (x along, y up). COLOR.r = building seed, COLOR.g = lit fraction,
// COLOR.b = 1 on walls / 0 on roofs.
render_mode unshaded, shadows_disabled, fog_disabled;

uniform vec3 wall_color : source_color = vec3(0.02, 0.028, 0.045);
uniform vec3 window_warm : source_color = vec3(1.0, 0.72, 0.4);
uniform vec3 window_cool : source_color = vec3(0.6, 0.8, 1.0);
uniform float window_energy = 1.6;
uniform vec2 cell = vec2(2.2, 3.2);
uniform vec3 fog_tint : source_color = vec3(0.08, 0.12, 0.2);

varying float vdist;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	vdist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void fragment() {
	float seed = COLOR.r * 97.0;
	vec2 g = UV / cell;
	vec2 id = floor(g);
	vec2 f = fract(g);
	float win = step(0.22, f.x) * step(f.x, 0.78) * step(0.3, f.y) * step(f.y, 0.75);
	float on = step(hash12(id + seed), COLOR.g);
	float warm = step(0.35, hash12(id * 1.37 + seed + 4.0));
	float flick = 0.6 + 0.4 * hash12(id + seed * 3.0);
	vec3 wcol = mix(window_cool, window_warm, warm) * window_energy * flick;
	float lit = win * on * COLOR.b * step(1.0, UV.y);
	// Darker towards the ground (haze lifts the bottoms a little).
	float haze = exp(-max(UV.y, 0.0) * 0.05);
	vec3 col = mix(wall_color, fog_tint, haze * 0.7);
	col = mix(col, wcol, lit * 0.85);
	// Atmospheric distance haze (scene fog is disabled for this far-away mesh).
	col = mix(col, fog_tint, clamp(vdist / 900.0, 0.0, 0.5));
	ALBEDO = col;
}
