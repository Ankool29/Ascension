// Style unique du jeu (façon Cairn) : palette, touches peintes, encre, lumière à trois tons et ombres bleues.
// Inclus par rock, terrain, toon et body : tout ce qui change le rendu se règle ici.
// Couleurs écrites en sRGB (comme dans un logiciel de dessin), converties en linéaire pour le rendu.

#define PAL_ROCK (pow(vec3(0.56, 0.545, 0.51), vec3(2.2)))    // granit gris chaud
#define PAL_ROCK_DARK (pow(vec3(0.41, 0.4, 0.4), vec3(2.2)))  // coulures, joints
#define PAL_RIM (pow(vec3(0.86, 0.83, 0.76), vec3(2.2)))      // dessus des rebords au soleil
#define PAL_INK (pow(vec3(0.16, 0.15, 0.17), vec3(2.2)))
#define PAL_GRASS (pow(vec3(0.45, 0.53, 0.3), vec3(2.2)))
#define PAL_GRASS_DARK (pow(vec3(0.33, 0.43, 0.27), vec3(2.2)))
#define PAL_SCREE (pow(vec3(0.6, 0.58, 0.54), vec3(2.2)))
#define PAL_SNOW (pow(vec3(0.95, 0.95, 0.96), vec3(2.2)))
#define PAL_SHADOW (pow(vec3(0.42, 0.47, 0.64), vec3(2.2)))   // ombre bleutée (multiplie la couleur)

float st_hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

float st_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(st_hash(i), st_hash(i + vec2(1, 0)), f.x), mix(st_hash(i + vec2(0, 1)), st_hash(i + vec2(1, 1)), f.x), f.y);
}

// Touches peintes : bruit à larges taches, ramené à quelques valeurs (pas de grain photographique).
float st_paint(vec2 p) {
	float n = st_noise(p) * 0.65 + st_noise(p * 2.7 + 13.1) * 0.35;
	return floor(n * 4.0) / 3.0;
}

// Distance au bord de la cellule de Voronoï la plus proche (blocs et cailloux dessinés).
float st_cells(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = vec2(st_hash(i + g), st_hash(i + g + 7.3)) * 0.8 + 0.1;
			float d = length(g + o - f);
			if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
		}
	}
	return d2 - d1;
}

// Lumière : plein soleil, demi-teinte, ombre bleutée ; ombres portées nettes.
vec3 st_light(float nd, float att) {
	float sh = smoothstep(0.35, 0.5, att);
	float lit = (smoothstep(-0.02, 0.04, nd) * 0.6 + smoothstep(0.4, 0.46, nd) * 0.4) * sh;
	return mix(PAL_SHADOW, vec3(1.0), lit);
}
