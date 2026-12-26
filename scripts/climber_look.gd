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
	var fr := minf(get_process_delta_time() * 60.0, 4.0)  # images de 1/60 s écoulées (écran 60 ou 120 Hz)
	var u := (chest - pelvis).normalized()
	var nc := rc.cross(u).normalized()
	rc = u.cross(nc).normalized()
	var nh := rh.cross(u).normalized()
	rh = u.cross(nh).normalized()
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
			var el: Vector3 = Climber._ik(root, end, lu * k, (lf + lp) * k, mids[i] - root)[0]
			var fd := (end - el).normalized()
			var w: Vector3 = el + fd * lf * k
			var h := _hinge(el - root, w - el, (el - root).normalized().cross(-nc))
			_pose("uparm." + s, root, _frame(el - root, h), k)
			_pose("loarm." + s, el, _frame(w - el, h), k)
			# main : paume vers la paroi, doigts fermés sur la prise ou ouverts quand elle cherche
			var pn := -nc
			var fh := _frame(fd, pn.cross(fd) * (1.0 if i == 0 else -1.0))
			var qh := _pose("hand." + s, w, fh)
			var sg := signf(fh.z.dot(pn))
			var g: Vector2 = GRIP_ANG[grip[i]]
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
			var kn: Vector3 = Climber._ik(root, end, lt * k, ls * k, mids[i] - root)[0]
			var h := _hinge(kn - root, end - kn, (kn - root).normalized().cross(nc))
			_pose("thigh." + s, root, _frame(kn - root, h), k)
			_pose("shin." + s, kn, _frame(end - kn, h), k)
			_pose("foot." + s, end, _frame(toes[i] - end, h))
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
