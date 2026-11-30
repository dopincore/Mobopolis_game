extends "res://regional_atlas/atlas.gd"
## The Crescent Sound regional atlas (from the Blackprint / Mobopolis project) used as the game world.
## The atlas files themselves are unchanged apart from regional_climate.gd (one Godot 4.4 guard).
## In play, the game's own camera and characters drive it:
##   - the atlas camera mirrors the player's camera, so terrain, roads and scenery stream around them,
##   - ground collision is loaded wherever the player and every car are, and where a fast car
##     will be a second from now,
##   - the atlas's own map controls are off (its keys would clash with the game's);
##     N switches day / night and K cycles the weather,
##   - footsteps (scripts/footsteps.gd) ask it what the ground is made of: surface_of(), water_depth(),
##     ground_weather().

const GROUND_SURFACES := "res://assets/ground_surfaces.res"   # tools/bake_ground.gd

var game_camera: Camera3D
var followed: Array[Node3D] = []   # bodies that need ground under them (the player, every car)
var anchors: Array[Vector3] = []   # fixed places that keep their ground (the spawn plaza with its props)
var lead: Node3D                   # what the view and the weather centre on: the player, or the car they drive
var weather_pick := -1             # -1 = automatic weather
var _sync := 0.0
var _ground_faces := {}            # collision tile -> one surface number per face
var _ground_names: Array = []      # surface number -> name


func play(cam: Camera3D) -> void:
	game_camera = cam
	bookmark = -1
	hud.visible = false
	tilt_shift_enabled = false
	map_tilt.enabled = false
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	game_camera.make_current()
	_refresh_view()


func _mirror() -> void:
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.global_transform = game_camera.global_transform
	camera.fov = game_camera.fov
	camera.near = game_camera.near
	camera.far = game_camera.far
	if is_instance_valid(lead):
		focus = lead.global_position


func _apply_camera(immediately: bool = false) -> void:
	if game_camera == null:
		super._apply_camera(immediately)
		return
	_mirror()
	view_pending = true
	if immediately:
		_refresh_view()


func _refresh_view() -> void:
	if game_camera == null:
		super._refresh_view()
		return
	_mirror()
	geometry.update_view(camera, focus, 30.0, Vector2i.ZERO, 30.0)   # 30 m = the atlas's own walking detail
	quality.set_view(30.0, false)
	climate.focus(focus, 30.0, camera.global_position.distance_to(focus))
	geometry.update_optics(focus, 30.0, climate.night)
	view_pending = false
	view_elapsed = 0.0


func _resize() -> void:
	if game_camera == null:
		super._resize()
		return
	if initialized:
		quality.resize(get_viewport())


func _process(delta: float) -> void:
	if game_camera == null:
		super._process(delta)
		return
	if not initialized:
		return
	climate.update(delta)
	quality.update(get_viewport(), delta, geometry.stream.is_settled())
	view_elapsed += delta
	if view_elapsed >= 0.1:
		_refresh_view()


func _physics_process(delta: float) -> void:
	if game_camera == null:
		super._physics_process(delta)
		return
	_sync -= delta
	if _sync <= 0.0:
		_sync = 0.25
		sync_ground()


func sync_ground(extra: Array = []) -> void:
	## load the collision tiles (ground, kerbs, bridges, trees, rocks) around everything that moves
	var points: Array[Vector3] = []
	for p in extra:
		var q: Vector3 = p
		if q.y == 0.0:                         # "anywhere here": the tiles are matched in 3D, so use the ground height
			q.y = tides.terrain(Vector2(q.x, q.z))
		points.append(q)
	for a in anchors:
		points.append(Vector3(a.x, tides.terrain(Vector2(a.x, a.z)) if a.y == 0.0 else a.y, a.z))
	var standing: Array[Vector3] = []
	for n in followed:
		if not is_instance_valid(n):
			continue
		points.append(n.global_position)
		standing.append(n.global_position)
		var v := Vector3.ZERO
		if n is RigidBody3D:
			v = (n as RigidBody3D).linear_velocity
		elif n is CharacterBody3D:
			v = (n as CharacterBody3D).velocity
		if v.length() > 4.0:
			points.append(n.global_position + v * 1.2)
	# asked for particular places (a spawn, a jump): their ground is read at once. The regular
	# refresh reads ahead in the background and only waits under something standing there.
	geometry.sync_collisions(points, not extra.is_empty(), standing)


func ground_at(x: float, z: float) -> Vector3:
	## the highest solid surface at x, z (collision must be loaded there); INF if there is none
	var top := Vector3(x, surface_height(Vector2(x, z)) + 120.0, z)
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(top, top - Vector3(0, 400, 0)))
	return hit.position if hit else Vector3.INF


func surface_of(collider: Object, face: int) -> String:
	## what a ground tile is made of at the face a ray hit ("asphalt", "grass", ...); "" for anything that
	## is not a ground tile (a rock, a tree, a prop) or when the table has not been baked
	if face < 0 or collider == null or collider.get_parent() != geometry:
		return ""
	if _ground_names.is_empty():
		if not ResourceLoader.exists(GROUND_SURFACES):
			return ""
		var table: Resource = load(GROUND_SURFACES)
		_ground_names = table.get_meta("surfaces")
		_ground_faces = table.get_meta("faces")
	for key: String in geometry.bodies:
		if geometry.bodies[key] == collider:
			var faces: PackedByteArray = _ground_faces.get(key, PackedByteArray())
			return _ground_names[faces[face]] if face < faces.size() else ""
	return ""


func ground_weather() -> Vector2:
	## how wet (x) and how deep in settled snow (y) the ground is, 0..1
	return Vector2(climate.wet, climate.snow)


func water_depth(p: Vector3) -> float:
	## how far below the water surface p is (0 when dry or above the water)
	var w := tides.at(Vector2(p.x, p.z))
	return maxf(0.0, float(w.height) - p.y) if not w.is_empty() else 0.0


func weather_name() -> String:
	return ("Auto - " if weather_pick < 0 else "") + String(RegionalClimate.NAMES[climate.weather])


func next_weather() -> void:
	weather_pick += 1
	if weather_pick >= RegionalClimate.NAMES.size():
		weather_pick = -1
	select_weather(weather_pick)


func _unhandled_input(event: InputEvent) -> void:
	if game_camera == null:
		super._unhandled_input(event)
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_N: switch_time()
			KEY_K: next_weather()
			_: return
		get_viewport().set_input_as_handled()
