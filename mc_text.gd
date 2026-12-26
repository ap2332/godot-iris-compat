extends RichTextLabel
## Java legacy codes. Pack strings are literal text, never BBCode.
const PALETTE := ["000000","0000aa","00aa00","00aaaa","aa0000","aa00aa","ffaa00","aaaaaa",
	"555555","5555ff","55ff55","55ffff","ff5555","ff55ff","ffff55","ffffff"]
var runs := []
var centered := false
var elapsed := 0.
var rng := RandomNumberGenerator.new()

static func parse(source: String) -> Array:
	var s := source.replace("\\u00a7","§").replace("\\u00A7","§")
	var result := []
	var segment := ""
	var color := 15
	var flags := ""
	var i := 0
	while i<s.length():
		var ch := s[i]
		i += 1
		if ch != "§" or i==s.length():
			segment += ch
			continue
		var code := s[i].to_lower()
		var index := "0123456789abcdef".find(code)
		if index<0 and code not in "klmnor":
			segment += ch
			continue
		i += 1
		if segment != "": result.append([segment,color,flags])
		segment = ""
		if index>=0 or code=="r":
			color = index if index>=0 else 15
			flags = ""
		elif code not in flags: flags += code
	if segment != "": result.append([segment,color,flags])
	return result

func _init():
	fit_content = true
	scroll_active = false
	mouse_filter = MOUSE_FILTER_IGNORE
	autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_theme_color_override("font_shadow_color",Color("000000bb"))
	add_theme_constant_override("shadow_offset_x",2)
	add_theme_constant_override("shadow_offset_y",2)
	set_process(false)

func display(source: String, center := false):
	centered = center
	runs = parse(source)
	set_process(runs.any(func(run): return "k" in run[2]))
	_render()

func _process(delta: float):
	elapsed += delta
	if elapsed>=.08 and is_visible_in_tree():
		elapsed = 0.
		_render()

func _render():
	clear()
	if centered: push_paragraph(HORIZONTAL_ALIGNMENT_CENTER)
	for run in runs:
		var style: String = run[2]
		var content: String = run[0]
		push_color(Color(PALETTE[run[1]]))
		var depth := 1
		if "l" in style and "o" in style: push_bold_italics()
		elif "l" in style: push_bold()
		elif "o" in style: push_italics()
		if "l" in style or "o" in style: depth += 1
		if "n" in style:
			push_underline()
			depth += 1
		if "m" in style:
			push_strikethrough()
			depth += 1
		if "k" in style:
			for i in content.length():
				if content.unicode_at(i)>32: content[i] = String.chr(rng.randi_range(65,90))
		add_text(content)
		for i in depth: pop()
	if centered: pop()

func _make_custom_tooltip(source: String) -> Object:
	var tip = get_script().new()
	tip.custom_minimum_size.x = 420
	tip.display(source)
	return tip
