extends SceneTree
const PATH := "user://iris-bridge-test.zip"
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
	var obj := MeshInstance3D.new()
	obj.mesh = QuadMesh.new()
	obj.position.z = -2
	var mat := StandardMaterial3D.new()
	mat.roughness = 0.25
	obj.material_override = mat
	root.add_child(obj)
	var image := Image.create(2,2,false,Image.FORMAT_RGBA8)
	image.fill(Color.GREEN)
	var entries := {
		"iris-bridge.txt":"normal-material",
		"shaders.properties":"texture.deferred.colortex3=/cloud.png\ntexture.composite.gaux3=vol.bin TEXTURE_3D R8 2 2 2 RED UNSIGNED_BYTE\ncustomTexture.tint=cloud.png\ncustomTexture.rgbVolume=rgb.bin TEXTURE_3D RGB8 2 2 2 RGB UNSIGNED_BYTE",
		"cloud.png":image.save_png_to_buffer(),
		"rgb.bin":PackedByteArray([0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,255,0]),
		"vol.bin":PackedByteArray([1,2,3,4,5,6,7,255]),
		"deferred.fsh":"""
/* DRAWBUFFERS:3 */
uniform sampler2D colortex3;
uniform sampler2D colortex4;
uniform sampler2D colortex6;
void main(){
 vec3 n = texture(colortex4,texcoord).rgb;
 float smoothness = texture(colortex6,texcoord).r;
 gl_FragData[0]=vec4(float(n.z>0.98),float(abs(smoothness-.75)<.02),texture(colortex3,texcoord).g,1.);
}""",
		"composite.fsh":"""
/* DRAWBUFFERS:08 */
const bool colortex8Clear = false;
uniform sampler2D colortex8;
uniform sampler2D colortex3;
uniform sampler2D tint;
uniform sampler3D gaux3;
uniform sampler3D rgbVolume;
layout(location=0) out vec3 displayColor;
layout(location=1) out vec4 history;
void main(){
 vec3 c=texture(colortex3,texcoord).rgb;
 c.b*=texelFetch(gaux3,ivec3(1),0).r*texture(tint,texcoord).g;
  float last = texture(colortex8,texcoord).r;
 displayColor=c*float(last>=0.5)*texelFetch(rgbVolume,ivec3(1),0).g;
 history=vec4(last+0.25);
}"""}
	var zip := ZIPPacker.new()
	if zip.open(PATH) != OK:
		quit(1)
		return
	for key in entries:
		zip.start_file("shaders/"+key)
		zip.write_file(entries[key].to_utf8_buffer() if entries[key] is String else entries[key])
		zip.close_file()
	zip.close()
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
	print("Normal, gloss, texture and history checks: ",pixel)
	quit(0 if pixel.r>.95 and pixel.g>.95 and pixel.b>.95 else 1)
