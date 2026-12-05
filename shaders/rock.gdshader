// Granit du couloir, dans l'esprit de Cairn : une grille plane déplacée par la carte de hauteur (blocs et prises),
// colorée par la carte de couleur, rendue en cel shading à trois tons avec des ombres bleutées,
// des traits d'encre dans les ruptures de pente, un liseré clair sur les dessus (les prises se lisent)
// et des touches peintes à larges taches (style commun : style.gdshaderinc).
shader_type spatial;
render_mode specular_disabled;
#include "res://shaders/style.gdshaderinc"

uniform sampler2D height_tex : filter_linear, repeat_disable;
uniform sampler2D color_tex : source_color, filter_linear, repeat_disable;
uniform vec2 origin;  // coin bas-gauche du couloir (m)
uniform vec2 extent;  // taille du couloir (m)
uniform vec2 texel;   // un pixel, en coordonnées de texture
uniform float cut_y = 1000.0;
uniform float edge_fade = 0.0;  // fenêtre sculptée : bords fondus (tramés) dans la paroi derrière  // rien au-dessus du plateau du sommet
varying vec3 wpos;

void vertex() {
	vec2 uv = (VERTEX.xy - origin) / extent;
	VERTEX.z = textureLod(height_tex, uv, 0.0).r;
	UV = uv;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float hx1 = texture(height_tex, UV + vec2(texel.x, 0.0)).r;
	float hx0 = texture(height_tex, UV - vec2(texel.x, 0.0)).r;
	float hy1 = texture(height_tex, UV + vec2(0.0, texel.y)).r;
	float hy0 = texture(height_tex, UV - vec2(0.0, texel.y)).r;
	if (wpos.y > cut_y) discard;
	if (edge_fade > 0.0) {
		float lx = min(UV.x, 1.0 - UV.x) * extent.x;
		if (smoothstep(0.0, edge_fade, lx) < st_hash(floor(FRAGCOORD.xy))) discard;
	}
	vec2 step_m = texel * extent * 2.0;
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
	c = mix(c, PAL_INK, ink * 0.65);
	// granit plus chaud en bas, plus froid et clair en haut
	float alt = clamp(wpos.y / 30.0, 0.0, 1.0);
	c *= mix(vec3(1.04, 1.0, 0.94), vec3(0.98, 1.0, 1.05), alt);
	ALBEDO = c;
}

void light() {
	DIFFUSE_LIGHT += st_light(dot(NORMAL, LIGHT), ATTENUATION) * LIGHT_COLOR / PI;
}
