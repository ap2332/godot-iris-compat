extends RefCounted
## Main thread only. One palette per skeleton/skin pair. Weights follow the
## expanded triangle order. Do not retain nodes across scene changes.
var rigs := {}
var weights := PackedFloat32Array()
var size := 0
var error := ""

func append(obj: GeometryInstance3D, arrays: Array, count: int) -> Vector2i:
	var rigid := Vector2i.ZERO
	if not obj is MeshInstance3D or not obj.get_meta("iris_skin",false): return rigid
	var bones = arrays[Mesh.ARRAY_BONES]
	if bones == null or bones.is_empty(): return rigid
	var skin: Skin = obj.skin
	var rig := obj.get_node_or_null(obj.skeleton) as Skeleton3D
	if not skin or not rig or not skin.get_bind_count():
		error = "Expected an explicit Skin and Skeleton3D"
		return rigid
	var pair := [rig.get_instance_id(),skin.get_instance_id()]
	if not rigs.has(pair):
		var ids := PackedInt32Array()
		for j in skin.get_bind_count():
			var label := skin.get_bind_name(j)
			var id := rig.find_bone(label) if label != &"" else skin.get_bind_bone(j)
			if id < 0 or id >= rig.get_bone_count():
				error = "Invalid bone binding"
				return rigid
			ids.append(id)
		rigs[pair] = {"node":weakref(rig),"skin":skin,"ids":ids,"base":size}
		size += ids.size()
	var stride: int = bones.size()/arrays[Mesh.ARRAY_VERTEX].size()
	var values = arrays[Mesh.ARRAY_WEIGHTS]
	if stride not in [4,8] or values == null or values.size() != bones.size():
		error = "Expected four or eight influences per vertex"
		return rigid
	var indices = arrays[Mesh.ARRAY_INDEX]
	var base: int = rigs[pair].base
	var first := weights.size()/2
	weights.resize(weights.size()+count*stride*2)
	for j in count:
		var idx: int = indices[j] if indices != null and not indices.is_empty() else j
		for k in stride:
			var src := idx*stride+k
			var dst := 2*(first+j*stride+k)
			if bones[src] < 0 or bones[src] >= skin.get_bind_count() or not is_finite(values[src]):
				error = "Invalid vertex influence"
				return rigid
			weights[dst] = base+bones[src]
			weights[dst+1] = values[src]
	return Vector2i(first,stride)

func pose() -> PackedByteArray:
	var data := PackedFloat32Array()
	data.resize(maxi(1,size)*16)
	for group in rigs.values():
		var rig: Skeleton3D = group.node.get_ref()
		if not rig: continue # Instance stream skips removed nodes.
		var skin: Skin = group.skin
		if skin.get_bind_count() != group.ids.size(): return PackedByteArray()
		for j in group.ids.size():
			var id: int = group.ids[j]
			if id >= rig.get_bone_count(): return PackedByteArray()
			var t := rig.get_bone_global_pose(id)*skin.get_bind_pose(j)
			if not t.is_finite(): return PackedByteArray()
			var offset: int = (group.base+j)*16
			for axis in [t.basis.x,t.basis.y,t.basis.z,t.origin]:
				data[offset]=axis.x; data[offset+1]=axis.y; data[offset+2]=axis.z
				offset += 4
			data[offset-1]=1.0
	return data.to_byte_array()

const GLSL := """
layout(std430,set=0,binding=4) readonly buffer IrisWeights { vec2 irisWeights[]; };
layout(std430,set=0,binding=5) readonly buffer IrisPalette { mat4 irisBones[]; };
mat4 irisPose;
mat4 irisDeform(ivec2 paramsXY){
 int n=int(paramsXY.y);
 if(n==0) return mat4(1.);
 int start=int(paramsXY.x)+gl_VertexIndex*n;
 mat4 pose=mat4(0.);
 float sum=0.;
 for(int k=0;k<n;++k){
  vec2 w=irisWeights[start+k];
  pose+=irisBones[int(w.x)]*w.y;
  sum+=w.y;
 }
 return sum>0. ? pose/sum : mat4(1.);
}
"""
