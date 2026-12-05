class_name Sticks
extends Control
## Quatre sticks en bas de l'écran (mains en haut, pieds en bas) et un petit stick corps au centre, multitouche.
## Ailleurs sur l'écran : un doigt fait tourner la caméra, deux doigts zooment.
## En marche (`walking`) : un seul stick de marche et le bouton Grimper au pied de la paroi.

signal camera_drag(rel: Vector2)
signal camera_pinch(factor: float)
signal study(on: bool)          # bouton œil : étudier la voie
signal study_pan(rel: Vector2)  # glisser sur l'œil : haut/bas suit la voie, gauche/droite tourne autour
signal walk_move(v: Vector2)    # stick de marche (x droite, y avant)
signal climb_pressed

const LABELS := ["MG", "MD", "PG", "PD", "CORPS"]
const BODY := 4
const EYE := 5
const PITON := 6
const WALK := 7
const CLIMB := 8
const BODY_COL := Color(0.95, 0.95, 0.95)

var climber: Climber
var _touch := {}  # index du doigt -> stick (0..4) ou -1 (caméra)
var _cam := {}    # index du doigt -> position (doigts caméra)
var _val: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO,
		Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]  # repère écran
var walking := false
var climb_ok := false  # au pied de la paroi


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE


func center(i: int) -> Vector2:
	var s := get_viewport_rect().size
	if i == BODY:
		return Vector2(s.x * 0.5, s.y * 0.8275)
	if i == EYE:
		return Vector2(s.x * 0.42, s.y * 0.955)
	if i == PITON:
		return Vector2(s.x * 0.58, s.y * 0.955)
	if i == WALK:
		return Vector2(s.x * 0.27, s.y * 0.84)
	if i == CLIMB:
		return Vector2(s.x * 0.76, s.y * 0.84)
	return Vector2(s.x * (0.22 if i % 2 == 0 else 0.78), s.y * (0.755 if i < 2 else 0.9))


func radius(i := 0) -> float:
	var s := get_viewport_rect().size
	var k := 0.62 if i == BODY else (0.42 if i == EYE or i == PITON else 1.0)
	if i == WALK:
		k = 1.25
	elif i == CLIMB:
		k = 0.7
	return minf(s.x * 0.15, s.y * 0.066) * k


func top_of_sticks() -> float:
	return center(0).y - radius() * 1.2


func _pick(pos: Vector2) -> int:
	var best := -1
	var bd := 1.4
	var choices := ([WALK, CLIMB] if climb_ok else [WALK]) if walking else [0, 1, 2, 3, 4, 5, 6]
	for i: int in choices:
		if _touch.values().has(i):
			continue
		var d := pos.distance_to(center(i)) / radius(i)
		if d < bd:
			bd = d
			best = i
	return best


func _apply(i: int, pos: Vector2) -> void:
	var v := (pos - center(i)) / radius(i)
	if v.length() > 1.0:
		v = v.normalized()
	_val[i] = v
	if i == WALK:
		walk_move.emit(Vector2(v.x, -v.y))
	elif i == BODY:
		climber.body_move(Vector2(v.x, -v.y))
	else:
		climber.stick_move(i, Vector2(v.x, -v.y))


func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed:
			var s := _pick(e.position)
			_touch[e.index] = s
			if s == WALK:
				_apply(s, e.position)
			elif s == CLIMB:
				climb_pressed.emit()
			elif s == EYE:
				study.emit(true)
			elif s == PITON:
				climber.piton_action()
			elif s == BODY:
				climber.body_begin()
				_apply(s, e.position)
			elif s >= 0:
				climber.stick_begin(s)
				_apply(s, e.position)
			else:
				_cam[e.index] = e.position
		elif _touch.has(e.index):
			var s: int = _touch[e.index]
			if s == WALK:
				_val[s] = Vector2.ZERO
				walk_move.emit(Vector2.ZERO)
			elif s == EYE:
				study.emit(false)
			elif s == BODY:
				climber.body_end()
				_val[s] = Vector2.ZERO
			elif s >= 0 and s < 4:
				climber.stick_end(s)
				_val[s] = Vector2.ZERO
			_touch.erase(e.index)
			_cam.erase(e.index)
	elif e is InputEventScreenDrag and _touch.has(e.index):
		var s: int = _touch[e.index]
		if s == EYE:
			study_pan.emit(e.relative)
		elif s == PITON or s == CLIMB:
			pass
		elif s >= 0:
			_apply(s, e.position)
		elif _cam.size() >= 2:
			var other: int = -1
			for k: int in _cam:
				if k != e.index:
					other = k
			var o: Vector2 = _cam[other]
			var before := o.distance_to(_cam[e.index])
			_cam[e.index] = e.position
			if before > 1.0:
				camera_pinch.emit(o.distance_to(e.position) / before)
		else:
			_cam[e.index] = e.position
			camera_drag.emit(e.relative)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var r := radius()
	var font := get_theme_default_font()
	if walking:
		_draw_walk(font)
		return
	for i in 4:
		var c := center(i)
		var col: Color = Climber.STICK_COL[i]
		draw_circle(c, r, Color(0, 0, 0, 0.3))
		draw_arc(c, r, 0.0, TAU, 48, col, 4.0, true)
		# repère du bas : maintenir le stick ici pour secouer le membre
		var shake := climber != null and climber.shaking[i]
		var sc := Color(1, 1, 1, 0.9) if shake else Color(1, 1, 1, 0.3)
		var wide := 0.93 if i < 2 else 0.55  # bras : tout le bas du stick ; pieds : le bord du bas
		draw_arc(c, r * 0.9, PI * 0.5 - wide, PI * 0.5 + wide, 20, sc, 7.0 if shake else 5.0, true)
		draw_string(font, c + Vector2(-r * 0.2, -r * 0.55), LABELS[i], HORIZONTAL_ALIGNMENT_LEFT, -1,
				int(r * 0.26), col)
		var k := c + _val[i] * r
		var kc := climber.limb_color(i) if climber else col
		draw_circle(k, r * 0.36, kc)
		draw_arc(k, r * 0.36, 0.0, TAU, 24, col, 3.0, true)
	# stick corps : s'illumine pendant l'élan d'un jeté
	var bc := center(BODY)
	var br := radius(BODY)
	var jete := climber != null and climber._jete > 0.0
	draw_circle(bc, br, Color(1, 1, 1, 0.35) if jete else Color(0, 0, 0, 0.3))
	draw_arc(bc, br, 0.0, TAU, 40, BODY_COL, 3.0, true)
	draw_string(font, bc + Vector2(-br * 0.5, -br * 0.5), LABELS[BODY], HORIZONTAL_ALIGNMENT_LEFT, -1,
			int(br * 0.3), BODY_COL)
	var bk := bc + _val[BODY] * br
	draw_circle(bk, br * 0.38, Color(0.75, 0.32, 0.18))
	draw_arc(bk, br * 0.38, 0.0, TAU, 24, BODY_COL, 2.5, true)
	# bouton œil
	var ec := center(EYE)
	var er := radius(EYE)
	var on := _touch.values().has(EYE)
	draw_circle(ec, er, Color(1, 1, 1, 0.4) if on else Color(0, 0, 0, 0.35))
	draw_arc(ec, er, 0.0, TAU, 32, BODY_COL, 2.5, true)
	var eye := PackedVector2Array()
	for k in 17:  # paupière du haut puis du bas
		var a := PI * k / 16.0
		eye.append(ec + Vector2(-cos(a) * er * 0.68, -sin(a) * er * 0.38))
	for k in 17:
		var a := PI * k / 16.0
		eye.append(ec + Vector2(cos(a) * er * 0.68, sin(a) * er * 0.38))
	draw_polyline(eye, BODY_COL, 2.5, true)
	draw_circle(ec, er * 0.2, BODY_COL)
	# bouton piton : planter (marteau + pitons restants), se vacher, se décrocher
	var pc := center(PITON)
	var pr := radius(PITON)
	var mode := climber.piton_mode() if climber else ""
	var ok := mode == "vacher" or mode == "decrocher"
	draw_circle(pc, pr, Color(0.3, 0.8, 0.4, 0.45) if ok else Color(0, 0, 0, 0.35))
	draw_arc(pc, pr, 0.0, TAU, 32, BODY_COL, 2.5, true)
	var fs := int(pr * 0.42)
	match mode:
		"planter", "occupe", "":
			draw_line(pc + Vector2(-pr * 0.35, pr * 0.45), pc + Vector2(pr * 0.15, -pr * 0.1), BODY_COL, 3.0)
			draw_colored_polygon(PackedVector2Array([pc + Vector2(-0.05, -0.45) * pr, pc + Vector2(0.45, 0.05) * pr,
					pc + Vector2(0.3, 0.2) * pr, pc + Vector2(-0.2, -0.3) * pr]), BODY_COL)
			draw_string(font, pc + Vector2(pr * 0.05, pr * 0.62), str(climber.rope.left()) if climber else "",
					HORIZONTAL_ALIGNMENT_LEFT, -1, fs, BODY_COL)
			if mode == "occupe":
				draw_arc(pc, pr * 1.12, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - climber._place_t / Climber.PLACE_TIME),
						24, Color(1, 0.85, 0.3), 4.0)
		"vacher":
			draw_string(font, pc + Vector2(-pr * 0.8, pr * 0.15), "RELAIS", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, BODY_COL)
		"decrocher":
			draw_string(font, pc + Vector2(-pr * 0.75, pr * 0.15), "PARTIR", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, BODY_COL)


func _draw_walk(font: Font) -> void:
	var c := center(WALK)
	var r := radius(WALK)
	draw_circle(c, r, Color(0, 0, 0, 0.3))
	draw_arc(c, r, 0.0, TAU, 48, BODY_COL, 4.0, true)
	draw_string(font, c + Vector2(-r * 0.3, -r * 0.6), "MARCHE", HORIZONTAL_ALIGNMENT_LEFT, -1, int(r * 0.18), BODY_COL)
	var k := c + _val[WALK] * r
	draw_circle(k, r * 0.34, Color(0.75, 0.32, 0.18))
	draw_arc(k, r * 0.34, 0.0, TAU, 24, BODY_COL, 3.0, true)
	if climb_ok:
		var bc := center(CLIMB)
		var br := radius(CLIMB)
		draw_circle(bc, br, Color(0.3, 0.8, 0.4, 0.55))
		draw_arc(bc, br, 0.0, TAU, 40, BODY_COL, 3.0, true)
		draw_string(font, bc + Vector2(-br * 0.72, br * 0.12), "GRIMPER", HORIZONTAL_ALIGNMENT_LEFT, -1, int(br * 0.34),
				BODY_COL)
