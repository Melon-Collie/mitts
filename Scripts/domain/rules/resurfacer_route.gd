class_name ResurfacerRoute
extends RefCounted

# One resurfacer's drive: out of the tunnel, onto the ice, round its laps and
# back out of the door, as a polyline with the time it reaches each point.
#
# The sheet is cut into LANES_PER_SIDE lanes a side, which pair up into
# concentric rings. The lead machine drives the two outer rings and the second
# the three inner ones, both the same way round, so neither ever meets the
# other head on. A machine joins each ring at a seam on the door's side of the
# rink, drives it once round to the same seam and steps in to the next, so
# every ring is driven whole.
#
# Built with the door on the -Z end at +x and mirrored onto wherever the door
# is. Points are (x, z) packed as Vector2(x, y), in metres.

const LANES_PER_SIDE: int = 5
# Each machine's first ring and how many it drives, working inward; ring 0 is
# the one along the boards.
const FIRST_RING: PackedInt32Array = [0, 2]
const RING_COUNT: PackedInt32Array = [2, 3]
# How far behind the door's line each machine waits, by its rear axle: the
# lead's nose just inside the tunnel mouth, the second a length behind. The
# lead is back first and parks at the deeper of the two.
const TUNNEL_START_M: PackedFloat32Array = [8.4, 13.9]
const TUNNEL_END_M: PackedFloat32Array = [13.9, 8.4]
# The door's line to where a machine starts or stops turning, so it is square
# to the opening while its hull is in it.
const DOOR_RUN_M: float = 2.2

const WHEELBASE_M: float = 2.4
const WIPE_OVERLAP_M: float = 0.12
# The tightest a ring's corner is driven. The innermost rings are narrower than
# twice this and turn as tight as they are wide.
const TURN_RADIUS_M: float = 2.0
const ENTRY_TURN_RADIUS_M: float = 2.5
# Where each machine joins its first ring, as z along the side boards with the
# door at -z, and how far each step in to its next ring runs on toward the
# door. The innermost ring's straight ends 17 m from centre, so the second
# machine's three seams fit short of that.
const FIRST_SEAM_Z: PackedFloat32Array = [-8.0, -7.0]
const SEAM_STEP_M: PackedFloat32Array = [7.0, 5.0]

const SAMPLE_STEP_M: float = 0.4
# A turn of this radius or wider is driven at full speed; a tighter one slows
# with the square root of its radius, as a constant side load would have it.
const FULL_SPEED_RADIUS_M: float = 4.5
const MIN_SPEED_SHARE: float = 0.4
const TUNNEL_SPEED_SHARE: float = 0.3
# Distance over which a machine gains or sheds its whole cruising speed.
const SPEED_CHANGE_M: float = 9.0

var points := PackedVector2Array()
var arcs := PackedFloat32Array()
var times := PackedFloat32Array()


func length() -> float:
	return arcs[arcs.size() - 1]


func duration() -> float:
	return times[times.size() - 1]


# Distance driven `t` seconds after the crew starts.
func arc_at(t: float) -> float:
	var last: int = times.size() - 1
	if t <= times[0]:
		return 0.0
	if t >= times[last]:
		return arcs[last]
	var i: int = times.bsearch(t) - 1
	var span: float = times[i + 1] - times[i]
	var share: float = 0.0 if span <= 0.0 else (t - times[i]) / span
	return lerpf(arcs[i], arcs[i + 1], share)


# When the machine has driven `arc` metres.
func time_at(arc: float) -> float:
	var last: int = arcs.size() - 1
	if arc <= 0.0:
		return times[0]
	if arc >= arcs[last]:
		return times[last]
	var i: int = arcs.bsearch(arc) - 1
	var span: float = arcs[i + 1] - arcs[i]
	var share: float = 0.0 if span <= 0.0 else (arc - arcs[i]) / span
	return lerpf(times[i], times[i + 1], share)


# The point `arc` metres along the drive. Past either end the first or last
# stretch runs on straight, which is what lets an axle lead the one that
# follows the route.
func point_at(arc: float) -> Vector2:
	var last: int = arcs.size() - 1
	if arc <= 0.0:
		return points[0] + (points[0] - points[1]).normalized() * -arc
	if arc >= arcs[last]:
		return points[last] + (points[last] - points[last - 1]).normalized() \
				* (arc - arcs[last])
	var i: int = arcs.bsearch(arc) - 1
	var span: float = arcs[i + 1] - arcs[i]
	var share: float = 0.0 if span <= 0.0 else (arc - arcs[i]) / span
	return points[i].lerp(points[i + 1], share)


# Width of one lane: what a pass must clean for the rings to leave nothing.
static func lane_width(rink_width: float) -> float:
	return rink_width / float(2 * LANES_PER_SIDE)


# Width a pass cleans: a lane, and a share of each neighbour's.
static func wipe_width(rink_width: float) -> float:
	return lane_width(rink_width) + 2.0 * WIPE_OVERLAP_M


# Both machines' drives, the lead first. `door` is the door's centre on the
# end boards' line; the last machine is back in the tunnel at `duration_s`.
static func build_crew(rink_width: float, rink_length: float, corner_radius: float,
		door: Vector2, duration_s: float) -> Array[ResurfacerRoute]:
	var half_w: float = rink_width * 0.5
	var half_l: float = rink_length * 0.5
	var lane: float = lane_width(rink_width)
	var door_x: float = absf(door.x)
	var crew: Array[ResurfacerRoute] = []
	var slowest: float = 0.0
	for machine: int in FIRST_RING.size():
		var route := ResurfacerRoute.new()
		var pts := PackedVector2Array()
		var seam_z: float = FIRST_SEAM_Z[machine]
		var first_x: float = half_w - (FIRST_RING[machine] + 0.5) * lane
		# Out of the tunnel, up the ice inside the first ring and over onto it.
		pts.append(Vector2(door_x, -half_l - TUNNEL_START_M[machine]))
		var inside := Vector2(door_x, -half_l + DOOR_RUN_M)
		var up_leg := Vector2(first_x - 2.0 * ENTRY_TURN_RADIUS_M, seam_z)
		_append_hermite(pts, inside, Vector2(0.0, 1.0), up_leg, Vector2(0.0, 1.0))
		_append_arc(pts, Vector2(first_x - ENTRY_TURN_RADIUS_M, seam_z),
				ENTRY_TURN_RADIUS_M, PI, 0.0)
		for k: int in RING_COUNT[machine]:
			var inset: float = (FIRST_RING[machine] + k + 0.5) * lane
			if k > 0:
				var next_seam: float = seam_z - SEAM_STEP_M[machine]
				_append_hermite(pts, pts[pts.size() - 1], Vector2(0.0, -1.0),
						Vector2(half_w - inset, next_seam), Vector2(0.0, -1.0))
				seam_z = next_seam
			_append_ring(pts, half_w - inset, half_l - inset,
					maxf(corner_radius - inset, minf(TURN_RADIUS_M, half_w - inset)),
					seam_z)
		_append_hermite(pts, pts[pts.size() - 1], Vector2(0.0, -1.0),
				inside, Vector2(0.0, -1.0))
		pts.append(Vector2(door_x, -half_l - TUNNEL_END_M[machine]))
		route.points = pts
		route._measure()
		slowest = maxf(slowest, route.duration())
		crew.append(route)
	var flip := Vector2(signf(door.x) if door.x != 0.0 else 1.0,
			-signf(door.y) if door.y != 0.0 else 1.0)
	for route: ResurfacerRoute in crew:
		for i: int in route.points.size():
			route.points[i] *= flip
			route.times[i] *= duration_s / slowest
	return crew


# Fills `arcs`, and `times` for a cruising speed of 1 m/s: build_crew scales
# both machines' clocks by one factor, so they cruise alike.
func _measure() -> void:
	var count: int = points.size()
	arcs.resize(count)
	times.resize(count)
	arcs[0] = 0.0
	for i: int in range(1, count):
		arcs[i] = arcs[i - 1] + points[i].distance_to(points[i - 1])
	var speeds := PackedFloat32Array()
	speeds.resize(count)
	for i: int in count:
		var share: float = 1.0
		if i > 0 and i < count - 1:
			share = clampf(sqrt(_turn_radius(points[i - 1], points[i], points[i + 1])
					/ FULL_SPEED_RADIUS_M), MIN_SPEED_SHARE, 1.0)
		speeds[i] = share
	speeds[0] = TUNNEL_SPEED_SHARE
	speeds[count - 1] = TUNNEL_SPEED_SHARE
	# v² may change by 1 over SPEED_CHANGE_M: once forward for the pull away,
	# once back for the braking.
	for i: int in range(1, count):
		speeds[i] = minf(speeds[i], sqrt(speeds[i - 1] * speeds[i - 1]
				+ (arcs[i] - arcs[i - 1]) / SPEED_CHANGE_M))
	for i: int in range(count - 2, -1, -1):
		speeds[i] = minf(speeds[i], sqrt(speeds[i + 1] * speeds[i + 1]
				+ (arcs[i + 1] - arcs[i]) / SPEED_CHANGE_M))
	times[0] = 0.0
	for i: int in range(1, count):
		times[i] = times[i - 1] + (arcs[i] - arcs[i - 1]) \
				/ ((speeds[i] + speeds[i - 1]) * 0.5)


# Radius of the circle through three consecutive points; INF on a straight.
static func _turn_radius(a: Vector2, b: Vector2, c: Vector2) -> float:
	var cross: float = absf((b - a).cross(c - b))
	if cross < 1e-6:
		return INF
	return a.distance_to(b) * b.distance_to(c) * a.distance_to(c) / (2.0 * cross)


# One whole ring, clockwise seen from above with +x right and +z up, from the
# seam on its +x side and back to it. `from` is already the seam.
static func _append_ring(pts: PackedVector2Array, half_x: float, half_z: float,
		radius: float, seam_z: float) -> void:
	var cx: float = half_x - radius
	var cz: float = half_z - radius
	_append_line(pts, Vector2(half_x, seam_z), Vector2(half_x, -cz))
	_append_arc(pts, Vector2(cx, -cz), radius, 0.0, -PI * 0.5)
	_append_line(pts, Vector2(cx, -half_z), Vector2(-cx, -half_z))
	_append_arc(pts, Vector2(-cx, -cz), radius, -PI * 0.5, -PI)
	_append_line(pts, Vector2(-half_x, -cz), Vector2(-half_x, cz))
	_append_arc(pts, Vector2(-cx, cz), radius, PI, PI * 0.5)
	_append_line(pts, Vector2(-cx, half_z), Vector2(cx, half_z))
	_append_arc(pts, Vector2(cx, cz), radius, PI * 0.5, 0.0)
	_append_line(pts, Vector2(half_x, cz), Vector2(half_x, seam_z))


# Each appender leaves out its first point, which the piece before it ended on.
static func _append_line(pts: PackedVector2Array, from: Vector2, to: Vector2) -> void:
	var steps: int = maxi(1, ceili(from.distance_to(to) / SAMPLE_STEP_M))
	if from.is_equal_approx(to):
		return
	for i: int in range(1, steps + 1):
		pts.append(from.lerp(to, float(i) / float(steps)))


static func _append_arc(pts: PackedVector2Array, center: Vector2, radius: float,
		a0: float, a1: float) -> void:
	var steps: int = maxi(2, ceili(absf(a1 - a0) * radius / SAMPLE_STEP_M))
	for i: int in range(1, steps + 1):
		var a: float = lerpf(a0, a1, float(i) / float(steps))
		pts.append(center + Vector2(cos(a), sin(a)) * radius)


# A cubic that leaves `from` along `from_dir` and arrives at `to` along
# `to_dir`, both tangents as long as the chord.
static func _append_hermite(pts: PackedVector2Array, from: Vector2, from_dir: Vector2,
		to: Vector2, to_dir: Vector2) -> void:
	if pts.is_empty() or not pts[pts.size() - 1].is_equal_approx(from):
		pts.append(from)
	var chord: float = from.distance_to(to)
	var steps: int = maxi(2, ceili(chord * 1.3 / SAMPLE_STEP_M))
	for i: int in range(1, steps + 1):
		pts.append(_hermite(from, from_dir * chord, to, to_dir * chord,
				float(i) / float(steps)))


static func _hermite(p0: Vector2, m0: Vector2, p1: Vector2, m1: Vector2,
		t: float) -> Vector2:
	var t2: float = t * t
	var t3: float = t2 * t
	return p0 * (2.0 * t3 - 3.0 * t2 + 1.0) + m0 * (t3 - 2.0 * t2 + t) \
			+ p1 * (-2.0 * t3 + 3.0 * t2) + m1 * (t3 - t2)
