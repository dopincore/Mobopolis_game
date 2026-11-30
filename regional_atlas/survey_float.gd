extends RigidBody3D
## Displaced water volume and relative current act at four points on the temporary survey float.
var water
var breeze := Vector2.ZERO
const PADS := [Vector3(-.27,-.20,-.27),Vector3(.27,-.20,-.27),Vector3(-.27,-.20,.27),Vector3(.27,-.20,.27)]
func configure(field) -> void:
	water=field;mass=78.;linear_damp=.06;angular_damp=.20;continuous_cd=true;can_sleep=false
	var cap:=CylinderShape3D.new();cap.height=.86;cap.radius=.42
	var cs:=CollisionShape3D.new();cs.shape=cap;add_child(cs)
	for i in 3:
		var mesh:=CylinderMesh.new();mesh.radial_segments=24;mesh.top_radius=.35 if i==2 else .41;mesh.bottom_radius=.41;mesh.height=.27
		var mat:=StandardMaterial3D.new();mat.albedo_color=Color("#eadfb5") if i==1 else Color("#ec7739");mat.roughness=.34
		mesh.material=mat;var part:=MeshInstance3D.new();part.mesh=mesh;part.position.y=(i-1)*.27;add_child(part)
func _integrate_forces(state:PhysicsDirectBodyState3D) -> void:
	if water==null:return
	for sample:Vector3 in PADS:
		var offset:=state.transform.basis*sample;var p:=state.transform.origin+offset
		var fluid:Dictionary=water.at(Vector2(p.x,p.z))
		if fluid.is_empty():continue
		var immersed:=clampf((float(fluid.height)-p.y+.17)/.49,0.,1.)
		if immersed<=0:continue
		var v:Vector3=state.linear_velocity+state.angular_velocity.cross(offset)-fluid.velocity
		var force:=Vector3.UP*(1024.*.038*9.81*immersed)
		force-=v*(22.+10.*minf(v.length(),8.))*immersed
		state.apply_force(force,offset)
	state.apply_central_force(Vector3(breeze.x,0,breeze.y)*.26)
