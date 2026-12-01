## Motion matching for the game's player (scripts/player.gd): walking, running, starting, stopping
## and turning are posed from motion capture of a real person; everything else (crouch, prone,
## aiming, punches, jumps, cars, idles, emotes) keeps the game's own clips.
##
## The player keeps moving itself (its own capsule, speed and steps). An invisible "ghost"
## (scripts/mm_rig.gd without collision) runs the motion matching: every tick it is put where the
## player is, with the player's velocity and the velocity the keys ask for, and picks the matching
## moment of motion capture. After the player's own animation is applied, its skeleton is turned to
## the ghost's pose (each bone's change from rest, so each body keeps its own build) with a weight
## that fades in when walking starts and out a moment after it stops. The body faces the way the
## ghost does. A foot IK (scripts/foot_ik.gd) puts the feet on steps and kerbs while standing.
##
## Use: add as a child of the player, call setup(player), attach(skeleton) for each body,
## tick() at the start of every physics tick and apply_pose() right after the animation.
extends Node

const MMRig := preload("res://scripts/mm_rig.gd")
const FootIK := preload("res://scripts/foot_ik.gd")

const BLEND_HALFLIFE := 0.1     ## s, fading between the game's clips and the motion capture
const LINGER := 0.6             ## s standing still before the game's own idle takes over again
const MOVING := 0.15            ## m/s: slower than this counts as standing still

var weight := 0.0               ## 0: the game's clips, 1: motion capture
var ghost: CharacterBody3D
var ghost_skel: Skeleton3D
var player: CharacterBody3D
var feet: SkeletonModifier3D
var _skel: Skeleton3D
var _map := []                  # [our bone, ghost bone, rest fix (Quaternion)] for every bone but the root
var _pelvis := -1
var _ghost_pelvis := -1
var _pelvis_scale := 1.0
var _still := 99.0
var _running := false           # the ghost is processing
var _hold_yaw := 0.0            # the way to face when standing: where it was last going


func setup(p: CharacterBody3D) -> void:
	player = p
	ghost = MMRig.build(load(MMRig.LIBRARY_PATH), false)
	ghost.name = "MotionMatchingGhost"
	add_child(ghost)                # under a plain Node: it does not move with the player's transform
	ghost_skel = ghost.get("skeleton")
	for mi in ghost.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).visible = false          # it only works out a pose
	_set_running(false)


## The player's (new) body: its skeleton gets the ghost's pose, and feet that follow the ground.
func attach(skel: Skeleton3D) -> void:
	_skel = skel
	_map.clear()
	for b in skel.get_bone_count():
		var name := skel.get_bone_name(b)
		var g := ghost_skel.find_bone(name)
		if g < 0 or name == "root":
			continue
		var fix := skel.get_bone_rest(b).basis.get_rotation_quaternion() * ghost_skel.get_bone_rest(g).basis.get_rotation_quaternion().inverse()
		_map.append([b, g, fix])
	_pelvis = skel.find_bone("pelvis")
	_ghost_pelvis = ghost_skel.find_bone("pelvis")
	_pelvis_scale = skel.get_bone_global_rest(_pelvis).origin.y / ghost_skel.get_bone_global_rest(_ghost_pelvis).origin.y
	feet = FootIK.new()
	feet.name = "FootIK"
	feet.body = player
	skel.add_child(feet)


## Start of the player's physics tick. `free`: standing, on foot, nothing else going on (no aim,
## punch, crouch, car...). `wanted`: the velocity the keys ask for.
func tick(delta: float, free: bool, wanted: Vector3) -> void:
	var v := player.velocity
	var moving := Vector2(v.x, v.z).length() > MOVING or Vector2(wanted.x, wanted.z).length() > MOVING
	# the short linger after a stop is for a walk that just ended, not for standing up from a crouch
	_still = (0.0 if moving else _still + delta) if free else LINGER
	var on := free and _still < LINGER
	weight = lerpf(weight, 1.0 if on else 0.0, 1.0 - exp(-0.6931472 * delta / BLEND_HALFLIFE))
	if weight < 0.002 and not on:
		weight = 0.0
	if feet != null:
		feet.active = free
	if (on or weight > 0.0) != _running:
		_set_running(on or weight > 0.0)
	if not _running:
		return
	# the ghost stands where the player stands, going as the player goes
	ghost.global_position = player.global_position
	ghost.velocity = Vector3(v.x, 0.0, v.z)
	ghost.set("target_velocity", Vector3(wanted.x, 0.0, wanted.z))
	# Stopping: the plugin faces its capsule along its velocity, and its velocity spring overshoots
	# zero as it stops: the capsule flips round, the plugin asks for a 180 and picks turn-on-the-spot
	# clips. So while no movement is asked for, it strafes: it faces a fixed way, the way it was last
	# going (as a person who stops does).
	var asked := Vector2(wanted.x, wanted.z)
	var going := asked if asked.length() > MOVING else Vector2(v.x, v.z)
	if going.length() > 0.5:
		_hold_yaw = atan2(going.x, going.y)
	ghost.set("is_strafing", asked.length() <= MOVING)
	ghost.set("strafe_facing", _hold_yaw)
	# keep its body's turning clean and facing where it goes (as in scripts/mm_test.gd)
	ghost_skel.transform = ghost_skel.transform.orthonormalized()
	if Vector2(v.x, v.z).length() > 0.2:
		var off := angle_difference(ghost_skel.global_basis.get_euler().y, atan2(v.x, v.z))
		ghost_skel.global_rotate(Vector3.UP, off * (1.0 - exp(-0.6931472 * delta / MMRig.FACING_ADJUST_HALFLIFE)))


## The way the motion-captured body faces (yaw).
func facing() -> float:
	return ghost_skel.global_basis.get_euler().y


## Walking: the body sets its own facing and the motion capture follows it (only its pose is used).
func follow_facing(yaw: float) -> void:
	ghost_skel.global_rotation = Vector3(0.0, yaw, 0.0)


## Right after the player's animation is applied: turn its bones toward the ghost's pose.
func apply_pose() -> void:
	if weight <= 0.0 or _skel == null:
		return
	for m in _map:
		var target: Quaternion = (m[2] as Quaternion) * ghost_skel.get_bone_pose_rotation(m[1])
		var now := _skel.get_bone_pose_rotation(m[0])
		_skel.set_bone_pose_rotation(m[0], now.slerp(target, weight))
	var hips := ghost_skel.get_bone_pose_position(_ghost_pelvis) * _pelvis_scale
	_skel.set_bone_pose_position(_pelvis, _skel.get_bone_pose_position(_pelvis).lerp(hips, weight))


func _set_running(on: bool) -> void:
	_running = on
	ghost.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	if on and player != null:
		# start from where the player is, facing the way its body faces
		ghost.global_position = player.global_position
		ghost.velocity = Vector3(player.velocity.x, 0.0, player.velocity.z)
		var model: Node3D = player.get("model")
		if model != null:
			ghost_skel.global_position = player.global_position
			ghost_skel.global_rotation = Vector3(0.0, model.global_rotation.y, 0.0)
			_hold_yaw = model.global_rotation.y
