extends RefCounted
## Static unit cells. Supply opaque cells and emissions in grid-local coordinates.
var bounds: AABB
var sources := {}
var opaque := {}
var block := {}
var sky := {}
const SIDES := [Vector3i.UP, Vector3i.DOWN, Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK]

func bake(size: Vector3i, solid: Dictionary, emitters: Dictionary) -> bool:
	if size[size.min_axis_index()] <= 0 or size[size.max_axis_index()] > 512 or size.x*size.y*size.z > 262144: return false
	bounds = AABB(Vector3.ZERO, Vector3(size)-Vector3.ONE*.5)
	block.clear()
	opaque = solid.duplicate()
	sources.clear()
	sky.clear()
	for pos in emitters:
		if bounds.has_point(Vector3(pos)):
			block[pos] = clampi(emitters[pos],0,15)
			sources[pos] = block[pos]
	for z in size.z:
		for x in size.x:
			for y in range(size.y-1,-1,-1):
				var p := Vector3i(x,y,z)
				if solid.has(p): break
				sky[p] = 15
	_spread(block,solid)
	_spread(sky,solid)
	return true

func _spread(field: Dictionary, solid: Dictionary):
	var queue := field.keys()
	var cursor := 0
	while cursor < queue.size():
		var p: Vector3i = queue[cursor]
		cursor += 1
		var level: int = field[p]-1
		if level <= 0: continue
		for offset in SIDES:
			var n: Vector3i = p+offset
			if field.get(n,0) >= level or solid.has(n) or not bounds.has_point(Vector3(n)): continue
			field[n] = level
			queue.append(n)

func uv(p: Vector3i) -> Vector2:
	return (Vector2(block.get(p,0),sky.get(p,0))+Vector2(.5,.5))/16.

# Relax only cells reached by a changed contribution. Opacity and sky stay fixed.
func update_emitters(changes: Dictionary) -> bool:
	for p in changes:
		if not p is Vector3i or not bounds.has_point(Vector3(p)) or not changes[p] is int: return false
	var dirty := {}
	for p in changes:
		var value := clampi(changes[p],0,15)
		if value: sources[p] = value
		else: sources.erase(p)
		dirty[p] = true
	while not dirty.is_empty():
		var wave := dirty.keys()
		dirty.clear()
		for p in wave:
			var level: int = sources.get(p,0)
			if not opaque.has(p):
				for offset in SIDES: level = maxi(level,block.get(p+offset,0)-1)
			if block.get(p,0) == level: continue
			if level: block[p] = level
			else: block.erase(p)
			for offset in SIDES:
				var n: Vector3i = p+offset
				if bounds.has_point(Vector3(n)) and not opaque.has(n): dirty[n] = true
	return true
