class_name TeamBrain
extends TeamStrategyView

# Per-team strategy node, host only. Ticked by AICoordinator's worker at the head
# of each AI batch (tick → build_view → agent decide); computes once every
# TICK_PERIOD seconds (~6 Hz) unless force_retick() is pending.
#
# Blackboard:
#   state                    — AIPossessionState.State.
#   slot_assignments         — peer_id → AIRoleSlots.Slot.
#   threat_assignments       — defender peer → the opponent it covers.
#   threat_shoot_base_by_opp — opp peer → shoot-threat base for MARK's fallback.
#   rush_read                — the shared transition-defence read.
#   their_rush_read          — the same read from their side, of our rush.
#   coverage_downgraded      — instrumentation only.
#   one-timer readiness and the live ping directives, through the query methods.
# build_view freezes the agents' reads into a TeamBrainView; AICoordinator
# mirrors `state` and `coverage_downgraded` for the main thread.
#
# `team_id_by_peer` is a live reference owned by PlayerRegistry, mutated when
# players spawn / leave / slot-swap, so it is read via `dict.get(pid, -1)`. Keep
# it a Dictionary and never a Callable — AI hot loops eat Callable.call
# overhead.

const TICK_PERIOD: float = 1.0 / 6.0
# Hysteresis band on the strong side: once +1 is picked, flip to -1 only when
# puck.x crosses below -STRONG_SIDE_HYSTERESIS_M, and vice versa, so a puck
# cycling through centre does not flip every strong/weak-sided role's geometry.
const STRONG_SIDE_HYSTERESIS_M: float = 1.5

var team_id: int = 0
# Latched match team size (3 or 5). Selects the role-slot path: 3 → AIRoleSlots,
# 5 → AIRoleSlots5's position-aware group-scoped election.
var team_size: int = GameRules.DEFAULT_TEAM_SIZE
# Latched match ruleset — the shared read needs it for the offside-aware attacker
# filter (an illegally-positioned opponent is not a counter threat).
var rule_set: int = GameRules.DEFAULT_RULE_SET
var state: int = AIPossessionState.State.DZONE
# Host-only AI bookkeeping, never replicated. Slot/threat overrides land in
# _compute_tick; the per-bot queries are read through RoleContext every dispatch.
var ping_directives := AIPingDirectives.new()
var slot_assignments: Dictionary[int, int] = {}      # peer_id -> AIRoleSlots.Slot
# Man-on-threat partition over every body whose job is a man (MARK and the 5v5
# zone roles), so each covers a DISTINCT opponent instead of all collapsing on
# the most dangerous one. Empty outside DZONE / TRANS_DEFENSE.
var threat_assignments: Dictionary[int, int] = {}    # defender peer -> opp peer
# opp peer_id → his threat with the puck (AIPossessionValue.threat_of_carrier)
# against our net, goalie and full team, computed once per brain tick so MARK's
# unassigned fallback does not pay it per marker per re-eval. APPROXIMATE: full-team defender set (the
# exact read excludes the marker himself), raw unled positions, up to a brain
# tick stale — usable only as ordering / pruning bounds, never for an
# assigned-man cover. Empty whenever no MARK slot is live, so consumers fall back
# to the exact local computation.
var threat_shoot_base_by_opp: Dictionary[int, float] = {}
# Scratch defender list + index-matched velocities and caps for the memo fill,
# and the possession read over them.
var _memo_defenders: Array[Vector3] = []
var _memo_defender_vels: Array[Vector3] = []
var _memo_defender_caps: Array[AISkaterCaps] = []
var _memo_possession := AIPossessionValue.new()
# The opposing attack's possession read with no defenders, for the partition's
# man values (see _compute_threat_assignments).
var _open_possession := AIPossessionValue.new()
var _no_skaters: Array[Vector3] = []

# The team's shared transition-defense read (docs/transition-defense-plan.md
# §4), computed once per brain tick so no defender runs a private last-man race.
# Refilled in place, never reallocated.
var rush_read := AIRushRead.new()
# Last tick's recovery classification, threaded back in for the enter/hold
# hysteresis on the recovery race (see AIRushRead.TRACK_ENTER_MARGIN_S).
var _prev_recovery: Dictionary[int, int] = {}
# The same read from their side: their bodies racing back on our rush, so its
# `numbers` is whether we have the numbers on them (numbers_up).
var their_rush_read := AIRushRead.new()
var _their_prev_recovery: Dictionary[int, int] = {}
var _no_bot_peers: Dictionary = {}

# Sticky possession for loose-puck handling.
var _last_carrier_team: int = -1
var _strong_x: float = 1.0
# The rush lane our carrier is in (AIRoleRushLane.carrier_lane), held while
# nobody of ours carries.
var _carrier_lane: int = 0

var _accumulator: float = 0.0

# ── Coverage readiness state (docs/transition-defense-plan.md §9) ────────────
# Whether the team is currently running D-zone COVERAGE rather than the rush /
# recovery shape, and how many consecutive ticks the readiness read has disagreed
# with that posture (the leave-coverage hysteresis).
var _coverage_was_set: bool = false
var _coverage_unready_ticks: int = 0
# Instrumentation only (AIPossessionShapeTally): true while the raw read said
# DZONE but the brain held the rush shape because the backcheck wasn't home.
# Nothing reads it back into a decision.
var coverage_downgraded: bool = false
# Their puck in their zone: whether we are forechecking it (AIForecheckRead) —
# last tick's answer, for the read's hysteresis — and the two margins it read.
var _forechecking: bool = false
var forecheck_margin_s: float = -INF
var forecheck_depth_margin_s: float = -INF
# 5v5: the role, and its holder, that owns a carrier coming at our net at pace
# (AIRoleSlots.carrier_owner) — in DZONE a zone role, in TRANS_DEFENSE one of
# the back-line D; NONE / -1 when the area rule (DZONE) or BACK_STRONG
# (TRANS_DEFENSE) stands.
var _pressure_slot_override: int = AIRoleSlots.Slot.NONE
var _pressure_owner_peer: int = -1
var _zone_peers: Array[int] = []
# 5v5 DZONE: zone D who hold their label through this tick's election
# (_keep_the_labels_men_need), peer → slot.
var _kept_zone_labels: Dictionary[int, int] = {}
# COVER_HIM orders live this tick, obeyer → his man: held out of the partition.
var _ping_cover_pins: Dictionary[int, int] = {}
# Where the puck was last carried, read every batch so a release is placed to
# within one; INF until it has been.
var _last_carry_pos: Vector3 = Vector3.INF
# Who carries the puck (-1 nobody) and how long he has had it with nobody of
# ours on him (s), read every batch for the forecheck read's carrier_free_s.
var _held_by: int = -1
var _free_s: float = 0.0
# The release the dump-in read last classified (WorldSnapshot
# .loose_puck_released_by), and whether it is our dump-in.
var _seen_release_by: int = -1
var _dumping_in: bool = false
# Team 1's natural ticks run half a period out of phase with team 0's (see
# Scripts/ai/CLAUDE.md → "Two brains, two cadences"). Re-applied at every
# forced-tick accumulator reset, since both brains are force-reticked together.
var _cadence_offset_s: float = 0.0
var _force_tick_pending: bool = false
# Peers that must NOT receive a slot: tutorial bots puppeted in scripted mode,
# which a role behavior would otherwise steer.
var _excluded_peers: Dictionary = {}
# Whether this team is a man short for a penalty, off the newest snapshot.
var _short_handed: bool = false
# Whether we have fewer skaters on the ice than they do, off the snapshot the
# slots were last elected on.
var _man_down: bool = false
var _team_id_by_peer: Dictionary = {}
# Live per-peer AISkaterCaps from PlayerRegistry. Empty when unwired (tests) →
# league default.
var _caps_by_peer: Dictionary = {}
# Live peer_id → lobby team_slot (0–4) from PlayerRegistry. Read only by
# AIRoleSlots5 (F/D group split, home-side rest bias); empty in 3v3 / tests.
var _position_by_peer: Dictionary = {}
# Live set of BOT peers from PlayerRegistry. A human is not a body the bots can
# wait on for coverage readiness (see AIRushRead._coverage_ready). Empty when
# unwired (tests) → every teammate counts, which is the stricter reading.
var _bot_peers: Dictionary = {}
# Team 0 defends +GOAL_LINE_Z, team 1 -GOAL_LINE_Z.
var _own_goal_z: float = 0.0


func _init(t: int, team_id_by_peer: Dictionary, caps_by_peer: Dictionary = {},
		p_team_size: int = GameRules.DEFAULT_TEAM_SIZE,
		position_by_peer: Dictionary = {},
		bot_peers: Dictionary = {}) -> void:
	team_id = t
	_team_id_by_peer = team_id_by_peer
	_caps_by_peer = caps_by_peer
	team_size = p_team_size
	_position_by_peer = position_by_peer
	_bot_peers = bot_peers
	_own_goal_z = GameRules.GOAL_LINE_Z if t == 0 else -GameRules.GOAL_LINE_Z
	_cadence_offset_s = TICK_PERIOD * 0.5 if t == 1 else 0.0
	_accumulator = _cadence_offset_s


# Called every AI batch with the freshest captured world state (delay 0).
# Rate-limited to TICK_PERIOD unless force_retick() is pending.
func tick(delta: float, snapshot: WorldSnapshot) -> void:
	# Ping directives age in real host time, not brain-tick time — advance
	# before the rate-limit gate so expiry never stretches with the cadence.
	ping_directives.advance(delta)
	if snapshot != null:
		_short_handed = snapshot.short_handed_team_id == team_id
	if snapshot != null and snapshot.puck_state != null:
		var carrier: int = snapshot.puck_state.carrier_peer_id
		if carrier != _held_by:
			if ping_directives.on_carrier_changed(
					_held_by, carrier, team_id, _team_id_by_peer):
				force_retick()
			_held_by = carrier
			_free_s = 0.0
		elif AIForecheckRead.carrier_pressured(snapshot, team_id, _team_id_by_peer,
				_caps_by_peer):
			_free_s = 0.0
		else:
			_free_s += delta
		if carrier != -1:
			_last_carry_pos = snapshot.puck_state.position
	_accumulator += delta
	if _accumulator < TICK_PERIOD and not _force_tick_pending:
		return
	# A forced tick resets to this brain's cadence phase rather than draining,
	# so the next natural tick is never a back-to-back double-rate burst and the
	# two teams come out of a shared force-retick de-phased.
	if _force_tick_pending:
		_accumulator = _cadence_offset_s
		_force_tick_pending = false
	else:
		_accumulator -= TICK_PERIOD
	_compute_tick(snapshot)


# Makes the next tick() compute regardless of the rate limit, for an event (a
# puck-carrier change, a ping) that makes the assignment stale now rather than
# up to ~166 ms from now. A carrier change affects both teams' possession state,
# so both brains are force-reticked together.
func force_retick() -> void:
	_force_tick_pending = true


func exclude_skater(peer_id: int) -> void:
	_excluded_peers[peer_id] = true
	slot_assignments.erase(peer_id)


func include_skater(peer_id: int) -> void:
	_excluded_peers.erase(peer_id)


func _compute_tick(snapshot: WorldSnapshot) -> void:
	var possession: AIPossessionState.Result = AIPossessionState.compute(
			snapshot, team_id, _own_goal_z, _team_id_by_peer, _last_carrier_team)
	_last_carrier_team = possession.carrier_team
	state = possession.state
	var skater_edge: int = _skater_edge(snapshot)
	_man_down = skater_edge < 0

	# The shared transition read, before the slot elections so everything
	# downstream reads ONE answer instead of each bot deriving its own.
	_prev_recovery.clear()
	for pid: int in rush_read.recovery_by_peer:
		_prev_recovery[pid] = rush_read.recovery_by_peer[pid]
	rush_read.fill(snapshot, team_id, _own_goal_z, _team_id_by_peer,
			_caps_by_peer, _prev_recovery, rule_set != GameRules.RuleSet.OFF,
			_bot_peers, _last_carrier_team)
	_their_prev_recovery.clear()
	for pid: int in their_rush_read.recovery_by_peer:
		_their_prev_recovery[pid] = their_rush_read.recovery_by_peer[pid]
	their_rush_read.fill(snapshot, 1 - team_id, -_own_goal_z, _team_id_by_peer,
			_caps_by_peer, _their_prev_recovery, rule_set != GameRules.RuleSet.OFF,
			_no_bot_peers, _last_carrier_team)

	# Coverage readiness: hold the rush/recovery shape until the backcheck is
	# home (Scripts/domain/ai/CLAUDE.md → "DZONE is a shape, not a location").
	# Only while an OPPONENT actually carries: a loose or dead puck in our zone is
	# not a rush being defended, and holding the rush shape over it would stop the
	# team setting up around a puck nobody has.
	if state == AIPossessionState.State.DZONE \
			and rush_read.carrier_peer != -1:
		if rush_read.coverage_ready:
			_coverage_unready_ticks = 0
		else:
			_coverage_unready_ticks += 1
		var set_now: bool = AIPossessionState.coverage_read(
				rush_read.coverage_ready, _coverage_unready_ticks,
				_coverage_was_set)
		_coverage_was_set = set_now
		coverage_downgraded = not set_now
		if not set_now:
			state = AIPossessionState.State.TRANS_DEFENSE
	else:
		# Left the zone (or we got it back): the next entry starts fresh, so a
		# stale "we were set" can't wave a new rush straight into coverage.
		_coverage_was_set = false
		_coverage_unready_ticks = 0
		coverage_downgraded = false

	# Their puck deep in their zone, carried or loose and slow, or our dump-in on
	# its way there: forecheck it only while our first forechecker can get on it
	# before its carrier can move it, else set up in the neutral zone
	# (Scripts/domain/ai/CLAUDE.md → "Forecheck or set up").
	_read_dump_in(snapshot)
	var their_deep_puck: bool = state == AIPossessionState.State.FORECHECK \
			or (state == AIPossessionState.State.NEUTRAL
					and AIPossessionState.in_their_zone(snapshot, _own_goal_z))
	forecheck_margin_s = -INF
	forecheck_depth_margin_s = -INF
	if their_deep_puck or _dumping_in:
		forecheck_margin_s = AIForecheckRead.pressure_margin_s(snapshot, team_id,
				_own_goal_z, _team_id_by_peer, _caps_by_peer, _position_by_peer,
				team_size >= 5, _free_s)
		if _forechecking:
			forecheck_depth_margin_s = AIForecheckRead.depth_margin_s(snapshot, team_id,
					_own_goal_z, _team_id_by_peer, _caps_by_peer, _position_by_peer,
					team_size >= 5, _free_s)
	# A dump-in first played outside their zone is no forecheck: the possession
	# table's shape stands.
	if not their_deep_puck and forecheck_margin_s == -INF:
		_forechecking = false
	else:
		# A man down never forechecks: the men it sends deep are the ones the
		# set shape is already short of.
		_forechecking = not _man_down and AIForecheckRead.can_forecheck(
				forecheck_margin_s, _forechecking, forecheck_depth_margin_s)
		state = AIPossessionState.State.FORECHECK if _forechecking \
				else AIPossessionState.State.TRANS_DEFENSE

	# Strong-side X with hysteresis (see STRONG_SIDE_HYSTERESIS_M).
	if snapshot != null and snapshot.puck_state != null:
		var puck_x: float = snapshot.puck_state.position.x
		if _strong_x > 0.0 and puck_x < -STRONG_SIDE_HYSTERESIS_M:
			_strong_x = -1.0
		elif _strong_x < 0.0 and puck_x > STRONG_SIDE_HYSTERESIS_M:
			_strong_x = 1.0

	if snapshot != null and snapshot.puck_state != null:
		var carrier_state: SkaterNetworkState = snapshot.skater_states.get(
				snapshot.puck_state.carrier_peer_id)
		if carrier_state != null \
				and _team_id_by_peer.get(snapshot.puck_state.carrier_peer_id, -1) == team_id:
			_carrier_lane = AIRoleRushLane.carrier_lane(carrier_state.position.x, _carrier_lane)

	var prev_assignments: Dictionary = slot_assignments
	if team_size >= 5:
		_keep_the_labels_men_need(snapshot)
		slot_assignments = AIRoleSlots5.assign(
				snapshot, team_id, _own_goal_z, state, _team_id_by_peer,
				prev_assignments, _strong_x, _caps_by_peer, _position_by_peer,
				_carrier_lane, _kept_zone_labels, skater_edge > 0)
	else:
		slot_assignments = AIRoleSlots.assign(
				snapshot, team_id, _own_goal_z, state, _team_id_by_peer,
				prev_assignments, _strong_x, _caps_by_peer)
	# Drop excluded peers (puppeted tutorial bots) so neither they nor any
	# downstream consumer of get_slot steers them — assign() may already have
	# given them a slot.
	for excluded_pid: int in _excluded_peers:
		slot_assignments.erase(excluded_pid)
	_elect_zone_carrier_owner(snapshot, prev_assignments)

	# Smart-ping obedience: force-slot the obeying bots ahead of the partition,
	# which matches round the order; COVER_HIM's pair is held out of it (the
	# house-pin shape) so nobody else is sent to that man.
	var ping_carrier: int = snapshot.puck_state.carrier_peer_id \
			if snapshot != null and snapshot.puck_state != null else -1
	_ping_cover_pins.clear()
	ping_directives.apply_overrides(slot_assignments, _ping_cover_pins, ping_carrier)

	# Excluded peers are already absent from slot_assignments, so they are never
	# picked as defenders here.
	threat_assignments = _compute_threat_assignments(snapshot, threat_assignments)
	threat_assignments.merge(_ping_cover_pins, true)

	_refresh_threat_base_memo(snapshot)


# 5v5: which role owns the carrier over the area rule (DZONE) or BACK_STRONG
# (TRANS_DEFENSE). Coming at our net at pace, the soonest goal-side holder
# (AIRoleSlots.carrier_owner), last tick's owner or BACK_STRONG's holder taking
# the hysteresis; else in DZONE the zone body already on him, a man down aside.
func _elect_zone_carrier_owner(snapshot: WorldSnapshot, prev_assignments: Dictionary) -> void:
	var prev_owner: int = _pressure_owner_peer if _pressure_owner_peer != -1 \
			else AIRoleSlots.prev_holder(prev_assignments, AIRoleSlots.Slot.PRESSURE)
	_pressure_slot_override = AIRoleSlots.Slot.NONE
	_pressure_owner_peer = -1
	if team_size < 5:
		return
	_zone_peers.clear()
	for pid: int in slot_assignments:
		var slot: int = slot_assignments[pid]
		if (state == AIPossessionState.State.DZONE and AIRoleSlots5.is_zone_slot(slot)) \
				or (state == AIPossessionState.State.TRANS_DEFENSE
						and AIRoleSlots.is_back_line_d(slot)):
			_zone_peers.append(pid)
	if _zone_peers.is_empty():
		return
	_pressure_owner_peer = AIRoleSlots.carrier_owner(snapshot, team_id, _own_goal_z,
			_team_id_by_peer, _zone_peers, _caps_by_peer, prev_owner)
	# On the back line, with no carrier coming at pace, he is the D's whose lane
	# he is skating into (AIRoleSlots.lane_owner); with the puck in flight, the
	# D who had him keeps him. Never BACK_STRONG's label: the posts mirror
	# whenever the strong side flips, and a carrier drifting through the middle
	# would turn the man already on him away and send his partner across.
	if _pressure_owner_peer == -1 and state == AIPossessionState.State.TRANS_DEFENSE:
		_pressure_owner_peer = _back_line_lane_owner(snapshot, prev_owner)
	if _pressure_owner_peer == -1 and state == AIPossessionState.State.DZONE and not _man_down:
		_pressure_owner_peer = AIZoneCoverage.on_carrier(snapshot, team_id, _team_id_by_peer,
				_strong_x, _own_goal_z, slot_assignments, _zone_peers, prev_owner)
	if _pressure_owner_peer != -1:
		_pressure_slot_override = slot_assignments[_pressure_owner_peer]


func _back_line_lane_owner(snapshot: WorldSnapshot, prev_owner: int) -> int:
	var carrier: int = snapshot.puck_state.carrier_peer_id \
			if snapshot != null and snapshot.puck_state != null else -1
	if carrier == -1 or _team_id_by_peer.get(carrier, team_id) == team_id:
		return prev_owner if _zone_peers.has(prev_owner) else -1
	var i: int = rush_read.attackers.find(carrier)
	if i == -1 or not snapshot.skater_states.has(carrier):
		return prev_owner if _zone_peers.has(prev_owner) else -1
	return AIRoleSlots.lane_owner(snapshot, _own_goal_z, _zone_peers,
			snapshot.skater_states[carrier].position, rush_read.attacker_leads[i], prev_owner)


func pressure_slot_override() -> int:
	return _pressure_slot_override


# The man-on-threat partition for the current tick. DZONE and TRANS_DEFENSE
# only; every other state returns {} so no defender carries a stale assignment.
#
# The men are every opponent who is not already owned: while an opponent
# CARRIES he is the puck-owner's, so he is excluded and the men are his potential
# receivers; with the puck loose every opponent is a man, the ex-carrier
# included. Each man's value is the raw pass-threat surface from the feed source
# (no defenders in the view). `prev` is last tick's partition, threaded through
# for switch hysteresis — which is also what carries a marker across a pass
# without re-shuffling the whole coverage.
# Whether the loose puck is our dump-in: released by one of ours from a carry
# outside their zone, and not touched since. Classified once per release. The
# same release made inside their zone (a pass, a shot gone wide) keeps the
# offensive shape.
func _read_dump_in(snapshot: WorldSnapshot) -> void:
	var released_by: int = snapshot.loose_puck_released_by \
			if snapshot != null and snapshot.puck_state != null else -1
	if released_by == _seen_release_by:
		return
	_seen_release_by = released_by
	_dumping_in = released_by != -1 \
			and _team_id_by_peer.get(released_by, -1) == team_id \
			and _last_carry_pos.is_finite() \
			and -signf(_own_goal_z) * _last_carry_pos.z <= GameRules.BLUE_LINE_Z


func _compute_threat_assignments(snapshot: WorldSnapshot,
		prev: Dictionary) -> Dictionary[int, int]:
	var empty: Dictionary[int, int] = {}
	if state != AIPossessionState.State.DZONE \
			and state != AIPossessionState.State.TRANS_DEFENSE:
		return empty
	if snapshot == null or snapshot.puck_state == null:
		return empty
	var carrier_pid: int = snapshot.puck_state.carrier_peer_id
	# We have it — this is not a coverage problem.
	if carrier_pid != -1 and _team_id_by_peer.get(carrier_pid, -1) == team_id:
		return empty
	# The feed source: the opponent carrier, else the puck — the same resolution
	# as AIRoleReads.resolve_defensive_play_ref, so brain and marker read one
	# play. Do not require a live carrier: that dissolves the whole coverage for
	# the flight of every pass, shot, rebound and dump.
	var play_ref: Vector3 = snapshot.puck_state.position
	if carrier_pid != -1 and snapshot.skater_states.has(carrier_pid):
		play_ref = snapshot.skater_states[carrier_pid].position

	# The defenders are every body whose job is a man: MARK and, in 5v5 D-zone
	# coverage, the four zone roles not on the puck. A zone role's area enters as
	# ELIGIBILITY (Scripts/domain/ai/CLAUDE.md → "Covering a man is one behavior").
	var pressure_slot: int = AIZoneCoverage.pressure_slot(self, _strong_x, _own_goal_z,
			snapshot.puck_state.position)
	var defenders: Array[int] = []
	var defender_pos: Dictionary = {}
	var defender_vel: Dictionary = {}
	var defender_caps: Dictionary = {}
	var eligible_men: Dictionary = {}
	var zone_slot_by_def: Dictionary = {}
	# With the puck loose and one of ours elected to race it, he is on the puck
	# and the area that holds it covers a man like the rest.
	var chaser: int = snapshot.closest_to_puck_by_team.get(team_id, -1) \
			if carrier_pid == -1 else -1
	for pid: int in slot_assignments:
		var slot: int = slot_assignments[pid]
		var is_zone: bool = AIRoleSlots5.is_zone_slot(slot)
		if slot != AIRoleSlots.Slot.MARK and not is_zone:
			continue
		if pid == chaser or _ping_cover_pins.has(pid):
			continue
		# The area that owns the puck is pressuring it, not covering a man.
		if is_zone and slot == pressure_slot and chaser == -1:
			continue
		if not snapshot.skater_states.has(pid):
			continue
		if is_zone:
			zone_slot_by_def[pid] = slot
		var s: SkaterNetworkState = snapshot.skater_states[pid]
		defenders.append(pid)
		defender_pos[pid] = s.position
		defender_vel[pid] = s.velocity
		var caps: AISkaterCaps = _caps_by_peer.get(pid)
		if caps != null:
			defender_caps[pid] = caps
	if defenders.is_empty():
		return empty

	# Men = every opponent the puck-owner does not already own (see the header).
	var our_net := Vector3(0.0, 0.0, _own_goal_z)
	var our_goalie_pos: Vector3 = _resolve_our_goalie_pos(snapshot)
	_open_possession.fill(our_net, _no_skaters, _no_skaters, [])
	var men: Array[int] = []
	var man_pos: Dictionary = {}
	var man_value: Dictionary = {}
	var man_danger: Dictionary = {}
	for pid: int in snapshot.skater_states:
		if _team_id_by_peer.get(pid, -1) == team_id:
			continue
		if pid == carrier_pid or _ping_cover_pins.find_key(pid) != null:
			continue
		var mp: Vector3 = snapshot.skater_states[pid].position
		if state == AIPossessionState.State.DZONE \
				and not AIZoneCoverage.in_coverage_ice(_own_goal_z, mp):
			continue
		men.append(pid)
		man_pos[pid] = mp
		# Area eligibility, built as the men are collected. The incumbent gets a
		# release margin so a man skating a seam is held a metre past the edge
		# rather than flickering between two defenders; the matcher's own switch
		# margin covers the rest.
		for def_pid: int in zone_slot_by_def:
			var margin: float = AIZoneCoverage.AREA_RELEASE_MARGIN_M \
					if prev.get(def_pid, -1) == pid else 0.0
			if _may_be_handed(zone_slot_by_def[def_pid], pressure_slot, mp, margin) \
					or AIZoneCoverage.behind_every_holder(snapshot, slot_assignments,
							_strong_x, _own_goal_z, mp, margin > 0.0, _man_down):
				if not eligible_men.has(def_pid):
					eligible_men[def_pid] = {}
				(eligible_men[def_pid] as Dictionary)[pid] = true
		man_value[pid] = _open_possession.threat_of_feed(play_ref, mp,
				snapshot.skater_states[pid].velocity, our_goalie_pos)
		# Finish danger if fed: his one-timer off the feed, our keeper square on
		# the play as he stands (AIShotValue.feed). Unlike man_value it carries no
		# lane factor: a contested feed still becomes a tap-in if it arrives. And
		# no defenders: coverage is this scan's output, and feeding the markers
		# back in would free a covered man's marker, raise his danger, and pull
		# the marker back.
		man_danger[pid] = AIShotValue.feed(play_ref, mp,
				AIPuckLane.expected_pass_speed(play_ref, mp), our_net, our_goalie_pos, true)
	if men.is_empty():
		return empty

	# A zone defender with nobody in his ice carries an EMPTY eligibility set,
	# which assign() would read as "no restriction". Give him a sentinel the
	# men can never match so he stays idle and his rest anchor takes over.
	for def_pid: int in zone_slot_by_def:
		if not eligible_men.has(def_pid):
			eligible_men[def_pid] = {-1: true}

	return AIThreatAssignment.assign(
			defenders, defender_pos, defender_vel,
			men, man_pos, man_value, our_net, prev, defender_caps, man_danger,
			eligible_men)


# Whether zone role `slot` may be handed a man at `man_pos` (`margin`: the
# incumbent's release margin). The puck owner's area is everyone's while he is
# on the puck, or a man in it is in nobody's — except a man down, where the
# one's area is the perimeter the wedge has given up, and no wedge man leaves
# the house for it.
func _may_be_handed(slot: int, pressure_slot: int, man_pos: Vector3, margin: float) -> bool:
	if not _one_owns(pressure_slot) and AIZoneCoverage.in_area(
			pressure_slot, _strong_x, _own_goal_z, man_pos, 0.0, _man_down):
		return true
	return AIZoneCoverage.in_area(slot, _strong_x, _own_goal_z, man_pos, margin, _man_down)


# Fills _kept_zone_labels from last tick's labels and partition: a body holding
# one label of a strong/weak zone pair (AIRoleSlots5.zone_pair_partner) keeps it
# while the man he covers is still his under it and the partner label could not
# be handed him. The election races the labels to their posts, not to the men,
# so a body skating across to his man can read nearer his partner's post;
# swapped, he is left with a man outside his new area, and the partner holding
# the label that may have him is already on a man of his own, or crosses the
# ice to take him.
func _keep_the_labels_men_need(snapshot: WorldSnapshot) -> void:
	_kept_zone_labels.clear()
	if state != AIPossessionState.State.DZONE or snapshot == null \
			or snapshot.puck_state == null:
		return
	var pressure_slot: int = AIZoneCoverage.pressure_slot(self, _strong_x, _own_goal_z,
			snapshot.puck_state.position)
	for pid: int in threat_assignments:
		var label: int = slot_assignments.get(pid, AIRoleSlots.Slot.NONE)
		var partner: int = AIRoleSlots5.zone_pair_partner(label)
		var man: SkaterNetworkState = snapshot.skater_states.get(threat_assignments[pid])
		if partner == AIRoleSlots.Slot.NONE or man == null:
			continue
		if _may_be_handed(label, pressure_slot, man.position, AIZoneCoverage.AREA_RELEASE_MARGIN_M) \
				and not _may_be_handed(partner, pressure_slot, man.position,
						AIZoneCoverage.AREA_RELEASE_MARGIN_M):
			_kept_zone_labels[pid] = label


func _refresh_threat_base_memo(snapshot: WorldSnapshot) -> void:
	threat_shoot_base_by_opp.clear()
	if snapshot == null:
		return
	var have_mark: bool = false
	for pid: int in slot_assignments:
		if slot_assignments[pid] == AIRoleSlots.Slot.MARK:
			have_mark = true
			break
	if not have_mark:
		return
	var our_net := Vector3(0.0, 0.0, _own_goal_z)
	var our_goalie_pos: Vector3 = _resolve_our_goalie_pos(snapshot)
	_memo_defenders.clear()
	_memo_defender_vels.clear()
	_memo_defender_caps.clear()
	for pid: int in snapshot.skater_states:
		if _team_id_by_peer.get(pid, -1) == team_id:
			_memo_defenders.append(snapshot.skater_states[pid].position)
			_memo_defender_vels.append(snapshot.skater_states[pid].velocity)
			_memo_defender_caps.append(_caps_by_peer.get(pid))
	_memo_possession.fill(our_net, _memo_defenders, _memo_defender_vels,
			_memo_defender_caps)
	for pid: int in snapshot.skater_states:
		if _team_id_by_peer.get(pid, -1) == team_id:
			continue
		var s: SkaterNetworkState = snapshot.skater_states[pid]
		threat_shoot_base_by_opp[pid] = _memo_possession.threat_of_carrier(s.position,
				s.velocity, our_goalie_pos)


# Our goalie's current world position, or the goal mouth as a first-frame
# fallback: AIRoleReads.resolve_our_goalie_pos, which the brain cannot call
# without a RoleContext (test_bot_mirrors.gd holds the two together).
func _resolve_our_goalie_pos(snapshot: WorldSnapshot) -> Vector3:
	var goalie: GoalieNetworkState = snapshot.goalie_states.get(team_id)
	if goalie == null:
		return Vector3(0.0, 0.0, _own_goal_z)
	return Vector3(goalie.position_x, 0.0, goalie.position_z)


# NONE when the peer isn't on this team or the brain hasn't ticked yet.
func get_slot(peer_id: int) -> int:
	return slot_assignments.get(peer_id, AIRoleSlots.Slot.NONE)


# -1 when the peer has no man-coverage assignment this tick.
func assigned_threat(peer_id: int) -> int:
	return threat_assignments.get(peer_id, -1)


# Hysteretic strong-side sign (+1 = +X, -1 = -X). Roles read this rather than
# sign(puck.x) so their strong/weak split matches the slot assignment.
func strong_x() -> float:
	return _strong_x


func carrier_lane() -> int:
	return _carrier_lane


# This peer's lobby position (team_slot 0–4; see PlayerRules.POSITION_NAMES).
# 0 (C) when unknown — tests / 3v3, where nothing reads it.
func position_of(peer_id: int) -> int:
	return _position_by_peer.get(peer_id, 0)


# ── One-timer readiness signaling ───────────────────────────────────────────
# Off-puck bots publish "I'm camped + pre-aimed, fire me a pass and I'll
# one-time it". The carrier reads it when scoring passes: a ready receiver gets
# a no-charge goalie prediction, since a shot fired on contact gives the goalie
# no wind-up to react to. Host-side AI bookkeeping only, never replicated.
var _one_timer_ready_by_peer: Dictionary = {}   # peer_id -> bool


func set_one_timer_ready(peer_id: int, ready: bool) -> void:
	if ready:
		_one_timer_ready_by_peer[peer_id] = true
	else:
		_one_timer_ready_by_peer.erase(peer_id)


func is_one_timer_ready(peer_id: int) -> bool:
	return _one_timer_ready_by_peer.get(peer_id, false)


# ── Smart-ping directives ───────────────────────────────────────────────────
# A validated ping arrives through AICoordinator's queue; force_retick applies
# its slot/threat overrides on the next brain tick, and the per-bot queries
# below are read every AI dispatch.

func apply_ping(type: int, pinger_peer: int, target_peer: int,
		obeyer_peer: int, world_pos: Vector3) -> void:
	ping_directives.add(type, pinger_peer, target_peer, obeyer_peer,
			world_pos, PingRules.directive_duration_s(type))
	force_retick()


func ping_move_target(peer_id: int) -> Vector3:
	return ping_directives.move_target_for(peer_id)


func ping_chase_peer() -> int:
	return ping_directives.chase_peer()


func ping_shoot(peer_id: int) -> bool:
	return ping_directives.shoot_ping_for(peer_id)


func ping_pass_target(peer_id: int) -> int:
	return ping_directives.pass_target_for(peer_id)


func get_team_size() -> int:
	return team_size


# A team a man short for a penalty may ice the puck.
func icing_enforced() -> bool:
	return rule_set == GameRules.RuleSet.NHL and not _short_handed


func covers_whistled() -> bool:
	return GameRules.whistles_a_cover(rule_set)


func man_down() -> bool:
	return _man_down


# Whether the puck's owner is the wedge-and-one's one.
func _one_owns(pressure_slot: int) -> bool:
	return _man_down and pressure_slot == AIRoleSlots.Slot.ZONE_W_STRONG


# Our skaters on the ice less theirs.
func _skater_edge(snapshot: WorldSnapshot) -> int:
	if snapshot == null:
		return 0
	var edge: int = 0
	for pid: int in snapshot.skater_states:
		edge += 1 if _team_id_by_peer.get(pid, -1) == team_id else -1
	return edge


func numbers_up() -> bool:
	return their_rush_read.is_live \
			and their_rush_read.numbers != AIRushRead.Numbers.EVEN_OR_UP


func get_threat_shoot_base_by_opp() -> Dictionary[int, float]:
	return threat_shoot_base_by_opp


func get_rush_read() -> AIRushRead:
	return rush_read


# ── Frozen strategy view ─────────────────────────────────────────────────────
# Rebuilt after every brain tick and read by the agent dispatch instead of the
# live brain (Scripts/ai/CLAUDE.md → "The agents do not read the live brain").
# Per-peer ping reads are frozen only for peers that currently hold a slot.
var _view: TeamBrainView = null


func get_view() -> TeamBrainView:
	return _view


func build_view() -> void:
	if _view == null:
		_view = TeamBrainView.new()
	var v: TeamBrainView = _view
	v.strong_x_val = _strong_x
	v.carrier_lane_val = _carrier_lane
	v.team_size_val = team_size
	v.icing_enforced_val = icing_enforced()
	v.man_down_val = _man_down
	v.covers_whistled_val = covers_whistled()
	v.numbers_up_val = numbers_up()
	v.ping_chase_peer_val = ping_directives.chase_peer()
	v.pressure_slot_override_val = _pressure_slot_override
	_freeze_int_dict(slot_assignments, v.slot_by_peer)
	_freeze_int_dict(threat_assignments, v.assigned_threat_by_peer)
	_freeze_int_dict(_position_by_peer, v.position_by_peer)
	_freeze_bool_dict(_one_timer_ready_by_peer, v.one_timer_ready_by_peer)
	_freeze_float_dict(threat_shoot_base_by_opp, v.threat_shoot_base)
	v.rush.copy_from(rush_read)
	v.ping_move_by_peer.clear()
	v.ping_shoot_by_peer.clear()
	v.ping_pass_by_peer.clear()
	for pid: int in slot_assignments:
		v.ping_move_by_peer[pid] = ping_directives.move_target_for(pid)
		v.ping_shoot_by_peer[pid] = ping_directives.shoot_ping_for(pid)
		v.ping_pass_by_peer[pid] = ping_directives.pass_target_for(pid)


# Clear-and-refill rather than allocate: these run every AI batch.
func _freeze_int_dict(src: Dictionary, dst: Dictionary[int, int]) -> void:
	dst.clear()
	for k: int in src:
		dst[k] = src[k]


func _freeze_bool_dict(src: Dictionary, dst: Dictionary[int, bool]) -> void:
	dst.clear()
	for k: int in src:
		dst[k] = src[k]


func _freeze_float_dict(src: Dictionary, dst: Dictionary[int, float]) -> void:
	dst.clear()
	for k: int in src:
		dst[k] = src[k]
