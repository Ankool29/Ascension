class_name Climber
extends Node3D
## Grimpeur : quatre membres pilotés au stick (position, pas vitesse), corps placé automatiquement
## au centre des appuis ou au stick corps (avec jeté), fatigue par membre lue à la couleur,
## chute en pantin (points et liens), pitons, corde et relais.

signal fell(height: float, caught: bool)  # caught : la corde retient le grimpeur
signal note(text: String)
signal summit
signal hold_broken(pos: Vector3, n: Vector3)

enum { LH, RH, LF, RF }
## hold_id : index de prise, ou un appui spécial
const GROUND := -1
const NONE := -2
const VIRE := -3
const JAM := -4    # coincement dans la fissure
const ADH := -5    # pied en adhérence sur la dalle lisse
const JAM_SET := 0.6    # temps pour bien caler un coincement (s)
const JAM_UNDO := 0.4   # temps pour le défaire (s)
const NAMES := ["Main gauche", "Main droite", "Pied gauche", "Pied droit"]
const STICK_COL := [Color(0.35, 0.85, 1.0), Color(1.0, 0.85, 0.25), Color(1.0, 0.45, 0.85), Color(0.5, 1.0, 0.45)]
const SIDE := [-1.0, 1.0, -1.0, 1.0]
## Proportions d'un grimpeur de 1,75 m (envergure ≈ taille) : bras 64 cm de l'épaule à la prise, jambe 87 cm.
const L1 := [0.31, 0.31, 0.44, 0.44]  # bras, cuisse
const L2 := [0.33, 0.33, 0.43, 0.43]  # avant-bras et main, jambe
const SCAPULA := 0.07  # l'épaule se lève quand le bras passe au-dessus de la tête (m)
const TIPTOE := 0.08   # pointe des pieds quand on pousse pour aller chercher (m)
## Position de repos (stick au centre) et rayon couvert par le stick, en mètres dans le plan de la paroi.
const REST := [Vector2(-0.12, 0.15), Vector2(0.12, 0.15), Vector2(-0.1, -0.55), Vector2(0.1, -0.55)]
const REACH := [0.78, 0.78, 0.72, 0.72]
## Zones atteignables, d'après les amplitudes articulaires (repère du membre : x vers l'extérieur, y vers le haut, m).
const LEG_TOP := 0.15   # pied haut : au plus 15 cm au-dessus de la hanche (flexion de hanche ~120°)
const LEG_IN := -0.12   # le pied ne passe pas sous l'autre jambe
const ARM_LOW := -0.55  # la main ne descend pas bien plus bas que la hanche
const ARM_IN := -0.2    # ni passer de l'autre côté, sauf au-dessus de l'épaule (main croisée devant le visage)
const MIN_FOLD := [0.18, 0.18, 0.3, 0.3]  # coude plié au plus ~145°, genou ~140° : distance minimale
const GRAB_R := 0.3     # distance entre le geste et la prise pour saisir
const BODY_RANGE := 0.4  # déplacement du corps au stick corps (m)
const JETE_TIME := 0.55  # durée de l'élan d'un jeté (s)
const JETE_BONUS := 0.25 # portée gagnée au sommet de l'élan (m)
const BODY_GAP := 0.3    # distance du bassin à la paroi
const ANKLE := Vector2(0.13, 0.07)  # cheville par rapport à la pointe du pied (hors paroi, en haut)
const SHAKE_DELAY := 0.25 # stick maintenu vers le bas : secouer
const PLACE_TIME := 1.5  # temps pour planter un piton (s)
const SLING := 0.55      # longueur de la longe quand on se vache (m)
const STRETCH := 0.4     # allongement de la corde qui amortit la chute (m)
const CLIP_RANGE := 1.2  # distance au piton pour pouvoir se vacher (m)
const COL_ARM := ClimberLook.JACKET
const COL_LEG := ClimberLook.PANTS
const COL_TIRED := Color(1.0, 0.55, 0.08)
const COL_DEAD := Color(0.95, 0.07, 0.04)
const LINKS := [[0, 1], [1, 2], [1, 3], [1, 4], [3, 4], [2, 9], [2, 10], [9, 10], [3, 9], [4, 10], [3, 10],
		[4, 9], [0, 3], [0, 4], [3, 5], [5, 7], [4, 6], [6, 8], [9, 11], [11, 13], [10, 12], [12, 14]]

var wall: Wall
var attached: Array[bool] = [false, false, false, false]
var anchor: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var hold_id: Array[int] = [NONE, NONE, NONE, NONE]
var end_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var fatigue: Array[float] = [0.0, 0.0, 0.0, 0.0]
var load: Array[float] = [0.0, 0.0, 0.0, 0.0]
var controlled: Array[bool] = [false, false, false, false]
var stick: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
var shaking: Array[bool] = [false, false, false, false]
var _bottom: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _jam_t: Array[float] = [0.0, 0.0, 0.0, 0.0]   # depuis quand le coincement est placé
var _unjam: Array[float] = [0.0, 0.0, 0.0, 0.0]   # temps restant pour défaire un coincement
var B := Vector3(0, 1, 0.3)  # centre du corps
var U := Vector3.UP          # axe du buste
var falling := false
var won := false
var _t := 0.0
var _rng := RandomNumberGenerator.new()
# stick corps et jeté
var body_active := false
var body_stick := Vector2.ZERO
var _body_base := Vector3.ZERO
var _center_t := 0.0  # dernier moment où le stick corps était au centre
var _edge_t := -1.0   # moment où il a atteint le bord d'un coup sec
var _jete := 0.0      # temps restant de l'élan
var _jete_dir := Vector3.ZERO
var _jete_base := Vector3.ZERO
var _jete_grab := false
# pitons, corde, relais
var rope: Rope
var hanging := false   # suspendu à la corde (après une chute retenue, ou vaché)
var clipped := false   # vaché au relais
var _hang_p := Vector3.ZERO  # piton qui retient
var _hang_r := 0.0           # longueur de corde entre ce piton et le baudrier
var _caught := false   # chute en cours, retenue par un piton
var _fall_t := 0.0
var _place_t := 0.0    # temps restant pour planter le piton en cours
var _place_limb := -1
var _place_spot := Vector3.ZERO
var _place_n := Vector3.BACK
var _elev: Array[float] = [0.0, 0.0]  # élévation de l'omoplate de chaque bras (0 à 1)
var tiptoe := false  # sur la pointe des pieds
# présentation (étape 18) : ce qu'on voit suit la pose du jeu avec retard, poids et gestes, sans rien décider
const LIFT := 0.06        # la main ou le pied qui bouge se décolle de la roche (m)
const LIMB_RATE := 15.0   # vitesse de rattrapage des membres affichés (1/s)
const BODY_LAG := 6.0     # vitesse de rattrapage du corps affiché (1/s)
var _dt := 0.016
var _vis_ok := false
var _flat: Array[bool] = [false, false, false, false]  # pied à plat en adhérence sur la dalle
var _vis_end: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _edge_at: Array[Vector3] = [Vector3.INF, Vector3.INF, Vector3.INF, Vector3.INF]  # ancrage pour lequel _edges est calculé
var _edges := [[], [], [], []]
var _vis_off := Vector3.ZERO
var _vis_b := Vector3.ZERO
var _vis_look := Vector3.ZERO
var _rest_t := 0.0
var _sit := 0.0
var _entry := 0.0        # mise en paroi : 1 au départ, descend à 0
var _delay: Array[float] = [0.0, 0.0, 0.0, 0.0]  # chaque membre part à son tour
var _breath := 0.0
var _won_t := 0.0
const ENTRY_DELAY := [0.0, 0.3, 0.6, 0.8]
var twist := 0.0  # rotation du bassin et du buste par rapport à la paroi (rad, ±1,2 : de profil)

# rendu
var look: ClimberLook
var _markers: Array[MeshInstance3D] = []
var _spots: Array[MeshInstance3D] = []  # appui spécial visé (vire, coincement)
# pantin
var _p := PackedVector3Array()
var _pp := PackedVector3Array()
var _rest: Array[float] = []


func _ready() -> void:
	_build_body()
	rope = Rope.new()
	add_child(rope)


static func length(i: int) -> float:
	return L1[i] + L2[i]


func limb_color(i: int) -> Color:
	var base: Color = COL_ARM if i < 2 else COL_LEG
	var f := fatigue[i]
	if f < 0.6:
		return base.lerp(COL_TIRED, clampf((f - 0.1) / 0.5, 0.0, 1.0))
	return COL_TIRED.lerp(COL_DEAD, (f - 0.6) / 0.4)


func focus_point() -> Vector3:
	if falling:
		return _p[2]
	return B


# --- Commandes ---

func stick_begin(i: int) -> void:
	if falling or won or i == _place_limb:
		return
	controlled[i] = true
	shaking[i] = false
	_bottom[i] = 0.0
	if attached[i]:
		if hold_id[i] == JAM:
			_unjam[i] = JAM_UNDO
		_release(i)


func stick_move(i: int, v: Vector2) -> void:
	stick[i] = v


func body_begin() -> void:
	if falling or won:
		return
	body_active = true
	_body_base = B
	body_stick = Vector2.ZERO
	_center_t = _t
	_edge_t = -1.0


func body_move(v: Vector2) -> void:
	if not body_active:
		return
	if v.length() < 0.3:
		_center_t = _t
		_edge_t = -1.0
	elif v.length() > 0.85 and body_stick.length() <= 0.85:
		_edge_t = _t if _t - _center_t < 0.2 else -1.0  # coup sec du centre au bord
	body_stick = v


func body_end() -> void:
	if not body_active:
		return
	body_active = false
	if _edge_t >= 0.0 and _t - _edge_t < 0.35 and body_stick.length() > 0.8:
		_start_jete(body_stick)
	body_stick = Vector2.ZERO


func harness() -> Vector3:
	return B - U * 0.22


## Ce que fait le bouton piton maintenant : "planter", "vacher", "decrocher", "occupe" ou "".
func piton_mode() -> String:
	if falling or won:
		return ""
	if _place_t > 0.0:
		return "occupe"
	if clipped:
		return "decrocher"
	var k := rope.nearest(harness())
	if k >= 0 and rope.pitons[k].distance_to(harness()) < CLIP_RANGE:
		return "vacher"
	return "planter"


func piton_action() -> void:
	match piton_mode():
		"decrocher":
			clipped = false
			_hang_r = _hang_p.distance_to(harness()) + 0.1
			note.emit("Décroché du relais")
		"vacher":
			_hang_p = rope.pitons[rope.nearest(harness())]
			_hang_r = SLING
			clipped = true
			hanging = true
			note.emit("Vaché au relais : repos")
		"planter":
			_start_place()


func _start_place() -> void:
	if rope.left() <= 0:
		note.emit("Plus de pitons")
		return
	var n_att := attached.count(true)
	if n_att < 3:
		note.emit("Il faut trois appuis pour planter")
		return
	var hand := -1  # la main accrochée la moins fatiguée lâche pour planter
	for i in [LH, RH]:
		if attached[i] and (hand < 0 or fatigue[i] < fatigue[hand]):
			hand = i
	if hand < 0:
		note.emit("Il faut une main pour planter")
		return
	var spot := _piton_spot(hand)
	if spot.is_empty():
		note.emit("Pas de fissure ici")
		return
	_release(hand)
	controlled[hand] = false
	_place_limb = hand
	_place_t = PLACE_TIME
	_place_spot = spot[0]
	_place_n = spot[1]


## Endroit où planter près de l'épaule : une fente de la roche (joint entre blocs, diaclase, fissure). [position, normale] ou [].
func _piton_spot(i: int) -> Array:
	var n := wall.smooth_normal(B.x, B.y)
	return wall.seam_spot(_root(i, B, U, _right(U, n)), 0.7)


func _plane(n: Vector3) -> Array[Vector3]:
	var tup := (Vector3.UP - n * n.dot(Vector3.UP)).normalized()
	return [tup, tup.cross(n).normalized()]


func _start_jete(v: Vector2) -> void:
	var pl := _plane(wall.smooth_normal(B.x, B.y))
	_jete_dir = (pl[1] * v.x + pl[0] * v.y).normalized()
	_jete = JETE_TIME
	_jete_base = B
	_jete_grab = false
	for i in 4:
		if attached[i]:
			fatigue[i] = minf(1.0, fatigue[i] + (0.15 if i < 2 else 0.06))


## Portée en plus pendant l'élan d'un jeté.
func _bonus() -> float:
	if _jete <= 0.0:
		return 0.0
	return JETE_BONUS * sin(PI * (1.0 - _jete / JETE_TIME))


func _end_jete() -> void:
	_jete = 0.0
	var r := _right(U, wall.smooth_normal(B.x, B.y))
	for k in 8:
		_constrain(r, 0.0)
	for i in 4:  # ce qui est trop loin après l'élan décroche
		if attached[i] and anchor[i].distance_to(_root(i, B, U, r)) > reach(i) * 1.08:
			_release(i)
			note.emit(NAMES[i] + " décroche !")
	if not _jete_grab:  # jeté raté : le choc fait lâcher une main fatiguée
		for i in 2:
			if attached[i] and fatigue[i] > 0.6:
				_release(i)
				note.emit(NAMES[i] + " lâche !")


## La prise peut-elle être saisie par ce membre : à portée du bras ou de la jambe et du geste du stick.
func can_reach(i: int, h: int, root: Vector3, n: Vector3) -> bool:
	if _reach_from(i, h, root, n):
		return true
	# une main peut aussi viser ce qu'elle atteindra une fois le corps redressé sur les jambes
	return i < 2 and _push_room() > 0.05 and _reach_from(i, h, root + U * _push_room(), n)


## Hauteur que le corps peut encore gagner en se redressant sur ses pieds (m).
func _push_room() -> float:
	var nf := 0
	var fy := 0.0
	for i in [LF, RF]:
		if attached[i]:
			nf += 1
			fy += anchor[i].y
	if nf == 0:
		return 0.0
	return clampf(fy / nf + 1.35 - B.y, 0.0, 0.45)


func _reach_from(i: int, h: int, root: Vector3, n: Vector3) -> bool:
	return _reach_point(i, wall.hold_pos[h], root, n)


func _reach_point(i: int, p: Vector3, root: Vector3, n: Vector3) -> bool:
	var b := _bonus()
	if p.distance_to(root) > reach(i) * 1.02 + b:
		return false
	var pl := _plane(n)
	var d := p - root
	var v: Vector2 = (Vector2(d.dot(pl[1]), d.dot(pl[0])) - REST[i]) / (REACH[i] + b)
	if v.length() > 1.0:  # le stick doit pouvoir l'atteindre
		return false
	for k in [0.45, 0.75]:  # un bombement entre l'épaule et la prise oblige le corps à s'écarter : reste-t-elle à portée ?
		var q := p.lerp(root, k)
		var out: float = (wall.depth(q.x, q.y) + 0.03 - q.z) / k
		if out > 0.0 and p.distance_to(root + Vector3.BACK * out) > reach(i) * 1.02 + b + 0.08:
			return false
	var lo := _local(i, root, p, n)
	return _zone(i, lo, twist).distance_to(lo) < 0.06


## Prise saisissable la plus proche de p, ou -1. Pendant un jeté, le corps file vers la prise visée :
## on cherche alors le long du geste, de l'épaule jusqu'à p.
func _candidate(i: int, root: Vector3, n: Vector3, p: Vector3) -> int:
	var best := -1
	var bd := GRAB_R
	var from := p
	if _jete > 0.0:
		from = root + (p - root) * 0.35
	var mid := (from + p) * 0.5
	for h in wall.holds_in(mid, GRAB_R + from.distance_to(p) * 0.5):
		var q := wall.hold_pos[h]
		var c := Geometry3D.get_closest_point_to_segment(q, from, p)
		# distance mesurée le long de la paroi : la profondeur des blocs ne doit pas empêcher de saisir
		var d := Vector2(q.x - c.x, q.y - c.y).length() + absf(q.z - c.z) * 0.25
		if d < bd and can_reach(i, h, root, n):
			bd = d
			best = h
	return best


## Appui de roche autour de p (on se pose partout, la forme de la roche donne la qualité), s'il est atteignable.
func _contact(i: int, root: Vector3, n: Vector3, p: Vector3) -> Array:
	for r in [GRAB_R, GRAB_R * 0.5, 0.0]:  # le meilleur bord des environs, sinon plus près, sinon là où l'on vise
		var g := wall.grip_at(p, r, i >= LF)
		if not g.is_empty() and _reach_point(i, g[0], root, n):
			return g
	return []


func stick_end(i: int) -> void:
	if not controlled[i]:
		return
	controlled[i] = false
	if shaking[i]:
		shaking[i] = false
	else:
		_try_grab(i)
	stick[i] = Vector2.ZERO


## Départ au pied de la paroi, à l'abscisse x.
func reset(x := 0.0) -> void:
	falling = false
	won = false
	_vis_ok = false
	_entry = 1.0
	_won_t = 0.0
	_t = 0.0
	hanging = false
	clipped = false
	_caught = false
	twist = 0.0
	_place_t = 0.0
	_place_limb = -1
	rope.clear()
	rope.start = Vector3(x, 0.05, wall.depth(x, 0.0) + 1.2)
	_jete = 0.0
	body_active = false
	body_stick = Vector2.ZERO
	for i in 4:
		fatigue[i] = 0.0
		controlled[i] = false
		shaking[i] = false
		stick[i] = Vector2.ZERO
		_bottom[i] = 0.0
		_jam_t[i] = 0.0
		_unjam[i] = 0.0
	hold_id[LH] = NONE
	hold_id[RH] = NONE
	_flat.fill(false)
	attached[LH] = false
	attached[RH] = false
	_attach(LH, wall.nearest_hold(x - 0.3, 1.8))
	_attach(RH, wall.nearest_hold(x + 0.32, 1.9))
	for i in [LF, RF]:
		var fx: float = x + SIDE[i] * 0.15
		anchor[i] = Vector3(fx, 0.03, wall.depth(fx, 0.0) + 0.14)
		attached[i] = true
		hold_id[i] = GROUND
	for i in [LH, RH]:  # pas de prise à portée : la main pend
		if not attached[i]:
			anchor[i] = Vector3(x + SIDE[i] * 0.3, 0.95, wall.depth(x, 0.95) + 0.3)
	B = Vector3(x, 1.05, wall.smooth_depth(x, 1.05) + BODY_GAP)
	U = Vector3.UP
	for i in 4:
		end_pos[i] = anchor[i]
	for k in 40:
		_solve_body(0.1)
	_draw_pose()


func _attach(i: int, h: int) -> void:
	if h < 0:
		return
	attached[i] = true
	hold_id[i] = h
	anchor[i] = wall.hold_pos[h]
	if i < 2:
		wall.chalk(h)


func _release(i: int) -> void:
	attached[i] = false
	hold_id[i] = NONE


func _try_grab(i: int) -> void:
	var n := wall.smooth_normal(B.x, B.y)
	var root := _root(i, B, U, _right(U, n))
	var h := _candidate(i, root, n, _stick_target(i, root, n))
	if h < 0:
		h = _candidate(i, root, n, end_pos[i])
	# viser la fissure ou une vire l'emporte sur les prises voisines
	var sp := _special(i, root, n, _stick_target(i, root, n))
	if sp.is_empty() and h < 0:
		sp = _special(i, root, n, end_pos[i])
	if not sp.is_empty() and (sp[0] == VIRE or sp[0] == JAM):
		h = -1
	_flat[i] = h < 0 and not sp.is_empty() and sp[0] == ADH
	if h < 0 and (sp.is_empty() or sp[0] == ADH):  # pas de prise : un appui de roche
		var g := _contact(i, root, n, _stick_target(i, root, n))
		if g.is_empty():
			g = _contact(i, root, n, end_pos[i])
		if not g.is_empty():
			h = wall.add_contact(g)
			_flat[i] = _flat[i] and g[3] <= 0.015  # un rebord sous la pointe : le pied se pose dessus
			sp = []
	if h >= 0:
		_attach(i, h)
	elif not sp.is_empty():
		hold_id[i] = sp[0]
		anchor[i] = sp[1]
		attached[i] = true
		_jam_t[i] = 0.0
	if attached[i] and _jete > 0.0:
		_jete_grab = true


## Appui sans prise autour de p : vire, coincement dans la fissure, sol (pieds). [type, ancrage] ou [].
func _special(i: int, root: Vector3, n: Vector3, p: Vector3) -> Array:
	var lim := reach(i) * 1.02 + _bonus()
	var k := wall.ledge_at(p)
	if k >= 0:
		var a := wall.ledge_anchor(k, p.x)
		if a.distance_to(root) <= lim:
			return [VIRE, a]
	if Wall.in_crack(p.y) and absf(p.x - Wall.crack_x(p.y)) < 0.18:
		var cx := Wall.crack_x(p.y)
		var a := wall.surface(cx, p.y) + wall.normal(cx, p.y) * 0.03
		if a.distance_to(root) <= lim + 0.08:  # la main glisse dans la fissure
			return [JAM, a]
	if i >= LF and p.y < 0.25:
		return [GROUND, Vector3(p.x, 0.03, p.z)]
	if i >= LF and wall.big_normal(p.y).y > 0.25:  # dalle : le pied tient à plat sur la roche lisse
		var a := wall.surface(p.x, p.y) + wall.normal(p.x, p.y) * 0.02
		if a.distance_to(root) <= lim:
			return [ADH, a]
	return []


func _grip(i: int) -> float:
	var h := hold_id[i]
	if h >= 0:
		return Wall.GRIP[wall.hold_q[h]]
	if h == VIRE:
		return 2.2 if i < 2 else 1.0
	if h == ADH:
		return 0.7
	if h == JAM:  # mal calé au début, très solide une fois en place
		return lerpf(0.5, 1.5, clampf(_jam_t[i] / JAM_SET, 0.0, 1.0))
	return 1.0


## Pieds posés sur le sol ou une vire, corps au-dessus : on se tient debout.
func _standing() -> bool:
	var nf := 0
	var fy := 0.0
	for i in [LF, RF]:
		if attached[i]:
			if hold_id[i] != GROUND and hold_id[i] != VIRE:
				return false
			nf += 1
			fy += anchor[i].y
	return nf > 0 and B.y > fy / nf + 0.6


# --- Simulation ---

func _process(delta: float) -> void:
	_t += delta
	_dt = delta
	if falling:
		_vis_ok = false
		_ragdoll(delta)
		return
	if won:
		_won_t += delta
		_draw_pose()
		return
	if _jete > 0.0:
		_jete -= delta
		if _jete <= 0.0:
			_end_jete()
	if hanging and not clipped and attached.count(true) >= 2:
		hanging = false  # on a repris la paroi : on grimpe à nouveau
	var n := wall.smooth_normal(B.x, B.y)
	var r := _right(U, n)
	if _place_t > 0.0:
		_place_t -= delta
		if _place_t <= 0.0:
			rope.add(_place_spot, _place_n)
			note.emit("Piton planté (%d restants)" % rope.left())
			_place_limb = -1
	for i in 4:
		var root := _root(i, B, U, r)
		if i == _place_limb:  # coups de marteau
			end_pos[i] = _place_spot + _place_n * 0.06 + U * (0.06 * absf(sin(_t * 12.0)))
			continue
		if attached[i]:
			end_pos[i] = anchor[i]
			_jam_t[i] += delta
			continue
		if _unjam[i] > 0.0:  # on dégage encore la main ou le pied de la fissure
			_unjam[i] -= delta
			continue
		var target: Vector3
		var speed := 1.5
		if controlled[i]:
			var v := stick[i]
			# bras : tout le bas du stick sert à secouer (une main ne va pas chercher sous la hanche) ;
			# pied : seulement le bord du bas, et s'il ne vise aucune prise
			var low := v.y < -0.6 if i < 2 else (v.y < -0.8 and v.length() > 0.9)
			if low:
				_bottom[i] += delta
			else:
				_bottom[i] = 0.0
			shaking[i] = _bottom[i] > SHAKE_DELAY and (i < 2 or _candidate(i, root, n, _stick_target(i, root, n)) < 0)
			if shaking[i]:
				target = root + Vector3.DOWN * (reach(i) * 0.85) + n * 0.25 + r * (sin(_t * 28.0) * 0.07)
				speed = 4.0
			else:
				target = _stick_target(i, root, n)
				speed = 2.8
		else:
			target = root + Vector3.DOWN * (reach(i) * 0.9) + n * 0.12  # pend dans le vide
		end_pos[i] = end_pos[i].move_toward(target, speed * delta)
	_update_twist(delta, n, r)
	tiptoe = (controlled[LH] and not attached[LH]) or (controlled[RH] and not attached[RH])
	for i in [LH, RH]:  # l'épaule se lève quand le bras va au-dessus de la tête
		var dir := (end_pos[i] - _root(i, B, U, r)).normalized()
		_elev[i] = move_toward(_elev[i], clampf(dir.dot(U) * 1.6 - 0.6, 0.0, 1.0), 3.0 * delta)
	_update_loads(wall.big_normal(B.y))
	_update_fatigue(delta)
	if _check_fall():
		return
	_solve_body(delta)
	_update_lit(n)
	if attached[LH] and attached[RH] and anchor[LH].y > 29.3 and anchor[RH].y > 29.3:
		won = true
		wall.set_lit({})
		for sp in _spots:
			sp.visible = false
		summit.emit()
	_draw_pose()
	rope.update(harness())


## Ramène une position (repère du membre) dans ce que l'articulation permet.
static func _zone(i: int, o: Vector2, tw := 0.0) -> Vector2:
	var x := o.x
	var y := o.y
	var prof := absf(sin(tw))  # de profil, on peut croiser bras et jambes
	if i >= LF:
		y = minf(y, LEG_TOP)
		# écart d'un grimpeur souple (hanche fléchie et ouverte) : jambe presque à l'horizontale, moins quand le pied monte
		x = clampf(x, LEG_IN - 0.23 * prof, 0.45 + 0.6 * maxf(0.0, -y))
	else:
		y = maxf(y, ARM_LOW)
		x = maxf(x, ARM_IN - 0.18 * clampf(y / 0.4, 0.0, 1.0) - 0.15 * prof)
	var mn: float = MIN_FOLD[i]
	if Vector2(x, y).length() < mn:  # pli maximal du genou ou du coude : on s'éloigne vers le bas (pied) ou le haut (main)
		var h := sqrt(maxf(mn * mn - x * x, 0.0))
		y = -h if i >= LF else h
	return Vector2(x, y)


## Position de p dans le repère du membre i (x vers l'extérieur, y vers le haut).
func _local(i: int, root: Vector3, p: Vector3, n: Vector3) -> Vector2:
	var pl := _plane(n)
	var d := p - root
	return Vector2(d.dot(pl[1]) * SIDE[i], d.dot(pl[0]))


## Se mettre de profil : au stick corps (gauche/droite), ou tout seul quand une main va chercher loin sur le côté.
func _update_twist(delta: float, n: Vector3, r: Vector3) -> void:
	var tt := twist
	var speed := 0.15  # sans consigne, on revient doucement face à la paroi sur quatre appuis
	if body_active:
		tt = clampf(body_stick.x, -1.0, 1.0) * 1.2
		speed = 2.5
	else:
		var set := false
		for i in [LH, RH]:
			if controlled[i] and not attached[i] and not shaking[i]:
				var lo := _local(i, _root(i, B, U, r), end_pos[i], n)
				if lo.x > 0.15:
					tt = SIDE[i] * clampf((lo.x - 0.15) / 0.35, 0.0, 1.0) * 0.9
					speed = 2.0
					set = true
		if not set:
			tt = 0.0 if attached.count(true) == 4 else twist
	twist = move_toward(twist, tt, speed * delta)


func _stick_target(i: int, root: Vector3, n: Vector3) -> Vector3:
	var tup := (Vector3.UP - n * n.dot(Vector3.UP)).normalized()
	var tr := tup.cross(n).normalized()
	var b := _bonus()
	var o: Vector2 = REST[i] + stick[i] * (REACH[i] + b)
	var z := _zone(i, Vector2(o.x * SIDE[i], o.y), twist)
	o = Vector2(z.x * SIDE[i], z.y)
	var p := root + tr * o.x + tup * o.y
	p = wall.surface(p.x, p.y) + wall.smooth_normal(p.x, p.y) * 0.04
	if p.y < 0.03:
		p.y = 0.03
	var d := p - root
	var l := reach(i) + b
	if d.length() > l:
		p = root + d.normalized() * l
	return p


func _update_loads(n: Vector3) -> void:
	var hands: Array[int] = []
	var feet: Array[int] = []
	for i in 4:
		load[i] = 0.0
		if attached[i]:
			if i < 2:
				hands.append(i)
			else:
				feet.append(i)
	if hanging:  # la corde porte le grimpeur
		return
	var fs := 0.0  # part du poids portée par les pieds
	if not feet.is_empty():
		fs = clampf(0.62 + n.y * 1.6, 0.12, 0.92)  # dalle : les pieds portent ; dévers : les bras
		if feet.size() == 1:
			fs *= 0.7
		if hands.is_empty():
			fs = 1.0
		for f in feet:
			if hold_id[f] == JAM:  # un pied coincé porte beaucoup
				fs = minf(0.92, fs + 0.12)
		if hands.is_empty():
			fs = 1.0
		if _standing():
			fs = maxf(fs, 0.95)
	for h in hands:
		load[h] = (1.0 - fs) / hands.size()
	for f in feet:
		load[f] = fs / feet.size()


func _update_fatigue(delta: float) -> void:
	var r := _right(U, wall.smooth_normal(B.x, B.y))
	var n_att := 0
	for i in 4:
		if attached[i]:
			n_att += 1
	for i in 4:
		if not attached[i]:
			var rec := 0.16 if shaking[i] and n_att == 3 else (0.12 if hanging else 0.03)
			fatigue[i] = maxf(0.0, fatigue[i] - rec * delta)
			continue
		var h := hold_id[i]
		var grip := _grip(i)
		var arm := i < 2
		var d := (load[i] / grip - (0.18 if arm else 0.5)) * (0.2 if arm else 0.08)
		if d < 0.0:
			d = -0.12 if hanging else -0.025
		# bras plié (blocage) : ça coûte ; bras tendu : économique
		if arm and load[i] > 0.05:  # le blocage coûte d'autant plus que le bras porte du poids
			var ext := anchor[i].distance_to(_root(i, B, U, r)) / reach(i)
			d += maxf(0.0, 0.85 - ext) * 0.35 * clampf(load[i] / 0.4, 0.0, 1.0)
		if body_active and arm:
			d += 0.02 * body_stick.length()
		if not arm and (h == GROUND or h == VIRE):  # debout au sol ou sur une vire, les jambes ne se fatiguent pas
			d = -0.025
		fatigue[i] = clampf(fatigue[i] + d * delta, 0.0, 1.0)
		if h >= 0 and wall.hold_q[h] == Wall.FRIABLE and load[i] > 0.06:
			wall.hold_stress[h] += delta
			if wall.hold_stress[h] > wall.hold_break[h]:
				hold_broken.emit(wall.break_hold(h), wall.hold_n[h])
				note.emit("La prise cède !")
				for j in 4:
					if hold_id[j] == h:
						_release(j)
				continue
		if fatigue[i] >= 1.0:
			_release(i)
			note.emit(NAMES[i] + " lâche !")


## Chute : trois membres libres, ou plus aucune main hors d'une dalle. Près du sol, on se tient debout.
func _check_fall() -> bool:
	if B.y < 1.4 or hanging:
		return false
	var hands := 0
	var total := 0
	for i in 4:
		if attached[i]:
			total += 1
			if i < 2:
				hands += 1
	var fall := total <= 1
	if hands == 0 and wall.big_normal(B.y).y < 0.2:
		fall = true
	if _standing():
		fall = false
	if fall:
		_start_fall()
	return fall


## Corps au centre des appuis (poussée automatique), puis contraintes de longueur des membres accrochés.
func _solve_body(delta: float) -> void:
	var sh := Vector3.ZERO
	var sf := Vector3.ZERO
	var nh := 0
	var nf := 0
	for i in 4:
		if attached[i]:
			if i < 2:
				sh += anchor[i]
				nh += 1
			else:
				sf += anchor[i]
				nf += 1
	var want := B
	# aller chercher : une main en mouvement (pas celle qu'on secoue pour la reposer)
	var reaching := false
	for i in [LH, RH]:  # on ne pousse sur les jambes que pour aller chercher plus haut
		if controlled[i] and not attached[i] and not shaking[i] and stick[i].y > 0.2:
			reaching = true
	var aiming_foot := (controlled[LF] and not shaking[LF]) or (controlled[RF] and not shaking[RF])
	if nh > 0 and nf > 0:
		want = (sh / nh + sf / nf) * 0.5
		var fy := sf.y / nf
		if reaching:  # on pousse sur les jambes, sur la pointe des pieds, pour aller chercher
			want.y = fy + 1.35
		else:  # repos : pendu sur des bras presque tendus, jambes fléchies au besoin
			want.y = clampf(sh.y / nh - 0.85, fy + 0.5, fy + 1.15)
	elif nh > 0:
		want = sh / nh + Vector3.DOWN * 0.75
	elif nf > 0:
		want = sf / nf + Vector3.UP * 0.95
	var n := wall.smooth_normal(want.x, want.y)
	# bassin loin de la roche en dévers, collé sur la dalle, rapproché quand on pousse pour aller chercher
	var gap := clampf(BODY_GAP - wall.big_normal(want.y).y * 0.6, 0.18, 0.45)
	if reaching:  # on colle le bassin pour aller chercher haut
		gap = maxf(0.12, gap - 0.14)
	want = Vector3(want.x, want.y, wall.smooth_depth(want.x, want.y)) + n * gap
	if _jete > 0.0:  # élan : le corps part puis revient
		B = _jete_base + _jete_dir * (0.3 * sin(PI * (1.0 - _jete / JETE_TIME)))
	elif body_active:  # corps placé au stick, dans ce que les membres permettent
		var nb := wall.smooth_normal(_body_base.x, _body_base.y)
		var pl := _plane(nb)
		var t := _body_base + (pl[1] * body_stick.x + pl[0] * body_stick.y) * BODY_RANGE
		# vers le haut : on colle le bassin ; vers le bas : on l'écarte de la paroi
		t += nb * (-0.12 * body_stick.y if body_stick.y > 0.0 else 0.25 * -body_stick.y)
		B = B.move_toward(t, 1.2 * delta)
	elif hanging and nh + nf == 0:  # pendu à la corde sous le piton, contre la paroi
		var hp := _hang_p + Vector3.DOWN * _hang_r * 0.95
		hp.z = maxf(hp.z, wall.smooth_depth(hp.x, hp.y) + BODY_GAP)
		B = B.move_toward(hp + U * 0.22, 1.5 * delta)
	elif reaching:
		B = B.move_toward(want, 0.8 * delta)
	elif not aiming_foot:  # repos (bras qu'on repose compris) : le bassin descend, le bras qui tient se tend
		B = B.move_toward(want, 0.9 * delta)
	var wu := Vector3.UP * 1.5
	if nh > 0 and nf > 0:
		wu += (sh / nh - sf / nf).normalized()
	n = wall.smooth_normal(B.x, B.y)
	var r0 := _right(U, n)
	for i in [LH, RH]:  # le buste se penche du côté de la main qui va loin
		if controlled[i] and not attached[i]:
			wu += r0 * (clampf((end_pos[i] - B).dot(r0), -0.6, 0.6) * 0.6)
	wu = (wu - n * n.dot(wu)).normalized()
	U = U.slerp(wu, minf(1.0, 4.0 * delta)).normalized()
	var r := _right(U, n)
	var b := _bonus()
	for it in 8:
		_constrain(r, b)
	for i in [LH, RH]:  # en dernier : une main posée ne quitte pas sa prise, quitte à frôler la roche
		if attached[i]:
			var d := anchor[i] - _root(i, B, U, r)
			B += d.normalized() * maxf(d.length() - reach(i) - b - 0.08, 0.0)
	if hanging:  # la corde (ou la longe) ne laisse pas s'éloigner du piton
		var d := harness() - _hang_p
		if d.length() > _hang_r:
			B -= d.normalized() * (d.length() - _hang_r)
		var s := wall.max_depth(B.x, B.y) + 0.12
		if B.z < s:
			B.z = s


## Bout du membre accroché pour les longueurs : la main, ou la cheville (en retrait et au-dessus de la pointe du pied).
func _joint_end(i: int) -> Vector3:
	if i < 2:
		return anchor[i]
	var nw := wall.smooth_normal(anchor[i].x, anchor[i].y)
	return anchor[i] + nw * ANKLE.x + U * (ANKLE.y + (TIPTOE if tiptoe else 0.0))


## Ramène le corps à portée des membres accrochés (les mains en dernier : elles l'emportent).
func _constrain(r: Vector3, bonus: float) -> void:
	for i in [LF, RF, LH, RH]:
		if not attached[i]:
			continue
		var d := _joint_end(i) - _root(i, B, U, r)
		var l := (reach(i) if i < 2 else length(i)) + bonus
		if d.length() > l:
			B += d.normalized() * (d.length() - l)
		# le corps se place pour que le membre reste dans une position possible
		var n := wall.smooth_normal(B.x, B.y)
		var lo := _local(i, _root(i, B, U, r), anchor[i], n)
		var z := _zone(i, lo, twist)
		if z.distance_to(lo) > 0.001:
			var pl := _plane(n)
			B += pl[1] * ((lo.x - z.x) * SIDE[i]) + pl[0] * (lo.y - z.y)
	_clear(r)


## Le corps reste hors de la roche : buste, bassin, casque, et la ligne de chaque membre posé (un bras tendu ne traverse pas
## un bombement : c'est le corps qui s'écarte).
func _clear(r: Vector3) -> void:
	var rc := _turned(r, U, twist * 0.9)
	var nc := rc.cross(U)
	var push := maxf(wall.max_depth(B.x, B.y) + 0.12 - B.z, 0.0)
	var slide := 0.0
	for a in [[0.2, -0.1, 0.09, 0.08], [0.2, -0.1, -0.09, 0.08], [0.32, -0.08, 0.0, 0.08], [0.24, 0.0, 0.19, 0.08], [0.24, 0.0, -0.19, 0.08],
			[-0.03, -0.07, 0.0, 0.08], [-0.26, -0.04, 0.09, 0.1], [-0.26, -0.04, -0.09, 0.1], [0.5, -0.04, 0.0, 0.14]]:
		var p: Vector3 = B + U * a[0] + nc * a[1] + rc * a[2]
		var d: float = wall.depth(p.x, p.y) + a[3] - p.z
		if d > 0.06:  # contre le flanc d'un bloc : on se décale plutôt que de reculer
			for x in [0.05, -0.05, 0.1, -0.1]:
				if wall.depth(p.x + x, p.y) + a[3] - p.z < 0.02:
					slide += x * 0.5
					d = 0.0
					break
		push = maxf(push, d)
	for i in 4:
		if attached[i]:
			var e := _joint_end(i)
			var root := _root(i, B, U, r)
			for k in [0.45, 0.75]:
				var p := e.lerp(root, k)
				push = maxf(push, minf(wall.depth(p.x, p.y) + 0.05 - p.z, 0.15) / k * 0.7)
	B.z += push
	B.x += clampf(slide, -0.06, 0.06)


func _update_lit(n: Vector3) -> void:
	var lit := {}
	for sp in _spots:
		sp.visible = false
	var r := _right(U, n)
	for i in 4:
		if not controlled[i] or shaking[i]:
			continue
		var root := _root(i, B, U, r)
		for h in wall.holds_in(root, reach(i) * 1.02 + _bonus() + (_push_room() if i < 2 else 0.0)):
			if can_reach(i, h, root, n):
				lit[h] = maxi(lit.get(h, 0), 1)
		var tg := _stick_target(i, root, n)
		var sp := _special(i, root, n, tg)
		var best := _candidate(i, root, n, tg)
		if not sp.is_empty() and (sp[0] == VIRE or sp[0] == JAM or sp[0] == GROUND):
			_spots[i].position = sp[1]
			_spots[i].visible = true
			_spot_color(i, Wall.BONNE)
		elif best >= 0:
			lit[best] = 2
		else:  # repère de l'appui de roche, couleur selon sa qualité (comme le carré de Cairn)
			var g := _contact(i, root, n, tg)
			if not g.is_empty():
				_spots[i].position = g[0]
				_spots[i].visible = true
				_spot_color(i, g[2])
	wall.set_lit(lit)


const SPOT_COL := [Color(1.0, 0.9, 0.3, 0.85), Color(1.0, 0.7, 0.3, 0.8), Color(1.0, 0.9, 0.3, 0.85),
		Color(0.5, 1.0, 0.45, 0.9), Color(0.95, 0.4, 0.35, 0.75)]  # bonne, moyenne, friable, bac, lisse


func _spot_color(i: int, q: int) -> void:
	(_spots[i].material_override as StandardMaterial3D).albedo_color = SPOT_COL[q]


static func _right(u: Vector3, n: Vector3) -> Vector3:
	return u.cross(n).normalized()


## Épaules et hanches, tournées avec le buste : de profil (twist > 0), le côté droit vient contre la paroi.
func _root(i: int, b: Vector3, u: Vector3, r: Vector3) -> Vector3:
	var rr := _turned(r, u, twist * (1.0 if i < 2 else 0.8))
	if i < 2:
		return b + u * (0.24 + SCAPULA * _elev[i]) + rr * (SIDE[i] * 0.19)
	return b - u * 0.26 + rr * (SIDE[i] * 0.1)


static func _turned(r: Vector3, u: Vector3, a: float) -> Vector3:
	return r * cos(a) - r.cross(u) * sin(a)  # r.cross(u) = normale (vers l'extérieur)


## Allonge du membre : la longueur du bras gagne jusqu'à ~17 cm quand on se met de profil du côté de la main.
func reach(i: int) -> float:
	if i >= LF:
		return length(i) + (TIPTOE if tiptoe else 0.0)
	return length(i) + 0.17 * maxf(0.0, sin(twist) * SIDE[i])


static func _ik(a: Vector3, t: Vector3, l1: float, l2: float, pole: Vector3) -> Array[Vector3]:
	var d := t - a
	var dist := clampf(d.length(), 0.02, l1 + l2 - 0.001)
	var dir := d.normalized() if d.length() > 0.001 else Vector3.DOWN
	var x := (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist)
	var h := sqrt(maxf(l1 * l1 - x * x, 0.0))
	var p := pole - dir * pole.dot(dir)
	if p.length() < 0.001:
		p = dir.cross(Vector3.RIGHT)
	p = p.normalized()
	return [a + dir * x + p * h, a + dir * dist]


# --- Chute ---

func _start_fall() -> void:
	falling = true
	look.relax()
	_jete = 0.0
	body_active = false
	_fall_t = 0.0
	_caught = not rope.pitons.is_empty()
	if _caught:  # le dernier piton retient : chute de deux fois la hauteur au-dessus, plus l'allongement de la corde
		_hang_p = rope.pitons[rope.pitons.size() - 1]
		_hang_r = _hang_p.distance_to(harness()) + STRETCH
	if _place_limb >= 0:
		_place_t = 0.0
		_place_limb = -1
	for i in 4:
		controlled[i] = false
		shaking[i] = false
		attached[i] = false
	wall.set_lit({})
	for sp in _spots:
		sp.visible = false
	var n := wall.smooth_normal(B.x, B.y)
	var pose := _pose()
	var ends: Array = pose[5]
	var mids: Array = pose[4]
	var roots: Array = pose[3]
	_p = PackedVector3Array([pose[2], pose[0], pose[1], roots[0], roots[1], mids[0], mids[1], ends[0], ends[1],
			roots[2], roots[3], mids[2], mids[3], ends[2], ends[3]])
	_pp = _p.duplicate()
	var push := n * 0.012
	for k in _p.size():
		_pp[k] = _p[k] - push * (1.0 + _rng.randf() * 0.3)
	_rest.clear()
	for l in LINKS:
		_rest.append(_p[l[0]].distance_to(_p[l[1]]))
	fell.emit(B.y, _caught)


func _ragdoll(delta: float) -> void:
	_fall_t += delta
	if _caught and _fall_t > 2.2:
		_end_catch()
		return
	var dt := minf(delta, 1.0 / 30.0)
	var g := Vector3(0, -9.8, 0) * dt * dt
	for k in _p.size():
		var v := (_p[k] - _pp[k]) * 0.995
		_pp[k] = _p[k]
		_p[k] += v + g
	for it in 12:
		for li in LINKS.size():
			var a: int = LINKS[li][0]
			var b: int = LINKS[li][1]
			var d := _p[b] - _p[a]
			var l := d.length()
			if l < 0.00001:
				continue
			var c := d * ((l - _rest[li]) / l * 0.5)
			_p[a] += c
			_p[b] -= c
		for k in _p.size():
			var q := _p[k]
			if q.y < 0.04:
				q.y = 0.04
				_pp[k] = _pp[k].lerp(Vector3(q.x, _pp[k].y, q.z), 0.3)  # frottement au sol
			if q.y < Wall.TOP and q.x > -Wall.FLANK_X and q.x < Wall.FLANK_X:
				var s := wall.depth(q.x, q.y) + 0.06
				if q.z < s:
					q.z = s
			_p[k] = q
		if _caught:  # la corde retient le bassin
			var d := _p[2] - _hang_p
			if d.length() > _hang_r:
				_p[2] -= d.normalized() * (d.length() - _hang_r)
	var chest := _p[1]
	var pelvis := _p[2]
	var r := (_p[4] - _p[3]).normalized()
	_render(chest, pelvis, _p[0], r, [_p[3], _p[4], _p[9], _p[10]], [_p[5], _p[6], _p[11], _p[12]],
			[_p[7], _p[8], _p[13], _p[14]])
	rope.update(_p[2])


## Fin d'une chute retenue : on pend au bout de la corde et on reprend la main.
func _end_catch() -> void:
	falling = false
	_caught = false
	hanging = true
	clipped = false
	U = Vector3.UP
	B = _p[2] + U * 0.22
	var ends := [_p[7], _p[8], _p[13], _p[14]]
	for i in 4:
		end_pos[i] = ends[i]
	note.emit("Rattrapé par le piton !")


# --- Rendu ---

func _build_body() -> void:
	look = ClimberLook.new()
	add_child(look)
	for i in 4:
		var mk := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.035
		sm.height = 0.07
		mk.mesh = sm
		var mm := StandardMaterial3D.new()
		mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mm.albedo_color = STICK_COL[i]
		mm.no_depth_test = true
		mm.render_priority = 1
		mk.material_override = mm
		mk.visible = false
		add_child(mk)
		_markers.append(mk)
		var spot := MeshInstance3D.new()
		var ss := SphereMesh.new()
		ss.radius = 0.06
		ss.height = 0.12
		spot.mesh = ss
		var sm2 := StandardMaterial3D.new()
		sm2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm2.albedo_color = Color(1.0, 0.9, 0.3, 0.8)
		sm2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm2.no_depth_test = true
		spot.material_override = sm2
		spot.visible = false
		add_child(spot)
		_spots.append(spot)


## [poitrine, bassin, tête, racines, coudes/genoux, mains/pieds, droite, normale]
func _pose() -> Array:
	var n := wall.smooth_normal(B.x, B.y)
	var r := _right(U, n)
	var jit := Vector3(sin(_t * 47.0), sin(_t * 53.0 + 1.0), 0.0)
	var roots: Array[Vector3] = []
	var mids: Array[Vector3] = []
	var ends: Array[Vector3] = []
	for i in 4:
		var root := _root(i, B, U, r)
		var e := end_pos[i]
		if attached[i] and fatigue[i] > 0.7:
			e += jit * ((fatigue[i] - 0.7) * 0.08)  # tremblement
		if i >= LF:  # la jambe s'arrête à la cheville, en retrait de la pointe posée sur la prise
			e += n * ANKLE.x + U * (ANKLE.y + (TIPTOE if tiptoe and attached[i] else 0.0))
		var pole: Vector3
		if i < 2:
			pole = -U * 0.6 + n * 0.6 + r * (SIDE[i] * 0.5)
		else:
			# genou vers la paroi et en dehors ; il monte quand le pied monte (pied haut)
			var rise := clampf((e - root).dot(U) + 0.5, 0.0, 0.8)
			pole = -n * 0.6 + r * (SIDE[i] * 0.8) + U * (0.25 + rise * 1.5)
		if i < 2:  # de profil, l'épaule s'avance vers la prise (allonge en plus)
			var extra := maxf(0.0, (e - root).length() - length(i) * 0.98)
			root += (e - root).normalized() * minf(reach(i) - length(i), extra)
		var res := _ik(root, e, L1[i], L2[i], pole)
		var m := res[0]
		var s := wall.depth(m.x, m.y) + 0.07
		if m.z < s:  # le genou ou le coude ne rentre pas dans la roche
			m.z = s
		roots.append(root)
		mids.append(m)
		ends.append(res[1])
	return [B + U * 0.2, B - U * 0.26, B + U * 0.47 + n * 0.04, roots, mids, ends, _turned(r, U, twist * 0.9), n]


func _draw_pose() -> void:
	var p := _present(_pose())
	_render(p[0], p[1], p[2], p[6], p[3], p[4], p[5])


## Couche de présentation : le corps affiché traîne un peu derrière le vrai (poids), s'assoit dans ses appuis au
## repos, les membres qui bougent se décollent de la roche et reviennent s'y poser en arc ; la tête suit le geste.
func _present(p: Array) -> Array:
	var n: Vector3 = p[7]
	var r: Vector3 = p[6]
	var ends: Array = p[5]
	if not _vis_ok:
		_vis_ok = true
		_vis_b = B
		_vis_off = Vector3.ZERO
		_vis_look = B + U
		for i in 4:
			_vis_end[i] = ends[i]
			_delay[i] = 0.0
			if _entry > 0.0:  # mise en paroi : mains le long du corps, puis posées une à une, puis les pieds
				_delay[i] = ENTRY_DELAY[i]
				if i < LF:
					_vis_end[i] = B - U * 0.55 + r * (SIDE[i] * 0.25) + n * 0.12
	_entry = maxf(_entry - _dt / 1.1, 0.0)
	_vis_off = (_vis_off - (B - _vis_b)) * exp(-_dt * BODY_LAG)
	_vis_b = B
	_vis_off = _vis_off.limit_length(0.12)
	var still := attached.count(true) == 4 and controlled.count(true) == 0 and not body_active and _jete <= 0.0
	_rest_t = _rest_t + _dt if still else 0.0
	_sit = lerpf(_sit, smoothstep(0.5, 1.8, _rest_t), 1.0 - exp(-_dt * 3.0))
	var off := _vis_off + (-U * 0.06 + n * 0.035) * _sit
	off += (-U * 0.12 + n * 0.3) * smoothstep(0.0, 1.0, _entry)  # il arrive de la marche, en retrait
	# fatigue : souffle plus rapide et plus ample, le corps tremble quand un membre porteur est à bout
	var tired := 0.0
	for i in 4:
		tired = maxf(tired, fatigue[i])
	_breath += _dt * lerpf(1.7, 5.5, tired)
	var br := sin(_breath) * lerpf(0.004, 0.013, tired)
	var shake := clampf((tired - 0.45) / 0.55, 0.0, 1.0)
	var jit := Vector3(sin(_t * 41.0), sin(_t * 37.0 + 1.0), 0.0) * 0.006 * shake
	# sommet : il se rétablit sur la corniche (le corps monte puis passe par-dessus le bord)
	var top := Vector3.ZERO
	if won:
		top = U * 0.95 * smoothstep(0.0, 1.4, _won_t) - n * 0.7 * smoothstep(0.9, 2.3, _won_t)
	for k in [0, 1, 2]:
		p[k] = p[k] + off + jit + top
	p[0] = p[0] + n * br + U * (br * 0.4)  # la cage se soulève
	p[2] = p[2] + n * br * 0.6
	for k in [3, 4]:
		var a: Array = p[k].duplicate()
		for i in 4:
			a[i] += off + top
			if k == 4 and attached[i] and fatigue[i] > 0.45:  # coude ou genou qui tremble
				a[i] += Vector3(sin(_t * 33.0 + i), sin(_t * 29.0 + 2.0 * i), 0.0) * 0.015 * (fatigue[i] - 0.45) / 0.55
		p[k] = a
	var e2 := ends.duplicate()
	var moving := -1
	for i in 4:
		var target: Vector3 = ends[i] + (Vector3.ZERO if attached[i] else n * LIFT)
		if shaking[i]:  # secouer : le bras pend et se secoue
			target += r * (sin(_t * 19.0) * 0.06) + U * (absf(sin(_t * 19.0)) * 0.025)
		if hanging and i < LF and not attached[i]:  # pendu : les mains tiennent la corde au-dessus du baudrier
			var up := (_hang_p - harness()).normalized() if clipped or _hang_p != Vector3.ZERO else U
			target = harness() + up * (0.35 if i == LH else 0.5) + r * (SIDE[i] * 0.03)
		if won and i >= LF:  # les pieds remontent jusqu'au bord
			target = target.lerp(ends[i] + U * 0.8 - n * 0.3, smoothstep(0.6, 2.0, _won_t))
		if _delay[i] > 0.0:
			_delay[i] -= _dt
			target = _vis_end[i]
		_vis_end[i] = _vis_end[i].lerp(target, 1.0 - exp(-_dt * LIMB_RATE))
		e2[i] = _vis_end[i]
		if controlled[i] and not shaking[i]:
			moving = i
	p[5] = e2
	# regard : le membre qu'on bouge, sinon la paroi au-dessus
	var up := B + U * 1.3 - n * 0.2
	var want: Vector3 = up if moving < 0 else (_vis_end[moving] if moving < LF else _vis_end[moving].lerp(up, 0.5))
	_vis_look = _vis_look.lerp(want, 1.0 - exp(-_dt * 6.0))
	look.look_at_p = _vis_look
	# contact : où est le bord de la roche sous chaque main et chaque pied posés
	look.rock = wall
	for i in 4:
		if attached[i] and _delay[i] <= 0.0 and not (won and i >= LF):
			if _edge_at[i] != anchor[i]:
				_edge_at[i] = anchor[i]
				_edges[i] = _edge(i)
			look.hold[i] = _edges[i]
			e2[i] = _vis_end[i] - ends[i] + _edges[i][0]
		elif i < LF and controlled[i] and not shaking[i] and not hanging:  # main qui cherche : ouverte, le long de la roche
			look.hold[i] = [_vis_end[i], (U - n * n.dot(U)).normalized(), n, 0.0]
		else:
			look.hold[i] = []
	# mains : ouvertes pendant le geste, fermées selon la prise une fois posées
	for i in 2:
		var kind := 0
		if hanging and not attached[i]:
			kind = 1
		elif attached[i] and _vis_end[i].distance_to(ends[i]) < 0.03:
			kind = 2
			if hold_id[i] == VIRE:
				kind = 3
			elif hold_id[i] == JAM:
				kind = 1
			elif hold_id[i] >= 0 and hold_id[i] < wall.hold_q.size():
				var q := wall.hold_q[hold_id[i]]
				kind = 1 if q == Wall.BAC else (3 if q == Wall.LISSE else 2)
		if won:
			kind = 3  # paumes à plat sur la corniche
		look.grip[i] = kind
	return p


## Bord de roche tenu par le membre i autour de son ancrage : [point du bord, direction des doigts (vers le creux, le long
## de la roche), normale de la roche, creux derrière le bord (m, 0 : pas de bord, main ou semelle à plat)].
func _edge(i: int) -> Array:
	var a := anchor[i]
	var best := 0.015
	var at := a
	var f := Vector3.UP
	if hold_id[i] == GROUND:
		return [a + Vector3(0, -0.02, 0), f, Vector3.BACK, 0.05]
	for s in ([Vector3.UP] if i >= LF else [Vector3.UP, Vector3.LEFT, Vector3.RIGHT]):
		for k in range(-4, 11):  # de 5 cm avant à 12 cm après l'ancrage
			var q: Vector3 = a + s * (k * 0.0125)
			var b: Vector3 = q + s * 0.0375
			var d := minf(wall.depth(q.x, q.y) - wall.depth(b.x, b.y), 0.08) - absf(k * 0.0125) * 0.15
			if s != Vector3.UP:
				d *= 0.6  # un bord à plat se tient mieux
			if d > best:
				best = d
				at = q
				f = s
	var step := 0.0
	if best > 0.015:  # on redescend jusqu'à la roche qui avance le plus : la marche est étalée sur 2,5 à 5 cm de carte
		for k in 6:
			var q := at - f * 0.0125
			if wall.depth(q.x, q.y) < wall.depth(at.x, at.y) + 0.008:
				break
			at = q
	var z := wall.depth(at.x, at.y)
	if best > 0.015:
		var b := at + f * 0.05
		step = maxf(z - wall.depth(b.x, b.y), 0.01)
		if f != Vector3.UP:
			f = (f + Vector3.UP * 0.6).normalized()
	at.z = z
	var m := at - f * 0.07  # orientation de la roche juste avant le bord
	var e := 0.05
	var n := Vector3(wall.depth(m.x - e, m.y) - wall.depth(m.x + e, m.y), wall.depth(m.x, m.y - e) - wall.depth(m.x, m.y + e), 2.0 * e).normalized()
	n = (n + wall.smooth_normal(m.x, m.y)).normalized()
	return [at, (f - n * n.dot(f)).normalized(), n, step]


func _render(chest: Vector3, pelvis: Vector3, head: Vector3, r: Vector3, roots: Array, mids: Array, ends: Array) -> void:
	var u := (chest - pelvis).normalized()
	var rh: Vector3 = (roots[RF] - roots[LF]).normalized()
	var n := r.cross(u).normalized()
	var toes := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
	for i in [LF, RF]:
		toes[i] = ends[i] - n * ANKLE.x - u * (ANKLE.y + (TIPTOE if tiptoe and attached[i] else 0.0))
		if attached[i] and _flat[i]:  # adhérence : talon bas, semelle à plat sur la dalle
			toes[i] = ends[i] - n * 0.1 - u * 0.11
	var cols := []
	var tired := 0.0
	for i in 4:
		cols.append(limb_color(i))
		tired = maxf(tired, fatigue[i])
		_markers[i].visible = controlled[i]
		_markers[i].position = ends[i]
	look.render(chest, pelvis, head, r, rh, roots, mids, ends, toes, attached, cols, rope.left(), tired)


static func _seg(mi: MeshInstance3D, a: Vector3, b: Vector3, radius: float) -> void:
	var d := b - a
	var l := maxf(d.length(), 0.001)
	var y := d / l
	var x := y.cross(Vector3.BACK)
	if x.length() < 0.01:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	var z := x.cross(y)
	mi.transform = Transform3D(Basis(x * radius, y * l, z * radius), (a + b) * 0.5)
