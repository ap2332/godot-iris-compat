extends "pack_shadow_test.gd"
## Synthetic shader pair: change coverage via a vertex UBO and emit green
## only when the fragment stage gets the inverse projection as well.
const PAIR := "user://state-test.zip"
func _initialize():
	var writer := ZIPPacker.new()
	if writer.open(PAIR) != OK:
		quit(1)
		return
	writer.start_file("shaders/shadow.vsh")
	writer.write_file("""
attribute vec4 mc_Entity;
uniform mat4 shadowProjection;
varying vec2 uv;
varying float code;
void main(){
 gl_Position=ftransform();
 gl_Position.xy*=4.*shadowProjection[0][0];
 uv=gl_MultiTexCoord0.xy;
 code=mc_Entity.x;
}
""".to_utf8_buffer())
	writer.close_file()
	writer.start_file("shaders/shadow.fsh")
	writer.write_file("""
uniform sampler2D tex;
uniform mat4 shadowProjectionInverse;
varying float code;
varying vec2 uv;
layout(location=0) out vec4 primary;
layout(location=1) out vec4 secondary;
void main(){
 vec4 paint=texture2D(tex,uv);
 if(paint.a<.5 || code>10000.) discard;
 primary=paint*(.5*shadowProjectionInverse[0][0]);
 secondary=vec4(uv,0.,1.);
}
""".to_utf8_buffer())
	writer.close_file()
	writer.close()
	start.call_deferred(PAIR)
