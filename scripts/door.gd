extends Node3D
## A hinged door. The node sits on the hinge; the panel hangs off it along +X and has a lever handle.
## The character walks up to the handle, grips it, turns it and pushes: the door always swings
## away from whoever opens it.

@export var width := 1.0
@export var height := 2.1
var is_open := false
var handle := Vector3.ZERO      # handle position, local to this node


func _ready() -> void:
	add_to_group("door")
	handle = Vector3(width * 0.86, 1.07, 0.0)
	var body := AnimatableBody3D.new()
	body.sync_to_physics = false      # it is moved by rotating this node
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(width, height, 0.08)
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = box.size
	mesh.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.5, 0.32, 0.18)
	mat.roughness = 1.0
	mesh.material_override = mat
	body.add_child(mesh)
	body.position = Vector3(width * 0.5, height * 0.5, 0)
	add_child(body)
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.85, 0.8, 0.7)
	metal.metallic = 0.7
	metal.roughness = 0.4
	for side in [1.0, -1.0]:          # a lever on each face of the door
		var stem := MeshInstance3D.new()
		var sm := CylinderMesh.new()
		sm.top_radius = 0.018
		sm.bottom_radius = 0.018
		sm.height = 0.07
		stem.mesh = sm
		stem.material_override = metal
		stem.rotation.x = PI * 0.5
		stem.position = handle + Vector3(0, 0, side * 0.07)
		add_child(stem)
		var lever := MeshInstance3D.new()
		var lm := BoxMesh.new()
		lm.size = Vector3(0.15, 0.03, 0.03)
		lever.mesh = lm
		lever.material_override = metal
		lever.position = handle + Vector3(-0.06, 0, side * 0.105)
		add_child(lever)


func interact_point() -> Vector3:
	var p := to_global(handle)
	p.y = global_position.y
	return p


func _side_of(from: Vector3) -> float:
	## +1 if `from` is on the door's +Z face, -1 on the other
	return 1.0 if (from - global_position).dot(global_transform.basis.z) >= 0.0 else -1.0


func stand_spot(from: Vector3) -> Transform3D:
	## Where to stand, and which way to face, so the right hand lands on the handle.
	var n := global_transform.basis.z * _side_of(from)
	n.y = 0
	n = n.normalized()
	var facing := -n
	var right := facing.cross(Vector3.UP)
	var pos := to_global(handle) + n * 0.47 - right * 0.19
	pos.y = global_position.y
	return Transform3D(Basis.looking_at(facing, Vector3.UP), pos)


func toggle(from: Vector3) -> void:
	var target := 0.0
	if not is_open:
		target = deg_to_rad(100.0) * _side_of(from)
	is_open = not is_open
	var tw := create_tween().set_trans(Tween.TRANS_SINE)
	tw.tween_property(self, "rotation:y", _closed_yaw + target, 0.65)


var _closed_yaw := 0.0
func _enter_tree() -> void:
	_closed_yaw = rotation.y
