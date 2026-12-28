extends SceneTree
## Shared early.json: the second shadow pass must read the first version.
const PATH := "user://early-check.zip"
var moving: MeshInstance3D
var fx := preload("effect.gd").new()

func _initialize():
	start.call_deferred()

func start():
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.compositor = Compositor.new()
	world.compositor.compositor_effects = fx.with_opaque_depth()
	root.add_child(world)
	root.add_child(Camera3D.new())
	root.get_child(root.get_child_count()-1).position.z = 4.0
	var light := DirectionalLight3D.new()
	root.add_child(light)
	for i in 2:
		var obj := MeshInstance3D.new()
		obj.mesh = QuadMesh.new()
		obj.position.z = i
		if i: moving = obj
		obj.set_meta("iris_shadow_tint",Color(0,1,0,0.5) if i else Color.RED)
		root.add_child(obj)
	if not await fx.capture_static_shadows(root,light,Vector3.ZERO,2,64):
		quit(1)
		return
	var writer := ZIPPacker.new()
	if writer.open(PATH) != OK:
		quit(1)
		return
	fx.trace_enabled = true
	var stages: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(get_script().resource_path.get_base_dir()+"/early.json"))
	for stage in stages:
		writer.start_file("shaders/"+stage+".fsh")
		writer.write_file(stages[stage].to_utf8_buffer())
		writer.close_file()
	writer.close()
	fx.loaded.connect(verify,CONNECT_ONE_SHOT)
	fx.load_zip(PATH)

func verify(message: String, ok: bool):
	print(message)
	if not ok:
		quit(1)
		return
	for size in [Vector2i(320,180),Vector2i(480,270)]:
		root.size = size
		for i in 8: await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		var pixel := img.get_pixelv(img.get_size()/2)
		print("TRACE ", JSON.stringify({"sha256": FileAccess.get_sha256(PATH), "width": img.get_width(), "height": img.get_height(), "pixel":[pixel.r8,pixel.g8,pixel.b8,pixel.a8], "log":fx.trace}))
		if pixel.g<.95 or pixel.r>.05 or fx.trace.size()<6:
			quit(1)
			return
		var events := {}
		for event in fx.trace: events[event.program] = event
		if events.shadowcomp.writes.shadowcolor0 != events.shadowcomp2.reads.shadowcolor0 or events.shadowcomp2.writes.shadowcolor0 == events.shadowcomp.writes.shadowcolor0 or events.prepare.reads.shadowcolor0 != events.shadowcomp2.writes.shadowcolor0:
			quit(1)
			return
	# Remove one producer and reload the original. A stale result must fail.
	var stages: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(get_script().resource_path.get_base_dir()+"/early.json"))
	for omit in [true,false]:
		var pack := ZIPPacker.new()
		if pack.open(PATH) != OK:
			quit(1)
			return
		for stage in stages:
			if omit and stage == "shadowcomp2": continue
			pack.start_file("shaders/"+stage+".fsh")
			pack.write_file(stages[stage].to_utf8_buffer())
			pack.close_file()
		pack.close()
		var results := []
		fx.loaded.connect(func(_reason,success): results.append(success),CONNECT_ONE_SHOT)
		fx.load_zip(PATH)
		for i in 8: await RenderingServer.frame_post_draw
		var probe := root.get_texture().get_image().get_pixel(10,10)
		print("omit shadowcomp2: ",omit," pixel: ",probe)
		if results != [true] or not probe.is_equal_approx(Color.RED if omit else Color.GREEN):
			quit(1)
			return
	var writer := ZIPPacker.new()
	writer.open(PATH)
	writer.start_file("shaders/setup.csh")
	writer.write_file("void main(){}".to_utf8_buffer())
	writer.close_file()
	writer.close()
	var rejected := []
	fx.strict = true
	fx.loaded.connect(func(reason,success): rejected.append(not success and "unsupported" in reason),CONNECT_ONE_SHOT)
	fx.load_zip(PATH)
	for i in 4: await RenderingServer.frame_post_draw
	var restored := root.get_texture().get_image().get_pixel(10,10)
	print("Rejected: ",rejected," restored: ",restored)
	quit(0 if rejected==[true] and restored.g>.95 and restored.r<.05 else 1)
