class_name AIForecheckRead

# Can we pressure their puck in their zone? The one read that picks the shape
# when they have it deep: a forecheck (FORECHECK, the 1-2-2 / 3v3 1-1-1) while
# our first forechecker gets a stick on the puck before its carrier can move it,
# else the set neutral-zone shape (TRANS_DEFENSE, the 1-1-3 / 3v3 1-2). A man
# with time to make his first play makes the stretch pass past an aggressive
# forecheck, so a forecheck is started on that time and nothing else. See
# Scripts/domain/ai/CLAUDE.md → "Forecheck or set up".
#
# His first play is away a release window (AIBotMechanics.BOT_WRISTER_LOOKAHEAD_S,
# decision to puck off the blade) after he has read it (CARRIER_READ_S, less what
# he has already had of it free); a man picking up a
# loose puck also has to reach it and settle it (AIFeedReception.receiver_settle_s
# at the pace it meets him). Our soonest forechecker's blade
# (AILoosePuckChase.reach_eta, momentum-aware, at his own build) must be on the
# puck before that. A loose
# puck is raced on its path (the chase election's walk), so a dump in flight is
# met where it is played, not where it is now, and winning it outright is a
# forecheck too. It is no forecheck unless that first touch is in their zone.
#
# His read runs only while he is free (carrier_pressured): a carrier protecting
# the puck from a stick is not reading the ice, and once free he looks up again.
# A forecheck we are running is also held while dropping into the set shape buys
# nothing yet (depth_margin_s).

# Hysteresis on the continuous margin, not on the shape it picks (the same reason
# AIRushRead.TRACK_ENTER_MARGIN_S sits on the recovery race): a forecheck starts
# only with a stride in hand, and is given up only once he is clearly free.
const ENTER_MARGIN_S: float = 0.2
const HOLD_MARGIN_S: float = -0.2
# A carrier's choice reaction: with the puck on his stick, the look up and the
# pick of his play among his options before he starts it. A feel tunable, set by
# playtest: longer forechecks a fresh carrier from further off, shorter sets up
# sooner.
const CARRIER_READ_S: float = 0.5

const _PATH_STEP_S: float = AILoosePuckChase.RACE_LOOKAHEAD_S / float(AILoosePuckChase.RACE_STEPS)


# The time (s) our first forechecker's stick is on their puck before its carrier
# can have his first play away: positive, we are on him with that much in hand.
# -INF when the puck is not theirs to move in their zone (not in it, ours, a
# loose puck first played outside it, or nobody of ours may forecheck); INF for a
# loose puck with none of theirs on the ice.
#
# `forwards_only`: the 5v5 D pair holds the line in a forecheck, so a D gets on
# him only as far down the wall as the strong D's pinch goes
# (AIRoleDefenseman.PINCH_MAX_DEPTH_M); `position_by_peer` names who is a D.
# `carrier_free_s`: how long their carrier has had the puck with nobody of ours
# on him (carrier_pressured).
static func pressure_margin_s(snapshot: WorldSnapshot, team_id: int,
		own_goal_z: float, team_id_by_peer: Dictionary, caps_by_peer: Dictionary,
		position_by_peer: Dictionary, forwards_only: bool,
		carrier_free_s: float = 0.0) -> float:
	if snapshot == null or snapshot.puck_state == null:
		return -INF
	var puck: Vector3 = snapshot.puck_state.position
	var carrier: int = snapshot.puck_state.carrier_peer_id
	# Where his first play leaves from, and when it is away.
	var target: Vector3
	var away_s: float
	var best: float = -INF
	if carrier != -1:
		if not _in_their_zone(puck, own_goal_z) \
				or team_id_by_peer.get(carrier, -1) == team_id \
				or not snapshot.skater_states.has(carrier):
			return -INF   # out of their zone, or ours
		var cs: SkaterNetworkState = snapshot.skater_states[carrier]
		away_s = _carrier_away_s(carrier_free_s)
		target = cs.position + cs.velocity * away_s
	else:
		if not read_loose(snapshot, team_id, team_id_by_peer, caps_by_peer, _loose):
			return INF   # nobody of theirs to move it
		if not _in_their_zone(_loose.first_at, own_goal_z):
			return -INF   # played before it is in their zone
		target = _loose.meet
		away_s = _loose.away_s
		best = _loose.theirs_s - _loose.ours_s
	var d_reach: bool = not forwards_only \
			or -signf(own_goal_z) * target.z - GameRules.BLUE_LINE_Z \
					<= AIRoleDefenseman.PINCH_MAX_DEPTH_M
	var on_s: float = _our_first_to(snapshot, team_id, team_id_by_peer, caps_by_peer,
			position_by_peer, not d_reach, target, away_s - best)
	if on_s != INF:
		best = maxf(best, away_s - on_s)
	# A loose puck we only tie for is a 50/50, and a 50/50 in their end is gone
	# after: its contest band is ours (AIActionScoring.arrival_race's).
	if carrier == -1:
		best += AIActionScoring.CHASE_CONTEST_MARGIN_S
	return best


# Whether our release from a carry at `from` is a dump-in: from outside their
# zone. The same release made inside it is still our attack's.
static func is_dump_in(from: Vector3, own_goal_z: float) -> bool:
	return from.is_finite() and not _in_their_zone(from, own_goal_z)


# Whether they are winning a loose puck in their zone, by more than the band a
# race is a tie in (none once `was_losing`). Our shot on its way in is not lost.
static func losing_loose(snapshot: WorldSnapshot, team_id: int, own_goal_z: float,
		team_id_by_peer: Dictionary, caps_by_peer: Dictionary, was_losing: bool) -> bool:
	if snapshot == null or snapshot.puck_state == null \
			or snapshot.puck_state.carrier_peer_id != -1:
		return false
	var puck: Vector3 = snapshot.puck_state.position
	if not _in_their_zone(puck, own_goal_z) \
			or _on_their_net(puck, snapshot.puck_state.velocity, own_goal_z) \
			or not read_loose(snapshot, team_id, team_id_by_peer, caps_by_peer, _loose):
		return false
	return _loose.ours_s - _loose.theirs_s \
			> (0.0 if was_losing else AIActionScoring.CHASE_CONTEST_MARGIN_S)


# Whether the puck is flying into the mouth of their net.
static func _on_their_net(puck: Vector3, vel: Vector3, own_goal_z: float) -> bool:
	var toward: float = -signf(own_goal_z) * vel.z
	var short_of: float = GameRules.GOAL_LINE_Z + signf(own_goal_z) * puck.z
	return toward > 0.0 and short_of > 0.0 \
			and absf(puck.x + vel.x * short_of / toward) <= GameRules.NET_HALF_WIDTH


# A loose puck as the side that collects it plays it: who touches it first and
# where, and when their collector's first play is away. Filled by read_loose.
class LoosePlay:
	var theirs_s: float = INF   # their soonest body on its path
	var ours_s: float = INF     # ours
	var first_at: Vector3 = Vector3.INF   # where it is first touched, by either side
	var meet: Vector3 = Vector3.INF       # where their collector meets it
	var away_s: float = INF     # his pickup, its settle, his read and the release


# The worker's scratch for pressure_margin_s.
static var _loose := LoosePlay.new()


# Fills `out` for the loose puck in `snapshot`, raced on its path (the chase
# election's walk). False when none of theirs is on the ice to collect it.
static func read_loose(snapshot: WorldSnapshot, team_id: int,
		team_id_by_peer: Dictionary, caps_by_peer: Dictionary, out: LoosePlay) -> bool:
	var puck: Vector3 = snapshot.puck_state.position
	var vel: Vector3 = snapshot.puck_state.velocity
	var path: Array[Vector3] = AILoosePuckChase.race_trajectory(puck, vel)
	var setup_s: float = AILoosePuckChase.setup_margin(vel)
	var playable_s: float = AILoosePuckChase.race_playable_time(puck, vel)
	out.theirs_s = _first_on_path(snapshot, team_id_by_peer, caps_by_peer,
			path, puck, setup_s, playable_s, team_id, false)
	if out.theirs_s == INF:
		return false
	var collector: AISkaterCaps = caps_by_peer.get(_first_pid)
	out.ours_s = _first_on_path(snapshot, team_id_by_peer, caps_by_peer,
			path, puck, setup_s, playable_s, team_id, true)
	out.first_at = AILoosePuckChase.path_intercept_point(path, _PATH_STEP_S, puck,
			minf(out.ours_s, out.theirs_s))
	out.meet = AILoosePuckChase.path_intercept_point(path, _PATH_STEP_S, puck, out.theirs_s)
	var meet_speed: float = out.meet.distance_to(AILoosePuckChase.path_intercept_point(
			path, _PATH_STEP_S, puck, out.theirs_s + _PATH_STEP_S)) / _PATH_STEP_S
	out.away_s = out.theirs_s + AIFeedReception.receiver_settle_s(meet_speed,
			AIFeedReception.receiver_ceiling_mult(collector)) \
			+ CARRIER_READ_S + AIBotMechanics.BOT_WRISTER_LOOKAHEAD_S
	return true


# When their carrier's first play is away: his read less the time he has had
# free to make it, then the release window.
static func _carrier_away_s(carrier_free_s: float) -> float:
	return maxf(0.0, CARRIER_READ_S - carrier_free_s) + AIBotMechanics.BOT_WRISTER_LOOKAHEAD_S


# Whether to forecheck, from this tick's margins and last tick's answer. Only
# the pressure race starts one; a running one is held by either.
static func can_forecheck(margin_s: float, was_forechecking: bool,
		depth_margin: float = -INF) -> bool:
	if was_forechecking:
		return maxf(margin_s, depth_margin) > HOLD_MARGIN_S
	return margin_s > ENTER_MARGIN_S


# Whether a man of ours is on their carrier: his blade on him
# (AILoosePuckChase.reach_eta) inside a release window, so a play the carrier
# starts now is contested before it is away. Any position counts: a D on him is
# on him.
static func carrier_pressured(snapshot: WorldSnapshot, team_id: int,
		team_id_by_peer: Dictionary, caps_by_peer: Dictionary) -> bool:
	if snapshot == null or snapshot.puck_state == null:
		return false
	var carrier: int = snapshot.puck_state.carrier_peer_id
	if carrier == -1 or team_id_by_peer.get(carrier, team_id) == team_id \
			or not snapshot.skater_states.has(carrier):
		return false
	var at: Vector3 = snapshot.skater_states[carrier].position
	var window_s: float = AIBotMechanics.BOT_WRISTER_LOOKAHEAD_S
	for pid: int in snapshot.skater_states:
		if team_id_by_peer.get(pid, -1) != team_id or snapshot.is_out_of_play(pid):
			continue
		var s: SkaterNetworkState = snapshot.skater_states[pid]
		var caps: AISkaterCaps = caps_by_peer.get(pid)
		var speed: float = caps.max_speed if caps != null else AIArrival.SKATER_REF_SPEED_M_S
		var reach: float = caps.max_blade_reach if caps != null else AIBotMechanics.BLADE_REACH_M
		# reach_eta only adds to distance / top speed: an exact prune.
		if s.position.distance_to(at) - reach >= window_s * speed:
			continue
		if AILoosePuckChase.reach_eta(s.position, at, s.velocity, speed,
				caps.max_accel if caps != null else AIArrival.SHED_ACCEL_DEFAULT_M_S2,
				reach) <= window_s:
			return true
	return false


# The time (s) our back line is set on our blue line before their soonest play
# can reach it: positive, the set shape has nothing to protect yet. -INF unless
# their carrier holds the puck in their zone.
#
# Their play is a skate to our line: the carrier's own, or a teammate's once a
# pass can reach him — his first play away (as pressure_margin_s reads it) and
# the puck's flight at its launch speed — at the line no sooner than both. Our
# back line is set when its last man is on the line (or already inside it): the
# 5v5 D pair (`position_by_peer`), else the second of ours there, the two of the
# 3v3 1-2. Both sides at their own build, momentum-aware (AIArrival).
static func depth_margin_s(snapshot: WorldSnapshot, team_id: int, own_goal_z: float,
		team_id_by_peer: Dictionary, caps_by_peer: Dictionary,
		position_by_peer: Dictionary, five_a_side: bool,
		carrier_free_s: float = 0.0) -> float:
	if snapshot == null or snapshot.puck_state == null:
		return -INF
	var carrier: int = snapshot.puck_state.carrier_peer_id
	if carrier == -1 or team_id_by_peer.get(carrier, team_id) == team_id \
			or not snapshot.skater_states.has(carrier) \
			or not _in_their_zone(snapshot.puck_state.position, own_goal_z):
		return -INF
	var own_dir: float = signf(own_goal_z)
	var line_z: float = own_dir * GameRules.BLUE_LINE_Z
	var from: Vector3 = snapshot.skater_states[carrier].position
	var away_s: float = _carrier_away_s(carrier_free_s)
	var theirs: float = INF
	var first: float = INF
	var second: float = INF
	var d_last: float = -INF
	var d_count: int = 0
	for pid: int in snapshot.skater_states:
		var t: int = team_id_by_peer.get(pid, -1)
		if t == -1 or snapshot.is_out_of_play(pid):
			continue
		var s: SkaterNetworkState = snapshot.skater_states[pid]
		var to_line: float = _time_to_line(s, line_z, own_dir, caps_by_peer.get(pid))
		if t != team_id:
			if pid != carrier:
				to_line = maxf(to_line, away_s + from.distance_to(s.position)
						/ AIPuckLane.expected_pass_speed(from, s.position))
			theirs = minf(theirs, to_line)
		elif five_a_side and PlayerRules.is_defense_slot(position_by_peer.get(pid, 0)):
			d_last = maxf(d_last, to_line)
			d_count += 1
		else:
			if to_line < first:
				second = first
				first = to_line
			elif to_line < second:
				second = to_line
	var ours: float = d_last if d_count >= 2 else (second if second < INF else first)
	return theirs - ours


# A skater's soonest arrival on our blue line, straight back to it; zero for one
# already on our side of it.
static func _time_to_line(s: SkaterNetworkState, line_z: float, own_dir: float,
		caps: AISkaterCaps) -> float:
	if own_dir * s.position.z >= own_dir * line_z:
		return 0.0
	return AIArrival.time_to_arrive(s.position, Vector3(s.position.x, 0.0, line_z),
			s.velocity, caps.max_speed if caps != null else AIArrival.SKATER_REF_SPEED_M_S,
			caps.max_accel if caps != null else AIArrival.SHED_ACCEL_DEFAULT_M_S2)


# Our soonest forechecker's blade to `p`. Stops early once nobody can beat
# `bound` (s).
static func _our_first_to(snapshot: WorldSnapshot, team_id: int,
		team_id_by_peer: Dictionary, caps_by_peer: Dictionary,
		position_by_peer: Dictionary, forwards_only: bool, p: Vector3,
		bound: float) -> float:
	var best: float = INF
	for pid: int in snapshot.skater_states:
		if team_id_by_peer.get(pid, -1) != team_id:
			continue
		if forwards_only and PlayerRules.is_defense_slot(position_by_peer.get(pid, 0)):
			continue
		if snapshot.is_out_of_play(pid):
			continue
		var s: SkaterNetworkState = snapshot.skater_states[pid]
		var caps: AISkaterCaps = caps_by_peer.get(pid)
		var speed: float = caps.max_speed if caps != null else AIArrival.SKATER_REF_SPEED_M_S
		var reach: float = caps.max_blade_reach if caps != null else AIBotMechanics.BLADE_REACH_M
		# time_to_arrive only adds to distance / top speed: an exact prune.
		if s.position.distance_to(p) - reach >= minf(best, bound) * speed:
			continue
		best = minf(best, AILoosePuckChase.reach_eta(s.position, p, s.velocity, speed,
				caps.max_accel if caps != null else AIArrival.SHED_ACCEL_DEFAULT_M_S2, reach))
	return best


# Who _first_on_path last found soonest (-1: nobody): the worker's scratch, read
# before the next call.
static var _first_pid: int = -1


# One side's soonest body to a loose puck on `path` (walked from `puck`), at the
# election's resolution: ours when `ours`, else theirs.
static func _first_on_path(snapshot: WorldSnapshot, team_id_by_peer: Dictionary,
		caps_by_peer: Dictionary, path: Array[Vector3], puck: Vector3, setup_s: float,
		playable_s: float, team_id: int, ours: bool) -> float:
	var best: float = INF
	_first_pid = -1
	for pid: int in snapshot.skater_states:
		var t: int = team_id_by_peer.get(pid, -1)
		if t == -1 or (t == team_id) != ours or snapshot.is_out_of_play(pid):
			continue
		var s: SkaterNetworkState = snapshot.skater_states[pid]
		var caps: AISkaterCaps = caps_by_peer.get(pid)
		var meets: float = AILoosePuckChase.path_intercept_time(path, _PATH_STEP_S, puck,
				s.position, s.velocity, AILoosePuckChase.race_vmax(caps), setup_s,
				AIArrival.SHED_ACCEL_DEFAULT_M_S2, 0.0, playable_s)
		if meets < best:
			best = meets
			_first_pid = pid
	return best


static func _in_their_zone(p: Vector3, own_goal_z: float) -> bool:
	return -signf(own_goal_z) * p.z > GameRules.BLUE_LINE_Z
