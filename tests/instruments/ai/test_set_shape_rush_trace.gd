extends GutTest

# test_five_on_five_set_shape's 3-on-2 off a failed forecheck, traced for the
# starts #899 and #1015 were about: every few ticks, the puck, each of ours
# with his slot, where he is and how fast, his distance off our net, and each of
# theirs with how many of ours are goal-side of him (by distance to our net, the
# test's own count) and whether he has the puck. Staged exactly as that test stages it.
# Team 0 (them) attacks -Z; team 1 (us) defends it.

const Duel := preload("res://tests/unit/ai/duel_harness.gd")
const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const NET := Vector3(0.0, 0.0, -GameRules.GOAL_LINE_Z)
const THEM: Array[int] = [1, 2, 3]
const US: Array[int] = [11, 12, 13, 14, 15]
const D: Array[int] = [14, 15]
const RUSH_Z: float = GameRules.BLUE_LINE_Z + 8.71
const EVERY_TICKS: int = 18


func _trace(cx: float, fwd_z: float, speed: float, secs: float) -> void:
	var duel := Duel.new()
	duel.team_size = 5
	duel.positions = {1: 0, 2: 1, 3: 2, 11: 0, 12: 1, 13: 2, 14: 3, 15: 4}
	var vel := Vector3(0.0, 0.0, -speed)
	duel.add_skater(1, 0, Vector3(cx, 0.0, RUSH_Z), BotSkillProfile.hard(), vel)
	var wing: int = 2
	for lane: float in [-8.0, 0.0, 8.0]:
		if absf(lane - cx) < 4.0:
			continue
		duel.add_skater(wing, 0, Vector3(lane, 0.0, RUSH_Z - 1.5), BotSkillProfile.hard(), vel)
		wing += 1
	duel.add_skater(11, 1, Vector3(0.0, 0.0, fwd_z), BotSkillProfile.hard())
	duel.add_skater(12, 1, Vector3(_side(duel, 12) * 6.0, 0.0, fwd_z - 2.0), BotSkillProfile.hard())
	duel.add_skater(13, 1, Vector3(_side(duel, 13) * 6.0, 0.0, fwd_z + 2.0), BotSkillProfile.hard())
	var since_s: float = maxf((fwd_z - RUSH_Z) / speed
			- BotSkillProfile.hard().carrier_reaction_delay_s, 0.0)
	var back_m_s: float = AIStrideRamp.speed_at(0.0, since_s,
			GameRules.DEFAULT_SKATER_MAX_SPEED_M_S, GameRules.DEFAULT_SKATER_THRUST_M_S2)
	var back_m: float = AIStrideRamp.distance_in(0.0, since_s,
			GameRules.DEFAULT_SKATER_MAX_SPEED_M_S, GameRules.DEFAULT_SKATER_THRUST_M_S2)
	for d: int in D:
		duel.add_skater(d, 1, Vector3(_side(duel, d) * 6.0, 0.0,
				GameRules.BLUE_LINE_Z + 1.0 - back_m), BotSkillProfile.hard(),
				Vector3(0.0, 0.0, -back_m_s))
	duel.start(1)
	for pid: int in THEM:
		duel._skater(pid).facing = Vector2(0.0, -1.0)
	for pid: int in US:
		duel._skater(pid).facing = Vector2(0.0, -1.0 if pid in D else 1.0)
	var entered: bool = false
	# The puck's z as team 0 last released it, while nobody has played it since.
	var iced_from_z: float = NAN
	var stood_at: Dictionary[int, Vector3] = {}
	for t: int in int(secs / DT):
		var released: int = duel.releases.size()
		duel.step()
		if duel.releases.size() > released:
			var rel: Dictionary = duel.releases[-1]
			gut.p("   >>> %.2f release by %d: %s at %s" % [t * DT, rel["peer"],
					rel.get("decision", ""), str(rel["pos"])])
			iced_from_z = duel.puck_pos.z if rel["team"] == 0 else NAN
			if rel["team"] == 0 and (rel.get("decision", "") == "SHOOT"
					or rel.get("decision", "") == "ONE_TIMER"):
				return
		var c: int = duel.carrier()
		if c != -1:
			iced_from_z = NAN
		elif not is_nan(iced_from_z) and duel.puck_pos.z < -GameRules.GOAL_LINE_Z:
			_icing_at(duel, t * DT, iced_from_z)
			iced_from_z = NAN
		if c != -1 and duel.team_map[c] == 1:
			gut.p("   >>> %.2f ours has it (%d)" % [t * DT, c])
			return
		if c == -1 and duel.puck_pos.z < -GameRules.BLUE_LINE_Z and not entered:
			entered = true
			for pid: int in THEM + US:
				stood_at[pid] = duel._skater(pid).pos
			gut.p("   >>> %.2f the puck is sent in loose" % (t * DT))
		if c != -1 and not stood_at.is_empty():
			var behind: int = 0
			for pid: int in US:
				if stood_at[pid].distance_to(NET) < stood_at[c].distance_to(NET):
					behind += 1
			gut.p("   >>> %.2f taken by %d, who stood at %s as it crossed with %d of ours goal-side"
					% [t * DT, c, str(stood_at[c]), behind])
			stood_at.clear()
		var entering: bool = not entered and c != -1 \
				and duel._skater(c).pos.z < -GameRules.BLUE_LINE_Z
		if entering:
			entered = true
		if t % (6 if t * DT > 2.3 and t * DT < 3.0 else EVERY_TICKS) != 0 and not entering:
			continue
		var brain: TeamBrain = duel.brains[1]
		var line: String = "%5.2f%s state %-8s puck (%5.1f %5.1f) |" % [t * DT,
				" ENTRY" if entering else "      ", AIPossessionState.State.keys()[brain.state],
				duel.puck_pos.x, duel.puck_pos.z]
		for pid: int in US:
			var s: Object = duel._skater(pid)
			line += " %d %-7s (%5.1f %5.1f) v(%4.1f %4.1f) %4.1fm |" % [pid,
					AIRoleSlots.label(brain.slot_assignments.get(pid, AIRoleSlots.Slot.NONE)),
					s.pos.x, s.pos.z, s.vel.x, s.vel.z, s.pos.distance_to(NET)]
		for pid: int in THEM:
			var a: Vector3 = duel._skater(pid).pos
			line += " %d%s (%5.1f %5.1f) %4.1fm gs %d |" % [pid, "*" if pid == c else " ",
					a.x, a.z, a.distance_to(NET), _goal_side_of(duel, a)]
		gut.p(line)
		_targets_at(duel)
		if c != -1 and duel.team_map[c] == 0:
			_owner_at(duel, c)
		if c != -1 and (entering or (entered and t % 6 == 0 and t * DT < 4.2)):
			_election_at(duel, c)
		elif c != -1 and t * DT > 2.3 and t * DT < 3.0:
			_election_at(duel, c)


# Where each of our back men is sent this tick (his role's target, the velocity
# it rides at, whether he skates it facing travel), and which back-line slot the
# brain names the carrier's.
func _targets_at(duel: Object) -> void:
	var brain: TeamBrain = duel.brains[1]
	var row: String = "        owner %-6s |" % AIRoleSlots.label(brain.pressure_slot_override())
	for pid: int in [14, 15, 13]:
		var d: RoleDecision = duel._skater(pid).agent._cached_role_decision
		if d == null:
			continue
		row += " %d -> (%5.1f %5.1f) ride(%4.1f %4.1f)%s |" % [pid, d.target_position.x,
				d.target_position.z, d.target_velocity.x, d.target_velocity.z,
				" travel" if d.face_travel else ""]
	gut.p(row)


# The back line's election as the brain runs it this tick: each post's target and
# deadline, and for each of ours his raw race time there, whether he counts as
# already deeper than the post, and the time the deadline reads.
func _election_at(duel: Object, carrier: int) -> void:
	var own_goal_z: float = NET.z
	var brain: TeamBrain = duel.brains[1]
	var specs: Array = AIRoleSlots5._specs_for_state(AIPossessionState.State.TRANS_DEFENSE,
			own_goal_z, brain.strong_x(), duel.puck_pos, 0)
	var snap: WorldSnapshot = duel._build_snapshot()
	AIRoleSlots5._apply_back_line_deadlines(specs, snap.skater_states[carrier],
			duel.caps_by_peer.get(carrier))
	for spec: Object in specs:
		if spec.deadline_s == INF:
			continue
		var row: String = "        %-6s post (%5.1f %5.1f) deadline %.2f s |" % [
				AIRoleSlots.label(spec.slot), spec.target.x, spec.target.z, spec.deadline_s]
		for pid: int in US:
			var st: SkaterNetworkState = snap.skater_states[pid]
			var raw: float = AIRoleSlots5._race_time(st, spec, duel.caps_by_peer.get(pid))
			var deeper: bool = spec.deadline_own_dir * st.position.z \
					> spec.deadline_own_dir * spec.target.z
			row += " %d raw %.2f%s dl %.2f lane %.2f |" % [pid, raw, " deep" if deeper else "",
					AIRoleSlots5._deadline_time(st, spec, raw),
					AIRoleSlots5._lane_time(st, spec, duel.caps_by_peer.get(pid))]
		gut.p(row)


static func _side(duel: Object, pid: int) -> float:
	return PlayerRules.home_side_x(duel.positions[pid], NET.z)


static func _goal_side_of(duel: Object, pos: Vector3) -> int:
	var n: int = 0
	var d: float = pos.distance_to(NET)
	for pid: int in US:
		if duel._skater(pid).pos.distance_to(NET) < d:
			n += 1
	return n


func test_trace_v7_z24_c6() -> void:
	_trace(6.0, RUSH_Z + 8.0, 7.0, 6.0)
	assert_true(true)


func test_trace_v7_z24_c0() -> void:
	_trace(0.0, RUSH_Z + 8.0, 7.0, 6.0)
	assert_true(true)


func test_trace_v7_z20_c0() -> void:
	# The start beside them that sets three back, to read against.
	_trace(0.0, RUSH_Z + 4.0, 7.0, 6.0)
	assert_true(true)


# The start #1015 names: nobody goal-side of the carrier at our line.
func test_trace_v85_z20_c6_lane_nudged() -> void:
	_trace(6.3, RUSH_Z + 4.0, 8.5, 6.0)
	assert_true(true)


# Who the brain names the carrier's and by which read (AIRoleSlots.
# back_line_owner): the cut-off while he comes at our net at pace with his lead
# between the pair (each back-line D's cut-off on his line, metres along it,
# less is farther out), else his lane (each D's distance across the ice from
# his lead).
func _owner_at(duel: Object, carrier: int) -> void:
	var brain: TeamBrain = duel.brains[1]
	var snap: WorldSnapshot = duel._build_snapshot()
	var cs: SkaterNetworkState = snap.skater_states[carrier]
	var to_net := Vector3(-cs.position.x, 0.0, NET.z - cs.position.z)
	var dist: float = to_net.length()
	var dir: Vector3 = to_net / dist
	var closing: float = cs.velocity.x * dir.x + cs.velocity.z * dir.z
	var at_pace: bool = closing >= AIRoleRushD.GAP_UP_CLOSING_M_S
	var i: int = brain.rush_read.attackers.find(carrier)
	var lead: Vector3 = brain.rush_read.attacker_leads[i] if i != -1 else cs.position
	var pair: Array[int] = []
	for pid: int in US:
		if AIRoleSlots.is_back_line_d(brain.slot_assignments.get(pid, AIRoleSlots.Slot.NONE)):
			pair.append(pid)
	var splits: bool = AIRoleSlots.lead_splits(snap, NET.z, pair, cs.position, lead)
	var row: String = "        owner is %d by %s (closing %.1f m/s, lead x %.1f%s) |" % [
			brain._pressure_owner_peer, "cut-off" if at_pace and splits else "lane", closing,
			lead.x, ", between the pair" if splits else ""]
	for pid: int in US:
		if not AIRoleSlots.is_back_line_d(brain.slot_assignments.get(pid, AIRoleSlots.Slot.NONE)):
			continue
		var s: SkaterNetworkState = snap.skater_states[pid]
		var caps: AISkaterCaps = duel.caps_by_peer.get(pid)
		var cut: float = AIDefensiveVerbs.cut_off_m(s.position, s.velocity, caps.max_speed,
				caps.max_accel, caps.max_blade_reach, cs.position, cs.velocity, dir,
				maxf(dist - AIRoleRushD.RETREAT_FINISH_M, 0.0), duel.caps_by_peer.get(carrier),
				true)
		row += " %d cut-off %.1f m, off his lead %.1f m |" % [pid, cut,
				absf(s.position.x - lead.x)]
	gut.p(row)


# The winger carries down the right wall and the first carrier drives the
# middle: the pair's labels swap about 2.7 s in.
func test_trace_v85_z24_c0() -> void:
	_trace(0.0, RUSH_Z + 8.0, 8.5, 6.0)
	assert_true(true)


# Team 0's release from `from_z` has crossed our goal line untouched: whether
# it left their half (InfractionRules.behind_red_line), and the race to the
# dots as the bots read it (AIIcingRead.first_to_dots, the game's margin).
func _icing_at(duel: Object, at_s: float, from_z: float) -> void:
	var pos: Array = [[] as Array[Vector3], [] as Array[Vector3]]
	var vel: Array = [[] as Array[Vector3], [] as Array[Vector3]]
	var caps: Array = [[] as Array[AISkaterCaps], [] as Array[AISkaterCaps]]
	for pid: int in THEM + US:
		var team: int = duel.team_map[pid]
		pos[team].append(duel._skater(pid).pos)
		vel[team].append(duel._skater(pid).vel)
		caps[team].append(duel.caps_by_peer.get(pid))
	var theirs: float = AIIcingRead.first_to_dots(-1.0, pos[0], vel[0], caps[0])
	var ours: float = AIIcingRead.first_to_dots(-1.0, pos[1], vel[1], caps[1])
	var from_their_half: bool = InfractionRules.behind_red_line(from_z, -1.0)
	gut.p("   >>> %.2f across our goal line untouched, released at z %.2f (%s the red line) |"
			% [at_s, from_z, "behind" if from_their_half else "past"]
			+ " to the dots: theirs %.2f s, ours %.2f s | %s" % [theirs, ours,
			"ICING" if from_their_half and theirs + GameRules.ICING_RACE_CLEAR_MARGIN_S > ours
			else "no icing"])
