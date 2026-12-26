extends RefCounted
## Explicit 16-byte member offsets are legal std140 over-alignment. Columns and
## array elements each have at least one slot. Unprovided values start at zero.
var fields := []
var bytes := PackedByteArray()
var declaration := ""
var error := ""

func extract(source: String) -> String:
	var re := RegEx.new()
	re.compile(r"\buniform\s+(?:(?:lowp|mediump|highp)\s+)?(bool|float|int|uint|[iub]?vec[234]|mat[234](?:x[234])?)\s+([^;{}]+);")
	var member := RegEx.new()
	member.compile(r"^\s*(\w+)\s*(?:\[\s*(\d+)\s*\])?\s*(?:=\s*(.*))?$")
	var offset := 0
	for m in re.search_all(source):
		var kind := m.get_string(1)
		var columns := kind.substr(3,1).to_int() if kind.begins_with("mat") else 1
		var width := kind.right(1).to_int() if columns > 1 or "vec" in kind else 1
		var names := m.get_string(2)
		var parts := PackedStringArray([names]) if "=" in names else names.split(",")
		for part in parts:
			var match_info := member.search(part)
			if not match_info:
				error = "Unsupported uniform member: " + part
				return ""
			var name := match_info.get_string(1)
			var count := match_info.get_string(2)
			var length := 1 if count.is_empty() else count.to_int()
			if length < 1 or length > 1024 or offset + length * columns * 16 > 16384:
				error = "Uniform block exceeds 16 KiB or invalid array size"
				return ""
			var suffix := "" if count.is_empty() else "[" + count + "]"
			declaration += "layout(offset=%d) %s %s%s;\n" % [offset, kind, name, suffix]
			var value := match_info.get_string(3).strip_edges()
			var initial := 1.0 if value == "true" else value.to_float()
			fields.append([name, offset, width, columns, kind[0] in ["i","b","u"], initial, length])
			offset += columns * 16 * length
	bytes.resize(offset)
	bytes.fill(0)
	return re.sub(source, "", true)

func encode(values: Dictionary) -> PackedByteArray:
	for f in fields:
		var v = values.get(f[0], f[5])
		if typeof(v) in [TYPE_INT, TYPE_BOOL, TYPE_FLOAT]:
			if f[4]: bytes.encode_s32(f[1], int(v))
			else: bytes.encode_float(f[1], float(v))
			continue
		for n in f[6]:
			var item = v[n] if f[6] > 1 else v
			for col in f[3]:
				for row in f[2]:
					var offset: int = f[1] + (n*f[3]+col)*16 + row*4
					var x = item[col][row] if f[3] > 1 else (item[row] if f[2] > 1 else item)
					if f[4]: bytes.encode_s32(offset, int(x))
					else: bytes.encode_float(offset, float(x))
	return bytes
