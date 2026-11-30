extends "res://scripts/main.gd"
## The game in the Mobopolis world: the Crescent Sound regional atlas as the level.
## You start on the corner of the Penny Avenue streetcar crossing with three cars parked on the
## north-south street, cones across the crossing, a stack of crates and targets on the pavement.
## Deep water: the character is put back on the last dry ground; a car that drives in dies and
## is towed back to its last spot on the road with B (repair).

const CityAtlas := preload("res://scripts/city_atlas.gd")
const PLAZA := Vector3(960, 0, 256)          # Penny Avenue streetcar crossing (y comes from the ground)
const SPAWN := Vector2(985.0, 236.5)          # the north-east corner pavement
## J travels between these (x, z, heading in degrees; 0 = facing +z)
const SPOTS := [
	["Penny Avenue streetcar crossing", 985.0, 236.5, 200.0],
	["Ledger Exchange - streetcar platforms", 1180.0, 262.5, 90.0],
	["Saltmark - quay and cranes", 684.0, 1075.0, 180.0],
	["Ropewalk - beach road", 1163.3, 1322.7, 67.0],
	["Last Light - coast road", -2177.5, 1413.0, 16.0],
	["Sunday Isle Parkway", -494.0, 2600.0, 170.0],
	["Redcut - freeway interchange", 2480.0, 270.0, 90.0],
	["Quay Road - island landfall", -347.0, 2366.0, 135.0],
]

var atlas: Node3D
var player: CharacterBody3D
var cars: Array[VehicleBody3D] = []
var spot := 0
var _safe := Vector3.INF
var _check := 0.0
var _note_time := 0.0
var _note := ""
const Npc := preload("res://scripts/npc.gd")
const NPC_COUNT := 10              # bystanders kept around you
const MAP_BOUNDS := Rect2(-4500, -3935, 9000, 9000)    # the world the map picture covers (x, z)
var npcs: Array = []
var traffic: Node
var abandoned: Array = []        # traffic cars whose drivers ran off
var _npc_tick := 0.0
var _npc_seed := 100


func _ready() -> void:
	rng.seed = 7
	player = $Player
	player.set_physics_process(false)            # hold still until there is ground under the city
	player.visible = false
	atlas = Node3D.new()
	atlas.name = "CrescentSound"
	atlas.set_script(CityAtlas)
	add_child(atlas)                              # builds the region, climate, sky and sea
	var cam: Camera3D = player.arm.get_node("Camera")
	cam.near = 0.08
	cam.far = 11500.0                             # the far shore and the mountains stay in view
	atlas.play(cam)
	atlas.lead = player
	player.footsteps.world = atlas                # footsteps ask it what the ground is made of
	atlas.followed.append(player)
	atlas.anchors.append(PLAZA)
	atlas.sync_ground([Vector3(SPAWN.x, 0, SPAWN.y)])
	await get_tree().physics_frame
	await get_tree().physics_frame
	var g := _ground(SPAWN.x, SPAWN.y)
	player.global_position = g + Vector3(0, 0.05, 0)
	player.model.rotation.y = deg_to_rad(200.0)
	player.pivot.rotation.y = deg_to_rad(200.0) + PI
	_safe = player.global_position
	player.visible = true
	player.set_physics_process(true)
	# three cars on the north-south street, kerbside
	_city_car("sedan", Color(0.75, 0.08, 0.07), Vector2(967.4, 226.5), PI)               # northbound, beside you
	_city_car("sedan", Color(0.95, 0.72, 0.05), Vector2(967.4, 292.0), PI, true)         # a taxi further down
	_city_car("hatchback", Color(0.1, 0.35, 0.7), Vector2(951.6, 300.0), 0.0)            # southbound, across the street
	_city_props()
	traffic = Node.new()
	traffic.name = "Traffic"
	traffic.set_script(load("res://scripts/traffic.gd"))
	traffic.add_to_group("traffic")
	add_child(traffic)
	traffic.setup(self, atlas)
	if ResourceLoader.exists("res://assets/city_map.jpg"):
		var places := []
		for sp in SPOTS:
			places.append([sp[0], sp[1], sp[2]])
		player.big_map.setup(player, load("res://assets/city_map.jpg"), MAP_BOUNDS, places)


func _ground(x: float, z: float) -> Vector3:
	var g: Vector3 = atlas.ground_at(x, z)
	return g if g.is_finite() else Vector3(x, atlas.surface_height(Vector2(x, z)), z)


func _city_car(model: String, color: Color, at: Vector2, yaw: float, is_taxi := false) -> void:
	_spawn_car(model, color, _ground(at.x, at.y) + Vector3(0, 0.3, 0), yaw, is_taxi)
	var car: VehicleBody3D = get_child(get_child_count() - 1)
	car.fall_limit = -150.0
	car.set_meta("safe", car.global_transform)
	cars.append(car)
	atlas.followed.append(car)


func _city_props() -> void:
	var crate_scene: PackedScene = load("res://assets/cars/box.glb")
	var cone_scene: PackedScene = load("res://assets/cars/cone.glb")
	for i in 6:                                   # cones across the avenue, east side of the crossing
		var at := _ground(984.0 + i * 0.1, 249.5 + i * 3.0)
		var cone := RigidBody3D.new()
		cone.mass = 2.0
		var c := CollisionShape3D.new()
		var cs := CylinderShape3D.new()
		cs.radius = 0.28
		cs.height = 0.8
		c.shape = cs
		c.position.y = 0.4
		cone.add_child(c)
		var vis: Node3D = cone_scene.instantiate()
		vis.scale = Vector3.ONE * 1.35
		cone.add_child(vis)
		cone.position = at + Vector3(0, 0.03, 0)
		cone.sleeping = true
		add_child(cone)
	for level in 3:                               # a crate stack on the south-east corner
		for i in 3 - level:
			var at := _ground(990.0 + i * 1.05 + level * 0.52, 272.0)
			var crate := RigidBody3D.new()
			crate.mass = 12.0
			crate.add_to_group("target")
			crate.set_meta("surface", "wood")      # footsteps on top of the stack
			var c := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = Vector3(1.0, 1.0, 1.0)
			c.shape = bs
			c.position.y = 0.5
			crate.add_child(c)
			var vis: Node3D = crate_scene.instantiate()
			vis.scale = Vector3.ONE * 1.4
			crate.add_child(vis)
			crate.position = at + Vector3(0, 0.03 + level * 1.0, 0)
			crate.sleeping = true
			add_child(crate)
	for i in 5:                                   # shooting targets along the north-east lawn
		_spawn_target(_ground(992.0 + i * 2.0, 230.0) + Vector3(0, 0.45, 0))
	for i in 6:                                   # pickups on the pavement
		_spawn_pickup(_ground(983.0 - i * 1.6, 241.0) + Vector3(0, 0.5, 0))


func _physics_process(delta: float) -> void:
	if not player.is_physics_processing():
		return
	atlas.lead = player.vehicle if player.vehicle != null else player
	_check -= delta
	if _check <= 0.0:
		_check = 0.25
		_water_and_safety()
	_npc_tick -= delta
	if _npc_tick <= 0.0:
		_npc_tick = 0.4
		_people()
	if Input.is_action_just_pressed("travel"):
		_travel()
	_note_time -= delta
	player.extra_hud = "N day/night | K weather: %s | J travel%s" % [atlas.weather_name(), ("    " + _note) if _note_time > 0.0 else ""]


func _pavement(at: Vector3) -> Vector3:
	## Is `at` on a pavement? Pavements are the raised strip along a street: lower ground on both sides
	## (the road on one, the land on the other). Returns the direction the strip runs in, or ZERO.
	for k in 4:
		var d := Vector3(cos(k * PI / 4.0), 0, sin(k * PI / 4.0))
		var a: Vector3 = atlas.ground_at(at.x + d.x * 2.6, at.z + d.z * 2.6)
		var b: Vector3 = atlas.ground_at(at.x - d.x * 2.6, at.z - d.z * 2.6)
		if a.is_finite() and b.is_finite() and a.y < at.y - 0.09 and b.y < at.y - 0.09 and a.y > at.y - 0.8 and b.y > at.y - 0.8:
			return Vector3(-d.z, 0, d.x)
	return Vector3.ZERO


func _people() -> void:
	## keep a handful of bystanders on the pavements around you; those left far behind are removed
	var centre: Vector3 = atlas.lead.global_position
	for n in npcs.duplicate():
		if not is_instance_valid(n):
			npcs.erase(n)
		elif n.global_position.distance_to(centre) > 62.0 or n.global_position.y < centre.y - 30.0:
			npcs.erase(n)
			n.queue_free()
	for car in abandoned.duplicate():                         # cars left in the road: gone once you are far away
		if not is_instance_valid(car):
			abandoned.erase(car)
		elif car != player.vehicle and car.global_position.distance_to(centre) > 270.0:
			abandoned.erase(car)
			atlas.followed.erase(car)
			car.queue_free()
		elif car == player.vehicle:
			abandoned.erase(car)                              # yours now: it stays
	if npcs.size() >= NPC_COUNT:
		return
	for attempt in 6:
		var ang := rng.randf() * TAU
		var dist := rng.randf_range(14.0, 44.0)
		var g: Vector3 = atlas.ground_at(centre.x + cos(ang) * dist, centre.z + sin(ang) * dist)
		if not g.is_finite() or absf(g.y - centre.y) > 6.0 or atlas.water_depth(g) > 0.0:
			continue
		var along := _pavement(g)
		if along == Vector3.ZERO:
			continue
		var crowd := false
		for n in npcs:
			crowd = crowd or n.global_position.distance_to(g) < 2.5
		if crowd:
			continue
		var first := _spawn_npc(g, along)
		if rng.randf() < 0.3 and npcs.size() < NPC_COUNT:          # sometimes two people stopped for a chat
			var second := _spawn_npc(g + along * 0.95, along)
			first.partner = second
			second.partner = first
			first._enter(Npc.S.TALK)
			second._enter(Npc.S.TALK)
			second.timer = first.timer
		return


func add_walker(at: Vector3, gender := "") -> CharacterBody3D:
	## someone on foot (a driver who got out, for instance)
	var g := _ground(at.x, at.z)
	var n := _spawn_npc(Vector3(at.x, g.y if absf(g.y - at.y) < 3.0 else at.y, at.z), Vector3.FORWARD, gender)
	return n


func _spawn_npc(at: Vector3, along: Vector3, gender := "") -> CharacterBody3D:
	var n := CharacterBody3D.new()
	n.set_script(Npc)
	add_child(n)
	n.global_position = at + Vector3(0, 0.05, 0)
	_npc_seed += 1
	n.setup(_npc_seed, gender)
	n.home = at
	n.water_depth = atlas.water_depth
	n.heading = atan2(along.x, along.z) + (PI if rng.randf() < 0.5 else 0.0)
	n.model.rotation.y = n.heading
	npcs.append(n)
	return n


func _say(text: String) -> void:
	_note = text
	_note_time = 4.0


func _water_and_safety() -> void:
	# the character: remember the last dry ground; deep water puts you back on it
	if player.vehicle == null and not player.scripted:
		var depth: float = atlas.water_depth(player.global_position)
		if depth > 1.1:
			player.global_position = _safe
			player.velocity = Vector3.ZERO
			_say("Too deep - back on dry ground")
		elif player.is_on_floor() and depth <= 0.0:
			_safe = player.global_position
	# the cars: in deep water the engine drowns; B tows the car back to where it last stood on the road
	for car in cars:
		var sunk: bool = atlas.water_depth(car.global_position + Vector3(0, 0.4, 0)) > 0.5
		if sunk and not car.sunk:
			car.health = 0.0
			car.linear_damp = 2.5
			car.angular_damp = 2.0
			if player.vehicle == car:
				_say("The engine drowned - press B to tow the car back")
		elif not sunk and car.sunk:
			car.linear_damp = 0.0
			car.angular_damp = 0.4
		car.sunk = sunk
		var on_road := false
		for wd in car.wheels:
			on_road = on_road or (wd.w as VehicleWheel3D).is_in_contact()
		if on_road and not sunk and car.global_transform.basis.y.y > 0.92 and car.linear_velocity.length() < 12.0 and not car.exploded:
			car.set_meta("safe", Transform3D(Basis(Vector3.UP, car.global_rotation.y), car.global_position + Vector3(0, 0.3, 0)))


func _travel() -> void:
	## J: go to the next place (in the car you are driving, if you are driving)
	if player.scripted or SPOTS.size() == 0:
		return
	spot = (spot + 1) % SPOTS.size()
	var s: Array = SPOTS[spot]
	atlas.sync_ground([Vector3(s[1], 0, s[2])])
	await get_tree().physics_frame
	await get_tree().physics_frame
	var g := _ground(s[1], s[2])
	var yaw := deg_to_rad(s[3])
	if player.vehicle != null:
		var car: VehicleBody3D = player.vehicle
		car.global_transform = Transform3D(Basis(Vector3.UP, yaw), g + Vector3(0, 0.6, 0))
		car.linear_velocity = Vector3.ZERO
		car.angular_velocity = Vector3.ZERO
	else:
		player.global_position = g + Vector3(0, 0.05, 0)
		player.velocity = Vector3.ZERO
		player.model.rotation.y = yaw
		player.pivot.rotation.y = yaw + PI
		_safe = player.global_position
	_say(s[0])
