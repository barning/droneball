shader_type spatial;
// Sport-court acrylic with anti-aliased painted lines, computed in world space.
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec3 color_play : source_color = vec3(0.06, 0.27, 0.42);
uniform vec3 color_play_alt : source_color = vec3(0.05, 0.22, 0.36);
uniform vec3 color_surround : source_color = vec3(0.10, 0.33, 0.21);
uniform vec3 color_line : source_color = vec3(0.93, 0.94, 0.96);
uniform vec3 color_side_pos : source_color = vec3(0.25, 0.88, 1.0);
uniform vec3 color_side_neg : source_color = vec3(1.0, 0.6, 0.24);
uniform float half_width = 3.0;
uniform float half_length = 6.5;
uniform float service_line = 2.0;
uniform float line_width = 0.05;
uniform float apron = 0.6; // blue apron beyond the lines
uniform float accent_z = 7.6;

varying vec3 wpos;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
			mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

// Coverage of a band |d| <= w/2, anti-aliased by the pixel footprint.
float band(float d, float w) {
	float fw = max(fwidth(d), 1e-4);
	return clamp((w * 0.5 - abs(d)) / fw + 0.5, 0.0, 1.0);
}

// Coverage of the interval [a, b] along an axis (soft ends).
float span(float v, float a, float b) {
	float fw = max(fwidth(v), 1e-4);
	return clamp((v - a) / fw + 0.5, 0.0, 1.0) * clamp((b - v) / fw + 0.5, 0.0, 1.0);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz;
	float ax = abs(p.x);
	float az = abs(p.y);
	float hw = line_width * 0.5;

	// Lines (outer edge of the boundary line sits on the boundary).
	float lines = 0.0;
	lines = max(lines, band(ax - (half_width - hw), line_width) * span(az, 0.0, half_length));
	lines = max(lines, band(az - (half_length - hw), line_width) * span(ax, 0.0, half_width));
	lines = max(lines, band(p.y, line_width * 1.4) * span(ax, 0.0, half_width));
	lines = max(lines, band(az - service_line, line_width) * span(ax, 0.0, half_width));
	lines = max(lines, band(p.x, line_width) * span(az, service_line, half_length));

	// Areas.
	float play = span(ax, -1.0, half_width + apron) * span(az, -1.0, half_length + apron);
	float inner = span(ax, -1.0, half_width) * span(az, -1.0, half_length);
	float n_big = vnoise(p * 0.35);
	float n_fine = vnoise(p * 9.0) * 0.5 + vnoise(p * 23.0) * 0.5;
	vec3 blue = mix(color_play_alt, color_play, inner);
	vec3 base = mix(color_surround, blue, play);
	base *= 0.94 + 0.08 * n_big + 0.05 * (n_fine - 0.5);

	// Team accent stripes behind each baseline.
	float accent = band(az - accent_z, 0.07) * span(ax, 0.0, half_width * 0.6);
	vec3 accent_col = p.y > 0.0 ? color_side_pos : color_side_neg;
	base = mix(base, accent_col * 0.55, accent * 0.85);

	vec3 col = mix(base, color_line, lines);
	ALBEDO = col;
	ROUGHNESS = mix(0.6 + 0.14 * n_fine + 0.08 * n_big, 0.42, lines);
	SPECULAR = 0.45;
}
