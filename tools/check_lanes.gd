extends SceneTree
## Drive a low feeler along every lane once: a lane that runs into something raised is marked blocked.
func _initialize() -> void:
	var atlas = load("res://regional_atlas/atlas.tscn").instantiate()
	root.add_child(atlas)
	for i in 5: await process_frame
	atlas.set_process(false)
	var tr := Node.new(); tr.set_script(load("res://scripts/traffic.gd")); root.add_child(tr)
	if FileAccess.file_exists("res://assets/roads_blocked.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("res://assets/roads_blocked.json"))
	tr.setup(null, atlas)
	var blocked := []
	var reasons := []
	var space = atlas.get_world_3d().direct_space_state
	for li in tr.lanes.size():
		var pts: PackedVector3Array = tr.lanes[li].pts
		var load_pts: Array[Vector3] = []
		for k in range(0, pts.size(), 5): load_pts.append(pts[k])
		load_pts.append(pts[-1])
		atlas.geometry.sync_collisions(load_pts)
		await physics_frame; await physics_frame
		var hit_at := -1
		var box := BoxShape3D.new(); box.size = Vector3(1.85, 0.75, 0.3)
		for k in pts.size() - 1:
			var along: float = tr._length(pts.slice(0, k + 1))
			if along < 10.0 or tr.lanes[li].len - along < 10.0:
				continue
			var a := pts[k] + Vector3(0, 0.95, 0); var b := pts[k + 1] + Vector3(0, 0.95, 0)
			var dir: Vector3 = (b - a)
			if dir.length() < 0.05: continue
			var q := PhysicsShapeQueryParameters3D.new(); q.shape = box
			q.transform = Transform3D(Basis.looking_at(-dir.normalized(), Vector3.UP), a)
			q.motion = dir
			var cast: PackedFloat32Array = space.cast_motion(q)
			if cast.size() == 2 and cast[1] < 1.0:
				hit_at = k
				var hitp := a + dir * cast[1]
				reasons.append([li, "box", 0, 0, 0, 0, tr.lanes[li].hw, hitp.x, hitp.z, along, tr.lanes[li].len])
				break
		if hit_at >= 0:
			blocked.append(li)
		if li % 100 == 0: print("lane ", li, "/", tr.lanes.size(), " blocked so far ", blocked.size())
	var f := FileAccess.open("res://assets/roads_blocked.json", FileAccess.WRITE); f.store_string(JSON.stringify(blocked)); f.close()
	print("blocked ", blocked.size(), " of ", tr.lanes.size())
	var f2 := FileAccess.open("/home/claude/out/blocked_why.json", FileAccess.WRITE); f2.store_string(JSON.stringify(reasons)); f2.close()
	quit()
