"""Falaise du jeu (étape 19c) : du granit qui se fend, sans voie ni prise dessinée.

Tout est solide (manifold3d), donc une seule surface fermée aux arêtes nettes : grandes formes, feuilles détachées le
long des mêmes directions de cassure, fissures, vires. Elle est posée sur la roche lisse du jeu (Wall.base_depth,
exportée par assets_src/export_base.gd dans /tmp/base.bin). Les prises sont lues ensuite, là où la roche offre un bord.
Repère : x à droite, y en haut, z vers le grimpeur. Écrit :
- rock/paroi_mesh.bin : tuiles de 6 m, fines de près et allégées au loin, avec leurs traits d'encre ;
- rock/paroi_jeu.bin : carte de hauteur 2,5 cm (|x| <= 30 m) et prises (position, type, friable).

Usage : godot --headless --path . -s res://assets_src/export_base.gd ; python3 assets_src/make_paroi.py
Dépendances : numpy, scipy, trimesh, manifold3d.
"""
import gzip
import heapq
import json
import math
import os
import struct
import subprocess

import cv2
import manifold3d as mf
import numpy as np
import trimesh
from scipy.ndimage import gaussian_filter, map_coordinates
from scipy.sparse import csr_matrix
from scipy.sparse.csgraph import dijkstra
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


def hull(p):
	return M.hull_points(np.asarray(p, float))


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


# Vires (Wall.LEDGES) : x, y du dessus, largeur
LEDGES = [(0.2, 11.7, 3.0), (-0.3, 21.8, 2.6), (-9.5, 7.5, 3.5), (10.5, 13.6, 3.0), (-15.0, 18.5, 3.0), (17.0, 24.2, 3.5),
		(-21.0, 12.0, 3.0)]
crack_x = lambda y: 0.4 * math.sin(y * 0.8)  # Wall.crack_x : fissure de la voie centrale, de 21,5 à 27,5 m
# Directions de cassure du granit (degrés) : tout ce qui casse suit l'une d'elles, à quelques degrés près
FLAT, STEEP, SLANT = 9.0, 84.0, 122.0


def zone(x, y, freq, seed):
	x, y = np.broadcast_arrays(np.asarray(x, float), np.asarray(y, float))
	return vnoise3(np.stack([x.ravel(), y.ravel(), np.zeros(x.size)], 1), freq, seed).reshape(x.shape)


def sheet(cx, cy, w, h, rng):
	"""Contour d'une feuille de granit : quelques parallélogrammes calés sur les cassures, donc un bord en marches
	d'escalier irrégulières, coins abattus, côtés brisés. Renvoie un prisme aux flancs obliques."""
	out = []
	steep = rng.choice([STEEP, SLANT], p=[0.75, 0.25]) + rng.normal(0, 5)
	for k in range(rng.integers(2, 6)):
		a, b = math.radians(FLAT + rng.normal(0, 7)), math.radians(steep + rng.normal(0, 4))
		u, v = np.array([math.cos(a), math.sin(a)]), np.array([math.cos(b), math.sin(b)])
		ww, hh = w * rng.uniform(0.35, 0.8), h * rng.uniform(0.3, 0.8)
		c = np.array([cx, cy]) + u * rng.uniform(-0.3, 0.3) * w + v * rng.uniform(-0.3, 0.3) * h
		q = [c + u * ww * i + v * hh * j for i, j in ((-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5))]
		pts = []
		for i in range(4):
			p0, p1, pm = q[i], q[(i + 1) % 4], q[i - 1]
			if rng.random() < 0.5:  # coin abattu
				pts += [p0 + (pm - p0) * rng.uniform(0.08, 0.35), p0 + (p1 - p0) * rng.uniform(0.08, 0.35)]
			else:
				pts.append(p0)
			L = np.linalg.norm(p1 - p0)
			t, side = rng.uniform(0.35, 0.5), np.array([-(p1 - p0)[1], (p1 - p0)[0]]) / L
			while t < 0.68:  # côté brisé
				pts.append(p0 + (p1 - p0) * t + side * rng.normal(0, min(0.05 * L, 0.16)))
				t += max(rng.uniform(0.15, 0.4), 0.25 / L)
		out.append(mf.CrossSection([np.array(pts)]))
	m = M.extrude(mf.CrossSection.batch_boolean(out, mf.OpType.Add), 9.0).translate([0, 0, -4.5])
	S = np.array([[1, 0, np.clip(rng.normal(0, 0.3), -0.6, 0.6)], [0, 1, np.clip(rng.normal(0.02, 0.22), -0.4, 0.45)], [0, 0, 1.0]])
	return m.translate([-cx, -cy, 0]).transform(np.hstack([S, np.zeros((3, 1))])).translate([cx, cy, 0])


def find_holds(f, x_max=29.5):
	"""Prises : là où la roche sculptée offre un bord. Rien n'est ajouté : on lit la carte de hauteur."""
	st = f.st

	def step(z):
		"""Marche nette (la roche recule sur 7,5 cm), pente de la roche juste avant et juste après déduite."""
		a = np.zeros_like(z)
		slope = np.maximum(z[:-11] - z[4:-7], z[7:-4] - z[11:]) * 0.75
		a[5:-6] = z[4:-7] - z[7:-4] - np.maximum(slope, 0)
		return np.maximum(a, 0)
	up = step(f.z)
	side = np.maximum(step(f.z.T).T, step(f.z.T[::-1])[::-1].T)
	wide = lambda q: cv2.blur(np.minimum(q, 0.12).astype(np.float32), (5, 1))  # assez large pour des doigts
	up = wide(up)
	tall = cv2.blur(np.minimum(side, 0.12).astype(np.float32), (1, 9))
	score = np.maximum(up, tall * 0.55)
	yy = f.y0 + np.arange(f.h) * st
	xx = f.x0 + np.arange(f.w) * st
	score[(yy < 0.5) | (yy > TOP - 0.25)] = 0
	score[:, np.abs(xx) > x_max] = 0
	k = int(0.3 / st) | 1
	peak = (score >= cv2.dilate(score, np.ones((k, k), np.uint8)) - 1e-6) & (score > 0.02)
	out, taken = [], {}
	js, is_ = np.where(peak)
	for q in np.argsort(-score[js, is_], kind="stable"):
		j, i = js[q], is_[q]
		x, y = xx[i], yy[j]
		c = (int(x // 0.25), int(y // 0.25))
		if any(math.hypot(x - a, y - b) < 0.2 for di in (-1, 0, 1) for dj in (-1, 0, 1) for a, b in taken.get((c[0] + di, c[1] + dj), ())):
			continue
		taken.setdefault(c, []).append((x, y))
		s = score[j, i]
		kind = "fissure" if up[j, i] < tall[j, i] * 0.55 else ("bac" if s > 0.09 else "rebord" if s > 0.045 else "reglette")
		out.append((kind, np.array([x, y, f.z[j, i]])))
	return out


def passages(holds, f):
	"""Chemins du sol au sommet : à chaque fois celui dont le plus long mouvement est le plus court, puis on retire ses
	environs (1,5 m) et on recommence. Renvoie [(plus long mouvement, où, ligne)]."""
	P = np.array([(c[0], c[1]) for _, c in holds] + [(a + k, b) for a, b, w in LEDGES for k in (-1, -0.5, 0, 0.5, 1)]
			+ [(x, TOP - 0.04) for x in np.arange(-29, 29.1, 0.45)])
	Q = np.column_stack([P, f.at(P[:, 0], P[:, 1] - 0.03)])
	pairs = cKDTree(Q).query_pairs(1.6, output_type="ndarray")
	L = np.linalg.norm(Q[pairs[:, 0]] - Q[pairs[:, 1]], axis=1)
	near = [[] for _ in P]
	for (a, b), l in zip(pairs, L):
		near[a].append((b, l))
		near[b].append((a, l))
	alive, out = np.ones(len(P), bool), []
	for _ in range(6):
		best, frm = np.full(len(P), 99.0), np.full(len(P), -1)
		heap = [(0.0, 0.0, int(i)) for i in np.where(alive & (P[:, 1] < 1.9))[0]]
		for _, _, i in heap:
			best[i] = 0
		done, end = np.zeros(len(P), bool), -1
		while heap:
			m, l, i = heapq.heappop(heap)
			if done[i]:
				continue
			done[i] = True
			if P[i, 1] > TOP - 0.1:
				end = i
				break
			for j, d in near[i]:
				if alive[j] and not done[j] and max(m, d) < best[j]:
					best[j], frm[j] = max(m, d), i
					heapq.heappush(heap, (best[j], l + d, j))
		if end < 0:
			break
		way = [end]
		while frm[way[-1]] >= 0:
			way.append(frm[way[-1]])
		way = Q[way[::-1]]
		d = np.linalg.norm(np.diff(way, axis=0), axis=1)
		out.append((d.max(), way[int(d.argmax())], way))
		alive &= cKDTree(way[:, :2]).query(P)[0] > 1.5
	return out


def to_top(holds, f):
	"""Effort restant de chaque prise jusqu'au sommet (les longs mouvements coûtent cher) : boussole du robot de test."""
	P = np.array([c[:2] for _, c in holds] + [(x, TOP - 0.04) for x in np.arange(-29, 29.1, 0.45)])
	Q = np.column_stack([P, f.at(P[:, 0], P[:, 1] - 0.03)])
	pairs = cKDTree(Q).query_pairs(1.0, output_type="ndarray")
	L = np.linalg.norm(Q[pairs[:, 0]] - Q[pairs[:, 1]], axis=1)
	n = len(P)
	g = csr_matrix((L * (1 + 5 * np.maximum(L - 0.5, 0)), (pairs[:, 0], pairs[:, 1])), (n, n))
	d = dijkstra(g, False, indices=np.arange(len(holds), n), min_only=True)
	return [round(float(v), 2) if np.isfinite(v) else 999 for v in d[:len(holds)]]


def falaise(seed=11):
	rng = np.random.default_rng(seed)
	r = rng.uniform
	base = load_base()
	solids = []

	# 1) grandes formes, dans un repère plat : un mur, quelques piliers et contreforts
	solids.append(M.cube([2 * X_EDGE + 8, 40, 4], True).translate([0, 14, -2.35]))
	for _ in range(46):
		x, kind = r(-X_EDGE, X_EDGE), rng.choice(["pilier", "contrefort", "dalle"], p=[0.3, 0.25, 0.45])
		w, h, out, y, lean = {"pilier": (r(2.5, 5), r(10, 24), r(0.3, 1.1), r(2, 24), r(-4, 1)), "contrefort": (r(3, 8), r(4, 11), r(0.4, 1.4), r(0, 2.5), r(-14, -6)),
				"dalle": (r(5, 12), r(6, 16), r(0.1, 0.5), r(2, 28), r(-5, 3))}[kind]
		dep = out + 2.2
		solids.append(rock((w, h, dep), rot(lean, r(-16, 16), r(-9, 9)), (x, y, out - dep / 2 - 0.35), rng, rng.integers(4, 8), (0.7, 0.95)))
	x = -X_EDGE  # bord du sommet : toujours en avant de la corniche, en grands blocs inégaux
	while x < X_EDGE + 3:
		w = r(2.5, 9.0)
		solids.append(rock((w * 1.35, r(1.5, 5), 3.2), rot(r(-4, 7), r(-8, 8), r(-6, 6)), (x + w / 2, TOP + r(-0.2, 0.4), r(-1.3, -0.95)), rng, 2, (0.88, 0.97)))
		x += w
	for _ in range(130):  # pied de la paroi
		k = 0.7 * math.exp(rng.normal(0, 0.4))
		solids.append(rock((k * r(0.8, 1.5), k * r(0.7, 1.3), k), rot(r(-14, 14), r(-14, 14), r(-14, 14)), (r(-X_EDGE, X_EDGE), rng.normal(0, 0.2), -0.3 + k * r(-0.3, 0)), rng, rng.integers(3, 8)))
	body = M.batch_boolean(solids, mf.OpType.Add).trim_by_plane([0, -1, 0], -(TOP + 0.4)).trim_by_plane([0, 1, 0], -2.4).trim_by_plane([0, 0, 1], -3.0)

	# 2) feuilles : la même surface, plus en avant, gardée seulement dans leur contour. L'épaisseur varie : par endroits
	# le bord est franc, ailleurs la feuille se fond dans la paroi. Des plus grandes (dièdres) aux plus petites (réglettes).
	#         nombre, largeur, hauteur, épaisseur, seuil de zone (plus haut : plus groupées)
	LEVELS = [(26, (6, 14), (9, 24), 0.75, -9), (60, (3, 9), (4, 14), 0.4, -9), (130, (2, 6), (2, 8), 0.2, -0.35),
			(440, (0.9, 3), (0.9, 4), 0.12, -0.1), (1050, (0.4, 1.4), (0.35, 1.7), 0.07, 0.05), (850, (0.25, 0.8), (0.2, 0.8), 0.045, 0.12)]
	sides = []  # flancs des grandes feuilles : c'est là que courent les fissures
	for n_l, (n, W, H, thick, lim) in enumerate(LEVELS):
		pr, tries = [], 0
		while len(pr) < n and tries < n * 12:
			tries += 1
			x, y = r(-X_EDGE, X_EDGE), r(-1, TOP)
			if zone(x, y, 0.16, 41) * 0.65 + zone(x, y, 0.45, 42) * 0.35 + 0.35 * max(0, 1 - y / 4.5) < lim:  # zones cassées (le pied l'est toujours), dalles presque vides
				continue
			w, h = W[0] * (W[1] / W[0]) ** r(0, 1), H[0] * (H[1] / H[0]) ** r(0, 1)
			pr.append(sheet(x, y, w, h, rng))
			if n_l < 2:
				sides.append((x + rng.choice([-1, 1]) * w * 0.4, y, h))
		cut = M.batch_boolean(pr, mf.OpType.Add)
		body = body.simplify(0.002).refine_to_length(max(0.35, 1.0 - n_l * 0.15))

		def push(p):
			q = np.array(p, float)
			f = 0.5 / (1 + thick * 3) * (1 + n_l * 0.25)
			t = (0.55 + zone(q[:, 0], q[:, 1], f, 60 + n_l)) if n_l < 2 else (0.3 + zone(q[:, 0], q[:, 1], f * 1.5, 60 + n_l) * 1.7)
			q[:, 2] += thick * np.where(q[:, 2] < -2.5, 0, t)
			return q
		body = body + (body.warp_batch(push) ^ cut)
		print("feuilles", n_l, len(pr), body.num_tri())
		if n_l == 1:  # toits : la roche n'avance pas de plus de 20 cm d'un coup, le reste de la sous-face est en biais
			fr = Field(body, -X_EDGE, X_EDGE, -1, TOP + 0.3, 0.05)
			under = fr.z - 0.2
			for j in range(fr.h - 2, -1, -1):
				under[j] = np.maximum(under[j], under[j + 1] - 0.36 * fr.st)
			fr.z = cv2.GaussianBlur(under, (5, 1), 0)

			def fill(p):
				q = np.array(p, float)
				lim = fr.at(q[:, 0], np.clip(q[:, 1], -1, TOP))
				q[:, 2] = np.where(q[:, 2] > -2.5, np.maximum(q[:, 2], lim), q[:, 2])
				return q
			body = body.refine_to_length(0.35).warp_batch(fill)
	flat = Field(body, -X_EDGE, X_EDGE, -1, TOP + 0.3, 0.04)
	subs = []
	for k in range(75):  # longues fissures, le long des grands bords ou d'une cassure
		x, y, h = sides[k % len(sides)] if k < 50 else (r(-X_EDGE, X_EDGE), r(3, 26), r(4, 12))
		a = STEEP + rng.normal(0, 6) if rng.random() < 0.82 else FLAT + rng.normal(0, 6)
		l, p, pts = min(h * r(0.6, 1.1), 16), np.array([x, y - h * 0.4]), []
		n = max(4, int(l / 0.45))
		for i in range(n + 1):
			pts.append((p[0], p[1], 0.35 + 0.65 * math.sin(math.pi * min(1, max(0, i / n))) * r(0.8, 1.1)))
			g = math.radians(a + rng.normal(0, 13))
			p = p + 0.45 * np.array([math.cos(g), math.sin(g)])
		pts = [q for q in pts if 0.2 < q[1] < TOP - 0.3 and abs(q[0]) < X_EDGE - 1]
		if len(pts) > 3:
			wd = rng.choice([0.03, 0.05, 0.075], p=[0.45, 0.35, 0.2])
			subs += crack(pts, flat, wd, wd * 2.4)
	body = (body - M.batch_boolean(subs, mf.OpType.Add)).simplify(0.002).refine_to_length(0.4)

	def onto(p):  # déforme, puis pose sur la roche lisse du jeu
		q = warp(p)
		q[:, 2] += base(q[:, 0], q[:, 1])
		return q
	body = body.warp_batch(onto).trim_by_plane([0, -1, 0], -(TOP + 0.02)).trim_by_plane([0, 1, 0], -2.0)
	# vires : la roche avance de 45 cm sous une cassure à plat, et se fond vers le bas
	cuts, H_L = [], [r(2.0, 3.2) for _ in LEDGES]
	for (x, y, w), h in zip(LEDGES, H_L):
		pts = [(-0.62 * w, 0), (-0.55 * w, -0.3 * h), (-0.3 * w, -0.7 * h), (-0.1 * w, -h), (0.25 * w, -0.85 * h), (0.5 * w, -0.35 * h), (0.6 * w, 0)]
		cuts.append(M.extrude(mf.CrossSection([np.array(pts)]), 20).translate([x, y, -10]))
		assert cuts[-1].volume() > 0, "contour de vire à l'envers"

	def bulge(p):
		q = np.array(p, float)
		for (x, y, w), h in zip(LEDGES, H_L):
			q[:, 2] += 0.45 * np.clip(1 - (y - q[:, 1]) / h, 0, 1) * np.clip(1 - (q[:, 1] - y - 0.5), 0, 1) * np.clip((0.75 * w - np.abs(q[:, 0] - x)) / (0.35 * w), 0, 1)
		return q
	body = body + (body.warp_batch(bulge) ^ M.batch_boolean(cuts, mf.OpType.Add))
	f1 = Field(body, -X_EDGE, X_EDGE, -1, TOP + 0.5, 0.025)
	subs = crack([(crack_x(y), y, 0.55 + 0.45 * math.sin(math.pi * np.clip((y - 21.3) / 6.4, 0, 1))) for y in np.arange(21.3, 27.8, 0.3)], f1, 0.075, 0.18)
	body = (body - M.batch_boolean(subs, mf.OpType.Add)).refine_to_length(0.25).warp_batch(wobble).simplify(0.005)
	parts = sorted(body.decompose(), key=lambda q: -q.volume())
	final = Field(parts[0], -X_EDGE, X_EDGE, -1, TOP + 0.5, 0.025)
	out = find_holds(final)
	print(len(out), "prises", {k: sum(h[0] == k for h in out) for k in TYPES}, ";", len(parts) - 1, "miettes")
	ways = passages(out, final)
	for m, at, way in ways:
		print("passage : plus long mouvement %.2f m à (%.1f, %.1f) ; départ x = %.1f, sortie x = %.1f" % (m, at[0], at[1], way[0, 0], way[-1, 0]))
	with open(os.path.join(ROOT, "tests", "reste.json"), "w") as f:
		json.dump(to_top(out, final), f)
	i0 = int(round((X_EDGE - 30) / 0.025))
	H = final.z[:, i0:i0 + 2401].copy()
	yy = -1 + np.arange(H.shape[0]) * 0.025
	print("trous", final.holes, "relief %.1f à %.1f m" % tuple(np.percentile((final.z - base(*np.meshgrid(final.x0 + np.arange(final.w) * 0.025, yy)))[(yy > 0) & (yy < 30)], (0.1, 99.9))))
	if os.environ.get("APERCU"):  # aperçu ombré, sans le moteur : à gauche la roche, à droite les prises lues
		gy, gx = np.gradient(cv2.GaussianBlur(H, (3, 3), 0), 0.025)
		sh = np.clip((0.55 * -gx + 0.6 * -gy + 0.75) / np.sqrt(gx * gx + gy * gy + 1) * 200 + 25, 0, 255).astype(np.uint8)
		im = cv2.cvtColor(sh, cv2.COLOR_GRAY2BGR)
		pt = lambda q: (int((q[0] + 30) / 0.025), int((q[1] + 1) / 0.025))
		im2 = im.copy()
		for k, c in out:
			cv2.circle(im2, pt(c), 4, {"bac": (0, 170, 0), "rebord": (0, 200, 230), "reglette": (0, 90, 255), "fissure": (255, 90, 0)}[k], -1)
		for _, _, way in ways:
			cv2.polylines(im2, [np.array([pt(q) for q in way])], False, (200, 0, 200), 3)
		cv2.imwrite("/tmp/apercu.png", cv2.resize(cv2.flip(np.vstack([im2, im]), 0), None, fx=0.6, fy=0.6, interpolation=cv2.INTER_AREA))
	write(os.path.join(ROOT, "rock", "paroi_jeu.bin"), v_arr([v_int(H.shape[1]), v_int(H.shape[0]), v_packed(32, H.astype(np.float32).reshape(-1)),
			v_packed(35, np.array([h[1][:2] for h in out], np.float32)), v_packed(30, np.array([TYPES.index(h[0]) for h in out], np.int32)),
			v_packed(30, np.array([h[1][1] > 4 and h[0] == "rebord" and rng.random() < 0.1 for h in out], np.int32))]))
	export(parts[0], parts[0].simplify(0.03), [], {}, final, base, os.path.join(ROOT, "rock", "paroi_mesh.bin"))


if __name__ == "__main__":
	falaise()
