## Running with weight, the way big third-person games do it: the controls stay responsive and the
## weight shows in the body.
##
## - Velocity follows a critically damped spring toward the wanted velocity (Holden, "Spring-It-On" /
##   "Code vs Data Driven Displacement"): it sets off, curves, stops and turns back smoothly, with no
##   hard turning circle and no overshoot. Faster speeds get a softer spring, walking stays snappy.
## - Facing is a second, separate spring toward where the keys point, so the body swings round
##   instead of snapping, a little ahead of the velocity.
## - The lean comes from the spring's acceleration: the spine bends forward setting off and back
##   braking, the whole body banks into a curve (a runner leans from the ankles), and the head stays
##   level and looks into the turn before the body follows.
##
## Pure math, no nodes: ground-plane vectors are Vector2(x, z), yaw is the model's rotation.y.
extends RefCounted

const WALK_HALFLIFE := 0.07       ## s, velocity spring at walking pace
const RUN_HALFLIFE := 0.15        ## s, velocity spring at a run (about 1.2 m of slide from full run)
const FACE_WALK_HALFLIFE := 0.06  ## s, facing spring at walking pace
const FACE_RUN_HALFLIFE := 0.1    ## s, facing spring at a run
const RUN_FROM := 1.5             ## m/s, walking pace or slower: snappy springs, no lean...
const RUN_FULL := 4.0             ## m/s, ...soft springs and full lean from here up
const ACCEL := 12.0               ## m/s², crouch, prone and dive: plain constant acceleration
const AIR_ACCEL := 2.0            ## m/s², steering in the air
const GRAVITY := 9.8
const SPINE_SCALE := 0.6          ## spine pitch as a share of the physical lean atan(a / g)
const SPINE_FWD := 0.26           ## rad, most the spine bends forward setting off
const SPINE_BACK := 0.22          ## rad, most the spine bends back braking
const BANK_SCALE := 0.45          ## whole-body bank into a curve, share of atan(a / g)
const BANK_MAX := 0.16            ## rad (about 9°)
const BRAKE_TIP_SCALE := 0.15     ## whole body tips back a little braking (feet out in front)
const BRAKE_TIP_MAX := 0.07       ## rad
const LOOK_SHARE := 0.6           ## the head looks this share of the way to where the keys point
const LOOK_MAX := 0.6             ## rad
const LN2 := 0.6931472


## How far 0 (walking) .. 1 (running) a speed counts as running.
static func run_amount(speed: float) -> float:
	return smoothstep(RUN_FROM, RUN_FULL, speed)


## One tick of the ground velocity. `v`, `a`: velocity and acceleration (spring state);
## `target`: the wanted velocity. `nimble`: crouch, prone and dive, which keep the plain constant
## acceleration. Returns [new velocity, new acceleration].
static func step(v: Vector2, a: Vector2, target: Vector2, on_floor: bool, nimble: bool, dt: float) -> PackedVector2Array:
	if not on_floor:
		var air := v if target == Vector2.ZERO else v.move_toward(target, AIR_ACCEL * dt)
		return PackedVector2Array([air, Vector2.ZERO])
	if nimble:
		var nv := v.move_toward(target, ACCEL * dt)
		return PackedVector2Array([nv, (nv - v) / maxf(dt, 0.0001)])
	var halflife := lerpf(WALK_HALFLIFE, RUN_HALFLIFE, run_amount(maxf(v.length(), target.length())))
	var y := 2.0 * LN2 / halflife
	var j0 := v - target
	var j1 := a + j0 * y
	var e := exp(-y * dt)
	return PackedVector2Array([e * (j0 + j1 * dt) + target, e * (a - j1 * y * dt)])


## One tick of the facing spring: `yaw` turning at `turn_vel` rad/s toward `goal`, at `speed` m/s.
## Returns Vector2(new yaw, new turn_vel).
static func face(yaw: float, turn_vel: float, goal: float, speed: float, dt: float) -> Vector2:
	var halflife := lerpf(FACE_WALK_HALFLIFE, FACE_RUN_HALFLIFE, run_amount(speed))
	var y := 2.0 * LN2 / halflife
	var j0 := -angle_difference(yaw, goal)         # yaw - goal, the short way round
	var j1 := turn_vel + j0 * y
	var e := exp(-y * dt)
	return Vector2(wrapf(goal + e * (j0 + j1 * dt), -PI, PI), e * (turn_vel - j1 * y * dt))


## The body's answer to acceleration `accel` (m/s²) while facing `yaw` at `speed` m/s:
## Vector3(spine pitch, body bank, body tip), radians. Spine pitch + bends forward. Body bank is
## the model's rotation.z (+ tips the head toward the model's -x, its right). Body tip is the
## model's rotation.x (+ forward); only ever backward, when braking.
static func lean(accel: Vector2, yaw: float, speed: float) -> Vector3:
	var amount := run_amount(speed)
	if amount <= 0.0:
		return Vector3.ZERO
	var fwd := accel.dot(Vector2(sin(yaw), cos(yaw)))       # along the model's +z
	var side := accel.dot(Vector2(cos(yaw), -sin(yaw)))     # along the model's +x (its left)
	var spine := clampf(atan(fwd / GRAVITY) * SPINE_SCALE, -SPINE_BACK, SPINE_FWD)
	var bank := clampf(-atan(side / GRAVITY) * BANK_SCALE, -BANK_MAX, BANK_MAX)
	var tip := clampf(atan(fwd / GRAVITY) * BRAKE_TIP_SCALE, -BRAKE_TIP_MAX, 0.0)
	return Vector3(spine, bank, tip) * amount


## How far the head turns (rad, about the up axis, + toward the model's left) to look where the keys
## point while the body is still facing `yaw`.
static func look(yaw: float, goal: float) -> float:
	return clampf(angle_difference(yaw, goal) * LOOK_SHARE, -LOOK_MAX, LOOK_MAX)
