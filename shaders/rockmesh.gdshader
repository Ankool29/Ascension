// Rochers modulaires (façon Cairn) : pas d'UV, couleurs projetées dans le monde (biplanaire) en trois couches :
// granit peint, coulures sombres sous les reliefs, lichen sur les faces tournées vers le ciel ; herbe sur les dessus.
// Cel shading commun (style.gdshaderinc) ; le contour d'encre est une coque inversée (outline.gdshader).
shader_type spatial;
render_mode specular_disabled;
#include "res://shaders/style.gdshaderinc"

uniform float tint = 0.0;       // nuance du rocher (−1 à 1)
uniform float lichen = 0.35;
uniform float grass = 0.5;
// traces laissées sur la roche (magnésie, écailles repérées) : carte grise (0,5 = rien) multipliée à la couleur,
// en tuiles de 256 texels (Wall._build_marks)
uniform sampler2DArray marks_tex : filter_linear_mipmap, repeat_disable;
uniform vec2 marks_origin = vec2(-30.0, -1.0);
uniform float marks_step = 0.025;
uniform ivec2 marks_size = ivec2(0);

varying vec3 wpos;
varying vec3 wnrm;
varying vec3 edge;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	edge = CUSTOM0.rgb;
}

// biplanaire : les deux plans les plus face à la normale
float bip(vec3 p, vec3 n, float f) {
	vec3 a = abs(n);
	vec2 p1 = a.z > a.x ? p.xy : p.zy;
	vec2 p2 = a.y > min(a.x, a.z) ? p.xz : (a.z > a.x ? p.zy : p.xy);
	float w1 = max(a.z, a.x);
	float w2 = a.y;
	return (st_paint(p1 * f) * w1 + st_paint(p2 * f) * w2) / (w1 + w2);
}

void fragment() {
	vec3 n = normalize(wnrm);
	vec3 c = PAL_ROCK * (0.84 + 0.06 * (tint + edge.b * 2.0 - 1.0) + 0.14 * bip(wpos, n, 0.6) + 0.08 * bip(wpos, n, 3.0));
	// coulures sombres : bandes verticales irrégulières, plus fortes sous les surplombs (face vers le bas)
	float streak = smoothstep(0.55, 0.8, st_noise(vec2(wpos.x * 2.2 + wpos.z * 1.3, wpos.y * 0.15)));
	c = mix(c, PAL_ROCK_DARK, streak * 0.35 + smoothstep(-0.2, -0.7, n.y) * 0.25);
	// lichen en taches sur les faces vers le haut
	float lp = st_noise(wpos.xy * 1.7 + wpos.z) * smoothstep(-0.1, 0.5, n.y);
	vec3 lc = mix(vec3(0.62, 0.66, 0.46), vec3(0.74, 0.6, 0.42), st_noise(wpos.yx * 0.7));
	c = mix(c, pow(lc, vec3(2.2)), smoothstep(0.62, 0.7, lp) * lichen);
	// liseré clair des dessus, herbe sur les replats
	c = mix(c, PAL_RIM, smoothstep(0.55, 0.8, n.y) * 0.35);
	// herbe : seulement sur les vrais replats, par touffes
	c = mix(c, PAL_GRASS, smoothstep(0.88, 0.96, n.y) * step(0.55, st_noise(wpos.xz * 1.3)) * grass);
	// tons par facette : chaque plan de taille garde sa nuance (lecture des volumes)
	c *= 0.9 + 0.2 * st_hash(floor(n.xy * 3.0 + n.z * 7.0));
	// creux et fissures sombres, encre sur les arêtes vives (couleurs de sommet du générateur)
	c = mix(c, PAL_ROCK_DARK * 0.6, smoothstep(0.5, 1.0, edge.g) * 0.5);
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	float ink = smoothstep(0.35, 0.75, edge.r) * (1.0 - smoothstep(8.0, 30.0, dist));
	c = mix(c, PAL_INK, ink * 0.9);
	vec2 mt = (wpos.xy - marks_origin) / marks_step + 0.5;
	vec2 mdx = dFdx(mt) / 256.0;
	vec2 mdy = dFdy(mt) / 256.0;
	if (all(greaterThan(mt, vec2(0.0))) && all(lessThan(mt, vec2(marks_size)))) {
		vec2 tile = floor(mt / 256.0);
		float layer = tile.y * ceil(float(marks_size.x) / 256.0) + tile.x;
		c *= textureGrad(marks_tex, vec3(mt / 256.0 - tile, layer), mdx, mdy).rgb / 0.502;
	}
	ALBEDO = c;
}

void light() {
	DIFFUSE_LIGHT += st_light(dot(NORMAL, LIGHT), ATTENUATION) * LIGHT_COLOR / PI;
}
