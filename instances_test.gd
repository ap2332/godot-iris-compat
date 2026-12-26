extends "terrain_test.gd"
## Native blue control versus captured white material × streamed instance tint.
var crowd := MultiMeshInstance3D.new()
var mm := MultiMesh.new()
var paint_control := StandardMaterial3D.new()
var blocker := MultiMeshInstance3D.new()

func start():
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = QuadMesh.new()
	mm.instance_count = 2
	for i in 2:
		mm.set_instance_transform(i,Transform3D(Basis(),Vector3(-1.2+2.4*i,1.2,.5)))
		mm.set_instance_color(i,Color.RED if i == 0 else Color.GREEN)
	crowd.multimesh = mm
	crowd.material_override = paint_control
	crowd.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	crowd.set_meta("iris_entity_id",2)
	root.add_child(crowd)
	blocker.multimesh = MultiMesh.new()
	blocker.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	blocker.multimesh.mesh = QuadMesh.new()
	blocker.multimesh.instance_count = 1
	blocker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	root.add_child(blocker)
	var anchor := MeshInstance3D.new()
	anchor.mesh = QuadMesh.new()
	anchor.position.x = 9.
	anchor.set_meta("iris_static",true)
	root.add_child(anchor)
	await super.start()

func verify(message: String, ok: bool):
	print(message)
	if not ok or not fx.draw_terrain:
		quit(1)
		return
	paint_control.albedo_color = Color.BLUE
	caster.hide()
	var mesh_buffer: RID = fx.shadow_capture.persistent[0]
	var luma := []
	for step in 4:
		mm.visible_instance_count = [2,1,0,-1][step]
		crowd.position.x = .25 if step == 1 else 0.
		mm.set_instance_transform(0,Transform3D(Basis(),Vector3(-.25 if step == 1 else -1.2,1.2,.5)))
		mm.set_instance_color(0,Color.GREEN if step == 1 else Color.RED)
		var pos := caster.position
		pos.x = 8. if step % 2 else 0.
		blocker.multimesh.set_instance_transform(0,Transform3D(Basis(),pos))
		if not fx.refresh_geometry() or not await fx.refresh_casters() or fx.shadow_capture.persistent[0] != mesh_buffer:
			quit(1)
			return
		for frame in 4: await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		var flags := ""
		for x in [-1.2,0.,1.2]:
			var pt := root.get_camera_3d().unproject_position(Vector3(x,1.2,.5))
			var c := img.get_pixelv(Vector2i(pt))
			flags += "R" if c.r > c.g+.2 else ("G" if c.g > c.r+.2 else "-")
		luma.append(img.get_pixelv(img.get_size()/2).get_luminance())
		print("Instances ",flags," receiver ",luma.back())
		if flags != ["R-G","-G-","---","R-G"][step]:
			quit(1)
			return
	quit(0 if min(luma[1],luma[3]) > max(luma[0],luma[2])+.02 else 1)
