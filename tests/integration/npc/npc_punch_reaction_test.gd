## Integration test: how a bystander takes the player's punches (scripts/npc.gd hit / PUNCH_REACT).
## On the island (scenes/main.tscn) with its TestNpc: every punch kind reacts its own way, two or three punches
## do not floor them, the full jab-cross-hook-uppercut combo does, and the daze wears off.
## Run: godot --headless --fixed-fps 60 --path . -s tests/integration/npc/npc_punch_reaction_test.gd
## Exits 0 when every check passes, 1 otherwise.
extends SceneTree

const Npc := preload("res://scripts/npc.gd")

var _failed := 0
var level: Node3D
var npc: CharacterBody3D
var player: CharacterBody3D


func _initialize() -> void:
	_run()


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_failed += 1


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _hold_still() -> void:
	## a fresh, calm bystander standing at the middle, facing -z
	npc.daze = 0.0
	npc.since_punched = 99.0
	npc.global_position = Vector3(0, 0.02, 3.0)
	npc.velocity = Vector3.ZERO
	npc._enter(Npc.S.IDLE)
	npc.timer = 1000.0
	npc.model.rotation.y = PI
	await _frames(20)


func _run() -> void:
	level = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(level)
	await _frames(60)
	npc = level.get_node("TestNpc")
	player = level.get_node("Player")
	player.menu.visible = false
	player.global_position = Vector3(20, 0.05, 20)        # out of the way for part 1
	await _frames(10)

	# --- 1. each kind of punch, alone, from someone at z = 1.9 facing +z (toward the bystander)
	var from := Vector3(0, 0, 1.9)
	var fwd := Vector3(0, 0, 1)
	var right := fwd.cross(Vector3.UP)
	var seen := {}
	for kind in ["jab", "cross", "hook", "uppercut"]:
		await _hold_still()
		npc.hit(from, 1.0, kind, fwd)
		var v := Vector3(npc.velocity.x, 0, npc.velocity.z)
		var face := Vector3(sin(npc.model.rotation.y), 0, cos(npc.model.rotation.y))
		var twist := atan2(face.dot(right), face.dot(-fwd))           # + : turned toward the puncher's right
		var kick: Dictionary = npc.zones.kicks.back()
		seen[kind] = { "back": v.dot(fwd), "side": v.dot(right), "twist": twist, "reel": npc.timer, "daze": npc.daze, "amp": kick.amp }
		print("       %-8s back %.2f m/s  side %+.2f m/s  twist %+.2f rad  reel %.2f s  daze %.0f  jolt %.2f" % [kind, seen[kind].back, seen[kind].side, twist, npc.timer, npc.daze, kick.amp])
		_check(npc.state == Npc.S.STAGGER, "%s alone staggers, does not floor" % kind)
	_check(seen.jab.back > 0.3 and absf(seen.jab.side) < 0.05 and absf(seen.jab.twist) < 0.05, "jab: straight back, no turn")
	_check(seen.cross.back > seen.jab.back and seen.cross.twist < -0.1, "cross: pushed back harder than a jab, turned toward the puncher's left")
	_check(seen.hook.side > seen.hook.back and seen.hook.twist > 0.4, "hook: thrown sideways toward the puncher's right, body twisted")
	_check(seen.uppercut.reel > seen.hook.reel and seen.uppercut.reel > seen.jab.reel, "uppercut: reels the longest")
	_check(seen.jab.reel < seen.cross.reel, "a jab is the quickest to shake off")
	_check(seen.hook.amp > seen.jab.amp * 1.3, "a hook snaps the head harder than a jab")

	# --- 2. the real player throws the combo from 1.1 m: down on the 4th punch, not before
	await _hold_still()
	player.global_position = npc.global_position + Vector3(0, 0.03, -1.1)
	player.velocity = Vector3.ZERO
	player.model.rotation.y = 0.0                                # facing +z, at the bystander
	await _frames(20)
	var daze_after := []
	var down_after := -1
	for punch in 4:
		var e := InputEventAction.new()
		e.action = "punch"
		e.pressed = true
		Input.parse_input_event(e)
		await _frames(1)
		e = InputEventAction.new()
		e.action = "punch"
		e.pressed = false
		Input.parse_input_event(e)
		var before: float = npc.daze
		for f in 27:                                             # ~0.45 s: the combo's own rhythm
			await physics_frame
			if npc.is_down() and down_after < 0:
				down_after = punch + 1
		daze_after.append(snappedf(npc.daze, 1.0))
		if npc.daze <= before and not npc.is_down():
			print("       punch %d did not land (bystander %.2f m away)" % [punch + 1, npc.global_position.distance_to(player.global_position)])
	print("       daze after each punch: %s, down after punch %d" % [daze_after, down_after])
	_check(daze_after.size() >= 3 and daze_after[0] == 18.0 and daze_after[1] == 46.0 and daze_after[2] == 78.0, "jab, cross, hook all land, in that order (daze 18, 46, 78)")
	_check(down_after == 4, "the uppercut that ends the combo floors them, nothing before it")

	# --- 3. two punches, then a pause: the daze wears off and two more do not floor them
	await _wait_up()
	await _hold_still()
	npc.hit(from, 1.0, "jab", fwd)
	await _frames(24)
	npc.hit(from, 1.0, "cross", fwd)
	await _frames(60 * 3)
	_check(npc.daze < 1.0, "three seconds later the daze has worn off (%.0f)" % npc.daze)
	await _hold_still()
	npc.daze = 0.0
	npc.hit(from, 1.0, "hook", fwd)
	await _frames(25)
	npc.hit(from, 1.0, "uppercut", fwd)
	_check(not npc.is_down(), "a fresh hook + uppercut does not floor them (daze %.0f)" % npc.daze)
	_finish()


func _wait_up() -> void:
	for i in 60 * 10:
		if not npc.is_down():
			return
		await physics_frame


func _finish() -> void:
	print("npc_punch_reaction: %s" % ("ALL PASSED" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed > 0 else 0)
