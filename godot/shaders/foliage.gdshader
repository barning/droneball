shader_type spatial;
// Stylised low-poly canopy: faceted shading, per-tree tint, wind sway in the vertex shader.
render_mode diffuse_lambert_wrap, specular_disabled;

uniform vec3 leaf_color : source_color = vec3(0.12, 0.26, 0.12);
uniform vec3 leaf_color_tip : source_color = vec3(0.22, 0.38, 0.16);
uniform float sway = 0.12;
uniform float tree_height = 6.0;
uniform vec2 wind_vec = vec2(0.0);   // world wind (x, z) in m/s, set by the Arena from the Wind autoload
uniform float gust = 0.0;            // 0..1
instance uniform float seed = 0.0;
instance uniform vec3 tint : source_color = vec3(1.0);

varying float hgt;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	hgt = clamp(VERTEX.y / tree_height, 0.0, 1.0);
	float bend = hgt * hgt;
	float t = TIME + seed * 17.0;
	float ws = length(wind_vec);
	float amp = sway * (0.6 + 0.22 * ws + 0.8 * gust);
	vec2 wind = vec2(sin(t * 0.9 + wp.x * 0.05), cos(t * 0.7 + wp.z * 0.05)) * amp * bend;
	float flutter = sin(t * (3.7 + 2.0 * gust) + dot(VERTEX, vec3(3.1, 1.7, 2.3))) * (0.025 + 0.02 * gust) * hgt;
	// steady lean downwind (in model space), breathing with the gusts
	vec3 lean = inverse(mat3(MODEL_MATRIX)) * vec3(wind_vec.x, 0.0, wind_vec.y);
	float push = 0.028 * bend * (0.75 + 0.35 * sin(t * 1.1 + wp.x * 0.07) + 0.6 * gust);
	VERTEX.x += wind.x + flutter + lean.x * push;
	VERTEX.z += wind.y - flutter + lean.z * push;
}

void fragment() {
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	NORMAL = n;
	vec3 c = mix(leaf_color, leaf_color_tip, smoothstep(0.35, 1.0, hgt)) * tint;
	ALBEDO = c;
	ROUGHNESS = 0.9;
	BACKLIGHT = vec3(0.15, 0.25, 0.1);
}
