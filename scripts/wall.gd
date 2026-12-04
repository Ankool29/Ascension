class_name Wall
extends Node3D
## Paroi de 30 m en roche naturelle : une surface (profondeur z selon x et y, le grimpeur est du côté des z positifs)
## striée de strates, et des prises qui sont des reliefs de la roche (bacs, rebords, trous, réglettes, pincées, écailles).
## Sections : départ couché, vertical, dalle, dévers, fissure, sortie.

const TOP := 30.0
const X_MIN := -8.0
const X_MAX := 8.0
const STEP := 0.2     # maille de la surface en largeur
const STEP_Y := 0.08  # en hauteur (assez fine pour dessiner les rebords de strates)
const STRATA := 1.5   # épaisseur des strates (m)
const CELL := 0.5  # grille de recherche des prises

enum { BONNE, MOYENNE, FRIABLE, BAC }
const GRIP := [1.0, 0.72, 0.85, 2.2]  # une prise moyenne fatigue comme si elle portait 1/0,72 du poids ; un bac repose
## Teinte légère par qualité, appliquée à la couleur de la roche : bonne et bac un peu plus clairs, moyenne plus sombre ;
## une friable ressemble à une bonne prise tant qu'on ne l'a pas repérée.
const Q_TINT := [1.16, 0.88, 1.16, 1.2]
const FRIABLE_SEEN := Color(1.08, 0.78, 0.68)  # roche plus rousse : écaille repérée
## Formes des prises (reliefs de la roche).
enum { S_BAC, S_REBORD, S_TROU, S_REGLETTE, S_PINCEE, S_ECAILLE }
## Vires : petites terrasses où l'on se tient debout (x du centre, hauteur du dessus, largeur).
const LEDGES := [Vector3(0.2, 11.7, 3.0), Vector3(-0.3, 21.8, 2.6)]

const PROF_Y0 := -3.0
const PROF_STEP := 0.1

var noise := FastNoiseLite.new()
var rock_mesh: ArrayMesh  # éclat de roche qui tombe quand une écaille cède
var hold_mat: ShaderMaterial

var hold_pos := PackedVector3Array()
var hold_n := PackedVector3Array()
var hold_q := PackedInt32Array()
var hold_alive: Array[bool] = []
var hold_known: Array[bool] = []  # friable repérée en étudiant la voie (le reste d'un essai à l'autre)
var hold_chalk: Array[bool] = []  # magnésie laissée par une main (le reste d'un essai à l'autre)
var hold_shape := PackedInt32Array()
var _inst := PackedInt32Array()  # index de la prise dans le MultiMesh de sa forme
var hold_stress := PackedFloat32Array()  # secondes passées sous charge (prises friables)
var hold_break := PackedFloat32Array()   # charge tenue avant de céder
var _size := PackedFloat32Array()
var _rot := PackedFloat32Array()
var _grid := {}
var _prof := PackedFloat32Array()
var _mms: Array[MultiMesh] = []
var _lit := {}
var ledge_front := PackedFloat32Array()  # z du bord avant de chaque vire


func _ready() -> void:
	noise.seed = 7
	noise.frequency = 0.45
	noise.fractal_octaves = 3
	_build_profile()
	_build_mesh()
	hold_mat = Toon.mat(Color.WHITE, 0.0, true)
	hold_mat.set_shader_parameter("use_custom", true)
	_gen_holds()
	_build_holds()


# --- Forme de la paroi ---

## Inclinaison en degrés : positive = dévers (le haut vient vers le grimpeur), négative = dalle.
static func angle_at(y: float) -> float:
	if y < 6.0:
		return -8.0
	if y < 12.0:
		return 0.0
	if y < 17.0:
		return -22.0
	if y < 22.0:
		return 18.0
	if y < 27.0:
		return 2.0
	return 6.0


func _build_profile() -> void:
	var n := int((TOP + 6.0) / PROF_STEP)
	var raw := PackedFloat32Array()
	raw.resize(n)
	var d := 0.0
	for i in n:
		raw[i] = d
		d += tan(deg_to_rad(angle_at(PROF_Y0 + i * PROF_STEP))) * PROF_STEP
	_prof.resize(n)
	var k := 8  # lissage des cassures sur ±0,8 m
	for i in n:
		var s := 0.0
		var c := 0
		for j in range(maxi(0, i - k), mini(n, i + k + 1)):
			s += raw[j]
			c += 1
		_prof[i] = s / c


func _profile(y: float) -> float:
	var f := (y - PROF_Y0) / PROF_STEP
	var i := clampi(int(floor(f)), 0, _prof.size() - 2)
	return lerpf(_prof[i], _prof[i + 1], clampf(f - i, 0.0, 1.0))


static func crack_x(y: float) -> float:
	return 0.4 * sin(y * 0.8)


static func in_crack(y: float) -> bool:
	return y > 21.5 and y < 27.5


func depth(x: float, y: float) -> float:
	y = clampf(y, -2.0, TOP)
	var d := _profile(y) + 0.3 * sin(x * 0.45 + y * 0.17) + noise.get_noise_2d(x, y) * 0.16 + _strata(x, y)
	if in_crack(y):
		var w := clampf(minf(y - 21.5, 27.5 - y), 0.0, 1.0)
		var dx := (x - crack_x(y)) / 0.18
		d -= 0.16 * w * exp(-dx * dx)
	return d


static func _strata_u(x: float, y: float) -> float:
	return (y + 0.25 * sin(x * 0.3)) / STRATA


## Chaque strate avance doucement puis recule d'un coup : un rebord naturel en haut de chaque strate.
static func _strata(x: float, y: float) -> float:
	var f := fposmod(_strata_u(x, y), 1.0)
	return 0.08 * (smoothstep(0.0, 0.88, f) - smoothstep(0.88, 1.0, f))


## Hauteur du rebord de strate le plus proche de y.
static func lip_y(x: float, y: float) -> float:
	var k := roundf(_strata_u(x, y) - 0.9)
	return (k + 0.9) * STRATA - 0.25 * sin(x * 0.3)


func wall_color(x: float, y: float) -> Color:
	var f := fposmod(_strata_u(x, y), 1.0)
	var g := 0.48 + 0.06 * f + noise.get_noise_2d(x * 0.5, y * 2.0) * 0.07 + noise.get_noise_2d(x * 3.0, y * 3.0) * 0.05
	if f > 0.9:
		g -= 0.06  # sous le rebord, la roche est plus sombre
	var c := Color(g * 1.03, g * 0.98, g * 0.9)
	if in_crack(y) and absf(x - crack_x(y)) < 0.2:
		c = c.darkened(0.35)
	return c


func surface(x: float, y: float) -> Vector3:
	return Vector3(x, y, depth(x, y))


func normal(x: float, y: float) -> Vector3:
	var e := 0.06
	var dx := (depth(x + e, y) - depth(x - e, y)) / (2.0 * e)
	var dy := (depth(x, y + e) - depth(x, y - e)) / (2.0 * e)
	return Vector3(-dx, -dy, 1.0).normalized()


## Normale de la paroi sans les reliefs de détail : sert à répartir le poids (dalle, vertical, dévers).
func big_normal(y: float) -> Vector3:
	var e := 0.3
	return Vector3(0.0, -(_profile(y + e) - _profile(y - e)) / (2.0 * e), 1.0).normalized()


func _build_mesh() -> void:
	var nx := int((X_MAX - X_MIN) / STEP) + 1
	var ny := int((TOP + 1.0) / STEP_Y) + 1
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for j in ny:
		var y := minf(-1.0 + j * STEP_Y, TOP)
		for i in nx:
			var x := X_MIN + i * STEP
			verts.append(surface(x, y))
			norms.append(normal(x, y))
			cols.append(wall_color(x, y))
	for j in ny - 1:
		for i in nx - 1:
			var a := j * nx + i
			var c := a + nx
			idx.append_array([a, c, a + 1, c, c + 1, a + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = Toon.mat(Color.WHITE, 0.0, true)
	add_child(mi)
	# plateau du sommet
	var top := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(X_MAX - X_MIN, 2.0, 20.0)
	top.mesh = box
	top.position = Vector3(0.0, TOP - 1.0, _profile(TOP) - 10.25)
	top.material_override = Toon.mat(Color(0.5, 0.52, 0.4))
	add_child(top)
	for l: Vector3 in LEDGES:  # vires
		var front := -99.0
		var x := l.x - l.z * 0.5
		while x <= l.x + l.z * 0.5:
			front = maxf(front, depth(x, l.y))
			x += 0.1
		front += 0.35
		ledge_front.append(front)
		var v := MeshInstance3D.new()
		var vb := BoxMesh.new()
		vb.size = Vector3(l.z, 0.3, 1.2)
		v.mesh = vb
		v.position = Vector3(l.x, l.y - 0.15, front - 0.6)
		v.material_override = Toon.mat(Color(0.6, 0.58, 0.52), 0.012)
		add_child(v)


## Vire sous le point p (ou -1).
func ledge_at(p: Vector3) -> int:
	for k in LEDGES.size():
		var l: Vector3 = LEDGES[k]
		if absf(p.x - l.x) < l.z * 0.5 - 0.1 and absf(p.y - l.y) < 0.25:
			return k
	return -1


func ledge_anchor(k: int, x: float) -> Vector3:
	var l: Vector3 = LEDGES[k]
	return Vector3(clampf(x, l.x - l.z * 0.5 + 0.1, l.x + l.z * 0.5 - 0.1), l.y + 0.03, ledge_front[k] - 0.12)


# --- Prises : reliefs de la roche ---

func _gen_holds() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	# départ garanti et rangée de bonnes prises au sommet
	var fixed: Array[Vector2] = [Vector2(-0.3, 1.8), Vector2(0.32, 1.9), Vector2(-0.25, 1.15),
			Vector2(0.3, 0.65), Vector2(-0.32, 0.55), Vector2(0.05, 1.4), Vector2(-0.05, 2.45)]
	for p in fixed:
		_add_hold(p.x, p.y, BONNE, 1.15, rng)
	for k in 7:
		_add_hold(-1.35 + k * 0.45, 29.65, BONNE, 1.25, rng)
	# bacs placés : un repos par section dure
	var bacs: Array[Vector2] = [Vector2(-0.5, 8.6), Vector2(0.4, 15.2), Vector2(-0.2, 18.7), Vector2(0.45, 20.3),
			Vector2(0.95, 25.0)]
	for p in bacs:
		_add_hold(p.x, p.y, BAC, 1.0, rng)
	fixed.append_array(bacs)
	var c := 0.38
	var y := 0.35
	while y < 29.3:
		var x := -6.0
		while x < 6.0:
			var hx := x + rng.randf() * c
			var hy := y + rng.randf() * c
			var p := 0.75 if absf(hx) < 2.8 else 0.08
			if hy > 12.0 and hy < 17.0:
				p *= 0.7  # dalle : moins de prises
			if in_crack(hy) and absf(hx - crack_x(hy)) < 0.6:
				hx = crack_x(hy) + (0.2 if hx > crack_x(hy) else -0.2)  # lèvres de la fissure
				p = 0.9
			var near := false
			for l: Vector3 in LEDGES:  # pas de prise dans une vire
				if absf(hx - l.x) < l.z * 0.5 + 0.15 and hy > l.y - 0.4 and hy < l.y + 0.15:
					near = true
			for f in fixed:
				if f.distance_to(Vector2(hx, hy)) < 0.3:
					near = true
			if not near and rng.randf() < p:
				var r := rng.randf()
				var q := BONNE if r < 0.52 else (MOYENNE if r < 0.9 else FRIABLE)
				if rng.randf() < 0.03:
					q = BAC
				if hy > 17.0 and hy < 22.0 and q == MOYENNE and rng.randf() < 0.5:
					q = BONNE  # le dévers a des prises plus franches
				_add_hold(hx, hy, q, rng.randf_range(0.85, 1.2), rng, true)
			x += c
		y += c


## Forme selon la qualité : bonne = trou ou rebord, moyenne = réglette ou pincée, friable = écaille, bac = gros rebord.
static func _shape_for(q: int, rng: RandomNumberGenerator) -> int:
	match q:
		BAC:
			return S_BAC
		BONNE:
			return S_TROU if rng.randf() < 0.45 else S_REBORD
		MOYENNE:
			return S_REGLETTE if rng.randf() < 0.6 else S_PINCEE
	return S_ECAILLE


func _add_hold(x: float, y: float, q: int, s: float, rng: RandomNumberGenerator, snap := false) -> void:
	var shape := _shape_for(q, rng)
	if snap and shape != S_TROU and shape != S_PINCEE and rng.randf() < 0.75:
		var ly := lip_y(x, y)  # les rebords suivent les strates
		if absf(ly - y) < 0.3:
			y = ly
	var n := normal(x, y)
	var i := hold_pos.size()
	hold_pos.append(surface(x, y) + n * 0.03)
	hold_n.append(n)
	hold_q.append(q)
	hold_shape.append(shape)
	hold_alive.append(true)
	hold_known.append(false)
	hold_chalk.append(false)
	hold_stress.append(0.0)
	hold_break.append(rng.randf_range(2.5, 6.0))
	_size.append(clampf(s, 0.85, 1.2))
	_rot.append(rng.randf_range(-0.18, 0.18) + (PI * 0.5 if shape == S_PINCEE else 0.0))
	var key := Vector2i(floori(x / CELL), floori(y / CELL))
	if not _grid.has(key):
		_grid[key] = []
	_grid[key].append(i)


## Rebord extrudé le long de x : profil (y, z) du bas contre la roche jusqu'au dessus légèrement rentrant.
func _edge_mesh(w: float, dz: float, h: float, sd: float) -> ArrayMesh:
	var prof: Array[Vector2] = [Vector2(-h, -0.01), Vector2(-h * 0.45, dz * 0.85), Vector2(-0.004, dz),
			Vector2(0.012, -0.01)]
	var seg := 8
	var rings: Array = []
	for k in seg + 1:
		var x := -w * 0.5 + w * k / seg
		var t := 1.0 - pow(absf(2.0 * x / w), 3.0)
		var ring: Array[Vector3] = []
		for p in prof:
			var j := noise.get_noise_3d(x * 25.0, p.x * 25.0, sd) * 0.35
			ring.append(Vector3(x, p.x * (0.5 + 0.5 * t), p.y * t * (1.0 + j)))
		rings.append(ring)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	st.set_color(Color.WHITE)
	for k in seg:
		for m in prof.size() - 1:
			var a: Vector3 = rings[k][m]
			var b: Vector3 = rings[k + 1][m]
			var c: Vector3 = rings[k][m + 1]
			var d: Vector3 = rings[k + 1][m + 1]
			for v in [a, c, b, c, d, b]:
				st.add_vertex(v)
	st.generate_normals()
	return st.commit()


## Trou : cuvette sombre entourée d'un bourrelet.
func _pocket_mesh() -> ArrayMesh:
	var n := 16
	var rings: Array = [[Vector3(0, 0, -0.02), 0.12], [Vector2(0.04, 0.03), -0.01, 0.22],
			[Vector2(0.058, 0.044), 0.01, 0.8], [Vector2(0.095, 0.075), -0.006, 0.95]]
	var pts: Array = []  # par anneau : liste de [position, couleur]
	for r in rings.size():
		var ring: Array = []
		for k in n:
			var a := TAU * k / n
			if r == 0:
				ring.append([rings[0][0], rings[0][1]])
			else:
				var e: Vector2 = rings[r][0]
				var wob := 1.0 + noise.get_noise_2d(cos(a) * 9.0, sin(a) * 9.0) * 0.3
				ring.append([Vector3(cos(a) * e.x * wob, sin(a) * e.y * wob, rings[r][1]), rings[r][2]])
		pts.append(ring)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for r in rings.size() - 1:
		for k in n:
			var k2 := (k + 1) % n
			for q in [pts[r][k], pts[r][k2], pts[r + 1][k], pts[r][k2], pts[r + 1][k2], pts[r + 1][k]]:
				var g: float = q[1]
				st.set_color(Color(g, g, g))
				st.add_vertex(q[0])
	st.generate_normals()
	return st.commit()


func _build_holds() -> void:
	var meshes: Array[Mesh] = [_edge_mesh(0.38, 0.14, 0.13, 1.0), _edge_mesh(0.24, 0.075, 0.08, 2.0), _pocket_mesh(),
			_edge_mesh(0.26, 0.035, 0.045, 3.0), _edge_mesh(0.2, 0.06, 0.04, 4.0), _edge_mesh(0.3, 0.05, 0.22, 5.0)]
	rock_mesh = meshes[S_ECAILLE]
	var counts := PackedInt32Array([0, 0, 0, 0, 0, 0])
	_inst.resize(hold_pos.size())
	for i in hold_pos.size():
		_inst[i] = counts[hold_shape[i]]
		counts[hold_shape[i]] += 1
	for k in meshes.size():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = meshes[k]
		mm.instance_count = counts[k]
		_mms.append(mm)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = hold_mat
		add_child(mmi)
	for i in hold_pos.size():
		_mm(i).set_instance_transform(_inst[i], _hold_xform(i))
		_paint(i)


func _mm(i: int) -> MultiMesh:
	return _mms[hold_shape[i]]


func _hold_xform(i: int) -> Transform3D:
	var s := _size[i]
	var b := Basis.looking_at(-hold_n[i], Vector3.UP)
	b = b * Basis(Vector3.BACK, _rot[i]) * Basis.from_scale(Vector3(s, s, s))
	return Transform3D(b, hold_pos[i] - hold_n[i] * 0.035)


func hold_color(i: int) -> Color:
	var p := hold_pos[i]
	var c := wall_color(p.x, p.y)
	if hold_q[i] == FRIABLE and hold_known[i]:
		return c * FRIABLE_SEEN
	var t: float = Q_TINT[hold_q[i]]
	return Color(minf(c.r * t, 1.0), minf(c.g * t, 1.0), minf(c.b * t, 1.0))


## Couleur et marques (fissure d'écaille repérée, magnésie) d'une prise ; surbrillance : 1 à portée, 2 visée.
func _paint(i: int, lit := 0) -> void:
	var c := hold_color(i)
	if lit == 2:
		c = Color(1.7, 1.5, 0.5)
	elif lit == 1:
		c = c.lerp(Color(1.15, 1.08, 0.7), 0.5)
	_mm(i).set_instance_color(_inst[i], c)
	var crack := 1.0 if hold_q[i] == FRIABLE and hold_known[i] else 0.0
	_mm(i).set_instance_custom_data(_inst[i], Color(crack, 1.0 if hold_chalk[i] else 0.0, 0.0, 0.0))


func reveal(i: int) -> void:
	hold_known[i] = true
	if hold_alive[i]:
		_paint(i, _lit.get(i, 0))


## Une main est passée par là : traces de magnésie.
func chalk(i: int) -> void:
	if not hold_chalk[i]:
		hold_chalk[i] = true
		_paint(i, _lit.get(i, 0))


func holds_in(center: Vector3, radius: float) -> Array[int]:
	var out: Array[int] = []
	var r := int(ceil(radius / CELL))
	var cx := floori(center.x / CELL)
	var cy := floori(center.y / CELL)
	for gx in range(cx - r, cx + r + 1):
		for gy in range(cy - r, cy + r + 1):
			var key := Vector2i(gx, gy)
			if _grid.has(key):
				for i: int in _grid[key]:
					if hold_alive[i] and hold_pos[i].distance_to(center) <= radius:
						out.append(i)
	return out


## Prise vivante la plus proche de p (à moins de radius) et à moins de reach de root, ou -1.
func find_hold(p: Vector3, radius: float, root: Vector3, reach: float) -> int:
	var best := -1
	var bd := radius
	for i in holds_in(p, radius):
		var d := hold_pos[i].distance_to(p)
		if d <= bd and hold_pos[i].distance_to(root) <= reach:
			bd = d
			best = i
	return best


func nearest_hold(x: float, y: float) -> int:
	var p := surface(x, y)
	var best := -1
	var bd := 99.0
	for i in holds_in(p, 0.6):
		var d := hold_pos[i].distance_to(p)
		if d < bd:
			bd = d
			best = i
	return best


## Surbrillance : index -> 1 (à portée) ou 2 (sera saisie au relâché).


## Surbrillance : index -> 1 (à portée) ou 2 (sera saisie au relâché).
func set_lit(levels: Dictionary) -> void:
	for i: int in _lit:
		if not levels.has(i) and hold_alive[i]:
			_paint(i)
	for i: int in levels:
		_paint(i, levels[i])
	_lit = levels


func break_hold(i: int) -> Vector3:
	hold_alive[i] = false
	_mm(i).set_instance_transform(_inst[i], Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -50, 0)))
	_lit.erase(i)
	return hold_pos[i]


## Remet les prises cassées (nouvel essai). Les friables repérées et la magnésie restent.
func restore() -> void:
	for i in hold_pos.size():
		if not hold_alive[i]:
			hold_alive[i] = true
			_mm(i).set_instance_transform(_inst[i], _hold_xform(i))
		hold_stress[i] = 0.0
		_paint(i)
	_lit = {}
