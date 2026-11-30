extends RefCounted
## The live 3D image gets a frame budget. HUD and photograph viewports retain
## their own resolution. Slow streaming frames never drive the resolution controller.
const Climate := preload("regional_climate.gd")
const PIXEL_BUDGET := 3700.0 * 1000.0   # ~2560 x 1440 before the frame-rate steps below (was 1.6 M: too soft)
const LEVELS := [1.0, .86, .74, .63]

var climate: Climate
var live_view: Viewport
var previous_msaa: Viewport.MSAA
var previous_mode: Viewport.Scaling3DMode
var previous_scale := 1.0
var previous_taa := true
var gpu := false
var photo_profile := true
var effects_tier := -1
var level := 0
var frames := 0
var slow := 0
var fast := 0
var elapsed := 0.0

func setup(view: Viewport, weather: Climate) -> void:
	climate = weather
	live_view = view
	gpu = RenderingServer.get_rendering_device() != null
	previous_msaa = view.msaa_3d
	previous_taa = view.use_taa
	previous_mode = view.scaling_3d_mode
	previous_scale = view.scaling_3d_scale
	if gpu:
		view.msaa_3d = Viewport.MSAA_DISABLED
		view.use_taa = true
		view.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
		resize(view)

func resize(view: Viewport) -> void:
	if not gpu:return
	var pixels := Vector2(view.get_texture().get_size())
	if pixels.x<=1.0 or pixels.y<=1.0:return
	var base := minf(1.0,sqrt(PIXEL_BUDGET/(pixels.x*pixels.y)))
	view.scaling_3d_scale = clampf(base * float(LEVELS[level]), .35, 1.0)

func update(view: Viewport, delta: float, settled: bool) -> bool:
	if not gpu or not settled or not view.get_window().has_focus() or delta<=0.0 or delta>.10:
		return false
	frames+=1
	slow+=int(delta>.0185)
	fast+=int(delta<.0135)
	elapsed+=delta
	if elapsed<1.2 or frames<35:return false
	var next:=level
	if slow>frames*.38:
		next=mini(LEVELS.size()-1,level+1)
	elif level>0 and fast>frames*.9:
		if elapsed<5.0:return false
		next=level-1
	frames=0;slow=0;fast=0;elapsed=0.
	if next==level:return false
	level=next
	resize(view)
	return true

func set_view(span: float, photo: bool) -> void:
	if photo!=photo_profile:
		if gpu:_global_shadows(photo)
		climate.environment.sky.radiance_size=Sky.RADIANCE_SIZE_512 if photo else Sky.RADIANCE_SIZE_128
		climate.sky_interval=.45 if photo else 1.5
		photo_profile=photo
	var tier:=3 if photo else (2 if span<85. else (1 if span<520. else 0))
	if tier==effects_tier:return
	effects_tier=tier
	var env:=climate.environment
	env.ssr_enabled=photo or span<520.
	env.ssr_max_steps=96 if photo else 32
	env.ssil_enabled=photo or span<85.

func _global_shadows(full: bool) -> void:
	var lights := "rendering/lights_and_shadows/"
	var shadow_size := int(ProjectSettings.get_setting_with_override(lights+"directional_shadow/size"))
	var depth_16 := bool(ProjectSettings.get_setting_with_override(lights+"directional_shadow/16_bits"))
	RenderingServer.directional_shadow_atlas_set_size(shadow_size if full else mini(4096,shadow_size),depth_16)
	var sun_quality := int(ProjectSettings.get_setting_with_override(lights+"directional_shadow/soft_shadow_filter_quality"))
	var local_quality := int(ProjectSettings.get_setting_with_override(lights+"positional_shadow/soft_shadow_filter_quality"))
	RenderingServer.directional_soft_shadow_filter_set_quality(sun_quality if full else mini(sun_quality,RenderingServer.SHADOW_QUALITY_SOFT_LOW))
	RenderingServer.positional_soft_shadow_filter_set_quality(local_quality if full else mini(local_quality,RenderingServer.SHADOW_QUALITY_SOFT_LOW))

func restore() -> void:
	if not gpu or not is_instance_valid(live_view):return
	if not photo_profile:_global_shadows(true)
	live_view.scaling_3d_mode=previous_mode
	live_view.scaling_3d_scale=previous_scale
	live_view.msaa_3d=previous_msaa
	live_view.use_taa=previous_taa
