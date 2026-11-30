extends Control
## Round minimap, bottom-left: a live top-down view of the world around the player that turns with the
## camera (up = where the camera looks). White arrow = you, coloured dots = cars, N = north.
const RANGE := 240.0               # metres across
const PX := 210
var player: Node3D
var view: SubViewport
var cam: Camera3D
var _tick := 0
var _tex: TextureRect

func setup(p: Node3D) -> void:
	player = p
	custom_minimum_size = Vector2(PX, PX)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	view = SubViewport.new()
	view.size = Vector2i(PX, PX)
	view.msaa_3d = Viewport.MSAA_2X
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(view)
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = RANGE
	cam.near = 1.0
	cam.far = 900.0
	var env := Environment.new()               # plain lighting: no fog, no screen effects, cheap to draw
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.16, 0.36, 0.5)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.9
	cam.environment = env
	view.add_child(cam)
	var tex := TextureRect.new()
	tex.texture = view.get_texture()
	tex.size = size
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE       # the picture fills the circle whatever its resolution
	tex.stretch_mode = TextureRect.STRETCH_SCALE
	_tex = tex
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = "shader_type canvas_item;\nvoid fragment(){ float d = distance(UV, vec2(0.5)); COLOR = texture(TEXTURE, UV); COLOR.a = 1.0 - smoothstep(0.485, 0.5, d); }"
	var sm := ShaderMaterial.new()
	sm.shader = sh
	tex.material = sm
	tex.show_behind_parent = true
	add_child(tex)

func _heading() -> float:
	return player.pivot.rotation.y

func _process(_d: float) -> void:
	if player == null:
		return
	var h := _heading()
	var at: Vector3 = player.global_position
	cam.global_transform = Transform3D(Basis(Vector3.UP, h) * Basis(Vector3.RIGHT, -PI / 2), at + Vector3(0, 400, 0))
	# render at the size it is shown: the interface scales with the window, the map stays sharp
	var k: float = get_global_transform_with_canvas().get_scale().x * get_viewport().get_final_transform().get_scale().x
	var want := Vector2i(int(PX * k), int(PX * k)).clamp(Vector2i(PX, PX), Vector2i(PX * 4, PX * 4))
	if view.size != want:
		view.size = want
	_tick += 1
	if _tick % 2 == 0:
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
	queue_redraw()

func _to_map(world: Vector3) -> Vector2:
	var local: Vector3 = cam.global_transform.affine_inverse() * world
	return size * 0.5 + Vector2(local.x, -local.y) * (PX / RANGE)

func _draw() -> void:
	var c := size * 0.5
	var r := PX * 0.5
	draw_arc(c, r - 1.0, 0, TAU, 72, Color(0.03, 0.04, 0.06, 0.9), 4.0, true)
	draw_arc(c, r - 3.0, 0, TAU, 72, Color(1, 1, 1, 0.5), 1.0, true)
	for car in get_tree().get_nodes_in_group("car"):
		var m := _to_map(car.global_position)
		if m.distance_to(c) > r - 8.0:
			m = c + (m - c).normalized() * (r - 8.0)          # off the map: pinned to the rim
		var col: Color = Color(0.25, 0.25, 0.25) if car.exploded else car.paint
		draw_circle(m, 5.5, Color(0, 0, 0, 0.8))
		draw_circle(m, 4.0, col.lightened(0.15))
	# you: an arrow pointing where the character (or the car) faces
	var facing: float = player.vehicle.global_rotation.y if player.vehicle != null else player.model.rotation.y
	var a := -(facing - _heading()) + PI                       # screen angle; 0 = up
	var f := Vector2(sin(a), -cos(a)) * -1.0
	var s := Vector2(-f.y, f.x)
	var pts := PackedVector2Array([c + f * 10.0, c - f * 7.0 + s * 7.0, c - f * 3.0, c - f * 7.0 - s * 7.0])
	draw_colored_polygon(pts, Color.WHITE)
	draw_polyline(pts + PackedVector2Array([pts[0]]), Color(0, 0, 0, 0.9), 1.5, true)
	# north marker on the rim (world north = -z)
	var n := _to_map(cam.global_position + Vector3(0, 0, -1000.0)) - c
	var np := c + n.normalized() * (r - 13.0)
	draw_circle(np, 9.0, Color(0.03, 0.04, 0.06, 0.9))
	var font := get_theme_default_font()
	draw_string(font, np + Vector2(-4.5, 5.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.45, 0.35))
