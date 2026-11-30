extends Control
## The full map (Tab): the whole region with you on it. The arrow is you and points where you face;
## dots are the cars; named places are where J travels. Mouse wheel zooms in on your position.
var player: Node3D
var texture: Texture2D
var bounds := Rect2()              # world x / z covered by the texture
var spots := []                    # [[name, x, z], ...]
var zoom := 1.0
var _pulse := 0.0

func setup(p: Node3D, tex: Texture2D, world: Rect2, places: Array) -> void:
	player = p
	texture = tex
	bounds = world
	spots = places
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

func step_zoom(dir: int) -> void:
	var levels := [1.0, 2.0, 4.0, 8.0]
	zoom = levels[clampi(levels.find(zoom) + dir, 0, levels.size() - 1)]

func _process(delta: float) -> void:
	if visible:
		_pulse = fmod(_pulse + delta, 1.2)
		queue_redraw()

func _draw() -> void:
	if texture == null:
		return
	var font := get_theme_default_font()
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.05, 0.86))
	var side := minf(size.x, size.y) - 70.0
	var frame := Rect2((size - Vector2(side, side)) * 0.5 + Vector2(0, 2), Vector2(side, side))
	var me := Vector2(player.global_position.x, player.global_position.z)
	# the part of the world that is showing
	var span := bounds.size / zoom
	var centre := bounds.get_center() if zoom <= 1.0 else me
	var half := span * 0.5
	centre.x = clampf(centre.x, bounds.position.x + half.x, bounds.end.x - half.x)
	centre.y = clampf(centre.y, bounds.position.y + half.y, bounds.end.y - half.y)
	var view := Rect2(centre - half, span)
	var ts := Vector2(texture.get_size())
	draw_texture_rect_region(texture, frame, Rect2((view.position - bounds.position) / bounds.size * ts, view.size / bounds.size * ts))
	draw_rect(frame, Color(1, 1, 1, 0.55), false, 2.0)
	var to_map := func(w: Vector2) -> Vector2: return frame.position + (w - view.position) / view.size * frame.size
	# travel places
	var taken: Array[Rect2] = []
	for s in spots:
		var m: Vector2 = to_map.call(Vector2(s[1], s[2]))
		if not frame.has_point(m):
			continue
		draw_circle(m, 5.0, Color(0, 0, 0, 0.8))
		draw_circle(m, 3.5, Color(1.0, 0.85, 0.3))
		var label: String = s[0]
		var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		var at := m + Vector2(8, 4)
		if at.x + w > frame.end.x:
			at.x = m.x - 8 - w
		var box := Rect2(at + Vector2(0, -13), Vector2(w, 16))
		var clash := false
		for other in taken:
			clash = clash or other.intersects(box)
		if clash:
			continue                                   # names that would overlap are left out until you zoom in
		taken.append(box)
		draw_string_outline(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color(0, 0, 0, 0.9))
		draw_string(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.93, 0.7))
	# cars
	for car in get_tree().get_nodes_in_group("car"):
		var m: Vector2 = to_map.call(Vector2(car.global_position.x, car.global_position.z))
		if frame.has_point(m):
			draw_circle(m, 5.0, Color(0, 0, 0, 0.85))
			draw_circle(m, 3.5, (Color(0.3, 0.3, 0.3) if car.exploded else (car.paint as Color).lightened(0.2)))
	# you
	var p: Vector2 = to_map.call(me)
	var grow := _pulse / 1.2
	draw_arc(p, 10.0 + grow * 26.0, 0, TAU, 40, Color(1, 1, 1, 0.8 * (1.0 - grow)), 2.0, true)
	var facing: float = player.vehicle.global_rotation.y if player.vehicle != null else player.model.rotation.y
	var f := Vector2(sin(facing), cos(facing))                 # world +z is down the screen
	var sdir := Vector2(-f.y, f.x)
	var pts := PackedVector2Array([p + f * 14.0, p - f * 9.0 + sdir * 9.0, p - f * 4.0, p - f * 9.0 - sdir * 9.0])
	draw_colored_polygon(pts, Color(1.0, 0.3, 0.25))
	draw_polyline(pts + PackedVector2Array([pts[0]]), Color.WHITE, 2.0, true)
	# captions
	var title := "CRESCENT SOUND"
	draw_string(font, Vector2(frame.position.x, frame.position.y - 10), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color.WHITE)
	var info := "You: x %d  z %d    N is up    zoom x%d (mouse wheel)    Tab closes" % [int(me.x), int(me.y), int(zoom)]
	var iw := font.get_string_size(info, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	draw_string(font, Vector2(frame.end.x - iw, frame.end.y + 19), info, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 1, 1, 0.8))
	var np := frame.position + Vector2(frame.size.x - 26, 30)
	draw_circle(np, 15.0, Color(0, 0, 0, 0.7))
	draw_colored_polygon(PackedVector2Array([np + Vector2(0, -11), np + Vector2(6, 6), np + Vector2(-6, 6)]), Color(1.0, 0.4, 0.3))
	draw_string(font, np + Vector2(-4.5, 12), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
