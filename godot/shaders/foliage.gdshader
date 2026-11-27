shader_type spatial;
// Stylised low-poly canopy: faceted shading, per-tree tint, wind sway in the vertex shader.
render_mode diffuse_lambert_wrap, specular_disabled;

uniform vec3 leaf_color : source_color = vec3(0.12, 0.26, 0.12);
uniform vec3 leaf_color_tip : source_color = vec3(0.22, 0.38, 0.16);
uniform float sway = 0.12;
uniform float tree_height = 6.0;
instance uniform float seed = 0.0;
instance uniform vec3 tint : source_color = vec3(1.0);

varying float hgt;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	hgt = clamp(VERTEX.y / tree_height, 0.0, 1.0);
	float bend = hgt * hgt;
	float t = TIME + seed * 17.0;
	vec2 wind = vec2(sin(t * 0.9 + wp.x * 0.05), cos(t * 0.7 + wp.z * 0.05)) * sway * bend;
	float flutter = sin(t * 3.7 + dot(VERTEX, vec3(3.1, 1.7, 2.3))) * 0.025 * hgt;
	VERTEX.x += wind.x + flutter;
	VERTEX.z += wind.y - flutter;
}

void fragment() {
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	NORMAL = n;
	vec3 c = mix(leaf_color, leaf_color_tip, smoothstep(0.35, 1.0, hgt)) * tint;
	ALBEDO = c;
	ROUGHNESS = 0.9;
	BACKLIGHT = vec3(0.15, 0.25, 0.1);
}
