class_name Wall
extends Node3D
## Paroi de granit de 30 m, dans l'esprit de Cairn : une surface (profondeur z selon x et y, le grimpeur est du côté
## des z positifs) découpée en blocs facettés (chacun son plan incliné), séparés par des joints, avec deux diaclases,
## une fissure et deux vires. Les prises naissent de la géométrie : là où un bloc avance sous un autre, il y a une prise ;
## quelques prises sculptées comblent les passages impossibles. Dans le couloir de grimpe, la surface est une carte
## de hauteur fine (2,5 cm) qu'un shader déplace et colore. Hors du couloir, une surface plus grossière.
## Sections : départ couché, vertical, dalle, dévers, fissure, sortie.

const TOP := 30.0
const X_MIN := -8.0
const X_MAX := 8.0
const STEP := 0.2     # maille de la surface grossière (hors couloir)
const STEP_Y := 0.1
const FACET := Vector2(2.1, 1.0)   # grands blocs, plus larges que hauts
const SUBFACET := Vector2(0.75, 0.42)  # facettes qui découpent chaque bloc
const FGRID0 := Vector2(-4.5, -2.5)  # coin de la grille des blocs
const CELL := 0.5     # grille de recherche des prises
const FX := 3.0       # demi-largeur du couloir sculpté
const FSTEP := 0.025  # maille de la carte de hauteur du couloir
const FY0 := -1.0
const CHUNK_ROWS := 100

enum { BONNE, MOYENNE, FRIABLE, BAC }
const GRIP := [1.0, 0.8, 0.85, 2.2]  # une prise moyenne fatigue comme si elle portait 1/0,8 du poids ; un bac repose
## Teinte légère par qualité : bonne et bac un peu plus clairs, moyenne plus sombre ;
## une friable ressemble à une bonne prise tant qu'on ne l'a pas repérée.
const Q_TINT := [1.12, 0.9, 1.12, 1.15]
const FRIABLE_SEEN := Color(1.1, 0.8, 0.66)  # roche plus rousse : écaille repérée
const GRANITE := Color(0.56, 0.545, 0.51)  # PAL_ROCK de style.gdshaderinc
## Formes des prises sculptées.
enum { S_BAC, S_ARETE, S_ECAILLE, S_REGLETTE, S_CRISTAL, S_PINCEE }
## Relief de chaque forme : saillie, demi-largeur, hauteur sous le bord, retombée au-dessus (m).
const SHAPE := [Vector4(0.11, 0.22, 0.22, 0.035), Vector4(0.06, 0.16, 0.12, 0.025), Vector4(0.04, 0.16, 0.13, 0.015),
		Vector4(0.03, 0.13, 0.06, 0.02), Vector4(0.028, 0.035, 0.035, 0.0), Vector4(0.045, 0.025, 0.12, 0.0)]
## Vires : terrasses naturelles (x du centre, hauteur du dessus, largeur).
const LEDGES := [Vector3(0.2, 11.7, 3.0), Vector3(-0.3, 21.8, 2.6)]
const LEDGE_DEPTH := 0.35
## Diaclases : grandes fractures presque verticales (x à y = 0, pente dx/dy).
const JOINTS := [Vector2(-1.7, 0.03), Vector2(1.9, -0.05)]

const PROF_Y0 := -3.0
const PROF_STEP := 0.1

var noise := FastNoiseLite.new()
var rock_mesh: Mesh  # éclat de roche qui tombe quand une écaille cède

var hold_pos := PackedVector3Array()
var hold_n := PackedVector3Array()
var hold_q := PackedInt32Array()
var hold_alive: Array[bool] = []
var hold_known: Array[bool] = []  # friable repérée en étudiant la voie (le reste d'un essai à l'autre)
var hold_chalk: Array[bool] = []  # magnésie laissée par une main (le reste d'un essai à l'autre)
var hold_shape := PackedInt32Array()
var hold_stress := PackedFloat32Array()  # secondes passées sous charge (prises friables)
var hold_break := PackedFloat32Array()   # charge tenue avant de céder
var _hx := PackedVector2Array()  # centre de la prise (bord pour les arêtes)
var _size := PackedFloat32Array()
var _rot := PackedFloat32Array()
var _grid := {}
var _prof := PackedFloat32Array()
var _fc := PackedFloat32Array()  # par bloc : centre x, centre y, avancée, pente x, pente y
var _fnx := 0
var _fny := 0
var _sc := PackedFloat32Array()  # facettes : idem, plus petites et plus douces
var _snx := 0
var _sny := 0
var _lit := {}
var ledge_front := PackedFloat32Array()  # z du bord avant de chaque vire

# carte de hauteur et de couleur du couloir
var _w := 0
var _hh := 0
var _h := PackedFloat32Array()
var _cbase := PackedByteArray()  # couleur de la roche nue
var _col := PackedByteArray()    # couleur affichée (teintes, magnésie, écailles repérées)
var _himg: Image
var _cimg: Image
var _htex: ImageTexture
var _ctex: ImageTexture
var _rock_mat: ShaderMaterial
var _rings := MultiMesh.new()  # surbrillance des prises à portée


func _ready() -> void:
	noise.seed = 7
	noise.frequency = 0.45
	noise.fractal_octaves = 3
	_build_profile()
	_build_facets()
	_bake()
	_build_coarse()
	_build_fine()
	_build_rings()
	_build_grass()
	var rm := SphereMesh.new()
	rm.radius = 0.05
	rm.height = 0.07
	rm.radial_segments = 6
	rm.rings = 3
	rock_mesh = rm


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


static func joint_x(k: int, y: float) -> float:
	var j: Vector2 = JOINTS[k]
	return j.x + j.y * y + 0.15 * sin(y * 0.5 + k * 2.0)


## Blocs : une grille déformée (Voronoï) ; chaque bloc a son avancée et son inclinaison, et il est lui-même découpé
## en facettes plus douces. Le dévers est plus heurté, la dalle plus lisse.
func _build_facets() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var r := _cells(FACET, rng, 1.0)
	_fc = r[0]
	_fnx = r[1]
	_fny = r[2]
	r = _cells(SUBFACET, rng, 0.35)
	_sc = r[0]
	_snx = r[1]
	_sny = r[2]
	# au-delà de ±11 m (flancs) : autre semis, assez large pour toute la falaise
	rng.seed = 78
	_ofc = _cells(FACET, rng, 1.0, OUT_X0, -OUT_X0)
	_osc = _cells(SUBFACET, rng, 0.35, OUT_X0, -OUT_X0)


const OUT_X0 := -62.0
var _ofc: Array
var _osc: Array


func _cells(size: Vector2, rng: RandomNumberGenerator, amp: float, xa := X_MIN - 5.0, xb := X_MAX + 5.0) -> Array:
	var data := PackedFloat32Array()
	var nx := int((xb - xa) / size.x) + 2
	var ny := int((TOP + 5.0) / size.y) + 2
	for j in ny:
		for i in nx:
			var cx := xa + (i + rng.randf_range(0.1, 0.9)) * size.x
			var cy := FGRID0.y + (j + rng.randf_range(0.1, 0.9)) * size.y
			var a := 0.08
			if cy > 12.0 and cy < 17.0:
				a = 0.035
			elif cy > 17.0 and cy < 22.0:
				a = 0.13
			a *= amp
			data.append_array([cx, cy, rng.randf_range(-a, a), rng.randf_range(-0.12, 0.12) * amp,
					rng.randf_range(-0.15, 0.3) * amp])
	return [data, nx, ny]


## Valeur d'une grille de cellules en (x, y) : [relief, distance au bord (sans unité), index de la cellule].
## Près du bord, le relief passe d'une cellule à l'autre sur quelques centimètres (arête franche mais sans escalier).
static func _cell_at(data: PackedFloat32Array, nx: int, ny: int, size: Vector2, x: float, y: float,
		xa := X_MIN - 5.0) -> Vector3:
	var fi := int(floor((x - xa) / size.x))
	var fj := int(floor((y - FGRID0.y) / size.y))
	var d1 := INF
	var d2 := INF
	var k1 := 0
	var k2 := 0
	for dj in range(-1, 2):
		var jj := clampi(fj + dj, 0, ny - 1)
		for di in range(-1, 2):
			var ii := clampi(fi + di, 0, nx - 1)
			var k := (jj * nx + ii) * 5
			var dx := (x - data[k]) / size.x
			var dy := (y - data[k + 1]) / size.y
			var d := dx * dx + dy * dy
			if d < d1:
				d2 = d1
				k2 = k1
				d1 = d
				k1 = k
			elif d < d2:
				d2 = d
				k2 = k
	var v1 := data[k1 + 2] + data[k1 + 3] * (x - data[k1]) + data[k1 + 4] * (y - data[k1 + 1])
	var v2 := data[k2 + 2] + data[k2 + 3] * (x - data[k2]) + data[k2 + 4] * (y - data[k2 + 1])
	var seam := sqrt(d2) - sqrt(d1)
	var t := smoothstep(0.0, 0.03 / size.y, seam)
	return Vector3(lerpf((v1 + v2) * 0.5, v1, t), seam * size.y, k1 / 5)


## Bloc sous (x, y) : [relief des blocs et facettes, distance au joint du bloc (m), index du bloc].
func _facet(x: float, y: float) -> Vector3:
	if absf(x) > 11.0:
		var ob := _cell_at(_ofc[0], _ofc[1], _ofc[2], FACET, x, y, OUT_X0)
		var os := _cell_at(_osc[0], _osc[1], _osc[2], SUBFACET, x, y, OUT_X0)
		return Vector3(ob.x + os.x, ob.y, ob.z + 100000.0)
	var big := _cell_at(_fc, _fnx, _fny, FACET, x, y)
	var sub := _cell_at(_sc, _snx, _sny, SUBFACET, x, y)
	return Vector3(big.x + sub.x, big.y, big.z)


## Roche nue, sans les prises sculptées : grandes formes, blocs et joints, fissure et diaclases.
func base_depth(x: float, y: float) -> float:
	return _base_from(x, y, _facet(x, y))


func _base_from(x: float, y: float, f: Vector3) -> float:
	y = clampf(y, -2.0, TOP)
	var d := _profile(y) + 0.3 * sin(x * 0.45 + y * 0.17) + noise.get_noise_2d(x, y) * 0.07 + f.x
	if f.y < 0.025:  # joint entre deux blocs
		d -= 0.025 * (1.0 - f.y / 0.025)
	if in_crack(y):
		var w := clampf(minf(y - 21.5, 27.5 - y), 0.0, 1.0)
		var dx := (x - crack_x(y)) / 0.18
		d -= 0.16 * w * exp(-dx * dx)
	for k in JOINTS.size():
		var jx := (x - joint_x(k, y)) / 0.03
		d -= 0.035 * exp(-jx * jx)
	return d


## Surface réelle (prises comprises) : la carte de hauteur dans le couloir, la roche nue ailleurs.
func depth(x: float, y: float) -> float:
	var fx := (x + FX) / FSTEP
	var fy := (y - FY0) / FSTEP
	if fx < 0.0 or fx >= _w - 1 or fy < 0.0 or fy >= _hh - 1 or _h.is_empty():
		return base_depth(x, y)
	var i := int(fx)
	var j := int(fy)
	var tx := fx - i
	var ty := fy - j
	var a := j * _w + i
	return lerpf(lerpf(_h[a], _h[a + 1], tx), lerpf(_h[a + _w], _h[a + _w + 1], tx), ty)


func surface(x: float, y: float) -> Vector3:
	return Vector3(x, y, depth(x, y))


func normal(x: float, y: float) -> Vector3:
	var e := 0.04
	var dx := (depth(x + e, y) - depth(x - e, y)) / (2.0 * e)
	var dy := (depth(x, y + e) - depth(x, y - e)) / (2.0 * e)
	return Vector3(-dx, -dy, 1.0).normalized()


## Surface lissée sur ~40 cm : sert à placer le corps (pas de sauts d'une facette à l'autre).
func smooth_depth(x: float, y: float) -> float:
	return (depth(x, y) * 2.0 + depth(x - 0.2, y) + depth(x + 0.2, y) + depth(x, y - 0.2) + depth(x, y + 0.2)) / 6.0


## Point le plus avancé de la roche autour de (x, y) : le corps ne doit pas y entrer.
func max_depth(x: float, y: float, r := 0.15) -> float:
	return maxf(maxf(depth(x, y), maxf(depth(x - r, y), depth(x + r, y))), maxf(depth(x, y - r), depth(x, y + r)))


## Normale lissée : orientation du corps et des gestes.
func smooth_normal(x: float, y: float) -> Vector3:
	var e := 0.3
	var dx := (smooth_depth(x + e, y) - smooth_depth(x - e, y)) / (2.0 * e)
	var dy := (smooth_depth(x, y + e) - smooth_depth(x, y - e)) / (2.0 * e)
	return Vector3(-dx, -dy, 1.0).normalized()


## Normale de la paroi sans les reliefs de détail : sert à répartir le poids (dalle, vertical, dévers).
func big_normal(y: float) -> Vector3:
	var e := 0.3
	return Vector3(0.0, -(_profile(y + e) - _profile(y - e)) / (2.0 * e), 1.0).normalized()


# --- Prises ---

## Prises : d'abord celles que la roche offre (bords de blocs qui avancent), puis les prises sculptées :
## départ, sommet, bacs de repos, écailles friables, et de quoi combler les passages sans prise.
func _gen_holds() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	_detect_natural(rng)
	var fixed: Array[Vector2] = [Vector2(-0.3, 1.8), Vector2(0.32, 1.9), Vector2(-0.25, 1.15),
			Vector2(0.3, 0.65), Vector2(-0.32, 0.55), Vector2(0.05, 1.4), Vector2(-0.05, 2.45)]
	for p in fixed:
		_add_hold(p.x, p.y, BONNE, 1.1, rng)
	for k in 7:
		_add_hold(-1.35 + k * 0.45, 29.65, BONNE, 1.2, rng)
	for p: Vector2 in [Vector2(-0.5, 8.6), Vector2(0.4, 15.2), Vector2(-0.2, 18.7), Vector2(0.45, 20.3),
			Vector2(0.95, 25.0)]:  # un bac de repos par section dure
		_add_hold(p.x, p.y, BAC, 1.0, rng)
	# écailles friables, posées sur la roche
	var y := 1.0
	while y < 29.0:
		var x := rng.randf_range(-2.2, 2.2)
		if _free(x, y, 0.3) and not _in_ledge(x, y):
			_add_hold(x, y, FRIABLE, rng.randf_range(0.9, 1.15), rng)
		y += rng.randf_range(0.5, 1.3)
	# combler : chaque case de 40 cm du couloir central doit avoir une prise à moins de 50 cm
	y = 0.4
	while y < 29.3:
		var x := -1.6
		while x <= 1.6:
			var px := x + rng.randf_range(-0.12, 0.12)
			var py := y + rng.randf_range(-0.1, 0.1)
			if _free(px, py, 0.5) and not _in_ledge(px, py) and not (in_crack(py) and absf(px - crack_x(py)) < 0.3):
				var q := BONNE if rng.randf() < 0.6 else MOYENNE
				if py > 17.0 and py < 22.0:
					q = BONNE
				_add_hold(px, py, q, rng.randf_range(0.9, 1.15), rng)
			x += 0.4
		y += 0.4


## Aucune prise à moins de r de (x, y).
func _free(x: float, y: float, r: float) -> bool:
	var g := int(ceil(r / CELL))
	var cx := floori(x / CELL)
	var cy := floori(y / CELL)
	for gx in range(cx - g, cx + g + 1):
		for gy in range(cy - g, cy + g + 1):
			for i: int in _grid.get(Vector2i(gx, gy), []):
				if _hx[i].distance_to(Vector2(x, y)) < r:
					return false
	return true


## Fente où planter un piton près de p (joint entre blocs, diaclase ou fissure) : [position, normale] ou [].
func seam_spot(p: Vector3, r: float) -> Array:
	var best: Array = []
	var bd := r
	var y := p.y - r
	while y <= p.y + r:
		var x := p.x - r
		while x <= p.x + r:
			var ok := _facet(x, y).y < 0.02 or (in_crack(y) and absf(x - crack_x(y)) < 0.05)
			for k in JOINTS.size():
				ok = ok or absf(x - joint_x(k, y)) < 0.02
			if ok:
				var q := surface(x, y)
				var d := q.distance_to(p)
				if d < bd:
					bd = d
					best = [q, normal(x, y)]
			x += 0.05
		y += 0.05
	return best


func _in_ledge(x: float, y: float) -> bool:
	for l: Vector3 in LEDGES:
		if absf(x - l.x) < l.z * 0.5 + 0.15 and y > l.y - 0.6 and y < l.y + 0.15:
			return true
	return false


## Prises de la roche : là où la surface recule nettement en montant (le dessus d'un bloc qui avance).
## La qualité vient de la profondeur de la marche.
func _detect_natural(rng: RandomNumberGenerator) -> void:
	var cand: Array = []
	var i0 := int((-2.6 + FX) / FSTEP)
	var i1 := int((2.6 + FX) / FSTEP)
	for j in range(3, _hh - 4):
		var y := FY0 + j * FSTEP
		if y < 0.3 or y > 29.4:
			continue
		for i in range(i0, i1, 2):
			var a := j * _w + i
			var drop := _h[a - _w] - _h[a + 2 * _w]
			if drop < 0.022:
				continue
			if drop < _h[a - 2 * _w] - _h[a + _w] or drop < _h[a] - _h[a + 3 * _w]:
				continue  # pas le bord lui-même
			# un vrai bord a de la largeur
			if _h[a - _w - 3] - _h[a + 2 * _w - 3] < 0.012 or _h[a - _w + 3] - _h[a + 2 * _w + 3] < 0.012:
				continue
			cand.append([drop, i, j])
	cand.sort_custom(func(p: Array, q: Array) -> bool: return p[0] > q[0])
	for c: Array in cand:
		var x := -FX + int(c[1]) * FSTEP
		var y := FY0 + (int(c[2]) + 0.5) * FSTEP
		if _in_ledge(x, y) or not _free(x, y, 0.26):
			continue
		var drop: float = c[0]
		var q := BAC if drop > 0.11 else (BONNE if drop > 0.05 else MOYENNE)
		_add_hold(x, y, q, 1.0, rng, true)


## Forme des prises sculptées : bac = grosse arête, bonne = arête, moyenne = réglette, friable = écaille.
static func _shape_for(q: int) -> int:
	match q:
		BAC:
			return S_BAC
		BONNE:
			return S_ARETE
		MOYENNE:
			return S_REGLETTE
	return S_ECAILLE


## natural : prise offerte par la roche (rien à sculpter, forme -1).
func _add_hold(x: float, y: float, q: int, s: float, rng: RandomNumberGenerator, natural := false) -> void:
	var shape := -1 if natural else _shape_for(q)
	var i := hold_pos.size()
	_hx.append(Vector2(x, y))
	_size.append(clampf(s, 0.85, 1.25))
	_rot.append(0.0 if natural else rng.randf_range(-0.12, 0.12))
	hold_shape.append(shape)
	hold_q.append(q)
	hold_alive.append(true)
	hold_known.append(false)
	hold_chalk.append(false)
	hold_stress.append(0.0)
	hold_break.append(rng.randf_range(2.5, 6.0))
	hold_pos.append(Vector3.ZERO)  # placé après la sculpture
	hold_n.append(Vector3.BACK)
	var key := Vector2i(floori(x / CELL), floori(y / CELL))
	if not _grid.has(key):
		_grid[key] = []
	_grid[key].append(i)


## Repère local de la prise : u le long du bord, v vers le haut (bord en v = 0).
func _uv(i: int, x: float, y: float) -> Vector2:
	var d := Vector2(x, y) - _hx[i]
	var c := cos(_rot[i])
	var s := sin(_rot[i])
	return Vector2(d.x * c + d.y * s, -d.x * s + d.y * c) / _size[i]


## Relief ajouté par la prise i au point (x, y).
func _stamp(i: int, x: float, y: float) -> float:
	if hold_shape[i] < 0:
		return 0.0
	var uv := _uv(i, x, y)
	var p: Vector4 = SHAPE[hold_shape[i]]
	var a := p.x * _size[i]
	match hold_shape[i]:
		S_CRISTAL:
			return a * exp(-uv.length_squared() / (p.y * p.y))
		S_PINCEE:  # nervure verticale
			return a * exp(-pow(uv.x / p.y, 2.0)) * (1.0 - smoothstep(p.z * 0.6, p.z, absf(uv.y)))
		S_ECAILLE:  # plaque décollée, plus épaisse en haut, bords nets
			var fu := 1.0 - smoothstep(p.y - 0.02, p.y, absf(uv.x))
			var fv := smoothstep(-p.z - 0.015, -p.z, uv.y) * (1.0 - smoothstep(0.0, 0.015, uv.y))
			return a * fu * fv * (0.55 + 0.45 * clampf((uv.y + p.z) / p.z, 0.0, 1.0))
	# arête, réglette, bac : un pan de roche plan qui avance sous le bord puis casse net au-dessus
	var fu2 := clampf((p.y - absf(uv.x)) / (p.y * 0.25), 0.0, 1.0)
	var g := clampf((uv.y + p.z) / p.z, 0.0, 1.0) if uv.y < 0.0 else 1.0 - smoothstep(0.0, p.w, uv.y)
	return a * fu2 * g


## Emprise de la prise (rayon, m).
func _reach_of(i: int) -> float:
	if hold_shape[i] < 0:
		return 0.16
	var p: Vector4 = SHAPE[hold_shape[i]]
	return (maxf(p.y, p.z) + 0.05) * _size[i]


func _ledge_stamp(l: Vector3, x: float, y: float) -> float:
	var fu := 1.0 - smoothstep(l.z * 0.5 - 0.15, l.z * 0.5, absf(x - l.x))
	var v := y - l.y
	var g := smoothstep(-0.5, -0.05, v) if v < 0.0 else 1.0 - smoothstep(0.0, 0.03, v)
	return LEDGE_DEPTH * fu * g


# --- Carte de hauteur et de couleur du couloir ---

func _bake() -> void:
	_w = int(round(2.0 * FX / FSTEP)) + 1
	_hh = int(round((TOP + 0.5 - FY0) / FSTEP)) + 1
	# calcul réparti sur les cœurs du téléphone : bandes de lignes indépendantes
	var bands := 32
	_bands_h.resize(bands)
	_bands_c.resize(bands)
	var task := WorkerThreadPool.add_group_task(_bake_band.bind(bands), bands)
	WorkerThreadPool.wait_for_group_task_completion(task)
	_h = PackedFloat32Array()
	_cbase = PackedByteArray()
	for b in bands:
		_h.append_array(_bands_h[b])
		_cbase.append_array(_bands_c[b])
	_bands_h.clear()
	_bands_c.clear()
	for l: Vector3 in LEDGES:  # vires
		var front := -99.0
		var x := l.x - l.z * 0.5
		while x <= l.x + l.z * 0.5:
			front = maxf(front, base_depth(x, l.y))
			x += 0.1
		ledge_front.append(front + LEDGE_DEPTH)
		_apply_region(Rect2(l.x - l.z * 0.5, l.y - 0.55, l.z, 0.62), func(px: float, py: float) -> float:
			return _ledge_stamp(l, px, py))
	_gen_holds()
	for i in hold_pos.size():
		_apply_hold(i, 1.0)
	_patina()
	_soften()
	_col = _cbase.duplicate()
	for i in hold_pos.size():
		_place_hold(i)
		_paint(i)
	_himg = Image.create_from_data(_w, _hh, false, Image.FORMAT_RF, _h.to_byte_array())
	_himg.convert(Image.FORMAT_RH)
	_htex = ImageTexture.create_from_image(_himg)
	_cimg = Image.create_from_data(_w, _hh, false, Image.FORMAT_RGBA8, _col)
	_ctex = ImageTexture.create_from_image(_cimg)


const LICHEN := [Color(0.6, 0.63, 0.45), Color(0.55, 0.6, 0.56), Color(0.7, 0.57, 0.42)]  # tons sourds
var _clean := PackedByteArray()  # 1 là où les grimpeurs ont nettoyé la roche (autour des prises)


## Adoucit la carte de hauteur (flou 1-2-1) : les arêtes restent franches mais sans marches d'escalier en diagonale.
func _soften() -> void:
	var src := _h.duplicate()
	for j in range(1, _hh - 1):
		for i in range(1, _w - 1):
			var a := j * _w + i
			_h[a] = (src[a] * 4.0 + (src[a - 1] + src[a + 1] + src[a - _w] + src[a + _w]) * 2.0 + src[a - _w - 1] + \
					src[a - _w + 1] + src[a + _w - 1] + src[a + _w + 1]) / 16.0


## Patine du temps, par bandes réparties sur les cœurs : creux plus sombres, coulées sous les rebords,
## lichens (vert-jaune, gris-vert, orange) sauf sur les prises, que les grimpeurs nettoient.
func _patina() -> void:
	_clean.resize(_w * _hh)
	_clean.fill(0)
	for i in hold_pos.size():
		var c := _hx[i]
		for j in range(maxi(0, int((c.y - 0.2 - FY0) / FSTEP)), mini(_hh, int((c.y + 0.1 - FY0) / FSTEP) + 1)):
			for k in range(maxi(0, int((c.x - 0.22 + FX) / FSTEP)), mini(_w, int((c.x + 0.22 + FX) / FSTEP) + 1)):
				_clean[j * _w + k] = 1
	var bands := 32
	_bands_c.resize(bands)
	var task := WorkerThreadPool.add_group_task(_patina_band.bind(bands), bands)
	WorkerThreadPool.wait_for_group_task_completion(task)
	_cbase = PackedByteArray()
	for b in bands:
		_cbase.append_array(_bands_c[b])
	_bands_c.clear()
	_clean = PackedByteArray()


func _patina_band(b: int, bands: int) -> void:
	var lich := FastNoiseLite.new()
	lich.seed = 11
	lich.frequency = 0.8
	lich.fractal_octaves = 3
	var j0 := _hh * b / bands
	var j1 := _hh * (b + 1) / bands
	var cc := _cbase.slice(j0 * _w * 4, j1 * _w * 4)
	for i in range(2, _w - 2):
		var x := -FX + i * FSTEP
		# coulées : on remonte la colonne pour trouver le dernier rebord au-dessus (jusqu'à 80 cm)
		var since := 99.0
		var strength := 0.0
		var jt := mini(_hh - 3, j1 + 32)
		for j in range(jt, j0 - 1, -1):
			if j < 3:
				break
			var a := j * _w + i
			var drop := _h[a - _w] - _h[a + _w]
			if drop > 0.03:
				since = 0.0
				strength = clampf(drop * 6.0, 0.0, 1.0)
			else:
				since += FSTEP
			if j >= j1:
				continue
			var y := FY0 + j * FSTEP
			var o := ((j - j0) * _w + i) * 4
			var col := Color(cc[o] / 255.0, cc[o + 1] / 255.0, cc[o + 2] / 255.0)
			# creux plus sombres, bosses un peu plus claires
			var avg := (_h[a - 3] + _h[a + 3] + _h[a - 3 * _w] + _h[a + 3 * _w]) * 0.25 if j > 3 and j < _hh - 4 else _h[a]
			col *= clampf(1.0 - (avg - _h[a]) * 6.0, 0.6, 1.08)
			var clean := _clean[a] == 1
			# coulée : traînées verticales sous le rebord
			if not clean and since < 0.8:
				var stripe := 0.5 + 0.5 * sin(x * 70.0 + sin(x * 13.0) * 3.0)
				var st := strength * (1.0 - since / 0.8) * stripe
				col = col.lerp(Color(0.36, 0.34, 0.31), st * 0.45)
			# lichens en taches, bords irréguliers
			if not clean:
				var m := lich.get_noise_2d(x, y)
				if m > 0.24:
					var kind := 1 if m < 0.34 else 0
					if m > 0.42 and fposmod(floor(x * 0.7) + floor(y * 0.5), 5.0) < 1.0:
						kind = 2  # orange, rare
					var edge := clampf((m - 0.24) * 10.0, 0.0, 1.0)
					var dots := fposmod(sin(i * 12.9898 + j * 78.233) * 43758.5453, 1.0)
					if dots < edge:
						col = col.lerp(LICHEN[kind], 0.55)
			cc[o] = int(clampf(col.r, 0.0, 1.0) * 255.0)
			cc[o + 1] = int(clampf(col.g, 0.0, 1.0) * 255.0)
			cc[o + 2] = int(clampf(col.b, 0.0, 1.0) * 255.0)
	_bands_lock.lock()
	_bands_c[b] = cc
	_bands_lock.unlock()


var _bands_h: Array = []
var _bands_c: Array = []
var _bands_lock := Mutex.new()


## Une bande de lignes de la carte : hauteur de la roche nue et couleur.
func _bake_band(b: int, bands: int) -> void:
	var j0 := _hh * b / bands
	var j1 := _hh * (b + 1) / bands
	var hh := PackedFloat32Array()
	var cc := PackedByteArray()
	hh.resize((j1 - j0) * _w)
	cc.resize((j1 - j0) * _w * 4)
	for j in range(j0, j1):
		var y := FY0 + j * FSTEP
		for i in _w:
			var x := -FX + i * FSTEP
			var f := _facet(x, y)
			var a := (j - j0) * _w + i
			hh[a] = _base_from(x, y, f)
			# granit : chaque bloc sa nuance (plus chaud ou plus froid), joints, diaclases et fissure plus sombres
			var hsh := fposmod(sin(f.z * 12.9898) * 43758.5453, 1.0)
			var g := 0.94 + 0.12 * hsh
			if f.y < 0.02:
				g *= 0.75
			for k in JOINTS.size():
				if absf(x - joint_x(k, y)) < 0.04:
					g *= 0.55
			if in_crack(y) and absf(x - crack_x(y)) < 0.12:
				g *= 0.6
			var warm := 0.04 * (hsh - 0.5)
			cc[a * 4] = int(clampf(GRANITE.r * g * (1.0 + warm), 0.0, 1.0) * 255.0)
			cc[a * 4 + 1] = int(clampf(GRANITE.g * g, 0.0, 1.0) * 255.0)
			cc[a * 4 + 2] = int(clampf(GRANITE.b * g * (1.0 - warm), 0.0, 1.0) * 255.0)
			cc[a * 4 + 3] = 255
	_bands_lock.lock()
	_bands_h[b] = hh
	_bands_c[b] = cc
	_bands_lock.unlock()


## Ajoute f(x, y) à la carte de hauteur sur un rectangle (m).
func _apply_region(r: Rect2, f: Callable) -> void:
	var i0 := maxi(0, int((r.position.x + FX) / FSTEP))
	var i1 := mini(_w - 1, int(ceil((r.end.x + FX) / FSTEP)))
	var j0 := maxi(0, int((r.position.y - FY0) / FSTEP))
	var j1 := mini(_hh - 1, int(ceil((r.end.y - FY0) / FSTEP)))
	for j in range(j0, j1 + 1):
		var y := FY0 + j * FSTEP
		for i in range(i0, i1 + 1):
			_h[j * _w + i] += f.call(-FX + i * FSTEP, y)


## Sculpte (sign = 1) ou efface (sign = -1) la prise i.
func _apply_hold(i: int, sign: float) -> void:
	if hold_shape[i] < 0:
		return
	var rr := _reach_of(i)
	var c := _hx[i]
	_apply_region(Rect2(c.x - rr, c.y - rr, rr * 2.0, rr * 2.0), func(px: float, py: float) -> float:
		return sign * _stamp(i, px, py))


## Point de saisie : sur le bord (arêtes, écailles), au sommet (cristal, pincée).
func _place_hold(i: int) -> void:
	var c := _hx[i]
	if hold_shape[i] < 0:  # bord de bloc : on tient sur le dessus de la partie qui avance
		hold_n[i] = normal(c.x, c.y - 0.05)
		hold_pos[i] = Vector3(c.x, c.y, depth(c.x, c.y - 0.03) + 0.01)
		return
	var p: Vector4 = SHAPE[hold_shape[i]]
	var y := c.y if hold_shape[i] != S_ECAILLE else c.y - 0.01
	var n := normal(c.x, c.y - 0.04)
	hold_n[i] = n
	hold_pos[i] = Vector3(c.x, y, depth(c.x, y - 0.012) + 0.01)
	if hold_shape[i] == S_CRISTAL or hold_shape[i] == S_PINCEE:
		hold_pos[i] = surface(c.x, c.y) + n * 0.01
	if p.x <= 0.0:
		hold_pos[i] = surface(c.x, c.y)


## Couleur d'une prise : teinte de qualité, écaille repérée (rousse et fendue), magnésie sur le dessus.
func _paint(i: int) -> void:
	var rr := _reach_of(i)
	var c := _hx[i]
	var i0 := maxi(0, int((c.x - rr + FX) / FSTEP))
	var i1 := mini(_w - 1, int(ceil((c.x + rr + FX) / FSTEP)))
	var j0 := maxi(0, int((c.y - rr - FY0) / FSTEP))
	var j1 := mini(_hh - 1, int(ceil((c.y + rr - FY0) / FSTEP)))
	var a: float = (SHAPE[maxi(hold_shape[i], 0)] as Vector4).x * _size[i]
	var tint := Color(1, 1, 1) * float(Q_TINT[hold_q[i]])
	if hold_q[i] == FRIABLE and hold_known[i]:
		tint = FRIABLE_SEEN
	for j in range(j0, j1 + 1):
		var y := FY0 + j * FSTEP
		for k in range(i0, i1 + 1):
			var x := -FX + k * FSTEP
			var o := (j * _w + k) * 4
			var s := _stamp(i, x, y) / a if hold_alive[i] else 0.0
			if hold_shape[i] < 0:  # bord de bloc : bande sous le bord
				var d := Vector2(x, y) - _hx[i]
				s = 0.0 if not hold_alive[i] else clampf(1.0 - absf(d.x) / 0.14, 0.0, 1.0) * \
						(1.0 if d.y > -0.07 and d.y < 0.015 else 0.0)
			var t := Color(1, 1, 1).lerp(tint, clampf(s * 2.0, 0.0, 1.0))
			var col := Color(_cbase[o] / 255.0, _cbase[o + 1] / 255.0, _cbase[o + 2] / 255.0) * t
			var uv := _uv(i, x, y)
			if hold_alive[i] and hold_q[i] == FRIABLE and hold_known[i] and s > 0.2 \
					and absf(uv.y + 0.06 + 0.012 * sin(uv.x * 60.0)) < 0.012:
				col = col * 0.35  # fente sous l'écaille
			if hold_alive[i] and hold_chalk[i] and s > 0.3 and uv.y > -0.06:  # magnésie, en voile irrégulier
				var m := 0.35 + 0.35 * fposmod(sin(k * 1.7 + j * 2.3) * 43758.5453, 1.0)
				col = col.lerp(Color(0.95, 0.95, 0.93), m)
			_col[o] = int(clampf(col.r, 0.0, 1.0) * 255.0)
			_col[o + 1] = int(clampf(col.g, 0.0, 1.0) * 255.0)
			_col[o + 2] = int(clampf(col.b, 0.0, 1.0) * 255.0)


func _upload_color() -> void:
	_cimg.set_data(_w, _hh, false, Image.FORMAT_RGBA8, _col)
	_ctex.update(_cimg)


func _upload_height() -> void:
	var img := Image.create_from_data(_w, _hh, false, Image.FORMAT_RF, _h.to_byte_array())
	img.convert(Image.FORMAT_RH)
	_htex.update(img)


# --- Maillages ---

var _lich: FastNoiseLite


## Couleur du granit hors du couloir, même recette que la carte de couleur du couloir (nuance par bloc, joints,
## diaclases, fissure, lichens), pour que toute la paroi ait le même dessin. fx : x des blocs (flancs : bord répété).
## Les traits (joints des blocs, diaclases) ont au moins la largeur d'un texel (st).
func rock_color(x: float, y: float, fx: float, st := 0.025) -> Color:
	if _lich == null:
		_lich = FastNoiseLite.new()
		_lich.seed = 11
		_lich.frequency = 0.8
		_lich.fractal_octaves = 3
	var f := _facet(fx, y)
	var hsh := fposmod(sin(f.z * 12.9898) * 43758.5453, 1.0)
	var g := 0.94 + 0.12 * hsh
	if f.y < maxf(0.02, st * 0.6):
		g *= 0.75
	for k in JOINTS.size():
		if absf(x - joint_x(k, y)) < maxf(0.04, st):
			g *= 0.55
	var warm := 0.04 * (hsh - 0.5)
	var col := Color(GRANITE.r * g * (1.0 + warm), GRANITE.g * g, GRANITE.b * g * (1.0 - warm))
	var m := _lich.get_noise_2d(x, y)
	if m > 0.24:
		var kind := 1 if m < 0.34 else 0
		if m > 0.42 and fposmod(floor(x * 0.7) + floor(y * 0.5), 5.0) < 1.0:
			kind = 2
		col = col.lerp(LICHEN[kind], 0.55 * clampf((m - 0.24) * 10.0, 0.0, 1.0))
	return col


## Hors du couloir : même rendu que le couloir (rock.gdshader, carte de hauteur et de couleur cuites), sans prises,
## en bandes de chaque côté : fines (5 cm) jusqu'à 14 m, plus grossières (12 cm) sur les flancs qui tournent.
func _build_coarse() -> void:
	rock_color(0.0, 0.0, 0.0)  # prépare le bruit des lichens avant les fils de calcul
	for side in [-1.0, 1.0]:
		_build_strip(FX - 0.2, STRIP_IN, side, 0.05, 0.1)
		_build_strip(STRIP_IN - 0.3, STRIP_OUT, side, 0.12, 0.25)
	_build_summit()


const STRIP_IN := 14.0
const STRIP_OUT := 56.0
const STRIP_Y0 := -2.0


## Hors des ±8 m, la paroi tourne vers l'arrière en flancs de montagne (le couloir devient une proue).
func flank_depth(x: float, y: float) -> float:
	var e := maxf(absf(x) - X_MAX, 0.0)
	return base_depth(x, y) - 0.012 * e * e - 0.3 * e + noise.get_noise_2d(x * 0.25, y * 0.25) * 1.8 * minf(e / 6.0, 1.0)


## Une bande de paroi de |x| = a à |x| = b du côté donné : cartes cuites en parallèle, grille déplacée par le shader.
func _build_strip(a: float, b: float, side: float, st: float, vst: float) -> void:
	var x0: float = a if side > 0.0 else -b
	var w := int(ceil((b - a) / st)) + 1
	var hh := int(ceil((TOP + 0.5 - STRIP_Y0) / st)) + 1
	var hs := PackedFloat32Array()
	hs.resize(w * hh)
	var cs := PackedByteArray()
	cs.resize(w * hh * 4)
	var bands := 16
	var job := func(k: int) -> void:
		for j in range(hh * k / bands, hh * (k + 1) / bands):
			var y := STRIP_Y0 + j * st
			for i in w:
				var x := x0 + i * st
				var o := j * w + i
				hs[o] = flank_depth(x, minf(y, TOP)) - (0.03 if absf(x) < FX else 0.0)
				var c := rock_color(x, y, x, st)
				cs[o * 4] = int(clampf(c.r, 0.0, 1.0) * 255.0)
				cs[o * 4 + 1] = int(clampf(c.g, 0.0, 1.0) * 255.0)
				cs[o * 4 + 2] = int(clampf(c.b, 0.0, 1.0) * 255.0)
				cs[o * 4 + 3] = 255
	var task := WorkerThreadPool.add_group_task(job, bands)
	WorkerThreadPool.wait_for_group_task_completion(task)
	var himg := Image.create_from_data(w, hh, false, Image.FORMAT_RF, hs.to_byte_array())
	himg.convert(Image.FORMAT_RH)
	var cimg := Image.create_from_data(w, hh, false, Image.FORMAT_RGBA8, cs)
	cimg.generate_mipmaps()
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/rock.gdshader")
	m.set_shader_parameter("height_tex", ImageTexture.create_from_image(himg))
	m.set_shader_parameter("color_tex", ImageTexture.create_from_image(cimg))
	m.set_shader_parameter("origin", Vector2(x0, STRIP_Y0))
	m.set_shader_parameter("extent", Vector2((w - 1) * st, (hh - 1) * st))
	m.set_shader_parameter("texel", Vector2(1.0 / (w - 1), 1.0 / (hh - 1)))
	m.set_shader_parameter("cut_y", TOP + 0.03)
	var nx := int(ceil((w - 1) * st / vst)) + 1
	var ny := int(ceil((hh - 1) * st / vst)) + 1
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	for j in ny:
		for i in nx:
			verts.append(Vector3(minf(x0 + i * vst, x0 + (w - 1) * st), minf(STRIP_Y0 + j * vst, STRIP_Y0 + (hh - 1) * st), 0.0))
	for j in ny - 1:
		for i in nx - 1:
			var p := j * nx + i
			var c := p + nx
			idx.append_array([p, c, p + 1, c, c + 1, p + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var zmin := INF
	var zmax := -INF
	for v in hs:
		zmin = minf(zmin, v)
		zmax = maxf(zmax, v)
	mesh.custom_aabb = AABB(Vector3(x0, STRIP_Y0, zmin - 0.5), Vector3((w - 1) * st, (hh - 1) * st, zmax - zmin + 1.0))
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	add_child(mi)


## Plateau du sommet : part du bord de la paroi (petite corniche) et monte doucement vers l'arrière.
func summit_point(x: float, d: float) -> Vector3:
	var y := TOP + 0.02 + 0.06 * d + 4.0 * smoothstep(8.0, 60.0, d) \
			+ noise.get_noise_2d(x * 0.15, d * 0.15 + 40.0) * 1.5 * minf(d / 6.0, 1.0)
	return Vector3(x, y, flank_depth(x, TOP) + 0.3 - d)


func _build_summit() -> void:
	var ds := [0.0, 0.25, 0.6, 1.0, 1.6, 2.4, 3.4, 4.6, 6.0]  # corniche ; le plateau est dans Mountain
	var nx := 101
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for j in ds.size():
		for i in nx:
			var x := -50.0 + i
			verts.append(summit_point(x, ds[j]))
			var v := noise.get_noise_2d(x * 0.3 + 50.0, ds[j] * 0.3)
			var edge := clampf(1.0 - ds[j] / 1.0, 0.0, 1.0)  # éboulis et roche au bord
			if v > 0.45:
				cols.append(Color(0.0, 0.3, 0.7, 0.0))
			elif v > 0.3 or edge > 0.0:
				cols.append(Color(0.3 * (1.0 - edge), 0.7, 0.3 * edge, 0.0))
			else:
				cols.append(Color(1.0, 0.0, 0.0, 0.0))
	for j in ds.size() - 1:
		for i in nx - 1:
			var a := j * nx + i
			var c := a + nx
			idx.append_array([a, c, a + 1, a + 1, c, c + 1])
	add_child(_terrain_mesh(verts, idx, Color(), cols))


func _terrain_mesh(verts: PackedVector3Array, idx: PackedInt32Array, col: Color,
		cols := PackedColorArray()) -> MeshInstance3D:
	if cols.is_empty():
		cols.resize(verts.size())
		cols.fill(col)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var st := SurfaceTool.new()
	st.create_from_arrays(arr)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = Toon.terrain()
	return mi


## Couloir : grilles planes découpées en tranches ; le shader les déplace selon la carte de hauteur.
func _build_fine() -> void:
	_rock_mat = ShaderMaterial.new()
	_rock_mat.shader = preload("res://shaders/rock.gdshader")
	_rock_mat.set_shader_parameter("height_tex", _htex)
	_rock_mat.set_shader_parameter("color_tex", _ctex)
	_rock_mat.set_shader_parameter("origin", Vector2(-FX, FY0))
	_rock_mat.set_shader_parameter("extent", Vector2((_w - 1) * FSTEP, (_hh - 1) * FSTEP))
	_rock_mat.set_shader_parameter("texel", Vector2(1.0 / (_w - 1), 1.0 / (_hh - 1)))
	_rock_mat.set_shader_parameter("cut_y", TOP + 0.03)
	var j0 := 0
	while j0 < _hh - 1:
		var j1 := mini(j0 + CHUNK_ROWS, _hh - 1)
		var verts := PackedVector3Array()
		var idx := PackedInt32Array()
		var zmin := INF
		var zmax := -INF
		for j in range(j0, j1 + 1):
			for i in _w:
				verts.append(Vector3(-FX + i * FSTEP, FY0 + j * FSTEP, 0.0))
				var d := _h[j * _w + i]
				zmin = minf(zmin, d)
				zmax = maxf(zmax, d)
		var rows := j1 - j0
		for j in rows:
			for i in _w - 1:
				var a := j * _w + i
				var c := a + _w
				idx.append_array([a, c, a + 1, c, c + 1, a + 1])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_INDEX] = idx
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var y0 := FY0 + j0 * FSTEP
		mesh.custom_aabb = AABB(Vector3(-FX, y0, zmin - 0.5), Vector3(2.0 * FX, rows * FSTEP, zmax - zmin + 1.0))
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = _rock_mat
		add_child(mi)
		j0 = j1


## Touffes d'herbe dans les diaclases, la fissure, les joints des blocs et sur les vires.
func _build_grass() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var spots: Array[Vector2] = []
	for k in JOINTS.size():
		var y := 0.5
		while y < 29.5:
			if rng.randf() < 0.45:
				spots.append(Vector2(joint_x(k, y), y))
			y += rng.randf_range(0.4, 1.0)
	var y2 := 21.6
	while y2 < 27.4:
		if rng.randf() < 0.5:
			spots.append(Vector2(crack_x(y2) + rng.randf_range(-0.04, 0.04), y2))
		y2 += rng.randf_range(0.3, 0.7)
	for l: Vector3 in LEDGES:
		for k in 9:
			spots.append(Vector2(l.x + rng.randf_range(-0.45, 0.45) * l.z, l.y + 0.01))
	for k in 2500:  # joints entre blocs
		var x := rng.randf_range(-2.9, 2.9)
		var y := rng.randf_range(0.3, 29.6)
		if _facet(x, y).y < 0.012 and rng.randf() < 0.5:
			spots.append(Vector2(x, y))
	var keep: Array[Vector2] = []
	for p in spots:
		if _free(p.x, p.y, 0.12):
			keep.append(p)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _tuft_mesh(rng)
	mm.instance_count = keep.size()
	for k in keep.size():
		var p := keep[k]
		var n := normal(p.x, p.y)
		var up := (Vector3.UP * 0.75 + n * 0.45).normalized()
		var side := up.cross(n).normalized()
		if side.length() < 0.1:
			side = Vector3.RIGHT
		var b := Basis(side, up, side.cross(up)).rotated(up, rng.randf() * TAU) * rng.randf_range(0.7, 1.3)
		mm.set_instance_transform(k, Transform3D(b, Vector3(p.x, p.y, depth(p.x, p.y) - 0.01)))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = Toon.mat(Color.WHITE, 0.0, true)
	add_child(mi)


func _tuft_mesh(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 7:
		var a := rng.randf() * TAU
		var dir := Vector3(cos(a), 0.0, sin(a))
		var h := rng.randf_range(0.14, 0.28)
		var tip := dir * rng.randf_range(0.03, 0.08) + Vector3.UP * h
		var side := dir.cross(Vector3.UP) * 0.009
		var base := Color(0.25, 0.38, 0.18)
		var top := Color(0.62, 0.7, 0.32)
		for tri in [[-side, side, tip], [side, -side, tip]]:  # deux faces
			for v in 3:
				st.set_color(top if v == 2 else base)
				st.add_vertex(tri[v])
	st.generate_normals()
	return st.commit()


func _build_rings() -> void:
	var t := TorusMesh.new()
	t.inner_radius = 0.07
	t.outer_radius = 0.09
	t.rings = 16
	t.ring_segments = 4
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_rings.transform_format = MultiMesh.TRANSFORM_3D
	_rings.use_colors = true
	_rings.mesh = t
	_rings.instance_count = 96
	_rings.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _rings
	mmi.material_override = m
	add_child(mmi)


# --- Interface avec le grimpeur ---

func hold_color(i: int) -> Color:
	if hold_q[i] == FRIABLE and hold_known[i]:
		return GRANITE * FRIABLE_SEEN
	return GRANITE * float(Q_TINT[hold_q[i]])


func reveal(i: int) -> void:
	hold_known[i] = true
	if hold_alive[i]:
		_paint(i)
		_upload_color()


## Une main est passée par là : traces de magnésie.
func chalk(i: int) -> void:
	if not hold_chalk[i]:
		hold_chalk[i] = true
		_paint(i)
		_upload_color()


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




## Surbrillance : index -> 1 (à portée) ou 2 (sera saisie au relâché) : anneaux autour des prises.
func set_lit(levels: Dictionary) -> void:
	_lit = levels
	var k := 0
	for i: int in levels:
		if k >= _rings.instance_count:
			break
		var n := hold_n[i]
		var b := Basis.looking_at(-n, Vector3.UP) * Basis(Vector3.RIGHT, PI * 0.5)
		var s := 1.0 if levels[i] == 2 else 0.75
		_rings.set_instance_transform(k, Transform3D(b.scaled(Vector3.ONE * s), hold_pos[i] + n * 0.02))
		_rings.set_instance_color(k, Color(1.0, 0.9, 0.3, 0.95) if levels[i] == 2 else Color(1.0, 0.95, 0.7, 0.45))
		k += 1
	_rings.visible_instance_count = k


func break_hold(i: int) -> Vector3:
	hold_alive[i] = false
	_apply_hold(i, -1.0)
	_paint(i)
	_upload_height()
	_upload_color()
	_lit.erase(i)
	return hold_pos[i]


## Remet les prises cassées (nouvel essai). Les friables repérées et la magnésie restent.
func restore() -> void:
	var changed := false
	for i in hold_pos.size():
		if not hold_alive[i]:
			hold_alive[i] = true
			_apply_hold(i, 1.0)
			_paint(i)
			changed = true
		hold_stress[i] = 0.0
	if changed:
		_upload_height()
		_upload_color()
	set_lit({})


## Vire sous le point p (ou -1).
func ledge_at(p: Vector3) -> int:
	for k in LEDGES.size():
		var l: Vector3 = LEDGES[k]
		if absf(p.x - l.x) < l.z * 0.5 - 0.1 and absf(p.y - l.y) < 0.25:
			return k
	return -1


func ledge_anchor(k: int, x: float) -> Vector3:
	var l: Vector3 = LEDGES[k]
	x = clampf(x, l.x - l.z * 0.5 + 0.1, l.x + l.z * 0.5 - 0.1)
	return Vector3(x, l.y + 0.03, base_depth(x, l.y) + LEDGE_DEPTH * 0.55)
