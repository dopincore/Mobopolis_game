extends SceneTree
## Heights for the road graph: every 4 m along every road, find all the surfaces there (ground, bridge
## decks, overpasses) and follow the one that continues smoothly from the end of the road that has only one.
const STEP := 4.0
var atlas
func surfaces(x: float, z: float) -> Array:
	var out := []
	var space = atlas.get_world_3d().direct_space_state
	var top: float = atlas.tides.terrain(Vector2(x, z)) + 160.0
	var floor_y: float = atlas.tides.terrain(Vector2(x, z)) - 8.0
	for k in 6:
		var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, top, z), Vector3(x, floor_y, z)))
		if hit.is_empty():
			break
		if hit.normal.y > 0.6:
			out.append(hit.position.y)
		top = hit.position.y - 0.3
	return out
func _initialize() -> void:
	atlas = load("res://regional_atlas/atlas.tscn").instantiate()
	root.add_child(atlas)
	for i in 5: await process_frame
	atlas.set_process(false)
	var src: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/roads2d.json"))
	var edges: Array = src.edges
	# spatial order so neighbouring edges reuse loaded collision
	edges.sort_custom(func(a, b): return int(a.pts[0][0] / 300.0) * 1000 + int(a.pts[0][1] / 300.0) < int(b.pts[0][0] / 300.0) * 1000 + int(b.pts[0][1] / 300.0))
	var out_edges := []
	var dropped := { "no ground": 0, "water": 0, "steep": 0 }
	var t0 := Time.get_ticks_msec()
	for ei in edges.size():
		var e: Dictionary = edges[ei]
		# resample the polyline every STEP metres
		var pts := []
		for i in e.pts.size() - 1:
			var a := Vector2(e.pts[i][0], e.pts[i][1]); var b := Vector2(e.pts[i + 1][0], e.pts[i + 1][1])
			var n := maxi(1, int(ceil(a.distance_to(b) / STEP)))
			for k in n:
				pts.append(a.lerp(b, float(k) / n))
		pts.append(Vector2(e.pts[-1][0], e.pts[-1][1]))
		var load_pts: Array[Vector3] = []
		for k in range(0, pts.size(), 6):
			load_pts.append(Vector3(pts[k].x, atlas.tides.terrain(pts[k]), pts[k].y))
		load_pts.append(Vector3(pts[-1].x, atlas.tides.terrain(pts[-1]), pts[-1].y))
		atlas.geometry.sync_collisions(load_pts)
		await physics_frame; await physics_frame
		var levels := []
		for p in pts:
			levels.append(surfaces(p.x, p.y))
		# start from the end with the fewest choices; pick the level nearest the terrain there
		var rev: bool = (levels[-1] as Array).size() < (levels[0] as Array).size()
		var order := range(pts.size())
		if rev: order.reverse()
		var ys := []
		ys.resize(pts.size())
		var prev := INF
		var bad := ""
		for i in order:
			var lv: Array = levels[i]
			if lv.is_empty():
				bad = "no ground"; break
			var best: float = lv[0]
			if prev == INF:
				var ter: float = atlas.tides.terrain(pts[i])
				for y in lv:
					if absf(y - ter) < absf(best - ter): best = y
			else:
				for y in lv:
					if absf(y - prev) < absf(best - prev): best = y
				if absf(best - prev) > 2.2:
					bad = "steep"; break
			ys[i] = best
			prev = best
		if bad == "":
			var wet := 0
			for i in pts.size():
				if atlas.water_depth(Vector3(pts[i].x, ys[i], pts[i].y)) > 0.2 if atlas.has_method("water_depth") else false:
					wet += 1
				var w: Dictionary = atlas.tides.at(pts[i])
				if not w.is_empty() and float(w.height) > ys[i] + 0.2:
					wet += 1
			if wet > 0:
				bad = "water"
		if bad != "":
			dropped[bad] += 1
			continue
		var p3 := []
		for i in pts.size():
			p3.append([snappedf(pts[i].x, 0.01), snappedf(ys[i], 0.01), snappedf(pts[i].y, 0.01)])
		out_edges.append({ "a": e.a, "b": e.b, "hw": e.hw, "pts": p3 })
		if ei % 100 == 0:
			print("edge ", ei, "/", edges.size(), "  ", Time.get_ticks_msec() - t0, " ms")
	var f := FileAccess.open("res://assets/roads.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({ "edges": out_edges }))
	f.close()
	print("kept ", out_edges.size(), " dropped ", dropped)
	quit()
