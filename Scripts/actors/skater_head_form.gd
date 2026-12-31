class_name SkaterHeadForm
extends RefCounted

# The shape of a skater's head: a closed grid of facets round the head's axis,
# head-local (the head's centre at the origin, face toward −Z). The back and the
# crown are the head ball everything under a helmet was fitted to; from the
# temples forward and the brow down it is a sculpted face, whose cross-section at
# each height is a superellipse with the brow, sockets, cheekbones, lips and chin
# laid over it. The nose is SkaterFaceMesh's.
#
# Every column of the grid is at one azimuth and every row at one height, so
# whatever is laid over the head (SkaterFaceMesh's eyes and lips, SkaterHairMesh's
# shells) can put its own grid lines on the creases, and `surface` gives the
# point of the facet itself rather than of the curve it samples.
#
# The face gear rides 0.157 m (cage) from the helmet's centre, HEAD_FORWARD_M
# behind this origin, so nothing on it may stand further out than that; the nose
# gets its length from the face behind it being set back.

const _Shape = FaceStyleRegistry.Shape

# The widest of every shape: what the scalp is fitted to,
# so one shell a hair style does for every head.
const ENVELOPE: int = -1

# Column azimuths off dead front (degrees), mirrored. Broad enough that a cheek
# or a jaw is a few planes; the last ones are the head ball's own.
const _COLUMNS_DEG: Array[float] = [
	0.0, 13.0, 26.0, 39.0, 53.0, 67.0, 84.0, 108.0, 144.0, 180.0]
# The face's cross-section by height, crown down: (height, depth to the front,
# half width, squareness). Above the first row it is the ball alone.
const _PROFILE: Array[Vector4] = [
	Vector4(0.0417, 0.1265, 0.1284, 2.0),
	Vector4(0.027, 0.1215, 0.1275, 2.2),
	Vector4(0.010, 0.1180, 0.1262, 2.3),
	Vector4(-0.006, 0.1180, 0.1250, 2.3),
	Vector4(-0.022, 0.1195, 0.1220, 2.3),
	Vector4(-0.040, 0.1190, 0.1150, 2.3),
	Vector4(-0.057, 0.1205, 0.1060, 2.3),
	Vector4(-0.074, 0.1155, 0.0950, 2.2),
	Vector4(-0.092, 0.1185, 0.0810, 2.1),
	Vector4(-0.109, 0.1080, 0.0660, 2.0),
	Vector4(-0.120, 0.0860, 0.0520, 2.0),
]
# Rows above the face: the ball's own ring and one between it and the brow.
const _CROWN_ROWS: Array[float] = [0.135, 0.1092, 0.075, 0.055]
# Below the mouth, where a long or a short chin starts to differ.
const _CHIN_FROM_Y: float = -0.067
# The underside closes to the axis here.
const _BASE_Y: float = -0.125
# Behind the temple the face's section gives way to the ball's (degrees off front).
const _BALL_BLEND_DEG := Vector2(60.0, 108.0)
# A shape differs from the stock head by nothing above the first height and by
# all of it below the second.
const _SHAPE_BLEND_Y := Vector2(-0.016, -0.064)
# Per Shape: (width, depth, added squareness, how far the chin is let down as a
# share of its drop below the mouth).
const _SHAPES: Array[Vector4] = [
	Vector4(1.0, 1.0, 0.0, 0.0),
	Vector4(1.09, 1.0, 0.9, 0.0),
	Vector4(1.07, 0.975, 0.0, -0.10),
	Vector4(0.94, 1.0, 0.0, 0.22),
	Vector4(0.86, 1.01, -0.15, 0.05),
	Vector4(1.17, 1.0, 0.35, 0.0),
]
# How far the cheekbones stand out, per Shape (m).
const _CHEEKBONES: Array[float] = [0.003, 0.004, 0.001, 0.003, 0.006, 0.002]

# The eye sockets: centre, spread and depth (m).
const EYE_CENTRE := Vector2(0.038, 0.009)
const _SOCKET_SPREAD := Vector2(0.020, 0.013)
const _SOCKET_DEPTH: float = 0.0075

# A cell's own normal against each neighbour's one.
const _OWN_NORMAL_SHARE: float = 1.6

static var _cache: Dictionary[int, SkaterHeadForm] = {}

# Column azimuths from dead back (θ = 0 is +Z, toward +X, as the helmet's are),
# ascending, the first repeated a turn later.
var thetas := PackedFloat32Array()
# Row heights, crown down.
var rows := PackedFloat32Array()
var _verts := PackedVector3Array()
var _normals := PackedVector3Array()


static func of(shape: int) -> SkaterHeadForm:
	if not _cache.has(shape):
		var form := SkaterHeadForm.new()
		form._build(shape)
		_cache[shape] = form
	return _cache[shape]


func column_count() -> int:
	return thetas.size() - 1


func vertex(column: int, row: int) -> Vector3:
	return _verts[row * thetas.size() + column]


# (column, fraction across it) of an azimuth. The fraction runs along the
# facet's chord, by the law of sines on the triangle it makes with the axis.
func locate(theta: float) -> Vector2:
	var t: float = fposmod(theta, TAU)
	var k: int = clampi(thetas.bsearch(t, false) - 1, 0, column_count() - 1)
	var step: float = thetas[k + 1] - thetas[k]
	var a: float = sin(clampf(t - thetas[k], 0.0, step))
	return Vector2(k, a / (a + sin(clampf(step - (t - thetas[k]), 0.0, step))))


# Row and fraction down it of a height.
func locate_row(y: float) -> Vector2:
	var j: int = 0
	while j < rows.size() - 2 and rows[j + 1] > y:
		j += 1
	return Vector2(j, clampf((rows[j] - y) / (rows[j] - rows[j + 1]), 0.0, 1.0))


# The point of the head's own facet at a column sample and a height.
func surface(at: Vector2, y: float) -> Vector3:
	var row: Vector2 = locate_row(y)
	return cell_point(int(at.x), int(row.x), at.y, row.y)


# The point in one cell at fraction u across and v down, on whichever of its two
# triangles is there.
func cell_point(column: int, row: int, u: float, v: float) -> Vector3:
	var a: Vector3 = vertex(column, row)
	var b: Vector3 = vertex(column + 1, row)
	var c: Vector3 = vertex(column + 1, row + 1)
	var d: Vector3 = vertex(column, row + 1)
	if splits_ac(column, row):
		return a + (b - a) * u + (c - b) * v if u >= v else a + (d - a) * v + (c - d) * u
	return a + (b - a) * u + (d - a) * v if u + v <= 1.0 \
			else c + (d - c) * (1.0 - u) + (b - c) * (1.0 - v)


# Whether a cell is split from its top-left corner to its bottom-right: along
# whichever diagonal stands further out, so no crease folds in.
func splits_ac(column: int, row: int) -> bool:
	var ac: Vector3 = vertex(column, row) + vertex(column + 1, row + 1)
	var bd: Vector3 = vertex(column + 1, row) + vertex(column, row + 1)
	return Vector2(ac.x, ac.z).length_squared() >= Vector2(bd.x, bd.z).length_squared()


# The one normal a cell is lit by, outward: its own eased toward its
# neighbours', or a face this finely cut reads as a quilt.
func cell_normal(column: int, row: int) -> Vector3:
	return _normals[row * column_count() + column]


func _eased_normal(column: int, row: int) -> Vector3:
	var sum: Vector3 = _flat_normal(column, row) * _OWN_NORMAL_SHARE
	for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		sum += _flat_normal(posmod(column + step.x, column_count()),
				clampi(row + step.y, 0, rows.size() - 2))
	return sum.normalized()


func _flat_normal(column: int, row: int) -> Vector3:
	var n: Vector3 = (vertex(column + 1, row + 1) - vertex(column, row)).cross(
			vertex(column, row + 1) - vertex(column + 1, row))
	var out: Vector3 = vertex(column, row) + vertex(column + 1, row) \
			+ vertex(column, row + 1) + vertex(column + 1, row + 1)
	n = n.normalized()
	return n if n.dot(out) >= 0.0 else -n


# The azimuth at which the face at height y is `x` off its middle.
func theta_for_x(x: float, y: float) -> float:
	var lo: float = PI - 1.3
	var hi: float = PI + 1.3
	for _i: int in 20:
		var mid: float = (lo + hi) * 0.5
		if surface(locate(mid), y).x < x:
			hi = mid
		else:
			lo = mid
	return (lo + hi) * 0.5


# The head ball's radius at height y, linear between its rings as its facets are.
static func ball_radius(y: float) -> float:
	var r: float = SkaterMeshBuilder.HEAD_RADIUS
	var lat: int = SkaterMeshBuilder.HEAD_LAT
	var yc: float = clampf(y, -r, r)
	for j: int in lat:
		var y0: float = r * cos(PI * float(j) / float(lat))
		var y1: float = r * cos(PI * float(j + 1) / float(lat))
		if yc >= y1:
			return lerpf(r * sin(PI * float(j) / float(lat)),
					r * sin(PI * float(j + 1) / float(lat)), (y0 - yc) / (y0 - y1))
	return 0.0


func _build(shape: int) -> void:
	for i: int in range(_COLUMNS_DEG.size() - 1, -1, -1):
		thetas.append(PI - deg_to_rad(_COLUMNS_DEG[i]))
	for i: int in range(1, _COLUMNS_DEG.size()):
		thetas.append(PI + deg_to_rad(_COLUMNS_DEG[i]))
	var drop: float = 0.0 if shape == ENVELOPE else _SHAPES[shape].w
	rows.append_array(_CROWN_ROWS)
	for p: Vector4 in _PROFILE:
		rows.append(_let_down(p.x, drop))
	rows.append(_let_down(_BASE_Y, drop))
	for j: int in rows.size():
		for theta: float in thetas:
			var off: float = theta - PI
			var r: float = 0.0
			if j < _CROWN_ROWS.size():
				r = ball_radius(rows[j])
			elif j < rows.size() - 1:
				r = _face_reach(shape, j - _CROWN_ROWS.size(), off)
			_verts.append(Vector3(sin(theta) * r, rows[j], cos(theta) * r))
	for j: int in rows.size() - 1:
		for column: int in column_count():
			_normals.append(_eased_normal(column, j))


# A height below the mouth, moved with the chin.
static func _let_down(y: float, drop: float) -> float:
	return y if y >= _CHIN_FROM_Y else _CHIN_FROM_Y + (y - _CHIN_FROM_Y) * (1.0 + drop)


# How far out the face is on profile row `i`, `off` radians from dead front
# (positive toward −X).
static func _face_reach(shape: int, i: int, off: float) -> float:
	if shape == ENVELOPE:
		var widest: float = 0.0
		for s: int in _SHAPES.size():
			widest = maxf(widest, _face_reach(s, i, off))
		return widest
	var p: Vector4 = _PROFILE[i]
	var deg: float = rad_to_deg(absf(off))
	var ball: float = smoothstep(_BALL_BLEND_DEG.x, _BALL_BLEND_DEG.y, deg)
	# Behind the ears the superellipse runs off to infinity.
	if ball >= 1.0:
		return ball_radius(p.x)
	var own: Vector4 = _SHAPES[shape]
	var w: float = smoothstep(_SHAPE_BLEND_Y.x, _SHAPE_BLEND_Y.y, p.x)
	var n: float = p.w + own.z * w
	var across: float = absf(sin(off)) / (p.z * lerpf(1.0, own.x, w))
	var ahead: float = maxf(cos(off), 0.0) / (p.y * lerpf(1.0, own.y, w))
	var reach: float = pow(pow(across, n) + pow(ahead, n), -1.0 / n)
	reach += _CHEEKBONES[shape] * _bump((deg - 42.0) / 15.0, (p.x + 0.012) / 0.014)
	reach -= _SOCKET_DEPTH * _bump((absf(sin(off)) * reach - EYE_CENTRE.x) / _SOCKET_SPREAD.x,
			(p.x - EYE_CENTRE.y) / _SOCKET_SPREAD.y)
	return lerpf(reach, ball_radius(p.x), ball)


static func _bump(a: float, b: float) -> float:
	return exp(-(a * a + b * b))
