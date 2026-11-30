extends CanvasLayer
signal view_chosen(id:int)
signal weather_chosen(id:int)
signal time_chosen
signal phase_chosen
signal plan_chosen
signal lens_chosen
signal walk_chosen
var time:Button
var cycle:Button
var land:Button
var lens:Button
var walking:Button
var places:OptionButton
var forecasts:OptionButton
var hint:Label
var bar:HBoxContainer
var header:PanelContainer
var help:PanelContainer
var tip_time:=0.
var idle_text:="Drag to pan   ·   Right-drag to orbit   ·   Scroll to zoom"
func _panel()->StyleBoxFlat:
	var box:=StyleBoxFlat.new();box.bg_color=Color("#132729ec");box.border_color=Color("#4b6868")
	box.set_border_width_all(1);box.set_corner_radius_all(10);box.content_margin_left=12;box.content_margin_right=12
	box.content_margin_top=7;box.content_margin_bottom=7;return box
func _style(b:Button):
	b.focus_mode=Control.FOCUS_ALL;b.custom_minimum_size.y=32;b.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
	for name_ in ["normal","hover","pressed","focus"]:
		var skin:=_panel();skin.set_border_width_all(0)
		skin.bg_color=Color("#213d3e") if name_=="normal" else Color("#36615a") if name_=="hover" else Color("#477267")
		if name_=="focus":skin.draw_center=false;skin.border_color=Color("#e7bf78");skin.set_border_width_all(2)
		b.add_theme_stylebox_override(name_,skin)
	b.add_theme_color_override("font_color",Color("#f3eedd"));b.add_theme_font_size_override("font_size",14)
func _add(title:String,tooltip:String,callback:Callable)->Button:
	var b:=Button.new();b.text=title;b.tooltip_text=tooltip;_style(b);bar.add_child(b);b.pressed.connect(callback);return b
func setup(views:Array,conditions:Array) -> void:
	var host:=Control.new();add_child(host);host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);host.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var font:=SystemFont.new();font.font_names=["Avenir Next","Helvetica Neue"];var theme:=Theme.new();theme.default_font=font;host.theme=theme
	header=PanelContainer.new();host.add_child(header);header.position=Vector2(20,20);header.add_theme_stylebox_override("panel",_panel())
	bar=HBoxContainer.new();bar.add_theme_constant_override("separation",7);header.add_child(bar)
	var title:=Label.new();title.text="Crescent Sound";title.add_theme_font_size_override("font_size",22);title.add_theme_color_override("font_color",Color("#f3e9cc"));bar.add_child(title)
	bar.add_child(VSeparator.new());places=OptionButton.new();_style(places);places.clip_text=true;places.custom_minimum_size.x=190
	places.fit_to_longest_item=false;places.tooltip_text="Jump to an authored Blender camera";bar.add_child(places)
	for i in views.size():
		var name_:String=views[i].name
		var label:=name_.split("|")[-1].strip_edges().capitalize()
		if i==0:label="Central watershed"
		places.add_item(label,i)
	places.item_selected.connect(func(i:int):view_chosen.emit(i))
	time=_add("11:30","Switch day / night  [N]",func():time_chosen.emit())
	cycle=_add("Pause","Pause or resume the daylight clock  [Space]",func():phase_chosen.emit())
	forecasts=OptionButton.new();_style(forecasts);forecasts.add_item("Auto weather")
	for n:String in conditions:forecasts.add_item(n)
	forecasts.tooltip_text="Choose a coastal weather front";bar.add_child(forecasts)
	forecasts.item_selected.connect(func(i:int):weather_chosen.emit(i-1))
	land=_add("Land use","Show or hide the Blender planning overlay  [P]",func():plan_chosen.emit())
	lens=_add("Tilt-shift","Soften distant scenery in angled map views  [T]",func():lens_chosen.emit())
	lens.toggle_mode=true
	lens.set_pressed_no_signal(true)
	walking=_add("Walk","Walk on the terrain and bridge decks  [F]",func():walk_chosen.emit())
	_add("?","Navigation and simulation controls",func():help.visible=not help.visible)
	hint=Label.new();host.add_child(hint);hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT);hint.offset_left=22;hint.offset_top=-42;hint.text=idle_text;hint.mouse_filter=Control.MOUSE_FILTER_IGNORE
	hint.add_theme_color_override("font_color",Color("#fff8e5"));hint.add_theme_constant_override("outline_size",5);hint.add_theme_color_override("font_outline_color",Color("#14272ae3"))
	help=PanelContainer.new();host.add_child(help);help.position=Vector2(20,84);help.add_theme_stylebox_override("panel",_panel());help.visible=false
	var keys:=Label.new();keys.text="Map navigation\n\nW A S D    Pan or walk\nQ / E      Orbit\n1 / 2 / 3    City centre / riverfront / harbor\nScroll or pinch    Zoom within the district\nP       Land-use plan\nT       Toggle tilt-shift\nF       Enter or leave ground view\nB       Release a float on the water under the pointer\nN / Space    Day or night / pause the clock\nF12    Save a 5K photograph\nTab    Hide or show controls\nEsc    Release the pointer or return to the map";help.add_child(keys)
func note(text_:String):
	hint.text=text_;tip_time=5.
func status(hour:float,running:bool,planning:bool,on_foot:bool,weather:String,delta:float):
	var minute:=roundi(hour*60.)%1440
	time.text=("%02d:%02d"%[minute/60,minute%60]);cycle.text="Pause" if running else "Resume"
	land.text="Land use ✓" if planning else "Land use";walking.text="Map" if on_foot else "Walk"
	forecasts.set_item_text(0,"Auto · "+weather)
	tip_time-=delta
	if tip_time<=0:hint.text="WASD to walk   ·   Mouse to look   ·   F to return" if on_foot else idle_text
