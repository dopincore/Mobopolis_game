extends SkeletonModifier3D
## Runs after the arms' IK (TwoBoneIK3D in scripts/weapons.gd has put the wrists on the gun):
## turns each hand to the gun and closes its fingers around it.
##
## Hand bones (Quaternius rig): local +Y runs along the fingers, +Z is the thumb side, and the palm
## faces local +X on the left hand and local -X on the right. Fingers curl about their own +X.

var gun: Node3D
## [{ "bone": int, "basis": Basis (the hand in gun space), "fingers": [[bone, angle], ...] }, ...]
var hands: Array = []


static func grip(skeleton: Skeleton3D, side: String, basis: Basis, curl: Array, index_curl: Array) -> Dictionary:
	## one hand: its bone, how it sits on the gun, how far each finger joint closes
	var fingers := []
	for finger in ["index", "middle", "ring", "pinky"]:
		var angles: Array = index_curl if finger == "index" else curl
		for j in 3:
			var b := skeleton.find_bone("%s_0%d_%s" % [finger, j + 1, side])
			if b >= 0:
				fingers.append([b, angles[j]])
	for j in 2:                                   # the thumb folds in a little over the gun
		var t := skeleton.find_bone("thumb_0%d_%s" % [j + 2, side])
		if t >= 0:
			fingers.append([t, 0.35])
	return { "bone": skeleton.find_bone("hand_" + side), "basis": basis, "fingers": fingers }


func _process_modification_with_delta(_delta: float) -> void:
	var sk := get_skeleton()
	if sk == null or not is_instance_valid(gun):
		return
	var gun_in_sk := (sk.global_transform.affine_inverse() * gun.global_transform).basis.orthonormalized()
	for h in hands:
		var b: int = h.bone
		if b < 0:
			continue
		var parent_basis := sk.get_bone_global_pose(sk.get_bone_parent(b)).basis.orthonormalized()
		var want: Basis = gun_in_sk * (h.basis as Basis)
		sk.set_bone_pose_rotation(b, (parent_basis.inverse() * want).get_rotation_quaternion())
		for f in h.fingers:
			var rest := sk.get_bone_rest(f[0]).basis.get_rotation_quaternion()
			sk.set_bone_pose_rotation(f[0], rest * Quaternion(Vector3.RIGHT, f[1]))
