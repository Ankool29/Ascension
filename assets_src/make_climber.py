"""Fabrique models/climber.glb à partir du corps de base de MakeHuman (CC0).

Usage : python3 assets_src/make_climber.py <dossier makehuman/data> models/climber.glb [dossier des cibles]
Cibles (makehuman/data/targets, à plat dans un dossier) : silhouette de grimpeur (homme jeune, musclé, sec,
mains un peu plus grandes pour lire les doigts). Sans dossier : corps de base neutre.
Squelette réduit à 23 os, sans hiérarchie (tous enfants d'une racine identité) : le jeu pose
chaque os directement dans le repère du squelette. Repère de repos de chaque os : axe Y le long
de l'os, axe X donné par une référence (mêmes recettes que ClimberLook).
Poids interpolables (un seul à 1 par sommet) : TEXCOORD_1 = (veste, pantalon), TEXCOORD_0.x = chaussons
(peau sinon) ; COLOR_0 = membre dont la fatigue teinte le vêtement (bras gauche, bras droit, jambe gauche, droite).
"""
import json
import struct
import sys

import numpy as np

SCALE = 0.105  # décimètres MakeHuman -> mètres, buste hanches-épaules de 0,5 m comme dans le jeu
R = np.array([-1.0, 0.0, 0.0])  # droite du personnage
U = np.array([0.0, 1.0, 0.0])
N = np.array([0.0, 0.0, -1.0])  # dos (vers l'extérieur de la paroi)


def unit(v):
	return v / np.linalg.norm(v)


def frame(y, xref):
	y = unit(y)
	x = unit(xref - y * np.dot(xref, y))
	return np.column_stack([x, y, np.cross(x, y)])


def hinge(a, b, fb):
	return unit(np.cross(unit(a), unit(b)) + 0.15 * fb)


# cible MakeHuman -> poids (homme jeune, muscle 0,75, poids 0,35, origines mêlées, mains +12 %)
TARGETS = {
	"universal-male-young-averagemuscle-minweight": 0.15, "universal-male-young-averagemuscle-averageweight": 0.35,
	"universal-male-young-maxmuscle-minweight": 0.15, "universal-male-young-maxmuscle-averageweight": 0.35,
	"caucasian-male-young": 1 / 3, "african-male-young": 1 / 3, "asian-male-young": 1 / 3,
	"l-hand-scale-incr": 0.12, "r-hand-scale-incr": 0.12,
}


def apply_targets(V, tdir):
	for name, w in TARGETS.items():
		for line in open(f"{tdir}/{name}.target"):
			if line[0] in "#\n":
				continue
			t = line.split()
			if len(t) == 4:
				V[int(t[0])] += w * np.array([float(t[1]), float(t[2]), float(t[3])])


def main(data, out, tdir=None):
	verts, faces, group = [], [], ""
	for line in open(f"{data}/3dobjs/base.obj"):
		if line.startswith("v "):
			verts.append([float(x) for x in line.split()[1:4]])
		elif line.startswith("g "):
			group = line.split()[1]
		elif line.startswith("f ") and group == "body":
			faces.append([int(t.split("/")[0]) - 1 for t in line.split()[1:]])
	V = np.array(verts)
	skel = json.load(open(f"{data}/rigs/default.mhskel"))

	def torso(V):  # hanches -> épaules (unités MakeHuman)
		jt = lambda b: V[skel["joints"][skel["bones"][b]["head"]]].mean(0)
		return np.linalg.norm((jt("upperarm01.L") + jt("upperarm01.R")) / 2 - (jt("upperleg01.L") + jt("upperleg01.R")) / 2)
	if tdir:  # même buste que le corps de base (le jeu en dépend) : on garde l'échelle du buste
		global SCALE
		d0 = torso(V)
		apply_targets(V, tdir)
		SCALE *= d0 / torso(V)
	J = {k: V[v].mean(0) for k, v in skel["joints"].items()}
	head = lambda b: J[skel["bones"][b]["head"]]

	def sides(s):
		hip = head(f"upperleg01.{s}")
		sh = head(f"upperarm01.{s}")
		el = head(f"lowerarm01.{s}")
		wr = head(f"wrist.{s}")
		kn3 = head(f"finger3-1.{s}")
		knee = head(f"lowerleg01.{s}")
		ank = head(f"foot.{s}")
		toe = head(f"toe3-1.{s}")
		ha = hinge(el - sh, wr - el, np.cross(unit(el - sh), -N))
		hl = hinge(knee - hip, ank - knee, np.cross(unit(knee - hip), N))
		thumb = head(f"finger2-1.{s}") - head(f"finger5-1.{s}")
		hand = frame(kn3 - wr, thumb)
		clav = head(f"clavicle.{s}")
		return [
			("clav", clav, frame(sh - clav, U)),
			("uparm", sh, frame(el - sh, ha)),
			("loarm", el, frame(wr - el, ha)),
			("hand", wr, hand),
			("fing1", kn3, hand),
			("fing2", head(f"finger3-2.{s}"), hand),
			("thigh", hip, frame(knee - hip, hl)),
			("shin", knee, frame(ank - knee, hl)),
			("foot", ank, frame(toe - ank, hl)),
		]

	H = (head("upperleg01.L") + head("upperleg01.R")) / 2
	bones = [
		("hips", H, frame(U, R)),
		("spine", head("spine04"), frame(U, R)),
		("chest", head("spine02"), frame(U, R)),
		("neck", head("neck01"), frame(U, R)),
		("head", head("head"), frame(U, R)),
	]
	for s in "LR":
		bones += [(f"{n}.{s}", p, f) for n, p, f in sides(s)]
	index = {b[0]: i + 1 for i, b in enumerate(bones)}  # 0 : racine

	def target(mh):
		side = mh[-1] if mh[-2:] in (".L", ".R") else ""
		base = mh[:-2] if side else mh
		table = [
			(("root", "spine05", "pelvis"), "hips"), (("spine04", "spine03"), "spine"),
			(("spine02", "spine01", "breast"), "chest"), (("neck",), "neck"),
			(("clavicle", "shoulder01"), "clav"), (("upperarm",), "uparm"), (("lowerarm",), "loarm"),
			(("wrist", "metacarpal", "finger1-"), "hand"),
			(("finger2-1", "finger3-1", "finger4-1", "finger5-1"), "fing1"), (("finger",), "fing2"),
			(("upperleg",), "thigh"), (("lowerleg",), "shin"), (("foot", "toe"), "foot"),
		]
		for keys, name in table:
			if base.startswith(keys):
				return f"{name}.{side}" if side and name not in ("hips", "chest", "neck") else name
		return "head"

	nv = len(V)
	W = np.zeros((nv, len(bones) + 1))
	weights = json.load(open(f"{data}/rigs/default_weights.mhw"))["weights"]
	for mh, lst in weights.items():
		b = index[target(mh)]
		for v, w in lst:
			W[v, b] += w

	used = sorted({v for f in faces for v in f})
	remap = {v: i for i, v in enumerate(used)}
	tris = []
	for f in faces:
		for k in range(1, len(f) - 1):
			tris.append([remap[f[0]], remap[f[k]], remap[f[k + 1]]])
	tris = np.array(tris, dtype=np.uint32)
	P = V[used] * SCALE
	W = W[used]
	nrm = np.zeros_like(P)
	fn = np.cross(P[tris[:, 1]] - P[tris[:, 0]], P[tris[:, 2]] - P[tris[:, 0]])
	for k in range(3):
		np.add.at(nrm, tris[:, k], fn)
	nrm /= np.linalg.norm(nrm, axis=1, keepdims=True) + 1e-12

	top = np.argsort(-W, axis=1)[:, :4]
	tw = np.take_along_axis(W, top, axis=1)
	tw /= tw.sum(1, keepdims=True) + 1e-12
	names = ["root"] + [b[0] for b in bones]
	dom = [names[i] for i in top[:, 0]]

	# vêtements peints : veste sur le buste et les bras, pantalon sous la taille, chaussons, peau ailleurs
	Y = V[used][:, 1]
	waist = head("spine04")[1] + 0.25
	cloth = np.zeros((len(P), 2), dtype=np.float32)
	for i, d in enumerate(dom):
		base = d.split(".")[0]
		limb = 0.0
		if base in ("spine", "chest", "clav", "uparm", "loarm", "hips"):
			c = 1.0 if Y[i] > waist else 2.0
			if base in ("uparm", "loarm"):
				limb = 1.0 if d.endswith(".L") else 2.0
		elif base in ("thigh", "shin", "foot"):
			c = 3.0 if Y[i] < head("foot.L")[1] + 0.35 else 2.0
			if c == 2.0 and base != "hips":
				limb = 3.0 if d.endswith(".L") else 4.0
		else:
			c = 0.0
		cloth[i] = (c, limb)

	# points utiles au jeu (repère du modèle, en mètres)
	pts = {
		"palm.L": (head("wrist.L") + head("finger3-1.L")) / 2, "palm.R": (head("wrist.R") + head("finger3-1.R")) / 2,
		"headc": (head("head") + J[skel["bones"]["head"]["tail"]]) / 2,
		"eye.L": head("eye.L"), "eye.R": head("eye.R"),
	}

	# --- glTF binaire ---
	blob = bytearray()
	views, accs = [], []

	def add(arr, ctype, typ, target=None, minmax=False):
		while len(blob) % 4:
			blob.append(0)
		data = arr.tobytes()
		view = {"buffer": 0, "byteOffset": len(blob), "byteLength": len(data)}
		if target:
			view["target"] = target
		views.append(view)
		blob.extend(data)
		acc = {"bufferView": len(views) - 1, "componentType": ctype, "count": len(arr), "type": typ}
		if minmax:
			acc["min"] = arr.min(0).tolist()
			acc["max"] = arr.max(0).tolist()
		accs.append(acc)
		return len(accs) - 1

	FLOAT, USHORT, UINT = 5126, 5123, 5125
	a_pos = add(P.astype(np.float32), FLOAT, "VEC3", 34962, True)
	a_nrm = add(nrm.astype(np.float32), FLOAT, "VEC3", 34962)
	c = cloth[:, 0].astype(int)
	l = cloth[:, 1].astype(int)
	a_uv1 = add(np.column_stack([c == 1, c == 2]).astype(np.float32), FLOAT, "VEC2", 34962)
	a_uv0 = add(np.column_stack([c == 3, 0 * c]).astype(np.float32), FLOAT, "VEC2", 34962)
	a_col = add(np.column_stack([l == k for k in (1, 2, 3, 4)]).astype(np.float32), FLOAT, "VEC4", 34962)
	a_j = add(top.astype(np.uint16), USHORT, "VEC4", 34962)
	a_w = add(tw.astype(np.float32), FLOAT, "VEC4", 34962)
	a_i = add(tris.reshape(-1), UINT, "SCALAR", 34963)

	def quat(m):
		w = np.sqrt(max(0.0, 1 + m[0, 0] + m[1, 1] + m[2, 2])) / 2
		x = np.sqrt(max(0.0, 1 + m[0, 0] - m[1, 1] - m[2, 2])) / 2
		y = np.sqrt(max(0.0, 1 - m[0, 0] + m[1, 1] - m[2, 2])) / 2
		z = np.sqrt(max(0.0, 1 - m[0, 0] - m[1, 1] + m[2, 2])) / 2
		x = np.copysign(x, m[2, 1] - m[1, 2])
		y = np.copysign(y, m[0, 2] - m[2, 0])
		z = np.copysign(z, m[1, 0] - m[0, 1])
		return [float(x), float(y), float(z), float(w)]

	nodes = [{"name": "root", "children": list(range(1, len(bones) + 1))}]
	ibm = [np.eye(4)]
	for name, p, f in bones:
		nodes.append({"name": name, "translation": (p * SCALE).tolist(), "rotation": quat(f)})
		m = np.eye(4)
		m[:3, :3] = f
		m[:3, 3] = p * SCALE
		ibm.append(np.linalg.inv(m))
	a_ibm = add(np.array([m.T.reshape(-1) for m in ibm], dtype=np.float32), FLOAT, "MAT4")
	nodes.append({"name": "body", "mesh": 0, "skin": 0})
	gltf = {
		"asset": {"version": "2.0", "generator": "Ascension make_climber.py (MakeHuman CC0)"},
		"scene": 0,
		"scenes": [{"nodes": [0, len(nodes) - 1]}],
		"nodes": nodes,
		"skins": [{"joints": list(range(len(bones) + 1)), "inverseBindMatrices": a_ibm, "skeleton": 0}],
		"meshes": [{"name": "body", "primitives": [{"attributes": {
			"POSITION": a_pos, "NORMAL": a_nrm, "TEXCOORD_0": a_uv0, "TEXCOORD_1": a_uv1, "COLOR_0": a_col,
			"JOINTS_0": a_j, "WEIGHTS_0": a_w}, "indices": a_i}]}],
		"buffers": [{"byteLength": len(blob)}],
		"bufferViews": views,
		"accessors": accs,
		"extras": {"points": {k: (v * SCALE).tolist() for k, v in pts.items()}},
	}
	js = json.dumps(gltf).encode()
	js += b" " * (-len(js) % 4)
	while len(blob) % 4:
		blob.append(0)
	with open(out, "wb") as fo:
		fo.write(struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(blob)))
		fo.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
		fo.write(struct.pack("<II", len(blob), 0x004E4942) + bytes(blob))
	json.dump({k: (v * SCALE).tolist() for k, v in pts.items()}, open(out.replace(".glb", "_points.json"), "w"), indent=1)
	print(len(P), "sommets,", len(tris), "triangles,", len(bones), "os")


if __name__ == "__main__":
	main(*sys.argv[1:4])
