extends CharacterBody3D
## Third-person character: walk, run, crouch, jump, pick up, shoot, crawl (prone), lie down.
##
## Keys (physical positions, so they work on any keyboard layout):
##   W A S D  move        Shift  run          Space  jump
##   C        crouch (while running: dive to prone)   Z  prone/crawl   X  lie down / get up
##   E        pick up     Left mouse or F  shoot      Right mouse or Q  aim (hold)
##   R        punch combo (jab, cross, hook, uppercut); while aiming: reload
##   G        choose a gun (pistol, SMG, rifle, sniper: scripts/weapons.gd, scripts/gun_menu.gd)
##   Mouse wheel  next / previous gun
##   V        guard (hold)        1..0  emotes        E also opens doors and gets in / out of the car
##   T        talk (standing)   -- standing still for a while plays waiting animations
##   Mouse    look        Esc    free / capture the mouse

enum Stance { STAND, CROUCH, PRONE, LIE }

const WALK_SPEED := 1.35
const RUN_SPEED := 5.4
const CROUCH_SPEED := 1.05
const CRAWL_SPEED := 0.8
const DIVE_TIME := 0.55
## Ground speed each locomotion clip was animated for; playback is scaled to the
## real speed so the feet do not slide.
const ANIM_SPEED := { "Walk": 1.0, "Aim_Walk": 1.0, "Sprint": 5.4, "Crouch_Fwd": 0.78, "Crouch_Aim_Fwd": 0.78, "Prone_Crawl": 0.8 }
const JUMP_VELOCITY := 4.8
const MOUSE_SENS := 0.003
const PICKUP_RANGE := 1.6
const SHOOT_RANGE := 60.0
const CAPSULE_HEIGHT := { Stance.STAND: 1.8, Stance.CROUCH: 1.2, Stance.PRONE: 0.6, Stance.LIE: 0.6 }

signal items_changed(count: int)
signal state_changed(text: String)

var stance: Stance = Stance.STAND
var items := 0
var busy := 0.0            # seconds left of a one-shot action (pickup, shoot, lie down, get up)
var busy_anim := ""
var was_on_floor := true
var land_time := 0.0
var current_anim := ""
var aiming := false
var extra_hud := ""         # a line the level adds under the controls
var city_dof := false       # in a big world: only far distance blurs
## Controls the player can change in the menu (M). Saved in user://controls.cfg.
const BINDABLE := [["aim", "Aim"], ["shoot", "Shoot"], ["punch", "Punch combo"], ["block", "Guard"],
	["gun_menu", "Choose gun"], ["pickup", "Use / pick up / car"], ["run", "Run"], ["jump", "Jump / handbrake"], ["crouch", "Crouch"], ["prone", "Prone"]]
const CONTROLS_FILE := "user://controls.cfg"
var rebinding := ""            # the action waiting for a new key or mouse button
var bind_buttons := {}
var aim_toggle := false        # false: hold to aim, true: press once to aim, again to lower
var aim_latched := false
var aim_mode_button: Button
var _defaults := {}
var aim_blend := 0.0       # 0 = normal camera, 1 = over the shoulder, looking down the sights
var crosshair: Control
var on_target := false
var dive := 0.0            # seconds left of the run -> prone dive
var dive_dir := Vector3.ZERO
var air_time := 0.0
var _accel := Vector2.ZERO         # ground acceleration, the velocity spring's second state (m/s², x/z)
var _turn_vel := 0.0               # facing spring's turning speed (rad/s)
var _look_goal := NAN              # yaw the keys point to this tick (NAN: none)
var _pose := Vector3.ZERO          # smoothed (spine pitch, body bank, body tip) from RunInertia.lean
var _look := 0.0                   # smoothed head turn toward where the body is about to go (rad)
var idle_time := 0.0       # seconds spent standing still (drives the waiting animations)
var talking := false
var bubble: Label3D
const ONE_PRESS := ["switch_seat", "jump", "crouch", "prone", "lie", "pickup", "shoot", "talk", "punch",
	"next_weapon", "prev_weapon", "repair","emote_1", "emote_2", "emote_3", "emote_4", "emote_5", "emote_6", "emote_7", "emote_8", "emote_9", "emote_0"]
## Character choice: three genders.
const GENDERS := ["male", "female", "neutral"]
const GENDER_LABELS := { "male": "Male", "female": "Female", "neutral": "Non-binary" }
const BodyFix := preload("res://scripts/body_fix.gd")
const Blood := preload("res://scripts/blood.gd")
const HitZones := preload("res://scripts/hit_zones.gd")
## Health: explosions, cars and long falls hurt; it creeps back after a few quiet seconds.
## At zero you black out where you are and come round on your feet with full health.
const MAX_HEALTH := 100.0
const REGEN_DELAY := 6.0       # seconds without a new hurt before health returns
const REGEN_RATE := 4.0        # health per second
const SAFE_FALL := 10.0        # m/s of fall speed that does no harm (about a 5 m drop)
var health := MAX_HEALTH
var knocked_out := false
var _since_hurt := 99.0
var _hurt_flash := 0.0
var _health_shown := MAX_HEALTH   # the pale part of the bar that trails the real value
var _fall_speed := 0.0
var health_bar: Control
var hurt_fx: ColorRect
var _hurt_mat: ShaderMaterial
var blackout_label: Label
## How the character carries itself: the standing and walking clips, what it does when left
## standing a while, and its walking and running speeds (m/s).
const STYLE := { "idle": "Idle", "walk": "Walk", "waits": ["Wait_LookAround", "Idle_TalkingPhone"],
	"walk_speed": WALK_SPEED, "run_speed": RUN_SPEED }
var style: Dictionary = STYLE
var gender := "male"
var menu: Control
const PUNCHES := ["Punch_Jab", "Punch_Cross", "Punch_Hook", "Punch_Uppercut"]
const PUNCH_SPEED := 1.6   # punch clips play this much faster than authored; the hit and the combo timing follow
## number key -> emote clip ("Dance" loops until you move)
const EMOTES := { "1": "Emote_Laugh", "2": "Emote_Wave", "3": "Emote_Cheer", "4": "Yes", "5": "Idle_No",
	"6": "Emote_Sad", "7": "Emote_Angry", "8": "Emote_Surprise", "9": "Emote_Shrug", "0": "Dance" }
var combo := 0
var combo_window := 1.1
var since_attack := 99.0   # seconds since the last punch started
var attack_buffer := ""    # a punch pressed during the previous one
var buffer_time := 0.0
var blocking := false
var emote := ""
var emote_left := 0.0
var vehicle: Node3D        # the car we are in, if any
var seat_side := 1         # which seat: 1 behind the wheel, -1 the passenger seat
var seat_at := 1.0         # eases towards seat_side while sliding across the car
var slide_wait := 0.0      # a moment settled in the seat before sliding across
var body_fix := BodyFix.new()
var big_map: Control
var speed_fx: ColorRect
var _speed_mat: ShaderMaterial
var _car_speed := 0.0
var _car_accel := 0.0
var bailing := false       # jumping out of a moving car
var bail_drag := 6.0
var auto_on := false       # walking by itself to a spot (a door handle, a car door)
var auto_target := Vector3.ZERO
var auto_yaw := 0.0
var auto_time := 0.0
signal auto_arrived
var scripted := false      # true while an enter / exit sequence plays
var _queued := {}          # one-press actions received since the last physics tick
const DEBUG_LOG := false
var _logf: FileAccess
var _last_state := ""

var model: Node3D
@onready var pivot: Node3D = $CameraPivot
@onready var arm: SpringArm3D = $CameraPivot/SpringArm
@onready var collision: CollisionShape3D = $Collision
var anim: AnimationPlayer
var skeleton: Skeleton3D
const GUN_AT := Vector3(-0.028, 0.06, 0.035)
const GUN_TURN := Basis(Vector3.BACK, PI)        # how the pistol sits in hand_r (with Basis.from_euler(-PI/2, 0, 0) before it)
const PISTOL_TRUE_MAX := 0.6                     # the furthest (rad) the arm is turned to put the barrel on the crosshair
var _aim_point := Vector3.ZERO                   # where the crosshair is, in the world (from _update_crosshair)
var gun: Node3D
var gun_slide: Node3D
var gun_muzzle: Node3D
var flash: Node3D             # scripts/muzzle_flash.gd on the gun's muzzle
var gun_sound: AudioStreamPlayer3D
var reload_sound: AudioStreamPlayer3D
var dry_sound: AudioStreamPlayer3D    # the click of an empty gun
const Footsteps := preload("res://scripts/footsteps.gd")
const RunInertia := preload("res://scripts/run_inertia.gd")
const MMDriver := preload("res://scripts/mm_driver.gd")
const MMRig := preload("res://scripts/mm_rig.gd")
var mm: Node                       # motion matching (scripts/mm_driver.gd)
var _mm_wanted := Vector3.ZERO     # last tick's asked-for ground velocity, for the motion matching
var footsteps: Footsteps      # the level sets its world (what the ground is made of)
const Weapons := preload("res://scripts/weapons.gd")
const GunMenu := preload("res://scripts/gun_menu.gd")
const MuzzleFlash := preload("res://scripts/muzzle_flash.gd")
var gun_menu: Control         # G: the row of guns to pick from, and the gun-in-hand card
var guns := Weapons.new()     # which gun is out, its ammo, reload and recoil
var _recoil := Vector2.ZERO   # camera climb still to come (pitch, yaw): each kick eases in over a few frames
var _recoil_back := 0.0       # how far the aim settles back down once the trigger is let go
var _burst := 0               # shots in this burst: a long burst climbs harder
var _drift := 0.0             # which way the burst wanders sideways
var _since_shot := 1.0
var _shake := 0.0             # a short tremble of the camera on each shot
var hud: Label
var speedo: Control
var minimap: Control
var dof: CameraAttributesPractical
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


func set_character(new_gender: String) -> void:
	## Swap the body (male / female / neutral).
	var yaw := model.rotation.y if model != null else PI
	if model != null:
		if gun != null:
			gun.get_parent().queue_free()
		remove_child(model)
		model.queue_free()
	gender = new_gender
	# the pack's own character, unchanged and without clothes (bystanders keep the dressed files)
	model = (load("res://assets/character_%s_bare.glb" % gender) as PackedScene).instantiate()
	model.name = "Model"
	add_child(model)
	model.rotation.y = yaw
	anim = _find(model, "AnimationPlayer")
	skeleton = _find(model, "Skeleton3D")
	for n in model.find_children("Icosphere*", "", true, false):
		n.queue_free()               # helper sphere that ships inside the asset file
	var showing := []
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		if mi.visible and (mi as MeshInstance3D).skin != null:
			showing.append(mi)
	body_fix.setup(skeleton, showing)                       # measured for this body
	footsteps.setup(self, skeleton, model)                  # this body's feet
	if mm != null:
		mm.attach(skeleton)                                 # motion capture and ground-following feet
	anim.mixer_applied.connect(_after_animation)
	_build_gun()
	current_anim = ""
	anim.speed_scale = 1.0
	_play("Drive_Car" if vehicle != null else "Idle", 0.0)


func _ready() -> void:
	add_to_group("player")
	collision_mask |= 16                 # bystanders are solid to us
	_register_inputs()
	Blood.warm()                         # draw the blood textures now, not on the first shot
	footsteps = Footsteps.new()          # a step for each foot coming down, by what it lands on
	footsteps.name = "Footsteps"
	add_child(footsteps)
	mm = MMDriver.new()                  # walking and running posed from motion capture
	mm.name = "MotionMatching"
	add_child(mm)
	mm.setup(self)
	set_character(gender)
	# Godot's importer turns "X_Loop" clips into a looping animation named "X".
	arm.add_excluded_object(get_rid())
	collision.shape = collision.shape.duplicate()
	_build_hud()
	_build_menu()
	bubble = Label3D.new()
	bubble.text = ". . ."
	bubble.font_size = 96
	bubble.outline_size = 24
	bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	bubble.no_depth_test = true
	bubble.position = Vector3(0, 2.15, 0)
	bubble.pixel_size = 0.004
	bubble.visible = false
	add_child(bubble)
	# long lens; the miniature / diorama blur in front of and behind the character is off (set
	# both *_enabled to true to bring it back)
	dof = CameraAttributesPractical.new()
	dof.dof_blur_far_enabled = false
	dof.dof_blur_far_distance = 14.0
	dof.dof_blur_far_transition = 10.0
	dof.dof_blur_near_enabled = false
	dof.dof_blur_near_distance = 3.0
	dof.dof_blur_near_transition = 2.0
	dof.dof_blur_amount = 0.07
	(arm.get_node("Camera") as Camera3D).attributes = dof
	arm.rotation.x = -0.5
	model.rotation.y = PI            # start facing away from the camera
	_show_menu(true)


func _just(action: String) -> bool:
	return _queued.has(action)


func _unhandled_input(event: InputEvent) -> void:
	if _gun_menu_input(event):
		return
	# One-press actions are collected from events, so even a very short tap is never missed.
	if aim_toggle and event.is_action_pressed("aim") and not menu.visible and vehicle == null:
		aim_latched = not aim_latched
	for a in ONE_PRESS:
		if event.is_action_pressed(a):
			_queued[a] = true
			_log("press " + a)
	if event.is_action_pressed("big_map") and big_map.texture != null and not menu.visible:
		big_map.visible = not big_map.visible
	if big_map.visible and event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		big_map.step_zoom(1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
	if event.is_action_pressed("character_menu") and not scripted:
		_show_menu(not menu.visible)
	elif menu.visible:
		pass
	elif event.is_action_pressed("toggle_mouse"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _physics_process(delta: float) -> void:
	# footsteps: only on our own feet on the ground (walking up to a car door counts, sitting in it does not);
	# running is louder, creeping quieter
	footsteps.active = is_on_floor() and vehicle == null and not menu.visible and not bailing and not knocked_out \
		and (auto_on or not scripted) and (stance == Stance.STAND or stance == Stance.CROUCH) and dive <= 0.0
	footsteps.gait_db = (-7.0 if stance == Stance.CROUCH else 0.0) \
		+ clampf((Vector2(velocity.x, velocity.z).length() - WALK_SPEED) * 0.5, 0.0, 2.0)
	# motion matching (scripts/mm_driver.gd) poses running (and its stops and turns); walking and
	# everything else keep the game's own clips
	var mm_free := vehicle == null and not scripted and not bailing and not menu.visible and not auto_on \
		and not knocked_out and health > 0.0 and stance == Stance.STAND and busy <= 0.0 and dive <= 0.0 \
		and not aiming and not blocking and emote == "" and not talking and air_time < 0.25 \
		and (Input.is_action_pressed("run") or Vector2(velocity.x, velocity.z).length() > 2.2)   # running only: walking keeps the game's Walk
	mm.tick(delta, mm_free, _mm_wanted)
	if menu.visible or vehicle != null or scripted or bailing:      # no sights here: camera back to normal
		aim_blend = 0.0
		aim_latched = false
		crosshair.visible = false
		guns.update_scope(0.0, get_viewport().get_visible_rect().size)
		arm.position.x = move_toward(arm.position.x, 0.0, 3.0 * delta)
		if vehicle == null or scripted or menu.visible:
			(arm.get_node("Camera") as Camera3D).fov = move_toward((arm.get_node("Camera") as Camera3D).fov, 38.0, 40.0 * delta)
			_speed_look(0.0, 0.0, delta)
	if menu.visible or vehicle != null or scripted or bailing or auto_on:   # no running momentum or lean outside free movement
		_accel = Vector2.ZERO
		_turn_vel = 0.0
		_look = 0.0
		if _pose != Vector3.ZERO and vehicle == null:
			model.rotation.x = 0.0
			model.rotation.z = 0.0
		_pose = Vector3.ZERO
	if menu.visible:                     # choosing a character: stand still, face the camera
		var to_cam: Vector3 = arm.get_node("Camera").global_position - global_position
		if vehicle == null:
			model.rotation.y = lerp_angle(model.rotation.y, atan2(to_cam.x, to_cam.z), 6.0 * delta)
		arm.spring_length = move_toward(arm.spring_length, 3.6, 9.0 * delta)
		dof.dof_blur_far_distance = arm.spring_length + 7.0
		velocity = Vector3.ZERO
		if vehicle != null:
			var seat: Transform3D = vehicle.seat(seat_side)
			global_position = seat.origin
			model.global_transform = Transform3D(seat.basis, seat.origin)
			_play("Drive_Car" if seat_side == 1 else "Car_Sit", 0.3)
		else:
			_play(style.idle, 0.3)
		_queued.clear()
		return
	if bailing:                          # thrown clear of a moving car: tumble along the ground, slowing down
		var flat := Vector3(velocity.x, 0, velocity.z).move_toward(Vector3.ZERO, bail_drag * delta)
		velocity = Vector3(flat.x, velocity.y - gravity * delta, flat.z)
		move_and_slide()
		_update_collision(delta)
		_update_hud()
		_queued.clear()
		return
	if auto_on:                          # walking to a spot on its own: real steps, turning as it goes
		auto_time += delta
		var to := auto_target - global_position
		to.y = 0
		var dist := to.length()
		if dist > 0.07 and auto_time < 5.0:
			var heading := to / dist
			var pace := minf(WALK_SPEED, dist * 5.0 + 0.35)
			velocity = Vector3(heading.x * pace, velocity.y - gravity * delta, heading.z * pace)
			if is_on_floor():
				velocity.y = 0.0
			model.rotation.y = lerp_angle(model.rotation.y, atan2(heading.x, heading.z), 9.0 * delta)
			move_and_slide()
			_play(style.walk, 0.2)
			anim.speed_scale = clampf(pace / 1.0, 0.5, 1.6)
		else:
			velocity = Vector3.ZERO
			model.rotation.y = lerp_angle(model.rotation.y, auto_yaw, 9.0 * delta)
			anim.speed_scale = 1.0
			_play(style.idle, 0.25)
			if absf(angle_difference(model.rotation.y, auto_yaw)) < 0.05:
				model.rotation.y = auto_yaw
				auto_on = false
				auto_arrived.emit()
		_update_collision(delta)
		_update_hud()
		_queued.clear()
		return
	if vehicle != null and not scripted:  # in the car: ride along with it; the car reads the keys itself
		# which seat: slide across when asked (H), with a little hop over the middle
		# sliding across: seated exactly as at the wheel, the body just moves sideways along the bench
		if slide_wait > 0.0:
			slide_wait -= delta
		else:
			seat_at = move_toward(seat_at, float(seat_side), delta * 1.4)
		var across := smoothstep(0.0, 1.0, (1.0 - seat_at) * 0.5)             # 0 = driver's seat, 1 = passenger's
		var sa: Transform3D = vehicle.seat(1)
		var sb: Transform3D = vehicle.seat(-1)
		var at := sa.origin.lerp(sb.origin, across)
		global_position = at
		model.global_transform = Transform3D(sa.basis, at)                    # lean and tilt with the car
		var at_wheel := seat_at > 0.97
		vehicle.driver = self if at_wheel else null
		var resting := absf(seat_at - float(seat_side)) < 0.02 and seat_side == -1
		_play("Car_Sit" if resting else "Drive_Car", 0.3)
		velocity = Vector3.ZERO
		var settled := absf(seat_at - float(seat_side)) < 0.02
		if _just("switch_seat") and settled:
			seat_side = -seat_side
			slide_wait = 0.0
			if vehicle.linear_velocity.length() > 1.0:
				vehicle.coasting = true                                  # nobody at the wheel: it rolls on
		# the feel of speed: the lens widens, the camera drops back under acceleration and shakes, the edges smear
		var fwd_speed: float = vehicle.linear_velocity.dot(vehicle.global_transform.basis.z)
		_car_accel = lerpf(_car_accel, (fwd_speed - _car_speed) / maxf(delta, 0.001), 4.0 * delta)
		_car_speed = fwd_speed
		_speed_look(absf(fwd_speed) * 3.6, _car_accel, delta)
		dof.dof_blur_far_distance = 60.0
		if _just("pickup") and settled:
			if vehicle.linear_velocity.length() < 2.0:
				_exit_car()
			else:
				_bail_out()
		elif _just("repair"):
			vehicle.repair()
		_update_hud()
		_queued.clear()
		return
	if scripted:                         # in the middle of an enter / exit / door sequence
		velocity = Vector3.ZERO
		_update_hud()
		_queued.clear()
		return
	if health <= 0.0 and not knocked_out:   # hurt while busy with something else (a jump from the car)
		_collapse()
		_queued.clear()
		return
	busy = maxf(busy - delta, 0.0)
	dive = maxf(dive - delta, 0.0)
	since_attack += delta
	buffer_time = maxf(buffer_time - delta, 0.0)
	land_time = maxf(land_time - delta, 0.0)
	var on_floor := is_on_floor()
	if not on_floor:
		velocity.y -= gravity * delta

	# camera-relative move direction
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dir := (pivot.global_transform.basis * Vector3(input.x, 0, input.y))
	dir.y = 0
	dir = dir.normalized() if dir.length() > 0.01 else Vector3.ZERO

	# talking: T toggles it while standing; anything else ends it
	var calm := stance == Stance.STAND and on_floor and busy <= 0.0 and dir == Vector3.ZERO and not _aim_wanted()
	if _just("talk") and calm:
		talking = not talking
	elif talking and (not calm or _queued.size() > 0):
		talking = false
	bubble.visible = talking
	# emotes: number keys; any movement or other key ends them
	var picked := ""
	for k in EMOTES:
		if _just("emote_" + k):
			picked = EMOTES[k]
	if picked != "" and calm:
		emote = picked
		talking = false
		emote_left = INF if picked == "Dance" else anim.get_animation(picked).length
		current_anim = ""
	elif emote != "" and (not calm or _queued.size() > 0 or Input.is_action_pressed("block")):
		emote = ""
	emote_left -= delta
	if emote_left <= 0.0:
		emote = ""
	idle_time = idle_time + delta if calm and not talking and emote == "" else 0.0
	# punches: remember a press made during the previous strike so combos chain
	if _just("punch") and _aim_wanted():
		_reload()                                # R with the sights up reloads instead of punching
	elif _just("punch"):
		attack_buffer = "punch"
		buffer_time = 0.45
	if buffer_time <= 0.0:
		attack_buffer = ""
	blocking = Input.is_action_pressed("block") and stance == Stance.STAND and on_floor and busy <= 0.0

	if busy <= 0.0:
		_handle_actions(on_floor, dir)
	aiming = _aim_wanted() and on_floor and stance != Stance.LIE and dive <= 0.0
	_weapon_actions(delta)

	# horizontal speed
	var speed := 0.0
	if busy <= 0.0 and stance != Stance.LIE:
		match stance:
			# running tops out at the motion capture's own top speed (faster would slide the feet)
			Stance.STAND: speed = 0.0 if blocking else (minf(style.run_speed as float, MMRig.TOP_SPEED) if Input.is_action_pressed("run") and not aiming else (WALK_SPEED if aiming else (style.walk_speed as float)))
			Stance.CROUCH: speed = CROUCH_SPEED
			Stance.PRONE: speed = 0.0 if aiming else CRAWL_SPEED
	var target := dir * speed
	if dive > 0.0:      # sliding forward on the belly, losing speed
		target = dive_dir * RUN_SPEED * (dive / DIVE_TIME)
		dir = Vector3.ZERO
	_mm_wanted = target
	# momentum (scripts/run_inertia.gd): the velocity and the facing each follow a critically damped spring
	var nimble := dive > 0.0 or stance != Stance.STAND
	var st := RunInertia.step(Vector2(velocity.x, velocity.z), _accel, Vector2(target.x, target.z), on_floor, nimble, delta)
	velocity.x = st[0].x
	velocity.z = st[0].y
	_accel = st[1]
	var hspeed := st[0].length()
	_look_goal = NAN
	if aiming or (busy > 0.0 and busy_anim.ends_with("Shoot")):
		var fwd := -pivot.global_transform.basis.z
		model.rotation.y = lerp_angle(model.rotation.y, atan2(fwd.x, fwd.z) + guns.turn(), 14.0 * delta)   # long guns: a bladed stance
		_turn_vel = 0.0
	elif dive <= 0.0 and ((dir != Vector3.ZERO and speed > 0.0) or (not nimble and busy <= 0.0 and hspeed > 1.0)):
		# toward the keys; with none held, where it is still sliding. The head looks there first.
		var goal := atan2(dir.x, dir.z) if dir != Vector3.ZERO and speed > 0.0 else atan2(st[0].x, st[0].y)
		var f := RunInertia.face(model.rotation.y, _turn_vel, goal, hspeed, delta)
		model.rotation.y = f.x
		_turn_vel = f.y
		_look_goal = goal
	else:
		_turn_vel = 0.0
	# running: the motion-captured body turns by itself (pivots, curves), so face as it does. While it
	# fades out into a walk, the body turns on its own and the capture follows it.
	# Running follows the capture only while it turns toward where the keys point (a quick pivot);
	# a stretch of capture that curves the other way is not followed.
	var running_gait := Input.is_action_pressed("run") or hspeed > 2.2
	var toward_keys := Vector2(_mm_wanted.x, _mm_wanted.z).length() > 0.1
	var keys_yaw := atan2(_mm_wanted.x, _mm_wanted.z)
	var ghost_closer: bool = not toward_keys or absf(angle_difference(mm.facing(), keys_yaw)) <= absf(angle_difference(model.rotation.y, keys_yaw)) + 0.03
	if mm.weight > 0.0 and running_gait and ghost_closer:
		model.rotation.y = lerp_angle(model.rotation.y, mm.facing(), mm.weight)
	elif mm.weight > 0.0:
		mm.follow_facing(model.rotation.y)
	# aiming: the camera comes in over the right shoulder and zooms, the upper body follows the sights
	aim_blend = move_toward(aim_blend, 1.0 if aiming else 0.0, 5.0 * delta)
	var ease_aim := smoothstep(0.0, 1.0, aim_blend)
	arm.spring_length = move_toward(arm.spring_length, lerpf(7.0, 3.3, ease_aim), 14.0 * delta)
	arm.position.x = lerpf(0.0, 0.8, ease_aim)
	(arm.get_node("Camera") as Camera3D).fov = lerpf(38.0, guns.current().fov, ease_aim)   # each gun has its own lens
	dof.dof_blur_far_distance = lerpf(arm.spring_length + 7.0, 80.0, ease_aim)
	_update_crosshair()
	if guns.update_scope(aim_blend, get_viewport().get_visible_rect().size):
		crosshair.visible = false                # the scope has its own cross hairs
		dof.dof_blur_far_distance = 400.0

	_fall_speed = -velocity.y
	_move_with_steps(delta)
	if is_on_wall():
		_accel = Vector2.ZERO                    # stopped by a wall: the spring must not wind up against it
	# the body answers the acceleration: spine forward setting off and back braking, banked into curves,
	# head level and looking where it is about to go (bones in _run_pose, after the animation)
	var free := is_on_floor() and stance == Stance.STAND and not aiming and not blocking and busy <= 0.0
	var pose := RunInertia.lean(_accel, model.rotation.y, Vector2(velocity.x, velocity.z).length()) if free else Vector3.ZERO
	var look := RunInertia.look(model.rotation.y, _look_goal) if free and not is_nan(_look_goal) else 0.0
	var k := minf(1.0, 12.0 * delta)
	var made_up: float = 1.0 - mm.weight          # the motion capture leans and looks by itself
	_pose = _pose.lerp(pose * made_up, k)
	_look = lerpf(_look, look * made_up, k)
	model.rotation.z = _pose.y
	model.rotation.x = _pose.z
	if is_on_floor() and not was_on_floor and _fall_speed > SAFE_FALL:
		hurt((_fall_speed - SAFE_FALL) * 9.0, global_position + Vector3.DOWN, false, false)   # at zero: down next tick
	if _check_cars(delta):
		_queued.clear()
		return

	air_time = 0.0 if was_on_floor else air_time + delta
	if is_on_floor() and not was_on_floor and air_time > 0.15:
		footsteps.land(_fall_speed)              # both feet at once, harder the further the fall
	if is_on_floor() and not was_on_floor and stance == Stance.STAND and air_time > 0.15:
		land_time = 0.25
		_play("Jump_Land", 0.1)
	was_on_floor = is_on_floor()
	_update_animation(dir, speed)
	_update_collision(delta)
	_update_hud()
	_queued.clear()
	var state_text := "%s %s aim=%s items=%d" % [Stance.keys()[stance], current_anim, aiming, items]
	if state_text != _last_state:
		_last_state = state_text
		_log("state " + state_text)


func _handle_actions(on_floor: bool, dir: Vector3) -> void:
	if not on_floor:
		return
	if attack_buffer != "" and stance == Stance.STAND:
		_punch()
		attack_buffer = ""
		return
	if stance == Stance.LIE:
		if _just("lie") or _just("jump") or dir != Vector3.ZERO:
			stance = Stance.STAND
			_one_shot("Lie_GetUp", 0.15)
		return
	if _just("lie"):
		stance = Stance.LIE
		_one_shot("Lie_Down", 0.2)
		return
	if _just("crouch"):
		var running := stance == Stance.STAND and Input.is_action_pressed("run") and dir != Vector3.ZERO
		if running:      # crouch while running = dive to prone
			stance = Stance.PRONE
			dive = DIVE_TIME
			dive_dir = dir
			model.rotation.y = atan2(dir.x, dir.z)
		else:
			stance = Stance.STAND if stance == Stance.CROUCH else Stance.CROUCH
	elif _just("prone"):
		stance = Stance.STAND if stance == Stance.PRONE else Stance.PRONE
	elif _just("jump"):
		if stance == Stance.STAND:
			velocity.y = JUMP_VELOCITY
			_play("Jump_Start", 0.1)
		else:
			stance = Stance.STAND      # Space also stands up from crouch / prone
	elif _just("pickup"):
		_try_pickup()
	elif _just("shoot"):
		_shoot()


func _update_animation(dir: Vector3, speed: float) -> void:
	if busy > 0.0:
		return
	gun.visible = aiming
	var hspeed := Vector2(velocity.x, velocity.z).length()
	# still carried along by a run after the keys are let go, or braking to turn back: the legs keep going
	var moving := (dir != Vector3.ZERO and speed > 0.0) or (stance == Stance.STAND and not blocking and hspeed > 0.9)
	if not is_on_floor():
		if velocity.y < 2.0 or current_anim != "Jump_Start":
			_play("Jump", 0.2)
		return
	if land_time > 0.0 and not moving:
		return
	match stance:
		Stance.STAND:
			if blocking: _play("Guard", 0.12)
			elif aiming: _play("Aim_Walk" if moving else "Pistol_Idle", 0.15)
			elif emote != "" and not moving: _play(emote, 0.2)
			elif not moving: _play(_idle_clip(), 0.5)
			elif hspeed > (style.walk_speed as float) + (0.3 if current_anim == "Sprint" else 0.6): _play("Sprint", 0.2)   # by real speed: first steps walk, the end of a stop walks
			else: _play(style.walk, 0.25)
		Stance.CROUCH:
			if aiming: _play("Crouch_Aim_Fwd" if moving else "Crouch_Aim", 0.15)
			else: _play("Crouch_Fwd" if moving else "Crouch_Idle")
		Stance.PRONE:
			if aiming: _play("Prone_Aim", 0.2)
			else: _play("Prone_Crawl" if moving else "Prone_Idle", 0.3)
		Stance.LIE:
			_play("Lie_Idle", 0.1)
	# match playback rate to the real ground speed
	if moving and current_anim.begins_with("Walk_"):
		anim.speed_scale = clampf(hspeed / 1.0, 0.5, 1.7)
	else:
		anim.speed_scale = clampf(hspeed / ANIM_SPEED[current_anim], 0.5, 1.6) if ANIM_SPEED.has(current_anim) and moving else 1.0


func _idle_clip() -> String:
	## Standing still: this type's own stance, then its own habits (stretching, the phone, the watch...).
	if talking:
		return "Idle_Talking"
	var waits: Array = style.waits
	var t := fmod(idle_time, 26.0)
	var first := anim.get_animation(waits[0]).length
	if t >= 5.0 and t < 5.0 + minf(first, 6.0):
		return waits[0]
	if t >= 15.0 and t < 15.0 + minf(anim.get_animation(waits[1]).length, 7.0):
		return waits[1]
	return style.idle


func _punch() -> void:
	## One key, a chain of different strikes: each press within a second continues the combo.
	if since_attack > combo_window:
		combo = 0
	var clip: String = PUNCHES[combo % PUNCHES.size()]
	combo += 1
	since_attack = 0.0
	_one_shot(clip, 0.06)
	anim.speed_scale = PUNCH_SPEED
	var length := anim.get_animation(clip).length / PUNCH_SPEED   # real seconds the strike takes
	combo_window = length + 0.6   # press again within this time to continue the combo
	busy = length * 0.74          # the next strike may start before this one fully recovers
	await get_tree().create_timer(length * 0.42).timeout
	var fwd := Vector3(sin(model.rotation.y), 0, cos(model.rotation.y))
	for t in get_tree().get_nodes_in_group("target"):
		var to: Vector3 = t.global_position - global_position
		if to.length() < 1.7 and fwd.dot(to.normalized()) > 0.3:
			t.apply_central_impulse(fwd * 5.0 + Vector3.UP * 2.0)
	for n in get_tree().get_nodes_in_group("npc"):
		var to_n: Vector3 = n.global_position - global_position
		if to_n.length() < 1.5 and fwd.dot(to_n.normalized()) > 0.35:
			n.hit(global_position, 1.0, clip.trim_prefix("Punch_").to_lower(), fwd)   # each punch lands its own way (npc.gd PUNCH_REACT)


func _walk_to(spot: Vector3, face_yaw: float) -> void:
	## Walk there on foot (animated, turning toward the spot), then turn to face `face_yaw`.
	auto_target = spot
	auto_yaw = face_yaw
	auto_time = 0.0
	auto_on = true
	await auto_arrived


func _begin_scripted() -> void:
	scripted = true
	stance = Stance.STAND
	emote = ""
	talking = false
	blocking = false
	bubble.visible = false
	gun.visible = false
	anim.speed_scale = 1.0
	current_anim = ""


func _use_door(door: Node3D) -> void:
	## Walk up to the handle, grip it, turn it, and push the door open (or pull it shut).
	_begin_scripted()
	var spot: Transform3D = door.stand_spot(global_position)
	var facing := -spot.basis.z
	await _walk_to(spot.origin, atan2(facing.x, facing.z))
	_play("Door_Open", 0.15)
	await get_tree().create_timer(0.72).timeout          # the hand has gripped and turned the handle
	door.toggle(global_position)
	await get_tree().create_timer(anim.get_animation("Door_Open").length - 0.8).timeout
	_play(style.idle, 0.3)
	scripted = false


func _clip_len(clip: String) -> float:
	return anim.get_animation(clip).length


func _enter_car(car: Node3D, side := 0) -> void:
	## Walk to the nearer front door, pull it open, step in (outside leg last), sit, pull the door shut.
	## From the passenger side the same moves are mirrored, and then you slide across to the wheel.
	if side == 0:
		side = car.nearest_side(global_position)
	if car.occupant != null:                              # somebody else's car: they are pulled out and run
		get_tree().call_group("traffic", "evict", car, global_position)
	var sfx := "" if side == 1 else "_Right"
	_begin_scripted()
	var spot: Vector3 = car.door_spot(side)
	var to_car: Vector3 = car.seat(side).origin - spot
	await _walk_to(spot, atan2(to_car.x, to_car.z))
	_play("Car_Door_Open" + sfx, 0.15)
	await get_tree().create_timer(0.6).timeout           # the hand is on the handle
	car.set_door(true, side)
	await get_tree().create_timer(_clip_len("Car_Door_Open") - 0.75).timeout
	collision.disabled = true
	arm.add_excluded_object(car.get_rid())
	var seat: Transform3D = car.seat(side)
	var seat_yaw := atan2(seat.basis.z.x, seat.basis.z.z)
	_play("Car_Enter" + sfx, 0.2)
	var tw := create_tween().set_parallel()
	tw.tween_property(model, "rotation:y", model.rotation.y + angle_difference(model.rotation.y, seat_yaw), 0.8).set_trans(Tween.TRANS_SINE)
	tw.tween_property(self, "global_position", seat.origin, 0.95).set_delay(0.3).set_trans(Tween.TRANS_SINE)
	await get_tree().create_timer(_clip_len("Car_Enter") - 0.1).timeout
	_play("Car_Door_Close" + sfx, 0.15)
	await get_tree().create_timer(0.42).timeout          # the hand has the door
	car.set_door(false, side)
	await get_tree().create_timer(_clip_len("Car_Door_Close") - 0.5).timeout
	_play("Drive_Car", 0.2)                              # the same seated pose as the driver, then over to the wheel
	vehicle = car
	seat_at = float(side)
	slide_wait = 0.35
	seat_side = 1                                        # from the passenger door: slide over to the wheel
	if side == 1:
		car.driver = self
	scripted = false


func _exit_car() -> void:
	## Push the door open from the seat, swing the legs out and stand up beside the car; push it shut.
	## Leaves by the door of the seat you are in.
	scripted = true
	var car := vehicle
	var side := seat_side
	var sfx := "" if side == 1 else "_Right"
	car.driver = null
	vehicle = null
	_speed_look(0.0, 0.0, 1.0)
	var seat: Transform3D = car.seat(side)
	global_position = seat.origin
	var yaw := atan2(seat.basis.z.x, seat.basis.z.z)
	model.global_transform = Transform3D(Basis(Vector3.UP, yaw), model.global_position)
	current_anim = "Car_Door_Close" + sfx
	anim.speed_scale = 1.0
	anim.play_backwards("Car_Door_Close" + sfx, 0.15)    # reach to the door, push it out
	await get_tree().create_timer(0.45).timeout
	car.set_door(true, side)
	await get_tree().create_timer(_clip_len("Car_Door_Close") - 0.55).timeout
	var spot: Vector3 = car.door_spot(side) + Vector3(0, 0.03, 0)
	var away := car.global_position - spot                # ends facing the car, as when getting in
	current_anim = "Car_Enter" + sfx
	anim.play_backwards("Car_Enter" + sfx, 0.15)
	var tw := create_tween().set_parallel()
	tw.tween_property(self, "global_position", spot, 0.95).set_delay(0.45).set_trans(Tween.TRANS_SINE)
	tw.tween_property(model, "rotation:y", yaw + angle_difference(yaw, atan2(away.x, away.z)), 0.8).set_delay(0.85).set_trans(Tween.TRANS_SINE)
	await get_tree().create_timer(_clip_len("Car_Enter") - 0.05).timeout
	arm.remove_excluded_object(car.get_rid())
	collision.disabled = false
	velocity = Vector3.ZERO
	current_anim = ""
	_play(style.idle, 0.3)
	car.set_door(false, side)
	seat_side = 1
	seat_at = 1.0
	scripted = false


func _bail_out() -> void:
	## Jump out of the moving car. Below about 25 km/h: a shoulder roll back onto the feet.
	## Faster: hit the ground, slide to a stop, lie there a moment, then get up.
	scripted = true
	var car := vehicle
	var v: Vector3 = car.linear_velocity
	var speed := v.length()
	var out: Vector3 = car.global_transform.basis.x * float(seat_side)   # out of the door beside this seat
	car.driver = null
	car.coasting = true
	car.set_door(true, seat_side)
	vehicle = null
	global_position = car.door_spot(seat_side) + out * 0.4 + Vector3(0, 0.2, 0)
	seat_side = 1
	seat_at = 1.0
	arm.remove_excluded_object(car.get_rid())
	collision.disabled = false
	add_collision_exception_with(car)
	velocity = v * 0.85 + out * 2.5
	var travel := Vector3(velocity.x, 0, velocity.z).normalized()
	current_anim = ""
	anim.speed_scale = 1.0
	var hard := speed > 7.0
	if hard:
		stance = Stance.LIE                                    # low capsule while down
		bail_drag = 7.0
		model.global_transform = Transform3D(Basis(Vector3.UP, atan2(-travel.x, -travel.z)), model.global_position)   # falls back along the travel
		_play("Death01", 0.1)
		anim.speed_scale = 1.5
	else:
		stance = Stance.STAND
		bail_drag = 5.0
		model.global_transform = Transform3D(Basis(Vector3.UP, atan2(travel.x, travel.z)), model.global_position)
		_play("Roll", 0.08)
	bailing = true
	await get_tree().create_timer(anim.get_animation("Death01" if hard else "Roll").length / anim.speed_scale).timeout
	if is_instance_valid(car):
		car.set_door(false)
	if hard:
		while Vector2(velocity.x, velocity.z).length() > 0.3:   # keep sliding until it runs out
			await get_tree().physics_frame
		await get_tree().create_timer(0.6).timeout             # lie still for a moment
		bailing = false
		velocity = Vector3.ZERO
		anim.speed_scale = 1.0
		# the get-up clip starts with the body about 0.3 m nearer the origin than the fall ends
		var back := Vector3(sin(model.rotation.y), 0, cos(model.rotation.y))
		global_position -= back * 0.32
		stance = Stance.STAND
		_play("Lie_GetUp", 0.25)
		await get_tree().create_timer(anim.get_animation("Lie_GetUp").length - 0.1).timeout
	bailing = false
	velocity = Vector3.ZERO
	stance = Stance.STAND
	if is_instance_valid(car):
		remove_collision_exception_with(car)
	current_anim = ""
	_play(style.idle, 0.25)
	scripted = false


func blast(from: Vector3, car: Node3D) -> void:
	## Caught by an explosion: hurt by how close it was, thrown away from it, lands on the back,
	## lies a moment, gets up (or blacks out first if it was too much).
	var near := clampf(1.3 - global_position.distance_to(from) / 8.0, 0.4, 1.0)
	hurt(lerpf(15.0, 100.0, (near - 0.4) / 0.6), from, true, false)
	if bailing:
		return
	var away := global_position - from
	away.y = 0.0
	away = away.normalized() if away.length() > 0.1 else Vector3.BACK
	_thrown(away * 11.0 * near + Vector3(0, 5.0 * near, 0), car)


func _thrown(push: Vector3, car: Node3D) -> void:
	## Knocked off the feet with this velocity: flies, lands on the back, slides to a stop, lies a moment,
	## then gets up - or, with no health left, blacks out there first.
	scripted = true
	if vehicle != null:
		vehicle = null
		global_position = car.door_spot(seat_side) + Vector3(0, 0.3, 0)
		seat_side = 1
		seat_at = 1.0
		arm.remove_excluded_object(car.get_rid())
		collision.disabled = false
	add_collision_exception_with(car)
	var away := Vector3(push.x, 0, push.z)
	away = away.normalized() if away.length() > 0.1 else Vector3.BACK
	velocity = push
	stance = Stance.LIE
	aiming = false
	gun.visible = false
	bail_drag = 6.0
	model.global_transform = Transform3D(Basis(Vector3.UP, atan2(-away.x, -away.z)), model.global_position)
	current_anim = ""
	_play("Death01", 0.08)
	anim.speed_scale = 1.5
	bailing = true
	await get_tree().create_timer(anim.get_animation("Death01").length / 1.5).timeout
	var wait := 0.0
	while (Vector2(velocity.x, velocity.z).length() > 0.3 or not is_on_floor()) and wait < 6.0:
		wait += get_physics_process_delta_time()
		await get_tree().physics_frame
	await get_tree().create_timer(1.0).timeout
	bailing = false
	velocity = Vector3.ZERO
	if health <= 0.0:
		await _black_out()
	await _get_up()
	if is_instance_valid(car):
		remove_collision_exception_with(car)


func _get_up() -> void:
	## from lying on the back to standing, then back in control
	anim.speed_scale = 1.0
	var back := Vector3(sin(model.rotation.y), 0, cos(model.rotation.y))
	global_position -= back * 0.32       # the get-up clip starts about 0.3 m nearer the origin than the fall ends
	stance = Stance.STAND
	current_anim = ""
	_play("Lie_GetUp", 0.25)
	await get_tree().create_timer(anim.get_animation("Lie_GetUp").length - 0.1).timeout
	current_anim = ""
	_play(style.idle, 0.25)
	scripted = false


# ------------------------------------------------------------------ health

func hurt(amount: float, from: Vector3, bleed := true, collapse := true) -> void:
	## Take damage from something at `from`. With `collapse`, reaching zero drops you where you stand
	## (callers that throw you down themselves pass false and check `health` when you land).
	if knocked_out or amount <= 0.0 or menu.visible:
		return
	health = maxf(health - amount, 0.0)
	_since_hurt = 0.0
	_hurt_flash = clampf(_hurt_flash + 0.35 + amount / 60.0, 0.0, 1.0)
	if bleed:
		var chest := global_position + Vector3(0, 1.2 if stance == Stance.STAND else 0.5, 0)
		var away := chest - from
		Blood.spray(self, chest, away.normalized() if away.length() > 0.1 else Vector3.UP, clampf(amount / 35.0, 0.5, 1.6))
	if health <= 0.0 and collapse and not scripted and not bailing:
		_collapse()


func _collapse() -> void:
	## out of health on your feet: down where you stand, black out, come round, get up
	scripted = true
	aiming = false
	aim_latched = false
	gun.visible = false
	talking = false
	emote = ""
	velocity = Vector3.ZERO
	stance = Stance.LIE
	current_anim = ""
	_play("Death01", 0.12)
	await get_tree().create_timer(anim.get_animation("Death01").length).timeout
	await _black_out()
	await _get_up()


func _black_out() -> void:
	## the screen goes dark red, then black; health comes back and the picture returns
	knocked_out = true
	blackout_label.visible = true
	var tw := create_tween()
	tw.tween_method(func(v: float) -> void: _hurt_mat.set_shader_parameter("black", v), 0.0, 1.0, 2.2)
	await tw.finished
	await get_tree().create_timer(1.6).timeout
	health = MAX_HEALTH
	_health_shown = MAX_HEALTH
	_hurt_flash = 0.0
	blackout_label.visible = false
	var tw2 := create_tween()
	tw2.tween_method(func(v: float) -> void: _hurt_mat.set_shader_parameter("black", v), 1.0, 0.0, 1.4)
	await tw2.finished
	knocked_out = false


func _check_cars(delta: float) -> bool:
	## a car (not the one you are in) driving into you: hurt by its speed and thrown off your feet
	for car in get_tree().get_nodes_in_group("car"):
		if car == vehicle or not (car is RigidBody3D):
			continue
		var v: Vector3 = car.linear_velocity
		var speed := v.length()
		if speed < 3.5:
			continue
		var local: Vector3 = car.global_transform.affine_inverse() * (global_position + Vector3(0, 0.6, 0))
		var reach := 2.55 + speed * delta * 2.0       # look a step ahead: it must not hit us as a wall first
		if absf(local.x) < 1.15 and absf(local.z) < reach and local.y > -0.5 and local.y < 2.0:
			var side: Vector3 = car.global_transform.basis.x * (1.0 if local.x >= 0.0 else -1.0)
			hurt((speed - 3.0) * 6.5, car.global_position, true, false)
			_thrown(v * 0.85 + side * 1.5 + Vector3(0, 2.5 + speed * 0.12, 0), car)
			return true
	return false


func _try_pickup() -> void:
	## E: the nearest thing in reach - an item, a door, or the car door.
	var best: Node3D = null
	var best_d := 99.0
	for g in ["pickup", "door", "car"]:
		for it in get_tree().get_nodes_in_group(g):
			if g == "car" and it.exploded:
				continue                                 # a burnt-out wreck: nothing to get into
			var at: Vector3 = it.global_position if g == "pickup" else (it.door_spot(it.nearest_side(global_position)) if g == "car" else it.interact_point())
			var d: float = global_position.distance_to(at)
			if d < (PICKUP_RANGE if g == "pickup" else 3.5) and d < best_d:
				best = it
				best_d = d
	if best == null:
		return
	if best.is_in_group("car"):
		_enter_car(best)
		return
	if best.is_in_group("door"):
		_use_door(best)
		return
	var to := best.global_position - global_position
	model.rotation.y = atan2(to.x, to.z)
	_one_shot({ Stance.STAND: "PickUp_Table", Stance.CROUCH: "Crouch_PickUp", Stance.PRONE: "Prone_PickUp" }[stance], 0.15)
	await get_tree().create_timer(0.45).timeout
	if is_instance_valid(best):
		best.queue_free()
		items += 1
		items_changed.emit(items)


func _shoot() -> void:
	var w := guns.current()
	if not guns.can_fire():
		if guns.ammo[guns.index] <= 0 and guns.reloading <= 0.0:
			dry_sound.pitch_scale = randf_range(0.95, 1.05)
			dry_sound.play()                     # click: empty
			_reload()                            # and it reloads by itself
		return
	guns.fired()
	var reach: float = w.reach
	# face where the camera looks; shoots from the current stance
	var fwd := -pivot.global_transform.basis.z
	model.rotation.y = atan2(fwd.x, fwd.z) + guns.turn()
	gun.visible = true
	if not (aiming and w.auto):                  # held down the sights, an automatic just recoils
		var clip: String = { Stance.STAND: "Pistol_Shoot", Stance.CROUCH: "Crouch_Shoot", Stance.PRONE: "Prone_Shoot" }[stance]
		if anim.current_animation == clip:
			anim.stop(true)                      # a quick second shot starts the clip again
		_one_shot(clip, 0.08)
	var cam: Camera3D = arm.get_node("Camera")
	var from := cam.global_position
	var moving := Vector2(velocity.x, velocity.z).length() > 0.3
	var jitter := guns.spread(moving, aiming)
	var aim_dir := (-cam.global_transform.basis.z + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * jitter).normalized()
	_kick_camera(w)
	# people are hit by body part (scripts/hit_zones.gd), not by their round collision capsule:
	# the solid ray looks past them, then the bullet stops at the first arm, leg, head or body on its line
	var query := PhysicsRayQueryParameters3D.create(from, from + aim_dir * reach, 0xFFFFFFFF & ~16)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var end: Vector3 = hit.position if hit else from + aim_dir * reach
	var flesh := HitZones.find(get_tree(), from, aim_dir, from.distance_to(end))
	if not flesh.is_empty():
		hit = {}
		end = flesh.point
		flesh["power"] = w.power                 # each gun hits harder or softer (npc.gd scales the damage)
		flesh.who.bullet(flesh, global_position, aim_dir)
	if hit and hit.collider is RigidBody3D:
		hit.collider.apply_impulse(aim_dir * 6.0, hit.position - hit.collider.global_position)
	if hit and hit.collider.has_method("shot"):
		hit.collider.shot(global_position, aim_dir)
	get_tree().call_group("npc", "alarm", global_position, 1.0)       # everyone nearby hears it
	get_tree().call_group("traffic", "alarm", global_position, 1.0)
	# tyres and fuel tanks are found by a second ray (they are areas, not solid bodies)
	var parts := PhysicsRayQueryParameters3D.create(from, end + aim_dir * (0.0 if not flesh.is_empty() else 1.0), 8)
	parts.collide_with_areas = true
	parts.collide_with_bodies = false
	var part := get_world_3d().direct_space_state.intersect_ray(parts)
	if part and part.collider.has_meta("car"):
		part.collider.get_meta("car").bullet_hit(part.collider, part.position, aim_dir)
		end = part.position
	_gun_fire_fx()
	_spawn_tracer(gun_muzzle.global_position, end)


func _weapon_actions(_delta: float) -> void:
	## on foot: change guns, and fire down the sights (an automatic keeps firing while the button is held)
	if gun_menu.is_open():
		return                                    # clicking a card is not a shot
	var map_open := big_map.visible and big_map.texture != null      # (only the city sets the map up)
	if not map_open and (_just("next_weapon") or _just("prev_weapon")):
		_switch_weapon(1 if _just("next_weapon") else -1)
	if aiming and (Input.is_action_pressed("shoot") if guns.current().auto else _just("shoot")):
		_shoot()


func _kick_camera(w: Dictionary) -> void:
	## The muzzle climbs: the first shot only a little, a long burst more, wandering to one side.
	## The climb eases in (_recoil_camera) rather than jumping, and most of it settles back afterwards.
	if _since_shot > 0.3:
		_burst = 0
		_drift = randf_range(-0.6, 0.6)
	_burst += 1
	_since_shot = 0.0
	var k: float = w.kick
	_drift = clampf(_drift + randf_range(-0.45, 0.45), -1.0, 1.0)
	_recoil += Vector2(k * randf_range(0.85, 1.15) * (0.7 + 0.08 * minf(_burst, 8)), k * 0.45 * (_drift + randf_range(-0.3, 0.3)))
	_shake = minf(_shake + k * 0.35, 0.03)


func _recoil_camera(delta: float) -> void:
	_since_shot += delta
	var step := _recoil * minf(1.0, delta * 28.0)
	_recoil -= step
	arm.rotation.x = clampf(arm.rotation.x + step.x, -1.2, 0.5)
	pivot.rotation.y += step.y
	_recoil_back += step.x
	if _since_shot > 0.12 and _recoil_back > 0.0:      # trigger let go: the aim drifts most of the way back
		var back := _recoil_back * minf(1.0, delta * 8.0)
		_recoil_back -= back
		arm.rotation.x = clampf(arm.rotation.x - back * 0.85, -1.2, 0.5)
	_shake = move_toward(_shake, 0.0, delta * 0.25)
	(arm.get_node("Camera") as Camera3D).rotation.z = sin(Time.get_ticks_msec() * 0.07) * _shake


func _reload() -> void:
	if not guns.start_reload():
		return
	reload_sound.play()                          # stops by itself if the gun is put back (it goes with it)
	if stance == Stance.STAND and is_on_floor() and anim.has_animation("Pistol_Reload"):
		_one_shot("Pistol_Reload", 0.15)
		busy = minf(busy, guns.current().reload)


func _gun_menu_input(event: InputEvent) -> bool:
	## G opens the gun picker; while it is open, 1-4 take a gun, and G, Esc or the right button close it.
	## Returns true when the event was used here.
	var free := not menu.visible and vehicle == null and not scripted and not bailing
	if not gun_menu.is_open():
		if event.is_action_pressed("gun_menu") and free:
			gun_menu.open(true)
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			return true
		return false
	if event is InputEventKey and event.pressed and not event.echo:
		var n: int = event.physical_keycode - KEY_1
		if n >= 0 and n < Weapons.LIST.size():
			_pick_weapon(n)
			return true
	if event.is_action_pressed("gun_menu") or event.is_action_pressed("toggle_mouse") or \
			(event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT):
		_close_gun_menu()
		return true
	return event is InputEventKey or event is InputEventMouseButton      # nothing else gets through


func _pick_weapon(i: int) -> void:
	if i != guns.index:
		_switch_weapon(i - guns.index)
	_close_gun_menu()


func _close_gun_menu() -> void:
	if gun_menu.is_open():
		gun_menu.open(false)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _switch_weapon(step: int) -> void:
	guns.cancel_reload()
	guns.index = posmod(guns.index + step, Weapons.LIST.size())
	var shown := gun.visible
	gun.get_parent().queue_free()
	_build_gun()
	gun.visible = shown


func _spawn_tracer(from: Vector3, to: Vector3) -> void:
	## the bullet's streak: a thin bright line, about a metre long, racing out at 450 m/s
	var dist := from.distance_to(to)
	if dist < 0.3:
		return
	var m := MeshInstance3D.new()
	var s := BoxMesh.new()
	var length := minf(1.2, dist)
	s.size = Vector3(0.012, 0.012, length)
	m.mesh = s
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1, 0.92, 0.55)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.material_override = mat
	get_parent().add_child(m)
	var dir := (to - from) / dist
	var up := Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT
	var start := from + dir * length * 0.5            # its tail leaves the muzzle, its head reaches the hit
	var stop := to - dir * length * 0.5
	m.global_transform = Transform3D(Basis.looking_at(dir, up), start)
	var tw := m.create_tween()
	tw.tween_property(m, "global_position", stop, maxf(dist / 450.0, 0.016))
	tw.tween_callback(m.queue_free)


func _one_shot(anim_name: String, blend: float) -> void:
	anim.speed_scale = 1.0
	current_anim = ""
	_play(anim_name, blend)
	busy = anim.get_animation(anim_name).length - 0.05
	busy_anim = anim_name


func _play(anim_name: String, blend := 0.2) -> void:
	if current_anim == anim_name and anim.is_playing():
		return
	current_anim = anim_name
	anim.play(anim_name, blend)


func _update_collision(delta: float) -> void:
	var cap: CapsuleShape3D = collision.shape
	var h: float = CAPSULE_HEIGHT[stance]
	cap.height = move_toward(cap.height, h, 3.0 * delta)
	collision.position.y = cap.height * 0.5
	pivot.position.y = move_toward(pivot.position.y, maxf(cap.height - 0.4, 0.5), 3.0 * delta)


func _build_gun() -> void:
	## The gun out (scripts/weapons.gd) rides in the right hand: the pistol (assets/pistol.glb, built in
	## Blender - see source/pistol.blend) or a long gun (assets/weapons/, tools/build_guns.py), which the
	## left hand holds as well. All of them have their origin at the top of the grip.
	var w := guns.current()
	gun = (load(w.scene) as PackedScene).instantiate()
	if w.has("pocket"):                          # a long gun sits in the shoulder (_hold_gun), the hands reach for it
		var holder := Node3D.new()
		add_child(holder)
		holder.add_child(gun)
		gun.scale = Vector3.ONE * (w.size as float)
	else:
		var attach := BoneAttachment3D.new()
		attach.bone_name = "hand_r"
		skeleton.add_child(attach)
		attach.add_child(gun)
		gun.transform = Transform3D(Basis.from_euler(Vector3(-PI / 2, 0, 0)) * GUN_TURN, GUN_AT)   # barrel along the fingers, grip into the palm
		gun.scale = Vector3.ONE * (w.size as float)
	gun.visible = false
	guns.fit(gun, skeleton)
	gun_slide = gun.find_child("Slide", true, false)
	gun_muzzle = gun.find_child("Muzzle", true, false)
	flash = MuzzleFlash.new()
	flash.size = w.flash                         # bigger guns, bigger flash
	gun_muzzle.add_child(flash)
	gun_sound = AudioStreamPlayer3D.new()        # each gun's own shot (tools/make_gun_sounds.py)
	gun_sound.stream = load(w.sound)
	gun_sound.volume_db = w.loud
	gun_sound.unit_size = 8.0
	gun_sound.max_polyphony = 6                  # an automatic's shots ring over each other
	gun_muzzle.add_child(gun_sound)
	reload_sound = AudioStreamPlayer3D.new()     # timed to the magazine coming out and going in (weapons.gd)
	reload_sound.stream = load(w.reload_sound)
	reload_sound.volume_db = -4.0
	reload_sound.unit_size = 4.0
	gun.add_child(reload_sound)
	dry_sound = AudioStreamPlayer3D.new()
	dry_sound.stream = preload("res://assets/sounds/guns/dry.wav")
	dry_sound.volume_db = -6.0
	dry_sound.unit_size = 4.0
	gun.add_child(dry_sound)


func _gun_fire_fx() -> void:
	## muzzle flash, the gun jumps back in the hand, the pistol's slide snaps back and returns,
	## a spent case flips out to the right
	flash.fire()
	gun_sound.pitch_scale = randf_range(0.95, 1.05)      # no two shots quite the same
	gun_sound.play()
	if gun_slide != null:
		var tw := gun_slide.create_tween()
		tw.tween_property(gun_slide, "position:z", -0.032, 0.03)
		tw.tween_property(gun_slide, "position:z", 0.0, 0.09)
	var shell := RigidBody3D.new()
	shell.mass = 0.02
	shell.collision_layer = 0
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.006
	cm.bottom_radius = 0.006
	cm.height = 0.022
	cm.radial_segments = 8
	mi.mesh = cm
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color(0.85, 0.65, 0.25)
	brass.metallic = 0.9
	brass.roughness = 0.3
	mi.material_override = brass
	shell.add_child(mi)
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.008
	cs.shape = sh
	shell.add_child(cs)
	get_parent().add_child(shell)
	var gb := gun.global_transform.basis.orthonormalized()
	shell.global_position = guns.eject.global_position if is_instance_valid(guns.eject) else gun.global_position + gb.y * 0.04 + gb.z * 0.09
	shell.linear_velocity = velocity - gb.x * randf_range(1.5, 2.5) + gb.y * randf_range(1.5, 2.5)
	shell.angular_velocity = Vector3(randf_range(-20, 20), randf_range(-20, 20), randf_range(-20, 20))
	get_tree().create_timer(4.0).timeout.connect(shell.queue_free)


func _speed_look(kmh: float, accel: float, delta: float) -> void:
	## Camera work that sells speed. Above ~70 km/h the field of view opens up (to 58 degrees at 220),
	## the camera sits lower and further back, trembles, and the picture smears outwards from the road
	## ahead. Hard acceleration leaves the camera behind for a moment; braking brings it up close.
	var cam: Camera3D = arm.get_node("Camera")
	var k := smoothstep(70.0, 215.0, kmh)
	if vehicle != null and not scripted and not menu.visible:
		cam.fov = lerpf(cam.fov, lerpf(38.0, 58.0, k) + clampf(accel * 0.35, -2.0, 4.0), minf(1.0, 5.0 * delta))
		arm.spring_length = move_toward(arm.spring_length, 9.0 + 1.5 * k + clampf(accel * 0.16, -1.2, 1.6), 6.0 * delta)
		var t := Time.get_ticks_msec() * 0.001
		var rough := k * k * 0.045 + clampf(absf(accel) - 6.0, 0.0, 10.0) * 0.002
		cam.h_offset = (sin(t * 37.0) + sin(t * 53.0 + 1.3)) * rough
		cam.v_offset = (sin(t * 43.0 + 0.7) + sin(t * 61.0)) * rough
	else:
		cam.h_offset = 0.0
		cam.v_offset = 0.0
		k = 0.0
	var now: float = _speed_mat.get_shader_parameter("strength") if _speed_mat.get_shader_parameter("strength") != null else 0.0
	var blur := lerpf(now, k, minf(1.0, 6.0 * delta))
	_speed_mat.set_shader_parameter("strength", blur)
	speed_fx.visible = blur > 0.01


func _update_crosshair() -> void:
	## four ticks that close in while aiming and turn red over something a bullet would hit (tyre, tank, crate)
	crosshair.visible = aim_blend > 0.05 and vehicle == null
	if not crosshair.visible:
		return
	var cam: Camera3D = arm.get_node("Camera")
	var from := cam.global_position
	var to := from - cam.global_transform.basis.z * SHOOT_RANGE
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to, 0xFFFFFFFF & ~16)
	q.exclude = [get_rid()]
	var hit := space.intersect_ray(q)
	var end: Vector3 = hit.position if hit else to
	_aim_point = end
	var q2 :=PhysicsRayQueryParameters3D.create(from, end + (to - from).normalized() * 1.0, 8)
	q2.collide_with_areas = true
	q2.collide_with_bodies = false
	var person := not HitZones.find(get_tree(), from, (to - from).normalized(), from.distance_to(end)).is_empty()
	on_target = person or not space.intersect_ray(q2).is_empty() or (hit and (hit.collider is RigidBody3D or hit.collider.has_method("shot")))
	if aiming:
		get_tree().call_group("npc", "react_to_aim", from, (to - from).normalized())
		get_tree().call_group("traffic", "aimed_at", from, (to - from).normalized())
	var moving := Vector2(velocity.x, velocity.z).length() > 0.3
	var gap := lerpf(26.0, 7.0 if not moving else 13.0, aim_blend) + (6.0 if busy > 0.0 else 0.0)
	var col := Color(1.0, 0.25, 0.2) if on_target else Color(1, 1, 1, 0.9)
	var i := 0
	for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		var tick: ColorRect = crosshair.get_child(i)
		var long := Vector2(2, 9) if d.x == 0 else Vector2(9, 2)
		tick.size = long
		tick.position = d * (gap + 4.5) - long * 0.5
		tick.color = col
		i += 1
	(crosshair.get_child(4) as ColorRect).color = col


func _run_pose() -> void:
	## Running weight on top of the clip: the spine bends forward setting off and back braking, and
	## the head stays level (against the spine bend and the whole-body bank) and turns to look where
	## the body is about to go. Angles come from _physics_process (_pose, _look).
	if absf(_pose.x) + absf(_pose.y) + absf(_pose.z) + absf(_look) < 0.002:
		return
	if aim_blend > 0.01 or stance != Stance.STAND or vehicle != null or scripted or bailing:
		return
	var yaw := model.rotation.y
	var to_sk := skeleton.global_transform.basis.orthonormalized().inverse()     # world directions -> skeleton space
	var left := to_sk * Vector3(cos(yaw), 0.0, -sin(yaw))                          # + angle about it bends forward
	var ahead := to_sk * Vector3(sin(yaw), 0.0, cos(yaw))                          # + angle about it tips to the right
	var up := to_sk * Vector3.UP                                                   # + angle about it turns to the left
	_bend_bone("spine_01", left, _pose.x * 0.3)
	_bend_bone("spine_02", left, _pose.x * 0.35)
	_bend_bone("spine_03", left, _pose.x * 0.35)
	var level := -(_pose.x + _pose.z) * 0.8      # undo most of the forward / back tilt at the head
	var unbank := -_pose.y * 0.8                 # and most of the bank
	_bend_bone("neck_01", left, level * 0.4)
	_bend_bone("neck_01", ahead, unbank * 0.4)
	_bend_bone("neck_01", up, _look * 0.4)
	_bend_bone("Head", left, level * 0.6)
	_bend_bone("Head", ahead, unbank * 0.6)
	_bend_bone("Head", up, _look * 0.6)


func _bend_bone(bone_name: String, axis: Vector3, angle: float) -> void:
	## Turns a bone (and so everything it carries) by `angle` about `axis`, both in skeleton space.
	if absf(angle) < 0.0001:
		return
	var b := skeleton.find_bone(bone_name)
	var pg := skeleton.get_bone_global_pose(skeleton.get_bone_parent(b)).basis.orthonormalized()
	var g := skeleton.get_bone_global_pose(b).basis.orthonormalized()
	skeleton.set_bone_pose_rotation(b, (pg.inverse() * (Basis(axis.normalized(), angle) * g)).get_rotation_quaternion())


func _aim_spine() -> void:
	## bend the upper body so the gun follows the camera up and down
	if aim_blend <= 0.01 or stance == Stance.PRONE or stance == Stance.LIE or vehicle != null or scripted:
		return
	var pitch := clampf(-arm.rotation.x - 0.12, -0.7, 0.8) * aim_blend
	for bone_name in ["spine_02", "spine_03"]:
		var b := skeleton.find_bone(bone_name)
		var parent := skeleton.get_bone_parent(b)
		var pg := skeleton.get_bone_global_pose(parent).basis.orthonormalized()
		var g := skeleton.get_bone_global_pose(b).basis.orthonormalized()
		skeleton.set_bone_pose_rotation(b, (pg.inverse() * (Basis(Vector3.RIGHT, pitch * 0.5) * g)).get_rotation_quaternion())


func _true_pistol() -> void:
	## The pistol stays in the animated right hand, and the clips hold it with the muzzle tipped well
	## above the line of sight. Turn the whole arm about the shoulder so the barrel points at the
	## crosshair; the left hand (its IK target is on the gun) comes along.
	if gun == null or not gun.visible or guns.current().has("pocket") or stance == Stance.LIE or vehicle != null or scripted:
		return
	var weight := 1.0 if busy > 0.0 and busy_anim.ends_with("Shoot") else aim_blend
	if weight <= 0.01:
		return
	var cam: Camera3D = arm.get_node("Camera")
	var target := _aim_point if crosshair.visible else cam.global_position - cam.global_transform.basis.z * 30.0
	var to_skel := skeleton.global_transform.affine_inverse()
	var local_target := to_skel * target
	var hand := skeleton.find_bone("hand_r")
	var upper := skeleton.find_bone("upperarm_r")
	var parent_basis := skeleton.get_bone_global_pose(skeleton.get_bone_parent(upper)).basis.orthonormalized()
	var in_hand := Basis.from_euler(Vector3(-PI / 2, 0, 0)) * GUN_TURN
	for i in 2:                                  # turning the arm moves the gun a little: settle it twice
		var h := skeleton.get_bone_global_pose(hand)
		var barrel := (h.basis.orthonormalized() * in_hand * Vector3.BACK).normalized()
		var want := (local_target - h * GUN_AT).normalized()
		var axis := barrel.cross(want)
		if axis.length() < 0.0001:
			return
		var angle := minf(barrel.angle_to(want), PISTOL_TRUE_MAX) * weight
		var g := skeleton.get_bone_global_pose(upper).basis.orthonormalized()
		var turned := Basis(axis.normalized(), angle) * g
		skeleton.set_bone_pose_rotation(upper, (parent_basis.inverse() * turned).get_rotation_quaternion())


func _hold_gun() -> void:
	## a long gun: the butt in the right shoulder, the barrel where the camera looks; the arms reach for it
	## and the hands close round it (TwoBoneIK3D and scripts/gun_hands.gd from scripts/weapons.gd run after this)
	var w := guns.current()
	if gun == null or not w.has("pocket") or not gun.visible:
		return
	var shoulder := skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("upperarm_r"))
	var aim := -(arm.get_node("Camera") as Camera3D).global_transform.basis.z
	var level := Basis.looking_at(-Vector3(aim.x, 0, aim.z), Vector3.UP)      # +Z along the aim, +X to the left
	var pointing := Basis.looking_at(-aim, Vector3.UP)
	var pocket := shoulder.origin + level * (w.pocket as Vector3)
	(gun.get_parent() as Node3D).global_transform = Transform3D(pointing, pocket - pointing * guns.butt * (w.size as float))


const STEP_HEIGHT := 0.25      # the highest edge we walk up without jumping (a curb, a raised slab)
const STEP_REACH := 0.12       # how far past the edge we look for something to stand on


func _move_with_steps(delta: float) -> void:
	## move_and_slide, plus walking up small edges. The capsule's round bottom rolls over a lip of a few
	## cm, but anything taller meets it as a wall and it stops dead. When that happens on the ground,
	## the same move is tried from STEP_HEIGHT up and the character settles onto the top.
	var want := Vector3(velocity.x, 0.0, velocity.z)
	var start := global_transform
	var grounded := is_on_floor()
	move_and_slide()
	model.position.y = move_toward(model.position.y, 0.0, 1.4 * delta)   # ease the body up after a step
	if not grounded or want.length() < 0.2 or stance == Stance.PRONE or stance == Stance.LIE or dive > 0.0:
		return
	var low_wall := false
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		if c.get_angle() > floor_max_angle and c.get_position().y - start.origin.y < STEP_HEIGHT and c.get_normal().dot(want) < 0.0:
			low_wall = true
	if not low_wall:
		return
	var moved := Vector3(global_position.x - start.origin.x, 0.0, global_position.z - start.origin.z)
	if moved.length() > want.length() * delta * 0.7:
		return                                                  # we got along fine (sliding past it)
	var t := start
	if test_move(t, Vector3.UP * STEP_HEIGHT):
		return                                                  # no head room
	t.origin += Vector3.UP * STEP_HEIGHT
	var ahead := want.normalized() * maxf(want.length() * delta, STEP_REACH)
	if test_move(t, ahead):
		return                                                  # still blocked up there: a real wall
	t.origin += ahead
	var hit := KinematicCollision3D.new()
	if not test_move(t, Vector3.DOWN * (STEP_HEIGHT + 0.05), hit) or hit.get_angle() > floor_max_angle:
		return                                                  # nothing flat to stand on
	var top := t.origin + hit.get_travel()
	var rise := top.y - start.origin.y
	if rise <= 0.01:
		return
	global_position = top
	velocity.x = want.x
	velocity.z = want.z
	velocity.y = 0.0
	model.position.y -= rise                                    # the body catches up smoothly
	apply_floor_snap()


func _after_animation() -> void:
	## Runs after the animation each frame: the upper body follows the sights, the gun sits in the
	## hand, and the hands rest on the body, never inside it.
	mm.apply_pose()                     # walking and running: the motion-captured pose (scripts/mm_driver.gd)
	_run_pose()
	_aim_spine()
	_true_pistol()
	_hold_gun()
	if vehicle == null and stance != Stance.PRONE and stance != Stance.LIE and not bailing and not current_anim.begins_with("Car_") and not current_anim.begins_with("Lie_") and current_anim != "Death01":
		body_fix.apply()                                # hands rest on the body, never inside it


func _process(delta: float) -> void:
	guns.tick(delta, gun.visible)            # cooldown, reload, the left hand on a long gun, the gun's recoil
	_recoil_camera(delta)
	gun_menu.refresh(guns, vehicle == null and not menu.visible and not (big_map.visible and big_map.texture != null))
	# health creeps back after a quiet spell; the bar's pale trail and the red edges catch up
	_since_hurt += delta
	if _since_hurt > REGEN_DELAY and health > 0.0 and health < MAX_HEALTH and not knocked_out:
		health = minf(health + REGEN_RATE * delta, MAX_HEALTH)
	_hurt_flash = move_toward(_hurt_flash, 0.0, delta * 1.3)
	_health_shown = health if health > _health_shown else move_toward(_health_shown, health, delta * (8.0 if _since_hurt < 0.6 else 45.0))
	_hurt_mat.set_shader_parameter("hurt", _hurt_flash)
	_hurt_mat.set_shader_parameter("low", 1.0 - smoothstep(10.0, 35.0, health) if health > 0.0 else 1.0)
	_draw_health()


func _show_menu(on: bool) -> void:
	menu.visible = on
	emote = ""
	talking = false
	bubble.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if on else Input.MOUSE_MODE_CAPTURED


func _build_menu() -> void:
	## Character creation: gender, previewed live on the character.
	var layer := CanvasLayer.new()
	add_child(layer)
	menu = PanelContainer.new()
	menu.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	menu.position = Vector2(40, -372)
	layer.add_child(menu)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 18)
	menu.add_child(margin)
	margin.add_child(box)
	var title := Label.new()
	title.text = "MOBOPOLIS  -  your character"
	title.add_theme_font_size_override("font_size", 22)
	box.add_child(title)
	for row in [["Gender", GENDERS, GENDER_LABELS]]:
		var cap := Label.new()
		cap.text = row[0]
		box.add_child(cap)
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 8)
		box.add_child(line)
		var group := ButtonGroup.new()
		for value in row[1]:
			var b := Button.new()
			b.text = row[2].get(value, value)
			b.toggle_mode = true
			b.button_group = group
			b.custom_minimum_size = Vector2(120, 38)
			b.focus_mode = Control.FOCUS_NONE
			b.button_pressed = value == gender
			b.pressed.connect(_menu_pick.bind(row[0], value))
			line.add_child(b)
	# controls: click one, then press the key or mouse button it should use
	var ctitle := Label.new()
	ctitle.text = "Controls  (click to change)"
	box.add_child(ctitle)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 4)
	box.add_child(grid)
	for pair in BINDABLE:
		var name_label := Label.new()
		name_label.text = pair[1]
		grid.add_child(name_label)
		var bb := Button.new()
		bb.custom_minimum_size = Vector2(150, 30)
		bb.focus_mode = Control.FOCUS_NONE
		bb.pressed.connect(func() -> void:
			rebinding = pair[0]
			_refresh_controls())
		grid.add_child(bb)
		bind_buttons[pair[0]] = bb
	var opts := HBoxContainer.new()
	opts.add_theme_constant_override("separation", 8)
	box.add_child(opts)
	aim_mode_button = Button.new()
	aim_mode_button.custom_minimum_size = Vector2(220, 32)
	aim_mode_button.focus_mode = Control.FOCUS_NONE
	aim_mode_button.pressed.connect(func() -> void:
		aim_toggle = not aim_toggle
		aim_latched = false
		_save_controls()
		_refresh_controls())
	opts.add_child(aim_mode_button)
	var reset := Button.new()
	reset.text = "Reset controls"
	reset.custom_minimum_size = Vector2(150, 32)
	reset.focus_mode = Control.FOCUS_NONE
	reset.pressed.connect(_reset_controls)
	opts.add_child(reset)
	_refresh_controls()
	var go := Button.new()
	go.text = "Start   (M reopens this menu)"
	go.custom_minimum_size = Vector2(0, 42)
	go.focus_mode = Control.FOCUS_NONE
	go.pressed.connect(_show_menu.bind(false))
	box.add_child(go)


func _menu_pick(kind: String, value: String) -> void:
	if kind == "Gender":
		set_character(value)


func _draw_health() -> void:
	health_bar.visible = not menu.visible and not big_map.visible
	var w: float = health_bar.size.x - 4.0
	var trail: ColorRect = health_bar.get_node("Trail")
	var fill: ColorRect = health_bar.get_node("Fill")
	trail.size.x = w * _health_shown / MAX_HEALTH
	fill.size.x = w * health / MAX_HEALTH
	var k := health / MAX_HEALTH
	fill.color = Color(0.85, 0.12, 0.1).lerp(Color(0.25, 0.78, 0.32), smoothstep(0.2, 0.7, k))
	if health < 25.0 and health > 0.0:                       # low: the bar pulses
		fill.color = fill.color.lightened(0.25 * (0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012)))
	(health_bar.get_node("Value") as Label).text = "%d" % ceili(health)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	# hurt: red at the edges of the screen, a pulse when health is low, dark red to black on blacking out
	hurt_fx = ColorRect.new()
	hurt_fx.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hurt_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hsh := Shader.new()
	hsh.code = """shader_type canvas_item;
uniform float hurt = 0.0;
uniform float low = 0.0;
uniform float black = 0.0;
void fragment() {
	vec2 d = (UV - 0.5) * vec2(1.0, 0.82);
	float edge = smoothstep(0.22, 0.72, length(d));
	float pulse = 0.65 + 0.35 * sin(TIME * 5.5);
	float a = edge * clamp(hurt * 0.85 + low * 0.6 * pulse, 0.0, 0.92);
	vec3 c = mix(vec3(0.5, 0.0, 0.02), vec3(0.03, 0.0, 0.0), smoothstep(0.4, 1.0, black));
	a = max(a, black * (0.55 + 0.45 * edge));
	a = mix(a, 1.0, smoothstep(0.6, 1.0, black));
	COLOR = vec4(c, a);
}"""
	_hurt_mat = ShaderMaterial.new()
	_hurt_mat.shader = hsh
	hurt_fx.material = _hurt_mat
	layer.add_child(hurt_fx)
	blackout_label = Label.new()
	blackout_label.text = "You blacked out"
	blackout_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	blackout_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	blackout_label.grow_vertical = Control.GROW_DIRECTION_BOTH
	blackout_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	blackout_label.add_theme_font_size_override("font_size", 34)
	blackout_label.add_theme_color_override("font_color", Color(0.85, 0.75, 0.72))
	blackout_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	blackout_label.visible = false
	layer.add_child(blackout_label)
	# health bar, just above the minimap
	health_bar = ColorRect.new()
	(health_bar as ColorRect).color = Color(0, 0, 0, 0.55)
	health_bar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	health_bar.position = Vector2(18, -246)
	health_bar.size = Vector2(210, 12)
	health_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for part in ["Trail", "Fill"]:
		var r := ColorRect.new()
		r.name = part
		r.position = Vector2(2, 2)
		r.size = Vector2(206, 8)
		r.color = Color(0.95, 0.85, 0.8, 0.75) if part == "Trail" else Color(0.25, 0.78, 0.32)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		health_bar.add_child(r)
	var value := Label.new()
	value.name = "Value"
	value.position = Vector2(214, -6)
	value.add_theme_font_size_override("font_size", 14)
	value.add_theme_color_override("font_outline_color", Color.BLACK)
	value.add_theme_constant_override("outline_size", 4)
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	health_bar.add_child(value)
	layer.add_child(health_bar)
	hud = Label.new()
	hud.position = Vector2(16, 12)
	hud.add_theme_font_size_override("font_size", 16)
	hud.add_theme_color_override("font_outline_color", Color.BLACK)
	hud.add_theme_constant_override("outline_size", 4)
	layer.add_child(hud)
	speedo = load("res://scripts/speedo.gd").new()
	speedo.set_anchors_preset(Control.PRESET_CENTER_TOP)
	speedo.position = Vector2(-95, 6)
	speedo.visible = false
	layer.add_child(speedo)
	minimap = load("res://scripts/minimap.gd").new()
	minimap.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	minimap.position = Vector2(18, -228)
	layer.add_child(minimap)
	minimap.setup(self)
	guns.make_scope(layer)                                  # the sniper's scope view
	gun_menu = GunMenu.new()
	layer.add_child(gun_menu)
	gun_menu.build(Weapons.LIST)
	gun_menu.picked.connect(_pick_weapon)
	crosshair = Control.new()
	crosshair.set_anchors_preset(Control.PRESET_CENTER)
	crosshair.visible = false
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE      # it sits under the captured mouse: it must not swallow
	layer.add_child(crosshair)                              # the clicks and the mouse movement while aiming
	for k in 5:
		var tick := ColorRect.new()
		tick.size = Vector2(2, 2)
		tick.position = Vector2(-1, -1)
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		crosshair.add_child(tick)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	big_map = load("res://scripts/bigmap.gd").new()
	layer.add_child(big_map)
	# speed blur: drawn under the HUD, over the 3D view
	var fx_layer := CanvasLayer.new()
	fx_layer.layer = 0
	add_child(fx_layer)
	speed_fx = ColorRect.new()
	speed_fx.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	speed_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	speed_fx.visible = false
	var sh := Shader.new()
	sh.code = """shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear, repeat_disable;
uniform float strength = 0.0;
void fragment() {
	vec2 d = SCREEN_UV - vec2(0.5, 0.54);
	float r = length(d);
	float w = smoothstep(0.16, 0.72, r) * strength;          // nothing in the middle, most at the edges
	vec3 c = vec3(0.0);
	for (int i = 0; i < 12; i++) {
		c += texture(screen, SCREEN_UV - d * w * 0.2 * float(i) / 11.0).rgb;   // smear towards the vanishing point
	}
	c /= 12.0;
	c *= 1.0 - 0.38 * strength * smoothstep(0.4, 0.95, r);     // the edges darken
	COLOR = vec4(c, 1.0);
}"""
	_speed_mat = ShaderMaterial.new()
	_speed_mat.shader = sh
	speed_fx.material = _speed_mat
	fx_layer.add_child(speed_fx)


func _update_hud() -> void:
	var text := "WASD move | %s run | %s jump | %s crouch (running: dive) | %s prone/crawl | X lie down\n%s pick up / door / car | %s aim%s | %s shoot | T talk | Esc mouse\n%s punch combo (aiming: reload) | %s guard (hold) | %s choose gun (wheel: next) | 1-0 emotes | M character + controls | Tab map\n" % [
		binding_label("run"), binding_label("jump"), binding_label("crouch"), binding_label("prone"), binding_label("pickup"),
		binding_label("aim"), " (toggle)" if aim_toggle else " (hold)", binding_label("shoot"), binding_label("punch"), binding_label("block"),
		binding_label("gun_menu")]
	if vehicle != null:
		text = "%s\nW / S throttle | A / D steer\nSpace handbrake | E get out\nH change seat | B repair\n" % ("DRIVING" if seat_side == 1 else "PASSENGER")
		text += "Car: %d%%%s" % [int(vehicle.health), "   ENGINE DEAD - press B" if vehicle.health <= 0.0 else ""]
		speedo.kmh = vehicle.speed_kmh()
		speedo.dead = vehicle.health <= 0.0
		speedo.gear = vehicle.gear
		var tyres := ""
		for wd in vehicle.wheels:
			tyres += "X" if wd.burst else ("o" if wd.target <= 0.0 else "O")
		text += "    Tyres: " + tyres
	else:
		text += "%s    Stance: %s    Animation: %s    Items: %d    Gun: %s" % [GENDER_LABELS[gender], Stance.keys()[stance], current_anim, items, guns.hud()]
	speedo.visible = vehicle != null
	minimap.visible = not menu.visible and not big_map.visible
	hud.visible = not big_map.visible
	if extra_hud != "":
		text += "\n" + extra_hud
	hud.text = text


func _register_inputs() -> void:
	var keys := {
		"move_forward": [KEY_W, KEY_UP], "move_back": [KEY_S, KEY_DOWN],
		"move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT],
		"run": [KEY_SHIFT], "jump": [KEY_SPACE], "crouch": [KEY_C], "prone": [KEY_Z],
		"lie": [KEY_X], "pickup": [KEY_E], "shoot": [KEY_F], "aim": [KEY_Q], "talk": [KEY_T], "character_menu": [KEY_M], "repair": [KEY_B], "punch": [KEY_R], "block": [KEY_V],
		"emote_1": [KEY_1], "emote_2": [KEY_2], "emote_3": [KEY_3], "emote_4": [KEY_4], "emote_5": [KEY_5],
		"emote_6": [KEY_6], "emote_7": [KEY_7], "emote_8": [KEY_8], "emote_9": [KEY_9], "emote_0": [KEY_0], "toggle_mouse": [KEY_ESCAPE], "travel": [KEY_J], "big_map": [KEY_TAB], "switch_seat": [KEY_H],
		"gun_menu": [KEY_G], "next_weapon": [], "prev_weapon": [],
	}
	for action in keys:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for k in keys[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(action, ev)
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	InputMap.action_add_event("shoot", mb)
	var rmb := InputEventMouseButton.new()
	rmb.button_index = MOUSE_BUTTON_RIGHT
	InputMap.action_add_event("aim", rmb)
	for wheel in [[MOUSE_BUTTON_WHEEL_DOWN, "next_weapon"], [MOUSE_BUTTON_WHEEL_UP, "prev_weapon"]]:   # the wheel flips through the guns
		var mw := InputEventMouseButton.new()
		mw.button_index = wheel[0]
		InputMap.action_add_event(wheel[1], mw)
	for pair in BINDABLE:
		_defaults[pair[0]] = InputMap.action_get_events(pair[0]).duplicate()
	# the player's own choices, if any were saved
	var cfg := ConfigFile.new()
	if cfg.load(CONTROLS_FILE) == OK:
		aim_toggle = cfg.get_value("options", "aim_toggle", false)
		for pair in BINDABLE:
			var saved: String = cfg.get_value("keys", pair[0], "")
			var ev := _event_from_text(saved)
			if ev != null:
				InputMap.action_erase_events(pair[0])
				InputMap.action_add_event(pair[0], ev)


func _aim_wanted() -> bool:
	return aim_latched if aim_toggle else Input.is_action_pressed("aim")


func _event_text(ev: InputEvent) -> String:
	if ev is InputEventMouseButton:
		return "mouse:%d" % ev.button_index
	if ev is InputEventKey:
		return "key:%d" % (ev.physical_keycode if ev.physical_keycode != 0 else ev.keycode)
	return ""


func _event_from_text(text: String) -> InputEvent:
	var parts := text.split(":")
	if parts.size() != 2 or not parts[1].is_valid_int():
		return null
	if parts[0] == "mouse":
		var m := InputEventMouseButton.new()
		m.button_index = int(parts[1]) as MouseButton
		return m
	if parts[0] == "key":
		var k := InputEventKey.new()
		k.physical_keycode = int(parts[1]) as Key
		return k
	return null


func _event_label(ev: InputEvent) -> String:
	if ev is InputEventMouseButton:
		return { MOUSE_BUTTON_LEFT: "Left click", MOUSE_BUTTON_RIGHT: "Right click", MOUSE_BUTTON_MIDDLE: "Middle click",
			MOUSE_BUTTON_XBUTTON1: "Mouse 4", MOUSE_BUTTON_XBUTTON2: "Mouse 5" }.get(ev.button_index, "Mouse %d" % ev.button_index)
	if ev is InputEventKey:
		return OS.get_keycode_string(ev.physical_keycode if ev.physical_keycode != 0 else ev.keycode)
	return "?"


func binding_label(action: String) -> String:
	var names := PackedStringArray()
	for ev in InputMap.action_get_events(action):
		names.append(_event_label(ev))
	return " / ".join(names)


func set_binding(action: String, ev: InputEvent) -> void:
	## one key or mouse button per action; whatever else used that key keeps it (the player decides)
	InputMap.action_erase_events(action)
	InputMap.action_add_event(action, ev)
	_save_controls()
	_refresh_controls()


func _save_controls() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("options", "aim_toggle", aim_toggle)
	for pair in BINDABLE:
		var evs := InputMap.action_get_events(pair[0])
		if evs.size() == 1 and not _same_events(evs, _defaults[pair[0]]):
			cfg.set_value("keys", pair[0], _event_text(evs[0]))
	cfg.save(CONTROLS_FILE)


func _same_events(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if _event_text(a[i]) != _event_text(b[i]):
			return false
	return true


func _reset_controls() -> void:
	for pair in BINDABLE:
		InputMap.action_erase_events(pair[0])
		for ev in _defaults[pair[0]]:
			InputMap.action_add_event(pair[0], ev)
	aim_toggle = false
	aim_latched = false
	rebinding = ""
	_save_controls()
	_refresh_controls()


func _refresh_controls() -> void:
	for action in bind_buttons:
		(bind_buttons[action] as Button).text = "press a key or mouse button..." if rebinding == action else binding_label(action)
	if aim_mode_button != null:
		aim_mode_button.text = "Aim: press once (toggle)" if aim_toggle else "Aim: hold"


func _input(event: InputEvent) -> void:
	## Looking around is read here, before the interface sees the mouse, so nothing on screen can ever
	## block it (it used to freeze while aiming: the crosshair sat under the captured pointer).
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens := MOUSE_SENS * lerpf(1.0, 0.6, aim_blend)          # finer control down the sights
		sens *= minf(1.0, (arm.get_node("Camera") as Camera3D).fov / 30.0)   # and finer still through a scope
		pivot.rotation.y -= event.relative.x * sens
		arm.rotation.x = clampf(arm.rotation.x - event.relative.y * sens, -1.2, 0.5)
		if event.relative.y > 0.0:          # pulling down against the climb: less to settle back afterwards
			_recoil_back = maxf(0.0, _recoil_back - event.relative.y * sens)
	## while a control is waiting to be re-bound, the next key or mouse button becomes its binding
	if rebinding == "":
		return
	var picked: InputEvent = null
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode != KEY_ESCAPE:
			var k := InputEventKey.new()
			k.physical_keycode = event.physical_keycode
			picked = k
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_XBUTTON1, MOUSE_BUTTON_XBUTTON2]:
		var m := InputEventMouseButton.new()
		m.button_index = event.button_index
		picked = m
	else:
		return
	var action := rebinding
	rebinding = ""
	get_viewport().set_input_as_handled()
	if picked != null:
		set_binding(action, picked)
	else:
		_refresh_controls()


func _find(root: Node, type: String) -> Node:
	var found := root.find_children("*", type, true, false)
	return found[0] if found.size() > 0 else null


func _log(text: String) -> void:
	if not DEBUG_LOG:
		return
	if _logf == null:
		_logf = FileAccess.open("res://debug_log.txt", FileAccess.WRITE)
	_logf.store_line("%.2f %s" % [Time.get_ticks_msec() / 1000.0, text])
	_logf.flush()
