extends Control
## Speedometer shown at the top of the screen while driving: dial to 240 km/h, needle, digital readout.
const MAX := 240.0
const A0 := deg_to_rad(150.0)      # needle at 0
const A1 := deg_to_rad(390.0)      # needle at MAX
var kmh := 0.0
var shown := 0.0
var dead := false
var gear := 1          # 0 reverse, 1..5 (car.gd's automatic)

func _ready() -> void:
	custom_minimum_size = Vector2(190, 150)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _process(delta: float) -> void:
	shown = lerpf(shown, kmh, minf(1.0, delta * 10.0))
	queue_redraw()

func _draw() -> void:
	var c := Vector2(size.x * 0.5, 96.0)
	var r := 84.0
	var font := get_theme_default_font()
	draw_circle(c, r + 8.0, Color(0.03, 0.04, 0.06, 0.78))
	draw_arc(c, r + 8.0, 0, TAU, 64, Color(1, 1, 1, 0.25), 2.0, true)
	draw_arc(c, r - 3.0, A0, A1, 64, Color(1, 1, 1, 0.18), 5.0, true)
	draw_arc(c, r - 3.0, lerpf(A0, A1, 180.0 / MAX), A1, 24, Color(0.95, 0.2, 0.15, 0.9), 5.0, true)    # red zone
	draw_arc(c, r - 3.0, A0, lerpf(A0, A1, clampf(shown / MAX, 0.0, 1.0)), 64, Color(0.35, 0.85, 1.0), 5.0, true)
	for k in 25:
		var v := k * 10.0
		var a := lerpf(A0, A1, v / MAX)
		var d := Vector2(cos(a), sin(a))
		var major := k % 2 == 0
		draw_line(c + d * (r - (16.0 if major else 11.0)), c + d * (r - 7.0), Color(1, 1, 1, 0.9 if major else 0.5), 2.0 if major else 1.0, true)
		if k % 4 == 0:
			var t := str(int(v))
			var ts := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
			draw_string(font, c + d * (r - 29.0) - Vector2(ts.x * 0.5, -4.0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.85))
	var na := lerpf(A0, A1, clampf(shown / MAX, 0.0, 1.0))
	var nd := Vector2(cos(na), sin(na))
	draw_line(c - nd * 12.0, c + nd * (r - 14.0), Color(1.0, 0.35, 0.2), 3.0, true)
	draw_circle(c, 6.0, Color(0.9, 0.9, 0.9))
	var big := str(int(round(shown)))
	var bs := font.get_string_size(big, HORIZONTAL_ALIGNMENT_LEFT, -1, 30)
	draw_string(font, c + Vector2(-bs.x * 0.5, 44.0), big, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color(1, 0.3, 0.25) if dead else Color.WHITE)
	var us := font.get_string_size("km/h", HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
	draw_string(font, c + Vector2(-us.x * 0.5, 60.0), "km/h", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.7))
	var g := "R" if gear == 0 else str(gear)
	var gs := font.get_string_size(g, HORIZONTAL_ALIGNMENT_LEFT, -1, 18)
	draw_string(font, c + Vector2(44.0 - gs.x * 0.5, 58.0), g, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1.0, 0.75, 0.3) if gear == 0 else Color(0.35, 0.85, 1.0))
