class_name AIRoleSlots5

# 5v5 role-slot assignment — the position-aware sibling of AIRoleSlots (the
# 3v3 path; TeamBrain branches on team_size). Design: docs/5v5-ai-plan.md §1–§2.
#
# Same election machinery as 3v3 — a momentum-aware soonest-to-arrive race
# per slot with arrival-time hysteresis — but **group-scoped**: every 5v5 slot
# is tagged F (forwards: lobby slots C/LW/RW), D (defensemen: LD/RD) or ANY, and
# each slot's race runs inside its group, so a defenseman nearest the puck is
# not vacuumed up-ice into a forward's job. Slots elect in a fixed priority
# order (the most structurally important first), and any slot whose group ran
# out of bodies — the carrier came from that group, or a human is wandering —
# CROSS-FILLS from whoever is left, which is what makes "a D activates, a
# forward covers his point" emergent rather than scripted.
#
# Strong/weak is emergent (whichever D reaches the strong-side job first
# wins it; the brain's hysteretic strong_x sets the side), while the lobby's
# L/R label survives as a REST BIAS: a peer whose lobby position matches a
# slot's home identity gets POSITION_BIAS_S shaved off its effective arrival
# time. At rest the bias always decides (LD takes the left point); a genuine
# kinematic advantage larger than the bias still swaps the pair on a
# cross-ice swing — the real-hockey exchange.
#
# Positions come from `position_by_peer` (peer_id → lobby team_slot 0–4,
# PlayerRegistry's live view). Unknown peers default to the F group — a
# rover fills forward jobs, never a D post.

# Flat arrival-time discount for a peer whose lobby position matches the
# slot's home identity (see header). Bigger than HYSTERESIS_PENALTY_S so the
# rest state is decided by identity, small enough that real momentum wins.
const POSITION_BIAS_S: float = 0.35

# Referenced, never copied; the rationale lives on AIRoleSlots.
const HYSTERESIS_PENALTY_S: float = AIRoleSlots.HYSTERESIS_PENALTY_S

# ── Election-target geometry (metres, world coords) ─────────────────────────
# These are the RACE TARGETS the assignment queries use — "who is best placed
# to take this job" — not the behavior anchors (role behaviors own their own
# positioning). Rough centers of each job's ice, from the researched shapes
# (plan §2 / appendix).
const _POINT_INSET_M: float = 1.0        # points: just inside the blue line
const _POINT_WEAK_X_M: float = 3.0       # weak point shades central
const _NET_FRONT_OFF_M: float = 2.5      # crease-edge screen depth
const _HIGH_SLOT_DEPTH_M: float = 9.5    # F3's between-the-dots float
const _F3_WALL_INSET_M: float = 4.0      # strong-side wall lane
const _F3_WALL_DEPTH_M: float = 12.0     # half-wall height in their zone
const _F2_NET_DEPTH_M: float = 6.0       # F2's read in front of their net
const _DP_STAND_BACK_M: float = 0.5      # D pair: NZ side of the line
const _DP_WEAK_X_M: float = 5.0          # weak-side point, inside the dots
const _ZONE_NET_FRONT_M: float = 2.0     # D-zone net-front box depth
const _ZONE_SLOT_DEPTH_M: float = 5.5    # ZONE_C's mid-slot post
const _ZONE_WALL_X_M: float = 8.5        # strong winger's wall lane
const _ZONE_WALL_DEPTH_M: float = 9.5
const _ZONE_WEAK_X_M: float = 4.0        # weak winger's high-slot sag
const _ZONE_WEAK_DEPTH_M: float = 10.0
const _BREAKOUT_SWING_DEPTH_M: float = 6.0   # C's low-swing race point
const _STRETCH_WALL_INSET_M: float = 4.0     # weak winger's mid-NZ post
const _DBACK_X_M: float = 5.0            # NZ back pair, inside the dots
const _FLANK_SPREAD_M: float = 6.0       # NEUTRAL flank race offsets
const _FLANK_TRAIL_M: float = 4.0

# Group tags. F = lobby C/LW/RW, D = LD/RD.
enum Group { ANY, F, D }


# One slot's election order entry. Pure data holder filled per assign() call.
class SlotSpec:
	var slot: int
	var group: int          # Group enum
	var target: Vector3     # soonest-to-arrive race target
	var home_slot: int      # lobby team_slot whose holder gets POSITION_BIAS_S
	                        # (-1 = no identity bias)
	# Feasibility deadline (s): a pass-1 candidate whose RAW arrival time at
	# the race target exceeds this is skipped, deferring the slot to the
	# cross-fill pass. INF = no deadline (every other slot). Physical filter,
	# so hysteresis/home-bias adjustments don't enter it.
	var deadline_s: float = INF
	# Race the LATERAL trip only (x position and x velocity): the slot is a
	# side of the ice, and how deep its holder plays along that side is the
	# role's own business — the strong point's pinch must not lose him the job.
	var lateral_race: bool = false
	# Our goal's z-sign for a post whose deadline only asks a body to be back
	# (our line's): one already deeper meets it. 0 = race the target itself.
	var deadline_own_dir: float = 0.0
	# The z of the carrier that deadline is read off.
	var deadline_carrier_z: float = 0.0

	static func make(p_slot: int, p_group: int, p_target: Vector3,
			p_home_slot: int = -1) -> SlotSpec:
		var s := SlotSpec.new()
		s.slot = p_slot
		s.group = p_group
		s.target = p_target
		s.home_slot = p_home_slot
		return s


# Is `slot` one of the five D-zone hybrid-coverage areas? The brain uses this to
# pull the zone roles into the man partition (they cover a man like MARK does,
# just restricted to the ice they own).
static func is_zone_slot(slot: int) -> bool:
	return slot == AIRoleSlots.Slot.ZONE_D_STRONG \
			or slot == AIRoleSlots.Slot.ZONE_D_WEAK \
			or slot == AIRoleSlots.Slot.ZONE_C \
			or slot == AIRoleSlots.Slot.ZONE_W_STRONG \
			or slot == AIRoleSlots.Slot.ZONE_W_WEAK


# The other label of `slot`'s strong/weak zone pair (the D pair, the winger
# pair), or NONE for any other slot.
static func zone_pair_partner(slot: int) -> int:
	match slot:
		AIRoleSlots.Slot.ZONE_D_STRONG:
			return AIRoleSlots.Slot.ZONE_D_WEAK
		AIRoleSlots.Slot.ZONE_D_WEAK:
			return AIRoleSlots.Slot.ZONE_D_STRONG
		AIRoleSlots.Slot.ZONE_W_STRONG:
			return AIRoleSlots.Slot.ZONE_W_WEAK
		AIRoleSlots.Slot.ZONE_W_WEAK:
			return AIRoleSlots.Slot.ZONE_W_STRONG
		_:
			return AIRoleSlots.Slot.NONE


# Assigns each teammate to a 5v5 slot. Same contract as AIRoleSlots.assign
# plus `position_by_peer` (peer_id → lobby team_slot). `kept` (peer_id → slot)
# names bodies that hold their slot without racing for it — the brain's call
# (TeamBrain._keep_the_labels_men_need). `man_up`: we have more skaters on the
# ice, and OZONE is AIPowerPlayShape's 1-3-1. `man_down`: we have fewer, and
# our puck is not attacked with (_kill_possession_specs); `numbers_up` is then
# whether its carrier has a break. Returns Dictionary[peer_id, AIRoleSlots.Slot].
static func assign(
		snapshot: WorldSnapshot,
		team_id: int,
		own_goal_z: float,
		state: int,
		team_id_by_peer: Dictionary,
		prev_assignments: Dictionary,
		strong_x: float,
		caps_by_peer: Dictionary,
		position_by_peer: Dictionary,
		carrier_lane: int = 0,
		kept: Dictionary = {},
		man_up: bool = false,
		man_down: bool = false,
		numbers_up: bool = false) -> Dictionary[int, int]:
	var result: Dictionary[int, int] = {}
	if snapshot == null:
		return result

	var teammates: Array[int] = []
	for peer_id: int in snapshot.skater_states:
		if team_id_by_peer.get(peer_id, -1) == team_id:
			teammates.append(peer_id)
	if teammates.is_empty():
		return result

	var assigned: Dictionary = {}
	var carrier_pid: int = snapshot.puck_state.carrier_peer_id if snapshot.puck_state else -1

	# Fixed CARRIER for the possession states, exactly like 3v3. NEUTRAL has one
	# only while a draw is live (AIDrawRead): he is the chaser the shape needs.
	if state == AIPossessionState.State.OZONE \
			or state == AIPossessionState.State.TRANS_OFFENSE \
			or state == AIPossessionState.State.BREAKOUT \
			or state == AIPossessionState.State.NEUTRAL:
		if carrier_pid != -1 and team_id_by_peer.get(carrier_pid, -1) == team_id:
			result[carrier_pid] = AIRoleSlots.Slot.CARRIER
			assigned[carrier_pid] = true

	var puck_pos: Vector3 = snapshot.puck_state.position if snapshot.puck_state else Vector3.ZERO
	var specs: Array[SlotSpec]
	var power_play: bool = man_up and state == AIPossessionState.State.OZONE \
			and not AIPowerPlayShape.off_for_measurement
	if power_play:
		specs = AIPowerPlayShape.specs(own_goal_z, teammates.size())
		if assigned.has(carrier_pid) and snapshot.skater_states.has(carrier_pid):
			AIPowerPlayShape.drop_the_carriers_post(specs, carrier_pid,
					snapshot.skater_states[carrier_pid].position, prev_assignments)
	elif man_down and _is_our_puck(state):
		specs = _kill_possession_specs(state, own_goal_z, strong_x, puck_pos, carrier_lane,
				numbers_up)
	else:
		specs = _specs_for_state(state, own_goal_z, strong_x, puck_pos, carrier_lane)
	if not power_play and not man_down and state == AIPossessionState.State.OZONE \
			and assigned.has(carrier_pid) \
			and _group_of(carrier_pid, position_by_peer) == Group.D \
			and snapshot.skater_states.has(carrier_pid):
		_settle_the_carriers_point(specs, snapshot.skater_states[carrier_pid].position,
				own_goal_z, _point_given_to_a_forward(prev_assignments, position_by_peer))

	# TRANS_DEFENSE: our line's posts are held only by a body that can be SET on
	# them before the carrier gets there (the brake margin: the seconds a skater
	# at league top speed needs to shed it, the same set-arrival quantity the
	# race-home primitives use). A D caught up-ice could chase the rush forever
	# without getting goal-side, so an infeasible D group hands the post to the
	# best body from any group (see pass 1) — the forward who is back fills it —
	# and the caught D fall to the posts up the ice.
	if state == AIPossessionState.State.TRANS_DEFENSE and carrier_pid != -1 \
			and team_id_by_peer.get(carrier_pid, -1) != team_id \
			and snapshot.skater_states.has(carrier_pid):
		_apply_back_line_deadlines(specs, snapshot.skater_states[carrier_pid],
				caps_by_peer.get(carrier_pid))

	# Pass 1 — group-scoped elections in priority order. A slot whose group
	# has no free peer left is deferred to the cross-fill pass.
	var deferred: Array[SlotSpec] = []
	# Fewer bodies than posts (a man in the penalty box, a seat nobody holds):
	# pass 2 has no spare to hand out, so a D-zone post whose group is empty
	# would be the one left open, and the lower posts would be full.
	var short_handed: bool = teammates.size() < specs.size()
	_seat_the_kept(specs, kept, teammates, result, assigned)
	if state == AIPossessionState.State.NEUTRAL and assigned.has(carrier_pid):
		specs.remove_at(0)
	var carrier_depth_z: float = NAN
	if carrier_pid != -1 and snapshot.skater_states.has(carrier_pid):
		carrier_depth_z = snapshot.skater_states[carrier_pid].position.z
	var flanks_seated: bool = false
	for spec: SlotSpec in specs:
		if AIPowerPlayShape.is_flank(spec.slot):
			if not flanks_seated:
				AIPowerPlayShape.seat_the_flanks(specs, snapshot, teammates, assigned, result,
						prev_assignments, caps_by_peer, position_by_peer, own_goal_z)
				flanks_seated = true
			continue
		if spec.slot == AIRoleSlots.Slot.HIGH_SLOT:
			_race_the_high_slot_to_a_vacated_point(spec, specs, result, snapshot, own_goal_z)
		var pid: int = _pick_soonest(snapshot, teammates, assigned,
				prev_assignments, spec, caps_by_peer, position_by_peer, true)
		if pid == -1 and spec.deadline_s < INF:
			# INFEASIBILITY deferral, not an empty group: the group had bodies,
			# none of them can do the job in time. That slot needs the best
			# available body AT ITS OWN PRIORITY — waiting for the pass-2
			# cross-fill would let every lower-priority slot consume the forwards
			# first, and the only peer left for our line would be one of the very
			# defensemen just ruled out. (Empty-group deferrals still wait for
			# pass 2: there the slot genuinely wants whoever is spare.) Only a
			# body goal-side of the carrier can hold a post in front of him, so
			# the soonest of those, from any group; a man behind the play is the
			# soonest to the spot only because the carrier is already past it.
			# Goal-side counts a body level with him, a stick back at most
			# (AIBotMechanics.BLADE_REACH_M: his stick still on the carrier): the
			# posts ride with the carrier, so the D riding him back across our
			# line are never deeper than him, and read strictly the post fell to
			# a forward flying in from behind the play (#899).
			pid = _pick_soonest(snapshot, teammates, assigned,
					prev_assignments, spec, caps_by_peer, position_by_peer, false,
					carrier_depth_z - signf(own_goal_z) * AIBotMechanics.BLADE_REACH_M,
					own_goal_z)
			if pid == -1:
				pid = _pick_soonest(snapshot, teammates, assigned,
						prev_assignments, spec, caps_by_peer, position_by_peer, false)
		if pid == -1 and short_handed and is_zone_slot(spec.slot):
			# The posts are in order of importance, so this one takes a body
			# from any group now: with a defenseman off, a forward fronts the
			# net and it is the weak-side winger's ice that goes uncovered.
			pid = _pick_soonest(snapshot, teammates, assigned,
					prev_assignments, spec, caps_by_peer, position_by_peer, false)
		if pid == -1:
			deferred.append(spec)
			continue
		result[pid] = spec.slot
		assigned[pid] = true

	# Pass 2 — cross-fill: deferred slots take whoever is left, any group.
	for spec: SlotSpec in deferred:
		var pid: int = _pick_soonest(snapshot, teammates, assigned,
				prev_assignments, spec, caps_by_peer, position_by_peer, false)
		if pid == -1:
			break  # fewer peers than slots (short roster) — done
		result[pid] = spec.slot
		assigned[pid] = true

	# Remainder — peers beyond the spec'd slots play a real job, never stand
	# slotless. The non-possession states spec five slots, so a remainder there
	# is a genuinely extra body and gets MARK.
	#
	# The OUR-POSSESSION states spec only four, because CARRIER is assigned only
	# while one of ours really holds the puck — so every pass in flight leaves a
	# body over, and so does a D carrying on his point (_settle_the_carriers_point).
	# Never MARK: the threat partition does not run outside DZONE /
	# TRANS_DEFENSE, so MARK would fall to its recovery argmax, a defender's read
	# pointed at our own end. In the O-zone he is the third low forward, a
	# FINISHER (holding his station while a pass travels); in transition SUPPORT,
	# which orients off resolve_offensive_play_ref and so answers a pass in
	# flight with the puck. SUPPORT's O-zone post is at their line, and a low
	# man sent there on every pass is how the attack ends up four high.
	var spare_slot: int = AIRoleSlots.Slot.MARK
	if man_down and _is_our_puck(state):
		spare_slot = AIRoleSlots.Slot.SUPPORT
	elif state == AIPossessionState.State.OZONE:
		spare_slot = AIRoleSlots.Slot.FINISHER
	elif state == AIPossessionState.State.TRANS_OFFENSE \
			or state == AIPossessionState.State.BREAKOUT:
		spare_slot = AIRoleSlots.Slot.SUPPORT
	for pid: int in teammates:
		if not assigned.has(pid):
			result[pid] = spare_slot

	return result


static func _is_our_puck(state: int) -> bool:
	return state == AIPossessionState.State.OZONE \
			or state == AIPossessionState.State.TRANS_OFFENSE \
			or state == AIPossessionState.State.BREAKOUT


# Our puck a man down. Breaking out, the ordinary outlets less the stretch man;
# up the ice a pair holds our line (the neutral shape's, a forward filling for a
# D who carries) and the rest support from behind the puck. With a break
# (`numbers_up`) one forward goes with the carrier.
static func _kill_possession_specs(state: int, own_goal_z: float, strong_x: float,
		puck_pos: Vector3, carrier_lane: int, numbers_up: bool) -> Array[SlotSpec]:
	var own_dir: float = signf(own_goal_z)
	if state == AIPossessionState.State.BREAKOUT:
		var out: Array[SlotSpec] = _breakout_post_specs(own_goal_z, own_dir, strong_x,
				GameRules.RINK_HALF_WIDTH, own_dir * GameRules.BLUE_LINE_Z, puck_pos)
		for i: int in out.size():
			if out[i].slot == AIRoleSlots.Slot.BREAKOUT_STRETCH:
				out.remove_at(i)
				break
		return out
	var our_blue_z: float = own_dir * GameRules.BLUE_LINE_Z
	var specs: Array[SlotSpec] = [
		SlotSpec.make(AIRoleSlots.Slot.DBACK_L, Group.D,
				Vector3(-_DBACK_X_M, 0.0, our_blue_z), _side_home_d(-1.0, own_goal_z)),
		SlotSpec.make(AIRoleSlots.Slot.DBACK_R, Group.D,
				Vector3(_DBACK_X_M, 0.0, our_blue_z), _side_home_d(1.0, own_goal_z)),
	]
	if not numbers_up:
		return specs
	if state == AIPossessionState.State.OZONE:
		specs.append(SlotSpec.make(AIRoleSlots.Slot.NET_FRONT, Group.F,
				Vector3(0.0, 0.0, -own_dir * (GameRules.GOAL_LINE_Z - _NET_FRONT_OFF_M))))
	else:
		specs.append(SlotSpec.make(AIRoleSlots.Slot.LANE_L, Group.F,
				Vector3(AIRoleRushLane.lane_x(AIRoleRushLane.filled_lane(carrier_lane, -1.0)),
						0.0, puck_pos.z)))
	return specs


# ── Per-state slot specs (priority-ordered) ──────────────────────────────────

static func _specs_for_state(state: int, own_goal_z: float, strong_x: float,
		puck_pos: Vector3, carrier_lane: int) -> Array[SlotSpec]:
	var own_dir: float = signf(own_goal_z)
	var our_net := Vector3(0.0, 0.0, own_goal_z)
	var half_w: float = GameRules.RINK_HALF_WIDTH
	# Depth helpers: their zone grows along -own_dir, ours along +own_dir.
	var opp_goal_z: float = -own_dir * GameRules.GOAL_LINE_Z
	var opp_blue_z: float = -own_dir * GameRules.BLUE_LINE_Z
	var our_blue_z: float = own_dir * GameRules.BLUE_LINE_Z

	match state:
		AIPossessionState.State.OZONE:
			var point_strong := SlotSpec.make(AIRoleSlots.Slot.POINT_STRONG, Group.D,
					Vector3(strong_x * GameRules.END_ZONE_FACEOFF_DOT_X, 0.0,
							opp_blue_z - own_dir * _POINT_INSET_M),
					_side_home_d(strong_x, own_goal_z))
			point_strong.lateral_race = true
			var point_weak := SlotSpec.make(AIRoleSlots.Slot.POINT_WEAK, Group.D,
					Vector3(-strong_x * _POINT_WEAK_X_M, 0.0,
							opp_blue_z - own_dir * _POINT_INSET_M),
					_side_home_d(-strong_x, own_goal_z))
			point_weak.lateral_race = true
			return [
				point_strong,
				point_weak,
				SlotSpec.make(AIRoleSlots.Slot.NET_FRONT, Group.F,
						Vector3(0.0, 0.0, opp_goal_z + own_dir * _NET_FRONT_OFF_M)),
				SlotSpec.make(AIRoleSlots.Slot.HIGH_SLOT, Group.F,
						Vector3(0.0, 0.0, opp_goal_z + own_dir * _HIGH_SLOT_DEPTH_M),
						0),  # the C's rest job — F3 duty splits off the pivot
			]

		AIPossessionState.State.FORECHECK:
			# The line pair races the lateral trip, like the points: a strong D
			# pinching down his wall is still the strong-side D.
			var dp_strong := SlotSpec.make(AIRoleSlots.Slot.DP_STRONG, Group.D,
					Vector3(strong_x * GameRules.END_ZONE_FACEOFF_DOT_X, 0.0,
							opp_blue_z + own_dir * _DP_STAND_BACK_M),
					_side_home_d(strong_x, own_goal_z))
			dp_strong.lateral_race = true
			var dp_weak := SlotSpec.make(AIRoleSlots.Slot.DP_WEAK, Group.D,
					Vector3(-strong_x * _DP_WEAK_X_M, 0.0,
							opp_blue_z + own_dir * _DP_STAND_BACK_M),
					_side_home_d(-strong_x, own_goal_z))
			dp_weak.lateral_race = true
			return [
				SlotSpec.make(AIRoleSlots.Slot.F1_PRESSURE, Group.F, puck_pos),
				dp_strong,
				dp_weak,
				SlotSpec.make(AIRoleSlots.Slot.F2_NET, Group.F,
						Vector3(0.0, 0.0, opp_goal_z + own_dir * _F2_NET_DEPTH_M), 0),
				SlotSpec.make(AIRoleSlots.Slot.F3_WALL, Group.F,
						Vector3(strong_x * (half_w - _F3_WALL_INSET_M), 0.0,
								opp_goal_z + own_dir * _F3_WALL_DEPTH_M),
						_side_home_f(strong_x, own_goal_z)),
			]

		AIPossessionState.State.DZONE:
			return [
				# Puck-side D takes the battle (race to the puck, D-scoped);
				# far D fronts the net.
				SlotSpec.make(AIRoleSlots.Slot.ZONE_D_STRONG, Group.D, puck_pos,
						_side_home_d(strong_x, own_goal_z)),
				SlotSpec.make(AIRoleSlots.Slot.ZONE_D_WEAK, Group.D,
						Vector3(-strong_x * 1.0, 0.0,
								own_goal_z - own_dir * _ZONE_NET_FRONT_M),
						_side_home_d(-strong_x, own_goal_z)),
				SlotSpec.make(AIRoleSlots.Slot.ZONE_C, Group.F,
						Vector3(strong_x * 1.5, 0.0,
								own_goal_z - own_dir * _ZONE_SLOT_DEPTH_M),
						0),
				SlotSpec.make(AIRoleSlots.Slot.ZONE_W_STRONG, Group.F,
						Vector3(strong_x * _ZONE_WALL_X_M, 0.0,
								own_goal_z - own_dir * _ZONE_WALL_DEPTH_M),
						_side_home_f(strong_x, own_goal_z)),
				SlotSpec.make(AIRoleSlots.Slot.ZONE_W_WEAK, Group.F,
						Vector3(-strong_x * _ZONE_WEAK_X_M, 0.0,
								own_goal_z - own_dir * _ZONE_WEAK_DEPTH_M),
						_side_home_f(-strong_x, own_goal_z)),
			]

		AIPossessionState.State.BREAKOUT:
			return _breakout_post_specs(own_goal_z, own_dir, strong_x,
					half_w, our_blue_z, puck_pos)

		AIPossessionState.State.TRANS_DEFENSE:
			# The 1-1-3, filled from the back: our line's three posts elect first,
			# each with its deadline (_apply_back_line_deadlines), so a body that
			# can get there in time holds it whatever his position, and the
			# forwards left over are the two "1"s up the ice: the high man the
			# soonest of them to the puck, so a man short the middle is the post
			# that goes unfilled.
			return [
				SlotSpec.make(AIRoleSlots.Slot.BACK_STRONG, Group.D,
						AIRoleSlots.back_post(own_goal_z, puck_pos,
								strong_x * AIRoleSlots.BACK_LANE_X_M),
						_side_home_d(strong_x, own_goal_z)),
				SlotSpec.make(AIRoleSlots.Slot.BACK_MID, Group.D,
						AIRoleSlots.back_post(own_goal_z, puck_pos,
								-strong_x * AIRoleNeutralZone.BACK_MID_SHADE_M),
						_side_home_d(-strong_x, own_goal_z)),
				SlotSpec.make(AIRoleSlots.Slot.BACK_WEAK, Group.F,
						AIRoleSlots.back_post(own_goal_z, puck_pos,
								-strong_x * AIRoleSlots.BACK_LANE_X_M),
						_side_home_f(-strong_x, own_goal_z)),
				SlotSpec.make(AIRoleSlots.Slot.NZ_F1, Group.F, puck_pos),
				SlotSpec.make(AIRoleSlots.Slot.NZ_MID, Group.F,
						Vector3(AIRoleNeutralZone.mid_x(puck_pos.x), 0.0, 0.0), 0),
			]

		AIPossessionState.State.TRANS_OFFENSE:
			return [
				SlotSpec.make(AIRoleSlots.Slot.DVALVE, Group.D, our_net),
				SlotSpec.make(AIRoleSlots.Slot.LANE_L, Group.F,
						Vector3(AIRoleRushLane.lane_x(
								AIRoleRushLane.filled_lane(carrier_lane, -1.0)), 0.0, puck_pos.z),
						_side_home_f(-1.0, own_goal_z)),
				SlotSpec.make(AIRoleSlots.Slot.LANE_R, Group.F,
						Vector3(AIRoleRushLane.lane_x(
								AIRoleRushLane.filled_lane(carrier_lane, 1.0)), 0.0, puck_pos.z),
						_side_home_f(1.0, own_goal_z)),
				# The trailer cross-fills by construction: it's the leftover
				# F when a D carries, the activating D when a forward does.
				SlotSpec.make(AIRoleSlots.Slot.TRAILER, Group.ANY,
						Vector3(0.0, 0.0, puck_pos.z + own_dir * 6.0)),
			]

		AIPossessionState.State.NEUTRAL:
			return [
				# A loose puck is everyone's puck — the retrieval race is
				# global (ANY), so a D nearest a faceoff scrum still takes it.
				SlotSpec.make(AIRoleSlots.Slot.CHASE, Group.ANY, puck_pos),
				SlotSpec.make(AIRoleSlots.Slot.DBACK_L, Group.D,
						Vector3(-_DBACK_X_M, 0.0, our_blue_z), _side_home_d(-1.0, own_goal_z)),
				SlotSpec.make(AIRoleSlots.Slot.DBACK_R, Group.D,
						Vector3(_DBACK_X_M, 0.0, our_blue_z), _side_home_d(1.0, own_goal_z)),
				SlotSpec.make(AIRoleSlots.Slot.FLANK_L, Group.F,
						Vector3(puck_pos.x - _FLANK_SPREAD_M, 0.0,
								puck_pos.z + own_dir * _FLANK_TRAIL_M),
						_side_home_f(-1.0, own_goal_z)),
				SlotSpec.make(AIRoleSlots.Slot.FLANK_R, Group.F,
						Vector3(puck_pos.x + _FLANK_SPREAD_M, 0.0,
								puck_pos.z + own_dir * _FLANK_TRAIL_M),
						_side_home_f(1.0, own_goal_z)),
			]

	var empty: Array[SlotSpec] = []
	return empty


# Where `slot` is raced to in `state` (the election's own target), INF for a slot
# the state does not elect.
static func post_of(slot: int, state: int, own_goal_z: float, strong_x: float,
		puck_pos: Vector3) -> Vector3:
	for spec: SlotSpec in _specs_for_state(state, own_goal_z, strong_x, puck_pos, 0):
		if spec.slot == slot:
			return spec.target
	return Vector3.INF


# Seats each `kept` body on his slot ahead of every race, and takes the slot out
# of the election.
static func _seat_the_kept(specs: Array[SlotSpec], kept: Dictionary,
		teammates: Array[int], result: Dictionary[int, int], assigned: Dictionary) -> void:
	for pid: int in kept:
		if assigned.has(pid) or not teammates.has(pid):
			continue
		for i: int in specs.size():
			if specs[i].slot == kept[pid]:
				result[pid] = specs[i].slot
				assigned[pid] = true
				specs.remove_at(i)
				break


# Sets each back-line post's deadline: the carrier's arrival there less the
# brake margin.
static func _apply_back_line_deadlines(specs: Array[SlotSpec],
		cs: SkaterNetworkState, c_caps: AISkaterCaps) -> void:
	var c_speed: float = c_caps.max_speed if c_caps != null \
			else AIArrival.SKATER_REF_SPEED_M_S
	var set_margin_s: float = GameRules.DEFAULT_SKATER_MAX_SPEED_M_S \
			/ AISteering.ARRIVAL_BRAKE_DECEL_M_S2
	for spec: SlotSpec in specs:
		if spec.slot == AIRoleSlots.Slot.BACK_STRONG \
				or spec.slot == AIRoleSlots.Slot.BACK_MID \
				or spec.slot == AIRoleSlots.Slot.BACK_WEAK:
			spec.deadline_s = maxf(AIArrival.time_to_arrive(
					cs.position, spec.target, cs.velocity, c_speed) - set_margin_s, 0.0)
			spec.deadline_own_dir = signf(spec.target.z)
			spec.deadline_carrier_z = cs.position.z


# The four breakout post specs: the outlets a carrier breaking out reads for.
static func _breakout_post_specs(own_goal_z: float, own_dir: float,
		strong_x: float, half_w: float, our_blue_z: float,
		puck_pos: Vector3) -> Array[SlotSpec]:
	return [
		SlotSpec.make(AIRoleSlots.Slot.BREAKOUT_D2, Group.D,
				AIRoleBreakout.weak_search_center(puck_pos, -strong_x)),
		SlotSpec.make(AIRoleSlots.Slot.BREAKOUT_STRONG, Group.F,
				Vector3(strong_x * (half_w - 2.0), 0.0, our_blue_z),
				_side_home_f(strong_x, own_goal_z)),
		SlotSpec.make(AIRoleSlots.Slot.BREAKOUT_C, Group.F,
				Vector3(0.0, 0.0, own_goal_z - own_dir * _BREAKOUT_SWING_DEPTH_M),
				0),
		SlotSpec.make(AIRoleSlots.Slot.BREAKOUT_STRETCH, Group.F,
				Vector3(-strong_x * (half_w - _STRETCH_WALL_INSET_M), 0.0, 0.0),
				_side_home_f(-strong_x, own_goal_z)),
	]


# Home identity for a side-signed D slot: the lobby D (LD 3 / RD 4) whose home
# side (PlayerRules.home_side_x) is the slot's world-X side.
static func _side_home_d(side_x: float, own_goal_z: float) -> int:
	return 3 if side_x * PlayerRules.home_side_x(3, own_goal_z) > 0.0 else 4


# Same for the side-signed F wall slots: LW (1) / RW (2).
static func _side_home_f(side_x: float, own_goal_z: float) -> int:
	return 1 if side_x * PlayerRules.home_side_x(1, own_goal_z) > 0.0 else 2


# ── Election ─────────────────────────────────────────────────────────────────

# Soonest-to-arrive election with hysteresis + home-identity bias, scoped to
# the spec's group when `group_scoped` (pass 1) and open to everyone
# otherwise (pass 2 cross-fill). A finite `goal_side_of_z` admits only bodies
# nearer our net (`own_goal_z`) than that z. A post on our line nobody in the
# running can be on by its deadline is a line already lost: its holder rides the
# carrier back rather than holding it, so a body riding him back (_rides_back)
# meets the deadline and races only his trip across to its lane, with no
# identity bias (POSITION_BIAS_S, the rest state's) to give way to. Raced up to
# the post, the man riding the carrier back hardest has the most to brake out,
# and loses the carrier to a slower teammate.
static func _pick_soonest(
		snapshot: WorldSnapshot,
		teammates: Array[int],
		assigned: Dictionary,
		prev_assignments: Dictionary,
		spec: SlotSpec,
		caps_by_peer: Dictionary,
		position_by_peer: Dictionary,
		group_scoped: bool,
		goal_side_of_z: float = NAN,
		own_goal_z: float = 0.0) -> int:
	var line_lost: bool = spec.deadline_own_dir != 0.0 and spec.deadline_s < INF
	if line_lost:
		for pid: int in teammates:
			if _in_running(snapshot, pid, assigned, spec, position_by_peer, group_scoped,
					goal_side_of_z, own_goal_z) \
					and _race_time(snapshot.skater_states[pid], spec, caps_by_peer.get(pid)) \
							<= spec.deadline_s:
				line_lost = false
				break
	var best_pid: int = -1
	var best_score: float = INF
	for pid: int in teammates:
		if not _in_running(snapshot, pid, assigned, spec, position_by_peer, group_scoped,
				goal_side_of_z, own_goal_z):
			continue
		var s: SkaterNetworkState = snapshot.skater_states[pid]
		var t: float = _race_time(s, spec, caps_by_peer.get(pid))
		# Feasibility deadline (pass 1 only): a candidate who can't make the
		# race target in time is no candidate — defer to cross-fill rather
		# than electing a body that can never do the job. Raw kinematic t;
		# the stickiness/identity adjustments below are preferences, not
		# physics, so they don't buy time against the deadline.
		var riding_back: bool = line_lost and _rides_back(s, spec)
		if group_scoped and spec.deadline_s < INF and not riding_back \
				and _deadline_time(s, spec, t) > spec.deadline_s:
			continue
		if riding_back:
			t = _lane_time(s, spec, caps_by_peer.get(pid))
		if _hysteresis_class(prev_assignments.get(pid, AIRoleSlots.Slot.NONE)) \
				!= _hysteresis_class(spec.slot):
			t += HYSTERESIS_PENALTY_S
		if spec.home_slot != -1 and position_by_peer.get(pid, -1) == spec.home_slot \
				and not riding_back:
			t -= POSITION_BIAS_S
		if t < best_score or (t == best_score and (best_pid == -1 or pid < best_pid)):
			best_score = t
			best_pid = pid
	return best_pid


# Whether `pid` may stand in `spec`'s election: not yet assigned, of its group
# when `group_scoped`, and goal-side of `goal_side_of_z` when that is finite.
static func _in_running(snapshot: WorldSnapshot, pid: int, assigned: Dictionary,
		spec: SlotSpec, position_by_peer: Dictionary, group_scoped: bool,
		goal_side_of_z: float, own_goal_z: float) -> bool:
	if assigned.has(pid):
		return false
	if group_scoped and spec.group != Group.ANY \
			and _group_of(pid, position_by_peer) != spec.group:
		return false
	return is_nan(goal_side_of_z) or signf(own_goal_z) * snapshot.skater_states[pid].position.z \
			> signf(own_goal_z) * goal_side_of_z


# A body's raw arrival time at `spec`'s race target: the lateral trip alone for
# a lateral race, else the whole trip.
static func _race_time(s: SkaterNetworkState, spec: SlotSpec, caps: AISkaterCaps) -> float:
	if spec.lateral_race:
		return _lane_time(s, spec, caps)
	return AIArrival.time_to_arrive(s.position, spec.target, s.velocity, _speed_of(caps))


# A body's trip across to `spec`'s target's x, from his x and x velocity.
static func _lane_time(s: SkaterNetworkState, spec: SlotSpec, caps: AISkaterCaps) -> float:
	return AIArrival.time_to_arrive(
			Vector3(s.position.x, 0.0, 0.0), Vector3(spec.target.x, 0.0, 0.0),
			Vector3(s.velocity.x, 0.0, 0.0), _speed_of(caps))


static func _speed_of(caps: AISkaterCaps) -> float:
	return caps.max_speed if caps != null else AIArrival.SKATER_REF_SPEED_M_S


# The raw time a body needs to be set on `spec`'s post for its deadline: `t`, or
# none for our line (deadline_own_dir set) from a body already deeper than it —
# he is goal-side of the rush already, and which lane of the line he holds is
# the race's business, not the deadline's.
static func _deadline_time(s: SkaterNetworkState, spec: SlotSpec, t: float) -> float:
	if spec.deadline_own_dir != 0.0 \
			and spec.deadline_own_dir * s.position.z > spec.deadline_own_dir * spec.target.z:
		return 0.0
	return t


# Whether a body rides the carrier back to `spec`'s lost line: already deeper
# than its post, or skating back goal-side of the carrier coming at it, level
# with him a stick back at most (AIBotMechanics.BLADE_REACH_M: his stick still
# on the carrier). Never the post's depth alone: of a pair riding a carrier
# back, the man off his lane crosses that depth first, and would take the
# carrier's post from the partner who is on it.
static func _rides_back(s: SkaterNetworkState, spec: SlotSpec) -> bool:
	var depth: float = spec.deadline_own_dir * s.position.z
	if depth > spec.deadline_own_dir * spec.target.z:
		return true
	return spec.deadline_own_dir * s.velocity.z > 0.0 \
			and depth > spec.deadline_own_dir * spec.deadline_carrier_z \
					- AIBotMechanics.BLADE_REACH_M


static func _group_of(pid: int, position_by_peer: Dictionary) -> int:
	var lobby_slot: int = position_by_peer.get(pid, 0)
	return Group.D if PlayerRules.is_defense_slot(lobby_slot) else Group.F


# A D carrying the puck on his point IS that point: the point slot nearer him
# leaves the election, and the forward it would have pulled up to the line stays
# low as the spare. Once he has left it (the pinch rotation's read,
# AIRoleDefenseman.carrier_off_the_point) that point is the forwards', raced for
# on the whole trip up to it, and his partner keeps the other. `covered` (a
# forward held a point last tick) drops the read's slack, so a cover already
# made holds until he is back on the stand.
static func _settle_the_carriers_point(specs: Array[SlotSpec], carrier_pos: Vector3,
		own_goal_z: float, covered: bool) -> void:
	var nearest: int = -1
	var nearest_dx: float = INF
	for i: int in specs.size():
		if specs[i].slot != AIRoleSlots.Slot.POINT_STRONG \
				and specs[i].slot != AIRoleSlots.Slot.POINT_WEAK:
			continue
		var dx: float = absf(specs[i].target.x - carrier_pos.x)
		if dx < nearest_dx:
			nearest_dx = dx
			nearest = i
	if nearest == -1:
		return
	var depth_inside: float = -signf(own_goal_z) * carrier_pos.z - GameRules.BLUE_LINE_Z
	if not AIRoleDefenseman.carrier_off_the_point(depth_inside, covered):
		specs.remove_at(nearest)
		return
	specs[nearest].group = Group.F
	specs[nearest].home_slot = -1
	specs[nearest].lateral_race = false


# HIGH_SLOT's job while a D is off his point is that point
# (AIRoleDefenseman.rotate_up_to_point, the strong point read first), so it is
# raced for there, by any forward: raced to its post in the slot, the label
# goes to a low man and he skates up past the forward already beside the point.
static func _race_the_high_slot_to_a_vacated_point(high_slot: SlotSpec, specs: Array[SlotSpec],
		result: Dictionary[int, int], snapshot: WorldSnapshot, own_goal_z: float) -> void:
	var puck_depth: float = AIZoneCoverage.depth_of(-own_goal_z, snapshot.puck_state.position) \
			if snapshot.puck_state != null else INF
	for point: SlotSpec in specs:
		if point.slot != AIRoleSlots.Slot.POINT_STRONG \
				and point.slot != AIRoleSlots.Slot.POINT_WEAK:
			continue
		var holder: Variant = result.find_key(point.slot)
		if point.group != Group.D or holder == null:
			continue
		var holder_pid: int = holder
		var depth_inside: float = -signf(own_goal_z) \
				* snapshot.skater_states[holder_pid].position.z - GameRules.BLUE_LINE_Z
		if AIRoleDefenseman.off_the_point(depth_inside,
				AIRoleDefenseman.point_stand_depth_m(point.slot, puck_depth), false):
			high_slot.target = point.target
			high_slot.home_slot = -1
			return


static func _point_given_to_a_forward(prev_assignments: Dictionary,
		position_by_peer: Dictionary) -> bool:
	for pid: int in prev_assignments:
		var slot: int = prev_assignments[pid]
		if (slot == AIRoleSlots.Slot.POINT_STRONG or slot == AIRoleSlots.Slot.POINT_WEAK) \
				and _group_of(pid, position_by_peer) == Group.F:
			return true
	return false


# Cross-state hysteresis continuity for the 5v5 slots (the 3v3 sibling is
# AIRoleSlots._hysteresis_class): possession flips rename the jobs — the
# strong-side D's corner battle becomes the strong point becomes the
# forecheck's strong line stand — and each slot maps to its continuity class so
# the strong-side guy stays the strong-side guy through the rename.
static func _hysteresis_class(slot: int) -> int:
	match slot:
		AIRoleSlots.Slot.ZONE_D_STRONG, AIRoleSlots.Slot.POINT_STRONG, \
		AIRoleSlots.Slot.DP_STRONG, AIRoleSlots.Slot.BACK_STRONG:
			return AIRoleSlots.Slot.ZONE_D_STRONG        # strong/engaged D
		AIRoleSlots.Slot.ZONE_D_WEAK, AIRoleSlots.Slot.POINT_WEAK, \
		AIRoleSlots.Slot.DP_WEAK, AIRoleSlots.Slot.BREAKOUT_D2, \
		AIRoleSlots.Slot.DVALVE, AIRoleSlots.Slot.BACK_MID, \
		AIRoleSlots.Slot.PP_POINT:
			return AIRoleSlots.Slot.ZONE_D_WEAK          # safety/net-front D
		AIRoleSlots.Slot.ZONE_W_STRONG, AIRoleSlots.Slot.F3_WALL, \
		AIRoleSlots.Slot.BREAKOUT_STRONG:
			return AIRoleSlots.Slot.ZONE_W_STRONG        # strong-wall F
		AIRoleSlots.Slot.ZONE_W_WEAK, AIRoleSlots.Slot.BREAKOUT_STRETCH, \
		AIRoleSlots.Slot.HIGH_SLOT, AIRoleSlots.Slot.BACK_WEAK:
			return AIRoleSlots.Slot.ZONE_W_WEAK          # weak-side/high F
		AIRoleSlots.Slot.ZONE_C, AIRoleSlots.Slot.BREAKOUT_C, \
		AIRoleSlots.Slot.TRAILER, AIRoleSlots.Slot.PP_BUMPER:
			return AIRoleSlots.Slot.ZONE_C               # middle-support F
		AIRoleSlots.Slot.F2_NET, AIRoleSlots.Slot.NZ_MID:
			return AIRoleSlots.Slot.F2_NET               # the second forechecker
		AIRoleSlots.Slot.F1_PRESSURE, AIRoleSlots.Slot.NZ_F1:
			return AIRoleSlots.Slot.F1_PRESSURE          # the first forechecker
		AIRoleSlots.Slot.NET_FRONT, AIRoleSlots.Slot.FINISHER:
			return AIRoleSlots.Slot.FINISHER             # net-front scorer
		_:
			return slot
