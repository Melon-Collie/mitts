class_name SkaterFaceMesh
extends RefCounted

# One player's head: the SkaterHeadForm of their shape in their skin tone, the
# nose and ears stood on it, the eyes, brows, lips and marks laid on it, and the
# helmet's chin strap round the jaw. A head piece on the HELMET bone
# (SkaterHeadPieces.Piece.HEAD), in the helmet's frame. One surface with every
# colour baked into its vertices, so a face is one draw however many colours are
# in it.
#
# A feature is a polygon in face coordinates (metres: x across, y up, head-local)
# cut along the head's own facets and stood off them by a lift, so it follows
# every crease under it. What covers what is the order of the lifts.
#
# The face gear rides 0.157 m (cage) to 0.158 m (shields) from the helmet centre;
# test_skater_face_mesh.gd holds every face inside it.

const _Eyes = FaceStyleRegistry.Eyes
const _Brows = FaceStyleRegistry.Brows
const _Mouth = FaceStyleRegistry.Mouth
const _Mark = FaceStyleRegistry.Mark
const _Nose = FaceStyleRegistry.Nose

const EYE_WHITE := Color(0.93, 0.92, 0.89)
const _PUPIL := Color(0.05, 0.04, 0.05)
const _TOOTH := Color(0.95, 0.93, 0.86)
const _MOUTH_DARK := Color(0.16, 0.05, 0.06)
const _MOUTHGUARD := Color(0.35, 0.80, 0.90)
const _EYE_BLACK := Color(0.06, 0.06, 0.07)
const _NOSE_STRIP := Color(0.93, 0.90, 0.84)
const _BRUISE := Color(0.32, 0.14, 0.38)
const _FLUSH := Color(0.90, 0.28, 0.26)
const _SCAR := Color(0.80, 0.42, 0.40)
# What a skin tone is multiplied by: the lips, the line between them, the lash
# line, a drooping lid, a freckle and the hollow of the ear.
const _LIP := Color(0.82, 0.58, 0.56)
const _LIP_LINE := Color(0.42, 0.26, 0.26)
const _LASH := Color(0.26, 0.20, 0.19)
const _LID := Color(0.90, 0.86, 0.85)
const _FRECKLE := Color(0.74, 0.62, 0.55)
const _EAR_HOLLOW := Color(0.76, 0.70, 0.68)
# Brows are the hair's colour, a shade darker so pale hair still reads.
const _BROW_SHADE: float = 0.82

# Stand-offs (m), lowest first. A stain in the skin, then paint on it, then what
# is layered inside an eye or a mouth, then what is really raised.
const _STAIN_LIFT: float = 0.0006
const _PAINT_LIFT: float = 0.0011
const _LAYER: float = 0.0004
const _BROW_LIFT: float = 0.0034

# Per Eyes: (half width, height above the middle, below it, how far the outer
# corner is raised).
const _EYE_SHAPES: Array[Vector4] = [
	Vector4(0.0190, 0.0110, 0.0088, 0.0000),
	Vector4(0.0195, 0.0072, 0.0058, 0.0005),
	Vector4(0.0195, 0.0100, 0.0080, 0.0000),
	Vector4(0.0200, 0.0138, 0.0110, 0.0000),
	Vector4(0.0208, 0.0092, 0.0072, 0.0050),
	Vector4(0.0195, 0.0104, 0.0090, -0.0050),
]
# The share of the eye's height an upper lid comes down over, per Eyes.
const _EYE_LIDS: Array[float] = [0.0, 0.0, 0.45, 0.0, 0.0, 0.28]
const _IRIS_M: float = 0.0086
const _PUPIL_M: float = 0.0040
# How far the upper lid rests over the iris.
const _LID_OVER_IRIS_M: float = 0.0014
const _GLINT_M: float = 0.0019
const _LASH_M: float = 0.0025
const _EYE_STEPS: int = 6

# Per Brows: heights of the middle line at the inner end, the arch and the outer
# end, then the inner end's x (m).
const _BROW_LINES: Array[Vector4] = [
	Vector4(0.0305, 0.0330, 0.0290, 0.015),
	Vector4(0.0305, 0.0330, 0.0290, 0.013),
	Vector4(0.0310, 0.0335, 0.0295, 0.016),
	Vector4(0.0290, 0.0375, 0.0275, 0.015),
	Vector4(0.0240, 0.0315, 0.0355, 0.010),
	Vector4(0.0290, 0.0325, 0.0290, 0.000),
]
# Thickness at the inner and outer ends (m).
const _BROW_THICKNESS: Array[Vector2] = [
	Vector2(0.0070, 0.0040), Vector2(0.0110, 0.0070), Vector2(0.0040, 0.0025),
	Vector2(0.0065, 0.0030), Vector2(0.0085, 0.0050), Vector2(0.0085, 0.0045)]
const _BROW_ARCH_X: float = 0.043
const _BROW_END_X: float = 0.064

const _MOUTH_Y: float = -0.058
# Per Mouth: (half width, the +x corner's rise, the −x corner's, how far the lips
# part).
const _MOUTHS: Array[Vector4] = [
	Vector4(0.0210, 0.0000, 0.0000, 0.0),
	Vector4(0.0245, 0.0055, 0.0055, 0.0),
	Vector4(0.0200, -0.0045, -0.0045, 0.0),
	Vector4(0.0220, 0.0065, -0.0005, 0.0),
	Vector4(0.0260, 0.0060, 0.0060, 0.0105),
	Vector4(0.0260, 0.0060, 0.0060, 0.0105),
	Vector4(0.0240, 0.0020, 0.0020, 0.0095),
]
const _UPPER_LIP_M: float = 0.0050
const _LOWER_LIP_M: float = 0.0060
const _LIP_LINE_M: float = 0.0016
const _MOUTH_STEPS: int = 8
# What facial hair leaves bare round a closed mouth and an open one.
const _CLOSED_RECT := Rect2(-0.0225, -0.0655, 0.045, 0.0135)
const _OPEN_RECT := Rect2(-0.0260, -0.0715, 0.052, 0.0235)

# Freckles (x, y) on the +x cheek, mirrored with a little drop.
const _FRECKLES: Array[Vector2] = [
	Vector2(0.020, -0.012), Vector2(0.027, -0.019), Vector2(0.034, -0.011),
	Vector2(0.036, -0.022), Vector2(0.043, -0.016), Vector2(0.050, -0.010),
	Vector2(0.053, -0.021), Vector2(0.045, -0.027)]

# Per Nose: how far the ridge stands off the face at the bridge and at the tip,
# the tip's height, and how wide the wings are against the stock ones (m).
const _NOSES: Array[Vector4] = [
	Vector4(0.0085, 0.0175, -0.0250, 1.00),
	Vector4(0.0045, 0.0150, -0.0200, 0.95),
	Vector4(0.0060, 0.0155, -0.0240, 1.40),
	Vector4(0.0090, 0.0190, -0.0320, 1.00),
	Vector4(0.0150, 0.0175, -0.0300, 1.00),
	Vector4(0.0100, 0.0165, -0.0250, 1.10),
]
# Half the ridge's width at the tip, per Nose (m).
const _NOSE_TIPS: Array[float] = [0.0050, 0.0075, 0.0080, 0.0048, 0.0045, 0.0055]
# A crooked nose's bridge and tip, off the middle (m).
const _CROOKED_LEAN := Vector2(0.0048, -0.0020)
const _NOSE_TOP_Y: float = 0.016
const _NOSE_BRIDGE_Y: float = -0.006
# The strip across the nose: where on the bridge-to-tip stretch, and how far onto
# the cheeks.
const _NOSE_STRIP_AT := Vector2(0.18, 0.72)
const _NOSE_STRIP_X: float = 0.024
# What the underside of a nose is multiplied by.
const _NOSTRIL := Color(0.62, 0.50, 0.48)

# The chin strap down the +x side, mirrored: (degrees off dead front, height),
# from under the shell's rim in front of the ear to under the chin.
const _STRAP: Array[Vector2] = [
	Vector2(79.0, 0.012), Vector2(75.0, -0.020), Vector2(67.0, -0.050),
	Vector2(53.0, -0.078), Vector2(36.0, -0.098), Vector2(18.0, -0.109), Vector2(0.0, -0.112)]
const _STRAP_HALF_M: float = 0.0055
const _STRAP_LIFT: float = 0.006
const _STRAP_COLOR := Color(0.07, 0.07, 0.08)

# An ear's outline round its middle, (toward the back, up, out) from the point of
# the head it stands on (m).
const _EAR_DEG: float = 91.0
const _EAR_Y: float = -0.019
const _EAR: Array[Vector3] = [
	Vector3(-0.010, 0.012, 0.004), Vector3(-0.002, 0.025, 0.010), Vector3(0.011, 0.023, 0.017),
	Vector3(0.017, 0.010, 0.019), Vector3(0.013, -0.008, 0.015), Vector3(0.003, -0.024, 0.008),
	Vector3(-0.008, -0.020, 0.004), Vector3(-0.011, -0.004, 0.003)]
const _EAR_HOLLOW_AT := Vector3(0.001, 0.002, 0.004)
const _EAR_RIM_SHARE: float = 0.62

const _ROUGHNESS: float = 0.75
# Heads kept built; past it the cache starts over (a mesh in use outlives it).
const _CACHE_MAX: int = 48
# Longest edge a feature's outline keeps, so it stays straight across the facets.
const _EDGE_STEP_M: float = 0.004
# Clipping runs in cell units, and Geometry2D rounds to its own fixed grid.
const _CLIP_SCALE: float = 100.0
# Grid columns either side of the middle that a feature can reach.
const _FACE_COLUMNS: int = 5

static var _cache: Dictionary[String, ArrayMesh] = {}

var _form: SkaterHeadForm = null
var _skin := Color.WHITE
var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()


# `ears`: off under a cut that covers them (SkaterHairMesh.shows_ears). `strap`:
# the helmet's, off with it.
static func shared_head(face: FaceConfig, hair_color: int, ears: bool,
		strap: bool = true) -> ArrayMesh:
	var key: String = "%d/%d/%d/%d" % [face.to_code(), hair_color, int(ears), int(strap)]
	if not _cache.has(key):
		if _cache.size() >= _CACHE_MAX:
			_cache.clear()
		_cache[key] = SkaterFaceMesh.new()._build(face, hair_color, ears, strap)
	return _cache[key]


# The baked colours are the whole paint: the material is the same for every face.
static func make_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = _ROUGHNESS
	BodyRim.apply(mat)
	return mat


static func is_open_mouth(mouth: int) -> bool:
	return mouth >= 0 and mouth < _MOUTHS.size() and _MOUTHS[mouth].w > 0.0


# The mouth's extent on the face, head-local (x, y), for facial hair to leave bare.
static func mouth_rect(open: bool) -> Rect2:
	return _OPEN_RECT if open else _CLOSED_RECT


func _build(face: FaceConfig, hair_color: int, ears: bool, strap: bool) -> ArrayMesh:
	_form = SkaterHeadForm.of(face.shape)
	_skin = SkinToneRegistry.color_for(face.skin_tone)
	_add_head()
	_add_nose(face)
	if strap:
		_add_strap()
	if ears:
		for side: float in [1.0, -1.0]:
			_add_ear(side)
	_add_stains(face)
	for side: float in [1.0, -1.0]:
		_add_eye(face, side)
		_add_brow(face.brows, side, HairStyleRegistry.color_for(hair_color))
	_add_mouth(face.mouth)
	_add_marks(face)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# ── The head and ears ────────────────────────────────────────────────────────

func _add_head() -> void:
	for row: int in _form.rows.size() - 1:
		for column: int in _form.column_count():
			var a: Vector3 = _form.vertex(column, row)
			var b: Vector3 = _form.vertex(column + 1, row)
			var c: Vector3 = _form.vertex(column + 1, row + 1)
			var d: Vector3 = _form.vertex(column, row + 1)
			var n: Vector3 = _form.cell_normal(column, row)
			if _form.splits_ac(column, row):
				_tri(a, b, c, n, _skin)
				_tri(a, c, d, n, _skin)
			else:
				_tri(a, b, d, n, _skin)
				_tri(b, c, d, n, _skin)


func _add_ear(side: float) -> void:
	var theta: float = PI - side * deg_to_rad(_EAR_DEG)
	var root: Vector3 = _form.surface(_form.locate(theta), _EAR_Y)
	var out := Vector3(root.x, 0.0, root.z).normalized()
	var back := Vector3(0.0, 0.0, 1.0).slide(out).normalized()
	var place := func(p: Vector3) -> Vector3: return root + back * p.x + Vector3.UP * p.y + out * p.z
	var hollow: Vector3 = place.call(_EAR_HOLLOW_AT)
	var centre: Vector3 = place.call(Vector3.ZERO)
	for i: int in _EAR.size():
		var p: Vector3 = _EAR[i]
		var q: Vector3 = _EAR[(i + 1) % _EAR.size()]
		var inner_p: Vector3 = _EAR_HOLLOW_AT.lerp(p, _EAR_RIM_SHARE)
		var inner_q: Vector3 = _EAR_HOLLOW_AT.lerp(q, _EAR_RIM_SHARE)
		var rim_p: Vector3 = place.call(p)
		var rim_q: Vector3 = place.call(q)
		var lip_p: Vector3 = place.call(inner_p)
		var lip_q: Vector3 = place.call(inner_q)
		_flat_tri(rim_p, rim_q, lip_q, out, _skin)
		_flat_tri(rim_p, lip_q, lip_p, out, _skin)
		_flat_tri(lip_p, lip_q, hollow, out, _skin * _EAR_HOLLOW)
		# The back of it, down to the head.
		var foot_p: Vector3 = place.call(Vector3(p.x * 0.6, p.y * 0.8, -0.004))
		var foot_q: Vector3 = place.call(Vector3(q.x * 0.6, q.y * 0.8, -0.004))
		var away: Vector3 = (rim_p + rim_q) * 0.5 - centre
		_flat_tri(rim_p, rim_q, foot_q, away, _skin)
		_flat_tri(rim_p, foot_q, foot_p, away, _skin)


# A wedge stood on the face: across it at each station run a foot, a wing and the
# ridge's edge, and back down the other side.
func _add_nose(face: FaceConfig) -> void:
	var shape: Vector4 = _NOSES[face.nose]
	var tip: float = _NOSE_TIPS[face.nose]
	var lean: Vector2 = _CROOKED_LEAN if face.nose == _Nose.CROOKED else Vector2.ZERO
	var tip_y: float = shape.z
	var wide: float = shape.w
	var stations: Array[PackedVector3Array] = [
		_nose_station(_NOSE_TOP_Y, 0.0, Vector2(0.0040, 0.0010), Vector2(0.0060, 0.0005), 0.0080),
		_nose_station(_NOSE_BRIDGE_Y, lean.x, Vector2(0.0040, shape.x),
				Vector2(0.0075, shape.x * 0.5), 0.0110),
		_nose_station(tip_y, lean.y, Vector2(tip, shape.y),
				Vector2(0.0115 * wide, shape.y * 0.55), 0.0150 * wide),
		_nose_station(tip_y - 0.0075, lean.y, Vector2(tip * 0.75, shape.y * 0.72),
				Vector2(0.0120 * wide, shape.y * 0.42), 0.0155 * wide),
		_nose_station(tip_y - 0.0115, 0.0, Vector2(0.0030, 0.0004),
				Vector2(0.0070 * wide, 0.0004), 0.0110 * wide),
	]
	for i: int in stations.size() - 1:
		var hue: Color = _skin * _NOSTRIL if i == stations.size() - 2 else _skin
		_nose_band(stations[i], stations[i + 1], hue)
	if face.has_mark(_Mark.NOSE_STRIP):
		var upper: PackedVector3Array = _strip_station(stations[1], stations[2], _NOSE_STRIP_AT.x)
		_nose_band(upper, _strip_station(stations[1], stations[2], _NOSE_STRIP_AT.y), _NOSE_STRIP)


# `ridge` and `wing` are (half width, stand-off); the feet are on the face.
func _nose_station(y: float, lean: float, ridge: Vector2, wing: Vector2,
		foot: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for p: Vector2 in [Vector2(-foot, 0.0), Vector2(-wing.x, wing.y), Vector2(-ridge.x, ridge.y),
			ridge, wing, Vector2(foot, 0.0)]:
		out.append(_on_face(Vector2(p.x + lean, y), 0.0) + Vector3.FORWARD * p.y)
	return out


# The line a strip's edge takes over the nose and onto the cheeks, a share of the
# way between two of its stations.
func _strip_station(above: PackedVector3Array, below: PackedVector3Array,
		share: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i: int in above.size():
		out.append(above[i].lerp(below[i], share) + Vector3.FORWARD * _PAINT_LIFT * 1.5)
	for side: float in [-1.0, 1.0]:
		out.insert(0 if side < 0.0 else out.size(), _on_face(Vector2(side * _NOSE_STRIP_X,
				lerpf(above[0].y, below[0].y, share) - 0.002), _PAINT_LIFT))
	return out


func _nose_band(above: PackedVector3Array, below: PackedVector3Array, color: Color) -> void:
	for i: int in above.size() - 1:
		var n: Vector3 = (below[i + 1] - above[i]).cross(below[i] - above[i + 1]).normalized()
		if n.z > 0.0:
			n = -n
		_tri(above[i], above[i + 1], below[i + 1], n, color)
		_tri(above[i], below[i + 1], below[i], n, color)


func _add_strap() -> void:
	var line: Array[Vector2] = []
	for p: Vector2 in _STRAP:
		line.append(p)
	for i: int in range(_STRAP.size() - 2, -1, -1):
		line.append(Vector2(-_STRAP[i].x, _STRAP[i].y))
	var on := PackedVector3Array()
	for p: Vector2 in line:
		on.append(_form.surface(_form.locate(PI - deg_to_rad(p.x)), p.y))
	for i: int in on.size() - 1:
		var edges := PackedVector3Array()
		for k: int in [i, i + 1]:
			var along: Vector3 = on[mini(k + 1, on.size() - 1)] - on[maxi(k - 1, 0)]
			var out := Vector3(on[k].x, on[k].y * 0.6, on[k].z).normalized()
			var across: Vector3 = along.cross(out).normalized() * _STRAP_HALF_M
			edges.append(on[k] + out * _STRAP_LIFT + across)
			edges.append(on[k] + out * _STRAP_LIFT - across)
		var facing: Vector3 = on[i] + on[i + 1]
		_flat_tri(edges[0], edges[2], edges[3], facing, _STRAP_COLOR)
		_flat_tri(edges[0], edges[3], edges[1], facing, _STRAP_COLOR)


# ── Features ─────────────────────────────────────────────────────────────────

func _add_eye(face: FaceConfig, side: float) -> void:
	var shape: Vector4 = _EYE_SHAPES[face.eyes]
	var lid: float = _EYE_LIDS[face.eyes]
	var top := PackedVector2Array()
	var bottom := PackedVector2Array()
	for i: int in _EYE_STEPS + 1:
		# −1 at the nose, 1 at the temple.
		var t: float = lerpf(-1.0, 1.0, float(i) / float(_EYE_STEPS))
		var x: float = side * (SkaterHeadForm.EYE_CENTRE.x + t * shape.x)
		var y: float = SkaterHeadForm.EYE_CENTRE.y + shape.w * t
		var open: float = 1.0 - pow(absf(t), 2.2)
		top.append(Vector2(x, y + shape.y * open))
		bottom.append(Vector2(x, y - shape.z * open))
	var white: PackedVector2Array = _between(top, bottom)
	_decal(white, EYE_WHITE, _PAINT_LIFT)
	var gaze := Vector2(side * SkaterHeadForm.EYE_CENTRE.x, SkaterHeadForm.EYE_CENTRE.y
			+ maxf(shape.y - _IRIS_M + _LID_OVER_IRIS_M, 0.0))
	_decal_inside(_disc(gaze, Vector2.ONE * _IRIS_M, 8), white,
			FaceStyleRegistry.eye_color(face.eye_color), _PAINT_LIFT + _LAYER)
	_decal_inside(_disc(gaze, Vector2.ONE * _PUPIL_M, 6), white, _PUPIL,
			_PAINT_LIFT + _LAYER * 2.0)
	_decal_inside(_disc(gaze + Vector2(0.0029, 0.0034), Vector2.ONE * _GLINT_M, 4), white,
			Color.WHITE, _PAINT_LIFT + _LAYER * 3.0)
	var lash_low: PackedVector2Array = _shifted(top, -_LASH_M * 0.4)
	if lid > 0.0:
		var edge := PackedVector2Array()
		for i: int in top.size():
			edge.append(top[i].lerp(bottom[i], lid))
		_decal(_between(top, edge), _skin * _LID, _PAINT_LIFT + _LAYER * 4.0)
		lash_low = edge
	_decal(_between(_shifted(lash_low, _LASH_M), lash_low), _skin * _LASH,
			_PAINT_LIFT + _LAYER * 5.0)


func _add_brow(style: int, side: float, hair: Color) -> void:
	var line: Vector4 = _BROW_LINES[style]
	var thick: Vector2 = _BROW_THICKNESS[style]
	var mids: Array[Vector2] = [Vector2(line.w, line.x), Vector2(_BROW_ARCH_X, line.y),
			Vector2(_BROW_END_X, line.z)]
	var top := PackedVector2Array()
	var bottom := PackedVector2Array()
	for i: int in mids.size():
		var half: float = lerpf(thick.x, thick.y, float(i) / float(mids.size() - 1)) * 0.5
		top.append(Vector2(side * mids[i].x, mids[i].y + half))
		bottom.append(Vector2(side * mids[i].x, mids[i].y - half))
	_slab(_between(top, bottom), Color(hair * _BROW_SHADE, 1.0), _BROW_LIFT)


func _add_mouth(style: int) -> void:
	var m: Vector4 = _MOUTHS[style]
	var middle := PackedVector2Array()
	var upper := PackedVector2Array()
	var lower := PackedVector2Array()
	var teeth_top := PackedVector2Array()
	var opened := PackedVector2Array()
	for i: int in _MOUTH_STEPS + 1:
		var t: float = lerpf(-1.0, 1.0, float(i) / float(_MOUTH_STEPS))
		var rise: float = (m.y if t > 0.0 else m.z) * t * t
		var at := Vector2(t * m.x, _MOUTH_Y + rise)
		var full: float = 1.0 - pow(absf(t), 2.5)
		# The bow of the upper lip dips in the middle.
		var bow: float = full - 0.25 * maxf(1.0 - absf(t) * 4.0, 0.0)
		var part: float = m.w * full
		middle.append(at)
		teeth_top.append(at + Vector2(0.0, part * 0.35))
		opened.append(at - Vector2(0.0, part * 0.65))
		upper.append(teeth_top[i] + Vector2(0.0, _UPPER_LIP_M * bow))
		lower.append(opened[i] - Vector2(0.0, _LOWER_LIP_M * full))
	_decal(_between(upper, lower), Color(_skin * _LIP, 1.0), _PAINT_LIFT)
	if m.w <= 0.0:
		_decal(_between(_shifted(middle, _LIP_LINE_M * 0.5), _shifted(middle, -_LIP_LINE_M * 0.5)),
				Color(_skin * _LIP_LINE, 1.0), _PAINT_LIFT + _LAYER)
		return
	var hole: PackedVector2Array = _between(teeth_top, opened)
	_decal(hole, _MOUTH_DARK, _PAINT_LIFT + _LAYER)
	var floor_y := PackedVector2Array()
	for p: Vector2 in teeth_top:
		floor_y.append(Vector2(p.x, p.y - m.w * 0.62))
	var row: PackedVector2Array = _between(teeth_top, floor_y)
	if style == _Mouth.MOUTHGUARD:
		_decal_inside(row, hole, _MOUTHGUARD, _PAINT_LIFT + _LAYER * 2.0)
		# Chewed out of one corner of the mouth.
		_slab(PackedVector2Array([Vector2(0.004, _MOUTH_Y + 0.0005), Vector2(0.023, _MOUTH_Y + 0.002),
				Vector2(0.026, _MOUTH_Y - 0.009), Vector2(0.010, _MOUTH_Y - 0.0125)]),
				_MOUTHGUARD, _BROW_LIFT)
		return
	_decal_inside(row, hole, _TOOTH, _PAINT_LIFT + _LAYER * 2.0)
	for x: float in [-0.0135, -0.0068, 0.0, 0.0068, 0.0135]:
		_decal_inside(_box(x, 0.0008), row, _TOOTH * Color(0.62, 0.58, 0.56),
				_PAINT_LIFT + _LAYER * 3.0)
	if style == _Mouth.GAP_GRIN:
		_decal_inside(_box(0.0034, 0.0068), hole, _MOUTH_DARK, _PAINT_LIFT + _LAYER * 4.0)


# What is in the skin rather than on it, under every other feature.
func _add_stains(face: FaceConfig) -> void:
	if face.has_mark(_Mark.BLUSH):
		for side: float in [1.0, -1.0]:
			_decal(_disc(Vector2(side * 0.055, -0.020), Vector2(0.017, 0.012), 8),
					_skin.lerp(_FLUSH, 0.24), _STAIN_LIFT)
	if face.has_mark(_Mark.BLACK_EYE):
		_decal(_disc(Vector2(-SkaterHeadForm.EYE_CENTRE.x, 0.006), Vector2(0.0285, 0.0215), 9),
				_skin.lerp(_BRUISE, 0.34), _STAIN_LIFT)
		_decal(_disc(Vector2(-0.038, 0.001), Vector2(0.0235, 0.0145), 8),
				_skin.lerp(_BRUISE, 0.56), _STAIN_LIFT + _LAYER * 0.6)


func _add_marks(face: FaceConfig) -> void:
	if face.has_mark(_Mark.FRECKLES):
		for i: int in _FRECKLES.size():
			var p: Vector2 = _FRECKLES[i]
			for side: float in [1.0, -1.0]:
				_decal(_disc(Vector2(side * p.x, p.y - (0.0015 if side < 0.0 else 0.0)),
						Vector2.ONE * (0.0015 if i % 2 == 0 else 0.0012), 4),
						Color(_skin * _FRECKLE, 1.0), _PAINT_LIFT)
	var scar: Color = _skin.lerp(_SCAR, 0.7)
	if face.has_mark(_Mark.SCAR_BROW):
		_decal(_streak(Vector2(0.040, 0.041), Vector2(0.050, 0.019), 0.0036), scar,
				_BROW_LIFT + _LAYER)
	if face.has_mark(_Mark.SCAR_CHEEK):
		var from := Vector2(-0.046, -0.010)
		var to := Vector2(-0.068, -0.040)
		_decal(_streak(from, to, 0.0034), scar, _PAINT_LIFT)
		for t: float in [0.25, 0.5, 0.75]:
			var across: Vector2 = (to - from).orthogonal().normalized() * 0.0048
			var mid: Vector2 = from.lerp(to, t)
			_decal(_streak(mid - across, mid + across, 0.0016), scar, _PAINT_LIFT)
	if face.has_mark(_Mark.SCAR_CHIN):
		_decal(_streak(Vector2(0.006, -0.082), Vector2(0.020, -0.099), 0.0034), scar, _PAINT_LIFT)
	if face.has_mark(_Mark.EYE_BLACK):
		for side: float in [1.0, -1.0]:
			_decal(PackedVector2Array([Vector2(side * 0.022, -0.006), Vector2(side * 0.054, -0.004),
					Vector2(side * 0.053, -0.012), Vector2(side * 0.024, -0.014)]),
					_EYE_BLACK, _PAINT_LIFT + _LAYER)


# ── Outlines ─────────────────────────────────────────────────────────────────

# The polygon between two lines of points running the same way.
static func _between(top: PackedVector2Array, bottom: PackedVector2Array) -> PackedVector2Array:
	var out: PackedVector2Array = top.duplicate()
	for i: int in range(bottom.size() - 1, -1, -1):
		if bottom[i].distance_squared_to(out[out.size() - 1]) > 1e-10 \
				and bottom[i].distance_squared_to(out[0]) > 1e-10:
			out.append(bottom[i])
	return out


static func _shifted(line: PackedVector2Array, dy: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Vector2 in line:
		out.append(p + Vector2(0.0, dy))
	return out


static func _disc(at: Vector2, radii: Vector2, sides: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i: int in sides:
		out.append(at + Vector2.from_angle(TAU * (float(i) + 0.5) / float(sides)) * radii)
	return out


# A sliver from a to b, `width` across its middle.
static func _streak(a: Vector2, b: Vector2, width: float) -> PackedVector2Array:
	var across: Vector2 = (b - a).orthogonal().normalized() * width * 0.5
	return PackedVector2Array([a, a.lerp(b, 0.4) + across, b, a.lerp(b, 0.6) - across])


# A strip of the mouth's height, for cutting teeth.
static func _box(x: float, width: float) -> PackedVector2Array:
	var h: float = width * 0.5
	return PackedVector2Array([Vector2(x - h, _MOUTH_Y + 0.02), Vector2(x + h, _MOUTH_Y + 0.02),
			Vector2(x + h, _MOUTH_Y - 0.02), Vector2(x - h, _MOUTH_Y - 0.02)])


# ── Laying outlines on the head ──────────────────────────────────────────────

# `outline` where it is inside `within`.
func _decal_inside(outline: PackedVector2Array, within: PackedVector2Array, color: Color,
		lift: float) -> void:
	var scale := Transform2D.IDENTITY.scaled(Vector2.ONE / _EDGE_STEP_M * _CLIP_SCALE)
	for piece: PackedVector2Array in Geometry2D.intersect_polygons(scale * outline, scale * within):
		_decal(scale.affine_inverse() * piece, color, lift)


func _decal(outline: PackedVector2Array, color: Color, lift: float) -> void:
	var cells: PackedVector2Array = _in_cells(outline)
	var lo: Vector2 = cells[0]
	var hi: Vector2 = cells[0]
	for p: Vector2 in cells:
		lo = lo.min(p)
		hi = hi.max(p)
	var scaled := PackedVector2Array()
	for p: Vector2 in cells:
		scaled.append(p * _CLIP_SCALE)
	for column: int in range(floori(lo.x), ceili(hi.x)):
		for row: int in range(floori(lo.y), ceili(hi.y)):
			_decal_in_cell(scaled, column, row, color, lift)


# The part of an outline (in cell units × _CLIP_SCALE) on each of a cell's two
# triangles.
func _decal_in_cell(outline: PackedVector2Array, column: int, row: int, color: Color,
		lift: float) -> void:
	var a := Vector2(column, row) * _CLIP_SCALE
	var b := Vector2(column + 1, row) * _CLIP_SCALE
	var c := Vector2(column + 1, row + 1) * _CLIP_SCALE
	var d := Vector2(column, row + 1) * _CLIP_SCALE
	var halves: Array[PackedVector2Array] = [PackedVector2Array([a, b, c]),
			PackedVector2Array([a, c, d])]
	if not _form.splits_ac(column, row):
		halves = [PackedVector2Array([a, b, d]), PackedVector2Array([b, c, d])]
	var n: Vector3 = _form.cell_normal(column, row)
	for half: PackedVector2Array in halves:
		for piece: PackedVector2Array in Geometry2D.intersect_polygons(outline, half):
			var tris: PackedInt32Array = Geometry2D.triangulate_polygon(piece)
			var on := PackedVector3Array()
			for p: Vector2 in piece:
				on.append(_raised(p / _CLIP_SCALE, Vector2i(column, row), lift))
			for i: int in range(0, tris.size(), 3):
				_tri(on[tris[i]], on[tris[i + 1]], on[tris[i + 2]], n, color)


# A decal with its sides closed down to the skin.
func _slab(outline: PackedVector2Array, color: Color, lift: float) -> void:
	_decal(outline, color, lift)
	var middle := Vector2.ZERO
	for p: Vector2 in outline:
		middle += p / outline.size()
	var core: Vector3 = _on_face(middle, lift)
	var edge: PackedVector2Array = _stepped(outline)
	for i: int in edge.size():
		var p: Vector2 = edge[i]
		var q: Vector2 = edge[(i + 1) % edge.size()]
		var away: Vector3 = _on_face((p + q) * 0.5, lift) - core
		var top_p: Vector3 = _on_face(p, lift)
		var top_q: Vector3 = _on_face(q, lift)
		var foot_p: Vector3 = _on_face(p, 0.0)
		_flat_tri(top_p, top_q, _on_face(q, 0.0), away, color)
		_flat_tri(top_p, _on_face(q, 0.0), foot_p, away, color)


func _on_face(p: Vector2, lift: float) -> Vector3:
	var at: Vector2 = _cell_of(p)
	var cell := Vector2i(floori(at.x), floori(at.y))
	return _raised(at, cell, lift)


func _raised(at: Vector2, cell: Vector2i, lift: float) -> Vector3:
	var p: Vector3 = _form.cell_point(cell.x, cell.y, clampf(at.x - cell.x, 0.0, 1.0),
			clampf(at.y - cell.y, 0.0, 1.0))
	return p + Vector3(p.x, 0.0, p.z).normalized() * lift


func _in_cells(outline: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Vector2 in _stepped(outline):
		out.append(_cell_of(p))
	return out


static func _stepped(outline: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i: int in outline.size():
		var a: Vector2 = outline[i]
		var b: Vector2 = outline[(i + 1) % outline.size()]
		var n: int = maxi(ceili(a.distance_to(b) / _EDGE_STEP_M), 1)
		for s: int in n:
			out.append(a.lerp(b, float(s) / float(n)))
	return out


# A face point as (column + fraction, row + fraction). The front columns run
# toward −X as they go up, and x falls steadily across them.
func _cell_of(p: Vector2) -> Vector2:
	var row: Vector2 = _form.locate_row(p.y)
	var j: int = int(row.x)
	var k: int = _form.column_count() / 2
	var step: int = -1 if p.x > 0.0 else 1
	var near: float = _form.vertex(k, j).lerp(_form.vertex(k, j + 1), row.y).x
	for _i: int in _FACE_COLUMNS:
		var far: float = _form.vertex(k + step, j).lerp(_form.vertex(k + step, j + 1), row.y).x
		if absf(far) >= absf(p.x):
			return Vector2(k + step * (p.x - near) / (far - near), j + row.y)
		k += step
		near = far
	return Vector2(k, j + row.y)


# ── Triangles ────────────────────────────────────────────────────────────────

func _flat_tri(a: Vector3, b: Vector3, c: Vector3, out: Vector3, color: Color) -> void:
	var n: Vector3 = (c - a).cross(b - a).normalized()
	_tri(a, b, c, n if n.dot(out) >= 0.0 else -n, color)


# Head-local corners, wound so the face points along n (Godot's front faces are
# clockwise: the face normal is (c − a) × (b − a)).
func _tri(a: Vector3, b: Vector3, c: Vector3, n: Vector3, color: Color) -> void:
	var face: Vector3 = (c - a).cross(b - a)
	if face.length_squared() < 1e-16:
		return
	if face.dot(n) < 0.0:
		var t: Vector3 = b
		b = c
		c = t
	color.a = 1.0
	for p: Vector3 in [a, b, c]:
		_points.append(p + Vector3(0.0, 0.0, -SkaterMeshBuilder.HEAD_FORWARD_M))
		_normals.append(n)
		_colors.append(color)
