extends Node
## Optional host-side unlit baseline. Attach below a 3D scene root, not a viewport.
## Never edit shared meshes, imported materials, or particle simulation resources.
var materials := {}
var stats := {"lights":0,"surfaces":0,"custom":0,"skinned":0,"particles":0}

func _ready() -> void:
	get_tree().node_added.connect(_added)
	for obj in get_parent().find_children("*", "Node3D", true, false):
		_apply(obj)

func _added(obj: Node) -> void:
	if obj is Node3D and get_parent().is_ancestor_of(obj):
		if obj is Light3D: obj.light_cull_mask = 0
		_apply.call_deferred(obj)

func _material(source: Material) -> Material:
	if source is ShaderMaterial or (source and not source is BaseMaterial3D):
		stats.custom += 1
		return source
	stats.surfaces += 1
	if materials.has(source): return materials[source]
	var mat: BaseMaterial3D = source.duplicate() if source else StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.emission_enabled = false
	mat.next_pass = null
	materials[source] = mat
	return mat

func _apply(obj: Node) -> void:
	if not is_instance_valid(obj) or not get_parent().is_ancestor_of(obj): return
	if obj is Light3D:
		stats.lights += 1
		obj.light_cull_mask = 0
		obj.shadow_enabled = false
		obj.hide()
	elif obj is ReflectionProbe or obj is VoxelGI or obj is LightmapGI:
		obj.hide()
	elif obj is GeometryInstance3D:
		obj.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		if obj is GPUParticles3D or obj is CPUParticles3D:
			stats.particles += 1
			# Keep the emission, blend mode and alpha ramp of effect sprites.
			if obj.material_override is BaseMaterial3D:
				var particle := obj.material_override.duplicate() as BaseMaterial3D
				particle.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				obj.material_override = particle
			return
		if obj.material_override:
			obj.material_override = _material(obj.material_override)
		elif obj is MeshInstance3D and obj.mesh:
			if obj.get_node_or_null(obj.skeleton) is Skeleton3D: stats.skinned += 1
			for i in obj.mesh.get_surface_count():
				var src: Material = obj.get_active_material(i)
				var mat := _material(src)
				if mat != src: obj.set_surface_override_material(i,mat)
