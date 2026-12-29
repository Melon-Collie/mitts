class_name PredictedKnock
extends RefCounted

# The contacts a client's own skater has made on one remote body that the
# snapshots drawing him do not carry yet. A contact steps his velocity at once
# on the host; a prediction run forward from a snapshot older than the contact
# draws him as if untouched. `sum` is what that prediction is missing: each
# contact's push-out, its velocity step, and that step's travel since.
#
# A contact leaves when the snapshots reach its stamp, confirmed or not: the
# host's own account of it takes over there, so one the host never made is let
# go at the round trip with nothing to take back but its travel.

# Contacts held at once: a press reports one a tick, over a window of the
# interpolation delay plus the lead.
const CAPACITY: int = 32
# A contact no snapshot has reached in this long is dropped: the snapshots have
# stopped, and its travel would run on.
const MAX_AGE_S: float = 0.4
# A sample at a contact's own stamp is the body it was resolved against.
const _SAME_INSTANT_S: float = 0.0001

# `sum`'s result. Read before the next call.
var position: Vector3 = Vector3.ZERO
var velocity: Vector3 = Vector3.ZERO

var _stamps: PackedFloat64Array = PackedFloat64Array()
var _seps: PackedVector3Array = PackedVector3Array()
var _dvels: PackedVector3Array = PackedVector3Array()
var _count: int = 0


func _init() -> void:
	_stamps.resize(CAPACITY)
	_seps.resize(CAPACITY)
	_dvels.resize(CAPACITY)


func is_empty() -> bool:
	return _count == 0


# A contact at host time `stamp`: the push-out and velocity step (world space)
# the resolver gave the remote body. Full, the oldest makes room.
func add(stamp: float, sep: Vector3, dvel: Vector3) -> void:
	if _count == CAPACITY:
		_keep(_stamps[0], -INF)
	_stamps[_count] = stamp
	_seps[_count] = sep
	_dvels[_count] = dvel
	_count += 1


func clear() -> void:
	_count = 0


# What a body built from the snapshots `from_ts` and `to_ts` (blended `t` of
# the way to the later; one stamp twice for a body run forward from a single
# snapshot) and carried to `at` is missing. A contact the later snapshot has
# and the earlier has not is in the blend by `t`, so the rest of it is owed.
# `friction` (m/s²) is what he sheds sliding since the first of them: a downed
# body's, or none while he is on his skates.
func sum(from_ts: float, to_ts: float, t: float, at: float, friction: float) -> void:
	position = Vector3.ZERO
	velocity = Vector3.ZERO
	var first: float = at
	for i: int in _count:
		var stamp: float = _stamps[i]
		if stamp <= from_ts or at - stamp <= _SAME_INSTANT_S:
			continue
		var owed: float = 1.0 if stamp > to_ts else 1.0 - t
		position += (_seps[i] + _dvels[i] * (at - stamp)) * owed
		velocity += _dvels[i] * owed
		first = minf(first, stamp)
	var speed: float = velocity.length()
	if friction <= 0.0 or speed < 0.0001:
		return
	var slid: float = minf(at - first, speed / friction)
	var along: Vector3 = velocity / speed
	position -= along * (0.5 * friction * slid * slid)
	velocity -= along * (friction * slid)


# Drops the contacts a snapshot at `from_ts` already carries, and any older
# than MAX_AGE_S at `now`. The caller prunes at its oldest base only.
func prune(from_ts: float, now: float) -> void:
	if _count > 0:
		_keep(from_ts, now - MAX_AGE_S)


# Keeps the contacts stamped after both.
func _keep(after_a: float, after_b: float) -> void:
	var kept: int = 0
	for i: int in _count:
		if _stamps[i] <= after_a or _stamps[i] < after_b:
			continue
		_stamps[kept] = _stamps[i]
		_seps[kept] = _seps[i]
		_dvels[kept] = _dvels[i]
		kept += 1
	_count = kept
