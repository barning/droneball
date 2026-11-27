shader_type spatial;
// Hexagonal drone launch pad top: dark rubber with an emissive hex ring and an "H"-style mark.
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec3 base_color : source_color = vec3(0.07, 0.075, 0.085);
uniform vec3 ring_color : source_color = vec3(0.45, 0.9, 1.0);
uniform float ring_energy = 3.0;
uniform float radius = 0.6;
uniform float pulse = 0.0;

varying vec3 lpos;
varying vec3 lnormal;

void vertex() {
	lpos = VERTEX;
	lnormal = NORMAL;
}

// Hexagon "radius" for a pointy-side hex aligned like CylinderMesh(radial_segments = 6).
float hexd(vec2 p) {
	p = abs(p);
	return max(p.y * 0.8660254 + p.x * 0.5, p.x);
}

float band(float d, float a, float b) {
	float fw = max(fwidth(d), 1e-4);
	return clamp((d - a) / fw + 0.5, 0.0, 1.0) * clamp((b - d) / fw + 0.5, 0.0, 1.0);
}

void fragment() {
	vec3 col = base_color;
	float em = 0.0;
	if (lnormal.y > 0.5) {
		vec2 p = lpos.xz;
		float h = hexd(vec2(p.y, p.x)) / radius;
		float ring = band(h, 0.80, 0.86);
		float inner = band(h, 0.62, 0.64);
		// Cross-hair mark.
		float cx = band(abs(p.x), -1.0, 0.012) * band(abs(p.y), 0.08, 0.28);
		float cz = band(abs(p.y), -1.0, 0.012) * band(abs(p.x), 0.08, 0.28);
		float dotc = band(length(p), -1.0, 0.035);
		float t = 0.75 + 0.25 * sin(TIME * 2.4);
		em = ring * t + inner * 0.35 + (cx + cz + dotc) * 0.7;
		col = mix(col, vec3(0.16), band(h, 0.86, 0.9));
	} else {
		// Side: subtle hazard stripes.
		float s = step(0.5, fract((lpos.x + lpos.z + lpos.y * 1.2) * 6.0));
		col = mix(vec3(0.05), vec3(0.75, 0.6, 0.1), s * 0.8);
	}
	ALBEDO = col;
	ROUGHNESS = 0.7;
	EMISSION = ring_color * em * (ring_energy + pulse * 6.0);
}
