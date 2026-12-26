extends "terrain_test.gd"
var surfaces := {}

func start():
	for label in ["skybasic","water","weather","clouds"]:
		var obj := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(2,2) if label == "skybasic" else Vector2(.8,.8)
		obj.mesh = quad
		obj.set_meta("iris_program",label)
		obj.set_meta("iris_block_id",10008 if label == "water" else 0)
		obj.layers = 2
		obj.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		obj.position = Vector3({"water":-1.,"skybasic":0.,"clouds":0.,"weather":1.}[label],1.,.4)
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(.12,.45,1.) if label == "water" else Color.RED
		obj.material_override = m
		root.add_child(obj)
		surfaces[label] = obj
	await super.start()

func verify(message: String, ok: bool):
	print(message)
	if not ok:
		quit(1)
		return
	var cam := root.get_camera_3d()
	cam.cull_mask = 1
	var records := []
	for active in [true,false,true]:
		fx.set_uniforms({"worldTime":6000,"fogColor":Vector3(.25,.2,.15),"skyColor":Vector3(0,0,1) if active else Vector3(1,0,0)})
		for label in ["water","clouds","weather"]: surfaces[label].visible = active
		if not fx.refresh_geometry():
			quit(1)
			return
		for frame in 5: await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		var sample := [img.get_pixel(8,8)]
		for label in ["water","clouds","weather"]: sample.append(img.get_pixelv(Vector2i(cam.unproject_position(surfaces[label].position))))
		print("sky/water/clouds/weather ",sample)
		records.append(sample)
	for i in 4:
		var on: Color = records[0][i]
		var off: Color = records[1][i]
		var restored: Color = records[2][i]
		if distance(on,off) < .08 or distance(on,restored) > .035:
			quit(1)
			return
	var lut := Image.create(16,16,false,Image.FORMAT_RGBA8)
	var samples := []
	for level in [.05,.94,.05]:
		lut.fill(Color(level,level,level))
		if not fx.set_lightmap(lut):
			quit(1)
			return
		for frame in 4: await RenderingServer.frame_post_draw
		var pt := Vector2i(cam.unproject_position(surfaces.water.position))
		samples.append(root.get_texture().get_image().get_pixelv(pt).get_luminance())
	print("Water lightmap ",samples)
	quit(0 if samples[1] > samples[0]+.06 and abs(samples[0]-samples[2]) < .03 else 1)

func distance(a: Color,b: Color) -> float:
	return Vector3(a.r-b.r,a.g-b.g,a.b-b.b).length()
