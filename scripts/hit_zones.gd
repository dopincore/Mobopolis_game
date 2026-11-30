extends RefCounted
## Where a bullet meets a body, and how that part of the body jolts.
## The body is a set of capsules laid along the bones (head, neck, chest, belly, hips, upper and lower
## arms, hands, thighs, shins, feet), read from the animated skeleton at the moment of the shot, so a
## bullet hits exactly what it passes through - an arm swinging out, a leg mid-step, a body lying down -
## and goes past through the gaps.
## A hit kicks that bone and the two above it about the bone's root, in the bullet's direction: a fast
## jolt that settles back into the animation in about half a second.
##   setup(skeleton)                       : measure the bones
##   ray(from, dir, length) -> Dictionary  : {t, point, exit, bone, zone} or {} for a miss
##   kick(bone, point, dir, strength)      : jolt that part of the body
##   apply()                               : call from AnimationMixer.mixer_applied
##   apply_still()                         : call each frame while no animation is playing (a body at rest)
##   static find(tree, from, dir, length)  : the nearest body part of anyone in the "npc" group on that line

## zone -> damage of one bullet, and how hard the part jolts
const DAMAGE := { "head": 100.0, "neck": 70.0, "chest": 40.0, "belly": 34.0, "arm": 18.0, "hand": 10.0, "leg": 24.0, "foot": 12.0 }
const JOLT := { "head": 0.5, "neck": 0.4, "chest": 0.32, "belly": 0.36, "arm": 0.75, "hand": 0.9, "leg": 0.4, "foot": 0.5 }
## [from bone, to bone ("" = along the bone for `len` m), len, radius, zone, bone the wound sits on ("" = from bone)]
const PARTS := [
	["Head", "", 0.21, 0.115, "head", ""],
	["neck_01", "Head", 0.0, 0.065, "neck", ""],
	["spine_03", "neck_01", 0.0, 0.135, "chest", ""],
	["spine_02", "spine_03", 0.0, 0.15, "chest", ""],
	["spine_01", "spine_02", 0.0, 0.145, "belly", ""],
	["pelvis", "spine_01", 0.0, 0.15, "belly", ""],
	["thigh_l", "thigh_r", 0.0, 0.13, "belly", "pelvis"],
	["upperarm_l", "lowerarm_l", 0.0, 0.055, "arm", ""],
	["upperarm_r", "lowerarm_r", 0.0, 0.055, "arm", ""],
	["lowerarm_l", "hand_l", 0.0, 0.046, "arm", ""],
	["lowerarm_r", "hand_r", 0.0, 0.046, "arm", ""],
	["hand_l", "", 0.1, 0.045, "hand", ""],
	["hand_r", "", 0.1, 0.045, "hand", ""],
	["thigh_l", "calf_l", 0.0, 0.085, "leg", ""],
	["thigh_r", "calf_r", 0.0, 0.085, "leg", ""],
	["calf_l", "foot_l", 0.0, 0.062, "leg", ""],
	["calf_r", "foot_r", 0.0, 0.062, "leg", ""],
	["foot_l", "ball_l", 0.13, 0.05, "foot", ""],
	["foot_r", "ball_r", 0.13, 0.05, "foot", ""],
]
const RISE := 0.06                    # seconds to the furthest point of the jolt
const LAST := 0.75                    # seconds until it has settled

var sk: Skeleton3D
var parts := []                       # [a, b (-1: along a), len, radius, zone, wound bone]
var kicks := []                       # {bones, axes, weights, amp, t0}
var _written := {}                    # bone -> [rotation before the jolt, rotation we set]


func setup(skeleton: Skeleton3D) -> void:
	sk = skeleton
	parts.clear()
	for p in PARTS:
		var a := sk.find_bone(p[0])
		if a < 0:
			continue
		var b := sk.find_bone(p[1]) if p[1] != "" else -1
		var w := sk.find_bone(p[5]) if p[5] != "" else a
		parts.append([a, b, p[2], p[3], p[4], w if w >= 0 else a])


func ray(from: Vector3, dir: Vector3, length: float) -> Dictionary:
	## The first body part on the line from `from` along unit `dir`, no further than `length`.
	var xf := sk.global_transform
	var found := []
	for p in parts:
		var ga := sk.get_bone_global_pose(p[0])
		var a: Vector3 = xf * ga.origin
		var b: Vector3
		if p[1] >= 0:
			b = xf * sk.get_bone_global_pose(p[1]).origin
		else:
			b = a + (xf.basis * ga.basis).y.normalized() * float(p[2])
		var e := b - a
		var ee := e.dot(e)
		if ee < 1e-8:
			continue
		# closest points between the bullet's path and the bone (Ericson, Real-Time Collision Detection 5.1.9)
		var r0 := from - a
		var bb := dir.dot(e)
		var c := dir.dot(r0)
		var f := e.dot(r0)
		var denom := ee - bb * bb
		var s := clampf((bb * f - c * ee) / denom, 0.0, length) if denom > 1e-8 else 0.0
		var t := (bb * s + f) / ee
		if t < 0.0:
			t = 0.0
			s = clampf(-c, 0.0, length)
		elif t > 1.0:
			t = 1.0
			s = clampf(bb - c, 0.0, length)
		var on_ray := from + dir * s
		var on_bone := a + e * t
		var d := on_ray.distance_to(on_bone)
		var r: float = p[3]
		if d >= r:
			continue
		# into and out of the capsule along the path
		var cos_th := absf(dir.dot(e / sqrt(ee)))
		var half := sqrt(r * r - d * d) / maxf(sqrt(maxf(0.0, 1.0 - cos_th * cos_th)), 0.35)
		var t_in := maxf(s - half, 0.0)
		if t_in < length:
			found.append({ "t": t_in, "point": from + dir * t_in, "exit": from + dir * (s + half), "bone": p[5], "zone": p[4], "centre": d / r })
	if found.is_empty():
		return {}
	# The capsules overlap at the joints (the belly's round end pokes up into the chest). Of the parts the
	# bullet enters within a few centimetres of the first, take the one it goes through most centrally.
	var first := INF
	for h in found:
		first = minf(first, h.t)
	var best := {}
	for h in found:
		if h.t < first + 0.1 and (best.is_empty() or h.centre < best.centre):
			best = h
	return best


static func find(tree: SceneTree, from: Vector3, dir: Vector3, length: float) -> Dictionary:
	var best := {}
	var best_t := length
	for n in tree.get_nodes_in_group("npc"):
		if not ("zones" in n) or n.zones == null or n.zones.sk == null:
			continue
		var c: Vector3 = n.global_position + Vector3(0, 0.9, 0)
		var w := c - from
		var t := w.dot(dir)
		if t < -1.0 or t > best_t + 1.2 or (w - dir * t).length() > 1.7:
			continue                                   # nowhere near the line
		var h: Dictionary = n.zones.ray(from, dir, best_t)
		if not h.is_empty() and h.t < best_t:
			best_t = h.t
			best = h
			best["who"] = n
	return best


# ------------------------------------------------------------------ the jolt

func kick(bone: int, point: Vector3, dir: Vector3, strength: float) -> void:
	## Swing `bone` and its two parents about their roots so the hit spot moves along `dir`.
	if bone < 0:
		return
	var inv := sk.global_transform.affine_inverse()
	var p := inv * point
	var d := (inv.basis * dir).normalized()
	var bones := []
	var axes := []
	var weights := []
	var b := bone
	var w := 1.0
	for i in 3:
		if b < 0 or sk.get_bone_parent(b) < 0:
			break                                       # never the root: the whole body would turn
		var o := sk.get_bone_global_pose(b).origin
		var lever := p - o
		var axis := lever.cross(d)
		if axis.length() < lever.length() * 0.15:
			axis = Vector3.UP.cross(d)                  # hit straight on the joint: tip it over
		if axis.length() > 1e-6:
			bones.append(b)
			axes.append(axis.normalized())
			weights.append(w)
		w *= 0.5
		b = sk.get_bone_parent(b)
	if bones.is_empty():
		return
	kicks.append({ "bones": bones, "axes": axes, "weights": weights, "amp": strength * randf_range(0.85, 1.15), "t0": Time.get_ticks_msec() * 0.001 })
	if kicks.size() > 6:
		kicks.pop_front()


func apply() -> void:
	## the animation has just set the pose: add the jolts on top
	_undo()
	_apply_kicks()


func apply_still() -> void:
	## no animation is running (a body lying still): the same, from the pose it rests in
	if kicks.is_empty() and _written.is_empty():
		return
	_undo()
	_apply_kicks()


func _undo() -> void:
	## Take last frame's jolt back off any bone the animation did not set again this frame
	## (bones it does not key, or every bone while it is stopped) - otherwise the jolts would pile up.
	for b in _written:
		var w: Array = _written[b]
		if sk.get_bone_pose_rotation(b).is_equal_approx(w[1]):
			sk.set_bone_pose_rotation(b, w[0])
	_written.clear()


func _apply_kicks() -> void:
	if kicks.is_empty():
		return
	var now := Time.get_ticks_msec() * 0.001
	var turn := {}                                    # bone -> rotation vector (axis * angle)
	var i := kicks.size() - 1
	while i >= 0:
		var k: Dictionary = kicks[i]
		var t: float = now - k.t0
		if t > LAST:
			kicks.remove_at(i)
			i -= 1
			continue
		# out fast, a slight swing back past the start, then still
		var x := t / RISE
		var env := x * exp(1.0 - x) - 0.12 * sin(clampf((t - RISE * 2.0) / (LAST - RISE * 2.0), 0.0, 1.0) * PI)
		for j in k.bones.size():
			var b: int = k.bones[j]
			turn[b] = turn.get(b, Vector3.ZERO) + (k.axes[j] as Vector3) * float(k.weights[j]) * float(k.amp) * env
		i -= 1
	# parents first, so each bone turns on top of the bone it hangs from
	var order := turn.keys()
	order.sort_custom(func(p: int, q: int) -> bool: return _depth(p) < _depth(q))
	for b in order:
		var v: Vector3 = turn[b]
		var ang := v.length()
		if ang < 1e-4:
			continue
		var g := sk.get_bone_global_pose(b).basis.orthonormalized()
		var parent := sk.get_bone_parent(b)
		var pg := sk.get_bone_global_pose(parent).basis.orthonormalized() if parent >= 0 else Basis()
		var before := sk.get_bone_pose_rotation(b)
		var now_q := (pg.inverse() * (Basis(v / ang, ang) * g)).get_rotation_quaternion()
		sk.set_bone_pose_rotation(b, now_q)
		_written[b] = [before, sk.get_bone_pose_rotation(b)]


func _depth(b: int) -> int:
	var n := 0
	while b >= 0:
		b = sk.get_bone_parent(b)
		n += 1
	return n
