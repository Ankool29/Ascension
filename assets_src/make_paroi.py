"""Paroi composée comme par un ouvreur de voies (étape 19) : grandes formes, voies, rochers imbriqués, prises sculptées.

Tout est solide : des rochers convexes réunis par une union exacte (manifold3d), donc une seule surface fermée, sans
trou, aux arêtes nettes. Les prises sont ajoutées (ou creusées) sur cette surface, à taille de main, avec leur type.
Repère : x à droite, y en haut, z vers le grimpeur.

Usage : python3 assets_src/make_paroi.py sortie.bin   (maquette 19a : pan de 12 x 15 m)
Dépendances : numpy, scipy, manifold3d.
"""
import math
import os
import subprocess
import sys

import manifold3d as mf
import numpy as np
from scipy.ndimage import gaussian_filter, map_coordinates

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from make_cliff import v_arr, v_float, v_packed, write  # noqa: E402
from make_rocks import vnoise3  # noqa: E402

M = mf.Manifold
SHARP = math.radians(26)   # arête encrée à partir de cet angle
TYPES = ["bac", "rebord", "reglette", "ecaille", "fissure", "trou", "pincee"]


# --- Solides ---

def rot(rx, ry, rz):
	"""Rotation (degrés) : autour de z, puis x, puis y."""
	a, b, c = (math.radians(t) for t in (rx, ry, rz))
	Rx = np.array([[1, 0, 0], [0, math.cos(a), -math.sin(a)], [0, math.sin(a), math.cos(a)]])
	Ry = np.array([[math.cos(b), 0, math.sin(b)], [0, 1, 0], [-math.sin(b), 0, math.cos(b)]])
	Rz = np.array([[math.cos(c), -math.sin(c), 0], [math.sin(c), math.cos(c), 0], [0, 0, 1]])
	return Ry @ Rx @ Rz


def place(m, R, c):
	return m.transform(np.hstack([R, np.asarray(c, float)[:, None]]))


def rock(size, R, c, rng, cuts=5, bite=(0.62, 0.95)):
	"""Bloc taillé : boîte dont des plans obliques enlèvent coins et arêtes (surtout du côté visible)."""
	m = M.cube(list(size), True)
	h = np.array(size) / 2
	for _ in range(cuts):
		n = rng.normal(size=3)
		n[2] = abs(n[2]) * 0.7 + 0.1
		n /= np.linalg.norm(n)
		m = m.trim_by_plane((-n).tolist(), -float(np.abs(n * h).sum() * rng.uniform(*bite)))
	return place(m, R, c)


def tris_of(m):
	me = m.to_mesh()
	return np.asarray(me.vert_properties)[:, :3].astype(np.float32), np.asarray(me.tri_verts).astype(np.int64), me


class Field:
	"""Carte de hauteur d'un solide (roche la plus avancée), pour y poser rochers et prises."""
	def __init__(self, m, x0, x1, y0, y1, st):
		v, f, _ = tris_of(m)
		exe = "/tmp/raster"
		if not os.path.exists(exe):
			subprocess.check_call(["gcc", "-O3", "-march=native", "-o", exe, os.path.join(HERE, "raster.c"), "-lm"])
		v[f].astype(np.float32).tofile("/tmp/f_tris.bin")
		self.x0, self.y0, self.st = x0, y0, st
		self.w, self.h = int((x1 - x0) / st) + 1, int((y1 - y0) / st) + 1
		subprocess.check_call([exe, "/tmp/f_tris.bin", str(x0), str(y0), str(st), str(self.w), str(self.h), "/tmp/f_h.bin"])
		self.z = np.fromfile("/tmp/f_h.bin", np.float32).reshape(self.h, self.w)
		self.soft = gaussian_filter(self.z, 0.12 / st)

	def at(self, x, y, soft=False):
		return map_coordinates(self.soft if soft else self.z, [np.atleast_1d((np.asarray(y) - self.y0) / self.st),
				np.atleast_1d((np.asarray(x) - self.x0) / self.st)], order=1, mode="nearest")

	def frame(self, x, y):
		"""Repère de la roche : u à droite, v vers le haut le long de la paroi, n vers le grimpeur."""
		e = 0.12
		dx = float((self.at(x + e, y, True) - self.at(x - e, y, True))[0]) / (2 * e)
		dy = float((self.at(x, y + e, True) - self.at(x, y - e, True))[0]) / (2 * e)
		n = np.array([-np.clip(dx, -1.2, 1.2), -np.clip(dy, -0.8, 0.8), 1.0])
		n /= np.linalg.norm(n)
		v = np.array([0, 1.0, 0]) - n * n[1]
		v /= np.linalg.norm(v)
		return np.stack([np.cross(v, n), v, n], 1)


# --- Prises : [ajouts], [creux] dans le repère (u, v, n) de la roche ---

def hull(p):
	return M.hull_points(np.asarray(p, float))


def edge(w, rng, slope=0.12):
	"""Ligne brisée d'un bord de rupture : points (u, v), un peu en pente, jamais droite."""
	u = np.array([-0.5, rng.uniform(-0.36, -0.2), rng.uniform(-0.12, 0.05), rng.uniform(0.15, 0.32), 0.5]) * w
	t = rng.uniform(-slope, slope)
	return [(a, a * t - 0.35 * w * abs(a / w) ** 3 * rng.uniform(0.2, 1.4) + rng.uniform(-0.01, 0.01)) for a in u]


def flake(w, h, d, rng):
	"""Pan de roche resté en avant : on tient son bord du haut, il se fond dans la paroi vers le bas."""
	e, side = edge(w, rng), rng.uniform(-0.25, 0.25) * w
	p = [(u, v, d * k) for (u, v), k in zip(e, (0.1, 0.8, 1.0, 0.85, 0.05))]
	p += [(u * 1.05, v - 0.01, -0.12) for u, v in e]
	p += [(e[1][0] * 0.8 + side, -h * 0.5, d * 0.6), (e[3][0] * 0.7 + side, -h * 0.35, d * 0.7), (-w * 0.38 + side * 0.6, -h * 0.55, -0.02),
			(-w * 0.12 + side, -h, -0.02), (w * 0.2 + side, -h * 0.9, -0.02), (w * 0.42 + side * 0.5, -h * 0.45, -0.02),
			(side, -h, -0.12)]
	return hull(p)


def scoop(w, h, d, rng):
	"""Pan de roche parti : il laisse une marche sur laquelle on tient, le creux s'efface vers le haut."""
	e, side = edge(w, rng), rng.uniform(-0.25, 0.25) * w
	p = [(u, v, -d * k) for (u, v), k in zip(e, (0.05, 0.85, 1.0, 0.8, 0.1))]
	p += [(u * 1.04, v - 0.004, 0.25) for u, v in e]
	for u, v in ((-0.42, 0.45), (-0.2, 0.85), (0.12, 1.0), (0.4, 0.55)):
		p += [(u * w + side * v, v * h, 0.0), (u * w + side * v, v * h, 0.25)]
	return hull(p)


def hold(kind, rng):
	r = rng.uniform
	if kind == "bac":  # gros pan en avant et cassure derrière : on y passe toute la main
		w = r(0.5, 0.9)
		return [flake(w, r(0.5, 0.9), 0.1, rng)], [scoop(w * 0.8, r(0.2, 0.4), 0.05, rng)]
	if kind in ("rebord", "reglette"):  # même forme, en relief ou en creux, plus ou moins profonde
		d = r(0.05, 0.07) if kind == "rebord" else r(0.028, 0.036)
		w, h = (r(0.5, 1.2), r(0.4, 1.0)) if kind == "rebord" else (r(0.3, 0.75), r(0.25, 0.7))
		return ([flake(w, h, d, rng)], []) if rng.random() < 0.45 else ([], [scoop(w, h, d, rng)])
	if kind == "ecaille":  # plaque à moitié décollée : on tient le haut et un côté, une fente la sépare de la roche
		w, h, s = r(0.45, 0.75), r(0.6, 1.1), rng.choice([-1, 1])
		pl = flake(w, h, 0.085, rng)
		gap = hull([(u, v, n) for u in (-w * 0.3 * s, w * 0.7 * s) for v, n in ((0.12, -0.01), (0.12, 0.028))]
				+ [(w * 0.55 * s, -h * 0.5, -0.005), (w * 0.6 * s, -h * 0.5, 0.02), (-w * 0.1 * s, -0.16, 0.0)])
		return [pl], [gap]
	if kind == "trou":  # poche irrégulière, ouverte vers le haut
		a, b = r(0.07, 0.1), r(0.045, 0.06)
		p = []
		for t in np.linspace(0, 2 * math.pi, 7, endpoint=False) + r(0, 1):
			k = r(0.8, 1.15)
			p += [(a * k * math.cos(t), b * k * math.sin(t), 0.12), (a * 0.7 * k * math.cos(t), b * 0.7 * k * math.sin(t) - 0.03, -0.09)]
		return [], [hull(p)]
	if kind == "pincee":  # nervure verticale qui se fond en haut et en bas
		h, w = r(0.6, 1.0), r(0.05, 0.07)
		return [hull([(-w * 0.5, 0.05, 0.06), (w * 0.4, 0.08, 0.055), (-w * 0.4, -0.12, 0.065), (w * 0.5, -0.1, 0.06),
				(r(-0.05, 0.05), h * 0.5, -0.01), (r(-0.05, 0.05), -h * 0.5, -0.01), (-w * 1.3, 0.1, -0.05), (w * 1.3, 0.1, -0.05),
				(-w * 1.3, -0.15, -0.05), (w * 1.3, -0.15, -0.05)])], []
	raise ValueError(kind)


def crack(pts, field, w, deep):
	"""Fissure : coins enfoncés bout à bout le long d'une ligne (x, y), largeur w, profondeur deep."""
	out = []
	for (xa, ya, ka), (xb, yb, kb) in zip(pts[:-1], pts[1:]):
		d = np.array([xb - xa, yb - ya, 0.0])
		d /= np.linalg.norm(d)
		p = []
		for x, y, k in ((xa - d[0] * 0.02, ya - d[1] * 0.02, ka), (xb + d[0] * 0.02, yb + d[1] * 0.02, kb)):
			F = field.frame(x, y)
			n = F[:, 2]
			s = np.cross(n, d)
			s /= np.linalg.norm(s)
			c = np.array([x, y, float(field.at(x, y, True)[0])])
			p += [c + s * w * k / 2 + n * 0.12, c - s * w * k / 2 + n * 0.12, c + s * w * k * 0.32 - n * deep * k,
					c - s * w * k * 0.32 - n * deep * k]
		out.append(hull(p))
	return out


# --- Maillage pour le jeu ---

def export(m, hold_ids, tints, field, path, holds):
	v, f, me = tris_of(m)
	src = np.zeros(len(f), np.int64)
	ri = np.asarray(me.run_index) // 3
	for k, oid in enumerate(me.run_original_id):
		src[ri[k]:ri[k + 1]] = oid
	p = v[f].astype(np.float64)
	fn = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
	area = np.linalg.norm(fn, axis=1)
	ok = (area > 1e-9) & (p[:, :, 2].min(1) > field.z.min() - 0.6)  # dos du solide : jamais vu
	fnu = fn / np.maximum(area, 1e-12)[:, None]
	# arêtes vives : angle entre les deux faces qui se touchent ; en creux, trait plus épais
	e = np.stack([f[:, [1, 2]], f[:, [2, 0]], f[:, [0, 1]]], 1).reshape(-1, 2)
	key = np.sort(e, 1) @ np.array([len(v) + 1, 1])
	o = np.argsort(key, kind="stable")
	same = key[o][1:] == key[o][:-1]
	a, b = o[:-1][same], o[1:][same]
	fa, fb = a // 3, b // 3
	ang = np.arccos(np.clip((fnu[fa] * fnu[fb]).sum(1), -1, 1))
	conc = ((v[f[fb, b % 3]] - v[f[fa, a % 3]]) * fnu[fa]).sum(1) > 0
	wgt = np.where(ang > SHARP, np.clip((ang - SHARP) / 0.7, 0.35, 1.0) * np.where(conc, 1.5, 1.0), 0.0)
	# traits d'encre : un ruban par arête vive, plus fin à ses bouts libres (le shader le tourne vers la caméra)
	sel = (wgt > 0) & ok[fa] & ok[fb]
	seg, sw = e[a[sel]], wgt[sel]
	deg = np.bincount(seg.reshape(-1), minlength=len(v))
	mean = np.bincount(seg.reshape(-1), np.repeat(sw, 2), len(v)) / np.maximum(deg, 1)
	vw = np.where(deg > 1, mean, 0.1)
	d = v[seg[:, 1]] - v[seg[:, 0]]
	d = d / np.maximum(np.linalg.norm(d, axis=1), 1e-9)[:, None]
	lp = np.repeat(v[seg.reshape(-1)], 2, 0)
	ld = np.repeat(d, 4, 0)
	lw = np.repeat(vw[seg.reshape(-1)], 2) * np.tile([1.0, -1.0], len(seg) * 2)
	li = (np.arange(len(seg))[:, None] * 4 + np.array([0, 1, 2, 1, 3, 2])).reshape(-1)
	# normales lissées entre faces peu inclinées l'une sur l'autre
	corner = f.reshape(-1)
	cf = np.repeat(np.arange(len(f)), 3)
	o = np.argsort(corner, kind="stable")
	st = np.searchsorted(corner[o], np.arange(len(v) + 1))
	cn = np.zeros((len(corner), 3))
	size = st[1:] - st[:-1]
	for s in np.unique(size):
		if s == 0:
			continue
		g = o[st[:-1][size == s][:, None] + np.arange(s)]
		n = fnu[cf[g]]
		near = np.einsum("aik,ajk->aij", n, n) > math.cos(SHARP)
		cn[g] = np.einsum("aij,ajk->aik", near * area[cf[g]][:, None, :], n)
	cn /= np.maximum(np.linalg.norm(cn, axis=1), 1e-12)[:, None]
	# creux (ombre douce) : la roche est en retrait de ce qui l'entoure
	occ = np.clip((gaussian_filter(field.z, 0.18 / field.st) - field.z) * 3.0, 0, 1) * 0.5 \
			+ np.clip((gaussian_filter(field.z, 0.7 / field.st) - field.z) * 1.1, 0, 1) * 0.5
	gx = np.clip((v[:, 0] - field.x0) / field.st, 0, field.w - 1)
	gy = np.clip((v[:, 1] - field.y0) / field.st, 0, field.h - 1)
	ao = map_coordinates(occ, [gy, gx], order=1)
	keep = np.repeat(ok, 3)
	col = np.zeros((len(corner), 4))
	col[:, 0] = ao[corner]
	col[:, 1] = np.repeat(np.isin(src, list(hold_ids)), 3)
	col[:, 2] = np.repeat([tints.get(i, 0.5) for i in src], 3)
	col[:, 3] = 1
	rows = np.hstack([v[corner], np.round(cn, 3), np.round(col, 2)])[keep].astype(np.float32)
	uq, inv = np.unique(rows, axis=0, return_inverse=True)
	idx = inv.reshape(-1, 3)[:, ::-1]
	print(len(idx), "triangles,", len(uq), "sommets,", len(seg), "traits")
	write(path, v_arr([v_packed(36, uq[:, :3]), v_packed(36, uq[:, 3:6]), v_packed(37, uq[:, 6:10]), v_packed(30, idx.astype(np.int32).reshape(-1)),
			v_packed(36, np.array([h[1] for h in holds], np.float32)), v_packed(36, np.array([h[2] for h in holds], np.float32)),
			v_packed(30, np.array([TYPES.index(h[0]) for h in holds], np.int32)), v_packed(36, lp.astype(np.float32)),
			v_packed(32, np.hstack([ld, lw[:, None]]).astype(np.float32).reshape(-1)), v_packed(30, li.astype(np.int32))]))


# --- Maquette ---

def warp(p):
	"""Déforme toute la roche d'un bloc : plus une seule ligne droite, aucune couture."""
	q = np.array(p, float)
	d = np.zeros_like(q)
	d[:, 0] = vnoise3(q, 0.22, 3) * 0.35 + vnoise3(q, 1.1, 4) * 0.035
	d[:, 1] = vnoise3(q, 0.22, 5) * 0.3 + vnoise3(q, 1.1, 6) * 0.035
	d[:, 2] = vnoise3(q, 0.22, 7) * 0.4 + vnoise3(q, 1.0, 8) * 0.045 + vnoise3(q, 2.6, 9) * 0.012
	return q + d


def wobble(p):
	"""Tremblé fin, prises comprises : les bords ne sont plus tirés à la règle."""
	q = np.array(p, float)
	d = np.stack([vnoise3(q, 1.6, 21) * 0.03 + vnoise3(q, 4.5, 22) * 0.012, vnoise3(q, 1.6, 23) * 0.03 + vnoise3(q, 4.5, 24) * 0.012,
			vnoise3(q, 1.3, 25) * 0.02], 1)
	return q + d


def readable(f, kind, c):
	"""La prise a-t-elle un vrai bord sous les doigts : la roche recule d'au moins 1,5 cm au-dessus, à côté ou dedans."""
	g = np.arange(-0.14, 0.141, 0.02)
	x, y = np.meshgrid(c[0] + g, c[1] + g)
	z = f.at(x.ravel(), y.ravel()).reshape(x.shape)
	up = (z[:-2] - z[2:]).max()
	side = np.abs(z[:, 2:] - z[:, :-2]).max()
	return max(up, side if kind in ("fissure", "pincee", "trou") else 0.0) > 0.015


def maquette(path, seed=4):
	rng = np.random.default_rng(seed)
	r = rng.uniform
	tint, solids = {}, []

	def add(m, t=None):
		m = m.as_original()
		tint[m.original_id()] = 0.5 if t is None else t
		solids.append(m)

	# 1) grandes formes : pilier à gauche, dièdre, dalle couchée au centre, contrefort et vire à droite, toit, headwall
	add(place(M.cube([22, 24, 4], True), rot(-3, 0, 0), (0, 7.5, -2.3)))
	add(rock((5.2, 22, 4.4), rot(-2, 24, 3), (-5.0, 6.5, -0.9), rng, 8, (0.66, 0.9)))
	add(rock((2.3, 12.0, 2.2), rot(-4, 34, -5), (-3.9, 2.6, 0.35), rng, 9, (0.66, 0.9)), 0.6)
	add(rock((5.0, 9.5, 2.0), rot(-13, -5, 4), (0.6, 3.4, -0.55), rng, 7, (0.72, 0.92)), 0.45)
	add(rock((4.6, 7.0, 3.0), rot(-6, -22, -4), (4.6, 1.9, -0.1), rng, 9, (0.66, 0.9)), 0.55)
	add(rock((6.4, 5.6, 3.4), rot(5, -9, 9), (3.6, 11.6, -0.4), rng, 10, (0.68, 0.9)), 0.5)
	add(rock((3.4, 5.0, 2.6), rot(2, 14, -6), (-0.5, 13.6, -0.6), rng, 8, (0.68, 0.9)), 0.4)
	macro = Field(M.batch_boolean(solids, mf.OpType.Add), -6.5, 6.5, -0.5, 15.5, 0.05)

	# 2) rochers : dalles qui s'écaillent dans le sens de la grande forme, amas dans les creux, sous le toit, sur la vire
	def rocks(n, cx, cy, sx, sy, scale, out, tilt=7.0):
		for _ in range(n):
			x, y = rng.normal(cx, sx), rng.normal(cy, sy)
			if abs(x) > 6.2 or y < -0.3 or y > 15.3:
				continue
			k = scale * math.exp(rng.normal(0, 0.45))
			s = (k * r(0.7, 1.3), k * r(0.8, 2.0), k * r(0.5, 0.8))
			F = macro.frame(x, y)
			R = F @ rot(rng.normal(0, tilt), rng.normal(0, tilt), rng.normal(9, 9))  # fractures penchées d'un même côté
			z = float(macro.at(x, y, True)[0])
			c = np.array([x, y, z]) - F[:, 2] * (s[2] * 0.5 - k * r(*out))
			add(rock(s, R, c, rng, rng.integers(3, 7)), r(0.25, 0.75))
	rocks(26, 0, 8, 4.5, 5, 2.4, (0.02, 0.12), 8)      # grandes dalles
	rocks(16, -2.2, 6, 0.5, 5, 0.75, (0.05, 0.2))      # fond du dièdre
	rocks(14, 3.4, 8.3, 1.8, 0.5, 0.7, (0.02, 0.2))    # sous le toit
	rocks(12, 4.3, 5.4, 1.2, 0.3, 0.5, (0.05, 0.3), 14)  # éboulis de la vire
	rocks(10, -4.2, 9, 0.9, 0.5, 0.6, (0.05, 0.25), 12)  # tête du pilier
	rocks(14, 0, 0.1, 3.5, 0.25, 0.7, (0.05, 0.3), 14)   # pied
	rocks(10, 0.5, 13, 3.5, 1.2, 1.0, (0.02, 0.14))
	body = M.batch_boolean(solids, mf.OpType.Add).refine_to_length(0.3).warp_batch(warp)
	f1 = Field(body, -6.5, 6.5, -0.5, 15.5, 0.02)

	# 3) voies : lignes (x, y) et styles ; les mains alternent autour de la ligne
	plan = []
	A = [(-2.3, 0.6), (-2.35, 4), (-2.0, 8), (-2.4, 11), (-1.8, 15)]        # le dièdre et sa fissure
	B = [(1.0, 0.6), (0.4, 3), (1.4, 5.5), (2.2, 8), (3.2, 9.6), (3.0, 12), (2.2, 15)]  # la dalle, puis le toit
	styles = {"A": ["ecaille", "rebord", "pincee", "reglette", "rebord", "trou"], "B": ["reglette", "trou", "rebord", "reglette", "pincee", "ecaille"]}
	for name, line in (("A", A), ("B", B)):
		ys = np.array([q[1] for q in line])
		xs = np.array([q[0] for q in line])
		y, k = 0.9, 0
		while y < 14.7:
			side = 1 if k % 2 else -1
			x = float(np.interp(y, ys, xs)) + side * r(0.16, 0.34)
			kind = styles[name][k % 6]
			if k % 7 == 6 or (name == "B" and 8.6 < y < 9.8):
				kind = "bac"  # repos, et de quoi passer le toit
			plan.append((kind, x, y))
			if k % 2 == 0:  # petit appui de pied décalé
				plan.append(("reglette", x + side * r(0.25, 0.4), y - r(0.1, 0.3)))
			y += r(0.36, 0.52)
			k += 1
	for _ in range(14):  # quelques prises isolées, hors des voies
		plan.append((str(rng.choice(["reglette", "rebord", "trou", "ecaille"])), r(-5.8, 5.8), r(0.6, 14.6)))
	adds, subs, holds, ids = [], [], [], set()
	taken = []
	for kind, x, y in plan:
		if any(math.hypot(x - a, y - b) < 0.3 for a, b in taken):
			continue
		# on cherche tout près un endroit assez plan pour que la prise se voie entière
		best = min(((x + dx, y + dy) for dx in (-0.12, 0, 0.12) for dy in (-0.12, 0, 0.12)), key=lambda q: float(
				np.ptp(f1.at(np.array([q[0] - 0.14, q[0], q[0] + 0.14, q[0], q[0]]), np.array([q[1], q[1] - 0.12, q[1], q[1] + 0.06, q[1]])))))
		x, y = best
		taken.append((x, y))
		F = f1.frame(x, y) @ rot(0, 0, float(np.clip(rng.normal(0, 9), -18, 18)))
		c = np.array([x, y, float(f1.at(x, y)[0])])
		plus, minus = hold(kind, rng)
		for group, dest in ((plus, adds), (minus, subs)):
			for m in group:
				m = place(m, F, c).as_original()
				ids.add(m.original_id())
				dest.append(m)
		holds.append((kind, c, F[:, 2]))
	for kind, c, n in holds:  # une fois sur trois, une fissure fine prolonge la prise dans le sens de la fracture
		if rng.random() < 0.35:
			a, l = math.radians(rng.choice([80, -95, 10, 170]) + r(-12, 12)), r(0.5, 1.4)
			subs += crack([(c[0] + math.cos(a) * l * t + r(-0.03, 0.03), c[1] + math.sin(a) * l * t + r(-0.03, 0.03), 1 - 0.85 * t)
					for t in (0, 0.3, 0.65, 1)], f1, 0.018, 0.04)
	for _ in range(26):  # grandes cassures peu profondes, par groupes : la roche a son rythme, pas les prises seules
		x, y = [(-4, 4), (-0.4, 9.5), (3.5, 11.5), (4.2, 3.5), (0.8, 5)][rng.integers(5)] + rng.normal(0, (1.0, 1.6))
		if abs(x) < 5.9 and 0.6 < y < 14.4 and not any(math.hypot(x - a, y - b) < 0.45 for a, b in taken):
			F = f1.frame(x, y) @ rot(0, 0, float(rng.choice([0, 0, 75, -100]) + rng.normal(5, 10)))
			subs.append(place(scoop(r(0.7, 2.2), r(0.6, 1.8), r(0.03, 0.07), rng), F, (x, y, float(f1.at(x, y)[0]))))
	for y in np.arange(1.3, 8.4, 0.9):  # coincements dans la fissure du dièdre
		x = float(np.interp(y, [q[1] for q in A], [q[0] for q in A])) + 0.05 * math.sin(y * 3)
		holds.append(("fissure", np.array([x, y, float(f1.at(x, y)[0])]), f1.frame(x, y)[:, 2]))
	# fissures : celle du dièdre (à main), deux fines qui courent dans la dalle et le headwall
	cr = [(float(np.interp(y, [q[1] for q in A], [q[0] for q in A])) + 0.05 * math.sin(y * 3), y, 0.6 + 0.4 * math.sin(y * 1.3) ** 2) for y in np.arange(1.0, 8.6, 0.35)]
	subs += crack(cr, f1, 0.055, 0.16)
	subs += crack([(-0.6 + 0.16 * y + 0.06 * math.sin(4 * y), y, 1 - 0.8 * abs(y - 4.4) / 2.6) for y in np.arange(1.9, 7.0, 0.3)], f1, 0.02, 0.05)
	subs += crack([(1.2 - 0.3 * (y - 10) + 0.05 * math.sin(5 * y), y, 1 - 0.8 * abs(y - 12.4) / 2.4) for y in np.arange(10.1, 14.8, 0.3)], f1, 0.022, 0.06)
	# 4) usure : éclats arrachés sur les arêtes saillantes
	jut = f1.z - f1.soft
	ys, xs = np.where(jut > 0.12)
	for q in rng.choice(len(ys), 90, replace=False):
		x, y = f1.x0 + xs[q] * f1.st, f1.y0 + ys[q] * f1.st
		if any(math.hypot(x - a, y - b) < 0.3 for a, b in taken):
			continue
		s = r(0.05, 0.2)
		subs.append(rock((s, s * r(0.5, 2), s), rot(r(0, 360), r(0, 360), r(0, 360)), (x, y, f1.z[ys[q], xs[q]] + s * 0.18), rng, 6))
	m = body + M.batch_boolean(adds, mf.OpType.Add)
	m = (m - M.batch_boolean(subs, mf.OpType.Add)).simplify(0.002).refine_to_length(0.16).warp_batch(wobble).simplify(0.0025)
	holds = [(k, wobble(c[None])[0], n) for k, c, n in holds]
	parts = sorted(m.decompose(), key=lambda q: -q.volume())  # miettes flottantes
	m = parts[0]
	final = Field(m, -6.5, 6.5, -0.5, 15.5, 0.02)
	kinds = {k: sum(h[0] == k for h in holds) for k in TYPES}
	print(len(solids), "rochers,", len(holds), "prises", kinds, "miettes", len(parts) - 1, "trous", int((final.z < -1e8).sum()))
	bad = [h[0] for h in holds if not readable(final, h[0], h[1])]
	print("prises lisibles :", len(holds) - len(bad), "/", len(holds), bad)
	for name, line in (("A", A), ("B", B)):  # du sol au sommet, jamais plus d'une allonge sans prise à moins de 80 cm de la ligne
		hy = sorted(h[1][1] for h in holds if abs(h[1][0] - np.interp(h[1][1], [q[1] for q in line], [q[0] for q in line])) < 0.8)
		print("voie", name, ":", len(hy), "prises, plus grand écart %.2f m" % max(np.diff([0.3] + hy + [15.0])))
	export(m, ids, tint, final, path, holds)


if __name__ == "__main__":
	maquette(sys.argv[1])
