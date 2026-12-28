extends SceneTree
func _initialize():
	for directory in OS.get_cmdline_user_args():
		for file in DirAccess.get_files_at(directory):
			if file.ends_with(".zip"):
				print(JSON.stringify(preload("inventory.gd").scan(directory.path_join(file))))
	quit()
