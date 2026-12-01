extends Node3D
## Footsteps: a sound each time a foot comes down, chosen by what it comes down on.
##
## When: each foot's ankle (foot_l / foot_r) is followed above the sole of the body. A foot that has lifted
## LIFT off the ground and come back down DROP from its highest point plays a step once it stops falling
## within NEAR of the lowest that foot has been lately (its height on the ground in this gait: 8 cm walking,
## 10-13 cm sprinting, 11 cm crouched). The last condition keeps a foot that only hangs for a moment in the
## air (the sprint's forward swing, the crouch's slow reach) from counting. That is the heel strike in every
## clip (walk, run, crouch, aiming walk, a shuffle in a punch) at any playback speed, with no per-clip timing
## to keep up to date. A landing from a jump or a fall plays both feet at once, harder (land()).
##
## What on: a short ray under the foot.
##   - water from world.water_depth(): ankle-deep splashes ("water"), shin-deep or more sloshes ("wade")
##   - the collider's "surface" meta when it has one (the crates are wood, the test island is grass)
##   - a car is metal
##   - an atlas ground tile: world.surface_of(collider, face) (the face's surface, baked by
##     tools/bake_ground.gd into assets/ground_surfaces.res: asphalt, concrete, grass, dirt, gravel, sand,
##     timber decks, metal)
##   - anything else (rocks, walls of props): concrete
## The weather changes it: settled snow turns every outdoor surface to snow, and after rain the hard ones
## (asphalt, concrete, wood, metal) get a thin splash laid over them that grows with the wetness.
##
## Sounds: assets/sounds/steps/<surface>_<1..4>.wav, synthesized by tools/make_step_sounds.py; every step
## picks a take it did not just play, at a slightly different pitch and level.

const FEET := ["foot_l", "foot_r"]
const LIFT := 0.05            # m a foot rises off its last landing before it can land again
const DROP := 0.05            # m it falls from its highest point before the landing counts
const NEAR := 0.05            # m above its lowest of late that a foot must be to be on the ground
const FLOOR_RISE := 0.05      # m/s that "lowest of late" creeps up, to follow a change of gait
const GAP := 0.1              # s between two steps at the least (the fastest sprint is 0.21 s a step): when
                              # a clip changes abruptly both feet may settle at once, and that is one sound
const TAKES := 4
const HARD := ["asphalt", "concrete", "wood", "metal"]
## level of each surface (dB): soft ground is quieter than a timber deck; all of it well under the street,
## something heard rather than listened to
const LEVEL := { "concrete": -23.0, "asphalt": -23.0, "wood": -21.0, "metal": -22.0, "grass": -24.0,
	"dirt": -23.0, "gravel": -21.0, "sand": -24.0, "snow": -22.0, "water": -20.0, "wade": -19.0 }

static var _streams := {}     # surface -> AudioStreamRandomizer, shared by everyone with feet

signal stepped(surface: String, at: Vector3)    # every step and landing, as it is heard

var world: Node               # the level's atlas (surface_of, water_depth, ground_weather), or null
var gait_db := 0.0            # set by the owner each tick: louder running, quieter creeping
var active := false           # set by the owner: on its feet, on the ground, not in a car
var _body: CollisionObject3D
var _skeleton: Skeleton3D
var _sole: Node3D             # the body's model: its origin is the sole of the feet
var _feet := []               # per foot: { bone, armed, low, peak, prev, floor }
var _voices := {}             # sound -> its AudioStreamPlayer3D
var _since_step := 1.0


func setup(body: CollisionObject3D, skeleton: Skeleton3D, sole: Node3D) -> void:
	## (again) after the body changes: the feet to follow and what not to hit with the ray
	_body = body
	_skeleton = skeleton
	_sole = sole
	_feet.clear()
	for name in FEET:
		var bone := skeleton.find_bone(name)
		if bone >= 0:
			_feet.append({ "bone": bone, "armed": false, "low": 0.0, "peak": 0.0, "prev": INF, "floor": INF })


func _process(delta: float) -> void:
	if _skeleton == null or not is_instance_valid(_skeleton):
		return
	_since_step += delta
	for f: Dictionary in _feet:
		var at := _foot(f)
		var h := at.y - _sole.global_position.y
		if absf(h - f.prev) < 0.00001:
			continue                          # the pose has not moved on since the last look
		f.floor = minf(f.floor + FLOOR_RISE * delta, h)
		if not active:
			f.armed = false                   # in the air, in a car, lying down: start afresh on landing
			f.low = h
		elif not f.armed:
			f.low = minf(f.low, h)
			if h > f.low + LIFT:
				f.armed = true
				f.peak = h
		else:
			f.peak = maxf(f.peak, h)
			# down, on the ground and no longer falling: the heel is on
			if h < f.peak - DROP and h < f.floor + NEAR and h >= f.prev - 0.001:
				f.armed = false
				f.low = h
				if _since_step >= GAP:
					_step(Vector3(at.x, _sole.global_position.y, at.z), gait_db)   # under the foot, at sole level
		f.prev = h


func land(fall_speed: float) -> void:
	## both feet hit the ground at once after a jump or a fall: louder and deeper the harder it was
	if _body == null:
		return
	var hard := clampf((fall_speed - 2.0) / 6.0, 0.0, 1.0)
	var at := _body.global_position
	_step(at, gait_db + 1.0 + 3.0 * hard, 0.92 - 0.08 * hard)
	for f: Dictionary in _feet:
		f.armed = false
		f.prev = INF


func surface_at(at: Vector3) -> String:
	## what the ground under a point is made of (one of LEVEL's names)
	if world != null:
		var depth: float = world.water_depth(at)
		if depth > 0.35:
			return "wade"
		if depth > 0.03:
			return "water"
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.4, at + Vector3.DOWN * 0.6)
	if _body != null:
		q.exclude = [_body.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var surface := "concrete"
	if not hit.is_empty():
		var c: Object = hit.collider
		if c.has_meta("surface"):
			surface = c.get_meta("surface")
		elif c is VehicleBody3D:
			surface = "metal"
		elif world != null:
			var tile: String = world.surface_of(c, hit.get("face_index", -1))
			if tile != "":
				surface = tile
	if world != null and world.ground_weather().y > 0.35:
		surface = "snow"
	return surface


func _step(at: Vector3, extra_db: float, pitch := 1.0) -> void:
	_since_step = 0.0
	var surface := surface_at(at)
	_play(surface, at, LEVEL[surface] + extra_db, pitch)
	stepped.emit(surface, at)
	if world != null and surface in HARD:
		var wet: float = world.ground_weather().x
		if wet > 0.2:                          # the film of water left by rain
			_play("wet", at, LEVEL[surface] + extra_db - 4.0 + linear_to_db(wet), pitch)


func _play(sound: String, at: Vector3, db: float, pitch: float) -> void:
	## one player per sound, made when first heard: giving a player another stream would cut off the step
	## still ringing on it (a timber deck, a metal plate)
	if not _voices.has(sound):
		var p := AudioStreamPlayer3D.new()
		p.stream = _stream(sound)
		p.unit_size = 3.0             # the camera rides 3-7 m behind: the steps fall away quickly with distance
		p.max_distance = 40.0
		p.max_polyphony = 3           # a step still ringing is not cut off by the next
		add_child(p)
		_voices[sound] = p
	var v: AudioStreamPlayer3D = _voices[sound]
	v.global_position = at
	v.volume_db = db
	v.pitch_scale = pitch
	v.play()


func _foot(f: Dictionary) -> Vector3:
	return _skeleton.global_transform * _skeleton.get_bone_global_pose(f.bone).origin


static func _stream(surface: String) -> AudioStreamRandomizer:
	if not _streams.has(surface):
		var r := AudioStreamRandomizer.new()
		r.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
		r.random_pitch = 1.07
		r.random_volume_offset_db = 2.0
		for take in TAKES:
			r.add_stream(-1, load("res://assets/sounds/steps/%s_%d.wav" % [surface, take + 1]))
		_streams[surface] = r
	return _streams[surface]
