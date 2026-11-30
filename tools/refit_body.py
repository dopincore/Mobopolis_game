# Blender script: put the original Quaternius body back under the outfits and refit the clothes.
#
#   Blender -b source/character_male.blend -P tools/refit_body.py -- \
#       pack="<...>/Universal Base Characters[Standard]" export=assets/character_male.glb
#
# 1. The body mesh is replaced by the pack's body, unchanged (same skeleton, same rest pose), and
#    the skin, hair and eye textures are reloaded from the pack at full resolution (2048).
# 2. Skin that every outfit hides (Craftsman, Fixer, Dealer and the suit) is removed, keeping a
#    border of two face rings under each opening, so nothing can show through the cloth when the
#    character moves. Head, hands and feet always stay.
# 3. Clothes are pushed out wherever the body would come through them (collar, cuffs, hems),
#    and layered pieces (shirt under jacket, tie on shirt) are pushed out of the layer beneath.
# 4. The .blend is saved; with export=PATH the character .glb is written too.
# A .blend that already has the pack body is left alone (scene property "pack_body").
import bpy, bmesh, sys, os, math
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ARGS = dict(a.split("=", 1) for a in (sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []) if "=" in a)
PACK = ARGS["pack"]
SETS = ("Craftsman", "Fixer", "Dealer", "Suit")
KEEP_BONES = ("Head", "neck_01", "hand_", "index_", "middle_", "ring_", "pinky_", "thumb_")
MARGIN = 0.004        # cloth stays at least this far outside the skin
BORDER_RINGS = 2
ISLAND = 120           # visible skin islands smaller than this (vertices) count as hidden
LAYERS = [("Suit_Jacket", ["Suit_Shirt"]), ("Suit_Tie", ["Suit_Shirt"]), ("Dealer_Tie", ["Dealer_Top"])]

scene = bpy.context.scene
arm = bpy.data.objects["Armature"]


def body_object():
	for o in bpy.data.objects:
		if o.type == "MESH" and any(m and m.name.startswith("MI_Superhero") for m in o.data.materials):
			return o
	raise RuntimeError("no body mesh")


def world_tree(objs):
	bm = bmesh.new()
	for o in objs:
		me = o.data.copy()
		me.transform(o.matrix_world)
		bm.from_mesh(me)
		bpy.data.meshes.remove(me)
	bm.normal_update()
	tree = BVHTree.FromBMesh(bm)
	bm.free()
	return tree


def main_bone(o, v):
	g = max(v.groups, key=lambda g: g.weight, default=None)
	return o.vertex_groups[g.group].name if g else ""


def swap_body(old):
	gender = "Male" if "Male" in old.name else "Female"
	before = set(bpy.data.objects)
	bpy.ops.import_scene.gltf(filepath=os.path.join(PACK, "Base Characters", "Godot - UE", "Superhero_%s_FullBody.gltf" % gender))
	new_objs = [o for o in bpy.data.objects if o not in before]
	pack_arm = next(o for o in new_objs if o.type == "ARMATURE")
	for b in arm.data.bones:                                   # the rig must be the same one
		pb = pack_arm.data.bones[b.name]
		assert (pb.head_local - b.head_local).length < 1e-4 and (pb.tail_local - b.tail_local).length < 1e-4, b.name
	body = max((o for o in new_objs if o.type == "MESH"), key=lambda o: len(o.data.vertices))
	mw = body.matrix_world.copy()
	body.parent = arm
	body.matrix_world = mw
	for m in body.modifiers:
		if m.type == "ARMATURE":
			m.object = arm
	body.data.materials.clear()
	for m in old.data.materials:
		body.data.materials.append(m)
	for p in body.data.polygons:
		p.material_index = 0
	for c in list(body.users_collection):
		c.objects.unlink(body)
	for c in old.users_collection:
		c.objects.link(body)
	name = old.name
	bpy.data.objects.remove(old)
	body.name = name
	body.data.name = name
	for o in new_objs:
		if o is not body:
			bpy.data.objects.remove(o)
	for coll in (bpy.data.meshes, bpy.data.materials, bpy.data.armatures, bpy.data.images):
		for d in list(coll):
			if d.users == 0:
				coll.remove(d)
	print("REFIT body", name, len(body.data.vertices), "verts")
	return body


def full_res_textures():
	folder = os.path.join(PACK, "Base Characters", "Godot - UE")
	for img in bpy.data.images:
		path = os.path.join(folder, img.name + ".png")
		if img.size[0] == 0 or not os.path.exists(path):
			continue
		if img.packed_file:
			img.unpack(method="REMOVE")
		img.filepath = path
		img.reload()
		img.pack()
		print("REFIT texture", img.name, tuple(img.size))


def outfit_objects(set_name):
	return [o for o in bpy.data.objects if o.type == "MESH" and o.name.startswith(set_name + "_")
		and not o.name.endswith(("_Hat", "_Buttons"))]


def trim_hidden(body):
	trees = {s: world_tree(outfit_objects(s)) for s in SETS}
	me = body.data
	hidden = []
	for v in me.vertices:
		if main_bone(body, v).startswith(KEEP_BONES):
			hidden.append(False)
			continue
		p = body.matrix_world @ v.co
		n = (body.matrix_world.to_3x3() @ v.normal).normalized()
		ok = True
		for s, t in trees.items():
			hit = t.ray_cast(p + n * 0.001, n, 0.10)[0] is not None
			if not hit:                                        # skin already through the cloth?
				hit = t.ray_cast(p, -n, 0.03)[0] is not None
			if not hit:
				ok = False
				break
		hidden.append(ok)
	# A ray now and then slips through a gap between garments; clean the mask on the surface
	# (UV-seam copies of a vertex count as one) so lone misses don't leave patches of skin.
	from collections import defaultdict
	adj = defaultdict(set)
	for e in me.edges:
		a, b = e.vertices
		adj[a].add(b)
		adj[b].add(a)
	same = defaultdict(list)
	for v in me.vertices:
		same[(round(v.co.x, 5), round(v.co.y, 5), round(v.co.z, 5))].append(v.index)
	for g in same.values():
		for i in g:
			adj[i].update(j for j in g if j != i)
	keep = [main_bone(body, v).startswith(KEEP_BONES) for v in me.vertices]
	for _ in range(2):                                          # majority vote with the neighbours
		hidden = [h if keep[i] or not adj[i] else
			(sum(hidden[j] for j in adj[i]) + hidden[i]) * 2 > len(adj[i]) + 1
			for i, h in enumerate(hidden)]
	seen = set()
	for i in range(len(hidden)):                                # small visible islands away from head and hands
		if hidden[i] or i in seen:
			continue
		comp, stack = [], [i]
		seen.add(i)
		while stack:
			k = stack.pop()
			comp.append(k)
			for j in adj[k]:
				if not hidden[j] and j not in seen:
					seen.add(j)
					stack.append(j)
		if len(comp) < ISLAND and not any(keep[k] for k in comp):
			for k in comp:
				hidden[k] = True
	bm = bmesh.new()
	bm.from_mesh(me)
	bm.verts.ensure_lookup_table()
	drop = {f for f in bm.faces if all(hidden[v.index] for v in f.verts)}
	for _ in range(BORDER_RINGS):                              # keep skin a little way under each opening
		edge = {f for f in drop if any(g not in drop for v in f.verts for g in v.link_faces)}
		drop -= edge
	bmesh.ops.delete(bm, geom=list(drop), context="FACES")
	loose = [v for v in bm.verts if not v.link_faces]
	bmesh.ops.delete(bm, geom=loose, context="VERTS")
	bm.to_mesh(me)
	bm.free()
	me.update()
	print("REFIT trimmed", len(drop), "hidden faces;", len(me.vertices), "verts left")


def push_out(cloth, under_objs, margin=MARGIN, reach=0.025):
	tree = world_tree(under_objs)
	me = cloth.data
	inv = cloth.matrix_world.inverted()
	disp = {}
	for v in me.vertices:
		p = cloth.matrix_world @ v.co
		loc, nrm, _, dist = tree.find_nearest(p, reach)
		if loc is None:
			continue
		s = (p - loc).dot(nrm)
		# only real contact: the nearest point lies inside a face (not on the open edge left where
		# skin was trimmed), so the offset runs along that face's normal
		if s < margin and (dist < 1e-4 or abs(s) > 0.8 * dist):
			disp[v.index] = nrm * (margin - s)
	if not disp:
		return 0.0
	nbr = {v.index: [] for v in me.vertices}
	for e in me.edges:
		a, b = e.vertices
		nbr[a].append(b)
		nbr[b].append(a)
	field = {i: disp.get(i, Vector()) for i in nbr}
	for _ in range(6):                                         # spread so the cloth bulges smoothly
		nxt = {}
		for i, d in field.items():
			if not nbr[i]:
				nxt[i] = d
				continue
			avg = sum((field[j] for j in nbr[i]), Vector()) / len(nbr[i])
			nxt[i] = d if d.length >= avg.length * 0.85 else avg * 0.85
		field = nxt
	worst = 0.0
	for i, d in field.items():
		if d.length > 1e-6:
			v = me.vertices[i]
			v.co = inv @ (cloth.matrix_world @ v.co + d)
			worst = max(worst, d.length)
	me.update()
	return worst


if True:
	if scene.get("pack_body"):
		print("REFIT already done:", bpy.data.filepath)
	else:
		old = body_object()
		body = swap_body(old)
		full_res_textures()
		trim_hidden(body)
		for o in sorted(bpy.data.objects, key=lambda o: o.name):
			if o.type == "MESH" and o.name.split("_")[0] in SETS and not o.name.endswith(("_Hat", "_Buttons")):
				w = push_out(o, [body])
				if w:
					print("REFIT pushed %-16s out of the body by up to %.1f mm" % (o.name, w * 1000))
		for outer, inner in LAYERS:
			if outer in bpy.data.objects:
				w = push_out(bpy.data.objects[outer], [bpy.data.objects[n] for n in inner], margin=0.002, reach=0.03)
				if w:
					print("REFIT pushed %-16s out of %s by up to %.1f mm" % (outer, ",".join(inner), w * 1000))
		scene["pack_body"] = True
		bpy.ops.wm.save_mainfile()
		print("REFIT saved", bpy.data.filepath)
	if "export" in ARGS:
		path = os.path.abspath(ARGS["export"])
		bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_animations=True,
			export_animation_mode="ACTIONS", export_force_sampling=True, export_frame_step=1,
			export_optimize_animation_size=False, export_vertex_color="ACTIVE", export_all_vertex_colors=True)
		# keep the marks the other tools use to avoid running twice on this .glb
		sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() else "tools")
		from slim_forearms import load_glb, save_glb
		j, bin_ = load_glb(path)
		extras = j["asset"].setdefault("extras", {})
		if scene.get("forearms_slimmed"):
			extras["forearms_slimmed"] = scene["forearms_slimmed"]
		extras["pack_body"] = True
		save_glb(path, j, bin_)
		print("REFIT exported", path)
