extends SceneTree
## Miniature 2.19 integration: caster never enters scene color or terrain geometry.
var fx := preload("effect.gd").new()
var front_mat: StandardMaterial3D
var caster := MeshInstance3D.new()
func _initialize(): start.call_deferred()

func start():
	var args := OS.get_cmdline_user_args()
	if args.size()!=1:
		quit(2)
		return
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.compositor = Compositor.new()
	world.compositor.compositor_effects = fx.with_opaque_depth()
	root.add_child(world)
	var camera := Camera3D.new()
	camera.position.z = 4
	root.add_child(camera)
	var light := DirectionalLight3D.new()
	light.rotation.x = -.55
	light.shadow_enabled = false
	root.add_child(light)
	var plane := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(5,5)
	plane.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(.45,.45,.45)
	plane.material_override = mat
	root.add_child(plane)
	# Front entity should be red; rear entity must not overwrite the grey receiver.
	for side in [-1.,1.]:
		var entity := MeshInstance3D.new()
		entity.mesh = QuadMesh.new()
		entity.position = Vector3(side*1.3,0.,-side*.5)
		var paint := StandardMaterial3D.new()
		paint.albedo_color = Color.RED if side < 0 else Color.GREEN
		if side < 0: front_mat = paint
		entity.material_override = paint
		entity.set_meta("iris_entity_id",1)
		entity.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(entity)
	caster.mesh = QuadMesh.new()
	caster.position = light.global_basis.z * 1.5
	caster.set_meta("iris_terrain",false)
	caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	root.add_child(caster)
	fx.set_uniforms({"worldTime":6000,"screenBrightness":.7,"eyeBrightnessSmooth":Vector2i(0,240)})
	if not await fx.capture_static_shadows(root,light,Vector3.ZERO,6.,512,args[0]) or not await fx.capture_terrain(root):
		quit(1)
		return
	# The snapshot must remain red even though the native mesh is now blue.
	front_mat.albedo_color = Color.BLUE
	front_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fx.loaded.connect(verify,CONNECT_ONE_SHOT)
	fx.load_zip(args[0])

func verify(message: String, ok: bool):
	print(message)
	if not ok or not fx.draw_terrain:
		quit(1)
		return
	fx.enabled = false
	for frame in 4: await RenderingServer.frame_post_draw
	var point := Vector2i(root.get_camera_3d().unproject_position(Vector3(-1.3,0.,.5)))
	var native := root.get_texture().get_image().get_pixelv(point)
	print("Native reference ",native)
	if native.b < native.r+.2:
		quit(1)
		return
	fx.enabled = true
	var samples := []
	for x in [0.,8.,0.]:
		caster.position.x = x
		if not await fx.refresh_shadows(root):
			quit(1)
			return
		for frame in 6: await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		var camera := root.get_camera_3d()
		var front := img.get_pixelv(Vector2i(camera.unproject_position(Vector3(-1.3,0.,.5))))
		var back := img.get_pixelv(Vector2i(camera.unproject_position(Vector3(1.3,0.,-.5))))
		print("Front ",front," occluded ",back)
		if not fx.terrain.entities or front.r < front.g+.2 or back.g > back.r+.2:
			quit(1)
			return
		var center := img.get_pixelv(img.get_size()/2)
		print("Caster x=",x," receiver ",center)
		samples.append(center.get_luminance())
	quit(0 if samples[1]>samples[0]+.02 and abs(samples[0]-samples[2])<.01 else 1)
