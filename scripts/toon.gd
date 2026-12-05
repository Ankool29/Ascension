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


## Terrain texturé (herbe, éboulis, roche selon COLOR et la pente) : sol, plateau, flancs, blocs.
static func terrain(moss := 0.0, outline := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/terrain.gdshader")
	m.set_shader_parameter("grass_tex", preload("res://textures/grass_diff.jpg"))
	m.set_shader_parameter("scree_tex", preload("res://textures/scree_diff.jpg"))
	m.set_shader_parameter("rock_tex", preload("res://textures/rock_diff.jpg"))
	m.set_shader_parameter("rock_nor", preload("res://textures/rock_nor.jpg"))
	m.set_shader_parameter("moss", moss)
	if outline > 0.0:
		var o := ShaderMaterial.new()
		o.shader = OUTLINE
		o.set_shader_parameter("width", outline)
		m.next_pass = o
	return m
