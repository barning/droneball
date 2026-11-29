shader_type spatial;
// Flags and windsocks. The mesh hangs off a pole at x = 0 and extends along +x (the node is
// yawed so +x points downwind). Calm: the cloth droops down the pole; windy: it streams out
// and ripples faster. A windsock (stripes > 0) also deflates when calm.
render_mode cull_disabled, diffuse_lambert_wrap, specular_schlick_ggx;

uniform float wind = 0.3;           // 0..1 normalised wind strength
uniform float gust = 0.0;           // 0..1
instance uniform float cloth_length = 1.2;
instance uniform vec4 color_a : source_color = vec4(1.0);
instance uniform vec4 color_b : source_color = vec4(1.0);
instance uniform float stripes = 0.0;  // > 0: windsock with this many bands
instance uniform float seed = 0.0;

varying float v_u;
varying float v_v;

void vertex() {
	float L = max(cloth_length, 0.01);
	float x = max(VERTEX.x, 0.0);
	float s = clamp(x / L, 0.0, 1.0);
	float w = clamp(wind + 0.35 * gust, 0.0, 1.0);
	float t = TIME * (2.2 + 7.0 * w) + seed * 13.0;
	vec3 v = VERTEX;
	if (stripes > 0.0) {
		// windsock: radius shrinks toward the tail when the wind is weak
		float infl = mix(0.45, 1.0, smoothstep(0.1, 0.8, w));
		v.yz *= mix(1.0, infl, s);
	}
	// progressive droop: angle below horizontal grows along the length
	float droop = mix(1.35, 0.06, smoothstep(0.0, 0.85, w)) * (0.35 + 0.65 * s);
	float r = x;
	v.x = r * cos(droop);
	v.y = v.y - r * sin(droop);
	// travelling ripple
	float amp = (0.025 + 0.06 * w + 0.05 * gust) * s * L;
	v.z += sin(s * 7.0 - t) * amp;
	v.y += sin(s * 9.0 - t * 1.3 + VERTEX.y * 3.0) * 0.018 * s * w * L;
	VERTEX = v;
	v_u = s;
	v_v = UV.y;
}

void fragment() {
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	NORMAL = FRONT_FACING ? n : -n;
	vec3 c;
	if (stripes > 0.0) {
		c = mod(floor(v_u * stripes), 2.0) < 0.5 ? color_a.rgb : color_b.rgb;
	} else {
		// flag: hoist band in color_b, field in color_a, a thin diagonal stripe
		float band = step(v_u, 0.18);
		float diag = smoothstep(0.06, 0.0, abs((v_u - 0.18) * 1.2 - (1.0 - v_v) * 0.9 + 0.1));
		c = mix(color_a.rgb, color_b.rgb, max(band, diag * step(0.18, v_u)));
	}
	ALBEDO = c;
	ROUGHNESS = 0.8;
	BACKLIGHT = c * 0.35;
}
