class_name Toon
## Matériaux cel shading partagés (avec ou sans contour), terrain texturé.

const TOON := preload("res://shaders/toon.gdshader")
const OUTLINE := preload("res://shaders/outline.gdshader")


static func mat(color: Color, outline := 0.0, vertex_color := false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = TOON
	m.set_shader_parameter("albedo", color)
	m.set_shader_parameter("use_vertex_color", vertex_color)
	if outline > 0.0:
		var o := ShaderMaterial.new()
		o.shader = OUTLINE
		o.set_shader_parameter("width", outline)
		m.next_pass = o
	return m


## Terrain dessiné (herbe, éboulis, roche, neige selon COLOR et la pente) : sol, plateau, flancs, blocs.
## painted : COLOR est la couleur du granit (paroi hors couloir), pas des poids.
static func terrain(moss := 0.0, outline := 0.0, painted := false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/terrain.gdshader")
	m.set_shader_parameter("moss", moss)
	m.set_shader_parameter("painted", painted)
	if outline > 0.0:
		var o := ShaderMaterial.new()
		o.shader = OUTLINE
		o.set_shader_parameter("width", outline)
		m.next_pass = o
	return m
