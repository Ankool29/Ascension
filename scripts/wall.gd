class_name Wall
extends Node3D
## Paroi de granit de 30 m, dans l'esprit de Cairn : une falaise fracturée (bancs, joints, blocs taillés par plans)
## générée hors du jeu (assets_src/make_cliff.py) en maillage fin, avec la carte de hauteur qui en est tirée
## (profondeur z selon x et y, le grimpeur est du côté des z positifs). Les prises naissent de la géométrie :
## là où la roche avance sous un rebord, on tient. Vires et fissure font partie de la roche.
## Sections : départ couché, vertical, dalle, dévers, fissure, sortie.


const TOP := 30.0
const FLANK_X := 31.0  # la falaise reste de face jusque-là (grimpable), puis tourne
const CELL := 0.5     # grille de recherche des prises
const FX := 30.0      # demi-largeur de la falaise sculptée (prises), calculée une fois puis gardée en cache
const CLIMB_X := 29.0 # on peut commencer à grimper jusque-là
const FSTEP := 0.025  # maille de la carte de hauteur du couloir
const FY0 := -1.0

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
var _rings := MultiMesh.new()  # surbrillance des prises à portée


func _ready() -> void:
	noise.seed = 7
	noise.frequency = 0.45
	noise.fractal_octaves = 3
	_build_profile()
	if not _load_cache():
		_bake()
		_save_cache()
	_build_ledges()
	_h_base = _h.duplicate()
	_load_edits()
	_make_textures()
	_build_rock()
	_build_summit()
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


## Roche nue lissée (profil des sections, grands bombements, flancs qui tournent, fissure) : la falaise générée
## (rock/falaise_*.bin) ajoute ses blocs par-dessus ; sert hors de la carte de hauteur (marche, montagne, herbe).
func base_depth(x: float, y: float) -> float:
	y = clampf(y, -2.0, TOP)
	var d := _profile(y) + 0.3 * sin(x * 0.45 + y * 0.17) + noise.get_noise_2d(x, y) * 0.07
	var e := maxf(absf(x) - FLANK_X, 0.0)  # au-delà de la partie grimpable, la paroi tourne vers l'arrière en flancs
	if e > 0.0:
		d += -0.012 * e * e - 0.3 * e + noise.get_noise_2d(x * 0.25, y * 0.25) * 1.8 * minf(e / 6.0, 1.0)
	if in_crack(y):
		var w := clampf(minf(y - 21.5, 27.5 - y), 0.0, 1.0)
		var dx := (x - crack_x(y)) / 0.18
		d -= 0.16 * w * exp(-dx * dx)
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

## Prises : celles que la roche offre (rebords des blocs), dont une partie friable, et la sortie au sommet.
## Rien n'est sculpté : ce qu'on voit est ce qu'on tient (et partout ailleurs, l'appui de roche de grip_at).
func _gen_holds() -> void:
	_detect_natural()
	for i in hold_pos.size():  # écailles friables : rebords qui sonnent creux
		if hold_q[i] != BAC and _rng(roundi(_hx[i].x * 40.0), roundi(_hx[i].y * 40.0), 3).randf() < 0.12:
			hold_q[i] = FRIABLE
	var lo := _x0 + 0.15
	var hi := _x0 + 2.0 * FX - 0.15
	for k in range(ceili(lo / 0.45), floori(hi / 0.45) + 1):  # sortie au sommet, partout
		_add_hold(k * 0.45, 29.65, BONNE, 1.2, true)


## Tirage fixé par l'endroit.
static func _rng(a: int, b: int, salt: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash(Vector3i(a, b, salt))
	return r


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


## Fente où planter un piton près de p (joint ouvert ou fissure : la roche se creuse étroitement) : [position, normale] ou [].
func seam_spot(p: Vector3, r: float) -> Array:
	var best: Array = []
	var bd := r
	var y := p.y - r
	while y <= p.y + r:
		var x := p.x - r
		while x <= p.x + r:
			if _seam(x, y):
				var q := surface(x, y)
				var d := q.distance_to(p)
				if d < bd:
					bd = d
					best = [q, normal(x, y)]
			x += 0.05
		y += 0.05
	return best


## Fente étroite : la roche est nettement plus enfoncée qu'à 4 cm de part et d'autre (en x ou en y).
func _seam(x: float, y: float) -> bool:
	var z := depth(x, y)
	var hx := minf(depth(x - 0.04, y), depth(x + 0.04, y)) - z
	var hy := minf(depth(x, y - 0.04), depth(x, y + 0.04)) - z
	return maxf(hx, hy) > 0.012 or (in_crack(y) and absf(x - crack_x(y)) < 0.05)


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
		if _in_ledge(x, y) or not _free(x, y, 0.26):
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


# --- Carte de hauteur de la falaise (tirée du maillage par assets_src/make_cliff.py) ---

const ROCK_H := "res://rock/falaise_h.bin"
const ROCK_MESH := "res://rock/falaise_mesh.bin"


## Lit un fichier de rock/ : [magie (4), taille décompressée (u32), données gzip d'une Variant].
static func _read_rock(path: String) -> Variant:
	var raw := FileAccess.get_file_as_bytes(path)
	if raw.size() < 8:
		push_error("Falaise introuvable : " + path)
		return null
	return bytes_to_var(raw.slice(8).decompress(raw.decode_u32(4), FileAccess.COMPRESSION_GZIP))


func _bake() -> void:
	var d = _read_rock(ROCK_H)  # [largeur, hauteur, x0, y0, pas, PackedFloat32Array]
	_w = d[0]
	_hh = d[1]
	_h = d[5]
	assert(is_equal_approx(d[2], _x0) and is_equal_approx(d[3], FY0) and is_equal_approx(d[4], FSTEP))
	# carte de couleur : gris neutre (128) que les traces (magnésie, écailles repérées) éclaircissent ou teintent ;
	# le shader de la roche la multiplie à sa couleur
	_cbase = PackedByteArray()
	_cbase.resize(_w * _hh * 4)
	_cbase.fill(128)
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
	_col = _cbase.duplicate()
	for i in hold_pos.size():
		_place_hold(i)
		_paint(i)
	_himg = Image.create_from_data(_w, _hh, false, Image.FORMAT_RF, _h.to_byte_array())
	_himg.convert(Image.FORMAT_RH)
	_cimg = Image.create_from_data(_w, _hh, false, Image.FORMAT_RGBA8, _col)


func _make_textures() -> void:
	_himg.generate_mipmaps()
	_cimg.generate_mipmaps()
	_htex = ImageTexture.create_from_image(_himg)
	_ctex = ImageTexture.create_from_image(_cimg)


## Bord avant de chaque vire (sur la roche générée).
func _build_ledges() -> void:
	for l: Vector3 in LEDGES:
		var front := -99.0
		var x := l.x - l.z * 0.4
		while x <= l.x + l.z * 0.4:
			front = maxf(front, depth(x, l.y - 0.05))
			x += 0.1
		ledge_front.append(front)


# --- État des prises d'un essai à l'autre ---

var _state := {}  # Vector2i (position à 5 cm) -> [vivante, friable repérée, magnésie]
const CACHE := "user://paroi.cache"


func center() -> float:
	return 0.0


func _key(i: int) -> Vector2i:
	return Vector2i(roundi(_hx[i].x * 20.0), roundi(_hx[i].y * 20.0))


func _save_state(i: int) -> void:
	_state[_key(i)] = [hold_alive[i], hold_known[i], hold_chalk[i]]


## La falaise entière est chargée : rien ne suit le grimpeur (gardé pour les appels existants).
func track(_x: float, _y := 6.0) -> void:
	pass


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
const GEN := 2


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
	if hold_shape[i] == -2 or (hold_shape[i] < 0 and not (hold_q[i] == FRIABLE and hold_known[i])):
		# appui de roche ou rebord : la roche telle quelle, seule la magnésie se voit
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

## Falaise : tuiles de 6 m, chacune en deux niveaux de détail (fin de près, allégé au loin).
func _build_rock() -> void:
	var d = _read_rock(ROCK_MESH)  # [[cx, cy, portée, [pos, normales, couleurs, indices]...]...]
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/rockmesh.gdshader")
	mat.set_shader_parameter("marks_tex", _ctex)
	mat.set_shader_parameter("marks_origin", Vector2(_x0, FY0))
	mat.set_shader_parameter("marks_extent", Vector2((_w - 1) * FSTEP, (_hh - 1) * FSTEP))
	var outline := ShaderMaterial.new()
	outline.shader = preload("res://shaders/outline.gdshader")
	outline.set_shader_parameter("width", 0.012)
	var flags := Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	for t: Array in d:
		var lods: Array = t[3]
		for k in lods.size():
			var l: Array = lods[k]
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = l[0]
			arr[Mesh.ARRAY_NORMAL] = l[1]
			arr[Mesh.ARRAY_CUSTOM0] = l[2]
			arr[Mesh.ARRAY_INDEX] = l[3]
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags)
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.material_override = mat
			mi.position = Vector3(t[0], t[1], 0.0)
			var r: float = t[2]
			if r > 0.0 and lods.size() > 1:
				if k == 0:
					mi.visibility_range_end = r
					mi.material_overlay = outline  # contour seulement de près
				else:
					mi.visibility_range_begin = r
			add_child(mi)


## Roche nue (les flancs tournent déjà dans base_depth).
func flank_depth(x: float, y: float) -> float:
	return base_depth(x, y)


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


## Touffes d'herbe dans les diaclases, la fissure, les joints des blocs et sur les vires.
func _build_grass() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var spots: Array[Vector2] = []
	var y2 := 21.6
	while y2 < 27.4:
		if rng.randf() < 0.5:
			spots.append(Vector2(crack_x(y2) + rng.randf_range(-0.04, 0.04), y2))
		y2 += rng.randf_range(0.3, 0.7)
	for l: Vector3 in LEDGES:
		for k in 9:
			spots.append(Vector2(l.x + rng.randf_range(-0.45, 0.45) * l.z, l.y + 0.01))
	for k in 12000:  # joints ouverts entre blocs
		var x := rng.randf_range(-14.0, 14.0)
		var y := rng.randf_range(0.3, 29.6)
		if rng.randf() < 0.5 and _seam(x, y):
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
