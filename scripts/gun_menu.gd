extends Control
## Choosing a gun: G opens a row of cards (picture, name, rounds); click one, or press its number
## (1-4), to take it. G, Esc or the right mouse button closes it. A small card in the corner shows
## the gun in hand and its rounds the rest of the time.

signal picked(index: int)

const ICONS := ["res://assets/weapons/icons/pistol.png", "res://assets/weapons/icons/smg.png",
	"res://assets/weapons/icons/rifle.png", "res://assets/weapons/icons/sniper.png"]
const ACCENT := Color(1.0, 0.82, 0.18)        # the hi-vis yellow of the game's HUD
const CARD := Color(0.13, 0.14, 0.16, 0.92)
const CARD_HOVER := Color(0.2, 0.21, 0.24, 0.95)

var _cards: Array[Button] = []
var _rounds: Array[Label] = []
var _row: HBoxContainer
var _corner: PanelContainer
var _corner_icon: TextureRect
var _corner_text: Label


func build(guns: Array) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# the picker: a dim backdrop that catches stray clicks, and the cards along the bottom
	var picker := Control.new()
	picker.name = "Picker"
	picker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	picker.mouse_filter = Control.MOUSE_FILTER_STOP
	picker.visible = false
	add_child(picker)
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.35)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picker.add_child(dim)
	var title := Label.new()
	title.text = "Choose a gun   (click, or press 1-%d)" % guns.size()
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_outline_color", Color.BLACK)
	title.add_theme_constant_override("outline_size", 6)
	title.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.offset_left = -300
	title.offset_right = 300
	title.offset_top = -300
	title.offset_bottom = -268
	picker.add_child(title)
	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", 14)
	_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_row.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_row.offset_left = -480
	_row.offset_right = 480
	_row.offset_top = -255
	_row.offset_bottom = -45
	picker.add_child(_row)
	for i in guns.size():
		var card := Button.new()
		_row.add_child(card)
		card.custom_minimum_size = Vector2(222, 200)
		card.focus_mode = Control.FOCUS_NONE
		card.pressed.connect(func() -> void: picked.emit(i))
		for state in ["normal", "hover", "pressed"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = CARD_HOVER if state != "normal" else CARD
			sb.set_corner_radius_all(10)
			sb.set_border_width_all(2)
			sb.border_color = Color(1, 1, 1, 0.12) if state == "normal" else Color(1, 1, 1, 0.45)
			card.add_theme_stylebox_override(state, sb)
		var box := VBoxContainer.new()
		box.set_anchors_preset(Control.PRESET_FULL_RECT)
		box.offset_left = 10
		box.offset_right = -10
		box.offset_top = 8
		box.offset_bottom = -8
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(box)
		var top := HBoxContainer.new()
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(top)
		var key := Label.new()
		key.text = str(i + 1)
		key.add_theme_color_override("font_color", ACCENT)
		key.add_theme_font_size_override("font_size", 20)
		top.add_child(key)
		var gun_name := Label.new()
		gun_name.text = "  " + str(guns[i].name)
		gun_name.add_theme_font_size_override("font_size", 20)
		top.add_child(gun_name)
		var pic := TextureRect.new()
		pic.texture = load(ICONS[i])
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.custom_minimum_size = Vector2(200, 100)
		pic.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(pic)
		var info := Label.new()
		info.add_theme_font_size_override("font_size", 14)
		info.add_theme_color_override("font_color", Color(0.8, 0.82, 0.85))
		info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(info)
		_rounds.append(info)
		_cards.append(card)
	# the corner card: the gun in hand
	_corner = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.11, 0.12, 0.7)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 10
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	_corner.add_theme_stylebox_override("panel", sb)
	_corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_corner.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_corner.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_corner.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_corner.position = Vector2(-20, -20)
	add_child(_corner)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_corner.add_child(line)
	_corner_icon = TextureRect.new()
	_corner_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_corner_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_corner_icon.custom_minimum_size = Vector2(110, 55)
	_corner_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(_corner_icon)
	_corner_text = Label.new()
	_corner_text.add_theme_font_size_override("font_size", 18)
	_corner_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	line.add_child(_corner_text)


func is_open() -> bool:
	return (get_node("Picker") as Control).visible


func open(on: bool) -> void:
	(get_node("Picker") as Control).visible = on


func refresh(guns: RefCounted, shown: bool) -> void:
	## every frame: the corner card, and the cards' rounds and highlight while the picker is open
	_corner.visible = shown and not is_open()
	var w: Dictionary = guns.current()
	_corner_icon.texture = load(ICONS[guns.index])
	_corner_text.text = "%s\n%s" % [w.name, "reloading..." if guns.reloading > 0.0 else "%d / %d" % [guns.ammo[guns.index], w.mag]]
	_corner.position = size - _corner.size - Vector2(20, 20)
	if not is_open():
		return
	for i in _cards.size():
		var g: Dictionary = guns.LIST[i]
		_rounds[i].text = "%d / %d   %s" % [guns.ammo[i], g.mag, "automatic" if g.auto else "single shot"]
		var sb := _cards[i].get_theme_stylebox("normal") as StyleBoxFlat
		sb.border_color = ACCENT if i == guns.index else Color(1, 1, 1, 0.12)
		sb.set_border_width_all(3 if i == guns.index else 2)
