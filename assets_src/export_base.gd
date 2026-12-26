extends SceneTree
# Exporte la roche lisse (Wall.base_depth) sur une grille de 5 cm pour assets_src/make_paroi.py.
func _initialize():
	var w := Wall.new()
	w.noise.seed = 7
	w.noise.frequency = 0.45
	w.noise.fractal_octaves = 3
	w._build_profile()
	var x0 := -58.0
	var y0 := -3.0
	var st := 0.05
	var nx := int(116.0 / st) + 1
	var ny := int(36.0 / st) + 1
	var a := PackedFloat32Array()
	a.resize(nx * ny)
	for j in ny:
		for i in nx:
			a[j * nx + i] = w.base_depth(x0 + i * st, y0 + j * st)
	var f := FileAccess.open("/tmp/base.bin", FileAccess.WRITE)
	f.store_float(x0); f.store_float(y0); f.store_float(st); f.store_32(nx); f.store_32(ny)
	f.store_buffer(a.to_byte_array())
	print("base ", nx, "x", ny)
	w.free()
	quit()
