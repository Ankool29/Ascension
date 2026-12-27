class_name ClimberLook
extends Node3D
## Apparence du grimpeur : vrai corps humain (MakeHuman, CC0, `models/climber.glb`, fabriqué par
## `assets_src/make_climber.py`) dont les 23 os suivent la pose du jeu ; vêtements peints et fatigue par membre
## (`shaders/body.gdshader`) ; casque, sac et corde lovée, baudrier avec pitons, sac à magnésie, yeux qui se plissent.

const JACKET := Color(0.17, 0.38, 0.6)
const PANTS := Color(0.27, 0.26, 0.3)
const SKIN := Color(0.88, 0.68, 0.54)
const HELMET := Color(0.96, 0.78, 0.18)
const PACK := Color(0.66, 0.22, 0.15)
const ROPE := Color(0.92, 0.32, 0.14)
const HARNESS := Color(0.13, 0.13, 0.16)
const SHOES := Color(0.3, 0.13, 0.1)
const CHALK := Color(0.62, 0.56, 0.44)
const PITON := Color(0.72, 0.74, 0.78)
const OUT := 0.01  # épaisseur du contour

const MODEL := preload("res://models/climber.glb")
const BODY := preload("res://shaders/body.gdshader")
# points du modèle (repère de repos, m) : centre de la paume gauche, centre de la tête, œil gauche
const PALM := Vector3(0.5546, 0.2323, 0.2738)  # models/climber_points.json
const HEADC := Vector3(0.0, 0.91, 0.0481)
const EYE := Vector3(0.0318, 0.8704, 0.1369)
const HAIR := Color(0.24, 0.15, 0.09)
const STRAP := Color(0.2, 0.18, 0.17)
const SIDES := ["L", "R"]

var body_mat: ShaderMaterial
var _skel: Skeleton3D
var _bone := {}  # nom -> indice
var _rest := {}  # nom -> repère de repos (axe Y le long de l'os)
var _helmet: MeshInstance3D
var _eyes: Array[MeshInstance3D] = []
var _pack: MeshInstance3D
var _coil: MeshInstance3D
var _belt: MeshInstance3D
var _bag: MeshInstance3D
var _gear: Array[MeshInstance3D] = []
var _brows: Array[MeshInstance3D] = []
var _mouth: MeshInstance3D
var _hair: Array[MeshInstance3D] = []
var _straps: Array[MeshInstance3D] = []
var _swing := Vector3.ZERO   # balancement du sac à magnésie (décalage du fond)
var _swing_v := Vector3.ZERO
var _prev_pelvis := Vector3.INF
var look_at_p := Vector3.INF  # point regardé (Vector3.INF : droit vers la paroi)
var grip := [0, 0]            # par main : 0 ouverte, 1 crochet (bac), 2 doigts arqués, 3 paume à plat, 4 relâchée
var _fing := [Vector2(0.25, 0.2), Vector2(0.25, 0.2)]
const GRIP_ANG := [Vector2(0.25, 0.2), Vector2(1.4, 1.3), Vector2(1.0, 0.75), Vector2(0.08, 0.05), Vector2(0.55, 0.6)]

# Contact avec la roche. rock : la paroi (null en marche et en chute : le corps suit alors la pose sans l'éviter).
var rock: Wall
var hold := [[], [], [], []]  # par membre posé : [bord, direction des doigts, normale de la roche, creux derrière le bord (m)] ; vide : libre
const PALM_L := 0.126  # poignet -> naissance des doigts
const FING_L := 0.043  # première phalange
var _off := 0.0        # recul du corps pour ne pas entrer dans la roche (m)
var _need := 0.0       # recul demandé par un genou ou un coude resté dans la roche
var _sw := [0.0, 0.0, 0.0, 0.0]  # rotation du coude ou du genou autour de l'axe du membre
var _tp := [Vector3.INF, Vector3.INF, Vector3.INF, Vector3.INF]  # poignet ou cheville affiché
var _tq := [Quaternion.IDENTITY, Quaternion.IDENTITY, Quaternion.IDENTITY, Quaternion.IDENTITY]


## Enfoncement dans la roche d'une boule de rayon r (m, 0 : dehors).
func _pen(p: Vector3, r: float) -> float:
	return maxf(rock.depth(p.x, p.y) + r - p.z, 0.0)


## Coude ou genou : l'articulation tourne autour de l'axe du membre pour que ni lui ni les segments n'entrent dans la roche.
func _joint(i: int, a: Vector3, t: Vector3, l1: float, l2: float, pole: Vector3, dt: float) -> Vector3:
	var j: Vector3 = Climber._ik(a, t, l1, l2, pole)[0]
	if rock == null:
		_sw[i] = 0.0
		return j
	var ax := (t - a).normalized()
	var c := a + ax * ax.dot(j - a)
	var v := j - c
	var r1 := 0.05 if i < 2 else 0.08
	var r2 := 0.045 if i < 2 else 0.06
	var best := 0.0
	var cost := INF
	var left := 0.0
	for k in 13:  # 0, puis de part et d'autre par pas de 25°
		var g := deg_to_rad(25.0) * ((k + 1) / 2) * (1.0 if k % 2 == 0 else -1.0)
		var q := c + v.rotated(ax, g)
		var d := _pen(q, r1) + _pen(a.lerp(q, 0.6), r1) + _pen(q.lerp(t, 0.35), r2) + _pen(q.lerp(t, 0.7), r2)
		var w := d * 12.0 + absf(g) * 0.12 + absf(g - _sw[i]) * 0.08
		if w < cost:
			cost = w
			best = g
			left = d
		if k == 0 and d < 0.005:
			break
	_need = maxf(_need, left * 0.5)
	_sw[i] = lerpf(_sw[i], best, 1.0 - exp(-dt * 12.0))
	return c + v.rotated(ax, _sw[i])


# Recherche de pose d'un membre posé. Trois angles par membre (_q) : main (tour autour de la normale, poignet écarté, coude),
# pied (pointe ouverte, pointe baissée, genou). À chaque image on essaie les voisins de la pose actuelle et on garde la
# moins coûteuse : hors de la roche, articulations dans leurs limites, os à leur longueur.
var _q := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _pl := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _q_at := [Vector3.INF, Vector3.INF, Vector3.INF, Vector3.INF]
var _cr := Vector3.ZERO  # membre à l'essai : racine, appui, direction des doigts, vers la roche, pli préféré, longueurs
var _ca := Vector3.ZERO
var _cf := Vector3.UP
var _cn := Vector3.FORWARD
var _cp := Vector3.ZERO
var _chead := Vector3.ZERO  # centre du casque : le bras ne le traverse pas
var _c1 := 0.0
var _c2 := 0.0
var _edge := false
var _side := 1.0
var _oe := Vector3.ZERO  # résultat du dernier essai : poignet ou cheville, coude ou genou, axe de la main ou du pied
var _oj := Vector3.ZERO
var _od := Vector3.ZERO
var _ou := Vector3.ZERO
const SEEDS_ARM := [Vector3(0, 0.3, 0), Vector3(0.5, 0.5, 0.8), Vector3(-0.5, 0.5, -0.8), Vector3(0, 0.9, 0)]
const SEEDS_LEG := [Vector3(0.6, 0.15, 0), Vector3(1.2, 0.2, 0.6), Vector3(0.2, 0.3, -0.5), Vector3(0.9, 0.5, 1.2)]


func _bend(g: float) -> void:
	var t := _oe
	var j: Vector3 = Climber._ik(_cr, t, _c1, _c2, _cp)[0]
	var ax := (t - _cr).normalized()
	var c := _cr + ax * ax.dot(j - _cr)
	_oj = c + (j - c).rotated(ax, g)


func _arm_cost(q: Vector3) -> float:
	var f := _cf.rotated(_cn, q.x)
	var ax := f.cross(_cn).normalized()  # tourner autour de ax amène les doigts vers la roche
	var hd := f.rotated(ax, -q.y)
	var kn := _ca - f.rotated(ax, 0.5 if _edge else 0.05) * FING_L
	_oe = kn - hd * PALM_L
	_od = hd
	_ou = f
	_bend(q.z)
	var th := kn - hd * 0.05 + f.cross(_cn) * 0.05 * _side
	var c := (_pen(kn, 0.03) + _pen(th, 0.02) + _pen(kn - hd * 0.07, 0.04) + _pen(_oe, 0.045) + _pen(_oj, 0.05)
			+ _pen(_oj.lerp(_oe, 0.4), 0.045) + _pen(_oj.lerp(_oe, 0.75), 0.045) + _pen(_cr.lerp(_oj, 0.6), 0.055)) * 14.0
	var wr := hd.angle_to(_oe - _oj)
	c += maxf(wr - 0.9, 0.0) * 2.5 + wr * 0.12 + maxf(_oe.distance_to(_cr) - _c1 - _c2, 0.0) * 20.0
	c += (maxf(0.2 - _oe.distance_to(_chead), 0.0) + maxf(0.18 - _oj.lerp(_oe, 0.5).distance_to(_chead), 0.0) + maxf(0.18 - _oj.distance_to(_chead), 0.0)) * 8.0
	c += absf(q.x) * 0.2 + absf(q.y - 0.3) * 0.2 + absf(q.z) * 0.12
	c += maxf(absf(q.x) - (0.8 if _edge else 1.6), 0.0) * 5.0 + maxf(q.y - 1.3, 0.0) * 5.0 + maxf(0.05 - q.y, 0.0) * 5.0 + maxf(absf(q.z) - 1.9, 0.0) * 5.0
	return c


func _leg_cost(q: Vector3) -> float:
	var inn := Vector3(_cn.x, 0.0, _cn.z).normalized().rotated(Vector3.UP, q.x * _side)
	var t := inn * cos(q.y) + Vector3.DOWN * sin(q.y)
	var up: Vector3 = (Vector3.UP if _edge else -_cn)
	up = (up - t * up.dot(t)).normalized()
	_oe = _ca - t * 0.266
	_od = t
	_ou = up
	_bend(q.z)
	var c := (_pen(_oj, 0.075) + _pen(_oj.lerp(_oe, 0.35), 0.06) + _pen(_oj.lerp(_oe, 0.75), 0.05) + _pen(_cr.lerp(_oj, 0.6), 0.08) + _pen(_cr.lerp(_oj, 0.3), 0.08)
			+ _pen(_oe - t * 0.045 - up * 0.02, 0.03) + _pen(_oe + t * 0.1, 0.045) + _pen(_oe + t * 0.17, 0.03)) * 14.0
	var sh := (_oe - _oj).normalized()
	var fl := t.angle_to(sh)  # pied et tibia : 90° au repos, de 60° (pointe tendue ~40°) à 110°
	c += maxf(0.95 - fl, 0.0) * 2.5 + maxf(fl - 1.85, 0.0) * 4.0
	var kf := _oj - (_cr + _oe) * 0.5  # le pied suit le genou
	kf -= sh * kf.dot(sh)
	var tf := t - sh * t.dot(sh)
	if kf.length() > 0.02 and tf.length() > 0.1:
		c += maxf(kf.angle_to(tf) - 0.5, 0.0) * 2.5 * minf(kf.length() / 0.12, 1.0)
	c += maxf(_oe.distance_to(_cr) - _c1 - _c2, 0.0) * 20.0
	c += absf(q.x - 0.6) * 0.1 + absf(q.y - (0.2 if _edge else -0.4)) * 0.2 + absf(q.z) * 0.1
	c += maxf(-0.4 - q.x, 0.0) * 5.0 + maxf(q.x - 1.7, 0.0) * 5.0 + maxf(q.y - 1.0, 0.0) * 5.0 + maxf(-1.2 - q.y, 0.0) * 5.0 + maxf(absf(q.z) - 2.0, 0.0) * 5.0
	return c


## Sens du pli préféré, perpendiculaire au membre et suivi en douceur : sans saut quand le membre est presque tendu.
func _steady(i: int, pole: Vector3, a: Vector3, t: Vector3, dt: float) -> Vector3:
	var ax := (t - a).normalized()
	var p := pole - ax * pole.dot(ax)
	var o: Vector3 = _pl[i]
	if o == Vector3.ZERO or rock == null:
		_pl[i] = p.normalized()
	else:
		var k := (1.0 - exp(-dt * 8.0)) * minf(p.length() / 0.08, 1.0)
		var q := o.lerp(p.normalized(), k)
		q -= ax * q.dot(ax)
		_pl[i] = q.normalized() if q.length() > 0.1 else p.normalized()
	return _pl[i]


func _search(i: int, at: Vector3) -> void:
	var cost := _arm_cost if i < 2 else _leg_cost
	var q: Vector3 = _q[i]
	var c: float = cost.call(q)
	var rounds := 1
	if (_q_at[i] as Vector3).distance_to(at) > 0.04:  # nouvel appui : on repart de plusieurs poses types
		_q_at[i] = at
		rounds = 5
		for s in (SEEDS_ARM if i < 2 else SEEDS_LEG):
			var d: float = cost.call(s)
			if d < c:
				c = d
				q = s
	if rounds == 1 and (Engine.get_process_frames() + i) % 3 != 0:  # un membre sur trois par image
		return
	for k in rounds:
		var h := 0.22 if k % 2 == 0 and rounds > 1 or c > 0.8 and Engine.get_process_frames() % 2 == 0 else 0.08
		var b := q
		for v in [Vector3(h, 0, 0), Vector3(-h, 0, 0), Vector3(0, h, 0), Vector3(0, -h, 0), Vector3(0, 0, h), Vector3(0, 0, -h)]:
			var d: float = cost.call(q + v)
			if d < c - (0.004 if rounds > 1 or c > 0.6 else 0.015):
				c = d
				b = q + v
		if b == q and rounds == 1:
			break
		q = b
	_q[i] = q
	cost.call(q)


## Coude ou genou d'un membre posé : l'angle trouvé par la recherche, suivi en douceur.
func _elbow(i: int, a: Vector3, t: Vector3, l1: float, l2: float, pole: Vector3, dt: float) -> Vector3:
	_sw[i] = lerpf(_sw[i], _q[i].z, 1.0 - exp(-dt * 10.0))
	_cr = a
	_oe = t
	_c1 = l1
	_c2 = l2
	_cp = pole
	_bend(_sw[i])
	_need = maxf(_need, _pen(_oj, 0.05) * 0.7)
	return _oj


## Rapproche le poignet ou la cheville affiché de sa place, sans saut quand la prise change.
func _ease(i: int, p: Vector3, b: Basis, dt: float) -> void:
	var q := b.orthonormalized().get_rotation_quaternion()
	if rock == null or _tp[i] == Vector3.INF or (_tp[i] as Vector3).distance_to(p) > 0.8:
		_tp[i] = p
		_tq[i] = q
		return
	var k := 1.0 - exp(-dt * 22.0)
	_tp[i] = (_tp[i] as Vector3).lerp(p, k)
	_tq[i] = (_tq[i] as Quaternion).slerp(q, k)


func _ready() -> void:
	var model := MODEL.instantiate()
	add_child(model)
	_skel = model.find_children("*", "Skeleton3D", true, false)[0]
	for i in _skel.get_bone_count():
		_bone[_skel.get_bone_name(i)] = i
		_rest[_skel.get_bone_name(i)] = _skel.get_bone_rest(i)
	var body: MeshInstance3D = model.find_children("*", "MeshInstance3D", true, false)[0]
	body_mat = ShaderMaterial.new()
	body_mat.shader = BODY
	var o := ShaderMaterial.new()
	o.shader = Toon.OUTLINE
	o.set_shader_parameter("width", 0.007)
	body_mat.next_pass = o
	body.material_override = body_mat
	body.custom_aabb = AABB(Vector3(-3000, -500, -3000), Vector3(6000, 2000, 6000))  # le squelette part loin du repos
	var ball := _sphere(1.0, 8, 4)
	_belt = _part(BoxMesh.new(), Toon.mat(HARNESS, 0.004))
	var cap := _sphere(0.118, 12, 4)
	cap.is_hemisphere = true
	cap.height = 0.13
	_helmet = _part(cap, Toon.mat(HELMET, OUT))
	var ink := Toon.mat(Color(0.08, 0.07, 0.07))
	var box := BoxMesh.new()
	for k in 2:
		_eyes.append(_part(ball, ink))
		_brows.append(_part(box, Toon.mat(HAIR)))
	_mouth = _part(box, ink)
	var tuft := _sphere(1.0, 8, 4)  # mèches qui dépassent du casque (nuque, tempes)
	for k in 3:
		_hair.append(_part(tuft, Toon.mat(HAIR, 0.003)))
	for k in 2:  # bretelles du sac
		_straps.append(_part(box, Toon.mat(STRAP, 0.003)))
	var sack := CapsuleMesh.new()  # sac arrondi
	sack.radius = 0.42
	sack.height = 1.0
	sack.radial_segments = 12
	sack.rings = 4
	_pack = _part(sack, Toon.mat(PACK, OUT))
	var t := TorusMesh.new()
	t.inner_radius = 0.07
	t.outer_radius = 0.12
	t.rings = 12
	t.ring_segments = 6
	_coil = _part(t, Toon.mat(ROPE, 0.006))
	var bag := CylinderMesh.new()
	bag.top_radius = 0.04
	bag.bottom_radius = 0.035
	bag.height = 0.08
	bag.radial_segments = 8
	_bag = _part(bag, Toon.mat(CHALK, 0.005))
	var pin := CylinderMesh.new()
	pin.top_radius = 0.009
	pin.bottom_radius = 0.006
	pin.height = 0.08
	pin.radial_segments = 5
	var pin_mat := Toon.mat(PITON, 0.003)
	for k in Rope.MAX:
		_gear.append(_part(pin, pin_mat))


## Hors de la paroi (marche, chute) : regard droit devant, mains relâchées.
func relax() -> void:
	look_at_p = Vector3.INF
	grip = [4, 4]
	rock = null
	hold = [[], [], [], []]


static func _sphere(r: float, seg: int, rings: int) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = seg
	s.rings = rings
	return s


func _part(mesh: Mesh, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	add_child(mi)
	return mi


static func _frame(y: Vector3, xref: Vector3) -> Basis:
	y = y.normalized()
	var x := (xref - y * xref.dot(y)).normalized()
	return Basis(x, y, x.cross(y))


## Axe de flexion du coude ou du genou (même recette que make_climber.py) ; fb sert quand le membre est tendu.
static func _hinge(a: Vector3, b: Vector3, fb: Vector3) -> Vector3:
	return (a.normalized().cross(b.normalized()) + fb * 0.15).normalized()


func _at(n: String) -> Vector3:
	return _rest[n].origin


## Pose un os : origine, repère voulu (axe Y le long de l'os) et allongement k le long de l'os.
## Rend la rotation depuis le repos, pour placer les points qui suivent l'os.
func _pose(n: String, pos: Vector3, f: Basis, k := 1.0) -> Basis:
	var i: int = _bone[n]
	_skel.set_bone_pose_position(i, pos)
	_skel.set_bone_pose_rotation(i, f.get_rotation_quaternion())
	_skel.set_bone_pose_scale(i, Vector3(1.0, k, 1.0))
	return f * _rest[n].basis.transposed()


## Place tout le corps. rc / rh : droite des épaules et des hanches (de profil, elles tournent) ;
## toes : pointes des pieds ; closed : main fermée sur une prise ; cols : couleur (fatigue) de chaque membre.
func render(chest: Vector3, pelvis: Vector3, _head: Vector3, rc: Vector3, rh: Vector3, roots: Array, mids: Array,
		ends: Array, toes: Array, closed: Array, cols: Array, pitons: int, tired: float) -> void:
	var dt := minf(get_process_delta_time(), 0.066)
	var fr := minf(get_process_delta_time() * 60.0, 4.0)  # images de 1/60 s écoulées (écran 60 ou 120 Hz)
	var u := (chest - pelvis).normalized()
	var nc := rc.cross(u).normalized()
	rc = u.cross(nc).normalized()
	var nh := rh.cross(u).normalized()
	rh = u.cross(nh).normalized()
	# le corps recule tant que la poitrine, le ventre, les épaules, le bassin ou le casque entreraient dans la roche
	if rock != null:
		var want := _need
		for a in [[chest - nc * 0.1 + rc * 0.09, 0.08], [chest - nc * 0.1 - rc * 0.09, 0.08], [chest + u * 0.12 - nc * 0.08, 0.08], [roots[0], 0.08], [roots[1], 0.08],
				[(chest + pelvis) * 0.5 - nc * 0.07, 0.08], [pelvis - nh * 0.04 + rh * 0.09, 0.1], [pelvis - nh * 0.04 - rh * 0.09, 0.1],
				[chest + u * 0.3 - nc * 0.04, 0.14]]:
			want = maxf(want, _pen(a[0], a[1]))
		_need = 0.0
		_off = lerpf(_off, minf(want, 0.3), 1.0 - exp(-dt * (25.0 if want > _off else 4.0)))
	else:
		_off = 0.0
	var back := Vector3.BACK * _off
	chest += back
	pelvis += back
	roots = roots.map(func(v: Vector3) -> Vector3: return v + back)
	# buste : bassin, taille, cage, cou et tête enchaînés, chacun dans son orientation
	var p: Vector3 = (roots[2] + roots[3]) * 0.5
	var q := _pose("hips", p, _frame(u, rh))
	p += q * (_at("spine") - _at("hips"))
	q = _pose("spine", p, _frame(u, rh + rc))
	p += q * (_at("chest") - _at("spine"))
	var cp := p
	var qc := _pose("chest", p, _frame(u, rc))
	p += qc * (_at("neck") - _at("chest"))
	# la tête tourne vers le point regardé (au plus ~45°), le cou prend la moitié du mouvement
	var lr := Basis()
	if look_at_p != Vector3.INF:
		var d := (look_at_p - p).normalized()
		var ax := (-nc).cross(d)
		if ax.length() > 0.001:
			lr = Basis(ax.normalized(), minf((-nc).angle_to(d), 0.8))
	var half := Basis(lr.get_rotation_quaternion().slerp(Quaternion.IDENTITY, 0.5))
	_pose("neck", p, _frame(half * u, half * rc))
	p += qc * (_at("head") - _at("neck"))
	var hp := p
	var qhd := _pose("head", p, _frame(lr * u, lr * rc))
	var head := hp + qhd * (HEADC - _at("head"))
	var face := lr * -nc  # le grimpeur regarde la paroi, ou ce qu'il vise
	_chead = head
	_helmet.transform = Transform3D(Basis(lr * rc, lr * u, face) * 0.95, head + lr * u * 0.005 + face * 0.03)
	var squint := lerpf(1.0, 0.35, clampf((tired - 0.6) / 0.3, 0.0, 1.0))  # yeux plissés à bout de forces
	for k in 2:
		var e := EYE * Vector3(1.0 if k == 0 else -1.0, 1.0, 1.0)
		var eb := Basis(lr * rc * 0.011, lr * u * (0.012 * squint), face * 0.008)
		_eyes[k].transform = Transform3D(eb, hp + qhd * (e - _at("head")) + face * 0.011)
		# sourcil : trait sombre au-dessus de l'œil, qui se fronce avec la fatigue
		var sx := 1.0 if k == 0 else -1.0
		var bb := Basis(lr * u, sx * (0.12 + 0.25 * (1.0 - squint))) * Basis(lr * rc * 0.022, lr * u * 0.005, face * 0.006)
		_brows[k].transform = Transform3D(bb, hp + qhd * (e + Vector3(0.0, 0.013, 0.02) - _at("head")))
	var mo := EYE * Vector3(0.0, 1.0, 1.0) + Vector3(0.0, -0.056, 0.032)
	_mouth.transform = Transform3D(Basis(lr * rc * 0.024, lr * u * (0.003 + 0.006 * (1.0 - squint)), face * 0.004),
			hp + qhd * (mo - _at("head")))
	var tufts := [Vector3(0.0, -0.035, -0.08), Vector3(0.07, -0.035, -0.02), Vector3(-0.07, -0.035, -0.02)]
	var tsz := [Vector3(0.08, 0.065, 0.05), Vector3(0.018, 0.035, 0.03), Vector3(0.018, 0.035, 0.03)]
	for k in 3:
		var hb := qhd * Basis.from_scale(tsz[k])
		_hair[k].transform = Transform3D(hb, hp + qhd * (HEADC + tufts[k] - _at("head")))
	for i in 4:
		var s: String = SIDES[i % 2]
		var root: Vector3 = roots[i]
		var end: Vector3 = ends[i]
		if i < 2:
			var cl := cp + qc * (_at("clav." + s) - _at("chest"))
			var lc := (_at("uparm." + s) - _at("clav." + s)).length()
			_pose("clav." + s, cl, _frame(root - cl, u), (root - cl).length() / lc)
			var palm := PALM * Vector3(1.0 if i == 0 else -1.0, 1.0, 1.0)
			var lu := (_at("loarm." + s) - _at("uparm." + s)).length()
			var lf := (_at("hand." + s) - _at("loarm." + s)).length()
			var lp := (palm - _at("hand." + s)).length()
			var k: float = (Climber.L1[i] + Climber.L2[i]) / (lu + lf + lp)
			var pole: Vector3 = mids[i] + back - root
			var mir := 1.0 if i == 0 else -1.0
			var g: Vector2 = GRIP_ANG[grip[i]]
			var el: Vector3
			var fh: Basis
			var pn := -nc
			var posed := false
			if (hold[i] as Array).is_empty():  # main libre : dans le prolongement de l'avant-bras
				el = Climber._ik(root, end, lu * k, (lf + lp) * k, pole)[0]
				var fd := (end - el).normalized()
				fh = _frame(fd, pn.cross(fd) * mir)
				_ease(i, el + fd * lf * k, fh, dt)
			else:  # main posée : les doigts passent par-dessus le bord, la paume contre la roche, le poignet se plie
				var h: Array = hold[i]
				var f: Vector3 = h[1]
				pn = -h[2]
				_edge = h[3] > 0.0
				_cr = root
				_cf = f
				_cn = pn
				pole = _steady(i, pole, root, end, dt)
				_cp = pole
				_side = -mir
				_c1 = lu * k
				_c2 = lf * k
				_ca = end + f * 0.014 - pn * (maxf(0.05 - h[3], 0.0) + 0.004) if _edge else end - pn * 0.016 + f * 0.05
				_search(i, h[0])
				# ce qui resterait enfoncé : la main entière ressort d'autant
				var lift := Vector3.BACK * minf(maxf(_pen(_oe, 0.04), _pen(_oe + _od * 0.07, 0.03)), 0.05)
				fh = _frame(_od, pn.cross(_od) * mir)
				g = Vector2((0.5 if _edge else 0.05) + _q[i].y, 1.15 if _edge else 0.05)
				_ease(i, _oe + lift, fh, dt)
				posed = true
			var w: Vector3 = root + ((_tp[i] as Vector3) - root).limit_length((lu + lf) * k * 0.999)  # les os ne s'étirent pas
			el = _elbow(i, root, w, lu * k, lf * k, pole, dt) if posed else _joint(i, root, w, lu * k, lf * k, pole, dt)
			var h := _hinge(el - root, w - el, (el - root).normalized().cross(-nc))
			_pose("uparm." + s, root, _frame(el - root, h), k)
			_pose("loarm." + s, el, _frame(w - el, h), k)
			fh = Basis(_tq[i] as Quaternion)
			var qh := _pose("hand." + s, w, fh)
			var sg := signf(fh.z.dot(pn))
			_fing[i] = (_fing[i] as Vector2).lerp(g, 1.0 - pow(0.7, fr))  # les doigts se ferment en quelques images
			var a1: float = _fing[i].x * sg
			var a2: float = _fing[i].y * sg
			var kn: Vector3 = w + qh * (_at("fing1." + s) - _at("hand." + s))
			var r1 := Basis(fh.x, a1)
			_pose("fing1." + s, kn, r1 * fh)
			_pose("fing2." + s, kn + r1 * qh * (_at("fing2." + s) - _at("fing1." + s)), Basis(fh.x, a1 + a2) * fh)
		else:
			var lt := (_at("shin." + s) - _at("thigh." + s)).length()
			var ls := (_at("foot." + s) - _at("shin." + s)).length()
			var k: float = (Climber.L1[i] + Climber.L2[i]) / (lt + ls)
			var pole: Vector3 = mids[i] + back - root
			var fb := Basis()
			var fwd := -nc
			var posed := false
			if (hold[i] as Array).is_empty():
				var kn0: Vector3 = Climber._ik(root, end, lt * k, ls * k, pole)[0]
				fb = _frame(toes[i] - end, _hinge(kn0 - root, end - kn0, (kn0 - root).normalized().cross(nc)))
				_ease(i, end, fb, dt)
			else:  # pied posé : l'avant de la semelle sur le bord, ou à plat contre la dalle
				var h: Array = hold[i]
				_edge = h[3] > 0.0
				_cr = root
				_cn = -h[2]
				pole = _steady(i, pole, root, end, dt)
				_cp = pole
				_side = 1.0 if i == 2 else -1.0
				_c1 = lt * k
				_c2 = ls * k
				_ca = end + (Vector3(_cn.x, 0.0, _cn.z).normalized() * minf(h[3] - 0.01, 0.04) if _edge else -_cn * 0.01)
				_search(i, h[0])
				fwd = _od
				_ease(i, _oe, _frame(_od, _od.cross(-_ou)), dt)
				posed = true
			var an: Vector3 = root + ((_tp[i] as Vector3) - root).limit_length((lt + ls) * k * 0.999)
			var kn := _elbow(i, root, an, lt * k, ls * k, pole, dt) if posed else _joint(i, root, an, lt * k, ls * k, pole, dt)
			var h := _hinge(kn - root, an - kn, (kn - root).normalized().cross(-fwd))
			_pose("thigh." + s, root, _frame(kn - root, h), k)
			_pose("shin." + s, kn, _frame(an - kn, h), k)
			_pose("foot." + s, an, Basis(_tq[i] as Quaternion))
	for i in 4:
		body_mat.set_shader_parameter("limb%d" % i, cols[i])
	# équipement
	_belt.transform = Transform3D(Basis(rh * 0.34, u * 0.045, nh * 0.22), pelvis + u * 0.12)
	# sac à magnésie : pendule amorti accroché au baudrier, il traîne derrière les mouvements du bassin
	if _prev_pelvis == Vector3.INF:
		_prev_pelvis = pelvis
	var acc := (pelvis - _prev_pelvis)
	_prev_pelvis = pelvis
	_swing_v = ((_swing_v - acc * 3.0 - _swing * 0.08 * fr) * pow(0.9, fr)).limit_length(0.05)
	_swing = (_swing + _swing_v * fr).limit_length(0.05)
	var hang := pelvis + u * 0.1 + nh * 0.13
	var down := (-u * 0.06 + _swing).normalized()
	_bag.transform = Transform3D(_frame(-down, rh), hang + down * 0.04)
	for k in 2:  # bretelles : du haut du sac vers l'épaule
		var sd := -1.0 if k == 0 else 1.0
		var a := chest + u * 0.03 + nc * 0.15 + rc * (sd * 0.07)
		var b: Vector3 = roots[k] + u * 0.045 + nc * 0.01
		var dd := b - a
		var y := dd.normalized()
		var x := y.cross(nc).normalized()
		_straps[k].transform = Transform3D(Basis(x * 0.03, dd, y.cross(x).normalized() * 0.012), (a + b) * 0.5)
	_pack.transform = Transform3D(Basis(rc * 0.26, u * 0.32, nc * 0.13), chest - u * 0.11 + nc * 0.16)
	_coil.transform = Transform3D(Basis(rc, nc, -u), chest + u * 0.09 + nc * 0.19)
	# pitons et dégaines au baudrier : autant qu'il en reste
	for k in _gear.size():
		_gear[k].visible = k < pitons
		var side := -1.0 if k % 2 == 0 else 1.0
		var gp := pelvis + u * 0.06 + rh * (side * 0.17) + nh * (0.06 - 0.05 * (k / 2)) - u * 0.04
		_gear[k].transform = Transform3D(Basis(rh, u, nh), gp)
