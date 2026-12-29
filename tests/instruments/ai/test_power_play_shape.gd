extends GutTest

# ── How well does a team a man up hold the 1-3-1? ────────────────────────────
# Five bots in the attacking zone a few strides off their posts, a defenseman
# carrying up top, against four bot killers in their wedge and one. Real brains,
# agents and bodies (the duel harness), read every tick the attackers are in
# OZONE: per post, the share of those ticks it is held, the share its holder is
# nearer it than any other post, and his mean x.
# A possession here lasts a few seconds and the harness skates no real goalie,
# so this prints a table for a person and asserts nothing; the election and the
# roles are held by test_power_play_slots.gd and test_role_power_play.gd.

const Duel := preload("res://tests/unit/ai/duel_harness.gd")
const DT: float = Duel.DT
const NET_Z: float = -GameRules.GOAL_LINE_Z   # the killers (team 1) defend -Z
const OUR_NET_Z: float = GameRules.GOAL_LINE_Z
const SECS: float = 14.0
const S := AIRoleSlots.Slot
const POSTS: Array[int] = [S.PP_POINT, S.PP_FLANK_L, S.PP_FLANK_R, S.PP_BUMPER, S.NET_FRONT]


func _at(x: float, depth: float) -> Vector3:
	return Vector3(x, 0.0, NET_Z + depth)


func _nearest_post(pos: Vector3) -> int:
	var best: int = -1
	var best_d: float = INF
	for slot: int in POSTS:
		var d: float = pos.distance_to(AIPowerPlayShape.post(slot, OUR_NET_Z))
		if d < best_d:
			best_d = d
			best = slot
	return best


func _power_play() -> Dictionary:
	var duel := Duel.new()
	duel.team_size = 5
	# The attackers a few strides off the shape, a defenseman carrying up top.
	var spawns: Array[Vector3] = [_at(2.0, 10.0), _at(-5.0, 12.0), _at(-2.0, 5.0),
			_at(0.0, 16.5), _at(5.0, 13.0)]
	for i: int in 5:
		duel.add_skater(1 + i, 0, spawns[i], BotSkillProfile.hard())
		duel.positions[1 + i] = i
	var killers: Array[Vector3] = [_at(-2.0, 3.0), _at(2.0, 3.0), _at(0.0, 7.0), _at(4.0, 11.0)]
	var seats: Array[int] = [3, 4, 0, 1]
	for i: int in 4:
		duel.add_skater(50 + i, 1, killers[i], BotSkillProfile.hard())
		duel.positions[50 + i] = seats[i]
	duel.start(4)

	var brain: TeamBrain = duel.brains[0]
	var ticks: int = 0
	var slot_ticks: Dictionary = {}
	var home_ticks: Dictionary = {}
	var x_sum: Dictionary = {}
	for _t: int in int(SECS / DT):
		duel.step()
		if brain.state != AIPossessionState.State.OZONE:
			continue
		ticks += 1
		for pid: int in brain.slot_assignments:
			var slot: int = brain.slot_assignments[pid]
			if not POSTS.has(slot):
				continue
			var pos: Vector3 = duel.skater_pos(pid)
			slot_ticks[slot] = int(slot_ticks.get(slot, 0)) + 1
			x_sum[slot] = float(x_sum.get(slot, 0.0)) + pos.x
			if _nearest_post(pos) == slot:
				home_ticks[slot] = int(home_ticks.get(slot, 0)) + 1
	var r: Dictionary = {"ticks": ticks, "home": {}, "x": {}, "held": {}}
	for slot: int in slot_ticks:
		r.held[slot] = float(slot_ticks[slot]) / float(maxi(ticks, 1))
		r.home[slot] = float(home_ticks.get(slot, 0)) / float(slot_ticks[slot])
		r.x[slot] = float(x_sum[slot]) / float(slot_ticks[slot])
	return r


func test_power_play_shape() -> void:
	var r: Dictionary = _power_play()
	gut.p("  %d O-zone ticks a man up" % r.ticks)
	for slot: int in r.home:
		gut.p("    %-12s held %3.0f%% of them   on his post %3.0f%%   mean x %+.1f" % [
				S.keys()[slot], 100.0 * float(r.held[slot]), 100.0 * float(r.home[slot]),
				float(r.x[slot])])
	assert_true(true)
