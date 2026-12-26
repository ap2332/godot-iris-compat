extends PanelContainer
## Generated controls. The host owns the renderer rebuild and persistence.
signal apply_requested(values: Dictionary)
var model: RefCounted
var draft := {}
var trail := [""]
var body := VBoxContainer.new()
const Caption = preload("mc_text.gd")
const Choice = preload("mc_choice.gd")
var title := Caption.new()
var scroll := ScrollContainer.new()
var note := Label.new()

func _button(row: Control, text: String, action: Callable):
	var b := Button.new()
	b.text = text
	b.pressed.connect(action)
	row.add_child(b)
	return b

func _ready():
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	anchor_left = .44
	offset_top = 20
	offset_right = -20
	offset_bottom = -20
	var style := StyleBoxFlat.new()
	style.bg_color = Color("101b27fa")
	style.set_corner_radius_all(14)
	style.set_content_margin_all(18)
	add_theme_stylebox_override("panel",style)
	var col := VBoxContainer.new()
	add_child(col)
	var bar := HBoxContainer.new()
	col.add_child(bar)
	_button(bar," ‹ Back ",back)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	bar.add_child(title)
	_button(bar," Close ",hide)
	col.add_child(HSeparator.new())
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	body.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(body)
	col.add_child(HSeparator.new())
	col.add_child(note)
	var footer := HBoxContainer.new()
	col.add_child(footer)
	_button(footer," Defaults ",reset)
	_button(footer," Apply & rebuild ",func(): apply_requested.emit(draft.duplicate())).size_flags_horizontal = SIZE_EXPAND_FILL
	hide()

func open(data: RefCounted, values: Dictionary):
	model = data
	draft = values.duplicate()
	trail = [""]
	show()
	refresh()

func back():
	if trail.size()==1: hide()
	else:
		trail.pop_back()
		refresh()

func reset():
	draft.clear()
	refresh()

func enter(page: String):
	trail.append(page)
	refresh()

func label_for(prefix: String, key: String) -> String:
	return model.labels.get(prefix+key,key.replace("_"," ").capitalize())

func preset(i: int):
	if i<1: return
	var key: String = model.profiles.keys()[i-1]
	if model.profile(key,draft):
		refresh()
		note.text = "Preset: "+key+"   /   Apply to rebuild"
	else: note.text = "Unsupported preset: "+key+"   /   No changes"

func refresh():
	for child in body.get_children():
		body.remove_child(child)
		child.queue_free()
	scroll.scroll_vertical = 0
	var page: String = trail.back()
	title.display("§b"+model.path.get_file() if page=="" else label_for("screen.",page),true)
	note.text = "Preview controls   /   Some settings require unsupported passes"
	if page=="" and not model.profiles.is_empty():
		var presets := Choice.new()
		var names := ["Quality preset…"]
		for p in model.profiles: names.append(label_for("profile.",p))
		presets.setup(names,0)
		presets.item_selected.connect(preset)
		body.add_child(presets)
	for key in model.pages[page]:
		if key.begins_with("["):
			var sub: String = key.trim_prefix("[").trim_suffix("]")
			if sub in model.pages and sub not in trail:
				Choice.caption(_button(body,"",enter.bind(sub)),label_for("screen.",sub)+"§r    ›")
		elif key=="*":
			for name in model.fields:
				var linked := false
				for entries in model.pages.values():
					if name in entries: linked = true
				if not linked: field(name)
		elif key in model.fields: field(key)

func field(key: String):
	var spec: Dictionary = model.fields[key]
	var values: PackedStringArray = spec.choices
	var index := values.find(draft.get(key,spec.base))
	var row := HBoxContainer.new()
	body.add_child(row)
	var label := Caption.new()
	label.display(label_for("option.",key))
	label.tooltip_text = key+"\n"+model.labels.get("option."+key+".comment","")
	label.mouse_filter = MOUSE_FILTER_STOP
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	label.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_child(label)
	if values == PackedStringArray(["false","true"]):
		var toggle := CheckButton.new()
		toggle.button_pressed = index==1
		toggle.toggled.connect(func(on): draft[key] = "true" if on else "false")
		row.add_child(toggle)
	elif key in model.sliders:
		var slider := HSlider.new()
		slider.custom_minimum_size.x = 160
		slider.max_value = values.size()-1
		slider.value = index
		row.add_child(slider)
		var readout := Caption.new()
		readout.custom_minimum_size.x = 62
		readout.display(model.labels.get("value."+key+"."+values[index],values[index]))
		row.add_child(readout)
		slider.value_changed.connect(func(i):
			draft[key] = values[int(i)]
			readout.display(model.labels.get("value."+key+"."+draft[key],draft[key])))
	else:
		var menu := Choice.new()
		var names := []
		for v in values: names.append(model.labels.get("value."+key+"."+v,v))
		menu.setup(names,index)
		menu.item_selected.connect(func(i): draft[key] = values[i])
		row.add_child(menu)
