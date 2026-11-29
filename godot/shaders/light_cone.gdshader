shader_type spatial;
// Cheap "volumetric" floodlight beam: additive cone, soft at the silhouette, fading along its
// length and softly where it intersects geometry.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 beam_color : source_color = vec3(1.0, 0.92, 0.8);
uniform float intensity = 0.08;
uniform float length_m = 14.0;
uniform float soft_depth = 1.5;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;

varying float along; // 0 at the lamp, 1 at the far end

void vertex() {
	// Cylinder mesh centred on origin: y = +L/2 at the lamp, -L/2 at the far end.
	along = clamp(0.5 - VERTEX.y / length_m, 0.0, 1.0);
}

void fragment() {
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge = pow(facing, 2.2);
	float fade = (1.0 - along) * (1.0 - along) * smoothstep(0.0, 0.06, along);

	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec4 world = INV_PROJECTION_MATRIX * ndc;
	float scene_z = -world.z / world.w;
	float frag_z = -VERTEX.z;
	float soft = clamp((scene_z - frag_z) / soft_depth, 0.0, 1.0);
	// Thin out when the camera is inside / very close to the beam.
	float near = smoothstep(4.0, 16.0, frag_z);

	ALBEDO = beam_color * intensity * edge * fade * soft * near;
	ALPHA = 1.0;
}
