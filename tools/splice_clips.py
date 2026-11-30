#!/usr/bin/env python3
"""Replace animations in a game .glb with same-named animations from another .glb.

    python3 tools/splice_clips.py clips.glb assets/character_male.glb [--check Walk_Loop]

Meshes, materials, textures, skins and every other animation stay as they are; only the named clips
change. Channels are matched to the game file's skeleton by bone name. The binary chunk is rebuilt
without the replaced clips' old data. With --check NAME, NAME is compared to the game file's own
copy instead of being copied (a guard that both files use the same export conventions).
"""
import json, struct, sys, array

COMPONENTS = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}
SIZES = {5120: 1, 5121: 1, 5122: 2, 5123: 2, 5125: 4, 5126: 4}


def load(path):
	b = open(path, "rb").read()
	magic, _, _ = struct.unpack("<III", b[:12])
	assert magic == 0x46546C67, path + " is not a .glb"
	jl = struct.unpack("<I", b[12:16])[0]
	j = json.loads(b[20:20 + jl])
	off = 20 + jl
	bl = struct.unpack("<I", b[off:off + 4])[0]
	return j, b[off + 8:off + 8 + bl]


def accessor_bytes(j, bin_, i):
	a = j["accessors"][i]
	v = j["bufferViews"][a["bufferView"]]
	assert "sparse" not in a and not v.get("byteStride"), "unexpected accessor layout"
	start = v.get("byteOffset", 0) + a.get("byteOffset", 0)
	return bin_[start:start + a["count"] * COMPONENTS[a["type"]] * SIZES[a["componentType"]]]


def floats(j, bin_, i):
	f = array.array("f")
	f.frombytes(accessor_bytes(j, bin_, i))
	return f


def joint_nodes(j):
	names = {}
	for skin in j.get("skins", []):
		for n in skin["joints"]:
			names.setdefault(j["nodes"][n]["name"], n)
	return names


def main():
	args = sys.argv[1:]
	check = None
	if "--check" in args:
		k = args.index("--check")
		check = args[k + 1]
		del args[k:k + 2]
	src_path, dst_path = args
	s, sbin = load(src_path)
	d, dbin = load(dst_path)
	d_index = {a["name"]: i for i, a in enumerate(d["animations"])}
	joints = joint_nodes(d)
	new_data = bytearray(dbin)
	new_views, new_accs = [], []

	def add(acc_i):
		raw = accessor_bytes(s, sbin, acc_i)
		while len(new_data) % 4:
			new_data.append(0)
		view = {"buffer": 0, "byteOffset": len(new_data), "byteLength": len(raw)}
		new_data.extend(raw)
		new_views.append(view)
		a = dict(s["accessors"][acc_i])
		a.pop("byteOffset", None)
		a["bufferView"] = len(d["bufferViews"]) + len(new_views) - 1
		new_accs.append(a)
		return len(d["accessors"]) + len(new_accs) - 1

	if check:
		sa = next(a for a in s["animations"] if a["name"] == check)
		da = d["animations"][d_index[check]]
		def table(j, b, a):
			return {(j["nodes"][c["target"]["node"]]["name"], c["target"]["path"]):
				(floats(j, b, a["samplers"][c["sampler"]]["input"]), floats(j, b, a["samplers"][c["sampler"]]["output"]))
				for c in a["channels"]}
		ts, td = table(s, sbin, sa), table(d, dbin, da)
		assert set(ts) == set(td), "check clip: channel sets differ"
		worst = max(max(abs(x - y) for x, y in zip(ts[k][i], td[k][i])) for k in ts for i in (0, 1))
		assert worst < 1e-4, "check clip differs by %g: export conventions do not match" % worst
		print("check %s: identical (max diff %g)" % (check, worst))

	replaced = []
	for sa in s["animations"]:
		name = sa["name"]
		if name == check:
			continue
		if name not in d_index:
			print("skip (not in game file):", name)
			continue
		samplers, cache = [], {}
		for smp in sa["samplers"]:
			for key in ("input", "output"):
				if smp[key] not in cache:
					cache[smp[key]] = add(smp[key])
			samplers.append({"input": cache[smp["input"]], "output": cache[smp["output"]],
				"interpolation": smp.get("interpolation", "LINEAR")})
		channels = []
		for c in sa["channels"]:
			bone = s["nodes"][c["target"]["node"]]["name"]
			assert bone in joints, "bone %s not in the game file's skeleton" % bone
			channels.append({"sampler": c["sampler"], "target": {"node": joints[bone], "path": c["target"]["path"]}})
		d["animations"][d_index[name]] = {"name": name, "channels": channels, "samplers": samplers}
		replaced.append(name)

	d["bufferViews"] += new_views
	d["accessors"] += new_accs
	compact(d, bytes(new_data), dst_path)
	print("replaced %d clips in %s" % (len(replaced), dst_path))


def compact(j, bin_, path):
	"""Drop accessors and buffer views nothing refers to any more, then write the .glb."""
	used_acc = set()
	for m in j.get("meshes", []):
		for p in m["primitives"]:
			used_acc.update(p.get("attributes", {}).values())
			if "indices" in p:
				used_acc.add(p["indices"])
			for t in p.get("targets", []):
				used_acc.update(t.values())
	for sk in j.get("skins", []):
		if "inverseBindMatrices" in sk:
			used_acc.add(sk["inverseBindMatrices"])
	for a in j.get("animations", []):
		for smp in a["samplers"]:
			used_acc.update((smp["input"], smp["output"]))
	acc_map = {old: new for new, old in enumerate(sorted(used_acc))}
	used_views = {j["accessors"][i]["bufferView"] for i in used_acc}
	used_views.update(img["bufferView"] for img in j.get("images", []) if "bufferView" in img)
	view_map, views, out = {}, [], bytearray()
	for old in sorted(used_views):
		v = dict(j["bufferViews"][old])
		start = v.get("byteOffset", 0)
		while len(out) % 16:
			out.append(0)
		chunk = bin_[start:start + v["byteLength"]]
		v["byteOffset"] = len(out)
		out.extend(chunk)
		view_map[old] = len(views)
		views.append(v)
	accs = []
	for old in sorted(used_acc):
		a = dict(j["accessors"][old])
		a["bufferView"] = view_map[a["bufferView"]]
		accs.append(a)
	j["accessors"], j["bufferViews"] = accs, views
	for m in j.get("meshes", []):
		for p in m["primitives"]:
			p["attributes"] = {k: acc_map[v] for k, v in p.get("attributes", {}).items()}
			if "indices" in p:
				p["indices"] = acc_map[p["indices"]]
			if "targets" in p:
				p["targets"] = [{k: acc_map[v] for k, v in t.items()} for t in p["targets"]]
	for sk in j.get("skins", []):
		if "inverseBindMatrices" in sk:
			sk["inverseBindMatrices"] = acc_map[sk["inverseBindMatrices"]]
	for a in j.get("animations", []):
		for smp in a["samplers"]:
			smp["input"], smp["output"] = acc_map[smp["input"]], acc_map[smp["output"]]
	for img in j.get("images", []):
		if "bufferView" in img:
			img["bufferView"] = view_map[img["bufferView"]]
	while len(out) % 4:
		out.append(0)
	j["buffers"] = [{"byteLength": len(out)}]
	js = json.dumps(j, separators=(",", ":")).encode()
	js += b" " * (-len(js) % 4)
	total = 12 + 8 + len(js) + 8 + len(out)
	with open(path, "wb") as f:
		f.write(struct.pack("<III", 0x46546C67, 2, total))
		f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
		f.write(struct.pack("<II", len(out), 0x004E4942) + out)


if __name__ == "__main__":
	main()
