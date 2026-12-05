// Cel shading : deux tons nets (lumière, ombre) et ombres portées nettes.
// use_vertex_color : la couleur de sommet (ou d'instance de MultiMesh) multiplie l'albédo ;
// au-delà de 1, l'excédent brille (prises surlignées).
shader_type spatial;
render_mode specular_disabled;
#include "res://shaders/style.gdshaderinc"

uniform vec4 albedo : source_color = vec4(1.0);
uniform bool use_vertex_color = false;
uniform float shade = 0.5;  // part de lumière gardée dans l'ombre
// Prises (MultiMesh) : INSTANCE_CUSTOM.r = fissure d'écaille repérée, .g = magnésie.
uniform bool use_custom = false;
varying vec4 vcol;
varying vec4 custom;
varying vec3 lpos;
varying vec3 lnrm;

void vertex() {
	vcol = COLOR;
	lpos = VERTEX;
	lnrm = NORMAL;
	custom = use_custom ? INSTANCE_CUSTOM : vec4(0.0);
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	// couleurs de sommet et d'instance données en sRGB, comme les couleurs de l'éditeur
	vcol.rgb = pow(max(vcol.rgb, vec3(0.0)), vec3(2.2));
#endif
}

void fragment() {
	vec3 c = albedo.rgb;
	if (use_vertex_color) {
		c *= min(vcol.rgb, vec3(1.0));
		EMISSION = max(vcol.rgb - vec3(1.0), vec3(0.0)) * 1.5;
	}
	if (use_custom) {
		if (custom.r > 0.5) {  // fissure en travers de l'écaille
			float line = abs(lpos.y + 0.06 + 0.015 * sin(lpos.x * 70.0));
			if (line < 0.007) c *= 0.2;
		}
		if (custom.g > 0.5 && lnrm.y > 0.2) {  // magnésie sur les dessus
			vec3 cell = floor(lpos * 110.0);
			float h = fract(sin(dot(cell, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
			if (h > 0.3) c = mix(c, vec3(0.95), 0.85);
		}
	}
	ALBEDO = c;
}

void light() {
	// ombre bleutée commune ; shade < 0,5 : ombre plus profonde
	vec3 l = st_light(dot(NORMAL, LIGHT), ATTENUATION);
	DIFFUSE_LIGHT += mix(PAL_SHADOW * (shade / 0.5), vec3(1.0), (l - PAL_SHADOW) / (vec3(1.0) - PAL_SHADOW)) * LIGHT_COLOR / PI;
}
