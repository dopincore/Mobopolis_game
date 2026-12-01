## Builds a motion-matched character: an MMCharacter (the capsule that moves) carrying our character
## model, whose AnimationTree runs an MMAnimationNode over the retargeted motion capture library
## (assets/mocap/). The same settings are used to bake the pose database (tools/bake_motion_matching.gd)
## and at run time, as the plugin requires.
##
## Plugin: addons/motion_matching (godot-motion-matching, MIT). Data: tools/retarget_mocap.gd.
extends RefCounted

const FootIK := preload("res://scripts/foot_ik.gd")
const Stairs := preload("res://scripts/mm_stairs.gd")

const LIBRARY_PATH := "res://assets/mocap/mocap_library.tres"
## The AnimationPlayer library key. Must be the library file's base name: the plugin names its
## matches "<file base name>/<animation>".
const LIBRARY_KEY := "mocap_library"
## Only the Mixamo clips (the motion test's robot): no O3DE capture in it.
const MIXAMO_LIBRARY_PATH := "res://assets/mocap/mixamo_library.tres"
const MIXAMO_LIBRARY_KEY := "mixamo_library"
## The path ahead against the leg pose in the Mixamo-only databases. Each feature's cost is its mean
## squared difference times its weight; at 3 the pose won nearly always, so the robot stayed in
## whatever clip it was in (jogging at a walk, a walk's stop while backing up).
const MIXAMO_TRAJECTORY_WEIGHT := 14.0
## s at the end of each clip left out. Longer than the time between two searches (1 / QUERY_HZ): a
## clip matched near its end otherwise runs out before the next search, and the plugin then holds
## its last frame for good (the crouched walk and the crawl were dragged along frozen like that).
const MIXAMO_END_MARGIN := 0.5
## Databases for one situation each, switched to while it lasts (the motion test's robot). Key (the
## file's base name, in assets/mocap/) -> the clips in it. Kept apart so that, say, a stair step is
## never matched on flat ground.
const SITUATION_LIBRARIES := {
	# walking and running each have their own: matched together, a walk kept dipping into the run's
	# clips for a fraction of a second (a sprint start, a running curve) and back
	"walk_library": ["Mixamo_NeutralIdle", "Mixamo_Walking", "Mixamo_WalkingLeftTurn", "Mixamo_WalkingLeftTurn_Mirror",
		"Mixamo_StartWalking", "Mixamo_StopWalking", "Mixamo_WalkingTurn180"],
	"run_library": ["Mixamo_NeutralIdle", "Mixamo_Running", "Mixamo_RunArcLeft", "Mixamo_RunArcLeft_Mirror",
		"Mixamo_RunningRightTurn", "Mixamo_RunningRightTurn_Mirror", "Mixamo_RunToStop", "Mixamo_RunningTurn180",
		"Mixamo_IdleToSprint"],
	"stairs_library": ["Mixamo_RunningUpStairs"],
	"stairs_walk_library": ["Mixamo_WalkingUpTheStairs"],
	"stairs_down_library": ["Mixamo_DescendingStairs"],             # a run down (2.5 steps a second)
	"stairs_walk_down_library": ["Mixamo_WalkingDownStairs"],
	# crouched and crawling have a clip or two each: moving and staying put are kept apart, so the
	# keys alone decide which plays (matched together, a still pose slid along or a crawl crept on)
	"crouch_library": ["Mixamo_CrouchingIdle", "Mixamo_StandingToCrouched"],
	"crouch_move_library": ["Mixamo_SneakWalk"],       # lower than "Crouched Walking", nearer the crouched idle
	"crawl_library": ["Mixamo_LowCrawl_Still"],
	"crawl_move_library": ["Mixamo_LowCrawl"],
	# turning on the spot from a standstill: played whole, by rule (matched, they flickered with the
	# starts and stops every fraction of a second)
	"turn_library": ["Mixamo_RightTurn", "Mixamo_RightTurn_Mirror", "Mixamo_backTurn", "Mixamo_backTurn_Mirror",
		"Mixamo_TurnToRunning", "Mixamo_TurnToRunning_Mirror", "Mixamo_CrouchToStand"],
}
## The Mixamo clips the game's own database (LIBRARY_PATH) takes besides the O3DE capture: the run.
const GAME_MIXAMO := ["Mixamo_Running", "Mixamo_Jogging", "Mixamo_RunArcLeft", "Mixamo_RunArcLeft_Mirror",
	"Mixamo_RunningRightTurn", "Mixamo_RunningRightTurn_Mirror", "Mixamo_RunToStop", "Mixamo_RunningTurn180"]
## Left out of the robot's flat-ground database: the jog (1.8 m/s) is so close to the walk (1.6) that
## the robot jogged at a walk; it has only a walk and a run to choose between.
const ROBOT_SKIP := ["Mixamo_Jogging", "Mixamo_WalkingBackwards", "Mixamo_RunningBackward"]   # and it never backs up: it turns round
const STAIRS_LIBRARY_PATH := "res://assets/mocap/stairs_library.tres"
const STAIRS_LIBRARY_KEY := "stairs_library"


static func library_path(key: String) -> String:
	return "res://assets/mocap/%s.tres" % key
const ROOT_TRACK := "Armature/Skeleton3D:root"
const MODEL := "res://assets/character_male_bare.glb"
const FOOT_BONES := ["thigh_l", "calf_l", "foot_l", "thigh_r", "calf_r", "foot_r"]

## Movement spring and trajectory (the database must be baked with the same trajectory settings).
const VELOCITY_HALFLIFE := 0.27      ## s, how fast the capsule's velocity follows the keys
const TRAJECTORY_POINTS := 3         ## future points the animation is matched against...
const TRAJECTORY_STEP := 0.33        ## ...this many seconds apart (0.33, 0.67, 1.0 s ahead)
const HISTORY_POINTS := 2
const HISTORY_STEP := 0.15
const QUERY_HZ := 6.0                ## how often a better place in the data is looked for
const TRANSITION_HALFLIFE := 0.1     ## s, blending into the newly picked place
const ROOT_MOTION_AMOUNT := 0.45     ## 0: body follows the capsule exactly, 1: capsule follows the body
const TOP_SPEED := 5.4               ## m/s: the fastest the motion capture goes (the Mixamo run cycle, 5.39); faster slides the feet
const FACING_ADJUST_HALFLIFE := 0.25 ## s, the body's facing is pulled toward the capsule's this fast
const FACING_WEIGHT := 10.0
const TRAJECTORY_WEIGHT := 3.0       ## the path ahead (speed, turns) counts this much more than the leg pose
const END_MARGIN := 1.0              ## s at the end of each clip left out of the database: no future to match
const SAMPLING_RATE := 30.0          ## database poses per second of motion capture (short clips need it: a 0.63 s run cycle)


## A character ready to add to the scene. `library` must already hold the animations.
## `solid`: a capsule that collides, and feet that follow the ground. Without it (a "ghost" that
## only works out the pose for another body, scripts/mm_driver.gd) it has neither.
## `key`: the library's file base name (the plugin names its matches "<file base name>/<clip>").
static func build(library: Resource, solid := true, key := LIBRARY_KEY) -> CharacterBody3D:
	var ch: CharacterBody3D = ClassDB.instantiate("MMCharacter")
	ch.name = "MMCharacter"
	ch.set("halflife", VELOCITY_HALFLIFE)
	ch.set("trajectory_point_count", TRAJECTORY_POINTS)
	ch.set("trajectory_delta_time", TRAJECTORY_STEP)
	ch.set("history_point_count", HISTORY_POINTS)
	ch.set("history_delta_time", HISTORY_STEP)
	# the plugin's predicted path stops at every stair riser, which would pick stopping clips on
	# stairs; it is matched on flat ground (walls are rare where people walk)
	ch.set("check_environment", false)
	if solid:
		var shape := CollisionShape3D.new()
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.3
		capsule.height = 1.8
		shape.shape = capsule
		shape.position.y = 0.9
		ch.add_child(shape)
	else:
		ch.collision_layer = 0
		ch.collision_mask = 0

	var model: Node3D = load(MODEL).instantiate()
	model.name = "Model"
	ch.add_child(model)
	var ap: AnimationPlayer = model.find_children("*", "AnimationPlayer", true, false)[0]
	var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	ap.add_animation_library(key, library)
	ap.root_motion_track = NodePath(ROOT_TRACK)

	var tree := AnimationTree.new()
	tree.name = "AnimationTree"
	model.add_child(tree)
	tree.anim_player = NodePath("../" + String(ap.name))
	tree.root_motion_track = NodePath(ROOT_TRACK)
	tree.root_motion_local = false
	var blend := AnimationNodeBlendTree.new()
	var mm: AnimationNode = ClassDB.instantiate("MMAnimationNode")
	mm.set("library", key)
	mm.set("query_frequency", QUERY_HZ)
	mm.set("transition_halflife", TRANSITION_HALFLIFE)
	blend.add_node("MM", mm)
	blend.connect_node("output", 0, "MM")
	tree.tree_root = blend

	ch.set("skeleton", sk)
	ch.set("animation_tree", tree)
	var sync: Resource = ClassDB.instantiate("MMMixSynchronizer")
	sync.set("root_motion_amount", ROOT_MOTION_AMOUNT)
	ch.set("synchronizer", sync)
	if solid:
		# feet on steps and slopes, after the animation, in step with the physics that drives it
		sk.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_PHYSICS
		var feet: SkeletonModifier3D = FootIK.new()
		feet.name = "FootIK"
		feet.body = ch
		feet.lock_feet = true                 # motion capture at its own pace: planted feet stay put
		sk.add_child(feet)
	return ch


## Stairs: call once the character is in the scene tree.
static func add_stairs(ch: CharacterBody3D) -> void:
	var stairs := Stairs.new()
	stairs.name = "Stairs"
	ch.get_parent().add_child(stairs)
	stairs.setup(ch)


## A new, unbaked library of all retargeted clips in assets/mocap/, with our features.
static func new_library(clips: Array, end_margin := END_MARGIN, trajectory_weight := TRAJECTORY_WEIGHT) -> Resource:
	var lib: AnimationLibrary = ClassDB.instantiate("MMAnimationLibrary")
	for clip in clips:
		lib.add_animation(clip, load("res://assets/mocap/%s.res" % clip))
	var trajectory: Resource = ClassDB.instantiate("MMTrajectoryFeature")
	trajectory.set("facing_weight", FACING_WEIGHT)
	trajectory.set("weight", trajectory_weight)
	# the bake counts the feature's size before copying these from the character: set them to match
	trajectory.set("future_frames", TRAJECTORY_POINTS)
	trajectory.set("future_delta_time", TRAJECTORY_STEP)
	trajectory.set("past_frames", HISTORY_POINTS)
	trajectory.set("past_delta_time", HISTORY_STEP)
	var bones: Resource = ClassDB.instantiate("MMBoneDataFeature")
	bones.set("bone_names", PackedStringArray(FOOT_BONES))
	var features: Array[Resource] = [trajectory, bones]
	lib.set("features", features)
	lib.set("sampling_rate", SAMPLING_RATE)
	lib.set("end_margin", end_margin)
	return lib
