"""Pan de falaise fracturée (étape 17) : la paroi est découpée en bancs (diaclases presque horizontales),
chaque banc en blocs par des joints presque verticaux ; chaque bloc est un prisme qui remplit exactement sa
case (pas de vide ni de contour arrondi entre voisins), dont la face avant est taillée par quelques plans.
Les blocs avancent ou reculent les uns par rapport aux autres : marches, rebords, dièdres, petits toits.

Usage : python3 assets_src/make_pan.py sortie.glb [largeur hauteur graine]
"""
import math
import sys

import numpy as np
import trimesh
from scipy.spatial import ConvexHull, HalfspaceIntersection

sys.path.insert(0, __file__.rsplit("/", 1)[0])
from make_rocks import vnoise3  # noqa: E402

GAP = 0.006      # demi-largeur des joints (m)
BEVEL = 0.025    # chanfrein des arêtes avant
DEPTH = 0.9      # épaisseur des blocs


def line(n, p):
	"""Demi-espace 2D n·x <= n·p sous forme 3D (sans z)."""
	n = np.asarray(n, float) / np.linalg.norm(n)
	return n, float(n @ np.asarray(p, float))


def surf(x, y, seed):
	"""Surface globale de la falaise : grands bombements, dièdres doux."""
	p = np.array([[x, y, 0.0]])
	return float(vnoise3(p, 0.09, seed)[0]) * 0.9 + float(vnoise3(p, 0.3, seed + 5)[0]) * 0.25


def block(sides, z0, rng, seed):
	"""sides : liste (n2, c) des côtés (n2·xy <= c), z0 : profondeur de la face avant au centre."""
	hs = []
	for n2, c in sides:
		hs.append([n2[0], n2[1], 0.0, -(c - GAP)])
	# centre approximatif : intersection des côtés (moyenne des sommets 2D)
	pts = []
	for i in range(len(sides)):
		(a, ca), (b, cb) = sides[i], sides[(i + 1) % len(sides)]
		m = np.array([a, b])
		pts.append(np.linalg.solve(m, [ca, cb]))
	pts = np.array(pts)
	ctr = pts.mean(0)
	size = np.ptp(pts, axis=0)
	back = z0 - DEPTH
	hs.append([0, 0, -1.0, back])
	# face avant : plan principal un peu incliné, puis 2 à 4 plans qui taillent des facettes
	fronts = []
	e = 0.05
	gx = (surf(ctr[0] + e, ctr[1], seed) - surf(ctr[0] - e, ctr[1], seed)) / (2 * e)
	gy = (surf(ctr[0], ctr[1] + e, seed) - surf(ctr[0], ctr[1] - e, seed)) / (2 * e)
	n = np.array([-gx + rng.normal(0, 0.06), -gy + rng.normal(0.02, 0.06), 1.0])
	fronts.append((n / np.linalg.norm(n), np.array([ctr[0], ctr[1], z0])))
	for _ in range(rng.integers(3, 7)):
		d = rng.normal(size=2)
		d /= np.linalg.norm(d)
		tilt = rng.uniform(0.12, 0.55)
		n = np.array([d[0] * tilt, d[1] * tilt, 1.0])
		n /= np.linalg.norm(n)
		reach = np.abs(d * size * 0.5).sum()
		p = np.array([ctr[0] + d[0] * reach * rng.uniform(0.45, 0.9), ctr[1] + d[1] * reach * rng.uniform(0.45, 0.9), z0])
		fronts.append((n, p))
	for n, p in fronts:
		hs.append([n[0], n[1], n[2], -float(n @ p)])
	# chanfrein des arêtes avant : un plan par côté, entre le côté et l'avant
	for n2, c in sides:
		n = np.array([n2[0], n2[1], 1.3])
		n /= np.linalg.norm(n)
		# passe par le point du côté situé à BEVEL sous la face avant
		edge_pt = ctr + n2 * (c - GAP - n2 @ ctr)
		zf = min(float((fn @ pp - fn[0] * edge_pt[0] - fn[1] * edge_pt[1]) / fn[2]) for fn, pp in fronts)
		q = np.array([edge_pt[0], edge_pt[1], zf - (BEVEL * rng.uniform(0.6, 1.8) if rng.random() < 0.4 else 0.004)])
		hs.append([n[0], n[1], n[2], -float(n @ q)])
	# point intérieur : centre de Tchebychev (programme linéaire)
	from scipy.optimize import linprog
	A = np.array(hs, float)
	nrm = np.linalg.norm(A[:, :3], axis=1)
	res = linprog([0, 0, 0, -1], A_ub=np.hstack([A[:, :3], nrm[:, None]]), b_ub=-A[:, 3], bounds=[(None, None)] * 3 + [(0, None)])
	if not res.success or res.x[3] < 0.01:
		return None
	inner = res.x[:3]
	try:
		hi = HalfspaceIntersection(np.array(hs, float), inner)
	except Exception:
		return None
	hull = ConvexHull(hi.intersections)
	m = trimesh.Trimesh(hi.intersections, hull.simplices)
	m.fix_normals()
	return m


def main(out, w=12.0, h=11.0, seed=1):
	rng = np.random.default_rng(seed)
	parts = []
	y = -0.5
	bands = []
	while y < h:
		bh = rng.uniform(0.6, 3.4)
		bands.append((y, y + bh, rng.uniform(-0.12, 0.12)))
		y += bh
	# limites des bancs : droites y = y0 + t·x (inclinées), communes aux bancs voisins
	lims = [(bands[0][0], 0.0)] + [(b[1], b[2]) for b in bands]
	z_band = 0.0
	for k in range(len(bands)):
		(y0, t0), (y1, t1) = lims[k], lims[k + 1]
		z_band = rng.normal(0, 0.08) if rng.random() < 0.4 else 0.0
		x = -w / 2
		xs = [x]
		prev = globals().get("_prev_xs", [])
		while x < w / 2:
			x += rng.uniform(0.8, 3.6)
			near = [p for p in prev if abs(p - x) < 0.5]
			xs.append(near[0] if near and rng.random() < 0.5 and near[0] > xs[-1] + 0.4 else x)
		globals()["_prev_xs"] = xs
		slants = [rng.normal(0, 0.3) for _ in xs]
		for j in range(len(xs) - 1):
			bot = (np.array([t0, -1.0]), -y0)       # y >= y0 + t0·x  <=>  t0·x - y <= -y0
			top = (np.array([-t1, 1.0]), y1)         # y <= y1 + t1·x
			left = (np.array([-1.0, slants[j]]), -xs[j] + slants[j] * (y0 + y1) / 2)
			right = (np.array([1.0, -slants[j + 1]]), xs[j + 1] - slants[j + 1] * (y0 + y1) / 2)
			sides = [(s[0] / np.linalg.norm(s[0]), s[1] / np.linalg.norm(s[0])) for s in (bot, right, top, left)]
			cx, cy = (xs[j] + xs[j + 1]) / 2, (y0 + y1) / 2
			z0 = surf(cx, cy, seed) + z_band + (rng.normal(0, 0.09) if rng.random() < 0.4 else 0.0)
			# un bloc sur trois est fendu en deux par une fracture oblique
			if rng.random() < 0.33 and xs[j + 1] - xs[j] > 1.2:
				a = rng.uniform(0, math.pi)
				d = np.array([math.cos(a), math.sin(a)])
				halves = [sides + [(d, float(d @ [cx, cy]))], sides + [(-d, float(-d @ [cx, cy]))]]
				# trier les côtés par angle pour garder un polygone convexe ordonné
				for hv in halves:
					hv.sort(key=lambda s: math.atan2(s[0][1], s[0][0]))
				zs = [z0, z0 + (rng.normal(0, 0.07) if rng.random() < 0.5 else 0.0)]
				cells = list(zip(halves, zs))
			else:
				cells = [(sides, z0)]
			for sd, zz in cells:
				m = block(sd, zz, rng, seed)
				if m is not None:
					m.metadata["tint"] = rng.uniform(0, 1)
					parts.append(m)
	# détail : maillage fin, bosselé doucement le long des faces avant ; couleurs : arête, creux, nuance
	out_parts = []
	for m in parts:
		tint = m.metadata.get("tint", 0.5)
		m.update_faces(m.face_normals[:, 2] > -0.9)  # le dos est invisible
		m.remove_unreferenced_vertices()
		m = m.subdivide_to_size(max_edge=0.08, max_iter=10)
		v = m.vertices.copy()
		vn = m.vertex_normals
		front = np.clip(vn[:, 2] * 2 - 0.4, 0, 1)
		v += vn * ((vnoise3(v, 0.8, seed) * 0.05 + vnoise3(v, 2.5, seed + 3) * 0.02 + vnoise3(v, 7.0, seed + 1) * 0.005) * front)[:, None]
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
	print(len(parts), "blocs,", len(pan.faces), "triangles")


if __name__ == "__main__":
	a = sys.argv[1:]
	main(a[0], *(float(x) for x in a[1:3]), *(int(x) for x in a[3:4]))
