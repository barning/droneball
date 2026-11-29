shader_type spatial;
// Kit / clothing colours for the Quaternius mannequin (athletes and spectators), one shared
// material for everyone. MannequinKit bakes each vertex's REST position into COLOR
// (rgb = x/2+0.5, y/2, z*2+0.5; a = 1 on the joint-ring surface), so clothing regions are
// picked per fragment from the T-pose body and stay glued to the body while it animates.
// Per-person colours come from instance uniforms (no extra materials or draw-state changes).
render_mode diffuse_lambert_wrap, specular_schlick_ggx;

instance uniform vec3 c_top : source_color = vec3(0.8, 0.8, 0.8);     // jersey / shirt
instance uniform vec3 c_bottom : source_color = vec3(0.08, 0.09, 0.12); // shorts / trousers
instance uniform vec3 c_skin : source_color = vec3(0.86, 0.66, 0.52);
instance uniform vec3 c_hair : source_color = vec3(0.08, 0.06, 0.05);
instance uniform vec3 c_accent : source_color = vec3(1.0);              // trim, wristbands, soles, scarf
instance uniform vec3 c_shoe : source_color = vec3(0.92, 0.93, 0.95);
instance uniform float f_long = 0.0;    // 1 = long sleeves + trousers (spectators)
instance uniform float f_scarf = 0.0;   // 1 = team scarf round the neck
instance uniform float f_visor = 0.0;   // 1 = athlete visor + headband
instance uniform float f_glow = 0.0;    // emission strength of the accent parts

varying vec3 v_rest;
varying float v_joint;

void vertex() {
	v_rest = vec3(COLOR.r * 2.0 - 1.0, COLOR.g * 2.0, (COLOR.b - 0.5) * 0.5);
	v_joint = COLOR.a;
}

void fragment() {
	vec3 p = v_rest;
	float ax = abs(p.x);
	vec3 col = c_skin;
	float glow = 0.0;
	float rough = 0.7;
	bool arm = ax > 0.24 && p.y > 1.28;
	if (p.y < 0.115 && !arm) {
		col = p.y < 0.022 ? mix(c_shoe, c_accent, f_visor) : c_shoe;   // shoe + sole
		glow = p.y < 0.022 ? f_glow * 0.6 : 0.0;
		rough = 0.5;
	} else if (p.y < 0.24 && !arm) {
		col = mix(vec3(0.93), c_bottom, f_long);                          // socks / trouser hem
	} else if (p.y < 0.58 && !arm) {
		col = mix(c_skin, c_bottom, f_long);                              // legs
	} else if (p.y < 0.98 && !arm) {
		col = c_bottom;                                                   // shorts / trousers
		// side stripe on the athletes' shorts
		if (f_visor > 0.5 && ax > 0.155 && abs(p.z) < 0.03) col = c_accent;
		rough = 0.8;
	} else if (arm) {
		float sleeve = mix(0.36, 0.64, f_long);
		col = ax < sleeve ? c_top : c_skin;
		if (f_visor > 0.5 && ax > 0.6 && ax < 0.69) {                    // wristband
			col = c_accent;
			glow = f_glow;
		}
	} else if (p.y < 1.44 || (p.y < 1.53 && ax > 0.085)) {
		col = c_top;                                                      // torso + shoulders
		rough = 0.75;
		if (f_visor > 0.5 && p.y > 1.4 && ax < 0.11) col = c_accent;      // collar
	} else if (p.y < 1.53) {
		col = mix(c_skin, c_accent, f_scarf);                             // neck / scarf
	} else {
		// head: hair on the back/top, visor band across the eyes for the athletes
		float hair = step(1.76, p.y) + step(p.z, -0.035) * step(1.6, p.y);
		col = mix(c_skin, c_hair, clamp(hair, 0.0, 1.0));
		if (f_visor > 0.5) {
			if (p.y > 1.635 && p.y < 1.69 && p.z > 0.0) {
				col = vec3(0.02, 0.025, 0.035);
				glow = f_glow * 0.5;
				rough = 0.1;
			} else if (p.y > 1.72 && p.y < 1.765) {
				col = c_accent;                                           // headband
			}
		}
	}
	col *= mix(1.0, 0.72, v_joint);
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.35;
	EMISSION = c_accent * glow;
}
