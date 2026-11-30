extends Node3D
## Survey cameras retain Blender's orthographic view; ground navigation uses real metre-scale collisions.
const RegionalGeometry := preload("regional_geometry.gd")
const WaterPhysics := preload("water_physics.gd")
const RegionalClimate := preload("regional_climate.gd")
const AtlasHud := preload("atlas_hud.gd")
const SurveyFloat := preload("survey_float.gd")
const MiniatureLens := preload("res://miniature_lens.gd")
const DrawQuality := preload("atlas_render_quality.gd")
const CITY_HOME := 39 # Ledger Square
const CITY_EXTENT := 2000.0
const MAX_FRAME_HEIGHT := 1100.0
const MIN_FRAME_HEIGHT := 1.35

var geometry := RegionalGeometry.new()
var tides := WaterPhysics.new()
var climate := RegionalClimate.new()
var hud := AtlasHud.new()
var camera := Camera3D.new()
var quality := DrawQuality.new()
var tilt_shift_enabled := true
var map_tilt: MiniatureLens
var photo_tilt: MiniatureLens
var focus := Vector3.ZERO
var span := MAX_FRAME_HEIGHT
var zoom_direction := 1.25
var yaw := 0.
var pitch := .65
var distance_to_focus := 6000.
var bookmark := 0
var walking := false
var walker: CharacterBody3D
var floats: Array[RigidBody3D] = []
var view_pending := true
var view_elapsed := 0.
var collision_elapsed := 0.
var status_elapsed := 0.
var saved_camera := {}
var photographing := false
var capture_view: SubViewport
var capture_lens: Camera3D
var initialized := false
var resize_after_photo := false

func _ready() -> void:
	get_window().title = "Mobopolis  ·  Crescent Sound Regional Atlas"
	add_child(geometry)
	geometry.initialize()
	tides.period = geometry.index.water.period
	add_child(climate)
	climate.initialize(geometry,tides)
	quality.setup(get_viewport(),climate)
	add_child(camera)
	camera.keep_aspect=Camera3D.KEEP_HEIGHT
	map_tilt=_install_tilt_shift(camera)
	camera.make_current()
	add_child(hud)
	hud.setup(geometry.index.cameras,RegionalClimate.NAMES)
	hud.view_chosen.connect(choose_view)
	hud.weather_chosen.connect(select_weather)
	hud.time_chosen.connect(switch_time)
	hud.phase_chosen.connect(pause_clock)
	hud.plan_chosen.connect(toggle_plan)
	hud.lens_chosen.connect(toggle_tilt_shift)
	hud.walk_chosen.connect(toggle_walk)
	get_viewport().size_changed.connect(_resize)
	choose_view(CITY_HOME)
	initialized=true

func _resize() -> void:
	if not initialized:return
	if photographing:
		resize_after_photo=true
		return
	quality.resize(get_viewport())
	if bookmark>=0 and not walking:
		choose_view(bookmark)
	else:
		_apply_camera(true)

func _max_span(aspect:float, elevation:float) -> float:
	# Bound both the width across the city and the ground covered along an inclined view.
	return minf(MAX_FRAME_HEIGHT, minf(CITY_EXTENT/maxf(aspect,.01),CITY_EXTENT*maxf(.025,absf(sin(elevation)))))

func _vec(v:Array) -> Vector3:
	return Vector3(v[0],v[1],v[2])

func surface_height(point:Vector2) -> float:
	var z:=tides.terrain(point)
	var water:=tides.at(point)
	if not water.is_empty():z=maxf(z,water.height)
	return maxf(z,-104.)

func choose_view(index:int) -> void:
	if walking:leave_walk()
	var v:Dictionary=geometry.index.cameras[index]
	var back:=_vec(v.back).normalized()
	var origin:=_vec(v.position)
	var travel:=origin.y/maxf(.001,back.y)
	for k in 9:
		var here:=origin-back*travel
		var y:=surface_height(Vector2(here.x,here.z))
		travel=lerpf(travel,(origin.y-y)/maxf(.001,back.y),.64)
	if back.y<=.025:
		# The camera beneath the Bay Road stays looks up; its optical axis never hits the ground.
		travel=maxf(20.,float(v.width)*2.)
	elif str(v.name).begins_with("Atlas detail |"):
		# The five eye-level optics are aimed at a sign face above the roadway.
		# Their nearly horizontal optical axis may meet the ground several blocks behind it.
		travel=19. if str(v.name).ends_with("Pedestrian crossing") else maxf(20.,float(v.width)*2.)
	focus=origin-back*travel
	yaw=atan2(back.x,back.z) if absf(back.y)<.999999 else atan2(-float(v.up[0]),-float(v.up[2]))
	pitch=asin(clampf(back.y,-1.,1.))
	var aspect:=get_viewport().get_visible_rect().size.aspect()
	span=minf(float(v.width)/clampf(aspect,.1,4./3.),_max_span(aspect,pitch))
	bookmark=index
	hud.places.select(index)
	_apply_camera(true)

func _basis() -> Basis:
	var back:=Vector3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch))
	var right:=Vector3(cos(yaw),0,-sin(yaw))
	return Basis(right,back.cross(right),back).orthonormalized()

func _install_tilt_shift(target_camera: Camera3D) -> MiniatureLens:
	var effect := MiniatureLens.new()
	var compositor := Compositor.new()
	compositor.compositor_effects = [effect]
	target_camera.compositor = compositor
	return effect

func _focus_tilt_shift(target_camera: Camera3D, effect: MiniatureLens) -> void:
	var survey_view := target_camera.projection == Camera3D.PROJECTION_ORTHOGONAL
	var active := tilt_shift_enabled and survey_view and not geometry.planning
	if active:
		var view_axis := target_camera.global_basis.z
		var pivot_depth := (target_camera.global_position - focus).dot(view_axis)
		effect.set_view(target_camera, focus, pivot_depth, false, get_process_delta_time())
	effect.enabled = active

func _apply_camera(immediately:bool=false) -> void:
	if walking and is_instance_valid(walker):
		camera.projection=Camera3D.PROJECTION_PERSPECTIVE
		camera.fov=65.;camera.near=.10;camera.far=11500.
		camera.transform=Transform3D(_basis(),walker.position+Vector3.UP*1.59)
		focus=walker.position
		distance_to_focus=0.
	else:
		camera.projection=Camera3D.PROJECTION_ORTHOGONAL
		var aspect:=get_viewport().get_visible_rect().size.aspect()
		span=clampf(span,MIN_FRAME_HEIGHT,_max_span(aspect,pitch))
		camera.size=span
		distance_to_focus=maxf(33.,span*1.45+36.)
		camera.near=clampf(distance_to_focus*.0007,.10,6.)
		camera.far=maxf(distance_to_focus+span*3.2+1000.,2600.)
		var basis_:=_basis()
		var origin:=focus+basis_.z*distance_to_focus
		if bookmark>=0 and float(geometry.index.cameras[bookmark].width)/clampf(aspect,.1,4./3.)<=span+.01:
			origin=_vec(geometry.index.cameras[bookmark].position)
			distance_to_focus=origin.distance_to(focus)
			camera.near=clampf(distance_to_focus*.00006,.05,.95)
			camera.far=maxf(2600.,distance_to_focus+span*2.4+700.)
		camera.transform=Transform3D(basis_,origin)
	camera.force_update_transform()
	_focus_tilt_shift(camera, map_tilt)
	view_pending=true
	if immediately:_refresh_view()

func _refresh_view() -> void:
	var visible_span:=30. if walking else span
	var aspect:=get_viewport().get_visible_rect().size.aspect()
	var predicted:=clampf(span*zoom_direction,MIN_FRAME_HEIGHT,_max_span(aspect,pitch))
	geometry.update_view(camera,focus,visible_span,Vector2i.ZERO,predicted)
	quality.set_view(visible_span,false)
	climate.focus(focus,visible_span,distance_to_focus)
	geometry.update_optics(focus,visible_span,climate.night)
	view_pending=false
	view_elapsed=0.

func select_weather(id:int) -> void:
	climate.automatic=id<0
	if id>=0:climate.set_weather(id)
	hud.forecasts.select(maxi(0,id+1))

func switch_time() -> void:
	climate.hour=22. if climate.hour>=6. and climate.hour<18. else 11.5
	climate.update(0.)
	climate.focus(focus,30. if walking else span,distance_to_focus)
	geometry.update_optics(focus,30. if walking else span,climate.night,true)

func pause_clock() -> void:
	climate.running=not climate.running

func toggle_plan() -> void:
	geometry.planning=not geometry.planning
	_focus_tilt_shift(camera, map_tilt)
	_refresh_view()

func toggle_tilt_shift() -> void:
	tilt_shift_enabled = not tilt_shift_enabled
	hud.lens.set_pressed_no_signal(tilt_shift_enabled)
	_focus_tilt_shift(camera, map_tilt)

func _pan(world_delta:Vector2) -> void:
	bookmark=-1
	var horizontal:=Vector3(cos(yaw),0,-sin(yaw))*world_delta.x+Vector3(sin(yaw),0,cos(yaw))*world_delta.y
	focus+=horizontal
	focus.x=clampf(focus.x,-4230.,4230.)
	focus.z=clampf(focus.z,-3800.,4930.)
	focus.y=surface_height(Vector2(focus.x,focus.z))
	_apply_camera()

func _zoom(factor:float) -> void:
	var aspect:=get_viewport().get_visible_rect().size.aspect()
	var next:=clampf(span*factor,MIN_FRAME_HEIGHT,_max_span(aspect,pitch))
	if is_equal_approx(next,span):return
	bookmark=-1
	zoom_direction=.8 if next<span else 1.25
	span=next
	_apply_camera()

func _unhandled_input(event:InputEvent) -> void:
	if not initialized or photographing:return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_HOME,KEY_1:choose_view(CITY_HOME)
			KEY_2:choose_view(13)
			KEY_3:choose_view(1)
			KEY_N:switch_time()
			KEY_P:toggle_plan()
			KEY_T:toggle_tilt_shift()
			KEY_F:toggle_walk()
			KEY_ESCAPE:
				if walking:leave_walk()
				elif hud.help.visible:hud.help.hide()
			KEY_SPACE:
				if walking and walker.is_on_floor():walker.velocity.y=4.25
				elif not walking:pause_clock()
			KEY_B:drop_at_pointer()
			KEY_TAB:hud.visible=not hud.visible
			KEY_F12:take_photo()
			_:return
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and not walking:
		if event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT,MOUSE_BUTTON_MIDDLE]:
			get_viewport().gui_release_focus()
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:_zoom(pow(.80,event.factor))
			MOUSE_BUTTON_WHEEL_DOWN:_zoom(pow(1.25,event.factor))
	elif event is InputEventMagnifyGesture and not walking:
		_zoom(1./maxf(event.factor,.05))
	elif event is InputEventPanGesture and not walking:
		_pan(event.delta*span*.0025)
	elif event is InputEventMouseMotion:
		if walking or event.button_mask&MOUSE_BUTTON_MASK_RIGHT:
			bookmark=-1
			yaw-=event.relative.x*.004
			pitch=clampf(pitch+event.relative.y*(.003 if walking else .004),-1.48 if walking else .12,1.54)
			_apply_camera()
		elif event.button_mask&(MOUSE_BUTTON_MASK_LEFT|MOUSE_BUTTON_MASK_MIDDLE):
			var meters:=span/maxf(1.,get_viewport().get_visible_rect().size.y)
			_pan(Vector2(-event.relative.x,-event.relative.y/maxf(.16,sin(pitch)))*meters)

func _direction() -> Vector2:
	return Vector2(float(Input.is_physical_key_pressed(KEY_D))-float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S))-float(Input.is_physical_key_pressed(KEY_W))).limit_length()

func _process(delta:float) -> void:
	if not initialized:return
	climate.update(delta)
	if not photographing and quality.update(get_viewport(),delta,geometry.stream.is_settled()):
		view_pending=true
	if not photographing and not walking and get_viewport().gui_get_focus_owner()==null:
		var move:=_direction()
		if move!=Vector2.ZERO:_pan(move*span*delta*.56)
		var turn:=int(Input.is_physical_key_pressed(KEY_E))-int(Input.is_physical_key_pressed(KEY_Q))
		if turn:
			yaw+=turn*delta*.72;bookmark=-1;_apply_camera()
	view_elapsed+=delta
	if not photographing and view_pending and view_elapsed>=.10:_refresh_view()
	status_elapsed+=delta
	if status_elapsed>.22:
		hud.status(climate.hour,climate.running,geometry.planning,walking,RegionalClimate.NAMES[climate.weather],status_elapsed)
		status_elapsed=0.

func sync_bodies(extra:Array[Vector3]=[]) -> void:
	var points:Array[Vector3]=extra.duplicate()
	if walking and is_instance_valid(walker):points.append(walker.position)
	for buoy in floats:
		if is_instance_valid(buoy):points.append(buoy.position)
	geometry.sync_collisions(points)

func toggle_walk() -> void:
	if walking:leave_walk()
	else:enter_walk()

func enter_walk() -> void:
	saved_camera={"focus":focus,"pitch":pitch,"yaw":yaw,"span":span,"bookmark":bookmark}
	var at:=focus
	at.y=surface_height(Vector2(at.x,at.z))
	sync_bodies([at])
	await get_tree().physics_frame
	if not is_inside_tree() or walking:return
	var hit:=get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at+Vector3.UP*85.,at-Vector3.UP*8.))
	if not hit.is_empty():at.y=maxf(at.y,hit.position.y)
	walker=CharacterBody3D.new()
	walker.floor_snap_length=.42
	var capsule:=CapsuleShape3D.new();capsule.height=1.74;capsule.radius=.34
	var col:=CollisionShape3D.new();col.shape=capsule;col.position.y=.87;walker.add_child(col)
	add_child(walker);walker.position=at+Vector3.UP*.15
	pitch=.035;walking=true;bookmark=-1
	if DisplayServer.get_name()!="headless":Input.mouse_mode=Input.MOUSE_MODE_CAPTURED
	_apply_camera(true)

func leave_walk() -> void:
	if not walking:return
	walking=false;Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	if walker:walker.queue_free()
	walker=null
	focus=saved_camera.focus;pitch=saved_camera.pitch;yaw=saved_camera.yaw;span=saved_camera.span;bookmark=saved_camera.bookmark
	_apply_camera(true);sync_bodies()

func _physics_process(delta:float) -> void:
	if not initialized:return
	for buoy in floats:
		if is_instance_valid(buoy):buoy.breeze=climate.wind
	if walking:
		var motion:=_direction()
		var heading:=Vector3(cos(yaw),0,-sin(yaw))*motion.x+Vector3(sin(yaw),0,cos(yaw))*motion.y
		var speed:=6. if Input.is_physical_key_pressed(KEY_SHIFT) else 3.8
		var v:=walker.velocity
		v.x=heading.x*speed;v.z=heading.z*speed
		var fluid:=tides.at(Vector2(walker.position.x,walker.position.z))
		if not fluid.is_empty() and walker.position.y<float(fluid.height)-.62:
			v.y+=((float(fluid.height)-.70-walker.position.y)*10.-v.y*3.4)*delta
			v.x+=float(fluid.velocity.x)*.58;v.z+=float(fluid.velocity.z)*.58
		else:v.y=maxf(-36.,v.y-9.81*delta)
		walker.velocity=v;walker.move_and_slide();_apply_camera()
	if walking or not floats.is_empty():
		collision_elapsed+=delta
		if collision_elapsed>.32:sync_bodies();collision_elapsed=0.

func world_under_cursor(screen:Vector2) -> Vector3:
	var start:=camera.project_ray_origin(screen)
	var dir:=camera.project_ray_normal(screen)
	var last:=0.
	var step_:float=maxf(2.,minf(80.,span*.013)) if not walking else 2.
	var d:=step_
	while d<camera.far:
		var point:=start+dir*d
		if point.y<=surface_height(Vector2(point.x,point.z)):
			var hi:=d
			for j in 14:
				var mid:=(last+hi)*.5
				var look:=start+dir*mid
				if look.y>surface_height(Vector2(look.x,look.z)):last=mid
				else:hi=mid
			return start+dir*hi
		last=d;d+=step_
	return Vector3.INF

func release_float(at:Vector2) -> RigidBody3D:
	var fluid:=tides.at(at)
	if fluid.is_empty():return null
	if floats.size()>=8:
		var oldest:RigidBody3D=floats.pop_front();oldest.queue_free()
	var buoy:=SurveyFloat.new()
	buoy.configure(tides)
	buoy.position=Vector3(at.x,float(fluid.height)+.8,at.y)
	add_child(buoy);floats.append(buoy);sync_bodies()
	return buoy

func drop_at_pointer() -> void:
	var screen:=get_viewport().get_visible_rect().size*.5 if walking else get_viewport().get_mouse_position()
	var p:=world_under_cursor(screen)
	if p.is_finite() and release_float(Vector2(p.x,p.z))!=null:hud.note("Survey float released into the current")
	else:hud.note("Point at the river or bay to release a float")

func photograph(path:String,dims:Vector2i=Vector2i(5120,3840),authored_frame:bool=false) -> Error:
	if DisplayServer.get_name()=="headless":return ERR_UNAVAILABLE
	if photographing:return ERR_BUSY
	if dims.x<2 or dims.y<2:return ERR_INVALID_PARAMETER
	photographing=true
	var controls: Array[BaseButton] = []
	for child in hud.bar.get_children():
		if child is BaseButton and not child.disabled:
			child.disabled=true
			controls.append(child)
	# Configure and retire capture cameras between scene-tree ticks, never inside a draw callback.
	await get_tree().process_frame
	if not is_instance_valid(capture_view):
		capture_view=SubViewport.new()
		capture_view.world_3d=get_world_3d()
		capture_view.msaa_3d=Viewport.MSAA_4X;capture_view.use_taa=true
		capture_view.positional_shadow_atlas_size=4096
		add_child(capture_view)
		capture_lens=Camera3D.new();capture_view.add_child(capture_lens)
		photo_tilt=_install_tilt_shift(capture_lens)
	capture_view.size=dims
	capture_lens.projection=camera.projection;capture_lens.keep_aspect=camera.keep_aspect
	var ratio:=float(dims.x)/dims.y
	if bookmark>=0 and not walking:
		capture_lens.size=float(geometry.index.cameras[bookmark].width)/clampf(ratio,.1,4./3.)
	else:
		capture_lens.size=camera.size*maxf(1.,get_viewport().get_visible_rect().size.aspect()/ratio)
	if not authored_frame and not walking:
		capture_lens.size=minf(capture_lens.size,_max_span(ratio,pitch))
	capture_lens.fov=camera.fov;capture_lens.near=camera.near;capture_lens.far=camera.far;capture_lens.cull_mask=camera.cull_mask
	capture_lens.global_transform=camera.global_transform
	if authored_frame and bookmark>=0 and not walking:
		var origin:=_vec(geometry.index.cameras[bookmark].position)
		var distance:=origin.distance_to(focus)
		capture_lens.global_position=origin
		capture_lens.near=clampf(distance*.00006,.05,.95)
		capture_lens.far=maxf(2600.,distance+capture_lens.size*2.4+700.)
	capture_lens.force_update_transform();capture_lens.make_current()
	_focus_tilt_shift(capture_lens, photo_tilt)
	var photo_span:=30. if walking else capture_lens.size
	quality.set_view(photo_span,true)
	climate.focus(focus,photo_span,capture_lens.global_position.distance_to(focus))
	geometry.update_view(capture_lens,focus,photo_span,dims,0.,true)
	while not geometry.stream.is_settled():
		await get_tree().process_frame
	var missing_meshes:=geometry.stream.incomplete
	capture_view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	for frame in 10:
		await get_tree().process_frame
		if not get_window().has_focus():RenderingServer.force_draw(false)
		else:await RenderingServer.frame_post_draw
	var img:=capture_view.get_texture().get_image()
	var error:=ERR_CANT_CREATE
	if missing_meshes:error=ERR_FILE_CANT_READ
	elif img!=null and img.get_size()==dims:error=img.save_png(path)
	await get_tree().process_frame
	capture_view.render_target_update_mode=SubViewport.UPDATE_DISABLED
	capture_view.size=Vector2i(2,2)
	photographing=false
	for button in controls:button.disabled=false
	if resize_after_photo:
		resize_after_photo=false
		_resize()
	else:
		_refresh_view()
	return error

func _exit_tree() -> void:
	quality.restore()

func take_photo() -> void:
	var dir:=OS.get_user_data_dir().path_join("Photographs")
	DirAccess.make_dir_recursive_absolute(dir)
	var path:=dir.path_join("Crescent Sound "+Time.get_datetime_string_from_system().replace(":","-")+".png")
	var error:=await photograph(path)
	hud.note("5K photograph saved to "+dir if error==OK else error_string(error))
