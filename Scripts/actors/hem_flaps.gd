class_name HemFlaps
extends RefCounted

# A garment's tail as a ring of two-segment cloth flaps: from its point on the
# edge it hangs from → bend → hem, each segment a root bone posed in skeleton
# space that the cloth's vertices ride. The skater's jersey below the belt
# (SkaterHemFlaps) and the keeper's below his chest protector
# (KeeperJerseyTail) both hang this way.
#
# A column hangs from its anchor: its rest point carried by the `top` bone, or
# by the `drape` bone in the share `hips_share` gives it, of which `front_share`
# rides the `front` bone instead, where there is one. Its two free points
# (the bend, the hem) are verlet particles in the skeleton's frame, sprung to
# the rest drape turned with the `drape` bone (how stiff the fabric is) and
# driven by gravity less the figure's own acceleration — less the gravity the
# drape is authored hanging under (`authored_up`, turned with the drape), so it
# hangs as built at rest and swings only
# when the pull on it moves off the body's own axis: a start throws the hem
# back, a stop forward. Then, a few times a step, they are held to their
# segment lengths, to their neighbours' spacing round the ring (what makes a
# ring of flaps one garment), each bend and hem to its column's lean round the
# ring as far as `shear_stiffness` asks, the bend to no more than a square
# fold and neither half to above level with the edge it hangs from, and on the
# last iterations pushed out of what they hang over
# (HemColliders) — the segments' midpoints and the faces' between columns too,
# so nothing can pass between two points. A tucked column is held at its
# tucked rest. Each bone is then rolled about its segment to lie across its
# neighbours, so the facing it carries is the cloth's.
#
# `rest[station][column]` is the drape at rest in the frame of the bones'
# rest: station 0 the anchor ring, BEND and HEM the free points (the stations
# between ride the segments and are not simulated).
#
# It runs in C++ where the extension is built (NativeHemFlaps), which reads the
# same bones, steps the same solver and writes the same bones. Change step(),
# _relax(), _write_bones() or a collider and the port changes with them, or
# test_native_hem_flaps_parity.gd fails.

const STATIONS: int = 4
const BEND: int = 2
const HEM: int = 3
# hem_points' samples per column: the bend, the hem, the midpoints of its two
# segments, and the midpoints toward the next column of the bend and the hem.
const POINTS_PER_COLUMN: int = 6

var gravity_m_s2: float = 9.8
# The fabric's spring back to its drape, as a natural frequency, and the share
# of a particle's speed it loses per second — together an underdamped swing that
# settles in about half a second.
var shape_hz: float = 1.6
var damping_per_s: float = 7.0
var ring_stiffness: float = 0.35
# How much of a segment's lean round the ring, off its rest lean, each
# iteration takes back. A hem pushed up toward its bend (a crouch's thighs and
# seat) then flares out from the body rather than sliding round over its
# neighbour's, which shingles the flaps and turns the faces between them over.
var shear_stiffness: float = 0.0
var iterations: int = 3
# Iterations, from the last, that also collide: the earlier ones only settle the
# lengths and spacing the collisions then correct.
var colliding_iterations: int = 2
var margin_m: float = 0.012
var max_step_s: float = 1.0 / 30.0

var columns: int = 0
var rest: Array[PackedVector3Array] = []
# Up, in the rest drape's frame, as it was hung: the rest drape hangs under
# gravity along −`authored_up`.
var authored_up := Vector3.UP
# Per column: how much of the anchor the `drape` bone carries, and whether it
# is tucked in (held at its rest; a lifted column hangs free).
var hips_share := PackedFloat32Array()
var tuck_share := PackedFloat32Array()
# Per column: how much of the drape bone's share of the anchor the front bone
# carries instead (none without one).
var front_share := PackedFloat32Array()
# Set false to run the GDScript reference where the port is built.
var native_enabled: bool = true

var _skeleton: Skeleton3D = null
var _top_bone: int = -1
var _drape_bone: int = -1
var _front_bone: int = -1
var _first_column_bone: int = -1
var _colliders: HemColliders = null
var _native: RefCounted = null
var _bend := PackedVector3Array()
var _hem := PackedVector3Array()
var _bend_prev := PackedVector3Array()
var _hem_prev := PackedVector3Array()
var _anchor := PackedVector3Array()
var _last_dt: float = 0.0
var _started: bool = false


# The skeleton it hangs in: the bone that carries the anchors, the one its rest
# drape turns with, and the first of its flap bones (column k's segments are
# that one + 2k and + 2k + 1); what it drapes over; and the bone that carries
# `front_share` of the drape bone's share of the anchors, or none.
func bind(skeleton: Skeleton3D, top_bone: int, drape_bone: int, first_column_bone: int,
		over: HemColliders, front_bone: int = -1) -> void:
	_skeleton = skeleton
	_top_bone = top_bone
	_drape_bone = drape_bone
	_front_bone = front_bone
	_first_column_bone = first_column_bone
	_colliders = over
	_native = null
	if ClassDB.class_exists(&"NativeHemFlaps"):
		_native = ClassDB.instantiate(&"NativeHemFlaps") as RefCounted
		_native.call("bind", skeleton,
				PackedInt32Array([top_bone, drape_bone, first_column_bone, front_bone]))


# Hands the port the drape, the tunables and the colliders (and restarts it);
# re-run after changing any of them.
func configure_native() -> void:
	if _native == null:
		return
	var drape := PackedVector3Array()
	for station: int in STATIONS:
		drape.append_array(rest[station].slice(0, columns))
	_native.call("configure", drape, hips_share, tuck_share, _front_shares(),
			PackedFloat64Array([gravity_m_s2, shape_hz, ring_stiffness, damping_per_s, margin_m, max_step_s,
					authored_up.x, authored_up.y, authored_up.z, shear_stiffness]),
			PackedInt32Array([iterations, colliding_iterations]))
	_colliders.configure_native(_native)


# Advances the drape by `delta` under the effective gravity `g` (skeleton
# space: gravity less the figure's acceleration) against this frame's bones,
# and writes the flap bones if `write`.
func step(delta: float, g: Vector3, write: bool) -> void:
	if _native != null and native_enabled:
		_native.call("step", delta, g, write)
		return
	var dt: float = minf(delta, max_step_s)
	if dt <= 0.0:
		return
	var top: Transform3D = _skeleton.get_bone_global_pose(_top_bone)
	var tail: Transform3D = _skeleton.get_bone_global_pose(_drape_bone)
	var front: Transform3D = tail if _front_bone < 0 \
			else _skeleton.get_bone_global_pose(_front_bone)
	var fronts: PackedFloat32Array = _front_shares()
	_colliders.update(_skeleton)
	_anchor.resize(columns)
	for k: int in columns:
		var held: Vector3 = (tail * rest[0][k]).lerp(front * rest[0][k], fronts[k])
		_anchor[k] = (top * rest[0][k]).lerp(held, hips_share[k])
	var drape: Basis = tail.basis
	if not _started:
		_start(drape)
	var drive: Vector3 = (g + (drape * authored_up).normalized() * gravity_m_s2) * dt * dt
	var carry: float = exp(-damping_per_s * dt) * (dt / _last_dt if _last_dt > 0.0 else 1.0)
	var pull: float = minf(pow(TAU * shape_hz * dt, 2.0), 1.0)
	for k: int in columns:
		var b: Vector3 = _bend[k]
		_bend[k] += (b - _bend_prev[k]) * carry + drive
		_bend[k] += (_rest_bend(k, drape) - _bend[k]) * pull
		_bend_prev[k] = b
		var h: Vector3 = _hem[k]
		_hem[k] += (h - _hem_prev[k]) * carry + drive
		_hem[k] += (_rest_hem(k, drape) - _hem[k]) * pull
		_hem_prev[k] = h
	_last_dt = dt
	for it: int in iterations:
		_relax(drape, it >= iterations - colliding_iterations)
	for k: int in columns:
		var t: float = tuck_share[k]
		if t > 0.0:
			_bend[k] = _bend[k].lerp(_rest_bend(k, drape), t)
			_hem[k] = _hem[k].lerp(_rest_hem(k, drape), t)
	if write:
		_write_bones(drape)


# front_share, or none a column without a front bone.
func _front_shares() -> PackedFloat32Array:
	if _front_bone >= 0 and front_share.size() == columns:
		return front_share
	var none := PackedFloat32Array()
	none.resize(columns)
	return none


# Where the tail is drawn, skeleton space: POINTS_PER_COLUMN samples a column.
func hem_points() -> PackedVector3Array:
	if _native != null and native_enabled:
		return _native.call("get_points")
	var out := PackedVector3Array()
	for k: int in _bend.size():
		var n: int = (k + 1) % _bend.size()
		out.append(_bend[k])
		out.append(_hem[k])
		out.append((_anchor[k] + _bend[k]) * 0.5)
		out.append((_bend[k] + _hem[k]) * 0.5)
		out.append((_bend[k] + _bend[n]) * 0.5)
		out.append((_hem[k] + _hem[n]) * 0.5)
	return out


func colliders() -> HemColliders:
	return _colliders


# The solver's state as (bend, hem, bend_prev, hem_prev) packed end to end, and
# the last step's dt; the parity test seeds both sides from one.
func get_state() -> PackedVector3Array:
	if _native != null and native_enabled:
		return _native.call("get_state")
	var out := PackedVector3Array(_bend)
	out.append_array(_hem)
	out.append_array(_bend_prev)
	out.append_array(_hem_prev)
	return out


func set_state(state: PackedVector3Array, last_dt: float) -> void:
	if _native != null and native_enabled:
		_native.call("set_state", state, last_dt)
		return
	_bend = state.slice(0, columns)
	_hem = state.slice(columns, 2 * columns)
	_bend_prev = state.slice(2 * columns, 3 * columns)
	_hem_prev = state.slice(3 * columns, 4 * columns)
	_last_dt = last_dt
	_started = true


# Starts it over from its rest drape on the next step.
func restart() -> void:
	_started = false
	configure_native()


func _start(drape: Basis) -> void:
	_bend.resize(columns)
	_hem.resize(columns)
	for k: int in columns:
		_bend[k] = _rest_bend(k, drape)
		_hem[k] = _rest_hem(k, drape)
	_bend_prev = _bend.duplicate()
	_hem_prev = _hem.duplicate()
	_last_dt = 0.0
	_started = true


func _rest_bend(k: int, drape: Basis) -> Vector3:
	return _anchor[k] + drape * (rest[BEND][k] - rest[0][k])


func _rest_hem(k: int, drape: Basis) -> Vector3:
	return _anchor[k] + drape * (rest[HEM][k] - rest[0][k])


func _relax(drape: Basis, collide: bool) -> void:
	for k: int in columns:
		var a: Vector3 = _anchor[k]
		# The upper segment hangs from a fixed point; the lower shares its pull.
		var upper: float = (drape * (rest[BEND][k] - rest[0][k])).length()
		_bend[k] = a + (_bend[k] - a).normalized() * upper
		var lower: float = (drape * (rest[HEM][k] - rest[BEND][k])).length()
		var d: Vector3 = _hem[k] - _bend[k]
		var fix: Vector3 = d * (1.0 - lower / maxf(d.length(), 1e-6)) * 0.5
		_bend[k] += fix
		_hem[k] -= fix
	for k: int in columns:
		var n: int = (k + 1) % columns
		var fix_bend: Vector3 = _spacing(_bend[k], _bend[n],
				(drape * (rest[BEND][n] - rest[BEND][k])).length())
		_bend[k] += fix_bend
		_bend[n] -= fix_bend
		var fix_hem: Vector3 = _spacing(_hem[k], _hem[n],
				(drape * (rest[HEM][n] - rest[HEM][k])).length())
		_hem[k] += fix_hem
		_hem[n] -= fix_hem
	if shear_stiffness > 0.0:
		# The bend first, held to where its drape hangs it round the ring: a
		# thigh under the tail pushes it sideways off itself as much as up, and
		# unheld the whole ring turns round the belt. Round the drape's own
		# ring, not the anchors': the chest and the hips carry those in shares
		# that change round the body, and a lean tips that ring out of level,
		# where a column's own hang reads as lean.
		for k: int in columns:
			var p: int = (k + columns - 1) % columns
			var n: int = (k + 1) % columns
			var along: Vector3 = (drape * (rest[0][n] - rest[0][p])).normalized()
			_bend[k] -= along * (_bend[k] - _rest_bend(k, drape)).dot(along) * shear_stiffness
		for k: int in columns:
			var p: int = (k + columns - 1) % columns
			var n: int = (k + 1) % columns
			var along: Vector3 = (_bend[n] - _bend[p]).normalized()
			var rest_along: Vector3 = (drape * (rest[BEND][n] - rest[BEND][p])).normalized()
			var lean: float = (_hem[k] - _bend[k]).dot(along) \
					- (drape * (rest[HEM][k] - rest[BEND][k])).dot(rest_along)
			_hem[k] -= along * lean * shear_stiffness
	# The bend folds no further than square: past it the hem tucks up under
	# the upper segment, where its spring to the drape pulls straight along
	# the lower one and never swings it back down.
	for k: int in columns:
		var upper: float = (drape * (rest[BEND][k] - rest[0][k])).length()
		var lower: float = (drape * (rest[HEM][k] - rest[BEND][k])).length()
		var square: float = sqrt(upper * upper + lower * lower)
		var away: Vector3 = _hem[k] - _anchor[k]
		var reach: float = away.length()
		if reach < square and reach > 1e-6:
			_hem[k] = _anchor[k] + away * (square / reach)
	# Neither half rises past level with the edge it hangs from: the ring is
	# widest there and narrower again above, so its spacing holds a tail thrown
	# up over the trunk as it holds one hanging, and nothing brings it down.
	var up: Vector3 = (drape * authored_up).normalized()
	for k: int in columns:
		_bend[k] = _anchor[k] + _held_down(_bend[k] - _anchor[k], up,
				drape * (rest[BEND][k] - rest[0][k]))
		_hem[k] = _bend[k] + _held_down(_hem[k] - _bend[k], up,
				drape * (rest[HEM][k] - rest[BEND][k]))
	if not collide:
		return
	for k: int in columns:
		var a: Vector3 = _anchor[k]
		_bend[k] = _colliders.push_out(_bend[k], margin_m)
		_hem[k] = _colliders.push_out(_hem[k], margin_m)
		var m: Vector3 = (a + _bend[k]) * 0.5
		_bend[k] += (_colliders.push_out(m, margin_m) - m) * 2.0
		m = (_bend[k] + _hem[k]) * 0.5
		var push: Vector3 = _colliders.push_out(m, margin_m) - m
		_bend[k] += push
		_hem[k] += push
	for k: int in columns:
		var n: int = (k + 1) % columns
		var m: Vector3 = (_bend[k] + _bend[n]) * 0.5
		var push: Vector3 = _colliders.push_out(m, margin_m) - m
		_bend[k] += push
		_bend[n] += push
		m = (_hem[k] + _hem[n]) * 0.5
		push = _colliders.push_out(m, margin_m) - m
		_hem[k] += push
		_hem[n] += push


# A segment `along` that points above level laid level, at its length, out
# the way it points (the way its rest `hangs`, pointing straight up).
func _held_down(along: Vector3, up: Vector3, hangs: Vector3) -> Vector3:
	var rise: float = along.dot(up)
	if rise <= 0.0:
		return along
	var flat: Vector3 = along - up * rise
	if flat.length_squared() < 1e-12:
		flat = hangs - up * hangs.dot(up)
	return flat.normalized() * along.length()


# The move toward `b` that `a` takes (and `b` the opposite) to close part of
# their gap's departure from `rest_len`.
func _spacing(a: Vector3, b: Vector3, rest_len: float) -> Vector3:
	var d: Vector3 = b - a
	return d * (1.0 - rest_len / maxf(d.length(), 1e-6)) * 0.5 * ring_stiffness


func _write_bones(drape: Basis) -> void:
	for k: int in columns:
		var p: int = (k + columns - 1) % columns
		var n: int = (k + 1) % columns
		_write_segment(k, 0, _anchor[k], _bend[k], rest[0][k], rest[BEND][k],
				_anchor[n] + _bend[n] - _anchor[p] - _bend[p],
				rest[0][n] + rest[BEND][n] - rest[0][p] - rest[BEND][p], drape)
		_write_segment(k, 1, _bend[k], _hem[k], rest[BEND][k], rest[HEM][k],
				_bend[n] + _hem[n] - _bend[p] - _hem[p],
				rest[BEND][n] + rest[HEM][n] - rest[BEND][p] - rest[HEM][p], drape)


# A segment's bone: the rest drape turned about its top so its rest direction
# points along the simulated one, with its top moved to the simulated top. The
# turn is the shortest arc as an axis and an angle, so it goes to nothing as
# the two line up — Quaternion(from, to) snaps to none under a quarter degree.
# Then it is rolled about the segment until the rest drape's line across it
# (`rest_across`, from the column before to the one after) lies along the
# simulated one (`across`): the cloth's faces are lit by the facing their
# bones carry, and the shortest arc alone leaves a column that its neighbours
# have swung round facing where it did at rest.
func _write_segment(k: int, joint: int, top: Vector3, bottom: Vector3, rest_top: Vector3,
		rest_bottom: Vector3, across: Vector3, rest_across: Vector3, drape: Basis) -> void:
	var from: Vector3 = (drape * (rest_bottom - rest_top)).normalized()
	var to: Vector3 = (bottom - top).normalized()
	var axis: Vector3 = from.cross(to)
	var sin_a: float = axis.length()
	var turn := Basis.IDENTITY
	if sin_a > 1e-9:
		turn = Basis(axis / sin_a, atan2(sin_a, from.dot(to)))
	elif from.dot(to) < 0.0:
		turn = Basis(Quaternion(from, to))
	var basis: Basis = turn * drape
	var was: Vector3 = basis * rest_across
	was -= to * was.dot(to)
	var now: Vector3 = across - to * across.dot(to)
	if was.length_squared() > 1e-10 and now.length_squared() > 1e-10:
		basis = Basis(to, atan2(to.dot(was.cross(now)), was.dot(now))) * basis
	_skeleton.set_bone_pose(_first_column_bone + k * 2 + joint, Transform3D(basis, top - basis * rest_top))
