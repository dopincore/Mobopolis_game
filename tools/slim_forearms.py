#!/usr/bin/env python3
"""Slim the forearms of a character: skin and every sleeve together.

Each vertex that follows a forearm bone (lowerarm_l / lowerarm_r) is pulled towards the bone's
axis (elbow -> wrist). The pull is strongest over the upper and middle forearm and fades out at the
elbow and the wrist, and it is scaled by how much the vertex follows that bone, so the elbow, the
cuff and the hand keep their shape. Skin and clothes shrink by the same factor, so a sleeve stays
outside the arm under it.

    python3 tools/slim_forearms.py assets/character_male.glb [--amount 0.3]
    Blender -b source/character_male.blend -P tools/slim_forearms.py -- [--amount 0.3]

amount: how much narrower the forearm gets at its fullest (0.3 = 30 %). A file that has already
been slimmed is left alone (marked in the .glb's asset extras / the .blend's scene).
"""
import json, math, struct, sys, array

AMOUNT = 0.3
SIDES = ("l", "r")


def smoothstep(a, b, x):
	t = min(max((x - a) / (b - a), 0.0), 1.0)
	return t * t * (3 - 2 * t)


def profile(t):
	"""How much of the slimming applies along the forearm (t: 0 = elbow, 1 = wrist)."""
	return smoothstep(-0.15, 0.2, t) * (1.0 - smoothstep(0.55, 1.0, t))


def slim(v, n, weight, elbow, wrist, amount):
	"""New position and normal for vertex v (normal n) that follows the forearm by `weight`."""
	ax = [wrist[i] - elbow[i] for i in range(3)]
	ln = math.sqrt(sum(c * c for c in ax))
	u = [c / ln for c in ax]
	d = [v[i] - elbow[i] for i in range(3)]
	along = sum(d[i] * u[i] for i in range(3))
	k = 1.0 - amount * profile(along / ln) * weight
	if k >= 0.9999:
		return v, n
	nv = [elbow[i] + u[i] * along + (d[i] - u[i] * along) * k for i in range(3)]
	if n is None:
		return nv, None
	na = sum(n[i] * u[i] for i in range(3))
	nn = [u[i] * na + (n[i] - u[i] * na) / k for i in range(3)]
	nl = math.sqrt(sum(c * c for c in nn)) or 1.0
	return nv, [c / nl for c in nn]


# ---- .glb ---------------------------------------------------------------------------------------
COMP = {"SCALAR": 1, "VEC3": 3, "VEC4": 4, "MAT4": 16}
FMT = {5126: "f", 5125: "I", 5123: "H", 5121: "B"}
NORM = {5123: 65535.0, 5121: 255.0}


def load_glb(path):
	b = open(path, "rb").read()
	jl = struct.unpack("<I", b[12:16])[0]
	j = json.loads(b[20:20 + jl])
	off = 20 + jl
	bl = struct.unpack("<I", b[off:off + 4])[0]
	return j, bytearray(b[off + 8:off + 8 + bl])


def save_glb(path, j, bin_):
	js = json.dumps(j, separators=(",", ":")).encode()
	js += b" " * (-len(js) % 4)
	total = 12 + 8 + len(js) + 8 + len(bin_)
	with open(path, "wb") as f:
		f.write(struct.pack("<III", 0x46546C67, 2, total))
		f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
		f.write(struct.pack("<II", len(bin_), 0x004E4942) + bin_)


def span(j, i):
	a = j["accessors"][i]
	v = j["bufferViews"][a["bufferView"]]
	assert not v.get("byteStride") and "sparse" not in a
	start = v.get("byteOffset", 0) + a.get("byteOffset", 0)
	return a, start, a["count"] * COMP[a["type"]]


def read(j, bin_, i):
	a, start, n = span(j, i)
	arr = array.array(FMT[a["componentType"]])
	arr.frombytes(bytes(bin_[start:start + n * arr.itemsize]))
	if a.get("normalized"):
		arr = array.array("f", (x / NORM[a["componentType"]] for x in arr))
	return arr


def write(j, bin_, i, arr):
	a, start, n = span(j, i)
	raw = arr.tobytes()
	bin_[start:start + len(raw)] = raw


def bind_position(ibm):
	"""Joint position at bind time from its inverse bind matrix (column-major 4x4)."""
	m = [[ibm[c * 4 + r] for c in range(4)] for r in range(4)]
	a = [row[:3] for row in m[:3]]
	t = [m[r][3] for r in range(3)]
	det = (a[0][0] * (a[1][1] * a[2][2] - a[1][2] * a[2][1]) - a[0][1] * (a[1][0] * a[2][2] - a[1][2] * a[2][0])
		+ a[0][2] * (a[1][0] * a[2][1] - a[1][1] * a[2][0]))
	inv = [[(a[(c + 1) % 3][(r + 1) % 3] * a[(c + 2) % 3][(r + 2) % 3] - a[(c + 1) % 3][(r + 2) % 3] * a[(c + 2) % 3][(r + 1) % 3]) / det
		for c in range(3)] for r in range(3)]
	return [-sum(inv[r][c] * t[c] for c in range(3)) for r in range(3)]


def run_glb(path, amount):
	j, bin_ = load_glb(path)
	extras = j["asset"].setdefault("extras", {})
	if extras.get("forearms_slimmed"):
		print("already slimmed:", path)
		return
	skin = j["skins"][0]
	ibm = read(j, bin_, skin["inverseBindMatrices"])
	names = [j["nodes"][n]["name"] for n in skin["joints"]]
	pos = {nm: bind_position(ibm[k * 16:(k + 1) * 16]) for k, nm in enumerate(names)}
	fore = {names.index("lowerarm_" + s): s for s in SIDES}
	changed = done = 0
	seen = set()
	for mesh in j["meshes"]:
		for prim in mesh["primitives"]:
			at = prim["attributes"]
			if "JOINTS_0" not in at or at["POSITION"] in seen:
				continue
			seen.add(at["POSITION"])
			p = read(j, bin_, at["POSITION"])
			nr = read(j, bin_, at["NORMAL"]) if "NORMAL" in at else None
			jt = read(j, bin_, at["JOINTS_0"])
			wt = read(j, bin_, at["WEIGHTS_0"])
			hit = False
			for vi in range(len(p) // 3):
				for s in SIDES:
					w = sum(wt[vi * 4 + q] for q in range(4) if fore.get(jt[vi * 4 + q]) == s)
					if w <= 0.0:
						continue
					v = list(p[vi * 3:vi * 3 + 3])
					n = list(nr[vi * 3:vi * 3 + 3]) if nr is not None else None
					v2, n2 = slim(v, n, w, pos["lowerarm_" + s], pos["hand_" + s], amount)
					if v2 is not v:
						p[vi * 3:vi * 3 + 3] = array.array("f", v2)
						if n2 is not None:
							nr[vi * 3:vi * 3 + 3] = array.array("f", n2)
						changed += 1
						hit = True
			if hit:
				write(j, bin_, at["POSITION"], p)
				if nr is not None:
					write(j, bin_, at["NORMAL"], nr)
				acc = j["accessors"][at["POSITION"]]
				acc["min"] = [min(p[i::3]) for i in range(3)]
				acc["max"] = [max(p[i::3]) for i in range(3)]
				done += 1
	extras["forearms_slimmed"] = amount
	save_glb(path, j, bin_)
	print("slimmed %d vertices in %d meshes: %s" % (changed, done, path))


# ---- .blend -------------------------------------------------------------------------------------
def run_blend(amount):
	import bpy
	scene = bpy.context.scene
	if scene.get("forearms_slimmed"):
		print("already slimmed:", bpy.data.filepath)
		return
	arm = bpy.data.objects["Armature"]
	bones = arm.data.bones
	changed = 0
	for ob in bpy.data.objects:
		if ob.type != "MESH" or not any(m.type == "ARMATURE" and m.object == arm for m in ob.modifiers):
			continue
		assert ob.data.shape_keys is None, ob.name + " has shape keys"
		to_arm = arm.matrix_world.inverted() @ ob.matrix_world
		back = to_arm.inverted()
		groups = {ob.vertex_groups["lowerarm_" + s].index: s for s in SIDES if "lowerarm_" + s in ob.vertex_groups}
		if not groups:
			continue
		for vert in ob.data.vertices:
			for g in vert.groups:
				s = groups.get(g.group)
				if s is None or g.weight <= 0.0:
					continue
				v = to_arm @ vert.co
				v2, _ = slim(list(v), None, g.weight, list(bones["lowerarm_" + s].head_local), list(bones["hand_" + s].head_local), amount)
				vert.co = back @ type(vert.co)(v2)
				changed += 1
		ob.data.update()
	scene["forearms_slimmed"] = amount
	bpy.ops.wm.save_mainfile()
	print("slimmed %d vertices: %s" % (changed, bpy.data.filepath))


if __name__ == "__main__":
	args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
	amount = AMOUNT
	if "--amount" in args:
		k = args.index("--amount")
		amount = float(args[k + 1])
		del args[k:k + 2]
	try:
		import bpy  # noqa: F401
		inside_blender = True
	except ImportError:
		inside_blender = False
	if inside_blender:
		run_blend(amount)
	else:
		for path in args:
			run_glb(path, amount)
