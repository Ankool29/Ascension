"""Bibliothèque de rochers de granit pour la falaise (façon Cairn : rochers modulaires assemblés).

Usage : python3 assets_src/make_rocks.py models/rocks
Chaque rocher : polyèdre taillé par des plans (faces planes, arêtes nettes, coins éclatés), maillé finement,
bosselé par un bruit doux le long des faces, rayé de quelques fissures, normales lissées sauf aux arêtes vives.
Le dos (z < 0) reste plat : il s'enfonce dans la paroi. Godot fabrique les niveaux de détail à l'import.
"""
import json
import math
import os
import sys

import numpy as np
import trimesh
from scipy.spatial import ConvexHull, HalfspaceIntersection

# nom, largeur, hauteur, profondeur, nombre de coupes, fissures
KINDS = [
	("bloc_a", 1.6, 1.2, 0.7, 14, 2),
	("bloc_b", 2.2, 1.0, 0.6, 16, 2),
	("bloc_c", 1.1, 1.4, 0.65, 12, 1),
	("dalle_a", 3.0, 2.0, 0.35, 12, 3),
	("dalle_b", 2.4, 1.4, 0.3, 10, 2),
	("ecaille_a", 1.0, 0.7, 0.22, 9, 0),
	("ecaille_b", 0.7, 0.9, 0.18, 8, 1),
	("pilier_a", 0.9, 2.6, 0.7, 14, 2),
	("toit_a", 2.0, 0.8, 1.1, 14, 1),
	("eclat_a", 0.5, 0.35, 0.25, 8, 0),
	("eclat_b", 0.35, 0.45, 0.22, 7, 0),
	("bloc_d", 1.8, 1.6, 0.9, 18, 3),
]


def vnoise3(p, freq, seed):
	"""Bruit de valeur 3D doux (interpolation trilinéaire lissée), p : (n, 3)."""
	q = p * freq + seed * 17.13
	i = np.floor(q).astype(np.int64)
	f = q - i
	f = f * f * (3 - 2 * f)

	def h(ix, iy, iz):
		n = (ix * 73856093) ^ (iy * 19349663) ^ (iz * 83492791) ^ (seed * 2654435761)
		n = (n ^ (n >> 13)) * 1274126177
		return ((n & 0xFFFF) / 65535.0) * 2 - 1

	out = 0
	for dx in (0, 1):
		for dy in (0, 1):
			for dz in (0, 1):
				w = (f[:, 0] if dx else 1 - f[:, 0]) * (f[:, 1] if dy else 1 - f[:, 1]) * (f[:, 2] if dz else 1 - f[:, 2])
				out = out + w * h(i[:, 0] + dx, i[:, 1] + dy, i[:, 2] + dz)
	return out


def make_rock(name, w, h, d, ncut, ncrack, rng, seed):
	# boîte (dos plat en z = 0, face avant en z = d) taillée par des plans qui éclatent les coins et les arêtes
	planes = [
		[-1, 0, 0, -w / 2], [1, 0, 0, -w / 2], [0, -1, 0, -h / 2], [0, 1, 0, -h / 2], [0, 0, -1, 0.0], [0, 0, 1, -d],
	]
	center = np.array([0, 0, d * 0.5])
	half = np.array([w / 2, h / 2, d / 2])
	for _ in range(ncut):
		n = rng.normal(size=3)
		n[2] = abs(n[2]) * 0.8 + 0.15  # vers l'avant : le dos reste plat
		n /= np.linalg.norm(n)
		support = np.abs(n * half).sum()
		off = support * rng.uniform(0.55, 0.92)
		planes.append([n[0], n[1], n[2], -(np.dot(n, center) + off)])
	for _ in range(ncut * 2):  # petits éclats : coupes presque tangentes qui cassent les arêtes
		n = rng.normal(size=3)
		n[2] = abs(n[2]) * 1.2 + 0.1
		n /= np.linalg.norm(n)
		support = np.abs(n * half).sum()
		planes.append([n[0], n[1], n[2], -(np.dot(n, center) + support * rng.uniform(0.86, 0.97))])
	hs = HalfspaceIntersection(np.array(planes, dtype=float), center)
	hull = ConvexHull(hs.intersections)
	mesh = trimesh.Trimesh(hs.intersections, hull.simplices)
	mesh.fix_normals()
	# normale de facette (avant maillage fin) pour bosseler le long des faces
	mesh = mesh.subdivide_to_size(max_edge=0.05, max_iter=12)
	v = mesh.vertices.copy()
	fn = mesh.vertex_normals.copy()
	scale = min(w, h)
	bump = vnoise3(v, 1.6 / scale, seed) * 0.045 * scale + vnoise3(v, 5.0, seed + 1) * 0.012 + vnoise3(v, 14.0, seed + 2) * 0.004
	back = np.clip(v[:, 2] / 0.05, 0, 1)  # le dos ne bouge pas
	v += fn * (bump * back)[:, None]
	# fissures : sillons étroits le long de quelques plans
	for _ in range(0):  # fissures : dessinées plus tard dans le shader (trop crénelées en géométrie)
		n = rng.normal(size=3)
		n[2] = 0.0
		n /= np.linalg.norm(n)
		c = rng.uniform(-0.3, 0.3, size=3) * np.array([w, h, 0])
		dist = (v - c) @ n
		depth = rng.uniform(0.02, 0.045)
		width = rng.uniform(0.012, 0.022)
		v -= fn * (depth * np.exp(-(dist / width) ** 2) * back)[:, None]
	mesh.vertices = v
	# creux : le sommet est en retrait de la moyenne de ses voisins (avant la séparation des arêtes)
	nb = mesh.vertex_neighbors
	avg = np.array([v[n].mean(0) if len(n) else v[i] for i, n in enumerate(nb)])
	cav_pos = {tuple(k): c for k, c in zip(np.round(v, 5), np.clip(((avg - v) * mesh.vertex_normals).sum(1) * 150, 0, 1))}
	# normales lissées, coupées aux arêtes vives (cel shading net sur les facettes)
	mesh = trimesh.graph.smooth_shade(mesh, angle=math.radians(32))
	# couleur de sommet : R = arête vive (encre), G = creux (ombre des fissures)
	vn = mesh.vertex_normals
	fnorm = mesh.face_normals
	sharp = np.zeros(len(mesh.vertices))
	pos = np.round(mesh.vertices, 5)
	_, inv = np.unique(pos, axis=0, return_inverse=True)
	inv = inv.reshape(-1)
	# écart entre la normale du sommet et celle des faces qui partagent la même position
	vf = mesh.vertex_faces
	for i in range(len(mesh.vertices)):
		fs = vf[i][vf[i] >= 0]
		sharp[i] = 1 - np.min(fnorm[fs] @ vn[i]) if len(fs) else 0
	best = np.zeros(inv.max() + 1)
	np.maximum.at(best, inv, sharp)
	sharp = np.clip(best[inv] * 6, 0, 1)
	cav = np.array([cav_pos.get(tuple(k), 0.0) for k in pos])
	col = np.stack([sharp, cav, np.zeros_like(sharp), np.ones_like(sharp)], 1)
	mesh.visual = trimesh.visual.ColorVisuals(mesh, vertex_colors=(col * 255).astype(np.uint8))
	return mesh


def main(out):
	os.makedirs(out, exist_ok=True)
	info = {}
	for k, (name, w, h, d, ncut, ncrack) in enumerate(KINDS):
		rng = np.random.default_rng(100 + k)
		m = make_rock(name, w, h, d, ncut, ncrack, rng, k + 3)
		m.export(os.path.join(out, name + ".glb"))
		info[name] = {"size": [w, h, d], "tris": int(len(m.faces))}
		print(name, len(m.faces), "triangles")
	json.dump(info, open(os.path.join(out, "rocks.json"), "w"), indent=1)


if __name__ == "__main__":
	main(sys.argv[1])
