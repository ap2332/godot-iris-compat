extends SceneTree
## Draw the trusted pack's terrain only. Not a test of post or shadow programs.
signal sampled(result: String)
var fx := preload("effect.gd").new()
const SIDE := 64

func _initialize(): start.call_deferred()

func start():
	var obj := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(3,3)
	obj.mesh = quad
	obj.set_meta("iris_block_id",1)
	root.add_child(obj)
	var light := DirectionalLight3D.new()
	light.rotation.x = -.55
	root.add_child(light)
	if not await fx.capture_static_shadows(root,light,Vector3.ZERO,6.,128):
		quit(1)
		return
	for path in OS.get_cmdline_user_args():
		var adapter := preload("terrain.gd").new()
		if not await adapter.setup(root,path,fx.shadow_capture):
			print("BLOCKED ",path.get_file()," ",adapter.error.replace("Failed parse:\n","").get_slice("\n",0).left(140))
			continue
		RenderingServer.call_on_render_thread(draw.bind(adapter))
		var result: String = await sampled
		print("DRAW ",path.get_file()," ",adapter.layout_ids," ",result)
	quit()

func draw(adapter: RefCounted):
	var proj := Projection.create_perspective(70.,1.,.05,128.)
	var camera := Transform3D(Basis(),Vector3(0,0,4))
	var values := {"gbufferProjection":proj,"gbufferProjectionInverse":proj.inverse(),
		"cameraPosition":camera.origin,"near":.05,"far":128.,"viewWidth":SIDE,"viewHeight":SIDE,
		"worldTime":6000,"screenBrightness":.7,"eyeBrightnessSmooth":Vector2i(0,240),"aspectRatio":1.}
	values.merge(fx.shadow_capture.values,true)
	if not adapter.draw(Vector2i(SIDE,SIDE),camera,values):
		sampled.emit.call_deferred("pipeline failed")
		return
	var stats := []
	for i in adapter.layout_ids.size():
		var raw: PackedByteArray = adapter.rd.texture_get_data(adapter.targets[i],0)
		var written := 0
		var invalid := 0
		for p in raw.size()/8:
			var pixel := Vector4(raw.decode_half(p*8),raw.decode_half(p*8+2),raw.decode_half(p*8+4),raw.decode_half(p*8+6))
			if not pixel.is_finite(): invalid += 1
			elif pixel != Vector4.ZERO: written += 1
		stats.append("%d:%d/%d" % [adapter.layout_ids[i],written,invalid])
	sampled.emit.call_deferred(", ".join(stats))
