// Granit du couloir, dans l'esprit de Cairn : une grille plane déplacée par la carte de hauteur (blocs et prises),
// colorée par la carte de couleur, rendue en cel shading à trois tons avec des ombres bleutées,
// des traits d'encre dans les ruptures de pente, un liseré clair sur les dessus (les prises se lisent)
// et une texture peinte à larges touches.
shader_type spatial;
render_mode specular_disabled;

uniform sampler2D height_tex : filter_linear, repeat_disable;
uniform sampler2D color_tex : source_color, filter_linear, repeat_disable;
uniform vec2 origin;  // coin bas-gauche du couloir (m)
uniform vec2 extent;  // taille du couloir (m)
uniform vec2 texel;   // un pixel, en coordonnées de texture
uniform vec3 shadow_tint = vec3(0.42, 0.47, 0.64);  // ombres bleutées
// matière photographiée (Poly Haven, CC0) : grain et relief fin de la roche, à deux échelles contre la répétition
uniform sampler2D rock_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_nor : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 rock_mean = vec3(0.557, 0.488, 0.396);
uniform float tex_scale = 0.45;    // répétitions par mètre
uniform float tex_strength = 0.85; // part du grain photographié dans la couleur
uniform float nor_strength = 0.8;
uniform float cut_y = 1000.0;  // rien au-dessus du plateau du sommet
varying vec3 wpos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	vec2 uv = (VERTEX.xy - origin) / extent;
	VERTEX.z = textureLod(height_tex, uv, 0.0).r;
	UV = uv;
	wpos = VERTEX;
}

void fragment() {
	float hx1 = texture(height_tex, UV + vec2(texel.x, 0.0)).r;
	float hx0 = texture(height_tex, UV - vec2(texel.x, 0.0)).r;
	float hy1 = texture(height_tex, UV + vec2(0.0, texel.y)).r;
	float hy0 = texture(height_tex, UV - vec2(0.0, texel.y)).r;
	if (wpos.y > cut_y) discard;
	vec2 step_m = texel * extent * 2.0;
	vec2 grad = vec2((hx1 - hx0) / step_m.x, (hy1 - hy0) / step_m.y);
	vec3 n = normalize(vec3(-grad, 1.0));
	// relief fin de la photo, posé sur la forme des blocs
	vec2 tuv = wpos.xy * tex_scale;
	vec2 tuv2 = wpos.xy * tex_scale * 0.37 + vec2(0.31, 0.67);
	vec3 nm = mix(texture(rock_nor, tuv).rgb, texture(rock_nor, tuv2).rgb, 0.35) * 2.0 - 1.0;
	nm.xy *= nor_strength;
	vec3 t = normalize(vec3(1.0, 0.0, 0.0) - n * n.x);
	vec3 bt = cross(n, t);
	vec3 nd = normalize(t * nm.x + bt * nm.y + n * max(nm.z, 0.2));
	NORMAL = normalize((VIEW_MATRIX * vec4(nd, 0.0)).xyz);
	vec3 c = texture(color_tex, UV).rgb;
	// grain de la roche : rapport à la teinte moyenne de la photo, à moitié désaturé pour garder notre granit
	vec3 tx = mix(texture(rock_tex, tuv).rgb, texture(rock_tex, tuv2).rgb, 0.35) / rock_mean;
	float tl = dot(tx, vec3(0.333));
	c *= mix(vec3(1.0), mix(vec3(tl), tx, 0.35), tex_strength);
	// touches de peinture : deux échelles de bruit, posterisées
	float b = vnoise(wpos.xy * vec2(1.2, 2.5));
	c *= 0.94 + 0.06 * floor(b * 3.0 + 0.5) / 1.5;
	// liseré clair sur les dessus (rebords, prises)
	c = mix(c, vec3(0.86, 0.82, 0.74), smoothstep(0.45, 0.7, n.y) * 0.45);
	// encre dans les ruptures de pente (sous les arêtes, joints), plus fine et estompée au loin
	float steep = length(grad);
	float ink = smoothstep(2.6, 4.2, steep) * (1.0 - smoothstep(6.0, 16.0, length(VERTEX)));
	c *= mix(1.0, 0.4, ink);
	// granit plus chaud en bas, plus froid et clair en haut
	float alt = clamp(wpos.y / 30.0, 0.0, 1.0);
	c *= mix(vec3(1.04, 1.0, 0.94), vec3(0.98, 1.0, 1.05), alt);
	ALBEDO = c;
}

void light() {
	float nd = dot(NORMAL, LIGHT);
	float sh = smoothstep(0.35, 0.5, ATTENUATION);
	// trois tons : plein soleil, demi-teinte, ombre bleutée
	float lit = (step(0.0, nd) * 0.55 + step(0.45, nd) * 0.45) * sh;
	DIFFUSE_LIGHT += mix(shadow_tint, vec3(1.0), lit) * LIGHT_COLOR / PI;
}
