extends RefCounted
## A tile keeps its current mesh until its replacement is resident. Only the main
## thread installs meshes; ResourceLoader reads and decompresses them on workers.
const CACHE_BYTES := 192 * 1024 * 1024
const MAX_READS := 2
const INSTALL_BUDGET_USEC := 1400

var targets: Dictionary = {}
var reads: Array[String] = []
var installs: Array[String] = []
var loading: Dictionary = {}
var failed: Dictionary = {}
var recent: Dictionary = {}
var memory_used := 0
var incomplete := false

func schedule(visible: Dictionary, ahead: Dictionary) -> void:
	targets = visible
	incomplete = false
	reads.clear()
	installs.clear()
	# Speculative reads always follow visible work.
	for path: String in ahead:
		if not visible.has(path) and not recent.has(path) and not loading.has(path) and not failed.has(path):
			reads.append(path)
	for path: String in visible.keys():
		if recent.has(path):
			installs.append(path)
		elif failed.has(path):
			targets.erase(path)
			incomplete = true
		elif not loading.has(path):
			reads.append(path)

func _retain(path: String, mesh: ArrayMesh) -> void:
	var bytes := 0
	for surface in mesh.get_surface_count():
		bytes += mesh.surface_get_array_len(surface) * 80 + mesh.surface_get_array_index_len(surface) * 4
	recent[path] = {"mesh":mesh, "bytes":bytes}
	memory_used += bytes

func _evict() -> void:
	if memory_used <= CACHE_BYTES:
		return
	for path: String in recent.keys():
		if targets.has(path):
			continue
		memory_used -= int(recent[path].bytes)
		recent.erase(path)
		if memory_used <= CACHE_BYTES:
			break

func pump() -> void:
	if loading.is_empty() and installs.is_empty() and reads.is_empty():return
	var deadline := Time.get_ticks_usec() + INSTALL_BUDGET_USEC
	for path: String in loading.keys():
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			continue
		loading.erase(path)
		var mesh: ArrayMesh
		if status == ResourceLoader.THREAD_LOAD_LOADED or status == ResourceLoader.THREAD_LOAD_FAILED:
			mesh = ResourceLoader.load_threaded_get(path) as ArrayMesh
		if mesh == null:
			_failure(path)
			continue
		_retain(path, mesh)
		if targets.has(path):
			installs.append(path)
	var remaining_installs:=2
	while remaining_installs>0 and not installs.is_empty() and Time.get_ticks_usec() < deadline:
		var path: String = installs.pop_back()
		var tile: Dictionary = targets[path]
		var item: Dictionary = recent[path]
		tile.node.mesh = item.mesh
		tile.applied = path
		targets.erase(path)
		# Dictionaries preserve insertion order, so a cache hit becomes most recent.
		recent.erase(path)
		recent[path] = item
		remaining_installs-=1
	while loading.size() < MAX_READS and not reads.is_empty() and Time.get_ticks_usec() < deadline:
		var path: String = reads.pop_back()
		if ResourceLoader.load_threaded_request(path, "ArrayMesh") == OK:
			loading[path] = true
		else:
			_failure(path)
	_evict()

func _failure(path: String) -> void:
	push_error("Could not stream atlas mesh " + path)
	failed[path] = true
	if targets.has(path):incomplete=true
	targets.erase(path)

func is_settled() -> bool:
	return targets.is_empty()

func finish_reads() -> void:
	# Pair all loader requests with a get, including when the scene is replaced.
	for path: String in loading:
		ResourceLoader.load_threaded_get(path)
	loading.clear()
