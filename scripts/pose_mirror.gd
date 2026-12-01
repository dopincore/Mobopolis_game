## Wears another body: every time our character's skeleton has its final pose (animation, motion
## matching, foot IK), the same pose is put on a Mixamo skeleton (e.g. Mixamo's X Bot), so that body
## walks, runs and turns exactly as our character does.
##
## Per bone, the change from rest of our bone (in skeleton space) is applied to the Mixamo bone's
## rest, after a fixed turn that lines the Mixamo bone up with ours at rest (both are T-poses facing
## +Z, but the bones point a little differently: our spine is curved, Mixamo's straight). The hips are
## placed where our pelvis is, scaled by the two hip heights; the body stands where our skeleton does.
##
## Use: var m := PoseMirror.new(); add_child(m); m.setup(our_skeleton, mixamo_root_node); m.active = true
extends Node

## [our bone, our child, Mixamo bone, Mixamo child] (Mixamo names without "mixamorig_"). The child
## pair sets the bone's direction; "" means no direction to line up (kept as is).
const PAIRS := [
	["pelvis", "spine_01", "Hips", "Spine"],
	["spine_01", "spine_02", "Spine", "Spine1"],
	["spine_02", "spine_03", "Spine1", "Spine2"],
	["spine_03", "neck_01", "Spine2", "Neck"],
	["neck_01", "Head", "Neck", "Head"],
	["Head", "", "Head", ""],
]
const SIDE_PAIRS := [
	["clavicle", "upperarm", "Shoulder", "Arm"],
	["upperarm", "lowerarm", "Arm", "ForeArm"],
	["lowerarm", "hand", "ForeArm", "Hand"],
	["hand", "middle_01", "Hand", "HandMiddle1"],
	["thigh", "calf", "UpLeg", "Leg"],
	["calf", "foot", "Leg", "Foot"],
	["foot", "ball", "Foot", "ToeBase"],
	["ball", "ball_leaf", "ToeBase", "Toe_End"],
]
const FINGERS := [["index", "Index"], ["middle", "Middle"], ["ring", "Ring"], ["pinky", "Pinky"], ["thumb", "Thumb"]]
const PREFIX := "mixamorig_"

var active := false:
	set(on):
		active = on
		if _dst_ap != null:
			_dst_ap.active = not on                     # its own clips would fight the mirrored pose
var _fade := 1.0          # 0: the pose the body had when fade_in() was called, 1: the mirrored pose
var _fade_time := 0.0
var _from_rot := {}       # Mixamo bone -> local rotation at fade_in()
var _from_hips := Vector3.ZERO
var _src: Skeleton3D
var _dst: Skeleton3D
var _dst_root: Node3D
var _dst_ap: AnimationPlayer
var _pairs := []          # [our bone, Mixamo bone, alignment (Basis)]
var _order := []          # Mixamo bones, parents first
var _by_dst := {}         # Mixamo bone -> index into _pairs
var _src_rest := {}       # our bone -> skeleton-space rest basis
var _dst_rest := {}       # Mixamo bone -> skeleton-space rest transform
var _src_pelvis := -1
var _dst_hips := -1
var _scale := 1.0


func setup(src: Skeleton3D, dst_root: Node3D) -> void:
	_src = src
	_dst_root = dst_root
	_dst = dst_root.find_children("*", "Skeleton3D", true, false)[0]
	var aps := dst_root.find_children("*", "AnimationPlayer", true, false)
	_dst_ap = aps[0] if aps.size() > 0 else null
	for b in _src.get_bone_count():
		_src_rest[b] = _src.get_bone_global_rest(b).basis.orthonormalized()
	for b in _dst.get_bone_count():
		_dst_rest[b] = _dst.get_bone_global_rest(b)
	var rows: Array = PAIRS.duplicate()
	for side in [["_l", "Left"], ["_r", "Right"]]:
		for p in SIDE_PAIRS:
			rows.append([p[0] + side[0], p[1] + side[0], side[1] + p[2], side[1] + p[3]])
		for f in FINGERS:
			for k in 3:
				var ours_child: String = "%s_%02d%s" % [f[0], k + 2, side[0]] if k < 2 else "%s_04_leaf%s" % [f[0], side[0]]
				rows.append(["%s_%02d%s" % [f[0], k + 1, side[0]], ours_child, "%sHand%s%d" % [side[1], f[1], k + 1], "%sHand%s%d" % [side[1], f[1], k + 2]])
	for r in rows:
		var s := _src.find_bone(r[0])
		var d := _dst.find_bone(PREFIX + r[2])
		if s < 0 or d < 0:
			continue
		var align := Basis()
		var sc := _src.find_bone(r[1]) if r[1] != "" else -1
		var dc := _dst.find_bone(PREFIX + r[3]) if r[3] != "" else -1
		if sc >= 0 and dc >= 0:
			var ours := (_src.get_bone_global_rest(sc).origin - _src.get_bone_global_rest(s).origin).normalized()
			var theirs := (_dst.get_bone_global_rest(dc).origin - _dst.get_bone_global_rest(d).origin).normalized()
			align = Basis(Quaternion(theirs, ours))        # their rest direction onto ours
		_by_dst[d] = _pairs.size()
		_pairs.append([s, d, align])
	for b in _dst.get_bone_count():                       # Skeleton3D keeps parents before children
		_order.append(b)
	_src_pelvis = _src.find_bone("pelvis")
	_dst_hips = _dst.find_bone(PREFIX + "Hips")
	_scale = _dst.get_bone_global_rest(_dst_hips).origin.y / _src.get_bone_global_rest(_src_pelvis).origin.y
	_src.skeleton_updated.connect(_mirror)


## Take over from whatever pose the body is in now (a clip that just ended) over `seconds`, instead
## of jumping to the mirrored pose.
func fade_in(seconds: float) -> void:
	_from_rot.clear()
	for b in _dst.get_bone_count():
		_from_rot[b] = _dst.get_bone_pose_rotation(b)
	# only the hips' height is carried over. A clip moves the hips metres away from the body's own
	# origin; when it ends the body is put where the hips got to, so that travel must not be counted
	# again (it showed the body metres ahead, sliding back as the fade ran out)
	var rest := _dst.get_bone_rest(_dst_hips).origin
	_from_hips = Vector3(rest.x, _dst.get_bone_pose_position(_dst_hips).y, rest.z)
	_fade = 0.0
	_fade_time = seconds


func _physics_process(delta: float) -> void:
	if active and _fade < 1.0:
		_fade = minf(1.0, _fade + delta / maxf(_fade_time, 0.001))


## Our skeleton has its final pose: put it on the Mixamo body.
func _mirror() -> void:
	if not active:
		return
	_dst_root.global_transform = Transform3D(Basis(Vector3.UP, _src.global_basis.get_euler().y), _src.global_position)
	var w := smoothstep(0.0, 1.0, _fade)
	var g := {}
	for b in _order:
		var parent := _dst.get_bone_parent(b)
		var world: Basis
		if _by_dst.has(b):
			var pair: Array = _pairs[_by_dst[b]]
			var change: Basis = _src.get_bone_global_pose(pair[0]).basis.orthonormalized() * (_src_rest[pair[0]] as Basis).inverse()
			world = (change * (pair[2] as Basis) * (_dst_rest[b] as Transform3D).basis.orthonormalized()).orthonormalized()
		else:
			world = ((g[parent] as Basis) if parent >= 0 else Basis()) * _dst.get_bone_rest(b).basis.orthonormalized()
		g[b] = world
		var local: Basis = ((g[parent] as Basis).inverse() * world) if parent >= 0 else world
		var q := local.get_rotation_quaternion()
		if w < 1.0:
			q = (_from_rot[b] as Quaternion).slerp(q, w)
		_dst.set_bone_pose_rotation(b, q)
	var hips := _src.get_bone_global_pose(_src_pelvis).origin * _scale
	_dst.set_bone_pose_position(_dst_hips, _from_hips.lerp(hips, w) if w < 1.0 else hips)
