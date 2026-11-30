extends Node3D
## A muzzle flash, on the gun's Muzzle marker (+Z out of the barrel). Two crossed glowing cards make
## the flame seen from the side, a third makes the star seen from the front. A flicker of warm light
## comes with it, and a thin puff of smoke stays hanging in the air. Every shot turns, stretches and
## dims it a little differently. It is gone in about three frames, as a real one is.

var size := 1.0                 # scales the whole flash (bigger guns, bigger flash)
var _flame: Node3D              # the two side cards, turned about the barrel each shot
var _star: MeshInstance3D
var _light: OmniLight3D
var _mat: StandardMaterial3D    # shared by the flame and star cards, faded by colour
var _tw: Tween

static var _flame_tex: ImageTexture
static var _star_tex: ImageTexture
static var _smoke_tex: ImageTexture


func _ready() -> void:
	if _flame_tex == null:
		_make_textures()
	visible = false
	_mat = _glow_material(_flame_tex)
	_flame = Node3D.new()
	add_child(_flame)
	for turn in [0.0, PI / 2]:
		var card := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.075, 0.2)
		card.mesh = q
		card.material_override = _mat
		card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# the card stands along the barrel: its bottom edge at the muzzle, its tip 20 cm out
		card.transform = Transform3D(Basis(Vector3.BACK, turn) * Basis(Vector3.RIGHT, PI / 2), Vector3(0, 0, 0.1))
		_flame.add_child(card)
	_star = MeshInstance3D.new()
	var sq := QuadMesh.new()
	sq.size = Vector2(0.13, 0.13)
	_star.mesh = sq
	_star.material_override = _glow_material(_star_tex)
	_star.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_star.position = Vector3(0, 0, 0.015)
	add_child(_star)
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.72, 0.38)
	_light.omni_range = 4.0 * sqrt(size)
	_light.position = Vector3(0, 0, 0.08)
	add_child(_light)


func fire() -> void:
	if _tw != null:
		_tw.kill()
	visible = true
	var s := size * randf_range(0.85, 1.15)
	_flame.rotation.z = randf() * TAU
	_flame.scale = Vector3(s * randf_range(0.8, 1.2), s * randf_range(0.8, 1.2), s * randf_range(0.6, 1.35))
	_star.rotation.z = randf() * TAU
	_star.scale = Vector3.ONE * s * randf_range(0.7, 1.15)
	var star_mat := _star.material_override as StandardMaterial3D
	var bright := randf_range(0.8, 1.0)
	var energy := randf_range(2.5, 4.0) * sqrt(size)
	var dim := func(k: float) -> void:
		var c := Color(bright * k, bright * k, bright * k, k)
		_mat.albedo_color = c
		star_mat.albedo_color = c
		_light.light_energy = k * energy
	_tw = create_tween()
	_tw.tween_method(dim, 1.0, 0.0, randf_range(0.04, 0.06)).set_ease(Tween.EASE_IN)
	_tw.tween_callback(func() -> void: visible = false)
	_puff()


func _puff() -> void:
	## a little grey smoke drifting out of the barrel and up, left behind in the air as the gun moves
	var p := CPUParticles3D.new()
	p.top_level = true
	p.one_shot = true
	p.amount = 4
	p.lifetime = 1.3
	p.explosiveness = 0.85
	p.local_coords = false
	p.direction = Vector3(0, 0, 1)
	p.spread = 25.0
	p.initial_velocity_min = 0.3 * size
	p.initial_velocity_max = 0.9 * size
	p.damping_min = 1.2
	p.damping_max = 2.0
	p.gravity = Vector3(0, 0.22, 0)
	p.angle_min = 0.0
	p.angle_max = 360.0
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.35))
	grow.add_point(Vector2(1, 1.6))
	p.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, Color(0.78, 0.78, 0.76, 0.22))
	fade.set_color(1, Color(0.85, 0.85, 0.84, 0.0))
	p.color_ramp = fade
	var q := QuadMesh.new()
	q.size = Vector2(0.14, 0.14) * size
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _smoke_tex
	m.disable_receive_shadows = true
	q.material = m
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	p.global_transform = global_transform.orthonormalized()
	p.emitting = true
	get_tree().create_timer(p.lifetime + 0.2).timeout.connect(p.queue_free)


func _glow_material(tex: Texture2D) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = false
	m.albedo_texture = tex
	m.disable_receive_shadows = true
	return m


static func _heat(a: float) -> Color:
	## white-hot in the middle, yellow, then orange and red at the edges
	var c := Color(1.0, 0.35, 0.08).lerp(Color(1.0, 0.75, 0.25), smoothstep(0.0, 0.45, a))
	c = c.lerp(Color(1.0, 0.97, 0.85), smoothstep(0.55, 0.95, a))
	c.a = clampf(a * 1.4, 0.0, 1.0)
	return c


static func _make_textures() -> void:
	var rnd := RandomNumberGenerator.new()
	rnd.seed = 7
	# the flame from the side: the muzzle at the bottom row, the tip at the top; it swells out, then
	# narrows to a ragged tip, with a hot core near the muzzle
	var w := 48
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		var v := 1.0 - float(y) / (h - 1)                      # 0 at the muzzle, 1 at the tip
		var width := 0.18 + 0.82 * sin(PI * pow(v, 0.55)) * (1.0 - v * 0.35) + 0.1 * sin(v * 23.0)
		for x in w:
			var u := absf((x + 0.5) / w * 2.0 - 1.0)
			var edge := clampf(1.0 - u / maxf(width, 0.05), 0.0, 1.0)
			var a := pow(edge, 1.3) * pow(1.0 - v, 0.9) + 0.5 * exp(-v * 9.0) * pow(edge, 3.0)
			img.set_pixel(x, y, _heat(clampf(a, 0.0, 1.0)))
	_flame_tex = ImageTexture.create_from_image(img)
	# the flame from the front: a hot round core and five uneven petals
	var n := 96
	img = Image.create(n, n, false, Image.FORMAT_RGBA8)
	var petals := []
	for i in 5:
		petals.append([TAU * (i + rnd.randf_range(-0.15, 0.15)) / 5.0, rnd.randf_range(0.6, 1.0)])
	for y in n:
		for x in n:
			var d := Vector2((x + 0.5) / n * 2.0 - 1.0, (y + 0.5) / n * 2.0 - 1.0)
			var r := d.length()
			var ang := d.angle()
			var reach := 0.28
			for pt in petals:
				var off := angle_difference(ang, pt[0])
				reach = maxf(reach, pt[1] * exp(-off * off * 18.0))
			var a := clampf(1.0 - r / reach, 0.0, 1.0)
			a = pow(a, 1.2) + exp(-r * r * 30.0) * 0.8
			img.set_pixel(x, y, _heat(clampf(a, 0.0, 1.0)))
	_star_tex = ImageTexture.create_from_image(img)
	# a soft round puff for the smoke
	n = 64
	img = Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var r := Vector2((x + 0.5) / n * 2.0 - 1.0, (y + 0.5) / n * 2.0 - 1.0).length()
			var a := pow(clampf(1.0 - r, 0.0, 1.0), 2.0) * (0.85 + 0.15 * rnd.randf())
			img.set_pixel(x, y, Color(1, 1, 1, a))
	_smoke_tex = ImageTexture.create_from_image(img)
