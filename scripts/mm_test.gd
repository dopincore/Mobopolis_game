## Motion matching test ground (scenes/mm_test.tscn), played as Mixamo's X Bot. Our character runs
## the motion matching (godot-motion-matching) out of sight on the downloaded Mixamo clips alone; the
## robot wears its motion through scripts/pose_mirror.gd. Stairs straight ahead.
##
##   W A S D   move (camera relative; the opposite way turns round, it never backs up)       Shift  run            mouse  look
##   C         crouch / stand up; while running: slide          Z   crawl / get up
##   Shift while crouched and moving   burst out into a run
##   Space     jump (a running jump at a run)
##   1 - 0     play a downloaded clip as it came    [ ]  other clips    P  matched path    Esc  mouse
##
## By itself: stairs up and down have their own clips, walking off an edge falls and lands, and
## after a while standing still it shifts into another idle.
## Each situation has its own pose database (scripts/mm_rig.gd SITUATION_LIBRARIES), so a stair
## step or a crawl is never matched while running on flat ground.
extends Node3D

const MMRig := preload("res://scripts/mm_rig.gd")
const PoseMirror := preload("res://scripts/pose_mirror.gd")
const MOUSE_SENS := 0.003
## How much of the travel is the clip's own (the rest the capsule's). High while the clip goes about
## as fast as asked: the body then moves at the clip's pace and its feet do not skate (a curve's clip
## is slower than the straight run). Low while they disagree - a clip standing still when the keys
## say go, or still travelling when they say stop - or the two would hold each other in place: the
## body's own past is part of what is matched.
const ROOT_MOTION_HIGH := 0.85
const ROOT_MOTION_LOW := 0.2
var _root_share := ROOT_MOTION_LOW
var _body_at := Vector3.INF
const MIXAMO_DIR := "res://assets/mocap_src/mixamo/"
## m/s, each the pace of its own clip on our character (measured from the retargeted root motion)
const WALK_SPEED := 1.6
const RUN_SPEED := MMRig.TOP_SPEED
const CROUCH_SPEED := 1.8
const CRAWL_SPEED := 0.58
const STAIRS_UP_SPEED := 4.0     ## running up: the flat run with its feet put on the steps (slower, it picks a sprint's crouched start)
const STAIRS_APPROACH_SPEED := 1.5  ## m/s at most on the last strides walked before stairs (or a top's edge)
const STAIRS_WALK_UP_SPEED := 0.5  ## walking up: one stair a step at 1.7 steps a second
const STAIRS_DOWN_SPEED := 2.6   ## running down: the flat run with its feet put on the steps
const STAIRS_WALK_DOWN_SPEED := 0.9  ## walking down: the flat walk with its feet put on the steps (slower, it only shuffled)
const STAIRS_HOLD := 0.6         ## s after the last step up or down it still counts as on the stairs
const SLIDE_MIN_SPEED := 3.5     ## m/s: at least this fast, C slides and Space is a running jump
const SLIDE_EXIT_SPEED := 4.2    ## m/s the slide gets up running at
const JUMP_EXIT_SPEED := 4.5
const SPRINT_OUT_SPEED := 4.0    ## m/s after bursting out of a crouch
const FALL_AFTER := 0.3          ## s off the ground before it counts as falling
## Going off a ledge (walking or running): Mixamo's "Jumping down" (made from a 1.16 m ledge) gives
## the fall and the landing. Its pose just before the feet touch is held while it falls, as long as
## the drop takes; only a long fall goes over into "Falling", which lies flat like a skydiver.
const DROP_CLIP := "Jumping down"
const DROP_AIR := 1.3            ## s into it: in the air, legs reaching for the ground (held)
const DROP_TOUCH := 1.38         ## s: the feet meet the ground
const DROP_STAND := 2.2          ## s: standing again
const DROP_SOFT_FROM := 1.85     ## s: a short drop plays only the end of the rise out of its crouch (earlier, its
                                 ## hips were 0.3 m below the walk's it comes straight from)
const FALL_FLAT_AFTER := 1.5     ## s in the air (11 m) before it goes over into "Falling"
## Over a drop of more than 2 m it falls as "Landing" begins instead, upright with its arms flung up.
## (2.1: the 2 m test ledge measures 1.99 - 2.00 m and keeps DROP_CLIP's pose.)
const FALL_ARMS_UP := 2.1
const FALL_POSE := 0.1           ## s into "Landing": falling upright, arms up (held)
const FALL_SEEN := 0.6           ## m of drop below it from which the fall pose begins at once...
const FALL_SEEN_AFTER := 0.08    ## ...this soon off the ground (else after FALL_AFTER)
## Space at a ledge's edge: a jump down (Mixamo's "Jumping Down (1)", made from a 0.93 m ledge). It
## crouches and springs off on the ledge; near the top of the leap the body is carried over the edge,
## its coming-down pose is held for the rest of the fall, and it lands as a walk off the edge does.
const LEAP_CLIP := "Jumping Down (1)"
const LEAP_LEDGE := 0.93         ## m its ledge is above the ground it jumps to
const LEAP_OFF := 0.7            ## s: off the ledge, near the top of the leap
const LEAP_AIR := 1.1            ## s: coming down, legs reaching for the ground (held)
const LEAP_SPEED := 2.0          ## m/s the body goes on forward at once off the ledge
const LEAP_EDGE := 0.8           ## m ahead the edge may be for Space to jump down it
const LANDING_START := 0.33      ## s into "Landing" where the feet meet the ground (it starts 2 m up)
## The landing goes by the height fallen (m, from the ground it last stood on, or the highest point
## of a jump, to where it lands). The bounds sit between the test ledges' heights (0.5, 1, 2, 4, 8 m),
## so a ledge never lands on a bound.
const LAND_SOFT := 0.4           ## less: no landing of its own (the foot IK takes it)
const LAND_NORMAL := 1.5         ## below: only the rise out of DROP_CLIP's crouch; from here its whole landing
const LAND_HARD := 3.0           ## from here the whole of "Landing" (a deeper crouch), to standing
const LAND_KNOCKOUT := 6.0       ## from here it crumples and falls ("Knocked Out"), lies, then gets up
const KNOCKOUT_START := 2.5      ## s into "Knocked Out" where it crumples (before it, a punch is taken)
const GET_UP_BLEND := 0.5        ## s from lying into "Crouch To Stand"
const LAND_AIR := 0.15           ## s off the ground at least for it to count as a landing (not a step down)
const LAND_EASE := 0.2           ## s the hips are eased from the height they fell at into the landing's own
const EDGE_ROLL := 0.15          ## m the capsule's round bottom sinks rolling over an edge before it lets go
## The parked car whose doors E opens and shuts, and how near a door's handle it must be.
## The pool: sunk into the floor, steps down into its shallow end (the near end, +Z), a slope down to
## its deep end. Rectangle [x0, z0] - [x1, z1] (m).
const POOL_MIN := Vector2(-3.0, -20.0)
const POOL_MAX := Vector2(3.0, -12.0)
const WATER_Y := -0.2            ## m, the water's surface (the deck is at 0)
const POOL_SHALLOW := -1.0       ## m, the shallow end's floor...
const POOL_DEEP := -2.0          ## ...and the deep end's
const POOL_STEPS := 6            ## steps down from the deck into the shallow end
const POOL_SLOPE := Vector2(-15.0, -17.0)   ## z the floor slopes down from shallow to deep between
## Swimming (Mixamo's "Treading Water" standing still, "Swimming" moving): where the water over the
## ground is deeper than SWIM_DEPTH it floats with its feet SWIM_FEET under the surface.
const SWIM_DEPTH := 1.25         ## m of water from which it swims (less on the way out, so it does not flicker)
const SWIM_OUT := 0.15
const SWIM_FEET := 1.0           ## m under the surface its feet hang (the capsule's height)
const SWIM_SPEED := 0.5          ## m/s ("Swimming" goes 0.48 m/s)...
const SWIM_FAST := 0.9           ## ...and with Shift
const TREAD_HIPS := -0.4         ## m from the surface its hips are treading water (head out)...
const SWIM_HIPS := -0.15         ## ...and swimming (lying in it)
const SWIM_BLEND := 0.4          ## s between treading and swimming
## Swimming at a wall: "Swimming To Edge" swims the last metre and takes hold of the edge with both
## hands (it holds on from EDGE_HOLD to its end, and stays so); keys away from the wall let go.
const EDGE_CLIP := "Swimming To Edge"
const EDGE_REACH := 1.45         ## m from the wall (its hips) it begins: its hips go 1 m, its hands 0.45 m further
const EDGE_HANDS := Vector2(1.43, 1.72)   ## m ahead of and above its root its hands hold the edge
const CAR_AT := Vector3(-9, 0, 2)
const CAR_REACH := 1.5
## Getting into and out of the driver's seat (the car's left), as Mixamo's clips have it. Measured on
## the X Bot as downloaded (clip space: it starts at the origin): where the hips are seated and which
## way they face (deg, 0 = +Z), and when the hands work the door.
const ENTER_CLIP := "Entering Car"
const ENTER_SEAT_HIPS := Vector3(-0.13, 0.88, 1.94)   ## m, at its end (seated, hands on the wheel)
const ENTER_SEAT_FACING := 91.0
const ENTER_DOOR_OPEN := 1.0     ## s: the left hand pulls the door open...
const ENTER_DOOR_SHUT := 4.3     ## s: ...the right pulls it shut before taking the wheel
const ENTER_SIT := Vector2(1.9, 3.0)   ## s it turns and sits down over
const EXIT_CLIP := "Exiting Car"
const EXIT_SEAT_HIPS := Vector3(0.0, 0.88, 0.02)      ## m, at its start (seated)
const EXIT_SEAT_FACING := 3.0
const EXIT_DOOR_OPEN := 0.8      ## s: the left hand pushes the door open...
const EXIT_DOOR_SHUT := 4.2      ## s: ...and, standing and turned back, pushes it shut
const EXIT_RISE := Vector2(2.0, 2.7)   ## s it gets up out of the seat over
const SEATED_HIPS := 0.21        ## m the seated hips are above car.gd's seat origin (its _fit_seat)
const CAR_WALK_REACH := 3.0      ## m from where the clip starts, E walks it there to get in
const CAR_WALK_STOP := 0.12      ## m from that spot it stops, turns, and gets in
const CAR_WALK_NEAR := 0.6       ## m from it, walking stops and the rest is eased (it overshot)
const CAR_SETTLE := 6.0          ## 1/s, how fast that rest is eased
const CAR_TURN_RATE := 4.0       ## rad/s it turns on the spot to face the way the clip begins
const IDLE_SHIFT_AFTER := 12.0   ## s standing still before another idle is played
const IDLE_SHIFTS := ["Sad Idle", "Dwarf Idle"]
const PAGE_KEYS := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9, KEY_0]

var character: CharacterBody3D
var skeleton: Skeleton3D
var yaw_pivot: Node3D
var pitch_pivot: Node3D
var hud: Label
var match_name := ""
var debug_draw := false
var traj_mesh: ImmediateMesh
var hold_yaw := 0.0
var steer := Vector3.ZERO       # the way it is going (unit), swinging round to the keys
const WALK_TURN_RATE := 180.0   ## degrees a second the heading can swing at a walk...
const RUN_TURN_RATE := 150.0    ## ...and at a full run (a 90 degree turn takes 0.6 s, on a curve about 2 m wide)
const TURN_BACK_ANGLE := 2.4    ## rad (about 135 degrees): past this it turns round on the spot instead
var mm_node: AnimationNode
var stairs: Node
var feet: SkeletonModifier3D
var tree: AnimationTree
var state := "mm"               # what the animation tree plays: "mm" or a key of STATE_CLIPS
const STATE_CLIPS := {
	"crouch_still": "crouch_library/Mixamo_CrouchingIdle", "crouch_move": "crouch_move_library/Mixamo_SneakWalk",
	"crawl_still": "crawl_library/Mixamo_LowCrawl_Still", "crawl_move": "crawl_move_library/Mixamo_LowCrawl",
	"stand_still": "walk_library/Mixamo_NeutralIdle",
	"sit_down": "crouch_library/Mixamo_StandingToCrouched", "stand_up": "turn_library/Mixamo_CrouchToStand",
	"turn_run_right": "turn_library/Mixamo_TurnToRunning", "turn_run_left": "turn_library/Mixamo_TurnToRunning_Mirror",
	"turn_right": "turn_library/Mixamo_RightTurn", "turn_left": "turn_library/Mixamo_RightTurn_Mirror",
	"turn_back_right": "turn_library/Mixamo_backTurn", "turn_back_left": "turn_library/Mixamo_backTurn_Mirror",
	# up the stairs: one clip each, so matched the plugin ran to its end and held the last frame
	# (frozen after the first step); played in a loop instead (both loop cleanly; the ones down do not)
	"stairs_walk_up": "stairs_walk_library/Mixamo_WalkingUpTheStairs",
}
## Turning on the spot from a standstill: [seconds the turn takes, degrees the clip turns]. The clip
## is played whole while the body is turned evenly through exactly the angle the keys ask.
const TURNS := {"turn_right": [1.0, -96.0], "turn_left": [1.0, 96.0], "turn_back_right": [1.63, -173.0], "turn_back_left": [1.63, 173.0]}
const TURN_FROM := 50.0         ## degrees off its facing from which a standing start turns on the spot first
const TURN_BACK_FROM := 135.0   ## ...and from which it is the turn right round
## Moves played whole, by rule, from a standstill: seconds each takes. Sitting down and standing up
## hold the facing; the turn into a run (Shift and a side key) turns the body through the angle the
## keys ask between TURN_RUN_FROM and TURN_RUN_TO seconds, as its clip does, and travels as the clip does.
const ACTS := {"sit_down": 0.6, "stand_up": 1.5, "turn_run_right": 1.55, "turn_run_left": 1.55}
const TURN_RUN_FROM := 0.4
const TURN_RUN_TO := 1.0
const TURN_RUN_SPEED := 4.5     ## m/s it is running at when the clip hands over
var act := ""                   # the move being played ("": none)
var act_left := 0.0
var act_yaw := 0.0              # the yaw it began at
var act_by := 0.0               # rad it turns by (turn into a run)
var act_to := Vector3.ZERO      # the way it runs off
var _stood := 0.0               # seconds it has been standing still
var _after_turn := false        # a turn on the spot just ended and no key has been pressed since
const STAND_STILL_AFTER := 1.5  ## s standing (a stop has played out) before the idle is simply played
var turning := ""               # the turn being played ("": none)
var turn_left := 0.0            # seconds of it left
var turn_from := 0.0            # the yaw it stood at
var turn_by := 0.0              # rad it turns by
var turn_to := Vector3.ZERO     # the way it will go when the turn is done
var library := ""               # the database in use
var mode := "stand"             # "stand", "crouch" or "crawl"
var stairs_way := 0             # +1 going up stairs, -1 going down, 0 neither
var _last_y := 0.0
var _last_down := -1000.0
var _rise_ahead := -1000.0       # when a step up was last seen ahead
var _stairs_ahead := false       # stairs further ahead: slowing down for them
var _air := 0.0
var _fall_top := 0.0            # the highest it has been since it last stood on the ground
var _falling := false           # the clip playing is the fall's own (its pose in the air, or "Falling")
var _fall_hips := 1.0           # m the robot's hips are kept above the capsule while it falls
var _leaping := false           # Space at an edge: springing off the ledge (LEAP_CLIP before LEAP_OFF)
var _ground_time := 0.0         # s on the ground since it last left it
var _land_ease := 0.0           # s left of easing the robot's hips down from their fall height after landing
var last_drop := 0.0            ## m it fell the last time it landed
var car: VehicleBody3D
var _car_doors := {1: false, -1: false}   # side -> open
var swimming := false           ## in deep water
var swim_phase := ""            ## while swimming: "" (treading or swimming), "edge" (to the edge), "hang" (holding it)
var _edge_way := Vector3.ZERO   # the way to the wall it holds
var car_phase := ""             ## "", "walk" (to the clip's start), "enter", "seated", "exit"
var _car_start := Transform3D.IDENTITY    # where "Entering Car" starts (the robot's root, facing)
var _car_seat_sink := 0.0       # m the clips' seat is higher than this car's: the robot is lowered that much seated
var _car_door_done := 0         # door moves made in the clip playing (0, 1 opened, 2 shut)
var _idle := 0.0
var _idle_next := 0
# the robot and the downloaded clips
var robot: Node3D
var robot_ap: AnimationPlayer
var robot_skel: Skeleton3D
var robot_clips := []
var mirror: Node
var clip_page := 0
var clip_playing := ""          # a downloaded clip the robot is playing as it came ("": it wears the motion matching)
var clip_left := 0.0
var clip_locked := false        # the move keys do not cut it short
var clip_follow := false        # played on the spot the capsule is (falling, landing, idles); else the clip moves the robot
var clip_exit_speed := 0.0      # m/s the robot carries on at when it ends
var clip_yaw := 0.0             # the way the robot faced when the clip began
var clip_hold := -1.0           # s into the clip it is held at (-1: it plays)
var _robot_hips := -1           # the robot's hips bone
var clip_center := false        # the robot's hips kept over the capsule (a clip that travels by itself)
var clip_still := false         # the keys do not move the capsule meanwhile (a landing, getting up)
var clip_sink := 0.0            # m the robot is put below the capsule (the clip's ground is lower)
var _robot_base := Transform3D.IDENTITY   # where a followed clip's robot stands before _place_robot
var clip_turns := false         # the robot turns as the capsule turns (swimming)
var clip_hips_y := NAN          # world height its hips are kept at (swimming: by the water's surface)
var _hips_from_y := 0.0         # ...eased into from this height over the clip's blend in
var _hips_ease := Vector2.ZERO  # (s left, s in all) of that easing
var _under_clip := false        # this tick the motion matching is being run along under a clip
const CLIP_BLEND_OUT := 0.25    ## s from a clip's last pose into the motion matching


func _ready() -> void:
	_ensure_actions()
	_build_world()
	library = MMRig.MIXAMO_LIBRARY_KEY
	character = MMRig.build(load(MMRig.MIXAMO_LIBRARY_PATH), true, library)
	character.set("emit_result_signal", true)
	add_child(character)
	MMRig.add_stairs(character)
	stairs = get_node("Stairs")
	skeleton = character.get("skeleton")
	feet = skeleton.get_node("FootIK")
	feet.fast_hips_down = true                   # run down stairs the hips kept up, the feet could not reach
	tree = character.get("animation_tree")
	mm_node = tree.tree_root.get_node("MM")
	var model_ap: AnimationPlayer = character.find_children("*", "AnimationPlayer", true, false)[0]
	for key in MMRig.SITUATION_LIBRARIES:
		if ResourceLoader.exists(MMRig.library_path(key)):
			model_ap.add_animation_library(key, load(MMRig.library_path(key)))
	_build_states(model_ap)
	character.connect("on_query_result", func(data: Dictionary): match_name = "%s @ %.1fs" % [str(data.get("animation", "")).get_file(), data.get("time", 0.0)])
	_build_robot()
	_build_camera()
	_build_hud()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _physics_process(delta: float) -> void:
	# the plugin turns the skeleton node by the root motion every frame; rounding builds up until its
	# basis is no longer orthonormal and the plugin's get_quaternion() refuses it. This runs first
	# (parent before child), so it is clean when the plugin reads it.
	skeleton.transform = skeleton.transform.orthonormalized()
	_adjust_facing(delta)
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	_under_clip = false
	if clip_playing != "":
		clip_left -= delta
		if car_phase == "enter" or car_phase == "exit":
			_car_tick()
		_land_ease = maxf(0.0, _land_ease - delta)
		_hips_ease.x = maxf(0.0, _hips_ease.x - delta)
		if clip_left <= 0.0 and clip_playing == "Knocked Out" and "Crouch To Stand" in robot_clips:
			_get_up()
		elif clip_left <= 0.0 and swim_phase == "edge":
			swim_phase = "hang"                      # stays as the clip ends: holding the edge
			clip_left = INF
			robot_ap.pause()
		elif clip_left <= 0.0 and car_phase == "enter":
			car_phase = "seated"                     # stays as the clip ends: seated, hands on the wheel
			clip_left = INF
			robot_ap.pause()
		elif clip_left <= 0.0 or (input.length() > 0.1 and not clip_locked):
			if car_phase == "exit":
				car_phase = ""
			_end_clip()
		elif clip_follow:
			if clip_turns:
				clip_yaw = skeleton.global_basis.get_euler().y   # it turns the way it goes (swimming)
			_robot_base = Transform3D(Basis(Vector3.UP, clip_yaw), skeleton.global_position + Vector3.DOWN * clip_sink)
			robot.global_transform = _robot_base
			_place_robot()
			if clip_hold >= 0.0:
				robot_ap.seek(clip_hold)               # held on one pose (paused, the blend into it would stop too)
			if clip_still:
				input = Vector2.ZERO
			if _leaping and robot_ap.current_animation_position >= LEAP_OFF:
				_leave_ledge()
		else:
			input = Vector2.ZERO                     # the clip moves the robot, not the keys
			if clip_exit_speed > 0.0:
				_keep_running_under_clip()
	var dir := yaw_pivot.global_transform.basis * Vector3(input.x, 0, input.y)
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.01 else Vector3.ZERO
	if car_phase == "walk":
		if input.length() > 0.1:
			car_phase = ""                           # the keys take it elsewhere
		else:
			dir = _car_walk(delta)
	var v_now: Vector3 = character.velocity
	var hspeed := Vector2(v_now.x, v_now.z).length()
	var run := Input.is_action_pressed("run")

	# bursting out of a crouch into a run
	if mode == "crouch" and run and dir != Vector3.ZERO and clip_playing == "" and "Crouched To Sprinting" in robot_clips:
		mode = "stand"
		_play_clip("Crouched To Sprinting", {"locked": true, "exit_speed": SPRINT_OUT_SPEED})
	# a standing start to the side or the back: turn on the spot first, then go. Standing means for
	# a moment: turning back at a run also passes through no speed, and is not a standing start.
	_stood = _stood + delta if hspeed < 0.3 else 0.0
	if turning != "":
		turn_left -= delta
		# the body's facing is set outright, evenly from where it stood to where the keys point (the
		# clips turn at an even rate too). Left to the clip's own root motion it came up short - the
		# cross-fade into the clip swallowed part of it - and drifted the rest of the way afterwards.
		var total: float = TURNS[turning][0]
		var done := clampf(1.0 - turn_left / total, 0.0, 1.0)
		var yaw_now := turn_from + turn_by * done
		skeleton.global_rotation = Vector3(0.0, yaw_now, 0.0)
		hold_yaw = yaw_now                       # the capsule turns with the body, not all at once at the end
		if turn_left <= 0.0:
			turning = ""
			_after_turn = true
			steer = turn_to
			hold_yaw = atan2(turn_to.x, turn_to.z)
			skeleton.global_rotation = Vector3(0.0, hold_yaw, 0.0)
		dir = Vector3.ZERO                       # nothing moves it while it turns
	elif mode == "stand" and state == "mm" and clip_playing == "" and _stood > 0.15 and dir != Vector3.ZERO and character.is_on_floor():
		var off := rad_to_deg(angle_difference(skeleton.global_basis.get_euler().y, atan2(dir.x, dir.z)))
		if absf(off) >= TURN_FROM and absf(off) < TURN_BACK_FROM and run and ResourceLoader.exists(MMRig.library_path("turn_library")):
			# Shift and a side key: one move turns it and sets it off running
			_start_act("turn_run_left" if off > 0.0 else "turn_run_right")
			act_by = deg_to_rad(off)
			act_to = dir
			dir = Vector3.ZERO
		elif absf(off) >= TURN_FROM:
			turning = ("turn_back_" if absf(off) >= TURN_BACK_FROM else "turn_") + ("left" if off > 0.0 else "right")
			if not ResourceLoader.exists(MMRig.library_path("turn_library")):
				turning = ""
			else:
				turn_left = TURNS[turning][0]
				turn_from = skeleton.global_basis.get_euler().y
				turn_by = deg_to_rad(off)
				turn_to = dir
				dir = Vector3.ZERO
	if act != "":
		dir = _run_act(delta)
	if dir != Vector3.ZERO or mode != "stand":
		_after_turn = false
	_swim(dir)
	if swim_phase != "":
		dir = Vector3.ZERO                       # swimming to the edge or holding it: the clip moves it
	_check_ground(delta)
	_use_library(dir != Vector3.ZERO)

	var speed := RUN_SPEED if run else WALK_SPEED
	if swimming:
		speed = SWIM_FAST if run else SWIM_SPEED
	elif mode == "crawl":
		speed = CRAWL_SPEED
	elif mode == "crouch":
		speed = CROUCH_SPEED
	elif stairs_way != 0:
		if stairs_way > 0:
			speed = STAIRS_UP_SPEED if run else STAIRS_WALK_UP_SPEED
		else:
			speed = STAIRS_DOWN_SPEED if run else STAIRS_WALK_DOWN_SPEED
	elif _stairs_ahead and mode == "stand" and not run:
		speed = minf(speed, STAIRS_APPROACH_SPEED)   # running, the stairs are run at their own pace
	# steering: the way it goes swings round to the keys at a rate a body can turn at (a runner takes
	# a curve; the faster, the wider), so it never slides sideways with its legs still running the old
	# way. Turning back (or from a standstill) is not a curve: that is a turn on the spot, taken at once.
	if dir != Vector3.ZERO:
		var between := steer.signed_angle_to(dir, Vector3.UP) if steer != Vector3.ZERO else PI
		if steer == Vector3.ZERO or hspeed < 0.8 or absf(between) > TURN_BACK_ANGLE:
			steer = dir
		else:
			var rate := deg_to_rad(lerpf(WALK_TURN_RATE, RUN_TURN_RATE, clampf((hspeed - WALK_SPEED) / (RUN_SPEED - WALK_SPEED), 0.0, 1.0)))
			steer = steer.rotated(Vector3.UP, clampf(between, -rate * delta, rate * delta)).normalized()
	if not _under_clip:
		character.set("target_velocity", (steer if dir != Vector3.ZERO else Vector3.ZERO) * speed)
	var asked := speed if dir != Vector3.ZERO else 0.0
	var body_speed := 0.0 if _body_at == Vector3.INF else Vector2(skeleton.global_position.x - _body_at.x, skeleton.global_position.z - _body_at.z).length() / delta
	_body_at = skeleton.global_position
	var agree := asked > 0.1 and body_speed > asked * 0.55 and body_speed < asked * 1.6
	_root_share = lerpf(_root_share, ROOT_MOTION_HIGH if agree else ROOT_MOTION_LOW, 1.0 - exp(-0.6931472 * delta / 0.12))
	if act.begins_with("turn_run"):
		_root_share = 1.0                            # the turn into a run travels exactly as its clip does
	(character.get("synchronizer") as Resource).set("root_motion_amount", _root_share)
	# facing: where it goes; with no keys held, the way it was last asked to go (the plugin faces its
	# velocity, which overshoots zero as it stops and would flip it round)
	if dir != Vector3.ZERO:
		hold_yaw = atan2(steer.x, steer.z)
	character.set("is_strafing", dir == Vector3.ZERO and not _under_clip)
	character.set("strafe_facing", hold_yaw)

	# standing a long while: another idle for a change
	_idle = _idle + delta if mode == "stand" and dir == Vector3.ZERO and hspeed < 0.05 and clip_playing == "" else 0.0
	if _idle > IDLE_SHIFT_AFTER:
		_idle = 0.0
		var pick: String = IDLE_SHIFTS[_idle_next % IDLE_SHIFTS.size()]
		_idle_next += 1
		if pick in robot_clips:
			_play_clip(pick, {"follow": true})

	# the camera follows the body you see
	var at := skeleton.global_position + Vector3(0, 1.45, 0)
	if clip_playing != "" and not clip_follow:   # a clip moves the robot itself: follow it
		var hips := robot_skel.global_transform * robot_skel.get_bone_global_pose(robot_skel.find_bone("mixamorig_Hips")).origin
		at = Vector3(hips.x, robot.global_position.y + 1.45, hips.z)
	yaw_pivot.global_position = yaw_pivot.global_position.lerp(at, minf(1.0, 10.0 * delta))
	_update_hud(hspeed)
	if debug_draw:
		_draw_trajectory()


func _start_act(name: String) -> void:
	act = name
	act_left = ACTS[name]
	act_yaw = skeleton.global_basis.get_euler().y
	act_by = 0.0


func _run_act(delta: float) -> Vector3:
	## One tick of a move played whole. Returns the direction the keys count as held (none).
	act_left -= delta
	var t: float = (ACTS[act] as float) - act_left
	if act.begins_with("turn_run"):
		var yaw := act_yaw + act_by * smoothstep(TURN_RUN_FROM, TURN_RUN_TO, t)
		var way := Vector3(sin(yaw), 0.0, cos(yaw))
		var pace := TURN_RUN_SPEED * smoothstep(0.6, 1.5, t)
		skeleton.global_rotation = Vector3(0.0, yaw, 0.0)
		hold_yaw = yaw
		steer = way
		character.velocity = Vector3(way.x * pace, character.velocity.y, way.z * pace)
		character.set("target_velocity", way * pace)
		_under_clip = true                           # the clip's own travel carries the body (see _root_share)
		if act_left <= 0.0:
			steer = act_to
			hold_yaw = atan2(act_to.x, act_to.z)
			skeleton.global_rotation = Vector3(0.0, hold_yaw, 0.0)
			character.velocity = act_to * TURN_RUN_SPEED
			act = ""
	else:
		skeleton.global_rotation = Vector3(0.0, act_yaw, 0.0)   # the clip looks about as it rises: the body keeps its facing
		if act_left <= 0.0:
			_after_turn = act == "stand_up"
			act = ""
	return Vector3.ZERO


func _check_ground(delta: float) -> void:
	## Stairs (up: it stepped up a moment ago; down: it is sinking while on the floor), and falling.
	var now := Time.get_ticks_msec() / 1000.0
	var y := character.global_position.y
	var grounded := character.is_on_floor()
	# a step just ahead (within a stride) switches to the stairs' clip; seen further off, at speed, it
	# only slows the body down to the stairs' pace in time. Switched as far off as it is seen, the
	# stairs' clip ran on flat ground for a couple of metres before the stairs and after the top.
	var ahead := _ground_ahead(LOOK_AHEAD) if grounded else 0.0
	var v := Vector2(character.velocity.x, character.velocity.z).length()
	_stairs_ahead = grounded and v * LOOK_AHEAD_TIME > LOOK_AHEAD and absf(_ground_ahead(v * LOOK_AHEAD_TIME)) > STEP_AHEAD
	if grounded and y < _last_y - 0.004:
		_last_down = now
	elif ahead < -STEP_AHEAD:
		# walking down slowly the capsule sinks only once a stair (every 0.6 s), and between two sinks
		# it counted as flat ground for a moment: the flat walk cut in on every other step
		_last_down = now
	if ahead > STEP_AHEAD:
		# stairs up ahead: their clip (and pace) from before the first step, not from after the first
		# step-up. Running at them it used to reach the stairs at full speed, run up the first half
		# with the flat run's legs (the feet reaching down to the steps sank the body half a metre
		# into them), and only then slow to the stairs' pace all at once
		_rise_ahead = now
	_last_y = y
	stairs_way = 0
	if mode == "stand":
		if now - (stairs.get("last_step_up") as float) < STAIRS_HOLD or now - _rise_ahead < STAIRS_HOLD * 0.5:
			stairs_way = 1
		elif now - _last_down < STAIRS_HOLD * 0.5:
			stairs_way = -1
	if swimming:
		_air = 0.0                               # held at the surface: not falling, nothing to land from
		_fall_top = y
		_ground_time = 0.0
		return
	if grounded:
		if _air > LAND_AIR:
			_land(_fall_top - y)
		elif _falling and _ground_time > 0.3:
			_land(0.0)                               # held in the air pose but never fell (Space at no real edge)
		_ground_time += delta
		_air = 0.0
		# the ground it stands on. On flat ground that is where the capsule's foot is; rolling over a
		# ledge's edge the round bottom sinks up to EDGE_ROLL below the edge before it lets go, so there
		# the ground it stood on is kept (no higher than that above it)
		if character.get_floor_normal().y > 0.98:
			_fall_top = y
		else:
			_fall_top = clampf(_fall_top, y, y + EDGE_ROLL)
	else:
		_air += delta
		_ground_time = 0.0
		_fall_top = maxf(_fall_top, y)
		if (_air > FALL_AFTER or (_air > FALL_SEEN_AFTER and _ground_below() > FALL_SEEN)) and clip_playing == "" and DROP_CLIP in robot_clips:
			mode = "stand"
			_start_fall()
			if _drop_below() > FALL_ARMS_UP and "Landing" in robot_clips:
				_play_clip("Landing", {"follow": true, "locked": true, "start": FALL_POSE, "hold": true, "center": true})
			else:
				_play_clip(DROP_CLIP, {"follow": true, "locked": true, "start": DROP_AIR, "hold": true, "center": true})
		elif _air > FALL_FLAT_AFTER and _falling and clip_playing != "Falling" and "Falling" in robot_clips:
			_next_clip("Falling", {"follow": true, "locked": true, "loop": true, "center": true})


func _start_fall() -> void:
	## From here the clip playing is the fall's: its hips stay as high over the capsule as now.
	_falling = true
	_ground_time = 0.0
	var hips := robot_skel.global_transform * robot_skel.get_bone_global_pose(_robot_hips).origin
	_fall_hips = hips.y - character.global_position.y


func _land(drop: float) -> void:
	## Back on the ground after falling `drop` m: a landing as hard as the fall.
	if clip_playing != "" and not _falling:
		return                                   # a move of its own (a jump) lands by itself
	_falling = false
	_land_ease = LAND_EASE              # the landing blends in from the fall pose: its hips come down with it
	last_drop = drop
	if drop < LAND_SOFT or not DROP_CLIP in robot_clips:
		if clip_playing != "":
			_end_clip()
		return
	if drop >= LAND_KNOCKOUT and "Knocked Out" in robot_clips:
		_next_clip("Knocked Out", {"follow": true, "start": KNOCKOUT_START, "locked": true, "still": true, "center": true})
	elif drop >= LAND_HARD and "Landing" in robot_clips:
		_next_clip("Landing", {"follow": true, "start": LANDING_START, "locked": true, "still": true, "center": true})
	elif drop >= LAND_NORMAL:
		_next_clip(DROP_CLIP, {"follow": true, "start": DROP_TOUCH, "length": DROP_STAND - DROP_TOUCH, "locked": true, "still": true, "center": true})
	else:
		_next_clip(DROP_CLIP, {"follow": true, "start": DROP_SOFT_FROM, "length": DROP_STAND - DROP_SOFT_FROM, "locked": true, "still": true, "center": true})


func _in_pool(p: Vector3) -> bool:
	return p.x > POOL_MIN.x and p.x < POOL_MAX.x and p.z > POOL_MIN.y and p.z < POOL_MAX.y


func _water_depth() -> float:
	## m of water over the ground under the capsule (0 off the pool).
	var p := character.global_position
	if not _in_pool(p):
		return 0.0
	return WATER_Y - (p.y - _ground_below())


func _swim(dir: Vector3) -> void:
	## Into deep water (walked down the slope, or fallen or jumped in) it swims; where it can stand
	## again it walks. Swimming it floats with its feet SWIM_FEET under the surface, treads water
	## standing still and swims moving, and swum at a wall it takes hold of the edge.
	var at := character.global_position
	if not swimming:
		if _in_pool(at) and at.y < WATER_Y - 0.3 and _water_depth() > SWIM_DEPTH:
			_start_swim()
		return
	if not _in_pool(at) or _water_depth() < SWIM_DEPTH - SWIM_OUT:
		_stop_swim()
		return
	character.global_position.y = WATER_Y - SWIM_FEET
	character.velocity.y = 0.0
	if swim_phase == "hang":
		# holding the edge: keys away from the wall let go (the keys' own way: the clip zeroes them)
		var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		var away := yaw_pivot.global_transform.basis * Vector3(input.x, 0.0, input.y)
		if input.length() > 0.1 and Vector3(away.x, 0.0, away.z).normalized().dot(_edge_way) < -0.5:
			_let_go()
		return
	if swim_phase == "edge":
		return
	var want := "Swimming" if dir != Vector3.ZERO else "Treading Water"
	if clip_playing != want and want in robot_clips:
		_next_clip(want, {"follow": true, "locked": true, "loop": true, "turn": true, "center": true,
			"hips_y": WATER_Y + (SWIM_HIPS if want == "Swimming" else TREAD_HIPS), "blend": SWIM_BLEND})
	if dir != Vector3.ZERO and EDGE_CLIP in robot_clips:
		var wall := _wall_ahead(at, dir)
		if wall != Vector3.ZERO:
			_swim_to_edge(at, wall)


func _start_swim() -> void:
	swimming = true
	swim_phase = ""
	mode = "stand"
	_falling = false                             # fallen or jumped in: the water takes it, no landing
	_leaping = false
	_land_ease = 0.0
	character.velocity = Vector3(character.velocity.x, 0.0, character.velocity.z) * 0.3
	_next_clip("Treading Water", {"follow": true, "locked": true, "loop": true, "turn": true, "center": true,
		"hips_y": WATER_Y + TREAD_HIPS, "blend": SWIM_BLEND})


func _stop_swim() -> void:
	swimming = false
	swim_phase = ""
	if clip_playing != "":
		_end_clip()


func _wall_ahead(at: Vector3, way: Vector3) -> Vector3:
	## The pool wall it is swimming at within EDGE_REACH (its way out: a unit vector), else zero. The
	## near end has the steps: no edge to take hold of there.
	var walls := [[Vector3.RIGHT, POOL_MAX.x - at.x], [Vector3.LEFT, at.x - POOL_MIN.x], [Vector3.FORWARD, at.z - POOL_MIN.y]]
	for w in walls:
		if way.dot(w[0]) > 0.7 and (w[1] as float) < EDGE_REACH:
			return w[0]
	return Vector3.ZERO


func _swim_to_edge(at: Vector3, wall: Vector3) -> void:
	## Facing the wall, the clip set so its hands end on the edge (the deck's rim) straight ahead.
	var from_wall := (POOL_MAX.x - at.x) if wall == Vector3.RIGHT else ((at.x - POOL_MIN.x) if wall == Vector3.LEFT else (at.z - POOL_MIN.y))
	var rim := at + wall * from_wall
	var root := Vector3(rim.x, 0.0, rim.z) - wall * EDGE_HANDS.x
	root.y = -EDGE_HANDS.y                       # its hands at the deck's height
	swim_phase = "edge"
	_edge_way = wall
	# straight in: blended, the swim's pose (its hips carried a couple of metres along its clip, and
	# held over the capsule) showed that far ahead for a moment at the edge clip's spot
	_next_clip(EDGE_CLIP, {"locked": true, "at": Transform3D(Basis(Vector3.UP, atan2(wall.x, wall.z)), root), "blend": 0.0})


func _let_go() -> void:
	## Off the edge, back to treading water where its hips are (the clip carried them a metre on).
	var hips := robot_skel.global_transform * robot_skel.get_bone_global_pose(_robot_hips).origin
	var spot := Vector3(hips.x, character.global_position.y, hips.z)
	character.global_position = spot
	skeleton.global_position = spot
	swim_phase = ""
	_next_clip("Treading Water", {"follow": true, "locked": true, "loop": true, "turn": true, "center": true,
		"hips_y": WATER_Y + TREAD_HIPS, "blend": SWIM_BLEND})


func _seat_frame(seat_hips: Vector3, seat_facing: float) -> Transform3D:
	## Where a car clip's robot stands (root on the ground, facing) so that its hips, at `seat_hips`
	## facing `seat_facing` deg in the clip, are on the driver's seat, facing the car's way. Also sets
	## how much higher the clip's seat is than this car's (_car_seat_sink).
	var seat: Transform3D = car.seat(1)
	var yaw := atan2(seat.basis.z.x, seat.basis.z.z) - deg_to_rad(seat_facing)
	var hips := seat.origin + Vector3.UP * SEATED_HIPS
	var flat := Vector3(seat_hips.x, 0.0, seat_hips.z).rotated(Vector3.UP, yaw)
	var ground: float = car.door_spot(1).y
	_car_seat_sink = seat_hips.y - (hips.y - ground)
	return Transform3D(Basis(Vector3.UP, yaw), Vector3(hips.x - flat.x, ground, hips.z - flat.z))


func _plan_get_in() -> void:
	_car_start = _seat_frame(ENTER_SEAT_HIPS, ENTER_SEAT_FACING)


func _car_walk(delta: float) -> Vector3:
	## E by the car: walk to where "Entering Car" starts, slow into the spot, turn to face the way the
	## clip begins, then get in. Returns the way to go (none once there).
	var to := _car_start.origin - character.global_position
	to.y = 0.0
	if to.length() > CAR_WALK_NEAR:
		return to.normalized()
	# the last bit is slid (walked, it overshot the spot and came back), turning meanwhile
	var step := to * minf(1.0, CAR_SETTLE * delta)
	character.global_position += step
	skeleton.global_position += step
	var want := _car_start.basis.get_euler().y
	var now := skeleton.global_basis.get_euler().y
	var off := angle_difference(now, want)
	var yaw := now + clampf(off, -CAR_TURN_RATE * delta, CAR_TURN_RATE * delta)
	skeleton.global_rotation = Vector3(0.0, yaw, 0.0)
	hold_yaw = yaw
	var speed := Vector2(character.velocity.x, character.velocity.z).length()
	if to.length() < CAR_WALK_STOP and absf(off) < 0.05 and speed < 0.3:
		_get_in()
	return Vector3.ZERO


func _get_in() -> void:
	car_phase = "enter"
	_car_door_done = 0
	character.velocity = Vector3.ZERO
	_play_clip(ENTER_CLIP, {"locked": true, "at": _car_start, "blend": 0.3})


func _get_out() -> void:
	## From the seat: "Exiting Car" eased in from the seated pose; where it ends the capsule is put.
	var at := _seat_frame(EXIT_SEAT_HIPS, EXIT_SEAT_FACING)
	car_phase = "exit"
	_car_door_done = 0
	# straight in, not blended: both are the same seated pose, and a blend also carried the robot's
	# move to the new clip's ground spot (its hips swung 2 m out of the car and back)
	_next_clip(EXIT_CLIP, {"locked": true, "at": at, "blend": 0.0})
	_car_tick()                                  # lowered onto this car's seat from the first frame


func _car_tick() -> void:
	## While getting in or out: the robot lowered onto this car's seat as it sits (raised as it gets
	## up: the clips' seat is higher), and the door opened and shut as the hands work it.
	var t := robot_ap.current_animation_position
	var sink: float
	var times: Vector2
	if car_phase == "enter":
		sink = _car_seat_sink * smoothstep(ENTER_SIT.x, ENTER_SIT.y, t)
		times = Vector2(ENTER_DOOR_OPEN, ENTER_DOOR_SHUT)
	else:
		sink = _car_seat_sink * (1.0 - smoothstep(EXIT_RISE.x, EXIT_RISE.y, t))
		times = Vector2(EXIT_DOOR_OPEN, EXIT_DOOR_SHUT)
	robot.global_position = _robot_base.origin + Vector3.DOWN * sink
	if _car_door_done == 0 and t >= times.x:
		_set_car_door(1, true)
		_car_door_done = 1
	elif _car_door_done == 1 and t >= times.y:
		_set_car_door(1, false)
		_car_door_done = 2


func _set_car_door(side: int, open: bool) -> void:
	if _car_doors[side] != open:
		_car_doors[side] = open
		car.set_door(open, side)


func _place_robot() -> void:
	## A clip played over the capsule: the robot is put so its hips are over the capsule (`clip_center`:
	## the clip travels by itself), and while it falls, as high over it as when it left the ground (the
	## clips' poses in the air are high above their own ground: held as they are, the robot rose a metre
	## or more going over the edge). Run again each time the robot's pose is updated, with that pose:
	## worked out in the tick from the pose before, the hips jumped over a metre as a clip changed.
	if clip_playing == "" or not clip_follow or not (clip_center or _falling or _land_ease > 0.0 or not is_nan(clip_hips_y)):
		return
	robot.global_transform = _robot_base
	var hips := robot_skel.global_transform * robot_skel.get_bone_global_pose(_robot_hips).origin
	var shift := Vector3.ZERO
	if clip_center:
		shift.x = _robot_base.origin.x - hips.x
		shift.z = _robot_base.origin.z - hips.z
	if not is_nan(clip_hips_y):
		var target := clip_hips_y
		if _hips_ease.x > 0.0:
			target = lerpf(clip_hips_y, _hips_from_y, _hips_ease.x / _hips_ease.y)
		shift.y = target - hips.y
	elif _falling:
		shift.y = _fall_hips - (hips.y - _robot_base.origin.y)
	elif _land_ease > 0.0:
		# landed: from the fall's hips height into the landing pose's own, as the pose blends over (cut
		# off at once, the hips dropped 1.4 m in a tick: the pose was still the one in the air)
		shift.y = (_fall_hips - (hips.y - _robot_base.origin.y)) * _land_ease / LAND_EASE
	robot.global_position += shift


func _drop_below() -> float:
	## m from the ground it last stood on down to the ground under it now: the drop it is falling.
	return _fall_top - (character.global_position.y - _ground_below())


func _ground_below() -> float:
	## m down to the ground under the capsule (far: nothing under it).
	var at := character.global_position
	# from a little above the capsule's foot: from the foot itself, standing, the ray began on the
	# ground's surface and missed it (a step in the pool then looked 50 m deep)
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.3, at + Vector3.DOWN * 50.0)
	q.exclude = [character.get_rid()]
	var hit := character.get_world_3d().direct_space_state.intersect_ray(q)
	return 50.0 if hit.is_empty() else at.y - (hit.position as Vector3).y


func _next_clip(clip: String, options: Dictionary) -> void:
	## Straight on from the clip playing into another, eased from its pose (not via the motion matching).
	clip_playing = ""
	_play_clip(clip, options)


func _ledge_ahead() -> bool:
	## A drop of more than LAND_SOFT within LEAP_EDGE ahead of where it faces.
	var yaw := skeleton.global_basis.get_euler().y
	var way := Vector3(sin(yaw), 0.0, cos(yaw))
	var at := character.global_position
	var space := character.get_world_3d().direct_space_state
	for d in [0.35, 0.55, LEAP_EDGE]:
		var p: Vector3 = at + way * d
		var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.5, p + Vector3.DOWN * 50.0)
		q.exclude = [character.get_rid()]
		var hit := space.intersect_ray(q)
		if hit.is_empty() or at.y - (hit.position as Vector3).y > LAND_SOFT:
			return true
	return false


func _jump_down() -> void:
	## Space at an edge: crouch and spring off the ledge (the clip's ground is LEAP_LEDGE below its
	## ledge, so the robot is put that far below the capsule standing on ours).
	character.velocity = Vector3.ZERO
	_leaping = true
	_play_clip(LEAP_CLIP, {"follow": true, "locked": true, "still": true, "sink": LEAP_LEDGE})


func _leave_ledge() -> void:
	## Near the top of the leap: the capsule is brought under the hips (the clip has carried them
	## forward), sent on over the edge, and the coming-down pose is held until it lands.
	_leaping = false
	var hips := robot_skel.global_transform * robot_skel.get_bone_global_pose(_robot_hips).origin
	var spot := Vector3(hips.x, character.global_position.y, hips.z)
	var way := Vector3(sin(clip_yaw), 0.0, cos(clip_yaw))
	character.global_position = spot
	skeleton.global_position = spot
	character.velocity = way * LEAP_SPEED
	character.set("target_velocity", way * LEAP_SPEED)
	steer = way
	hold_yaw = clip_yaw
	_start_fall()
	if _drop_below() > FALL_ARMS_UP and "Landing" in robot_clips:
		_next_clip("Landing", {"follow": true, "locked": true, "start": FALL_POSE, "hold": true, "center": true, "blend": 0.3})
	else:
		_next_clip(LEAP_CLIP, {"follow": true, "locked": true, "start": LEAP_AIR, "hold": true, "center": true, "blend": 0.3})


func _get_up() -> void:
	## Knocked out by a long fall, it gets up: "Crouch To Stand" is eased in from the lying pose, where it
	## lies (both keep their hips over the capsule, which stayed where it landed), facing as it faced.
	character.velocity = Vector3.ZERO
	skeleton.global_rotation = Vector3(0.0, clip_yaw, 0.0)
	hold_yaw = clip_yaw
	clip_playing = ""                            # handed straight on: the robot blends from where it lies
	_play_clip("Crouch To Stand", {"follow": true, "locked": true, "still": true, "center": true, "blend": GET_UP_BLEND})


const LOOK_AHEAD := 0.45          ## m ahead a step switches to the stairs' clip (about a stride)
const LOOK_AHEAD_TIME := 0.9     ## s of its movement ahead a step slows it to the stairs' pace
const STEP_AHEAD := 0.06          ## m higher or lower there than its feet: a step up or down ahead


## How much higher (+) or lower (-) the ground is `distance` ahead of where it is going.
func _ground_ahead(distance: float) -> float:
	var v := Vector3(character.velocity.x, 0.0, character.velocity.z)
	var asked: Vector3 = character.get("target_velocity")
	asked.y = 0.0
	if asked.length() > v.length():
		v = asked                                            # pressed against a riser, the velocity is gone
	if v.length() < 0.2:
		return 0.0
	var at := character.global_position + v.normalized() * distance
	# from well above: a couple of metres ahead, stairs up are already higher than the body's head
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 2.0, at + Vector3.DOWN * 0.6)
	q.exclude = [character.get_rid()]
	var hit := character.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or (hit.normal as Vector3).y < 0.7:
		return 0.0
	return (hit.position as Vector3).y - character.global_position.y


func _build_states(model_ap: AnimationPlayer) -> void:
	## Crouched and crawling have one clip to move and one to stay put: those are simply played, in a
	## loop, and cross-faded with the motion matching (searching a database of one clip, the plugin
	## kept ending up holding a single frame, and the body was dragged along frozen).
	var blend: AnimationNodeBlendTree = tree.tree_root
	var states := AnimationNodeTransition.new()
	states.xfade_time = 0.25
	states.input_count = STATE_CLIPS.size() + 1
	states.set_input_name(0, "mm")
	blend.add_node("State", states)
	blend.disconnect_node("output", 0)
	blend.connect_node("State", 0, "MM")
	var i := 1
	for state in STATE_CLIPS:
		var clip: String = STATE_CLIPS[state]
		var anim: Animation = model_ap.get_animation(clip)
		anim.loop_mode = Animation.LOOP_NONE if TURNS.has(state) or ACTS.has(state) else Animation.LOOP_LINEAR
		var node := AnimationNodeAnimation.new()
		node.animation = clip
		blend.add_node(state, node)
		states.set_input_name(i, state)
		blend.connect_node("State", i, state)
		i += 1
	blend.connect_node("output", 0, "State")


func _use_library(moving: bool) -> void:
	## Which animation runs: the motion matching (with the pose database for the situation; on stairs
	## the feet stay as the clip has them), or the crouch / crawl clip for moving or staying put.
	var want_state := "mm"
	if act != "":
		want_state = act
	elif turning != "":
		want_state = turning
	elif mode == "stand" and not moving and (_after_turn or _stood > STAND_STILL_AFTER):
		# standing: the idle itself, not whatever the matching makes of "not moving" (after a turn on
		# the spot it played the end of a walk: the feet took steps on the spot)
		want_state = "stand_still"
	elif mode == "crawl":
		want_state = "crawl_move" if moving else "crawl_still"
	elif mode == "crouch":
		want_state = "crouch_move" if moving else "crouch_still"
	elif moving and stairs_way > 0 and not Input.is_action_pressed("run"):
		want_state = "stairs_walk_up"
	if want_state != state:
		state = want_state
		tree.set("parameters/State/transition_request", state)
	# flat ground: the walk's clips or the run's (the run's until it has slowed down from one)
	var fast := Vector2(character.velocity.x, character.velocity.z).length() > 2.6
	var want: String = "run_library" if (moving and Input.is_action_pressed("run")) or fast else "walk_library"
	if _stairs_ahead and not fast and not Input.is_action_pressed("run"):
		# slowed for the stairs ahead: the run has nothing between a run and a stop (it stood still
		# in the idle, gliding on at 1.7 m/s); the last strides are walked, as people do
		want = "walk_library"
	if stairs_way > 0:
		want = "run_library" if Input.is_action_pressed("run") else "stairs_walk_library"
	elif stairs_way < 0:
		want = "run_library" if Input.is_action_pressed("run") else "walk_library"   # feet on the steps, below
	if want != MMRig.MIXAMO_LIBRARY_KEY and not ResourceLoader.exists(MMRig.library_path(want)):
		want = MMRig.MIXAMO_LIBRARY_KEY
	# down the stairs, and running up, Mixamo's stairs clips squat (they were made for much steeper
	# stairs: the knees never straighten and the feet hung 0.4 m above our steps): the flat walk or
	# run is played instead and the foot IK puts its feet on the steps. Run up, the hips follow the
	# higher foot and rise at once (else the body sank into a lunge).
	feet.follow_ground = stairs_way <= 0 or Input.is_action_pressed("run")
	feet.fast_hips_up = stairs_way > 0 and Input.is_action_pressed("run")
	feet.hips_by_higher_foot = feet.fast_hips_up
	# lying down the feet drag along the ground; on stairs the capsule goes up a step at a time and
	# would tear a locked foot loose at every one
	feet.lock_feet = mode != "crawl" and stairs_way == 0
	if want != library:
		library = want
		mm_node.set("library", want)


func _adjust_facing(delta: float) -> void:
	## Holden's "adjustment": the body turns by the clip's own root motion, so a clip that turns
	## slower than asked leaves it facing off to one side. Pull its yaw toward the capsule's
	## (which faces where it is going) with a damper. The plugin's synchronizer only does this for
	## position.
	var v: Vector3 = character.velocity
	if Vector2(v.x, v.z).length() < 0.2:
		return                                   # standing: let the clip's own turn finish
	var body_yaw := skeleton.global_basis.get_euler().y
	var off := angle_difference(body_yaw, character.global_rotation.y)
	var turn := off * (1.0 - exp(-0.6931472 * delta / MMRig.FACING_ADJUST_HALFLIFE))
	skeleton.global_rotate(Vector3.UP, turn)


func _unhandled_input(event: InputEvent) -> void:
	var hspeed := Vector2(character.velocity.x, character.velocity.z).length()
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw_pivot.rotate_y(-event.relative.x * MOUSE_SENS)
		pitch_pivot.rotation.x = clampf(pitch_pivot.rotation.x - event.relative.y * MOUSE_SENS, -1.2, 0.4)
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed("crouch") and clip_playing == "":
		if mode == "stand" and hspeed >= SLIDE_MIN_SPEED and "Running Slide" in robot_clips:
			_play_clip("Running Slide", {"locked": true, "exit_speed": SLIDE_EXIT_SPEED})
		elif act == "" and turning == "":
			mode = "stand" if mode == "crouch" else "crouch"
			if hspeed < 0.3 and character.is_on_floor():   # from a standstill: sit down / stand up as a move
				_start_act("sit_down" if mode == "crouch" else "stand_up")
	elif event.is_action_pressed("prone") and clip_playing == "":
		mode = "stand" if mode == "crawl" else "crawl"
	elif event.is_action_pressed("jump") and clip_playing == "" and mode == "stand" and character.is_on_floor():
		if LEAP_CLIP in robot_clips and _ledge_ahead():
			_jump_down()
		elif hspeed >= SLIDE_MIN_SPEED and "Running Jump" in robot_clips:
			_play_clip("Running Jump", {"locked": true, "exit_speed": JUMP_EXIT_SPEED})
		elif "Jumping" in robot_clips:
			_play_clip("Jumping", {"locked": true})
	elif event.is_action_pressed("interact") and car != null:
		if car_phase == "seated":
			_get_out()
		elif car_phase == "" and clip_playing == "" and ENTER_CLIP in robot_clips:
			_plan_get_in()
			if character.global_position.distance_to(_car_start.origin) < CAR_WALK_REACH \
					or character.global_position.distance_to(car.door_spot(1)) < CAR_WALK_REACH:
				car_phase = "walk"
	elif event.is_action_pressed("door") and car != null and clip_playing == "":
		# the nearer front door, if its handle is within reach: open it, or shut it
		var side: int = car.nearest_side(character.global_position)
		if character.global_position.distance_to(car.door_spot(side)) < CAR_REACH:
			_set_car_door(side, not _car_doors[side])
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_P:
			debug_draw = not debug_draw
			traj_mesh.clear_surfaces()
		elif event.keycode in [KEY_BRACKETLEFT, KEY_BRACKETRIGHT]:
			var pages := maxi(1, ceili(robot_clips.size() / 10.0))
			clip_page = posmod(clip_page + (1 if event.keycode == KEY_BRACKETRIGHT else -1), pages)
		elif event.keycode in PAGE_KEYS:
			var i: int = clip_page * 10 + PAGE_KEYS.find(event.keycode)
			if i < robot_clips.size():
				_play_clip(robot_clips[i])


func _update_hud(hspeed: float) -> void:
	var state := mode
	if stairs_way != 0:
		state = "stairs up" if stairs_way > 0 else "stairs down"
	var playing := ("clip: " + clip_playing) if clip_playing != "" else ("matching " + match_name)
	var pages := maxi(1, ceili(robot_clips.size() / 10.0))
	var keys := ""
	for k in 10:
		var i := clip_page * 10 + k
		if i >= robot_clips.size():
			break
		keys += "%d %s   " % [(k + 1) % 10, robot_clips[i]]
		if k % 5 == 4:
			keys += "\n"
	hud.text = "WASD move   Shift run   C crouch / slide   Z crawl   Space jump (at an edge: jump down)   E get in / out of the car   F car door   pool: swim   P path   Esc mouse\n" \
		+ "%s   %.2f m/s   %s   last fall %.1f m\n\nclips as downloaded, page %d / %d  ( [ ] other pages ):\n%s" % [state, hspeed, playing, last_drop, clip_page + 1, pages, keys]


func _build_robot() -> void:
	## Mixamo's X Bot, wearing our character's motion; our character itself is hidden. It also holds
	## every downloaded clip as it came, for the number keys and the one-off moves.
	var bot: Node3D = load(MIXAMO_DIR + "X Bot.fbx").instantiate()
	bot.name = "XBot"
	add_child(bot)
	robot = bot
	robot_ap = bot.find_children("*", "AnimationPlayer", true, false)[0]
	robot_skel = bot.find_children("*", "Skeleton3D", true, false)[0]
	_robot_hips = robot_skel.find_bone("mixamorig_Hips")
	robot_skel.skeleton_updated.connect(_place_robot)   # with each new pose (see _place_robot)
	var lib := AnimationLibrary.new()
	var files := Array(DirAccess.get_files_at(MIXAMO_DIR))
	files.sort()
	for f in files:
		if not f.ends_with(".fbx") or f.get_basename() == "X Bot":
			continue
		var scene: Node = load(MIXAMO_DIR + f).instantiate()
		var ap: AnimationPlayer = scene.find_children("*", "AnimationPlayer", true, false)[0]
		var clip: Animation = ap.get_animation("mixamo_com").duplicate()
		clip.loop_mode = Animation.LOOP_NONE
		lib.add_animation(f.get_basename(), clip)
		robot_clips.append(f.get_basename())
		scene.free()
	robot_ap.add_animation_library("mixamo", lib)
	mirror = PoseMirror.new()
	mirror.name = "PoseMirror"
	add_child(mirror)
	mirror.setup(skeleton, bot)
	mirror.active = true
	for mi in character.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).visible = false


func _play_clip(clip: String, options := {}) -> void:
	## The robot plays a downloaded clip as it came, from where it stands. Options:
	## locked: the move keys do not end it early; exit_speed: it carries on forward at this speed;
	## follow: played on the spot the capsule is, which the keys still move (falling, idles);
	## loop: until ended; start: seconds into the clip to begin at; length: seconds played at most;
	## blend: seconds eased in from the pose before (0.15); hold: stays on the pose at `start`;
	## center: its hips kept over the capsule; still: the keys do not move the capsule meanwhile;
	## sink: m the robot is put below the capsule (the clip stands on ground that much higher);
	## at: where the robot stands (root and facing) instead of where the capsule is;
	## turn: it turns as the capsule does; hips_y: its hips kept at this world height.
	if clip_playing != "":
		_end_clip()
	mirror.active = false                        # the robot's own animation player takes over
	var anim := robot_ap.get_animation("mixamo/" + clip)
	anim.loop_mode = Animation.LOOP_LINEAR if options.get("loop", false) else Animation.LOOP_NONE
	var start: float = options.get("start", 0.0)
	clip_playing = clip
	clip_yaw = (options["at"] as Transform3D).basis.get_euler().y if options.has("at") else skeleton.global_basis.get_euler().y
	clip_locked = options.get("locked", false)
	clip_follow = options.get("follow", false)
	clip_exit_speed = options.get("exit_speed", 0.0)
	clip_center = options.get("center", false)
	clip_still = options.get("still", false)
	clip_sink = options.get("sink", 0.0)
	clip_turns = options.get("turn", false)
	clip_hips_y = options.get("hips_y", NAN)
	var ease_in: float = options.get("blend", 0.15)
	if not is_nan(clip_hips_y) and ease_in > 0.0:
		# from the hips' height now (treading, swimming, holding the edge: each at its own height)
		_hips_from_y = (robot_skel.global_transform * robot_skel.get_bone_global_pose(_robot_hips).origin).y
		_hips_ease = Vector2(ease_in, ease_in)
	else:
		_hips_ease = Vector2.ZERO
	var hold: bool = options.get("hold", false)
	clip_left = INF if options.get("loop", false) or hold else minf(anim.length - start, options.get("length", INF))
	clip_hold = start if hold else -1.0
	# where it stands from the first pose on: the seek below updates the pose (and _place_robot) at once
	_robot_base = options.get("at", Transform3D(Basis(Vector3.UP, clip_yaw), skeleton.global_position + Vector3.DOWN * clip_sink))
	robot.global_transform = _robot_base
	var blend: float = options.get("blend", 0.15)
	robot_ap.play("mixamo/" + clip, blend)
	if start > 0.0 or blend == 0.0:
		robot_ap.seek(start, true)         # the new pose at once (else the last one stood a tick on the new spot)


func _keep_running_under_clip() -> void:
	## A move made at a run (jump, slide): the motion matching, out of sight, keeps running along
	## under the robot, so when the clip ends it is already in its run and not standing still.
	var hips := robot_skel.global_transform * robot_skel.get_bone_global_pose(robot_skel.find_bone("mixamorig_Hips")).origin
	var spot := Vector3(hips.x, character.global_position.y, hips.z)
	var way := Vector3(sin(clip_yaw), 0.0, cos(clip_yaw))
	character.global_position = spot
	skeleton.global_position = spot
	skeleton.global_rotation = Vector3(0.0, clip_yaw, 0.0)
	character.velocity = way * clip_exit_speed
	character.set("target_velocity", way * clip_exit_speed)
	character.set("is_strafing", false)
	steer = way
	hold_yaw = clip_yaw
	_under_clip = true


func _end_clip() -> void:
	## Back to wearing the motion matching: where the capsule is (a clip played on the spot), or
	## where and the way the clip left the robot.
	if not clip_follow:
		var hips := robot_skel.get_bone_global_pose(robot_skel.find_bone("mixamorig_Hips"))
		var world := robot_skel.global_transform * hips
		var rest := robot_skel.get_bone_global_rest(robot_skel.find_bone("mixamorig_Hips")).basis
		var facing := (robot_skel.global_transform.basis * hips.basis * rest.inverse()) * Vector3(0, 0, 1)
		var yaw := atan2(facing.x, facing.z)
		var spot := Vector3(world.origin.x, character.global_position.y, world.origin.z)
		character.global_position = spot
		character.velocity = Vector3(sin(yaw), 0.0, cos(yaw)) * clip_exit_speed    # a slide gets up running
		skeleton.global_position = spot
		skeleton.global_rotation = Vector3(0.0, yaw, 0.0)
		hold_yaw = yaw
	mirror.fade_in(CLIP_BLEND_OUT)               # ease from the clip's last pose into the motion matching
	clip_playing = ""
	clip_locked = false
	clip_follow = false
	clip_exit_speed = 0.0
	clip_hold = -1.0
	clip_center = false
	clip_still = false
	clip_sink = 0.0
	clip_turns = false
	clip_hips_y = NAN
	_falling = false
	_leaping = false
	robot_ap.stop()
	mirror.active = true


func _ensure_actions() -> void:
	## The game's player script registers these at run time; this scene has no player, so it does.
	for pair in [["move_forward", KEY_W], ["move_back", KEY_S], ["move_left", KEY_A], ["move_right", KEY_D],
			["run", KEY_SHIFT], ["crouch", KEY_C], ["prone", KEY_Z], ["jump", KEY_SPACE], ["interact", KEY_E], ["door", KEY_F]]:
		if InputMap.has_action(pair[0]):
			continue
		InputMap.add_action(pair[0])
		var ev := InputEventKey.new()
		ev.physical_keycode = pair[1]
		InputMap.action_add_event(pair[0], ev)


func _build_world() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.72, 0.78, 0.86)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.55, 0.57, 0.6)
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 35, 0)
	sun.shadow_enabled = true
	add_child(sun)
	# a checkered floor, so speed and turns read at a glance
	var img := Image.create(2, 2, false, Image.FORMAT_RGB8)
	img.fill(Color(0.62, 0.62, 0.6))
	img.set_pixel(0, 0, Color(0.5, 0.5, 0.48))
	img.set_pixel(1, 1, Color(0.5, 0.5, 0.48))
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.uv1_triplanar = true                     # 1 m squares whatever the piece's size
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3(0.5, 0.5, 0.5)
	# the floor in four pieces round the pool's hole, deep enough that their sides are its walls
	var half := 100.0
	var deep := 3.0
	for r in [Rect2(-half, -half, POOL_MIN.x + half, 2.0 * half), Rect2(POOL_MAX.x, -half, half - POOL_MAX.x, 2.0 * half),
			Rect2(POOL_MIN.x, -half, POOL_MAX.x - POOL_MIN.x, POOL_MIN.y + half), Rect2(POOL_MIN.x, POOL_MAX.y, POOL_MAX.x - POOL_MIN.x, half - POOL_MAX.y)]:
		var rect: Rect2 = r
		_drop_block(Vector3(rect.get_center().x, -deep * 0.5, rect.get_center().y), Vector3(rect.size.x, deep, rect.size.y), mat)
	_build_pool()
	for i in 6:                                  # a few posts to run around
		var post := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.25
		cyl.bottom_radius = 0.25
		cyl.height = 1.2
		post.mesh = cyl
		post.position = Vector3(cos(i * TAU / 6.0) * 6.0, 0.6, sin(i * TAU / 6.0) * 6.0)
		add_child(post)
	_build_stairs(Vector3(0, 0, 9), 10, 0.17, 0.3, 3.0)
	_build_drops(Vector3(14, 0, -8))
	car = VehicleBody3D.new()                    # parked, as scripts/main.gd parks them
	car.set_script(load("res://scripts/car.gd"))
	car.position = CAR_AT
	add_child(car)
	traj_mesh = ImmediateMesh.new()
	var traj := MeshInstance3D.new()
	traj.mesh = traj_mesh
	var line_mat := StandardMaterial3D.new()
	line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_mat.albedo_color = Color(1, 0.5, 0)
	traj.material_override = line_mat
	add_child(traj)


func _build_stairs(start: Vector3, steps: int, rise: float, run: float, width: float) -> void:
	## Up `steps` steps along +Z from `start`, a landing, and the same steps down the far side.
	## Each step is its own box, so the capsule really meets the risers.
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.72, 0.7, 0.66)
	var top := steps * rise
	var landing := 3.0
	var blocks := []
	for i in steps:
		var h := (i + 1) * rise
		blocks.append([Vector3(0, h * 0.5, i * run + run * 0.5), Vector3(width, h, run)])                     # going up
		blocks.append([Vector3(0, h * 0.5, steps * run * 2.0 + landing - i * run - run * 0.5), Vector3(width, h, run)])  # coming down
	blocks.append([Vector3(0, top * 0.5, steps * run + landing * 0.5), Vector3(width, top, landing)])
	for b in blocks:
		var body := StaticBody3D.new()
		body.position = start + (b[0] as Vector3)
		var mesh := MeshInstance3D.new()
		var box_mesh := BoxMesh.new()
		box_mesh.size = b[1]
		box_mesh.material = mat
		mesh.mesh = box_mesh
		body.add_child(mesh)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = b[1]
		shape.shape = box
		body.add_child(shape)
		add_child(body)


## Heights (m) to fall from: ledges beside one staircase, the last its top. Each a whole number of
## DROP_RISE steps, so the stairs meet each ledge level.
const DROP_HEIGHTS := [0.5, 1.0, 2.0, 4.0, 8.0]
const DROP_RISE := 1.0 / 6.0
const DROP_RUN := 0.3
const DROP_STAIR_WIDTH := 2.0
const LEDGE_SIZE := Vector2(2.5, 1.2)   ## m out from the stairs, m along them
const TOP_LENGTH := 3.0                 ## m of the platform at the top


func _build_drops(start: Vector3) -> void:
	## Stairs up along +Z from `start` to the highest of DROP_HEIGHTS, with a solid ledge beside them at
	## each of the others (to the right and left in turn) and a platform at the top. Walk from the stairs
	## onto a ledge and off its far edge (or off the end of the top) to fall exactly that height.
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.66, 0.68, 0.72)
	var top: float = DROP_HEIGHTS[-1]
	var steps := roundi(top / DROP_RISE)
	for i in steps:
		var h := (i + 1) * DROP_RISE
		_drop_block(start + Vector3(0, h * 0.5, i * DROP_RUN + DROP_RUN * 0.5), Vector3(DROP_STAIR_WIDTH, h, DROP_RUN), mat)
	var length := steps * DROP_RUN
	_drop_block(start + Vector3(0, top * 0.5, length + TOP_LENGTH * 0.5), Vector3(DROP_STAIR_WIDTH, top, TOP_LENGTH), mat)
	_drop_label(start + Vector3(0, top + 0.6, length + TOP_LENGTH), top)
	var side := 1.0
	for h in DROP_HEIGHTS.slice(0, -1):
		var n := roundi(h / DROP_RISE)                   # the step the ledge is level with
		var z := (n - 0.5) * DROP_RUN
		var x := side * (DROP_STAIR_WIDTH + LEDGE_SIZE.x) * 0.5
		_drop_block(start + Vector3(x, h * 0.5, z), Vector3(LEDGE_SIZE.x, h, LEDGE_SIZE.y), mat)
		_drop_label(start + Vector3(x + side * LEDGE_SIZE.x * 0.5, h + 0.6, z), h)
		side = -side


func _build_pool() -> void:
	## The pool in the floor's hole: steps down from the near end (+Z) into the shallow end, its floor
	## sloping down to the deep end, and the water.
	var tiles := StandardMaterial3D.new()
	tiles.albedo_color = Color(0.55, 0.78, 0.86)
	var width := POOL_MAX.x - POOL_MIN.x
	var cx := (POOL_MIN.x + POOL_MAX.x) * 0.5
	var bottom := -3.0
	var run := 0.3
	var rise := -POOL_SHALLOW / POOL_STEPS
	for i in POOL_STEPS:                          # step i's top is (i + 1) risers below the deck
		var top := -(i + 1) * rise
		var z := POOL_MAX.y - (i + 0.5) * run
		_drop_block(Vector3(cx, (top + bottom) * 0.5, z), Vector3(width, top - bottom, run), tiles)
	var steps_end := POOL_MAX.y - POOL_STEPS * run
	_drop_block(Vector3(cx, (POOL_SHALLOW + bottom) * 0.5, (steps_end + POOL_SLOPE.x) * 0.5),
		Vector3(width, POOL_SHALLOW - bottom, steps_end - POOL_SLOPE.x), tiles)
	_drop_block(Vector3(cx, (POOL_DEEP + bottom) * 0.5, (POOL_SLOPE.x + POOL_MIN.y) * 0.5),
		Vector3(width, POOL_DEEP - bottom, POOL_SLOPE.x - POOL_MIN.y), tiles)
	# the slope: a slab from the shallow floor's edge down to the deep floor
	var drop := POOL_SHALLOW - POOL_DEEP
	var length := POOL_SLOPE.x - POOL_SLOPE.y
	var slab := 0.4
	var angle := atan2(drop, length)
	var body := StaticBody3D.new()
	body.rotation.x = -angle
	var normal := Vector3(0.0, cos(angle), -sin(angle))
	body.position = Vector3(cx, (POOL_SHALLOW + POOL_DEEP) * 0.5, (POOL_SLOPE.x + POOL_SLOPE.y) * 0.5) - normal * slab * 0.5
	var size := Vector3(width, slab, sqrt(drop * drop + length * length))
	var mesh := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	box_mesh.material = tiles
	mesh.mesh = box_mesh
	body.add_child(mesh)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	# the water: a surface to look at, nothing to collide with
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(width, POOL_MAX.y - POOL_MIN.y)
	var wet := StandardMaterial3D.new()
	wet.albedo_color = Color(0.15, 0.45, 0.75, 0.45)
	wet.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wet.cull_mode = BaseMaterial3D.CULL_DISABLED
	wet.roughness = 0.1
	plane.material = wet
	water.mesh = plane
	water.position = Vector3(cx, WATER_Y, (POOL_MIN.y + POOL_MAX.y) * 0.5)
	add_child(water)


func _drop_block(at: Vector3, size: Vector3, mat: Material) -> void:
	var body := StaticBody3D.new()
	body.position = at
	var mesh := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	box_mesh.material = mat
	mesh.mesh = box_mesh
	body.add_child(mesh)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)


func _drop_label(at: Vector3, height: float) -> void:
	var label := Label3D.new()
	label.text = "%s m" % str(height)
	label.position = at
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 64
	label.outline_size = 12
	add_child(label)


func _build_camera() -> void:
	yaw_pivot = Node3D.new()
	add_child(yaw_pivot)
	yaw_pivot.position = Vector3(0, 1.45, 0)
	yaw_pivot.rotation.y = PI                    # start behind the character (it faces +Z)
	pitch_pivot = Node3D.new()
	pitch_pivot.rotation.x = -0.25
	yaw_pivot.add_child(pitch_pivot)
	var arm := SpringArm3D.new()
	arm.spring_length = 4.5
	arm.add_excluded_object(character.get_rid())
	pitch_pivot.add_child(arm)
	var cam := Camera3D.new()
	cam.fov = 50
	arm.add_child(cam)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	hud = Label.new()
	hud.position = Vector2(14, 10)
	hud.add_theme_font_size_override("font_size", 18)
	hud.add_theme_color_override("font_outline_color", Color.BLACK)
	hud.add_theme_constant_override("outline_size", 4)
	layer.add_child(hud)
	add_child(layer)


func _draw_trajectory() -> void:
	traj_mesh.clear_surfaces()
	var points: Array = character.call("get_trajectory")
	if points.size() < 2:
		return
	traj_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for p in points:
		traj_mesh.surface_add_vertex((p.get("position") as Vector3) + Vector3(0, 0.05, 0))
	traj_mesh.surface_end()
