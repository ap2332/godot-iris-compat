extends CompositorEffect
## Optional companion for depthtex1 and depthtex2 (Godot has no hand pass).
var owner_ref: WeakRef

func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT
	needs_normal_roughness = true
	access_resolved_color = true
	access_resolved_depth = true

func _render_callback(kind: int, data: RenderData) -> void:
	if kind != effect_callback_type or owner_ref == null: return
	var owner = owner_ref.get_ref()
	if owner and owner.enabled: owner.before_transparency(data)
