extends RefCounted
## Samples the same six complex wave coefficients used by the rendered Blender surface.
const DATA := "res://regional_atlas/data/"
var land: Resource
var estuary: Resource
var shelf: Resource
var sea_bins: Dictionary
var sea_points: PackedFloat32Array
var sea_faces: PackedInt32Array
var period := 10.0
var seconds := 0.0
var gain := 1.0

class Field:
	var size: Vector2i
	var rows: PackedFloat32Array
	var values: PackedFloat32Array
	var channels: int
	func _init(res: Resource, count: int):
		size=res.get_meta("dimensions"); rows=res.get_meta("rows"); values=res.get_meta("samples");channels=count
	func address(p: Vector2) -> Vector3:
		var gy := -p.y
		if gy < rows[0] or gy > rows[(size.y-1)*3]:return Vector3(-1,0,0)
		var lo := 0
		var hi := size.y-1
		while hi-lo>1:
			var mid := (lo+hi)/2
			if rows[mid*3]<=gy:lo=mid
			else:hi=mid
		var k := lo*3
		var v := clampf((gy-rows[k])/maxf(.000001,rows[k+3]-rows[k]),0,1)
		var left := lerpf(rows[k+1],rows[k+4],v)
		var right := lerpf(rows[k+2],rows[k+5],v)
		if p.x<left or p.x>right:return Vector3(-1,0,0)
		var x := (p.x-left)/maxf(.000001,right-left)*(size.x-1)
		var ix := clampi(floori(x),0,size.x-2)
		return Vector3(lo*size.x+ix, x-ix, v)
	func sample(a: Vector3, c: int) -> float:
		var k := int(a.x)*channels+c
		var s := size.x*channels
		return lerpf(lerpf(values[k],values[k+channels],a.y),lerpf(values[k+s],values[k+s+channels],a.y),a.z)

var ground: Field
var water: Field

func _init():
	land=load(DATA+"land_field.res");estuary=load(DATA+"estuary_field.res")
	ground=Field.new(land,1);water=Field.new(estuary,9)
	shelf=load(DATA+"shelf_field.res")
	sea_bins=shelf.get_meta("bins");sea_points=shelf.get_meta("vertices");sea_faces=shelf.get_meta("faces")

func terrain(p: Vector2) -> float:
	var a := ground.address(p)
	return ground.sample(a,0) if a.x>=0 else -1100.

func _shelf(p: Vector2, phase: float) -> Dictionary:
	var cell := Vector2i(floori(p.x/80.),floori(p.y/80.))
	var candidates: PackedInt32Array=sea_bins.get(cell,PackedInt32Array())
	for tri in candidates:
		var i := sea_faces[tri*3]*5;var j := sea_faces[tri*3+1]*5;var k := sea_faces[tri*3+2]*5
		var a := Vector2(sea_points[i],sea_points[i+1])
		var ab := Vector2(sea_points[j],sea_points[j+1])-a
		var ac := Vector2(sea_points[k],sea_points[k+1])-a
		var det := ab.cross(ac)
		if absf(det)<.000001:continue
		var v := (p-a).cross(ac)/det;var w := ab.cross(p-a)/det;var u := 1.-v-w
		if minf(u,minf(v,w))<-.0001:continue
		var c := sea_points[i+2]*u+sea_points[j+2]*v+sea_points[k+2]*w
		var s := sea_points[i+3]*u+sea_points[j+3]*v+sea_points[k+3]*w
		var depth := sea_points[i+4]*u+sea_points[j+4]*v+sea_points[k+4]*w
		return {"height":gain*(c*cos(phase)+s*sin(phase)),"depth":depth,"velocity":Vector3(0,gain*TAU/period*(-c*sin(phase)+s*cos(phase)),0)}
	return {}

func at(p: Vector2) -> Dictionary:
	var a := water.address(p);var phase := fmod(seconds,period)*TAU/period
	if a.x<0:
		var result := _shelf(p,phase)
		if not result.is_empty() and terrain(p)>result.height+.08:return {}
		return result
	var h := water.sample(a,0);var depth := water.sample(a,1)
	var bed:=terrain(p)
	var speed := water.sample(a,2);var vertical := 0.
	for index in 3:
		var n := index+1;var c := water.sample(a,3+2*index);var s := water.sample(a,4+2*index)
		h+=gain*(c*cos(n*phase)+s*sin(n*phase))
		vertical+=gain*n*(TAU/period)*(-c*sin(n*phase)+s*cos(n*phase))
	if bed>h+.025:return {}
	depth=maxf(.0,depth+h-water.sample(a,0))
	var row := (int(a.x)/water.size.x)*3
	var downstream := Vector2((water.rows[row+1]+water.rows[row+2]-water.rows[row+4]-water.rows[row+5])*.5,water.rows[row+3]-water.rows[row]).normalized()*speed
	return {"height":h,"depth":depth,"velocity":Vector3(downstream.x,vertical,downstream.y)}
