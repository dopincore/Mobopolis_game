#!/usr/bin/env python3
"""Make a character's chest smaller: the pectorals stand out less from the rib cage.

Each body vertex in front of the chest is pulled back toward the spine, but only the part of its
depth beyond BASE (the rib cage stays as it is): depth' = BASE + (depth - BASE) * (1 - amount * fade).
`fade` is 1 over the pectorals and goes smoothly to 0 toward the collar bones, the lower ribs and
the armpits, and is scaled down by how much the vertex follows the arm bones, so the shoulders and
arms keep their shape. Depth is measured from the spine (spine_02 -> neck_01) along +Z, the way the
character faces. Normals follow the squash.

    python3 tools/slim_chest.py assets/character_male_bare.glb [--amount 0.35]

amount: how much of the pectorals' depth beyond the rib cage goes (0.35 = 35 %). A file that has
already been slimmed is left alone (marked in the .glb's asset extras). Run it again after
tools/build_bare.py rebuilds the file.
"""
import array, math, os, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from slim_forearms import load_glb, save_glb, read, write, bind_position, smoothstep  # noqa: E402

AMOUNT = 0.35
BASE = 0.05                    # m in front of the spine: the rib cage, left alone
Y_IN = (1.12, 1.22)            # chest height (bind pose, m): fades in from the lower ribs...
Y_OUT = (1.44, 1.53)           # ...and out toward the collar bones
X_FULL, X_ZERO = 0.13, 0.23    # m from the middle: full over the pectorals, nothing at the armpit
ARM_BONES = ("clavicle", "upperarm", "lowerarm", "hand")


def fade(x, y):
	"""How much of the slimming applies at (x, y) on the chest."""
	tall = smoothstep(*Y_IN, y) * (1.0 - smoothstep(*Y_OUT, y))
	wide = 1.0 - smoothstep(X_FULL, X_ZERO, abs(x))
	return tall * wide


def spine_z(y, pos):
	"""Where the spine is (z) at height y, between spine_02 and neck_01."""
	a, b = pos["spine_02"], pos["neck_01"]
	t = min(max((y - a[1]) / (b[1] - a[1]), 0.0), 1.0)
	return a[2] + (b[2] - a[2]) * t


def run_glb(path, amount):
	j, bin_ = load_glb(path)
	extras = j["asset"].setdefault("extras", {})
	if extras.get("chest_slimmed"):
		print("already slimmed:", path)
		return
	skin = j["skins"][0]
	ibm = read(j, bin_, skin["inverseBindMatrices"])
	names = [j["nodes"][n]["name"] for n in skin["joints"]]
	pos = {nm: bind_position(ibm[k * 16:(k + 1) * 16]) for k, nm in enumerate(names)}
	arm = {k for k, nm in enumerate(names) if nm.rsplit("_", 1)[0] in ARM_BONES}
	changed, deepest_before, deepest_after = 0, 0.0, 0.0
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
				x, y, z = p[vi * 3:vi * 3 + 3]
				depth = z - spine_z(y, pos)
				if depth <= BASE:
					continue
				f = fade(x, y)
				if f <= 0.0:
					continue
				on_arm = sum(wt[vi * 4 + q] for q in range(4) if jt[vi * 4 + q] in arm)
				k = 1.0 - amount * f * max(0.0, 1.0 - on_arm)
				if k >= 0.9999:
					continue
				deepest_before = max(deepest_before, depth)
				new_depth = BASE + (depth - BASE) * k
				deepest_after = max(deepest_after, new_depth)
				p[vi * 3 + 2] = z + (new_depth - depth)
				if nr is not None:                       # squashed along z: the normal's z grows by 1/k
					n = [nr[vi * 3], nr[vi * 3 + 1], nr[vi * 3 + 2] / k]
					ln = math.sqrt(sum(c * c for c in n)) or 1.0
					nr[vi * 3:vi * 3 + 3] = array.array("f", [c / ln for c in n])
				changed += 1
				hit = True
			if hit:
				write(j, bin_, at["POSITION"], p)
				if nr is not None:
					write(j, bin_, at["NORMAL"], nr)
				acc = j["accessors"][at["POSITION"]]
				acc["min"] = [min(p[i::3]) for i in range(3)]
				acc["max"] = [max(p[i::3]) for i in range(3)]
	extras["chest_slimmed"] = amount
	save_glb(path, j, bin_)
	print("slimmed %d vertices, chest depth %.3f -> %.3f m: %s" % (changed, deepest_before, deepest_after, path))


if __name__ == "__main__":
	args = sys.argv[1:]
	amount = AMOUNT
	if "--amount" in args:
		k = args.index("--amount")
		amount = float(args[k + 1])
		del args[k:k + 2]
	for path in args:
		run_glb(path, amount)
