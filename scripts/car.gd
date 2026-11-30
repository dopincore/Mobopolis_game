extends VehicleBody3D
## A drivable car with an opening driver's door, an interior the driver sits in, and crash damage.
## Models: Cartoon Vehicles Pack by Divinux (CC0), prepared in Blender (see source/cars).
##   Driving : W / S throttle and reverse, A / D steer, Space handbrake, E get out, B repair and reset
##   Damage  : hard hits dent the panels where they land and knock real parts off (bonnet, boot lid,
##             bumpers, doors); the car smokes, burns, and finally the engine dies.
##   Handling: quick steering for weaving through traffic, with body roll and nose dive. Braking hard at
##             speed locks the wheels and the car slides; steer while it slides and the tail swings out.
##             The handbrake breaks the rear loose for drifting. Sliding tyres smoke and leave black marks.
##   Tyres   : a bullet makes a slow puncture, a hard knock at a wheel (or a second bullet) bursts it.
##             A flat sinks onto its rim, grips badly and drags at its own corner, so the car slews and
##             shakes; a blowout at speed kicks the car sideways. Above ~30 km/h the rim throws sparks,
##             and it scores a pale line into the ground.
##   Doors   : both front doors open; the passenger seat is usable (set_door / door_spot / seat take a
##             side: 1 = driver, -1 = passenger).
##   Glass   : every pane is its own piece. A bullet stars it (cracks, bullet hole), a second one or a
##             hard knock nearby shatters it into shards that fall and bounce; an explosion takes them all.
##   Fuel    : the tank sits under the boot floor behind the rear axle (filler cap on the left rear
##             wing). A bullet in the tank sets it alight and the car blows up a moment later.
##   Sound   : (tools/make_car_sounds.py) the starter when someone takes the wheel, the engine pitched to
##             its revs through a 5-speed automatic (it changes up early when cruising, late when pushed,
##             with a clunk and a dip in the revs), tyres screaming when they slide, the pads squealing as
##             the car pulls up, the handbrake ratchet, and each door opening and slamming. Crashes
##             sound where they land (a knock below ~32 km/h, crumpling metal above), and so do
##             windows starring or shattering, tyres bursting, and the tank exploding.

@export var model_name := "sedan"
@export var paint := Color(0.75, 0.08, 0.07)
@export var taxi := false
const ENGINE := 2100.0
const TOP_SPEED := 62.5               # m/s = 222 km/h
const MAX_STEER := 0.55
const DEBRIS := ["debris-plate-small-a", "debris-plate-small-b", "debris-bolt", "debris-nut"]
const PANELS := ["Body", "Hood", "Trunk", "DoorFL", "DoorFR", "DoorRL", "DoorRR", "DoorL", "DoorR", "BumperFront", "BumperBack", "BumperRear"]
# sound: name -> [volume (dB), unit size (how far it carries, m)]
const SOUNDS := {
	"engine_low": [-4.0, 6.0], "engine_high": [-6.0, 7.0], "skid": [-4.0, 10.0], "brake": [-16.0, 4.0],
	"start": [-4.0, 5.0], "shift": [-12.0, 2.0], "handbrake": [-10.0, 2.0], "door_open": [-8.0, 3.0], "door_close": [-1.0, 6.0],
	"crash_light": [-3.0, 8.0], "crash_heavy": [0.0, 14.0], "glass": [-5.0, 6.0], "glass_crack": [-10.0, 4.0], "tyre_burst": [-2.0, 10.0],
	"explosion": [4.0, 30.0],
}
const AT_POINT := ["crash_light", "crash_heavy", "glass", "glass_crack", "tyre_burst", "explosion"]   # played where they happen
const HEAVY_CRASH := 9.0              # m/s closing speed (~32 km/h) above which a knock becomes a crash
const LOW_RPM := 1020.0               # the revs each engine loop was made at (tools/make_car_sounds.py)
const HIGH_RPM := 3600.0
const IDLE_RPM := 850.0
const RED_RPM := 6400.0
const GEAR_TOP := [13.0, 24.0, 36.0, 49.0, 63.0]   # m/s at the redline in each gear
const AI_QUIET := -6.0                # traffic cars sit back in the mix (dB)
const LOOSE_PARTS := ["Hood", "Trunk", "BumperFront", "BumperBack", "BumperRear", "DoorFR", "DoorRL", "DoorRR", "DoorR"]

var driver: Node3D
var health := 100.0
var visual: Node3D
var door: Node3D                # the driver's door
var doors := {}                 # side (1 driver, -1 passenger) -> front door node
var _door_rest := {}            # side -> closed rotation
var _hinge := {}                # side -> hinge position in the model
var glass := []                 # [{node, state (0 whole, 1 cracked, 2 gone), area, normal, decals}]
var _crack_mat: StandardMaterial3D
var _shards := []
static var _crack_tex: ImageTexture
var seat_node: Node3D
var _panels := []               # [{node, orig: [PackedVector3Array], work: [arrays]}]
var _detached := []             # [{node, parent, xform, body}]
var _prev_vel := Vector3.ZERO
var _hit_cooldown := 0.0
var _loose := []                # small debris, oldest first
var _steer := 0.0
var _home := Transform3D()
var fall_limit := -1.0             # below this height the car is lost (the island level: off the edge)
var sunk := false                  # set by the level when the car is under water
var _door_closed := 0.0
var _seat_local := Vector3.ZERO      # driver's origin in car space
var _hub: Node3D                    # steering wheel
var _hub_rot := 0.0
var _tail: StandardMaterial3D       # brake lights
var coasting := false               # the driver jumped out: roll on until it stops
var smoke: CPUParticles3D
var fire: CPUParticles3D
var _soot: StandardMaterial3D
var wheels := []                    # [{w, tyre, base, radius, slip, side, front, pressure, target, burst, area}]
var tank: Area3D
var exploded := false
var _fuse := -1.0                   # seconds until a burning tank goes up
var _tank_fire: CPUParticles3D
var _paint_mat: StandardMaterial3D
var _grip_front := 1.0
var _grip_rear := 1.0
var _last_fwd := 0.0
var _roll := 0.0
var _pitch := 0.0
var _clock := 0.0
var _marks := []                    # skid and scrape marks on the ground, oldest first
var _mark_mesh: PlaneMesh
var _mark_mats := {}
var _no_glass: StandardMaterial3D
var _glassless := []                # [[mesh instance, surface]] windows blown out by the explosion
var ai := false                     # driven by traffic.gd instead of the keyboard
var ai_throttle := 0.0
var ai_steer := 0.0
var ai_brake := 0.0                 # 0..1, a smooth brake that never locks the wheels
var occupant: Node3D                # the bystander at the wheel of a traffic car
signal evicted
var sliding := false                # any tyre skidding right now (for the HUD and tests)
var gear := 1                       # 0 reverse, 1..5 (for the speedo)
var rpm := IDLE_RPM
var engine_on := false
var _start_wait := 0.0              # the starter is still turning
var _since_shift := 0.0
var _cut := 0.0                     # the throttle lifts for a moment while it changes up
var _load := 0.0                    # how hard the engine is working, 0..1
var _engine_amt := 0.0
var _skid_amt := 0.0
var _squeal_amt := 0.0
var _was_handbrake := false
var _snd := {}                      # name -> AudioStreamPlayer3D
var _snd_next := {}                 # name -> earliest _clock it may sound again (an explosion breaks everything at once)


func _ready() -> void:
	add_to_group("car")
	_home = global_transform
	mass = 950.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, -0.05, 0)       # low, so it corners hard without rolling over
	angular_damp = 0.4
	contact_monitor = true
	max_contacts_reported = 8
	visual = (load("res://assets/cars/%s.glb" % model_name) as PackedScene).instantiate()
	visual.name = "Visual"
	add_child(visual)
	# one paint job per car
	var paint_mat: StandardMaterial3D = null
	for mi in visual.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var m: Material = mi.mesh.surface_get_material(s)
			if m != null and m.resource_name == "Paint":
				if paint_mat == null:
					paint_mat = m.duplicate()
					paint_mat.albedo_color = paint
					_paint_mat = paint_mat
				mi.set_surface_override_material(s, paint_mat)
	# brake lights get their own material so each car can light its own
	for mi in visual.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var m: Material = mi.mesh.surface_get_material(s)
			if m != null and m.resource_name == "TailLight":
				if _tail == null:
					_tail = m.duplicate()
				mi.set_surface_override_material(s, _tail)
	if taxi:
		var sign := MeshInstance3D.new()
		var sb := BoxMesh.new()
		sb.size = Vector3(0.46, 0.16, 0.16)
		sign.mesh = sb
		var sm := StandardMaterial3D.new()
		sm.albedo_color = Color(1.0, 0.9, 0.3)
		sm.emission_enabled = true
		sm.emission = Color(1.0, 0.8, 0.2)
		sm.emission_energy_multiplier = 0.8
		sign.material_override = sm
		var roof: MeshInstance3D = visual.get_node("Body")
		sign.position = Vector3(0, roof.position.y + roof.get_aabb().end.y + 0.08, roof.position.z + roof.get_aabb().get_center().z - 0.1)
		add_child(sign)
		for face in [1.0, -1.0]:
			var label := Label3D.new()
			label.text = "TAXI"
			label.font_size = 40
			label.pixel_size = 0.0035
			label.modulate = Color(0.1, 0.1, 0.1)
			label.position = Vector3(0, 0, face * 0.083)
			label.rotation.y = 0.0 if face > 0 else PI
			sign.add_child(label)
	# wheels: suspension + a treaded tyre on an alloy rim (assets/cars/wheel.glb), sized to the car
	var wheel_scene: PackedScene = load("res://assets/cars/wheel.glb")
	for n in visual.find_children("Wheel*", "MeshInstance3D", true, false):
		var size: Vector3 = n.get_aabb().size
		var radius := size.y * 0.5
		var w := VehicleWheel3D.new()
		w.wheel_radius = radius
		w.wheel_rest_length = 0.16
		w.suspension_travel = 0.16
		w.suspension_stiffness = 42.0
		w.suspension_max_force = 9500.0
		w.damping_compression = 2.0
		w.damping_relaxation = 3.0
		w.wheel_roll_influence = 0.0
		w.use_as_steering = String(n.name).begins_with("WheelF")
		w.use_as_traction = true
		w.wheel_friction_slip = 3.4                   # the rear holds as well as the front: it does not step out by itself
		w.position = n.position + Vector3(0, 0.06, 0)      # must be set before it joins the car
		add_child(w)
		var side := 1.0 if n.position.x > 0.0 else -1.0
		var model: Node3D = wheel_scene.instantiate()
		model.rotation.y = 0.0 if side > 0.0 else PI        # the rim's face points outwards
		w.add_child(model)
		var tyre: Node3D = model.find_child("Tyre", true, false)
		var base := Vector3(size.x / 0.636, radius, radius)
		tyre.scale = base
		(model.find_child("Rim", true, false) as Node3D).scale = base
		n.queue_free()
		# bullets find the tyre through this (the suspension itself has no collider)
		var area := Area3D.new()
		area.collision_layer = 8
		area.collision_mask = 0
		area.monitoring = false
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = radius
		cyl.height = size.x + 0.06
		cs.shape = cyl
		cs.rotation.z = PI / 2
		area.add_child(cs)
		w.add_child(area)
		area.set_meta("car", self)
		area.set_meta("wheel", wheels.size())
		var tsmoke := _particles(Color(0.85, 0.85, 0.85, 0.35), 0.9, 1.2)
		tsmoke.amount = 14
		tsmoke.local_coords = false
		var sparks := _spark_emitter()
		wheels.append({ "w": w, "tyre": tyre, "base": base, "radius": radius, "slip": w.wheel_friction_slip, "side": side,
			"front": w.use_as_steering, "pressure": 1.0, "target": 1.0, "burst": false, "width": size.x,
			"smoke": tsmoke, "sparks": sparks, "last": Vector3.ZERO, "marking": false })
	door = visual.get_node_or_null("DoorFL")
	if door == null:
		door = visual.get_node("DoorL")
	_door_closed = door.rotation.y
	var other: Node3D = visual.get_node_or_null("DoorFR")
	if other == null:
		other = visual.get_node_or_null("DoorR")
	doors = { 1: door, -1: other }
	_door_rest = { 1: door.rotation.y, -1: other.rotation.y if other != null else 0.0 }
	_hinge = { 1: door.position, -1: other.position if other != null else door.position * Vector3(-1, 1, 1) }
	seat_node = visual.get_node("SeatL")
	_fit_seat()
	var seat_r: Node3D = visual.get_node_or_null("SeatR")
	if seat_r != null:
		seat_r.position.z = seat_node.position.z
	_setup_glass()
	# collision: a low box for the chassis and a narrower one for the cabin
	var body: MeshInstance3D = visual.get_node("Body")
	var box_aabb := body.get_aabb()
	var lo := body.position + box_aabb.position
	var size := box_aabb.size
	for part in [[Vector3(size.x, 0.62, size.z), Vector3(lo.x + size.x * 0.5, 0.66, lo.z + size.z * 0.5)],
			[Vector3(size.x * 0.86, size.y - 0.75, size.z * 0.5), Vector3(lo.x + size.x * 0.5, 0.97 + (size.y - 0.75) * 0.5 - 0.2, lo.z + size.z * 0.44)]]:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = part[0]
		shape.shape = box
		shape.position = part[1]
		add_child(shape)
	# keep the panels editable so crashes can push their vertices in
	_soot = StandardMaterial3D.new()
	_soot.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_soot.albedo_color = Color(0.05, 0.04, 0.04, 0.0)
	for pname in PANELS:
		var mi: MeshInstance3D = visual.get_node_or_null(pname)
		if mi == null:
			continue
		var entry := { "node": mi, "orig": [], "work": [], "mats": [] }
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			entry.orig.append((arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate())
			entry.work.append(arr)
			entry.mats.append(mi.mesh.surface_get_material(s))
		_panels.append(entry)
		_rebuild(entry)
		mi.material_overlay = _soot
	# fuel tank: under the boot floor, just behind the rear axle; filler cap on the left rear wing
	var rear_z := 99.0
	var wheel_r := 0.33
	for wd in wheels:
		rear_z = minf(rear_z, (wd.w as Node3D).position.z)
		wheel_r = wd.radius
	var tank_z := maxf(rear_z - wheel_r - 0.24, lo.z + 0.26)
	tank = Area3D.new()
	tank.collision_layer = 8
	tank.collision_mask = 0
	tank.monitoring = false
	var tshape := CollisionShape3D.new()
	var tbox := BoxShape3D.new()
	tbox.size = Vector3(size.x + 0.08, 0.34, 0.42)
	tshape.shape = tbox
	tank.add_child(tshape)
	tank.position = Vector3(lo.x + size.x * 0.5, 0.56, tank_z)
	tank.set_meta("car", self)
	tank.set_meta("tank", true)
	add_child(tank)
	var cap := MeshInstance3D.new()
	var capm := CylinderMesh.new()
	capm.top_radius = 0.062
	capm.bottom_radius = 0.062
	capm.height = 0.012
	capm.radial_segments = 16
	cap.mesh = capm
	var cap_mat := StandardMaterial3D.new()
	cap_mat.albedo_color = Color(0.06, 0.06, 0.07)
	cap_mat.metallic = 0.6
	cap_mat.roughness = 0.35
	cap.material_override = cap_mat
	cap.rotation.z = PI / 2
	cap.position = Vector3(lo.x + size.x - 0.012, 0.80, tank_z + 0.05)
	add_child(cap)
	_tank_fire = _particles(Color(1.0, 0.55, 0.1, 0.9), 0.5, 2.2)
	_tank_fire.position = Vector3(lo.x + size.x * 0.5, 0.5, tank_z - 0.1)
	smoke = _particles(Color(0.25, 0.25, 0.27, 0.7), 1.6, 1.8)
	fire = _particles(Color(1.0, 0.5, 0.1, 0.9), 0.6, 2.6)
	_setup_sound(Vector3(lo.x + size.x * 0.5, 0.7, lo.z + size.z * 0.82))


func _setup_sound(engine_at: Vector3) -> void:
	## one player per sound: the engine and starter under the bonnet, the tyres and brakes at the
	## wheels' height, the gearbox and handbrake in the middle, a pair of door sounds at each front door
	for sname in SOUNDS:
		var at := engine_at if sname in ["engine_low", "engine_high", "start"] else Vector3(0, 0.5, 0)
		if sname.begins_with("door") or sname in AT_POINT:
			continue
		_snd[sname] = _sound_player(sname, at)
	for side in doors:
		var at: Vector3 = visual.transform * (_hinge[side] as Vector3) + Vector3(0.0, 0.0, -0.5)
		_snd["door_open%d" % side] = _sound_player("door_open", at)
		_snd["door_close%d" % side] = _sound_player("door_close", at)


func _sound_player(sname: String, at: Vector3) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = load("res://assets/sounds/car/%s.wav" % sname)
	p.unit_size = SOUNDS[sname][1] as float
	p.max_distance = maxf(140.0, p.unit_size * 12.0)     # an explosion carries across the block
	p.position = at
	add_child(p)
	return p


func _play(key: String, sname := "") -> void:
	## a one-shot, a touch different each time
	var p: AudioStreamPlayer3D = _snd.get(key)
	if p == null:
		return
	p.volume_db = SOUNDS[sname if sname != "" else key][0] as float
	p.pitch_scale = randf_range(0.95, 1.05)
	p.play()


func _sound_at(sname: String, at: Vector3, extra_db := 0.0) -> void:
	## a one-shot at the world point `at`, on its own player that frees itself when done; the same
	## sound twice within a moment plays once
	if not is_inside_tree() or _clock < (_snd_next.get(sname, -1.0) as float):
		return
	_snd_next[sname] = _clock + 0.08
	var p := _sound_player(sname, to_local(at))
	p.volume_db = (SOUNDS[sname][0] as float) + extra_db
	p.pitch_scale = randf_range(0.92, 1.08)
	p.finished.connect(p.queue_free)
	p.play()


func _loop(sname: String, amount: float, pitch: float, extra_db := 0.0) -> void:
	## a looping sound at `amount` (0..1, silent and stopped at 0) and `pitch`
	var p: AudioStreamPlayer3D = _snd[sname]
	if amount < 0.004:
		if p.playing:
			p.stop()
		return
	p.volume_db = linear_to_db(amount) + (SOUNDS[sname][0] as float) + extra_db
	p.pitch_scale = maxf(pitch, 0.05)
	if not p.playing:
		p.play(randf() * p.stream.get_length())      # cars nearby are not in step with each other


func _sounds(delta: float, throttle: float, fwd_speed: float, handbrake: bool) -> void:
	## Engine, gearbox, tyres and brakes, from what the car did this frame.
	var speed := linear_velocity.length()
	var want_on := (driver != null or ai) and not exploded and health > 0.0 and not sunk
	if want_on and not engine_on:
		engine_on = true
		rpm = IDLE_RPM
		gear = 1
		if not ai:                                   # someone just took the wheel and turned the key
			_play("start")
			_start_wait = 0.75
	elif not want_on:
		engine_on = false
		_start_wait = 0.0
	_start_wait = maxf(_start_wait - delta, 0.0)
	# the gearbox: a 5-speed automatic; changes up early when cruising, late when the foot is down
	var v := absf(fwd_speed)
	_since_shift += delta
	_cut = maxf(_cut - delta, 0.0)
	if engine_on:
		if fwd_speed < -0.5 and throttle < 0.0:
			gear = 0
		elif gear == 0 and fwd_speed > -0.3:
			gear = 1
		elif gear > 0:
			var push := clampf((throttle - 0.3) / 0.4, 0.0, 1.0)
			var up_at := lerpf(0.55, 0.92, push) if throttle > 0.0 else 0.9
			if _since_shift < 0.25:
				pass                                 # one change at a time (changing down keeps up with hard braking)
			elif gear < GEAR_TOP.size() and v > (GEAR_TOP[gear - 1] as float) * up_at and _since_shift > 0.6:
				gear += 1
				_since_shift = 0.0
				_cut = 0.18
				_play("shift")
			elif gear > 1 and v < (GEAR_TOP[gear - 2] as float) * lerpf(0.32, 0.5, push):
				gear -= 1
				_since_shift = 0.0
				_play("shift")
	# the revs follow the road speed in the current gear; pulling away, the clutch lets them run ahead
	var target := IDLE_RPM
	if gear == 0:
		target = IDLE_RPM + v / 9.0 * 3800.0
	else:
		target = v / (GEAR_TOP[gear - 1] as float) * RED_RPM
		if gear == 1 and throttle > 0.0:
			target = maxf(target, IDLE_RPM + throttle * 2400.0)
	if handbrake and throttle > 0.0:
		target = maxf(target, 4500.0 * throttle)     # revving against the handbrake
	if sliding and throttle > 0.0:
		target += 700.0                              # wheelspin
	if _cut > 0.0:
		target *= 0.82
	if _start_wait > 0.0:
		target = IDLE_RPM
	target = clampf(target, IDLE_RPM, RED_RPM + 200.0)
	rpm = lerpf(rpm, target, minf(1.0, delta * (9.0 if target > rpm else 6.0)))
	var pulling := throttle > 0.0 or gear == 0
	_load = lerpf(_load, absf(throttle) if (pulling and _cut <= 0.0) else 0.0, minf(1.0, delta * 8.0))
	_engine_amt = move_toward(_engine_amt, 1.0 if (engine_on and _start_wait <= 0.0) else 0.0, delta * (3.0 if engine_on else 1.4))
	var quiet := AI_QUIET if ai else 0.0
	var rough := 1.0 + (0.05 * sin(_clock * 31.0) if health < 40.0 else 0.0)     # a hurt engine stumbles
	var x := smoothstep(1900.0, 3600.0, rpm)
	_loop("engine_low", _engine_amt * (1.0 - x) * (0.6 + 0.4 * _load), rpm / LOW_RPM * rough, quiet)
	_loop("engine_high", _engine_amt * x * (0.55 + 0.45 * _load), rpm / HIGH_RPM * rough, quiet)
	# tyres: a scream while they slide
	var skid_want := clampf(speed / 14.0, 0.35, 1.0) if (sliding and speed > 4.0) else 0.0
	_skid_amt = move_toward(_skid_amt, skid_want, delta * (8.0 if skid_want > _skid_amt else 4.0))
	_loop("skid", _skid_amt, 0.85 + clampf(speed / 40.0, 0.0, 0.3), quiet)
	# brakes: the pads squeal as the car comes to a stop
	var squeal_want := 0.0
	if brake >= 20.0 and (driver != null or ai) and not sliding and speed > 0.4:
		squeal_want = clampf((8.0 - speed) / 4.0, 0.0, 1.0)
	_squeal_amt = move_toward(_squeal_amt, squeal_want, delta * (6.0 if squeal_want > _squeal_amt else 3.0))
	_loop("brake", _squeal_amt, 0.95 + speed / 40.0, quiet - (2.0 if ai else 0.0))
	if handbrake and not _was_handbrake and driver != null:
		_play("handbrake")
	_was_handbrake = handbrake


func _fit_seat() -> void:
	## Work out where the driver sits from the seat's own shape, then adjust the car to the driver the
	## way a real one is adjusted: slide the seat until the wheel is in reach, and set the wheel height.
	## The seated pose has the hips 0.21 m above the character's origin and the hands 0.50 m above it
	## and 0.43 m ahead of the hips.
	var verts: PackedVector3Array = (seat_node as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var lo := Vector3.ONE * 99.0
	var hi := -Vector3.ONE * 99.0
	for v in verts:
		lo = lo.min(v)
		hi = hi.max(v)
	var cushion := -99.0
	for v in verts:                                   # top of the front part = the cushion
		if v.z > lo.z + (hi.z - lo.z) * 0.55:
			cushion = maxf(cushion, v.y)
	var back_face := -99.0
	for v in verts:                                   # frontmost point above the cushion = the backrest face
		if v.y > cushion + 0.25:
			back_face = maxf(back_face, v.z)
	var wheel: Node3D = visual.find_child("Torus", true, false)
	var hub: Node3D = wheel.get_parent()
	var wheel_at: Vector3 = visual.global_transform.affine_inverse() * wheel.global_position
	seat_node.position.z = wheel_at.z - 0.57 - back_face          # slide the seat
	var hips_z := seat_node.position.z + back_face + 0.14
	var origin_y := seat_node.position.y + cushion + 0.10 - 0.21
	hub.position.y += origin_y + 0.50 - wheel_at.y                # wheel height to the hands
	_seat_local = Vector3(seat_node.position.x, origin_y, hips_z)
	_hub = hub
	_hub_rot = hub.rotation.z


func _particles(color: Color, life: float, rise: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.amount = 28
	p.lifetime = life
	p.direction = Vector3.UP
	p.spread = 18.0
	p.gravity = Vector3(0, 1.0, 0)
	p.initial_velocity_min = rise * 0.6
	p.initial_velocity_max = rise
	p.scale_amount_min = 0.25
	p.scale_amount_max = 0.6
	var m := SphereMesh.new()
	m.radius = 0.5
	m.height = 1.0
	m.radial_segments = 6
	m.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.material = mat
	p.mesh = m
	p.position = Vector3(0, 1.0, 1.5)       # over the bonnet
	add_child(p)
	return p


func _rebuild(entry: Dictionary) -> void:
	var m := ArrayMesh.new()
	for s in entry.work.size():
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, entry.work[s])
		m.surface_set_material(s, entry.mats[s])
	entry.node.mesh = m


func speed_kmh() -> float:
	return linear_velocity.length() * 3.6


func _physics_process(delta: float) -> void:
	_hit_cooldown = maxf(_hit_cooldown - delta, 0.0)
	var throttle := 0.0
	var turn := 0.0
	var handbrake := false
	if ai:
		throttle = ai_throttle
		turn = ai_steer
	elif driver != null:
		throttle = Input.get_axis("move_back", "move_forward")
		turn = Input.get_axis("move_right", "move_left")
		handbrake = Input.is_action_pressed("jump")
	var fwd_speed := linear_velocity.dot(global_transform.basis.z)
	var power := ENGINE * clampf(health / 40.0, 0.0, 1.0)             # a wrecked engine pulls less, then nothing
	if exploded:
		power = 0.0
	if _fuse >= 0.0:
		_fuse -= delta
		if _fuse < 0.0:
			explode()
	# tyres: lose air, sink onto the rim, lose grip, drag, and pull the steering to their side
	var pull := 0.0
	var soft := 0.0
	for wd in wheels:
		if wd.pressure > wd.target:
			wd.pressure = maxf(wd.pressure - delta / (0.12 if wd.burst else 10.0), wd.target)   # a bullet hole: flat in 10 s
			_set_tyre(wd)
		var loss: float = 1.0 - wd.pressure
		soft += loss
		if wd.front:
			pull += wd.side * loss
	engine_force = 0.0
	brake = 0.0
	_clock += delta
	var speed := linear_velocity.length()
	var hard_brake := false
	if throttle > 0.0:
		if fwd_speed < -0.5: brake = 50.0
		else:
			# strong pull off the line, tapering to nothing at the top speed (~220 km/h)
			var x := clampf(fwd_speed / TOP_SPEED, 0.0, 1.0)
			engine_force = power * throttle * (0.82 + 0.18 * (1.0 - x)) * clampf((1.0 - x) * 30.0, 0.0, 1.0)
	elif throttle < 0.0:
		if fwd_speed > 0.5:
			brake = 50.0
			hard_brake = true
		else: engine_force = power * 0.6 * throttle * clampf(1.0 + fwd_speed / 9.0, 0.0, 1.0)
	else:
		brake = 4.0 if (driver != null or ai) else (7.0 if coasting else 35.0)   # parked cars stay put
		if coasting and linear_velocity.length() < 0.6:
			coasting = false
	if ai and ai_brake > 0.0:
		brake = maxf(brake, 30.0 * ai_brake)
	# --- grip: tyres hold until they are asked for too much, then they slide and hold less ---
	var side_slip := absf(linear_velocity.dot(global_transform.basis.x))
	var want_front := 1.0
	var want_rear := 1.0
	if hard_brake and speed > 10.0:                  # wheels lock: long slide, the tail goes light
		want_front = 0.9
		want_rear = 0.78
	if handbrake and speed > 3.0:                    # rear wheels locked: the back steps out
		want_rear = 0.26
	if absf(turn) > 0.5 and speed > 15.0 and throttle <= 0.0:
		want_rear *= 0.8                             # lifting off mid-corner unloads the rear
	if side_slip > 3.5 and speed > 6.0:
		want_rear *= 0.88                            # already sideways: sliding rubber grips less
	_grip_front = move_toward(_grip_front, want_front, (4.0 if want_front < _grip_front else 1.6) * delta)
	_grip_rear = move_toward(_grip_rear, want_rear, (5.0 if want_rear < _grip_rear else 1.4) * delta)
	sliding = false
	var shake := 0.0
	var up := global_transform.basis.y
	for wd in wheels:
		var w: VehicleWheel3D = wd.w
		var p: float = wd.pressure
		w.wheel_friction_slip = wd.slip * (_grip_front if wd.front else _grip_rear) * lerpf(0.3 if wd.burst else 0.45, 1.0, p)
		if handbrake:
			w.brake = 0.0 if wd.front else 70.0      # the handbrake works on the rear wheels only
		# a soft or shredded tyre drags at its own corner, which slews the whole car round
		var loss: float = 1.0 - p
		var touching: bool = w.is_in_contact()
		if loss > 0.0 and touching:
			var arm := w.global_position - global_position
			arm.y = 0.0
			apply_force(-linear_velocity * (300.0 if wd.burst else 170.0) * loss, arm)
			if wd.burst:
				shake += (1.4 if wd.front else 0.7) * clampf(speed / 14.0, 0.0, 1.0)
		# marks, smoke, sparks
		var ground := w.global_position - up * w.wheel_radius
		var at_wheel := linear_velocity + angular_velocity.cross(w.global_position - global_position)
		# a real slide: the tyre going sideways, braking hard from above 80 km/h, or the handbrake.
		# (a wheel lifting light in a corner reads low skidinfo too, but it is not sliding)
		var lat_slip := absf(at_wheel.dot(global_transform.basis.x))
		var skid: bool = touching and speed > 3.5 and p > 0.5 and (lat_slip > 4.0
			or (hard_brake and speed > 22.0) or (handbrake and not wd.front) or (w.get_skidinfo() < 0.2 and lat_slip > 2.0))
		var scrape: bool = touching and p < 0.15 and speed > 1.0
		sliding = sliding or skid
		(wd.smoke as CPUParticles3D).global_position = ground
		(wd.smoke as CPUParticles3D).emitting = skid and speed > 5.0
		(wd.sparks as CPUParticles3D).global_position = ground
		(wd.sparks as CPUParticles3D).emitting = scrape and speed > 8.0
		(wd.sparks as CPUParticles3D).direction = (-linear_velocity.normalized() + Vector3(0, 0.5, 0)) if speed > 1.0 else Vector3.UP
		if skid or scrape:
			if wd.marking and (wd.last as Vector3).distance_to(ground) > 0.55:
				_mark(wd.last, ground, (wd.width * 0.8) if skid else 0.05, "skid" if skid else "scrape")
				wd.last = ground
			elif not wd.marking:
				wd.marking = true
				wd.last = ground
		else:
			wd.marking = false
	# quick, direct steering for weaving; less lock as the speed rises
	_steer = move_toward(_steer, turn * MAX_STEER / (1.0 + absf(fwd_speed) * 0.085), 3.4 * delta)
	steering = _steer + pull * 0.02 * clampf(absf(fwd_speed) / 6.0, 0.0, 1.0) + sin(_clock * 17.0) * 0.022 * shake
	_hub.rotation.z = _hub_rot - _steer * 2.6                      # the wheel in the cabin turns too
	# the body leans out of corners and dips its nose under braking
	var lat_acc := angular_velocity.dot(up) * fwd_speed
	var long_acc := (fwd_speed - _last_fwd) / maxf(delta, 0.001)
	_last_fwd = fwd_speed
	_roll = lerpf(_roll, clampf(lat_acc * 0.0075, -0.085, 0.085) + sin(_clock * 13.0) * 0.022 * shake, 6.0 * delta)
	_pitch = lerpf(_pitch, clampf(-long_acc * 0.006, -0.035, 0.06), 5.0 * delta)
	visual.rotation.z = _roll
	visual.rotation.x = _pitch
	if _tail != null and not exploded:
		_tail.emission_energy_multiplier = 4.0 if ((brake > 10.0 or handbrake) and (driver != null or ai)) else 1.0
	_sounds(delta, throttle, fwd_speed, handbrake)


func _spark_emitter() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.local_coords = false
	p.amount = 60
	p.lifetime = 0.5
	p.spread = 28.0
	p.gravity = Vector3(0, -9.0, 0)
	p.initial_velocity_min = 4.0
	p.initial_velocity_max = 10.0
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.2
	var m := BoxMesh.new()
	m.size = Vector3(0.045, 0.045, 0.26)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.8, 0.3)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.6, 0.15)
	mat.emission_energy_multiplier = 3.0
	m.material = mat
	p.mesh = m
	p.particle_flag_align_y = true
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.95, 0.6))
	ramp.set_color(1, Color(1.0, 0.3, 0.05, 0.0))
	p.color_ramp = ramp
	add_child(p)
	return p


func _mark(a: Vector3, b: Vector3, width: float, kind: String) -> void:
	## one strip of rubber (or one scratch from a bare rim) left lying on the ground
	if _mark_mesh == null:
		_mark_mesh = PlaneMesh.new()
		_mark_mesh.size = Vector2.ONE
		for k in [["skid", Color(0.03, 0.03, 0.03, 0.72)], ["scrape", Color(0.82, 0.8, 0.74, 0.85)]]:
			var mat := StandardMaterial3D.new()
			mat.albedo_color = k[1]
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_mark_mats[k[0]] = mat
	var along := b - a
	var length := along.length()
	if length < 0.01 or length > 3.0:
		return
	var z := along / length
	var x := Vector3.UP.cross(z).normalized()
	var mi := MeshInstance3D.new()
	mi.mesh = _mark_mesh
	mi.material_override = _mark_mats[kind]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_parent().add_child(mi)
	mi.global_transform = Transform3D(Basis(x * width, x.cross(z).normalized() * -1.0, z * (length + 0.04)), (a + b) * 0.5 + Vector3(0, 0.04 if kind == "skid" else 0.045, 0))
	_marks.append(mi)
	while _marks.size() > 700:
		var old: Node = _marks.pop_front()
		if is_instance_valid(old):
			old.queue_free()


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var before := _prev_vel
	_prev_vel = state.linear_velocity
	if before.length() < 2.5:
		return
	var smashed := false
	for i in state.get_contact_count():
		var n := state.get_contact_local_normal(i)
		if n.y > 0.7:
			continue                                   # that is the ground
		var other := state.get_contact_collider_object(i)
		var at := state.get_contact_local_position(i)
		var into := before.dot(-n)                     # how fast we were closing on it
		if into < 2.0:
			continue
		if other != null and other.has_method("smash"):
			if other.broken:
				continue                               # already-broken wreckage does no harm
			if before.length() > other.break_speed:
				other.smash.call_deferred(before, at)
				_pass_through.call_deferred(other)
				state.linear_velocity = before * 0.85  # plough through
				if not smashed:
					_impact.call_deferred(at, -n, into * 0.3)
				smashed = true
				continue
		if smashed:
			continue
		if _hit_cooldown <= 0.0 and into > 3.0 and not (other is RigidBody3D and other.mass < 200.0 and not other.freeze):
			_hit_cooldown = 0.25
			if OS.is_debug_build() and OS.has_environment("CAR_DEBUG"):
				print("IMPACT ", name, " by ", other.name if other != null else "?", " ", other.get_class() if other != null else "", " at ", at.snapped(Vector3.ONE * 0.1), " into ", snappedf(into, 0.1), " n ", n.snapped(Vector3.ONE * 0.01))
			_impact.call_deferred(at, -n, into)
			return


func _pass_through(other: Node) -> void:
	## let a freshly broken prop fall away instead of wedging under the bumper
	if not is_instance_valid(other) or not (other is PhysicsBody3D):
		return
	add_collision_exception_with(other)
	await get_tree().create_timer(1.2).timeout
	if is_instance_valid(other):
		remove_collision_exception_with(other)


func _impact(at: Vector3, into_dir: Vector3, strength: float) -> void:
	## A hit at world point `at`, travelling along `into_dir`, at `strength` m/s.
	health = maxf(health - strength * 2.2, 0.0)
	# 0) the sound: a knock for a bump, metal folding for a real crash, louder the harder it hit
	if strength > HEAVY_CRASH:
		_sound_at("crash_heavy", at, linear_to_db(clampf(strength / 20.0, 0.45, 1.0)))
	else:
		_sound_at("crash_light", at, linear_to_db(clampf(strength / HEAVY_CRASH, 0.25, 1.0)))
	# 1) dent: push the nearby vertices of every panel inwards
	var radius := 0.75
	var depth := clampf(strength * 0.03, 0.04, 0.3)
	for entry in _panels:
		var mi: MeshInstance3D = entry.node
		if not mi.is_inside_tree() or _is_detached(mi):
			continue
		var inv := mi.global_transform.affine_inverse()
		var p := inv * at
		var d := (inv.basis * into_dir).normalized()
		var touched := false
		for s in entry.work.size():
			var verts: PackedVector3Array = entry.work[s][Mesh.ARRAY_VERTEX]
			for i in verts.size():
				var dist := verts[i].distance_to(p)
				if dist < radius:
					var moved := verts[i] + d * depth * pow(1.0 - dist / radius, 2.0)
					if moved.distance_to(entry.orig[s][i]) < 0.38:       # panels crumple, they do not turn inside out
						verts[i] = moved
						touched = true
			entry.work[s][Mesh.ARRAY_VERTEX] = verts
		if touched:
			_rebuild(entry)
	# 2) small bits fly off, and on a hard hit the nearest loose panel comes away whole
	for i in clampi(int(strength * 0.4), 1, 4):
		_throw(DEBRIS[randi() % DEBRIS.size()], at, into_dir)
	if strength > 14.0:                                  # a hard knock (~50 km/h) right at a wheel bursts the tyre
		for i in wheels.size():
			if (wheels[i].w as Node3D).global_position.distance_to(at) < 0.7:
				burst_tyre(i)
				break
	for gi in glass.size():                              # glass near the blow stars or shatters
		var pane: Dictionary = glass[gi]
		if pane.state < 2 and (pane.node as Node3D).is_inside_tree() and _pane_centre(pane).distance_to(at) < (1.7 if strength < 12.0 else 2.6):
			if strength > 8.5:
				break_glass(gi, at, into_dir, 2)
			elif strength > 4.5:
				break_glass(gi, _pane_centre(pane), into_dir, 1)
	if strength > 6.5:
		var best: Node3D = null
		var best_d := 1.5
		for pname in LOOSE_PARTS:
			var part: Node3D = visual.get_node_or_null(pname)
			if part == null or _is_detached(part) or not (part is MeshInstance3D):
				continue
			var centre: Vector3 = part.global_transform * (part as MeshInstance3D).get_aabb().get_center()
			var dd := centre.distance_to(at)
			if dd < best_d:
				best = part
				best_d = dd
		if best != null:
			_detach(best, into_dir)
	_show_wear()


func _is_detached(node: Node) -> bool:
	for d in _detached:
		if d.node == node:
			return true
	return false


func _detach(part: MeshInstance3D, into_dir: Vector3) -> void:
	## the real panel leaves the car and becomes a loose physics object
	var xf := part.global_transform
	var record := { "node": part, "parent": part.get_parent(), "xform": part.transform }
	var body := RigidBody3D.new()
	body.mass = 14.0
	var aabb := part.get_aabb()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = aabb.size.max(Vector3.ONE * 0.08)
	shape.shape = box
	shape.position = aabb.get_center()
	body.add_child(shape)
	body.add_collision_exception_with(self)
	get_parent().add_child(body)
	body.global_transform = xf
	part.get_parent().remove_child(part)
	body.add_child(part)
	part.transform = Transform3D.IDENTITY
	body.linear_velocity = linear_velocity * 0.6 - into_dir * randf_range(1.0, 2.5) + Vector3(randf_range(-1.5, 1.5), randf_range(2.5, 5.0), randf_range(-1.5, 1.5))
	body.angular_velocity = Vector3(randf_range(-5, 5), randf_range(-5, 5), randf_range(-5, 5))
	record["body"] = body
	_detached.append(record)


func _throw(part: String, at: Vector3, into_dir: Vector3) -> void:
	var b := RigidBody3D.new()
	b.mass = 2.0
	var mesh: Node3D = (load("res://assets/cars/%s.glb" % part) as PackedScene).instantiate()
	b.add_child(mesh)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.2, 0.08, 0.2)
	shape.shape = box
	b.add_child(shape)
	b.add_collision_exception_with(self)
	get_parent().add_child(b)
	b.global_position = at - into_dir * 0.4 + Vector3(0, 0.3, 0)
	b.linear_velocity = linear_velocity * 0.5 - into_dir * randf_range(1.0, 3.0) + Vector3(randf_range(-3, 3), randf_range(2, 5), randf_range(-3, 3))
	b.angular_velocity = Vector3(randf_range(-9, 9), randf_range(-9, 9), randf_range(-9, 9))
	_loose.append(b)
	while _loose.size() > 40:
		var old: Node = _loose.pop_front()
		if is_instance_valid(old):
			old.queue_free()


func _set_tyre(wd: Dictionary) -> void:
	var p: float = wd.pressure
	var squash := lerpf(0.66 if wd.burst else 0.74, 1.0, p)
	(wd.w as VehicleWheel3D).wheel_radius = wd.radius * squash
	(wd.w as VehicleWheel3D).wheel_friction_slip = wd.slip * lerpf(0.3 if wd.burst else 0.45, 1.0, p)
	(wd.tyre as Node3D).scale = (wd.base as Vector3) * Vector3(lerpf(1.14, 1.0, p), squash, squash)


func puncture_tyre(i: int) -> void:
	## a hole: the air leaks out over about ten seconds
	if wheels[i].target > 0.0:
		wheels[i].target = 0.0
		_puff((wheels[i].w as Node3D).global_position, Color(0.8, 0.8, 0.8, 0.5), 8, 0.25)


func burst_tyre(i: int) -> void:
	## a blowout: flat at once, rubber flies, the car lurches
	var wd: Dictionary = wheels[i]
	if wd.burst:
		return
	wd.burst = true
	wd.target = 0.0
	var at: Vector3 = (wd.w as Node3D).global_position
	_sound_at("tyre_burst", at)
	_puff(at, Color(0.15, 0.15, 0.16, 0.8), 22, 0.5)
	for k in 4:
		var b := RigidBody3D.new()
		b.mass = 0.6
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.05, randf_range(0.1, 0.22), 0.03)
		mi.mesh = bm
		var rm := StandardMaterial3D.new()
		rm.albedo_color = Color(0.03, 0.03, 0.035)
		rm.roughness = 0.9
		mi.material_override = rm
		b.add_child(mi)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = bm.size
		shape.shape = box
		b.add_child(shape)
		b.add_collision_exception_with(self)
		get_parent().add_child(b)
		b.global_position = at + Vector3(0, 0.1, 0)
		b.linear_velocity = linear_velocity * 0.4 + global_transform.basis.x * wd.side * randf_range(1.5, 4.0) + Vector3(randf_range(-2, 2), randf_range(2, 5), randf_range(-2, 2))
		b.angular_velocity = Vector3(randf_range(-12, 12), randf_range(-12, 12), randf_range(-12, 12))
		_loose.append(b)
	# the corner drops and the car is kicked round towards the dead wheel - worse the faster it is going
	apply_impulse(Vector3(0, -mass * 0.5, 0), at - global_position)
	var fast := clampf(linear_velocity.length() / 20.0, 0.0, 1.3)
	apply_torque_impulse(global_transform.basis.y * wd.side * (1.0 if wd.front else -0.7) * mass * 1.1 * fast)
	apply_central_impulse(global_transform.basis.x * wd.side * mass * 0.8 * fast)


func bullet_hit(part: Area3D, at: Vector3, dir: Vector3) -> void:
	## called by the shooter when a bullet lands on a tyre or on the fuel tank
	if part.has_meta("glass"):
		break_glass(part.get_meta("glass"), at, dir, 1)
		return
	if part.has_meta("tank"):
		if not exploded and _fuse < 0.0:
			_fuse = 0.9                               # fuel catches, then the tank goes
			_tank_fire.emitting = true
			_puff(at, Color(1.0, 0.6, 0.15, 0.9), 14, 0.3)
	else:
		var i: int = part.get_meta("wheel")
		if wheels[i].target > 0.0:
			puncture_tyre(i)
		else:
			burst_tyre(i)                             # a second bullet finishes it
	apply_impulse(dir * 40.0, at - global_position)


func _puff(at: Vector3, color: Color, count: int, size: float) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = count
	p.lifetime = 0.9
	p.spread = 180.0
	p.gravity = Vector3(0, 1.5, 0)
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 3.5 + size * 6.0
	p.damping_min = 3.0
	p.damping_max = 5.0
	p.scale_amount_min = size * 0.6
	p.scale_amount_max = size * 1.6
	var m := SphereMesh.new()
	m.radius = 0.5
	m.height = 1.0
	m.radial_segments = 6
	m.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.material = mat
	p.mesh = m
	get_parent().add_child(p)
	p.global_position = at
	p.emitting = true
	get_tree().create_timer(2.5).timeout.connect(p.queue_free)


func explode() -> void:
	## The tank goes up: fireball, blast wave, panels and tyres blown off, a burnt-out wreck left behind.
	if exploded:
		return
	exploded = true
	_fuse = -1.0
	health = 0.0
	var centre := tank.global_position
	_sound_at("explosion", centre)
	# anyone in the car or near it is thrown
	var player := get_tree().get_first_node_in_group("player")
	if player != null and (driver == player or player.global_position.distance_to(centre) < 8.0):
		player.blast(centre, self)
	driver = null
	coasting = false
	# fireball, flash, smoke
	var ball := MeshInstance3D.new()
	var bm := SphereMesh.new()
	bm.radius = 0.5
	bm.height = 1.0
	ball.mesh = bm
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.albedo_color = Color(1.0, 0.75, 0.25, 0.95)
	ball.material_override = fm
	get_parent().add_child(ball)
	ball.global_position = centre + Vector3(0, 0.4, 0)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.7, 0.3)
	light.light_energy = 12.0
	light.omni_range = 18.0
	ball.add_child(light)
	var tw := ball.create_tween().set_parallel()
	tw.tween_property(ball, "scale", Vector3.ONE * 7.5, 0.45).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(fm, "albedo_color", Color(0.9, 0.25, 0.05, 0.0), 0.6)
	tw.tween_property(light, "light_energy", 0.0, 0.7)
	tw.chain().tween_callback(ball.queue_free)
	_puff(centre + Vector3(0, 0.8, 0), Color(1.0, 0.5, 0.1, 0.9), 40, 1.1)
	_puff(centre + Vector3(0, 1.4, 0), Color(0.08, 0.08, 0.08, 0.85), 40, 1.6)
	# the car itself: thrown up and spun, everything loose comes off, all four tyres go
	apply_central_impulse(Vector3(randf_range(-1, 1), 5.5, randf_range(-1, 1)) * mass)
	apply_torque_impulse(Vector3(randf_range(-1, 1), randf_range(-0.4, 0.4), randf_range(-1, 1)) * mass * 1.6)
	# every window shatters
	for gi in glass.size():
		break_glass(gi, (glass[gi].node as Node3D).global_position, ((glass[gi].node as Node3D).global_position - centre).normalized(), 2, 5)
	# every door and loose panel is blown off, the driver's door included
	for pname in LOOSE_PARTS + [String(door.name)]:
		var part: Node3D = visual.get_node_or_null(pname)
		if part != null and part is MeshInstance3D and not _is_detached(part):
			var away: Vector3 = (centre - part.global_transform * (part as MeshInstance3D).get_aabb().get_center()).normalized()
			_detach(part, away * 3.0)
	for i in wheels.size():
		burst_tyre(i)
	for k in 10:
		_throw(DEBRIS[randi() % DEBRIS.size()], centre + Vector3(0, 0.3, 0), Vector3(randf_range(-1, 1), -0.5, randf_range(-1, 1)).normalized())
	# people near the blast are thrown down; everyone further off runs
	for n in get_tree().get_nodes_in_group("npc"):
		var d: float = n.global_position.distance_to(centre)
		if d < 9.0:
			n.threat = centre
			n.knock((n.global_position - centre).normalized() * 7.0 * (1.2 - d / 9.0) + Vector3(0, 4.0, 0), d < 5.0)
	get_tree().call_group("npc", "alarm", centre, 2.0)
	get_tree().call_group("traffic", "alarm", centre, 2.0)
	# blast wave on everything around
	for body in get_tree().get_nodes_in_group("car") + get_parent().get_children():
		if body == self or not (body is RigidBody3D):
			continue
		var off: Vector3 = body.global_position - centre
		var dist := off.length()
		if dist > 11.0:
			continue
		var push := (off.normalized() + Vector3(0, 0.5, 0)) * (1.0 - dist / 11.0)
		if body.has_method("smash") and not body.broken:
			body.smash(push * 14.0, body.global_position)
		else:
			body.apply_central_impulse(push * minf(body.mass, 400.0) * 9.0)
	# a burnt-out shell
	_soot.albedo_color.a = 0.92
	if _paint_mat != null:
		_paint_mat.albedo_color = paint.darkened(0.8)
	if _tail != null:
		_tail.emission_energy_multiplier = 0.0
	smoke.emitting = true
	smoke.amount = 60
	fire.emitting = true
	_tank_fire.emitting = true
	get_tree().create_timer(14.0).timeout.connect(func() -> void:
		if exploded:
			fire.emitting = false
			_tank_fire.emitting = false)


func _show_wear() -> void:
	if exploded:
		return
	smoke.emitting = health < 60.0
	smoke.amount = 28 if health > 30.0 else 60
	fire.emitting = health < 18.0
	_soot.albedo_color.a = clampf((60.0 - health) / 60.0, 0.0, 1.0) * 0.75


func repair() -> void:
	## Straighten the panels, refit lost parts, pump up the tyres, and put the car back on its wheels.
	health = 100.0
	exploded = false
	_fuse = -1.0
	_tank_fire.emitting = false
	if _paint_mat != null:
		_paint_mat.albedo_color = paint
	for wd in wheels:
		wd.pressure = 1.0
		wd.target = 1.0
		wd.burst = false
		_set_tyre(wd)
	for d in _detached:
		var part: Node3D = d.node
		part.get_parent().remove_child(part)
		d.parent.add_child(part)
		part.transform = d.xform
		d.body.queue_free()
	_detached.clear()
	for side in doors:
		if doors[side] != null:
			(doors[side] as Node3D).rotation.y = _door_rest[side]
	for pane in glass:
		pane.state = 0
		(pane.node as MeshInstance3D).visible = true
		(pane.node as MeshInstance3D).material_override = null
		(pane.area as Area3D).collision_layer = 8
		for d in pane.decals:
			if is_instance_valid(d):
				d.queue_free()
		pane.decals.clear()
	for sh in _shards:
		if is_instance_valid(sh):
			sh.queue_free()
	_shards.clear()
	for entry in _panels:
		for s in entry.work.size():
			entry.work[s][Mesh.ARRAY_VERTEX] = (entry.orig[s] as PackedVector3Array).duplicate()
		_rebuild(entry)
	for b in _loose + _marks:
		if is_instance_valid(b):
			b.queue_free()
	_loose.clear()
	_marks.clear()
	_show_wear()
	if global_position.y < fall_limit or sunk:   # lost: off the edge or in deep water
		global_transform = get_meta("safe", _home)   # the last place it stood on its wheels
		sunk = false
	else:
		global_transform = Transform3D(Basis(Vector3.UP, global_rotation.y), global_position + Vector3(0, 0.6, 0))
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO


func _pane_centre(pane: Dictionary) -> Vector3:
	var mi: MeshInstance3D = pane.node
	return mi.global_transform * mi.get_aabb().get_center()


func _setup_glass() -> void:
	## every window pane gets a hit area for bullets and remembers which way it faces
	for mi in visual.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh.get_surface_count() != 1:
			continue
		var m: Material = mi.mesh.surface_get_material(0)
		if m == null or m.resource_name != "Glass":
			continue
		var arr: Array = mi.mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var box: AABB = mi.get_aabb()
		var ref := Vector3.RIGHT if box.size.x <= box.size.y and box.size.x <= box.size.z else (Vector3.BACK if box.size.z <= box.size.y else Vector3.UP)
		var n := Vector3.ZERO
		for t in range(0, idx.size() - 2, 3):
			var fn := (verts[idx[t + 1]] - verts[idx[t]]).cross(verts[idx[t + 2]] - verts[idx[t]])
			n += fn * signf(fn.dot(ref))
		n = n.normalized() if n.length() > 0.0001 else ref
		var area := Area3D.new()
		area.collision_layer = 8
		area.collision_mask = 0
		area.monitoring = false
		var cs := CollisionShape3D.new()
		var hull := ConvexPolygonShape3D.new()
		hull.points = verts
		cs.shape = hull
		area.add_child(cs)
		mi.add_child(area)
		area.set_meta("car", self)
		area.set_meta("glass", glass.size())
		glass.append({ "node": mi, "state": 0, "area": area, "normal": n, "decals": [], "verts": verts })


func break_glass(i: int, at: Vector3, dir: Vector3, level := 1, pieces := 12) -> void:
	## level 1: one more hit (whole -> starred -> gone); level 2: gone at once
	var pane: Dictionary = glass[i]
	if pane.state >= 2:
		return
	var mi: MeshInstance3D = pane.node
	if not mi.is_inside_tree():
		return
	if level == 1 and pane.state == 0:
		pane.state = 1
		if _crack_mat == null:
			_crack_mat = (mi.mesh.surface_get_material(0) as StandardMaterial3D).duplicate()
			_crack_mat.albedo_color = Color(0.78, 0.86, 0.9, 0.62)       # crazed glass turns milky
			_crack_mat.roughness = 0.85
		mi.material_override = _crack_mat
		# a star of cracks around the hole, lying in the pane
		var quad := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(0.62, 0.62)
		quad.mesh = qm
		var dm := StandardMaterial3D.new()
		dm.albedo_texture = _cracks()
		dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dm.cull_mode = BaseMaterial3D.CULL_DISABLED
		quad.material_override = dm
		quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.add_child(quad)
		var n: Vector3 = pane.normal
		var local: Vector3 = mi.global_transform.affine_inverse() * at
		var side := -signf((mi.global_transform.basis.inverse() * dir).dot(n))
		if side == 0.0:
			side = 1.0
		var up := Vector3.UP if absf(n.y) < 0.9 else Vector3.BACK
		quad.transform = Transform3D(Basis.looking_at(-n * side, up), local + n * side * 0.03)
		quad.rotate_object_local(Vector3.FORWARD, randf() * TAU)
		pane.decals.append(quad)
		_puff(at, Color(0.85, 0.95, 1.0, 0.8), 8, 0.05)
		_sound_at("glass_crack", at)
		return
	# gone: the pane bursts into shards that fall, bounce and lie about for a while
	pane.state = 2
	mi.visible = false
	(pane.area as Area3D).collision_layer = 0
	for d in pane.decals:
		if is_instance_valid(d):
			d.visible = false
	var verts: PackedVector3Array = pane.verts
	var shard_mat := StandardMaterial3D.new()
	shard_mat.albedo_color = Color(0.7, 0.88, 0.95, 0.55)
	shard_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shard_mat.roughness = 0.1
	shard_mat.metallic = 0.3
	shard_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for k in pieces:
		var a := verts[randi() % verts.size()]
		var b := verts[randi() % verts.size()]
		var spot: Vector3 = mi.global_transform * a.lerp(b, randf())
		var sh := RigidBody3D.new()
		sh.mass = 0.05
		sh.collision_layer = 0
		sh.collision_mask = 1
		var pm := MeshInstance3D.new()
		var prism := PrismMesh.new()
		prism.size = Vector3(randf_range(0.05, 0.16), randf_range(0.05, 0.16), 0.006)
		prism.left_to_right = randf()
		pm.mesh = prism
		pm.material_override = shard_mat
		sh.add_child(pm)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.06, 0.06, 0.01)
		cs.shape = bs
		sh.add_child(cs)
		get_parent().add_child(sh)
		sh.global_position = spot
		sh.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		sh.linear_velocity = linear_velocity + dir * randf_range(0.8, 3.0) + Vector3(randf_range(-1.2, 1.2), randf_range(0.2, 1.8), randf_range(-1.2, 1.2))
		sh.angular_velocity = Vector3(randf_range(-14, 14), randf_range(-14, 14), randf_range(-14, 14))
		_shards.append(sh)
	while _shards.size() > 90:
		var old: Node = _shards.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	_puff(_pane_centre(pane), Color(0.85, 0.95, 1.0, 0.85), 16, 0.06)
	_sound_at("glass", _pane_centre(pane))


func _cracks() -> ImageTexture:
	## a bullet hole with a star of cracks and broken rings, drawn once and shared by every car
	if _crack_tex != null:
		return _crack_tex
	var size := 256
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))
	var c := Vector2(size, size) * 0.5
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var spokes := []
	for k in 13:
		var ang := k * TAU / 13.0 + rng.randf_range(-0.16, 0.16)
		var reach := rng.randf_range(0.45, 1.0) * size * 0.48
		var p := c
		var path := [c]
		while p.distance_to(c) < reach:
			ang += rng.randf_range(-0.22, 0.22)
			var q := p + Vector2(cos(ang), sin(ang)) * 7.0
			_stroke(img, p, q, Color(1, 1, 1, 0.95 - 0.5 * p.distance_to(c) / (size * 0.5)))
			p = q
			path.append(p)
		spokes.append(path)
	for ring in [0.16, 0.3, 0.46]:                      # broken rings joining neighbouring cracks
		for k in spokes.size():
			if rng.randf() < 0.3:
				continue
			var pa: Array = spokes[k]
			var pb: Array = spokes[(k + 1) % spokes.size()]
			var ia := mini(pa.size() - 1, int(ring * size * 0.5 / 7.0))
			var ib := mini(pb.size() - 1, int(ring * size * 0.5 / 7.0) + rng.randi_range(-1, 1))
			_stroke(img, pa[ia], pb[maxi(ib, 0)], Color(1, 1, 1, 0.6))
	for y in range(-9, 10):                             # the hole itself, with a frosted rim
		for x in range(-9, 10):
			var d := Vector2(x, y).length()
			if d < 9.0:
				img.set_pixel(int(c.x) + x, int(c.y) + y, Color(0.02, 0.02, 0.03, 0.9) if d < 4.5 else Color(1, 1, 1, 0.85))
	_crack_tex = ImageTexture.create_from_image(img)
	return _crack_tex


static func _stroke(img: Image, a: Vector2, b: Vector2, col: Color) -> void:
	var steps := int(a.distance_to(b)) + 1
	for t in steps + 1:
		var p := a.lerp(b, float(t) / steps)
		for o in [Vector2.ZERO, Vector2(1, 0)]:
			var x := int(p.x + o.x)
			var y := int(p.y + o.y)
			if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
				img.set_pixel(x, y, col)


func set_door(open: bool, side := 1) -> void:
	## Opening: the latch releases and the door swings out to its stop, with a little bounce.
	## Closing: it swings in, speeding up, and slams; the body rocks slightly.
	var d: Node3D = doors.get(side)
	if d == null or _is_detached(d):
		return
	var rest: float = _door_rest[side]
	var tw := create_tween()
	if open:
		_play("door_open%d" % side, "door_open")
		tw.tween_property(d, "rotation:y", rest + deg_to_rad(-6.0 * side), 0.1)
		tw.tween_property(d, "rotation:y", rest + deg_to_rad(-68.0 * side), 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		tw.tween_property(d, "rotation:y", rest, 0.36).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(func() -> void:
			_play("door_close%d" % side, "door_close")
			if linear_velocity.length() < 1.0:
				apply_torque_impulse(global_transform.basis.z * -60.0 * side))


func interact_point() -> Vector3:
	return door_spot()


func nearest_side(from: Vector3) -> int:
	## which front door is closer to someone standing at `from`
	return 1 if from.distance_to(door_spot(1)) <= from.distance_to(door_spot(-1)) else -1


func door_spot(side := 1) -> Vector3:
	## where the character stands so the hand lands on that door's handle
	var hinge: Vector3 = visual.transform * (_hinge[side] as Vector3)
	var p := to_global(Vector3(hinge.x + 0.38 * side, 0.0, hinge.z - 0.52))
	p.y = global_position.y
	return p


func seat(side := 1) -> Transform3D:
	## character origin and facing when seated: behind the wheel (1) or in the passenger seat (-1)
	return Transform3D(global_transform.basis.orthonormalized(), to_global(visual.transform * Vector3(_seat_local.x * side, _seat_local.y, _seat_local.z)))
