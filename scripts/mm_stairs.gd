## Stairs for a CharacterBody3D that is moved by someone else (the motion matching MMCharacter
## calls move_and_slide itself). Runs after it each physics tick: when the capsule's round bottom
## was stopped by a step no taller than STEP_HEIGHT, it is lifted onto the step and keeps the speed
## it had (move_and_slide took the push into the riser away, and the velocity spring would then have
## to build it up again at every step). Going down, the body's floor snap keeps it on the stairs, and
## where that lets go (see _step_down) it is put down on the step below.
## The jumps in height are smoothed out of the body by scripts/foot_ik.gd.
extends Node

const STEP_HEIGHT := 0.35     ## m, the tallest step climbed without a jump
## m below the round bottom a step down may be when the floor snap lets go. By then the bottom has
## rolled 0.15 m down over the edge: a 0.17 m stair is a few cm further, a 0.5 m ledge 0.35 m (a fall).
const STEP_DOWN := 0.25
const STEP_DOWN_WINDOW := 0.05  ## s after the floor lets go it may still be put down a step (later it is falling)
const STEP_REACH := 0.15      ## m, how far onto the step the capsule is put at least
const SNAP_DOWN := 0.25       ## m, floor snap so it follows steps down instead of hopping off (at 0.4
                              ## it also pulled the body down off a 0.5 m ledge without a fall)
const FLOOR_ANGLE := 60.0     ## deg: a step's edge under the round bottom still counts as floor
const EDGE_NORMAL_Y := 0.35   ## landing on a step's edge (not its flat top) is fine
const BACK_OFF := 0.04        ## m, the step-up test starts this far back from the riser

var body: CharacterBody3D
var _velocity_before := Vector3.ZERO
var _since_floor := 0.0       # seconds since the body was last on the floor
var _free_speed := 0.0        # ground speed on the last tick no step got in the way
var last_step_up := -1000.0   ## when it last stepped up (s, Time.get_ticks_msec() / 1000): on stairs going up


## `character` is moved by its own physics; this node must come after it in the tick.
func setup(character: CharacterBody3D) -> void:
	body = character
	body.floor_snap_length = SNAP_DOWN
	body.floor_max_angle = deg_to_rad(FLOOR_ANGLE)
	process_physics_priority = 100                     # after the character's own physics
	get_tree().physics_frame.connect(func(): _velocity_before = body.velocity)   # before anything moves


func _physics_process(delta: float) -> void:
	if body == null:
		return
	# pressed against a step's edge, the round bottom flickers between floor and not floor
	_since_floor = 0.0 if body.is_on_floor() else _since_floor + delta
	if _since_floor > 0.0 and _since_floor < STEP_DOWN_WINDOW and body.velocity.y <= 0.0:
		_step_down()
	if _since_floor > 0.15:
		return
	# where it is trying to go: the asked-for velocity when there is one (a step that stopped it
	# dead leaves no velocity to read), else what it had before this tick
	var asked: Vector3 = body.get("target_velocity") if "target_velocity" in body else _velocity_before
	var want := Vector3(asked.x, 0.0, asked.z)
	if want.length() < 0.2:
		return
	var before := Vector3(_velocity_before.x, 0.0, _velocity_before.z)
	var feet := body.global_position.y
	var blocked := false
	for i in body.get_slide_collision_count():
		var c := body.get_slide_collision(i)
		# a contact above the feet and below a step's height, in the way: a riser or its edge
		# (the edge's normal can look like floor, so the height decides, not the angle)
		var rise := c.get_position().y - feet
		var flat_normal := Vector3(c.get_normal().x, 0.0, c.get_normal().z)
		if rise > 0.02 and rise < STEP_HEIGHT and flat_normal.dot(want) < 0.0:
			blocked = true
	if not blocked:
		_free_speed = before.length()
		return
	var t := body.global_transform
	# step back off the edge it is touching first: a motion test that starts in contact with the
	# riser's corner counts the touch as a hit
	var back := want.normalized() * BACK_OFF
	t.origin -= back
	if body.test_move(t, Vector3.UP * STEP_HEIGHT):
		return                                              # no head room
	t.origin += Vector3.UP * STEP_HEIGHT
	var ahead := want.normalized() * maxf(want.length() * delta, STEP_REACH) + back
	if body.test_move(t, ahead):
		return                                              # still blocked up there: a wall, not a step
	t.origin += ahead
	var hit := KinematicCollision3D.new()
	if not body.test_move(t, Vector3.DOWN * (STEP_HEIGHT + 0.05), hit) or hit.get_normal().y < EDGE_NORMAL_Y:
		return                                              # nothing to stand on
	var top := t.origin + hit.get_travel()
	if top.y - feet < 0.02:
		return                                              # did not get any higher
	# up to the step, but only as far forward as this tick's movement would have taken it: often
	# the round bottom lands on the step's edge and rolls onto it as it goes on (edges count as floor)
	# the speed it came at: at a run a riser comes every few ticks and each one takes the push into
	# it away, so the last speed before the stairs is kept, not this tick's
	var speed := minf(maxf(maxf(before.length(), _free_speed), minf(want.length(), 1.0)), want.length())
	_free_speed = speed
	var moving := want.normalized() * speed
	body.global_position = Vector3(body.global_position.x, top.y, body.global_position.z) + moving * delta
	body.velocity = moving
	body.apply_floor_snap()
	last_step_up = Time.get_ticks_msec() / 1000.0


func _step_down() -> void:
	## Going down stairs at speed, the round bottom meets a step's edge at more than FLOOR_ANGLE, the
	## floor snap lets go, and the body flew off the stairs. Just off the floor, with a step no more
	## than STEP_DOWN under it, it is put down on that step. A higher drop is a fall, left alone.
	var hit := KinematicCollision3D.new()
	if not body.test_move(body.global_transform, Vector3.DOWN * STEP_DOWN, hit):
		return
	if hit.get_normal().y < EDGE_NORMAL_Y:
		return
	body.global_position += hit.get_travel()
	body.velocity.y = 0.0
	body.apply_floor_snap()
