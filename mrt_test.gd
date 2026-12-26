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

func solid(color: Color) -> Texture2D:
	var img := Image.create(2,2,false,Image.FORMAT_RGBA8)
	img.fill(color)
	return ImageTexture.create_from_image(img)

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
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = solid(Color.RED)
		obj.material_override = mat
		obj.set_meta("iris_normals",solid(Color.GREEN))
		obj.set_meta("iris_specular",solid(Color.BLUE))
		obj.set_meta("iris_mid_uv",Vector2(.25,.75))
		if side > 0: obj.set_meta("iris_entity_id",1)
		root.add_child(obj)
	var water := MeshInstance3D.new()
	water.mesh = QuadMesh.new()
	water.layers = 2
	camera.set_cull_mask_value(2,false)
	water.position = Vector3(1,0,.5)
	water.set_meta("iris_program","water")
	root.add_child(water)
	if not await fx.capture_static_shadows(root,light,Vector3.ZERO,3,64) or writer.open(PATH) != OK:
		quit(1)
		return
	for label in ["terrain","entities"]:
		add("gbuffers_"+label+".vsh","""
uniform sampler2D noisetex;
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
 if(textureSize(noisetex,0).x!=128) gl_Position.w=0.;
}
""")
	add("gbuffers_terrain.fsh","""
uniform sampler2D texture, normals, specular, noisetex, unusedInput;
uniform sampler2DShadow shadowtex0;
layout(location=0) out vec4 resultA;
layout(location=1) out vec4 resultB;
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
  if(textureSize(noisetex,0).x!=128 || textureSize(shadowtex0,0).x!=64) discard;
 vec2 uv=vec2(.5);
 resultA=vec4(texture2D(texture,uv).r*texture(normals,uv).g*texture(specular,uv).b);
 resultB=vec4(0.);}
""")
	add("gbuffers_entities.fsh","""
/* RENDERTARGETS: 0,12 */
varying vec2 centerOffset, centerUV;
varying mat3 frame;
void main(){
 if(abs(determinant(frame)-1.)>.01 || length(centerUV-vec2(.25,.75))>.001 || abs(abs(centerOffset.x)-1.)>.001) discard;
 gl_FragData[0]=vec4(1.);gl_FragData[1]=vec4(0.);}
""")
	add("deferred.fsh","""
/* RENDERTARGETS: 5 */
uniform sampler2D colortex0;
void main(){gl_FragColor=texture2D(colortex0,texcoord);}
""")
	add("gbuffers_water.vsh","void main(){gl_Position=ftransform();}")
	add("gbuffers_water.fsh","""
/* RENDERTARGETS: 3 */
uniform sampler2D depthtex1, gaux2;
void main(){
 float z=texelFetch(depthtex1,ivec2(gl_FragCoord.xy),0).r;
 gl_FragColor=vec4(texelFetch(gaux2,ivec2(gl_FragCoord.xy),0).r>.9 && z>gl_FragCoord.z && z<1. && gl_Fog.end>gl_Fog.start ? 1. : 0.);
}
""")
	add("final.fsh","""
uniform sampler2D colortex0, colortex12, colortex3;
void main(){gl_FragColor=vec4(texture2D(colortex12,texcoord).r,texture2D(colortex0,texcoord).r,texture2D(colortex3,texcoord).r,1.);}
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
	var correct: bool = fx.terrain.layout_ids == [12,0,3] and fx.terrain.targets.size() == 4
	quit(0 if correct and pixels[0].r>.9 and pixels[0].g<.1 and pixels[1].r<.1 and pixels[1].g>.9 and pixels[1].b>.9 and pixels[0].b<.1 else 1)
