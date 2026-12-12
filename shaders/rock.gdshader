// Granit du couloir, dans l'esprit de Cairn : une grille plane déplacée par la carte de hauteur (blocs et prises),
// colorée par la carte de couleur, rendue en cel shading à trois tons avec des ombres bleutées,
// des traits d'encre dans les ruptures de pente et sur les arêtes (courbure), un liseré clair sur les dessus (les prises se lisent)
// et des touches peintes à larges taches (style commun : style.gdshaderinc).
shader_type spatial;
render_mode specular_disabled;
#include "res://shaders/style.gdshaderinc"

uniform sampler2D height_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D color_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec2 origin;  // coin bas-gauche du couloir (m)
uniform vec2 extent;  // taille du couloir (m)
uniform vec2 texel;   // un pixel, en coordonnées de texture
uniform float cut_y = 1000.0;
uniform vec4 hole = vec4(0.0);  // (x0, y0, x1, y1) : laissé au maillage fin qui suit le grimpeur
varying vec3 wpos;

void vertex() {
	vec2 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xy;  // le maillage fin se déplace : on lit la carte au point du monde
	vec2 uv = (w - origin) / extent;
	VERTEX.z = textureLod(height_tex, uv, 0.0).r;
	UV = uv;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// anticrénelage : quand un pixel d'écran couvre plusieurs pixels de la carte, on mesure la pente et la
	// courbure à cette échelle (carte filtrée), et les traits trop fins pour l'écran s'effacent au lieu de scintiller
	float fp = max(fwidth(UV.x) / texel.x, fwidth(UV.y) / texel.y);
	vec2 tx = texel * max(1.0, fp);
	float hx1 = texture(height_tex, UV + vec2(tx.x, 0.0)).r;
	float hx0 = texture(height_tex, UV - vec2(tx.x, 0.0)).r;
	float hy1 = texture(height_tex, UV + vec2(0.0, tx.y)).r;
	float hy0 = texture(height_tex, UV - vec2(0.0, tx.y)).r;
	if (wpos.y > cut_y) discard;
	if (hole.z > hole.x && wpos.x > hole.x && wpos.x < hole.z && wpos.y > hole.y && wpos.y < hole.w) discard;
	vec2 step_m = tx * extent * 2.0;
	vec2 grad = vec2((hx1 - hx0) / step_m.x, (hy1 - hy0) / step_m.y);
	vec3 n = normalize(vec3(-grad, 1.0));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	vec3 c = texture(color_tex, UV).rgb;
	c *= 0.9 + 0.1 * st_paint(wpos.xy * vec2(0.5, 0.9));  // touches peintes
	// liseré clair sur les dessus (rebords, prises)
	c = mix(c, PAL_RIM, smoothstep(0.45, 0.7, n.y) * 0.45);
	// encre dans les ruptures de pente (sous les arêtes, joints), plus fine et estompée au loin
	float steep = length(grad);
	float ink = smoothstep(2.6, 4.2, steep) * (1.0 - smoothstep(6.0, 16.0, length(VERTEX)));
	// traits fins d'encre sur les arêtes et dans les creux (courbure de la roche), comme dans Cairn :
	// les rebords se lisent et la voie se devine
	float h0 = texture(height_tex, UV).r;
	vec2 t2 = step_m * 0.5;
	float lap = (hx1 + hx0 - 2.0 * h0) / (t2.x * t2.x) + (hy1 + hy0 - 2.0 * h0) / (t2.y * t2.y);
	// même mesure sur deux pixels : trait un peu plus épais, et les arêtes douces (petits rebords) se voient aussi
	float lap2 = (texture(height_tex, UV + vec2(tx.x * 2.0, 0.0)).r + texture(height_tex, UV - vec2(tx.x * 2.0, 0.0)).r
			- 2.0 * h0) / (4.0 * t2.x * t2.x) + (texture(height_tex, UV + vec2(0.0, tx.y * 2.0)).r
			+ texture(height_tex, UV - vec2(0.0, tx.y * 2.0)).r - 2.0 * h0) / (4.0 * t2.y * t2.y);
	float near = 1.0 - smoothstep(8.0, 24.0, length(VERTEX));
	float ridge = max(-lap, -lap2);  // arête qui avance : prise potentielle, trait plus marqué
	ink = max(ink, max(smoothstep(14.0, 32.0, abs(lap)), smoothstep(6.0, 14.0, ridge)) * near);
	ink *= 1.0 - smoothstep(1.5, 3.5, fp);  // trait plus fin qu'un pixel : estompé
	c = mix(c, PAL_INK, ink * 0.75);
	// granit plus chaud en bas, plus froid et clair en haut
	float alt = clamp(wpos.y / 30.0, 0.0, 1.0);
	c *= mix(vec3(1.04, 1.0, 0.94), vec3(0.98, 1.0, 1.05), alt);
	ALBEDO = c;
}

void light() {
	DIFFUSE_LIGHT += st_light(dot(NORMAL, LIGHT), ATTENUATION) * LIGHT_COLOR / PI;
}
