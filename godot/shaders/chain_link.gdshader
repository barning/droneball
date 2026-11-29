shader_type spatial;
// Chain-link fence. UV is in metres (x along the fence, y up). Anti-aliased diamond wires
// that fade to their mean coverage at distance, so there is no moire.
render_mode blend_mix, cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

uniform vec3 wire_color : source_color = vec3(0.55, 0.58, 0.6);
uniform float mesh_size = 0.055;
uniform float wire_width = 0.0045;
uniform float max_alpha = 0.95;

void fragment() {
	vec2 uv = UV;
	vec2 r = vec2(uv.x + uv.y, uv.x - uv.y) * 0.70710678 / mesh_size;
	vec2 fw = max(fwidth(r), vec2(1e-4));
	vec2 d = 0.5 - abs(fract(r) - 0.5);
	float w = wire_width / mesh_size;
	vec2 c = clamp((w * 0.5 - d) / fw + 0.5, 0.0, 1.0);
	float cov = max(c.x, c.y);
	float mean = 1.0 - (1.0 - w) * (1.0 - w);
	float far = smoothstep(0.3, 0.9, max(fw.x, fw.y));
	cov = mix(cov, mean * 1.6, far);
	ALBEDO = wire_color;
	METALLIC = 0.7;
	ROUGHNESS = 0.45;
	ALPHA = clamp(cov, 0.0, 1.0) * max_alpha;
}
