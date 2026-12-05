// Ciel peint : dégradé, soleil, nuages en aplats (bruit posterisé), comme une illustration de BD.
shader_type sky;

uniform vec3 top_color : source_color = vec3(0.3, 0.5, 0.82);
uniform vec3 horizon_color : source_color = vec3(0.82, 0.86, 0.9);
uniform vec3 ground_color : source_color = vec3(0.55, 0.6, 0.62);
uniform vec3 cloud_light : source_color = vec3(0.98, 0.97, 0.95);
uniform vec3 cloud_shade : source_color = vec3(0.72, 0.76, 0.86);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int k = 0; k < 4; k++) {
		v += a * vnoise(p);
		p *= 2.1;
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 d = EYEDIR;
	vec3 col;
	if (d.y < 0.0) {
		col = mix(horizon_color, ground_color, smoothstep(0.0, 0.3, -d.y));
	} else {
		col = mix(horizon_color, top_color, pow(smoothstep(0.0, 0.7, d.y), 0.7));
		// nuages : projetés sur un plafond, en deux tons
		vec2 uv = d.xz / (d.y + 0.15) * 1.6;
		float c = fbm(uv + vec2(0.0, TIME * 0.004));
		float m = smoothstep(0.55, 0.6, c) * smoothstep(0.02, 0.2, d.y);
		vec3 cc = mix(cloud_shade, cloud_light, step(0.66, c));
		col = mix(col, cc, m);
	}
	// soleil
	float s = dot(d, LIGHT0_DIRECTION);
	col = mix(col, vec3(1.0, 0.97, 0.88), smoothstep(0.9985, 0.999, s));
	COLOR = col;
}
