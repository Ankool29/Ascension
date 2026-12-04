class_name Wall
extends Node3D
## Paroi de 30 m : une surface (profondeur z selon x et y, le grimpeur est du côté des z positifs)
## et des prises posées dessus. Sections : départ couché, vertical, dalle, dévers, fissure, sortie.

const TOP := 30.0
const X_MIN := -8.0
const X_MAX := 8.0
const STEP := 0.2  # maille de la surface
const CELL := 0.5  # grille de recherche des prises

enum { BONNE, MOYENNE, FRIABLE, BAC }
const GRIP := [1.0, 0.72, 0.85, 2.2]  # une prise moyenne fatigue comme si elle portait 1/0,72 du poids ; un bac repose
## Couleurs : bonne (claire), moyenne et friable non repérée (grises), friable repérée à l'œil (brun-rouge).
const Q_COLOR := [Color(0.96, 0.9, 0.74), Color(0.58, 0.58, 0.56), Color(0.72, 0.38, 0.26), Color(1.0, 0.84, 0.5)]
## Vires : petites terrasses où l'on se tient debout (x du centre, hauteur du dessus, largeur).
const LEDGES := [Vector3(0.2, 11.7, 3.0), Vector3(-0.3, 21.8, 2.6)]

const PROF_Y0 := -3.0
const PROF_STEP := 0.1

var noise := FastNoiseLite.new()
var rock_mesh: ArrayMesh
var rock_mat: ShaderMaterial

var hold_pos := PackedVector3Array()
var hold_n := PackedVector3Array()
var hold_q := PackedInt32Array()
var hold_alive: Array[bool] = []
var hold_known: Array[bool] = []  # friable repérée en étudiant la voie (le reste d'un essai à l'autre)
var hold_stress := PackedFloat32Array()  # secondes passées sous charge (prises friables)
var hold_break := PackedFloat32Array()   # charge tenue avant de céder
var _size := PackedFloat32Array()
var _rot := PackedFloat32Array()
var _grid := {}
var _prof := PackedFloat32Array()
var _mm := MultiMesh.new()
var _lit := {}
var ledge_front := PackedFloat32Array()  # z du bord avant de chaque vire


func _ready() -> void:
	noise.seed = 7
	noise.frequency = 0.45
	noise.fractal_octaves = 3
	_build_profile()
	_build_mesh()
	rock_mesh = _make_rock()
	rock_mat = Toon.mat(Color.WHITE, 0.006, true)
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
	var d := _profile(y) + 0.3 * sin(x * 0.45 + y * 0.17) + noise.get_noise_2d(x, y) * 0.16
	if in_crack(y):
		var w := clampf(minf(y - 21.5, 27.5 - y), 0.0, 1.0)
		var dx := (x - crack_x(y)) / 0.18
		d -= 0.16 * w * exp(-dx * dx)
	return d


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
	var ny := int((TOP + 1.0) / STEP) + 1
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for j in ny:
		var y := minf(-1.0 + j * STEP, TOP)
		for i in nx:
			var x := X_MIN + i * STEP
			verts.append(surface(x, y))
			norms.append(normal(x, y))
			var strata := 0.5 + 0.5 * sin(y * 2.3 + noise.get_noise_2d(x * 0.5, y * 3.0) * 3.0)
			var g := 0.5 + 0.1 * strata + noise.get_noise_2d(x * 3.0, y * 3.0) * 0.08
			var c := Color(g * 1.03, g * 0.98, g * 0.9)
			if in_crack(y) and absf(x - crack_x(y)) < 0.2:
				c = c.darkened(0.35)
			cols.append(c)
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


# --- Prises ---

func _make_rock() -> ArrayMesh:
	var sm := SphereMesh.new()
	sm.radius = 0.06
	sm.height = 0.12
	sm.radial_segments = 7
	sm.rings = 4
	var arr := sm.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var nn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	for i in v.size():
		var d := v[i].normalized()
		var f := 1.0 + noise.get_noise_3d(d.x * 4.0, d.y * 4.0, d.z * 4.0) * 0.6
		v[i] = v[i] * f
		nn[i] = d
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = nn
	arr[Mesh.ARRAY_TANGENT] = null
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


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
		_add_hold(p.x, p.y, BAC, 1.7, rng)
	fixed.append_array(bacs)
	var c := 0.38
	var y := 0.35
	while y < 29.3:
		var x := -6.0
		while x < 6.0:
			var hx := x + rng.randf() * c
			var hy := y + rng.randf() * c
			var p := 0.85 if absf(hx) < 2.8 else 0.12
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
				_add_hold(hx, hy, q, rng.randf_range(0.75, 1.3) * (1.6 if q == BAC else 1.0), rng)
			x += c
		y += c


func _add_hold(x: float, y: float, q: int, s: float, rng: RandomNumberGenerator) -> void:
	var n := normal(x, y)
	var i := hold_pos.size()
	hold_pos.append(surface(x, y) + n * 0.02)
	hold_n.append(n)
	hold_q.append(q)
	hold_alive.append(true)
	hold_known.append(false)
	hold_stress.append(0.0)
	hold_break.append(rng.randf_range(2.5, 6.0))
	_size.append(s)
	_rot.append(rng.randf() * TAU)
	var key := Vector2i(floori(x / CELL), floori(y / CELL))
	if not _grid.has(key):
		_grid[key] = []
	_grid[key].append(i)


func _build_holds() -> void:
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.mesh = rock_mesh
	_mm.instance_count = hold_pos.size()
	for i in hold_pos.size():
		_mm.set_instance_transform(i, _hold_xform(i))
		_mm.set_instance_color(i, hold_color(i))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _mm
	mmi.material_override = rock_mat
	add_child(mmi)


func _hold_xform(i: int) -> Transform3D:
	var s := _size[i]
	var b := Basis.looking_at(-hold_n[i], Vector3.UP)
	b = b * Basis(Vector3.BACK, _rot[i]) * Basis.from_scale(Vector3(s * 1.25, s * 0.85, s * 0.6))
	return Transform3D(b, hold_pos[i])


func hold_color(i: int) -> Color:
	if hold_q[i] == FRIABLE and not hold_known[i]:
		return Q_COLOR[MOYENNE]  # une friable ressemble à une prise ordinaire tant qu'on ne l'a pas étudiée
	return Q_COLOR[hold_q[i]]


func reveal(i: int) -> void:
	hold_known[i] = true
	if hold_alive[i] and not _lit.has(i):
		_mm.set_instance_color(i, hold_color(i))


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
func set_lit(levels: Dictionary) -> void:
	for i: int in _lit:
		if not levels.has(i) and hold_alive[i]:
			_mm.set_instance_color(i, hold_color(i))
	for i: int in levels:
		var base: Color = hold_color(i)
		if levels[i] == 2:
			_mm.set_instance_color(i, Color(1.7, 1.5, 0.5))
		else:
			_mm.set_instance_color(i, base.lerp(Color(1.15, 1.08, 0.7), 0.5))
	_lit = levels


func break_hold(i: int) -> Vector3:
	hold_alive[i] = false
	_mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -50, 0)))
	_lit.erase(i)
	return hold_pos[i]


## Remet les prises cassées (nouvel essai).
func restore() -> void:
	for i in hold_pos.size():
		if not hold_alive[i]:
			hold_alive[i] = true
			_mm.set_instance_transform(i, _hold_xform(i))
		hold_stress[i] = 0.0
		_mm.set_instance_color(i, hold_color(i))
	_lit = {}
