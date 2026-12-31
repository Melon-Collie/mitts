class_name SkaterHelmetForm
extends RefCounted

# The helmet a player wears, one shell per GearModelRegistry HELMET_* model, in
# the helmet's frame (the face looks down −Z). It is laid over the plain shell
# (SkaterMeshBuilder.helmet_shell_triangles) that the head and the hair are
# fitted inside, and never cuts into it, so any hair goes under any model.
#
# A grid of flat panels: columns run down the wall from the cap to the rim, and
# each column on the front half is joined over the cap to its opposite on the
# back half, so the panels on top run front to back as a real shell's do. A panel
# stands proud of its neighbour where two columns a few degrees apart carry
# different raises, the riser between them being a panel of its own.

# The wall's rows: these heights, then the rest of the way down to the rim.
const _ROW_Y: Array[float] = [0.150, 0.118, 0.074]
const _LOWER_ROWS: int = 2
# Row −1 is the middle of the cap.
const _CAP_ROW: int = -1
const _RIM_ROW: int = 4
const _CAP_HALF_WIDTH_M: float = 0.12

# Per model, the wall's section by height, crown down: (height, depth to the
# front, half width, depth to the back).
const _SECTIONS: Array[Array] = [
	[Vector4(0.150, 0.086, 0.084, 0.092), Vector4(0.118, 0.136, 0.131, 0.140),
		Vector4(0.074, 0.160, 0.155, 0.164), Vector4(0.010, 0.162, 0.158, 0.170),
		Vector4(-0.040, 0.162, 0.150, 0.164), Vector4(-0.115, 0.150, 0.126, 0.134)],
	[Vector4(0.150, 0.090, 0.080, 0.110), Vector4(0.118, 0.140, 0.126, 0.156),
		Vector4(0.074, 0.158, 0.153, 0.174), Vector4(0.010, 0.159, 0.157, 0.176),
		Vector4(-0.040, 0.162, 0.149, 0.162), Vector4(-0.115, 0.150, 0.124, 0.130)],
	[Vector4(0.150, 0.112, 0.112, 0.110), Vector4(0.118, 0.150, 0.146, 0.152),
		Vector4(0.074, 0.159, 0.155, 0.166), Vector4(0.010, 0.160, 0.158, 0.170),
		Vector4(-0.040, 0.160, 0.156, 0.168), Vector4(-0.115, 0.150, 0.134, 0.142)],
]
# How square each model is seen from above, its front half and its back half (a
# superellipse's exponent), and how far its cap is crowned (m).
const _SQUARENESS: Array[Vector2] = [Vector2(2.2, 2.2), Vector2(2.2, 2.2), Vector2(2.3, 2.9)]
const _CROWN_M: Array[float] = [0.011, 0.013, 0.012]
# Per model, one side's columns from the front: (degrees off dead front, how far
# proud (m)). Column i is joined over the cap to the i-th from the back.
const _COLUMNS: Array[Array] = [
	# A raised strip over the middle, and the front shell lapping the rear one.
	[Vector2(24.0, 0.004), Vector2(27.0, 0.0), Vector2(52.0, 0.0), Vector2(80.0, 0.0),
		Vector2(104.0, 0.0), Vector2(108.0, -0.004), Vector2(125.0, -0.004),
		Vector2(142.0, -0.004), Vector2(158.0, -0.004), Vector2(161.0, 0.004)],
	# A channel down the middle between two raised rails.
	[Vector2(19.0, 0.0), Vector2(23.0, 0.005), Vector2(48.0, 0.005), Vector2(52.0, 0.0),
		Vector2(92.0, 0.0), Vector2(108.0, 0.0), Vector2(134.0, 0.0),
		Vector2(138.0, 0.005), Vector2(158.0, 0.005), Vector2(162.0, 0.0)],
	# Plain panels.
	[Vector2(24.0, 0.0), Vector2(50.0, 0.0), Vector2(78.0, 0.0), Vector2(104.0, 0.0),
		Vector2(108.0, -0.003), Vector2(125.0, -0.003), Vector2(143.0, -0.003),
		Vector2(162.0, -0.003)],
]
# Per model, the vents on one side: corners in (column, row), each vent inside
# one panel.
const _VENTS: Array[Array] = [
	[
		[Vector2(1.25, -0.80), Vector2(1.60, -0.80), Vector2(1.60, -0.15), Vector2(1.25, -0.15)],
		[Vector2(2.30, 0.25), Vector2(2.70, 0.25), Vector2(2.70, 0.80), Vector2(2.30, 0.80)],
		[Vector2(7.35, -0.80), Vector2(7.70, -0.80), Vector2(7.70, -0.15), Vector2(7.35, -0.15)],
		[Vector2(6.25, 1.25), Vector2(6.75, 1.25), Vector2(6.75, 1.75), Vector2(6.25, 1.75)],
	],
	[
		[Vector2(1.20, -0.75), Vector2(1.80, -0.90), Vector2(1.80, -0.10), Vector2(1.20, -0.30)],
		[Vector2(1.20, 0.10), Vector2(1.80, 0.15), Vector2(1.80, 0.85), Vector2(1.45, 0.60)],
		[Vector2(3.15, 0.20), Vector2(3.50, 0.20), Vector2(3.80, 0.85), Vector2(3.40, 0.85)],
		[Vector2(5.20, 0.25), Vector2(5.80, 0.25), Vector2(5.60, 0.85), Vector2(5.10, 0.85)],
		[Vector2(7.20, -0.85), Vector2(7.80, -0.70), Vector2(7.80, -0.15), Vector2(7.20, -0.10)],
		[Vector2(7.20, 0.15), Vector2(7.80, 0.15), Vector2(7.80, 0.85), Vector2(7.20, 0.70)],
	],
	[
		[Vector2(0.30, -0.70), Vector2(0.55, -0.70), Vector2(0.55, -0.45), Vector2(0.30, -0.45)],
		[Vector2(0.30, -0.35), Vector2(0.55, -0.35), Vector2(0.55, -0.10), Vector2(0.30, -0.10)],
		[Vector2(1.25, 0.40), Vector2(1.42, 0.40), Vector2(1.42, 0.68), Vector2(1.25, 0.68)],
		[Vector2(1.58, 0.40), Vector2(1.75, 0.40), Vector2(1.75, 0.68), Vector2(1.58, 0.68)],
		[Vector2(6.45, -0.70), Vector2(6.70, -0.70), Vector2(6.70, -0.45), Vector2(6.45, -0.45)],
		[Vector2(6.45, -0.35), Vector2(6.70, -0.35), Vector2(6.70, -0.10), Vector2(6.45, -0.10)],
	],
]
const _VENT_LIFT_M: float = 0.0010
const _VENT_PATCHES: int = 4
# The underside closes to a point this high inside the shell, out of sight over
# the head.
const _LINER_Y: float = 0.0775

static var _cache: Dictionary[int, ArrayMesh] = {}

var _model: int = 0
var _verts := PackedVector3Array()
var _uvs := PackedVector2Array()


# One surface, laid out for the body's shell zone (SkaterRigidParts): UVs on
# HelmetDecal's paint, the vents and the liner on its trim. A forged model is the
# stock one.
static func shared(model: int) -> ArrayMesh:
	var worn: int = model if GearModelRegistry.is_valid_helmet(model) \
			else GearModelRegistry.HELMET_CLASSIC
	if not _cache.has(worn):
		_cache[worn] = SkaterHelmetForm.new()._build(worn)
	return _cache[worn]


func _build(model: int) -> ArrayMesh:
	_model = model
	var last: int = _columns().size() - 1
	for row: int in range(_CAP_ROW, _RIM_ROW):
		# The front and back panels, then each side's.
		_add_panel(_at(0, row, -1.0), _at(0, row, 1.0), _at(0, row + 1, 1.0),
				_at(0, row + 1, -1.0))
		_add_panel(_at(last, row, 1.0), _at(last, row, -1.0), _at(last, row + 1, -1.0),
				_at(last, row + 1, 1.0))
		for column: int in last:
			_add_panel(_at(column, row, 1.0), _at(column + 1, row, 1.0),
					_at(column + 1, row + 1, 1.0), _at(column, row + 1, 1.0))
			_add_panel(_at(column + 1, row, -1.0), _at(column, row, -1.0),
					_at(column, row + 1, -1.0), _at(column + 1, row + 1, -1.0))
	@warning_ignore("integer_division")
	var panels: int = _verts.size() / 6
	for vent: Array in _VENTS[_model]:
		for side: float in [1.0, -1.0]:
			_add_vent(vent, side)
	_add_liner()
	return _commit(panels)


func _columns() -> Array:
	return _COLUMNS[_model]


# A grid corner on the `side` (+1, −1) half.
func _at(column: int, row: int, side: float) -> Vector3:
	var p: Vector3
	var spec: Vector2 = _columns()[column]
	if row == _CAP_ROW:
		var over: int = _columns().size() - 1 - column
		p = (_wall_point(column, 0) + _wall_point(over, 0)) * 0.5
		p.y += _CROWN_M[_model] * (1.0 - pow(p.x / _CAP_HALF_WIDTH_M, 2.0)) \
				+ (spec.y + (_columns()[over] as Vector2).y) * 0.5
	else:
		p = _wall_point(column, row)
		p += p.normalized() * spec.y
	return Vector3(p.x * side, p.y, p.z)


func _wall_point(column: int, row: int) -> Vector3:
	var off: float = deg_to_rad((_columns()[column] as Vector2).x)
	var y: float
	if row < _ROW_Y.size():
		y = _ROW_Y[row]
	else:
		y = lerpf(_ROW_Y[_ROW_Y.size() - 1], SkaterMeshBuilder.helmet_rim_y(PI - off),
				float(row - _ROW_Y.size() + 1) / _LOWER_ROWS)
	var section: Vector4 = _section(y)
	var ahead: bool = cos(off) > 0.0
	var n: float = _SQUARENESS[_model].x if ahead else _SQUARENESS[_model].y
	var depth: float = section.y if ahead else section.w
	var out: float = pow(pow(absf(sin(off)) / section.z, n) + pow(absf(cos(off)) / depth, n),
			-1.0 / n)
	return Vector3(sin(off) * out, y, -cos(off) * out)


func _section(y: float) -> Vector4:
	var stations: Array = _SECTIONS[_model]
	for i: int in stations.size() - 1:
		var above: Vector4 = stations[i]
		var below: Vector4 = stations[i + 1]
		if y >= below.x:
			return above.lerp(below, clampf((above.x - y) / (above.x - below.x), 0.0, 1.0))
	return stations[stations.size() - 1]


# Corners counter-clockwise as seen from outside, split along the diagonal that stands
# further out.
func _add_panel(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	if (a + c).length() >= (b + d).length():
		_add_tri([a, b, c])
		_add_tri([a, c, d])
	else:
		_add_tri([a, b, d])
		_add_tri([b, c, d])


# A vent is laid on its panel in small patches, as a panel bends at its diagonal.
func _add_vent(corners: Array, side: float) -> void:
	var a: Vector2 = corners[0]
	var b: Vector2 = corners[1]
	var c: Vector2 = corners[2]
	var d: Vector2 = corners[3]
	for i: int in _VENT_PATCHES:
		for j: int in _VENT_PATCHES:
			var on: Array[Vector3] = []
			for step: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var u: float = float(i + step.x) / _VENT_PATCHES
				var v: float = float(j + step.y) / _VENT_PATCHES
				on.append(_on_panel(a.lerp(b, u).lerp(d.lerp(c, u), v), side))
			if side < 0.0:
				on.reverse()
			_add_tri([on[0], on[1], on[2]], true)
			_add_tri([on[0], on[2], on[3]], true)


# The point at (column, row) on whichever of its panel's two triangles is there,
# stood off it by the vents' lift.
func _on_panel(at: Vector2, side: float) -> Vector3:
	var column: int = floori(at.x)
	var row: int = floori(at.y)
	var u: float = at.x - column
	var v: float = at.y - row
	var a: Vector3 = _at(column, row, side)
	var b: Vector3 = _at(column + 1, row, side)
	var c: Vector3 = _at(column + 1, row + 1, side)
	var d: Vector3 = _at(column, row + 1, side)
	var across: Vector3
	var down: Vector3
	var p: Vector3
	if (a + c).length() >= (b + d).length():
		across = b - a if u >= v else c - d
		down = c - b if u >= v else d - a
		p = a + across * u + down * v
	elif u + v <= 1.0:
		across = b - a
		down = d - a
		p = a + across * u + down * v
	else:
		across = c - d
		down = c - b
		p = c - across * (1.0 - u) - down * (1.0 - v)
	return p + across.cross(down).normalized() * side * _VENT_LIFT_M


func _add_liner() -> void:
	var rim: Array[Vector3] = []
	for column: int in _columns().size():
		rim.append(_at(column, _RIM_ROW, 1.0))
	for column: int in range(_columns().size() - 1, -1, -1):
		rim.append(_at(column, _RIM_ROW, -1.0))
	for i: int in rim.size():
		_add_tri([rim[(i + 1) % rim.size()], Vector3(0.0, _LINER_Y, 0.0), rim[i]], true)


# Corners counter-clockwise as seen from outside, laid down clockwise, as Godot's
# front faces are.
func _add_tri(corners: Array[Vector3], trim: bool = false) -> void:
	var first: int = _verts.size()
	for p: Vector3 in [corners[0], corners[2], corners[1]]:
		_verts.append(p)
		_uvs.append(HelmetDecal.TRIM_UV if trim else HelmetDecal.shell_uv(p))
	if not trim:
		HelmetDecal.unwrap_face(_uvs, first)


# `panels`: how many pairs of triangles, from the first, are each lit as one.
func _commit(panels: int) -> ArrayMesh:
	var normals := PackedVector3Array()
	for t: int in range(0, _verts.size(), 3):
		var n: Vector3 = (_verts[t + 2] - _verts[t]).cross(_verts[t + 1] - _verts[t]).normalized()
		normals.append_array([n, n, n])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_CUSTOM0] = ConnectedSkinBuilder.facet_pairs(_verts, normals, panels)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
			ConnectedSkinBuilder.FACET_FORMAT)
	return mesh
