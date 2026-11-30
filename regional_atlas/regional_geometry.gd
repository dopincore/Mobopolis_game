extends Node3D
## Display and collision use different spatial ranges; neither changes the original world transforms.
const PATH := "res://regional_atlas/data/"
const SURFACE := preload("atlas_surface.gdshader")
const WATER := preload("atlas_water.gdshader")
const FOAM := preload("atlas_foam.gdshader")
const PLAN := preload("atlas_plan.gdshader")
const MeshStream := preload("atlas_mesh_stream.gd")
const SECTOR_SIZE := 1200.0
var material := ShaderMaterial.new()
var water_material := ShaderMaterial.new()
var foam_material := ShaderMaterial.new()
var plan_material := ShaderMaterial.new()
var registry: Resource
var index: Dictionary
var transforms: Dictionary
var tiles := []
var batches := []
var sectors: Array[Dictionary] = []
var stream := MeshStream.new()
var prototypes := {}
var bodies := {}
var scenery_bodies := {}
var cache := {}
var planning := false
var live_detail := 0
var live_scenery := 0
var live_terrain := 0
var grouped_scenery := false
var drawn_tiles := 0
var drawn_instances := 0
var optics := []
var light_cells := {}
var shadow_opacity := 1.0
var lighting_focus := Vector3.INF
var focus_light_mode := false
var lights_root := Node3D.new()
var light_spots: Array[SpotLight3D]=[]
var instance_shapes := {}

func _box(values: Array) -> AABB:
	var a := Vector3(values[0],values[1],values[2]);var b := Vector3(values[3],values[4],values[5])
	return AABB(a,b-a)

func _mesh_path(item: Dictionary, detail: int) -> String:
	var levels: Array=item.levels
	var l := int(levels[0])
	for n: int in levels:
		if n<=detail:l=n
	return PATH+"%s_%d.res"%[item.key,l]

func _mesh(item: Dictionary, detail: int) -> ArrayMesh:
	var key := _mesh_path(item,detail)
	if item.kind=="object" and cache.has(key):return cache[key]
	var res:=load(key) as ArrayMesh
	if item.kind=="object":cache[key]=res
	return res

func initialize() -> void:
	registry=load(PATH+"region.res");index=registry.get_meta("index");transforms=registry.get_meta("transforms")
	material.shader=SURFACE;water_material.shader=WATER;foam_material.shader=FOAM;plan_material.shader=PLAN
	material.set_shader_parameter("lamp_field",load(PATH+"night_field.res"))
	material.set_shader_parameter("signal_half",float(index.signal_seconds)*.5)
	water_material.set_shader_parameter("seabed",load(PATH+"submerged_ground.res"))
	water_material.set_shader_parameter("period",float(index.water.period))
	for entry:Dictionary in index.meshes:
		if entry.kind=="object":
			var lods: Array[ArrayMesh] = []
			for level in 4:
				lods.append(_mesh(entry,level))
			entry["lods"] = lods
			prototypes[entry.key]=entry
			continue
		var node:=MeshInstance3D.new();node.name=entry.key
		var medium:String=entry.kind
		node.material_override=water_material if medium in ["estuary","shelf"] else foam_material if medium=="foam" else plan_material if medium=="plan" else material
		if medium in ["estuary","shelf","foam","plan"]:
			node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.layers=2 if medium!="plan" else 4
		var paths: Array[String] = []
		for level in 3:
			paths.append(_mesh_path(entry,level))
		# Nothing is read here: every tile, its coarse level included, streams in when it is wanted,
		# the nearest first, so the region appears piece by piece around the camera.
		node.mesh=null;node.visible=false;add_child(node)
		tiles.append({"entry":entry,"node":node,"box":_box(entry.bounds),"paths":paths,
			"coarse":null,"applied":""})
	var by_cell: Dictionary = {}
	for item:Dictionary in index.batches:
		var box := _box(item.bounds)
		batches.append({"entry":item,"box":box})
		var centre := box.get_center()
		var cell := Vector2i(floori(centre.x/SECTOR_SIZE),floori(centre.z/SECTOR_SIZE))
		if not by_cell.has(cell):
			by_cell[cell] = {"box":box,"near":[],"far":[],"species":{},"active":-1}
		var sector: Dictionary = by_cell[cell]
		sector.box = sector.box.merge(box)
		var data: PackedFloat32Array = transforms[item.key]
		var group := _scenery_group(item.mesh,data,box)
		sector.near.append(group)
		if not sector.species.has(item.mesh):
			sector.species[item.mesh] = []
		sector.species[item.mesh].append({"group":group,"data":data})
	for sector: Dictionary in by_cell.values():
		for species: String in sector.species:
			var parts: Array = sector.species[species]
			if parts.size()==1:
				sector.far.append(parts[0].group)
				continue
			var data := PackedFloat32Array()
			var box: AABB = parts[0].group.box
			for part: Dictionary in parts:
				data.append_array(part.data)
				box=box.merge(part.group.box)
			sector.far.append(_scenery_group(species,data,box))
		sector.erase("species")
		sectors.append(sector)
	optics=index.lights
	for i in optics.size():
		var fixture:Array=optics[i]
		var cell:=Vector2i(floori(float(fixture[0])/160.),floori(float(fixture[2])/160.))
		if not light_cells.has(cell):light_cells[cell]=[]
		light_cells[cell].append(i)
	add_child(lights_root)
	# Only the nearby fixtures require per-pixel spot shading and independent shadow maps.
	for i in 60:
		var spot:=SpotLight3D.new();spot.visible=false;spot.spot_attenuation=1.4;spot.light_specular=.78
		spot.shadow_bias=.028;spot.shadow_normal_bias=.10;spot.shadow_enabled=i<8
		spot.light_size=.12;lights_root.add_child(spot);light_spots.append(spot)

func _scenery_group(species:String, data:PackedFloat32Array, box:AABB) -> Dictionary:
	var lods: Array = prototypes[species].lods
	var mm:=MultiMesh.new();mm.transform_format=MultiMesh.TRANSFORM_3D;mm.mesh=lods[3]
	mm.instance_count=data.size()/12;mm.buffer=data
	mm.custom_aabb=box.grow(1.)
	var node:=MultiMeshInstance3D.new();node.multimesh=mm;node.material_override=material
	node.visible=false
	add_child(node)
	return {"node":node,"box":box,"lods":lods,"detail":3,"count":mm.instance_count}

func _in_view(box:AABB,camera:Camera3D,half_y:float,ratio:float,margin:float) -> bool:
	if camera.projection!=Camera3D.PROJECTION_ORTHOGONAL:
		var flat:=Vector2(box.get_center().x-camera.position.x,box.get_center().z-camera.position.z)
		return flat.length()<1900.+box.size.length()*.5 or box.size.length()>7800
	var b:=camera.global_basis;var offset:=box.get_center()-camera.global_position;var h:=box.size*.5
	return absf(b.x.dot(offset))<=half_y*ratio+b.x.abs().dot(h)+margin and absf(b.y.dot(offset))<=half_y+b.y.abs().dot(h)+margin

func _lod(mpp:float, previous:int, first:float, second:float) -> int:
	var lower := first * (1.12 if previous==0 else .88)
	var upper := second * (.88 if previous==2 else 1.12)
	return 2 if mpp>upper else (1 if mpp>lower else 0)

func _process(_delta:float) -> void:
	stream.pump()

func _exit_tree() -> void:
	stream.finish_reads()
	for path: String in col_loading:      # pair every background read with a get
		ResourceLoader.load_threaded_get(path)
	col_loading.clear()

func update_view(camera:Camera3D,focus:Vector3,span:float,output:Vector2i=Vector2i.ZERO,
		forecast_span:float=0.,photo:bool=false) -> void:
	var viewport:=camera.get_viewport()
	if output==Vector2i.ZERO:
		output=viewport.get_texture().get_size()
	if output.x<=0 or output.y<=0:output=Vector2i(viewport.get_visible_rect().size)
	var ratio:=float(maxi(output.x,1))/maxi(output.y,1)
	var pixels:=maxf(1.,output.y if photo else output.y*viewport.scaling_3d_scale)
	var metres_per_pixel:=span/pixels
	# Lane paint and kerbs need architectural detail at the displayed pixel size.
	var display_height:=float(maxi(output.y,1))
	var detail := _lod(span/display_height,live_detail,.46,1.45)
	var scenery_detail := _lod(metres_per_pixel,live_scenery,.22,1.12)
	var terrain_detail := _lod(metres_per_pixel,live_terrain,1.05,5.5)
	var ortho := camera.projection==Camera3D.PROJECTION_ORTHOGONAL
	var far_groups := ortho and span > (720. if grouped_scenery else 860.)
	if photo:
		detail=2 if metres_per_pixel>2.55 else (1 if metres_per_pixel>.46 else 0)
		scenery_detail=detail
		terrain_detail=2 if metres_per_pixel>9. else (1 if metres_per_pixel>2.15 else 0)
		far_groups = ortho and span>1750.
	else:
		live_detail=detail;live_scenery=scenery_detail;live_terrain=terrain_detail;grouped_scenery=far_groups
	var ahead_height := forecast_span if forecast_span>0. else span
	var next_detail := _lod(ahead_height/display_height,detail,.46,1.45)
	var next_terrain := _lod(ahead_height/pixels,terrain_detail,1.05,5.5)
	var visible_meshes := {}
	var ahead_meshes := {}
	var wanted: Array = []
	drawn_tiles=0;drawn_instances=0
	for tile:Dictionary in tiles:
		var e:Dictionary=tile.entry;var node:MeshInstance3D=tile.node
		if tile.coarse==null and tile.applied==tile.paths[2] and node.mesh!=null:
			tile.coarse=node.mesh          # its coarse level has streamed in: keep it, like before
		var allowed:bool=e.kind!="plan" or planning
		var show_tile:bool=allowed and _in_view(tile.box,camera,span*.5,ratio,maxf(36.,span*.085))
		var ground:bool=e.kind=="land" or e.kind=="estuary"
		if allowed and ortho and not photo and _in_view(tile.box,camera,ahead_height*.5,ratio,maxf(50.,ahead_height*.12)):
			var next: String = tile.paths[next_terrain if ground else next_detail]
			if (next!=tile.paths[2] or tile.coarse==null) and next!=tile.applied:
				ahead_meshes[next]=true
		if not show_tile:
			if node.visible:
				node.visible=false
				if tile.applied!=tile.paths[2]:
					node.mesh=tile.coarse
					tile.applied=tile.paths[2] if tile.coarse!=null else ""
			continue
		var level:=terrain_detail if ground else detail
		if not ortho and e.kind!="base":
			var box:AABB=tile.box;var dist:float=(focus-box.get_center()).length()-box.size.length()*.5
			level=2 if dist>770. else (1 if dist>160. else 0)
		var path: String = tile.paths[level]
		if tile.applied!=path:
			if path==tile.paths[2] and tile.coarse!=null:
				node.mesh=tile.coarse;tile.applied=path
			else:
				wanted.append([(focus-tile.box.get_center()).length(),path,tile])
		node.visible=true
		drawn_tiles+=1
	# the stream reads the last entries first: put the nearest tiles last
	wanted.sort_custom(func(a,b): return a[0]>b[0])
	for w in wanted:
		visible_meshes[w[1]]=w[2]
	stream.schedule(visible_meshes,ahead_meshes)
	var margin:=maxf(28.,span*.085)
	for sector: Dictionary in sectors:
		var active:=int(far_groups) if _in_view(sector.box,camera,span*.5,ratio,margin) else -1
		if active!=sector.active and sector.active>=0:
			for group: Dictionary in (sector.near if sector.active==0 else sector.far):
				group.node.visible=false
		sector.active=active
		if active<0:continue
		for group: Dictionary in (sector.near if active==0 else sector.far):
			var node:MultiMeshInstance3D=group.node
			node.visible=_in_view(group.box,camera,span*.5,ratio,margin)
			if not node.visible:continue
			var level:=scenery_detail
			if far_groups:
				level=2 if metres_per_pixel<(2.15 if photo else 1.05) else 3
			elif not ortho:
				var b:AABB=group.box;var d:float=focus.distance_to(b.get_center())-b.size.length()*.5
				level=3 if d>450. else (2 if d>180. else 0)
			if group.detail!=level:
				node.multimesh.mesh=group.lods[level]
				group.detail=level
			drawn_instances+=int(group.count)

var col_cache: Dictionary = {}     # collision shapes already read, by path
var col_loading: Dictionary = {}   # collision shapes being read on a worker thread

func _collision(path:String, now:bool) -> Shape3D:
	## The tile's collision shape: from the cache, from a finished background read, or, when it is
	## needed now, read here (waiting for a background read that is still going).
	if col_cache.has(path):return col_cache[path]
	if col_loading.has(path):
		if not now and ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return null
		col_loading.erase(path)
		col_cache[path]=ResourceLoader.load_threaded_get(path)
		return col_cache[path]
	if now:
		col_cache[path]=load(path);return col_cache[path]
	if ResourceLoader.load_threaded_request(path)==OK:col_loading[path]=true
	return null

func sync_collisions(points:Array[Vector3], immediate:=true, standing:Array[Vector3]=[]) -> void:
	## Ground, kerbs and bridges within 54 m of every point. Immediate (a spawn, a jump to another
	## place): read at once. Otherwise read in the background from 160 m out and put in when ready;
	## a tile that something is standing on is never left without its ground.
	for t:Dictionary in tiles:
		var e:Dictionary=t.entry
		if not e.has("collision"):continue
		var box:AABB=t.box;var wanted:=false;var early:=false;var now:=immediate
		for pt in points:
			if box.grow(54.).has_point(pt):wanted=true
			if box.grow(160.).has_point(pt):early=true
		for pt in standing:
			if box.grow(6.).has_point(pt):now=true;break
		var path:String=PATH+e.key+"_collision.res"
		if wanted and not bodies.has(e.key):
			var shape:=_collision(path,now)
			if shape!=null:
				var b:=StaticBody3D.new();var col:=CollisionShape3D.new();col.shape=shape
				b.add_child(col);add_child(b);bodies[e.key]=b
		elif not wanted and bodies.has(e.key):
			bodies[e.key].queue_free();bodies.erase(e.key)
		if early and not wanted:
			_collision(path,false)              # start reading it before it is needed
		elif not early and col_cache.has(path):
			col_cache.erase(path)               # far away again: let it go
	var used:Dictionary={}
	for batch:Dictionary in batches:
		var e:Dictionary=batch.entry;var box:AABB=batch.box
		var near:=false
		for p in points:
			if box.grow(52.).has_point(p):near=true;break
		if not near:continue
		var spec:String=index.instances[e.mesh].name
		if "Rush" in spec or "Sage" in spec:continue
		var trans:PackedFloat32Array=transforms[e.key]
		for offset in range(0,trans.size(),12):
			var pos:=Vector3(trans[offset+3],trans[offset+7],trans[offset+11]);var close:=false
			for p in points:
				if p.distance_squared_to(pos)<48.*48.:close=true;break
			if not close:continue
			var id:String=e.key+"_"+str(offset);used[id]=true
			if scenery_bodies.has(id):continue
			var raw:AABB=_box(prototypes[e.mesh].bounds)
			var stone:=("outcrop" in spec or "stone" in spec.to_lower())
			var shape:Shape3D
			if not instance_shapes.has(e.mesh):
				if stone:
					shape=_mesh(prototypes[e.mesh],2).create_convex_shape(true,true)
				else:
					var stem:=CylinderShape3D.new()
					stem.height=maxf(.2,raw.size.y*(.65 if "specimen" in spec else .96))
					stem.radius=clampf(minf(raw.size.x,raw.size.z)*(.081 if "specimen" in spec else .18),.055,.75)
					shape=stem
				instance_shapes[e.mesh]=shape
			var body:=StaticBody3D.new();var cs:=CollisionShape3D.new();cs.shape=instance_shapes[e.mesh]
			if not stone:cs.position.y=raw.position.y+(cs.shape as CylinderShape3D).height*.5
			body.add_child(cs)
			body.transform=Transform3D(Basis(Vector3(trans[offset],trans[offset+4],trans[offset+8]),Vector3(trans[offset+1],trans[offset+5],trans[offset+9]),Vector3(trans[offset+2],trans[offset+6],trans[offset+10])),pos)
			add_child(body);scenery_bodies[id]=body
	for id in scenery_bodies.keys():
		if not used.has(id):scenery_bodies[id].queue_free();scenery_bodies.erase(id)

func update_optics(focus:Vector3,span:float,night:float,force:bool=false) -> void:
	var near:=span<380. and night>.025
	material.set_shader_parameter("observer_focus",focus)
	material.set_shader_parameter("local_lighting",1.0 if near else 0.0)
	lights_root.visible=near
	if not near:focus_light_mode=false;return
	if not force and focus_light_mode and lighting_focus.distance_to(focus)<5. and absf(night-shadow_opacity)<.08:return
	lighting_focus=focus;focus_light_mode=true;shadow_opacity=night
	var candidates:Array=[]
	var cell:=Vector2i(floori(focus.x/160.),floori(focus.z/160.))
	for z in range(cell.y-1,cell.y+2):
		for x in range(cell.x-1,cell.x+2):
			for i:int in light_cells.get(Vector2i(x,z),[]):
				var l:Array=optics[i];var d:=focus.distance_squared_to(Vector3(l[0],l[1],l[2]))
				if d<155.*155.:candidates.append([d,i])
	candidates.sort()
	for i in light_spots.size():
		var light:=light_spots[i];light.visible=i<candidates.size()
		if not light.visible:continue
		var a:Array=optics[candidates[i][1]]
		light.position=Vector3(a[0],a[1],a[2])
		var dir:=Vector3(a[3],a[4],a[5]).normalized()
		light.basis=Basis.looking_at(dir,Vector3.FORWARD if absf(dir.y)>.98 else Vector3.UP)
		var cool:=clampf((float(a[6])-2700.)/4300.,0,1)
		light.light_color=Color(1.,.75+.21*cool,.54+.41*cool)
		light.light_energy=clampf(float(a[7])/680.,1.1,45.)*night
		light.spot_range=float(a[8]);light.spot_angle=clampf(float(a[9]),10.,88.)
