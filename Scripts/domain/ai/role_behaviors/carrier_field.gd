class_name AICarrierField
extends RefCounted

# What the carrier sees for one phase of its compete, and the valuation every
# one of its searches shares: what a spot is worth, what a turnover there costs,
# what pass option it opens. AIRoleCarrier owns one, refills it with fill(ctx) at
# the head of each phase (fill_receivers in the fire phase), and hands it to the
# searches; nothing but those two writes the lists, so every search in a phase
# reads the same field. The counter-threat memo and the hold solver are the
# exceptions: both are scratch the valuations fill as they go.

# ── Transition-exposure appetite (5v5 only — plan §6) ────────────────────────
# The per-position risk-aversion FEEL scalar on the counter-rush cost: the model
# does the seeing, this sets the appetite. Forwards discount it because the
# F3-high rotation is expected to absorb a forward caught deep. 3v3 pays zero.
const EXPOSURE_APPETITE_DEFENSE: float = 1.0
const EXPOSURE_APPETITE_FORWARD: float = 0.7
# Loss probabilities below this skip the counter read entirely (hot-path
# floor, not a tuning knob: at 4% × a bounded threat the term is noise).
const EXPOSURE_PROB_FLOOR: float = 0.04

# Receiver drive-in credit (see receiver_drive_in_value): the one drive in every
# possession read credits (AIPossessionValue), here carried on the carrier's
# own reach and clearance machinery.
const RECEIVER_DRIVE_MAX_M: float = AIPossessionValue.DRIVE_MAX_M
const RECEIVER_DRIVE_MIN_NET_DIST_M: float = AIPossessionValue.DRIVE_MIN_NET_DIST_M

# RECEIVE: how far inside the line a pass target must sit when the carrier is
# in the OZ: the blade that meets the puck there and the puck on it, so it is
# caught on the zone side. Measured (tests/instruments/ai/test_line_reception.gd),
# a still receiver's clean catch keeps the puck where the blade meets it and a
# bobble comes back off the face into the zone, at any depth to half a metre;
# only a feed that misses his stick runs out, and the pass already prices a miss.
const OZ_RECEIVE_LINE_BUFFER_M: float = GameRules.DEFAULT_BLADE_LENGTH_M \
		+ GameRules.PUCK_COLLISION_RADIUS
# Haircut on the pass-OPTION value a carry candidate inherits (see
# pass_option_from): the option is a coarse read — receiver valued at his
# CURRENT spot, lane judged against CURRENT defenders — and it still has to
# survive until the carrier arrives and releases. Tactical haircut; the grounded
# terms are inside the option itself.
const PASS_OPTION_DISCOUNT: float = 0.8
# Minimum forward distance (m) the PUCK must sit in front of the goal-line plane
# for a direct shot to be scored at all — on/behind the line the mouth faces
# away and the only play is a wrap/walk-out carry. Feel gate; a walk-out shooter
# is well past this by release.
const SHOT_MIN_FORWARD_OF_LINE_M: float = 0.3

# Opponents, index-matched: positions, velocities, AISkaterCaps (entries may be
# null, so the reachable-set model reads each defender's real reach), and
# positions advanced by the commit→release windup (BOT_WRISTER_LOOKAHEAD_S) —
# the shot and the charged pass both leave the blade ~135 ms after the intent
# commits, so their lanes are priced at release-time defender spots.
var opponents: Array[Vector3] = []
# The opposing keeper's live stance (AIShotOdds.Stance), read once per fill.
var keeper_stance: int = AIShotOdds.Stance.UPRIGHT
var opponent_vels: Array[Vector3] = []
var opponent_caps: Array[AISkaterCaps] = []
var opponents_release: Array[Vector3] = []
# Their blades (on the ice plane) at the release: where they hold them now. A
# defender's hands keep his stick where he holds it through the windup, as they
# keep it on a puck (AIPuckLane.lane_read_delay); his skating moves his body
# (opponents_release), which bounds where he can still hold it.
var opponent_blades_release: Array[Vector3] = []
# Our skaters excluding the carrier (the man who just lost it covers nothing) —
# the defenders that reduce the opponent's threat in the turnover-cost term —
# with their caps and velocities, index-matched.
var our_defenders: Array[Vector3] = []
var our_defender_caps: Array[AISkaterCaps] = []
var our_defender_vels: Array[Vector3] = []
# Those of them who may play the puck, whom a feed can meet on its way: where
# they stand now and where at the release (as opponents_release), with their
# velocities and caps, index-matched.
var mates_now: Array[Vector3] = []
var mates_release: Array[Vector3] = []
var mate_vels: Array[Vector3] = []
var mate_caps: Array[AISkaterCaps] = []
# Teammate ETAs to the counter point (5v5), candidate-invariant across a phase,
# and the counter-threat memo by covering-body count, -1-seeded with them.
var exposure_mate_etas: Array[float] = []
var exposure_threat_memo: Array[float] = []
var exposure_opp_home: Array[float] = []

# ── Receivers (fill_receivers: the FIRE phase only) ──────────────────────────
# Read in the fire phase and carried into a sliced commit phase unchanged, since
# fill() does not touch them. Our teammates, and the pass-OPTION cache: each
# legal receiver's position and spot value at his CURRENT location, so a
# candidate's option read only prices the LANE from the candidate.
var teammate_ids: Array[int] = []
var receiver_pos: Array[Vector3] = []
var receiver_val: Array[float] = []
# The option read at the current puck spot — candidates credit only their
# improvement over it — and the best cached value × PASS_OPTION_DISCOUNT, the
# exact upper bound on any candidate's option read.
var pass_option_at_self: float = 0.0
var pass_option_ceiling: float = 0.0

# The hold solver every valuation shares: the shoot-now sweep, a carry
# candidate's shot on arrival, a pass's launch cap. Its results are read back
# right after each solve, so it is a tool, not a list.
var holds := AIShotHolds.new()
# Where the last receiver_drive_in_value drive was stopped or arrived: the spot
# its value was priced at, read back right after the call.
var drive_in_reached: Vector3 = Vector3.INF
# Where that drive lets its shot go: the point its value was read at, of its end
# and the rows it crosses. INF for a drive that is stopped or has no room.
var drive_in_release: Vector3 = Vector3.INF
# Projection scratch for receiver_drive_in_value: opponents at the start of the
# drive, and at its end.
# The way the carrier attacks along z, and where he is along it (fill).
var _attack_z: float = -1.0
var _carrier_z: float = 0.0
var _entry_buf: Array[Vector3] = []
var _drive_buf: Array[Vector3] = []
# What possession of a spot is worth to us (against the opponents) and to them
# (against our defenders), priced by fill().
var _ours := AIPossessionValue.new()
# fill()'s: whether we have more skaters on the ice, and the goal we attack.
var _man_up: bool = false
var _attacking_goal: Vector3 = Vector3.ZERO
var _theirs := AIPossessionValue.new()
# The keeper's sightline test a screen is read by, at the league's eye height.
var screen_cfg := GoalieScreenRules.ScreenConfig.new()
# Who can screen a shot the carrier releases now: their skaters where it meets
# them (opponents_release) and ours, filled by fill().
var screens_release: Array[Vector3] = []
var _screen_bodies: Array[Vector3] = []


# Where `s` has his blade on the ice. A state that publishes none is read with
# the stick held out in front of him, not at the origin.
static func _blade_of(s: SkaterNetworkState) -> Vector3:
	if s.blade_contact_world != Vector3.ZERO:
		return Vector3(s.blade_contact_world.x, 0.0, s.blade_contact_world.z)
	return Vector3(s.position.x + s.facing.x * AIBotMechanics.STICK_HELD_M, 0.0,
			s.position.z + s.facing.y * AIBotMechanics.STICK_HELD_M)


func fill(ctx: RoleContext) -> void:
	_attack_z = signf(ctx.attacking_goal_pos.z)
	_carrier_z = ctx.self_pos.z
	opponents.clear()
	opponent_vels.clear()
	opponent_caps.clear()
	opponents_release.clear()
	opponent_blades_release.clear()
	our_defenders.clear()
	our_defender_caps.clear()
	our_defender_vels.clear()
	mates_now.clear()
	mates_release.clear()
	mate_vels.clear()
	mate_caps.clear()
	for peer_id: int in ctx.snapshot.skater_states:
		if peer_id == ctx.peer_id:
			continue
		var s: SkaterNetworkState = ctx.snapshot.skater_states[peer_id]
		if ctx.team_id_by_peer.get(peer_id, -1) != ctx.team_id:
			opponents.append(s.position)
			opponent_vels.append(s.velocity)
			opponent_caps.append(ctx.caps_by_peer.get(peer_id))
			opponents_release.append(AITrajectory.predict_at(
					s.position, s.velocity, AIBotMechanics.BOT_WRISTER_LOOKAHEAD_S))
			opponent_blades_release.append(_blade_of(s))
		else:
			our_defenders.append(s.position)
			our_defender_caps.append(ctx.caps_by_peer.get(peer_id))
			our_defender_vels.append(s.velocity)
			if not ctx.snapshot.is_out_of_play(peer_id):
				mates_now.append(s.position)
				mates_release.append(AITrajectory.predict_at(
						s.position, s.velocity, AIBotMechanics.BOT_WRISTER_LOOKAHEAD_S))
				mate_vels.append(s.velocity)
				mate_caps.append(ctx.caps_by_peer.get(peer_id))
	screens_release.assign(opponents_release)
	screens_release.append_array(our_defenders)
	if ctx.team_size >= 5:
		AIActionScoring.fill_counter_cover_etas(
				ctx.defending_goal_pos, our_defenders, exposure_mate_etas)
		exposure_threat_memo.resize(our_defenders.size() + 2)
		exposure_threat_memo.fill(-1.0)
		AIActionScoring.fill_counter_opp_home(
				ctx.defending_goal_pos, opponents, opponent_caps, exposure_opp_home)
	var opp_keeper: GoalieNetworkState = ctx.snapshot.goalie_states.get(1 - ctx.team_id)
	keeper_stance = AIShotOdds.stance_of(opp_keeper, ctx.attacking_goal_pos) \
			if opp_keeper != null else AIShotOdds.Stance.UPRIGHT
	# In the zone the carrier reads our possession only of spots in it.
	_ours.fill(ctx.attacking_goal_pos, opponents, opponent_vels, opponent_caps,
			AIActionScoring.in_offensive_zone(ctx.self_pos, ctx.attacking_goal_pos),
			ctx.man_up)
	_ours.read_from_puck(ctx.self_pos.z)
	_man_up = ctx.man_up
	_attacking_goal = ctx.attacking_goal_pos
	_theirs.fill(ctx.defending_goal_pos, our_defenders, our_defender_vels, our_defender_caps)


# What the bodies in front of their keeper at `keeper` add to a shot released
# at `at` by hiding it (AIScreenField.best_uplift): `opps` (their skaters where
# the shot meets them) and ours, the carrier aside and the shooter where he
# stands now (`shooter_now`): a feed's receiver is among them, and is no screen
# on his own shot.
func _screen_at(ctx: RoleContext, at: Vector3, keeper: Vector3, opps: Array[Vector3],
		shooter_now: Vector3 = Vector3.INF) -> float:
	if not keeper.is_finite():
		return 0.0
	_screen_bodies.assign(opps)
	for b: Vector3 in our_defenders:
		if b != shooter_now:
			_screen_bodies.append(b)
	return AIScreenField.best_uplift(at, ctx.attacking_goal_pos, keeper, _screen_bodies,
			screen_cfg)


func fill_receivers(ctx: RoleContext, cur_puck_pos: Vector3) -> void:
	teammate_ids.clear()
	for peer_id: int in ctx.snapshot.skater_states:
		if peer_id == ctx.peer_id:
			continue
		if ctx.team_id_by_peer.get(peer_id, -1) == ctx.team_id:
			teammate_ids.append(peer_id)
	# Peer id order: equal reads go to the same man whatever order the snapshot
	# was filled in.
	teammate_ids.sort()

	# Pass-OPTION cache: each legal receiver's spot value at his CURRENT position
	# (goalie arc-squared to it). Legality approximates AICarrierPassSearch.search's: no
	# out-of-play receivers, and an OZ carrier counts only receivers standing
	# OZ_RECEIVE_LINE_BUFFER_M inside the line (the live pass applies that
	# buffer to the solved lead instead).
	receiver_pos.clear()
	receiver_val.clear()
	var in_oz_now: bool = zone_taken(ctx)
	for pid: int in teammate_ids:
		var tm: SkaterNetworkState = ctx.snapshot.skater_states[pid]
		if ctx.snapshot.is_out_of_play(pid):
			continue
		if in_oz_now and not AIActionScoring.in_offensive_zone(
				tm.position, ctx.attacking_goal_pos, OZ_RECEIVE_LINE_BUFFER_M):
			continue
		receiver_pos.append(tm.position)
		receiver_val.append(value_at(ctx, tm.position, ctx.self_pos, opponents))
	# The same option read at the CURRENT puck spot — the baseline a candidate's
	# option credit is measured against (see AICarrierCarrySearch._upgrade_candidate_two_ply): an
	# option already available from here belongs to the live pass in the fire
	# compete, so only the IMPROVEMENT motivates a carry. Subtracting it also
	# cancels the coarse option model's bias against the fully-priced pass
	# common-mode.
	pass_option_at_self = pass_option_from(ctx, cur_puck_pos)
	# Exact ceiling on ANY candidate's option (lane/miss/decay all ≤ 1); when
	# it can't improve on the at-self read, the per-candidate option read skips.
	pass_option_ceiling = 0.0
	for v: float in receiver_val:
		if v * PASS_OPTION_DISCOUNT > pass_option_ceiling:
			pass_option_ceiling = v * PASS_OPTION_DISCOUNT


# Every opponent dead-reckoned `time_s` ahead, into `out_buf`, index-matched to
# `opponents` — except a man backing off in front of the carrier, who gives up
# no more ice, in any direction, than his stop takes. His motion there is read
# off the carry: backing off keeps his gap, his drift across mirrors the
# carrier's, and stopping is the one choice that leaves him in the way. Carried
# on, his retreat shows every delay of the entry a blue line he has left, and
# his drift shows the far lane opening, so the carrier pulls up to wait or
# flips lanes each time it reverses (the safety read's _stopped_clearance is
# the same man). A man closing on the carrier keeps his momentum.
func project_opponents(time_s: float, out_buf: Array[Vector3]) -> void:
	out_buf.clear()
	for i: int in opponents.size():
		var v: Vector3 = opponent_vels[i]
		if _backing_off_ahead(opponents[i], v):
			out_buf.append(AITrajectory.predict_stopping(opponents[i], v, time_s,
					AIArrival.REVERSAL_BRAKE_DECEL_M_S2))
			continue
		out_buf.append(AITrajectory.predict_at(opponents[i], v, time_s))


# A man in front of the carrier, between him and the net he attacks, skating
# toward it.
func _backing_off_ahead(pos: Vector3, vel: Vector3) -> bool:
	return vel.z * _attack_z > 0.0 and (pos.z - _carrier_z) * _attack_z > 0.0


# The cost of losing the puck at `loss_point` with probability `loss_prob`: the
# opponent's possession there (AIPossessionValue), in the odds the carrier's
# gains are priced in, plus AIPossessionFloor.man_up_loss a man up. Their man there `arrive_s` from now, against our side
# carried on to then; `rival` (finite), a man of ours standing there then, on
# top of them, at his caps.
func turnover_cost(loss_point: Vector3, loss_prob: float, arrive_s: float = 0.0,
		rival: Vector3 = Vector3.INF, rival_caps: AISkaterCaps = null) -> float:
	if not loss_point.is_finite() or loss_prob <= 0.0:
		return 0.0
	if not rival.is_finite():
		return loss_prob * (_theirs.at(loss_point, arrive_s) + _man_up_loss(loss_point))
	_theirs.push_defender(rival, Vector3.ZERO, rival_caps)
	var v: float = _theirs.at(loss_point, arrive_s)
	_theirs.pop_defender()
	return loss_prob * (v + _man_up_loss(loss_point))


func _man_up_loss(loss_point: Vector3) -> float:
	return AIPossessionFloor.man_up_loss(loss_point, _attacking_goal) if _man_up else 0.0


# The most `gain × keep − the turnover the rest costs` can be worth when its gain
# is at most `gain`: a turnover pays the loser at most `paid`, the opponent's
# least possession where it can happen (AIPossessionFloor.most_lost; anywhere,
# AIPossessionValue.LEAST_VALUE). The exact ceiling the searches prune by.
# `keep` < 0: not read yet, so whichever end of [0, 1] is larger.
static func kept_ceiling(gain: float, keep: float = -1.0,
		paid: float = -AIPossessionValue.LEAST_VALUE) -> float:
	if keep < 0.0:
		return maxf(gain, paid)
	return gain * keep + (1.0 - keep) * paid


# Transition-exposure cost of losing the puck at `loss_point` with
# probability `loss_prob`, while this carrier would be recovering from
# `recover_from` — the additive counter-rush half of the turnover price
# (AIActionScoring.counter_rush_cost; plan §6). 5v5 only: 3v3 pays zero.
func counter_exposure_cost(ctx: RoleContext, loss_point: Vector3,
		loss_prob: float, recover_from: Vector3, our_goalie: Vector3) -> float:
	if ctx.team_size < 5 or loss_prob <= EXPOSURE_PROB_FLOOR:
		return 0.0
	var appetite: float = EXPOSURE_APPETITE_DEFENSE if ctx.self_is_defense \
			else EXPOSURE_APPETITE_FORWARD
	return appetite * AIActionScoring.counter_rush_cost(
			loss_point, loss_prob, ctx.defending_goal_pos, our_goalie,
			our_defenders,
			recover_from, ctx.self_max_speed,
			opponents, opponent_vels, opponent_caps,
			exposure_mate_etas, exposure_threat_memo, true, exposure_opp_home)


# ── Stateless reads every search shares ──────────────────────────────────────

# Where the carried puck sits off a body at `body_pos`, a carry-handle toward
# the attacking goal.
static func puck_pos_at(body_pos: Vector3, attacking_goal: Vector3) -> Vector3:
	var to_goal: Vector3 = attacking_goal - body_pos
	to_goal.y = 0.0
	var len_sq: float = to_goal.x * to_goal.x + to_goal.z * to_goal.z
	if len_sq < 0.0001:
		return body_pos
	var inv: float = 1.0 / sqrt(len_sq)
	return body_pos + to_goal * (inv * AIBotMechanics.CARRY_BLADE_AIM_FORWARD_M)


# The pass valve's read: the offside line reads the PUCK, which leads the body,
# so the zone is taken once the body, the puck, or the puck at release is in.
static func zone_taken(ctx: RoleContext) -> bool:
	var goal: Vector3 = ctx.attacking_goal_pos
	if AIActionScoring.in_offensive_zone(ctx.self_pos, goal):
		return true
	if ctx.snapshot.puck_state == null:
		return false
	var puck: Vector3 = ctx.snapshot.puck_state.position
	return AIActionScoring.in_offensive_zone(puck, goal) or AIActionScoring.in_offensive_zone(
			puck + ctx.self_velocity * AIBotMechanics.BOT_WRISTER_LOOKAHEAD_S, goal)


# OZ slot anchor — the slot destination and the forward axis of the
# carry search, a fixed depth off the attacking goal line.
static func slot_anchor(own_goal_dir: float) -> Vector3:
	var slot_z: float = -own_goal_dir * (GameRules.GOAL_LINE_Z - GameRules.SLOT_DIST_M)
	return Vector3(0.0, 0.0, slot_z)


# Where a pass physically leaves from: the carried puck (up to a stick's reach
# from the body), falling back to the body center when the snapshot has no
# puck, carried on to the release — the windup (BOT_WRISTER_LOOKAHEAD_S) later,
# the carrier braking through it as a pass press does — where the defenders are
# read too (opponents_release). Measured from the chest instead, the ~1 m origin
# error is a systematic over-lead on a close feed; from where he stands at the
# decision, a carrier at speed prices a lane a metre behind the one he throws.
# `pull_s` / `hold_shift`: the press first pulls the puck `hold_shift` (XZ, off
# where it is) to its hold over `pull_s`, the carrier braking through the pull
# and the windup alike, as a pass pre-aim does.
static func pass_origin(ctx: RoleContext, pull_s: float = 0.0,
		hold_shift: Vector2 = Vector2.ZERO) -> Vector3:
	var at: Vector3 = ctx.self_pos
	if ctx.snapshot.puck_state != null:
		at = Vector3(ctx.snapshot.puck_state.position.x, 0.0,
				ctx.snapshot.puck_state.position.z)
	at.x += hold_shift.x
	at.z += hold_shift.y
	var v: Vector3 = ctx.self_velocity
	var speed: float = sqrt(v.x * v.x + v.z * v.z)
	var travel: float = 0.0
	if speed >= 0.01:
		var t: float = pull_s + AIBotMechanics.BOT_WRISTER_LOOKAHEAD_S
		var b: float = GameRules.DEFAULT_SKATER_STOP_DECEL_M_S2
		travel = speed * t - 0.5 * b * t * t if speed > b * t \
				else speed * speed / (2.0 * b)
	# The boards stop him as they stop the puck: a carrier skating into the end
	# boards releases at them, not behind them.
	var ice: Vector2 = GameRules.clamp_to_rink_inner(Vector2(at.x + v.x / maxf(speed, 0.01) * travel,
			at.z + v.z / maxf(speed, 0.01) * travel), GameRules.PUCK_COLLISION_RADIUS)
	return Vector3(ice.x, 0.0, ice.y)


# The keeper's stance at a shot `t` s from now: the one he is in for a shot
# before he could stand up (AIGoalieModel.GOALIE_RECOVERY_S); upright after it,
# since when he chooses to rise is his read, not one the carrier can make. A shot
# decided with the puck at `puck`, at the net at `goal`, in tight finds him down
# (AIGoalieModel.down_in_tight): he plays a carrier there down as it comes, the
# sooner the faster it comes at the net (`closing_speed_m_s`).
func keeper_stance_at(t: float, puck: Vector3 = Vector3.INF, goal: Vector3 = Vector3.ZERO,
		closing_speed_m_s: float = 0.0) -> int:
	if puck.is_finite() and AIGoalieModel.down_in_tight(puck, goal, closing_speed_m_s):
		return AIShotOdds.Stance.DOWN
	return keeper_stance if t < AIGoalieModel.GOALIE_RECOVERY_S else AIShotOdds.Stance.UPRIGHT


# The opposing goalie's CURRENT world position; the attacking goal when his
# state isn't buffered yet.
static func goalie_now(ctx: RoleContext) -> Vector3:
	var opp_goalie: GoalieNetworkState = ctx.snapshot.goalie_states.get(1 - ctx.team_id)
	if opp_goalie == null:
		return ctx.attacking_goal_pos
	return Vector3(opp_goalie.position_x, 0.0, opp_goalie.position_z)


# How unsettled [0,1] the goalie is at a release `release_time_s` from now — the
# share of his push he has left. Cognition gate: a goalie-motion-blind tier
# (ctx.reads_goalie_motion false) reads 0.
static func goalie_unsettled_at(ctx: RoleContext, release_time_s: float,
		puck_pos_at_release: Vector3, closing_speed_m_s: float = 0.0) -> float:
	if not ctx.reads_goalie_motion:
		return 0.0
	return AIGoalieModel.goalie_unsettled(
			goalie_now(ctx), ctx.attacking_goal_pos,
			release_time_s, puck_pos_at_release, closing_speed_m_s)


# Whether a shot released at `release` by a carrier now at `from_pos` is what
# value_at prices the spot by. Outside the zone, from outside it, at a keeper
# home, the spot is worth its position and the shot (near nothing at that range)
# is never the better read, so its hold is not worth solving.
static func shot_reads(ctx: RoleContext, from_pos: Vector3, release: Vector3) -> bool:
	return AIActionScoring.in_offensive_zone(from_pos, ctx.attacking_goal_pos) \
			or AIActionScoring.in_offensive_zone(release, ctx.attacking_goal_pos) \
			or goalie_now(ctx).distance_to(ctx.attacking_goal_pos) \
					>= AIActionScoring.THREAT_GOALIE_HOME_M


# The hold a carry candidate's shot on arrival is taken from (AIShotHolds
# .solve_arrival, its share and keep left in holds), and the wait it owes before
# the press: the pull there from where the puck sits now, less the `carry_s` the
# carry gives the hands to make it.
func arrival_hold_wait(ctx: RoleContext, candidate: Vector3, arrive_vel: Vector3,
		carry_s: float) -> float:
	var aim := Vector2(ctx.attacking_goal_pos.x - candidate.x,
			ctx.attacking_goal_pos.z - candidate.z)
	if aim.length_squared() < 0.0001:
		aim = Vector2(0.0, -signf(ctx.attacking_goal_pos.z))
	var facing: Vector2 = ctx.snapshot.skater_states[ctx.peer_id].facing
	var windup: float = ctx.self_shot_lookahead_s
	holds.solve_arrival(aim.normalized(), Vector2(arrive_vel.x, arrive_vel.z), facing,
			candidate + arrive_vel * windup, carry_s + windup,
			opponents, opponent_vels, opponent_caps, ctx.self_pos)
	var puck: Vector3 = ctx.self_pos if ctx.snapshot.puck_state == null \
			else ctx.snapshot.puck_state.position
	var from := Vector2(puck.x - ctx.self_pos.x, puck.z - ctx.self_pos.z)
	return maxf(0.0, holds.pull_time(from, holds.arrival_offset, facing,
			Vector2(ctx.self_velocity.x, ctx.self_velocity.z)) - carry_s)


# Position-value scorer at `pos`, evaluated from the carrier at `from_pos`, in
# the odds of scoring:
#
#   `pos` in the zone, or the carrier is:  the shot's odds at `pos`
#   both outside:                          max(the shot, horizon_value)
#
# `opps` must already be projected to the time the actor will be at `pos`, in
# the same snapshot order as opponent_caps. The keeper is at `keeper_pos` moving
# across at `keeper_vel_x` (AIShotValue.now), or square and set on `pos` when
# `keeper_pos` is INF (AIShotValue.set_keeper), in `stance` (an
# AIShotOdds.Stance; keeper_stance_at), facing `keeper_yaw` (his rotation_y; NAN
# when not read). The actor reaches `pos` `arrive_s` from now moving at
# `arrive_vel`, which is when and how he starts for the zone from it
# (horizon_value). It takes no aim spread: the seam prices
# the chance, not the shooter. `shot_keep` is the odds the shooter still has the
# puck at the press; it discounts the shot, never the position value. `history`
# is the play the keeper saw (AIShotOdds.History): a carry he tracked there
# arrives CARRIED.
func value_at(ctx: RoleContext, pos: Vector3, from_pos: Vector3,
		opps: Array[Vector3], keeper_pos: Vector3 = Vector3.INF,
		keeper_vel_x: float = 0.0, shot_keep: float = 1.0,
		stance: int = AIShotOdds.Stance.UPRIGHT, keeper_yaw: float = NAN,
		arrive_s: float = 0.0, arrive_vel: Vector3 = Vector3.ZERO,
		history: int = AIShotOdds.History.ANY) -> float:
	if _shot_is_dead_from_here(ctx, pos, from_pos, keeper_vel_x, keeper_pos):
		return horizon_value(pos, arrive_s, arrive_vel)
	if not leaves_ahead_of_line(pos, ctx.attacking_goal_pos):
		return _regime_value(ctx, pos, from_pos, 0.0, arrive_s, arrive_vel)
	var shoot_s: float = AIActionScoring.score_shoot_value(
			pos, ctx.attacking_goal_pos, keeper_pos, opps, keeper_vel_x,
			stance, AIBotMechanics.WRISTER_SHOT_SPEED_M_S,
			opponent_caps, -1.0, keeper_yaw, AIActionScoring.FLAT_REBOUND_CREDIT, history,
			_screen_at(ctx, pos, keeper_pos, opps)) * shot_keep
	return _regime_value(ctx, pos, from_pos, shoot_s, arrive_s, arrive_vel)


# value_at for a receiver at `pos` fed from `passer` at `pass_speed`, the keeper
# square on the passer as it leaves (AIShotValue.feed). `one_timer`: he one-times
# it; otherwise he catches and charges. A goalie-motion-blind tier
# (ctx.reads_goalie_motion) reads the keeper already set on the receiver. The
# feed reaches him `arrive_s` from now, moving at `arrive_vel` (horizon_value).
# `receiver_now` is where the receiver stands as it is priced.
func feed_value_at(ctx: RoleContext, passer: Vector3, pos: Vector3, pass_speed: float,
		one_timer: bool, from_pos: Vector3, opps: Array[Vector3], arrive_s: float = 0.0,
		arrive_vel: Vector3 = Vector3.ZERO, receiver_now: Vector3 = Vector3.INF) -> float:
	if _shot_is_dead_from_here(ctx, pos, from_pos, 0.0):
		return horizon_value(pos, arrive_s, arrive_vel)
	var fed: float = AIShotValue.feed(passer, pos, pass_speed,
			ctx.attacking_goal_pos, goalie_now(ctx), one_timer) if ctx.reads_goalie_motion \
			else AIShotValue.set_keeper(pos, ctx.attacking_goal_pos)
	var screen: float = _screen_at(ctx, pos, goalie_now(ctx), opps, receiver_now)
	var shoot_s: float = AIActionScoring.with_rebound(fed + (1.0 - fed) * screen,
			AIActionScoring.FLAT_REBOUND_CREDIT)
	if shoot_s > 0.0:
		var aim: Vector3 = AIShotAim.compute_open_net_aim(pos, goalie_now(ctx),
				ctx.attacking_goal_pos.z, GameRules.NET_HALF_WIDTH,
				AIGoalieModel.GOALIE_SHADOW_HALF_M)
		shoot_s *= AIPuckLane.lane_clear(pos, aim, opps,
				AIBotMechanics.WRISTER_SHOT_SPEED_M_S, AIActionScoring.EMPTY_VEC3, opponent_caps) \
				* AIPuckLane.release_contest_clean(
						AIPuckLane.release_point_toward(pos, ctx.attacking_goal_pos),
						opps, opponent_caps)
	return _regime_value(ctx, pos, from_pos, shoot_s, arrive_s, arrive_vel)


# Whether a shot released at `release` leaves far enough in front of the goal
# line at `goal` to be a shot at all (SHOT_MIN_FORWARD_OF_LINE_M). The one gate
# for the shot now and the shot on a carry's arrival, so a carry is never priced
# at a shot the carrier would refuse once he got there.
static func leaves_ahead_of_line(release: Vector3, goal: Vector3) -> bool:
	return (release.z - goal.z) * -signf(goal.z) > SHOT_MIN_FORWARD_OF_LINE_M


# Hot-path skip (the same proof AIPossessionValue.threat_of_carrier runs): with the keeper HOME
# and still, a direct shot from OUTSIDE the attacking zone is dead, so the
# horizon branch always wins. A moving or pulled keeper voids the proof.
# `keeper_pos` INF reads the keeper where he stands now.
func _shot_is_dead_from_here(ctx: RoleContext, pos: Vector3, from_pos: Vector3,
		keeper_vel_x: float, keeper_pos: Vector3 = Vector3.INF) -> bool:
	var keeper: Vector3 = keeper_pos if keeper_pos.is_finite() else goalie_now(ctx)
	return keeper_vel_x == 0.0 \
			and not AIActionScoring.in_offensive_zone(pos, ctx.attacking_goal_pos) \
			and not AIActionScoring.in_offensive_zone(from_pos, ctx.attacking_goal_pos) \
			and keeper.distance_to(ctx.attacking_goal_pos) < AIActionScoring.THREAT_GOALIE_HOME_M


# What the puck at `pos`, outside the attacking zone, is worth past the end of
# what the carrier searches: our possession there (AIPossessionValue), on
# arrival — its man reaches it `arrive_s` from now moving at `arrive_vel`, and
# races the defence for the zone from then. The caller discounts the trip there,
# so the read's own discount of it is divided back out: delay_discount is
# exponential, so the caller's restores the read exactly, a look's premium
# decayed over the whole time and the continuation not at all.
func horizon_value(pos: Vector3, arrive_s: float = 0.0,
		arrive_vel: Vector3 = Vector3.ZERO) -> float:
	if arrive_s <= 0.0:
		return _ours.at(pos, 0.0, arrive_vel)
	return _ours.at(pos, arrive_s, arrive_vel) / AIActionScoring.delay_discount(arrive_s)


# Keeping the puck at `pos` for our man who reaches it `arrive_s` from now moving
# at `arrive_vel`, against the defence carried on to then
# (AIPossessionValue.base_at): no look, no clock.
func continuation_at(pos: Vector3, arrive_s: float = 0.0,
		arrive_vel: Vector3 = Vector3.ZERO) -> float:
	return _ours.base_at(pos, arrive_s, arrive_vel)


# Our possession of `pos` for a man who reaches it `arrive_s` from now moving at
# `arrive_vel` (AIPossessionValue.at), discounted for the wait — the worth of a
# loose puck we win there. `rival` (finite): the man we beat to it, standing
# where the race has him when ours gets there, on top of the defence carried on.
func possession_at(pos: Vector3, arrive_s: float, arrive_vel: Vector3,
		rival: Vector3 = Vector3.INF, rival_caps: AISkaterCaps = null) -> float:
	if not rival.is_finite():
		return _ours.at(pos, arrive_s, arrive_vel)
	_ours.push_defender(rival, Vector3.ZERO, rival_caps)
	var v: float = _ours.at(pos, arrive_s, arrive_vel)
	_ours.pop_defender()
	return v


# The best zone entry for our man at `pos` `start_s` from now, moving at `vel`
# (AIPossessionValue.entry_at), or `known` when none beats it.
func entry_value(pos: Vector3, start_s: float, vel: Vector3, known: float) -> float:
	return _ours.entry_at(pos, start_s, vel, known)


# The two cases of value_at: `shoot_s` is the shot's odds at `pos`. In the zone
# the shot, or keeping the puck there (continuation_at) when that is worth more.
func _regime_value(ctx: RoleContext, pos: Vector3, from_pos: Vector3,
		shoot_s: float, arrive_s: float = 0.0, arrive_vel: Vector3 = Vector3.ZERO) -> float:
	if AIActionScoring.in_offensive_zone(from_pos, ctx.attacking_goal_pos) \
			or AIActionScoring.in_offensive_zone(pos, ctx.attacking_goal_pos):
		if shoot_s >= _ours.base_ceiling(pos):
			return shoot_s
		return maxf(shoot_s, continuation_at(pos, arrive_s, arrive_vel))
	return maxf(shoot_s, horizon_value(pos, arrive_s, arrive_vel))


# The value of a man DRIVING IN from `receiver_spot`: the value he reaches by
# carrying toward the net, up to RECEIVER_DRIVE_MAX_M and only as far as the path
# stays clear (carry_strip_point). Value = the shot on arriving there
# (AICarrierArrivalShot, through this carrier's hands for anyone's drive) × keep ×
# decay(time to reach it) − the turnover where it is stripped, on the same reach/clearance
# machinery and loss pricing as the carrier's own carry,
# so both sides of a pass are valued alike. One straight drive, no search.
# Serves pass receivers, the carrier's own floor, and the entry continuation.
#
# `start_s` > 0 prices a drive that begins that far in the future (the entry
# continuation after a carry candidate): defenders are read where they will be
# then, and `from_pos` names whose regime values the reached spot. `own_hands`:
# the drive is this carrier's, so a loss on it starts his own recovery where it
# happens.
func receiver_drive_in_value(ctx: RoleContext, receiver_spot: Vector3,
		receiver_caps: AISkaterCaps,
		receiver_vel: Vector3 = Vector3.ZERO, from_pos: Vector3 = Vector3.INF,
		start_s: float = 0.0, own_hands: bool = false) -> float:
	drive_in_reached = Vector3.INF
	drive_in_release = Vector3.INF
	# A delayed offside is up: driving in from outside the zone is not on.
	if ctx.zone_entry_blocked \
			and not AIActionScoring.in_offensive_zone(receiver_spot, ctx.attacking_goal_pos):
		return 0.0
	var to_net_x: float = ctx.attacking_goal_pos.x - receiver_spot.x
	var to_net_z: float = ctx.attacking_goal_pos.z - receiver_spot.z
	var d: float = sqrt(to_net_x * to_net_x + to_net_z * to_net_z)
	# Already tight to the net: no room to improve by driving.
	if d <= RECEIVER_DRIVE_MIN_NET_DIST_M + 0.1:
		return 0.0
	# In the zone he drives the net; from outside it, only as far as the horizon,
	# where what he has is our possession of the spot (value_at).
	var reach: float = d - RECEIVER_DRIVE_MIN_NET_DIST_M
	if not AIActionScoring.in_offensive_zone(receiver_spot, ctx.attacking_goal_pos):
		reach = minf(reach, RECEIVER_DRIVE_MAX_M)
	var inv: float = 1.0 / d
	var dir_x: float = to_net_x * inv
	var dir_z: float = to_net_z * inv
	var target := Vector3(
			receiver_spot.x + dir_x * reach, 0.0, receiver_spot.z + dir_z * reach)
	# The odds he keeps it are priced over the horizon; unstripped inside it, he
	# goes on.
	var horizon_reach: float = minf(RECEIVER_DRIVE_MAX_M, reach)
	var horizon := Vector3(receiver_spot.x + dir_x * horizon_reach, 0.0,
			receiver_spot.z + dir_z * horizon_reach)
	if not AIStationSearch.is_legal_position(target) \
			or AINetObstacle.carry_path_blocked_by_net(receiver_spot, target):
		return 0.0
	var recv_speed: float = receiver_caps.max_speed if receiver_caps != null \
			else ctx.self_max_speed
	var recv_accel: float = receiver_caps.max_accel if receiver_caps != null \
			else ctx.self_max_accel
	# Momentum-honest: a man in stride carries his pace into the drive, one curling
	# back brakes it out first. Never `reach / max_speed`.
	var horizon_time: float = AIArrival.time_to_arrive(
			receiver_spot, horizon, receiver_vel, recv_speed, recv_accel)
	# A defender in the way drops keep and stops the drive where he covers it;
	# apply_escape as for the carrier's own candidates.
	var opps: Array[Vector3] = opponents
	if start_s > 0.0:
		project_opponents(start_s, _entry_buf)
		opps = _entry_buf
	var keep: float = AICarrySpace.carry_safety(
			receiver_spot, horizon, horizon_time,
			opps, opponent_vels, opponent_caps, true)
	var reached: Vector3 = AICarrySpace.carry_strip_point(
			receiver_spot, horizon, horizon_time,
			opps, opponent_vels, opponent_caps, true, true)
	if keep <= 0.0:
		drive_in_reached = reached
		return -_drive_loss_cost(ctx, reached, 1.0, own_hands)
	if reached == horizon:
		reached = target
	var t: float = AIArrival.time_to_arrive(
			receiver_spot, reached, receiver_vel, recv_speed, recv_accel)
	project_opponents(start_s + t, _drive_buf)
	# The keeper tracks the drive the whole way, so it arrives at him square and
	# set — for the carrier's own drive and a receiver's alike.
	var regime_from: Vector3 = from_pos if from_pos.is_finite() else ctx.self_pos
	var arrive_vel: Vector3 = (reached - receiver_spot) / t if t > 0.001 else receiver_vel
	# A drive is shot as any carry's arrival is, the carrier's own or a receiver's
	# alike: from the hands, against the keeper the drive leaves. Never at the
	# drive's end against a set keeper: in tight that is a shot he has dropped on
	# by the release, and it out-prices every real one.
	var advanced: float = AICarrierArrivalShot.value(self, ctx, reached, arrive_vel,
			start_s + t, regime_from, _drive_buf) * AIActionScoring.delay_discount(t)
	# He lets it go where the drive's shot is best, not where it stops. Where
	# that is, is read off the set keeper at each row the shot field is measured
	# at that the drive crosses in shooting range; the shot is then priced as the
	# end's is there and a row further out, since his hands' hold lets it go
	# later than he decides. Two full reads more, not one a row.
	var goal: Vector3 = ctx.attacking_goal_pos
	var goal_sign: float = signf(goal.z)
	var from_out: float = (goal.z - receiver_spot.z) * goal_sign
	var end_out: float = (goal.z - reached.z) * goal_sign
	var release: Vector3 = Vector3.INF
	var release_t: float = 0.0
	var before: Vector3 = Vector3.INF
	var before_t: float = 0.0
	var took_last: bool = false
	var set_best: float = AIShotValue.set_keeper(reached, goal) * AIActionScoring.delay_discount(t)
	for row_out: float in AIShotOdds.rows_out():
		if row_out <= end_out or row_out >= from_out \
				or row_out > AICarrierArrivalShot.PATH_SHOT_RANGE_M:
			continue
		var at_row: Vector3 = receiver_spot.lerp(reached,
				(from_out - row_out) / (from_out - end_out))
		var row_t: float = AIArrival.time_to_arrive(
				receiver_spot, at_row, receiver_vel, recv_speed, recv_accel)
		var set_here: float = AIShotValue.set_keeper(at_row, goal) \
				* AIActionScoring.delay_discount(row_t)
		if took_last:
			before = at_row
			before_t = row_t
		took_last = set_here > set_best
		if took_last:
			set_best = set_here
			release = at_row
			release_t = row_t
			before = Vector3.INF
	var let_go: Vector3 = reached
	if release.is_finite():
		var at_release: float = _drive_shot_at(ctx, receiver_spot, receiver_vel, release,
				release_t, start_s, regime_from)
		if at_release > advanced:
			advanced = at_release
			let_go = release
	if before.is_finite():
		var at_before: float = _drive_shot_at(ctx, receiver_spot, receiver_vel, before,
				before_t, start_s, regime_from)
		if at_before > advanced:
			advanced = at_before
			let_go = before
	drive_in_reached = reached
	drive_in_release = let_go
	return advanced * keep - _drive_loss_cost(ctx, reached, 1.0 - keep, own_hands)


# The shot a drive from `from` at `vel`, starting `start_s` from now, lets go
# passing `at` `t` later, as of the drive's start.
func _drive_shot_at(ctx: RoleContext, from: Vector3, vel: Vector3, at: Vector3, t: float,
		start_s: float, regime_from: Vector3) -> float:
	project_opponents(start_s + t, _drive_buf)
	return AICarrierArrivalShot.value(self, ctx, at, (at - from) / t if t > 0.001 else vel,
			start_s + t, regime_from, _drive_buf) * AIActionScoring.delay_discount(t)


# A drive lost at `at` with probability `lost`, as a carry candidate's strip is
# priced: the carrier's own recovery starts there, a receiver's passer stays put.
func _drive_loss_cost(ctx: RoleContext, at: Vector3, lost: float, own_hands: bool) -> float:
	if lost <= 0.0:
		return 0.0
	return turnover_cost(at, lost) + counter_exposure_cost(ctx, at, lost,
			at if own_hands else ctx.self_pos, AIRoleReads.resolve_our_goalie_pos(ctx))


# The pass-option cache's spot value for the receiver standing at `pos` (0.0 when
# he is not in it — an illegal or out-of-play receiver).
func receiver_value_at(pos: Vector3) -> float:
	for i: int in receiver_pos.size():
		if receiver_pos[i] == pos:
			return receiver_val[i]
	return 0.0


# The pass OPTION a carry candidate opens: the best cached receiver value
# reachable through a CLEAR lane from the candidate spot, priced as a future
# action — lane × completion odds × the pass's flight decay ×
# PASS_OPTION_DISCOUNT. Without it a contained carrier's retreat earns nothing,
# since separation's value is the lanes it reopens. Coarse by design (receivers
# at their CURRENT spots, lanes against CURRENT defenders): it only has to rank
# spots; the fired pass is fully solved at fire time.
func pass_option_from(ctx: RoleContext, candidate: Vector3,
		useless_below: float = 0.0) -> float:
	var best: float = 0.0
	for i: int in receiver_pos.size():
		# Receiver ceiling (exact): lane/miss/decay all ≤ 1.
		if receiver_val[i] * PASS_OPTION_DISCOUNT \
				<= maxf(best, useless_below):
			continue
		var rpos: Vector3 = receiver_pos[i]
		if AINetObstacle.pass_lane_blocked_by_net(candidate, rpos):
			continue
		if AINetObstacle.pass_crosses_own_slot(
				candidate, rpos, ctx.own_goal_dir * GameRules.GOAL_LINE_Z):
			continue
		var dist: float = candidate.distance_to(rpos)
		var pass_speed: float = AIPuckLane.pass_launch_speed(
				dist, ctx.self_wrister_shot_speed, ctx.pass_speed_scale)
		var lane: float = AIPuckLane.lane_clear(
				candidate, rpos, opponents, pass_speed,
				opponent_vels, opponent_caps)
		if lane <= 0.0:
			continue
		var option: float = receiver_val[i] \
				* lane * (1.0 - AIPuckLane.pass_miss_prob(
						dist, ctx.self_pass_aim_error_rad)) \
				* AIActionScoring.delay_discount(dist / maxf(pass_speed, 1.0)) \
				* PASS_OPTION_DISCOUNT
		if option > best:
			best = option
	return best
