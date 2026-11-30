extends RefCounted
## Blood: droplet sprays, a fine mist, wounds that stay on the body where the bullet went in (and out),
## spatter on the wall or ground behind, drips under someone who is bleeding, and a pool under a body.
## Everything is static; the textures are drawn once in code (warm() makes them up front).
##   spray(ctx, at, dir, amount)          droplets out along the bullet, a few back towards the shooter, a mist puff
##   wound(skeleton, bone, at, dir, size) a dark wet mark painted on the skin / clothes, riding on that bone
##   spatter(ctx, at, dir, amount)        splashes on whatever is behind and under the hit
##   drip(ctx, at)                        one drop on the ground
##   pool(ctx, at)                        a pool spreading under a body

const MAX_DECALS := 160
const BLOOD := Color(0.36, 0.012, 0.02)

static var _tex := {}                   # kind -> Array[Texture2D]
static var _drop_mesh: Mesh
static var _mist_mesh: Mesh
static var _live: Array = []            # world decals, oldest first


static func warm() -> void:
	if not _tex.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 7341
	for kind in ["splat", "wound", "pool", "drop"]:
		var list := []
		for i in (4 if kind == "splat" else 3):
			list.append(_make(kind, rng))
		_tex[kind] = list
	# droplets: small, dark, glossy
	var s := SphereMesh.new()
	s.radius = 0.009
	s.height = 0.022
	s.radial_segments = 6
	s.rings = 3
	var m := StandardMaterial3D.new()
	m.albedo_color = BLOOD
	m.roughness = 0.18
	m.metallic_specular = 0.7
	s.material = m
	_drop_mesh = s
	# mist: a soft red puff, faded by the particles' colour ramp
	var q := QuadMesh.new()
	q.size = Vector2(0.22, 0.22)
	var mm := StandardMaterial3D.new()
	mm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mm.vertex_color_use_as_albedo = true
	mm.albedo_texture = _soft_dot()
	mm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	q.material = mm
	_mist_mesh = q


static func _pick(kind: String) -> Texture2D:
	warm()
	var list: Array = _tex[kind]
	return list[randi() % list.size()]


# ------------------------------------------------------------------ particles

static func spray(ctx: Node3D, at: Vector3, dir: Vector3, amount := 1.0) -> void:
	## a bullet hit: most of it goes on with the bullet, a little comes back out of the entry
	warm()
	var host := _host(ctx)
	if host == null:
		return
	dir = dir.normalized()
	_burst(host, at, dir, int(16 * amount) + 4, 16.0, 2.6, 6.0, 0.9)
	_burst(host, at, -dir, int(6 * amount) + 2, 38.0, 0.8, 2.4, 0.7)
	_mist(host, at, dir, amount)


static func _burst(host: Node, at: Vector3, dir: Vector3, count: int, spread: float, v_min: float, v_max: float, life: float) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = maxi(count, 1)
	p.lifetime = life
	p.explosiveness = 0.92
	p.mesh = _drop_mesh
	p.direction = Vector3(0, 0, -1)
	p.spread = spread
	p.initial_velocity_min = v_min
	p.initial_velocity_max = v_max
	p.gravity = Vector3(0, -9.8, 0)
	p.damping_min = 0.5
	p.damping_max = 2.0
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.6
	host.add_child(p)
	p.global_transform = Transform3D(_look(dir), at)
	p.emitting = true
	host.get_tree().create_timer(life + 0.3).timeout.connect(p.queue_free)


static func _mist(host: Node, at: Vector3, dir: Vector3, amount: float) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 5 + int(amount * 3)
	p.lifetime = 0.45
	p.explosiveness = 1.0
	p.mesh = _mist_mesh
	p.direction = Vector3(0, 0, -1)
	p.spread = 30.0
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 1.4
	p.gravity = Vector3(0, -0.6, 0)
	p.damping_min = 2.0
	p.damping_max = 3.0
	p.scale_amount_min = 0.5 * clampf(amount, 0.6, 1.6)
	p.scale_amount_max = 1.1 * clampf(amount, 0.6, 1.6)
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.4))
	grow.add_point(Vector2(1, 1.6))
	p.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, Color(0.3, 0.012, 0.02, 0.4))       # unlit, so kept dark: a wet haze, not a glow
	fade.set_color(1, Color(0.2, 0.005, 0.01, 0.0))
	p.color_ramp = fade
	host.add_child(p)
	p.global_transform = Transform3D(_look(dir), at)
	p.emitting = true
	host.get_tree().create_timer(0.8).timeout.connect(p.queue_free)


# ------------------------------------------------------------------ marks

static func wound(skeleton: Skeleton3D, bone: int, at: Vector3, dir: Vector3, size := 0.085) -> void:
	## A wet dark mark painted onto whatever is there (skin, shirt, jacket), carried by the bone so it
	## moves with the body. The decal looks along the bullet, so it paints the surface facing the shooter.
	if bone < 0 or not skeleton.is_inside_tree():
		return
	warm()
	var att: BoneAttachment3D = skeleton.get_node_or_null("Wounds_%d" % bone)
	if att == null:
		att = BoneAttachment3D.new()
		att.name = "Wounds_%d" % bone
		att.bone_idx = bone
		skeleton.add_child(att)
	if att.get_child_count() > 6:                       # a body only carries so many
		att.get_child(0).queue_free()
	var d := Decal.new()
	d.texture_albedo = _pick("wound")
	d.size = Vector3(size, 0.12, size)
	d.normal_fade = 0.35
	d.upper_fade = 0.2
	d.lower_fade = 0.2
	d.albedo_mix = 1.0
	att.add_child(d)
	# where the bone is now; the attachment catches up on the skeleton's next update
	var bone_xf: Transform3D = skeleton.global_transform * skeleton.get_bone_global_pose(bone)
	var world := Transform3D(_face(-dir.normalized(), randf() * TAU), at)
	d.transform = bone_xf.affine_inverse() * world


static func spatter(ctx: Node3D, at: Vector3, dir: Vector3, amount := 1.0, exclude: Array = []) -> void:
	## the droplets land: on the wall / car / ground behind the hit, and on the ground under it
	var host := _host(ctx)
	if host == null:
		return
	var space := ctx.get_world_3d().direct_space_state
	dir = dir.normalized()
	var reach := 2.4 + amount * 1.2
	var fly := (dir + Vector3(0, -0.22, 0)).normalized()
	var q := PhysicsRayQueryParameters3D.create(at, at + fly * reach, 1)
	q.exclude = exclude
	var hit := space.intersect_ray(q)
	if hit:
		var dist: float = at.distance_to(hit.position)
		var sz := lerpf(0.75, 0.35, dist / reach) * clampf(amount, 0.6, 1.5)
		_splat_later(ctx, hit, "splat", sz, dist / 6.5)
	# under the hit: the drops that fall straight down
	var below := at + Vector3(dir.x, 0, dir.z) * randf_range(0.15, 0.45)
	var q2 := PhysicsRayQueryParameters3D.create(below, below + Vector3(0, -3.0, 0), 1)
	q2.exclude = exclude
	var floor_hit := space.intersect_ray(q2)
	if floor_hit:
		_splat_later(ctx, floor_hit, "splat", randf_range(0.25, 0.42) * clampf(amount, 0.6, 1.4), 0.35)


static func drip(ctx: Node3D, at: Vector3) -> void:
	var host := _host(ctx)
	if host == null:
		return
	var q := PhysicsRayQueryParameters3D.create(at + Vector3(0, 0.5, 0), at + Vector3(0, -2.0, 0), 1)
	var hit := ctx.get_world_3d().direct_space_state.intersect_ray(q)
	if hit:
		_splat(host, hit, "drop", randf_range(0.07, 0.14))


static func pool(ctx: Node3D, at: Vector3) -> void:
	## a dark pool that spreads out from under a body over several seconds
	var host := _host(ctx)
	if host == null:
		return
	var q := PhysicsRayQueryParameters3D.create(at + Vector3(0, 0.6, 0), at + Vector3(0, -2.0, 0), 1)
	var hit := ctx.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return
	var d := _splat(host, hit, "pool", 0.15)
	d.modulate = Color(0.85, 0.85, 0.85, 1.0)
	var full := randf_range(1.15, 1.6)
	var tw := d.create_tween()
	tw.tween_property(d, "size", Vector3(full, 0.4, full), randf_range(7.0, 10.0)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


static func _splat_later(ctx: Node3D, hit: Dictionary, kind: String, size: float, delay: float) -> void:
	var tree := ctx.get_tree()
	if delay <= 0.02:
		_splat(_host(ctx), hit, kind, size)
		return
	tree.create_timer(delay).timeout.connect(func() -> void:
		var h := tree.current_scene
		if h != null and (hit.collider == null or is_instance_valid(hit.collider)):
			_splat(h, hit, kind, size))


static func _splat(host: Node, hit: Dictionary, kind: String, size: float) -> Decal:
	warm()
	var d := Decal.new()
	d.texture_albedo = _pick(kind)
	d.size = Vector3(size, 0.3, size)
	d.normal_fade = 0.45
	d.upper_fade = 0.25
	d.lower_fade = 0.25
	d.cull_mask = 1
	# on something that moves (a car, a crate) the mark rides along with it
	var on = hit.get("collider")
	var parent: Node = on if is_instance_valid(on) and on is RigidBody3D else host
	parent.add_child(d)
	d.global_transform = Transform3D(_face(hit.normal, randf() * TAU), hit.position)
	_live.append(d)
	while _live.size() > MAX_DECALS:
		var old = _live.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	# dries and fades after a couple of minutes
	var tw := d.create_tween()
	tw.tween_interval(randf_range(110.0, 160.0))
	tw.tween_property(d, "modulate:a", 0.0, 8.0)
	tw.tween_callback(d.queue_free)
	return d


# ------------------------------------------------------------------ helpers

static func _host(ctx: Node) -> Node:
	if ctx == null or not ctx.is_inside_tree():
		return null
	var s := ctx.get_tree().current_scene
	return s if s != null else ctx.get_parent()


static func _look(dir: Vector3) -> Basis:
	## a basis whose -Z points along dir
	var up := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
	return Basis.looking_at(dir, up)


static func _face(normal: Vector3, spin: float) -> Basis:
	## a basis whose +Y is the surface normal (a decal projects along -Y), turned about it by spin
	var y := normal.normalized()
	var ref := Vector3.UP if absf(y.y) < 0.95 else Vector3.FORWARD
	var x := ref.cross(y).normalized()
	var z := x.cross(y)
	return Basis(y, spin) * Basis(x, y, z)


static func _soft_dot() -> Texture2D:
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var r := Vector2(x + 0.5 - n * 0.5, y + 0.5 - n * 0.5).length() / (n * 0.5)
			var a := clampf(1.0 - r, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	return ImageTexture.create_from_image(img)


static func _make(kind: String, rng: RandomNumberGenerator) -> Texture2D:
	## A splash drawn from round blobs: a body, lobes round it, flung droplets and short streaks.
	## The blobs are summed into a field, roughened with noise and cut off: thick in the middle, crisp at the edge.
	var n := 128
	var field := PackedFloat32Array()
	field.resize(n * n)
	var blobs := []                               # [x, y, r] in 0..1
	match kind:
		"splat":
			blobs.append([0.5, 0.5, rng.randf_range(0.17, 0.22)])
			for i in rng.randi_range(3, 6):
				var a := rng.randf() * TAU
				var d := rng.randf_range(0.08, 0.2)
				blobs.append([0.5 + cos(a) * d, 0.5 + sin(a) * d, rng.randf_range(0.06, 0.12)])
			var main_way := rng.randf() * TAU      # most droplets are flung one way
			for i in rng.randi_range(12, 22):
				var a := main_way + rng.randfn(0.0, 0.9)
				var d := rng.randf_range(0.22, 0.46)
				blobs.append([0.5 + cos(a) * d, 0.5 + sin(a) * d, rng.randf_range(0.01, 0.035)])
			for i in rng.randi_range(2, 4):        # streaks: a row of shrinking drops
				var a := main_way + rng.randfn(0.0, 0.6)
				var r := 0.045
				for k in 6:
					var d := 0.2 + k * 0.04
					blobs.append([0.5 + cos(a) * d, 0.5 + sin(a) * d, r])
					r *= 0.78
		"wound":
			blobs.append([0.5, 0.5, rng.randf_range(0.2, 0.26)])
			for i in rng.randi_range(4, 7):
				var a := rng.randf() * TAU
				var d := rng.randf_range(0.12, 0.3)
				blobs.append([0.5 + cos(a) * d, 0.5 + sin(a) * d, rng.randf_range(0.05, 0.11)])
			for i in rng.randi_range(2, 3):        # runs downwards from the hole
				var x := 0.5 + rng.randf_range(-0.12, 0.12)
				for k in 7:
					blobs.append([x + rng.randf_range(-0.01, 0.01), 0.55 + k * 0.05, 0.05 - k * 0.004])
		"pool":
			blobs.append([0.5, 0.5, 0.3])
			for i in rng.randi_range(5, 8):
				var a := rng.randf() * TAU
				var d := rng.randf_range(0.12, 0.22)
				blobs.append([0.5 + cos(a) * d, 0.5 + sin(a) * d, rng.randf_range(0.12, 0.2)])
		"drop":
			blobs.append([0.5, 0.5, rng.randf_range(0.22, 0.3)])
			for i in rng.randi_range(3, 7):
				var a := rng.randf() * TAU
				var d := rng.randf_range(0.3, 0.44)
				blobs.append([0.5 + cos(a) * d, 0.5 + sin(a) * d, rng.randf_range(0.02, 0.05)])
	for b in blobs:
		var cx: float = b[0] * n
		var cy: float = b[1] * n
		var r: float = b[2] * n
		for y in range(maxi(0, int(cy - r)), mini(n, int(cy + r) + 1)):
			for x in range(maxi(0, int(cx - r)), mini(n, int(cx + r) + 1)):
				var q := (Vector2(x + 0.5 - cx, y + 0.5 - cy)).length_squared() / (r * r)
				if q < 1.0:
					field[y * n + x] += (1.0 - q) * (1.0 - q)
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.frequency = 0.09
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var hole := kind == "wound"
	for y in n:
		for x in n:
			var f := field[y * n + x]
			if f <= 0.0:
				continue
			var edge := f + noise.get_noise_2d(x, y) * 0.12
			var a := smoothstep(0.06, 0.16, edge)
			if a <= 0.0:
				continue
			var thick := clampf(f * 1.1, 0.0, 1.0)              # thicker blood is darker
			var c := Color(0.46 - 0.26 * thick, 0.018, 0.024, a * 0.96)
			if hole:
				var r := Vector2(x + 0.5 - n * 0.5, y + 0.5 - n * 0.5).length() / n
				var k := 1.0 - smoothstep(0.03, 0.07, r)     # the hole itself: almost black
				c = c.lerp(Color(0.06, 0.0, 0.005, 1.0), k)
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
