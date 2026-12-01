extends CharacterBody3D
## A bystander. Walks the pavement, stops, looks around, talks on the phone, chats with another one.
##   aimed at from close by  : hands up, then runs when the gun comes off them
##   a shot or a blast nearby: runs away (some crouch first)
##   punched or kicked       : staggers; a second blow floors them, they come round and run
##   hit by a car            : thrown down; a slow knock they get up from, a fast one they do not
##   shot                    : where the bullet hits (scripts/hit_zones.gd): blood sprays out there, a wound stays on
##                             the body and that part jolts; a head shot or enough wounds kill, an arm wound makes them
##                             flinch and run, a leg wound brings them down to a knee and they limp off, bleeding
## Pavements are found by their shape: the raised strip with lower ground on both sides.

const Wardrobe := preload("res://scripts/wardrobe.gd")
const BodyFix := preload("res://scripts/body_fix.gd")
const HitZones := preload("res://scripts/hit_zones.gd")
const Blood := preload("res://scripts/blood.gd")
const MAX_HEALTH := 100.0
enum S { WALK, IDLE, TALK, FLEE, COWER, HANDS_UP, STAGGER, DOWN, DEAD, FIGHT }
const CLOTHS := [Color(0.2, 0.2, 0.22), Color(0.03, 0.03, 0.035), Color(0.04, 0.06, 0.15), Color(0.25, 0.18, 0.12), Color(0.33, 0.34, 0.36), Color(0.12, 0.2, 0.16)]
const TIES := [Color(0.4, 0.03, 0.05), Color(0.6, 0.44, 0.1), Color(0.07, 0.2, 0.13), Color(0.05, 0.1, 0.3), Color(0.1, 0.1, 0.1)]
const IDLES := ["Idle", "Idle_TalkingPhone", "Idle_FoldArms", "Wait_LookAround", "Idle_Dealer", "Idle_Fixer"]
## How a bystander takes each punch (the player's combo, scripts/player.gd PUNCHES). Directions are in the
## puncher's frame: x = toward the puncher's right, y = up, z = the way the puncher faces.
##   daze  : added per punch; at DAZE_DOWN they go down (a full jab-cross-hook-uppercut combo, not two punches)
##   push  : m/s the blow moves them        twist: rad the body turns (+ toward the puncher's right)
##   jolt  : the way the head is driven      kick : how hard (rad, scripts/hit_zones.gd)
##   clip / speed: the flinch and its playback rate     reel: s they stay staggered (longer than the
##   gap to the next punch of the combo, so a combo keeps them on their heels)
##   ko_up : m/s up when this punch is the one that floors them
##   deals : damage when a bystander throws this punch at the player (scripts/player.gd punched)
const PUNCH_REACT := {
	"jab":      { "daze": 18.0, "deals": 6.0, "push": Vector3(0, 0, 0.6),     "twist": 0.0,   "jolt": Vector3(0, 0.15, 1),   "kick": 0.35, "clip": "Hit_Head", "speed": 1.35, "reel": 0.45, "ko_up": 1.2 },
	"cross":    { "daze": 28.0, "deals": 9.0, "push": Vector3(-0.2, 0, 1.1),  "twist": -0.25, "jolt": Vector3(-0.35, 0.1, 1), "kick": 0.55, "clip": "Hit_Head", "speed": 1.0,  "reel": 0.6,  "ko_up": 1.4 },
	"hook":     { "daze": 32.0, "deals": 11.0, "push": Vector3(0.9, 0, 0.3),   "twist": 0.6,   "jolt": Vector3(1, 0.05, 0.25), "kick": 0.7,  "clip": "Hit_Head", "speed": 0.9,  "reel": 0.65, "ko_up": 1.2 },
	"uppercut": { "daze": 40.0, "deals": 14.0, "push": Vector3(0, 0, 0.8),     "twist": 0.0,   "jolt": Vector3(0, 1, 0.45),   "kick": 0.75, "clip": "Hit_Head", "speed": 0.75, "reel": 0.8,  "ko_up": 2.6 },
}
const DAZE_DOWN := 100.0
const DAZE_HOLD := 1.2           # s after a punch before the daze starts to wear off
const DAZE_RECOVER := 35.0       # daze lost per second after that
## Punched, they come round and hit back (S.FIGHT) - unless they have been shot at: then they run.
const ANGER_TIME := 25.0         # s they keep at it after the last punch they took
const FIGHT_REACH := 1.0         # m from the foe where they stop closing in and square up
const FIGHT_LAND := 1.45         # m: a swing lands if the foe is still this close and in front
const FIGHT_GIVE_UP := 15.0      # m: the foe got away
const FIGHT_PUNCH_SPEED := 1.25  # their punch clips play a bit slower than the player's
const FIGHT_PAUSE := Vector2(0.45, 1.1)   # s between the end of one swing and the next (random in range)
const FIGHT_SWINGS := ["jab", "jab", "cross", "jab", "hook", "cross", "uppercut"]   # picked at random

var state: S = S.WALK
var model: Node3D
var anim: AnimationPlayer
var skeleton: Skeleton3D
var fix := BodyFix.new()
var rng := RandomNumberGenerator.new()
var heading := 0.0               # where it is walking (yaw)
var turn_way := 1.0              # which way it steers round an edge
var timer := 0.0                 # seconds left in the current state
var probe := 0.0
var walk_clip := "Walk"
var idle_clip := "Idle"
var pace := 1.3
var daze := 0.0                  # how groggy the punches have left them (DAZE_DOWN floors them)
var since_punched := 99.0
var foe: Node3D                  # who punched them: they go for them once they come round
var anger := 0.0                 # s left before they let it go
var swing_cd := 0.0              # s until they may throw the next punch
var swing_left := 0.0            # s left of the punch being thrown (standing still for it)
var land_in := -1.0              # s until the punch being thrown connects (-1: none coming)
var swing_kind := ""
var threat := Vector3.ZERO       # what it is running from
var partner: Node3D              # who it is chatting with
var home := Vector3.ZERO
var stuck := 0.0
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var water_depth := Callable()    # set by the level: func(Vector3) -> float
var _clip := ""
var grace := 0.0                 # seconds during which cars do not knock this one down
var health := MAX_HEALTH
var zones := HitZones.new()      # body parts for bullets, and the jolt where one lands
var bleeding := 0.0              # seconds of dripping left
var drip_in := 0.0
var limp := 1.0                  # 1 = sound legs; less after a leg wound
var immortal := false            # a test dummy: every blow lands (knock-down, jolt, blood) but it always gets up again
var leash := 45.0                # how far it wanders from `home` before turning back (m)


func setup(seed_value: int, gender_wanted := "") -> void:
	rng.seed = seed_value
	add_to_group("npc")
	collision_layer = 16           # cars pass over (and knock down) bystanders instead of crashing into them
	collision_mask = 1 | 16
	floor_snap_length = 0.3
	# nothing is a moving platform: a body thrown onto a car's bonnet otherwise moved at its own speed plus the
	# car's, and kept the sum when it slid off (a 20 m/s hit threw people 40 m and more)
	platform_floor_layers = 0
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.75
	shape.shape = cap
	shape.position.y = 0.875
	shape.name = "Shape"
	add_child(shape)
	var gender: String = gender_wanted if gender_wanted != "" else ["male", "female", "neutral"][rng.randi() % 3]
	var job: String = Wardrobe.JOBS[rng.randi() % 3]
	var suit := rng.randf() < 0.45
	model = (load("res://assets/character_%s.glb" % gender) as PackedScene).instantiate()
	add_child(model)
	for n in model.find_children("Icosphere*", "", true, false):
		n.queue_free()
	anim = model.find_children("*", "AnimationPlayer", true, false)[0]
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	var showing := Wardrobe.dress(model, job, "Suit" if suit else "Work", CLOTHS[rng.randi() % CLOTHS.size()], TIES[rng.randi() % TIES.size()], rng.randf() < 0.5)
	skeleton.scale *= Vector3(rng.randf_range(0.93, 1.07), rng.randf_range(0.95, 1.04), rng.randf_range(0.93, 1.07))
	fix.setup(skeleton, showing)
	anim.mixer_applied.connect(fix.apply)
	zones.setup(skeleton)
	anim.mixer_applied.connect(zones.apply)            # after the hand fix: jolts go on top of the final pose
	walk_clip = "Walk_Formal" if suit else ["Walk", "Walk_" + job][rng.randi() % 2]
	idle_clip = IDLES[rng.randi() % IDLES.size()]
	pace = rng.randf_range(1.1, 1.5)
	turn_way = 1.0 if rng.randf() < 0.5 else -1.0
	heading = rng.randf() * TAU
	model.rotation.y = heading
	_enter(S.WALK if rng.randf() < 0.7 else S.IDLE)


func _play(clip: String, blend := 0.25, speed := 1.0) -> void:
	if clip != _clip and anim.has_animation(clip):
		_clip = clip
		anim.play(clip, blend, speed)
	anim.speed_scale = 1.0


func _enter(next: S) -> void:
	state = next
	match next:
		S.WALK:
			timer = rng.randf_range(8.0, 25.0)
			_play(walk_clip)
		S.IDLE:
			timer = rng.randf_range(4.0, 11.0)
			_play(idle_clip, 0.35)
		S.TALK:
			timer = rng.randf_range(8.0, 18.0)
			_play("Idle_Talking", 0.35)
		S.FLEE:
			timer = rng.randf_range(6.0, 10.0)
			_play("Sprint", 0.15)
		S.COWER:
			timer = rng.randf_range(1.5, 3.5)
			_play("Crouch_Idle", 0.2)
		S.HANDS_UP:
			timer = 1.5
			_play("Hands_Up", 0.2)
		S.STAGGER:
			timer = 0.7
		S.DOWN:
			timer = rng.randf_range(3.5, 6.0)
		S.DEAD:
			timer = 25.0
		S.FIGHT:
			timer = 0.0
			swing_cd = rng.randf_range(0.2, 0.5)          # a beat to square up before the first swing
			_play("Guard", 0.2)


func is_down() -> bool:
	return state == S.DOWN or state == S.DEAD


func _ground(at: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3(0, 1.2, 0), at - Vector3(0, 3.0, 0), 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position.y if hit else -INF


func _clear_ahead(yaw: float, careful: bool) -> bool:
	## is there pavement (or, when running for it, any ground) a step ahead in that direction?
	var dir := Vector3(sin(yaw), 0, cos(yaw))
	var prev := global_position.y
	for dist in [0.45, 0.9]:
		var at: Vector3 = global_position + dir * dist
		var g := _ground(at)
		if g == -INF or g > prev + 0.22:
			return false
		if careful and g < prev - 0.07:
			return false                               # stepping off the kerb
		if not careful and g < prev - 1.2:
			return false
		if water_depth.is_valid() and water_depth.call(Vector3(at.x, g, at.z)) > 0.25:
			return false
		prev = g
	# other people: walk round them
	for other in get_tree().get_nodes_in_group("npc"):
		if other != self and not other.is_down() and other.global_position.distance_to(global_position + dir * 0.8) < 0.55:
			return false
	return true


func _steer(careful: bool) -> void:
	if _clear_ahead(heading, careful):
		return
	for k in range(1, 9):                              # swing round the edge, always the same way
		var yaw := heading + turn_way * k * 0.42
		if _clear_ahead(yaw, careful):
			heading = yaw
			return
	turn_way = -turn_way
	heading += PI                                      # boxed in: turn back


func alarm(from: Vector3, level: float) -> void:
	## a shot (level 1) or a blast (level 2) at `from`
	if is_down() or state == S.STAGGER or global_position.distance_to(from) > 30.0 * level:
		return
	if state == S.FIGHT and level < 1.0:
		return                                         # a scuffle nearby: they are busy with their own
	if level >= 1.0:
		_calm_down()                                   # a gun or a blast: no more fist fight, they run
	threat = from
	if state == S.FLEE:
		timer = maxf(timer, 6.0)
	elif level < 1.5 and rng.randf() < 0.3:
		_enter(S.COWER)
	else:
		_enter(S.FLEE)


func hit(from: Vector3, power: float, kind := "jab", facing := Vector3.ZERO, who: Node3D = null) -> void:
	## A punch (`kind`: a key of PUNCH_REACT) from someone at `from` facing `facing`: each kind snaps the head
	## its own way, pushes and turns the body its own way, and adds to the daze; enough daze floors them.
	## power > 1.4 floors them at once (a kick). `who` (if it can take a punch) is who they go for when they
	## come round.
	if is_down():
		return
	var r: Dictionary = PUNCH_REACT.get(kind, PUNCH_REACT.jab)
	threat = from
	land_in = -1.0                                      # a swing of their own is cut short
	swing_left = 0.0
	if who != null and who.has_method("punched"):
		foe = who
		anger = ANGER_TIME
	var away := global_position - from
	away.y = 0
	away = away.normalized() if away.length() > 0.01 else Vector3.FORWARD
	var fwd := Vector3(facing.x, 0, facing.z).normalized() if Vector2(facing.x, facing.z).length() > 0.01 else away
	var right := fwd.cross(Vector3.UP)                  # the puncher's right
	var p: Vector3 = r.push
	var push := right * p.x + fwd * p.z
	if is_instance_valid(partner):
		partner.partner = null
		partner = null
	# the head goes where the fist drives it (on top of the flinch clip)
	var head := skeleton.find_bone("Head")
	if head >= 0:
		var hp: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(head).origin
		var j: Vector3 = r.jolt
		var dir := right * j.x + Vector3.UP * j.y + fwd * j.z
		zones.kick(head, hp - dir.normalized() * 0.1, dir, r.kick)    # struck on the side the blow comes from
	daze += (r.daze as float) * power
	since_punched = 0.0
	get_tree().call_group("npc", "alarm", from, 0.4)
	if daze >= DAZE_DOWN or power > 1.4:
		daze = 0.0
		knock(push.normalized() * 2.5 + Vector3(0, r.ko_up, 0), false)
		return
	# turned by the blow: square to the puncher, twisted by a hook or a cross
	var face := (-fwd + right * tan(r.twist as float)).normalized()
	model.rotation.y = atan2(face.x, face.z)
	velocity = push
	_enter(S.STAGGER)
	timer = r.reel
	_clip = ""
	_play(r.clip, 0.05, r.speed)


func shot(from: Vector3, dir: Vector3) -> void:
	## a bullet without a known spot: take it in the chest
	var at := global_position + Vector3(0, 1.3, 0)
	bullet({ "point": at, "exit": at + dir.normalized() * 0.3, "bone": skeleton.find_bone("spine_03"), "zone": "chest" }, from, dir)


func bullet(hit: Dictionary, from: Vector3, dir: Vector3) -> void:
	## a bullet at a body part (from HitZones.ray): blood, a wound, the jolt, and what it does to them
	dir = dir.normalized()
	var zone: String = hit.zone
	var through: bool = zone in ["arm", "hand", "leg", "foot", "neck"]    # thin parts: it comes out the other side
	var gush := 1.4 if zone in ["head", "neck"] else (1.0 if zone in ["chest", "belly"] else 0.7)
	Blood.spray(self, hit.point, dir, gush)
	Blood.wound(skeleton, hit.bone, hit.point, dir, 0.09 if zone in ["chest", "belly"] else 0.07)
	if through:
		Blood.wound(skeleton, hit.bone, hit.exit, -dir, 0.1)
		Blood.spray(self, hit.exit, dir, gush * 0.7)
	Blood.spatter(self, hit.exit if through else hit.point, dir, gush, [get_rid()])
	zones.kick(hit.bone, hit.point, dir, HitZones.JOLT[zone] * (0.6 if state == S.DEAD else 1.0))
	if state == S.DEAD:
		return                                          # a body: it only jolts and bleeds
	threat = from
	_calm_down()                                        # shot: no fist fight any more, they get away
	health -= HitZones.DAMAGE[zone] * (hit.get("power", 1.0) as float)    # the gun's power (scripts/weapons.gd)
	bleeding = maxf(bleeding, 25.0 if zone in ["chest", "belly", "neck"] else 15.0)
	if health <= 0.0:
		knock(dir * (2.2 if zone == "head" else 1.5) + Vector3(0, 1.0, 0), true)
		return
	if state == S.DOWN:
		return                                          # already on the ground: they stay down a moment longer
	var flat := Vector3(dir.x, 0, dir.z)
	if is_instance_valid(partner):
		partner.partner = null
		partner = null
	match zone:
		"leg", "foot":
			# the leg gives: down onto a knee, then off at a limp
			limp = minf(limp, 0.55)
			velocity = flat * 0.6
			_enter(S.COWER)
			timer = rng.randf_range(0.8, 1.3)
			_clip = ""
			_play("Crouch_Idle", 0.08)
		"arm", "hand":
			# a flinch where it hit, and they are off
			_enter(S.FLEE)
		_:
			# head, neck, body: knocked back a step, doubled over by the hit
			velocity = flat * 2.0
			model.rotation.y = atan2(-flat.x, -flat.z)  # turned to face the shot
			_enter(S.STAGGER)
			timer = 0.8
			_clip = ""
			_play("Hit_Head" if zone in ["head", "neck"] else "Hit_Chest", 0.06)


func knock(push: Vector3, fatal: bool) -> void:
	## thrown to the ground
	if state == S.DEAD:
		return
	if immortal and fatal:
		fatal = false                                   # thrown down just as hard, but it comes round
		health = MAX_HEALTH
	var flat := Vector3(push.x, 0, push.z)
	if flat.length() > 0.2:
		model.rotation.y = atan2(-flat.x, -flat.z)     # falls backwards, away from the blow
	velocity = push
	_enter(S.DEAD if fatal else S.DOWN)
	if fatal:
		health = 0.0
		if bleeding > 0.0 or push.length() > 6.0:      # shot, or run over / blown up: a pool spreads under them
			get_tree().create_timer(1.3).timeout.connect(_spill)
	_clip = ""
	_play("Death01", 0.08, 1.4)
	(get_node("Shape") as CollisionShape3D).shape = _low_shape()
	if is_instance_valid(partner):
		partner.partner = null
		partner = null


func _spill() -> void:
	## the pool, from under the middle of the body where it came to rest
	if not is_inside_tree():
		return
	var spine := skeleton.find_bone("spine_02")
	var at: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(spine).origin if spine >= 0 else global_position
	Blood.pool(self, at)


func _low_shape() -> Shape3D:
	var cap := CapsuleShape3D.new()
	cap.radius = 0.25
	cap.height = 0.6
	(get_node("Shape") as CollisionShape3D).position.y = 0.3
	return cap


func _physics_process(delta: float) -> void:
	timer -= delta
	if not is_on_floor():
		velocity.y -= gravity * delta
	var flat := Vector3.ZERO
	match state:
		S.WALK, S.FLEE:
			probe -= delta
			if probe <= 0.0:
				probe = 0.18 if state == S.FLEE else 0.3
				if state == S.FLEE:
					var away := global_position - threat
					var want := atan2(away.x, away.z)
					heading = lerp_angle(heading, want, 0.5)
				elif global_position.distance_to(home) > leash:
					var back := home - global_position
					heading = lerp_angle(heading, atan2(back.x, back.z), 0.3)
				_steer(state == S.WALK)
			var speed := (pace if state == S.WALK else pace * 3.6) * limp
			flat = Vector3(sin(heading), 0, cos(heading)) * speed
			model.rotation.y = lerp_angle(model.rotation.y, heading, 8.0 * delta)
			anim.speed_scale = (pace / 1.25 if state == S.WALK else 1.0) * lerpf(1.0, limp, 0.6)
			if timer <= 0.0:
				if state == S.FLEE:
					_enter(S.WALK)
				else:
					_enter(S.IDLE)
		S.IDLE, S.TALK, S.COWER:
			if state == S.TALK and is_instance_valid(partner):
				var to := partner.global_position - global_position
				model.rotation.y = lerp_angle(model.rotation.y, atan2(to.x, to.z), 5.0 * delta)
			if timer <= 0.0:
				if state == S.COWER:
					_enter(S.FLEE)
				else:
					if is_instance_valid(partner):
						partner.partner = null
						partner = null
					_enter(S.WALK)
		S.HANDS_UP:
			var to := threat - global_position
			model.rotation.y = lerp_angle(model.rotation.y, atan2(to.x, to.z), 6.0 * delta)
			if timer <= 0.0:
				_enter(S.FLEE)
		S.STAGGER:
			velocity.x = move_toward(velocity.x, 0.0, 6.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 6.0 * delta)
			if timer <= 0.0:
				_enter(S.FIGHT if _fight_on() else S.FLEE)   # come round: hit back, or run if it was a gun
		S.FIGHT:
			flat = _fight(delta)
		S.DOWN, S.DEAD:
			velocity.x = move_toward(velocity.x, 0.0, 7.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 7.0 * delta)
			if timer <= 0.0:
				if state == S.DEAD:
					queue_free()
					return
				# comes round, gets up, and gets out of there
				state = S.STAGGER
				timer = anim.get_animation("Lie_GetUp").length - 0.1 if anim.has_animation("Lie_GetUp") else 1.0
				_play("Lie_GetUp", 0.25)
				(get_node("Shape") as CollisionShape3D).position.y = 0.875
				var cap := CapsuleShape3D.new()
				cap.radius = 0.3
				cap.height = 1.75
				(get_node("Shape") as CollisionShape3D).shape = cap
	if state in [S.WALK, S.FLEE, S.IDLE, S.TALK, S.COWER, S.HANDS_UP, S.FIGHT]:
		velocity.x = move_toward(velocity.x, flat.x, 10.0 * delta)
		velocity.z = move_toward(velocity.z, flat.z, 10.0 * delta)
	if not anim.is_playing():
		zones.apply_still()                             # a body lying still still jolts when shot
	if bleeding > 0.0 and state != S.DEAD:              # a wounded one leaves a trail of drops
		bleeding -= delta
		drip_in -= delta
		if drip_in <= 0.0:
			drip_in = rng.randf_range(0.25, 0.6) if Vector2(velocity.x, velocity.z).length() > 0.5 else rng.randf_range(0.9, 1.6)
			Blood.drip(self, global_position + Vector3(rng.randf_range(-0.15, 0.15), 0, rng.randf_range(-0.15, 0.15)))
	var before := global_position
	move_and_slide()
	if state == S.WALK or state == S.FLEE:             # walking into something: pick another way
		stuck = stuck + delta if global_position.distance_to(before) < 0.3 * delta else 0.0
		if stuck > 0.6:
			stuck = 0.0
			heading += turn_way * rng.randf_range(1.2, 2.6)
	grace = maxf(grace - delta, 0.0)
	anger = maxf(anger - delta, 0.0)
	since_punched += delta
	if since_punched > DAZE_HOLD:
		daze = maxf(daze - DAZE_RECOVER * delta, 0.0)
	# cars: anything moving fast enough through a bystander knocks them down
	if not is_down() and grace <= 0.0:
		for car in get_tree().get_nodes_in_group("car"):
			var v: Vector3 = car.linear_velocity
			if v.length() < 2.5:
				continue
			var local: Vector3 = car.global_transform.affine_inverse() * (global_position + Vector3(0, 0.6, 0))
			if absf(local.x) < 1.15 and absf(local.z) < 2.55 and local.y > -0.5 and local.y < 2.0:
				var side: Vector3 = car.global_transform.basis.x * (1.0 if local.x >= 0.0 else -1.0)
				threat = car.global_position
				# thrown clear of the car that hit them: the hit is noticed once they are already inside its body,
				# and colliding with it then pinned them under it (pressed into the ground) instead of flying
				add_collision_exception_with(car)
				get_tree().create_timer(1.5).timeout.connect(_clear_of.bind(car))
				knock(v * 0.85 + side * 1.5 + Vector3(0, 2.5 + v.length() * 0.12, 0), v.length() > 11.0)
				get_tree().call_group("npc", "alarm", global_position, 0.7)
				break


func _fight_on() -> bool:
	## still worth going for the one who punched them?
	if anger <= 0.0 or not is_instance_valid(foe) or not foe.is_inside_tree():
		return false
	if ("vehicle" in foe and foe.vehicle != null) or ("knocked_out" in foe and foe.knocked_out):
		return false                                    # drove off, or out cold: it is over
	return global_position.distance_to(foe.global_position) < FIGHT_GIVE_UP


func _calm_down() -> void:
	## the fight is off (a gun came out, the foe got away, the anger wore off)
	foe = null
	anger = 0.0
	land_in = -1.0
	swing_left = 0.0


func _fight(delta: float) -> Vector3:
	## S.FIGHT, each physics step: close in on the foe, square up, throw punches. Returns the ground velocity wanted.
	if not _fight_on():
		_calm_down()
		heading = model.rotation.y
		_enter(S.WALK)
		return Vector3.ZERO
	var to := foe.global_position - global_position
	to.y = 0.0
	var d := to.length()
	model.rotation.y = lerp_angle(model.rotation.y, atan2(to.x, to.z), 10.0 * delta)
	swing_cd -= delta
	if land_in >= 0.0:                                  # the fist on its way
		land_in -= delta
		if land_in < 0.0:
			_land_swing()
	if swing_left > 0.0:                                # throwing a punch: feet planted
		swing_left -= delta
		return Vector3.ZERO
	if d > FIGHT_REACH:
		var run := d > 3.0
		_play("Jog_Fwd" if run else walk_clip, 0.2)
		anim.speed_scale = 1.0
		return to / d * (pace * (2.6 if run else 1.2)) * limp
	_play("Guard", 0.15)
	if swing_cd <= 0.0:
		_swing()
	return Vector3.ZERO


func _swing() -> void:
	## throw one punch at the foe; it connects partway through the clip (_land_swing)
	swing_kind = FIGHT_SWINGS[rng.randi() % FIGHT_SWINGS.size()]
	var clip: String = "Punch_" + swing_kind.capitalize()
	_clip = ""
	_play(clip, 0.08, FIGHT_PUNCH_SPEED)
	var length := anim.get_animation(clip).length / FIGHT_PUNCH_SPEED
	swing_left = length * 0.8
	land_in = length * 0.42                             # the same moment the player's punches connect
	swing_cd = length + rng.randf_range(FIGHT_PAUSE.x, FIGHT_PAUSE.y)


func _land_swing() -> void:
	## the punch reaches out: a hit if the foe is still in reach and in front
	if not is_instance_valid(foe):
		return
	var to := foe.global_position - global_position
	to.y = 0.0
	var fwd := Vector3(sin(model.rotation.y), 0, cos(model.rotation.y))
	if to.length() < FIGHT_LAND and fwd.dot(to.normalized()) > 0.5:
		foe.punched(global_position, PUNCH_REACT[swing_kind].deals, swing_kind)


func _clear_of(car: Node3D) -> void:
	## the car that knocked them down is solid to them again - once it is no longer over them (a car rolling on
	## after the hit catches the body up; turning solid inside it pressed the body into the ground)
	if not is_instance_valid(car) or not is_inside_tree():
		return
	var local: Vector3 = car.global_transform.affine_inverse() * (global_position + Vector3(0, 0.3, 0))
	if absf(local.x) < 1.6 and absf(local.z) < 3.0 and local.y > -1.0 and local.y < 2.5:
		get_tree().create_timer(0.25).timeout.connect(_clear_of.bind(car))
		return
	remove_collision_exception_with(car)


func react_to_aim(from: Vector3, aim_dir: Vector3) -> void:
	## called every frame by someone pointing a gun about
	if is_down() or state == S.FLEE or state == S.STAGGER:
		return
	var to := global_position + Vector3(0, 1.2, 0) - from
	if to.length() > 9.0 or aim_dir.dot(to.normalized()) < 0.975:
		return
	threat = from
	_calm_down()                                       # a gun on them: hands up instead of fists
	if state != S.HANDS_UP:
		_enter(S.HANDS_UP)
	timer = 1.2
