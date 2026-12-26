class_name Mountain
extends Node3D
## La montagne, dessinée à la main : vallée boisée devant la paroi (z positif), barre de la paroi à l'origine,
## plateau puis cône du sommet vers l'arrière (z négatif), arêtes et couloirs, neige en haut.
## Relief en carte de hauteur : maillage lointain grossier (16 m) et tuiles proches fines (2 m) autour du joueur.
## La barre est une marche : devant, le sol ; derrière, le plateau ; la marche est cachée derrière la roche
## de la paroi (`Wall`) et s'adoucit au-delà de ses flancs en une rampe d'éboulis (le contournement à pied).

const SUMMIT := Vector2(0.0, -1150.0)  # (x, z) du sommet
const PEAK := 760.0       # hauteur du cône au-dessus du plateau
const CONE_R := 1150.0
const VALLEY := -150.0    # fond de vallée (forêt)
const BASE_ALT := 2050.0  # altitude affichée au pied de la paroi (m)
const MAP := Rect2(-1200.0, -2600.0, 2400.0, 3700.0)  # x, z, largeur, profondeur
const FAR_STEP := 16.0
const TILE := 64.0
const TILE_N := 32  # mailles par tuile (2 m)
const SNOW := 660.0

var wall: Wall
var noise := FastNoiseLite.new()
var _zf := {}  # pied de falaise (le plus en retrait) par x arrondi au demi-mètre
var _far_mat: ShaderMaterial
var _tile_mat := Toon.terrain()
var _tiles := {}  # Vector2i -> MeshInstance3D
var _center := Vector2i(999999, 0)


func setup(w: Wall) -> void:
	wall = w
	noise.seed = 21
	noise.frequency = 1.0
	_far_mat = Toon.terrain()
	_build_far()
	_build_pines()


# --- Relief ---

## Ligne la plus en retrait de la paroi à cet x (la marche du relief se cache derrière).
func zf(x: float) -> float:
	var k := int(round(x * 2.0))
	if _zf.has(k):
		return _zf[k]
	var m := INF
	for j in 11:
		m = minf(m, wall.base_depth(k * 0.5, j * 3.0))
	_zf[k] = m
	return m


## 1 le long de la paroi, 0 au-delà de ses flancs.
static func cliff(x: float) -> float:
	return 1.0 - smoothstep(48.0, 80.0, absf(x))


func height(x: float, z: float) -> float:
	var c := cliff(x)
	var f := zf(x)
	var w := lerpf(60.0, 1.0, c)
	var s := smoothstep(0.0, 1.0, (f - 5.0 * c - z) / w)  # marche bien cachée derrière la roche (5 m)
	var h := lerpf(_front(x, z), _back(x, z, f), s) if s > 0.0 and s < 1.0 else \
			(_front(x, z) if s <= 0.0 else _back(x, z, f))
	return h + _cone(x, z)


## Devant la barre : replat au pied de la paroi, puis la vallée descend, versants qui remontent sur les côtés.
func _front(x: float, z: float) -> float:
	var far := clampf((absf(x) + maxf(z, 0.0) - 25.0) / 80.0, 0.0, 1.0)
	var h := VALLEY * smoothstep(40.0, 900.0, z) + 260.0 * pow(absf(x) / 750.0, 2.0) * smoothstep(-300.0, 100.0, z)
	return h + noise.get_noise_2d(x * 0.01, z * 0.01) * 25.0 * far + noise.get_noise_2d(x * 0.08, z * 0.08) * 2.0 * far


## Derrière : le plateau du sommet de la paroi (même forme que la corniche de `Wall`), qui monte doucement.
func _back(x: float, z: float, f: float) -> float:
	var d := maxf(f + 0.3 - z, 0.0)
	return Wall.TOP + 0.02 + 0.06 * d + 4.0 * smoothstep(8.0, 60.0, d) \
			+ wall.noise.get_noise_2d(x * 0.15, d * 0.15 + 40.0) * 1.5 * minf(d / 6.0, 1.0)


## Cône du sommet, allongé en arête, creusé de couloirs.
func _cone(x: float, z: float) -> float:
	var sd := Vector2(x * 1.25, z).distance_to(SUMMIT * Vector2(1.25, 1.0))
	var t := clampf(1.0 - sd / CONE_R, 0.0, 1.0)
	if t <= 0.0:
		return 0.0
	var ridge := 1.0 - absf(noise.get_noise_2d(x * 0.004 + 7.0, z * 0.004))
	return PEAK * pow(t, 1.6) + (ridge * ridge - 0.5) * 140.0 * t * t + noise.get_noise_2d(x * 0.03, z * 0.03) * 8.0 * t


func normal(x: float, z: float) -> Vector3:
	var e := 0.5
	return Vector3(height(x - e, z) - height(x + e, z), 2.0 * e, height(x, z - e) - height(x, z + e)).normalized()


func altitude(y: float) -> float:
	return BASE_ALT + y


## Herbe, éboulis, roche, neige (COLOR du terrain) selon l'altitude et la pente.
func _weights(x: float, y: float, z: float, up: float) -> Color:
	var snow := smoothstep(SNOW - 40.0, SNOW + 40.0, y + noise.get_noise_2d(x * 0.05, z * 0.05) * 50.0) \
			* smoothstep(0.55, 0.75, up)
	var scree := clampf((noise.get_noise_2d(x * 0.05 + 30.0, z * 0.05) - 0.2) / 0.2, 0.0, 1.0)
	scree = maxf(scree, smoothstep(250.0, 420.0, y))  # au-dessus de l'alpage
	if z < zf(x) + 5.0 and z > zf(x) - 1.0 and absf(x) < 60.0:
		scree = maxf(scree, 0.8)  # pied de la paroi
	var rock := smoothstep(450.0, 650.0, y) * 0.6
	var grass := 1.0 - maxf(scree, rock)
	return Color(grass * (1.0 - snow), scree * (1.0 - snow), rock * (1.0 - snow), snow)


# --- Maillages ---

func _grid(x0: float, z0: float, step: float, nx: int, nz: int, skirt: float) -> ArrayMesh:
	var hs := PackedFloat32Array()
	hs.resize((nx + 3) * (nz + 3))
	for j in nz + 3:  # une maille de plus de chaque côté pour des normales continues entre tuiles
		for i in nx + 3:
			hs[j * (nx + 3) + i] = height(x0 + (i - 1) * step, z0 + (j - 1) * step)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for j in nz + 1:
		for i in nx + 1:
			var k := (j + 1) * (nx + 3) + i + 1
			var p := Vector3(x0 + i * step, hs[k], z0 + j * step)
			var n := Vector3(hs[k - 1] - hs[k + 1], 2.0 * step, hs[k - nx - 3] - hs[k + nx + 3]).normalized()
			verts.append(p)
			norms.append(n)
			cols.append(_weights(p.x, p.y, p.z, n.y))
	for j in nz:
		for i in nx:
			var a := j * (nx + 1) + i
			var c := a + nx + 1
			idx.append_array([a, a + 1, c, a + 1, c + 1, c])
	if skirt > 0.0:  # jupe : bord replié vers le bas, cache les fentes avec le relief lointain
		var ring := []
		for i in nx + 1:
			ring.append(i)
		for j in range(1, nz + 1):
			ring.append(j * (nx + 1) + nx)
		for i in range(nx - 1, -1, -1):
			ring.append(nz * (nx + 1) + i)
		for j in range(nz - 1, -1, -1):
			ring.append(j * (nx + 1))
		var base := verts.size()
		for r: int in ring:
			verts.append(verts[r] + Vector3.DOWN * skirt)
			norms.append(norms[r])
			cols.append(cols[r])
		for q in ring.size() - 1:
			var a: int = ring[q]
			var b: int = ring[q + 1]
			idx.append_array([a, base + q, b, b, base + q, base + q + 1, a, b, base + q, b, base + q + 1, base + q])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


func _build_far() -> void:
	var nx := int(MAP.size.x / FAR_STEP)
	var nz := int(MAP.size.y / FAR_STEP)
	var mi := MeshInstance3D.new()
	mi.mesh = _grid(MAP.position.x, MAP.position.y, FAR_STEP, nx, nz, 0.0)
	mi.material_override = _far_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # les ombres s'arrêtent à 35 m : tuiles fines
	add_child(mi)


## Tuiles fines (3 × 3) autour du point suivi ; le maillage lointain est percé à leur place.
## Une tuile par image (pas d'à-coup en marchant), sauf si celle du joueur manque (départ, téléportation).
func follow(p: Vector3) -> void:
	var c := Vector2i(floori(p.x / TILE), floori(p.z / TILE))
	if c == _center:
		return
	var all := not _tiles.has(c)
	var keep := {}
	for dj in range(-1, 2):
		for di in range(-1, 2):
			var t := c + Vector2i(di, dj)
			keep[t] = true
			if not _tiles.has(t):
				var mi := MeshInstance3D.new()
				mi.mesh = _grid(t.x * TILE, t.y * TILE, TILE / TILE_N, TILE_N, TILE_N, 4.0)
				mi.material_override = _tile_mat
				add_child(mi)
				_tiles[t] = mi
				if not all:
					return  # la suite aux images suivantes
	_center = c
	for t: Vector2i in _tiles.keys():
		if not keep.has(t):
			_tiles[t].queue_free()
			_tiles.erase(t)
	_far_mat.set_shader_parameter("hole", Vector4((c.x - 1) * TILE, (c.y - 1) * TILE, (c.x + 2) * TILE,
			(c.y + 2) * TILE))


## Sapins dans la vallée et le bas de l'alpage, pas trop près de la paroi ni sur les pentes raides.
func _build_pines() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var tf: Array[Transform3D] = []
	for k in 6000:
		var x := rng.randf_range(-1000.0, 1000.0)
		var z := rng.randf_range(-400.0, 1050.0)
		if z < 25.0 and absf(x) < 90.0:
			continue
		var y := height(x, z)
		if y > 120.0 + noise.get_noise_2d(x * 0.02, z * 0.02) * 60.0 or normal(x, z).y < 0.8:
			continue
		if noise.get_noise_2d(x * 0.012 + 90.0, z * 0.012) < -0.15:  # clairières
			continue
		var s := rng.randf_range(3.0, 7.0)
		tf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.9, 1.3), s)),
				Vector3(x, y - 0.2, z)))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _pine_mesh()
	mm.instance_count = tf.size()
	for i in tf.size():
		mm.set_instance_transform(i, tf[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = Toon.mat(Color.WHITE, 0.0, true)
	add_child(mi)


## Sapin de 1 m : trois étages de cônes et un tronc, en un seul maillage coloré.
static func _pine_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 7
	var parts := [[0.0, 0.3, 0.045, Color(0.36, 0.25, 0.18)], [0.2, 0.65, 0.3, Color(0.17, 0.31, 0.23)],
			[0.42, 0.82, 0.23, Color(0.2, 0.35, 0.26)], [0.62, 1.0, 0.15, Color(0.23, 0.39, 0.28)]]
	for p: Array in parts:
		var y0: float = p[0]
		var y1: float = p[1]
		var r: float = p[2]
		st.set_color(p[3])
		for k in seg:
			var a0 := TAU * k / seg
			var a1 := TAU * (k + 1) / seg
			var b0 := Vector3(cos(a0) * r, y0, sin(a0) * r)
			var b1 := Vector3(cos(a1) * r, y0, sin(a1) * r)
			var tip := Vector3(0.0, y1, 0.0) if r > 0.1 else Vector3(cos((a0 + a1) * 0.5) * r * 0.8, y1, 0.0)
			if r < 0.1:  # tronc : cylindre
				var t0 := Vector3(b0.x * 0.8, y1, b0.z * 0.8)
				var t1 := Vector3(b1.x * 0.8, y1, b1.z * 0.8)
				for v in [b0, t0, b1, b1, t0, t1]:
					st.add_vertex(v)
			else:
				for v in [b0, tip, b1]:
					st.add_vertex(v)
	st.generate_normals()
	return st.commit()
