extends SceneTree
func _initialize():
	var grid := preload("light_grid.gd").new()
	var p := Vector3i(1,0,1)
	var ok := grid.bake(Vector3i(4,3,3),{p+Vector3i.UP:true},{p:15})
	ok = ok and grid.uv(p)*16. == Vector2(15.5,14.5) and grid.uv(p+Vector3i.RIGHT)*16. == Vector2(14.5,15.5)
	ok = ok and grid.uv(p+Vector3i.UP)*16. == Vector2(.5,.5) and grid.block[p+2*Vector3i.UP] == 11
	ok = ok and grid.bake(Vector3i.ONE,{},{}) and grid.block.is_empty() and grid.sky.size()==1
	ok = ok and not grid.bake(Vector3i(512,512,512),{},{})
	var second := Vector3i(6,0,0)
	var reference := preload("light_grid.gd").new()
	var dims := Vector3i(9,4,3)
	var wall := {Vector3i(4,0,0):true}
	grid.bake(dims,wall,{p:15,second:8})
	reference.bake(dims,wall,{second:8})
	ok = ok and grid.update_emitters({p:0}) and grid.block==reference.block and grid.sky==reference.sky
	ok = ok and grid.update_emitters({second:0}) and grid.block.is_empty()
	ok = ok and grid.update_emitters({second:8}) and grid.block==reference.block and not grid.update_emitters({dims:12})
	var obj := MeshInstance3D.new()
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v in [Vector3.ZERO,Vector3.UP,Vector3.RIGHT]:
		surface.set_uv2(Vector2(v.x,v.y)*.75+Vector2(.125,.125))
		surface.set_normal(Vector3.BACK)
		surface.add_vertex(v)
	obj.mesh = surface.commit()
	var terrain := preload("terrain.gd").new()
	terrain._surface(obj,obj.mesh,0)
	ok = ok and terrain.vertices[10] == .03125
	obj.set_meta("iris_light_uv2",true)
	terrain._surface(obj,obj.mesh,0)
	ok = ok and terrain.vertices[58] == .125 and terrain.vertices[75] == .875 and terrain.vertices[90] == .875
	obj.free()
	print("Light grid: ",ok)
	quit(0 if ok else 1)
