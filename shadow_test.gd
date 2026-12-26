extends SceneTree
## Known light-space depths: opaque z=0 -> .5, transparent z=1 -> .25.
const PATH := "user://shadow-check.zip"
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
		obj.set_meta("iris_shadow_tint",Color(0,1,0,0.5) if i else Color.RED)
		root.add_child(obj)
	if not await fx.capture_static_shadows(root,light,Vector3.ZERO,2,64):
		quit(1)
		return
	var writer := ZIPPacker.new()
	if writer.open(PATH) != OK:
		quit(1)
		return
	writer.start_file("shaders/final.fsh")
	writer.write_file("""
uniform sampler2D shadowtex0;
uniform sampler2D shadowtex1;
uniform sampler2DShadow shadow;
uniform sampler2D shadowcolor0;
uniform sampler2D shadowcolor1;
uniform mat4 shadowModelView, shadowProjection;
void main(){
 vec2 uv=texcoord;
 float nearD=texture(shadowtex0,uv).r;
 float farD=texture(shadowtex1,uv).r;
 float projected=(shadowProjection*shadowModelView*vec4(0.,0.,1.,1.)).z*.5+.5;
 bool matchDepth=abs(nearD-.25)<.001 && abs(farD-.5)<.001 && abs(projected-nearD)<.001;
 bool matchColor=texture(shadowcolor0,uv).g>.99 && texture(shadowcolor1,uv).b>.99;
 float lit=texture(shadow,vec3(uv,.375));
 gl_FragColor=vec4(float(matchDepth),float(matchColor),lit,1.);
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
	for i in 6: await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var pixel := image.get_pixelv(image.get_size()/2)
	var edge := image.get_pixel(1,1)
	print("Shadow checks: center ",pixel," edge ",edge)
	quit(0 if pixel.r > 0.95 and pixel.g > 0.95 and pixel.b < 0.05 and edge.r < 0.05 and edge.b > 0.95 else 1)
