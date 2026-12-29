class_name BodyAmbientOcclusion
extends RefCounted

# Bakes a body's ambient occlusion into its vertex colours' alpha, which the
# body's shader multiplies into the albedo (body_zones.gdshaderinc): how much of
# the sky each vertex sees past the body round it, measured once in the bind
# pose. Only occlusion that holds in every pose is taken: the reach is short,
# and an arm and the rest of the body, which move across each other, never
# shade one another.

# A surface further off than this shades nothing: the gap under a hem or a
# brim, not the leg beside this one.
const REACH_M: float = 0.12
# Rays start this far off the surface, clear of the faces round the vertex.
const _BIAS_M: float = 0.004
# The darkest a wholly shut-in vertex is drawn.
const FLOOR: float = 0.35
const _RINGS: int = 3
const _RAYS_A_RING: int = 8
const _WELD_PER_M: float = 10000.0
const _NATIVE: StringName = &"NativeBodyAO"


# Writes the occlusion of `arrays` (one triangle surface, bind space) into its
# colours' alpha, 1 where the vertex is open; `in_arm` says whether a zone
# (UV2.x) is an arm's, and `unshaded` whether it is left open whatever covers it.
static func bake(arrays: Array, in_arm: Callable, unshaded: Callable,
		use_native: bool = true) -> void:
	if use_native and ClassDB.class_exists(_NATIVE):
		_bake_native(arrays, in_arm, unshaded)
		return
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var zones: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var arm := PackedByteArray()
	arm.resize(verts.size())
	for i: int in verts.size():
		arm[i] = 1 if in_arm.call(int(round(zones[i].x))) else 0
	var faces: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
	for t: int in range(0, indices.size(), 3):
		var group: PackedVector3Array = faces[arm[indices[t]]]
		for c: int in 3:
			group.append(verts[indices[t + c]])
		faces[arm[indices[t]]] = group
	# Corners at one place share one value, read off their faces' mean facing,
	# so the shade runs unbroken across the faces that meet there.
	var welded: Dictionary = {}
	var keys: Array[Vector4i] = []
	for i: int in verts.size():
		var p: Vector3 = verts[i] * _WELD_PER_M
		var key := Vector4i(roundi(p.x), roundi(p.y), roundi(p.z), arm[i])
		keys.append(key)
		welded[key] = (welded.get(key, Vector3.ZERO) as Vector3) + normals[i]
	var occluders: Array[TriangleMesh] = []
	for group: PackedVector3Array in faces:
		var tm := TriangleMesh.new()
		if not group.is_empty():
			tm.create_from_faces(group)
		occluders.append(tm)
	var shade: Dictionary = {}
	for i: int in verts.size():
		var key: Vector4i = keys[i]
		if unshaded.call(int(round(zones[i].x))):
			colors[i].a = 1.0
			continue
		if not shade.has(key):
			var facing: Vector3 = (welded[key] as Vector3).normalized()
			if facing == Vector3.ZERO:
				facing = normals[i]
			shade[key] = _open(occluders[arm[i]], faces[arm[i]].is_empty(), verts[i], facing)
		colors[i].a = shade[key]
	arrays[Mesh.ARRAY_COLOR] = colors


# The bake above in NativeBodyAO (native/README.md), which the code above is
# the reference for; the two Callables are asked once a zone.
static func _bake_native(arrays: Array, in_arm: Callable, unshaded: Callable) -> void:
	var zones: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var zone_count: int = 0
	for zone: Vector2 in zones:
		zone_count = maxi(zone_count, int(round(zone.x)) + 1)
	var arm_zone := PackedByteArray()
	var unshaded_zone := PackedByteArray()
	for zone: int in zone_count:
		arm_zone.append(1 if in_arm.call(zone) else 0)
		unshaded_zone.append(1 if unshaded.call(zone) else 0)
	var kernel: RefCounted = ClassDB.instantiate(_NATIVE)
	arrays[Mesh.ARRAY_COLOR] = kernel.call(&"bake", arrays[Mesh.ARRAY_COLOR],
			arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_NORMAL], zones, arrays[Mesh.ARRAY_INDEX],
			arm_zone, unshaded_zone, _WELD_PER_M, REACH_M, _BIAS_M, FLOOR, _RINGS, _RAYS_A_RING)


# How open the point `p` facing `n` is, FLOOR..1: cosine-spread rays over its
# hemisphere, each shaded by how near it is stopped.
static func _open(occluder: TriangleMesh, empty: bool, p: Vector3, n: Vector3) -> float:
	if empty:
		return 1.0
	var across: Vector3 = n.cross(Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).normalized()
	var along: Vector3 = n.cross(across)
	var from: Vector3 = p + n * _BIAS_M
	var shut: float = 0.0
	for ring: int in _RINGS:
		# Equal shares of a cosine-weighted hemisphere.
		var sin_tilt: float = sqrt((float(ring) + 0.5) / float(_RINGS))
		var cos_tilt: float = sqrt(1.0 - sin_tilt * sin_tilt)
		for k: int in _RAYS_A_RING:
			var turn: float = TAU * (float(k) + 0.5 * float(ring)) / float(_RAYS_A_RING)
			var dir: Vector3 = n * cos_tilt + (across * cos(turn) + along * sin(turn)) * sin_tilt
			var hit: Dictionary = occluder.intersect_segment(from, from + dir * REACH_M)
			if not hit.is_empty():
				shut += 1.0 - from.distance_to(hit["position"] as Vector3) / REACH_M
	return lerpf(1.0, FLOOR, shut / float(_RINGS * _RAYS_A_RING))
