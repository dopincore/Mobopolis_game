extends SceneTree
## Bakes what the ground is made of for footsteps (scripts/footsteps.gd): for every face of every collision
## tile of the Crescent Sound atlas, the surface of the drawn ground at that face (asphalt, grass, timber deck
## ...). Writes assets/ground_surfaces.res. Run once after the atlas data changes (a few minutes):
##
##     godot --headless --path . -s tools/bake_ground.gd
##
## The collision tiles carry no material, but the drawn tiles do: every vertex has the surface colour (COLOR),
## roughness and metalness (UV) and a finish (UV2.x: 0 built, 2 natural ground, 3 swaying vegetation). Each
## collision face is matched to the drawn floor triangles under four points on it, the nearest in height,
## and those votes decide its surface. A ray hit in the game names the face it hit (face_index), so a step
## costs one lookup.
##
## The surfaces were told apart by sampling known places (road centre lines from assets/roads.json, the
## pavement beside them, the lamps of the footbridges, docks and footpaths, the spawn lawn, the beaches):
##   asphalt   dark grey, built                         0.26, 0.27, 0.29 rough 0.85 (every road)
##   concrete  light grey, built                        0.60, 0.60, 0.56 rough 0.90 (pavements, quays)
##   wood      brown and smooth, built                  0.67, 0.51, 0.34 rough 0.79 (footbridges, docks)
##   gravel    brown and rough, built; grey natural     0.67, 0.50, 0.35 rough 0.94 (footpaths)
##   metal     metalness of a half or more              0.65, 0.69, 0.69 metal 0.92 (rails, plates)
##   grass     natural, yellow-green to green           0.51, 0.61, 0.33 / the olive spawn lawn 0.63, 0.60, 0.35
##   sand      natural, pale                            0.90, 0.81, 0.64 (beach road)
##   dirt      natural, saturated brown                 0.75, 0.53, 0.31

const PATH := "res://regional_atlas/data/"
const OUT := "res://assets/ground_surfaces.res"
const SURFACES := ["concrete", "asphalt", "grass", "dirt", "gravel", "sand", "wood", "metal"]
const CELL := 2.0          # metres per cell of the lookup grid over the drawn floor triangles
const REACH := 1.2         # how far above or below a collision face its drawn floor may lie


func classify(r: float, g: float, b: float, rough: float, metal: float, finish: int) -> int:
	if metal >= 0.45:
		return SURFACES.find("metal")
	var c := Color(r, g, b)
	var hue := c.h * 360.0
	if finish == 2 or finish == 3:                         # natural ground
		if hue >= 48.0 and hue <= 170.0 and c.s > 0.15:
			return SURFACES.find("grass")
		if c.v > 0.75 and c.s < 0.4:
			return SURFACES.find("sand")
		if c.s < 0.25:
			return SURFACES.find("gravel")
		return SURFACES.find("dirt")
	if c.v < 0.36 and c.s < 0.3:
		return SURFACES.find("asphalt")
	if hue >= 15.0 and hue <= 45.0 and c.s >= 0.25 and c.s <= 0.7 and c.v >= 0.35 and c.v <= 0.85:
		return SURFACES.find("gravel" if rough >= 0.88 else "wood")
	return SURFACES.find("concrete")


func floor_index(key: String) -> Dictionary:
	## the drawn tile's floor triangles (facing up or down: the atlas draws both sides), their surfaces,
	## and a grid of which triangles cover each CELL
	var mesh: ArrayMesh = load(PATH + key + "_0.res")
	var tris := PackedVector3Array()
	var kinds := PackedByteArray()
	var cells := {}
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var col: PackedColorArray = arr[Mesh.ARRAY_COLOR] if arr[Mesh.ARRAY_COLOR] != null else PackedColorArray()
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2] if arr[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var count := idx.size() if idx.size() > 0 else v.size()
		for t in range(0, count, 3):
			var i0 := idx[t] if idx.size() else t
			var a := v[i0]
			var b := v[idx[t + 1] if idx.size() else t + 1]
			var c := v[idx[t + 2] if idx.size() else t + 2]
			var n := (b - a).cross(c - a)
			var l := n.length()
			if l < 1e-7 or absf(n.y) < 0.5 * l:
				continue                                   # a wall
			var id := kinds.size()
			tris.append(a)
			tris.append(b)
			tris.append(c)
			var cc := col[i0] if col.size() else Color(0.6, 0.6, 0.56)
			kinds.append(classify(cc.r, cc.g, cc.b, uv[i0].x if uv.size() else 0.9, uv[i0].y if uv.size() else 0.0,
				int(round(uv2[i0].x)) if uv2.size() else 0))
			for x in range(floori(minf(a.x, minf(b.x, c.x)) / CELL), floori(maxf(a.x, maxf(b.x, c.x)) / CELL) + 1):
				for z in range(floori(minf(a.z, minf(b.z, c.z)) / CELL), floori(maxf(a.z, maxf(b.z, c.z)) / CELL) + 1):
					var k := Vector2i(x, z)
					if cells.has(k):
						cells[k].append(id)
					else:
						cells[k] = [id]
	return {"tris": tris, "kinds": kinds, "cells": cells}


func surface_under(f: Dictionary, p: Vector3) -> int:
	## the surface of the drawn floor triangle over or under p nearest in height, -1 if there is none
	var k := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	if not f.cells.has(k):
		return -1
	var best := -1
	var best_d := REACH
	var tris: PackedVector3Array = f.tris
	for id: int in f.cells[k]:
		var a := tris[id * 3]
		var b := tris[id * 3 + 1]
		var c := tris[id * 3 + 2]
		var v0 := Vector2(b.x - a.x, b.z - a.z)
		var v1 := Vector2(c.x - a.x, c.z - a.z)
		var v2 := Vector2(p.x - a.x, p.z - a.z)
		var den := v0.x * v1.y - v1.x * v0.y
		if absf(den) < 1e-9:
			continue
		var u := (v2.x * v1.y - v1.x * v2.y) / den
		var w := (v0.x * v2.y - v2.x * v0.y) / den
		if u < -1e-4 or w < -1e-4 or u + w > 1.0001:
			continue
		var d := absf(a.y + u * (b.y - a.y) + w * (c.y - a.y) - p.y)
		if d < best_d:
			best_d = d
			best = f.kinds[id]
	return best


func _init() -> void:
	var started := Time.get_ticks_msec()
	var index: Dictionary = load(PATH + "region.res").get_meta("index")
	var faces_by_tile := {}
	var totals := PackedInt32Array()
	totals.resize(SURFACES.size())
	var unmatched := 0
	var all_faces := 0
	for e: Dictionary in index.meshes:
		if not e.has("collision"):
			continue
		var shape: ConcavePolygonShape3D = load(PATH + e.key + "_collision.res")
		var faces := shape.get_faces()
		var f := floor_index(e.key)
		var fallback := SURFACES.find("dirt" if e.kind == "land" else "concrete")
		var out := PackedByteArray()
		out.resize(faces.size() / 3)
		var votes := PackedInt32Array()
		votes.resize(SURFACES.size())
		for i in faces.size() / 3:
			var a := faces[i * 3]
			var b := faces[i * 3 + 1]
			var c := faces[i * 3 + 2]
			var m := (a + b + c) / 3.0
			votes.fill(0)
			var first := surface_under(f, m)
			if first >= 0:
				votes[first] += 2                          # the middle counts double: it breaks ties
			for p in [m.lerp(a, 0.6), m.lerp(b, 0.6), m.lerp(c, 0.6)]:
				var s := surface_under(f, p)
				if s >= 0:
					votes[s] += 1
			var pick := fallback
			var most := 0
			for s in SURFACES.size():
				if votes[s] > most:
					most = votes[s]
					pick = s
			if most == 0:
				unmatched += 1
			out[i] = pick
			totals[pick] += 1
		all_faces += out.size()
		faces_by_tile[e.key] = out
		print("%-14s %6d faces" % [e.key, out.size()])
	var res := Resource.new()
	res.set_meta("surfaces", SURFACES)
	res.set_meta("faces", faces_by_tile)
	var err := ResourceSaver.save(res, OUT, ResourceSaver.FLAG_COMPRESS)
	print("\n%d tiles, %d faces, %d with no drawn floor near them (given the tile's usual ground)" % [
		faces_by_tile.size(), all_faces, unmatched])
	for s in SURFACES.size():
		print("  %-9s %5.1f %%" % [SURFACES[s], 100.0 * totals[s] / maxf(1, all_faces)])
	print("saved %s (%s) in %.0f s" % [OUT, error_string(err), (Time.get_ticks_msec() - started) / 1000.0])
	quit()
