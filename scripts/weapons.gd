extends RefCounted
## The guns the player carries: what each one does, and the bits of each that move.
##
## The pistol is the hand-built one (assets/pistol.glb, source/pistol.blend). The long guns come from
## Quaternius' "Modular Sci-Fi Guns" (CC0), recoloured to match it and scaled to real size by
## tools/build_guns.py (assets/weapons/*.glb, source/weapons.blend). Every gun has its origin where
## the top of the grip sits in the right hand, the barrel along +Z and a Muzzle marker; the long guns
## also have Support (where the left palm goes), Butt (the end of the stock), Eject (where the spent
## case flies out) and a separate Magazine that drops out during a reload.
##
## size    scale in the hand        auto     keeps firing while the button is held
## rate    shots per second         power    times the body-part damage in scripts/hit_zones.gd
## mag     rounds per magazine      reload   seconds to reload
## spread  random aim error         kick     camera climb per shot (radians)
## back    how far the gun jumps back in the hand (m)   rise  how far its muzzle flips up (radians)
## fov     camera lens while aiming
## reach   how far a bullet goes (m)                    scope  a scope view when fully aimed
## flash   size of the muzzle flash (scripts/muzzle_flash.gd)
## sound   the shot (tools/make_gun_sounds.py)           loud  its volume (dB)
## reload_sound  the reload, as long as `reload` (magazine out, in, the action worked)
## Long guns only (they sit in the shoulder and point where the camera looks; both hands reach for
## them by IK, scripts/gun_hands.gd closes the hands):
## pocket  where the butt sits, from the right shoulder joint (x = to the left, y = up, z = along the aim)
## turn    the body turns this far to the right of the aim (a bladed stance), so the left hand reaches
## left    how the left hand holds: "mag" (round the magazine) or "under" (under the fore-end)
const LIST := [
	{ "name": "Pistol", "scene": "res://assets/pistol.glb", "size": 1.12, "auto": false, "rate": 7.0, "power": 1.0,
		"mag": 12, "reload": 1.3, "spread": 0.006, "kick": 0.028, "back": 0.022, "rise": 0.2, "fov": 30.0, "reach": 60.0, "flash": 1.0,
		"sound": "res://assets/sounds/guns/pistol.wav", "reload_sound": "res://assets/sounds/guns/pistol_reload.wav", "loud": -3.0 },
	{ "name": "SMG", "scene": "res://assets/weapons/smg.glb", "size": 1.0, "auto": true, "rate": 15.0, "power": 0.6,
		"mag": 30, "reload": 1.6, "spread": 0.022, "kick": 0.006, "back": 0.016, "rise": 0.05, "fov": 30.0, "reach": 45.0, "flash": 1.1,
		"sound": "res://assets/sounds/guns/smg.wav", "reload_sound": "res://assets/sounds/guns/smg_reload.wav", "loud": -5.0,
		"pocket": Vector3(0.03, -0.03, 0.08), "turn": -0.5, "left": "mag" },
	{ "name": "Rifle", "scene": "res://assets/weapons/rifle.glb", "size": 1.0, "auto": true, "rate": 11.0, "power": 1.1,
		"mag": 30, "reload": 2.0, "spread": 0.01, "kick": 0.01, "back": 0.022, "rise": 0.06, "fov": 24.0, "reach": 90.0, "flash": 1.4,
		"sound": "res://assets/sounds/guns/rifle.wav", "reload_sound": "res://assets/sounds/guns/rifle_reload.wav", "loud": -2.0,
		"pocket": Vector3(0.03, -0.03, 0.08), "turn": -0.65, "left": "under" },
	{ "name": "Sniper", "scene": "res://assets/weapons/sniper.glb", "size": 1.0, "auto": false, "rate": 1.2, "power": 3.5,
		"mag": 5, "reload": 2.4, "spread": 0.0, "kick": 0.06, "back": 0.045, "rise": 0.12, "fov": 7.0, "reach": 250.0, "flash": 1.8,
		"sound": "res://assets/sounds/guns/sniper.wav", "reload_sound": "res://assets/sounds/guns/sniper_reload.wav", "loud": 0.0,
		"scope": true, "pocket": Vector3(0.03, -0.03, 0.08), "turn": -0.65, "left": "under" },
]
const GunHands := preload("res://scripts/gun_hands.gd")
## How the hands sit, in gun space (+X the gun's left, +Y up, +Z forward): the wrist (where the IK puts
## it) and the hand's turn (columns: the hand bone's X, Y = fingers, Z = thumb side).
const WRIST_R := Vector3(-0.03, -0.03, -0.05)      # from the top of the grip
const HAND_R := Basis(                             # round the grip, which leans back 0.3 rad
	Vector3(-1, 0, 0), Vector3(0, -0.2955, 0.9553), Vector3(0, 0.9553, 0.2955))
const WRIST_MAG := Vector3(0.035, 0.0, -0.045)     # from Support: palm on the magazine's left side
const HAND_MAG := Basis(Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0))
const WRIST_UNDER := Vector3(0.046, -0.03, -0.02)  # from Support: palm up under the fore-end
const WRIST_CUP := Vector3(0.075, -0.07, -0.025)  # the pistol: the left hand cups the right on the grip
const HAND_UNDER := Basis(Vector3(0, 1, 0), Vector3(-0.9211, 0, 0.3894), Vector3(0.3894, 0, 0.9211))

var index := 0
var ammo: Array[int] = []
var cool := 0.0                # seconds until the next shot
var reloading := 0.0           # seconds left of a reload
var ik: TwoBoneIK3D            # both arms reaching for a long gun
var hands: SkeletonModifier3D  # then the hands close round it
var butt := Vector3.ZERO       # the end of the stock, in gun space
var eject: Node3D
var magazine: Node3D
var _mag_rest := Vector3.ZERO
var _rest := Transform3D()     # the gun's place in the hand, for the recoil to return to
var _jolt := 0.0               # the recoil spring: 0 at rest, about 1 at the top of a kick
var _jolt_v := 0.0
var _twist := 0.0              # each shot rolls and swings the gun a little differently
var _gun: Node3D
var scope_view: ColorRect


func _init() -> void:
	for w in LIST:
		ammo.append(w.mag)


func current() -> Dictionary:
	return LIST[index]


func turn() -> float:
	## how far the body turns from the aim while this gun is up
	return current().get("turn", 0.0)


func fit(gun: Node3D, skeleton: Skeleton3D) -> void:
	## the gun has just been put in the hand: find its parts and give the left hand something to hold
	_gun = gun
	_rest = gun.transform
	_jolt = 0.0
	_jolt_v = 0.0
	eject = gun.find_child("Eject", true, false)
	magazine = gun.find_child("Magazine", true, false)
	if magazine != null:
		_mag_rest = magazine.position
	for m in [ik, hands]:
		if is_instance_valid(m):
			m.queue_free()
	ik = null
	hands = null
	var w := current()
	var support := gun.find_child("Support", true, false) as Node3D
	if support == null or not w.has("pocket"):
		_cup_pistol(gun, skeleton)
		return
	butt = (gun.find_child("Butt", true, false) as Node3D).position
	# a long gun: the right hand reaches for the grip, the left for the magazine or the fore-end
	var mag_hold: bool = w.left == "mag"
	var targets := [_marker(gun, "WristL", support.position + (WRIST_MAG if mag_hold else WRIST_UNDER)),
		_marker(gun, "WristR", WRIST_R)]
	var poles := [_marker(gun, "ElbowL", Vector3(0.35, -0.6, 0.1)), _marker(gun, "ElbowR", Vector3(-0.45, -0.5, -0.1))]
	ik = TwoBoneIK3D.new()
	ik.setting_count = 2
	skeleton.add_child(ik)
	for i in 2:
		var side := "l" if i == 0 else "r"
		ik.set_root_bone_name(i, "upperarm_" + side)
		ik.set_middle_bone_name(i, "lowerarm_" + side)
		ik.set_end_bone_name(i, "hand_" + side)
		ik.set_target_node(i, ik.get_path_to(targets[i]))
		ik.set_pole_node(i, ik.get_path_to(poles[i]))      # the elbows bend down and out
	ik.influence = 0.0
	hands = GunHands.new()                                  # after the IK, so it turns the hands it placed
	hands.gun = gun
	hands.hands = [
		GunHands.grip(skeleton, "r", HAND_R, [1.15, 1.2, 0.9], [0.35, 0.45, 0.35]),      # trigger finger along the frame
		GunHands.grip(skeleton, "l", HAND_MAG if mag_hold else HAND_UNDER,
			[1.0, 1.1, 0.8] if mag_hold else [0.6, 0.85, 0.6], [0.9, 1.0, 0.7] if mag_hold else [0.5, 0.8, 0.6]),
	]
	hands.influence = 0.0
	skeleton.add_child(hands)


func _cup_pistol(gun: Node3D, skeleton: Skeleton3D) -> void:
	## the pistol stays in the animated right hand; the left hand comes round to cup it
	var target := _marker(gun, "WristL", WRIST_CUP)
	var pole := _marker(gun, "ElbowL", Vector3(0.4, -0.5, -0.2))
	ik = TwoBoneIK3D.new()
	ik.setting_count = 1
	skeleton.add_child(ik)
	ik.set_root_bone_name(0, "upperarm_l")
	ik.set_middle_bone_name(0, "lowerarm_l")
	ik.set_end_bone_name(0, "hand_l")
	ik.set_target_node(0, ik.get_path_to(target))
	ik.set_pole_node(0, ik.get_path_to(pole))
	ik.influence = 0.0
	hands = GunHands.new()
	hands.gun = gun
	hands.hands = [GunHands.grip(skeleton, "l", HAND_R, [1.0, 1.1, 0.8], [1.0, 1.1, 0.8])]
	hands.influence = 0.0
	skeleton.add_child(hands)


func _marker(parent: Node3D, marker_name: String, at: Vector3) -> Marker3D:
	var m := Marker3D.new()
	m.name = marker_name
	m.position = at
	parent.add_child(m)
	return m


func tick(delta: float, shown: bool) -> void:
	cool = maxf(cool - delta, -0.03)       # a little carried over, so frames don't slow an automatic down
	if reloading > 0.0:
		reloading -= delta
		if reloading <= 0.0:
			reloading = 0.0
			ammo[index] = current().mag
	for m in [ik, hands]:          # the hands take the gun while it is out, and let go when it is put away
		if is_instance_valid(m):
			m.influence = move_toward(m.influence, 1.0 if shown else 0.0, delta * 7.0)
	_spring(delta)


func can_fire() -> bool:
	return cool <= 0.0 and reloading <= 0.0 and ammo[index] > 0


func fired() -> void:
	ammo[index] -= 1
	cool = maxf(cool, 0.0) + 1.0 / (current().rate as float)
	# the gun snaps back and flips up in a few hundredths of a second, then springs home (see _spring)
	_jolt_v += 55.0
	_twist = randf_range(-1.0, 1.0)


func _spring(delta: float) -> void:
	## a stiff, slightly bouncy spring: back into the shoulder (or the wrist), muzzle up, a little roll,
	## and a small overshoot forward as it settles. The hands follow, their IK targets are on the gun.
	for i in 2:
		var dt := delta * 0.5
		_jolt_v += (-784.0 * _jolt - 31.0 * _jolt_v) * dt
		_jolt = minf(_jolt + _jolt_v * dt, 1.5)
	if not is_instance_valid(_gun):
		return
	var w := current()
	var pivot := butt if w.has("pocket") else Vector3.ZERO      # a long gun turns about the stock
	var turn := Basis(Vector3.RIGHT, -(w.rise as float) * _jolt) * Basis(Vector3.UP, 0.25 * (w.rise as float) * _twist * _jolt) \
		* Basis(Vector3.BACK, 0.12 * _twist * _jolt)
	var kick := Transform3D(Basis(), Vector3(0, 0, -(w.back as float) * _jolt)) \
		* Transform3D(Basis(), pivot) * Transform3D(turn, Vector3.ZERO) * Transform3D(Basis(), -pivot)
	_gun.transform = _rest * kick


func start_reload() -> bool:
	if reloading > 0.0 or ammo[index] >= current().mag:
		return false
	var t: float = current().reload
	reloading = t
	if magazine != null:            # the magazine drops out, a fresh one goes in
		var down := Vector3(0, -0.25, 0)
		var tw := magazine.create_tween()
		tw.tween_property(magazine, "position", _mag_rest + down, t * 0.2)
		tw.tween_callback(func() -> void: magazine.visible = false)
		tw.tween_interval(t * 0.3)
		tw.tween_callback(func() -> void: magazine.visible = true)
		tw.tween_property(magazine, "position", _mag_rest, t * 0.3)
	return true


func cancel_reload() -> void:
	reloading = 0.0


func spread(moving: bool, aiming: bool) -> float:
	return (current().spread as float) * (1.0 if aiming else 2.5) * (1.8 if moving else 1.0) + (0.0 if aiming else 0.01)


func hud() -> String:
	var w := current()
	if reloading > 0.0:
		return "%s  reloading..." % w.name
	return "%s  %d / %d" % [w.name, ammo[index], w.mag]


func make_scope(parent: Node) -> void:
	## a round scope view with fine cross hairs, black around it (under the rest of the HUD)
	scope_view = ColorRect.new()
	scope_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	scope_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scope_view.visible = false
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform float aspect = 1.7778;
void fragment() {
	vec2 p = (UV - 0.5) * vec2(aspect, 1.0);
	float r = length(p);
	float outside = smoothstep(0.43, 0.435, r);
	float lens = smoothstep(0.30, 0.43, r) * 0.35;                 // the lens darkens towards its rim
	float line_w = mix(0.0012, 0.004, step(0.06, max(abs(p.x), abs(p.y))));   // thick posts, fine centre
	float hairs = max(step(abs(p.x), line_w), step(abs(p.y), line_w)) * step(r, 0.43);
	float dot = step(r, 0.0025);
	COLOR = vec4(0.0, 0.0, 0.0, clamp(max(max(outside, lens), max(hairs, dot)), 0.0, 1.0));
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	scope_view.material = mat
	parent.add_child(scope_view)
	parent.move_child(scope_view, 0)


func update_scope(aim_blend: float, viewport_size: Vector2) -> bool:
	## true while looking through the scope
	var on := current().has("scope") and aim_blend > 0.9
	if scope_view != null:
		scope_view.visible = on
		(scope_view.material as ShaderMaterial).set_shader_parameter("aspect", viewport_size.x / maxf(viewport_size.y, 1.0))
	return on
