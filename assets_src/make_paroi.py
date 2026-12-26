"""Falaise du jeu, composée comme par un ouvreur de voies (étape 19) : grandes formes, voies, rochers imbriqués, prises.

Tout est solide : des rochers convexes réunis par une union exacte (manifold3d), donc une seule surface fermée, sans
trou, aux arêtes nettes. Elle est posée sur la roche lisse du jeu (Wall.base_depth, exportée par assets_src/export_base.gd
dans /tmp/base.bin). Les prises sont ajoutées ou creusées sur cette surface, à taille de main, avec leur type.
Repère : x à droite, y en haut, z vers le grimpeur. Écrit :
- rock/paroi_mesh.bin : tuiles de 6 m, fines de près et allégées au loin, avec leurs traits d'encre ;
- rock/paroi_jeu.bin : carte de hauteur 2,5 cm (|x| <= 30 m) et prises (position, type, friable).

Usage : godot --headless --path . -s res://assets_src/export_base.gd ; python3 assets_src/make_paroi.py
Dépendances : numpy, scipy, trimesh, manifold3d.
"""
import gzip
import math
import os
import struct
import subprocess

import manifold3d as mf
import numpy as np
import trimesh
from scipy.ndimage import gaussian_filter, map_coordinates
from scipy.spatial import cKDTree

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

M = mf.Manifold
SHARP = math.radians(26)   # arête encrée à partir de cet angle
TYPES = ["bac", "rebord", "reglette", "ecaille", "fissure", "trou", "pincee"]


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
	"""Bloc taillé : pavé aux faces obliques (les joints du granit ne sont pas à angle droit), dont des plans enlèvent
	coins et arêtes, puis des petits plans presque tangents qui cassent ce qui reste d'arêtes droites."""
	g = lambda s: float(np.clip(rng.normal(0, s), -1.6 * s, 1.6 * s))
	S = np.array([[1, g(0.28), g(0.35)], [g(0.22), 1, g(0.35)], [g(0.1), g(0.1), 1]])
	m = M.cube(list(size), True).transform(np.hstack([S, np.zeros((3, 1))]))
	h = np.array(size) / 2
	sup = lambda n: float(np.abs(S.T @ n * h).sum())
	for k in range(cuts + 5):
		n = rng.normal(size=3)
		n[2] = abs(n[2]) * 0.7 + 0.1
		n /= np.linalg.norm(n)
		m = m.trim_by_plane((-n).tolist(), -sup(n) * (rng.uniform(*bite) if k < cuts else rng.uniform(0.78, 0.92)))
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
		inner = np.arange(self.h) * st + y0
		self.holes = int((self.z[(inner > 0) & (inner < 29.9)] < -1e8).sum())
		if (self.z < -1e8).any():  # hors de la roche (au-dessus du sommet) : prolonge la ligne d'en dessous
			for j in range(1, self.h):
				self.z[j] = np.where(self.z[j] < -1e8, self.z[j - 1], self.z[j])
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
		w, h = (r(0.4, 0.95), r(0.35, 0.8)) if kind == "rebord" else (r(0.26, 0.55), r(0.22, 0.5))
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
	if kind == "pincee":  # côte arrondie à saisir entre le pouce et les doigts : la roche est partie des deux côtés
		h, w = r(0.45, 0.7), r(0.055, 0.075)
		cut = []
		for sd in (-1, 1):
			a, b = r(0.16, 0.3), r(-0.1, 0.1)
			cut.append(hull([(sd * w * 0.5, h * 0.3, -0.045), (sd * w * 0.5, -h * 0.3, -0.045), (sd * w * 0.75, h * 0.32, 0.2), (sd * w * 0.75, -h * 0.32, 0.2),
					(sd * (w + a), b + h * 0.2, 0.0), (sd * (w + a), b - h * 0.15, 0.0), (sd * (w + a), b, 0.2), (sd * w * 0.9, h * 0.55, 0.0),
					(sd * w * 1.2, -h * 0.6, 0.0), (sd * w, h * 0.55, 0.2), (sd * w * 1.2, -h * 0.6, 0.2)]))
		return [], cut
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

TILE = 6.0
LOD_RANGE = 18.0  # au-delà, la tuile allégée


def export(m, coarse, hold_ids, tints, field, base, path):
	v, f, me = tris_of(m)
	src = np.zeros(len(f), np.int64)
	ri = np.asarray(me.run_index) // 3
	for k, oid in enumerate(me.run_original_id):
		src[ri[k]:ri[k + 1]] = oid
	p = v[f].astype(np.float64)
	fn = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
	area = np.linalg.norm(fn, axis=1)
	mid = p.mean(1)
	ok = (area > 1e-9) & (mid[:, 2] - base(mid[:, 0], mid[:, 1]) > -2.6) & (np.abs(mid[:, 0]) < X_EDGE - 0.05)  # dos et bouts du solide : jamais vus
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
	col = np.zeros((len(corner), 4))
	col[:, 0] = ao[corner]
	col[:, 1] = np.repeat(np.isin(src, list(hold_ids)), 3)
	col[:, 2] = np.repeat([tints.get(i, 0.5) for i in src], 3)
	col[:, 3] = 1
	pos = v[corner].reshape(-1, 3, 3)
	cn = cn.reshape(-1, 3, 3)
	col = (np.clip(col, 0, 1) * 255).round().astype(np.uint8).reshape(-1, 3, 4)
	smid = (v[seg[:, 0]] + v[seg[:, 1]]) / 2
	key = lambda q: np.floor((q[:, 0] + X_EDGE) / TILE).astype(int) * 100 + np.floor((q[:, 1] + 2) / TILE).astype(int)
	kt, ks = np.where(ok, key(mid), -1), key(smid)
	cv, cf_, _ = tris_of(coarse)
	cm = cv[cf_].mean(1)
	cn_z = np.cross(cv[cf_[:, 1]] - cv[cf_[:, 0]], cv[cf_[:, 2]] - cv[cf_[:, 0]])
	kc = np.where((cm[:, 2] - base(cm[:, 0], cm[:, 1]) > -2.6) & (np.abs(cm[:, 0]) < X_EDGE - 0.05) & (np.abs(cn_z).sum(1) > 1e-10), key(cm), -1)
	tiles, count = [], [0, 0, 0]

	def pack(P, N, C, I, S, o):
		"""Une tuile : roche (sommets, normales, couleurs, indices) et ses traits S (sommets, direction et épaisseur)."""
		lp = np.repeat(v[seg[S].reshape(-1)], 2, 0) - o
		lw = np.repeat(vw[seg[S].reshape(-1)], 2) * np.tile([1.0, -1.0], len(S) * 2)
		ld = np.hstack([np.repeat(d[S], 4, 0), lw[:, None]]).astype(np.float16)
		li = (np.arange(len(S))[:, None] * 4 + np.array([0, 1, 2, 1, 3, 2])).reshape(-1)
		return v_arr([v_packed(36, P.astype(np.float32)), v_packed(36, N.astype(np.float32)), v_packed(29, C.reshape(-1)),
				v_packed(30, I[:, ::-1].astype(np.int32).reshape(-1)), v_packed(36, lp.astype(np.float32)), v_packed(29, ld.view(np.uint8).reshape(-1)),
				v_packed(30, li.astype(np.int32))])

	for k in np.unique(kt[kt >= 0]):
		o = np.array([-X_EDGE + (k // 100 + 0.5) * TILE, -2 + (k % 100 + 0.5) * TILE, 0.0], np.float32)
		T, S = np.where(kt == k)[0], np.where(ks == k)[0]
		rows = np.hstack([pos[T].reshape(-1, 3) - o, np.round(cn[T].reshape(-1, 3), 2), col[T].reshape(-1, 4)]).astype(np.float32)
		uq, inv = np.unique(rows, axis=0, return_inverse=True)
		I = inv.reshape(-1, 3)
		near = abs(o[0]) - TILE / 2 < 31
		C = np.where(kc == k)[0]
		far = trimesh.graph.smooth_shade(trimesh.Trimesh(cv - o, cf_[C]), angle=SHARP)
		_, q = cKDTree(uq[:, :3]).query(far.vertices)
		lods = [pack(far.vertices, far.vertex_normals, uq[q, 6:].astype(np.uint8), far.faces, S[sw[S] > 0.75], o)]
		count[1] += len(far.faces)
		if near:
			lods.insert(0, pack(uq[:, :3], uq[:, 3:6], uq[:, 6:].astype(np.uint8), I, S, o))
			count[0] += len(I)
			count[2] += len(S)
		tiles.append(v_arr([v_float(o[0]), v_float(o[1]), v_float(LOD_RANGE if near else 0.0), v_arr(lods)]))
	print(len(tiles), "tuiles ; triangles fins", count[0], ", allégés", count[1], ", traits", count[2])
	write(path, v_arr(tiles))


# --- La falaise ---

X_EDGE = 56.0   # falaise de -56 à 56 m (grimpable jusqu'à 30)
TOP = 30.0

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


# Vires (Wall.LEDGES) : x, y du dessus, largeur
LEDGES = [(0.2, 11.7, 3.0), (-0.3, 21.8, 2.6), (-9.5, 7.5, 3.5), (10.5, 13.6, 3.0), (-15.0, 18.5, 3.0), (17.0, 24.2, 3.5),
		(-21.0, 12.0, 3.0)]
crack_x = lambda y: 0.4 * math.sin(y * 0.8)  # Wall.crack_x : fissure de la voie centrale, de 21,5 à 27,5 m
# Voies : ligne (x, y), écart entre deux prises de main (m ; chaque main en saute une, elle monte d'au plus 50 cm), prises qui font son caractère
ROUTES = {
	"centrale": ([(0, 0), (0.6, 5), (0.2, 11.7), (0.7, 16), (-0.3, 21.8), (crack_x(27), 27), (0.3, 30)], 0.25, "rebord bac ecaille rebord reglette"),
	"dièdre": ([(-7.5, 0), (-9.0, 7.5), (-11.5, 13), (-15, 18.5), (-14.2, 24), (-15.5, 30)], 0.28, "ecaille fissure rebord pincee fissure reglette"),
	"pilier": ([(8, 0), (9.2, 7), (10.5, 13.6), (9.6, 20), (11, 30)], 0.29, "pincee rebord reglette ecaille trou"),
	"poches": ([(15, 0), (16.2, 8), (15.4, 16), (17, 24.2), (17.6, 30)], 0.29, "trou trou rebord trou reglette"),
	"grande dalle": ([(-22, 0), (-20.4, 6), (-21, 12), (-23, 20), (-22, 30)], 0.29, "reglette rebord reglette ecaille reglette"),
	"directe": ([(24, 0), (25, 9), (23.8, 18), (25.4, 24), (24.6, 30)], 0.33, "reglette pincee trou rebord"),
}


def on_route(line, y):
	return float(np.interp(y, [q[1] for q in line], [q[0] for q in line]))


def passage(name, line, holds, f):
	"""Preuve que la voie passe : la chaîne de prises du sol au sommet dont le plus long mouvement est le plus court
	possible ; et le plus grand ressaut de la roche (avancée sur 40 cm de haut) que le corps doit franchir."""
	P = [(c[0], c[1]) for _, c in holds if abs(c[0] - on_route(line, c[1])) < 1.1]
	P += [(a + k, b) for a, b, w in LEDGES for k in (-0.6, 0, 0.6) if abs(a - on_route(line, b)) < 1.2]
	P += [(on_route(line, TOP) + k, TOP - 0.04) for k in (-0.45, 0, 0.45)]
	if name == "centrale":
		P += [(crack_x(y), y) for y in np.arange(21.8, 27.4, 0.25)]
	P = np.array(P)
	Q = np.column_stack([P, f.at(P[:, 0], P[:, 1] - 0.03)])
	best = np.where(P[:, 1] < 1.9, 0.0, 99.0)  # atteignables debout au pied
	at = np.zeros((len(P), 2))  # milieu du plus long mouvement de la chaîne
	left = np.ones(len(P), bool)
	while left.any():
		k = int(np.argmin(np.where(left, best, 999)))
		left[k] = False
		d = np.linalg.norm(Q - Q[k], axis=1)
		new = np.maximum(best[k], d)
		up = left & (new < best)
		at[up] = np.where((d[up] >= best[k])[:, None], (P[k] + P[up]) / 2, at[k])
		best[up] = new[up]
	t = np.where(P[:, 1] > TOP - 0.1)[0]
	e = t[np.argmin(best[t])]
	y = np.arange(0.5, TOP - 0.6, 0.1)
	x = np.array([on_route(line, q) for q in y])
	step = f.at(x, y + 0.4, True) - f.at(x, y, True)
	return best[e], at[e][1], step.max(), y[int(step.argmax())], tuple(at[e])


def falaise(seed=11):
	rng = np.random.default_rng(seed)
	r = rng.uniform
	base = load_base()
	tint, solids = {}, []

	def add(m, t=None):
		m = m.as_original()
		tint[m.original_id()] = r(0.3, 0.7) if t is None else t
		solids.append(m)

	def clear(x, y0, y1, half):
		"""Aucune voie ne passe à moins de half de x entre y0 et y1."""
		return all(abs(on_route(l, y) - x) > half for l, _, _ in ROUTES.values() for y in np.linspace(y0, y1, 7))

	# 1) grandes formes, dans un repère plat : piliers, contreforts, toits, dalles ; les plus grosses entre les voies
	add(M.cube([2 * X_EDGE + 8, 40, 4], True).translate([0, 14, -2.35]), 0.5)
	big = 0
	for _ in range(420):
		x, kind = r(-X_EDGE, X_EDGE), rng.choice(["pilier", "contrefort", "toit", "dalle"], p=[0.27, 0.18, 0.25, 0.3])
		if kind == "pilier":
			w, h, out, y = r(1.6, 4.0), r(9, 20), r(0.5, 1.7), r(2, 26)
		elif kind == "contrefort":
			w, h, out, y = r(2.5, 6), r(4, 9), r(0.5, 1.6), r(0, 2.5)
		elif kind == "toit":
			w, h, out, y = r(2.5, 7), r(2.5, 6), r(0.4, 1.3), r(9, 27)
		else:
			w, h, out, y = r(3, 7), r(4, 11), r(0.1, 0.4), r(1, 28)
		free = clear(x, y - h / 2 - 0.5, y + h / 2 + 0.5, w * 0.55 + 0.7)
		if not free:
			out = min(out, r(0.12, 0.32))
			if rng.random() < 0.45:
				continue
		if out > 0.45:
			if big > 62:
				continue
			big += 1
		dep = out + 2.2
		lean = {"pilier": r(-4, 2), "contrefort": r(-14, -5), "toit": r(2, 10), "dalle": r(-6, 6)}[kind]
		R = rot(lean, r(-26, 26) if kind == "pilier" else r(-13, 13), r(-9, 9))
		add(rock((w, h, dep), R, (x, y, out - dep / 2 - 0.35), rng, rng.integers(6, 11), (0.62, 0.9)))
	x = -X_EDGE  # bord du sommet : toujours en avant de la corniche, en grands blocs inégaux
	while x < X_EDGE + 3:
		w = r(1.6, 7.0)
		add(rock((w * 1.35, r(1.0, 4.5), 3.2), rot(r(-4, 9), r(-10, 10), r(-8, 8)), (x + w / 2, TOP + r(-0.2, 0.4), r(-1.2, -0.8)), rng, 2, (0.88, 0.97)))
		x += w
	macro = Field(M.batch_boolean(solids, mf.OpType.Add), -X_EDGE, X_EDGE, -1, TOP + 0.5, 0.08)

	# 2) rochers : dalles qui s'écaillent dans le sens de la grande forme, amas dans les creux
	def stone(x, y, k, out, tilt):
		F = macro.frame(x, y)
		R = F @ rot(rng.normal(0, tilt), rng.normal(0, tilt), rng.normal(8, 12))
		s = (k * r(0.7, 1.4), k * r(0.7, 1.9), k * r(0.5, 0.8))
		c = np.array([x, y, float(macro.at(x, y, True)[0])]) - F[:, 2] * (s[2] * 0.5 - k * out)
		add(rock(s, R, c, rng, rng.integers(3, 8)))

	hollow = np.clip(gaussian_filter(macro.z, 1.0 / macro.st) - macro.z, 0, 0.6) ** 2
	hollow[:, :] *= vnoise3(np.stack(np.meshgrid(np.arange(macro.w) * 0.02, np.arange(macro.h) * 0.02), -1).reshape(-1, 2) @ np.array([[1, 0, 0], [0, 1, 0]]), 1.0, 5).reshape(macro.h, macro.w) > -0.25
	pick = rng.choice(hollow.size, 620, p=hollow.ravel() / hollow.sum())
	for q in pick:  # blocs coincés dans les creux des grandes formes
		x, y = macro.x0 + (q % macro.w) * macro.st, macro.y0 + (q // macro.w) * macro.st
		if clear(x, y, y, 0.5) or rng.random() < 0.4:
			stone(x, y, 0.55 * math.exp(rng.normal(0, 0.45)), r(0.0, 0.22), 11)
	for _ in range(260):  # grandes dalles
		stone(r(-X_EDGE, X_EDGE), r(0, TOP - 1), 2.2 * math.exp(rng.normal(0, 0.35)), r(0.01, 0.05), 8)
	for _ in range(130):  # pied de la paroi
		stone(r(-X_EDGE, X_EDGE), rng.normal(0.1, 0.25), 0.7 * math.exp(rng.normal(0, 0.4)), r(0.05, 0.3), 14)
	print(len(solids), "rochers,", big, "grandes formes")
	body = M.batch_boolean(solids, mf.OpType.Add).trim_by_plane([0, -1, 0], -(TOP + 0.4)).refine_to_length(0.4)

	def onto(p):  # déforme, puis pose sur la roche lisse du jeu
		q = warp(p)
		q[:, 2] += base(q[:, 0], q[:, 1])
		return q
	body = body.warp_batch(onto).trim_by_plane([0, -1, 0], -(TOP + 0.02)).trim_by_plane([0, 1, 0], -2.0)
	# couloir des voies : le relief s'y tasse autour de sa moyenne (un toit d'un mètre devient un pas de 25 cm)
	for _ in range(2):
		f0 = Field(body, -X_EDGE, X_EDGE, -1, TOP + 0.5, 0.05)
		f0.soft = gaussian_filter(f0.z, (1.7 / 0.05, 0.7 / 0.05), mode="nearest")

		def flatten(p):
			q = np.array(p, float)
			d = np.min([np.abs(q[:, 0] - np.interp(q[:, 1], [a[1] for a in l], [a[0] for a in l])) for l, _, _ in ROUTES.values()], axis=0)
			t = np.clip((2.3 - d) / 1.3, 0, 1)
			q[:, 2] += 0.55 * t * t * (3 - 2 * t) * np.minimum(f0.at(q[:, 0], q[:, 1], True) - q[:, 2], 1.5)
			return q
		body = body.warp_batch(flatten)
	f0 = Field(body, -X_EDGE, X_EDGE, -1, TOP + 0.5, 0.05)
	shelves = []
	for x, y, w in LEDGES:  # vires : trois ou quatre blocs au même niveau, posés dans la paroi
		for k in np.linspace(-0.5, 0.5, 4):
			cx = x + k * w * 0.72
			z = float(f0.at(np.linspace(cx - 0.5, cx + 0.5, 9), np.full(9, y + 0.3)).max())
			b = rock((w * 0.42, r(0.9, 1.6), 2.2), rot(r(4, 14), r(-9, 9), r(-6, 6)), (cx, y - 0.25, z + r(0.16, 0.26) - 1.1), rng, 1, (0.92, 0.98))
			shelves.append(b.trim_by_plane([0, -1, 0], -y))
	body = body + M.batch_boolean(shelves, mf.OpType.Add)
	f1 = Field(body, -X_EDGE, X_EDGE, -1, TOP + 0.5, 0.025)

	# 3) prises : les mains alternent autour de la ligne, un petit appui de pied entre deux
	plan = []
	for name, (line, gap, style) in ROUTES.items():
		style = style.split()
		y, k = 0.95, 0
		while y < TOP - 0.4:
			side = 1 if k % 2 else -1
			kind = "bac" if k % 6 == 5 else str(rng.choice(style))
			plan.append((kind, on_route(line, y) + side * r(0.12, 0.34), y))
			if k % 3 == 1:
				plan.append(("reglette" if rng.random() < 0.7 else "rebord", on_route(line, y) + side * r(0.3, 0.6), y + r(-0.3, 0.05)))
			y += gap * r(0.85, 1.15)
			k += 1
	for _ in range(520):  # hors des voies : de quoi passer, avec de grands vides
		x, y = r(-29.5, 29.5), r(0.6, 29.2)
		if vnoise3(np.array([[x, y, 0.0]]), 0.22, 41)[0] > -0.15:
			plan.append((str(rng.choice(["reglette", "rebord", "trou", "ecaille", "pincee"], p=[0.35, 0.3, 0.12, 0.15, 0.08])), x, y))
	adds, subs, holds, ids, taken = [], [], [], set(), {}

	def busy(x, y, d):
		i, j = int(x // 1), int(y // 1)
		return any(math.hypot(x - a, y - b) < d for di in (-1, 0, 1) for dj in (-1, 0, 1) for a, b in taken.get((i + di, j + dj), ()))

	def put(kind, x, y, room=0.21):
		nonlocal subs
		if any(abs(x - a) < w * 0.5 + 0.2 and -0.28 < y - b < 0.3 for a, b, w in LEDGES) or (21.4 < y < 27.6 and abs(x - crack_x(y)) < 0.12):
			return
		# on cherche tout près un endroit assez plan pour que la prise se voie entière
		x, y = min(((x + dx, y + dy) for dx in (-0.14, 0, 0.14) for dy in (-0.12, 0, 0.12)), key=lambda q: float(
				np.ptp(f1.at(q[0] + np.array([-0.18, 0, 0.18, 0, 0]), q[1] + np.array([0, -0.15, 0, 0.1, 0])))))
		if busy(x, y, room):
			return
		taken.setdefault((int(x // 1), int(y // 1)), []).append((x, y))
		F = f1.frame(x, y) @ rot(0, 0, float(np.clip(rng.normal(0, 8), -16, 16)))
		c = np.array([x, y, float(f1.at(x, y)[0])])
		if kind == "fissure":  # bout de fissure à main
			a = math.radians(r(70, 110))
			subs += crack([(x + math.cos(a) * t + r(-0.02, 0.02), y + math.sin(a) * t, 1 - 1.4 * abs(t)) for t in np.linspace(-0.6, 0.6, 5)], f1, 0.055, 0.14)
		else:
			for group, dest in zip(hold(kind, rng), (adds, subs)):
				for m in group:
					m = place(m, F, c).as_original()
					ids.add(m.original_id())
					dest.append(m)
		holds.append((kind, c))
		if rng.random() < 0.2:  # une fissure fine prolonge la prise dans le sens de la fracture
			a, l = math.radians(rng.choice([80, -95, 10, 170]) + r(-12, 12)), r(0.5, 1.4)
			subs += crack([(x + math.cos(a) * l * t + r(-0.03, 0.03), y + math.sin(a) * l * t + r(-0.03, 0.03), 1 - 0.85 * t) for t in (0, 0.3, 0.65, 1)], f1, 0.02, 0.05)
	for q in plan:
		put(*q)
	# maillons manquants : tant qu'une voie demande un mouvement de plus de 62 cm, un rebord au milieu
	for name, (line, _, _) in ROUTES.items():
		for _ in range(60):
			move, _, _, _, (x, y) = passage(name, line, holds, f1)
			if move < 0.62:
				break
			put("rebord", x + r(-0.1, 0.1), y + r(-0.08, 0.08), 0.1)
	subs += crack([(crack_x(y), y, 0.55 + 0.45 * math.sin(math.pi * np.clip((y - 21.3) / 6.4, 0, 1))) for y in np.arange(21.3, 27.8, 0.3)], f1, 0.075, 0.18)
	for _ in range(80):  # longues fissures où planter un piton
		x, y, a, l = r(-30, 30), r(1, 26), math.radians(rng.choice([82, 100, 15]) + r(-10, 10)), r(2, 5)
		n = int(l / 0.35)
		subs += crack([(x + math.cos(a) * 0.35 * k + 0.05 * math.sin(2.1 * k + x), min(y + math.sin(a) * 0.35 * k, 29.6), 1 - 0.8 * abs(2 * k / n - 1)) for k in range(n + 1)], f1, 0.03, 0.07)
	for _ in range(420):  # cassures peu profondes, par groupes : la roche a son rythme, pas les prises seules
		x, y = r(-X_EDGE, X_EDGE), r(0.6, TOP - 0.8)
		if vnoise3(np.array([[x, y, 0.0]]), 0.3, 43)[0] > 0.0 and not busy(x, y, 0.5):
			F = f1.frame(x, y) @ rot(0, 0, float(rng.choice([0, 0, 75, -100]) + rng.normal(5, 10)))
			subs.append(place(scoop(r(0.7, 2.4), r(0.6, 2.0), r(0.03, 0.08), rng), F, (x, y, float(f1.at(x, y)[0]))))
	# 4) usure : éclats arrachés sur les arêtes saillantes, grands et petits
	jut = f1.z - gaussian_filter(f1.z, 0.3 / f1.st)
	ys, xs = np.where((jut > 0.16) & (np.arange(f1.h)[:, None] * f1.st - 1 < TOP - 0.5))
	for q in rng.choice(len(ys), 1500, replace=False):
		x, y = f1.x0 + xs[q] * f1.st, f1.y0 + ys[q] * f1.st
		if busy(x, y, 0.35) or any(abs(x - a) < w * 0.5 + 0.2 and abs(y - b) < 0.3 for a, b, w in LEDGES):
			continue
		s = 0.12 * math.exp(rng.normal(0, 0.7))
		subs.append(rock((s, s * r(0.7, 2.2), s), rot(r(0, 360), r(0, 360), r(0, 360)), (x, y, f1.z[ys[q], xs[q]] + s * 0.12), rng, 6))
	body = body + M.batch_boolean(adds, mf.OpType.Add)
	body = (body - M.batch_boolean(subs, mf.OpType.Add)).simplify(0.003).refine_to_length(0.22).warp_batch(wobble).simplify(0.0035)
	parts = sorted(body.decompose(), key=lambda q: -q.volume())
	final = Field(parts[0], -X_EDGE, X_EDGE, -1, TOP + 0.5, 0.025)
	# la prise est là où est le bord : on la recale sur la plus nette marche toute proche
	g = np.arange(-0.08, 0.081, 0.02)
	out, bad = [], 0
	for kind, c in holds:
		c = wobble(c[None])[0]
		if kind not in ("fissure", "trou", "pincee"):
			X, Y = (q.ravel() for q in np.meshgrid(c[0] + g, c[1] + g))
			step = final.at(X, Y - 0.025) - final.at(X, Y + 0.05)
			k = int(np.argmax(np.minimum(step, 0.09) - 0.25 * np.hypot(X - c[0], Y - c[1])))
			c = np.array([X[k], Y[k], 0])
		if readable(final, kind, c):
			out.append((kind, c))
		else:
			bad += 1
	print(len(out), "prises", {k: sum(h[0] == k for h in out) for k in TYPES}, ";", bad, "illisibles retirées ;", len(parts) - 1, "miettes")
	for name, (line, _, _) in ROUTES.items():
		print("voie", name, ": plus grand passage %.2f m à y = %.1f ; plus grand ressaut %.2f m à y = %.1f" % passage(name, line, out, final)[:4])
	i0 = int(round((X_EDGE - 30) / 0.025))
	H = final.z[:, i0:i0 + 2401].copy()
	yy = -1 + np.arange(H.shape[0]) * 0.025
	print("trous", final.holes, "relief %.1f à %.1f m" % tuple(np.percentile((final.z - base(*np.meshgrid(final.x0 + np.arange(final.w) * 0.025, yy)))[(yy > 0) & (yy < 30)], (0.1, 99.9))))
	write(os.path.join(ROOT, "rock", "paroi_jeu.bin"), v_arr([v_int(H.shape[1]), v_int(H.shape[0]), v_packed(32, H.astype(np.float32).reshape(-1)),
			v_packed(35, np.array([h[1][:2] for h in out], np.float32)), v_packed(30, np.array([TYPES.index(h[0]) for h in out], np.int32)),
			v_packed(30, np.array([h[1][1] > 4 and h[0] in ("rebord", "ecaille") and rng.random() < 0.2 for h in out], np.int32))]))
	export(parts[0], parts[0].simplify(0.03), ids, tint, final, base, os.path.join(ROOT, "rock", "paroi_mesh.bin"))


if __name__ == "__main__":
	falaise()
