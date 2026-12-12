"""Falaise du jeu (étape 17b) : la roche fracturée de make_pan, posée sur la roche lisse du jeu (Wall.base_depth,
exportée par tools/export_base.gd dans /tmp/base.bin), avec les vires. Écrit :
- rock/falaise_mesh.bin : tuiles de 6 m, deux niveaux de détail (fin de près, allégé au loin) ;
- rock/falaise_h.bin : carte de hauteur 2,5 cm de la partie grimpable, tirée du maillage (le jeu y lit les prises).
Les deux fichiers : b"ASCR", taille décompressée (u32), puis une Variant Godot compressée en gzip.

Usage : godot --headless -s res://tools/export_base.gd ; python3 assets_src/make_cliff.py
"""
import gzip
import math
import os
import struct
import subprocess
import sys

import numpy as np
import trimesh
import fast_simplification
from scipy.spatial import ConvexHull, cKDTree

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import make_pan  # noqa: E402
from make_rocks import vnoise3  # noqa: E402

ROOT = os.path.dirname(HERE)
SEED = 2
TOP = 30.0
X_EDGE = 56.0      # la falaise générée couvre ±56 m (au-delà, la montagne)
CLIMB = 31.5       # maillage fin jusque-là (partie grimpable), grossier sur les flancs
FINE_EDGE = 0.18   # arête max du maillage fin (m)
FLANK_EDGE = 0.6
TILE = 6.0
LOD_RANGE = 18.0   # au-delà, la tuile allégée
LEDGES = [(0.2, 11.7, 3.0), (-0.3, 21.8, 2.6), (-9.5, 7.5, 3.5), (10.5, 13.6, 3.0), (-15.0, 18.5, 3.0),
		(17.0, 24.2, 3.5), (-21.0, 12.0, 3.0)]  # Wall.LEDGES : x, y du dessus, largeur
# carte de hauteur (Wall : _x0 = -FX, FY0, FSTEP)
HX0, HY0, HST = -30.0, -1.0, 0.025
HW = int(round(60.0 / HST)) + 1
HH = int(round((TOP + 0.5 - HY0) / HST)) + 1


def load_base():
	raw = open("/tmp/base.bin", "rb").read()
	x0, y0, st = struct.unpack("<fff", raw[:12])
	nx, ny = struct.unpack("<II", raw[12:20])
	g = np.frombuffer(raw[20:], dtype=np.float32).reshape(ny, nx)

	def base(x, y):
		fx = np.clip((x - x0) / st, 0, nx - 1.001)
		fy = np.clip((y - y0) / st, 0, ny - 1.001)
		i = fx.astype(int)
		j = fy.astype(int)
		tx = fx - i
		ty = fy - j
		return (g[j, i] * (1 - tx) + g[j, i + 1] * tx) * (1 - ty) + (g[j + 1, i] * (1 - tx) + g[j + 1, i + 1] * tx) * ty
	return base


def ledge_piece(x, y, w):
	"""Vire : tablette qui avance de 40 cm, dessus plat, dessous en biseau jusqu'à la paroi (profondeur locale)."""
	pts = []
	for u in (-w / 2, w / 2):
		for yy, zz in ((y, 0.42), (y, -0.45), (y - 0.55, -0.45), (y - 0.14, 0.42)):
			pts.append((x + u, yy, zz))
	pts = np.array(pts)
	m = trimesh.Trimesh(pts, ConvexHull(pts).simplices)
	m.fix_normals()
	m.update_faces(m.face_normals[:, 2] > -0.9)
	m.remove_unreferenced_vertices()
	return m


def split_long(m, e_front, e_side):
	"""Coupe en deux les arêtes trop longues (seuil selon la face : avant fin, flanc grossier) jusqu'à ce qu'il
	n'en reste plus ; une arête partagée prend le seuil le plus fin de ses deux faces."""
	v = [tuple(p) for p in m.vertices]
	faces = [tuple(f) for f in m.faces]
	front = {i: m.face_normals[i][2] > 0.35 for i in range(len(faces))}
	fr = [front[i] for i in range(len(faces))]
	for _ in range(14):
		lim = {}
		for f, isf in zip(faces, fr):
			e = e_front if isf else e_side
			for a, b in ((f[0], f[1]), (f[1], f[2]), (f[2], f[0])):
				k = (min(a, b), max(a, b))
				lim[k] = min(lim.get(k, 9e9), e)
		vv = np.array(v)
		mid = {}
		for (a, b), e in lim.items():
			if np.linalg.norm(vv[a] - vv[b]) > e:
				mid[(a, b)] = len(v)
				v.append(tuple((vv[a] + vv[b]) / 2))
		if not mid:
			break
		nf, nfr = [], []
		for f, isf in zip(faces, fr):
			ms = [mid.get((min(a, b), max(a, b))) for a, b in ((f[0], f[1]), (f[1], f[2]), (f[2], f[0]))]
			a, b, c = f
			ab, bc, ca = ms
			k = sum(x is not None for x in ms)
			if k == 0:
				out = [f]
			elif k == 3:
				out = [(a, ab, ca), (ab, b, bc), (ca, bc, c), (ab, bc, ca)]
			elif k == 1:
				if ab is not None:
					out = [(a, ab, c), (ab, b, c)]
				elif bc is not None:
					out = [(a, b, bc), (a, bc, c)]
				else:
					out = [(a, b, ca), (ca, b, c)]
			else:
				if ab is None:
					out = [(a, b, bc), (a, bc, ca), (ca, bc, c)]
				elif bc is None:
					out = [(a, ab, ca), (ab, b, c), (ca, ab, c)]
				else:
					out = [(a, ab, c), (ab, b, bc), (ab, bc, c)]
			nf += out
			nfr += [isf] * len(out)
		faces, fr = nf, nfr
	return trimesh.Trimesh(np.array(v), np.array(faces), process=False)


def detail(m, tint, base, rng):
	"""Maillage fin, bosselé le long des faces avant, posé sur la roche lisse ; couleurs : arête, creux, nuance."""
	fine = np.abs(m.vertices[:, 0]).min() < CLIMB
	edge = FINE_EDGE if fine else FLANK_EDGE
	# faces avant au pas fin, flancs des blocs (peu vus) trois fois plus gros ; les arêtes communes sont
	# découpées pareil des deux côtés (subdivision des arêtes longues seulement), donc pas de fente
	m = split_long(m, edge, 3.0 * edge)
	v = m.vertices.copy()
	vn = m.vertex_normals
	front = np.clip(vn[:, 2] * 2 - 0.4, 0, 1)
	bump = vnoise3(v, 0.3, SEED + 7) * 0.1 + vnoise3(v, 0.7, SEED) * 0.045 + vnoise3(v, 1.4, SEED + 4) * 0.022
	v += vn * (bump * front)[:, None]
	v[:, 2] += base(v[:, 0], v[:, 1])
	m.vertices = v
	m = trimesh.graph.smooth_shade(m, angle=math.radians(30))
	return colorize(m, np.full(len(m.vertices), tint))


def colorize(m, tint):
	"""Arête vive (R) : écart entre la normale du sommet et celle des faces qui partagent sa position."""
	vn = m.vertex_normals
	fn = m.face_normals
	sharp = np.zeros(len(vn))
	for k in range(3):
		vi = m.faces[:, k]
		np.maximum.at(sharp, vi, 1 - (fn * vn[vi]).sum(1))
	pos = np.round(m.vertices, 4)
	_, inv = np.unique(pos, axis=0, return_inverse=True)
	inv = inv.reshape(-1)
	best = np.zeros(inv.max() + 1)
	np.maximum.at(best, inv, sharp)
	sharp = np.clip(best[inv] * 6, 0, 1)
	col = np.stack([sharp, np.zeros_like(sharp), tint, np.ones_like(sharp)], 1)
	m.metadata["col"] = (col * 255).astype(np.uint8)
	return m


# --- Variant Godot (bytes_to_var) ---

def v_int(i):
	return struct.pack("<Ii", 2, int(i))


def v_float(f):
	return struct.pack("<If", 3, float(f))


def v_arr(items):
	return struct.pack("<II", 28, len(items)) + b"".join(items)


def v_packed(kind, a):
	b = a.tobytes()
	n = len(a) if kind != 29 else len(b)
	pad = (-len(b)) % 4
	return struct.pack("<II", kind, n) + b + b"\0" * pad


def write(path, data):
	with open(path, "wb") as f:
		f.write(b"ASCR" + struct.pack("<I", len(data)) + gzip.compress(data, 6))
	print(path, os.path.getsize(path) // 1024, "Ko")


def lod_variant(v, n, col, f):
	return v_arr([v_packed(36, v.astype(np.float32)), v_packed(36, n.astype(np.float32)),
			v_packed(29, col.astype(np.uint8).reshape(-1)), v_packed(30, f[:, ::-1].astype(np.int32).reshape(-1))])  # Godot : faces avant dans le sens horaire


def main():
	base = load_base()
	make_pan.SURF[:] = [0.3, 0.15]  # la roche lisse du jeu donne déjà les grandes formes
	clip = [(0, 1, 0, -(TOP + 0.03)), (0, -1, 0, -2.0)]
	parts = make_pan.build(-X_EDGE, X_EDGE, -2.0, TOP + 0.03, SEED, clip)
	rng = np.random.default_rng(SEED)
	for x, y, w in LEDGES:
		m = ledge_piece(x, y, w)
		m.metadata["tint"] = rng.uniform(0, 1)
		parts.append(m)
	meshes = [detail(m, m.metadata["tint"], base, rng) for m in parts]
	# assemblage
	V = np.vstack([m.vertices for m in meshes]).astype(np.float32)
	N = np.vstack([m.vertex_normals for m in meshes]).astype(np.float32)
	C = np.vstack([m.metadata["col"] for m in meshes])
	off = np.cumsum([0] + [len(m.vertices) for m in meshes])[:-1]
	F = np.vstack([m.faces + o for m, o in zip(meshes, off)])
	print(len(V), "sommets,", len(F), "triangles")
	# carte de hauteur (partie grimpable)
	tri = V[F]
	sel = (tri[:, :, 0].max(1) > HX0 - 0.5) & (tri[:, :, 0].min(1) < -HX0 + 0.5)
	tri[sel].astype(np.float32).tofile("/tmp/tris.bin")
	exe = "/tmp/raster"
	if not os.path.exists(exe):
		subprocess.check_call(["gcc", "-O3", "-march=native", "-o", exe, os.path.join(HERE, "raster.c"), "-lm"])
	subprocess.check_call([exe, "/tmp/tris.bin", str(HX0), str(HY0), str(HST), str(HW), str(HH), "/tmp/h.bin"])
	h = np.fromfile("/tmp/h.bin", dtype=np.float32).reshape(HH, HW)
	# texels sans roche (au fond des joints ouverts) : un peu plus creux que leurs voisins
	for _ in range(6):
		hole = h < -1e8
		if not hole.any():
			break
		pad = np.pad(h, 1, constant_values=-1e9)
		nb = np.stack([pad[:-2, 1:-1], pad[2:, 1:-1], pad[1:-1, :-2], pad[1:-1, 2:]])
		nb = np.where(nb < -1e8, np.inf, nb).min(0)
		fill = hole & np.isfinite(nb)
		h[fill] = nb[fill] - 0.02
	ys, xs = np.mgrid[0:HH, 0:HW]
	still = h < -1e8
	h[still] = base(HX0 + xs[still] * HST, HY0 + ys[still] * HST)
	write(os.path.join(ROOT, "rock", "falaise_h.bin"), v_arr([v_int(HW), v_int(HH), v_float(HX0), v_float(HY0),
			v_float(HST), v_packed(32, h.reshape(-1).astype(np.float32))]))
	# tuiles
	cen = tri.mean(1)
	tx = np.floor((cen[:, 0] + X_EDGE) / TILE).astype(int)
	ty = np.floor((cen[:, 1] + 2.0) / TILE).astype(int)
	tiles = []
	ntri = [0, 0]
	for key in sorted(set(zip(tx.tolist(), ty.tolist()))):
		fs = F[(tx == key[0]) & (ty == key[1])]
		used, inv = np.unique(fs, return_inverse=True)
		f = inv.reshape(-1, 3)
		cx = -X_EDGE + (key[0] + 0.5) * TILE
		cy = -2.0 + (key[1] + 0.5) * TILE
		o = np.array([cx, cy, 0.0], np.float32)
		v = V[used] - o
		lods = [lod_variant(v, N[used], C[used], f)]
		ntri[0] += len(f)
		near = abs(cx) - TILE / 2 < CLIMB
		if near and len(f) > 2000:
			mm = trimesh.Trimesh(v, f, process=True)  # sommets fusionnés pour simplifier
			pv, pf = fast_simplification.simplify(mm.vertices.astype(np.float32), mm.faces.astype(np.int32), 0.85)
			cm = trimesh.graph.smooth_shade(trimesh.Trimesh(pv, pf, process=False), angle=math.radians(30))
			_, nearest = cKDTree(v).query(cm.vertices)
			cm = colorize(cm, C[used][nearest, 2] / 255.0)
			lods.append(lod_variant(cm.vertices, cm.vertex_normals, cm.metadata["col"], cm.faces))
			ntri[1] += len(cm.faces)
		tiles.append(v_arr([v_float(cx), v_float(cy), v_float(LOD_RANGE if len(lods) > 1 else 0.0), v_arr(lods)]))
	print(len(tiles), "tuiles ; triangles fins", ntri[0], ", allégés", ntri[1])
	write(os.path.join(ROOT, "rock", "falaise_mesh.bin"), v_arr(tiles))


if __name__ == "__main__":
	main()
