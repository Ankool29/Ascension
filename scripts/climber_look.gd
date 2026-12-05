class_name ClimberLook
extends Node3D
## Apparence du grimpeur, style BD : membres effilés, torse en deux parties qui suit le profil, casque,
## baudrier avec pitons accrochés, sac et corde lovée, sac à magnésie, chaussons, mains qui se ferment sur la prise,
## visage simple qui se crispe quand un membre est à bout.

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

var limb_mat: Array[ShaderMaterial] = []
var _limb: Array = []  # par membre : [haut, bas, articulation, extrémité]
var _chest: MeshInstance3D
var _pelvis: MeshInstance3D
var _neck: MeshInstance3D
var _head: MeshInstance3D
var _helmet: MeshInstance3D
var _eyes: Array[MeshInstance3D] = []
var _pack: MeshInstance3D
var _coil: MeshInstance3D
var _belt: MeshInstance3D
var _bag: MeshInstance3D
var _gear: Array[MeshInstance3D] = []


func _ready() -> void:
	var box := BoxMesh.new()
	var ball := _sphere(1.0, 8, 4)
	_chest = _part(box, Toon.mat(JACKET, OUT))
	_pelvis = _part(box, Toon.mat(PANTS, OUT))
	_belt = _part(box, Toon.mat(HARNESS, 0.004))
	_neck = _part(_taper(1.0), Toon.mat(SKIN, OUT))
	_head = _part(_sphere(0.1, 12, 7), Toon.mat(SKIN, OUT))
	var cap := _sphere(0.118, 12, 4)
	cap.is_hemisphere = true
	cap.height = 0.13
	_helmet = _part(cap, Toon.mat(HELMET, OUT))
	for k in 2:
		_eyes.append(_part(ball, Toon.mat(Color(0.08, 0.07, 0.07))))
	_pack = _part(box, Toon.mat(PACK, OUT))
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
	var up := _taper(0.78)
	var low := _taper(0.72)
	for i in 4:
		var arm := i < 2
		var m := Toon.mat(JACKET if arm else PANTS, OUT)
		limb_mat.append(m)
		var end: MeshInstance3D = _part(ball if arm else box, Toon.mat(SKIN if arm else SHOES, OUT))
		_limb.append([_part(up, m), _part(low, m), _part(ball, m), end])


static func _sphere(r: float, seg: int, rings: int) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = seg
	s.rings = rings
	return s


## Tronc de cône de hauteur 1 : rayon 1 en bas, `top` en haut (membres effilés).
static func _taper(top: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.bottom_radius = 1.0
	c.top_radius = top
	c.height = 1.0
	c.radial_segments = 8
	c.rings = 1
	return c


func _part(mesh: Mesh, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	add_child(mi)
	return mi


## Place tout le corps. rc / rh : droite des épaules et des hanches (de profil, elles tournent) ;
## toes : pointes des pieds ; closed : main fermée sur une prise ; cols : couleur (fatigue) de chaque membre.
func render(chest: Vector3, pelvis: Vector3, head: Vector3, rc: Vector3, rh: Vector3, roots: Array, mids: Array,
		ends: Array, toes: Array, closed: Array, cols: Array, pitons: int, tired: float) -> void:
	var u := (chest - pelvis).normalized()
	var nc := rc.cross(u).normalized()
	rc = u.cross(nc).normalized()
	var nh := rh.cross(u).normalized()
	rh = u.cross(nh).normalized()
	# torse : cage (épaules) et bassin (hanches), chacun dans son orientation
	_chest.transform = Transform3D(Basis(rc * 0.36, u * 0.34, nc * 0.21), chest - u * 0.08)
	_pelvis.transform = Transform3D(Basis(rh * 0.3, u * 0.24, nh * 0.19), pelvis + u * 0.04)
	_belt.transform = Transform3D(Basis(rh * 0.32, u * 0.045, nh * 0.21), pelvis + u * 0.12)
	_bag.transform = Transform3D(Basis(rh, u, nh), pelvis + u * 0.06 + nh * 0.13)
	_pack.transform = Transform3D(Basis(rc * 0.28, u * 0.34, nc * 0.15), chest - u * 0.1 + nc * 0.18)
	_coil.transform = Transform3D(Basis(rc, nc, -u), chest + u * 0.09 + nc * 0.19)
	Climber._seg(_neck, chest + u * 0.06, head - u * 0.06, 0.04)
	var face := -nc  # le grimpeur regarde la paroi
	_head.transform = Transform3D(Basis(rc, u, face), head)
	_helmet.transform = Transform3D(Basis(rc, u, face), head + u * 0.02)
	var squint := lerpf(1.0, 0.35, clampf((tired - 0.6) / 0.3, 0.0, 1.0))  # yeux plissés à bout de forces
	for k in 2:
		var side := -1.0 if k == 0 else 1.0
		var e := Basis(rc * 0.014, u * (0.018 * squint), face * 0.008)
		_eyes[k].transform = Transform3D(e, head + face * 0.094 + rc * (side * 0.036) + u * 0.005)
	# pitons et dégaines au baudrier : autant qu'il en reste
	for k in _gear.size():
		_gear[k].visible = k < pitons
		var side := -1.0 if k % 2 == 0 else 1.0
		var p := pelvis + u * 0.06 + rh * (side * 0.17) + nh * (0.06 - 0.05 * (k / 2)) - u * 0.04
		_gear[k].transform = Transform3D(Basis(rh, u, nh), p)
	for i in 4:
		var parts: Array = _limb[i]
		var arm := i < 2
		Climber._seg(parts[0], roots[i], mids[i], 0.06 if arm else 0.085)
		Climber._seg(parts[1], mids[i], ends[i], 0.047 if arm else 0.062)
		var jr := 0.046 if arm else 0.06
		parts[2].transform = Transform3D(Basis.from_scale(Vector3.ONE * jr), mids[i])
		if arm:  # main fermée sur la prise, ouverte quand elle cherche
			var dir: Vector3 = (ends[i] - mids[i]).normalized()
			var side := dir.cross(nc).normalized()
			if side.length() < 0.1:
				side = rc
			var fwd := side.cross(dir).normalized()
			var hb := Basis(side * 0.042, dir * 0.045, fwd * 0.035) if closed[i] else \
					Basis(side * 0.05, dir * 0.06, fwd * 0.016)
			parts[3].transform = Transform3D(hb, ends[i] + dir * 0.03)
		else:  # chausson : pointe sur la prise, talon vers l'extérieur
			var toe: Vector3 = toes[i]
			var heel: Vector3 = ends[i] + (ends[i] - toe).normalized() * 0.03
			var along := (toe - heel).normalized()
			var sd := along.cross(u).normalized()
			if sd.length() < 0.1:
				sd = rh
			var upv := sd.cross(along).normalized()
			parts[3].transform = Transform3D(Basis(sd * 0.085, upv * 0.07, along * 0.24), (toe + heel) * 0.5)
		limb_mat[i].set_shader_parameter("albedo", cols[i])
