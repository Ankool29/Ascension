class_name Wall
extends Node3D
## Paroi de granit de 30 m : une surface (profondeur z selon x et y, le grimpeur est du côté des z positifs)
## découpée par des feuillets presque horizontaux et des diaclases, avec une fissure et deux vires.
## Les prises sont sculptées dans la roche : dans le couloir de grimpe, la surface est une carte de hauteur
## fine (2,5 cm) où chaque prise est une déformation (arête, réglette, bac, écaille, cristal, pincée) ;
## un shader la déplace et la colore. Hors du couloir, une surface plus grossière.
## Sections : départ couché, vertical, dalle, dévers, fissure, sortie.

const TOP := 30.0
const X_MIN := -8.0
const X_MAX := 8.0
const STEP := 0.2     # maille de la surface grossière (hors couloir)
const STEP_Y := 0.1
const STRATA := 1.4   # espacement moyen des feuillets (m)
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
const GRANITE := Color(0.53, 0.525, 0.505)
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
	_gen_holds()
	_bake()
	_build_coarse()
	_build_fine()
	_build_rings()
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


static func _feuillet_u(x: float, y: float) -> float:
	return (y + 0.12 * x + 0.25 * sin(x * 0.3)) / STRATA


## Chaque feuillet avance doucement puis casse net : un bord naturel en haut de chaque feuillet.
static func _strata(x: float, y: float) -> float:
	var f := fposmod(_feuillet_u(x, y), 1.0)
	return 0.06 * (smoothstep(0.0, 0.9, f) - smoothstep(0.9, 1.0, f))


## Hauteur du bord de feuillet le plus proche de y.
static func lip_y(x: float, y: float) -> float:
	var k := roundf(_feuillet_u(x, y) - 0.9)
	return (k + 0.9) * STRATA - 0.12 * x - 0.25 * sin(x * 0.3)


## Roche nue, sans les prises : grandes formes, bosses, feuillets, fissure et diaclases.
func base_depth(x: float, y: float) -> float:
	y = clampf(y, -2.0, TOP)
	var d := _profile(y) + 0.3 * sin(x * 0.45 + y * 0.17) + noise.get_noise_2d(x, y) * 0.16 + _strata(x, y)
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


## Normale de la paroi sans les reliefs de détail : sert à répartir le poids (dalle, vertical, dévers).
func big_normal(y: float) -> Vector3:
	var e := 0.3
	return Vector3(0.0, -(_profile(y + e) - _profile(y - e)) / (2.0 * e), 1.0).normalized()


# --- Prises ---

func _gen_holds() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	# départ garanti et rangée de bonnes prises au sommet
	var fixed: Array[Vector2] = [Vector2(-0.3, 1.8), Vector2(0.32, 1.9), Vector2(-0.25, 1.15),
			Vector2(0.3, 0.65), Vector2(-0.32, 0.55), Vector2(0.05, 1.4), Vector2(-0.05, 2.45)]
	for p in fixed:
		_add_hold(p.x, p.y, BONNE, 1.1, rng)
	for k in 7:
		_add_hold(-1.35 + k * 0.45, 29.65, BONNE, 1.2, rng)
	# bacs placés : un repos par section dure
	var bacs: Array[Vector2] = [Vector2(-0.5, 8.6), Vector2(0.4, 15.2), Vector2(-0.2, 18.7), Vector2(0.45, 20.3),
			Vector2(0.95, 25.0)]
	for p in bacs:
		_add_hold(p.x, p.y, BAC, 1.0, rng)
	fixed.append_array(bacs)
	var c := 0.38
	var y := 0.35
	while y < 29.3:
		var x := -2.6
		while x < 2.6:
			var hx := x + rng.randf() * c
			var hy := y + rng.randf() * c
			var p := 0.75
			if hy > 12.0 and hy < 17.0:
				p *= 0.6  # dalle : moins de prises, on tient en adhérence
			if in_crack(hy) and absf(hx - crack_x(hy)) < 0.6:
				hx = crack_x(hy) + (0.22 if hx > crack_x(hy) else -0.22)  # lèvres de la fissure
				p = 0.9
			var near := absf(hx) > 2.6
			for l: Vector3 in LEDGES:  # pas de prise dans une vire
				if absf(hx - l.x) < l.z * 0.5 + 0.15 and hy > l.y - 0.6 and hy < l.y + 0.15:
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


## Forme selon la qualité : bonne = arête ou écaille solide, moyenne = réglette, cristal ou pincée (souvent le long
## d'une diaclase), friable = écaille, bac = grosse arête.
func _shape_for(q: int, x: float, y: float, rng: RandomNumberGenerator) -> int:
	match q:
		BAC:
			return S_BAC
		BONNE:
			return S_ARETE if rng.randf() < 0.6 else S_ECAILLE
		MOYENNE:
			for k in JOINTS.size():
				if absf(x - joint_x(k, y)) < 0.35 and rng.randf() < 0.7:
					return S_PINCEE
			var r := rng.randf()
			return S_REGLETTE if r < 0.55 else (S_CRISTAL if r < 0.8 else S_PINCEE)
	return S_ECAILLE


func _add_hold(x: float, y: float, q: int, s: float, rng: RandomNumberGenerator, snap := false) -> void:
	var shape := _shape_for(q, x, y, rng)
	if snap and (shape == S_ARETE or shape == S_REGLETTE or shape == S_BAC) and rng.randf() < 0.75:
		var ly := lip_y(x, y)  # les arêtes suivent les bords de feuillets
		if absf(ly - y) < 0.3:
			y = ly
	if shape == S_PINCEE:
		for k in JOINTS.size():  # les pincées se calent sur la diaclase voisine
			if absf(x - joint_x(k, y)) < 0.35:
				x = joint_x(k, y) + 0.045
	var i := hold_pos.size()
	_hx.append(Vector2(x, y))
	_size.append(clampf(s, 0.85, 1.25))
	_rot.append(rng.randf_range(-0.15, 0.15))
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
	# arête, réglette, bac : la roche gonfle sous le bord puis casse net au-dessus (le dessus se tient)
	var fu2 := 1.0 - smoothstep(p.y * 0.6, p.y, absf(uv.x))
	var g := smoothstep(-p.z, 0.0, uv.y) if uv.y < 0.0 else 1.0 - smoothstep(0.0, p.w, uv.y)
	return a * fu2 * g


## Emprise de la prise (rayon, m).
func _reach_of(i: int) -> float:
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
	_h.resize(_w * _hh)
	_cbase.resize(_w * _hh * 4)
	for j in _hh:
		var y := FY0 + j * FSTEP
		var prof := _profile(y)
		for i in _w:
			var x := -FX + i * FSTEP
			var d := base_depth(x, y)
			_h[j * _w + i] = d
			# granit gris clair : bosses un peu plus claires, creux (diaclases, fissure) plus sombres
			var g := 1.0 + clampf(d - prof - 0.3 * sin(x * 0.45 + y * 0.17), -0.2, 0.2) * 0.6
			for k in JOINTS.size():
				if absf(x - joint_x(k, y)) < 0.04:
					g *= 0.55
			if in_crack(y) and absf(x - crack_x(y)) < 0.12:
				g *= 0.6
			var o := (j * _w + i) * 4
			_cbase[o] = int(clampf(GRANITE.r * g, 0.0, 1.0) * 255.0)
			_cbase[o + 1] = int(clampf(GRANITE.g * g, 0.0, 1.0) * 255.0)
			_cbase[o + 2] = int(clampf(GRANITE.b * g, 0.0, 1.0) * 255.0)
			_cbase[o + 3] = 255
	for l: Vector3 in LEDGES:  # vires
		var front := -99.0
		var x := l.x - l.z * 0.5
		while x <= l.x + l.z * 0.5:
			front = maxf(front, base_depth(x, l.y))
			x += 0.1
		ledge_front.append(front + LEDGE_DEPTH)
		_apply_region(Rect2(l.x - l.z * 0.5, l.y - 0.55, l.z, 0.62), func(px: float, py: float) -> float:
			return _ledge_stamp(l, px, py))
	for i in hold_pos.size():
		_apply_hold(i, 1.0)
	_col = _cbase.duplicate()
	for i in hold_pos.size():
		_place_hold(i)
		_paint(i)
	_himg = Image.create_from_data(_w, _hh, false, Image.FORMAT_RF, _h.to_byte_array())
	_himg.convert(Image.FORMAT_RH)
	_htex = ImageTexture.create_from_image(_himg)
	_cimg = Image.create_from_data(_w, _hh, false, Image.FORMAT_RGBA8, _col)
	_ctex = ImageTexture.create_from_image(_cimg)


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
	var rr := _reach_of(i)
	var c := _hx[i]
	_apply_region(Rect2(c.x - rr, c.y - rr, rr * 2.0, rr * 2.0), func(px: float, py: float) -> float:
		return sign * _stamp(i, px, py))


## Point de saisie : sur le bord (arêtes, écailles), au sommet (cristal, pincée).
func _place_hold(i: int) -> void:
	var c := _hx[i]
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
	var a: float = (SHAPE[hold_shape[i]] as Vector4).x * _size[i]
	var tint := Color(1, 1, 1) * float(Q_TINT[hold_q[i]])
	if hold_q[i] == FRIABLE and hold_known[i]:
		tint = FRIABLE_SEEN
	for j in range(j0, j1 + 1):
		var y := FY0 + j * FSTEP
		for k in range(i0, i1 + 1):
			var x := -FX + k * FSTEP
			var o := (j * _w + k) * 4
			var s := _stamp(i, x, y) / a if hold_alive[i] else 0.0
			var t := Color(1, 1, 1).lerp(tint, clampf(s * 2.0, 0.0, 1.0))
			var col := Color(_cbase[o] / 255.0, _cbase[o + 1] / 255.0, _cbase[o + 2] / 255.0) * t
			var uv := _uv(i, x, y)
			if hold_alive[i] and hold_q[i] == FRIABLE and hold_known[i] and s > 0.2 \
					and absf(uv.y + 0.06 + 0.012 * sin(uv.x * 60.0)) < 0.012:
				col = col * 0.35  # fente sous l'écaille
			if hold_alive[i] and hold_chalk[i] and s > 0.3 and uv.y > -0.05 and (k * 7 + j * 13) % 5 < 3:
				col = col.lerp(Color(0.97, 0.97, 0.95), 0.85)  # magnésie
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

## Surface grossière hors du couloir (deux bandes, qui passent un peu sous la surface fine).
func _build_coarse() -> void:
	for side in [-1.0, 1.0]:
		var x0: float = X_MIN if side < 0.0 else FX - 0.2
		var x1: float = -FX + 0.2 if side < 0.0 else X_MAX
		var nx := int(round((x1 - x0) / STEP)) + 1
		var ny := int((TOP + 1.0) / STEP_Y) + 1
		var verts := PackedVector3Array()
		var norms := PackedVector3Array()
		var cols := PackedColorArray()
		var idx := PackedInt32Array()
		for j in ny:
			var y := minf(-1.0 + j * STEP_Y, TOP)
			for i in nx:
				var x := x0 + i * STEP
				var inside := absf(x) < FX
				verts.append(Vector3(x, y, base_depth(x, y) - (0.03 if inside else 0.0)))
				var e := 0.06
				var dx := (base_depth(x + e, y) - base_depth(x - e, y)) / (2.0 * e)
				var dy := (base_depth(x, y + e) - base_depth(x, y - e)) / (2.0 * e)
				norms.append(Vector3(-dx, -dy, 1.0).normalized())
				var g := 0.92 + noise.get_noise_2d(x * 2.0, y * 2.0) * 0.12
				cols.append(Color(GRANITE.r * g, GRANITE.g * g, GRANITE.b * g))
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


## Couloir : grilles planes découpées en tranches ; le shader les déplace selon la carte de hauteur.
func _build_fine() -> void:
	_rock_mat = ShaderMaterial.new()
	_rock_mat.shader = preload("res://shaders/rock.gdshader")
	_rock_mat.set_shader_parameter("height_tex", _htex)
	_rock_mat.set_shader_parameter("color_tex", _ctex)
	_rock_mat.set_shader_parameter("origin", Vector2(-FX, FY0))
	_rock_mat.set_shader_parameter("extent", Vector2((_w - 1) * FSTEP, (_hh - 1) * FSTEP))
	_rock_mat.set_shader_parameter("texel", Vector2(1.0 / (_w - 1), 1.0 / (_hh - 1)))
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
