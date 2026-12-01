## Bakes the motion matching pose database for the retargeted motion capture in assets/mocap/
## and saves it as assets/mocap/mocap_library.tres. Run again after changing the clips, the
## features or the trajectory settings in scripts/mm_rig.gd.
##
##   godot --headless --path . -s tools/bake_motion_matching.gd
extends SceneTree

const MMRig := preload("res://scripts/mm_rig.gd")


func _init() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	var clips := []
	for f in DirAccess.get_files_at("res://assets/mocap/"):
		if f.ends_with(".res"):
			clips.append(f.get_basename())
	clips.sort()
	var grouped := []
	for key in MMRig.SITUATION_LIBRARIES:
		if not key in ["walk_library", "run_library"]:      # those two share clips with the flat-ground one
			grouped.append_array(MMRig.SITUATION_LIBRARIES[key])
	# the game's player: the O3DE capture and the Mixamo run
	var game := clips.filter(func(c): return not c.begins_with("Mixamo_") or c in MMRig.GAME_MIXAMO)
	var ok := await _bake(game, MMRig.LIBRARY_PATH, MMRig.LIBRARY_KEY, MMRig.END_MARGIN)
	# the motion test's robot: the Mixamo clips alone; getting about on flat ground...
	var mixamo := clips.filter(func(c): return c.begins_with("Mixamo_") and not c in grouped and not c in MMRig.ROBOT_SKIP)
	ok = await _bake(mixamo, MMRig.MIXAMO_LIBRARY_PATH, MMRig.MIXAMO_LIBRARY_KEY, MMRig.MIXAMO_END_MARGIN, MMRig.MIXAMO_TRAJECTORY_WEIGHT) and ok
	# ...and one database per situation (stairs up, stairs down, crouched, crawling)
	for key in MMRig.SITUATION_LIBRARIES:
		var have: Array = (MMRig.SITUATION_LIBRARIES[key] as Array).filter(func(c): return c in clips)
		if not have.is_empty():
			ok = await _bake(have, MMRig.library_path(key), key, MMRig.MIXAMO_END_MARGIN, MMRig.MIXAMO_TRAJECTORY_WEIGHT) and ok
	quit(0 if ok else 1)


func _bake(clips: Array, path: String, key: String, end_margin: float, trajectory_weight := MMRig.TRAJECTORY_WEIGHT) -> bool:
	var lib := MMRig.new_library(clips, end_margin, trajectory_weight)
	var ch := MMRig.build(lib, true, key)
	root.add_child(ch)
	await physics_frame
	var tree: AnimationTree = ch.get("animation_tree")
	var sk: Skeleton3D = ch.get("skeleton")
	var started := Time.get_ticks_msec()
	lib.call("bake_with", ch, tree, sk)
	var poses: int = (lib.get("db_anim_index") as PackedInt32Array).size()
	var err := ResourceSaver.save(lib, path)
	print("baked %d clips, %d poses in %.1f s -> %s (%s)" % [clips.size(), poses,
		(Time.get_ticks_msec() - started) / 1000.0, path, error_string(err)])
	ch.queue_free()
	return err == OK and poses > 0
