extends GutTest

# A carrier bringing the puck out of his own end up one wall against our set
# 1-1-3, traced: every fifth of a second, where he is, and for NZ_F1 and
# NZ_MID where each stands, where his role sends him and how far his body is
# off the carrier's. The carrier is scripted down a lane (he ignores the
# defence, and can be stripped), so what is read is what the two forwards do
# with a man the boards leave no way round them.
# Team 0 (them) attacks -Z; team 1 (us) defends it.

const Duel := preload("res://tests/unit/ai/duel_harness.gd")
const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const CARRIER: int = 1
const US: Array[int] = [11, 12, 13, 14, 15]
const START_Z: float = 20.0
const END_Z: float = -22.0
const EVERY_TICKS: int = 18
const AFTER_S: float = 2.0
const LOOSE_EVERY_TICKS: int = 6
# The high forward this near the carrier, every tick is traced into the contact.
const CONTACT_TRACE_M: float = 2.0


# The run's summary: how far up the ice (z, lower is nearer our net) he got
# with the puck, and how close each forward's body came to his.
func _run(lane_x: float, speed: float, secs: float, trace: bool) -> String:
	var duel := Duel.new()
	duel.team_size = 5
	duel.positions = {1: 0, 2: 1, 3: 2, 11: 0, 12: 1, 13: 2, 14: 3, 15: 4}
	var path: Array[Vector3] = [Vector3(lane_x, 0.0, START_Z), Vector3(lane_x, 0.0, END_Z)]
	duel.add_scripted_attacker(CARRIER, 0, path, speed)
	var car: Object = duel._skater(CARRIER)
	car.script_skates = true
	car.script_strippable = true
	duel.add_skater(2, 0, Vector3(0.0, 0.0, START_Z + 2.0), BotSkillProfile.hard())
	duel.add_skater(3, 0, Vector3(-signf(lane_x) * 8.0, 0.0, START_Z), BotSkillProfile.hard())
	duel.add_skater(11, 1, Vector3(0.0, 0.0, GameRules.BLUE_LINE_Z + 1.0), BotSkillProfile.hard())
	duel.add_skater(12, 1, Vector3(0.0, 0.0, -1.0), BotSkillProfile.hard())
	duel.add_skater(13, 1, Vector3(0.0, 0.0, -GameRules.BLUE_LINE_Z - 1.0), BotSkillProfile.hard())
	for d: int in [14, 15]:
		duel.add_skater(d, 1, Vector3(PlayerRules.home_side_x(duel.positions[d],
				-GameRules.GOAL_LINE_Z) * 6.0, 0.0, -GameRules.BLUE_LINE_Z - 1.0),
				BotSkillProfile.hard())
	duel.start(CARRIER)
	car.facing = Vector2(0.0, -1.0)
	for pid: int in US:
		duel._skater(pid).facing = Vector2(0.0, 1.0)
	var nearest: Dictionary[int, float] = {}
	var deepest_z: float = START_Z
	var ended: String = "still his after %.1f s" % secs
	for t: int in int(secs / DT):
		duel.step()
		var brain: TeamBrain = duel.brains[1]
		var c: int = duel.carrier()
		if c == CARRIER:
			deepest_z = minf(deepest_z, car.pos.z)
		for pid: int in US:
			var slot: int = brain.slot_assignments.get(pid, AIRoleSlots.Slot.NONE)
			if slot == AIRoleSlots.Slot.NZ_F1 or slot == AIRoleSlots.Slot.NZ_MID:
				nearest[slot] = minf(nearest.get(slot, INF),
						duel._skater(pid).pos.distance_to(car.pos))
		if trace and t % EVERY_TICKS == 0:
			_row(duel, t)
		if trace and nearest.get(AIRoleSlots.Slot.NZ_F1, INF) < CONTACT_TRACE_M:
			_loose_row(duel, t)
		if c != CARRIER:
			ended = "%s at %.2f s, the puck at (%.1f %.1f)" % [
					"ours has it (%d)" % c if c != -1 and duel.team_map[c] == 1
					else ("loose" if c == -1 else "passed"), t * DT,
					duel.puck_pos.x, duel.puck_pos.z]
			if c == -1 or duel.team_map[c] == 1:
				# What our shape does with the puck knocked loose.
				for after: int in (int(AFTER_S / DT) if trace else 0):
					duel.step()
					if after % EVERY_TICKS == 0:
						_row(duel, t + 1 + after)
					if after % LOOSE_EVERY_TICKS == 0:
						_loose_row(duel, t + 1 + after)
				break
		if car.pos.z < END_Z + 1.0:
			ended = "skated it to our corner"
			break
	return "lane %5.1f at %.1f m/s: %-40s | deepest z %6.1f | nearest F1 %4.1f m, MID %4.1f m" % [
			lane_x, speed, ended, deepest_z, nearest.get(AIRoleSlots.Slot.NZ_F1, INF),
			nearest.get(AIRoleSlots.Slot.NZ_MID, INF)]


# One line of the trace: our shape, the puck and who has it, and each of ours
# with his slot, where he is, where his role sends him and how far he is off
# the puck.
func _row(duel: Object, t: int) -> void:
	var brain: TeamBrain = duel.brains[1]
	var line: String = "%5.2f %-13s puck (%5.1f %5.1f) with %2d |" % [t * DT,
			AIPossessionState.State.keys()[brain.state], duel.puck_pos.x, duel.puck_pos.z,
			duel.carrier()]
	for pid: int in US:
		var s: Object = duel._skater(pid)
		var d: RoleDecision = s.agent._cached_role_decision
		line += " %d %-7s (%5.1f %5.1f) v %3.1f" % [pid,
				AIRoleSlots.label(brain.slot_assignments.get(pid, AIRoleSlots.Slot.NONE)),
				s.pos.x, s.pos.z, s.vel.length()]
		if d != null:
			line += " -> (%5.1f %5.1f)" % [d.target_position.x, d.target_position.z]
		line += " %4.1fm |" % s.pos.distance_to(duel.puck_pos)
	gut.p(line)


# Who goes for a loose puck: the man each side elects to chase it, and for each
# of ours within a few metres of it his agent state, whether he is down,
# staggered or mid-hit, his speed, and his stick input.
func _loose_row(duel: Object, t: int) -> void:
	var line: String = "      %5.2f loose (%5.1f %5.1f) v %4.1f | chase: ours %d theirs %d |" % [
			t * DT, duel.puck_pos.x, duel.puck_pos.z, duel.puck_vel.length(),
			duel._prev_chase_by_team.get(1, -1), duel._prev_chase_by_team.get(0, -1)]
	for pid: int in US + [CARRIER]:
		var s: Object = duel._skater(pid)
		if s.pos.distance_to(duel.puck_pos) > 8.0:
			continue
		line += " %d %s%s%s%s v %3.1f in(%4.1f %4.1f) %4.1fm |" % [pid,
				SkaterAgentStateMachine.State.keys()[s.agent._state] if s.agent != null
				else "scripted", " DOWN %.2f" % s.knockdown if s.knockdown > 0.0 else "",
				" stag %.2f" % s.stagger if s.stagger > 0.0 else "",
				" HIT" if s.hit_active else (" ctrl" if s.input != null and s.input.hit_held
				else ""), s.vel.length(),
				s.input.move_vector.x if s.input != null else 0.0,
				s.input.move_vector.y if s.input != null else 0.0,
				s.pos.distance_to(duel.puck_pos)]
	gut.p(line)


# The same start with a bot carrying it and two bots with him (`spread`: how
# far behind him the middle man starts), so he can cut in or move it inside.
# Returns how it ended: "turnover", "entry" (they carry it over our line),
# "sent in and ours / theirs" (it crosses our line loose; who plays it next)
# or "neither".
func _run_bots(lane_x: float, speed: float, spread: float, secs: float,
		trace: bool = false) -> String:
	var duel := Duel.new()
	duel.team_size = 5
	duel.positions = {1: 0, 2: 1, 3: 2, 11: 0, 12: 1, 13: 2, 14: 3, 15: 4}
	var vel := Vector3(0.0, 0.0, -speed)
	duel.add_skater(CARRIER, 0, Vector3(lane_x, 0.0, START_Z), BotSkillProfile.hard(), vel)
	duel.add_skater(2, 0, Vector3(0.0, 0.0, START_Z + spread), BotSkillProfile.hard(), vel)
	duel.add_skater(3, 0, Vector3(-signf(lane_x) * 8.0, 0.0, START_Z), BotSkillProfile.hard(), vel)
	duel.add_skater(11, 1, Vector3(0.0, 0.0, GameRules.BLUE_LINE_Z + 1.0), BotSkillProfile.hard())
	duel.add_skater(12, 1, Vector3(0.0, 0.0, -1.0), BotSkillProfile.hard())
	duel.add_skater(13, 1, Vector3(0.0, 0.0, -GameRules.BLUE_LINE_Z - 1.0), BotSkillProfile.hard())
	for d: int in [14, 15]:
		duel.add_skater(d, 1, Vector3(PlayerRules.home_side_x(duel.positions[d],
				-GameRules.GOAL_LINE_Z) * 6.0, 0.0, -GameRules.BLUE_LINE_Z - 1.0),
				BotSkillProfile.hard())
	duel.start(CARRIER)
	for pid: int in [1, 2, 3]:
		duel._skater(pid).facing = Vector2(0.0, -1.0)
	for pid: int in US:
		duel._skater(pid).facing = Vector2(0.0, 1.0)
	# When the puck crossed our line loose, or -1.
	var sent_at: float = -1.0
	for t: int in int(secs / DT):
		duel.step()
		if trace and t % EVERY_TICKS == 0:
			_row(duel, t)
		var c: int = duel.carrier()
		if c != -1:
			if duel.team_map[c] == 1:
				return "%s at %4.1f s (%5.1f %5.1f)" % ["turnover" if sent_at < 0.0
						else "sent in and ours", t * DT, duel.puck_pos.x, duel.puck_pos.z]
		if duel.puck_pos.z < -GameRules.BLUE_LINE_Z and c != -1:
			return "%s at %4.1f s (%5.1f %5.1f)" % ["entry" if sent_at < 0.0
					else "sent in and theirs", t * DT, duel.puck_pos.x, duel.puck_pos.z]
		if duel.puck_pos.z < -GameRules.BLUE_LINE_Z and sent_at < 0.0:
			sent_at = t * DT
	return "neither"


func test_bot_sweep() -> void:
	var tally: Dictionary[String, int] = {}
	for lane: float in [12.0, 10.5, 9.0, -12.0, -10.5]:
		for speed: float in [5.0, 7.0, 8.5]:
			for spread: float in [2.0, -3.0]:
				var how: String = _run_bots(lane, speed, spread, 10.0)
				gut.p("lane %5.1f at %.1f m/s, middle man %4.1f: %s" % [lane, speed, spread, how])
				var kind: String = how.split(" at ")[0].strip_edges()
				tally[kind] = tally.get(kind, 0) + 1
	gut.p("totals: %s" % str(tally))
	assert_true(true)


func test_sweep() -> void:
	var rows: Array[String] = []
	for lane: float in [12.0, 10.5, 9.0, 6.7, -12.0]:
		for speed: float in [5.0, 7.0, 8.5]:
			rows.append(_run(lane, speed, 9.0, false))
	for row: String in rows:
		gut.p(row)
	assert_true(true)


func test_trace_the_wall_at_seven() -> void:
	gut.p(_run(12.0, 7.0, 9.0, true))
	assert_true(true)


func test_trace_a_bot_up_the_wall() -> void:
	gut.p(_run_bots(12.0, 7.0, -3.0, 10.0, true))
	gut.p(_run_bots(12.0, 8.5, 2.0, 10.0, true))
	assert_true(true)
