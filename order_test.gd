extends "terrain_test.gd"
var mm := MultiMesh.new()

func start():
	var options := preload("options.gd").new()
	options.parse("blend.gbuffers_weather=SRC_ALPHA ONE_MINUS_SRC_ALPHA ONE ZERO\nblend.world0/gbuffers_weather.colortex6=off\nblend.gbuffers_clouds=bad", "world0")
	var att := RDPipelineColorBlendStateAttachment.new()
	if not options.apply_blend("gbuffers_weather",0,att) or not att.enable_blend or att.dst_color_blend_factor != RenderingDevice.BLEND_FACTOR_ONE_MINUS_SRC_ALPHA or not options.apply_blend("gbuffers_weather",6,att) or att.enable_blend or options.apply_blend("gbuffers_clouds",0,att):
		quit(1)
		return
	var obj := MultiMeshInstance3D.new()
	mm.mesh = QuadMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.instance_count = 2
	mm.set_instance_color(0,Color.RED)
	mm.set_instance_color(1,Color.BLUE)
	obj.multimesh = mm
	obj.layers = 2
	obj.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	obj.set_meta("iris_program","weather")
	root.add_child(obj)
	await super.start()

func verify(message: String, ok: bool):
	if not ok:
		print(message)
		quit(1)
		return
	root.get_camera_3d().cull_mask = 1
	var results := []
	for side in [1.,-1.,1.]:
		for i in 2:
			mm.set_instance_transform(i,Transform3D(Basis(),Vector3(0,0,.7+side*(.25-i*.5))))
		if not fx.refresh_geometry():
			quit(1)
			return
		for n in 6: await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		results.append(image.get_pixelv(image.get_size()/2))
	print("Red front / blue front / red front: ",results)
	quit(0 if results[0].r>results[1].r+.015 and results[1].b>results[0].b+.015 and results[0]==results[2] else 1)
