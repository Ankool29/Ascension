class_name Walker
extends Node3D
## Marche dans la montagne : le stick de marche oriente et avance par rapport à la caméra, le corps du grimpeur
## (`ClimberLook`) est posé par une démarche simple (pas, balancier des bras, épaules qui contrebalancent).
## Plus lent en montée et dans les éboulis ; on ne passe ni les pentes trop raides, ni la paroi, ni son bord.

const SPEED := 1.7      # m/s sur le plat
const MAX_GRADE := 0.9  # pente au-delà de laquelle on ne passe plus (~42°)
const STRIDE := 0.34    # demi-foulée (m)

var mountain: Mountain
var wall: Wall
var climber: Climber
var pos := Vector3.ZERO  # point au sol sous le grimpeur
var heading := 0.0       # 0 : face à la paroi (vers -z)
var move := Vector2.ZERO # stick de marche (x droite, y avant)
var cam_yaw := 0.0
var B := Vector3.ZERO    # centre du corps (caméra)
var _speed := 0.0
var _phase := 0.0


func place(p: Vector3, a: float) -> void:
	pos = Vector3(p.x, mountain.height(p.x, p.z), p.z)
	heading = a
	_speed = 0.0
	move = Vector2.ZERO
	_pose(0.0)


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
	_speed = move_toward(_speed, target, 4.0 * delta)
	var np := pos + f * _speed * delta
	pos = Vector3(np.x, mountain.height(np.x, np.z), np.z)
	_phase += _speed / (STRIDE * 2.0) * PI * delta
	_pose(_speed / SPEED)


## La paroi : on ne marche pas dedans depuis le bas, ni dans le vide depuis son bord.
func _blocked(p: Vector3) -> bool:
	if Mountain.cliff(p.x) < 0.3:
		return false
	if pos.y < Wall.TOP - 2.0:
		return p.z < wall.flank_depth(p.x, clampf(pos.y + 1.0, 0.0, Wall.TOP)) + 0.45
	return p.z > wall.flank_depth(p.x, Wall.TOP) - 0.4


## Au pied de la paroi, dans le couloir des prises : on peut se mettre à grimper.
func can_climb() -> bool:
	return absf(pos.x) < 2.2 and pos.y < 1.5 and pos.z < wall.depth(pos.x, 0.5) + 2.5


func _pose(k: float) -> void:
	var f := forward()
	var r := f.cross(Vector3.UP)
	var u := (Vector3.UP + f * 0.06 * k).normalized()  # léger penché en avant
	var feet := []
	var toes := []
	var ground := INF
	for s in 2:
		var off := _phase + (0.0 if s == 0 else PI)
		var side := -1.0 if s == 0 else 1.0
		var p := pos + r * (side * 0.12) + f * (STRIDE * k * sin(off))
		var gy := mountain.height(p.x, p.z)
		ground = minf(ground, gy)
		var lift := maxf(0.0, cos(off)) * 0.11 * k
		var ankle := Vector3(p.x, gy + 0.07 + lift, p.z)
		feet.append(ankle)
		toes.append(ankle + f * 0.13 - Vector3.UP * (0.07 - lift * 0.3))
	B = Vector3(pos.x, ground + 1.08 - 0.03 * absf(sin(_phase)) * k, pos.z)
	var twist := 0.12 * sin(_phase) * k
	var rc := r.rotated(Vector3.UP, twist)
	var rh := r.rotated(Vector3.UP, -twist * 0.6)
	var roots := [B + u * 0.24 - rc * 0.19, B + u * 0.24 + rc * 0.19, B - u * 0.26 - rh * 0.1, B - u * 0.26 + rh * 0.1]
	var mids := []
	var ends := []
	for i in 2:  # bras : balancier opposé à la jambe
		var swing := -0.2 * sin(_phase + (PI if i == 0 else 0.0)) * k
		var side := -1.0 if i == 0 else 1.0
		mids.append(roots[i] + Vector3.DOWN * 0.3 - f * 0.1)
		ends.append(roots[i] + Vector3.DOWN * 0.6 + f * swing + rc * (side * 0.05))
	for i in 2:  # genoux vers l'avant
		mids.append(roots[2 + i] + f * 0.3 + Vector3.DOWN * 0.4)
		ends.append(feet[i])
	var cols := []
	for i in 4:
		cols.append(climber.limb_color(i))
	climber.look.render(B + u * 0.2, B - u * 0.26, B + u * 0.47, rc, rh, roots, mids, ends,
			[Vector3.ZERO, Vector3.ZERO, toes[0], toes[1]], [false, false, false, false], cols, climber.rope.left(), 0.0)
