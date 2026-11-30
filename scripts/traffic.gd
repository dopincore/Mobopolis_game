extends Node
## Traffic: bystanders driving cars along the roads of Crescent Sound.
## The road network (assets/roads.json) was traced from the region map and given heights from the
## ground and bridge decks (see README). Each road becomes two lanes, one each way, kept to the right.
## A car follows its lane, picks a way at each junction (straight on most often), slows for bends and
## junctions, and brakes for whatever is ahead: other cars, you, people, posts.
## Drivers react: a crash, a burst tyre, a shot or a gun pointed at them, and they stop and run.
## E at a traffic car: you pull the driver out and take it.

const Wardrobe := preload("res://scripts/wardrobe.gd")
const Npc := preload("res://scripts/npc.gd")
const COUNT := 10                  # cars kept around you
const NEAR := 70.0                 # they appear this far away or further ...
const FAR := 190.0                 # ... and no further
const GONE := 270.0                # and are removed beyond this
const WHEELBASE := 2.5
const LANE_OFF := 0.55              # lane centre, as a share of the road's half width, right of the middle
const PAINTS := [Color(0.75, 0.08, 0.07), Color(0.1, 0.35, 0.7), Color(0.92, 0.92, 0.9), Color(0.08, 0.08, 0.09),
	Color(0.55, 0.57, 0.6), Color(0.15, 0.4, 0.2), Color(0.85, 0.5, 0.1), Color(0.35, 0.12, 0.3)]

var level: Node3D                  # city.gd
var atlas: Node3D
var lanes := []                    # [{pts: PackedVector3Array, from: node, to: node, limit: m/s, len}]
var leaving := {}                  # node -> [lane index] that start there
var node_pos := {}                 # node -> Vector3 (where its roads meet)
var junctions := []               # [node, position, radius] where three or more roads meet
var held := {}                    # junction node -> the car crossing it now
var cars := []                     # [{car, lane, path: PackedVector3Array, i (index of the next point), stuck, panic, driver}]
var rng := RandomNumberGenerator.new()
var _tick := 0.0
var _sweep_box: BoxShape3D


func setup(owner_level: Node3D, the_atlas: Node3D) -> void:
	level = owner_level
	atlas = the_atlas
	rng.seed = 4242
	_sweep_box = BoxShape3D.new()
	_sweep_box.size = Vector3(1.85, 0.75, 0.3)          # 0.57 - 1.32 m above the road: over kerbs, under nothing a car fits under
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/roads.json"))
	var ends := {}
	for e in data.edges:
		var pts := PackedVector3Array()
		for p in e.pts:
			pts.append(Vector3(p[0], p[1], p[2]))
		if pts.size() < 2:
			continue
		for n in [[e.a, pts[0]], [e.b, pts[-1]]]:
			ends[n[0]] = ends.get(n[0], []) + [n[1]]
		var hw: float = e.hw
		var fallback := clampf(hw * float(OS.get_environment("TRAFFIC_OFF")) if OS.has_environment("TRAFFIC_OFF") else hw * LANE_OFF, 1.8, 8.5)
		var limit := 9.5 if hw < 5.0 else (12.5 if hw < 8.0 else (16.5 if hw < 12.0 else 22.0))    # 34 / 45 / 60 / 80 km/h
		for dir in [1, -1]:
			var src := pts if dir == 1 else _reversed(pts)
			var off: float = fallback
			var lane := { "pts": _offset(src, off), "from": e.a if dir == 1 else e.b, "to": e.b if dir == 1 else e.a, "limit": limit, "hw": hw }
			lane.len = _length(lane.pts)
			lanes.append(lane)
	for n in ends:
		var sum := Vector3.ZERO
		for p in ends[n]:
			sum += p
		node_pos[n] = sum / ends[n].size()
	# lanes found blocked (a platform, a kerb or a wall in the way) when the roads were checked
	var blocked := {}
	if FileAccess.file_exists("res://assets/roads_blocked.json"):
		for i in JSON.parse_string(FileAccess.get_file_as_string("res://assets/roads_blocked.json")):
			blocked[int(i)] = true
	for i in lanes.size():
		lanes[i].blocked = blocked.has(i)
		if not lanes[i].blocked:
			leaving[lanes[i].from] = leaving.get(lanes[i].from, []) + [i]
	# trim every lane back from busy junctions, so turns are drawn as curves inside the junction
	for lane in lanes:
		var r_start := _junction_radius(lane.from)
		var r_end := _junction_radius(lane.to)
		lane.pts = _trim(lane.pts, r_start, r_end)
		lane.len = _length(lane.pts)
	for n in node_pos:
		if leaving.get(n, []).size() >= 3:
			junctions.append([n, node_pos[n], _junction_radius(n)])
	print("traffic: ", lanes.size(), " lanes, ", junctions.size(), " junctions")


func _junction_radius(n) -> float:
	var outs: Array = leaving.get(n, [])
	if outs.size() <= 2:
		return 1.0
	var widest := 0.0
	for i in outs:
		widest = maxf(widest, lanes[i].hw)
	return clampf(widest * 1.05, 5.0, 14.0)


static func _reversed(p: PackedVector3Array) -> PackedVector3Array:
	var r := PackedVector3Array()
	for i in range(p.size() - 1, -1, -1):
		r.append(p[i])
	return r


static func _length(p: PackedVector3Array) -> float:
	var l := 0.0
	for i in p.size() - 1:
		l += p[i].distance_to(p[i + 1])
	return l


static func _offset(p: PackedVector3Array, off: float) -> PackedVector3Array:
	## shift a centreline sideways to the right of its direction (right = forward x up)
	var r := PackedVector3Array()
	for i in p.size():
		var a := p[maxi(i - 1, 0)]
		var b := p[mini(i + 1, p.size() - 1)]
		var d := Vector3(b.x - a.x, 0, b.z - a.z).normalized()
		var right := d.cross(Vector3.UP)
		r.append(p[i] + right * off)
	return r


static func _trim(p: PackedVector3Array, a: float, b: float) -> PackedVector3Array:
	var total := _length(p)
	if total < a + b + 4.0:
		var s := total / (a + b + 4.0)
		a *= s
		b *= s
	var out := PackedVector3Array()
	var walked := 0.0
	for i in p.size() - 1:
		var seg := p[i].distance_to(p[i + 1])
		var t0 := clampf((a - walked) / seg, 0.0, 1.0) if seg > 0.0 else 0.0
		var t1 := clampf((total - b - walked) / seg, 0.0, 1.0) if seg > 0.0 else 1.0
		if t1 > t0:
			var q0 := p[i].lerp(p[i + 1], t0)
			if out.is_empty() or out[-1].distance_to(q0) > 0.01:
				out.append(q0)
			out.append(p[i].lerp(p[i + 1], t1))
		walked += seg
	return out


func _connector(a: PackedVector3Array, b: PackedVector3Array) -> PackedVector3Array:
	## a smooth curve from the end of one lane to the start of the next (through the junction)
	var p0 := a[-1]
	var p3 := b[0]
	var d0 := (a[-1] - a[-2]).normalized() if a.size() > 1 else Vector3.FORWARD
	var d3 := (b[1] - b[0]).normalized() if b.size() > 1 else d0
	var k := p0.distance_to(p3) * 0.45
	var p1 := p0 + d0 * k
	var p2 := p3 - d3 * k
	var out := PackedVector3Array()
	var steps := maxi(3, int(p0.distance_to(p3) / 2.0))
	for s in range(1, steps):
		var t := float(s) / steps
		var u := 1.0 - t
		out.append(p0 * u * u * u + p1 * 3.0 * u * u * t + p2 * 3.0 * u * t * t + p3 * t * t * t)
	return out


func _next_lane(cur: int) -> int:
	## the way on at a junction: straight on most often; never back where it came from unless it must
	var lane: Dictionary = lanes[cur]
	var outs: Array = leaving.get(lane.to, [])
	var d_in: Vector3 = (lane.pts[-1] - lane.pts[-2]) if lane.pts.size() > 1 else Vector3.FORWARD
	d_in.y = 0
	d_in = d_in.normalized()
	var choices := []
	var weights := []
	for j in outs:
		var nxt: Dictionary = lanes[j]
		if nxt.to == lane.from and nxt.from == lane.to and outs.size() > 1:
			continue                                   # a U-turn
		if absf(nxt.pts[0].y - lane.pts[-1].y) > 1.8:
			continue                                   # a road crossing over or under this one
		var d_out: Vector3 = (nxt.pts[1] - nxt.pts[0]) if nxt.pts.size() > 1 else d_in
		d_out.y = 0
		var turn := absf(d_in.signed_angle_to(d_out.normalized(), Vector3.UP))
		if turn > 2.6 and outs.size() > 1:
			continue
		choices.append(j)
		weights.append(3.0 if turn < 0.5 else 1.0)
	if choices.is_empty():
		return outs[0] if outs.size() > 0 else -1
	var total := 0.0
	for w in weights:
		total += w
	var pick := rng.randf() * total
	for i in choices.size():
		pick -= weights[i]
		if pick <= 0.0:
			return choices[i]
	return choices[-1]


# ------------------------------------------------------------------ spawning

func _lane_point_near(centre: Vector3) -> Array:
	## [lane, index] of a point on some lane between NEAR and FAR from centre, away from other cars
	for attempt in 30:
		var li := rng.randi() % lanes.size()
		var lane: Dictionary = lanes[li]
		if lane.pts.size() < 2 or lane.blocked:
			continue
		var i: int = rng.randi() % (lane.pts.size() - 1)
		var p: Vector3 = lane.pts[i]
		var d := Vector2(p.x - centre.x, p.z - centre.z).length()
		if d < NEAR or d > FAR or absf(p.y - centre.y) > 25.0:
			continue
		var busy := false
		for c in cars:
			busy = busy or (c.car as Node3D).global_position.distance_to(p) < 16.0
		if not busy:
			return [li, i]
	return []


func _spawn(centre: Vector3) -> void:
	var at := _lane_point_near(centre)
	if at.is_empty():
		return
	var lane: Dictionary = lanes[at[0]]
	var i: int = at[1]
	var p: Vector3 = lane.pts[i]
	var d: Vector3 = (lane.pts[i + 1] - p).normalized()
	atlas.sync_ground([p])
	var car := VehicleBody3D.new()
	car.set_script(load("res://scripts/car.gd"))
	car.model_name = "sedan" if rng.randf() < 0.6 else "hatchback"
	var taxi: bool = car.model_name == "sedan" and rng.randf() < 0.15
	car.paint = Color(0.95, 0.72, 0.05) if taxi else PAINTS[rng.randi() % PAINTS.size()]
	car.taxi = taxi
	car.position = p + Vector3(0, 0.35, 0)
	car.rotation.y = atan2(d.x, d.z)
	level.add_child(car)
	car.fall_limit = -150.0
	car.ai = true
	car.linear_velocity = d * lane.limit * 0.7
	atlas.followed.append(car)
	var path := PackedVector3Array()
	for k in range(i, lane.pts.size()):
		path.append(lane.pts[k])
	var entry := { "car": car, "lane": at[0], "path": path, "i": 1, "stuck": 0.0, "panic": 0.0, "driver": null, "age": 0.0 }
	entry.driver = _seat_driver(car)
	car.occupant = entry.driver
	cars.append(entry)


func _seat_driver(car: VehicleBody3D) -> Node3D:
	## a bystander sitting at the wheel (a figure only; it becomes a walking one when it gets out)
	var gender: String = ["male", "female", "neutral"][rng.randi() % 3]
	var model: Node3D = (load("res://assets/character_%s.glb" % gender) as PackedScene).instantiate()
	for n in model.find_children("Icosphere*", "", true, false):
		n.queue_free()
	Wardrobe.dress(model, Wardrobe.JOBS[rng.randi() % 3], "Suit" if rng.randf() < 0.45 else "Work", Npc.CLOTHS[rng.randi() % Npc.CLOTHS.size()], Npc.TIES[rng.randi() % Npc.TIES.size()], false)
	car.add_child(model)
	model.transform = car.global_transform.affine_inverse() * car.seat(1)
	var anim: AnimationPlayer = model.find_children("*", "AnimationPlayer", true, false)[0]
	anim.play("Drive_Car")
	model.set_meta("gender", gender)
	return model


func _remove(entry: Dictionary) -> void:
	cars.erase(entry)
	var car: VehicleBody3D = entry.car
	atlas.followed.erase(car)
	if is_instance_valid(car) and level.player.vehicle != car:
		car.queue_free()


# ------------------------------------------------------------------ driving

func _physics_process(delta: float) -> void:
	if level == null or not is_instance_valid(level.player):
		return
	var centre: Vector3 = atlas.lead.global_position
	_tick -= delta
	if _tick <= 0.0:
		_tick = 0.5
		for entry in cars.duplicate():
			var car: VehicleBody3D = entry.car
			if not is_instance_valid(car):
				cars.erase(entry)
				continue
			var far: bool = car.global_position.distance_to(centre) > GONE
			var lost: bool = car.global_position.y < atlas.tides.terrain(Vector2(car.global_position.x, car.global_position.z)) - 25.0
			if (far or lost or entry.stuck > 10.0) and level.player.vehicle != car:
				_remove(entry)
		if cars.size() < COUNT:
			_spawn(centre)
	for entry in cars:
		var car: VehicleBody3D = entry.car
		if not is_instance_valid(car) or not car.ai:
			continue
		entry.age += delta
		_drive(entry, delta)


func _drive(entry: Dictionary, delta: float) -> void:
	var car: VehicleBody3D = entry.car
	var path: PackedVector3Array = entry.path
	# the driver gives up: a wreck, a burst tyre, a fire
	var hurt: bool = car.health < 70.0 or car.exploded or car._fuse >= 0.0
	for wd in car.wheels:
		hurt = hurt or wd.burst or wd.target < 1.0
	if hurt:
		bail(entry, car.global_position)
		return
	# keep a little path ahead: when the lane runs out, pick the way on through the junction
	var pos := car.global_position
	while path.size() - entry.i < 8:
		var nxt := _next_lane(entry.lane)
		if nxt < 0:
			break
		var a: Dictionary = lanes[entry.lane]
		var b: Dictionary = lanes[nxt]
		path.append_array(_connector(a.pts, b.pts))
		path.append_array(b.pts)
		entry.lane = nxt
	# move the target index past points we have reached
	var fwd := car.global_transform.basis.z
	while entry.i < path.size() - 1 and (path[entry.i] - pos).dot(fwd) < 1.0 and Vector2(path[entry.i].x - pos.x, path[entry.i].z - pos.z).length() < 9.0:
		entry.i += 1
	if entry.i > 40:                                     # drop what is behind
		path = path.slice(entry.i - 2)
		entry.i = 2
	entry.path = path
	var speed := car.linear_velocity.length()
	# steering: pure pursuit on a point some way down the path
	var look := clampf(5.0 + speed * 0.55, 6.0, 26.0)
	var target := _along(path, entry.i, pos, look)
	var local := car.global_transform.affine_inverse() * target
	var alpha := atan2(local.x, local.z)
	var steer_angle := atan2(2.0 * WHEELBASE * sin(alpha), look)
	var max_now: float = car.MAX_STEER / (1.0 + speed * 0.085)
	car.ai_steer = clampf(steer_angle / max_now, -1.0, 1.0)
	# speed: the road's limit, less for the bend ahead, less again for anything in the way
	var limit: float = lanes[entry.lane].limit * (1.35 if entry.panic > 0.0 else 1.0)
	var bend := _bend_radius(path, entry.i, pos, speed)
	limit = minf(limit, sqrt(3.2 * bend))
	var gap := _gap_ahead(car, speed)
	var wait := _give_way(entry, car, speed)
	if wait < INF:
		gap = minf(gap, wait)
	if gap < INF:
		limit = minf(limit, maxf(0.0, (gap - 5.5) * 0.75))
	entry.panic = maxf(entry.panic - delta, 0.0)
	var err := limit - speed
	if err > 0.0:
		car.ai_throttle = clampf(err * 0.45, 0.0, 1.0)
		car.ai_brake = 0.0
	else:
		car.ai_throttle = 0.0
		car.ai_brake = clampf(-err * 0.35, 0.0, 1.0) if err < -0.6 else 0.0
	if limit < 0.3:
		car.ai_brake = 1.0
	# stuck behind something that never moves
	entry.stuck = entry.stuck + delta if (speed < 0.4 and limit < 0.5) else 0.0
	if entry.stuck > 4.0 and gap < 8.0:
		car.ai_throttle = 0.0


func _give_way(entry: Dictionary, car: VehicleBody3D, speed: float) -> float:
	## One car at a time through a junction. Coming up to one that another car is crossing, stop at
	## the edge of it; otherwise claim it. Returns how far away to stop, or INF to carry on.
	var pos := car.global_position
	var fwd := car.global_transform.basis.z
	var stop := INF
	var reach := 10.0 + speed * 1.6
	for j in junctions:
		var to: Vector3 = j[1] - pos
		if absf(to.y) > 4.0:
			continue
		var flat := Vector2(to.x, to.z).length()
		var r: float = j[2]
		if flat > reach + r:
			continue
		var holder = held.get(j[0])
		if holder != null and (not is_instance_valid(holder) or not holder.ai or Vector2(holder.global_position.x - j[1].x, holder.global_position.z - j[1].z).length() > r + 5.0):
			held.erase(j[0])                               # the car has gone through (or stopped being a driver)
			holder = null
		var ahead := Vector3(to.x, 0, to.z).dot(fwd) > -1.0
		if holder == car:
			continue
		if holder == null:
			if ahead and flat < r + 8.0 + speed * 0.6:
				held[j[0]] = car                           # ours
			continue
		if ahead and flat > r - 1.0:
			stop = minf(stop, flat - r + 2.0)               # wait at the edge of the junction
	return stop


func _along(path: PackedVector3Array, from_i: int, pos: Vector3, dist: float) -> Vector3:
	var p := pos
	var left := dist
	for k in range(from_i, path.size()):
		var seg := Vector2(path[k].x - p.x, path[k].z - p.z).length()
		if seg >= left:
			return p.lerp(path[k], left / seg)
		left -= seg
		p = path[k]
	return path[-1]


func _bend_radius(path: PackedVector3Array, from_i: int, pos: Vector3, speed: float) -> float:
	## the tightest radius over the stretch the car could need to slow down for
	var tight := 1e6
	var reach := 12.0 + speed * 2.2
	var a := _along(path, from_i, pos, 0.0)
	var step := 6.0
	var d := step
	while d < reach:
		var b := _along(path, from_i, pos, d)
		var c := _along(path, from_i, pos, d + step)
		var u := Vector2(b.x - a.x, b.z - a.z)
		var v := Vector2(c.x - b.x, c.z - b.z)
		var turn := absf(u.angle_to(v))
		if turn > 0.02:
			# a bend of this radius, needed (d) metres from now: allow for braking to it
			var r := step / turn
			var v_ok := sqrt(3.2 * r)
			var reach_speed := sqrt(v_ok * v_ok + 2.0 * 4.0 * maxf(d - 6.0, 0.0))     # braking at 4 m/s2
			tight = minf(tight, (reach_speed * reach_speed) / 3.2)
		a = b
		d += step
	return tight


func _gap_ahead(car: VehicleBody3D, speed: float) -> float:
	## distance to the nearest thing in front: a fan of three rays at bumper height, plus anyone walking in the lane
	var space := car.get_world_3d().direct_space_state
	var b := car.global_transform.basis.orthonormalized()
	var reach := 7.0 + speed * 2.0
	var best := INF
	# a box the size of the car's front, swept forward: catches thin posts that rays slip past
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _sweep_box
	q.collision_mask = 1 | 16
	q.exclude = [car.get_rid()]
	var dir: Vector3 = (b.z + b.x * car.ai_steer * 0.22).normalized()
	q.transform = Transform3D(Basis.looking_at(-dir, b.y), car.global_position + b.y * 0.95 + b.z * 2.45)
	q.motion = dir * reach
	var cast := space.cast_motion(q)
	if cast.size() == 2 and cast[1] < 1.0:
		best = reach * cast[0] + 2.4
	for n in level.npcs:
		if not is_instance_valid(n):
			continue
		var local: Vector3 = car.global_transform.affine_inverse() * n.global_position
		if local.z > 0.0 and local.z < reach + 2.3 and absf(local.x) < 1.6:
			best = minf(best, local.z)
	var p: Node3D = level.player
	if p.vehicle == null:
		var local: Vector3 = car.global_transform.affine_inverse() * p.global_position
		if local.z > 0.0 and local.z < reach + 2.3 and absf(local.x) < 1.6:
			best = minf(best, local.z)
	return best


# ------------------------------------------------------------------ drivers

func entry_of(car: Node3D) -> Dictionary:
	for e in cars:
		if e.car == car:
			return e
	return {}


func bail(entry: Dictionary, threat: Vector3) -> void:
	## the driver gets out and runs; the car stays where it stopped
	var car: VehicleBody3D = entry.car
	car.ai = false
	car.ai_throttle = 0.0
	car.ai_brake = 0.0
	car.coasting = car.linear_velocity.length() > 1.0
	if entry.driver != null and is_instance_valid(entry.driver):
		var gender: String = entry.driver.get_meta("gender")
		entry.driver.queue_free()
		entry.driver = null
		car.occupant = null
		car.set_door(true, 1)
		var n: CharacterBody3D = level.add_walker(car.door_spot(1) + car.global_transform.basis.x * 1.1 - car.global_transform.basis.z * 0.6, gender)
		n.grace = 1.5                                    # not knocked over by the car they are stepping out of
		n.threat = threat
		n._enter(Npc.S.FLEE)
		get_tree().create_timer(1.2).timeout.connect(func() -> void:
			if is_instance_valid(car) and level.player.vehicle != car:
				car.set_door(false, 1))
	cars.erase(entry)
	# a car nobody drives any more is just a car: it stays until you are far away
	level.abandoned.append(car)


func evict(car: Node3D, by: Vector3) -> void:
	## you open the door: the driver is pulled out and runs
	var e := entry_of(car)
	if not e.is_empty():
		bail(e, by)


func alarm(from: Vector3, level_: float) -> void:
	## a shot or a blast: drivers close by step on it, and stopped ones abandon the car
	for e in cars.duplicate():
		var car: VehicleBody3D = e.car
		var d: float = car.global_position.distance_to(from)
		if d > 35.0 * level_:
			continue
		if car.linear_velocity.length() < 2.0 and d < 12.0:
			bail(e, from)
		else:
			e.panic = 8.0


func aimed_at(from: Vector3, dir: Vector3) -> void:
	## a gun pointed at a driver from close by: a stopped car is abandoned, a moving one speeds away
	for e in cars.duplicate():
		var car: VehicleBody3D = e.car
		var to: Vector3 = car.seat(1).origin + Vector3(0, 1.0, 0) - from
		if to.length() > 14.0 or dir.dot(to.normalized()) < 0.97:
			continue
		if car.linear_velocity.length() < 3.0:
			bail(e, from)
		else:
			e.panic = 8.0
