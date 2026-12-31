class_name SkaterHairRopes
extends RefCounted

# Hair that hangs in ropes from under the helmet: a ponytail, a pair of braids, a
# head of locs. Added to the scalp shell they grow from (SkaterHairMesh), in the
# helmet's frame.

# A rope through these helmet-local points, (point, radius), its start inside the
# hair at the nape: it comes out below the helmet's back rim.
const _TAIL: Array[Vector4] = [
	Vector4(0.0, -0.126, 0.050, 0.009), Vector4(0.0, -0.128, 0.110, 0.010),
	Vector4(0.0, -0.146, 0.138, 0.020), Vector4(0.0, -0.178, 0.148, 0.020),
	Vector4(0.0, -0.215, 0.142, 0.012), Vector4(0.0, -0.240, 0.136, 0.003)]
# One braid, on the +x side: strands bulge between the ties.
const _BRAID: Array[Vector4] = [
	Vector4(0.094, -0.070, 0.062, 0.008), Vector4(0.100, -0.096, 0.064, 0.013),
	Vector4(0.103, -0.110, 0.066, 0.008), Vector4(0.106, -0.124, 0.068, 0.013),
	Vector4(0.108, -0.138, 0.070, 0.008), Vector4(0.110, -0.152, 0.072, 0.012),
	Vector4(0.111, -0.166, 0.074, 0.007), Vector4(0.111, -0.180, 0.075, 0.010),
	Vector4(0.110, -0.196, 0.075, 0.003)]
# Locs hang round the back from ear to ear: how many, the arc (degrees off dead
# back, short of the face gear), their radius and how far down they reach, the odd ones shorter.
const _LOC_COUNT: int = 13
const _LOC_ARC_DEG: float = 94.0
const _LOC_RADIUS_M: float = 0.0095
const _LOC_ENDS_Y := Vector2(-0.172, -0.150)
const _ROPE_SIDES: int = 6


static func add_tail(st: SurfaceTool) -> void:
	_add_rope(st, _TAIL)


static func add_braids(st: SurfaceTool) -> void:
	for side: float in [1.0, -1.0]:
		var braid: Array[Vector4] = []
		for p: Vector4 in _BRAID:
			braid.append(Vector4(p.x * side, p.y, p.z, p.w))
		_add_rope(st, braid)


# A faceted rope through (point, radius) stations, closed at its lower end.
static func _add_rope(st: SurfaceTool, stations: Array[Vector4]) -> void:
	var rings: Array[PackedVector3Array] = []
	for i: int in stations.size():
		var at := _station(stations[i])
		var along: Vector3 = (_station(stations[mini(i + 1, stations.size() - 1)])
				- _station(stations[maxi(i - 1, 0)])).normalized()
		var across: Vector3 = along.cross(Vector3.FORWARD).normalized()
		var over: Vector3 = across.cross(along)
		var ring := PackedVector3Array()
		for k: int in _ROPE_SIDES:
			var a: float = TAU * float(k) / float(_ROPE_SIDES)
			ring.append(at + (across * cos(a) + over * sin(a)) * stations[i].w)
		rings.append(ring)
	for i: int in rings.size() - 1:
		var middle: Vector3 = (_station(stations[i]) + _station(stations[i + 1])) * 0.5
		for k: int in _ROPE_SIDES:
			var next: int = (k + 1) % _ROPE_SIDES
			SkaterHairMesh.add_quad(st, rings[i][k], rings[i][next], rings[i + 1][next],
					rings[i + 1][k], middle)
	var end: PackedVector3Array = rings[rings.size() - 1]
	for k: int in range(1, _ROPE_SIDES - 1):
		SkaterHairMesh.add_tri(st, end[0], end[k], end[k + 1], Vector3.DOWN)


static func _station(p: Vector4) -> Vector3:
	return Vector3(p.x, p.y, p.z)


# Each rope comes out from under the helmet's rim and hangs clear of the neck.
static func add_locs(st: SurfaceTool) -> void:
	var form: SkaterHeadForm = SkaterHeadForm.of(SkaterHeadForm.ENVELOPE)
	for i: int in _LOC_COUNT:
		var theta: float = deg_to_rad(lerpf(-_LOC_ARC_DEG, _LOC_ARC_DEG,
				float(i) / float(_LOC_COUNT - 1)))
		var top_y: float = SkaterMeshBuilder.helmet_rim_y(theta) - 0.004
		var root: Vector3 = SkaterHairMesh.shell_point(form, form.locate(theta), top_y,
				_LOC_RADIUS_M * 0.4)
		var out := Vector3(sin(theta), 0.0, cos(theta))
		var end_y: float = _LOC_ENDS_Y.x if i % 2 == 0 else _LOC_ENDS_Y.y
		var rope: Array[Vector4] = []
		for s: Vector3 in [Vector3(0.0, 0.0, 0.8), Vector3(0.18, 0.006, 1.0),
				Vector3(0.6, 0.007, 1.0), Vector3(0.92, 0.004, 0.85), Vector3(1.0, 0.003, 0.3)]:
			var p: Vector3 = root + out * s.y
			rope.append(Vector4(p.x, lerpf(top_y, end_y, s.x), p.z, _LOC_RADIUS_M * s.z))
		_add_rope(st, rope)
