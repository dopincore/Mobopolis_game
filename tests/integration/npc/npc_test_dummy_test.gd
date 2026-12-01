## Integration test: the unkillable test bystander on the island (scripts/main.gd TestNpc, npc.gd `immortal`).
## Loads scenes/main.tscn and runs the real physics: a head shot, a car at 20 m/s, a car blowing up beside it.
## Run: godot --headless --fixed-fps 60 --path . -s tests/integration/npc/npc_test_dummy_test.gd
## --fixed-fps keeps every frame one 1/60 s physics step, so the run is deterministic and faster than real time.
## Exits 0 when every check passes, 1 otherwise.
extends SceneTree

const Npc := preload("res://scripts/npc.gd")
const HitZones := preload("res://scripts/hit_zones.gd")
const HALF_ISLAND := 48.0

var _failed := 0
var level: Node3D
var npc: CharacterBody3D


func _initialize() -> void:
	_run()


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_failed += 1


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _wait_until_up(max_s: float) -> float:
	## seconds until it is back on its feet (-1: never)
	var t := 0.0
	while t < max_s:
		await physics_frame
		t += 1.0 / 60.0
		if not is_instance_valid(npc):
			return -1.0
		if not npc.is_down():
			return t
	return -1.0


func _track_flight(max_s: float) -> Dictionary:
	## follows the body from the moment it is thrown until it comes to rest on the ground
	var start := npc.global_position
	var peak := start.y
	var lowest := start.y
	var landed_at := -1.0
	var fastest := 0.0
	var t := 0.0
	while t < max_s:
		await physics_frame
		t += 1.0 / 60.0
		fastest = maxf(fastest, Vector2(npc.velocity.x, npc.velocity.z).length())
		var p := npc.global_position
		peak = maxf(peak, p.y)
		lowest = minf(lowest, p.y)
		if landed_at < 0.0 and t > 0.1 and npc.is_on_floor():
			landed_at = t
		if landed_at >= 0.0 and Vector2(npc.velocity.x, npc.velocity.z).length() < 0.05:
			break
	var end := npc.global_position
	return { "peak": peak - start.y, "lowest": lowest, "air": landed_at, "thrown": Vector2(end.x - start.x, end.z - start.z).length(), "rest": t, "end": end, "fastest": fastest }


func _run() -> void:
	level = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(level)
	await _frames(60)
	npc = level.get_node_or_null("TestNpc")
	_check(npc != null, "the island has a TestNpc")
	if npc == null:
		_finish()
		return
	_check(npc.immortal, "it is immortal")
	_check(npc.is_on_floor() and absf(npc.global_position.y) < 0.1, "it stands on the grass (y = %.3f)" % npc.global_position.y)

	# 1. head shot (100 damage: kills anyone else)
	var head: Vector3 = npc.skeleton.global_transform * npc.skeleton.get_bone_global_pose(npc.skeleton.find_bone("Head")).origin
	var from := head + Vector3(0, 0.1, -6.0)
	var dir := (head - from).normalized()
	var hit := HitZones.find(self, from, dir, 20.0)
	_check(not hit.is_empty() and hit.who == npc, "a ray at the head finds the body (zone: %s)" % hit.get("zone", "-"))
	if not hit.is_empty():
		hit["power"] = 1.0
		npc.bullet(hit, from, dir)
	_check(npc.state != Npc.S.DEAD, "a head shot does not kill it (state %s)" % Npc.S.keys()[npc.state])
	_check(npc.health == Npc.MAX_HEALTH, "health is full again (%.0f)" % npc.health)
	var fall := await _track_flight(4.0)
	print("       head shot: thrown %.2f m, peak +%.2f m, lowest y %.3f" % [fall.thrown, fall.peak, fall.lowest])
	_check(fall.lowest > -0.15, "it does not sink into the ground")
	var up := await _wait_until_up(10.0)
	_check(up > 0.0, "it gets up again (%.1f s)" % up)

	# 2. a burst of body shots
	for i in 12:
		var chest := npc.global_position + Vector3(0, 1.3, 0)
		var f := chest + Vector3(4, 0, 0)
		var h := HitZones.find(self, f, (chest - f).normalized(), 20.0)
		if not h.is_empty():
			h["power"] = 1.0
			npc.bullet(h, f, (chest - f).normalized())
		await _frames(6)
	_check(is_instance_valid(npc) and npc.state != Npc.S.DEAD, "12 body shots: still alive (health %.0f)" % npc.health)
	await _wait_until_up(10.0)

	# 3. a real car driven through it at 20 m/s
	var car: VehicleBody3D = null
	for c in get_nodes_in_group("car"):
		if car == null or c.global_position.distance_to(npc.global_position) < car.global_position.distance_to(npc.global_position):
			car = c
	_check(car != null, "there is a car on the island")
	await _frames(1)
	var target := npc.global_position
	var lane := Vector3(1, 0, 0)
	car.global_transform = Transform3D(Basis(Vector3.UP, atan2(lane.x, lane.z)), target - lane * 7.0 + Vector3(0, 0.3, 0))
	car.linear_velocity = lane * 20.0
	car.angular_velocity = Vector3.ZERO
	var knocked := false
	for i in 60:
		await physics_frame
		if npc.is_down():
			knocked = true
			break
	_check(knocked, "the car knocks it down")
	var flight := await _track_flight(6.0)
	print("       car 20 m/s: thrown %.2f m, peak +%.2f m, in the air %.2f s, at rest after %.2f s, fastest %.1f m/s" % [flight.thrown, flight.peak, flight.air, flight.rest, flight.fastest])
	_check(flight.peak > 0.5, "it is lifted off its feet (+%.2f m)" % flight.peak)
	# regression: landing on the bonnet made it a "moving platform", and leaving it added the car's speed again (29 m/s)
	_check(flight.fastest < 20.0, "it never goes faster than the car that hit it (%.1f m/s)" % flight.fastest)
	_check(flight.thrown > 3.0 and flight.thrown < 30.0, "it is thrown a plausible distance (%.1f m)" % flight.thrown)
	_check(flight.lowest > -0.05, "it lands on the ground, not through it (lowest y %.3f)" % flight.lowest)
	_check(absf(flight.end.x) < HALF_ISLAND and absf(flight.end.z) < HALF_ISLAND, "it stays on the island")
	_check(npc.state == Npc.S.DOWN, "a fatal-speed hit leaves it DOWN, not DEAD")
	# regression: the car rolling on behind caught the body up and turned solid inside it, pressing it into the ground
	var after := await _track_flight(2.0)
	_check(after.lowest > -0.05, "the car rolling on over it does not press it into the ground (lowest y %.3f)" % after.lowest)
	car.linear_velocity = Vector3.ZERO
	up = await _wait_until_up(10.0)
	_check(up > 0.0, "it gets up after the car (%.1f s)" % up)

	# 4. the car blows up two metres away (fatal for anyone else within 5 m)
	await _frames(30)
	car.global_transform = Transform3D(Basis(), npc.global_position + Vector3(2.0, 0.3, 0))
	car.linear_velocity = Vector3.ZERO
	await _frames(2)
	car.explode()
	await _frames(1)
	_check(npc.is_down() and npc.state != Npc.S.DEAD, "the blast throws it down without killing it")
	var blast := await _track_flight(6.0)
	print("       blast: thrown %.2f m, peak +%.2f m" % [blast.thrown, blast.peak])
	_check(blast.lowest > -0.15, "it lands on the ground after the blast")

	# 5. regression: a thrown body lands on a moving car's roof. The car used to count as a moving platform,
	#    so the body moved at its own speed plus the car's (10 + 12 = 22 m/s) and kept the sum when it slid off.
	await _wait_until_up(10.0)
	var ride: VehicleBody3D = null
	for c in get_nodes_in_group("car"):
		if c != car:
			ride = c
			break
	var lane_at := npc.global_position + Vector3(-6.0, 0, 5.0)   # a lane beside it: speeding up must not run it over
	ride.global_transform = Transform3D(Basis(Vector3.UP, PI * 0.5), lane_at + Vector3(0, 0.3, 0))   # facing +x
	for i in 20:
		ride.linear_velocity = Vector3(12, 0, 0)
		await physics_frame
	var q := PhysicsRayQueryParameters3D.create(ride.global_position + Vector3(0, 4, 0), ride.global_position - Vector3(0, 1, 0), 1)
	var roof: Dictionary = npc.get_world_3d().direct_space_state.intersect_ray(q)
	_check(not roof.is_empty() and roof.collider == ride, "found the roof of the moving car (y = %.2f)" % (roof.position.y if not roof.is_empty() else -1.0))
	npc.knock(Vector3(10, 0, 0), false)                 # flying along at 10 m/s...
	npc.global_position = roof.position + Vector3(-0.6, 0.05, 0)    # ...just above the roof
	var fastest := 0.0
	var on_car := false
	var prev := npc.global_position
	for i in 90:
		ride.linear_velocity = Vector3(12, 0, 0)
		await physics_frame
		var p := npc.global_position
		fastest = maxf(fastest, Vector2(p.x - prev.x, p.z - prev.z).length() * 60.0)
		prev = p
		for k in npc.get_slide_collision_count():
			if npc.get_slide_collision(k).get_collider() == ride:
				on_car = true
	ride.linear_velocity = Vector3.ZERO
	_check(on_car, "the body touched the car on the way")
	print("       body on a 12 m/s car roof: fastest %.1f m/s" % fastest)
	_check(fastest < 12.5, "it never moves faster than the car under it (%.1f m/s)" % fastest)

	# 6. long after: a dead body would have been removed at 25 s
	await _frames(60 * 30)
	_check(is_instance_valid(npc) and npc.is_inside_tree(), "still there 30 s later")
	_check(not npc.is_down(), "and on its feet")
	_check(npc.is_on_floor(), "standing on the ground (y = %.3f)" % npc.global_position.y)
	_finish()


func _finish() -> void:
	print("npc_test_dummy: %s" % ("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed > 0 else 0)
