extends RigidBody3D
## A prop that stands solid until something hits it hard enough (the car calls smash()).
##   "topple"  - trees and posts: come loose and fall over
##   "shatter" - fences and crates: burst into loose pieces

@export var kind := "topple"
@export var break_speed := 6.0
@export var piece_color := Color(0.62, 0.45, 0.28)
@export var piece_size := Vector3(0.7, 0.1, 0.08)
@export var pieces := 6
var broken := false


func _ready() -> void:
	add_to_group("breakable")
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	freeze = true


func smash(vel: Vector3, at: Vector3) -> void:
	if broken:
		return
	broken = true
	var dir := Vector3(vel.x, 0, vel.z).normalized()
	var power := clampf(vel.length(), 3.0, 16.0)
	if kind == "topple":
		freeze = false
		sleeping = false
		for i in 2:                                   # it only becomes movable a step later
			await get_tree().physics_frame
		linear_velocity = dir * power * 0.3 + Vector3.UP * 1.5
		angular_velocity = Vector3.UP.cross(dir) * 2.6    # tip over, away from the hit
		return
	var mat := StandardMaterial3D.new()
	mat.albedo_color = piece_color
	mat.roughness = 1.0
	for i in pieces:
		var p := RigidBody3D.new()
		p.mass = 3.0
		var size := piece_size * randf_range(0.6, 1.1)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		p.add_child(shape)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.material_override = mat
		p.add_child(mi)
		get_parent().add_child(p)
		p.global_position = global_position + Vector3(randf_range(-0.4, 0.4), randf_range(0.2, 1.0), randf_range(-0.4, 0.4))
		p.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		p.linear_velocity = dir * power * randf_range(0.5, 1.0) + Vector3(randf_range(-2, 2), randf_range(2, 6), randf_range(-2, 2))
		p.angular_velocity = Vector3(randf_range(-8, 8), randf_range(-8, 8), randf_range(-8, 8))
		get_tree().create_timer(12.0).timeout.connect(p.queue_free)
	queue_free()
