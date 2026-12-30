extends PanelContainer
signal apply_requested(path: String)
var api := preload("modrinth.gd").new()
var query := LineEdit.new()
var results := ItemList.new()
var versions := OptionButton.new()
var note := Label.new()
var action := Button.new()
var prev := Button.new()
var more := Button.new()
var page := Label.new()
var local := true
var busy := false
var entries := []
var builds := []
var offset := 0
var term := ""
var original := ""
var current := ""
var progress := ProgressBar.new()
var controls := []

func _button(row: Control, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.pressed.connect(callback)
	row.add_child(button)
	controls.append(button)
	return button

func _ready():
	api.attach(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Theme.new()
	theme.default_font_size = 26 if get_viewport_rect().size.x >= 1500 else 16
	anchor_left = .32
	anchor_right = .98
	offset_top = 38
	offset_bottom = -38
	var style := StyleBoxFlat.new()
	style.bg_color = Color("101b27fa")
	style.set_corner_radius_all(12)
	style.set_content_margin_all(24)
	add_theme_stylebox_override("panel",style)
	var col := VBoxContainer.new()
	add_child(col)
	col.add_theme_constant_override("separation",10)
	var bar := HBoxContainer.new()
	col.add_child(bar)
	var title := Label.new()
	title.text = "IRIS    /    MODRINTH"
	title.modulate = Color("70e6ce")
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	bar.add_child(title)
	_button(bar,"Library",library)
	_button(bar,"Close",hide)
	var row := HBoxContainer.new()
	col.add_child(row)
	query.placeholder_text = "Search Iris shaders"
	query.max_length = 100
	query.size_flags_horizontal = SIZE_EXPAND_FILL
	query.text_submitted.connect(func(_q): search())
	row.add_child(query)
	_button(row,"Search",search)
	prev = _button(row," ‹ ",func(): search(offset-20))
	row.add_child(page)
	more = _button(row," › ",func(): search(offset+20))
	results.size_flags_vertical = SIZE_EXPAND_FILL
	results.item_selected.connect(select)
	col.add_child(results)
	versions.fit_to_longest_item = false
	col.add_child(versions)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.max_lines_visible = 2
	col.add_child(note)
	progress.hide()
	col.add_child(progress)
	action = _button(col,"Apply",apply)
	var primary := StyleBoxFlat.new()
	primary.bg_color = Color("15766b")
	primary.set_corner_radius_all(8)
	primary.set_content_margin_all(10)
	action.add_theme_stylebox_override("normal",primary)
	hide()

func _process(_delta: float):
	if progress.visible: progress.value = api.request.get_downloaded_bytes()

func open(start: String, active := ""):
	current = active
	original = start
	show()
	library()
	query.grab_focus()

func _state(locked: bool, text: String):
	busy = locked
	note.text = text
	for b in controls: b.disabled = busy
	query.editable = not busy
	results.mouse_filter = MOUSE_FILTER_IGNORE if busy else MOUSE_FILTER_STOP
	results.focus_mode = FOCUS_NONE if busy else FOCUS_ALL
	versions.disabled = busy
	prev.disabled = busy or local or offset==0
	more.disabled = busy or local or entries.size()<20
	action.disabled = busy or not results.is_anything_selected() or (not local and builds.is_empty())

func _reset(offline: bool):
	local = offline
	entries = []
	results.clear()
	versions.clear()
	builds = []
	versions.visible = not local
	action.text = "Apply" if local else "Download & apply"
	page.text = "" if local else str(1+offset/20)

func library():
	_reset(true)
	entries = api.installed()
	if original and original not in entries: entries.push_front(original)
	for path in entries:
		var is_active: bool = path.get_file()==current
		var i := results.add_item(("Active   ·   " if is_active else "") + path.get_file())
		if is_active: results.set_item_custom_fg_color(i,Color("70e6ce"))
	_state(false,"Local library · Search above to browse Modrinth. Only apply trusted packs.")

func search(start := 0):
	if busy: return
	if start==0: term = query.text
	offset = maxi(start,0)
	_reset(false)
	_state(true,"Searching Modrinth…")
	entries = await api.search(term,offset)
	for hit in entries:
		var i := results.add_item("%s   /   %s   ·   %d downloads" % [hit.title,hit.author,hit.downloads])
		results.set_item_tooltip(i,hit.description)
	_state(false,api.error if api.error else ("Select a pack to see versions." if entries else "No results."))

func select(index: int):
	if busy: return
	if local:
		_state(false,"Ready to apply · "+entries[index].get_file())
		return
	versions.clear()
	_state(true,"Loading Iris versions…")
	builds = await api.releases(entries[index])
	for build in builds: versions.add_item(build.label)
	_state(false,api.error if api.error else ("Only apply packs you trust. Compatibility varies." if builds else "No compatible Iris ZIP under 32 MiB."))

func apply():
	if busy or not results.is_anything_selected(): return
	var index := results.get_selected_items()[0]
	var path := ""
	if local: path = entries[index]
	else:
		if versions.selected<0: return
		_state(true,"Downloading and verifying ZIP…")
		progress.max_value = builds[versions.selected].file.size
		progress.value = 0
		progress.show()
		path = await api.download(builds[versions.selected])
		progress.hide()
		if not path:
			_state(false,api.error)
			return
	_state(true,"Building shaders…")
	apply_requested.emit(path)

func finish(ok: bool, message: String):
	_state(false,message.left(150))
	if ok: hide()
