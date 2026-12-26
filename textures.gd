extends RefCounted
## ZIP-only resources. Bindings are scoped by program family and sampler type;
## never replace a later pass's colortex just because it shares the same name.
var entries := {}
var slots := {}
var assets := {}
var error := ""
var remaining := 64 * 1024 * 1024

func index_properties(source: String) -> void:
	var key_re := RegEx.new()
	key_re.compile(r"^(?:texture\.(deferred|composite|gbuffers|shadow)\.|customTexture\.)(\w+)(?:\.\d+)?$")
	for line in source.split("\n"):
		var key := line.get_slice("=",0).strip_edges()
		var key_match := key_re.search(key)
		if not key_match and key != "texture.noise": continue
		var scope := ""
		var name := "noisetex"
		if key_match:
			scope = key_match.get_string(1)
			name = key_match.get_string(2)
		var value := line.get_slice("=",1).get_slice("#",0).strip_edges().replace("\t"," ")
		var kind := "sampler3D" if "TEXTURE_3D" in value else "sampler2D"
		var lookup := scope + ":" + name + ":" + kind
		# Do not guess between alternative conditional definitions.
		if entries.has(lookup) and entries[lookup] != value: value = ""
		entries[lookup] = value

func resolve(archive: ZIPReader, stage: String, name: String, kind: String) -> int:
	var family := "deferred" if stage.begins_with("deferred") else "composite"
	var key := ":" + name + ":" + kind
	if stage in ["shadow","gbuffers"]: family = stage
	if family == "shadow" and not entries.has(family+key): family = "gbuffers"
	var value: String = entries.get(family + key,entries.get(key,""))
	if value.is_empty(): return -99
	if value in slots: return slots[value]
	var spec := value.split(" ",false)
	var path := "shaders/" + spec[0].trim_prefix("/")
	if ".." in path or ":" in path or not archive.file_exists(path):
		error = "Unavailable texture: " + spec[0]
		return -99
	var data := archive.read_file(path)
	var fmt := RDTextureFormat.new()
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	if kind == "sampler2D" and path.to_lower().ends_with(".png") and spec.size() == 1:
		var image := Image.new()
		if image.load_png_from_buffer(data) != OK or image.get_width()*image.get_height()*4 > remaining:
			error = "Invalid or oversized PNG: " + path
			return -99
		image.convert(Image.FORMAT_RGBA8)
		fmt.width = image.get_width()
		fmt.height = image.get_height()
		fmt.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
		data = image.get_data()
	elif kind == "sampler3D" and spec.size() == 8 and spec[1] == "TEXTURE_3D":
		for i in [3,4,5]:
			if not spec[i].is_valid_int() or spec[i].to_int() < 1 or spec[i].to_int() > 512:
				error = "Invalid volume dimensions: " + path
				return -99
		fmt.texture_type = RenderingDevice.TEXTURE_TYPE_3D
		fmt.width = spec[3].to_int()
		fmt.height = spec[4].to_int()
		fmt.depth = spec[5].to_int()
		var count := fmt.width * fmt.height * fmt.depth
		var layout := spec[2] + " " + spec[6] + " " + spec[7]
		if layout == "R8 RED UNSIGNED_BYTE" and data.size() == count:
			fmt.format = RenderingDevice.DATA_FORMAT_R8_UNORM
		elif layout == "RGB8 RGB UNSIGNED_BYTE" and data.size() == count*3 and count*4 <= remaining:
			fmt.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
			var image := Image.create_from_data(fmt.width,fmt.height*fmt.depth,false,Image.FORMAT_RGB8,data)
			if image == null:
				error = "Cannot expand RGB volume: " + path
				return -99
			image.convert(Image.FORMAT_RGBA8)
			data = image.get_data()
		elif layout == "RGB16F RGB HALF_FLOAT" and data.size() == count*6 and count*8 <= remaining:
			fmt.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
			var rgba := PackedByteArray()
			rgba.resize(count*8)
			for i in count:
				rgba.encode_u32(i*8,data.decode_u32(i*6))
				rgba.encode_u16(i*8+4,data.decode_u16(i*6+4))
				rgba.encode_half(i*8+6,1.0)
			data = rgba
		else:
			error = "Invalid volume data or format: " + path
			return -99
	else:
		error = "Unsupported texture: " + path
		return -99
	remaining -= data.size()
	if remaining < 0:
		error = "Texture budget exceeded"
		return -99
	var slot := -10000 - slots.size()
	slots[value] = slot
	assets[slot] = [fmt,data]
	return slot

static func make_noise(rd: RenderingDevice) -> RID:
	var rng := RandomNumberGenerator.new()
	rng.seed = 13579
	var pixels := PackedByteArray()
	pixels.resize(128 * 128 * 4)
	for i in 16384: pixels.encode_u32(i * 4, rng.randi())
	var fmt := RDTextureFormat.new()
	fmt.width = 128
	fmt.height = 128
	fmt.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	return rd.texture_create(fmt, RDTextureView.new(), [pixels])

# Resolve before the ZIP closes; only upload on the render thread.
func geometry(archive: ZIPReader, family: String, name: String, kind: String) -> Array:
	var slot := resolve(archive,family,name,kind)
	if assets.has(slot): return assets[slot]
	return []

static func upload(rd: RenderingDevice, asset: Array) -> Array:
	var state := RDSamplerState.new()
	state.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
	state.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
	state.repeat_w = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
	state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	var texture := make_noise(rd) if asset.is_empty() else rd.texture_create(asset[0],RDTextureView.new(),[asset[1]])
	return [rd.sampler_create(state),texture]
