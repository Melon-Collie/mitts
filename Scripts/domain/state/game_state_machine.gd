class_name GameStateMachine
extends RefCounted

# Pure-domain state owned by the FSM:
#   - current phase + timer
#   - scores
#   - player slot registry (peer_id → {team_slot, team_id})
#   - icing (IcingRace) and the stoppage it calls
#   - ghost computation (uses InfractionRules + dead-puck check)
#
# The state machine exists on both host and client. On the host, GameManager
# drives it with tick(delta). On the client, apply_remote_state() syncs it
# from world-state broadcasts.

# ── Phase + timer ────────────────────────────────────────────────────────────
var current_phase: int = GamePhase.Phase.PLAYING
var _phase_timer: float = 0.0
# One-shot extension of the current FACEOFF_PREP window (opening-faceoff
# pre-game intro). Set by begin_faceoff_prep, cleared on every phase entry.
var _prep_extra_time: float = 0.0

# XZ dot where the next/current faceoff is held. Set by begin_faceoff_prep
# (default center ice); read by PhaseCoordinator to position puck + players.
var active_faceoff_dot: Vector2 = GameRules.CENTER_ICE_DOT

# ── Period + clock ───────────────────────────────────────────────────────────
var current_period: int   = 1
var time_remaining: float = GameRules.PERIOD_DURATION
var infinite_time: bool   = false

# ── Configurable rules (overridden by lobby; default to GameRules constants) ─
var num_periods: int       = GameRules.NUM_PERIODS
var period_duration: float = GameRules.PERIOD_DURATION
var ot_enabled: bool       = GameRules.OT_ENABLED
var ot_duration: float     = GameRules.OT_DURATION
var rule_set: int          = GameRules.DEFAULT_RULE_SET
# The lobby's Fighting toggle (FightRules.allowed reads it with the rule set).
var fighting_enabled: bool = GameRules.FIGHTING_ENABLED
# Live roster size per team (3 or 5), latched at puck drop like rule_set.
# Every active-roster gate (slot allocation, join/promote caps, swap
# validation) reads this; PlayerRules.MAX_PER_TEAM is only the capacity.
var team_size: int         = GameRules.DEFAULT_TEAM_SIZE

# ── Scores ───────────────────────────────────────────────────────────────────
var scores: Array[int] = [0, 0]
var last_scoring_team_id: int = -1
var team_shots: Array[int] = [0, 0]
var period_scores: Array[Array] = []  # [team_id][period_index 0-based]; grows dynamically in OT; set in _init

# ── Player registry (domain view) ────────────────────────────────────────────
# peer_id → { team_slot: int, team_id: int }. faceoff_position is derived
# on demand via PlayerRules.faceoff_position(team_id, team_slot, active_dot).
var players: Dictionary[int, Dictionary] = {}

# Slots held open for a dropped player who may reconnect (see
# GameManager._reserved_slots, which owns the steam_id → data mapping and the
# expiry timer). Each entry is { team_slot: int, team_id: int }. Host-only in
# practice — clients despawn and re-spawn the returning skater from broadcasts,
# so this stays empty on them. A reserved slot is counted as occupied by
# count_players_on_team (keeps auto-balance + the roster-full gate honest, so
# the team plays short-handed rather than letting a different joiner take it)
# and skipped by _first_available_slot (so it isn't reassigned).
var reserved_slots: Array[Dictionary] = []

# ── Icing ────────────────────────────────────────────────────────────────────
# Host-side; read-only outside this class (GameManager reads pending_team_id).
var icing: IcingRace = IcingRace.new()
# The team with fewer skaters on the ice for a penalty, -1 at even strength
# (host, from the PenaltyLedger). A short-handed team may ice the puck.
var short_handed_team_id: int = -1
# Power plays each team has had this match, and the goals each scored on one.
# On every peer: they ride the stats sync.
var power_plays: Array[int] = [0, 0]
var power_play_goals: Array[int] = [0, 0]
# Host: the power play running now has not been scored on.
var _power_play_open: bool = false
# Host: the game clock is stopped though the puck is live, for a penalty shot.
var clock_held: bool = false

# ── Offsides ─────────────────────────────────────────────────────────────────
# ARCADE path: peer IDs currently serving an offside ghost. Cleared per-peer
# by tagging up (crossing back into neutral zone) or a dead-puck phase, or
# team-wide by _void_arcade_offside_for_team when the defending team gains
# clean possession (notify_possession_established) — an ARCADE flow rule that
# lets a ghost rejoin play without skating all the way back.
var _offside_peer_ids: Dictionary = {}
# NHL delayed-offside path: peer_id -> team_id for peers who entered their
# attacking zone before the puck. Tracked separately so we don't ghost them.
# See update_delayed_offside for how they clear (Rule 83.3).
var _delayed_offside_peer_ids: Dictionary = {}
# Set to a team_id when there is at least one offside peer on that team AND
# the puck is in their attacking zone — i.e. an NHL delayed-offside is active
# and any touch by that team will whistle the play dead.
var delayed_offside_team_id: int = -1
# Stashed at update_delayed_offside time so notify_puck_touch can build the
# offside faceoff dot without re-receiving the puck position.
var _last_puck_x: float = 0.0
# Per-team "everyone is back at the line" accumulator for update_delayed_offside.
var _all_tagged_up_scratch: Array[bool] = [true, true]
# Team that last touched the puck (-1 unknown): only the attacking team bringing
# the puck in can put itself offside.
var _last_touch_team_id: int = -1
# Whether that team was short-handed as it touched it: strength is read at the
# release (NHL Rule 81.6), so a man out of the box since does not make it icing.
var _last_touch_short_handed: bool = false
# Followed from every puck position the offside paths are handed; updating it
# twice with one position is a no-op, so each path updates it itself.
var _puck_zone: PuckZoneTracker = PuckZoneTracker.new()

# ── Crease protection ─────────────────────────────────────────────────────────
# peer_id → seconds the skater has continuously dwelt inside a goalie crease.
# Accumulates while in the paint, resets (key erased) on exit. Once it reaches
# GameRules.CREASE_DWELL_DURATION the skater is ghosted until they leave — the
# crease boundary is the "tag-up line". Advanced inside compute_ghost_state
# (the one per-tick path that has every player's position). Active in ARCADE
# only; cleared on OFF/NHL and during dead-puck phases like the offside set.
var _crease_dwell: Dictionary[int, float] = {}

# ── Pending faceoff ──────────────────────────────────────────────────────────
# When the domain decides a stoppage should fire (NHL icing confirmed, NHL
# offside touch), it stashes the dot + reason here for GameManager to consume
# in the same tick and route through the whistle + faceoff_prep pipeline.
enum FaceoffReason { NONE, ICING, OFFSIDE, PENALTY }
var pending_faceoff_dot: Vector2 = Vector2.ZERO
var pending_faceoff_reason: int = FaceoffReason.NONE
# Where the faceoff after a fight is taken: chosen as the whistle went.
var fight_resume_dot: Vector2 = GameRules.CENTER_ICE_DOT


func _init() -> void:
	period_scores = _make_period_scores(num_periods)

static func _make_period_scores(count: int) -> Array[Array]:
	var arr: Array[int] = []
	arr.resize(count)
	arr.fill(0)
	return [arr.duplicate(), arr.duplicate()]


# ── Frame tick (host only) ───────────────────────────────────────────────────
# Returns true if the phase changed this tick, so GameManager knows to fire
# phase-entry side effects.
func tick(delta: float) -> bool:
	icing.tick(delta)
	return _tick_phase(delta)


# ── Events from infrastructure ───────────────────────────────────────────────

# Returns the scoring team id (0 or 1), or -1 if the goal is ignored (wrong phase).
# Enters GOAL_CELEBRATION rather than GOAL_SCORED directly — celebration is the
# movement-allowed beat with banner + VFX; the state machine auto-advances to
# GOAL_SCORED (and the replay cinematic) after GOAL_CELEBRATION_DURATION.
func on_goal_scored(defending_team_id: int) -> int:
	if current_phase != GamePhase.Phase.PLAYING:
		return -1
	var scoring_team_id: int = 1 - defending_team_id
	# A goal can't count for a team whose delayed offside is up: the play is
	# whistled offside instead (pending faceoff for the caller to consume).
	if rule_set == GameRules.RuleSet.NHL and delayed_offside_team_id == scoring_team_id:
		_fire_offside_whistle()
		return -1
	scores[scoring_team_id] += 1
	period_scores[scoring_team_id][current_period - 1] += 1
	if short_handed_team_id == defending_team_id:
		power_play_goals[scoring_team_id] += 1
		_power_play_open = false
	last_scoring_team_id = scoring_team_id
	_set_phase(GamePhase.Phase.GOAL_CELEBRATION)
	return scoring_team_id


# Drives the state machine forward from GOAL_SCORED. Sudden-death OT (any
# period past num_periods) ends the game here; otherwise we cycle to
# FACEOFF_PREP for the next play. Used by both the timer-driven advance in
# tick() and external callers (GoalReplayDriver finishing) that need to
# bypass the timer because tick() is gated during is_replay_mode.
func advance_post_goal() -> void:
	if current_phase != GamePhase.Phase.GOAL_SCORED:
		return
	if _is_ot_period():
		_set_phase(GamePhase.Phase.GAME_OVER)
	else:
		active_faceoff_dot = GameRules.CENTER_ICE_DOT
		_set_phase(GamePhase.Phase.FACEOFF_PREP)


# Called when a puck is picked up during FACEOFF phase. Returns true if it
# caused the transition back to PLAYING.
func on_faceoff_puck_picked_up() -> bool:
	return _end_faceoff_if_active()

# Any OTHER host-side puck engagement during FACEOFF — a deflect, body redirect,
# or a one-timer release — also makes the puck live and ends the faceoff. Without
# it a goal off a possession-less faceoff play (win the draw and one-time it, a
# contested-draw squirt into the net) is VOIDED: on_goal_scored gates on PLAYING,
# so the puck sits un-awarded in the net.
func on_faceoff_puck_touched() -> bool:
	return _end_faceoff_if_active()

func _end_faceoff_if_active() -> bool:
	if current_phase != GamePhase.Phase.FACEOFF:
		return false
	_set_phase(GamePhase.Phase.PLAYING)
	return true

# Host-side: called every physics frame while the puck has a carrier, with the
# PUCK's position (the blade) — the icing release point. A pickup during an
# icing race decides it (IcingRace.note_touch).
func notify_puck_carried(carrier_team_id: int, puck_z: float, puck_x: float = 0.0) -> void:
	_note_last_touch(carrier_team_id)
	_apply_icing_call(icing.note_touch(carrier_team_id, puck_z, puck_x, false))


# Host-side: called when PossessionTracker fires possession_established for
# team_id — the SAME "held it past PossessionRules.ESTABLISH_HOLD_S, or made
# a deliberate play with it" standard already used for stat attribution
# (turnover/faceoff-win crediting, assist-chain breaks), not a raw carrier
# pickup. A momentary scramble touch that gets stripped before establishing
# must NOT void an offside — real hockey requires the defending team to gain
# genuine "possession and control," not just touch the puck, and this reuses
# the codebase's one existing notion of "control" rather than inventing a
# looser one. ARCADE only: clears the offending team's ghosts in team_id's own
# (defensive) zone, so they rejoin play without skating back. NHL has no such
# nullifier — Rule 83.3 clears a delayed offside only on a team-wide tag-up or
# the puck leaving the zone (update_delayed_offside).
func notify_possession_established(team_id: int, puck_z: float) -> void:
	if rule_set != GameRules.RuleSet.ARCADE or _offside_peer_ids.is_empty():
		return
	var offending_team_id: int = 1 - team_id
	_puck_zone.update(puck_z)
	if _puck_zone.in_attacking_zone(offending_team_id):
		_void_arcade_offside_for_team(offending_team_id)

# Host-side: a loose puck was touched — a skater's deflection or body block, a
# strip (the stripper's team), or a goalie's save (`by_goalie`). `team_id` -1 is
# an unknown toucher. The touch moves the icing release point, and during an
# icing race decides it.
func notify_icing_touch(team_id: int, puck_z: float, puck_x: float, by_goalie: bool = false) -> void:
	_note_last_touch(team_id)
	_apply_icing_call(icing.note_touch(team_id, puck_z, puck_x, by_goalie))


func _note_last_touch(team_id: int) -> void:
	_last_touch_team_id = team_id
	_last_touch_short_handed = team_id != -1 and team_id == short_handed_team_id

# Host-side: called every physics frame when the puck is loose. Opens the
# hybrid icing race when the puck crosses the far goal line and judges it until
# it is decided (IcingRace.update). NHL only.
func check_icing_for_loose_puck(puck_pos: Vector3, puck_vel: Vector3 = Vector3.ZERO,
		player_positions: Dictionary = {}, player_velocities: Dictionary = {}) -> void:
	if rule_set != GameRules.RuleSet.NHL or current_phase != GamePhase.Phase.PLAYING:
		return
	if _last_touch_short_handed:
		return
	if clock_held:
		return  # a penalty shot that misses the net is not an icing
	_apply_icing_call(icing.update(puck_pos, puck_vel, player_positions, player_velocities, players))


func _apply_icing_call(icing_call: InfractionRules.IcingCall) -> void:
	if icing_call == InfractionRules.IcingCall.NONE:
		return
	if icing_call == InfractionRules.IcingCall.ICING and current_phase == GamePhase.Phase.PLAYING:
		pending_faceoff_dot = GameRules.icing_faceoff_dot(icing.pending_team_id, icing.pending_release_x)
		pending_faceoff_reason = FaceoffReason.ICING
	icing.end_race(icing_call)

# Host-side: the team a penalty is pending against has the puck, so the play
# is whistled dead and faces off in that team's end, on the puck's side.
# A team going short gives the other one power play, however many of its men
# sit before it is back to even: a second minor that makes it five on three
# is not counted as a second. A goal ends a power play, so a team still short
# after one is on a new one. Returns whether a power play began.
func set_short_handed_team(team_id: int) -> bool:
	var began: bool = team_id != -1 \
			and (team_id != short_handed_team_id or not _power_play_open)
	if began:
		power_plays[1 - team_id] += 1
	_power_play_open = team_id != -1
	short_handed_team_id = team_id
	return began


func request_penalty_faceoff(offending_team_id: int, puck_x: float) -> void:
	if current_phase != GamePhase.Phase.PLAYING \
			or pending_faceoff_reason != FaceoffReason.NONE:
		return
	pending_faceoff_dot = GameRules.icing_faceoff_dot(offending_team_id, puck_x)
	pending_faceoff_reason = FaceoffReason.PENALTY

# Host-side: compute ghost state for all players into `result` as
# {peer_id: should_ghost}. Runs every host tick, so the caller owns the
# Dictionary and it is cleared here rather than freshly allocated (the input
# side already reuses a scratch — see GameManager._positions_scratch). Passing
# nothing keeps the allocating behaviour for call sites that want a fresh map.
func compute_ghost_state(
		player_positions: Dictionary,
		puck_carrier_peer_id: int,
		puck_position: Vector3,
		delta: float = 0.0,
		result: Dictionary = {}) -> Dictionary:
	result.clear()
	_puck_zone.update(puck_position.z)
	# OFF preset disables every infraction-driven ghost.
	if rule_set == GameRules.RuleSet.OFF:
		_offside_peer_ids.clear()
		_crease_dwell.clear()
		for peer_id in player_positions:
			result[peer_id] = false
		return result
	var is_active_play: bool = (current_phase == GamePhase.Phase.PLAYING
			or current_phase == GamePhase.Phase.FACEOFF)
	if not is_active_play:
		_offside_peer_ids.clear()
		_crease_dwell.clear()
		for peer_id in player_positions:
			result[peer_id] = false
		return result
	# NHL replaces the per-player offside ghost with delayed-offside + whistle
	# (driven by update_delayed_offside + notify_puck_touch), so the offside
	# branch only runs for ARCADE here.
	var ghost_for_offside: bool = rule_set != GameRules.RuleSet.NHL
	for peer_id in player_positions:
		if not players.has(peer_id):
			result[peer_id] = false
			continue
		var slot: Dictionary = players[peer_id]
		var pos_z: float = player_positions[peer_id].z
		var is_carrier: bool = peer_id == puck_carrier_peer_id
		var ghost: bool = false
		if ghost_for_offside:
			if _offside_peer_ids.has(peer_id):
				# Already serving offside — hold until they tag up at the blue line.
				if InfractionRules.has_tagged_up(pos_z, slot.team_id):
					_offside_peer_ids.erase(peer_id)
				else:
					ghost = true
			else:
				if InfractionRules.is_offside(pos_z, slot.team_id,
						_puck_zone.in_attacking_zone(slot.team_id), is_carrier):
					_offside_peer_ids[peer_id] = true
					ghost = true
		# Crease protection (ARCADE only — see GameRules.CREASE_DWELL_DURATION).
		# The puck CARRIER is exempt: net drives, wraparounds, and jam plays are
		# the point of carrying the puck to the net, so a carrier never draws
		# crease interference, and their dwell is held at zero so they aren't
		# ghosted the instant they release. For everyone else the dwell runs:
		# lingering past CREASE_DWELL_DURATION ghosts you until you leave the
		# paint (exit resets the timer, which un-ghosts next tick — the crease is
		# the tag-up line). Independent of offside/icing, so it stacks.
		var crease_protection_active: bool = rule_set == GameRules.RuleSet.ARCADE
		var pos: Vector3 = player_positions[peer_id]
		if crease_protection_active and not is_carrier and CreaseRules.is_in_crease(Vector2(pos.x, pos.z)):
			var dwell: float = _crease_dwell.get(peer_id, 0.0) + delta
			_crease_dwell[peer_id] = dwell
			if dwell >= GameRules.CREASE_DWELL_DURATION:
				ghost = true
		else:
			_crease_dwell.erase(peer_id)
		result[peer_id] = ghost
	return result


# Host-side (NHL only): tracks delayed-offside state (Rule 83.3). An attacker
# who enters their attacking zone before the puck is flagged. While the puck
# is outside that zone a flagged peer clears by tagging up on their own — they
# are simply no longer ahead of it. Once the puck is in (delayed_offside_team_id
# set) the delay only clears when the WHOLE team is back at the line in the
# same tick, or the puck leaves the zone. The whistle fires here when the
# offending team carries the puck in, and from notify_puck_touch on a touch.
func update_delayed_offside(
		player_positions: Dictionary,
		puck_position: Vector3,
		puck_carrier_peer_id: int) -> void:
	if rule_set != GameRules.RuleSet.NHL:
		return
	if current_phase != GamePhase.Phase.PLAYING:
		_delayed_offside_peer_ids.clear()
		delayed_offside_team_id = -1
		return
	_puck_zone.update(puck_position.z)
	_last_puck_x = puck_position.x
	var prev_offside_team: int = delayed_offside_team_id

	var all_tagged_up: Array[bool] = _all_tagged_up_scratch
	all_tagged_up[0] = true
	all_tagged_up[1] = true
	for peer_id in player_positions:
		if not players.has(peer_id):
			continue
		var team_id: int = players[peer_id].team_id
		if team_id != 0 and team_id != 1:
			continue
		var pos_z: float = player_positions[peer_id].z
		var tagged_up: bool = InfractionRules.has_tagged_up(pos_z, team_id)
		if not tagged_up:
			all_tagged_up[team_id] = false
		if _delayed_offside_peer_ids.has(peer_id):
			if tagged_up and not _puck_zone.in_attacking_zone(team_id):
				_delayed_offside_peer_ids.erase(peer_id)
		else:
			var is_carrier: bool = peer_id == puck_carrier_peer_id
			if InfractionRules.is_offside(pos_z, team_id,
					_puck_zone.in_attacking_zone(team_id), is_carrier):
				_delayed_offside_peer_ids[peer_id] = team_id

	delayed_offside_team_id = -1
	for peer_id in _delayed_offside_peer_ids:
		var tid: int = _delayed_offside_peer_ids[peer_id]
		if _puck_zone.in_attacking_zone(tid):
			delayed_offside_team_id = tid
			break
	if delayed_offside_team_id == -1:
		return
	# The puck just came in, but the defending team brought it: the attackers
	# ahead of it are onside — an offside needs the attacking team to take it in.
	if delayed_offside_team_id != prev_offside_team and _last_touch_team_id != -1 \
			and _last_touch_team_id != delayed_offside_team_id:
		_clear_delayed_offside_for_team(delayed_offside_team_id)
		return
	if all_tagged_up[delayed_offside_team_id]:
		_clear_delayed_offside_for_team(delayed_offside_team_id)
		return
	# Carrying the puck in while a teammate is offside is an immediate whistle.
	if players.has(puck_carrier_peer_id) \
			and players[puck_carrier_peer_id].team_id == delayed_offside_team_id:
		_fire_offside_whistle()


# Whether peer_id must get back to the blue line under NHL delayed offside:
# flagged offside themselves, or still inside the zone while their team's
# delayed offside is up (the whole team has to clear together). Always false
# outside NHL.
func must_tag_up(peer_id: int, pos_z: float) -> bool:
	if _delayed_offside_peer_ids.has(peer_id):
		return true
	if delayed_offside_team_id == -1 or not players.has(peer_id):
		return false
	var team_id: int = players[peer_id].team_id
	return team_id == delayed_offside_team_id \
			and not InfractionRules.has_tagged_up(pos_z, team_id)


func _void_arcade_offside_for_team(team_id: int) -> void:
	for peer_id in _offside_peer_ids.keys():
		if players.has(peer_id) and players[peer_id].team_id == team_id:
			_offside_peer_ids.erase(peer_id)


func _clear_delayed_offside_for_team(team_id: int) -> void:
	for peer_id in _delayed_offside_peer_ids.keys():
		if _delayed_offside_peer_ids[peer_id] == team_id:
			_delayed_offside_peer_ids.erase(peer_id)
	if delayed_offside_team_id == team_id:
		delayed_offside_team_id = -1


# Host-side (NHL only): called when any player gains control of / touches the
# puck (pickup or loose-puck touch). If a delayed offside is active for that
# player's team, stash the faceoff dot so GameManager whistles the play.
func notify_puck_touch(peer_id: int) -> void:
	_whistle_delayed_offside_if_offending_team(peer_id)


# Host-side (NHL only): called when aggressor_peer body-checks victim_peer.
# Rule 83.3 stops play when an attacker forces the defending puck carrier back
# or is about to make contact with him; contact is the deterministic stand-in
# for that linesman judgment. So it whistles only when the aggressor is on the
# offending team and the victim is the defending carrier — a defender bumping
# an attacker, or contact away from the puck, plays on.
func notify_offside_contact(aggressor_peer: int, victim_peer: int, carrier_peer_id: int) -> void:
	if rule_set != GameRules.RuleSet.NHL:
		return
	if delayed_offside_team_id == -1 or victim_peer != carrier_peer_id:
		return
	if not players.has(aggressor_peer) or not players.has(victim_peer):
		return
	if players[aggressor_peer].team_id != delayed_offside_team_id:
		return
	if players[victim_peer].team_id == delayed_offside_team_id:
		return
	_fire_offside_whistle()


func _whistle_delayed_offside_if_offending_team(peer_id: int) -> void:
	if rule_set != GameRules.RuleSet.NHL:
		return
	if delayed_offside_team_id == -1:
		return
	if not players.has(peer_id):
		return
	if players[peer_id].team_id != delayed_offside_team_id:
		return
	_fire_offside_whistle()


func _fire_offside_whistle() -> void:
	pending_faceoff_dot = GameRules.offside_faceoff_dot(delayed_offside_team_id, _last_puck_x)
	pending_faceoff_reason = FaceoffReason.OFFSIDE
	_delayed_offside_peer_ids.clear()
	delayed_offside_team_id = -1


# GameManager polls each frame; if a stoppage is pending, returns the reason
# and clears the slot so we don't double-fire. Caller reads pending_faceoff_dot
# directly when the returned reason is non-NONE.
func consume_pending_faceoff() -> int:
	var r: int = pending_faceoff_reason
	pending_faceoff_reason = FaceoffReason.NONE
	return r


# ── Player registry ──────────────────────────────────────────────────────────

func _first_available_slot(team_id: int) -> int:
	var occupied: Array[int] = []
	for p: Dictionary in players.values():
		if p.team_id == team_id:
			occupied.append(p.team_slot)
	for r: Dictionary in reserved_slots:
		if r.team_id == team_id:
			occupied.append(r.team_slot)
	for s: int in range(team_size):
		if s not in occupied:
			return s
	return occupied.size()

# Call once at host startup. Returns { team_slot: int, team_id: int }.
func register_host(peer_id: int) -> Dictionary:
	var team_id: int = PlayerRules.assign_team(0, 0)
	var team_slot: int = _first_available_slot(team_id)
	players[peer_id] = {
		"team_slot": team_slot,
		"team_id": team_id,
	}
	return {"team_slot": team_slot, "team_id": team_id}

# Call for each non-host peer that connects. Returns { team_slot: int, team_id: int }.
func on_player_connected(peer_id: int) -> Dictionary:
	var team_id: int = PlayerRules.assign_team(
			count_players_on_team(0), count_players_on_team(1))
	var team_slot: int = _first_available_slot(team_id)
	players[peer_id] = {
		"team_slot": team_slot,
		"team_id": team_id,
	}
	return {"team_slot": team_slot, "team_id": team_id}

# Called by remote clients when they receive a slot assignment RPC.
func register_remote_assigned_player(peer_id: int, team_slot: int, team_id: int) -> void:
	players[peer_id] = {
		"team_slot": team_slot,
		"team_id": team_id,
	}

func on_player_disconnected(peer_id: int) -> void:
	players.erase(peer_id)
	_offside_peer_ids.erase(peer_id)
	_delayed_offside_peer_ids.erase(peer_id)

func count_players_on_team(team_id: int) -> int:
	var count: int = 0
	for peer_id in players:
		if players[peer_id].team_id == team_id:
			count += 1
	for r: Dictionary in reserved_slots:
		if r.team_id == team_id:
			count += 1
	return count


# ── Slot reservation (host-only; reconnect support) ──────────────────────────
# Holds (team_id, team_slot) open for a dropped player so a reconnecting peer
# reclaims it. Idempotent — re-reserving an already-held slot is a no-op.
func reserve_slot(team_id: int, team_slot: int) -> void:
	for r: Dictionary in reserved_slots:
		if r.team_id == team_id and r.team_slot == team_slot:
			return
	reserved_slots.append({ "team_id": team_id, "team_slot": team_slot })

# Frees a reserved slot — called on reconnect (the returning player re-registers
# into it) or on expiry (the window lapsed; the slot becomes truly open).
func release_reserved(team_id: int, team_slot: int) -> void:
	for i: int in range(reserved_slots.size()):
		var r: Dictionary = reserved_slots[i]
		if r.team_id == team_id and r.team_slot == team_slot:
			reserved_slots.remove_at(i)
			return

func is_slot_reserved(team_id: int, team_slot: int) -> bool:
	for r: Dictionary in reserved_slots:
		if r.team_id == team_id and r.team_slot == team_slot:
			return true
	return false

# Returns Array of { peer_id, team_id, slot } for all registered players.
# player_name is not stored here; callers enrich via PlayerRecord if needed.
func get_slot_roster() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for peer_id: int in players:
		var slot: Dictionary = players[peer_id]
		result.append({ "peer_id": peer_id, "team_id": slot.team_id, "slot": slot.team_slot })
	return result

# Validates and applies a slot swap. Returns { old_team_id, old_slot, new_team_id,
# new_slot } on success, or an empty Dictionary if the swap is rejected.
func try_swap_slot(peer_id: int, new_team_id: int, new_slot: int) -> Dictionary:
	if not players.has(peer_id):
		return {}
	if new_team_id < 0 or new_team_id > 1 or new_slot < 0 or new_slot >= team_size:
		return {}
	var current: Dictionary = players[peer_id]
	if current.team_id == new_team_id and current.team_slot == new_slot:
		return {}
	for other_id: int in players:
		if other_id == peer_id:
			continue
		if players[other_id].team_id == new_team_id and players[other_id].team_slot == new_slot:
			return {}
	# Reject a slot being held for a reconnecting player: the occupancy scan above
	# only sees LIVE players, so without this a teammate could swap into a reserved
	# slot and _restore_reserved_player would then double-book it (two skaters on
	# one dot at the next faceoff).
	if is_slot_reserved(new_team_id, new_slot):
		return {}
	var old_team_id: int = current.team_id
	var old_slot: int   = current.team_slot
	players[peer_id].team_id       = new_team_id
	players[peer_id].team_slot     = new_slot
	return { "old_team_id": old_team_id, "old_slot": old_slot,
			 "new_team_id": new_team_id, "new_slot": new_slot }


# A team's goals, added up over the periods.
func goals_on_the_board(team_id: int) -> int:
	var goals: int = 0
	for in_period: int in period_scores[team_id]:
		goals += in_period
	return goals


# ── Reset ────────────────────────────────────────────────────────────────────

func reset_scores() -> void:
	scores[0] = 0
	scores[1] = 0

func reset_all() -> void:
	scores[0] = 0
	scores[1] = 0
	team_shots[0] = 0
	team_shots[1] = 0
	period_scores = _make_period_scores(num_periods)
	current_period = 1
	time_remaining = period_duration
	icing.reset()
	short_handed_team_id = -1
	power_plays[0] = 0
	power_plays[1] = 0
	power_play_goals[0] = 0
	power_play_goals[1] = 0
	_power_play_open = false
	clock_held = false
	_note_last_touch(-1)
	_offside_peer_ids.clear()
	_delayed_offside_peer_ids.clear()
	delayed_offside_team_id = -1
	pending_faceoff_reason = FaceoffReason.NONE
	reserved_slots.clear()

func apply_config(p_num_periods: int, p_period_duration: float, p_ot_enabled: bool, p_ot_duration: float,
		p_rule_set: int = GameRules.DEFAULT_RULE_SET,
		p_team_size: int = GameRules.DEFAULT_TEAM_SIZE,
		p_fighting_enabled: bool = GameRules.FIGHTING_ENABLED) -> void:
	infinite_time    = (p_period_duration <= 0.0)
	num_periods      = p_num_periods
	period_duration  = p_period_duration
	ot_enabled       = p_ot_enabled
	ot_duration      = p_ot_duration
	rule_set         = p_rule_set
	team_size        = p_team_size
	fighting_enabled = p_fighting_enabled
	time_remaining   = 0.0 if infinite_time else p_period_duration
	period_scores    = _make_period_scores(num_periods)

# Transitions to FACEOFF_PREP at the given dot and clears infraction state.
# Used by manual reset (default center), the OOB path, and the NHL stoppage
# paths (icing / offside, both pass the rule-specific dot). The post-goal
# pipeline is driven automatically by the tick timer in advance_post_goal.
# `extra_prep_time` extends THIS prep only (the opening faceoff of a match
# holds longer so the pre-game intro presentation can play out); mid-game
# stoppages leave it at 0 and every phase entry resets it.
func begin_faceoff_prep(dot_xz: Vector2 = GameRules.CENTER_ICE_DOT,
		extra_prep_time: float = 0.0) -> void:
	icing.reset()
	_note_last_touch(-1)
	_offside_peer_ids.clear()
	_delayed_offside_peer_ids.clear()
	delayed_offside_team_id = -1
	pending_faceoff_reason = FaceoffReason.NONE
	active_faceoff_dot = dot_xz
	_set_phase(GamePhase.Phase.FACEOFF_PREP)
	_prep_extra_time = maxf(extra_prep_time, 0.0)


# Whistles the play dead for a fight (host); the faceoff after it is taken at
# `resume_dot`. Returns false (and changes nothing) in a phase a fight can't
# start in.
func begin_fight(resume_dot: Vector2) -> bool:
	if not FightRules.phase_allows(current_phase):
		return false
	fight_resume_dot = resume_dot
	_set_phase(GamePhase.Phase.FIGHT)
	return true


# The last fight is over: play restarts with a faceoff (host). Returns false
# outside a fight.
func end_fight() -> bool:
	if current_phase != GamePhase.Phase.FIGHT:
		return false
	begin_faceoff_prep(fight_resume_dot)
	return true


# ── Remote state application (clients) ──────────────────────────────────────
# World-state broadcasts carry authoritative phase + scores. Returns true if
# the phase changed (so GameManager can emit phase_changed, lock/unlock puck).

func apply_remote_state(
		score0: int, score1: int, phase: int,
		period: int, t_remaining: float) -> bool:
	scores[0] = score0
	scores[1] = score1
	current_period = period
	time_remaining = t_remaining
	if phase == current_phase:
		return false
	current_phase = phase
	_phase_timer = 0.0
	return true

# Called on clients when they receive the goal RPC directly (arrives before
# world state most of the time). Enters GOAL_CELEBRATION so the client mirrors
# the host's phase flow — the host's WS will later advance them to GOAL_SCORED
# when the replay should start.
func apply_remote_goal(scoring_team_id: int, score0: int, score1: int) -> void:
	scores[0] = score0
	scores[1] = score1
	last_scoring_team_id = scoring_team_id
	if current_phase != GamePhase.Phase.GOAL_CELEBRATION \
			and current_phase != GamePhase.Phase.GOAL_SCORED:
		current_phase = GamePhase.Phase.GOAL_CELEBRATION
		_phase_timer = 0.0


# Called on clients when they receive the reliable faceoff-positions RPC. The
# faceoff RPC is the authoritative, reliable trigger for the prep phase — world
# state (unreliable) is only a correction channel. Without it the client's phase
# would advance into the faceoff sequence solely via the WS phase byte, so a lost
# FACEOFF_PREP/FACEOFF packet right after a goal replay could collapse the client
# straight from GOAL_CELEBRATION into a later PLAYING packet — dropping them into
# live play with no faceoff prep ("spawned in as the game started").
# Guarded so a very-late RPC can't regress a client that WS already advanced to
# FACEOFF. Returns true if the phase changed (caller emits phase_changed).
func apply_remote_faceoff_prep() -> bool:
	if current_phase == GamePhase.Phase.FACEOFF_PREP \
			or current_phase == GamePhase.Phase.FACEOFF:
		return false
	current_phase = GamePhase.Phase.FACEOFF_PREP
	_phase_timer = 0.0
	return true


# ── Queries ──────────────────────────────────────────────────────────────────

func seconds_in_phase() -> float:
	return _phase_timer


func is_movement_locked() -> bool:
	return PhaseRules.is_movement_locked(current_phase)

func allows_blade_aim_during_lock() -> bool:
	return PhaseRules.allows_blade_aim_during_lock(current_phase)

# Seconds until the puck drops (FACEOFF_PREP → FACEOFF). Only meaningful during
# FACEOFF_PREP — 0 otherwise. Host-side (the phase timer only advances on the
# host); lets a bot center time its draw swing to crest on the drop.
func faceoff_prep_time_until_drop() -> float:
	if current_phase != GamePhase.Phase.FACEOFF_PREP:
		return 0.0
	return maxf(GameRules.FACEOFF_PREP_DURATION + _prep_extra_time - _phase_timer, 0.0)


# Host: the set-up running now starts over. False outside FACEOFF_PREP.
func restart_faceoff_prep() -> bool:
	if current_phase != GamePhase.Phase.FACEOFF_PREP:
		return false
	_phase_timer = 0.0
	_prep_extra_time = 0.0
	return true


# Extends the CURRENT prep's window (host-side) so a distance-based skate-in has
# time to finish before the drop. Unlike begin_faceoff_prep's extra_prep_time
# (set at entry), this is applied by PhaseCoordinator._enter_faceoff_prep after
# it has measured how far players are — period / stoppage faceoffs enter via the
# tick timer with a 0 extra, then get this. No-op outside FACEOFF_PREP.
func set_faceoff_prep_extra(extra: float) -> void:
	if current_phase != GamePhase.Phase.FACEOFF_PREP:
		return
	_prep_extra_time = maxf(extra, 0.0)


# ── Internal ─────────────────────────────────────────────────────────────────

func _set_phase(phase: int) -> void:
	current_phase = phase
	_phase_timer = 0.0
	# Any phase entry clears the one-shot prep extension; begin_faceoff_prep
	# re-applies it after this call when the caller asked for one.
	_prep_extra_time = 0.0

func _tick_phase(delta: float) -> bool:
	if current_phase == GamePhase.Phase.PLAYING:
		if clock_held:
			return false
		if infinite_time:
			time_remaining += delta
			return false
		time_remaining -= delta
		if time_remaining <= 0.0:
			time_remaining = 0.0
			_on_period_clock_expired()
			return true
		return false
	if current_phase == GamePhase.Phase.GAME_OVER:
		return false
	_phase_timer += delta
	match current_phase:
		GamePhase.Phase.GOAL_CELEBRATION:
			if _phase_timer >= GameRules.GOAL_CELEBRATION_DURATION:
				_set_phase(GamePhase.Phase.GOAL_SCORED)
				return true
		GamePhase.Phase.GOAL_SCORED:
			if _phase_timer >= GameRules.GOAL_PAUSE_DURATION:
				advance_post_goal()
				return true
		GamePhase.Phase.FACEOFF_PREP:
			if _phase_timer >= GameRules.FACEOFF_PREP_DURATION + _prep_extra_time:
				_set_phase(GamePhase.Phase.FACEOFF)
				return true
		GamePhase.Phase.FACEOFF:
			if _phase_timer >= GameRules.FACEOFF_TIMEOUT:
				_set_phase(GamePhase.Phase.PLAYING)
				return true
		GamePhase.Phase.END_OF_PERIOD:
			# Only completes for a break without a reel: a reel
			# enters replay mode (which freezes tick) and ends via
			# finish_period_break instead.
			if _phase_timer >= GameRules.INTERMISSION_DURATION:
				_advance_period()
				return true
	return false

# Ends the between-period break immediately (host). The intermission highlight
# reel owns the break's real length — replay mode freezes tick() while it
# plays, so the END_OF_PERIOD timer only drives a break without one — and
# the reel's completion (natural or skip-vote) calls this to roll the next
# period. Returns true when the break was actually ended (caller then runs
# phase-entry side effects); no-op outside END_OF_PERIOD.
func finish_period_break() -> bool:
	if current_phase != GamePhase.Phase.END_OF_PERIOD:
		return false
	_advance_period()
	return true


func _on_period_clock_expired() -> void:
	if current_period >= num_periods:
		if ot_enabled and scores[0] == scores[1]:
			_set_phase(GamePhase.Phase.END_OF_PERIOD)
		else:
			_set_phase(GamePhase.Phase.GAME_OVER)
	else:
		_set_phase(GamePhase.Phase.END_OF_PERIOD)

func _is_ot_period() -> bool:
	return is_overtime()


# Public: whether play is in sudden-death overtime (any period past regulation).
# Read at goal time for the Overtime Hero achievement — an OT goal is always the
# game-winner.
func is_overtime() -> bool:
	return current_period > num_periods

func _advance_period() -> void:
	current_period += 1
	time_remaining = ot_duration if _is_ot_period() else period_duration
	# Extend period_scores arrays to cover the new period
	if period_scores[0].size() < current_period:
		period_scores[0].append(0)
		period_scores[1].append(0)
	icing.reset()
	active_faceoff_dot = GameRules.CENTER_ICE_DOT
	_set_phase(GamePhase.Phase.FACEOFF_PREP)
