class_name SkaterAgentOneTouch
extends RefCounted

# One bot's one-touch (AIOneTouchRead), read every physics tick while he chases
# a loose puck: with an opponent's stick due on it before he could catch it and
# move it, he swings through it instead. Owns the swing: whether it is on, the
# line it is on and where the blade is sent.

# How near the blade a puck is touched (PuckController.PICKUP_RADIUS;
# test_bot_one_touch.gd holds the pair).
const TOUCH_M: float = 0.5
# How high over the blade a swing takes a hopping puck
# (PuckController.HIT_REACH_UP_M; the same test holds it).
const REACH_UP_M: float = 0.35
# The blade is drawn this far back off the strike point along the swing's line:
# clear of the touch until the swing, and far enough for the blade to be at pace
# when it gets there (Skater.SWING_SMOOTH_S of travel at the hands' speed).
const BACKSWING_M: float = 1.0
# And is sent this far through it.
const FOLLOW_M: float = 0.7
# A blade drawn back nearer his body than this is in his feet.
const MIN_BACK_M: float = 0.6
# The read is made this close to the touch: any earlier and the men it is read
# off have time to be somewhere else.
const HORIZON_S: float = 0.35
# The button stays down this long past the touch the swing was timed for.
const FOLLOW_S: float = 0.15
# A puck already travelling within this cosine of the strike's line is left to
# run: the drawn-back blade would stand in its way.
const ALREADY_GOING_COS: float = 0.5
const _STRIKE_SAMPLES: int = 5

# The blade's target while a swing is on.
var blade_target: Vector3 = Vector3.INF
var swinging: bool = false

var _peer_id: int = -1
var _team_id: int = -1
var _team_id_by_peer: Dictionary = {}
var _caps_by_peer: Dictionary = {}
var _line: Vector3 = Vector3.ZERO
var _sweeping: bool = false
# The sweep's end, off his body.
var _follow_rel: Vector3 = Vector3.ZERO
var _left_s: float = 0.0
var _pressed: bool = false
# His hands' error (BotSkillProfile.strike_aim_error_rad, strike_timing_error_s)
# and this strike's draw of the second.
var _rng: RandomNumberGenerator = null
var _aim_error_rad: float = 0.0
var _timing_error_s: float = 0.0
var _late_s: float = 0.0


func setup(peer_id: int, team_id: int, team_id_by_peer: Dictionary,
		caps_by_peer: Dictionary) -> void:
	_peer_id = peer_id
	_team_id = team_id
	_team_id_by_peer = team_id_by_peer
	_caps_by_peer = caps_by_peer


# `rng` is the bot's own, so his strikes replay with the rest of him.
func set_hands(rng: RandomNumberGenerator, aim_error_rad: float,
		timing_error_s: float) -> void:
	_rng = rng
	_aim_error_rad = aim_error_rad
	_timing_error_s = timing_error_s


func reset() -> void:
	swinging = false
	blade_target = Vector3.INF
	_sweeping = false
	_left_s = 0.0


# `chasing`: he is the one going to this loose puck and free to play it.
# `reach` and `blade_speed` are his own; `reaction_s` how long he takes to act
# on a puck he has just caught.
func update(snapshot: WorldSnapshot, chasing: bool, own_goal_dir: float, reach: float,
		blade_speed: float, reaction_s: float, delta: float) -> void:
	var me: SkaterNetworkState = snapshot.skater_states.get(_peer_id)
	var puck: PuckNetworkState = snapshot.puck_state
	if not chasing or me == null or me.knockdown_timer > 0.0 \
			or snapshot.real_puck_carrier_peer_id != -1:
		reset()
		return
	var body := Vector3(me.position.x, 0.0, me.position.z)
	if _sweeping:
		_left_s -= delta
		if _left_s <= 0.0:
			reset()
		else:
			blade_target = body + _follow_rel
		return
	var meet_s: float = AIOneTouchRead.meet_time(me.position, me.velocity,
			puck.position, puck.velocity, reach)
	if meet_s > HORIZON_S \
			or AIHopRead.height_at(puck.position, puck.velocity, meet_s) > REACH_UP_M:
		reset()
		return
	if not swinging and not _commits(snapshot, me, puck, meet_s, own_goal_dir, reaction_s):
		return
	swinging = true
	var rel := Vector3(puck.position.x - body.x, 0.0, puck.position.z - body.z)
	var rel_vel := Vector3(puck.velocity.x - me.velocity.x, 0.0,
			puck.velocity.z - me.velocity.z)
	var strike_s: float = _strike_time(rel, rel_vel, meet_s, minf(HORIZON_S,
			AIOneTouchRead.leave_time(me.position, me.velocity, puck.position,
					puck.velocity, reach)), reach)
	var strike_rel: Vector3 = rel + rel_vel * strike_s
	# The sweep starts when the blade's own pace brings it to the touch as the
	# puck gets to the strike point.
	if (strike_s + _late_s) * blade_speed <= BACKSWING_M - TOUCH_M:
		_sweeping = true
		_follow_rel = strike_rel + _line * FOLLOW_M
		_left_s = strike_s + FOLLOW_S
		blade_target = body + _follow_rel
	else:
		blade_target = body + strike_rel - _line * BACKSWING_M


# Whether this puck is one to strike, and the line to strike it along.
func _commits(snapshot: WorldSnapshot, me: SkaterNetworkState, puck: PuckNetworkState,
		meet_s: float, own_goal_dir: float, reaction_s: float) -> bool:
	var meet := Vector3(puck.position.x + puck.velocity.x * meet_s, 0.0,
			puck.position.z + puck.velocity.z * meet_s)
	if not AIOneTouchRead.no_time_to_catch(snapshot, _team_id, _team_id_by_peer,
			_caps_by_peer, meet, me.velocity, meet_s,
			reaction_s + AIOneTouchRead.RELEASE_S + AIHopRead.cost_s(puck.position,
					puck.velocity, Vector2(puck.velocity.x - me.velocity.x,
							puck.velocity.z - me.velocity.z).length(),
					AIFeedReception.receiver_ceiling_mult(_caps_by_peer.get(_peer_id)),
					meet_s)):
		return false
	var to: Vector3 = AIOneTouchRead.strike_target(snapshot, _team_id, _team_id_by_peer,
			meet, own_goal_dir)
	if not to.is_finite():
		return false
	var line := Vector3(to.x - meet.x, 0.0, to.z - meet.z)
	if line.length_squared() < 1e-6:
		return false
	line = line.normalized()
	var going := Vector3(puck.velocity.x, 0.0, puck.velocity.z)
	if going.length() > 1.0 and going.normalized().dot(line) > ALREADY_GOING_COS:
		return false
	_line = line
	_late_s = 0.0
	# A zero budget draws nothing, so a bot without a profile stays exact.
	if _rng != null and _aim_error_rad > 0.0:
		_line = line.rotated(Vector3.UP, _rng.randf_range(-1.0, 1.0) * _aim_error_rad)
	if _rng != null and _timing_error_s > 0.0:
		_late_s = _rng.randf_range(-1.0, 1.0) * _timing_error_s
	return true


# When in its time inside his reach (`from_s` to `to_s`) the puck is struck: the
# earliest moment the drawn-back blade is neither past his reach nor in his feet.
func _strike_time(rel: Vector3, rel_vel: Vector3, from_s: float, to_s: float,
		reach: float) -> float:
	var best_s: float = from_s
	var best_off: float = INF
	for i: int in _STRIKE_SAMPLES:
		var at_s: float = lerpf(from_s, to_s, float(i) / (_STRIKE_SAMPLES - 1))
		var back: float = (rel + rel_vel * at_s - _line * BACKSWING_M).length()
		var off: float = maxf(back - reach, 0.0) + maxf(MIN_BACK_M - back, 0.0)
		if off < best_off - 0.001:
			best_off = off
			best_s = at_s
	return best_s


# The shoot button, held through the swing, every physics tick after dispatch.
func apply(input: InputState) -> void:
	if not swinging:
		_pressed = false
		return
	input.shoot_held = true
	input.shoot_pressed = not _pressed
	_pressed = true
