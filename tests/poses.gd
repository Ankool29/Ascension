extends SceneTree
# Contrôle des poses : départs partout sur la paroi, gestes au hasard permis par le jeu (comme un joueur), et mesure du corps affiché.
# N=départs, G=gestes par départ, SHOTS=1 : photos des pires (rejoue avec ONLY=n).
var main: Node3D; var c: Climber; var w: Wall; var f := 0; var run := 0; var ph := 0; var t := 0; var limb := 0; var tgt := Vector3.ZERO; var moves := 0
var mesh_v: PackedVector3Array; var mb: PackedInt32Array; var mw: PackedFloat32Array; var sk: Skin; var skel: Skeleton3D; var nb := 0
var R := RandomNumberGenerator.new(); var res := []; var N := 60; var G := 6; var made := 0; var tried := 0
var pb := Vector3.ZERO; var prev := []; var stat := {}; var only := []; var shot := 0; var hold_shot := 0
func e(n: String, d: String) -> String: return OS.get_environment(n) if OS.get_environment(n) != "" else d
func _initialize():
	N = int(e("N", "60")); G = int(e("G", "6")); if e("ONLY", "") != "": only = Array(e("ONLY", "").split(","))
	main = load("res://scenes/main.tscn").instantiate(); root.add_child(main)
func load_body():
	skel = c.look._skel
	var mi: MeshInstance3D = c.look.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.skin != null)[0]
	var a := mi.mesh.surface_get_arrays(0); mesh_v = a[0]; mb = a[10]; mw = a[11]; sk = mi.skin; nb = mb.size() / mesh_v.size()
func add(k: String, v: float):
	if not stat.has(k): stat[k] = []
	stat[k].append(v)
## Distance à parcourir pour sortir de la roche (m), par l'avant ou par le côté.
func inside(p: Vector3) -> float:
	var d := w.depth(p.x, p.y) - p.z
	if d <= 0.02: return maxf(d, 0.0)
	for r in [0.02, 0.04, 0.06, 0.09, 0.12, 0.16, 0.2]:
		if r >= d: break
		for a in 8:
			if w.depth(p.x + cos(a * PI / 4) * r, p.y + sin(a * PI / 4) * r) < p.z: return r
	return d
func bp(n: String) -> Vector3: return (skel.global_transform * skel.get_bone_global_pose(skel.find_bone(n))).origin
func measure():
	var m := []; var nm := []
	for b in sk.get_bind_count():
		var n: String = sk.get_bind_name(b); var bi := skel.find_bone(n) if n != "" else sk.get_bind_bone(b)
		m.append(skel.global_transform * skel.get_bone_global_pose(bi) * sk.get_bind_pose(b)); nm.append(skel.get_bone_name(bi))
	var fw := {}
	for i in range(0, mesh_v.size(), 4):
		var p := Vector3.ZERO; var bw := 0.0; var bb := 0
		for k in nb:
			var ww := mw[i * nb + k]
			if ww > 0: p += (m[mb[i * nb + k]] * mesh_v[i]) * ww
			if ww > bw: bw = ww; bb = mb[i * nb + k]
		if nm[bb].begins_with("hand") and absf(((c.look._rest[nm[bb]] as Transform3D).affine_inverse() * mesh_v[i]).z) > 0.035: continue  # pouce, sans articulation
		fw[nm[bb]] = maxf(fw.get(nm[bb], 0.0), inside(p))
	var bad := 0.0; var what := ""
	var grp := {"tronc": ["hips", "spine", "chest", "neck", "head"], "bras": ["clav.L", "clav.R", "uparm.L", "uparm.R", "loarm.L", "loarm.R"], "jambes": ["thigh.L", "thigh.R", "shin.L", "shin.R"], "mains": ["hand.L", "hand.R"], "pieds": ["foot.L", "foot.R"]}
	for g in grp:
		var v := 0.0
		for n in grp[g]: v = maxf(v, fw.get(n, 0.0))
		add("roche " + g, v * 100)
		if g != "mains" and g != "pieds" or v > 0.08: v = v * (1.0 if g != "pieds" else 0.7)
		else: v = 0.0
		if v > bad: bad = v; what = g
	for i in 4:
		var s: String = ["L", "R"][i % 2]
		var ch: Array = ["uparm.", "loarm.", "hand."] if i < 2 else ["thigh.", "shin.", "foot."]
		var l := c.look
		var st := 0.0
		for k in 2:
			var r0: float = (l._rest[ch[k] + s].origin as Vector3).distance_to(l._rest[ch[k + 1] + s].origin)
			var full: float = 1.094 if i < 2 else (Climber.L1[i] + Climber.L2[i]) / ((l._rest["thigh.L"].origin as Vector3).distance_to(l._rest["shin.L"].origin) + (l._rest["shin.L"].origin as Vector3).distance_to(l._rest["foot.L"].origin))
			st = maxf(st, bp(ch[k] + s).distance_to(bp(ch[k + 1] + s)) / (r0 * full) - 1.0)
		add("étirement " + ("bras" if i < 2 else "jambe"), st * 100)
		if st > 0.08 and st * 0.7 > bad: bad = st * 0.7; what = "etire" + str(i)
		if c.attached[i]:
			if i < 2:
				var g := bp("fing2." + s).distance_to(l.hold[i][0]) if not l.hold[i].is_empty() else 0.0
				add("écart main-prise", g * 100)
				if g > 0.08 and g > bad: bad = g; what = "ecart" + str(i)
			else:
				var ft: Basis = (skel.global_transform * skel.get_bone_global_pose(skel.find_bone("foot." + s))).basis.orthonormalized()
				var kn := bp("shin." + s); var an := bp("foot." + s); var hip := bp("thigh." + s)
				var knee := (kn - (hip + an) * 0.5); var sh := (an - kn).normalized()
				var fwd := (knee - sh * knee.dot(sh)); var ty := ft.y - sh * ft.y.dot(sh)
				if fwd.length() > 0.06 and ty.length() > 0.3:
					var tw := rad_to_deg(fwd.angle_to(ty)); add("torsion cheville", tw)
					if tw > 70 and tw / 500.0 > bad: bad = tw / 500.0; what = "cheville" + str(i)
				var fl := rad_to_deg(ft.y.angle_to(sh)); add("flexion cheville", fl)
				if (fl > 125 or fl < 10) and 0.15 > bad: bad = 0.15; what = "flexion" + str(i)
	var r := Climber._right(c.U, w.smooth_normal(c.B.x, c.B.y))
	var cr := maxf(0.0, (bp("hand.L") - bp("hand.R")).dot(r)); add("mains croisées", cr * 100)
	if cr > 0.3 and cr * 0.6 > bad: bad = cr * 0.6; what = "croise"
	made += 1; add("PIRE", bad * 100); res.append([bad, run - 1, moves, what])
func start():
	R.seed = 100 + run
	var x := R.randf_range(-27, 27); var y := R.randf_range(1.3, 26)
	if run % 3 == 0: y = R.randf_range(1.3, 5)
	c.reset(x); moves = 0; c.fatigue.fill(0.0)
	var b := Vector3(x, y, 0); b.z = w.max_depth(x, y, 0.25) + 0.3; c.B = b; c.U = Vector3.UP
	var n := 0
	for i in 4:
		c._release(i); var q := b + Vector3(Climber.SIDE[i] * 0.22, 0.6 if i < 2 else -0.75, 0); var bd := 0.45
		if i < 2:
			for h in w.holds_in(q, 0.6):
				var d := Vector2(w.hold_pos[h].x - q.x, w.hold_pos[h].y - q.y).length()
				if d < bd and not h in c.hold_id: bd = d; c.hold_id[i] = h; c.anchor[i] = w.hold_pos[h]; c.attached[i] = true
		else:
			var g := w.grip_at(q, 0.2, true)
			if not g.is_empty(): c.anchor[i] = g[0]; c.hold_id[i] = w.add_contact(g); c.attached[i] = true
		if c.attached[i]: n += 1; c.end_pos[i] = c.anchor[i]
	return n == 4
func _process(_d):
	f += 1
	if f == 3:
		w = main.wall; c = main.climber; main._walk_at(Vector3(2, 0, w.front(2) + 1.5), 0.0); main._start_climb(); main.set_process(false)
		for k in c.fell.get_connections(): c.fell.disconnect(k.callable)
		for k in c.summit.get_connections(): c.summit.disconnect(k.callable)
	if f == 6 and only.size() > 0: RenderingServer.render_loop_enabled = false
	if f == 6: load_body(); main.sticks.get_parent().visible = false
	if f < 8: return false
	if hold_shot > 0:
		hold_shot -= 1
		if hold_shot == 0:
			root.get_texture().get_image().save_png("/tmp/pose_%d.png" % shot); print("photo ", only[shot])
		else: return false
	c.fatigue.fill(0.0)
	if ph == 0:
		if only.size() > 0:
			if shot >= only.size() or shot >= 8: return true
			run = int(only[shot].split(":")[0])
		elif run >= N:
			for k in stat:
				var a: Array = stat[k]; a.sort(); print("%-34s médiane %5.1f   90%% %5.1f   pire %5.1f" % [k, a[a.size() / 2], a[int(a.size() * 0.9)], a[-1]])
			var cnt := {}; var nbad := 0
			for r in res:
				if r[0] > 0.05: nbad += 1; cnt[r[3]] = cnt.get(r[3], 0) + 1
			print("poses ", made, " ; mauvaises (> 5 cm ou équivalent) ", nbad, " = %.0f %% " % (100.0 * nbad / made), cnt, " ; gestes réussis ", tried)
			res.sort_custom(func(a, b): return a[0] > b[0]); var o := []; var u := {}
			for r in res:
				if not u.has(r[1]) and (o.size() < 4 or (o.size() < 8 and u.size() % 8 == 0)): u[r[1]] = 1; o.append("%d:%d" % [r[1], r[2]])
				elif not u.has(r[1]): u[r[1]] = 1
			print("ONLY=", ",".join(o)); print(res.slice(0, 12)); return true
		var ok: bool = start(); run += 1
		if not ok:
			if not only.is_empty(): print("départ raté ", only[shot]); only.remove_at(shot)
			return false
		ph = 1; t = 0; return false
	t += 1
	if (c.falling or c.hanging) and not only.is_empty(): print("rejeu raté ", only[shot]); only.remove_at(shot)
	if c.falling or c.hanging: ph = 0; c.falling = false; c.hanging = false; return false
	var now := []
	for n in ["loarm.L", "loarm.R", "hand.L", "hand.R", "shin.L", "shin.R", "foot.L", "foot.R", "chest"]: now.append(bp(n))
	if prev.size() > 0 and ph > 0 and t > 1 and only.is_empty():
		var j := 0.0
		for k in now.size(): j = maxf(j, now[k].distance_to(prev[k]))
		if ph == 1 and t > 35:
			for k in now.size(): add("bouge " + ["coude","coude","main","main","genou","genou","pied","pied","buste"][k], now[k].distance_to(prev[k]) * 100)
			add("bouge B", c.B.distance_to(pb) * 100)
		pb = c.B
		if ph == 1 and t > 35: add("tremblement au repos (cm/image)", j * 100)
		else: add("saut pendant le geste (cm/image)", j * 100)
	prev = now
	if ph == 1 and t > 45:
		if only.is_empty(): measure()
		elif moves > int(only[shot].split(":")[1]): print("rejeu raté ", only[shot]); only.remove_at(shot); ph = 0; return false
		elif moves == int(only[shot].split(":")[1]):
			c.set_process(false); RenderingServer.render_loop_enabled = true
			var q := c.B + Vector3(0, 0.15, 0); main.cam.v_offset = 0; main.cam.look_at_from_position(q + Vector3(0.9 if shot % 2 else -0.9, 0.7, 2.1), q); hold_shot = 3; ph = 0; return false
		if only.is_empty() and moves >= G: ph = 0; return false
		# un geste : membre au hasard, but au hasard parmi ce que le jeu permet
		limb = (R.randi_range(0, 3) if moves > 0 else 1); var n := w.smooth_normal(c.B.x, c.B.y); var r := Climber._right(c.U, n); var rt := c._root(limb, c.B, c.U, r); var op := []
		for h in w.holds_in(rt, 1.2):
			if h in c.hold_id or w.hold_pos[h].distance_to(c.anchor[limb]) < 0.1: continue
			if c.can_reach(limb, h, rt, n): op.append(w.hold_pos[h])
		if limb >= 2 or op.is_empty():
			for k in 6:
				var g := w.grip_at(rt + Vector3(Climber.SIDE[limb] * R.randf_range(-0.05, 0.4), (R.randf_range(-0.7, -0.2) if limb >= 2 else R.randf_range(0.1, 0.6)), 0), 0.15, limb >= 2)
				if not g.is_empty() and c._reach_point(limb, g[0], rt, n): op.append(g[0])
		if op.is_empty(): moves += 1; t = 0; return false
		tgt = op[R.randi_range(0, op.size() - 1)]; c.stick_begin(limb); ph = 2; t = 0
	elif ph == 2:
		var n := w.smooth_normal(c.B.x, c.B.y); var r := Climber._right(c.U, n); var rt := c._root(limb, c.B, c.U, r); var pl := c._plane(n); var dv := tgt - rt
		c.stick_move(limb, ((Vector2(dv.dot(pl[1]), dv.dot(pl[0])) - Climber.REST[limb]) / Climber.REACH[limb]).limit_length(1.0))
		if t > 24:
			c.stick_end(limb); moves += 1; ph = 1; t = 0
			if c.attached[limb]: tried += 1
	return false
