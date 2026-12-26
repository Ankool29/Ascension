// Roche des parois (étape 19) : granit peint projeté dans le monde, ombre douce dans les creux.
// CUSTOM0 : r = creux (ombre douce), g = prise sculptée, b = nuance du rocher.
// Les traits d'encre sont un maillage à part (encre.gdshader).
shader_type spatial;
render_mode specular_disabled;
#include "res://shaders/style.gdshaderinc"

// traces laissées sur la roche (magnésie, écailles repérées) : carte grise (0,5 = rien) multipliée à la couleur,
// en tuiles de 256 texels (Wall._build_marks)
uniform sampler2DArray marks_tex : filter_linear_mipmap, repeat_disable;
uniform vec2 marks_origin = vec2(-30.0, -1.0);
uniform float marks_step = 0.025;
uniform ivec2 marks_size = ivec2(0);

varying vec3 wpos;
varying vec3 wnrm;
varying vec3 info;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	info = CUSTOM0.rgb;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = normalize(wnrm);
	vec2 q = abs(n.y) > 0.7 ? wpos.xz : (abs(n.x) > abs(n.z) ? wpos.zy : wpos.xy);
	vec3 c = PAL_ROCK * (0.84 + 0.1 * info.b + 0.12 * st_paint(q * 0.55) + 0.06 * st_paint(q * 3.0));
	c *= 0.93 + 0.14 * st_hash(floor(n.xy * 3.0 + n.z * 7.0));  // chaque facette a sa nuance
	// coulures sombres, lichen sur ce qui regarde le ciel, dessus clairs
	float streak = smoothstep(0.55, 0.8, st_noise(vec2(wpos.x * 1.7 + wpos.z * 1.1, wpos.y * 0.13)));
	c = mix(c, PAL_ROCK_DARK, streak * 0.3 + smoothstep(-0.15, -0.6, n.y) * 0.3);
	float lp = st_noise(wpos.xy * 1.7 + wpos.z) * smoothstep(-0.05, 0.4, n.y);
	c = mix(c, pow(mix(vec3(0.62, 0.66, 0.46), vec3(0.74, 0.6, 0.42), st_noise(wpos.yx * 0.7)), vec3(2.2)), smoothstep(0.6, 0.66, lp) * 0.35);
	c = mix(c, PAL_RIM, smoothstep(0.45, 0.7, n.y) * 0.5);
	c = mix(c, PAL_GRASS, smoothstep(0.86, 0.94, n.y) * step(0.5, st_noise(wpos.xz * 1.6)) * (1.0 - info.g) * 0.8);
	c = mix(c, PAL_RIM, info.g * 0.12);  // prise : roche un peu plus claire, polie
	c = mix(c, PAL_ROCK_DARK * 0.55, smoothstep(0.12, 0.75, info.r) * 0.75);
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
