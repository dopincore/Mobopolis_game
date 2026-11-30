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
enum S { WALK, IDLE, TALK, FLEE, COWER, HANDS_UP, STAGGER, DOWN, DEAD }
const CLOTHS := [Color(0.2, 0.2, 0.22), Color(0.03, 0.03, 0.035), Color(0.04, 0.06, 0.15), Color(0.25, 0.18, 0.12), Color(0.33, 0.34, 0.36), Color(0.12, 0.2, 0.16)]
const TIES := [Color(0.4, 0.03, 0.05), Color(0.6, 0.44, 0.1), Color(0.07, 0.2, 0.13), Color(0.05, 0.1, 0.3), Color(0.1, 0.1, 0.1)]
const IDLES := ["Idle", "Idle_TalkingPhone", "Idle_FoldArms", "Wait_LookAround", "Idle_Dealer", "Idle_Fixer"]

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
var hits := 0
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


func setup(seed_value: int, gender_wanted := "") -> void:
	rng.seed = seed_value
	add_to_group("npc")
	collision_layer = 16           # cars pass over (and knock down) bystanders instead of crashing into them
	collision_mask = 1 | 16
	floor_snap_length = 0.3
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
	threat = from
	if state == S.FLEE:
		timer = maxf(timer, 6.0)
	elif level < 1.5 and rng.randf() < 0.3:
		_enter(S.COWER)
	else:
		_enter(S.FLEE)


func hit(from: Vector3, power: float) -> void:
	## a punch or a kick
	if is_down():
		return
	hits += 1
	threat = from
	var away := (global_position - from)
	away.y = 0
	away = away.normalized()
	model.rotation.y = atan2(-away.x, -away.z)
	if hits >= 2 or power > 1.4:
		knock(away * 2.5 + Vector3(0, 1.5, 0), false)
		return
	velocity = away * 2.2
	_enter(S.STAGGER)
	_clip = ""
	_play("Hit_Head" if rng.randf() < 0.5 else "Hit_Chest", 0.08)
	get_tree().call_group("npc", "alarm", from, 0.4)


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
				elif global_position.distance_to(home) > 45.0:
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
				_enter(S.FLEE)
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
	if state in [S.WALK, S.FLEE, S.IDLE, S.TALK, S.COWER, S.HANDS_UP]:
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
				knock(v * 0.85 + side * 1.5 + Vector3(0, 2.5 + v.length() * 0.12, 0), v.length() > 11.0)
				get_tree().call_group("npc", "alarm", global_position, 0.7)
				break


func react_to_aim(from: Vector3, aim_dir: Vector3) -> void:
	## called every frame by someone pointing a gun about
	if is_down() or state == S.FLEE or state == S.STAGGER:
		return
	var to := global_position + Vector3(0, 1.2, 0) - from
	if to.length() > 9.0 or aim_dir.dot(to.normalized()) < 0.975:
		return
	threat = from
	if state != S.HANDS_UP:
		_enter(S.HANDS_UP)
	timer = 1.2
