class_name SkaterFaceGear
extends RefCounted

# What bolts to the front of a helmet: the visor, the cage and the fishbowl, in
# the helmet's frame (the face looks down −Z) so the piece rides the HELMET bone.
#
# Everything is laid out in shell coordinates: x the azimuth off dead front (rad,
# + toward the wearer's left), y a height (m) on a sphere just proud of the
# helmet, which `_at` lets down over the chin. One surface with every colour, and
# the lens's alpha, baked into its vertices, so a piece is one draw. The lens is
# laid down before the fittings on it: a transparent surface writes no depth, so
# the order of its triangles is the order they blend in.

const _RADIUS_M: float = 0.158  # proud of the helmet's 0.155
# What a face, and the hair on it, must stay inside: the back of the cage's wire.
const _INNER_RADIUS_M: float = 0.157
# The widest piece's reach round the face (rad) and down it (m, on the sphere).
const _COVER_HALF_ARC: float = 1.35
const _COVER_BOTTOM_Y: float = -0.122

# Below the equator every piece is let down and forward of its sphere, to stand
# off a chin: heights are stretched by the first, and each metre down brings it
# forward by the second.
const _CHIN_DROP: float = 1.25
const _CHIN_FORWARD: float = 0.12

# How far round the face (y, rad) a piece reaches at each height (x, m), top to
# bottom; mirrored. The cage's follows the jaw in to the chin.
const _CAGE_SIDE: Array[Vector2] = [
	Vector2(0.053, 1.10), Vector2(0.040, 1.19), Vector2(0.0, 1.22), Vector2(-0.028, 1.18),
	Vector2(-0.052, 1.07), Vector2(-0.074, 0.92), Vector2(-0.092, 0.75), Vector2(-0.106, 0.54),
]
const _VISOR_SIDE: Array[Vector2] = [
	Vector2(0.058, 1.17), Vector2(0.048, 1.28), Vector2(0.026, 1.31), Vector2(0.008, 1.24),
	Vector2(-0.008, 1.10), Vector2(-0.020, 0.86), Vector2(-0.029, 0.50), Vector2(-0.033, 0.18),
]
const _BOWL_SIDE: Array[Vector2] = [
	Vector2(0.058, 1.20), Vector2(0.046, 1.31), Vector2(0.012, 1.33), Vector2(-0.024, 1.27),
	Vector2(-0.056, 1.10), Vector2(-0.084, 0.88), Vector2(-0.104, 0.62), Vector2(-0.114, 0.36),
]

# The cage's wire. The bars across stop short of the eyes, and the uprights
# beside the nose start under them, so the eyes look out through one wide gap.
const _WIRE_M: float = 0.0028
const _FRAME_M: float = 0.0040
const _CAGE_BARS_Y: Array[float] = [0.034, -0.008, -0.029, -0.050, -0.071, -0.090]
# (share of the cage's half width, the height it starts at)
const _CAGE_UPRIGHTS: Array[Vector2] = [
	Vector2(0.0, 0.053), Vector2(0.24, -0.008), Vector2(0.50, 0.053), Vector2(0.76, 0.053),
]
const _WIRE_SIDES: int = 6

# The longest straight step (rad) over the sphere an edge takes: longer, and its
# chord cuts in toward the face.
const _MAX_STEP: float = 0.18

const _LENS_COLUMNS: int = 18
const _LENS_ROWS: int = 8
# A lens is this much denser at its top edge and clearer at its bottom one.
const _LENS_FADE := Vector2(1.35, 0.7)
const _LENS_EDGE_M: float = 0.0014
# The reflection across a lens: slanted bands (azimuth at the lens's middle,
# half width), and how far a band leans (rad per m of height).
const _GLARES: Array[Vector2] = [Vector2(0.46, 0.095), Vector2(0.66, 0.03)]
const _GLARE_LEAN: float = 3.2

const _GLASS_EDGE := Color(0.86, 0.94, 1.0, 0.62)
const _GLARE := Color(1.0, 1.0, 1.0, 0.24)
const _PLASTIC := Color(0.055, 0.06, 0.07)
const _SCREW := Color(0.70, 0.72, 0.75)

static var _cache: Dictionary[int, ArrayMesh] = {}

var _st := SurfaceTool.new()


# The piece for one GearModelRegistry FACE_* option — null for bare (and for a
# forged index, matching the registry's clamp).
static func shared(option: int) -> ArrayMesh:
	if option == GearModelRegistry.FACE_NONE or not GearModelRegistry.is_valid_face(option):
		return null
	if not _cache.has(option):
		_cache[option] = SkaterFaceGear.new()._build(option)
	return _cache[option]


# A piece looks the same whoever wears it, so nothing here reads the kit.
static func make_material(option: int) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = GearModelRegistry.face_roughness(option)
	if option == GearModelRegistry.FACE_CAGE:
		mat.metallic = 0.15
		mat.metallic_specular = 0.7
	else:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	BodyRim.apply(mat)
	return mat


# Distance along `dir` from `at` (helmet-local, inside the face gear) to the
# innermost piece, where the widest one covers; INF where the ray leaves under or
# beside it.
static func room(at: Vector3, dir: Vector3) -> float:
	# Into the sphere's own space, where the let-down is undone; it is linear on
	# each side of the equator, so distances along the ray keep their measure.
	var from: Vector3 = on_sphere(at)
	var along: Vector3 = dir
	if at.y < 0.0:
		along = Vector3(dir.x, dir.y / _CHIN_DROP, dir.z - dir.y * _CHIN_FORWARD)
	var a: float = along.length_squared()
	var b: float = from.dot(along)
	var t: float = (-b + sqrt(maxf(b * b - a * (from.length_squared()
			- _INNER_RADIUS_M * _INNER_RADIUS_M), 0.0))) / a
	var hit: Vector3 = from + along * t
	var off_front: float = absf(wrapf(atan2(hit.x, hit.z) - PI, -PI, PI))
	if off_front > _COVER_HALF_ARC or hit.y < _COVER_BOTTOM_Y:
		return INF
	return t


# A helmet-local point put back on the sphere it was let down from.
static func on_sphere(p: Vector3) -> Vector3:
	if p.y >= 0.0:
		return p
	return Vector3(p.x, p.y / _CHIN_DROP, p.z - p.y * _CHIN_FORWARD)


func _build(option: int) -> ArrayMesh:
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	match option:
		GearModelRegistry.FACE_VISOR:
			_add_visor()
		GearModelRegistry.FACE_CAGE:
			_add_cage()
		GearModelRegistry.FACE_FISHBOWL:
			_add_fishbowl()
	return _st.commit()


# ── The pieces ───────────────────────────────────────────────────────────────

func _add_visor() -> void:
	_add_lens(_VISOR_SIDE, GearModelRegistry.face_color(GearModelRegistry.FACE_VISOR))
	_add_tube(_outline(_VISOR_SIDE), _LENS_EDGE_M, _GLASS_EDGE, true)
	for side: float in [-1.0, 1.0]:
		_add_screw(Vector2(side * 0.98, 0.049), 0.0055)
		_add_screw(Vector2(side * 1.20, 0.036), 0.0055)


func _add_cage() -> void:
	var steel: Color = GearModelRegistry.face_color(GearModelRegistry.FACE_CAGE)
	for y: float in _CAGE_BARS_Y:
		var half: float = _half_width(_CAGE_SIDE, y)
		_add_tube(_run(Vector2(-half, y), Vector2(half, y), 14), _WIRE_M, steel)
	for upright: Vector2 in _CAGE_UPRIGHTS:
		for side: float in [-1.0, 1.0] if upright.x > 0.0 else [1.0]:
			var path := PackedVector2Array()
			var foot: float = _CAGE_SIDE[_CAGE_SIDE.size() - 1].x
			for i: int in 11:
				var y: float = lerpf(upright.y, foot, float(i) / 10.0)
				path.append(Vector2(side * upright.x * _half_width(_CAGE_SIDE, y), y))
			_add_tube(path, _WIRE_M, steel)
	_add_tube(_outline(_CAGE_SIDE), _FRAME_M, steel, true)
	_add_chin_cup(_CAGE_SIDE, -0.088)
	_add_clips()


func _add_fishbowl() -> void:
	_add_lens(_BOWL_SIDE, GearModelRegistry.face_color(GearModelRegistry.FACE_FISHBOWL))
	# Breathing slots down each cheek.
	for side: float in [-1.0, 1.0]:
		for i: int in 3:
			_add_patch(Vector2(side * 0.66, -0.050 - 0.0125 * i), Vector2(0.11 - 0.015 * i, 0.0028),
					_RADIUS_M + 0.0004, _PLASTIC)
	_add_chin_cup(_BOWL_SIDE, -0.093)
	_add_tube(_outline(_BOWL_SIDE), 0.0021, _PLASTIC, true)
	_add_clips()


# The plastic hooks a full face piece hangs from, over the brow and at the ears.
func _add_clips() -> void:
	for side: float in [-1.0, 1.0]:
		_add_block(Vector2(side * 0.46, 0.058), Vector2(0.050, 0.013), 0.0055, _PLASTIC)
		_add_screw(Vector2(side * 0.46, 0.063), 0.0038, 0.0055)
		_add_block(Vector2(side * 1.17, 0.030), Vector2(0.060, 0.010), 0.0055, _PLASTIC)
		_add_screw(Vector2(side * 1.17, 0.030), 0.0038, 0.0055)


# The padded cup across the bottom of a full piece, from `top` to its lower edge.
func _add_chin_cup(sides: Array[Vector2], top: float) -> void:
	var foot: float = sides[sides.size() - 1].x
	var rows: int = 3
	for i: int in rows:
		var y0: float = lerpf(top, foot, float(i) / rows)
		var y1: float = lerpf(top, foot, float(i + 1) / rows)
		var w0: float = _half_width(sides, y0) * lerpf(0.55, 1.0, float(i) / rows)
		var w1: float = _half_width(sides, y1) * lerpf(0.55, 1.0, float(i + 1) / rows)
		for k: int in 12:
			var f0: float = float(k) / 6.0 - 1.0
			var f1: float = float(k + 1) / 6.0 - 1.0
			_add_quad(Vector2(f0 * w0, y0), Vector2(f1 * w0, y0), Vector2(f1 * w1, y1),
					Vector2(f0 * w1, y1), _RADIUS_M, _PLASTIC)


# Laid in columns, each from the piece's top edge at that azimuth to its bottom
# one, so the lens fills its outline.
func _add_lens(sides: Array[Vector2], tint: Color) -> void:
	var columns: PackedFloat32Array = _lens_columns(sides)
	for k: int in columns.size() - 1:
		for r: int in _LENS_ROWS:
			var t0: float = float(r) / _LENS_ROWS
			var t1: float = float(r + 1) / _LENS_ROWS
			_add_quad(_on_lens(sides, columns[k], t0), _on_lens(sides, columns[k + 1], t0),
					_on_lens(sides, columns[k + 1], t1), _on_lens(sides, columns[k], t1), _RADIUS_M,
					Color(tint, tint.a * lerpf(_LENS_FADE.x, _LENS_FADE.y, t0)),
					Color(tint, tint.a * lerpf(_LENS_FADE.x, _LENS_FADE.y, t1)))
	var lean: float = _GLARE_LEAN * (sides[0].x - sides[sides.size() - 1].x)
	for band: Vector2 in _GLARES:
		for r: int in _LENS_ROWS:
			var t0: float = float(r) / _LENS_ROWS
			var t1: float = float(r + 1) / _LENS_ROWS
			var a0: float = band.x + (0.5 - t0) * lean
			var a1: float = band.x + (0.5 - t1) * lean
			_add_quad(_on_lens(sides, a0 - band.y, t0), _on_lens(sides, a0 + band.y, t0),
					_on_lens(sides, a1 + band.y, t1), _on_lens(sides, a1 - band.y, t1), _RADIUS_M,
					_GLARE)


# The lens's column azimuths: every corner of its outline, and evenly spaced fill.
static func _lens_columns(sides: Array[Vector2]) -> PackedFloat32Array:
	var half: float = sides[_widest(sides)].y
	var out := PackedFloat32Array()
	for k: int in _LENS_COLUMNS + 1:
		out.append(lerpf(-half, half, float(k) / _LENS_COLUMNS))
	for s: Vector2 in sides:
		if s.y < half:
			out.append(s.y)
			out.append(-s.y)
	out.sort()
	return out


# The point `t` of the way down the lens at azimuth `a`.
static func _on_lens(sides: Array[Vector2], a: float, t: float) -> Vector2:
	var widest: int = _widest(sides)
	return Vector2(a, lerpf(_edge_y(sides, absf(a), widest, 0),
			_edge_y(sides, absf(a), widest, sides.size() - 1), t))


# The height a piece's edge is at off-front azimuth `a`, on the stretch of its
# side between its widest corner and the `end` one, flat past that.
static func _edge_y(sides: Array[Vector2], a: float, widest: int, end: int) -> float:
	var step: int = signi(end - widest)
	var i: int = widest
	while i != end:
		if a >= sides[i + step].y:
			return lerpf(sides[i].x, sides[i + step].x,
					clampf((sides[i].y - a) / (sides[i].y - sides[i + step].y), 0.0, 1.0))
		i += step
	return sides[end].x


static func _widest(sides: Array[Vector2]) -> int:
	var best: int = 0
	for i: int in sides.size():
		if sides[i].y > sides[best].y:
			best = i
	return best


# ── Laying it out ────────────────────────────────────────────────────────────

# A piece's edge, once round from its top corner: down the +x side, under the
# chin, up the other and back across the brow.
static func _outline(sides: Array[Vector2]) -> PackedVector2Array:
	var corners := PackedVector2Array()
	for s: Vector2 in sides:
		corners.append(Vector2(s.y, s.x))
	for i: int in range(sides.size() - 1, -1, -1):
		corners.append(Vector2(-sides[i].y, sides[i].x))
	var out := PackedVector2Array()
	for i: int in corners.size():
		var to: Vector2 = corners[(i + 1) % corners.size()]
		var turn := Vector2(to.x - corners[i].x, (to.y - corners[i].y) / _RADIUS_M)
		var steps: int = maxi(ceili(turn.length() / _MAX_STEP), 1)
		out.append_array(_run(corners[i], to, steps).slice(0, steps))
	return out


static func _run(from: Vector2, to: Vector2, steps: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i: int in steps + 1:
		out.append(from.lerp(to, float(i) / steps))
	return out


static func _half_width(sides: Array[Vector2], y: float) -> float:
	for i: int in sides.size() - 1:
		if y >= sides[i + 1].x:
			return lerpf(sides[i].y, sides[i + 1].y,
					clampf((sides[i].x - y) / (sides[i].x - sides[i + 1].x), 0.0, 1.0))
	return sides[sides.size() - 1].y


# Where shell coordinates are in the helmet's frame, `radius` out.
static func _at(p: Vector2, radius: float) -> Vector3:
	var on: Vector3 = _out(p) * radius
	if on.y >= 0.0:
		return on
	var y: float = on.y * _CHIN_DROP
	return Vector3(on.x, y, on.z + y * _CHIN_FORWARD)


static func _out(p: Vector2) -> Vector3:
	var up: float = p.y / _RADIUS_M
	var across: float = sqrt(1.0 - up * up)
	return Vector3(sin(PI + p.x) * across, up, cos(PI + p.x) * across)


# ── Emitting ─────────────────────────────────────────────────────────────────

# A quad on the shell, lit as the curved surface it stands for. `lower`, if
# given, is the colour of its second edge (c, d).
func _add_quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, radius: float, color: Color,
		lower := Color(0.0, 0.0, 0.0, -1.0)) -> void:
	var under: Color = color if lower.a < 0.0 else lower
	_add_tri([_at(a, radius), _at(b, radius), _at(c, radius)], [_out(a), _out(b), _out(c)],
			[color, color, under])
	_add_tri([_at(a, radius), _at(c, radius), _at(d, radius)], [_out(a), _out(c), _out(d)],
			[color, under, under])


func _add_patch(centre: Vector2, half: Vector2, radius: float, color: Color) -> void:
	_add_quad(centre + Vector2(-half.x, half.y), centre + half, centre + Vector2(half.x, -half.y),
			centre - half, radius, color)


# A plastic block standing `high` off the shell.
func _add_block(centre: Vector2, half: Vector2, high: float, color: Color) -> void:
	_add_patch(centre, half * 0.86, _RADIUS_M + high, color)
	var foot := PackedVector3Array()
	var top := PackedVector3Array()
	for corner: Vector2 in [Vector2(-1.0, 1.0), Vector2.ONE, Vector2(1.0, -1.0), -Vector2.ONE]:
		foot.append(_at(centre + half * corner, _RADIUS_M - 0.003))
		top.append(_at(centre + half * 0.86 * corner, _RADIUS_M + high))
	var middle: Vector3 = _at(centre, _RADIUS_M)
	for i: int in 4:
		var j: int = (i + 1) % 4
		var n: Vector3 = ((foot[i] + foot[j]) * 0.5 - middle).normalized()
		_add_tri([foot[i], foot[j], top[j]], [n, n, n], [color, color, color])
		_add_tri([foot[i], top[j], top[i]], [n, n, n], [color, color, color])


# A domed screw head of radius `r` (m), its base `high` off the shell.
func _add_screw(p: Vector2, r: float, high: float = 0.0) -> void:
	var out: Vector3 = _out(p)
	var across: Vector3 = Vector3.UP.cross(out).normalized()
	var up: Vector3 = out.cross(across)
	var base: Vector3 = _at(p, _RADIUS_M + high + 0.0004)
	var top: Vector3 = base + out * r * 0.45
	for k: int in 8:
		var rim: Array[Vector3] = []
		for e: int in 2:
			var a: float = TAU * float(k + e) / 8.0
			rim.append(across * cos(a) + up * sin(a))
		_add_tri([base + rim[0] * r, base + rim[1] * r, top],
				[(out + rim[0]).normalized(), (out + rim[1]).normalized(), out],
				[_SCREW, _SCREW, _SCREW])


# Round wire of radius `r` (m) lying on the shell along a path in its coordinates.
func _add_tube(path: PackedVector2Array, r: float, color: Color, closed: bool = false) -> void:
	var n: int = path.size()
	var points := PackedVector3Array()
	for p: Vector2 in path:
		points.append(_at(p, _RADIUS_M + r))
	var rings: Array[PackedVector3Array] = []
	for i: int in n:
		var before: Vector3 = points[posmod(i - 1, n) if closed else maxi(i - 1, 0)]
		var after: Vector3 = points[(i + 1) % n if closed else mini(i + 1, n - 1)]
		var along: Vector3 = (after - before).normalized()
		var side: Vector3 = along.cross(_out(path[i])).normalized()
		var out: Vector3 = side.cross(along)
		var ring := PackedVector3Array()
		for k: int in _WIRE_SIDES:
			var a: float = TAU * float(k) / _WIRE_SIDES
			ring.append(out * cos(a) + side * sin(a))
		rings.append(ring)
	for i: int in n if closed else n - 1:
		var j: int = (i + 1) % n
		for k: int in _WIRE_SIDES:
			var l: int = (k + 1) % _WIRE_SIDES
			var normals: Array[Vector3] = [rings[i][k], rings[i][l], rings[j][l], rings[j][k]]
			var at: Array[Vector3] = [points[i] + normals[0] * r, points[i] + normals[1] * r,
					points[j] + normals[2] * r, points[j] + normals[3] * r]
			_add_tri([at[0], at[1], at[2]], [normals[0], normals[1], normals[2]],
					[color, color, color])
			_add_tri([at[0], at[2], at[3]], [normals[0], normals[2], normals[3]],
					[color, color, color])


# Godot's front faces are clockwise; the winding follows the normals. A sliver
# with no area goes.
func _add_tri(at: Array[Vector3], normals: Array[Vector3], colors: Array[Color]) -> void:
	var face: Vector3 = (at[2] - at[0]).cross(at[1] - at[0])
	if face.length_squared() < 1e-16:
		return
	var order: Array[int] = [0, 1, 2]
	if face.dot(normals[0] + normals[1] + normals[2]) < 0.0:
		order = [0, 2, 1]
	for i: int in order:
		_st.set_normal(normals[i])
		_st.set_color(colors[i])
		_st.add_vertex(at[i])
