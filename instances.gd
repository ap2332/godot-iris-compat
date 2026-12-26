extends RefCounted

# Main thread only. Compact non-singular transforms within each fixed allocation.
var moving := []
var capacity := 0
var frozen_count := 0
var base := 0
var space := Transform3D.IDENTITY

# Sort the frozen prefix before assigning model indices and draw batches.
static func frozen(obj: Node) -> bool:
	return obj.get_meta("iris_static",false)

func prepare(groups: Array, total: int, transform := Transform3D.IDENTITY) -> Array:
	space = transform
	base = 0
	frozen_count = 0
	for g in groups:
		var obj: Node = g[0].get_ref()
		if not obj or not frozen(obj): break
		base += g[2]
		frozen_count += 1
	moving = groups.slice(frozen_count)
	capacity = total-base
	return _pack(groups,total)

func delta() -> Array:
	return _pack(moving,capacity)

func apply(rd: RenderingDevice, buffer: RID, counts: PackedInt32Array, packet: Array) -> bool:
	if not packet[0].is_empty() and rd.buffer_update(buffer,80*base,packet[0].size(),packet[0]) != OK: return false
	for i in packet[1].size(): counts[frozen_count+i] = packet[1][i]
	return true

func _pack(groups: Array, total: int) -> Array:
	var data := PackedFloat32Array()
	data.resize(total*20)
	var visible := PackedInt32Array()
	var offset := 0
	for group in groups:
		var obj: GeometryInstance3D = group[0].get_ref()
		var mm: MultiMesh = group[1]
		var limit: int = group[2]
		var written := 0
		if obj and obj.is_inside_tree() and obj.is_visible_in_tree():
			var parent := space * obj.global_transform
			var n := limit
			if mm:
				if obj.multimesh != mm or mm.instance_count > limit or mm.transform_format != MultiMesh.TRANSFORM_3D: return []
				n = mm.instance_count if mm.visible_instance_count < 0 else mm.visible_instance_count
			for i in n:
				var t := parent * mm.get_instance_transform(i) if mm else parent
				if not t.is_finite() or t.basis.determinant() == 0.: continue
				var tint := mm.get_instance_color(i) if mm and mm.use_colors else Color.WHITE
				var b := (offset+written)*20
				for axis in [t.basis.x,t.basis.y,t.basis.z,t.origin]:
					data[b]=axis.x; data[b+1]=axis.y; data[b+2]=axis.z
					b += 4
				data[b-1]=1.
				data[b]=tint.r; data[b+1]=tint.g; data[b+2]=tint.b; data[b+3]=tint.a
				written += 1
		visible.append(written)
		offset += limit
	return [data.to_byte_array(),visible]
