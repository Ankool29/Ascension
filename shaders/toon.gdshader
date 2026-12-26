// Cel shading : deux tons nets (lumière, ombre) et ombres portées nettes.
// use_vertex_color : la couleur de sommet (ou d'instance de MultiMesh) multiplie l'albédo ;
// au-delà de 1, l'excédent brille (prises surlignées).
shader_type spatial;
render_mode specular_disabled;
#include "res://shaders/style.gdshaderinc"

uniform vec4 albedo : source_color = vec4(1.0);
uniform bool use_vertex_color = false;
uniform float shade = 0.5;  // part de lumière gardée dans l'ombre
varying vec4 vcol;

void vertex() {
	vcol = COLOR;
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
	ALBEDO = c;
}

void light() {
	// ombre bleutée commune ; shade < 0,5 : ombre plus profonde
	vec3 l = st_light(dot(NORMAL, LIGHT), ATTENUATION);
	DIFFUSE_LIGHT += mix(PAL_SHADOW * (shade / 0.5), vec3(1.0), (l - PAL_SHADOW) / (vec3(1.0) - PAL_SHADOW)) * LIGHT_COLOR / PI;
}
