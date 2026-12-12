"""Pan de falaise fracturée (étape 17).

La paroi est découpée en cases (bancs presque horizontaux, joints presque verticaux, quelques fractures
obliques), puis les cases voisines sont souvent fusionnées en un même bloc : elles partagent alors les mêmes
plans de taille et le joint entre elles disparaît. Il ne reste visibles que les joints ouverts, qui
s'arrêtent sur d'autres joints (réseau de fissures naturel, pas de maçonnerie). Chaque case est un prisme
convexe taillé à l'avant par les plans de son bloc ; les côtés ouverts sont chanfreinés.

Usage : python3 assets_src/make_pan.py sortie.glb [largeur hauteur graine]
"""
import math
import sys

import numpy as np
import trimesh
from scipy.optimize import linprog
from scipy.spatial import ConvexHull, HalfspaceIntersection

sys.path.insert(0, __file__.rsplit("/", 1)[0])
from make_rocks import vnoise3  # noqa: E402

GAP = 0.006      # demi-largeur des joints ouverts (m)
BEVEL = 0.03     # chanfrein des arêtes des joints ouverts
DEPTH = 0.6      # épaisseur des blocs
MAX_CUT = 0.3     # creux maximal d'une facette (m)
MAXB = 6.0       # taille maximale d'un bloc fusionné (m)
MERGE = 0.8     # probabilité qu'un joint soit fermé (cases fusionnées)


SURF = [1.2, 0.4]  # amplitude des grands bombements (la falaise du jeu en a déjà : make_cliff les réduit)


def surf(x, y, seed):
	"""Surface globale de la falaise : grands bombements, dièdres doux."""
	p = np.array([[x, y, 0.0]])
	return float(vnoise3(p, 0.09, seed)[0]) * SURF[0] + float(vnoise3(p, 0.3, seed + 5)[0]) * SURF[1]


def cheb(A, b):
	"""Centre et rayon de la plus grande boule dans A·x <= b."""
	nrm = np.linalg.norm(A, axis=1)
	d = A.shape[1]
	r = linprog([0] * d + [-1], A_ub=np.hstack([A, nrm[:, None]]), b_ub=b, bounds=[(None, None)] * d + [(0, None)])
	return (r.x[:d], r.x[d]) if r.success else (None, 0.0)


def poly(sides):
	"""Sommets 2D de la case (None si trop petite)."""
	A = np.array([s[0] for s in sides])
	b = np.array([s[1] for s in sides])
	c, r = cheb(A, b)
	if c is None or r < 0.05:
		return None
	return HalfspaceIntersection(np.hstack([A, -b[:, None]]), c).intersections


class Find:
	def __init__(self, n):
		self.p = list(range(n))

	def __call__(self, i):
		while self.p[i] != i:
			self.p[i] = self.p[self.p[i]]
			i = self.p[i]
		return i

	def join(self, a, b):
		self.p[self(a)] = self(b)


def zfront(fr, x, y):
	return min(float((n @ p - n[0] * x - n[1] * y) / n[2]) for n, p in fr)


def fronts_for(pts, rng, seed):
	"""Plans de taille d'un bloc (pts : sommets 2D de toutes ses cases)."""
	ctr = pts.mean(0)
	size = np.ptp(pts, axis=0)
	z0 = surf(ctr[0], ctr[1], seed) + (rng.normal(0, 0.08) if rng.random() < 0.3 else 0.0)
	e = 0.05
	gx = (surf(ctr[0] + e, ctr[1], seed) - surf(ctr[0] - e, ctr[1], seed)) / (2 * e)
	gy = (surf(ctr[0], ctr[1] + e, seed) - surf(ctr[0], ctr[1] - e, seed)) / (2 * e)
	n = np.array([-gx + rng.normal(0, 0.06), -gy + rng.normal(0.02, 0.06), 1.0])
	fr = [(n / np.linalg.norm(n), np.array([ctr[0], ctr[1], z0]))]
	for _ in range(int(min(16, 4 + size[0] * size[1] * 0.7 + rng.integers(0, 3)))):
		p = ctr + (pts[rng.integers(len(pts))] - ctr) * rng.uniform(0.6, 0.95)
		d = (p - ctr) / max(np.linalg.norm(p - ctr), 1e-3) + rng.normal(0, 0.35, 2)
		d /= np.linalg.norm(d)
		tilt = rng.uniform(0.1, 0.42)
		# la facette ne creuse pas le bloc de plus de MAX_CUT (sinon trou jusqu'au relief caché derrière)
		reach = max(float(((pts - p) @ d).max()), 1e-3)
		tilt = min(tilt, MAX_CUT / reach)
		n = np.array([d[0] * tilt, d[1] * tilt, 1.0])
		n /= np.linalg.norm(n)
		fr.append((n, np.array([p[0], p[1], zfront(fr[:1], p[0], p[1])])))
	return fr, z0


def piece(sides, opened, fr, z0, rng, clip=()):
	hs = [list(c) for c in clip]
	for (n2, c), op in zip(sides, opened):
		hs.append([n2[0], n2[1], 0.0, -(c - (GAP if op else 0.0))])
	hs.append([0, 0, -1.0, z0 - DEPTH])
	for n, p in fr:
		hs.append([n[0], n[1], n[2], -float(n @ p)])
	pts = poly(sides)
	if pts is None:
		return None
	ctr = pts.mean(0)
	for (n2, c), op in zip(sides, opened):
		if not op:
			continue
		n = np.array([n2[0], n2[1], 1.3])
		n /= np.linalg.norm(n)
		ep = ctr + n2 * (c - GAP - n2 @ ctr)
		q = np.array([ep[0], ep[1], zfront(fr, ep[0], ep[1]) - BEVEL * rng.uniform(0.4, 1.6)])
		hs.append([n[0], n[1], n[2], -float(n @ q)])
	A = np.array(hs, float)
	inner, r = cheb(A[:, :3], -A[:, 3])
	if inner is None or r < 0.01:
		return None
	try:
		hi = HalfspaceIntersection(A, inner)
	except Exception:
		return None
	m = trimesh.Trimesh(hi.intersections, ConvexHull(hi.intersections).simplices)
	m.fix_normals()
	# dos et faces des joints fermés : cachés, retirés (sinon un trait d'encre apparaît sur le joint fermé)
	keep = m.face_normals[:, 2] > -0.9
	tc = m.triangles_center
	for (n2, c), op in zip(sides, opened):
		if not op:
			on = np.abs(tc[:, :2] @ n2 - c) < 0.003
			keep &= ~(on & (m.face_normals[:, :2] @ n2 > 0.95))
	m.update_faces(keep)
	m.remove_unreferenced_vertices()
	return m


def build(xa, xb, ya, yb, seed, clip=()):
	"""Blocs (maillages convexes, profondeur locale autour de 0) couvrant [xa, xb] × [ya, yb]."""
	rng = np.random.default_rng(seed)
	w = xb - xa
	h = yb - ya
	# 1) cases : colonnes aux bords inclinés, chacune avec ses propres bancs (les lignes horizontales ne
	#    traversent pas tout le pan), joints verticaux, fractures obliques
	cells = []
	cx = [xa]
	while cx[-1] < xb:
		cx.append(cx[-1] + rng.uniform(2.0, 5.0))
	csl = [rng.normal(0, 0.25) for _ in cx]
	ym = (ya + yb) / 2
	for c in range(len(cx) - 1):
		cl = (np.array([-1.0, csl[c]]), -cx[c] + csl[c] * ym)
		cr = (np.array([1.0, -csl[c + 1]]), cx[c + 1] - csl[c + 1] * ym)
		y, t = ya, 0.0
		while y + t * cx[c] < yb:
			bh = rng.uniform(0.8, 3.5)
			t1 = rng.uniform(-0.25, 0.25)
			xm = (cx[c] + cx[c + 1]) / 2
			y1 = y + t * xm + bh - t1 * xm  # au milieu de la colonne, le banc fait bh de haut
			bot = (np.array([t, -1.0]), -y)
			top = (np.array([-t1, 1.0]), y1)
			# joints verticaux dans la colonne (parfois aucun)
			js = [cl]
			x = cx[c]
			inner = []
			while True:
				x += rng.uniform(1.0, 3.0)
				if x > cx[c + 1] - 0.6:
					break
				inner.append(x)
			yc = y + bh / 2
			for xj in inner:
				sj = rng.normal(0, 0.3)
				js.append((np.array([1.0, -sj]), xj - sj * yc))
			js.append(cr)
			for j in range(len(js) - 1):
				left = js[j] if j == 0 else (-js[j][0], -js[j][1])
				raw = [bot, js[j + 1], top, left]
				sides = [(q[0] / np.linalg.norm(q[0]), q[1] / np.linalg.norm(q[0])) for q in raw]
				if rng.random() < 0.25:
					a_ = rng.uniform(0, math.pi)
					d = np.array([math.cos(a_), math.sin(a_)])
					pc = poly(sides)
					if pc is not None:
						c0 = pc.mean(0)
						for sgn in (1, -1):
							cells.append(sides + [(d * sgn, float(d @ c0) * sgn)])
						continue
				cells.append(sides)
			y, t = y1, t1  # y : ordonnée de la limite en x = 0
	pts = [poly(c) for c in cells]
	cells = [c for c, p in zip(cells, pts) if p is not None]
	pts = [p for p in pts if p is not None]
	n = len(cells)
	# 2) voisins : côtés sur la même droite, orientés en sens contraire, qui se chevauchent
	shared = {}
	bucket = {}
	for i in range(n):
		lo, hi = np.floor(pts[i].min(0) - 0.1).astype(int), np.floor(pts[i].max(0) + 0.1).astype(int)
		for gx in range(lo[0], hi[0] + 1):
			for gy in range(lo[1], hi[1] + 1):
				bucket.setdefault((gx, gy), set()).add(i)
	near = [set() for _ in range(n)]
	for b in bucket.values():
		for i in b:
			near[i] |= b
	for i in range(n):
		for si, (a, ca) in enumerate(cells[i]):
			t = np.array([-a[1], a[0]])
			pi_ = pts[i][np.abs(pts[i] @ a - ca) < 1e-4] @ t
			if len(pi_) < 2:
				continue
			for j in sorted(near[i]):
				if j <= i:
					continue
				for sj, (b, cb) in enumerate(cells[j]):
					if a @ b < -0.999 and abs(ca + cb) < 1e-6:
						pj = pts[j][np.abs(pts[j] @ b - cb) < 1e-4] @ t
						if len(pj) >= 2 and min(pi_.max(), pj.max()) - max(pi_.min(), pj.min()) > 0.05:
							shared[(i, si)] = j
							shared[(j, sj)] = i
	uf = Find(n)
	box = {i: (pts[i].min(0), pts[i].max(0)) for i in range(n)}
	pairs = [(i, j) for (i, si), j in shared.items() if i < j]
	rng.shuffle(pairs)
	for i, j in pairs:
		a, b = uf(i), uf(j)
		if a == b or rng.random() > MERGE:
			continue
		lo = np.minimum(box[a][0], box[b][0])
		hi = np.maximum(box[a][1], box[b][1])
		if (hi - lo).max() > MAXB:  # blocs grands mais pas sans fin
			continue
		uf.join(a, b)
		box[uf(a)] = (lo, hi)
	# 3) blocs : plans de taille communs aux cases fusionnées ; joint fermé = pas d'écart ni de chanfrein
	groups = {}
	for i in range(n):
		groups.setdefault(uf(i), []).append(i)
	parts = []
	lost = []
	for g, members in groups.items():
		fr, z0 = fronts_for(np.vstack([pts[i] for i in members]), rng, seed)
		tint = rng.uniform(0, 1)
		for i in members:
			opened = [not ((i, s) in shared and uf(shared[(i, s)]) == g) for s in range(len(cells[i]))]
			m = piece(cells[i], opened, fr, z0, rng, clip)
			if m is None:  # facettes trop creuses pour cette case : plan principal seul (sinon un trou dans la paroi)
				m = piece(cells[i], opened, fr[:1], z0, rng, clip)
			if m is None:  # case très fine : sans chanfrein
				m = piece(cells[i], [False] * len(cells[i]), fr[:1], z0, rng, clip)
			if m is None:
				lost.append((i, pts[i].mean(0).round(1).tolist()))
			if m is not None:
				m.metadata["tint"] = tint
				parts.append(m)
	print(n, "cases,", len(groups), "blocs,", len(lost), "cases perdues", lost)
	return parts


def main(out, w=12.0, h=11.0, seed=1):
	parts = build(-w / 2, w / 2, -0.5, h, seed)
	# 4) détail : maillage fin, bosselé le long des faces avant ; couleurs : arête (encre), creux, nuance
	out_parts = []
	for m in parts:
		tint = m.metadata["tint"]
		m = m.subdivide_to_size(max_edge=0.08, max_iter=10)
		v = m.vertices.copy()
		vn = m.vertex_normals
		front = np.clip(vn[:, 2] * 2 - 0.4, 0, 1)
		bump = vnoise3(v, 0.3, seed + 7) * 0.12 + vnoise3(v, 0.7, seed) * 0.05 + vnoise3(v, 1.4, seed + 4) * 0.025 + vnoise3(v, 3.5, seed + 3) * 0.012 + vnoise3(v, 7.0, seed + 1) * 0.004
		v += vn * (bump * front)[:, None]
		m.vertices = v
		m = trimesh.graph.smooth_shade(m, angle=math.radians(30))
		vn = m.vertex_normals
		fnorm = m.face_normals
		vf = m.vertex_faces
		sharp = np.array([1 - np.min(fnorm[vf[i][vf[i] >= 0]] @ vn[i]) for i in range(len(vn))])
		pos = np.round(m.vertices, 5)
		_, inv = np.unique(pos, axis=0, return_inverse=True)
		inv = inv.reshape(-1)
		best = np.zeros(inv.max() + 1)
		np.maximum.at(best, inv, sharp)
		sharp = np.clip(best[inv] * 6, 0, 1)
		col = np.stack([sharp, np.zeros_like(sharp), np.full_like(sharp, tint), np.ones_like(sharp)], 1)
		m.visual = trimesh.visual.ColorVisuals(m, vertex_colors=(col * 255).astype(np.uint8))
		out_parts.append(m)
	pan = trimesh.util.concatenate(out_parts)
	pan.export(out)
	print(len(pan.faces), "triangles")


if __name__ == "__main__":
	a = sys.argv[1:]
	main(a[0], *(float(x) for x in a[1:3]), *(int(x) for x in a[3:4]))
