## Retargets humanoid motion capture onto our characters' skeleton, for motion matching.
##
## Input: Godot Animation resources on a skeleton renamed to SkeletonProfileHumanoid with its rest
## fixed to the profile's T-pose and positions normalised to hip height (what Godot's retarget import
## produces - e.g. the O3DE motion capture shipped with godot-motion-matching-demo).
## Output: one Animation per file on our Unreal-style skeleton (root, pelvis, spine_01..., tracks
## "Armature/Skeleton3D:<bone>"), with the root motion on `root`, saved to assets/mocap/<name>.res.
##
## How: per bone, the source's model-space rotation away from its T-pose rest is applied to our
## T-pose rest (both face +Z, Y up, T-pose, so the same change means the same pose). The trunk
## (pelvis to neck) is first lined up with the source's rest, bone by bone (ALIGN): our rest has a
## curved, forward-tipped spine and the source's is straight, so without this the actor's own
## posture would be added on top of ours (chest thrown out, hips pushed back). A few degrees of
## posture are then set by measurement (POSTURE_PITCH). Hips and root
## positions are scaled from hip heights. Fingers keep the relaxed hand of our Idle clip.
##
## Run (Godot binary on PATH):
##   godot --headless --path . -s tools/retarget_mocap.gd -- <folder with the .res clips> [clip names...]
extends SceneTree

const CHARACTER := "res://assets/character_male_bare.glb"
const OUT_DIR := "res://assets/mocap/"
const FPS := 30.0
const SRC_PATH := "%GeneralSkeleton:"
const DST_PATH := "Armature/Skeleton3D:"
## The locomotion takes (the demo also has crouching, jumps and pushes, which standing movement
## should never pick).
const DEFAULT_CLIPS := ["Acceleration1", "Circles1", "FreeRoaming1", "FreeRoaming2", "Jog1", "JogPivotTurn1",
	"MixedLocomotion1", "Run1", "RunPivotTurn1", "Snake1", "TurnOnSpot1", "Walk1", "Walk2", "WalkPivotTurn1",
	"WalkStopTurn1", "WalkStopTurnPivot1", "WalkTurns1"]
## profile bone -> our bone
const MAP := {
	"Root": "root", "Hips": "pelvis", "Spine": "spine_01", "Chest": "spine_02", "UpperChest": "spine_03",
	"Neck": "neck_01", "Head": "Head",
	"LeftShoulder": "clavicle_l", "LeftUpperArm": "upperarm_l", "LeftLowerArm": "lowerarm_l", "LeftHand": "hand_l",
	"RightShoulder": "clavicle_r", "RightUpperArm": "upperarm_r", "RightLowerArm": "lowerarm_r", "RightHand": "hand_r",
	"LeftUpperLeg": "thigh_l", "LeftLowerLeg": "calf_l", "LeftFoot": "foot_l", "LeftToes": "ball_l",
	"RightUpperLeg": "thigh_r", "RightLowerLeg": "calf_r", "RightFoot": "foot_r", "RightToes": "ball_r",
}

## Trunk bones lined up with the source's rest before the motion is applied:
## our bone -> [its child that sets its direction, source bone, source child].
const ALIGN := {
	"pelvis": ["spine_01", "Hips", "Spine"],
	"spine_01": ["spine_02", "Spine", "Chest"],
	"spine_02": ["spine_03", "Chest", "UpperChest"],
	"spine_03": ["neck_01", "UpperChest", "Neck"],
	"neck_01": ["Head", "Neck", "Head"],
}

## Posture: forward tilt (degrees, about the body's left-right axis) added to these bones on top
## of ALIGN, so our character carries itself like its own natural rest pose. The source's real rest
## is not quite the profile's T-pose, so its standing posture lands on us a little off. Tuned by
## measuring the standing clip (TurnOnSpot1) against our rest pose, which the model was built in:
## - spine: without it the trunk leans about 10° back (pelvis -> neck);
## - pelvis: ALIGN alone tips it about 25° back from our rest, tucking the seat under;
## - legs: without it the hips stand about 15 cm ahead of the ankles (our rest: 5), the body
##   tipping forward over the toes. Thigh and calf turn together, so the knee bend is kept.
## Positive tips the top of the bone forward (+Z); for a leg that swings the foot back.
const POSTURE_PITCH := {
	"pelvis": 18.0,
	"spine_01": 8.5, "spine_02": 3.0, "spine_03": 9.0,
	"thigh_l": -6.0, "calf_l": -6.0, "thigh_r": -6.0, "calf_r": -6.0,
}

## How far the relaxed hand is opened toward straight fingers (0 = Idle's hand, 1 = flat).
const FINGER_OPEN := 0.6
const THUMB_OPEN := 0.5

var profile := SkeletonProfileHumanoid.new()
var src_rest_global := {}     # profile bone -> model-space rest rotation (Basis)
var src_rest_xf := {}         # profile bone -> model-space rest transform (for bone directions)


func _init() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("usage: -- <folder with .res clips> [clip names...]")
		quit(1)
		return
	var in_dir: String = args[0].trim_suffix("/") + "/"
	var clips: Array = args.slice(1) if args.size() > 1 else DEFAULT_CLIPS
	for i in profile.bone_size:
		var parent := profile.find_bone(profile.get_bone_parent(i))
		var local := profile.get_reference_pose(i).basis.orthonormalized()
		src_rest_global[profile.get_bone_name(i)] = (src_rest_global[profile.get_bone_name(parent)] * local) if parent >= 0 else local
		var local_xf := profile.get_reference_pose(i).orthonormalized()
		src_rest_xf[profile.get_bone_name(i)] = (src_rest_xf[profile.get_bone_name(parent)] * local_xf) if parent >= 0 else local_xf

	var character: Node3D = load(CHARACTER).instantiate()
	root.add_child(character)
	var sk: Skeleton3D = character.find_children("*", "Skeleton3D", true, false)[0]
	var ap: AnimationPlayer = character.find_children("*", "AnimationPlayer", true, false)[0]
	var hand_pose := _finger_pose(ap, sk)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	for clip in clips:
		var src: Animation = load(in_dir + clip + ".res")
		if src == null:
			push_error("missing " + in_dir + clip + ".res")
			continue
		var out := _retarget(src, sk, hand_pose)
		out.resource_name = clip
		var err := ResourceSaver.save(out, OUT_DIR + clip + ".res", ResourceSaver.FLAG_COMPRESS)
		print("%-22s %6.1f s -> %s (%s)" % [clip, out.length, OUT_DIR + clip + ".res", error_string(err)])
	quit(0)


## Our bones in parent-before-child order (Skeleton3D already orders them so).
func _order(sk: Skeleton3D) -> Array:
	var bones := []
	for b in sk.get_bone_count():
		bones.append(b)
	return bones


## Local rotations of the finger bones: the relaxed hand of our Idle clip's first frame, opened
## part of the way toward the straight fingers of the rest pose (FINGER_OPEN; the thumb THUMB_OPEN).
func _finger_pose(ap: AnimationPlayer, sk: Skeleton3D) -> Dictionary:
	var idle := ap.get_animation("Idle")
	var pose := {}
	var mapped := MAP.values()
	for b in sk.get_bone_count():
		var n := sk.get_bone_name(b)
		if n in mapped:
			continue
		var t := idle.find_track(NodePath(DST_PATH + n), Animation.TYPE_ROTATION_3D)
		var rest_q := sk.get_bone_rest(b).basis.get_rotation_quaternion()
		var relaxed: Quaternion = idle.rotation_track_interpolate(t, 0.0) if t >= 0 else rest_q
		pose[n] = relaxed.slerp(rest_q, THUMB_OPEN if n.begins_with("thumb") else FINGER_OPEN)
	return pose


func _retarget(src: Animation, sk: Skeleton3D, hand_pose: Dictionary) -> Animation:
	var out := Animation.new()
	out.length = src.length
	out.loop_mode = Animation.LOOP_NONE
	var bones := _order(sk)
	var rot_track := {}
	for b in bones:
		var t := out.add_track(Animation.TYPE_ROTATION_3D)
		out.track_set_path(t, NodePath(DST_PATH + sk.get_bone_name(b)))
		rot_track[b] = t
	var root_pos_t := out.add_track(Animation.TYPE_POSITION_3D)
	out.track_set_path(root_pos_t, NodePath(DST_PATH + "root"))
	var pelvis_pos_t := out.add_track(Animation.TYPE_POSITION_3D)
	out.track_set_path(pelvis_pos_t, NodePath(DST_PATH + "pelvis"))

	# where each source track lives
	var src_rot := {}
	for pname in MAP:
		src_rot[pname] = src.find_track(NodePath(SRC_PATH + pname), Animation.TYPE_ROTATION_3D)
	var src_root_pos := src.find_track(NodePath(SRC_PATH + "Root"), Animation.TYPE_POSITION_3D)
	var src_hips_pos := src.find_track(NodePath(SRC_PATH + "Hips"), Animation.TYPE_POSITION_3D)
	var inverse_map := {}
	for pname in MAP:
		inverse_map[MAP[pname]] = pname

	# our rests in model space
	var dst_rest_global := {}
	for b in bones:
		var p := sk.get_bone_parent(b)
		dst_rest_global[b] = (dst_rest_global[p] * sk.get_bone_rest(b)) if p >= 0 else sk.get_bone_rest(b)
	var pelvis := sk.find_bone("pelvis")
	var root_bone := sk.find_bone("root")
	var hip_height: float = dst_rest_global[pelvis].origin.y           # source positions are in hip heights
	var pelvis_offset: Vector3 = dst_rest_global[pelvis].origin - Vector3(0, hip_height, 0)
	# trunk: the turn that lines each of our rest bones up with the source's (shortest arc)
	var align := {}
	for b in bones:
		var name := sk.get_bone_name(b)
		if not ALIGN.has(name):
			continue
		var spec: Array = ALIGN[name]
		var ours: Vector3 = (dst_rest_global[sk.find_bone(spec[0])].origin - dst_rest_global[b].origin).normalized()
		var theirs: Vector3 = (src_rest_xf[spec[2]].origin - src_rest_xf[spec[1]].origin).normalized()
		align[b] = Basis(Quaternion(ours, theirs))
	for name in POSTURE_PITCH:           # + about the model's +X (its left) tips the top forward (+Z)
		var b := sk.find_bone(name)
		align[b] = Basis(Vector3.RIGHT, deg_to_rad(POSTURE_PITCH[name])) * (align.get(b, Basis()) as Basis)

	var frames := int(ceil(src.length * FPS)) + 1
	for f in frames:
		var time := minf(f / FPS, src.length)
		# source pose in model space
		var src_global := {}
		for i in profile.bone_size:
			var pname := profile.get_bone_name(i)
			var parent := profile.find_bone(profile.get_bone_parent(i))
			var t: int = src_rot.get(pname, -1)
			var local := Basis(src.rotation_track_interpolate(t, time)) if t >= 0 else profile.get_reference_pose(i).basis.orthonormalized()
			src_global[pname] = (src_global[profile.get_bone_name(parent)] * local) if parent >= 0 else local
		# ours: the same change from rest, bone by bone
		var dst_global := {}
		for b in bones:
			var name := sk.get_bone_name(b)
			var p := sk.get_bone_parent(b)
			var g: Basis
			if inverse_map.has(name):
				var pname: String = inverse_map[name]
				var change: Basis = src_global[pname] * src_rest_global[pname].inverse()
				g = change * (align.get(b, Basis()) as Basis) * dst_rest_global[b].basis
			else:
				g = dst_global[p] * Basis(hand_pose[name])                  # fingers: relaxed, riding on the hand
			dst_global[b] = g.orthonormalized()
			var local_b: Basis = (dst_global[p].inverse() * dst_global[b]) if p >= 0 else dst_global[b]
			if b == root_bone:
				# the root track is root motion: the animation player and the motion matching plugin read it
				# as a plain turn about Y, so it carries the yaw alone, without the bone's rest (Blender's
				# root has a 90° rest about X). Root motion is taken off the bone, so the pose never shows it;
				# everything below is already relative to the turning root.
				local_b = src_global["Root"] * src_rest_global["Root"].inverse()
			out.rotation_track_insert_key(rot_track[b], time, local_b.get_rotation_quaternion())
		# root motion on the ground, scaled to our hip height
		var root_pos := src.position_track_interpolate(src_root_pos, time) * hip_height
		root_pos.y = 0.0
		out.position_track_insert_key(root_pos_t, time, root_pos)
		# hips relative to the root, in the root's frame (our pelvis sits a little behind the source's)
		var src_root_basis: Basis = src_global["Root"]
		var hips_model := src_root_basis * (src.position_track_interpolate(src_hips_pos, time) * hip_height + pelvis_offset)
		var root_basis: Basis = dst_global[root_bone]
		out.position_track_insert_key(pelvis_pos_t, time, root_basis.inverse() * hips_model)
	return out
