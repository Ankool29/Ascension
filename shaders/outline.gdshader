// Contour : le maillage est redessiné légèrement gonflé (en mètres, repère du monde), faces avant masquées.
shader_type spatial;
render_mode cull_front, unshaded, shadows_disabled, world_vertex_coords;

uniform vec4 color : source_color = vec4(0.1, 0.08, 0.07, 1.0);
uniform float width = 0.012;

void vertex() {
	VERTEX += normalize(NORMAL) * width;
}

void fragment() {
	ALBEDO = color.rgb;
}
