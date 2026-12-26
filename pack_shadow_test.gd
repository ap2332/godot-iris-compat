extends SceneTree
## Integration fixture for a caller-provided Miniature 2.19 ZIP. No pack code embedded.
var fx := preload("effect.gd").new()
var caster := MeshInstance3D.new()
const PATH := "user://shadow-probe.zip"

func _initialize():
	start.call_deferred()

func start(fixture := ""):
	var args := OS.get_cmdline_user_args() if fixture == "" else PackedStringArray([fixture])
	if args.size() != 1:
		print("Pass one trusted Miniature 2.19 ZIP after --")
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
	root.add_child(light)
	caster.mesh = QuadMesh.new()
	caster.position.z = 1
	var image := Image.create(2,2,false,Image.FORMAT_RGBA8)
	image.fill(Color.GREEN)
	for y in 2: image.set_pixel(0,y,Color.TRANSPARENT)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(image)
	caster.material_override = mat
	root.add_child(caster)
	if not await fx.capture_static_shadows(root,light,Vector3.ZERO,2,128,args[0]):
		quit(1)
		return
	if fixture != "": DirAccess.remove_absolute(ProjectSettings.globalize_path(fixture))
	var writer := ZIPPacker.new()
	if writer.open(PATH) != OK:
		quit(1)
		return
	writer.start_file("shaders/final.fsh")
	writer.write_file("""
uniform sampler2D shadowtex0, shadowcolor0;
void main(){
 float z=texture(shadowtex0,texcoord).r;
 vec3 c=texture(shadowcolor0,texcoord).rgb;
 gl_FragColor=vec4(float(abs(z-.25)<.001),float(c.g>.95 && c.r<.05),float(z>.99),1.);
}
""".to_utf8_buffer())
	writer.close_file()
	writer.close()
	fx.loaded.connect(verify,CONNECT_ONE_SHOT)
	fx.load_zip(PATH)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))

func verify(message: String, ok: bool):
	print(message)
	if not ok:
		quit(1)
		return
	for id in [0,10072,0]:
		caster.set_meta("iris_block_id",id)
		if not await fx.refresh_shadows(root):
			quit(1)
			return
		for frame in 4: await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		# A 1-unit quad in ±2 normally ends at u=.625. Sample beyond it.
		var uv := Vector2i(img.get_width()*7/10,img.get_height()/2)
		var solid := img.get_pixelv(uv)
		var cutout := img.get_pixel(img.get_width()-uv.x,uv.y)
		print("ID ",id," expanded edge ",solid," cutout ",cutout)
		if cutout.b < .95 or (solid.b < .95 if id else solid.r < .95 or solid.g < .95 or solid.b > .05):
			quit(1)
			return
	quit()
