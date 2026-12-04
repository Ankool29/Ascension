extends Node3D
## Scène : décor, paroi, grimpeur, caméra à la troisième personne, interface.

var wall: Wall
var climber: Climber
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


func _ready() -> void:
	_scenery()
	wall = Wall.new()
	add_child(wall)
	climber = Climber.new()
	climber.wall = wall
	add_child(climber)
	cam = Camera3D.new()
	cam.fov = 62.0
	cam.far = 400.0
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
	_focus = climber.focus_point()
	_reset_in = -1.0
	_time = 0.0


func _scenery() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.32, 0.52, 0.82)
	sm.sky_horizon_color = Color(0.8, 0.85, 0.9)
	sm.ground_horizon_color = Color(0.75, 0.78, 0.82)
	sm.ground_bottom_color = Color(0.35, 0.37, 0.36)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.68, 0.8)
	env.ambient_light_energy = 0.3
	env.ambient_light_sky_contribution = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, 32.0, 0.0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 35.0
	add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(160, 160)
	ground.mesh = pm
	ground.material_override = Toon.mat(Color(0.46, 0.52, 0.34))
	add_child(ground)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for k in 14:  # blocs au pied de la paroi
		var b := MeshInstance3D.new()
		var s := SphereMesh.new()
		s.radial_segments = 7
		s.rings = 4
		b.mesh = s
		var sz := rng.randf_range(0.4, 1.4)
		b.scale = Vector3(sz * rng.randf_range(1.0, 1.8), sz * 0.6, sz)
		b.position = Vector3(rng.randf_range(-9, 9), 0.0, rng.randf_range(1.5, 12.0))
		if absf(b.position.x) < 1.8 and b.position.z < 4.0:
			b.position.x += 3.5
		b.rotation.y = rng.randf() * TAU
		b.material_override = Toon.mat(Color(0.55, 0.54, 0.5), 0.02)
		add_child(b)
	for k in 10:  # sommets lointains
		var m := MeshInstance3D.new()
		var c := CylinderMesh.new()
		c.top_radius = 0.0
		c.bottom_radius = rng.randf_range(25, 45)
		c.height = rng.randf_range(35, 70)
		c.radial_segments = 6
		c.rings = 1
		m.mesh = c
		var side := -1.0 if k % 2 == 0 else 1.0
		m.position = Vector3(side * rng.randf_range(45, 110), c.height * 0.5 - 2.0, rng.randf_range(-80, 40))
		m.material_override = Toon.mat(Color(0.5, 0.55, 0.62))
		add_child(m)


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
	_say("Sommet atteint en %d:%02d !" % [int(_time) / 60, int(_time) % 60])
	_msg_t = 1000.0


func _chunk(pos: Vector3, n: Vector3) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = wall.rock_mesh
	mi.material_override = Toon.mat(Color(0.55, 0.42, 0.36))
	mi.position = pos
	add_child(mi)
	_chunks.append([mi, n * 1.2 + Vector3(0, 0.5, 0), 2.5])


func _process(delta: float) -> void:
	if not climber.falling and not climber.won:
		_time += delta
	var y := climber.focus_point().y
	if not climber.falling:
		_best = maxf(_best, y)
	_alt.text = "Altitude %.1f m / %d m\nRecord %.1f m" % [maxf(y - 1.0, 0.0), int(Wall.TOP), maxf(_best - 1.0, 0.0)]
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
	_study_k = move_toward(_study_k, 1.0 if studying and not climber.falling else 0.0, delta * 2.5)
	var k := smoothstep(0.0, 1.0, _study_k)
	var target := climber.focus_point()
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
	if pos.y < Wall.TOP and pos.x > Wall.X_MIN and pos.x < Wall.X_MAX:
		pos.z = maxf(pos.z, wall.depth(pos.x, maxf(pos.y, 0.0)) + 0.7)
	pos.y = maxf(pos.y, 0.3)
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
