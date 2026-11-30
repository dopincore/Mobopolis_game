# Blender script: the player character exactly as the Quaternius pack ships it, without clothes.
#
#   Blender -b source/character_male.blend -P tools/build_bare.py -- \
#       pack="<...>/Universal Base Characters[Standard]" export=assets/character_male_bare.glb back=0.1
#
# Takes the game's skeleton, animations and hair from the .blend, removes every outfit and the
# trimmed body, and adds the pack's body, eyes and eyebrows unchanged (full body, the pack's own
# materials and full-resolution textures). The .blend is not saved.
# back=0.1 makes the back and shoulders 10 % slimmer (see narrow_back).
import bpy, sys, os

ARGS = dict(a.split("=", 1) for a in (sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []) if "=" in a)
PACK = ARGS["pack"]
FOLDER = os.path.join(PACK, "Base Characters", "Godot - UE")
KEEP = {"Hair"}                       # the pack hairstyle this body already wears

arm = bpy.data.objects["Armature"]
female = any(o.name.startswith("Superhero_Female") for o in bpy.data.objects)
for o in list(bpy.data.objects):
	if o.type == "MESH" and o.name not in KEEP:
		bpy.data.objects.remove(o)

before = set(bpy.data.objects)
bpy.ops.import_scene.gltf(filepath=os.path.join(FOLDER, "Superhero_%s_FullBody.gltf" % ("Female" if female else "Male")))
new = [o for o in bpy.data.objects if o not in before]
pack_arm = next(o for o in new if o.type == "ARMATURE")
for b in arm.data.bones:              # same rig, same rest pose, or the animations would not fit
	pb = pack_arm.data.bones[b.name]
	assert (pb.head_local - b.head_local).length < 1e-4 and (pb.tail_local - b.tail_local).length < 1e-4, b.name
for o in new:
	if o.type != "MESH" or o.name.startswith("Icosphere"):   # the helper sphere that ships in the file
		continue
	mw = o.matrix_world.copy()
	o.parent = arm
	o.matrix_world = mw
	for m in o.modifiers:
		if m.type == "ARMATURE":
			m.object = arm
	for c in list(o.users_collection):
		c.objects.unlink(o)
	arm.users_collection[0].objects.link(o)
	print("BARE mesh", o.name, len(o.data.vertices), [m.name for m in o.data.materials])
for o in new:
	if o.type == "ARMATURE" or o.name.startswith("Icosphere"):
		bpy.data.objects.remove(o)


def smoothstep(a, b, x):
	t = min(max((x - a) / (b - a), 0.0), 1.0)
	return t * t * (3 - 2 * t)


def narrow_back(body, amount):
	"""A slimmer back: lats narrower, upper back and traps flatter, shoulder caps slimmer.
	Only vertices move (by how much they follow the torso / upper-arm bones); no joint moves, so the
	animations and anything held in the hands fit as before. Heights come from this body's bones."""
	from mathutils import Vector
	bones = arm.data.bones
	z_waist = bones["spine_02"].head_local.z
	z_arm = bones["upperarm_l"].head_local.z
	y_spine = (bones["spine_02"].head_local.y + bones["spine_03"].tail_local.y) / 2
	torso = {"spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r"}
	me = body.data
	groups = {g.index: g.name for g in body.vertex_groups}
	corner = [Vector(c.vector) for c in me.corner_normals]
	moved = {}
	for v in me.vertices:
		w = {groups[g.group]: g.weight for g in v.groups if g.group in groups}
		wt = sum(w.get(n, 0.0) for n in torso)
		p = v.co.copy()
		sx = sy = 1.0
		if wt > 0.0:
			lats = smoothstep(z_waist, z_waist + 0.10, p.z) * (1.0 - smoothstep(z_arm - 0.08, z_arm, p.z))
			upper = smoothstep(z_waist + 0.02, z_waist + 0.14, p.z) * (1.0 - smoothstep(z_arm + 0.04, z_arm + 0.14, p.z))
			sx = 1.0 - amount * lats * wt
			p.x *= sx
			if p.y > y_spine:                                         # the back half only
				sy = 1.0 - 1.2 * amount * upper * wt
				p.y = y_spine + (p.y - y_spine) * sy
		shoulder = None
		for s in ("l", "r"):
			wa = w.get("upperarm_" + s, 0.0)
			if wa <= 0.0:
				continue
			h, t = bones["upperarm_" + s].head_local, bones["upperarm_" + s].tail_local
			ax = (t - h).normalized()
			d = p - h
			along = d.dot(ax) / (t - h).length
			k = 1.0 - amount * wa * smoothstep(-0.25, -0.05, along) * (1.0 - smoothstep(0.2, 0.45, along))
			p = h + ax * d.dot(ax) + (d - ax * d.dot(ax)) * k
			shoulder = (ax, k)
		if p != v.co:
			moved[v.index] = (sx, sy, shoulder)
			v.co = p
	for li, loop in enumerate(me.loops):                              # keep the shading right
		m = moved.get(loop.vertex_index)
		if m is None:
			continue
		sx, sy, shoulder = m
		n = corner[li]
		n = Vector((n.x / sx, n.y / sy, n.z))
		if shoulder:
			ax, k = shoulder
			n = ax * n.dot(ax) + (n - ax * n.dot(ax)) / k
		corner[li] = n.normalized()
	me.normals_split_custom_set(corner)
	me.update()
	print("BARE narrowed back of", body.name, "on", len(moved), "vertices by", amount)


if float(ARGS.get("back", 0)) > 0:
	body = next(o for o in bpy.data.objects if o.type == "MESH" and any(m and m.name.startswith("MI_Superhero") for m in o.data.materials))
	narrow_back(body, float(ARGS["back"]))

# a few image references in the pack's .gltf name files that are not in the folder ("X_png.png");
# point them at the file that is there ("X.png"), and load everything at full resolution
for img in bpy.data.images:
	path = bpy.path.abspath(img.filepath)
	if img.packed_file is None and not os.path.exists(path):
		alt = path.replace("_png.png", ".png")
		if os.path.exists(alt):
			img.filepath = alt
			img.reload()
	if img.users and img.packed_file is None and os.path.exists(bpy.path.abspath(img.filepath)):
		img.pack()

out = os.path.abspath(ARGS["export"])
bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_animations=True,
	export_animation_mode="ACTIONS", export_force_sampling=True, export_frame_step=1,
	export_optimize_animation_size=False, export_vertex_color="ACTIVE", export_all_vertex_colors=True)
print("BARE exported", out)
