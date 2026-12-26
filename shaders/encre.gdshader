// Traits d'encre des parois : un ruban par arête vive, tourné vers la caméra, plus fin à ses bouts (make_paroi.py).
// CUSTOM0 : direction de l'arête, épaisseur signée (de quel côté du trait est ce sommet).
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
#include "res://shaders/style.gdshaderinc"

uniform float width = 0.0038;  // demi-épaisseur d'un trait franc (m)

void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 to_cam = CAMERA_POSITION_WORLD - p;
	float dist = length(to_cam);
	float px = dist * 2.0 / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);  // taille d'un pixel à cet endroit
	float w = abs(CUSTOM0.w) * width;
	w = w < px * 0.1 ? 0.0 : max(w, px * 0.45);  // au loin, seules les arêtes franches restent
	vec3 side = cross(CUSTOM0.xyz, to_cam / dist);
	side /= max(length(side), 0.05);
	p += side * w * sign(CUSTOM0.w) + to_cam / dist * (0.006 + px);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(p, 1.0)).xyz;
}

void fragment() {
	ALBEDO = PAL_INK;
}
