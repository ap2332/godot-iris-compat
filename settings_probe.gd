extends SceneTree
## Supply trusted ZIP paths after --. Counts do not certify shader compatibility.
func _initialize():
	var failed := false
	for zip in OS.get_cmdline_user_args():
		var data := preload("settings.gd").new()
		if not data.scan(zip):
			print("FAIL ",zip.get_file())
			failed = true
			continue
		var count := 0
		for p in data.profiles:
			if data.profile(p,{}): count += 1
		print(zip.get_file()," ",data.fields.size()," ",data.pages.size()," ",count,"/",data.profiles.size()," labels ",data.labels.size())
	quit(1 if failed else 0)
