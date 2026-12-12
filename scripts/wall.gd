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
const FLANK_X := 31.0  # la falaise reste de face jusque-là (grimpable), puis tourne
const STEP := 0.2     # maille de la surface grossière (hors couloir)
const STEP_Y := 0.1
const CELL := 0.5     # grille de recherche des prises
const FX := 30.0      # demi-largeur de la falaise sculptée (prises), calculée une fois puis gardée en cache
const CLIMB_X := 29.0 # on peut commencer à grimper jusque-là
const PATCH := Vector2(6.0, 8.0)  # maillage fin (2,5 cm) qui suit le grimpeur ; ailleurs maille de 10 cm
const COARSE := 4     # maille du maillage grossier, en pixels de la carte
const FSTEP := 0.025  # maille de la carte de hauteur du couloir
const FY0 := -1.0
const CHUNK_ROWS := 100

enum { BONNE, MOYENNE, FRIABLE, BAC, LISSE }  # LISSE : roche sans prise (main) ou adhérence verticale (pied)
const GRIP := [1.0, 0.8, 0.85, 2.2, 0.4]  # une prise moyenne fatigue comme si elle portait 1/0,8 du poids ; un bac repose
## Teinte légère par qualité : bonne et bac un peu plus clairs, moyenne plus sombre ;
## une friable ressemble à une bonne prise tant qu'on ne l'a pas repérée.
const Q_TINT := [1.12, 0.9, 1.12, 1.15, 1.0]
const FRIABLE_SEEN := Color(1.1, 0.8, 0.66)  # roche plus rousse : écaille repérée
const GRANITE := Color(0.56, 0.545, 0.51)  # PAL_ROCK de style.gdshaderinc
## Formes des prises sculptées.
enum { S_BAC, S_ARETE, S_ECAILLE, S_REGLETTE, S_CRISTAL, S_PINCEE }
## Relief de chaque forme : saillie, demi-largeur, hauteur sous le bord, retombée au-dessus (m).
const SHAPE := [Vector4(0.11, 0.22, 0.22, 0.035), Vector4(0.06, 0.16, 0.12, 0.025), Vector4(0.04, 0.16, 0.13, 0.015),
		Vector4(0.03, 0.13, 0.06, 0.02), Vector4(0.028, 0.035, 0.035, 0.0), Vector4(0.045, 0.025, 0.12, 0.0)]
## Vires : terrasses naturelles (x du centre, hauteur du dessus, largeur).
const LEDGES := [Vector3(0.2, 11.7, 3.0), Vector3(-0.3, 21.8, 2.6), Vector3(-9.5, 7.5, 3.5), Vector3(10.5, 13.6, 3.0),
		Vector3(-15.0, 18.5, 3.0), Vector3(17.0, 24.2, 3.5), Vector3(-21.0, 12.0, 3.0)]  # x, y, largeur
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
# Blocs du granit, comme dans la nature : deux familles de joints. Bancs horizontaux (lits de décollement)
# ondulés et d'épaisseur variable ; joints verticaux penchés qui ne traversent que quelques bancs.
var _bands := PackedFloat32Array()  # par limite de banc : y, amplitude et fréquence lentes, phase, petite ondulation
var _vj := PackedFloat32Array()     # par joint vertical : x, pente, longueur des séries de bancs, décalage
var _lit := {}
var ledge_front := PackedFloat32Array()  # z du bord avant de chaque vire

# carte de hauteur et de couleur du couloir
var _x0 := -FX  # bord gauche de la fenêtre sculptée
var version := 0  # change quand la fenêtre se déplace (les indices de prises changent)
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
	_build_ledges()
	if not _load_cache():
		_bake()
		_save_cache()
	_h_base = _h.duplicate()
	_load_edits()
	_make_textures()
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
	var r := RandomNumberGenerator.new()
	r.seed = 2027
	var y := -4.0
	while y < TOP + 5.0:
		_bands.append_array([y, r.randf_range(0.03, 0.22), r.randf_range(0.04, 0.12), r.randf() * TAU,
				r.randf_range(0.0, 0.05), r.randf_range(0.5, 1.2)])
		if y > 12.0 and y < 17.0:
			y += r.randf_range(2.0, 3.5)   # dalle : grands pans
		elif y > 17.0 and y < 22.0:
			y += r.randf_range(0.6, 1.3)   # dévers : bancs serrés, rebords
		else:
			y += r.randf_range(1.0, 3.2)
	var x := OUT_X0
	while x < -OUT_X0:
		_vj.append_array([x, r.randf_range(-0.15, 0.15), float(r.randi_range(1, 4)), float(r.randi_range(0, 3))])
		x += r.randf_range(1.0, 4.5)


const OUT_X0 := -64.0  # les joints couvrent toute la falaise
const BAND_N := 6
const VJ_N := 4


func _band_y(k: int, x: float) -> float:
	var o := k * BAND_N
	return _bands[o] + _bands[o + 1] * sin(x * _bands[o + 2] + _bands[o + 3]) + _bands[o + 4] * sin(x * _bands[o + 5] + k)


## Banc qui contient (x, y) : indice de sa limite basse.
func _band_at(x: float, y: float) -> int:
	var n := _bands.size() / BAND_N
	var lo := 0
	var hi := n - 1
	while hi - lo > 1:
		var m := (lo + hi) / 2
		if _bands[m * BAND_N] <= y:
			lo = m
		else:
			hi = m
	var k := lo
	while k > 0 and _band_y(k, x) > y:
		k -= 1
	while k < n - 2 and _band_y(k + 1, x) <= y:
		k += 1
	return k


## Le joint vertical j coupe-t-il le banc k ? (par séries de quelques bancs, rares dans la dalle)
func _vj_on(j: int, k: int) -> bool:
	var o := j * VJ_N
	var run := int(floor((k + _vj[o + 3]) / _vj[o + 2]))
	var by := _bands[k * BAND_N]
	var p := 0.25 if by > 12.0 and by < 17.0 else 0.45
	return fposmod(sin(j * 12.9898 + run * 78.233) * 43758.5453, 1.0) < p


func _vj_x(j: int, y: float) -> float:
	return _vj[j * VJ_N] + _vj[j * VJ_N + 1] * (y - 15.0)


## Bloc qui contient (x, y) : [banc, joint gauche, x gauche, x droit, y bas, y haut].
func _block_at(x: float, y: float) -> Array:
	var k := _band_at(x, y)
	var n := _vj.size() / VJ_N
	var j := clampi(int((x - OUT_X0) / 2.75), 0, n - 1)
	while j > 0 and _vj_x(j, y) > x:
		j -= 1
	while j < n - 1 and _vj_x(j + 1, y) <= x:
		j += 1
	var jl := j
	while jl > 0 and not _vj_on(jl, k):
		jl -= 1
	var jr := mini(j + 1, n - 1)
	while jr < n - 1 and not _vj_on(jr, k):
		jr += 1
	return [k, jl, _vj_x(jl, y), _vj_x(jr, y), _band_y(k, x), _band_y(k + 1, x)]


## Avancée d'un bloc : la plupart affleurent presque (simple trait), certains font une vraie marche (rebord) ;
## léger basculement et dos arrondi (granit usé).
func _block_v(b: Array, x: float, y: float) -> float:
	var k: int = b[0]
	var h := sin(k * 91.7 + float(b[1]) * 47.3) * 43758.5453
	var r1 := fposmod(h, 1.0)
	var r2 := fposmod(h * 1.37, 1.0)
	var r3 := fposmod(h * 2.11, 1.0)
	var by := (float(b[4]) + float(b[5])) * 0.5
	var a := 0.06
	if by > 12.0 and by < 17.0:
		a = 0.025
	elif by > 17.0 and by < 22.0:
		a = 0.12
	var o := (r1 * 2.0 - 1.0) * a * (1.0 if r2 < 0.3 else 0.2)
	var cx := (float(b[2]) + float(b[3])) * 0.5
	var hw := maxf((float(b[3]) - float(b[2])) * 0.5, 0.3)
	var hh := maxf((float(b[5]) - float(b[4])) * 0.5, 0.3)
	var u := (x - cx) / hw
	var v := (y - by) / hh
	var res := o + (r3 - 0.5) * 0.02 * u + (r2 - 0.35) * 0.03 * v - 0.008 * (u * u + v * v)
	# petits rebords dans le bloc (rides, écailles) : la roche recule au-dessus d'une ligne sinueuse
	var nl := mini(int(hh * 2.0 / (0.45 if a < 0.03 else 0.2)) + 1, 16)  # moins dans la dalle
	for m in nl:
		var hm := fposmod(h * (3.17 + m * 1.91), 1.0)
		var hn := fposmod(h * (5.03 + m * 2.37), 1.0)
		var hp := fposmod(h * (7.41 + m * 0.83), 1.0)
		if hp < 0.25:
			continue
		var lx := cx + (fposmod(h * (9.7 + m * 3.1), 1.0) * 2.0 - 1.0) * hw * 0.8
		var ly := float(b[4]) + (m + 0.2 + 0.6 * hm) / nl * hh * 2.0 + 0.05 * sin(x * (3.0 + hn * 4.0) + m) \
				+ (hn - 0.5) * 0.8 * (x - lx)  # écailles courtes et penchées, pas des strates
		var half := 0.2 + 0.6 * hp
		var span := clampf((half - absf(x - lx)) / 0.12, 0.0, 1.0)
		if span > 0.0:
			res -= (0.016 + 0.025 * hp) * span * smoothstep(ly - 0.01, ly + 0.04, y)  # arrondi : pas de trait d'encre
	return res


## Bloc de granit en (x, y) : (avancée, distance au joint, identifiant du bloc). Les joints sont tracés dans un
## repère déformé par du bruit (lignes sinueuses, blocs irréguliers) et les bancs plongent un peu. Un joint où les
## deux blocs affleurent ne se voit presque pas (distance rendue plus grande) ; seules les vraies marches marquent.
func _facet(x: float, y: float) -> Vector3:
	var wx := x + noise.get_noise_2d(x * 0.18 + 100.0, y * 0.18) * 0.9 + noise.get_noise_2d(x * 0.6, y * 0.6 + 7.0) * 0.2
	var wy := y + noise.get_noise_2d(x * 0.15, y * 0.15 + 50.0) * 0.8 + noise.get_noise_2d(x * 0.5 + 3.0, y * 0.5) * 0.15 \
			+ 0.18 * x  # bancs inclinés
	var b := _block_at(wx, wy)
	var v := _block_v(b, wx, wy)
	var dl := wx - float(b[2])
	var dr := float(b[3]) - wx
	var db := wy - float(b[4])
	var dt := float(b[5]) - wy
	var d := minf(minf(dl, dr), minf(db, dt))
	if d < 0.08:
		var q := Vector2(wx, wy)
		if d == dl:
			q.x = float(b[2]) - 0.01
		elif d == dr:
			q.x = float(b[3]) + 0.01
		elif d == db:
			q.y = float(b[4]) - 0.01
		else:
			q.y = float(b[5]) + 0.01
		var vn := _block_v(_block_at(q.x, q.y), wx, wy)
		if d < 0.03:
			v = lerpf((v + vn) * 0.5, v, smoothstep(0.0, 0.03, d))
		var step := absf(v - vn)
		if step < 0.02:
			d += (0.02 - step) * 2.5  # joint fermé : à peine visible
	return Vector3(v, d, float(int(b[0]) * 1000 + int(b[1])))


## Roche nue, sans les prises sculptées : grandes formes, blocs et joints, fissure et diaclases.
func base_depth(x: float, y: float) -> float:
	return _base_from(x, y, _facet(x, y))


func _base_from(x: float, y: float, f: Vector3) -> float:
	y = clampf(y, -2.0, TOP)
	var d := _profile(y) + 0.3 * sin(x * 0.45 + y * 0.17) + noise.get_noise_2d(x, y) * 0.07 + f.x
	var e := maxf(absf(x) - FLANK_X, 0.0)  # au-delà de la partie grimpable, la paroi tourne vers l'arrière en flancs
	if e > 0.0:
		d += -0.012 * e * e - 0.3 * e + noise.get_noise_2d(x * 0.25, y * 0.25) * 1.8 * minf(e / 6.0, 1.0)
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
	var fx := (x - _x0) / FSTEP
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

## Prises de la fenêtre : celles que la roche offre (bords de blocs), puis les prises sculptées : départ, sommet,
## bacs de repos, écailles friables, et de quoi combler. Tout est tiré d'après l'endroit (même prise au même endroit
## quelle que soit la fenêtre). La difficulté vient de la roche : dalle pauvre, dévers franc, pans lisses presque vides.
func _gen_holds() -> void:
	var lo := _x0 + 0.15
	var hi := _x0 + 2.0 * FX - 0.15
	_detect_natural()
	var fixed: Array[Vector2] = [Vector2(-0.3, 1.8), Vector2(0.32, 1.9), Vector2(-0.25, 1.15),
			Vector2(0.3, 0.65), Vector2(-0.32, 0.55), Vector2(0.05, 1.4), Vector2(-0.05, 2.45)]
	for p in fixed:
		if p.x > lo and p.x < hi:
			_add_hold(p.x, p.y, BONNE, 1.1)
	for k in range(ceili(lo / 0.45), floori(hi / 0.45) + 1):  # sortie au sommet, partout
		_add_hold(k * 0.45, 29.65, BONNE, 1.2)
	var rest := [8.6, 15.2, 18.7, 20.3, 25.0]
	for c in range(floori(lo / 4.0), ceili(hi / 4.0) + 1):  # un bac de repos par section et par colonne de 4 m
		for si in rest.size():
			var r := _rng(c, si, 1)
			var x := -0.5 + c * 4.0 + r.randf_range(-1.5, 1.5)
			var y: float = rest[si] + r.randf_range(-0.5, 0.5)
			if c == 0:
				x = [-0.5, 0.4, -0.2, 0.45, 0.95][si]
				y = rest[si]
			elif r.randf() > 0.6 or _smooth(x, y) > 0.18:
				continue
			if x > lo and x < hi and _free(x, y, 0.3):
				_add_hold(x, y, BAC, 1.0)
	for cx in range(floori(lo), ceili(hi)):  # écailles friables
		for cy in range(1, 29):
			var r := _rng(cx, cy, 3)
			if r.randf() > 0.12:
				continue
			var x := cx + r.randf()
			var y := cy + r.randf()
			if x > lo and x < hi and _free(x, y, 0.3) and not _in_ledge(x, y):
				_add_hold(x, y, FRIABLE, r.randf_range(0.9, 1.15))
	for k in range(ceili(lo / 0.4), floori(hi / 0.4) + 1):  # combler selon la roche
		for m in 73:
			var r := _rng(k, m, 5)
			var px := k * 0.4 + r.randf_range(-0.12, 0.12)
			var py := 0.4 + m * 0.4 + r.randf_range(-0.1, 0.1)
			if r.randf() > _fill_chance(px, py) or px < lo or px > hi:
				continue
			if _free(px, py, 0.5 if absf(px) <= 1.65 else 0.3) and not _in_ledge(px, py) \
					and not (in_crack(py) and absf(px - crack_x(py)) < 0.3):
				var q := BONNE if r.randf() < 0.6 else MOYENNE
				if py > 17.0 and py < 22.0:
					q = BONNE
				_add_hold(px, py, q, r.randf_range(0.9, 1.15))


## Tirage fixé par l'endroit.
static func _rng(a: int, b: int, salt: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash(Vector3i(a, b, salt))
	return r


## Grands pans lisses : presque sans prise (passages très durs ou impossibles sans détour).
func _smooth(x: float, y: float) -> float:
	if absf(x) < 2.0:
		return 0.0  # la voie d'origine reste grimpable
	return noise.get_noise_2d(x * 0.12 + 40.0, y * 0.12)


## Chance qu'un point de la grille de 40 cm reçoive une prise sculptée.
func _fill_chance(x: float, y: float) -> float:
	if absf(x) <= 1.65:
		return 0.35  # la voie d'origine, un peu plus garnie
	var p := 0.08  # on se pose partout : peu de prises taillées, la roche fait le reste
	if y > 12.0 and y < 17.0:
		p = 0.04
	elif y > 17.0 and y < 22.0:
		p = 0.15
	for k in JOINTS.size():
		if absf(x - joint_x(k, y)) < 0.6:
			p = 0.3
	var sm := _smooth(x, y)
	if sm > 0.18:
		p *= 0.04
	elif sm > 0.08:
		p *= 0.4
	return p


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
func _detect_natural() -> void:
	var cand: Array = []
	var i0 := 8
	var i1 := _w - 8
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
	cand.sort_custom(func(p: Array, q: Array) -> bool: return p[0] > q[0] if p[0] != q[0] else p[2] * 100000 + p[1] < q[2] * 100000 + q[1])
	for c: Array in cand:
		var x := _x0 + int(c[1]) * FSTEP
		var y := FY0 + (int(c[2]) + 0.5) * FSTEP
		if _in_ledge(x, y) or not _free(x, y, 0.26) or _smooth(x, y) > 0.18:
			continue
		var drop: float = c[0]
		var q := BAC if drop > 0.11 else (BONNE if drop > 0.05 else MOYENNE)
		_add_hold(x, y, q, 1.0, true)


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
func _add_hold(x: float, y: float, q: int, s: float, natural := false) -> void:
	var rng := _rng(roundi(x * 40.0), roundi(y * 40.0), 7)
	var shape := -1 if natural else _shape_for(q)
	var i := hold_pos.size()
	_hx.append(Vector2(x, y))
	_size.append(clampf(s, 0.85, 1.25))
	_rot.append(0.0 if natural else rng.randf_range(-0.12, 0.12))
	hold_shape.append(shape)
	hold_q.append(q)
	var st: Array = _state.get(Vector2i(roundi(x * 20.0), roundi(y * 20.0)), [true, false, false])
	hold_alive.append(st[0])
	hold_known.append(st[1])
	hold_chalk.append(st[2])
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
		if l.x + l.z * 0.5 < _x0 or l.x - l.z * 0.5 > _x0 + 2.0 * FX:
			continue
		_apply_region(Rect2(l.x - l.z * 0.5, l.y - 0.55, l.z, 0.62), func(px: float, py: float) -> float:
			return _ledge_stamp(l, px, py))
	hold_pos = PackedVector3Array()
	hold_n = PackedVector3Array()
	hold_q = PackedInt32Array()
	hold_alive = []
	hold_known = []
	hold_chalk = []
	hold_shape = PackedInt32Array()
	hold_stress = PackedFloat32Array()
	hold_break = PackedFloat32Array()
	_hx = PackedVector2Array()
	_size = PackedFloat32Array()
	_rot = PackedFloat32Array()
	_grid = {}
	_gen_holds()
	for i in hold_pos.size():
		if hold_alive[i]:
			_apply_hold(i, 1.0)
	_patina()
	_soften()
	_col = _cbase.duplicate()
	for i in hold_pos.size():
		_place_hold(i)
		_paint(i)
	_himg = Image.create_from_data(_w, _hh, false, Image.FORMAT_RF, _h.to_byte_array())
	_himg.convert(Image.FORMAT_RH)
	_cimg = Image.create_from_data(_w, _hh, false, Image.FORMAT_RGBA8, _col)


func _make_textures() -> void:
	_himg.generate_mipmaps()  # carte filtrée au loin : moins de crénelage
	_cimg.generate_mipmaps()
	_htex = ImageTexture.create_from_image(_himg)
	_ctex = ImageTexture.create_from_image(_cimg)


## Bord avant de chaque vire (une fois pour toutes, sur la roche nue).
func _build_ledges() -> void:
	for l: Vector3 in LEDGES:
		var front := -99.0
		var x := l.x - l.z * 0.5
		while x <= l.x + l.z * 0.5:
			front = maxf(front, base_depth(x, l.y))
			x += 0.1
		ledge_front.append(front + LEDGE_DEPTH)


# --- Falaise sculptée calculée une fois (cache), maillage fin qui suit le grimpeur ---

var _state := {}  # Vector2i (position à 5 cm) -> [vivante, friable repérée, magnésie]
var _fine_root: Node3D
var _patch_mat: ShaderMaterial
const CACHE := "user://paroi.cache"


func center() -> float:
	return _fine_root.position.x if _fine_root != null else 0.0


func _key(i: int) -> Vector2i:
	return Vector2i(roundi(_hx[i].x * 20.0), roundi(_hx[i].y * 20.0))


func _save_state(i: int) -> void:
	_state[_key(i)] = [hold_alive[i], hold_known[i], hold_chalk[i]]


## Le maillage fin se place autour du grimpeur (ou du marcheur) : rien à recalculer, la carte couvre tout.
func track(x: float, y := 6.0) -> void:
	if _fine_root == null:
		return
	var px := clampf(snappedf(x, 0.5), _x0 + PATCH.x * 0.5, _x0 + 2.0 * FX - PATCH.x * 0.5)
	var py := clampf(snappedf(y - 1.0, 0.5), FY0 + PATCH.y * 0.5, TOP - PATCH.y * 0.5 + 0.5)
	if _fine_root.position.x == px and _fine_root.position.y == py:
		return
	_fine_root.position = Vector3(px, py, 0.0)
	var h := Vector4(px - PATCH.x * 0.5 + 0.05, py - PATCH.y * 0.5 + 0.05, px + PATCH.x * 0.5 - 0.05, py + PATCH.y * 0.5 - 0.05)
	_rock_mat.set_shader_parameter("hole", h)


func recenter_now(x: float) -> void:
	track(x, 2.0)


# --- Retouches à la main (éditeur de paroi) ---
# Chaque bloc : { t: type, x, y, a: angle (rad), s: échelle } ; fissure : longueur selon s, sens selon a.
# Les blocs sont posés sur la carte de hauteur générée (_h_base) ; la paroi générée et son cache ne changent pas.

const EDIT_FILE := "res://data/voies.json"
const EDIT_FALLBACK := "user://voies.json"
const BLOCKS := ["rebord", "rebord_long", "reglette", "bac", "ecaille", "pincee", "trou", "fissure", "diedre",
		"toit", "vire", "bosse", "creux", "gomme"]
var edits: Array = []
var _h_base := PackedFloat32Array()
var _off := {}  # prises générées effacées par la gomme (et appuis périmés) : plus proposées


func _load_edits() -> void:
	for path in [EDIT_FILE, EDIT_FALLBACK]:
		if FileAccess.file_exists(path):
			var d = JSON.parse_string(FileAccess.get_file_as_string(path))
			if d is Array:
				edits = d
				_apply_edits()
				return


func save_edits() -> void:
	var txt := JSON.stringify(edits, "\t")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://data"))
	for path in [EDIT_FILE, EDIT_FALLBACK]:  # dans le projet (à partager) et une copie de secours dans l'appli
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f != null:
			f.store_string(txt)


## Remplace les retouches et met la paroi à jour (carte de hauteur, appuis, textures).
func set_edits(list: Array) -> void:
	edits = list
	_apply_edits()
	_upload_height()


func _apply_edits() -> void:
	_h = _h_base.duplicate()
	_off.clear()
	for i in hold_pos.size():
		if hold_shape[i] == -2:
			_off[i] = true  # appuis de roche d'avant : périmés
	for pass_i in 2:  # la gomme d'abord, puis les reliefs posés par-dessus
		for b: Dictionary in edits:
			if (b.t == "gomme") != (pass_i == 0):
				continue
			var r := _edit_rect(b)
			var i0 := maxi(0, int((r.position.x - _x0) / FSTEP))
			var i1 := mini(_w - 1, int(ceil((r.end.x - _x0) / FSTEP)))
			var j0 := maxi(0, int((r.position.y - FY0) / FSTEP))
			var j1 := mini(_hh - 1, int(ceil((r.end.y - FY0) / FSTEP)))
			for j in range(j0, j1 + 1):
				var y := FY0 + j * FSTEP
				for k in range(i0, i1 + 1):
					var x := _x0 + k * FSTEP
					var o := j * _w + k
					if b.t == "gomme":
						var w := _edit_soft(b, x, y)
						if w > 0.0:
							_h[o] = lerpf(_h[o], _smooth_rock(x, y), w)
					else:
						_h[o] += _edit_dz(b, x, y)
			if b.t == "gomme":
				for i in holds_in(Vector3(b.x, b.y, 0.0), 0.75 * float(b.s)):
					if _edit_soft(b, hold_pos[i].x, hold_pos[i].y) > 0.5:
						_off[i] = true
	for i in hold_pos.size():  # prises générées : recollées à la roche retouchée
		if not _off.has(i):
			hold_pos[i].z = maxf(hold_pos[i].z, depth(hold_pos[i].x, hold_pos[i].y - 0.01) + 0.01)


## Roche lisse (sans blocs, joints ni prises) : ce que laisse la gomme.
func _smooth_rock(x: float, y: float) -> float:
	var e := maxf(absf(x) - FLANK_X, 0.0)
	return _profile(clampf(y, -2.0, TOP)) + 0.3 * sin(x * 0.45 + y * 0.17) + noise.get_noise_2d(x, y) * 0.07 - 0.012 * e * e


func _edit_rect(b: Dictionary) -> Rect2:
	var r := 0.6 * float(b.s)
	match String(b.t):
		"rebord_long", "diedre", "fissure":
			r = 1.1 * float(b.s)
		"vire", "toit":
			r = 1.4 * float(b.s)
		"bosse", "creux", "gomme":
			r = 1.0 * float(b.s)
	return Rect2(float(b.x) - r, float(b.y) - r, 2.0 * r, 2.0 * r)


func _edit_local(b: Dictionary, x: float, y: float) -> Vector2:
	var d := Vector2(x - float(b.x), y - float(b.y)).rotated(-float(b.a))
	return d / float(b.s)


## Gomme : poids de lissage (1 au centre, s'estompe au bord).
func _edit_soft(b: Dictionary, x: float, y: float) -> float:
	return 1.0 - smoothstep(0.45, 0.75, _edit_local(b, x, y).length())


## Rebord : la roche avance en rampe sous la ligne v = 0, puis recule net au-dessus (on tient le bord).
static func _lip(u: float, v: float, half: float, d: float, t: float) -> float:
	var end := 1.0 - smoothstep(half - 0.04, half + 0.02, absf(u))
	if end <= 0.0 or v < -t or v > 0.012:
		return 0.0
	return d * end * (clampf((v + t) / t, 0.0, 1.0) if v <= 0.0 else 1.0 - v / 0.012)


## Relief d'un bloc (m, vers le grimpeur) au point (x, y).
func _edit_dz(b: Dictionary, x: float, y: float) -> float:
	var q := _edit_local(b, x, y)
	var u := q.x
	var v := q.y
	var sc := float(b.s)
	match String(b.t):
		"rebord":
			return _lip(u, v, 0.14, 0.035, 0.1) * sc
		"rebord_long":
			return _lip(u, v + 0.012 * sin(u * 9.0), 0.45, 0.03, 0.1) * sc
		"reglette":
			return _lip(u, v, 0.1, 0.018, 0.05) * sc
		"bac":
			var cup := -0.025 * exp(-(u * u) / 0.01 - pow((v - 0.03) / 0.025, 2.0))
			return (_lip(u, v, 0.15, 0.065, 0.12) + cup) * sc
		"ecaille":
			return _lip(u, v - 0.25 * u, 0.12, 0.04, 0.16) * sc
		"pincee":
			return 0.055 * exp(-(u * u) / 0.004 - (v * v) / 0.012) * sc
		"trou":
			return -0.05 * exp(-(u * u + v * v) / 0.0016) * sc
		"fissure":
			var t := clampf(v, -0.5, 0.5)
			var dd := Vector2(u, v - t).length()
			var taper := 1.0 - smoothstep(0.35, 0.5, absf(v))
			return -0.09 * taper * exp(-pow(dd / 0.025, 2.0)) * sc
		"diedre":
			var side := smoothstep(-0.015, 0.015, u) * (1.0 - smoothstep(0.85, 1.0, absf(v)))
			return 0.22 * side * (1.0 - smoothstep(0.0, 0.9, u)) * sc
		"toit":
			var body := smoothstep(-0.03, 0.0, v) * (1.0 - smoothstep(0.35, 0.45, v))
			return 0.3 * body * (1.0 - smoothstep(0.9, 1.1, absf(u))) * sc
		"vire":
			var shelf := clampf((v + 0.5) / 0.48, 0.0, 1.0) * (1.0 if v <= 0.0 else maxf(0.0, 1.0 - v / 0.03))
			return 0.32 * shelf * (1.0 - smoothstep(1.0, 1.25, absf(u))) * sc
		"bosse":
			return 0.12 * exp(-(u * u + v * v) / 0.12) * sc
		"creux":
			return -0.12 * exp(-(u * u + v * v) / 0.12) * sc
	return 0.0


## Bloc posé le plus proche de (x, y) à moins de r, ou -1.
func edit_at(x: float, y: float, r := 0.25) -> int:
	var best := -1
	var bd := r
	for k in edits.size():
		var d := Vector2(float(edits[k].x) - x, float(edits[k].y) - y).length()
		if d < bd:
			bd = d
			best = k
	return best


## Clé du cache : à augmenter (GEN) à chaque changement de la forme de la paroi ou des prises.
const GEN := 1


static func _cache_key() -> int:
	return hash([GEN, FX, FSTEP, TOP])


func _load_cache() -> bool:
	if not FileAccess.file_exists(CACHE):
		return false
	var f := FileAccess.open_compressed(CACHE, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return false
	var d = f.get_var()
	if not d is Array or d.size() < 17 or d[0] != _cache_key():
		return false
	_w = d[1]
	_hh = d[2]
	_h = d[3]
	_cbase = d[4]
	_col = d[5]
	hold_pos = d[6]
	hold_n = d[7]
	hold_q = d[8]
	hold_alive = d[9]
	hold_known = d[10]
	hold_chalk = d[11]
	hold_shape = d[12]
	hold_stress = d[13]
	hold_break = d[14]
	_hx = d[15]
	_size = d[16]
	_rot = d[17]
	_grid = {}
	for i in hold_pos.size():
		var key := Vector2i(floori(hold_pos[i].x / CELL), floori(hold_pos[i].y / CELL))
		if not _grid.has(key):
			_grid[key] = []
		_grid[key].append(i)
	_himg = Image.create_from_data(_w, _hh, false, Image.FORMAT_RF, _h.to_byte_array())
	_himg.convert(Image.FORMAT_RH)
	_cimg = Image.create_from_data(_w, _hh, false, Image.FORMAT_RGBA8, _col)
	return true


func _save_cache() -> void:
	var f := FileAccess.open_compressed(CACHE, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return
	f.store_var([_cache_key(), _w, _hh, _h, _cbase, _col, hold_pos, hold_n, hold_q, hold_alive, hold_known,
			hold_chalk, hold_shape, hold_stress, hold_break, _hx, _size, _rot])


## Meilleur appui de roche autour de p dans la fenêtre (comme Cairn : on se pose partout, la forme décide) :
## rebord avec la roche qui recule au-dessus (bonne prise, bac si profond), bord de côté (latérale), sinon roche lisse :
## adhérence pour un pied (meilleure si la paroi est couchée), presque rien pour une main.
## Rend [position, normale, qualité, profondeur du rebord] ou [] hors de la fenêtre.
func grip_at(p: Vector3, r: float, foot: bool) -> Array:
	var st := 0.05
	var k := int(r / st)
	var bx := p.x
	var by := p.y
	var bs := 0.0
	var best := -INF
	for j in range(-k, k + 1):
		for i in range(-k, k + 1):
			var d := Vector2(i, j).length() * st
			if d > r:
				continue
			var x := p.x + i * st
			var y := p.y + j * st
			if x < _x0 + 0.1 or x > _x0 + 2.0 * FX - 0.1 or y < 0.05 or y > TOP:
				continue
			var z := depth(x, y)
			var up := z - depth(x, y + 0.05)
			var side := maxf(z - depth(x - 0.05, y), z - depth(x + 0.05, y))
			var s := maxf(up, side * 0.6)
			var score := minf(s, 0.09) - d * 0.12
			if score > best:
				best = score
				bx = x
				by = y
				bs = s
	if best == -INF:
		return []
	var q := LISSE
	if bs > 0.07:
		q = BAC
	elif bs > 0.035:
		q = BONNE
	elif bs > 0.015:
		q = MOYENNE
	else:  # rien à tenir : on se pose où l'on vise
		bx = clampf(p.x, _x0 + 0.1, _x0 + 2.0 * FX - 0.1)
		by = clampf(p.y, 0.05, TOP)
		if foot and big_normal(by).y > 0.12:
			q = MOYENNE  # adhérence sur la dalle
	return [Vector3(bx, by, depth(bx, by - 0.01) + 0.01), normal(bx, by - 0.03), q, bs]


## Appui de roche choisi par grip_at, ajouté comme prise le temps de la fenêtre (forme -2 : rien de sculpté).
func add_contact(g: Array) -> int:
	var i := hold_pos.size()
	var pos: Vector3 = g[0]
	hold_pos.append(pos)
	hold_n.append(g[1])
	hold_q.append(g[2])
	hold_shape.append(-2)
	hold_alive.append(true)
	hold_known.append(false)
	hold_chalk.append(false)
	hold_stress.append(0.0)
	hold_break.append(999.0)
	_hx.append(Vector2(pos.x, pos.y))
	_size.append(0.0)
	_rot.append(0.0)
	var key := Vector2i(floori(pos.x / CELL), floori(pos.y / CELL))
	if not _grid.has(key):
		_grid[key] = []
	_grid[key].append(i)
	return i


## Prise à cet endroit (à 3 cm près), ou -1 : retrouver une prise tenue quand la fenêtre change.
func find_at(p: Vector3) -> int:
	var best := -1
	var bd := 0.03
	for i in holds_in(p, 0.1):
		var d := hold_pos[i].distance_to(p)
		if d < bd:
			bd = d
			best = i
	return best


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
			for k in range(maxi(0, int((c.x - 0.22 - _x0) / FSTEP)), mini(_w, int((c.x + 0.22 - _x0) / FSTEP) + 1)):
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
		var x := _x0 + i * FSTEP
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
			var x := _x0 + i * FSTEP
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
	var i0 := maxi(0, int((r.position.x - _x0) / FSTEP))
	var i1 := mini(_w - 1, int(ceil((r.end.x - _x0) / FSTEP)))
	var j0 := maxi(0, int((r.position.y - FY0) / FSTEP))
	var j1 := mini(_hh - 1, int(ceil((r.end.y - FY0) / FSTEP)))
	for j in range(j0, j1 + 1):
		var y := FY0 + j * FSTEP
		for i in range(i0, i1 + 1):
			_h[j * _w + i] += f.call(_x0 + i * FSTEP, y)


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
	if hold_shape[i] < 0:  # bord de bloc ou appui de roche : la roche telle quelle, seule la magnésie se voit
		if hold_chalk[i] and hold_alive[i]:
			_chalk_spot(_hx[i], i)
		return
	var rr := _reach_of(i)
	var c := _hx[i]
	var i0 := maxi(0, int((c.x - rr - _x0) / FSTEP))
	var i1 := mini(_w - 1, int(ceil((c.x + rr - _x0) / FSTEP)))
	var j0 := maxi(0, int((c.y - rr - FY0) / FSTEP))
	var j1 := mini(_hh - 1, int(ceil((c.y + rr - FY0) / FSTEP)))
	var a: float = (SHAPE[maxi(hold_shape[i], 0)] as Vector4).x * _size[i]
	var tint := Color(1, 1, 1) * float(Q_TINT[hold_q[i]])
	if hold_q[i] == FRIABLE and hold_known[i]:
		tint = FRIABLE_SEEN
	for j in range(j0, j1 + 1):
		var y := FY0 + j * FSTEP
		for k in range(i0, i1 + 1):
			var x := _x0 + k * FSTEP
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
			_col[o] = int(clampf(col.r, 0.0, 1.0) * 255.0)
			_col[o + 1] = int(clampf(col.g, 0.0, 1.0) * 255.0)
			_col[o + 2] = int(clampf(col.b, 0.0, 1.0) * 255.0)
	if hold_alive[i] and hold_chalk[i]:
		_chalk_spot(_hx[i] + Vector2(0.0, 0.01), i)


## Magnésie : petite trace irrégulière (quelques centimètres) là où les doigts se posent, pas un pavé blanc.
func _chalk_spot(c: Vector2, seed_i: int) -> void:
	var i0 := maxi(0, int((c.x - 0.08 - _x0) / FSTEP))
	var i1 := mini(_w - 1, int(ceil((c.x + 0.08 - _x0) / FSTEP)))
	var j0 := maxi(0, int((c.y - 0.06 - FY0) / FSTEP))
	var j1 := mini(_hh - 1, int(ceil((c.y + 0.04 - FY0) / FSTEP)))
	for j in range(j0, j1 + 1):
		for k in range(i0, i1 + 1):
			var d := (Vector2(_x0 + k * FSTEP, FY0 + j * FSTEP) - c) / Vector2(0.065, 0.04)
			var n := fposmod(sin(k * 12.9898 + j * 78.233 + seed_i) * 43758.5453, 1.0)
			var m := (1.0 - smoothstep(0.4, 1.0, d.length() + (n - 0.5) * 0.5)) * (0.25 + 0.3 * n)
			if m <= 0.0:
				continue
			var o := (j * _w + k) * 4
			for ch in 3:
				_col[o + ch] = int(lerpf(_col[o + ch], 240.0, m))


func _upload_color() -> void:
	_cimg.set_data(_w, _hh, false, Image.FORMAT_RGBA8, _col)
	_cimg.generate_mipmaps()
	_ctex.update(_cimg)


func _upload_height() -> void:
	var img := Image.create_from_data(_w, _hh, false, Image.FORMAT_RF, _h.to_byte_array())
	img.convert(Image.FORMAT_RH)
	img.generate_mipmaps()
	_htex.update(img)


# --- Maillages ---

var _lich: FastNoiseLite


## Couleur du granit hors du couloir, même recette que la carte de couleur du couloir (nuance par bloc, joints,
## diaclases, fissure, lichens), pour que toute la paroi ait le même dessin. fx : x des blocs (flancs : bord répété).
## Les traits (joints des blocs, diaclases) ont au moins la largeur d'un texel (st).
func rock_color(x: float, y: float, fx: float, st := 0.025, fc := Vector3.INF) -> Color:
	if _lich == null:
		_lich = FastNoiseLite.new()
		_lich.seed = 11
		_lich.frequency = 0.8
		_lich.fractal_octaves = 3
	var f := _facet(fx, y) if fc == Vector3.INF else fc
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
	for side in [-1.0, 1.0]:  # au-delà de la falaise sculptée
		_build_strip(FX - 0.3, STRIP_MID, side, 0.06, 0.12)
		_build_strip(STRIP_MID - 0.3, STRIP_OUT, side, 0.14, 0.28)
	_build_summit()


const STRIP_IN := 14.0
const STRIP_MID := 32.0
const STRIP_OUT := 56.0
const STRIP_Y0 := -2.0


## Roche nue (les flancs tournent déjà dans base_depth).
func flank_depth(x: float, y: float) -> float:
	return base_depth(x, y)


## Une bande de paroi de |x| = a à |x| = b du côté donné (a négatif : bande centrale), 2 cm en retrait de la fenêtre
## sculptée qui passe devant : cartes cuites en parallèle, grille déplacée par le shader.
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
				var f := _facet(x, minf(y, TOP))
				var d := _base_from(x, minf(y, TOP), f) - 0.02
				for l: Vector3 in LEDGES:
					if absf(x - l.x) < l.z * 0.5 and y > l.y - 0.6 and y < l.y + 0.1:
						d += _ledge_stamp(l, x, y)
				hs[o] = d
				var c := rock_color(x, y, x, st, f)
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
	_rock_mat = _make_rock_mat()
	_patch_mat = _make_rock_mat()
	# maillage grossier (10 cm) sur toute la falaise sculptée, en morceaux pour n'afficher que ce qu'on voit
	var cw := 15.0 / FSTEP  # 15 m par morceau
	var ch := 4.0 / FSTEP
	var j0 := 0
	while j0 < _hh - 1:
		var j1 := mini(j0 + int(ch), _hh - 1)
		var i0 := 0
		while i0 < _w - 1:
			var i1 := mini(i0 + int(cw), _w - 1)
			add_child(_grid_mesh(_x0 + i0 * FSTEP, FY0 + j0 * FSTEP, i1 - i0, j1 - j0, COARSE, _rock_mat, i0, j0))
			i0 = i1
		j0 = j1
	# maillage fin, centré sur son nœud (déplacé par track)
	_fine_root = Node3D.new()
	add_child(_fine_root)
	var n := Vector2i(int(PATCH.x / FSTEP), int(PATCH.y / FSTEP))
	var mi := _grid_mesh(-PATCH.x * 0.5, -PATCH.y * 0.5, n.x, n.y, 1, _patch_mat, -1, -1)
	mi.extra_cull_margin = 2.0
	_fine_root.add_child(mi)
	track(0.0, 2.0)


func _make_rock_mat() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/rock.gdshader")
	m.set_shader_parameter("height_tex", _htex)
	m.set_shader_parameter("color_tex", _ctex)
	m.set_shader_parameter("origin", Vector2(_x0, FY0))
	m.set_shader_parameter("extent", Vector2((_w - 1) * FSTEP, (_hh - 1) * FSTEP))
	m.set_shader_parameter("texel", Vector2(1.0 / (_w - 1), 1.0 / (_hh - 1)))
	m.set_shader_parameter("cut_y", TOP + 0.03)
	return m


## Grille de cols × rows pixels de la carte (pas de step pixels), à partir de (x0, y0) dans le repère du nœud.
## i0, j0 : premier pixel de la carte, pour la boîte englobante (-1 : boîte large, maillage mobile).
func _grid_mesh(x0: float, y0: float, cols: int, rows: int, step: int, mat: ShaderMaterial, i0: int, j0: int) -> MeshInstance3D:
	var nx := cols / step + 1
	var ny := rows / step + 1
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	for j in ny:
		for i in nx:
			verts.append(Vector3(x0 + minf(i * step, cols) * FSTEP, y0 + minf(j * step, rows) * FSTEP, 0.0))
	for j in ny - 1:
		for i in nx - 1:
			var a := j * nx + i
			var c := a + nx
			idx.append_array([a, c, a + 1, c, c + 1, a + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var zmin := -12.0
	var zmax := 4.0
	if i0 >= 0:
		zmin = INF
		zmax = -INF
		for j in range(j0, j0 + rows + 1):
			for i in range(i0, i0 + cols + 1, 2):
				var d := _h[j * _w + i]
				zmin = minf(zmin, d)
				zmax = maxf(zmax, d)
	mesh.custom_aabb = AABB(Vector3(x0, y0, zmin - 0.5), Vector3(cols * FSTEP, rows * FSTEP, zmax - zmin + 1.0))
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	return mi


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
	for k in 12000:  # joints entre blocs
		var x := rng.randf_range(-STRIP_IN, STRIP_IN)
		var y := rng.randf_range(0.3, 29.6)
		if _facet(x, y).y < 0.012 and rng.randf() < 0.5:
			spots.append(Vector2(x, y))
	var keep: Array[Vector2] = []
	for p in spots:
		if absf(p.x) > 2.0 or _free(p.x, p.y, 0.12):
			keep.append(p)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _tuft_mesh(rng)
	mm.instance_count = keep.size()
	for k in keep.size():
		var p := keep[k]
		var n := Vector3((base_depth(p.x - 0.04, p.y) - base_depth(p.x + 0.04, p.y)) / 0.08,
				(base_depth(p.x, p.y - 0.04) - base_depth(p.x, p.y + 0.04)) / 0.08, 1.0).normalized()
		var up := (Vector3.UP * 0.75 + n * 0.45).normalized()
		var side := up.cross(n).normalized()
		if side.length() < 0.1:
			side = Vector3.RIGHT
		var b := Basis(side, up, side.cross(up)).rotated(up, rng.randf() * TAU) * rng.randf_range(0.7, 1.3)
		mm.set_instance_transform(k, Transform3D(b, Vector3(p.x, p.y, base_depth(p.x, p.y) - 0.01)))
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
	_save_state(i)
	if hold_alive[i]:
		_paint(i)
		_upload_color()


## Une main est passée par là : traces de magnésie.
func chalk(i: int) -> void:
	if not hold_chalk[i]:
		hold_chalk[i] = true
		_save_state(i)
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
					if hold_alive[i] and not _off.has(i) and hold_pos[i].distance_to(center) <= radius:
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
	_save_state(i)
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
			_save_state(i)
			_apply_hold(i, 1.0)
			_paint(i)
			changed = true
		hold_stress[i] = 0.0
	for k: Vector2i in _state.keys():  # hors de la fenêtre aussi
		_state[k][0] = true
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
