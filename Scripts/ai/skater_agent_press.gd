class_name SkaterAgentPress
extends RefCounted

# One bot's press (AIPressRead), every physics tick after dispatch and the other
# body and stick passes:
# - covering a man at our net who hides the release from our goalie, leaned on
#   him: drive into him (Ctrl, the stick toward him) when the press moves him
#   off the sightline;
# - screening their goalie with an engaged opponent on us: dig in (Ctrl and the
#   brake, the edges set), unless the stick is up for a tip, which Ctrl would
#   take off the ice;
# - going for the ice our role holds in front of their net (a screen, a
#   rebound) with their man standing on it: drive into him (Ctrl, the stick
#   toward him) when the press moves him off it;
# - carrying into a man who stands us up: put the body into it (Ctrl, which a
#   carrier holds as the brace, the stick staying on the puck);
# - covering a man at our net who skates off us toward it, leaned on him: hold
#   him (Ctrl, skating into him), when the lean's grip reaches his stride
#   (AIPressRead.grip_m_s2);
# - going somewhere with an engaged opponent's lean holding us: engage (Ctrl),
#   which gets a body out of the hold, unless the stick has work.
# A held tie keeps its stick through the press: the commit takes the stick off
# the ice, and the tie holds while the button does. Owns nothing between ticks.

# A man skating this much of a full stride off us is leaving, not shifting his
# feet. A starting value.
const LEAVING_SHARE: float = 0.3
# A man within 45° of the carrier's skate is one he is skating into.
const DRIVE_THROUGH_COS: float = 0.7071
# How far off a man standing on our spot we skate straight into him rather
# than to the spot, which his body holds us short of. A starting value.
const CLOSE_IN_M: float = 2.0

var _peer_id: int = -1
var _team_id: int = -1
var _team_id_by_peer: Dictionary = {}
var _caps_by_peer: Dictionary = {}
var _screen_cfg := GoalieScreenRules.ScreenConfig.new()
# The league default build's numbers, for a peer whose caps are not known.
static var _LEAGUE_CAPS := AISkaterCaps.new()


func setup(peer_id: int, team_id: int, team_id_by_peer: Dictionary,
		caps_by_peer: Dictionary) -> void:
	_peer_id = peer_id
	_team_id = team_id
	_team_id_by_peer = team_id_by_peer
	_caps_by_peer = caps_by_peer


# `locked_man_pid` is the man our role covers (-1 for none); `battle_spot` the
# ice our role holds in front of their net (INF for none); `check_aggression`
# the tier's PACE physicality knob (0 never presses); `digs_in` the cognition
# gate on the screener's and the carrier's answers; `carrying` whether we are
# skating the puck (not winding up a release with it); `stick_is_free` whether
# our stick has no puck to play (off the puck, not set for a feed or a tip).
# True when it took the body this tick.
func apply(input: InputState, snapshot: WorldSnapshot, own_goal_dir: float,
		locked_man_pid: int, check_aggression: float, digs_in: bool, carrying: bool,
		battle_spot: Vector3 = Vector3.INF, stick_is_free: bool = false) -> bool:
	if snapshot == null or snapshot.puck_state == null:
		return false
	var me: SkaterNetworkState = snapshot.skater_states.get(_peer_id)
	if me == null or me.knockdown_timer > 0.0 \
			or me.is_ghost or input.block_held:
		return false
	if snapshot.puck_state.carrier_peer_id == _peer_id:
		return carrying and digs_in and _drive_through(input, snapshot, me)
	if check_aggression > 0.0 and (_press_the_screen(input, snapshot, me, own_goal_dir,
			locked_man_pid) or _hold_the_man(input, snapshot, me, own_goal_dir, locked_man_pid)):
		return true
	if digs_in and (_dig_in(input, snapshot, me, own_goal_dir)
			or (stick_is_free and _break_the_hold(input, snapshot, me))):
		return true
	return check_aggression > 0.0 and _win_the_spot(input, snapshot, me, own_goal_dir,
			battle_spot)


func _body_radius(pid: int) -> float:
	var caps: AISkaterCaps = _caps_by_peer.get(pid)
	return caps.body_radius if caps != null else _LEAGUE_CAPS.body_radius


# The ice our role holds in their end, with their man nearer it than us
# and leaned on, while one of ours carries the puck: drive into him when the
# press moves him in AIPressRead.READ_S a body's width off it (his body radius
# and ours, AISkaterCaps.body_radius), so we can stand there. The push runs
# along the line through him, so it wins the spot only from the side that moves
# him off it. Never with the puck loose: the press takes the stick off the ice,
# and a rebound coming to the spot is then the man's we moved. A man standing
# on the spot short of that, within CLOSE_IN_M, is skated into (no Ctrl yet):
# routed to the spot itself, his body stops us short of him.
func _win_the_spot(input: InputState, snapshot: WorldSnapshot, me: SkaterNetworkState,
		own_goal_dir: float, spot: Vector3) -> bool:
	if not spot.is_finite() or input.hit_held or input.stick_lift_held \
			or own_goal_dir * me.position.z > -GameRules.BLUE_LINE_Z \
			or _team_id_by_peer.get(snapshot.puck_state.carrier_peer_id, -1) != _team_id:
		return false
	var mine: float = Vector2(spot.x - me.position.x, spot.z - me.position.z).length()
	var close_in: SkaterNetworkState = null
	var close_gap: float = CLOSE_IN_M
	for pid: int in snapshot.skater_states:
		if _team_id_by_peer.get(pid, -1) == _team_id:
			continue
		var man: SkaterNetworkState = snapshot.skater_states[pid]
		var his: float = Vector2(spot.x - man.position.x, spot.z - man.position.z).length()
		if man.is_ghost or man.knockdown_timer > 0.0 or his >= mine:
			continue
		var gap: float = AIPressRead.gap_m(me.position, man.position)
		if gap > AIPressRead.STEP_IN_M:
			if gap < close_gap and his < _body_radius(_peer_id) + _body_radius(pid):
				close_gap = gap
				close_in = man
			continue
		var n := Vector2(man.position.x - me.position.x, man.position.z - me.position.z).normalized()
		var moved: float = AIPressRead.displacement_m(me, _caps_by_peer.get(_peer_id), man,
				_caps_by_peer.get(pid))
		var after := Vector2(man.position.x + n.x * moved, man.position.z + n.y * moved)
		if after.distance_to(Vector2(spot.x, spot.z)) < _body_radius(_peer_id) + _body_radius(pid):
			continue
		input.hit_held = true
		input.brake = false
		input.stance_held = false
		input.move_vector = n
		return true
	if close_in != null:
		input.brake = false
		input.stance_held = false
		input.move_vector = Vector2(close_in.position.x - me.position.x,
				close_in.position.z - me.position.z).normalized()
	return false


# The man we cover, at our net, hiding the release from our goalie, leaned on:
# drive into him when the press moves him off the sightline in AIPressRead.READ_S.
func _press_the_screen(input: InputState, snapshot: WorldSnapshot, me: SkaterNetworkState,
		own_goal_dir: float, man_pid: int) -> bool:
	if man_pid == -1 or man_pid == snapshot.puck_state.carrier_peer_id:
		return false
	var man: SkaterNetworkState = snapshot.skater_states.get(man_pid)
	var goalie: GoalieNetworkState = snapshot.goalie_states.get(_team_id)
	if man == null or goalie == null or man.is_ghost \
			or own_goal_dir * man.position.z < GameRules.BLUE_LINE_Z \
			or AIPressRead.gap_m(me.position, man.position) > AIPressRead.STEP_IN_M:
		return false
	var goalie_pos := Vector3(goalie.position_x, 0.0, goalie.position_z)
	var n := Vector2(man.position.x - me.position.x, man.position.z - me.position.z).normalized()
	var moved: float = AIPressRead.displacement_m(me, _caps_by_peer.get(_peer_id), man,
			_caps_by_peer.get(man_pid))
	if not AIScreenRead.clears_screen(man.position, n, moved, goalie_pos,
			snapshot.puck_state.position, _screen_cfg):
		return false
	input.hit_held = true
	input.brake = false
	input.stance_held = false
	input.move_vector = n
	return true


# The man we cover, at our net, off the puck and not engaged, leaned on and
# skating off us toward our net while they have the puck: hold him, when the
# grip our lean lays reaches what his stride off us needs. The hold is a beat
# (PressRules.PART_HOLD_S) and costs the stick, so it is spent only on a man
# getting inside us: one leaving any other way is followed, stick down. A tie
# or a lift under way keeps the stick instead.
func _hold_the_man(input: InputState, snapshot: WorldSnapshot, me: SkaterNetworkState,
		own_goal_dir: float, man_pid: int) -> bool:
	var carrier_pid: int = snapshot.puck_state.carrier_peer_id
	if man_pid == -1 or man_pid == carrier_pid or input.stick_lift_held \
			or carrier_pid == -1 or _team_id_by_peer.get(carrier_pid, -1) == _team_id:
		return false
	var man: SkaterNetworkState = snapshot.skater_states.get(man_pid)
	if man == null or man.is_ghost or man.knockdown_timer > 0.0 or man.hit_committed \
			or own_goal_dir * man.position.z < GameRules.BLUE_LINE_Z \
			or AIPressRead.gap_m(me.position, man.position) > AIPressRead.STEP_IN_M:
		return false
	var my_caps: AISkaterCaps = _caps_by_peer.get(_peer_id)
	var man_caps: AISkaterCaps = _caps_by_peer.get(man_pid)
	var our_net := Vector3(0.0, 0.0, own_goal_dir * GameRules.GOAL_LINE_Z)
	if AIPressRead.leaving_toward(me, man, man.move_intent, our_net) < LEAVING_SHARE:
		return false
	var n := Vector2(man.position.x - me.position.x, man.position.z - me.position.z).normalized()
	if AIPressRead.grip_m_s2(me, my_caps, SkaterMovementRules.Posture.COMMIT, n, n, man,
			man_caps, man.move_intent, false) \
			< AIPressRead.leaving_m_s2(me, my_caps, man, man_caps, man.move_intent):
		return false
	input.hit_held = true
	input.brake = false
	input.stance_held = false
	input.move_vector = n
	return true


# Skating somewhere with an engaged opponent leaned on us whose grip holds any
# of it: engage, which the grip does not hold.
func _break_the_hold(input: InputState, snapshot: WorldSnapshot, me: SkaterNetworkState) -> bool:
	if input.hit_held or input.stick_lift_held or input.brake \
			or input.move_vector.length_squared() <= 0.01:
		return false
	var my_caps: AISkaterCaps = _caps_by_peer.get(_peer_id)
	for pid: int in snapshot.skater_states:
		if _team_id_by_peer.get(pid, -1) == _team_id:
			continue
		var opp: SkaterNetworkState = snapshot.skater_states[pid]
		if opp.is_ghost or opp.knockdown_timer > 0.0 or not opp.hit_committed \
				or AIPressRead.gap_m(me.position, opp.position) > AIPressRead.STEP_IN_M:
			continue
		var opp_caps: AISkaterCaps = _caps_by_peer.get(pid)
		if AIPressRead.leaving_share(opp, me, input.move_vector) <= 0.0 \
				or AIPressRead.grip_m_s2(opp, opp_caps, SkaterMovementRules.Posture.COMMIT,
						opp.move_intent, opp.facing, me, my_caps, input.move_vector, false) <= 0.0:
			continue
		input.hit_held = true
		input.stance_held = false
		return true
	return false


# Screening their goalie, slow, with an engaged opponent on us: set the edges.
func _dig_in(input: InputState, snapshot: WorldSnapshot, me: SkaterNetworkState,
		own_goal_dir: float) -> bool:
	if own_goal_dir * me.position.z > -GameRules.BLUE_LINE_Z or input.hit_held \
			or input.stick_lift_held \
			or Vector2(me.velocity.x, me.velocity.z).length() > SkaterMovementRules.SHUFFLE_MAX_SPEED:
		return false
	var their_goalie: GoalieNetworkState = snapshot.goalie_states.get(1 - _team_id)
	if their_goalie == null or not AIScreenRead.hides_release(me.position,
			Vector3(their_goalie.position_x, 0.0, their_goalie.position_z),
			snapshot.puck_state.position, _screen_cfg):
		return false
	for pid: int in snapshot.skater_states:
		if _team_id_by_peer.get(pid, -1) == _team_id:
			continue
		var opp: SkaterNetworkState = snapshot.skater_states[pid]
		if not opp.is_ghost and opp.hit_committed \
				and AIPressRead.gap_m(me.position, opp.position) <= AIPressRead.STEP_IN_M:
			input.hit_held = true
			input.brake = true
			input.stance_held = false
			return true
	return false


# Carrying into the nearest opponent touching us ahead of our skate: hold Ctrl
# when the pair moves our way harder with the body in it than without. Ahead
# only, inside DRIVE_THROUGH_COS of the skate, so the stride the commit costs
# across the normal stays small.
func _drive_through(input: InputState, snapshot: WorldSnapshot, me: SkaterNetworkState) -> bool:
	var intent: Vector2 = input.move_vector
	if input.hit_held or input.brake or intent.length_squared() <= 0.01:
		return false
	var man: SkaterNetworkState = null
	var man_pid: int = -1
	var best_gap: float = AIPressRead.STEP_IN_M
	for pid: int in snapshot.skater_states:
		if _team_id_by_peer.get(pid, -1) == _team_id:
			continue
		var opp: SkaterNetworkState = snapshot.skater_states[pid]
		if opp.is_ghost or opp.knockdown_timer > 0.0:
			continue
		var gap: float = AIPressRead.gap_m(me.position, opp.position)
		if gap <= best_gap:
			best_gap = gap
			man = opp
			man_pid = pid
	if man == null:
		return false
	var n := Vector2(man.position.x - me.position.x, man.position.z - me.position.z).normalized()
	if intent.normalized().dot(n) < DRIVE_THROUGH_COS:
		return false
	var my_caps: AISkaterCaps = _caps_by_peer.get(_peer_id)
	var man_caps: AISkaterCaps = _caps_by_peer.get(man_pid)
	var posture: int = SkaterMovementRules.Posture.STANCE if input.stance_held \
			else SkaterMovementRules.Posture.UPRIGHT
	var without: float = AIPressRead.pair_accel(me, my_caps, posture, intent, me.facing,
			man, man_caps)
	var with_body: float = AIPressRead.pair_accel(me, my_caps, SkaterMovementRules.Posture.COMMIT,
			intent, me.facing, man, man_caps)
	if with_body <= without:
		return false
	input.hit_held = true
	input.stance_held = false
	return true
