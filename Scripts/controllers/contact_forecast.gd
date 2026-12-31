class_name ContactForecast
extends RefCounted

# Where one remote skater near the local one is on the local one's own tick,
# with what the two of them do to each other in it: run forward from his newest
# snapshot a tick per input of the local skater's the host has still to play,
# each tick laying his own stride, his share of the press (PressRules.press) and
# his share of the contacts the local skater resolved. The live tick, the
# reconcile replay and the drawn body all read this one
# (Scripts/networking/CLAUDE.md, body checks). Owned by his RemoteController,
# stepped by the LocalController; a client's only.
#
# Not modelled: his fall and stagger from a hit the snapshots do not carry yet,
# a third body on him, and his stride turning (RemoteController.stride_from).

# Centers this close (m) are forecast: two skaters closing at full speed over
# the ticks the drawn body takes to ease onto the forecast.
const NEAR_M: float = 3.0
# How long after a contact its event from the host is an echo of what is drawn.
const _ECHO_TICKS: int = 36

var skater: Skater = null
var snapshot: SkaterNetworkState = null
var position: Vector3 = Vector3.ZERO
var velocity: Vector3 = Vector3.ZERO
var active: bool = false

var _remote: RemoteController = null
var _ticks: int = 0
var _stamp: float = 0.0
var _on_live_tick: bool = false
var _live_ticks_since_contact: int = _ECHO_TICKS
var _body: PressBody = PressBody.new()
# His shares of the contacts resolved on inputs the host has not acked, one
# entry an input's contact, oldest first.
var _stamps := PackedFloat64Array()
var _seps := PackedVector3Array()
var _dvels := PackedVector3Array()


func _init(remote: RemoteController) -> void:
	_remote = remote
	skater = remote.skater


# Whether he is forecast for a skater at `from`: near him, or in a fight, whose
# hold reaches further, and heard from recently enough to be worth it.
func wanted(from: Vector3) -> bool:
	var at: Vector3 = position if active else skater.global_position
	var near: bool = Vector2(at.x - from.x, at.z - from.z).length_squared() < NEAR_M * NEAR_M
	return (near or skater.fight_role == FightRules.Role.FIGHTING) and _remote.can_forecast()


# Starts him over from his newest snapshot, as the host had him on the tick it
# played the acked input: the snapshot and the ack are one packet's, so no
# clock comes into it.
func begin() -> void:
	snapshot = _remote.newest_snapshot()
	position = snapshot.position
	velocity = snapshot.velocity
	_ticks = 0
	_on_live_tick = false
	active = true


func end() -> void:
	active = false
	_live_ticks_since_contact = _ECHO_TICKS
	forget_contacts()


# One tick on, for the input stamped `stamp`. `other` is the local skater as
# that tick found him, or null while he cannot be pressed.
func step(other: PressBody, stamp: float) -> void:
	fill_body(_body)
	velocity = _remote.stride_from(snapshot, velocity, _ticks)
	if other != null and can_be_pressed() and not _body.planted \
			and PressRules.touching(_body.gap_to(other)):
		velocity = _remote.pressed_velocity(_body, other, velocity)
	position += velocity * Constants.TICK_DURATION
	_ticks += 1
	_stamp = stamp


# The local skater's live tick has stepped him: he is on that tick, not a tick
# short of it as a replay leaves him.
func mark_on_live_tick() -> void:
	_on_live_tick = true
	_live_ticks_since_contact += 1


# His share of a contact on the tick last stepped.
func take_contact(sep: Vector3, dvel: Vector3) -> void:
	if not active:
		return
	position += sep
	velocity += dvel
	_stamps.append(_stamp)
	_seps.append(sep)
	_dvels.append(dvel)
	_live_ticks_since_contact = 0


# Lays the contacts of the tick last stepped again, on a forecast started over.
func relay_contacts() -> void:
	for i: int in _stamps.size():
		if absf(_stamps[i] - _stamp) <= PredictedState.TS_MATCH_EPSILON:
			position += _seps[i]
			velocity += _dvels[i]


# Drops the contacts of inputs up to `ack`: a snapshot with that ack has them.
func confirm_contacts(ack: float) -> void:
	while not _stamps.is_empty() and _stamps[0] <= ack + PredictedState.TS_MATCH_EPSILON:
		_stamps.remove_at(0)
		_seps.remove_at(0)
		_dvels.remove_at(0)


func forget_contacts() -> void:
	_stamps.clear()
	_seps.clear()
	_dvels.clear()


# The local skater hit him just now, and it is on screen already.
func was_just_hit() -> bool:
	return active and _live_ticks_since_contact < _ECHO_TICKS


# Where his node starts this tick: his own physics step then moves it by his
# velocity, onto the forecast. The controllers run in no fixed order, so his may
# come round before the local one has stepped him, and he stands there already.
func position_before_move() -> Vector3:
	var at: Vector3 = position
	if _on_live_tick:
		at -= velocity * Constants.TICK_DURATION
	_on_live_tick = false
	return at


func can_be_pressed() -> bool:
	return not skater.is_knocked_down and not snapshot.is_ghost and skater.press_cfg != null


# Him as the next tick finds him. His stride is the snapshot's whole, not the
# faded one he skates on: a man leaning on somebody is not about to stop.
func fill_body(out: PressBody) -> void:
	out.position = position
	out.velocity = velocity
	out.radius = skater.collision_radius()
	out.weight = skater.weight
	out.cfg = skater.press_cfg
	out.thrust = skater.press_thrust
	out.hold_decel = skater.press_hold_decel
	out.facing = snapshot.facing
	out.intent = snapshot.move_intent
	out.braking = snapshot.brake_intent
	out.planted = SkaterController.plants_feet(snapshot.shot_state)
	out.posture = SkaterMovementRules.posture_of(snapshot.stance_active, snapshot.hit_committed)
	out.stagger = maxf(snapshot.stagger_timer - _ticks * Constants.TICK_DURATION, 0.0)
