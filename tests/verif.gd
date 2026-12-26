extends SceneTree
# Vérification sans écran : godot --headless --path . -s res://tests/verif.gd  (attendu : « OK »)
var main: Node3D
var f := 0
var bad := 0


func check(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("ÉCHEC : ", what)


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _process(_d: float) -> bool:
	f += 1
	if f < 3:
		return false
	main.set_process(false)
	var w: Wall = main.wall
	var c: Climber = main.climber
	var n := w._n_holds
	check(n > 700 and w.hold_pos.size() == n, "prises trouvées")

	# un appui posé par un pied n'est pas proposé comme prise, et s'oublie au nouvel essai
	var p := w.surface(4.0, 14.5)
	var h := w.add_contact(w.grip_at(p, 0.0, true))
	check(not w.holds_in(p, 0.3).has(h), "appui de pied proposé comme prise")
	w.restore()
	check(w.hold_pos.size() == n and w.hold_alive.size() == n and w.hold_break.size() == n, "appuis oubliés")

	# une prise cassée ne se reprend pas au même endroit, puis revient au nouvel essai
	var b := w.hold_q.find(Wall.FRIABLE)  # 
	var before: int = w.grip_at(w.hold_pos[b], 0.05, false)[2]
	w.break_hold(b)
	check(before != Wall.LISSE and w.grip_at(w.hold_pos[b], 0.05, false)[2] == Wall.LISSE, "prise cassée encore tenable")
	w.restore()
	check(w.hold_alive[b], "prise remise")

	# magnésie : seule la tuile touchée change
	w.chalk(b)
	var changed := 0
	for m in w._marks:
		if m.get_data() != w._marks[0].get_data():
			changed += 1
	check(changed >= 1 and changed <= 4, "traces par tuile (%d)" % changed)

	# retouche puis retrait : les prises reviennent à leur place
	var z := w.hold_pos[b].z
	w.set_edits([{"t": "bosse", "x": w.hold_pos[b].x, "y": w.hold_pos[b].y, "a": 0.0, "s": 1.0}])
	check(w.hold_pos[b].z > z + 0.05, "prise suit la bosse")
	w.set_edits([])
	check(is_equal_approx(w.hold_pos[b].z, z), "prise revenue")

	# sommet puis Recommencer : pas de téléportation en haut
	main._top_in = 2.0
	main._restart()
	check(main._top_in < 0.0 and main.walking, "minuterie du sommet")
	check(c.look.look_at_p == Vector3.INF, "regard relâché en marche")
	print("OK" if bad == 0 else "%d échec(s)" % bad)
	return true
