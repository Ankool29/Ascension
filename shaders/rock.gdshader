// Granit sculpté du couloir : une grille plane déplacée par la carte de hauteur (prises comprises),
// colorée par la carte de couleur (teintes, magnésie), avec des cristaux et un grain fin. Cel shading.
shader_type spatial;
render_mode specular_disabled;

uniform sampler2D height_tex : filter_linear, repeat_disable;
uniform sampler2D color_tex : source_color, filter_linear, repeat_disable;
uniform vec2 origin;  // coin bas-gauche du couloir (m)
uniform vec2 extent;  // taille du couloir (m)
uniform vec2 texel;   // un pixel, en coordonnées de texture
uniform float shade = 0.5;
varying vec3 wpos;

float hash(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

void vertex() {
	vec2 uv = (VERTEX.xy - origin) / extent;
	VERTEX.z = textureLod(height_tex, uv, 0.0).r;
	UV = uv;
	wpos = VERTEX;
}

void fragment() {
	// normale au pixel, tirée de la carte de hauteur : arêtes nettes
	float hx1 = texture(height_tex, UV + vec2(texel.x, 0.0)).r;
	float hx0 = texture(height_tex, UV - vec2(texel.x, 0.0)).r;
	float hy1 = texture(height_tex, UV + vec2(0.0, texel.y)).r;
	float hy0 = texture(height_tex, UV - vec2(0.0, texel.y)).r;
	vec2 step_m = texel * extent * 2.0;
	vec3 n = normalize(vec3(-(hx1 - hx0) / step_m.x, -(hy1 - hy0) / step_m.y, 1.0));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	vec3 c = texture(color_tex, UV).rgb;
	// cristaux du granit : biotite noire, quartz et feldspath clairs, un peu de rose
	// (estompés au loin pour ne pas fourmiller)
	float near = 1.0 - smoothstep(2.5, 7.0, length(VERTEX));
	float h = hash(floor(wpos * 90.0));
	if (h > 0.96) c *= mix(1.0, 0.55, near);
	else if (h < 0.03) c = mix(c, vec3(0.92, 0.91, 0.88), 0.35 * near);
	else if (h < 0.07) c *= mix(vec3(1.0), vec3(1.06, 0.97, 0.94), near);
	ALBEDO = c;
}

void light() {
	float nd = dot(NORMAL, LIGHT);
	float lit = smoothstep(0.0, 0.06, nd) * smoothstep(0.35, 0.5, ATTENUATION);
	DIFFUSE_LIGHT += mix(shade, 1.0, lit) * LIGHT_COLOR / PI;
}
