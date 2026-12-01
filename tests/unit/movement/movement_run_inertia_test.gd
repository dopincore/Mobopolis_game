## Unit tests for scripts/run_inertia.gd (running momentum, facing, body lean).
## Run: godot --headless --path . -s tests/unit/movement/movement_run_inertia_test.gd
## Exits 0 when every check passes, 1 otherwise. Fixed time step, no randomness.
extends SceneTree

const RunInertia := preload("res://scripts/run_inertia.gd")
const DT := 1.0 / 60.0
const RUN := 5.4      # the player's RUN_SPEED
const WALK := 1.35    # the player's WALK_SPEED

var _failed := 0


func _init() -> void:
	test_run_from_rest_builds_up_in_half_a_second()
	test_letting_go_at_a_run_slides_without_reversing()
	test_turning_back_at_a_run_goes_straight_through_a_stop()
	test_walking_turns_back_quickly()
	test_nimble_stances_use_constant_acceleration()
	test_air_keeps_momentum()
	test_facing_swings_round_without_snapping_or_overshooting()
	test_lean_answers_acceleration()
	test_head_looks_toward_the_keys()
	print("run_inertia: %s" % ("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed > 0 else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_failed += 1


## Runs the velocity spring from `v` toward `target` until `done` says stop or `limit` seconds pass.
## Returns [velocity, acceleration, seconds].
func _run_until(v: Vector2, target: Vector2, done: Callable, limit := 3.0) -> Array:
	var a := Vector2.ZERO
	var t := 0.0
	while not done.call(v) and t < limit:
		var s := RunInertia.step(v, a, target, true, false, DT)
		v = s[0]
		a = s[1]
		t += DT
	return [v, a, t]


func test_run_from_rest_builds_up_in_half_a_second() -> void:
	var r := _run_until(Vector2.ZERO, Vector2(0, RUN), func(v): return v.length() >= RUN * 0.95)
	_check(r[2] > 0.35 and r[2] < 0.8, "0 -> 95%% run takes 0.35..0.8 s (%.2f s)" % r[2])


func test_letting_go_at_a_run_slides_without_reversing() -> void:
	var v := Vector2(0, RUN)
	var a := Vector2.ZERO
	var dist := 0.0
	var backwards := 0.0
	var t := 0.0
	while v.length() > 0.05 and t < 3.0:
		var s := RunInertia.step(v, a, Vector2.ZERO, true, false, DT)
		v = s[0]
		a = s[1]
		dist += v.y * DT
		backwards = minf(backwards, v.y)
		t += DT
	_check(dist > 0.8 and dist < 1.8, "stopping from a run slides 0.8..1.8 m (%.2f m)" % dist)
	_check(t < 1.0, "and is still within a second (%.2f s)" % t)
	_check(backwards > -0.001, "never springs back past the stop (%.3f m/s)" % backwards)


func test_turning_back_at_a_run_goes_straight_through_a_stop() -> void:
	var v := Vector2(0, RUN)
	var a := Vector2.ZERO
	var slide := 0.0
	var side := 0.0
	var t := 0.0
	while v.y > -RUN * 0.95 and t < 3.0:
		var s := RunInertia.step(v, a, Vector2(0, -RUN), true, false, DT)
		v = s[0]
		a = s[1]
		slide += maxf(v.y, 0.0) * DT
		side = maxf(side, absf(v.x))
		t += DT
	_check(slide > 0.2 and slide < 1.5, "turning back it first carries on 0.2..1.5 m (%.2f m)" % slide)
	_check(side < 0.001, "no sideways swerve (%.4f m/s)" % side)
	_check(t < 1.2, "full speed the other way within 1.2 s (%.2f s)" % t)


func test_walking_turns_back_quickly() -> void:
	var r := _run_until(Vector2(0, WALK), Vector2(0, -WALK), func(v): return v.y <= -WALK * 0.95)
	_check(r[2] < 0.35, "walking turns back within 0.35 s (%.2f s)" % r[2])


func test_nimble_stances_use_constant_acceleration() -> void:
	var s := RunInertia.step(Vector2(0, RUN), Vector2.ZERO, Vector2(RUN, 0), true, true, DT)
	var expected := Vector2(0, RUN).move_toward(Vector2(RUN, 0), RunInertia.ACCEL * DT)
	_check(s[0].distance_to(expected) < 0.0001, "crouch / prone / dive: plain constant acceleration")


func test_air_keeps_momentum() -> void:
	var v := Vector2(2.0, RUN)
	var still := RunInertia.step(v, Vector2(3, 3), Vector2.ZERO, false, false, DT)
	_check(still[0] == v and still[1] == Vector2.ZERO, "no keys in the air: velocity unchanged, no spring push")
	var steered := RunInertia.step(v, Vector2.ZERO, Vector2(-RUN, 0), false, false, DT)
	_check(v.distance_to(steered[0]) <= RunInertia.AIR_ACCEL * DT + 0.0001, "keys in the air steer only a little")


func test_facing_swings_round_without_snapping_or_overshooting() -> void:
	var goal := PI / 2.0
	var f := RunInertia.face(0.0, 0.0, goal, RUN, DT)
	_check(f.x < deg_to_rad(10.0), "one frame into a 90° turn it has hardly moved (%.1f°)" % rad_to_deg(f.x))
	var t := DT
	var most := f.x
	while absf(angle_difference(f.x, goal)) > deg_to_rad(5.0) and t < 2.0:
		f = RunInertia.face(f.x, f.y, goal, RUN, DT)
		most = maxf(most, f.x)
		t += DT
	_check(t < 0.5, "a 90° turn at a run is within 5° by 0.5 s (%.2f s)" % t)
	for i in 120:
		f = RunInertia.face(f.x, f.y, goal, RUN, DT)
		most = maxf(most, f.x)
	_check(most <= goal + 0.001, "and never swings past (%.2f° over)" % rad_to_deg(most - goal))
	var w := RunInertia.face(3.0, 0.0, -3.0, RUN, DT)    # across the ±180° seam: the short way
	_check(w.y > 0.0, "turns the short way across ±180°")


func test_lean_answers_acceleration() -> void:
	var yaw := 0.0                                      # facing +z; the model's +x is its left
	var go := RunInertia.lean(Vector2(0, 8), yaw, RUN)
	_check(go.x > 0.0 and go.z == 0.0, "setting off: spine forward, body not tipped")
	var brake := RunInertia.lean(Vector2(0, -20), yaw, RUN)
	_check(brake.x < 0.0 and brake.z < 0.0, "braking: spine back, body tipped back a little")
	_check(brake.x >= -RunInertia.SPINE_BACK - 0.0001 and brake.z >= -RunInertia.BRAKE_TIP_MAX - 0.0001, "clamped")
	_check(RunInertia.lean(Vector2(10, 0), yaw, RUN).y < 0.0, "pushed toward its left: banks left (negative z)")
	_check(RunInertia.lean(Vector2(-10, 0), yaw, RUN).y > 0.0, "and the other way")
	_check(RunInertia.lean(Vector2(10, -20), yaw, WALK) == Vector3.ZERO, "upright at walking pace")


func test_head_looks_toward_the_keys() -> void:
	_check(RunInertia.look(0.0, 0.5) > 0.0, "keys to its left: looks left")
	_check(RunInertia.look(0.0, -0.5) < 0.0, "keys to its right: looks right")
	_check(absf(RunInertia.look(0.0, PI * 0.9)) <= RunInertia.LOOK_MAX + 0.0001, "clamped")
