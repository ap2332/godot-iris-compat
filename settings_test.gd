extends SceneTree
const HEADER := "//#define MIST\n#define LEVEL 2 //[1 2 3]\nconst float distanceMax = 1.0; //[1.0 2.0]\n"
func _initialize():
	var path := "user://iris-fixture-%s.zip" % OS.get_process_id()
	var writer := ZIPPacker.new()
	writer.open(path)
	var files := {"shaders/nested/test.h":HEADER,"shaders/final.fsh":"#include \"/nested/test.h\"\n",
		"shaders/shaders.properties":"screen=[General]\nscreen.General=MIST LEVEL distanceMax\nprofile.a=MIST LEVEL=3\nprofile.b=profile.a distanceMax:2.0\nprofile.invalid=LEVEL=1 BAD\nprofile.c=profile.c\nsliders=LEVEL",
		"shaders/lang/en_US.lang":"option.LEVEL=Strength"}
	for file in files:
		writer.start_file(file)
		writer.write_file(files[file].to_utf8_buffer())
		writer.close_file()
	writer.close()
	var data := preload("settings.gd").new()
	var ok: bool = data.scan(path) and data.fields.size()==3 and data.labels.get("option.LEVEL")=="Strength"
	var draft := {}
	ok = ok and data.profile("b",draft) and draft=={"LEVEL":"3","MIST":"true","distanceMax":"2.0"}
	ok = ok and not data.profile("invalid",draft) and not data.profile("c",draft) and draft.get("LEVEL")=="3"
	ok = ok and not data.valid({"LEVEL":"4"}) and not data.valid({"LEVEL":"1\n#error"})
	data.storage = path+".json"
	ok = ok and data.save(draft) and data.saved()==draft
	var pack := preload("pack.gd").new()
	pack.settings = data
	pack.overrides = draft
	pack.archive.open(path)
	pack.remaining = 4096
	pack.expanded = 4096
	for file in files: pack.files[file] = null
	var src := pack.expand("shaders/final.fsh",[])
	ok = ok and src.begins_with("#define MIST\n#define LEVEL 3") and "distanceMax = 2.0;" in src
	pack.archive.close()
	for f in [path,data.storage]: DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	print("Settings fixture: ",ok)
	quit(0 if ok else 1)
