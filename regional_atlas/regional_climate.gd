extends Node3D
## Daylight, cloud, precipitation and surface moisture share one continuous physical state.
const SKY_SHADER := preload("atlas_sky.gdshader")
const NAMES := ["Clear","Overcast","Rain","Thunderstorm","Coastal fog","Snow"]
# Cloud cover, precipitation rate, horizontal wind speed (m/s), fog density (/m).
const FRONTS := [Vector4(.09,0,2.6,.0000014),Vector4(.84,0,5.2,.000014),Vector4(.91,.68,7.4,.000072),
	Vector4(.98,1.,15.,.000105),Vector4(.67,0,1.3,.00048),Vector4(.88,.68,3.9,.00013)]
var environment:=Environment.new()
var sky_mat:=ShaderMaterial.new()
var sun:=DirectionalLight3D.new()
var moon:=DirectionalLight3D.new()
var world_env:=WorldEnvironment.new()
var probe:=ReflectionProbe.new()
var geometry
var field
var hour:=11.5
var running:=true
var automatic:=true
var clock_seconds:=0.
var weather:=0
var front:Vector4=FRONTS[0]
var night:=0.
var wet:=0.
var snow:=0.
var snow_rate:=0.
var wind:=Vector2(1.4,.62)
var state_time:=0.
var change_at:=88.
var sequence:=0
var sky_tick:=1.
var sky_interval:=1.5
var lighting_tick:=0.
var flash:=0.
var thunder_in:=9.
var anchor:=Vector3.ZERO
var span:=6000.
var probe_anchor:=Vector3.INF
var probe_state:=-99.
var rain:=GPUParticles3D.new()
var flakes:=GPUParticles3D.new()
var catchment:=GPUParticlesCollisionHeightField3D.new()
var storm_flash:=DirectionalLight3D.new()
var key_direction:=Vector3(-.565,.689,.455)
var wind_dir:=Vector2(.85,.43).normalized()
var gust:=.25

func initialize(geo,water_field) -> void:
	geometry=geo;field=water_field
	var native_sun:Array=geo.index.sun.back
	key_direction=Vector3(native_sun[0],native_sun[1],native_sun[2]).normalized()
	sky_mat.shader=SKY_SHADER
	var sky:=Sky.new();sky.sky_material=sky_mat;sky.radiance_size=Sky.RADIANCE_SIZE_512;sky.process_mode=Sky.PROCESS_MODE_INCREMENTAL
	environment.sky=sky;environment.background_mode=Environment.BG_SKY
	environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_sky_contribution=.24
	environment.reflected_light_source=Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode=Environment.TONE_MAPPER_AGX
	if "tonemap_agx_contrast" in environment:environment.set("tonemap_agx_contrast",1.47)  # Godot 4.6+
	environment.tonemap_exposure=pow(2.,-.21)
	environment.adjustment_enabled=true
	environment.adjustment_saturation=1.055
	environment.ssao_enabled=true;environment.ssao_radius=1.5;environment.ssao_intensity=1.22;environment.ssao_light_affect=.16
	environment.ssil_enabled=true;environment.ssil_radius=3.5;environment.ssil_intensity=.62
	environment.ssr_enabled=true;environment.ssr_max_steps=96;environment.ssr_depth_tolerance=.3
	environment.glow_enabled=true;environment.glow_intensity=.48;environment.glow_hdr_threshold=1.4
	environment.fog_enabled=true;environment.fog_sky_affect=.10;environment.fog_aerial_perspective=.20
	world_env.environment=environment;add_child(world_env)
	sun.name="Coastal daylight";sun.shadow_enabled=true;sun.directional_shadow_mode=DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_blend_splits=true;sun.shadow_bias=.024;sun.shadow_normal_bias=.13
	sun.directional_shadow_split_1=.10;sun.directional_shadow_split_2=.30;sun.directional_shadow_split_3=.62
	sun.sky_mode=DirectionalLight3D.SKY_MODE_LIGHT_ONLY;add_child(sun)
	moon.name="Moonlight";moon.sky_mode=DirectionalLight3D.SKY_MODE_LIGHT_ONLY;moon.shadow_enabled=true;moon.shadow_normal_bias=.20
	moon.basis=Basis.looking_at(-Vector3(.38,.65,-.54).normalized(),Vector3.UP);add_child(moon)
	storm_flash.sky_mode=DirectionalLight3D.SKY_MODE_LIGHT_ONLY;storm_flash.light_color=Color(.77,.86,1)
	storm_flash.basis=Basis.looking_at(Vector3(.3,-.8,.1).normalized());storm_flash.visible=false;add_child(storm_flash)
	probe.name="Shore and street reflections";probe.size=Vector3(240,160,240);probe.max_distance=235
	probe.blend_distance=70.;probe.intensity=.42;probe.ambient_mode=ReflectionProbe.AMBIENT_DISABLED
	probe.update_mode=ReflectionProbe.UPDATE_ONCE;probe.cull_mask=1;probe.enable_shadows=true;probe.visible=false;add_child(probe)
	_precipitation(rain,false);_precipitation(flakes,true)
	catchment.size=Vector3(160,130,160);catchment.resolution=GPUParticlesCollisionHeightField3D.RESOLUTION_512
	catchment.update_mode=GPUParticlesCollisionHeightField3D.UPDATE_MODE_WHEN_MOVED;catchment.heightfield_mask=3
	add_child(catchment);catchment.visible=false
	update(0.)

func _precipitation(particles:GPUParticles3D,is_snow:bool):
	particles.amount=4200 if is_snow else 5800;particles.lifetime=7. if is_snow else 2.7
	particles.preprocess=4.2 if is_snow else 1.6
	particles.local_coords=false;particles.visibility_aabb=AABB(Vector3(-150,-170,-150),Vector3(300,300,300))
	particles.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var process:=ParticleProcessMaterial.new();process.emission_shape=ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents=Vector3(59,4,59);process.direction=Vector3.DOWN;process.spread=4.
	process.gravity=Vector3(0,-2.6 if is_snow else -14.,0);process.initial_velocity_min=1.7 if is_snow else 20.;process.initial_velocity_max=3.6 if is_snow else 29.
	process.scale_min=.65;process.scale_max=1.3;process.collision_mode=ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	if is_snow:
		process.turbulence_enabled=true;process.turbulence_noise_strength=.9;process.turbulence_influence_min=.08;process.turbulence_influence_max=.24
	else:process.particle_flag_align_y=true
	particles.process_material=process;var grain:=QuadMesh.new();grain.size=Vector2(.095,.095) if is_snow else Vector2(.031,.54)
	var mat:=StandardMaterial3D.new();mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA;mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color=Color(.91,.95,1.,.75) if is_snow else Color(.68,.82,.93,.33)
	mat.billboard_mode=BaseMaterial3D.BILLBOARD_ENABLED if is_snow else BaseMaterial3D.BILLBOARD_FIXED_Y
	grain.material=mat;particles.draw_pass_1=grain;particles.emitting=false;add_child(particles)

func set_weather(index:int,instant:bool=false) -> void:
	weather=posmod(index,NAMES.size());state_time=0.
	if instant:
		front=FRONTS[weather];snow_rate=front.y if weather==5 else 0.
		wet=front.y if weather!=5 else .12;snow=.74 if weather==5 else 0.
		sky_tick=1.;update(0.)

func focus(position_:Vector3,scale_:float,eye_distance:float) -> void:
	anchor=position_;span=scale_
	var distance_=maxf(80.,eye_distance+span*1.05+85.)
	sun.directional_shadow_max_distance=distance_;moon.directional_shadow_max_distance=distance_
	var local:=span<340.
	if local and (not probe.visible or probe_anchor.distance_to(anchor)>36. or absf(probe_state-night)>.1):
		probe.position=anchor+Vector3.UP*6.;probe_anchor=anchor;probe_state=night
		probe.visible=false;probe.visible=true
	elif not local:probe.visible=false
	var place:=Vector3(roundf(anchor.x/12.)*12.,anchor.y,roundf(anchor.z/12.)*12.)
	if catchment.position.distance_squared_to(place)>18.*18. or not catchment.visible:
		catchment.position=place
	var height:=23. if span<26. else 43.
	rain.position=anchor+Vector3.UP*height-Vector3(wind.x,0,wind.y)*.85
	flakes.position=anchor+Vector3.UP*minf(24.,height)-Vector3(wind.x,0,wind.y)*2.1

func update(delta:float) -> void:
	clock_seconds+=delta;state_time+=delta
	if running:hour=fposmod(hour+delta/55.,24.)
	if automatic and state_time>change_at:
		var pattern:=[1,2,4,0,1,3,1,0,5,4,0];set_weather(pattern[sequence%pattern.size()]);sequence+=1
		change_at=112.+19.*sin(sequence)
	var target:Vector4=FRONTS[weather]
	var w:=1.-exp(-delta*.19)
	front=front.lerp(target,w);snow_rate=lerpf(snow_rate,target.y if weather==5 else 0.,w)
	var rain_rate:=maxf(0.,front.y-snow_rate)
	wet=clampf(wet+delta*(rain_rate*.065-minf(.014,.003+.006*(1.-front.x))*(1.-front.y)),0.,1.)
	snow=clampf(snow+delta*(snow_rate*.028-(.004+rain_rate*.028)*(1.-snow_rate)),0.,1.)
	gust=(.80+.12*sin(clock_seconds*.31)+.08*sin(clock_seconds*.79))*front.z/7.
	wind=wind_dir.rotated(.17*sin(clock_seconds*.041))*front.z
	lighting_tick+=delta
	sky_tick+=delta
	if delta==0. or lighting_tick>=.12:
		lighting_tick=0.
		_daylight(delta==0.)
	_update_surfaces(delta,rain_rate)

func _daylight(immediate:bool) -> void:
	var angle:float=(hour-6.)*TAU/24.;var altitude:=sin(angle)*key_direction.y/sin(5.5*TAU/24.)
	var daylight:=smoothstep(-.095,.19,altitude);night=1.-daylight
	# The authored late-morning direction anchors the daily arc.
	var hd:=Vector3(key_direction.x,0,key_direction.z).normalized().rotated(Vector3.UP,(hour-11.5)*TAU/24.)
	var sd:=Vector3(hd.x*sqrt(1.-altitude*altitude),altitude,hd.z*sqrt(1.-altitude*altitude)).normalized()
	sun.basis=Basis.looking_at(-sd,Vector3.UP)
	sun.visible=altitude>-.05;sun.light_energy=1.30*daylight*(1.-front.x*.79)
	var low:=1.-smoothstep(.03,.48,altitude)
	sun.light_color=Color(1.,.975,.94).lerp(Color(1.,.72,.49),low)
	sun.light_angular_distance=lerpf(float(geometry.index.sun.diameter),7.2,front.x);sun.shadow_blur=1.10
	var lunar_altitude:=clampf(-altitude+.055,-.98,.98)
	var lunar_heading:=-hd.rotated(Vector3.UP,.21)*sqrt(1.-lunar_altitude*lunar_altitude)
	var lunar_direction:=Vector3(lunar_heading.x,lunar_altitude,lunar_heading.z)
	moon.basis=Basis.looking_at(-lunar_direction,Vector3.UP)
	moon.visible=night>.01 and lunar_altitude>-.05;moon.light_color=Color(.63,.75,1.);moon.light_energy=.255*night*(1.-.59*front.x);moon.light_angular_distance=.63
	environment.ambient_light_color=Color(.86,.92,1.).lerp(Color(.39,.49,.72),night)
	environment.ambient_light_energy=lerpf(.32+.16*front.x,.27+.045*front.x,night)
	environment.tonemap_exposure=lerpf(pow(2.,-.21),1.14,night)
	environment.fog_density=front.w;environment.fog_light_color=Color(.71,.82,.89).lerp(Color(.14,.18,.26),night)
	environment.fog_light_energy=lerpf(.65,.32,night)
	if sky_tick>=sky_interval or immediate:
		sky_tick=0.
		sky_mat.set_shader_parameter("lunar_vector",lunar_direction);sky_mat.set_shader_parameter("solar_vector",sd);sky_mat.set_shader_parameter("night",night)
		sky_mat.set_shader_parameter("cover",front.x);sky_mat.set_shader_parameter("cloud_offset",wind_dir*clock_seconds*(.0012+front.z*.0002))
		sky_mat.set_shader_parameter("zenith",Color(.28,.56,.82).lerp(Color(.51,.61,.67),front.x*.68).lerp(Color(.036,.067,.13),night))
		sky_mat.set_shader_parameter("horizon",Color(.81,.87,.90).lerp(Color(1.,.69,.47),low*daylight*(1.-front.x)).lerp(Color(.12,.17,.25),night))
		sky_mat.set_shader_parameter("cloud_tint",Color(.99,.98,.94).lerp(Color(.56,.63,.68),front.x).lerp(Color(.105,.14,.19),night))

func _update_surfaces(delta:float,rain_rate:float) -> void:
	field.seconds=clock_seconds;field.gain=.87+gust*.55
	for mat in [geometry.material,geometry.water_material]:
		mat.set_shader_parameter("atlas_seconds",clock_seconds);mat.set_shader_parameter("climate",Vector4(rain_rate,snow,front.x,night))
		mat.set_shader_parameter("wind",wind);mat.set_shader_parameter("gust",gust);mat.set_shader_parameter("wet_ground",wet)
	geometry.water_material.set_shader_parameter("wave_gain",field.gain)
	geometry.foam_material.set_shader_parameter("atlas_seconds",clock_seconds);geometry.foam_material.set_shader_parameter("wave_gain",field.gain)
	geometry.update_optics(anchor,span,night)
	var local:=span<360.
	rain.emitting=local and rain_rate>.035;flakes.emitting=local and snow_rate>.035;catchment.visible=local and front.y>.035
	rain.amount_ratio=rain_rate;flakes.amount_ratio=snow_rate
	var rp:=rain.process_material as ParticleProcessMaterial;var sp:=flakes.process_material as ParticleProcessMaterial
	rp.gravity=Vector3(wind.x*.65,-14.,wind.y*.65);sp.gravity=Vector3(wind.x*.15,-2.6,wind.y*.15)
	if weather==3 and front.y>.75:
		thunder_in-=delta
		if thunder_in<=0.:flash=1.;thunder_in=12.+7.*(1.+sin(clock_seconds*1.73))
	flash=maxf(0.,flash-delta*3.5);storm_flash.visible=flash>.01;storm_flash.light_energy=flash*2.35
