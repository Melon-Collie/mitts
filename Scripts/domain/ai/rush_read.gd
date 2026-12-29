class_name AIRushRead

# The team's shared transition-defense perception — ONE read per brain tick,
# filled by TeamBrain and read by every transition-facing role instead of a
# private version. Design: docs/transition-defense-plan.md §4.
#
# Every field is a quantity a real player perceives: who is coming, who is back,
# how long until someone gets on the carrier's hip, is everyone accounted for.
# Arrays are refilled in place, never reallocated.

enum Mode {
	NONE,      # we possess, or there's no puck — no rush to read
	REGROUP,   # they hold it but aren't coming at us (turning back / stalled)
	RUSH,      # the puck is advancing on our net
}

enum Numbers {
	EVEN_OR_UP,     # we have at least as many back as they have coming
	DOWN_ONE,       # classic odd-man: play the pass, goalie takes the shooter
	DOWN_TWO_PLUS,  # protect the house, funnel middle, concede the perimeter
}

enum Recovery {
	INSIDE,    # already goal-side of the rush — in front of it
	TRACKING,  # behind it, but beats it to the house
	BEATEN,    # behind it and cannot beat it home
}

# ── Grounding constants (physical measurements, not shape parameters) ────────

# A trailer who arrives at our net within this long after the puck is still part
# of the rush — the late man is the most dangerous man on a rush, and a defense
# that only counts bodies already ahead of the puck never accounts for him.
# Beyond it he's arriving into set coverage, not into the rush. Sized on how long
# a rush stays live at the net (shot + rebound sequence).
const LATE_MAN_WINDOW_S: float = 1.5

# How late a recovering defender can reach the house and still be a factor.
# A backchecker skating on the carrier's hip can NEVER "beat the rush home" —
# he is behind it by construction and they are the same speed — but he is
# unquestionably back, and counting him as beaten is how a 2-on-2 gets defended
# as the 2-on-1 it isn't. Sized on what a defender arriving a beat late can
# still do: take away the shooter's hands and time. Past it he is a spectator.
const BACKCHECK_WINDOW_S: float = 0.6

# Recovery-race hysteresis: a peer must make the window by ENTER to newly count
# as TRACKING, and only has to stay within HOLD to keep counting.
# Putting the hysteresis on the CONTINUOUS race — rather than on the integer
# `numbers` it feeds — is what keeps a body drifting across the boundary from
# flipping the whole team's posture mid-rush.
const TRACK_ENTER_MARGIN_S: float = 0.2
const TRACK_HOLD_MARGIN_S: float = 0.35

# Below this closing speed on the threat axis they aren't attacking us — they're
# regrouping, and the answer is to stand up at our line, not to retreat.
const REGROUP_CLOSING_M_S: float = 1.0

# Lead on attackers, equal to AIRoleReads.DEFENSIVE_ANTICIPATION_S / _MAX_M so
# the read and its roles lead men the same way (test_bot_mirrors.gd); copied
# rather than imported because AIRoleReads depends on this module through
# RoleContext.
const ANTICIPATION_S: float = 0.3
const ANTICIPATION_MAX_M: float = 2.5

# ── Output (refilled in place each tick) ─────────────────────────────────────

var mode: int = Mode.NONE
# Unit vector from the rush origin (the opposing carrier, or the loose puck)
# toward our net — the axis everything projects on.
var threat_axis: Vector3 = Vector3.ZERO
var carrier_peer: int = -1
# Time for the rush to reach our net.
var rush_eta_s: float = INF

# Opponents genuinely involved (see _fill_attackers). Their stay-home D is not a
# rush threat and must not appear in anyone's math.
var attackers: Array[int] = []
# Velocity-led positions, index-aligned with `attackers`.
var attacker_leads: Array[Vector3] = []
# Each one's time to our net, index-aligned with `attackers`.
var attacker_eta_s: Array[float] = []

var recovery_by_peer: Dictionary[int, int] = {}
# Fill-time working state, never published: where the rush comes FROM (the
# opposing carrier, or the loose puck) and who is tracking back on it.
var _rush_origin: Vector3 = Vector3.ZERO
var _tracking: Array[int] = []
var _scratch_beaten_d: Array[float] = []
var _scratch_man_d: Array[float] = []

# True once fill() has run against a real snapshot. Consumers must distinguish
# "no attackers, because nobody is a threat" from "no attackers, because nobody
# has told me anything" — an unwired context (tests, a brainless agent) reads
# the inert instance, and treating that as "the coast is clear" would silently
# disable every last-man bound in the game.
var is_live: bool = false
var numbers: int = Numbers.EVEN_OR_UP
# Our bodies counted back against `attackers`: the ones not BEATEN, plus, with the
# rush in our zone, beaten ones goal-side of a man (_goal_side_of_a_man).
var back_count: int = 0
# The attackers who are going: the carrier, a man ahead of the puck, and a man
# behind it skating at our net. `attackers` also holds every man who could
# arrive in time, which is the count to defend against and not the count they
# have (is_outnumbered).
var going_count: int = 0
# ETA of the nearest tracking peer onto the carrier's hip: a backchecker within
# ~1-2 s lets the D tighten the gap and stand up (docs/5v5-ai-plan.md). INF = no
# backpressure, the conservative default.
var backpressure_s: float = INF
# The structure is manned — as many of our bots have arrived in our defensive
# zone as there are attackers to cover (capped at the bodies we have). The DZONE
# readiness gate's input.
var coverage_ready: bool = false
# Seconds until our carrier is CONTESTED — the nearest opponent's momentum-aware
# ETA to him (docs/transition-defense-plan.md §13). 0.0 when the puck is theirs
# or loose; INF when nobody can get to it. Published and deliberately unread
# (Scripts/domain/ai/CLAUDE.md → "The three facts a station reads").
#
# A TIME, never a 0..1 probability: `1 - carry_safety` is a step function over
# a 0.4 s horizon, far too late for a defenseman 40 m away. A time lets each
# reader compare against its own notice period.
var pressure_eta_s: float = 0.0
# The puck's zone, followed across fills for the offside reads.
var _puck_zone: PuckZoneTracker = PuckZoneTracker.new()


# Fills this read from the snapshot. `prev_recovery` is last tick's
# recovery_by_peer (empty on the first tick), for the recovery-race hysteresis.
# `bot_peers` empty = every teammate counts toward coverage readiness.
func fill(snapshot: WorldSnapshot, team_id: int, own_goal_z: float,
		team_id_by_peer: Dictionary, caps_by_peer: Dictionary,
		prev_recovery: Dictionary, offsides_enforced: bool = true,
		bot_peers: Dictionary = {}, possession_team: int = -1) -> void:
	_reset()
	if snapshot == null or snapshot.puck_state == null:
		return

	var our_net := Vector3(0.0, 0.0, own_goal_z)
	var own_dir: float = signf(own_goal_z)
	var puck_pos: Vector3 = snapshot.puck_state.position
	_puck_zone.update(puck_pos.z)
	var pid_carrier: int = snapshot.puck_state.carrier_peer_id
	var opp_carries: bool = pid_carrier != -1 \
			and team_id_by_peer.get(pid_carrier, -1) != team_id \
			and snapshot.skater_states.has(pid_carrier)
	# WE possess → there is no rush to defend, but there is still a counter to
	# price: the pinch/activation stations ask "if I lose it HERE, who burns me?",
	# and that hypothesis is exactly a turnover at the puck. So `attackers` stays
	# well-defined (the same premise counter_rush_cost uses) while everything
	# about defending a live rush — recovery, numbers, backpressure, coverage —
	# does not apply and is left at its inert default.
	var we_carry: bool = pid_carrier != -1 \
			and team_id_by_peer.get(pid_carrier, -1) == team_id \
			and snapshot.skater_states.has(pid_carrier)
	# A pass in flight is still ours: AIPossessionState's sticky rule
	# (`possession_team`, its carrier team), a fast loose puck outside our zone
	# keeping the last carrier's team. Read as a loose puck, our own feed to the
	# point is a puck advancing on our net — a rush the points retreat from.
	if pid_carrier == -1 and possession_team == team_id \
			and own_dir * puck_pos.z <= GameRules.BLUE_LINE_Z:
		var pv: Vector3 = snapshot.puck_state.velocity
		we_carry = pv.x * pv.x + pv.z * pv.z >= AIPossessionState.NEUTRAL_PUCK_SPEED_M_S \
				* AIPossessionState.NEUTRAL_PUCK_SPEED_M_S
	is_live = true
	# Possession security (see pressure_eta_s). Only OUR carrier can be "secure";
	# anything else is already contested by definition.
	pressure_eta_s = 0.0
	if we_carry and pid_carrier != -1:
		pressure_eta_s = _pressure_eta(
				snapshot, team_id, team_id_by_peer, caps_by_peer,
				snapshot.skater_states[pid_carrier].position)

	carrier_peer = pid_carrier if opp_carries else -1
	_rush_origin = puck_pos
	var origin_vel: Vector3 = snapshot.puck_state.velocity
	if opp_carries:
		var cs: SkaterNetworkState = snapshot.skater_states[pid_carrier]
		_rush_origin = cs.position
		origin_vel = cs.velocity

	var to_net: Vector3 = our_net - _rush_origin
	var axis_len: float = sqrt(to_net.x * to_net.x + to_net.z * to_net.z)
	if axis_len < 0.001:
		return
	threat_axis = Vector3(to_net.x / axis_len, 0.0, to_net.z / axis_len)

	# How fast the rush is actually coming at us, along its own attack line.
	# Lateral drift buys no threat — the turn radius pays for that conversion
	# before it becomes a danger (the same read the rush gap's pace term makes).
	var closing: float = maxf(
			origin_vel.x * threat_axis.x + origin_vel.z * threat_axis.z, 0.0)

	rush_eta_s = _origin_eta(snapshot, team_id, team_id_by_peer, caps_by_peer,
			our_net, opp_carries, pid_carrier)

	_fill_attackers(snapshot, team_id, team_id_by_peer, caps_by_peer, our_net,
			offsides_enforced and not _puck_zone.in_attacking_zone(1 - team_id),
			own_dir)
	if we_carry:
		# Turnover hypothesis only — see the `we_carry` note above.
		return
	_fill_recovery(snapshot, team_id, team_id_by_peer, caps_by_peer,
			our_net, axis_len, prev_recovery)
	var in_our_dz: bool = own_dir * _rush_origin.z > GameRules.BLUE_LINE_Z
	_fill_numbers(snapshot, our_net, in_our_dz)
	_fill_backpressure(snapshot, caps_by_peer)
	coverage_ready = _coverage_ready(snapshot, team_id, team_id_by_peer,
			own_dir, bot_peers)

	# In our own zone the attack is on regardless of an instantaneous stall (a
	# cycle is not a regroup). Outside it, closing speed is the honest read.
	mode = Mode.RUSH if (in_our_dz or closing > REGROUP_CLOSING_M_S) else Mode.REGROUP


# ── Attackers ────────────────────────────────────────────────────────────────

# An opponent is IN the rush when he can be at our net within the late-man
# window of the puck itself. Time, not position: it keeps the hard-charging
# trailer (who is behind the puck but joining) and drops the stay-home D (who is
# level with nothing and arriving in five seconds).
func _fill_attackers(snapshot: WorldSnapshot, team_id: int,
		team_id_by_peer: Dictionary, caps_by_peer: Dictionary,
		our_net: Vector3, offside_reads: bool, own_dir: float) -> void:
	var bar: float = rush_eta_s + LATE_MAN_WINDOW_S
	for pid: int in snapshot.skater_states:
		if team_id_by_peer.get(pid, -1) == team_id:
			continue
		var s: SkaterNetworkState = snapshot.skater_states[pid]
		# Offside-positioned bodies are not attackers. An opponent already inside
		# his attacking zone (our defensive zone) while the puck is not there
		# cannot legally receive where he stands — ARCADE ghosts him, NHL whistles
		# the touch. Counting him is how an illegal cherry-picker drags a station
		# out of the play.
		if offside_reads and pid != carrier_peer \
				and own_dir * s.position.z > InfractionRules.OFFSIDE_DEPTH_M:
			continue
		if pid == carrier_peer:
			attackers.append(pid)
			attacker_leads.append(_lead(s.position, s.velocity))
			attacker_eta_s.append(rush_eta_s)
			going_count += 1
			continue
		var caps: AISkaterCaps = caps_by_peer.get(pid)
		var accel: float = caps.max_accel if caps != null \
				else AIArrival.SHED_ACCEL_DEFAULT_M_S2
		var t: float = AIArrival.time_to_arrive(
				s.position, our_net, s.velocity,
				_race_speed(caps), accel)
		if t <= bar:
			attackers.append(pid)
			attacker_leads.append(_lead(s.position, s.velocity))
			attacker_eta_s.append(t)
			var ahead_m: float = (s.position.x - _rush_origin.x) * threat_axis.x \
					+ (s.position.z - _rush_origin.z) * threat_axis.z
			var coming_m_s: float = s.velocity.x * threat_axis.x + s.velocity.z * threat_axis.z
			if ahead_m > 0.0 or coming_m_s > REGROUP_CLOSING_M_S:
				going_count += 1


# ── Recovery classification ──────────────────────────────────────────────────

# Where the rush becomes genuinely dangerous: the top of the circles, measured
# along the threat axis from our net. The research names this depth explicitly
# as where backcheckers stop ("F2 and F3 come back through mid ice and stop just
# inside the tops of the circles"), so it is also the honest finish line for
# "did I get back in time?".
func house_gate(our_net: Vector3) -> Vector3:
	return our_net - threat_axis * AIZoneCoverage.HOUSE_TOP_DEPTH_M


func _fill_recovery(snapshot: WorldSnapshot, team_id: int,
		team_id_by_peer: Dictionary, caps_by_peer: Dictionary,
		our_net: Vector3, origin_along: float,
		prev_recovery: Dictionary) -> void:
	var gate: Vector3 = house_gate(our_net)
	# Time for the rush itself to reach the house gate — the clock a recovering
	# defender is racing. Split off the calibrated whole-trip ETA by the fraction
	# of DISTANCE remaining: slightly optimistic for the rush (its ramp is
	# front-loaded in time), which errs conservative for the defender.
	var t_rush_gate: float = maxf(
			rush_eta_s * (1.0 - AIZoneCoverage.HOUSE_TOP_DEPTH_M
					/ maxf(origin_along, 0.001)), 0.0)
	for pid: int in snapshot.skater_states:
		if team_id_by_peer.get(pid, -1) != team_id:
			continue
		var s: SkaterNetworkState = snapshot.skater_states[pid]
		# Goal-side = nearer our net than the rush is, measured RADIALLY. Not in
		# Z: for a rush coming up a wall, "behind him in Z" and "between him and
		# the net" point different ways (the same correction cover_man_target
		# makes). Not as an attack-axis projection either — that collapses the
		# lateral offset and credits a body on the far boards as being in front
		# of a rush he is nowhere near.
		if _xz_dist(s.position, our_net) < origin_along:
			recovery_by_peer[pid] = Recovery.INSIDE
			continue
		var caps: AISkaterCaps = caps_by_peer.get(pid)
		var accel: float = caps.max_accel if caps != null \
				else AIArrival.SHED_ACCEL_DEFAULT_M_S2
		var t: float = AIArrival.time_to_arrive(
				s.position, gate, s.velocity,
				_race_speed(caps), accel)
		# Enter/hold hysteresis on the race (see TRACK_ENTER_MARGIN_S).
		var was_counted: bool = prev_recovery.get(pid, Recovery.BEATEN) \
				!= Recovery.BEATEN
		var window: float = t_rush_gate + BACKCHECK_WINDOW_S
		var bar: float = window + TRACK_HOLD_MARGIN_S if was_counted \
				else window - TRACK_ENTER_MARGIN_S
		if t <= bar:
			_tracking.append(pid)
			recovery_by_peer[pid] = Recovery.TRACKING
		else:
			recovery_by_peer[pid] = Recovery.BEATEN


func _fill_numbers(snapshot: WorldSnapshot, our_net: Vector3, in_our_dz: bool) -> void:
	# A beaten body is not a defender for counting purposes — he still sprints
	# home (that's tracking mode), he just can't be relied on to be there.
	back_count = 0
	for pid: int in recovery_by_peer:
		if recovery_by_peer[pid] != Recovery.BEATEN:
			back_count += 1
	if in_our_dz:
		back_count += _goal_side_of_a_man(snapshot, our_net)
	var deficit: int = attackers.size() - back_count
	if deficit <= 0:
		numbers = Numbers.EVEN_OR_UP
	elif deficit == 1:
		numbers = Numbers.DOWN_ONE
	else:
		numbers = Numbers.DOWN_TWO_PLUS


# With the rush already in our zone, the race to the house gate stops being a
# finish line: once the carrier is inside it, the gate lies past him toward the
# boards, and a coverer up at the half-wall or the circle tops can never make it
# in the window. What makes him back is that he is between a man and our net, so
# a BEATEN body counts once he is radially nearer our net than one attacker
# (velocity-led) that no other beaten body has already claimed. The carrier is
# not a man to be goal-side of here: that is the INSIDE test. Distances only, so
# the greedy pairing of both sorted ascending is the maximum matching.
func _goal_side_of_a_man(snapshot: WorldSnapshot, our_net: Vector3) -> int:
	_scratch_beaten_d.clear()
	for pid: int in recovery_by_peer:
		if recovery_by_peer[pid] == Recovery.BEATEN and snapshot.skater_states.has(pid):
			_scratch_beaten_d.append(_xz_dist(snapshot.skater_states[pid].position, our_net))
	if _scratch_beaten_d.is_empty():
		return 0
	_scratch_man_d.clear()
	for i: int in attackers.size():
		if attackers[i] != carrier_peer:
			_scratch_man_d.append(_xz_dist(attacker_leads[i], our_net))
	_scratch_beaten_d.sort()
	_scratch_man_d.sort()
	var matched: int = 0
	var m: int = 0
	for d: float in _scratch_beaten_d:
		while m < _scratch_man_d.size() and _scratch_man_d[m] <= d:
			m += 1
		if m >= _scratch_man_d.size():
			break
		matched += 1
		m += 1
	return matched


# Nearest peer coming from BEHIND the rush onto the carrier's hip. A body already
# goal-side is the gap defender, not backpressure — the whole point of the read
# is "is help arriving from behind him?".
func _fill_backpressure(snapshot: WorldSnapshot,
		caps_by_peer: Dictionary) -> void:
	if carrier_peer == -1:
		return
	var hip: Vector3 = _lead(_rush_origin,
			snapshot.skater_states[carrier_peer].velocity)
	for pid: int in _tracking:
		var s: SkaterNetworkState = snapshot.skater_states[pid]
		var caps: AISkaterCaps = caps_by_peer.get(pid)
		var speed: float = _race_speed(caps)
		var accel: float = caps.max_accel if caps != null \
				else AIArrival.SHED_ACCEL_DEFAULT_M_S2
		var t: float = AIArrival.time_to_arrive(
				s.position, hip, s.velocity, speed, accel)
		if t < backpressure_s:
			backpressure_s = t


# ── Coverage accounting (drives the DZONE gate — plan §9) ────────────────────

# Envelope inside which a defender OWNS a man: the goal-side cover stand plus a
# stick.
static func cover_envelope_m() -> float:
	return AIThreatAssignment.COVER_DEPTH_M + AIBotMechanics.BLADE_REACH_M


# ── Coverage readiness (the DZONE handoff gate — plan §9) ────────────────────
#
# Is the structure manned? Parity of home bots against attackers, capped at the
# bots we have, with no coverage clause (Scripts/domain/ai/CLAUDE.md → "DZONE
# is a shape, not a location"). "Home" is our blue line: doctrine puts the
# backcheck-to-coverage handoff there, and every zone anchor sits ≤11 m off the
# goal line, so a correct shape satisfies it by construction.
func _coverage_ready(snapshot: WorldSnapshot, team_id: int,
		team_id_by_peer: Dictionary, own_dir: float,
		bot_peers: Dictionary) -> bool:
	var check_all: bool = bot_peers.is_empty()
	var home: int = 0
	var ours: int = 0
	for pid: int in snapshot.skater_states:
		if team_id_by_peer.get(pid, -1) != team_id:
			continue
		if not check_all and not bot_peers.has(pid):
			continue
		ours += 1
		if own_dir * snapshot.skater_states[pid].position.z >= GameRules.BLUE_LINE_Z:
			home += 1
	return home >= mini(attackers.size(), ours)


# ── Helpers ──────────────────────────────────────────────────────────────────

# The rush's own time to our net. With a carrier it's his carry; with a loose
# puck it's the best opponent's collect plus the carry from where he gets it.
func _origin_eta(snapshot: WorldSnapshot, team_id: int,
		team_id_by_peer: Dictionary, caps_by_peer: Dictionary,
		our_net: Vector3, opp_carries: bool, pid_carrier: int) -> float:
	if opp_carries:
		var cs: SkaterNetworkState = snapshot.skater_states[pid_carrier]
		return AIArrival.time_to_arrive(cs.position, our_net, cs.velocity,
				_race_speed(caps_by_peer.get(pid_carrier)))
	var best_collect: float = INF
	for pid: int in snapshot.skater_states:
		if team_id_by_peer.get(pid, -1) == team_id:
			continue
		var s: SkaterNetworkState = snapshot.skater_states[pid]
		var t: float = AIArrival.time_to_arrive(
				s.position, _rush_origin, s.velocity,
				_race_speed(caps_by_peer.get(pid)))
		if t < best_collect:
			best_collect = t
	if best_collect == INF:
		return INF
	# Carry from the pickup, restarting from rest — the gather costs the momentum.
	return best_collect + AIArrival.time_to_arrive(
			_rush_origin, our_net, Vector3.ZERO, AIArrival.SKATER_REF_SPEED_M_S)


# The rush and the backcheck both race at the skater's own top speed.
func _race_speed(caps: AISkaterCaps) -> float:
	return caps.max_speed if caps != null else AIArrival.SKATER_REF_SPEED_M_S


# Velocity lead, clamped — cover where he's cutting, not the freeze-frame. Shrinks
# to nothing as he slows, so there's no phantom to overshoot.
func _lead(pos: Vector3, vel: Vector3) -> Vector3:
	var dx: float = vel.x * ANTICIPATION_S
	var dz: float = vel.z * ANTICIPATION_S
	var d: float = sqrt(dx * dx + dz * dz)
	if d > ANTICIPATION_MAX_M:
		var k: float = ANTICIPATION_MAX_M / d
		dx *= k
		dz *= k
	return Vector3(pos.x + dx, 0.0, pos.z + dz)


# Whether the attack has more men going than we have back: the numbers its own
# side plays a break on. A man of theirs standing behind the puck could join,
# and is defended as if he will, but he is not in a break until he goes.
func is_outnumbered() -> bool:
	return is_live and numbers != Numbers.EVEN_OR_UP and going_count > back_count


# The man down on a rush who is its only defender back, goal-side of it: the
# one who plays the pass rather than the carrier, our goalie taking the shooter.
func is_lone_defender(peer_id: int) -> bool:
	return is_live and numbers != Numbers.EVEN_OR_UP and back_count == 1 \
			and recovery_by_peer.get(peer_id, Recovery.BEATEN) == Recovery.INSIDE


func copy_from(other: AIRushRead) -> void:
	mode = other.mode
	is_live = other.is_live
	pressure_eta_s = other.pressure_eta_s
	threat_axis = other.threat_axis
	carrier_peer = other.carrier_peer
	rush_eta_s = other.rush_eta_s
	numbers = other.numbers
	back_count = other.back_count
	going_count = other.going_count
	backpressure_s = other.backpressure_s
	coverage_ready = other.coverage_ready
	attackers.clear()
	attackers.append_array(other.attackers)
	attacker_leads.clear()
	attacker_leads.append_array(other.attacker_leads)
	attacker_eta_s.clear()
	attacker_eta_s.append_array(other.attacker_eta_s)
	recovery_by_peer.clear()
	for pid: int in other.recovery_by_peer:
		recovery_by_peer[pid] = other.recovery_by_peer[pid]


# Time until the nearest opponent is on our carrier — momentum-aware, at his real
# Speed cap, so a body already skating at the puck registers sooner than a nearer
# one standing still. INF with no opponents on the ice (nothing can contest it).
func _pressure_eta(snapshot: WorldSnapshot, team_id: int,
		team_id_by_peer: Dictionary, caps_by_peer: Dictionary,
		carrier_pos: Vector3) -> float:
	var best: float = INF
	for pid: int in snapshot.skater_states:
		if team_id_by_peer.get(pid, -1) == team_id:
			continue
		var s: SkaterNetworkState = snapshot.skater_states[pid]
		var caps: AISkaterCaps = caps_by_peer.get(pid)
		var t: float = AIArrival.time_to_arrive(
				s.position, carrier_pos, s.velocity,
				caps.max_speed if caps != null else AIArrival.SKATER_REF_SPEED_M_S)
		if t < best:
			best = t
	return best


func _xz_dist(a: Vector3, b: Vector3) -> float:
	var dx: float = b.x - a.x
	var dz: float = b.z - a.z
	return sqrt(dx * dx + dz * dz)


func _reset() -> void:
	mode = Mode.NONE
	is_live = false
	pressure_eta_s = 0.0
	threat_axis = Vector3.ZERO
	carrier_peer = -1
	rush_eta_s = INF
	attackers.clear()
	attacker_leads.clear()
	attacker_eta_s.clear()
	recovery_by_peer.clear()
	_rush_origin = Vector3.ZERO
	_tracking.clear()
	numbers = Numbers.EVEN_OR_UP
	back_count = 0
	going_count = 0
	backpressure_s = INF
	coverage_ready = false
