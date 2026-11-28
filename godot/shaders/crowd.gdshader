shader_type spatial;
// Low-poly park spectators drawn with MultiMeshes. One shared material for every body part.
// Vertex COLOR.r encodes the part (id / 8): 0 shirt, 1 skin, 2 trousers, 3 hair, 4 team accent
// (scarf / foam finger), 5 shoes. INSTANCE_CUSTOM = (shirt rgb, team + skin tone) where
// floor(a) = 0 neutral / 1 near team / 2 far team and fract(a) = skin tone 0..1.
render_mode diffuse_lambert_wrap, specular_schlick_ggx;

uniform vec3 team_pos : source_color = vec3(0.25, 0.88, 1.0);
uniform vec3 team_neg : source_color = vec3(1.0, 0.6, 0.24);

varying vec3 v_albedo;

float hash11(float n) {
	return fract(sin(n * 12.9898 + 4.1414) * 43758.5453);
}

vec3 to_linear(vec3 c) {
	return pow(c, vec3(2.2));
}

void vertex() {
	int id = int(COLOR.r * 8.0 + 0.5);
	vec4 cd = INSTANCE_CUSTOM;
	vec3 shirt = cd.rgb;
	float team = floor(cd.a + 0.001);
	float skin_t = fract(cd.a);
	// Everything about a person that is not in the custom data derives from the shirt colour,
	// so the head, arms and body of one spectator agree across the different MultiMeshes.
	float h = hash11(dot(shirt, vec3(17.0, 59.0, 113.0)));
	float h2 = hash11(h * 91.0 + 3.0);

	vec3 skin = skin_t < 0.5
		? mix(vec3(0.96, 0.80, 0.67), vec3(0.80, 0.58, 0.42), skin_t * 2.0)
		: mix(vec3(0.80, 0.58, 0.42), vec3(0.40, 0.26, 0.17), skin_t * 2.0 - 1.0);
	vec3 pants = h < 0.4 ? vec3(0.16, 0.22, 0.36) : (h < 0.65 ? vec3(0.08, 0.08, 0.09)
		: (h < 0.85 ? vec3(0.52, 0.47, 0.34) : vec3(0.32, 0.33, 0.35)));
	vec3 hair = h2 < 0.35 ? vec3(0.10, 0.07, 0.05) : (h2 < 0.6 ? vec3(0.04, 0.035, 0.03)
		: (h2 < 0.8 ? vec3(0.55, 0.42, 0.24) : vec3(0.55, 0.55, 0.55)));
	vec3 accent = team > 1.5 ? team_neg : (team > 0.5 ? team_pos : mix(shirt, vec3(0.9, 0.9, 0.85), 0.45) * 0.8);
	vec3 shoes = h2 < 0.5 ? vec3(0.85, 0.85, 0.85) : vec3(0.07, 0.07, 0.08);

	vec3 c = shirt;
	if (id == 1) c = skin;
	else if (id == 2) c = pants;
	else if (id == 3) c = hair;
	else if (id == 4) c = accent;
	else if (id == 5) c = shoes;
	v_albedo = to_linear(c);
	if (id == 4) {
		v_albedo = team > 0.5 ? accent : to_linear(accent);
	}
}

void fragment() {
	ALBEDO = v_albedo;
	ROUGHNESS = 0.85;
	SPECULAR = 0.25;
}
