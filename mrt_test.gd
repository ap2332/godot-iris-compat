extends SceneTree
## Independent GPU fixture; use built-in shadow capture to isolate MRT routing.
const PATH := "user://iris-mrt-test.zip"
var fx := preload("effect.gd").new()
var writer := ZIPPacker.new()

func _initialize(): start.call_deferred()

func add(name: String, text: String):
	writer.start_file("shaders/world0/"+name)
	writer.write_file(text.to_utf8_buffer())
	writer.close_file()

func start():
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
	for side in [-1,1]:
		var obj := MeshInstance3D.new()
		obj.mesh = QuadMesh.new()
		obj.position.x = side
		obj.set_meta("iris_mid_uv",Vector2(.25,.75))
		if side > 0: obj.set_meta("iris_entity_id",1)
		root.add_child(obj)
	if not await fx.capture_static_shadows(root,light,Vector3.ZERO,3,64) or writer.open(PATH) != OK:
		quit(1)
		return
	for label in ["terrain","entities"]:
		add("gbuffers_"+label+".vsh","""
attribute vec4 at_tangent;
attribute vec4 mc_midTexCoord;
attribute vec3 at_midBlock;
varying mat3 frame;
varying vec2 centerUV, centerOffset;
void main(){
 frame=mat3(at_tangent.xyz,cross(gl_Normal,at_tangent.xyz),gl_Normal);
 centerUV=mc_midTexCoord.xy;
 centerOffset=at_midBlock.xy/64.+gl_Vertex.xy;
 gl_Position=ftransform();
}
""")
	add("gbuffers_terrain.fsh","""
#define AUX 1
#if defined(AUX) && AUX
/* RENDERTARGETS: 12,0 */
#else
/* DRAWBUFFERS:067 */
#endif
varying vec2 centerOffset, centerUV;
varying mat3 frame;
void main(){
 if(abs(determinant(frame)-1.)>.01 || length(centerUV-vec2(.25,.75))>.001 || abs(abs(centerOffset.x)-1.)>.001) discard;
 gl_FragData[0]=vec4(1.);gl_FragData[1]=vec4(0.);}
""")
	add("gbuffers_entities.fsh","""
/* RENDERTARGETS: 0,12 */
varying vec2 centerOffset, centerUV;
varying mat3 frame;
void main(){
 if(abs(determinant(frame)-1.)>.01 || length(centerUV-vec2(.25,.75))>.001 || abs(abs(centerOffset.x)-1.)>.001) discard;
 gl_FragData[0]=vec4(1.);gl_FragData[1]=vec4(0.);}
""")
	add("final.fsh","""
uniform sampler2D colortex0, colortex12;
void main(){gl_FragColor=vec4(texture2D(colortex12,texcoord).r,texture2D(colortex0,texcoord).r,0.,1.);}
""")
	writer.close()
	fx.shadow_path = PATH
	if not await fx.capture_terrain(root):
		quit(1)
		return
	fx.loaded.connect(verify,CONNECT_ONE_SHOT)
	fx.load_zip(PATH)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))

func verify(message: String, ok: bool):
	print(message)
	if not ok:
		quit(1)
		return
	for frame in 6: await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var pixels := []
	for side in [-1,1]:
		pixels.append(img.get_pixelv(Vector2i(root.get_camera_3d().unproject_position(Vector3(side,0,0)))))
	print("MRT ",fx.terrain.layout_ids," textures ",fx.terrain.targets.size()," pixels ",pixels)
	var correct: bool = fx.terrain.layout_ids == [12,0] and fx.terrain.targets.size() == 3
	quit(0 if correct and pixels[0].r>.9 and pixels[0].g<.1 and pixels[1].r<.1 and pixels[1].g>.9 else 1)
