extends SceneTree
# Grimpeur qui regarde : monte chaque membre vers la meilleure prise atteignable près de la ligne, se repose aux bons endroits.
const R := {"centrale": [[0,0],[0.6,5],[0.2,11.7],[0.7,16],[-0.3,21.8],[-0.1,27],[0.3,30]], "diedre": [[-7.5,0],[-9,7.5],[-11.5,13],[-15,18.5],[-14.2,24],[-15.5,30]], "pilier": [[8,0],[9.2,7],[10.5,13.6],[9.6,20],[11,30]], "poches": [[15,0],[16.2,8],[15.4,16],[17,24.2],[17.6,30]], "dalle": [[-22,0],[-20.4,6],[-21,12],[-23,20],[-22,30]], "directe": [[24,0],[25,9],[23.8,18],[25.4,24],[24.6,30]]}
var main: Node3D; var c: Climber; var w: Wall
var line: Array; var f := 0; var ph := 0; var limb := 0; var tgt := Vector3.ZERO; var top := 0.0; var stuck := 0; var falls := 0; var seen := {}; var rest := 0; var why := ""
func lx(y: float) -> float:
	for k in line.size() - 1:
		if y <= line[k + 1][1]: return lerpf(line[k][0], line[k + 1][0], (y - line[k][1]) / (line[k + 1][1] - line[k][1]))
	return line[-1][0]
func _initialize():
	line = R[OS.get_environment("R")]
	main = load("res://scenes/main.tscn").instantiate(); root.add_child(main)
func done(m: String) -> bool:
	print("%s : %s, haut %.1f m, %d s" % [OS.get_environment("R"), m, top, f / 30]); return true
func _process(_d):
	f += 1
	if f == 3:
		w = main.wall; c = main.climber
		main._walk_at(Vector3(line[0][0], 0, w.front(line[0][0]) + 1.5), 0.0); main._start_climb()
	if f < 10: return false
	top = maxf(top, c.B.y)
	if c.won: return done("SOMMET")
	if c.falling and c._caught == false: return done("chute " + str(c.fatigue.map(func(x): return snappedf(x, 0.1))))
	if f > 30 * 600: return done("temps ecoule")
	var n := w.smooth_normal(c.B.x, c.B.y); var r := Climber._right(c.U, n)
	if ph == 0:
		if rest > 0: rest -= 1; return false
		for i in 2:
			if c.fatigue[i] > 0.5 and c.attached.count(true) == 4:
				c.stick_begin(i); c.stick_move(i, Vector2(0, -1)); limb = i; ph = 100; tgt = Vector3.INF; return false
		var best := -1.0; limb = -1
		for i in 4:
			var root := c._root(i, c.B, c.U, r)
			var cur: float = c.anchor[i].y if c.attached[i] else 0.0
			var other: float = c.anchor[i ^ 1].y
			for k in Wall.LEDGES.size():  # vire : mains puis pieds dessus
				var a := w.ledge_anchor(k, root.x + Climber.SIDE[i] * 0.1)
				if a.distance_to(root) < c.reach(i) and a.y > cur + 0.05 and c._reach_point(i, a, root, n) and (i < 2 or c.B.y > a.y + 0.2):
					var v := minf(a.y - cur, 0.7) + 0.3
					if v > best: best = v; limb = i; tgt = a
			for h in w.holds_in(root, 1.3):
				var p := w.hold_pos[h]
				if h == c.hold_id[i] or not c.can_reach(i, h, root, n): continue
				var gain := minf(p.y - cur, 0.7) - absf(p.x - lx(p.y) - Climber.SIDE[i] * 0.2) * 0.25 - maxf(p.y - other - 0.45, 0.0)
				gain += 0.12 * (Wall.GRIP[w.hold_q[h]] - 1.0) if i < 2 else 0.0
				if gain > best and p.y > cur + 0.05: best = gain; limb = i; tgt = p
			if i < 2:  # main : aussi les bords naturels
				for dy in [0.2, 0.35, 0.5, 0.7, 0.85]:
					for dx in [-0.1, 0.1, 0.3]:
						var g := w.grip_at(Vector3(root.x + Climber.SIDE[i] * dx, root.y + dy, 0), 0.1, false)
						if g.is_empty() or g[2] == Wall.LISSE or g[0].y < cur + 0.05: continue
						if not (c._reach_point(i, g[0], root, n) or c._reach_point(i, g[0], root + c.U * c._push_room(), n)): continue
						var v: float = minf(g[0].y - cur, 0.7) - absf(g[0].x - lx(g[0].y) - Climber.SIDE[i] * 0.2) * 0.25 - maxf(g[0].y - other - 0.45, 0.0) - 0.15
						if v > best: best = v; limb = i; tgt = g[0]
			if i >= 2 and c.attached[i]:  # pied : n'importe où sur la roche, s'il traîne
				var hy := minf(c.anchor[0].y, c.anchor[1].y)
				for dy in [-0.25, -0.38, -0.5, -0.62]:
					for dx in [-0.05, 0.1, 0.25]:
						var q := Vector3(root.x + Climber.SIDE[i] * dx, root.y + dy, 0)
						if q.y > hy - 0.75 or q.y < cur + 0.1: continue
						var g := w.grip_at(q, 0.1, true)
						if g.is_empty() or not c._reach_point(i, g[0], root, n): continue
						var v: float = minf(g[0].y - cur, 0.5) + [0.12, 0.05, 0.0, 0.12, -0.12][g[2]] + (0.15 if other > cur + 0.05 else 0.0)
						v -= 0.2 * seen.get([i, roundi(g[0].x * 8), roundi(g[0].y * 8)], 0)
						if v > best: best = v; limb = i; tgt = g[0]
		if limb < 0 or best < 0.06:
			stuck += 1
			if stuck > 40:
				for i in 4:
					var root := c._root(i, c.B, c.U, r); var a := []
					for h in w.holds_in(root, 1.4): a.append([(w.hold_pos[h] - root).snapped(Vector3.ONE * 0.01), c.can_reach(i, h, root, n)])
					print(i, " tient ", c.attached[i], " ", c.anchor[i].snapped(Vector3.ONE * 0.01), " fatigue ", snappedf(c.fatigue[i], 0.01), " autour ", a.slice(0, 9))
				return done("bloque %s n=%s" % [c.B.snapped(Vector3.ONE * 0.1), n.snapped(Vector3.ONE * 0.01)])
			return false
		stuck = 0; c.stick_begin(limb); ph = 1
		var key := [limb, roundi(tgt.x * 8), roundi(tgt.y * 8)]; seen[key] = seen.get(key, 0) + 1
		if OS.get_environment("LOG") != "": print(f, " m", limb, " de ", snappedf(c.anchor[limb].y, 0.01), " vers ", tgt.snapped(Vector3.ONE * 0.01), " B ", snappedf(c.B.y, 0.01), " fat ", c.fatigue.map(func(x): return snappedf(x, 0.1)), " tient ", c.attached)
		return false
	ph += 1
	if tgt != Vector3.INF:
		var root := c._root(limb, c.B, c.U, r); var pl := c._plane(n); var dv := tgt - root
		c.stick_move(limb, ((Vector2(dv.dot(pl[1]), dv.dot(pl[0])) - Climber.REST[limb]) / Climber.REACH[limb]).limit_length(1.0))
		if ph > 22: c.stick_end(limb); ph = 0; rest = 8
	elif c.fatigue[limb] < 0.1 or ph > 220:
		c.stick_end(limb)
		var root := c._root(limb, c.B, c.U, r); var bh := -1; var bd := 9.0
		for h in w.holds_in(root, 1.0):
			if c.can_reach(limb, h, root, n) and not h in c.hold_id and absf(w.hold_pos[h].y - root.y - 0.4) < bd: bd = absf(w.hold_pos[h].y - root.y - 0.4); bh = h
		if bh < 0: ph = 0; return false
		tgt = w.hold_pos[bh]; c.stick_begin(limb); ph = 1
	return false
