class_name SkateUpperMesh
extends RefCounted

# The skate's upper as ONE closed shell: the cuff round the sock, the heel, the
# quarter and the toe cap, lofted through a few loops in broad flat panels, every
# paint zone sharing its edge loop with the next. The blade (SkaterMeshBuilder's holder
# and runner) bolts on under the sole as its own part, as in life.
#
# Frame: the SKATE bone's (x lateral, y up, −z toward the toe), origin on the
# leg's axis. The cuff rides that bone and the foot the FOOT bone, blended
# through the ankle (foot_share), so the ankle's give-back flexes the boot
# rather than parting it.

enum Surface { COLLAR, STRIPE, QUARTER, TOE, LACES, TONGUE }

# The FOOT bone's rest frame in the SKATE bone's (both hang from the shin in
# Scenes/Skater.tscn): toe along the foot's −Y, its +Z down.
# test_skate_upper.gd holds it against the scene.
const SKATE_FROM_FOOT := Transform3D(
		Basis(Vector3(1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0), Vector3(0.0, -1.0, 0.0)),
		Vector3(0.0, -0.04, -0.10))

const POINTS: int = 8

# The shell's loops, top to toe, each by where its line meets the side outline:
# (z, y) at the near end, the tongue or the top of the foot, then (z, y) at the
# far one, the back or the sole. The sole is the holder's seat (its towers' tops
# at y −0.082 sink into it), and the cuff clears the sock (SkaterConnectedPants)
# where it goes in; test_skate_upper.gd holds both. The cuff is no taller or
# deeper than this: a downed skater's folded leg rests on its back rim
# (SkaterLegRig's rest on the ice), and a taller one drives it into the ice
# (test_knockdown_lies_on_the_ice.gd).
const _LOOPS: Array[Vector4] = [
	Vector4(-0.100, 0.100, 0.092, 0.100),     # rim
	Vector4(-0.100, 0.056, 0.083, 0.056),
	Vector4(-0.112, 0.022, 0.075, 0.022),     # ankle
	Vector4(-0.136, 0.007, 0.048, -0.088),    # instep to heel
	Vector4(-0.165, -0.004, -0.150, -0.088),  # toe cap's edge
	Vector4(-0.202, -0.022, -0.204, -0.088),
	Vector4(-0.225, -0.050, -0.221, -0.076),
]
# The band below loop i is this zone.
const _BAND_ZONE: Array[Surface] = [
	Surface.COLLAR, Surface.STRIPE, Surface.QUARTER, Surface.QUARTER, Surface.TOE, Surface.TOE,
]
# One side of each loop, near end to far: its four corners' distances off the
# middle (m), and how far along the loop's line the middle two stand (shares).
# Each panel's four corners lie in one plane to a few degrees: a panel that
# twists shows the line its triangles meet on (test_skate_upper.gd).
const _CORNERS_M: Array[Vector4] = [
	Vector4(0.044, 0.094, 0.096, 0.044),
	Vector4(0.044, 0.091, 0.093, 0.044),
	Vector4(0.038, 0.076, 0.080, 0.037),
	Vector4(0.024, 0.071, 0.071, 0.045),
	Vector4(0.029, 0.068, 0.066, 0.046),
	Vector4(0.027, 0.056, 0.053, 0.036),
	Vector4(0.019, 0.033, 0.034, 0.026),
]
const _SIDE_AT: Array[Vector2] = [
	Vector2(0.28, 0.72), Vector2(0.28, 0.72), Vector2(0.22, 0.77), Vector2(0.22, 0.87),
	Vector2(0.30, 0.88), Vector2(0.32, 0.88), Vector2(0.31, 0.81),
]

# The tendon guard: the rim's back panel raised this far and leaned back by
# _GUARD_LEAN of it.
const _GUARD_RISE_M: float = 0.026
const _GUARD_LEAN: float = 0.3

# The tongue: a padded flap rising out of the front of the boot over the sock,
# on the leg's axis. Stations bottom to top (y, inner radius, thickness, half
# its arc round the leg in degrees); the bottom one is hidden in the boot. Its
# top leans forward off the shin by _TONGUE_LEAN_M.
const _TONGUE_STATIONS: Array[Vector4] = [
	Vector4(0.050, 0.087, 0.008, 54.0),
	Vector4(0.110, 0.089, 0.011, 50.0),
	Vector4(0.146, 0.092, 0.011, 40.0),
	Vector4(0.164, 0.095, 0.008, 25.0),
]
const _TONGUE_LEAN_M: float = 0.006
const _TONGUE_ARC_POINTS: int = 4
# Flopped (GearModelRegistry.TONGUE_FLOPPED) the tongue stands taller and its top
# folds forward over the laces: folded _TONGUE_FLOP_RAD about the line across its
# front at _TONGUE_HINGE_Y, the fold taken over _TONGUE_FOLD_M of its height. The
# flap above the fold is flatter across, as a flopped tongue lies.
const _TONGUE_FLOPPED_STATIONS: Array[Vector4] = [
	Vector4(0.050, 0.087, 0.008, 54.0),
	Vector4(0.110, 0.089, 0.011, 50.0),
	Vector4(0.132, 0.091, 0.011, 45.0),
	Vector4(0.153, 0.095, 0.011, 36.0),
	Vector4(0.178, 0.101, 0.010, 30.0),
	Vector4(0.195, 0.103, 0.007, 20.0),
]
# Tucked into the sock (TONGUE_TUCKED) it stops below the lining the rim turns in
# over; its bulge is the sock's (SkaterConnectedPants).
const _TONGUE_TUCKED_STATIONS: Array[Vector4] = [
	Vector4(0.050, 0.086, 0.008, 55.0),
	Vector4(0.085, 0.087, 0.008, 52.0),
]
const _TONGUE_HINGE_Y: float = 0.132
const _TONGUE_FOLD_M: float = 0.02
const _TONGUE_FLOP_RAD: float = 2.18   # 125°

# The padded rim: the top loop turned in over the lining, down this far.
const _RIM_INSET: float = 0.86
const _RIM_DROP_M: float = 0.008

# The ankle's blend, by height in this frame: all foot at the bottom, all leg at
# the top. The sock goes in above it.
const _ANKLE_LOW_Y: float = -0.005
const _ANKLE_HIGH_Y: float = 0.055

# Laces: rungs across the front from the toe cap's edge up the tongue, spaced
# along the front's line, each a bar this wide, this long along the line, this
# proud of the surface and sunk this far into it.
const _LACE_FROM_Z: float = -0.160
const _LACE_TO_Y: float = 0.085
const _LACE_RUNGS: int = 3
const _LACE_HALF_W: float = 0.026
const _LACE_HALF_T: float = 0.0085
const _LACE_PROUD: float = 0.008
const _LACE_SINK: float = 0.006
const _LACE_COLOR := Color(0.88, 0.88, 0.86)
const _STRIPE_COLOR := Color(0.08, 0.08, 0.08)

static var _meshes: Dictionary = {}


# One per GearModelRegistry TONGUE_* option.
static func shared(tongue: int = GearModelRegistry.TONGUE_STANDARD) -> ArrayMesh:
	if not GearModelRegistry.is_valid_tongue(tongue):
		tongue = GearModelRegistry.TONGUE_STANDARD
	var built: ArrayMesh = _meshes.get(tongue)
	if built == null:
		built = _build(tongue)
		_meshes[tongue] = built
	return built


# How much of a point (this frame) rides the FOOT bone; the rest rides the
# SKATE bone.
static func foot_share(p: Vector3) -> float:
	return 1.0 - smoothstep(_ANKLE_LOW_Y, _ANKLE_HIGH_Y, p.y)


# The shell's loops, top to toe, POINTS each: down one side (+x) from the near end
# to the far, then back up the other.
static func loops() -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	for i: int in _LOOPS.size():
		var line: Vector4 = _LOOPS[i]
		var near := Vector3(0.0, line.y, line.x)
		var far := Vector3(0.0, line.w, line.z)
		var along: Array[float] = [0.0, _SIDE_AT[i].x, _SIDE_AT[i].y, 1.0]
		var loop := PackedVector3Array()
		for k: int in POINTS:
			var right: bool = k < along.size()
			var corner: int = k if right else POINTS - 1 - k
			loop.append(near.lerp(far, along[corner])
					+ (Vector3.RIGHT if right else Vector3.LEFT) * _CORNERS_M[i][corner])
		out.append(loop)
	return out


static func _build(tongue: int) -> ArrayMesh:
	var cut_loops: Array[PackedVector3Array] = loops()
	cut_loops[0] = _with_tendon_guard(cut_loops[0])
	var top: PackedVector3Array = cut_loops[0]
	var top_center: Vector3 = _center(top)
	var rim := PackedVector3Array()
	for p: Vector3 in top:
		rim.append(top_center + (p - top_center) * _RIM_INSET + Vector3.DOWN * _RIM_DROP_M)
	var tools: Array[SurfaceTool] = []
	for s: int in Surface.size():
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		tools.append(st)
	var collar: SurfaceTool = tools[Surface.COLLAR]
	_panel(collar, rim)
	_band(collar, rim, top)
	for i: int in cut_loops.size() - 1:
		_band(tools[_BAND_ZONE[i]], cut_loops[i], cut_loops[i + 1])
	var toe: PackedVector3Array = cut_loops[cut_loops.size() - 1]
	toe.reverse()
	_panel(tools[Surface.TOE], toe)
	_add_laces(tools[Surface.LACES], loops())
	_add_tongue(tools[Surface.TONGUE], tongue)
	var m := ArrayMesh.new()
	for st: SurfaceTool in tools:
		st.commit(m)
	m.surface_set_material(Surface.STRIPE, _material(_STRIPE_COLOR, 0.42))
	m.surface_set_material(Surface.LACES, _material(_LACE_COLOR, 0.9))
	return m


static func _with_tendon_guard(top: PackedVector3Array) -> PackedVector3Array:
	var out := top.duplicate()
	for k: int in [POINTS / 2 - 1, POINTS / 2]:
		out[k] += Vector3(0.0, _GUARD_RISE_M, _GUARD_RISE_M * _GUARD_LEAN)
	return out


# The tongue's cross-section at each station is an arc band round the front of
# the leg: its outer arc across, then its inner arc back. Swept station to
# station, closed across each end.
static func _add_tongue(st: SurfaceTool, tongue: int) -> void:
	var flopped: bool = tongue == GearModelRegistry.TONGUE_FLOPPED
	var stations: Array[Vector4] = _TONGUE_STATIONS
	if flopped:
		stations = _TONGUE_FLOPPED_STATIONS
	elif tongue == GearModelRegistry.TONGUE_TUCKED:
		stations = _TONGUE_TUCKED_STATIONS
	var sections: Array[PackedVector3Array] = []
	var y0: float = stations[1].x
	var y1: float = stations[stations.size() - 1].x
	var hinge := Vector2(_TONGUE_HINGE_Y, 0.0)
	for station: Vector4 in stations:
		var lean: float = -_TONGUE_LEAN_M * smoothstep(y0, y1, station.x)
		var half: float = deg_to_rad(station.w)
		var section := PackedVector3Array()
		for side: int in 2:
			var r: float = station.y + station.z if side == 0 else station.y
			for j: int in _TONGUE_ARC_POINTS:
				var t: float = float(j) / float(_TONGUE_ARC_POINTS - 1)
				var phi: float = lerpf(-half, half, t if side == 0 else 1.0 - t)
				section.append(Vector3(sin(phi) * r, station.x, -cos(phi) * r + lean))
		if flopped and station.x <= _TONGUE_HINGE_Y:
			hinge.y = -(station.y + station.z)
		sections.append(section)
	if flopped:
		for section: PackedVector3Array in sections:
			_fold(section, hinge)
	for i: int in sections.size() - 1:
		_band(st, sections[i + 1], sections[i])
	_close_band(st, sections[0], true)
	_close_band(st, sections[sections.size() - 1], false)


# Folds a section above the hinge (y, z) forward about the line across x
# through it, by as much of _TONGUE_FLOP_RAD as its height is through the fold.
static func _fold(section: PackedVector3Array, hinge: Vector2) -> void:
	for i: int in section.size():
		var p: Vector3 = section[i]
		var a: float = -_TONGUE_FLOP_RAD * smoothstep(
				hinge.x, hinge.x + _TONGUE_FOLD_M, p.y)
		var dy: float = p.y - hinge.x
		var dz: float = p.z - hinge.y
		section[i] = Vector3(p.x, hinge.x + dy * cos(a) - dz * sin(a),
				hinge.y + dy * sin(a) + dz * cos(a))


# Closes an arc-band section (outer arc, then inner arc back) with the strip
# across it, facing down the sweep at its start or up it at its end.
static func _close_band(st: SurfaceTool, section: PackedVector3Array, start: bool) -> void:
	var n: int = _TONGUE_ARC_POINTS
	for j: int in n - 1:
		var a: Vector3 = section[j]
		var b: Vector3 = section[j + 1]
		var c: Vector3 = section[2 * n - 2 - j]
		var d: Vector3 = section[2 * n - 1 - j]
		if start:
			_panel(st, [a, b, c, d])
		else:
			_panel(st, [a, d, c, b])


static func _center(loop: PackedVector3Array) -> Vector3:
	var sum := Vector3.ZERO
	for p: Vector3 in loop:
		sum += p
	return sum / float(loop.size())


# The quads between two loops, each wound outward.
static func _band(st: SurfaceTool, a: PackedVector3Array, b: PackedVector3Array) -> void:
	for k: int in a.size():
		var k1: int = (k + 1) % a.size()
		_panel(st, [a[k], b[k], b[k1], a[k1]])


# The rungs, spaced evenly along the front's line (the middle of the loops' near ends) from
# the toe cap's edge to the tongue's top, each a bar lying on the line there.
static func _add_laces(st: SurfaceTool, cut_loops: Array[PackedVector3Array]) -> void:
	var front := PackedVector3Array()
	for i: int in range(cut_loops.size() - 1, -1, -1):
		front.append((cut_loops[i][0] + cut_loops[i][POINTS - 1]) * 0.5)
	var lengths := PackedFloat32Array([0.0])
	for i: int in range(1, front.size()):
		lengths.append(lengths[i - 1] + front[i].distance_to(front[i - 1]))
	var from: float = _arc_at(front, lengths, func(p: Vector3) -> bool: return p.z > _LACE_FROM_Z)
	var to: float = _arc_at(front, lengths, func(p: Vector3) -> bool: return p.y > _LACE_TO_Y)
	for r: int in _LACE_RUNGS:
		var at: float = lerpf(from, to, (float(r) + 0.5) / float(_LACE_RUNGS))
		var i: int = 1
		while i < front.size() - 1 and lengths[i] < at:
			i += 1
		var seg: Vector3 = front[i] - front[i - 1]
		var tangent: Vector3 = seg.normalized()
		var p: Vector3 = front[i - 1] + seg * ((at - lengths[i - 1]) / seg.length())
		# Out of the shell: the front line runs toe → tongue, so its normal turns
		# from it toward the toe and up.
		var normal := Vector3(0.0, tangent.z, -tangent.y)
		_bar(st, p, Vector3.RIGHT * _LACE_HALF_W, tangent * _LACE_HALF_T, normal)


# The arc length along `front` where `past` first holds, interpolated.
static func _arc_at(front: PackedVector3Array, lengths: PackedFloat32Array,
		past: Callable) -> float:
	for i: int in range(1, front.size()):
		if past.call(front[i]):
			var a: Vector3 = front[i - 1]
			var b: Vector3 = front[i]
			var lo: float = 0.0
			var hi: float = 1.0
			for _step: int in 20:
				var mid: float = (lo + hi) * 0.5
				if past.call(a.lerp(b, mid)):
					hi = mid
				else:
					lo = mid
			return lerpf(lengths[i - 1], lengths[i], hi)
	return lengths[lengths.size() - 1]


# A box on `centre`: ±`across`, ±`along`, and from `_LACE_SINK` under to
# `_LACE_PROUD` over the surface along `normal`.
static func _bar(st: SurfaceTool, centre: Vector3, across: Vector3, along: Vector3,
		normal: Vector3) -> void:
	var corners := PackedVector3Array()
	for c: int in 8:
		corners.append(centre + across * (1.0 if c & 1 else -1.0)
				+ along * (1.0 if c & 2 else -1.0)
				+ normal * (_LACE_PROUD if c & 4 else -_LACE_SINK))
	# Each face as four corner indices, wound as the shell's faces are.
	for face: Array in [[4, 5, 7, 6], [0, 2, 3, 1], [1, 3, 7, 5], [0, 4, 6, 2],
			[2, 6, 7, 3], [0, 1, 5, 4]]:
		_panel(st, [corners[face[0]], corners[face[1]], corners[face[2]], corners[face[3]]])


# A convex panel, its corners in Godot's winding, lit as one plane.
static func _panel(st: SurfaceTool, corners: PackedVector3Array) -> void:
	var facing := Vector3.ZERO
	for i: int in range(1, corners.size() - 1):
		facing += (corners[i + 1] - corners[0]).cross(corners[i] - corners[0])
	facing = facing.normalized()
	for i: int in range(1, corners.size() - 1):
		for p: Vector3 in [corners[0], corners[i], corners[i + 1]]:
			st.set_uv(Vector2.ZERO)
			st.set_normal(facing)
			st.add_vertex(p)


static func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	BodyRim.apply(mat)
	return mat
