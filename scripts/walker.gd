class_name Walker
extends Node3D
## Marche dans la montagne : le stick de marche oriente et avance par rapport à la caméra, le corps du grimpeur
## (`ClimberLook`) est posé par une démarche : pieds posés qui ne glissent pas (un pied d'appui, l'autre en arc,
## talon puis pointe), bassin qui monte, descend, se balance et tourne, épaules à contre-sens, bras pliés au balancier,
## penché selon la vitesse et la pente ; à l'arrêt, respiration et petits pas pour se replacer.
## Plus lent en montée et dans les éboulis ; on ne passe ni les pentes trop raides, ni la paroi, ni son bord.

const SPEED := 1.7      # m/s sur le plat
const MAX_GRADE := 0.9  # pente au-delà de laquelle on ne passe plus (~42°)
const STEP_T := 0.34    # durée d'un pas (pied en l'air, s)
const HIP := 1.18       # hauteur du centre du corps au-dessus du sol
const FOOT_W := 0.11    # écart des pieds de l'axe

var mountain: Mountain
var wall: Wall
var climber: Climber
var pos := Vector3.ZERO  # point au sol sous le grimpeur
var heading := 0.0       # 0 : face à la paroi (vers -z)
var move := Vector2.ZERO # stick de marche (x droite, y avant)
var cam_yaw := 0.0
var B := Vector3.ZERO    # centre du corps (caméra)
var _speed := 0.0
var _t := 0.0
var _plant: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]  # pied posé (point au sol)
var _from: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _to: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _swing: Array[float] = [-1.0, -1.0]  # avancement du pas en l'air (0 à 1), -1 : posé
var _cycle := 0.0  # 0 à 1 sur deux pas (balancier, bassin)
var _grade := 0.0


func place(p: Vector3, a: float) -> void:
	pos = Vector3(p.x, mountain.height(p.x, p.z), p.z)
	heading = a
	_speed = 0.0
	move = Vector2.ZERO
	climber.look.relax()
	for i in 2:
		_plant[i] = _ground(_rest_foot(i))
		_swing[i] = -1.0
	_pose(0.0, 0.0)


func forward() -> Vector3:
	return Vector3(-sin(heading), 0.0, -cos(heading))


func _process(delta: float) -> void:
	var fwd := Vector3(-sin(cam_yaw), 0.0, -cos(cam_yaw))
	var right := Vector3(cos(cam_yaw), 0.0, -sin(cam_yaw))
	var want := fwd * move.y + right * move.x
	var amount := minf(move.length(), 1.0)
	if amount > 0.1:
		heading = lerp_angle(heading, atan2(-want.x, -want.z), minf(1.0, 8.0 * delta))
	var f := forward()
	var target := SPEED * amount
	var ahead := pos + f * 0.5
	var grade := (mountain.height(ahead.x, ahead.z) - pos.y) / 0.5
	if absf(grade) > MAX_GRADE or _blocked(ahead):
		target = 0.0
	else:
		target *= clampf(1.0 - maxf(grade, 0.0) * 0.9, 0.35, 1.0)  # montée
		if mountain._weights(pos.x, pos.y, pos.z, 1.0).g > 0.5:
			target *= 0.75  # éboulis
	_speed = move_toward(_speed, target, 3.0 * delta)
	_grade = grade
	var np := pos + f * _speed * delta
	pos = Vector3(np.x, mountain.height(np.x, np.z), np.z)
	_t += delta
	_step_feet(delta)
	_pose(_speed / SPEED, delta)


## La paroi : on ne marche pas dedans depuis le bas, ni dans le vide depuis son bord.
func _blocked(p: Vector3) -> bool:
	if Mountain.cliff(p.x) < 0.3:
		return false
	if pos.y < Wall.TOP - 2.0:
		return p.z < wall.depth(p.x, clampf(pos.y + 1.0, 0.0, Wall.TOP)) + 0.45
	return p.z > wall.base_depth(p.x, Wall.TOP) - 0.4


## Au pied de la falaise (partout où elle est grimpable) : on peut se mettre à grimper.
func can_climb() -> bool:
	return absf(pos.x) < Wall.CLIMB_X + 3.0 and pos.y < 1.5 and pos.z < wall.base_depth(pos.x, 0.5) + 2.5


func _ground(p: Vector3) -> Vector3:
	return Vector3(p.x, mountain.height(p.x, p.z), p.z)


func _rest_foot(i: int) -> Vector3:
	var r := forward().cross(Vector3.UP)
	return pos + r * (FOOT_W * (-1.0 if i == 0 else 1.0))


## Pas : un pied à la fois ; en marche on alterne sans arrêt, à l'arrêt on se replace si un pied est loin.
func _step_feet(delta: float) -> void:
	var f := forward()
	var moving := _speed > 0.05
	var dur := STEP_T * (1.0 if moving else 1.3)
	for i in 2:
		if _swing[i] >= 0.0:
			_swing[i] += delta / dur
			if _swing[i] >= 1.0:
				_swing[i] = -1.0
				_plant[i] = _to[i]
	if _swing[0] < 0.0 and _swing[1] < 0.0:
		# le pied le plus en retard sur sa place repart
		var best := -1
		var worst := 0.06 if moving else 0.14
		for i in 2:
			var d := (_plant[i] - _rest_foot(i)).length() + (0.0 if i == _last_step() else 0.02)
			if moving:
				d = -(_plant[i] - pos).dot(f) + 0.2 + (0.05 if i != _last_step() else 0.0)
			if d > worst:
				worst = d
				best = i
		if best >= 0:
			_last = best
			_swing[best] = 0.0
			_from[best] = _plant[best]
			_to[best] = _ground(_rest_foot(best) + f * _speed * dur * 1.5)
	if moving:
		var k := 0.5 * float(_last) + 0.5 * maxf(_swing[_last], 0.0)
		_cycle = fposmod(k, 1.0)


var _last := 1


func _last_step() -> int:
	return _last


func _pose(k: float, _delta: float) -> void:
	var f := forward()
	var r := f.cross(Vector3.UP)
	var lean := 0.04 + 0.08 * k + maxf(_grade, 0.0) * 0.35
	var u := (Vector3.UP + f * lean).normalized()
	var w := TAU * _cycle
	var feet := []
	var toes := []
	var low := INF
	for i in 2:
		var ankle: Vector3
		var toe: Vector3
		if _swing[i] >= 0.0:  # en l'air : arc, pointe vers le bas au départ, relevée à l'arrivée
			var t := _swing[i]
			var e := t * t * (3.0 - 2.0 * t)
			var g := _from[i].lerp(_to[i], e)
			ankle = g + Vector3.UP * (0.07 + 0.1 * sin(PI * t) * maxf(k, 0.4))
			toe = ankle + f * 0.13 - Vector3.UP * (0.07 + 0.05 * (1.0 - t) - 0.05 * t)
			low = minf(low, g.y + 0.1)
		else:  # posé : talon qui se décolle quand le pied passe derrière
			var behind := clampf(-(_plant[i] - pos).dot(f) / 0.3, 0.0, 1.0) * k
			var g := _plant[i]
			toe = _ground(g + f * 0.13)
			ankle = g + Vector3.UP * (0.07 + 0.06 * behind) - f * (0.03 * behind)
			low = minf(low, g.y)
		feet.append(ankle)
		toes.append(toe)
	var idle := 1.0 - k
	var bob := -0.025 * k * cos(2.0 * w) + 0.008 * idle * sin(_t * 1.7)  # respiration à l'arrêt
	var sway := 0.03 * k * sin(w) + 0.02 * idle * sin(_t * 0.45)  # poids sur le pied d'appui
	B = Vector3(pos.x, minf(low, pos.y) + HIP + bob, pos.z) + r * sway
	var rc := r.rotated(Vector3.UP, -0.14 * k * sin(w))  # épaules à contre-sens du bassin
	var rh := r.rotated(Vector3.UP, 0.1 * k * sin(w))
	var roots := [B + u * 0.24 - rc * 0.19, B + u * 0.24 + rc * 0.19, B - u * 0.26 - rh * 0.1, B - u * 0.26 + rh * 0.1]
	var mids := []
	var ends := []
	for i in 2:  # bras : balancier opposé à la jambe du même côté, coude plié devant
		var side := -1.0 if i == 0 else 1.0
		var swing := 0.24 * k * sin(w + (PI if i == 0 else 0.0)) + 0.015 * idle * sin(_t * 1.7)
		var hand: Vector3 = roots[i] + Vector3.DOWN * 0.56 + f * swing + rc * (side * 0.07) \
				+ Vector3.UP * maxf(swing, 0.0) * 0.35 + f * 0.04
		mids.append(roots[i] + Vector3.DOWN * 0.28 - f * 0.08 + rc * (side * 0.05))
		ends.append(hand)
	for i in 2:  # genoux vers l'avant
		mids.append(roots[2 + i] + f * 0.3 + Vector3.DOWN * 0.4)
		ends.append(feet[i])
	var cols := []
	for i in 4:
		cols.append(climber.limb_color(i))
	climber.look.render(B + u * 0.2, B - u * 0.26, B + u * 0.47, rc, rh, roots, mids, ends,
			[Vector3.ZERO, Vector3.ZERO, toes[0], toes[1]], [false, false, false, false], cols, climber.rope.left(), 0.0)
