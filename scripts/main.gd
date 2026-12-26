extends Node3D
## Scène : montagne, décor, paroi, grimpeur (marche ou escalade), caméra à la troisième personne, interface.

var wall: Wall
var mountain: Mountain
var climber: Climber
var walker: Walker
var walking := true
var _top_in := -1.0  # passage en marche après le sommet de la paroi
var cam: Camera3D
var sticks: Sticks
var yaw := 0.3
var pitch := -0.1
var dist := 4.3
var _focus := Vector3.ZERO
var _alt: Label
var _msg: Label
var _msg_t := 0.0
var _reset_in := -1.0
var _best := 0.0
var _time := 0.0
const STUDY_RANGE := 4.0  # distance maximale aux yeux pour repérer une prise friable (m)
var studying := false   # bouton œil tenu : on étudie la voie
var _study_off := 0.0   # hauteur regardée au-dessus du grimpeur (m)
var _study_yaw := 0.0  # rotation autour de la paroi pendant l'étude (rad)
var _study_k := 0.0     # 0 : caméra normale, 1 : caméra d'étude
var _seen := {}         # prise friable -> secondes passées sous le regard
var _chunks: Array = []  # [MeshInstance3D, vitesse, durée restante]
var editor: Editor
var editing := false
var _btn_restart: Button
var _btn_edit: Button


func _ready() -> void:
	wall = Wall.new()
	add_child(wall)
	mountain = Mountain.new()
	add_child(mountain)
	mountain.setup(wall)
	_scenery()
	climber = Climber.new()
	climber.wall = wall
	add_child(climber)
	walker = Walker.new()
	walker.mountain = mountain
	walker.wall = wall
	walker.climber = climber
	add_child(walker)
	cam = Camera3D.new()
	cam.fov = 62.0
	cam.far = 6000.0
	add_child(cam)
	cam.current = true
	_ui()
	climber.fell.connect(_on_fell)
	climber.note.connect(_say)
	climber.summit.connect(_on_summit)
	climber.hold_broken.connect(_chunk)
	_restart()


func _restart() -> void:
	wall.restore()
	climber.reset()
	_walk_at(Vector3(0.0, 0.0, 7.0), 0.0)
	_focus = walker.B


## Passage en marche : le grimpeur quitte la paroi (corde, repères et anneaux rangés).
func _walk_at(p: Vector3, a: float) -> void:
	walking = true
	_top_in = -1.0
	_reset_in = -1.0
	climber.set_process(false)
	for c in climber.get_children():
		c.visible = c == climber.look
	wall.set_lit({})
	walker.place(p, a)
	walker.set_process(true)
	pitch = 0.3  # en marche, la caméra regarde d'un peu plus haut
	dist = 5.0
	sticks.walking = true
	studying = false


func _start_climb() -> void:
	walking = false
	_time = 0.0
	walker.set_process(false)
	walker.move = Vector2.ZERO
	climber.reset(walker.pos.x)
	for c in climber.get_children():
		c.visible = true
	climber.set_process(true)
	sticks.walking = false
	sticks.climb_ok = false
	pitch = -0.1
	dist = 4.3
	_say("En paroi !")


func _scenery() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://shaders/sky.gdshader")
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.68, 0.8)
	env.ambient_light_energy = 0.3
	env.ambient_light_sky_contribution = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true  # lointain bleuté
	env.fog_light_color = Color(0.7, 0.77, 0.86)
	env.fog_density = 0.00015
	env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, 32.0, 0.0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 35.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS  # la falaise est redessinée par tranche
	sun.directional_shadow_split_1 = 0.22  # première tranche : le grimpeur (jusqu'à 8 m)
	add_child(sun)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for k in 60:  # blocs au pied de la paroi, dans l'alpage et sur le plateau
		var x := rng.randf_range(-60.0, 60.0) * (1.0 + k / 15.0)
		var z := rng.randf_range(1.5, 14.0) if k < 16 else rng.randf_range(-250.0, 120.0)
		if absf(x) < 2.5 and z < 9.0:
			x += 4.0
		if k >= 16 and z < 20.0 and z > mountain.zf(x) - 8.0 and Mountain.cliff(x) > 0.2:
			continue  # pas dans la paroi
		add_child(_boulder(Vector3(x, mountain.height(x, z), z), rng.randf_range(0.4, 1.5) * (1.0 + k / 30.0), rng))
	# montagnes lointaines : trois plans de crêtes, de plus en plus pâles et bleutés avec la distance
	var noise := FastNoiseLite.new()
	noise.seed = 3
	noise.frequency = 1.2
	var layers := [[2000.0, Vector2(250, 800), Color(0.5, 0.58, 0.68)], [3000.0, Vector2(500, 1300), Color(0.62, 0.7, 0.8)],
			[4200.0, Vector2(800, 1900), Color(0.74, 0.8, 0.88)]]
	for li in layers.size():
		add_child(_ridge(layers[li][0], layers[li][1], layers[li][2], noise, li))


## Bloc de granit : sphère bosselée et aplatie, posée (enfoncée d'un tiers), mousse sur le dessus.
func _boulder(pos: Vector3, size: float, rng: RandomNumberGenerator) -> MeshInstance3D:
	var sph := SphereMesh.new()
	sph.radial_segments = 14
	sph.rings = 8
	var arr := sph.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var nz := FastNoiseLite.new()
	nz.seed = rng.randi()
	nz.frequency = 1.6
	var stretch := Vector3(rng.randf_range(1.0, 1.7), rng.randf_range(0.5, 0.8), 1.0) * size
	for i in verts.size():
		var v := verts[i]
		var f := 1.0 + nz.get_noise_3dv(v) * 0.35
		v = v * f
		v.y = maxf(v.y, -0.2)  # base plate
		verts[i] = v * stretch
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = null
	arr[Mesh.ARRAY_TANGENT] = null
	var cols := PackedColorArray()
	cols.resize(verts.size())
	cols.fill(Color(0.0, 0.0, 1.0, 0.0))
	arr[Mesh.ARRAY_COLOR] = cols
	var st := SurfaceTool.new()
	st.create_from_arrays(arr)
	st.generate_normals()
	var b := MeshInstance3D.new()
	b.mesh = st.commit()
	b.position = pos + Vector3.UP * (0.1 * size)
	b.rotation.y = rng.randf() * TAU
	b.material_override = Toon.terrain(0.7, 0.02)
	return b


## Crête de montagnes en anneau autour de la paroi (aplat sans ombre, sommets enneigés au loin).
func _ridge(radius: float, hrange: Vector2, col: Color, noise: FastNoiseLite, layer: int) -> MeshInstance3D:
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var steps := 160
	var center := Vector3(0, -200, -600)
	for k in steps + 1:
		var a := TAU * k / steps
		var n := noise.get_noise_2d(cos(a) * 3.0 + layer * 10.0, sin(a) * 3.0) * 0.5 + 0.5
		var jag := absf(noise.get_noise_2d(a * 20.0, layer * 7.0)) * 0.25
		var h := lerpf(hrange.x, hrange.y, clampf(n + jag, 0.0, 1.0))
		var dir := Vector3(sin(a), 0.0, cos(a))
		verts.append(center + dir * radius + Vector3.DOWN * 5.0)
		verts.append(center + dir * radius + Vector3.UP * h)
		cols.append(col)
		var snow := layer > 0 and h > hrange.y * 0.75
		cols.append(Color(0.93, 0.95, 0.98) if snow else col.lightened(0.08))
		if k < steps:
			var b := k * 2
			idx.append_array([b, b + 1, b + 2, b + 1, b + 3, b + 2])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	sticks = Sticks.new()
	sticks.climber = climber
	layer.add_child(sticks)
	sticks.camera_drag.connect(func(rel: Vector2) -> void:
		yaw -= rel.x * 0.006
		pitch = clampf(pitch + rel.y * 0.004, -1.0, 1.1))
	sticks.camera_pinch.connect(func(f: float) -> void:
		dist = clampf(dist / f, 2.2, 10.0))
	sticks.walk_move.connect(func(v: Vector2) -> void: walker.move = v)
	sticks.climb_pressed.connect(_start_climb)
	sticks.study.connect(func(on: bool) -> void:
		studying = on
		_study_off = 0.0
		_study_yaw = 0.0
		_seen.clear())
	sticks.study_pan.connect(func(rel: Vector2) -> void:
		_study_off = clampf(_study_off - rel.y * 0.025, -6.0, 12.0)
		_study_yaw = clampf(_study_yaw - rel.x * 0.008, -1.35, 1.35))
	_alt = Label.new()
	_alt.position = Vector2(24, 40)
	_alt.add_theme_font_size_override("font_size", 30)
	_alt.add_theme_color_override("font_outline_color", Color.BLACK)
	_alt.add_theme_constant_override("outline_size", 8)
	layer.add_child(_alt)
	_msg = Label.new()
	_msg.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_msg.offset_top = 150
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_msg.add_theme_font_size_override("font_size", 42)
	_msg.add_theme_color_override("font_outline_color", Color.BLACK)
	_msg.add_theme_constant_override("outline_size", 10)
	layer.add_child(_msg)
	var btn := Button.new()
	btn.text = "Recommencer"
	btn.add_theme_font_size_override("font_size", 26)
	btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	btn.offset_left = -240
	btn.offset_top = 30
	btn.offset_right = -20
	btn.offset_bottom = 95
	btn.pressed.connect(_restart)
	layer.add_child(btn)
	_btn_restart = btn
	_btn_edit = Button.new()  # éditeur de paroi : au pied de la falaise ou en paroi
	_btn_edit.text = "Éditer"
	_btn_edit.add_theme_font_size_override("font_size", 26)
	_btn_edit.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_btn_edit.offset_left = -240
	_btn_edit.offset_top = 110
	_btn_edit.offset_right = -20
	_btn_edit.offset_bottom = 175
	_btn_edit.pressed.connect(_enter_editor)
	layer.add_child(_btn_edit)
	editor = Editor.new()
	editor.wall = wall
	editor.cam = cam
	layer.add_child(editor)
	editor.try_route.connect(func(x: float) -> void:
		_leave_editor()
		_walk_at(Vector3(x, 0.0, wall.base_depth(x, 0.5) + 1.5), 0.0)
		_start_climb())
	editor.leave.connect(func() -> void:
		_leave_editor()
		_walk_at(Vector3(editor.cx, 0.0, wall.base_depth(editor.cx, 0.5) + 3.0), 0.0))


func _enter_editor() -> void:
	editing = true
	var x := walker.pos.x if walking else climber.B.x
	var y := 3.0 if walking else climber.B.y
	climber.set_process(false)
	walker.set_process(false)
	walker.move = Vector2.ZERO
	sticks.visible = false
	sticks.set_process_input(false)
	_btn_restart.visible = false
	_btn_edit.visible = false
	editor.open(x, y)


func _leave_editor() -> void:
	editing = false
	editor.close()
	sticks.visible = true
	sticks.set_process_input(true)
	_btn_restart.visible = true


func _say(t: String) -> void:
	_msg.text = t
	_msg_t = 2.2


func _on_fell(h: float, caught: bool) -> void:
	if caught:
		_say("Chute !")
		return
	_say("Chute de %d m !" % roundi(h))
	_reset_in = 3.0


func _on_summit() -> void:
	_say("Haut de la paroi en %d:%02d !" % [int(_time) / 60, int(_time) % 60])
	_top_in = 2.5


func _chunk(pos: Vector3, n: Vector3) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = wall.rock_mesh
	mi.material_override = Toon.mat(Color(0.55, 0.42, 0.36))
	mi.position = pos
	add_child(mi)
	_chunks.append([mi, n * 1.2 + Vector3(0, 0.5, 0), 2.5])


func _process(delta: float) -> void:
	if editing:
		mountain.follow(Vector3(editor.cx, 0.0, wall.base_depth(editor.cx, 0.0)))
		_alt.text = ""
		return
	_btn_edit.visible = (walking and absf(walker.pos.x) < Wall.FX and walker.pos.y < 2.0 \
			and walker.pos.z < wall.base_depth(walker.pos.x, 0.5) + 12.0) or (not walking and not climber.falling)
	if walking:
		walker.cam_yaw = yaw
		sticks.climb_ok = walker.can_climb()
		mountain.follow(walker.pos)
		_alt.text = "Altitude %d m" % roundi(mountain.altitude(walker.pos.y))
	else:
		mountain.follow(climber.B)
		if not climber.falling and not climber.won:
			_time += delta
		var y := climber.focus_point().y
		if not climber.falling:
			_best = maxf(_best, y)
		_alt.text = "Paroi %.1f m / %d m\nRecord %.1f m" % [maxf(y - 1.0, 0.0), int(Wall.TOP), maxf(_best - 1.0, 0.0)]
	if _top_in > 0.0:
		_top_in -= delta
		if _top_in <= 0.0:
			var x := climber.B.x
			_walk_at(Vector3(x, 0.0, mountain.zf(x) - 5.0), 0.0)
	if _msg_t > 0.0:
		_msg_t -= delta
		_msg.modulate.a = clampf(_msg_t, 0.0, 1.0)
	if _reset_in > 0.0:
		_reset_in -= delta
		if _reset_in <= 0.0:
			_restart()
	for c in _chunks.duplicate():
		var mi: MeshInstance3D = c[0]
		c[1] += Vector3(0, -9.8, 0) * delta
		mi.position += c[1] * delta
		mi.rotate_x(delta * 6.0)
		c[2] -= delta
		if c[2] <= 0.0 or mi.position.y < 0.0:
			mi.queue_free()
			_chunks.erase(c)
	_update_camera(delta)


func _update_camera(delta: float) -> void:
	_study_k = move_toward(_study_k, 1.0 if studying and not climber.falling and not walking else 0.0, delta * 2.5)
	var k := smoothstep(0.0, 1.0, _study_k)
	var target: Vector3 = walker.B if walking else climber.focus_point()
	var d := dist
	var y := yaw
	var p := pitch
	if k > 0.0:  # recul face à la paroi, regard sur la voie au-dessus du grimpeur
		var sy := clampf(climber.B.y + 4.0 + _study_off, 2.0, Wall.TOP - 1.0)
		target = target.lerp(wall.surface(climber.B.x, sy), k)
		d = lerpf(dist, 9.0, k)
		y = lerp_angle(yaw, 0.12 + _study_yaw, k)  # de profil, on voit le dévers
		p = lerpf(pitch, -0.05, k)
	_focus = _focus.lerp(target, minf(1.0, 4.0 * delta))
	var dir := Vector3(sin(y) * cos(p), sin(p), cos(y) * cos(p))
	var pos := _focus + dir * d
	if pos.y < Wall.TOP and pos.x > -Wall.FLANK_X and pos.x < Wall.FLANK_X and pos.z > mountain.zf(pos.x) - 3.0:
		pos.z = maxf(pos.z, wall.depth(pos.x, maxf(pos.y, 0.0)) + 0.7)
	# le décalage vertical de l'image (v_offset) abaisse aussi le point de vue : on reste au-dessus du sol
	pos.y = maxf(pos.y, mountain.height(pos.x, pos.z) + 0.5 + d * 0.22 * (1.0 - k * 0.6))
	cam.v_offset = 0.0
	cam.look_at_from_position(pos, _focus, Vector3.UP)
	# le grimpeur se place dans le haut de l'écran, au-dessus des sticks
	cam.v_offset = -d * 0.22 * (1.0 - k * 0.6)
	if k > 0.9:
		_study(delta)


## Les prises friables regardées un moment depuis la caméra d'étude sont repérées,
## seulement si elles sont assez près des yeux du grimpeur pour juger la roche.
func _study(delta: float) -> void:
	var eyes := climber.B + climber.U * 0.47
	var found := 0
	for h in wall.holds_in(_focus, 3.5):  # là où le regard se porte
		if wall.hold_q[h] != Wall.FRIABLE or wall.hold_known[h]:
			continue
		if wall.hold_pos[h].distance_to(eyes) > STUDY_RANGE or not cam.is_position_in_frustum(wall.hold_pos[h]):
			continue
		_seen[h] = _seen.get(h, 0.0) + delta
		if _seen[h] > 0.8:
			wall.reveal(h)
			found += 1
	if found > 0:
		_say("Prise friable repérée" if found == 1 else "%d prises friables repérées" % found)
