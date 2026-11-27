shader_type spatial;
// Park lawn and paths beyond the court: world-space noise for patchy grass, darkening with distance.
render_mode diffuse_lambert_wrap, specular_disabled;

uniform vec3 grass_a : source_color = vec3(0.07, 0.16, 0.07);
uniform vec3 grass_b : source_color = vec3(0.12, 0.22, 0.09);
uniform vec3 dirt : source_color = vec3(0.16, 0.14, 0.1);
uniform vec3 path_color : source_color = vec3(0.32, 0.31, 0.29);
uniform vec2 path_inner = vec2(7.6, 12.6);  // half extents of the inner edge of the path ring
uniform float path_width = 1.6;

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

float fbm(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		s += vnoise(p) * a;
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return s;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz;
	float n = fbm(p * 0.18);
	float fine = vnoise(p * 6.0);
	vec3 g = mix(grass_a, grass_b, smoothstep(0.3, 0.7, n));
	g = mix(g, dirt, smoothstep(0.62, 0.8, fbm(p * 0.07 + 3.0)) * 0.6);
	g *= 0.85 + 0.3 * fine;

	// Rounded-rectangle path ring around the fence.
	vec2 q = abs(p) - path_inner;
	float sd = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
	float fw = max(fwidth(sd), 1e-4);
	float path = clamp(sd / fw + 0.5, 0.0, 1.0) * clamp((path_width - sd) / fw + 0.5, 0.0, 1.0);
	vec3 pc = path_color * (0.85 + 0.15 * fine + 0.1 * n);
	ALBEDO = mix(g, pc, path);
	ROUGHNESS = mix(0.95, 0.8, path);
}
