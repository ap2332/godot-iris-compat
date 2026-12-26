extends "pack_shadow_test.gd"
## Confirm extended vertex data, flat links and a ZIP-only image shared by both stages.
const PAIR := "user://shadow-image-test.zip"
func _initialize():
	var writer := ZIPPacker.new()
	if writer.open(PAIR) != OK:
		quit(1)
		return
	writer.start_file("shaders/shaders.properties")
	writer.write_file("texture.gbuffers.gaux4=mask.png\n".to_utf8_buffer())
	writer.close_file()
	var mask := Image.create(2,2,false,Image.FORMAT_RGBA8)
	mask.fill(Color.BLUE)
	writer.start_file("shaders/mask.png")
	writer.write_file(mask.save_png_to_buffer())
	writer.close_file()
	writer.start_file("shaders/shadow.vsh")
	writer.write_file("""
attribute vec4 mc_Entity;
uniform mat4 shadowProjection;
attribute vec4 mc_midTexCoord;
uniform sampler2D gaux4;
out vec2 uv;
flat out int code;
void main(){
 gl_Position=ftransform();
 gl_Position.xy*=4.*shadowProjection[0][0];
 uv=gl_MultiTexCoord0.xy;
 code=int(mc_Entity.x);
 if(texture2DLod(gaux4,mc_midTexCoord.xy,0.).b<.9 || abs(gl_Normal.z)<.99 || gl_MultiTexCoord1.y<.9) code=10001;
}
""".to_utf8_buffer())
	writer.close_file()
	writer.start_file("shaders/shadow.fsh")
	writer.write_file("""
uniform sampler2D tex;
uniform mat4 shadowProjectionInverse;
uniform sampler2D gaux4;
flat in int code;
in vec2 uv;
layout(location=0) out vec4 primary;
layout(location=1) out vec4 secondary;
void main(){
 vec4 paint=texture2D(tex,uv);
 if(paint.a<.5 || code>10000 || texture2D(gaux4,uv).b<.9) discard;
 primary=paint*(.5*shadowProjectionInverse[0][0]);
 secondary=vec4(uv,0.,1.);
}
""".to_utf8_buffer())
	writer.close_file()
	writer.close()
	start.call_deferred(PAIR)
