// Terrain (sol, montagne, flancs de la paroi, blocs), dans le style commun (style.gdshaderinc) :
// herbe en larges taches, éboulis en cailloux dessinés, roche en blocs cernés d'encre avec coulures, neige.
// COLOR : r = herbe, g = éboulis, b = roche, a = neige ; la roche gagne aussi sur les pentes raides, la mousse sur
// les dessus (blocs).
shader_type spatial;
render_mode specular_disabled;
#include "res://shaders/style.gdshaderinc"

uniform float steep = 1.0;  // la roche prend les pentes raides
uniform float moss = 0.0;   // herbe sur les dessus (blocs)
uniform vec4 hole = vec4(0.0);
uniform bool painted = false;  // COLOR = couleur du granit (paroi hors couloir), rendu comme rock.gdshader  // (x0, z0, x1, z1) : rectangle laissé aux tuiles fines

varying vec3 wpos;
varying vec3 wnrm;
varying vec3 w;
varying float snow;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	w = COLOR.rgb;
	snow = COLOR.a;
}

void fragment() {
	if (hole.z > hole.x && wpos.x > hole.x && wpos.x < hole.z && wpos.z > hole.y && wpos.z < hole.w) discard;
	vec3 n = normalize(wnrm);
	if (painted) {  // même rendu que le couloir : touches peintes, liseré des dessus, granit selon l'altitude
		vec3 c = pow(max(w, vec3(0.0)), vec3(2.2));
		c *= 0.9 + 0.1 * st_paint(wpos.xy * vec2(0.5, 0.9));
		c = mix(c, PAL_RIM, smoothstep(0.45, 0.7, n.y) * 0.45);
		float alt = clamp(wpos.y / 30.0, 0.0, 1.0);
		ALBEDO = c * mix(vec3(1.04, 1.0, 0.94), vec3(0.98, 1.0, 1.05), alt);
	} else {
	vec3 ww = max(w, vec3(0.0));
	ww.b = max(ww.b, steep * smoothstep(0.75, 0.5, n.y));
	ww.r = max(ww.r, moss * smoothstep(0.65, 0.9, n.y));
	ww /= max(ww.r + ww.g + ww.b, 0.001);
	float near = 1.0 - smoothstep(30.0, 90.0, length(wpos - CAMERA_POSITION_WORLD));  // détail dessiné de près
	// herbe : deux verts en larges taches
	vec3 g = mix(PAL_GRASS_DARK, PAL_GRASS, st_paint(wpos.xz * 0.05));
	g *= 1.0 - 0.07 * step(0.72, st_noise(wpos.xz * vec2(6.0, 1.5))) * near;  // touffes
	// éboulis : gravier clair semé de cailloux sombres et clairs
	vec3 s = PAL_SCREE * (0.92 + 0.08 * st_paint(wpos.xz * 0.4));
	s = mix(s, PAL_ROCK_DARK, step(0.74, st_noise(wpos.xz * 10.0)) * 0.55 * near);
	s = mix(s, PAL_RIM, step(0.78, st_noise(wpos.xz * 14.0 + 3.7)) * 0.45 * near);
	// roche : projection sur le plan le plus face à la normale, blocs cernés d'encre, coulures sombres
	vec2 rp = abs(n.y) > 0.75 ? wpos.xz : (abs(n.x) > abs(n.z) ? wpos.zy : wpos.xy);
	vec3 r = PAL_ROCK * (0.9 + 0.1 * st_paint(rp * 0.3));
	float streak = smoothstep(0.62, 0.75, st_noise(vec2(rp.x * 1.3, rp.y * 0.06)));
	r = mix(r, PAL_ROCK_DARK, streak * 0.45);
	r = mix(r, PAL_RIM, smoothstep(0.45, 0.7, n.y) * 0.35 * ww.b);
	float edge = st_cells(rp * vec2(0.45, 0.8));
	r = mix(r, PAL_INK, (1.0 - smoothstep(0.02, 0.05, edge)) * near * 0.6);
	vec3 c = g * ww.r + s * ww.g + r * ww.b;
	ALBEDO = mix(c, PAL_SNOW, clamp(snow, 0.0, 1.0));
	}
}

void light() {
	DIFFUSE_LIGHT += st_light(dot(NORMAL, LIGHT), ATTENUATION) * LIGHT_COLOR / PI;
}
