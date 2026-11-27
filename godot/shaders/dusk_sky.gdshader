shader_type sky;
// Blue-hour dusk: deep indigo zenith, teal mid-sky, warm glow low on the horizon at the
// sunset azimuth, a moon at LIGHT0 and a static star field (no TIME => radiance stays cached).

uniform vec3 zenith_color : source_color = vec3(0.015, 0.025, 0.08);
uniform vec3 mid_color : source_color = vec3(0.05, 0.11, 0.24);
uniform vec3 horizon_color : source_color = vec3(0.16, 0.24, 0.38);
uniform vec3 glow_color : source_color = vec3(0.95, 0.42, 0.22);
uniform vec3 ground_color : source_color = vec3(0.012, 0.016, 0.022);
uniform vec3 sunset_dir = vec3(-0.2, 0.0, -1.0);
uniform float glow_strength = 0.9;
uniform float star_density = 0.0035;
uniform float star_brightness = 2.2;
uniform vec3 moon_color : source_color = vec3(1.0, 0.96, 0.88);
uniform float moon_size = 0.018;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float y = d.y;
	vec3 col;
	if (y >= 0.0) {
		float t = pow(y, 0.45);
		col = mix(horizon_color, mid_color, smoothstep(0.0, 0.35, t));
		col = mix(col, zenith_color, smoothstep(0.3, 1.0, t));
		vec3 sd = normalize(vec3(sunset_dir.x, 0.0, sunset_dir.z));
		float az = max(dot(normalize(vec3(d.x, 0.0, d.z)), sd), 0.0);
		float glow = pow(az, 3.0) * exp(-y * 9.0);
		col += glow_color * glow * glow_strength;
		col += glow_color * 0.12 * exp(-y * 25.0);

		if (!AT_CUBEMAP_PASS) {
			// Stars: one candidate per cell of a direction grid.
			vec3 g = d * 220.0;
			vec3 cell = floor(g);
			float h = hash13(cell);
			if (h < star_density * 60.0) {
				vec3 center = cell + 0.5 + (vec3(hash13(cell + 1.7), hash13(cell + 3.1), hash13(cell + 5.3)) - 0.5) * 0.6;
				float dist = length(g - center);
				float s = smoothstep(0.35, 0.0, dist) * (0.3 + 0.7 * hash13(cell + 9.1));
				col += vec3(0.85, 0.9, 1.0) * s * star_brightness * smoothstep(0.05, 0.35, y);
			}
		}
	} else {
		col = mix(horizon_color * 0.35, ground_color, smoothstep(0.0, 0.08, -y));
	}

	if (LIGHT0_ENABLED) {
		float md = dot(d, LIGHT0_DIRECTION);
		float ang = acos(clamp(md, -1.0, 1.0));
		float disk = smoothstep(moon_size, moon_size * 0.8, ang);
		col += moon_color * disk * 6.0;
		col += moon_color * 0.05 * exp(-ang * 12.0);
	}
	COLOR = col;
}
