## Retargets Mixamo clips (FBX, mixamorig skeleton, downloaded with root motion, i.e. not "In Place")
## onto our characters' skeleton, for motion matching. Output: assets/mocap/Mixamo_<name>.res, the
## same form as tools/retarget_mocap.gd writes, so tools/bake_motion_matching.gd takes them in.
##
## How: per bone, the source's world-space rotation away from its T-pose rest (the clip's own
## skeleton rest, a true T-pose facing +Z like ours) is applied to our T-pose rest. Mixamo has no
## root bone: its travel is on the hips, so the root motion is taken from the hips - position on the
## ground and the heading of the hips, both smoothed over SMOOTH seconds so the sway of each stride
## stays in the hips and the root moves on a clean path. The trunk is lined up with the source's
## rest bone by bone (ALIGN) and the posture tuned (POSTURE_PITCH), as for the other source.
## Hips and root motion are scaled by our hip height over Mixamo's. Fingers: our relaxed hand.
##
## Godot imports the .fbx files (put them in SRC_DIR). Then:
##   godot --headless --path . -s tools/retarget_mixamo.gd -- ["Clip Name" ...]
## With no names, every clip in CLIPS (below) is written.
extends SceneTree

const SRC_DIR := "res://assets/mocap_src/mixamo/"
const CHARACTER := "res://assets/character_male_bare.glb"
const OUT_DIR := "res://assets/mocap/"
const DST_PATH := "Armature/Skeleton3D:"
const FPS := 30.0
const SMOOTH_ONE_SHOT := 0.08  ## s, half-width of the window a one-off clip's root path and heading are averaged over
## Cycles are written out as one long clip of repeated strides (at least this long), not as a looping
## clip: the plugin reads a loop's jump from end to start as a step backward of a whole cycle (the
## run pulled the body back 1.4 m every 0.63 s). The travel and turn carry on from cycle to cycle.
const UNROLL_SECONDS := 6.0
const THEN_SECONDS := 2.0      ## how much of the following cycle is joined onto a one-off clip ("then")
## The clips that go into motion matching, and how each is written (any other .fbx in SRC_DIR is
## only played as it came, in the motion test). Keys:
##   loop    a seamless cycle (first frame = last): repeated back to back
##   mirror  also written left-right swapped, as "<name>_Mirror" (a turn then exists both ways)
##   chain   half a cycle: the cycle is the clip followed by its own mirror image (one stair step)
##   climb   the rise or drop goes on the root, so the body stays on its feet relative to it (the game
##           discards the root's height; the capsule takes the real steps and foot IK places the feet)
##   prone   lying face down: the heading is where the top of the hips points, not their front
##   still   also written as "<name>_Still": its first pose held this many seconds (a rest pose)
##   in_place  the root does not travel (a move made on the spot). A one-off clip's path is carried on
##           past its end at its last speed: sitting down ends drifting forward, and was matched,
##           frozen on its last pose, for the whole crouched walk
##   then    the cycle it goes on into ("Running"): a couple of seconds of it are joined on at the
##           stride that fits its last pose. A one-off clip must not simply end: the plugin holds its
##           last frame, and the body is dragged along frozen (after turning back it ran on like that)
##   keep    [from, to] seconds of the clip that are kept: the standing lead-in of a start and the
##           standing end of a stop are cut, or standing still would match them instead of the idle
##           (and play their first fraction of a second over and over)
const CLIPS := {
	"Running": {"loop": true}, "Jogging": {"loop": true},
	"Run Arc Left": {"loop": true, "mirror": true}, "Running Right Turn": {"loop": true, "mirror": true},
	"Idle To Sprint": {"then": "Running"}, "Right Turn": {"mirror": true, "then": "Neutral Idle"},
	"back Turn": {"mirror": true, "then": "Neutral Idle"},
	"Turn To Running": {"mirror": true, "then": "Running"},
	"Crouch To Stand": {"in_place": true, "keep": [0.6, 2.1], "then": "Neutral Idle"},
	"Run To Stop": {"then": "Neutral Idle"}, "Running Turn 180": {"then": "Running", "then_seconds": 0.8},
	"Neutral Idle": {"loop": true}, "Walking": {"loop": true}, "Walking Left Turn": {"loop": true, "mirror": true},
	"Start Walking": {"keep": [0.3, 2.93], "then": "Walking"}, "Stop Walking": {"keep": [0.0, 2.2], "then": "Neutral Idle"},
	# a turn's own tail of walking is short: matched in the middle of a straight walk (it is the same
	# walk), the switch to a clip whose root had turned half round threw the body sideways for a moment
	"Walking Turn 180": {"then": "Walking", "then_seconds": 0.8},
	"Walking Backwards": {"loop": true}, "Running Backward": {"loop": true},
	"Running Up Stairs": {"loop": true, "climb": true}, "Walking Up The Stairs": {"loop": true, "climb": true},
	"Descending Stairs": {"loop": true, "chain": true, "climb": true},
	"Walking Down Stairs": {"loop": true, "chain": true, "climb": true},   # the folder's "Descending Stairs copy"
	"Crouching Idle": {"loop": true}, "Crouched Walking": {"loop": true}, "Sneak Walk": {"loop": true}, "Standing To Crouched": {"in_place": true, "then": "Crouching Idle"},
	"Low Crawl": {"loop": true, "prone": true, "still": 4.0},
}
## Mixamo bone (without "mixamorig_") -> ours
const MAP := {
	"Hips": "pelvis", "Spine": "spine_01", "Spine1": "spine_02", "Spine2": "spine_03", "Neck": "neck_01", "Head": "Head",
	"LeftShoulder": "clavicle_l", "LeftArm": "upperarm_l", "LeftForeArm": "lowerarm_l", "LeftHand": "hand_l",
	"RightShoulder": "clavicle_r", "RightArm": "upperarm_r", "RightForeArm": "lowerarm_r", "RightHand": "hand_r",
	"LeftUpLeg": "thigh_l", "LeftLeg": "calf_l", "LeftFoot": "foot_l", "LeftToeBase": "ball_l",
	"RightUpLeg": "thigh_r", "RightLeg": "calf_r", "RightFoot": "foot_r", "RightToeBase": "ball_r",
}
## Trunk lined up with the source's rest first: our bone -> [our child, source bone, source child].
const ALIGN := {
	"pelvis": ["spine_01", "Hips", "Spine"],
	"spine_01": ["spine_02", "Spine", "Spine1"],
	"spine_02": ["spine_03", "Spine1", "Spine2"],
	"spine_03": ["neck_01", "Spine2", "Neck"],
	"neck_01": ["Head", "Neck", "Head"],
}
## Posture (degrees, + tips the top of the bone forward), measured against our rest pose: without
## it the Mixamo run hunches the upper back (spine_03 -> neck about 22° ahead of our rest, the O3DE
## run about 3°) and pushes the head forward.
const POSTURE_PITCH := {"spine_03": -15.0, "neck_01": -8.0}
## Our relaxed hand, opened part of the way (as tools/retarget_mocap.gd).
const FINGER_OPEN := 0.6
const THUMB_OPEN := 0.5
const PREFIX := "mixamorig_"


func _init() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	var clips: Array = OS.get_cmdline_user_args()
	if clips.is_empty():
		clips = CLIPS.keys()
	var character: Node3D = load(CHARACTER).instantiate()
	root.add_child(character)
	var sk: Skeleton3D = character.find_children("*", "Skeleton3D", true, false)[0]
	var ap: AnimationPlayer = character.find_children("*", "AnimationPlayer", true, false)[0]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	for clip in clips:
		var spec: Dictionary = CLIPS.get(clip, {})
		var loop: bool = spec.get("loop", false)
		var chain: bool = spec.get("chain", false)
		var src_scene: Node3D = load(SRC_DIR + clip + ".fbx").instantiate()
		root.add_child(src_scene)
		var src_sk: Skeleton3D = src_scene.find_children("*", "Skeleton3D", true, false)[0]
		var src_ap: AnimationPlayer = src_scene.find_children("*", "AnimationPlayer", true, false)[0]
		var anim := src_ap.get_animation("mixamo_com")
		for mirrored in ([false, true] if spec.get("mirror", false) else [false]):
			var cycle := _retarget(anim, src_sk, sk, ap, loop and not chain, mirrored, spec)
			if spec.get("in_place", false):
				var root_pos: int = _root_tracks(cycle)[0]
				for k in cycle.track_get_key_count(root_pos):
					cycle.track_set_key_value(root_pos, k, Vector3.ZERO)
			if spec.has("keep"):
				cycle = _cut(cycle, spec["keep"][0], spec["keep"][1])
			if spec.has("then"):
				cycle = _go_on(cycle, _cycle_of(spec["then"], sk, ap, mirrored), spec.get("then_seconds", THEN_SECONDS))
			if chain:
				cycle = _concat(cycle, _retarget(anim, src_sk, sk, ap, false, not mirrored, spec))
			var name: String = "Mixamo_" + clip.replace(" ", "") + ("_Mirror" if mirrored else "")
			if spec.has("still") and not mirrored:
				_save(_still(cycle, spec["still"]), name + "_Still", clip + " (still)")
			_save(_unroll(cycle) if loop else cycle, name, clip + (" (mirrored)" if mirrored else ""))
		src_scene.queue_free()
	quit(0)


## The retargeted cycle of looping clip `clip`, unrolled.
func _cycle_of(clip: String, sk: Skeleton3D, ap: AnimationPlayer, mirrored: bool) -> Animation:
	var scene: Node3D = load(SRC_DIR + clip + ".fbx").instantiate()
	root.add_child(scene)
	var src_sk: Skeleton3D = scene.find_children("*", "Skeleton3D", true, false)[0]
	var anim := (scene.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer).get_animation("mixamo_com")
	var out := _unroll(_retarget(anim, src_sk, sk, ap, true, mirrored, CLIPS.get(clip, {})))
	scene.queue_free()
	return out


## `anim` going on into `cycles` (a cycle unrolled) for THEN_SECONDS, from the moment of the cycle
## whose leg pose is nearest `anim`'s last pose.
func _go_on(anim: Animation, cycles: Animation, seconds := THEN_SECONDS) -> Animation:
	var legs := []
	for t in anim.get_track_count():
		var path := String(anim.track_get_path(t))
		if anim.track_get_type(t) == Animation.TYPE_ROTATION_3D and (path.contains("thigh") or path.contains("calf")):
			legs.append(t)
	var best := 0.0
	var best_cost := INF
	var period := cycles.length - seconds - 0.1
	var t0 := 0.0
	while t0 < period:
		var cost := 0.0
		for t in legs:
			cost += anim.rotation_track_interpolate(t, anim.length).angle_to(cycles.rotation_track_interpolate(t, t0))
		if cost < best_cost:
			best_cost = cost
			best = t0
		t0 += 1.0 / FPS
	return _concat(anim, _cut(cycles, best, best + seconds))


func _save(anim: Animation, name: String, label: String) -> void:
	anim.resource_name = name
	var err := ResourceSaver.save(anim, OUT_DIR + name + ".res", ResourceSaver.FLAG_COMPRESS)
	print("%-30s %5.2f s -> %s (%s)" % [label, anim.length, OUT_DIR + name + ".res", error_string(err)])


func _retarget(src: Animation, src_sk: Skeleton3D, sk: Skeleton3D, ap: AnimationPlayer, loop: bool, mirrored: bool, options: Dictionary) -> Animation:
	var clip_climbs: bool = options.get("climb", false)
	var prone: bool = options.get("prone", false)
	var out := Animation.new()
	out.length = src.length
	out.loop_mode = Animation.LOOP_NONE           # cycles are unrolled at the end (UNROLL_SECONDS)
	var bones := range(sk.get_bone_count())
	var rot_track := {}
	for b in bones:
		var t := out.add_track(Animation.TYPE_ROTATION_3D)
		out.track_set_path(t, NodePath(DST_PATH + sk.get_bone_name(b)))
		rot_track[b] = t
	var root_pos_t := out.add_track(Animation.TYPE_POSITION_3D)
	out.track_set_path(root_pos_t, NodePath(DST_PATH + "root"))
	var pelvis_pos_t := out.add_track(Animation.TYPE_POSITION_3D)
	out.track_set_path(pelvis_pos_t, NodePath(DST_PATH + "pelvis"))

	# the source: its skeleton's world-space rest, and where each of its tracks lives
	var src_world := src_sk.global_transform
	var src_rest := {}                                       # bone index -> world-space rest (Transform3D)
	for b in src_sk.get_bone_count():
		src_rest[b] = src_world * src_sk.get_bone_global_rest(b)
	var src_bone := {}                                       # our bone name -> source bone index
	for mname in MAP:
		src_bone[MAP[mname]] = src_sk.find_bone(PREFIX + mname)
	var skel_path := String(src_sk.get_parent().get_path_to(src_sk)) + ":" if src_sk.get_parent() != null else ""
	var rot_tracks := {}
	var pos_tracks := {}
	for b in src_sk.get_bone_count():
		var p := NodePath("%s%s" % [_track_prefix(src, src_sk), src_sk.get_bone_name(b)])
		rot_tracks[b] = src.find_track(p, Animation.TYPE_ROTATION_3D)
		pos_tracks[b] = src.find_track(p, Animation.TYPE_POSITION_3D)
	var hips := src_sk.find_bone(PREFIX + "Hips")

	# ours
	var dst_rest_global := {}
	for b in bones:
		var p := sk.get_bone_parent(b)
		dst_rest_global[b] = (dst_rest_global[p] * sk.get_bone_rest(b)) if p >= 0 else sk.get_bone_rest(b)
	var pelvis := sk.find_bone("pelvis")
	var root_bone := sk.find_bone("root")
	var scale: float = dst_rest_global[pelvis].origin.y / (src_rest[hips] as Transform3D).origin.y
	var hand_pose := _finger_pose(ap, sk)
	var align := {}
	for name in ALIGN:
		var spec: Array = ALIGN[name]
		var b := sk.find_bone(name)
		var ours: Vector3 = (dst_rest_global[sk.find_bone(spec[0])].origin - dst_rest_global[b].origin).normalized()
		var theirs: Vector3 = ((src_rest[src_sk.find_bone(PREFIX + spec[2])] as Transform3D).origin - (src_rest[src_sk.find_bone(PREFIX + spec[1])] as Transform3D).origin).normalized()
		align[b] = Basis(Quaternion(ours, theirs))
	for name in POSTURE_PITCH:
		var b := sk.find_bone(name)
		align[b] = Basis(Vector3.RIGHT, deg_to_rad(POSTURE_PITCH[name])) * (align.get(b, Basis()) as Basis)

	# pass 1: the source pose in world space at every output frame
	var frames := int(round(src.length * FPS)) + 1
	var poses := []
	var hips_xz := []
	var hips_yaw := []
	var hips_y := []
	for f in frames:
		var time := minf(f / FPS, src.length)
		var g := {}
		for b in src_sk.get_bone_count():
			var local := src_sk.get_bone_rest(b)
			if rot_tracks[b] >= 0:
				local.basis = Basis(src.rotation_track_interpolate(rot_tracks[b], time))
			if pos_tracks[b] >= 0:
				local.origin = src.position_track_interpolate(pos_tracks[b], time)
			var parent := src_sk.get_bone_parent(b)
			g[b] = ((g[parent] as Transform3D) * local) if parent >= 0 else (src_world * local)
		if mirrored:
			g = _mirror_pose(g, src_sk)
		poses.append(g)
		var h: Transform3D = g[hips]
		hips_xz.append(Vector2(h.origin.x, h.origin.z))
		# the heading: +Z turned with the hips; lying face down, the hips' top (+Y) points the way instead
		var fwd := (h.basis * (src_rest[hips] as Transform3D).basis.inverse()) * (Vector3.UP if prone else Vector3.BACK)
		hips_yaw.append(atan2(fwd.x, fwd.z))
		hips_y.append(h.origin.y)
	# the root: the hips' ground path and heading, smoothed (heading unwrapped first)
	for f in range(1, frames):
		hips_yaw[f] = hips_yaw[f - 1] + angle_difference(hips_yaw[f - 1], hips_yaw[f])
	# a cycle is averaged over exactly one period: the sway of the strides cancels out whole, and the
	# root goes dead straight (or on an even curve). Any sway left in the root's heading costs dearly
	# in the matching (a walk was never picked: its 1 s cycle swayed under the old 0.6 s window).
	var half := int(round(SMOOTH_ONE_SHOT * FPS))
	if loop:
		half = maxi(1, (frames - 1) / 2)
	var root_xz := _smooth(hips_xz, half, loop)
	var root_yaw := _smooth(hips_yaw, half, loop)
	if options.get("chain", false):
		# one stair step (followed by its mirror image): the root goes dead straight, the way the step
		# takes the hips overall, and faces that way. Smoothed over a fraction of a step, the root
		# swayed with the hips (its heading by +-8 degrees, its path by +-30) and the body went down
		# the stairs crabbing sideways.
		var way: Vector2 = (hips_xz[frames - 1] as Vector2) - (hips_xz[0] as Vector2)
		var ahead := way.normalized()
		var heading := atan2(ahead.x, ahead.y)
		var gone := 0.0                                  # never back: the furthest along so far
		for f in frames:
			gone = maxf(gone, ((root_xz[f] as Vector2) - (hips_xz[0] as Vector2)).dot(ahead))
			root_xz[f] = (hips_xz[0] as Vector2) + ahead * gone
			root_yaw[f] = heading
	var start_xz: Vector2 = root_xz[0]
	# a climb: the root rises with the smoothed hips (the stride's bob stays in the hips)
	var climb := []
	if clip_climbs:
		var smooth_y := _smooth(hips_y, half, loop)
		for f in frames:
			climb.append(smooth_y[f] - smooth_y[0])

	# pass 2: our pose
	for f in frames:
		var time := minf(f / FPS, src.length)
		var g: Dictionary = poses[f]
		var yaw: float = root_yaw[f]
		var turn := Basis(Vector3.UP, yaw)
		var dst_global := {}
		for b in bones:
			var name := sk.get_bone_name(b)
			var p := sk.get_bone_parent(b)
			var gb: Basis
			if b == root_bone:
				gb = turn * dst_rest_global[b].basis
			elif src_bone.has(name) and src_bone[name] >= 0:
				var s: int = src_bone[name]
				var change: Basis = (g[s] as Transform3D).basis.orthonormalized() * (src_rest[s] as Transform3D).basis.orthonormalized().inverse()
				gb = change * (align.get(b, Basis()) as Basis) * dst_rest_global[b].basis
			else:
				gb = dst_global[p] * Basis(hand_pose.get(name, sk.get_bone_rest(b).basis.get_rotation_quaternion()))
			dst_global[b] = gb.orthonormalized()
			var local_b: Basis = (dst_global[p].inverse() * dst_global[b]) if p >= 0 else dst_global[b]
			if b == root_bone:
				local_b = turn                                   # root motion: the turn alone (see retarget_mocap.gd)
			out.rotation_track_insert_key(rot_track[b], time, local_b.get_rotation_quaternion())
		var rp: Vector2 = (root_xz[f] - start_xz) * scale
		var rise: float = climb[f] if clip_climbs else 0.0
		out.position_track_insert_key(root_pos_t, time, Vector3(rp.x, rise * scale, rp.y))
		# hips relative to the root, in the root's frame
		var hips_world: Vector3 = (g[hips] as Transform3D).origin
		var off := Vector3(hips_world.x - root_xz[f].x, hips_world.y - rise, hips_world.z - root_xz[f].y) * scale
		var root_basis: Basis = dst_global[root_bone]
		out.position_track_insert_key(pelvis_pos_t, time, root_basis.inverse() * off)
	return out


func _root_tracks(anim: Animation) -> Array:
	return [anim.find_track(NodePath(DST_PATH + "root"), Animation.TYPE_POSITION_3D), anim.find_track(NodePath(DST_PATH + "root"), Animation.TYPE_ROTATION_3D)]


func _root_at(anim: Animation, tracks: Array, t: float) -> Transform3D:
	return Transform3D(Basis(anim.rotation_track_interpolate(tracks[1], t)), anim.position_track_interpolate(tracks[0], t))


## Copies `src` (frames 0..count-1, or one more with `last`) into `out` starting at `at` seconds, its
## root motion carried on from `offset`. Both have the same tracks in the same order.
func _append(out: Animation, src: Animation, at: float, offset: Transform3D, last: bool) -> void:
	var tracks := _root_tracks(src)
	var frames := int(round(src.length * FPS)) + (1 if last else 0)
	for f in frames:
		var local := minf(f / FPS, src.length)
		var time := at + local
		for t in src.get_track_count():
			if t in tracks:
				continue
			if src.track_get_type(t) == Animation.TYPE_ROTATION_3D:
				out.rotation_track_insert_key(t, time, src.rotation_track_interpolate(t, local))
			else:
				out.position_track_insert_key(t, time, src.position_track_interpolate(t, local))
		var r := offset * _root_at(src, tracks, local)
		out.rotation_track_insert_key(tracks[1], time, r.basis.get_rotation_quaternion())
		out.position_track_insert_key(tracks[0], time, r.origin)


func _like(src: Animation, length: float) -> Animation:
	var out := Animation.new()
	out.length = length
	out.loop_mode = Animation.LOOP_NONE
	for t in src.get_track_count():
		var nt := out.add_track(src.track_get_type(t))
		out.track_set_path(nt, src.track_get_path(t))
	return out


## One cycle -> as many back to back as fill UNROLL_SECONDS. Every bone repeats; the root goes on from
## where the last cycle left it (travel, turn and climb all carry on).
func _unroll(cycle: Animation) -> Animation:
	var tracks := _root_tracks(cycle)
	var count := maxi(1, ceili(UNROLL_SECONDS / cycle.length))
	var out := _like(cycle, cycle.length * count)
	var step := _root_at(cycle, tracks, cycle.length) * _root_at(cycle, tracks, 0.0).affine_inverse()
	var offset := Transform3D()
	for k in count:
		_append(out, cycle, k * cycle.length, offset, k == count - 1)
		offset = step * offset
	return out


## The part of `anim` from `from` to `to` seconds, its root motion starting again from the origin.
func _cut(anim: Animation, from: float, to: float) -> Animation:
	var tracks := _root_tracks(anim)
	var out := _like(anim, to - from)
	var rebase := _root_at(anim, tracks, from).affine_inverse()
	for f in int(round((to - from) * FPS)) + 1:
		var time := f / FPS
		var src_t := minf(from + time, anim.length)
		for t in anim.get_track_count():
			if t in tracks:
				continue
			if anim.track_get_type(t) == Animation.TYPE_ROTATION_3D:
				out.rotation_track_insert_key(t, time, anim.rotation_track_interpolate(t, src_t))
			else:
				out.position_track_insert_key(t, time, anim.position_track_interpolate(t, src_t))
		var r := rebase * _root_at(anim, tracks, src_t)
		out.rotation_track_insert_key(tracks[1], time, r.basis.get_rotation_quaternion())
		out.position_track_insert_key(tracks[0], time, r.origin)
	return out


## `a` then `b`, `b`'s root motion carrying on from where `a` ended.
func _concat(a: Animation, b: Animation) -> Animation:
	var out := _like(a, a.length + b.length)
	_append(out, a, 0.0, Transform3D(), false)
	var ta := _root_tracks(a)
	var tb := _root_tracks(b)
	_append(out, b, a.length, _root_at(a, ta, a.length) * _root_at(b, tb, 0.0).affine_inverse(), true)
	return out


## The clip's first pose, held for `seconds`, standing where it started.
func _still(anim: Animation, seconds: float) -> Animation:
	var out := _like(anim, seconds)
	for f in int(round(seconds * FPS)) + 1:
		for t in anim.get_track_count():
			if anim.track_get_type(t) == Animation.TYPE_ROTATION_3D:
				out.rotation_track_insert_key(t, f / FPS, anim.rotation_track_interpolate(t, 0.0))
			else:
				out.position_track_insert_key(t, f / FPS, anim.position_track_interpolate(t, 0.0))
	return out


## The same pose seen in a mirror across the body's middle (x -> -x): each bone takes its other-side
## twin's transform, reflected. A reflection applied on both sides of a rotation is a rotation again.
func _mirror_pose(g: Dictionary, src_sk: Skeleton3D) -> Dictionary:
	var flip := Basis.from_scale(Vector3(-1.0, 1.0, 1.0))
	var out := {}
	for b in src_sk.get_bone_count():
		var name := src_sk.get_bone_name(b)
		var twin_name := name.replace("Left", "@").replace("Right", "Left").replace("@", "Right")
		var twin := src_sk.find_bone(twin_name)
		var t: Transform3D = g[twin if twin >= 0 else b]
		out[b] = Transform3D(flip * t.basis * flip, flip * t.origin)
	return out


## The node path prefix of the clip's bone tracks ("Skeleton3D:" or similar).
func _track_prefix(src: Animation, src_sk: Skeleton3D) -> String:
	for t in src.get_track_count():
		var p := String(src.track_get_path(t))
		if p.contains(":" + PREFIX):
			return p.substr(0, p.find(":") + 1)
	return "Skeleton3D:"


## Centered moving average over +-half samples. A loop carries on into the next and previous cycles
## (shifted by one cycle's change, as its root motion does); anything else is clamped at its ends.
func _smooth(values: Array, half: int, loop: bool) -> Array:
	var n := values.size()
	var period := n - 1                                    # the last frame repeats the first
	var cycle = values[n - 1] - values[0]
	var out := []
	for i in n:
		var sum = values[i] * 0.0
		var count := 0
		for k in range(-half, half + 1):
			var j := i + k
			if loop and period > 0:
				var laps := floori(float(j) / period)
				sum += values[j - laps * period] + cycle * laps
			else:
				sum += values[clampi(j, 0, n - 1)]
			count += 1
		out.append(sum / count)
	return out


## Our Idle clip's relaxed hand, opened part of the way toward straight fingers.
func _finger_pose(ap: AnimationPlayer, sk: Skeleton3D) -> Dictionary:
	var idle := ap.get_animation("Idle")
	var pose := {}
	var mapped := MAP.values()
	for b in sk.get_bone_count():
		var n := sk.get_bone_name(b)
		if n in mapped or n == "root":
			continue
		var t := idle.find_track(NodePath(DST_PATH + n), Animation.TYPE_ROTATION_3D)
		var rest_q := sk.get_bone_rest(b).basis.get_rotation_quaternion()
		var relaxed: Quaternion = idle.rotation_track_interpolate(t, 0.0) if t >= 0 else rest_q
		pose[n] = relaxed.slerp(rest_q, THUMB_OPEN if n.begins_with("thumb") else FINGER_OPEN)
	return pose
