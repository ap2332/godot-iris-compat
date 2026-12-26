extends "terrain_test.gd"
var surfaces := {}

func start():
	for label in ["hand","armor_glint","spidereyes"]:
		var obj := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(.8,.8)
		obj.mesh = quad
		obj.set_meta("iris_program",label)
		obj.layers = 2
		obj.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		obj.position = Vector3({"hand":-1.,"armor_glint":0.,"spidereyes":1.}[label],1.,.4)
		var m := StandardMaterial3D.new()
		m.albedo_color = Color.RED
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
		fx.set_uniforms({"worldTime":6000,"fogColor":Vector3(.25,.2,.15)})
		for label in surfaces: surfaces[label].visible = active
		if not fx.refresh_geometry():
			quit(1)
			return
		for frame in 5: await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		var sample := []
		for label in surfaces: sample.append(img.get_pixelv(Vector2i(cam.unproject_position(surfaces[label].position))))
		print("hand/glint/eyes ",sample)
		records.append(sample)
	for i in 3:
		var on: Color = records[0][i]
		var off: Color = records[1][i]
		var restored: Color = records[2][i]
		if distance(on,off) < .08 or distance(on,restored) > .035:
			quit(1)
			return
	quit(0)

func distance(a: Color,b: Color) -> float:
	return Vector3(a.r-b.r,a.g-b.g,a.b-b.b).length()
