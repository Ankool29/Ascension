class_name Editor
extends Control
## Éditeur de paroi, au doigt : caméra libre devant la falaise, palette de blocs (rebords, bac, fissure, toit, vire,
## gomme…), poser d'un toucher, glisser pour déplacer, deux doigts pour tourner et agrandir le bloc choisi (ou zoomer),
## appui long pour supprimer, annuler / refaire, Essayer pour grimper la voie. Retouches gardées par `Wall.edits`.

signal try_route(x: float)
signal leave

const NAMES := ["Rebord", "Long", "Réglette", "Bac", "Écaille", "Pincée", "Trou", "Fissure", "Dièdre", "Toit",
		"Vire", "Bosse", "Creux", "Gomme"]
const TOP_BTN := ["Annuler", "Refaire", "Essayer", "Quitter"]
const LONG_PRESS := 0.6

var wall: Wall
var cam: Camera3D
var active := false
var cx := 0.0
var cy := 3.0
var dist := 6.0
var tool := 0
var sel := -1
var _undo: Array = []
var _redo: Array = []
var _touch := {}   # doigt -> position
var _start := {}   # doigt -> [position de départ, instant, bloc touché]
var _moved := false
var _pinch := 0.0
var _angle := 0.0
var _live := false  # un bloc bouge : mise à jour de la paroi en attente
var _live_t := 0.0


func open(x: float, y: float) -> void:
	active = true
	visible = true
	cx = clampf(x, -Wall.FX + 1.0, Wall.FX - 1.0)
	cy = clampf(y, 1.5, Wall.TOP - 1.0)
	sel = -1
	_touch.clear()
	_start.clear()
	queue_redraw()


func close() -> void:
	active = false
	visible = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func _process(delta: float) -> void:
	if not active:
		return
	var z := wall.smooth_depth(cx, cy)
	cam.v_offset = 0.0
	cam.look_at_from_position(Vector3(cx, cy, z + dist), Vector3(cx, cy, z))
	wall.track(cx, cy)
	_live_t -= delta
	if _live and _live_t <= 0.0:
		_live = false
		_live_t = 0.12
		wall.set_edits(wall.edits)
	queue_redraw()


# --- Disposition à l'écran ---

func _bar_h() -> float:
	return get_viewport_rect().size.y * 0.07


func _pal_rect(k: int) -> Rect2:
	var s := get_viewport_rect().size
	var w := s.x / 7.0
	var h := s.y * 0.065
	var row := k / 7
	return Rect2((k % 7) * w, s.y - h * (2 - row) - s.y * 0.02, w, h)


func _top_rect(k: int) -> Rect2:
	var s := get_viewport_rect().size
	return Rect2(k * s.x / 4.0, s.y * 0.035, s.x / 4.0, _bar_h())


func _in_ui(p: Vector2) -> bool:
	var s := get_viewport_rect().size
	return p.y < s.y * 0.035 + _bar_h() or p.y > _pal_rect(0).position.y


## Point de la paroi sous le doigt (rayon de la caméra jusqu'à la roche).
func _wall_point(p: Vector2) -> Vector2:
	var o := cam.project_ray_origin(p)
	var d := cam.project_ray_normal(p)
	var z := wall.base_depth(cx, cy)
	var q := Vector3.ZERO
	for k in 5:
		var t := (z - o.z) / minf(d.z, -0.01)
		q = o + d * t
		z = wall.depth(q.x, q.y)
	return Vector2(q.x, q.y)


func _push() -> void:
	_undo.append(wall.edits.duplicate(true))
	_redo.clear()


func _commit() -> void:
	wall.set_edits(wall.edits)
	wall.save_edits()


# --- Doigts ---

func _input(e: InputEvent) -> void:
	if not active:
		return
	if e is InputEventScreenTouch:
		get_viewport().set_input_as_handled()
		if e.pressed:
			_touch[e.index] = e.position
			var hit := -1
			if not _in_ui(e.position):
				var w := _wall_point(e.position)
				hit = wall.edit_at(w.x, w.y, 0.25 * dist / 6.0 + 0.1)
				if hit >= 0 and hit == sel:
					_push()  # on va déplacer le bloc choisi
			_start[e.index] = [e.position, Time.get_ticks_msec() / 1000.0, hit]
			_moved = _touch.size() > 1
			if _touch.size() == 2:
				var ps: Array = _touch.values()
				_pinch = (ps[0] as Vector2).distance_to(ps[1])
				_angle = ((ps[1] as Vector2) - (ps[0] as Vector2)).angle()
				if sel >= 0:
					_push()
		else:
			var st: Array = _start.get(e.index, [e.position, 0.0, -1])
			_touch.erase(e.index)
			_start.erase(e.index)
			if not _moved and _touch.is_empty():
				_tap(e.position, Time.get_ticks_msec() / 1000.0 - float(st[1]), int(st[2]))
			elif _touch.is_empty() and (sel >= 0):
				_commit()
	elif e is InputEventScreenDrag:
		get_viewport().set_input_as_handled()
		if not _touch.has(e.index):
			return
		var st: Array = _start.get(e.index, [e.position, 0.0, -1])
		if e.position.distance_to(st[0]) > 18.0:
			_moved = true
		_touch[e.index] = e.position
		if _touch.size() == 1 and _moved:
			if sel >= 0 and int(st[2]) == sel:  # glisser le bloc choisi
				var w := _wall_point(e.position)
				wall.edits[sel].x = w.x
				wall.edits[sel].y = w.y
				_live = true
			elif not _in_ui(st[0]):  # glisser la vue
				cx = clampf(cx - e.relative.x * dist * 0.0016, -Wall.FX + 1.0, Wall.FX - 1.0)
				cy = clampf(cy + e.relative.y * dist * 0.0016, 0.5, Wall.TOP)
		elif _touch.size() == 2:
			var ps: Array = _touch.values()
			var d: float = (ps[0] as Vector2).distance_to(ps[1])
			var a: float = ((ps[1] as Vector2) - ps[0]).angle()
			if sel >= 0:  # tourner et agrandir le bloc
				var b: Dictionary = wall.edits[sel]
				b.s = clampf(float(b.s) * d / maxf(_pinch, 1.0), 0.4, 3.0)
				b.a = float(b.a) + angle_difference(_angle, a)
				_live = true
			else:
				dist = clampf(dist * _pinch / maxf(d, 1.0), 1.5, 25.0)
			_pinch = d
			_angle = a


func _tap(p: Vector2, held: float, hit: int) -> void:
	for k in TOP_BTN.size():
		if _top_rect(k).has_point(p):
			_top_button(k)
			return
	for k in NAMES.size():
		if _pal_rect(k).has_point(p):
			tool = k
			sel = -1
			return
	if hit >= 0:
		if held > LONG_PRESS:  # appui long : supprimer
			_push()
			wall.edits.remove_at(hit)
			sel = -1
			_commit()
		else:
			sel = -1 if sel == hit else hit
		return
	if sel >= 0:
		sel = -1
		return
	var w := _wall_point(p)
	if absf(w.x) > Wall.FX - 0.5 or w.y < 0.1 or w.y > Wall.TOP:
		return
	_push()
	wall.edits.append({"t": Wall.BLOCKS[tool], "x": w.x, "y": w.y, "a": 0.0, "s": 1.0})
	sel = wall.edits.size() - 1
	_commit()


func _top_button(k: int) -> void:
	match k:
		0:
			if not _undo.is_empty():
				_redo.append(wall.edits.duplicate(true))
				wall.edits = _undo.pop_back()
				sel = -1
				_commit()
		1:
			if not _redo.is_empty():
				_undo.append(wall.edits.duplicate(true))
				wall.edits = _redo.pop_back()
				sel = -1
				_commit()
		2:
			try_route.emit(cx)
		3:
			leave.emit()


# --- Dessin ---

func _draw() -> void:
	if not active:
		return
	var font := get_theme_default_font()
	var fs := int(get_viewport_rect().size.y * 0.018)
	for k in TOP_BTN.size():
		var r := _top_rect(k).grow(-6.0)
		draw_rect(r, Color(0.1, 0.1, 0.12, 0.7))
		draw_string(font, r.position + Vector2(10, r.size.y * 0.62), TOP_BTN[k], HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
				Color.WHITE)
	for k in NAMES.size():
		var r := _pal_rect(k).grow(-4.0)
		draw_rect(r, Color(0.85, 0.6, 0.25, 0.9) if k == tool else Color(0.1, 0.1, 0.12, 0.7))
		draw_string(font, r.position + Vector2(6, r.size.y * 0.6), NAMES[k], HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 8, fs,
				Color.WHITE)
	for k in wall.edits.size():  # repère de chaque bloc posé
		var b: Dictionary = wall.edits[k]
		var p3 := Vector3(float(b.x), float(b.y), wall.depth(float(b.x), float(b.y)))
		if cam.is_position_behind(p3):
			continue
		var p := cam.unproject_position(p3)
		var c := Color(1.0, 0.75, 0.2) if k == sel else Color(1, 1, 1, 0.7)
		draw_arc(p, 14.0 if k == sel else 8.0, 0.0, TAU, 20, c, 3.0, true)
		if k == sel:
			draw_line(p, p + Vector2(28, 0).rotated(-float(b.a)), c, 3.0, true)
	draw_string(font, Vector2(16, get_viewport_rect().size.y * 0.035 + _bar_h() + fs * 1.6),
			"Paroi %.1f m — %s" % [cy, NAMES[tool]], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
