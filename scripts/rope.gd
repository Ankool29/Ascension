class_name Rope
extends Node3D
## Corde : du point d'assurage au sol, à travers les pitons plantés, jusqu'au baudrier.
## Les pitons sont en nombre limité par essai.

const MAX := 6
const RADIUS := 0.012

var start := Vector3.ZERO  # point d'assurage au sol
var pitons := PackedVector3Array()
var _segs: Array[MeshInstance3D] = []
var _pins: Array[Node3D] = []
var _mat: ShaderMaterial
var _pin_mat: ShaderMaterial
var _cyl := CylinderMesh.new()


func _ready() -> void:
	_mat = Toon.mat(Color(0.9, 0.25, 0.15))
	_pin_mat = Toon.mat(Color(0.72, 0.74, 0.78), 0.004)
	_cyl.top_radius = 1.0
	_cyl.bottom_radius = 1.0
	_cyl.height = 1.0
	_cyl.radial_segments = 6
	_cyl.rings = 1


func left() -> int:
	return MAX - pitons.size()


func clear() -> void:
	pitons.clear()
	for p in _pins:
		p.queue_free()
	_pins.clear()


## Piton le plus proche de p (index), ou -1.
func nearest(p: Vector3) -> int:
	var best := -1
	var bd := INF
	for k in pitons.size():
		var d := pitons[k].distance_to(p)
		if d < bd:
			bd = d
			best = k
	return best


## Plante un piton en p (n : normale de la roche) : tige enfoncée et anneau où passe la corde.
func add(p: Vector3, n: Vector3) -> void:
	pitons.append(p)
	var pin := Node3D.new()
	add_child(pin)
	var shaft := MeshInstance3D.new()
	shaft.mesh = _cyl
	shaft.material_override = _pin_mat
	pin.add_child(shaft)
	Climber._seg(shaft, p - n * 0.06, p + n * 0.03, 0.01)
	var ring := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = 0.018
	t.outer_radius = 0.03
	t.rings = 10
	t.ring_segments = 6
	ring.mesh = t
	ring.material_override = _pin_mat
	var side := Vector3.UP.cross(n).normalized()
	ring.transform = Transform3D(Basis(n, side, n.cross(side)), p + n * 0.04 + Vector3.DOWN * 0.025)
	pin.add_child(ring)
	_pins.append(pin)


## Tend la corde : sol, pitons, baudrier.
func update(harness: Vector3) -> void:
	var pts := PackedVector3Array([start])
	pts.append_array(pitons)
	pts.append(harness)
	while _segs.size() < pts.size() - 1:
		var mi := MeshInstance3D.new()
		mi.mesh = _cyl
		mi.material_override = _mat
		add_child(mi)
		_segs.append(mi)
	for k in _segs.size():
		var on := k < pts.size() - 1
		_segs[k].visible = on
		if on:
			Climber._seg(_segs[k], pts[k], pts[k + 1], RADIUS)
