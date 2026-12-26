extends VBoxContainer
## Use the same rich labels for the current selection and all list entries.
signal item_selected(index: int)
const Caption = preload("mc_text.gd")
var selected := 0
var options: Array
var trigger := Button.new()
var current: Caption
var list := VBoxContainer.new()

static func caption(button: Button, source: String):
	var label := Caption.new()
	button.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.offset_top = 4
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.fit_content = false
	label.display(source,true)
	button.custom_minimum_size.y = 30
	return label

func setup(names: Array, index: int):
	options = names
	selected = index
	custom_minimum_size.x = 260
	add_child(trigger)
	current = caption(trigger,options[index]+"  §r▾")
	trigger.toggle_mode = true
	add_child(list)
	list.hide()
	trigger.toggled.connect(_toggle)

func _toggle(active: bool):
	if active and not list.get_child_count():
		for i in options.size():
			var b := Button.new()
			list.add_child(b)
			caption(b,("●  " if i==selected else "§8○  §r")+options[i])
			b.pressed.connect(choose.bind(i))
	list.visible = active
	if not active:
		for child in list.get_children():
			list.remove_child(child)
			child.queue_free()

func choose(index: int):
	selected = index
	current.display(options[index]+"  §r▾",true)
	trigger.button_pressed = false
	trigger.grab_focus()
	item_selected.emit(index)
