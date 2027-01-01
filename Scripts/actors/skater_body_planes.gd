class_name SkaterBodyPlanes
extends RefCounted

# The broad flat faces of the skater's cloth, and of the keeper's sleeves
# (KeeperJerseyMesh). The skater's skin (SkaterConnectedMesh,
# SkaterConnectedPants) has more columns and rows than faces, for its bends to
# spread over; here their points are laid so that runs of cells share a plane.

# The body's section round to the front, mirrored: (degrees off the back, half
# width's share, half depth's share). Eight faces, the back's and the chest's
# four columns broad and the rest two.
const _SECTION_CORNERS: Array[Vector3] = [
	Vector3(0.0, 0.0, 0.95), Vector3(36.0, 0.60, 0.95), Vector3(72.0, 1.0, 0.36),
	Vector3(108.0, 1.0, -0.36), Vector3(144.0, 0.60, -0.95), Vector3(180.0, 0.0, -0.95),
]
# The heights (torso-local) the body's faces turn at, as (y, half width, half
# depth, sway): the chest's widest ring, the waist, the belt and the hem.
static var _knots: Array[Vector4] = []

# How far a ring's corners stand out so the limb keeps its girth.
const _CORNER_OUT: float = 1.06

# The sleeve number's foot, its distance down the arm.
const _NUMBER_FOOT_M: float = 0.12

# How a sleeve hangs under the arm (SleeveHang.hang). In six faces no column runs
# quite straight under it, so those nearest to hang wholly from the chest.
const SLEEVE_WHOLLY_UNDER: float = 0.78
const SLEEVE_CLING: float = 0.4


# Where the body's section is at `theta` round from the back, (x, z) as shares of
# its half sizes.
static func section(theta: float) -> Vector2:
	var turn: float = wrapf(theta, -PI, PI)
	var off_back: float = rad_to_deg(absf(turn))
	for i: int in range(1, _SECTION_CORNERS.size()):
		var a: Vector3 = _SECTION_CORNERS[i - 1]
		var b: Vector3 = _SECTION_CORNERS[i]
		if off_back <= b.x + 1e-2:
			var at: Vector3 = a.lerp(b, (off_back - a.x) / (b.x - a.x))
			return Vector2(signf(turn) * at.y, at.z)
	return Vector2(0.0, _SECTION_CORNERS[-1].z)


# A jersey station's (y, radius, sway) as its half width, half depth and sway,
# on the straight line between the two knots it lies between.
static func half_sizes(station: Vector3) -> Vector3:
	if _knots.is_empty():
		_knots = _read_knots()
	for i: int in range(1, _knots.size()):
		var top: Vector4 = _knots[i - 1]
		var low: Vector4 = _knots[i]
		if station.x <= top.x + 1e-5 and station.x >= low.x - 1e-5:
			var at: Vector4 = top.lerp(low, (top.x - station.x) / (top.x - low.x))
			return Vector3(at.y, at.z, at.w)
	return _own_half_sizes(station)


static func _read_knots() -> Array[Vector4]:
	var out: Array[Vector4] = []
	for station: Vector3 in SkaterConnectedMesh.knot_stations():
		var half: Vector3 = _own_half_sizes(station)
		out.append(Vector4(station.x, half.x, half.y, half.z))
	return out


static func _own_half_sizes(station: Vector3) -> Vector3:
	var xz: Vector2 = SkaterMeshBuilder.PELVIS_XZ_SCALE
	return Vector3(station.y * xz.x,
			station.y * xz.y * SkaterMeshBuilder.torso_depth_at(station.x), station.z)


# A limb's ring in six faces: every other point from `first_corner` on a corner,
# the rest laid flat between them.
static func six_faces(ring: PackedVector2Array, first_corner: int = 0) -> PackedVector2Array:
	var out: PackedVector2Array = ring.duplicate()
	var n: int = ring.size()
	for i: int in range(first_corner, n, 2):
		out[i] = ring[i] * _CORNER_OUT
	for i: int in range(1 - first_corner, n, 2):
		out[i] = (out[i - 1] + out[(i + 1) % n]) * 0.5
	return out


# A sleeve's ring in six faces, `pad` (m) of elbow pad out of its back (its first
# point, +y). The pad takes the corner there off, `share` of the way to flat, so
# a bent elbow ends in a facet rather than a point.
static func sleeve_ring(ring: PackedVector2Array, pad: float, share: float) -> PackedVector2Array:
	var out: PackedVector2Array = six_faces(ring)
	var last: int = out.size() - 1
	out[0].y = lerpf(out[0].y, out[1].y, share)
	for i: int in [last, 0, 1]:
		out[i].y += pad
	return out


# `frame`, the upper arm's at `down` (m from the shoulder), rolled so that one of a
# ring's six faces is square to the outside of the arm: under the number, and in
# line with the shoulder's cap. All of the roll at the number, none at the elbow,
# whose hinge the frame's back is square to.
static func faced_out(frame: Transform3D, down: float) -> Transform3D:
	var axis: Vector3 = frame.basis.y.normalized()
	var across: Vector3 = (Vector3.RIGHT - axis * axis.x).normalized()
	var roll: float = frame.basis.z.signed_angle_to(across.cross(axis) * -1.0, axis)
	var share: float = clampf(inverse_lerp(SleevePaint.ELBOW_M, _NUMBER_FOOT_M, down), 0.0, 1.0)
	return Transform3D(Basis(axis, roll * share) * frame.basis, frame.origin)


# The armhole's loop `hole` run to match a sleeve's rings: its top's middle, which is
# `top` along it, over the middle of the face under the number, so the cap's edge
# is that face's. The two loops run opposite ways round.
static func cap_over_number(hole: PackedInt32Array, side: float, top: int) -> PackedInt32Array:
	var n: int = hole.size()
	var outside: int = n * 3 / 4 if side > 0.0 else n / 4
	var out := PackedInt32Array()
	for m: int in n:
		out.append(hole[posmod(top - (m - outside), n)])
	return out


# Lays a built ring across the arm's root in the sleeve's six faces.
static func flatten_between(b: ConnectedSkinBuilder, ring: PackedInt32Array) -> void:
	var n: int = ring.size()
	for m: int in range(1, n, 2):
		b.move(ring[m], (b.position(ring[m - 1]) + b.position(ring[(m + 1) % n])) * 0.5)
