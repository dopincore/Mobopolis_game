extends Node3D
## Stylized diorama level: a small floating island with low-poly trees, rocks and
## bushes, soft lighting, a few pickups (gems) and shooting targets (crates).

const SIZE := 96.0          # island is SIZE x SIZE metres
const ROAD := 30.0          # the ring road runs this far from the middle
const ROAD_W := 7.0
const CAR_POS := Vector3(-7.0, 0, 6.5)
const HOUSE_POS := Vector3(7.5, 0, 8.6)
const TEST_NPC_POS := Vector3(2.5, 0, -4.0)   # the unkillable bystander, a few steps ahead of the start
const Npc := preload("res://scripts/npc.gd")
var rng := RandomNumberGenerator.new()

func _ready() -> void:
	rng.seed = 7
	_build_environment()
	_build_island()
	_build_house(HOUSE_POS)
	_build_road()
	_spawn_car("sedan", Color(0.75, 0.08, 0.07), CAR_POS + Vector3(0, 0.25, 0), 0.5)
	_spawn_car("sedan", Color(0.95, 0.72, 0.05), Vector3(ROAD - 1.5, 0.25, 12.0), PI, true)    # a taxi on the road
	_spawn_car("hatchback", Color(0.1, 0.35, 0.7), Vector3(-ROAD + 1.5, 0.25, -14.0), 0.0)
	_scatter_props()
	_build_obstacles()
	for i in 7:
		_spawn_pickup(Vector3(rng.randf_range(-9, 9), 0.45, rng.randf_range(-9, 9)))
	for i in 5:
		_spawn_target(Vector3(-4 + i * 2.0, 0.4, -9.5))
	_spawn_test_npc(TEST_NPC_POS)


func _spawn_test_npc(at: Vector3) -> CharacterBody3D:
	## A bystander with endless health, for trying punches, bullets, cars and blasts on:
	## every hit knocks it about as usual, but it always gets up and stays near the middle.
	var n := CharacterBody3D.new()
	n.set_script(Npc)
	n.name = "TestNpc"
	add_child(n)
	n.global_position = at + Vector3(0, 0.05, 0)
	n.setup(11)
	n.immortal = true
	n.home = at
	n.leash = 10.0
	var tag := Label3D.new()
	tag.text = "∞"
	tag.font_size = 48
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.modulate = Color(1.0, 0.85, 0.3)
	tag.position.y = 2.2
	n.add_child(tag)
	return n


func _mat(color: Color, rough := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return m


func _mesh(mesh: Mesh, color: Color, pos: Vector3, parent: Node = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(color)
	mi.position = pos
	parent.add_child(mi)
	return mi


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.86, 0.72, 0.58)        # warm paper backdrop
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.78, 0.95)
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ssao_enabled = true
	env.ssao_intensity = 2.2
	env.glow_enabled = true
	env.glow_intensity = 0.25
	env.glow_hdr_threshold = 1.2
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.1
	env.adjustment_contrast = 1.05
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, 40, 0)
	sun.light_color = Color(1.0, 0.93, 0.8)
	sun.light_energy = 0.85
	sun.shadow_enabled = true
	sun.shadow_blur = 2.0
	sun.directional_shadow_max_distance = 60.0
	add_child(sun)


func _build_island() -> void:
	var sea := PlaneMesh.new()
	sea.size = Vector2(600, 600)
	_mesh(sea, Color(0.2, 0.5, 0.7), Vector3(0, -3.2, 0))
	var body := StaticBody3D.new()
	body.name = "Island"
	body.set_meta("surface", "grass")    # footsteps (scripts/footsteps.gd)
	add_child(body)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(SIZE, 1.0, SIZE)
	shape.shape = box
	shape.position.y = -0.5
	body.add_child(shape)
	# layers: grass, soil, rock
	var layers := [[0.5, Color(0.33, 0.52, 0.27), 0.0], [1.6, Color(0.55, 0.38, 0.25), 0.5], [1.4, Color(0.42, 0.42, 0.47), 1.6]]
	var top := 0.0
	for l in layers:
		var bm := BoxMesh.new()
		bm.size = Vector3(SIZE - l[2], l[0], SIZE - l[2])
		_mesh(bm, l[1], Vector3(0, top - l[0] * 0.5, 0), body)
		top -= l[0]
	# lighter grass patches and a dirt path
	for i in 90:
		var d := CylinderMesh.new()
		d.top_radius = rng.randf_range(0.8, 2.2)
		d.bottom_radius = d.top_radius
		d.height = 0.02
		d.radial_segments = 9
		_mesh(d, Color(0.38, 0.57, 0.29), Vector3(rng.randf_range(-45, 45), 0.011, rng.randf_range(-45, 45)), body)
	for i in 9:
		var s := CylinderMesh.new()
		s.top_radius = rng.randf_range(0.35, 0.55)
		s.bottom_radius = s.top_radius
		s.height = 0.05
		s.radial_segments = 7
		_mesh(s, Color(0.66, 0.62, 0.55), Vector3(rng.randf_range(-0.5, 0.5), 0.025, -8.0 + i * 1.9), body)
	# invisible walls so the character stays on the island
	for side in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var w := CollisionShape3D.new()
		var wb := BoxShape3D.new()
		wb.size = Vector3(0.4 if side.x != 0 else SIZE, 6, 0.4 if side.z != 0 else SIZE)
		w.shape = wb
		w.position = side * (SIZE * 0.5 - 0.3) + Vector3(0, 3, 0)
		body.add_child(w)


func _spawn_car(model: String, color: Color, pos: Vector3, yaw: float, is_taxi := false) -> void:
	var car := VehicleBody3D.new()
	car.set_script(load("res://scripts/car.gd"))
	car.model_name = model
	car.paint = color
	car.taxi = is_taxi
	car.position = pos
	car.rotation.y = yaw
	add_child(car)


func _on_road(p: Vector3) -> bool:
	var m := maxf(absf(p.x), absf(p.z))
	return m > ROAD - ROAD_W * 0.5 - 1.5 and m < ROAD + ROAD_W * 0.5 + 1.5


func _build_road() -> void:
	## a square ring road around the middle of the island
	var asphalt := Color(0.2, 0.2, 0.22)
	var full := ROAD * 2 + ROAD_W
	for side in [[Vector3(full, 0.04, ROAD_W), Vector3(0, 0.02, ROAD)], [Vector3(full, 0.04, ROAD_W), Vector3(0, 0.02, -ROAD)],
			[Vector3(ROAD_W, 0.04, full), Vector3(ROAD, 0.021, 0)], [Vector3(ROAD_W, 0.04, full), Vector3(-ROAD, 0.021, 0)]]:
		var bm := BoxMesh.new()
		bm.size = side[0]
		_mesh(bm, asphalt, side[1])
	for i in 28:                      # centre dashes
		var t := -ROAD + 2.0 + i * (ROAD * 2 - 4.0) / 27.0
		for at in [Vector3(t, 0.045, ROAD), Vector3(t, 0.045, -ROAD), Vector3(ROAD, 0.045, t), Vector3(-ROAD, 0.045, t)]:
			var dm := BoxMesh.new()
			dm.size = Vector3(1.0, 0.01, 0.16) if absf(at.z) == ROAD else Vector3(0.16, 0.01, 1.0)
			_mesh(dm, Color(0.92, 0.9, 0.8), at)


func _build_obstacles() -> void:
	## things to drive into: a brick wall, a stack of crates, traffic cones, fences
	for row in 4:                     # brick wall across the north straight
		for i in 8:
			var brick := RigidBody3D.new()
			brick.mass = 18.0
			var size := Vector3(0.82, 0.42, 0.42)
			var c := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = size
			c.shape = bs
			brick.add_child(c)
			var bm := BoxMesh.new()
			bm.size = size
			_mesh(bm, Color(0.72, 0.33, 0.25).darkened(rng.randf() * 0.15), Vector3.ZERO, brick)
			brick.position = Vector3(-10.0, 0.25 + row * 0.42, -ROAD - 3.0 + i * 0.84 + (0.42 if row % 2 == 1 else 0.0))
			brick.sleeping = true
			add_child(brick)
	var crate_scene: PackedScene = load("res://assets/cars/box.glb")
	var cone_scene: PackedScene = load("res://assets/cars/cone.glb")
	var k := 0
	for level in 3:                   # crate pyramid on the south straight
		for i in 3 - level:
			for j in 2:
				var crate := RigidBody3D.new()
				crate.mass = 12.0
				crate.add_to_group("target")
				var c := CollisionShape3D.new()
				var bs := BoxShape3D.new()
				bs.size = Vector3(1.0, 1.0, 1.0)
				c.shape = bs
				c.position.y = 0.5
				crate.add_child(c)
				var vis: Node3D = crate_scene.instantiate()
				vis.scale = Vector3.ONE * 1.4
				crate.add_child(vis)
				crate.position = Vector3(8.0 + j * 1.05, level * 1.0 + 0.03, ROAD - 1.2 + i * 1.05 + level * 0.52)
				crate.sleeping = true
				add_child(crate)
				k += 1
	for i in 9:                       # cones along the east straight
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
		cone.position = Vector3(ROAD + (1.6 if i % 2 == 0 else -1.6), 0.03, -14.0 + i * 3.0)
		cone.sleeping = true
		add_child(cone)
	for i in 12:                      # a fence across the west straight, and one beside the house road
		_fence(Vector3(-ROAD - 4.0 + i * 0.75, 0, 6.0), true)
	for i in 10:
		_fence(Vector3(-14.0, 0, -8.0 + i * 1.6), false)


func _scatter_props() -> void:
	for i in 150:
		var p := _edge_pos(2.0, 9.0)
		match i % 4:
			0, 1: _tree(p)
			2: _rock(p)
			3: _bush(p)
	for i in 160:
		_flower(Vector3(rng.randf_range(-45, 45), 0, rng.randf_range(-45, 45)))


func _edge_pos(inner_gap: float, hole: float) -> Vector3:
	## random spot on the island that leaves the middle (radius `hole`) free to play in
	while true:
		var p := Vector3(rng.randf_range(-SIZE / 2 + inner_gap, SIZE / 2 - inner_gap), 0, rng.randf_range(-SIZE / 2 + inner_gap, SIZE / 2 - inner_gap))
		if Vector2(p.x, p.z).length() > hole and p.distance_to(CAR_POS) > 6.0 and p.distance_to(HOUSE_POS) > 5.0 and not _on_road(p):
			return p
	return Vector3.ZERO


func _build_house(at: Vector3) -> void:
	## A little cottage: 5 x 4 m, door in the front wall (facing the middle of the island).
	var house := StaticBody3D.new()
	house.name = "House"
	house.position = at
	add_child(house)
	var wall := Color(0.93, 0.87, 0.74)
	var w := 5.0
	var d := 4.0
	var h := 2.8
	var t := 0.2
	var door_w := 1.0
	var door_h := 2.1
	var side := (w - door_w) * 0.5
	var parts := [
		[Vector3(w, h, t), Vector3(0, h / 2, d / 2)],                                   # back
		[Vector3(t, h, d), Vector3(-w / 2, h / 2, 0)], [Vector3(t, h, d), Vector3(w / 2, h / 2, 0)],
		[Vector3(side, h, t), Vector3(-(door_w + side) / 2, h / 2, -d / 2)],            # front, left of the door
		[Vector3(side, h, t), Vector3((door_w + side) / 2, h / 2, -d / 2)],             # front, right of the door
		[Vector3(door_w, h - door_h, t), Vector3(0, door_h + (h - door_h) / 2, -d / 2)], # above the door
	]
	for part in parts:
		var c := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = part[0]
		c.shape = bs
		c.position = part[1]
		house.add_child(c)
		var bm := BoxMesh.new()
		bm.size = part[0]
		_mesh(bm, wall, part[1], house)
	var floor_mesh := BoxMesh.new()
	floor_mesh.size = Vector3(w, 0.04, d)
	_mesh(floor_mesh, Color(0.6, 0.45, 0.3), Vector3(0, 0.02, 0), house)
	var roof := PrismMesh.new()
	roof.size = Vector3(w + 0.8, 1.7, d + 0.8)
	_mesh(roof, Color(0.75, 0.3, 0.25), Vector3(0, h + 0.85, 0), house)
	var chimney := BoxMesh.new()
	chimney.size = Vector3(0.5, 1.2, 0.5)
	_mesh(chimney, Color(0.6, 0.55, 0.5), Vector3(1.4, h + 1.1, 0.6), house)
	for x in [-1.6, 1.6]:
		var win := BoxMesh.new()
		win.size = Vector3(0.8, 0.8, t + 0.04)
		_mesh(win, Color(0.45, 0.7, 0.9), Vector3(x, 1.5, -d / 2), house)
	var door := Node3D.new()
	door.set_script(load("res://scripts/door.gd"))
	door.position = Vector3(-door_w / 2, 0, -d / 2)
	house.add_child(door)


func _solid(pos: Vector3, radius: float, height: float, topples := false) -> PhysicsBody3D:
	var b: PhysicsBody3D
	if topples:                    # a tree: solid until a fast car fells it
		b = RigidBody3D.new()
		b.set_script(load("res://scripts/breakable.gd"))
		b.kind = "topple"
		b.break_speed = 9.0
		b.mass = 120.0
	else:
		b = StaticBody3D.new()
	var c := CollisionShape3D.new()
	var cs := CylinderShape3D.new()
	cs.radius = radius
	cs.height = height
	c.shape = cs
	c.position.y = height * 0.5
	b.add_child(c)
	b.position = pos
	add_child(b)
	return b


func _tree(pos: Vector3) -> void:
	var h := rng.randf_range(2.6, 4.2)
	var b := _solid(pos, 0.3, h, true)
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.14
	trunk.bottom_radius = 0.24
	trunk.height = h * 0.45
	trunk.radial_segments = 6
	_mesh(trunk, Color(0.45, 0.3, 0.2), Vector3(0, trunk.height * 0.5, 0), b)
	var green := Color(0.2, 0.52, 0.3).lerp(Color(0.36, 0.66, 0.3), rng.randf())
	if rng.randf() < 0.55:      # pine: stacked cones
		for k in 3:
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = 1.25 - k * 0.3
			cone.height = h * 0.38
			cone.radial_segments = 7
			_mesh(cone, green.lightened(k * 0.06), Vector3(0, h * (0.42 + k * 0.2), 0), b)
	else:                        # round tree: blobs
		for k in 3:
			var blob := SphereMesh.new()
			blob.radius = rng.randf_range(0.8, 1.15)
			blob.height = blob.radius * 1.8
			blob.radial_segments = 8
			blob.rings = 4
			_mesh(blob, green.lightened(k * 0.05), Vector3(rng.randf_range(-0.5, 0.5), h * 0.62 + k * 0.35, rng.randf_range(-0.5, 0.5)), b)
	b.rotation.y = rng.randf() * TAU


func _rock(pos: Vector3) -> void:
	var r := rng.randf_range(0.45, 1.0)
	var b := _solid(pos, r * 0.8, r)
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 1.5
	m.radial_segments = 6
	m.rings = 3
	var mi := _mesh(m, Color(0.6, 0.6, 0.64).darkened(rng.randf() * 0.15), Vector3(0, r * 0.35, 0), b)
	mi.rotation = Vector3(rng.randf(), rng.randf() * TAU, rng.randf() * 0.4)
	mi.scale = Vector3(1.0, 0.75, rng.randf_range(0.7, 1.2))


func _bush(pos: Vector3) -> void:
	for k in 3:
		var m := SphereMesh.new()
		m.radius = rng.randf_range(0.35, 0.6)
		m.height = m.radius * 1.6
		m.radial_segments = 7
		m.rings = 3
		_mesh(m, Color(0.3, 0.62, 0.3).lightened(k * 0.07), pos + Vector3(rng.randf_range(-0.4, 0.4), m.radius * 0.6, rng.randf_range(-0.4, 0.4)))


func _flower(pos: Vector3) -> void:
	var stem := CylinderMesh.new()
	stem.top_radius = 0.015
	stem.bottom_radius = 0.015
	stem.height = 0.22
	stem.radial_segments = 4
	_mesh(stem, Color(0.3, 0.6, 0.25), pos + Vector3(0, 0.11, 0))
	var head := SphereMesh.new()
	head.radius = 0.07
	head.height = 0.1
	head.radial_segments = 6
	head.rings = 2
	var colors := [Color(1, 0.85, 0.3), Color(1, 0.5, 0.6), Color(0.95, 0.95, 1.0), Color(0.7, 0.55, 1.0)]
	_mesh(head, colors[rng.randi() % colors.size()], pos + Vector3(0, 0.24, 0))


func _fence(pos: Vector3, along_x: bool) -> void:
	## one fence panel (post + two rails); a car at speed smashes it into planks
	var wood := Color(0.62, 0.45, 0.28)
	var panel := RigidBody3D.new()
	panel.set_script(load("res://scripts/breakable.gd"))
	panel.kind = "shatter"
	panel.break_speed = 4.0
	panel.mass = 30.0
	panel.piece_color = wood
	var length := 0.75 if along_x else 1.6
	var c := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(length, 1.0, 0.16) if along_x else Vector3(0.16, 1.0, length)
	c.shape = bs
	c.position = Vector3(length * 0.5, 0.5, 0) if along_x else Vector3(0, 0.5, length * 0.5)
	panel.add_child(c)
	var post := BoxMesh.new()
	post.size = Vector3(0.14, 1.0, 0.14)
	_mesh(post, wood, Vector3(0, 0.5, 0), panel)
	for y in [0.4, 0.75]:
		var rail := BoxMesh.new()
		rail.size = Vector3(length, 0.1, 0.07) if along_x else Vector3(0.07, 0.1, length)
		_mesh(rail, wood.lightened(0.08), Vector3(length * 0.5, y, 0) if along_x else Vector3(0, y, length * 0.5), panel)
	panel.position = pos
	add_child(panel)


func _spawn_pickup(pos: Vector3) -> void:
	var item := Node3D.new()
	item.add_to_group("pickup")
	var gem := PrismMesh.new()
	gem.size = Vector3(0.28, 0.34, 0.28)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.82, 0.2)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.7, 0.1)
	mat.emission_energy_multiplier = 0.5
	for flip in [0.0, PI]:
		var mi := MeshInstance3D.new()
		mi.mesh = gem
		mi.material_override = mat
		mi.rotation.x = flip
		mi.position.y = 0.17 if flip == 0.0 else -0.17
		item.add_child(mi)
	add_child(item)
	item.global_position = pos
	var tw := item.create_tween().set_loops()
	tw.tween_property(item, "rotation:y", TAU, 3.0).from(0.0)


func _spawn_target(pos: Vector3) -> void:
	var t := RigidBody3D.new()
	t.add_to_group("target")
	t.mass = 2.0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.8, 0.8, 0.8)
	shape.shape = box
	t.add_child(shape)
	var bm := BoxMesh.new()
	bm.size = box.size
	_mesh(bm, Color(0.76, 0.55, 0.32), Vector3.ZERO, t)
	var band := BoxMesh.new()
	band.size = Vector3(0.84, 0.16, 0.84)
	_mesh(band, Color(0.85, 0.25, 0.22), Vector3.ZERO, t)
	add_child(t)
	t.global_position = pos
