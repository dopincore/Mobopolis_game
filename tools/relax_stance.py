# Blender script: rebuilds the standing clips in a calm, everyday stance.
#
# The Quaternius library's standing clips all share one fighting stance: right foot ~40 cm back and
# turned out 45 degrees, hips and chest twisted, head dipped, fists clenched. This script keeps each
# clip's upper-body acting but puts the character on two parallel feet at hip width (two-bone IK),
# squares the hips and chest, lifts the head a little and, for the idle loops, lets the arms hang
# with open hands and adds a slow weight shift, hip drop and look-around (a 10 s loop).
#
#   Blender -b source/character_male.blend -P tools/relax_stance.py -- save
#
# "save" writes the rebuilt actions back into the .blend. tools/splice_clips.py then exports them
# and copies them into assets/character_*.glb without touching anything else in that file.
import bpy, sys, math
from mathutils import Matrix, Vector, Quaternion

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

# name: (mode, options). "idle" = new 10 s loop with arms relaxed; "stance" = legs and torso only;
# "walk" = legs untouched (no foot sliding), arms closer to the body, open hands, chest and head up.
CLIPS = {
	"Idle_Loop":           ("idle", dict(width=0.0, sway=0.030, arms=True)),
	"Idle_Craftsman_Loop": ("idle", dict(width=0.02, sway=0.026, arms=True, look=6.0)),
	"Idle_Fixer_Loop":     ("idle", dict(width=-0.01, sway=0.040, bias=0.35, arms=True, look=10.0, tilt=2.5, lift=7.0, head=12.0)),
	"Idle_Dealer_Loop":    ("idle", dict(width=-0.015, sway=0.022, arms=False, look=8.0, lift=2.0)),
	"Wait_Craftsman":         ("stance", {}),
	"Wait_Dealer":            ("stance", {}),
	"Wait_LookAround":        ("stance", dict(fingers=True)),
	"Idle_TalkingPhone_Loop": ("stance", {}),
	"Idle_FoldArms_Loop":     ("stance", {}),
	"Idle_Talking_Loop":      ("stance", {}),
	"Idle_No_Loop":           ("stance", {}),
	"Yes":                    ("stance", {}),
	"Emote_Angry": ("stance", {}), "Emote_Cheer": ("stance", {}), "Emote_Laugh": ("stance", {}),
	"Emote_Sad": ("stance", {}), "Emote_Shrug": ("stance", {}), "Emote_Surprise": ("stance", {}),
	"Emote_Wave": ("stance", {}),
	"Walk_Loop":           ("walk", dict(arms_in=9.0)),
	"Walk_Craftsman_Loop": ("walk", dict(arms_in=9.0, lift=3.0, head=7.0)),
	"Walk_Fixer_Loop":     ("walk", dict(arms_in=8.0, lift=4.0, head=9.0)),
	"Walk_Dealer_Loop":    ("walk", dict(arms_in=7.0, lift=2.0, head=5.0)),
}
LOOP_FRAMES = 240          # 10 s at 24 fps; a multiple of the 60-frame source loops
TOE_OUT = math.radians(8.0)
LEG_REACH = 0.975          # straightness of the standing leg (1 = locked knee)
ARM_REACH = 0.965
FINGER_RELAX = 0.55        # 0 = the clip's fist, 1 = the rest pose's flat hand
THUMB_RELAX = 0.35

arm = bpy.data.objects["Armature"]
arm.animation_data_create()
scene = bpy.context.scene
pbones = arm.pose.bones
dbones = arm.data.bones

def depth(b):
	d = 0
	while b.parent:
		b, d = b.parent, d + 1
	return d
NAMES = sorted((b.name for b in dbones), key=lambda n: depth(dbones[n]))
PARENT = {n: (dbones[n].parent.name if dbones[n].parent else None) for n in NAMES}
REST = {n: dbones[n].matrix_local.copy() for n in NAMES}
FINGERS = [n for n in NAMES if n.split("_")[0] in ("index", "middle", "ring", "pinky", "thumb")]


def sample(act, f):
	arm.animation_data.action = act
	scene.frame_set(int(f))
	return {n: pbones[n].matrix.copy() for n in NAMES}

def rot(m):
	return m.to_3x3().normalized().to_quaternion()

def about(point, q, m):
	"""Rotate matrix m by q around a point (armature space)."""
	return Matrix.Translation(point) @ q.to_matrix().to_4x4() @ Matrix.Translation(-point) @ m

def rz(a): return Quaternion((0, 0, 1), a)
def ry(a): return Quaternion((0, 1, 0), a)
def rx(a): return Quaternion((1, 0, 0), a)

def hinge_local(act, upper, lower):
	"""The joint's bending axis in each bone's own frame, measured from a clip where it bends a lot."""
	m = sample(act, act.frame_range[0])
	h = m[upper].col[1].xyz.normalized().cross(m[lower].col[1].xyz.normalized()).normalized()
	return rot(m[upper]).inverted() @ h, rot(m[lower]).inverted() @ h

def orient(direction, hinge, k_local):
	"""Rotation that points the bone (local +Y) along direction with its bending axis on hinge."""
	y = direction.normalized()
	xt = (hinge - y * hinge.dot(y)).normalized()
	yl = Vector((0, 1, 0))
	xl = (k_local - yl * k_local.dot(yl)).normalized()
	t = Matrix((xt, y, xt.cross(y))).transposed()
	l = Matrix((xl, yl, xl.cross(yl))).transposed()
	return (t @ l.transposed()).to_quaternion()

def two_bone(h, f, a, b, pole):
	d = f - h
	ln = min(d.length, (a + b) * 0.999)
	dn = d.normalized()
	u = (pole - dn * pole.dot(dn)).normalized()
	x = (a * a - b * b + ln * ln) / (2 * ln)
	k = h + dn * x + u * math.sqrt(max(a * a - x * x, 0.0))
	return (k - h).normalized(), (h + dn * ln - k).normalized()

def compose(pos, q, scale):
	return Matrix.LocRotScale(pos, q, scale)

def yaw_of(v):
	return math.atan2(v.y, v.x)


# ---- measurements on this body ---------------------------------------------------------------
base = sample(bpy.data.actions["Idle_Loop"], 0)       # the library's stance (if not yet rebuilt)
YAW_HIP = -yaw_of(base["thigh_l"].translation - base["thigh_r"].translation)
YAW_CHEST = -yaw_of(base["upperarm_l"].translation - base["upperarm_r"].translation)
KNEE = {s: hinge_local(bpy.data.actions["Crouch_Idle_Loop"], "thigh_" + s, "calf_" + s) for s in "lr"}
ELBOW = {s: hinge_local(bpy.data.actions["Guard_Loop"], "upperarm_" + s, "lowerarm_" + s) for s in "lr"}
SEG = {}
for s in "lr":
	SEG["leg_" + s] = ((base["calf_" + s].translation - base["thigh_" + s].translation).length,
	                   (base["foot_" + s].translation - base["calf_" + s].translation).length)
	SEG["arm_" + s] = ((base["lowerarm_" + s].translation - base["upperarm_" + s].translation).length,
	                   (base["hand_" + s].translation - base["lowerarm_" + s].translation).length)
ANKLE_Z = (base["foot_l"].translation.z + base["foot_r"].translation.z) / 2
# where the hip joints sit relative to the pelvis once the hips are squared
_pq = rz(YAW_HIP)
HIP_OFS = {s: _pq @ (base["thigh_" + s].translation - base["pelvis"].translation) for s in "lr"}
PELVIS_Y = 0.02
print("RELAX yaw hip %.1f chest %.1f" % (math.degrees(YAW_HIP), math.degrees(YAW_CHEST)))


def pose_frame(src, f, mode, opt):
	"""Armature-space matrices for the rebuilt pose at output frame f (src: sampled source frame)."""
	t = f / LOOP_FRAMES if mode == "idle" else 0.0
	w = math.sin(t * math.tau)                                   # weight shift, -1..1 (+ = left foot)
	sway = (opt.get("sway", 0.0) * (w + opt.get("bias", 0.0))) if mode == "idle" else 0.0
	roll = -math.radians(2.2) * (w + opt.get("bias", 0.0)) if mode == "idle" else 0.0
	look = 0.0
	if mode == "idle":
		look = math.radians(opt.get("look", 7.0)) * (0.75 * math.sin(t * math.tau * 2 + 0.6) + 0.25 * math.sin(t * math.tau * 3 + 2.1))
	half = {s: abs(HIP_OFS[s].x) + 0.01 + opt.get("width", 0.0) for s in "lr"}

	# pelvis height: the planted leg stays just short of straight
	foot_x = {"l": half["l"], "r": -half["r"]}
	reach = (SEG["leg_l"][0] + SEG["leg_l"][1]) * LEG_REACH
	hx = HIP_OFS["l"]
	dz = math.sqrt(max(reach ** 2 - (foot_x["l"] - hx.x) ** 2 - 0.02 ** 2, 0.0))
	pelvis_z = ANKLE_Z + dz - hx.z - 0.004 * abs(w)              # tiny settle as weight moves

	new = {}
	for n in NAMES:
		p = PARENT[n]
		m = src[n] if p is None else new[p] @ (src[p].inverted() @ src[n])
		if n in FINGERS and opt.get("fingers", mode == "walk" or (mode == "idle" and opt.get("arms"))):
			rel = src[p].inverted() @ src[n]
			rest_rel = REST[p].inverted() @ REST[n]
			k = THUMB_RELAX if n.startswith("thumb") else FINGER_RELAX
			q = rot(rel).slerp(rot(rest_rel), k)
			m = new[p] @ compose(rel.to_translation(), q, rel.to_scale())
		if mode == "walk":
			h = m.to_translation()
			if n == "spine_01":
				m = about(h, rx(-math.radians(opt.get("lift", 2.5))), m)
			elif n == "neck_01":
				m = about(h, rx(-math.radians(opt.get("head", 6.0))), m)
			elif n in ("upperarm_l", "upperarm_r"):
				sign = 1 if n[-1] == "l" else -1
				m = about(h, ry(sign * math.radians(opt.get("arms_in", 6.0))), m)
		elif n == "pelvis":
			q = rz(YAW_HIP) @ ry(roll) @ rot(src[n])
			m = compose(Vector((sway, PELVIS_Y, pelvis_z)), q, src[n].to_scale())
		elif n == "spine_01":
			h = m.to_translation()
			m = about(h, rz(YAW_CHEST - YAW_HIP) @ ry(-roll * 0.75) @ rx(-math.radians(opt.get("lift", 1.5))), m)
		elif n == "neck_01":
			h = m.to_translation()
			m = about(h, rz(look) @ ry(math.radians(opt.get("tilt", 0.0))) @ rx(-math.radians(opt.get("head", 6.0))), m)
		elif n in ("thigh_l", "thigh_r"):
			s = n[-1]
			sign = 1 if s == "l" else -1
			hip = m.to_translation()
			ankle = Vector((foot_x[s], PELVIS_Y + 0.02 + (-0.015 if s == "l" else 0.02), ANKLE_Z))
			pole = Vector((sign * math.sin(TOE_OUT), -1.0, 0.0))
			a, b = SEG["leg_" + s]
			td, cd = two_bone(hip, ankle, a, b, pole)
			hinge = td.cross(cd)
			if hinge.length < 1e-4:
				hinge = Vector((1, 0, 0))
			hinge.normalize()
			m = compose(hip, orient(td, hinge, KNEE[s][0]), src[n].to_scale())
			new[n] = m
			knee = hip + td * a
			new["calf_" + s] = compose(knee, orient(cd, hinge, KNEE[s][1]), src["calf_" + s].to_scale())
			toe = src["ball_" + s].translation - src["foot_" + s].translation
			want = Vector((sign * math.sin(TOE_OUT), -math.cos(TOE_OUT), 0))
			dq = rz(yaw_of(want) - yaw_of(toe))
			new["foot_" + s] = compose(knee + cd * b, dq @ rot(src["foot_" + s]), src["foot_" + s].to_scale())
			continue
		elif n in ("calf_l", "calf_r", "foot_l", "foot_r"):
			continue                                             # set together with the thigh
		elif n in ("upperarm_l", "upperarm_r") and mode == "idle" and opt.get("arms"):
			s = n[-1]
			sign = 1 if s == "l" else -1
			sh = m.to_translation()
			swing = -0.02 * math.cos(t * math.tau)               # arms trail the weight shift a little
			d = Vector((sign * 0.12 + swing * 0.3, -0.05 + 0.02 * math.sin(t * math.tau * 2 + sign), -1.0)).normalized()
			a, b = SEG["arm_" + s]
			wrist = sh + d * (a + b) * ARM_REACH
			pole = Vector((sign * 0.35, 1.0, 0.0))
			ud, ld = two_bone(sh, wrist, a, b, pole)
			hinge = ud.cross(ld).normalized()
			m = compose(sh, orient(ud, hinge, ELBOW[s][0]), src[n].to_scale())
			new[n] = m
			new["lowerarm_" + s] = compose(sh + ud * a, orient(ld, hinge, ELBOW[s][1]), src["lowerarm_" + s].to_scale())
			continue
		elif n in ("lowerarm_l", "lowerarm_r") and n in new:
			continue
		new[n] = m
	return new


def write_action(name, frames):
	"""Replace the action called name with keys built from a list of armature-space pose dicts."""
	old = bpy.data.actions.get(name)
	act = bpy.data.actions.new(name + "__new")
	arm.animation_data.action = act
	cols = {}
	for i, pose in enumerate(frames):
		for n in NAMES:
			p = PARENT[n]
			if p is None:
				basis = REST[n].inverted() @ pose[n]
			else:
				basis = (REST[p].inverted() @ REST[n]).inverted() @ pose[p].inverted() @ pose[n]
			loc, q, sc = basis.decompose()
			prev = cols.get((n, "q"))
			if prev and prev[-1].dot(q) < 0:
				q.negate()
			cols.setdefault((n, "l"), []).append(loc)
			cols.setdefault((n, "q"), []).append(q)
			cols.setdefault((n, "s"), []).append(sc)
	for n in NAMES:
		for key, path, size in (("l", "location", 3), ("q", "rotation_quaternion", 4), ("s", "scale", 3)):
			vals = cols[(n, key)]
			for idx in range(size):
				fc = act.fcurve_ensure_for_datablock(arm, 'pose.bones["%s"].%s' % (n, path), index=idx, group_name=n)
				fc.keyframe_points.add(len(vals))
				co = []
				for fi, v in enumerate(vals):
					co += [float(fi), float(v[idx])]
				fc.keyframe_points.foreach_set("co", co)
				fc.keyframe_points.foreach_set("interpolation", [bpy.types.Keyframe.bl_rna.properties["interpolation"].enum_items["LINEAR"].value] * len(vals))
				fc.update()
	if old is not None:
		bpy.data.actions.remove(old)
	act.name = name
	act.use_fake_user = True
	act["relaxed"] = True          # running the script again leaves this clip alone
	return act


built = []
for name, (mode, opt) in CLIPS.items():
	src_act = bpy.data.actions.get(name)
	if src_act is None:
		print("RELAX missing", name)
		continue
	if src_act.get("relaxed"):
		built.append(name)
		print("RELAX already done", name)
		continue
	fs, fe = int(src_act.frame_range[0]), int(src_act.frame_range[1])
	span = fe - fs
	src_frames = [sample(src_act, fs + i) for i in range(span + 1)]
	count = LOOP_FRAMES if mode == "idle" else span
	frames = [pose_frame(src_frames[f % span if mode == "idle" else f], f, mode, opt) for f in range(count + 1)]
	write_action(name, frames)
	built.append(name)
	print("RELAX built", name, mode, count)

arm.animation_data.action = None
if "save" in ARGS:
	bpy.ops.wm.save_mainfile()
	print("RELAX saved", bpy.data.filepath)

# "export=PATH": write only the rebuilt clips (plus Sprint_Loop, untouched, as a check that the export
# matches the game file's conventions) to PATH for tools/splice_clips.py. Runs after saving, so
# removing the other actions here never reaches the .blend.
for a in ARGS:
	if a.startswith("export="):
		keep = set(built) | {"Sprint_Loop"}
		for act in list(bpy.data.actions):
			if act.name not in keep:
				bpy.data.actions.remove(act)
		bpy.ops.object.select_all(action="DESELECT")
		arm.select_set(True)
		bpy.context.view_layer.objects.active = arm
		bpy.ops.export_scene.gltf(filepath=a[7:], export_format="GLB", use_selection=True,
			export_animations=True, export_animation_mode="ACTIONS", export_force_sampling=True,
			export_frame_step=1, export_optimize_animation_size=False, export_skins=False)
		print("RELAX exported", a[7:])
