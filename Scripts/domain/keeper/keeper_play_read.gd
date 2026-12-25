class_name KeeperPlayRead
extends RefCounted

const _PhysicsConstants: GDScript = preload("res://Scripts/game/constants.gd")

# What he sees of the play before a shot: the puck where he last read it,
# carried on along the motion he read it with, the skaters it could be passed
# to, and where a pass he sees will be met. Pure, stepped at the tick, in the
# net's frame (x across, z back into the net).
#
# His read of the play lags it by his leg read (`delay_s`, the tier's), so a
# puck that holds its line is seen where it is, and one that changes direction
# is seen going the old way until the read catches up: a deke beats him by
# exactly his read. A loose puck is carried on along its own motion; a carried
# one along its own motion too, as it moves about its carrier, but no further
# from the carrier's body, carried on along its skating, than the carrier
# reaches. A wind-up is read the same way, late by his
# read. How long he has held his eyes on the puck on a stick of theirs is what
# primes the save (`primed`).

# How far across from his body a carrier gets the puck either side: the live
# skater's furthest pull on average (test_keeper_reads_the_carriers_reach.gd).
const CARRIER_REACH_M: float = 1.33
# How fast a carrier's blade takes the puck across his body: the live skater's
# blade (test_keeper_reads_the_carriers_reach.gd).
const BLADE_M_S: float = 10.0
# The longest read any tier has, kept at the physics tick.
const MOST_S: float = 0.6
const TICK_HZ: float = _PhysicsConstants.PHYSICS_TICK
# How close to a pass's lane a defender's stick takes it away: a stick's length.
const LANE_REACH_M: float = GameRules.DEFAULT_STICK_LENGTH_M
# A puck on a stick of theirs held in his eyes this long has the save
# programmed before the release: the quiet-eye read (Panchuk & Vickers, a
# fixation on the puck and stick, the save prepared during it and executed
# ballistically).
const PRIME_S: float = 0.40
# His gaze pursues the puck at up to this (smooth pursuit holds a moving
# target to about 60°/s), and holds it while the puck stays within the window
# of its line: the quiet eye's fixation, a gaze held within 3° of its target
# (Vickers). A puck that gets out of it (a stickhandle, a deke, a hard cut
# swung across faster for long enough) breaks the look, and it starts over
# from the saccade that catches it up.
const PURSUIT_RAD_S: float = deg_to_rad(60.0)
const LOOK_WINDOW_RAD: float = deg_to_rad(3.0)
# Finding who a pass goes to: the eyes' latency before they leave the puck for
# him, a saccade's to a target not known beforehand (about 200 ms).
const FIND_S: float = 0.20
const NO_CARRIER := Vector2(INF, INF)

var delay_s: float = GameRules.DEFAULT_GOALIE_REACTION_DELAY_S
var primed_delay_s: float = GoalieSkillProfile.hard().prearmed_reaction_delay_s

# The puck as he reads it, and its motion; whether he sees the shooter winding
# up with it on his blade, and for how long he has watched that.
var puck := Vector2.ZERO
var motion := Vector2.ZERO
# Whether he sees it loose: a pass he has not yet seen caught is still one.
var loose: bool = true
# Whether he sees it carried by one of theirs, who can shoot it now; and the
# carrier's body as he reads it, carried on as the puck is (NO_CARRIER loose).
var theirs: bool = false
var carrier := NO_CARRIER
var winding_up: bool = false
# How long he has held the puck on a stick of theirs in his eyes, unbroken by
# its getting out of his gaze or behind a body (GoalieScreenRules).
var watched_s: float = 0.0
# Where his eyes are, in the same frame: his own place, set by his controller.
var eyes := Vector2.ZERO
# The attackers off the puck it could be passed to, through a lane no defender's
# stick reaches, in front of the goal line and inside the blue line.
var receivers := PackedVector2Array()
# A loose puck's line read to the first opposing stick it reaches before it
# stops (GoaliePassRead): where that stick meets it, and in how long; none,
# it meets no one.
var meets: bool = false
var meet := Vector2.ZERO
var meet_s: float = INF
# Whether he sees a pass go to a stick he is still looking round for.
var seeks: bool = false
# Whether that stick is loaded for a one-timer, and in how long the puck is on
# it to be struck: its closest to him, past where his reach first meets it.
var meet_loaded: bool = false
var strike_s: float = INF

var _reception := GoaliePassRead.Reception.new()
var _sticks := PackedVector3Array()

# What he has watched, a tick a sample, oldest overwritten.
var _at := PackedVector2Array()
var _moving := PackedVector2Array()
var _bodies := PackedVector2Array()
var _winding := PackedByteArray()
var _loose := PackedByteArray()
var _theirs := PackedByteArray()
var _hidden := PackedByteArray()
# Where his gaze is, the bearing from his eyes; NAN with nothing to hold.
var _gaze: float = NAN
var _head: int = -1
# How many ticks behind the newest sample his read is.
var _lag: int = 0
var _count: int = 0


func _init() -> void:
	var ticks: int = ceili(MOST_S * TICK_HZ) + 1
	_at.resize(ticks)
	_bodies.resize(ticks)
	_moving.resize(ticks)
	_winding.resize(ticks)
	_loose.resize(ticks)
	_theirs.resize(ticks)
	_hidden.resize(ticks)


func reset() -> void:
	_gaze = NAN
	_head = -1
	_count = 0
	receivers.clear()
	winding_up = false
	watched_s = 0.0
	meets = false
	seeks = false
	theirs = false
	carrier = NO_CARRIER


# One tick's look at the puck at `at` moving at `moving`, carried by a skater
# at `carrier_at` (NO_CARRIER loose), one of theirs (`carrier_theirs`), winding
# up a shot with it (`winding`), a body between it and his eyes (`hidden`), and
# what he reads from what he has watched.
func step(dt: float, at: Vector2, moving: Vector2, winding: bool = false, carrier_at: Vector2 = NO_CARRIER,
		carrier_theirs: bool = false, hidden: bool = false) -> void:
	var size: int = _at.size()
	_head = (_head + 1) % size
	_at[_head] = at
	_moving[_head] = moving
	_bodies[_head] = carrier_at
	_winding[_head] = 1 if winding else 0
	_loose[_head] = 1 if carrier_at == NO_CARRIER else 0
	_theirs[_head] = 1 if carrier_theirs else 0
	_hidden[_head] = 1 if hidden else 0
	_count = mini(_count + 1, size)
	_lag = mini(ceili(delay_s / maxf(dt, 1e-6) - 1e-6), _count - 1)
	var seen: int = (_head - _lag + size) % size
	motion = _moving[seen]
	puck = _at[seen] + motion * (_lag * dt)
	winding_up = _winding[seen] == 1
	loose = _loose[seen] == 1
	theirs = not loose and _theirs[seen] == 1
	carrier = NO_CARRIER if loose else _bodies[seen] + motion * (_lag * dt)
	var before_last: int = (seen - 2 + size) % size
	if not loose and _lag + 2 < _count and _loose[before_last] == 0:
		var own: Vector2 = (_at[seen] - _at[before_last]) / (2.0 * dt)
		puck = carrier + (_at[seen] + own * (_lag * dt) - carrier).limit_length(CARRIER_REACH_M)
	var in_sight: bool = _hidden[seen] == 0
	watched_s = watched_s + dt if theirs and in_sight and _lag + 1 < _count and _gaze_holds(_at[seen], dt) else 0.0
	if not theirs or not in_sight:
		_gaze = NAN


# His gaze one tick on toward the puck at `at`, at his pursuit's speed;
# whether it still holds it. Lost, it is caught up again by a saccade.
func _gaze_holds(at: Vector2, dt: float) -> bool:
	var line: Vector2 = at - eyes
	if line.length_squared() < 1e-6:
		return true
	var bearing: float = line.angle()
	if is_nan(_gaze):
		_gaze = bearing
	var off: float = angle_difference(_gaze, bearing)
	_gaze += clampf(off, -PURSUIT_RAD_S * dt, PURSUIT_RAD_S * dt)
	if absf(angle_difference(_gaze, bearing)) <= LOOK_WINDOW_RAD:
		return true
	_gaze = bearing
	return false


# Whether he has held the puck in his eyes long enough to have the save
# programmed.
func primed() -> bool:
	return watched_s >= PRIME_S


# How long his legs take to answer a shot released now.
func legs_s() -> float:
	return minf(delay_s, primed_delay_s) if primed() else delay_s


# The attackers off the puck (`attackers`) a pass from it could reach, given
# the defenders (`defenders`), both in the net's frame.
func read_receivers(attackers: PackedVector2Array, defenders: PackedVector2Array) -> void:
	receivers.clear()
	var blue: float = GameRules.GOAL_LINE_Z - GameRules.BLUE_LINE_Z
	for a: Vector2 in attackers:
		if a.y >= 0.0 or -a.y > blue:
			continue
		if _lane_open(puck, a, defenders):
			receivers.append(a)


# Where the puck, while he sees it loose, is met by the first of the opposing
# skaters at `attackers` its line reaches before it stops; one it is going
# away from (its passer) it does not. A puck on its way into his net is a shot,
# whosever stick stands in front of it: it goes to nobody. `loaded` is 1 for each of them wound up
# for a one-timer (none given, nobody is).
func read_pass(attackers: PackedVector2Array, loaded := PackedByteArray()) -> void:
	meets = false
	seeks = false
	meet_s = INF
	meet_loaded = false
	strike_s = INF
	if not loose or _goes_in():
		return
	_sticks.clear()
	for a: Vector2 in attackers:
		_sticks.append(Vector3(a.x, 0.0, a.y))
	var from := Vector3(puck.x, 0.0, puck.y)
	if not GoaliePassRead.find_reception(from, Vector3(motion.x, 0.0, motion.y), _sticks, LANE_REACH_M, INF,
			_reception):
		return
	var speed: float = motion.length()
	var along: float = speed * _reception.time
	var decel: float = GameRules.PUCK_ICE_DECEL_M_S2
	var slides: float = speed * speed * 0.5 / decel
	if along > slides:
		return
	if not _found(Vector2(_reception.point.x, _reception.point.z)):
		seeks = true
		return
	meets = true
	meet = Vector2(_reception.point.x, _reception.point.z)
	meet_s = _slides_in(along, speed)
	meet_loaded = _reception.receiver < loaded.size() and loaded[_reception.receiver] == 1
	strike_s = _slides_in(speed * _reception.pass_time, speed)


# Whether the puck as he sees it slides over his goal line between the posts.
func _goes_in() -> bool:
	if puck.y >= 0.0 or motion.y <= 0.0:
		return false
	var to_line: Vector2 = motion * (-puck.y / motion.y)
	return absf(puck.x + to_line.x) <= GameRules.NET_HALF_WIDTH \
			and to_line.length() <= motion.length_squared() * 0.5 / GameRules.PUCK_ICE_DECEL_M_S2


# Whether he has looked round to the stick at `at` a pass goes to. A goalie's
# eyes lead his feet: once his read has the pass off the passer's stick (or off
# a touch that turned it) they leave that spot for the receiver, his head
# turning with them. A stick in the look he already has he need not look for;
# past the history kept, he has found it.
func _found(at: Vector2) -> bool:
	var size: int = _at.size()
	var seen: int = _count - 1 - _lag
	var since: int = 0
	while since < seen:
		var before: int = (_head - _lag - since - 1 + 2 * size) % size
		if _loose[before] == 0 or absf(_moving[before].angle_to(motion)) > LOOK_WINDOW_RAD:
			break
		since += 1
	if since == seen and _count == size:
		return true
	var left: Vector2 = _at[(_head - _lag - since + 2 * size) % size]
	var swing: float = absf((left - eyes).angle_to(at - eyes))
	return swing <= LOOK_WINDOW_RAD or float(since) / TICK_HZ >= FIND_S + swing / KeeperLook.TURN_RAD_S


# How long a puck sliding at `speed` takes over `along`, as far as it slides.
static func _slides_in(along: float, speed: float) -> float:
	var decel: float = GameRules.PUCK_ICE_DECEL_M_S2
	return (speed - sqrt(maxf(speed * speed - 2.0 * decel * along, 0.0))) / decel


static func _lane_open(from: Vector2, to: Vector2, defenders: PackedVector2Array) -> bool:
	var lane: Vector2 = to - from
	var length_sq: float = lane.length_squared()
	for d: Vector2 in defenders:
		var t: float = clampf((d - from).dot(lane) / length_sq, 0.0, 1.0) if length_sq > 1e-8 else 0.0
		if d.distance_to(from + lane * t) <= LANE_REACH_M:
			return false
	return true


# His read and the history it is read from, on the wire (KeeperWire): places
# anywhere on the rink in 32 bits. The receivers and the pass's meeting are read
# afresh each time, and the reads' delays are the tier's.
func wire(w: KeeperWire) -> void:
	puck = w.v2_32(puck, KeeperWire.MM)
	motion = w.v2_16(motion, KeeperWire.SPEED)
	loose = w.bit(loose)
	theirs = w.bit(theirs)
	carrier = w.v2_32(carrier, KeeperWire.MM)
	winding_up = w.bit(winding_up)
	watched_s = w.s32(watched_s, KeeperWire.MS)
	eyes = w.v2_16(eyes, KeeperWire.MM)
	w.v2s_32(_at, KeeperWire.MM)
	w.v2s_16(_moving, KeeperWire.SPEED)
	w.v2s_32(_bodies, KeeperWire.MM)
	w.flags(_winding)
	w.flags(_loose)
	w.flags(_theirs)
	w.flags(_hidden)
	_gaze = w.s32(_gaze, KeeperWire.ANGLE)
	_head = w.s8(_head)
	_count = w.s8(_count)
