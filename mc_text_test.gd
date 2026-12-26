extends SceneTree
const Caption = preload("mc_text.gd")
func _initialize():
	var ok := true
	for i in 16:
		var result := Caption.parse("§l§"+"0123456789ABCDEF"[i]+"X")
		ok = ok and result==[["X",i,""]]
	var source := "§B§l§oHi§n§m!§r[img]§eGold"
	ok = ok and Caption.parse(source)==[["Hi",11,"lo"],["!",11,"lonm"],["[img]",15,""],["Gold",14,""]]
	ok = ok and Caption.parse("\\u00a7aBasic")==[["Basic",10,""]]
	var label := Caption.new()
	root.add_child(label)
	label.display(source)
	ok = ok and label.get_parsed_text().strip_edges()=="Hi![img]Gold"
	label.display("§k12345")
	ok = ok and label.get_parsed_text().length()==5 and label.get_parsed_text()!="12345"
	print("Formatting test: ",ok)
	quit(0 if ok else 1)
