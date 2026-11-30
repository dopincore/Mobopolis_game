extends RefCounted
## Keeps hands and forearms out of the body.
## The animations were made for a bare, average figure; with a wider build or thicker clothes the same
## pose can sink a fist into the hip or a hand into the thigh. After every animation frame this
## measures how deep the hand, wrist and forearm are inside the torso or a thigh and swings the upper
## arm just far enough to bring them back to the surface - so a hand "on the hip" rests on the hip.
##   setup(skeleton, meshes) : measure the body (skin + the clothes that are showing) in its rest pose
##   apply()                 : call from AnimationMixer.mixer_applied

const SLICE := 0.04
const HAND_R := 0.042
const ARM_R := 0.04
var sk: Skeleton3D
var ok := false
var y0 := 0.0
var slices := []                    # per height: [centre x, centre z, half width, half depth]
var seg := []                       # torso bones, bottom to top: [bone, rest y]
var thigh := {}                     # side -> [thigh bone, calf bone, radius at the hip, radius at the knee]
var arm := {}                       # side -> [upperarm, lowerarm, hand, finger base or -1]
var rest := {}                      # bone -> rest global transform


func _rest_global(b: int) -> Transform3D:
	var t := sk.get_bone_rest(b)
	var p := sk.get_bone_parent(b)
	while p >= 0:
		t = sk.get_bone_rest(p) * t
		p = sk.get_bone_parent(p)
	return t


func setup(skeleton: Skeleton3D, meshes: Array) -> void:
	sk = skeleton
	ok = false
	var names := ["pelvis", "spine_01", "spine_02", "spine_03"]
	for n in names + ["thigh_l", "thigh_r", "calf_l", "calf_r", "upperarm_l", "upperarm_r", "lowerarm_l", "lowerarm_r", "hand_l", "hand_r", "neck_01"]:
		if sk.find_bone(n) < 0:
			return
		rest[sk.find_bone(n)] = _rest_global(sk.find_bone(n))
	seg.clear()
	for n in names:
		seg.append([sk.find_bone(n), (rest[sk.find_bone(n)] as Transform3D).origin.y])
	var torso := {}
	for n in names:
		torso[sk.find_bone(n)] = true
	var top: float = (rest[sk.find_bone("neck_01")] as Transform3D).origin.y - 0.05
	y0 = (rest[sk.find_bone("pelvis")] as Transform3D).origin.y - 0.10
	var count := int(ceil((top - y0) / SLICE))
	var lo := []
	var hi := []
	for i in count:
		lo.append(Vector2(9, 9))
		hi.append(Vector2(-9, -9))
	var th := { "l": [sk.find_bone("thigh_l"), [0.0, 0.0], [0, 0]], "r": [sk.find_bone("thigh_r"), [0.0, 0.0], [0, 0]] }
	for mi in meshes:
		var m: MeshInstance3D = mi
		if m.mesh == null or m.skin == null:
			continue
		var bind := []
		for k in m.skin.get_bind_count():
			var bn := m.skin.get_bind_name(k)
			bind.append(sk.find_bone(bn) if bn != &"" else m.skin.get_bind_bone(k))
		for s in m.mesh.get_surface_count():
			var arr: Array = m.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var bones = arr[Mesh.ARRAY_BONES]
			var weights = arr[Mesh.ARRAY_WEIGHTS]
			if bones == null or weights == null:
				continue
			var per: int = bones.size() / verts.size()
			for v in verts.size():
				var best := 0
				for k in per:
					if weights[v * per + k] > weights[v * per + best]:
						best = k
				var b: int = bind[bones[v * per + best]]
				var p: Vector3 = m.transform * verts[v]
				if torso.has(b):
					var i := int((p.y - y0) / SLICE)
					if i >= 0 and i < count:
						lo[i] = (lo[i] as Vector2).min(Vector2(p.x, p.z))
						hi[i] = (hi[i] as Vector2).max(Vector2(p.x, p.z))
				else:
					for sd in th:
						if b == th[sd][0]:
							var a: Vector3 = (rest[b] as Transform3D).origin
							var knee: Vector3 = (rest[sk.find_bone("calf_" + sd)] as Transform3D).origin
							var ax := (knee - a).normalized()
							var t := (p - a).dot(ax) / a.distance_to(knee)
							var rad := ((p - a) - ax * (p - a).dot(ax)).length()
							var half := 0 if t < 0.5 else 1
							th[sd][1][half] += rad
							th[sd][2][half] += 1
	slices.clear()
	for i in count:
		if (hi[i] as Vector2).x < (lo[i] as Vector2).x:
			slices.append(slices[-1] if slices.size() > 0 else [0.0, 0.0, 0.0, 0.0])
			continue
		var c: Vector2 = ((lo[i] as Vector2) + (hi[i] as Vector2)) * 0.5
		var r: Vector2 = ((hi[i] as Vector2) - (lo[i] as Vector2)) * 0.5
		slices.append([c.x, c.y, r.x, r.y])
	if slices.size() < 3:
		return
	for sd in th:
		var r_top: float = th[sd][1][0] / maxf(1.0, th[sd][2][0]) * 1.25       # mean -> near the outside
		var r_bot: float = th[sd][1][1] / maxf(1.0, th[sd][2][1]) * 1.25
		thigh[sd] = [th[sd][0], sk.find_bone("calf_" + sd), maxf(r_top, 0.07), maxf(r_bot, 0.05)]
		arm[sd] = [sk.find_bone("upperarm_" + sd), sk.find_bone("lowerarm_" + sd), sk.find_bone("hand_" + sd), sk.find_bone("middle_01_" + sd)]
	ok = true


func _torso_push(p: Vector3, radius: float) -> Vector3:
	## how far (and which way) a point must move to be outside the torso; ZERO if it already is
	var q := p
	var bone: int = seg[0][0]
	for pass_ in 2:                                     # find the torso bone at the point's own height
		q = (rest[bone] as Transform3D) * (sk.get_bone_global_pose(bone).affine_inverse() * p)
		var pick: int = seg[0][0]
		for e in seg:
			if q.y >= e[1]:
				pick = e[0]
		if pick == bone:
			break
		bone = pick
	var f := (q.y - y0) / SLICE - 0.5
	if f < -0.5 or f > slices.size() - 0.5:
		return Vector3.ZERO
	var i := clampi(int(floor(f)), 0, slices.size() - 1)
	var j := mini(i + 1, slices.size() - 1)
	var w := clampf(f - i, 0.0, 1.0)
	var cx := lerpf(slices[i][0], slices[j][0], w)
	var cz := lerpf(slices[i][1], slices[j][1], w)
	var a := lerpf(slices[i][2], slices[j][2], w) + radius
	var d := lerpf(slices[i][3], slices[j][3], w) + radius
	var dx := q.x - cx
	var dz := q.z - cz
	var sdist := sqrt(dx * dx / (a * a) + dz * dz / (d * d))
	if sdist >= 1.0:
		return Vector3.ZERO
	if sdist < 0.05:
		dx = a * 0.05 * (1.0 if q.x >= cx else -1.0)
		dz = 0.0
		sdist = 0.05
	var out_rest := Vector3(dx / sdist - dx, 0.0, dz / sdist - dz)
	return sk.get_bone_global_pose(bone).basis.orthonormalized() * ((rest[bone] as Transform3D).basis.orthonormalized().inverse() * out_rest)


func _thigh_push(p: Vector3, radius: float) -> Vector3:
	var best := Vector3.ZERO
	for sd in thigh:
		var a := sk.get_bone_global_pose(thigh[sd][0]).origin
		var b := sk.get_bone_global_pose(thigh[sd][1]).origin
		var ax := b - a
		var t := clampf((p - a).dot(ax) / ax.length_squared(), 0.0, 1.0)
		var off := p - (a + ax * t)
		var need: float = lerpf(thigh[sd][2], thigh[sd][3], t) + radius
		if off.length() < need:
			var push := (off.normalized() if off.length() > 0.004 else Vector3(1.0 if sd == "l" else -1.0, 0, 0)) * (need - off.length())
			if push.length() > best.length():
				best = push
	return best


func apply() -> void:
	if not ok:
		return
	for sd in arm:
		var upper: int = arm[sd][0]
		for pass_ in 2:
			var hand := sk.get_bone_global_pose(arm[sd][2])
			var fore := sk.get_bone_global_pose(arm[sd][1])
			var tip: Vector3 = sk.get_bone_global_pose(arm[sd][3]).origin if arm[sd][3] >= 0 else hand.origin
			var probes := [[(hand.origin + tip) * 0.5, HAND_R], [hand.origin, HAND_R], [(fore.origin + hand.origin) * 0.5, ARM_R]]
			var worst := Vector3.ZERO
			var at := Vector3.ZERO
			for pr in probes:
				var push := _torso_push(pr[0], pr[1])
				var tp := _thigh_push(pr[0], pr[1])
				if tp.length() > push.length():
					push = tp
				if push.length() > worst.length():
					worst = push
					at = pr[0]
			if worst.length() < 0.002:
				break
			var ug := sk.get_bone_global_pose(upper)
			var v0 := at - ug.origin
			var v1 := at + worst - ug.origin
			if v0.length() < 0.05 or v1.length() < 0.05:
				break
			var axis := v0.cross(v1)
			if axis.length() < 0.00001:
				break
			var turn := Basis(axis.normalized(), minf(v0.angle_to(v1), 0.6))
			var parent := sk.get_bone_parent(upper)
			var pg := sk.get_bone_global_pose(parent).basis.orthonormalized()
			sk.set_bone_pose_rotation(upper, (pg.inverse() * (turn * ug.basis.orthonormalized())).get_rotation_quaternion())
