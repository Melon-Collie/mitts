extends GutTest

# ── Does a team a man down get the puck out, and stay home behind it? ────────
# Four bot killers against five bot attackers set up in the killers' zone (the
# duel harness: real brains, agents and bodies), a killer starting with the
# puck: in his corner with a forechecker a stride off, and alone at the top of
# his zone.
#   THE PUCK GOES OUT — it is past the killers' blue line within a few seconds,
#     and no attacker has had it in the zone first.
#   NOBODY GOES WITH IT — no killer is in the attackers' zone at any tick.
# And a killer with the puck and nobody on him in the neutral zone:
#   HE SKATES IT TO CENTRE AND DUMPS IT IN — the puck leaves his stick past the
#     red line and is next in their zone, his teammates in our half until then.
# The harness skates no goalie and calls no icing.

const Duel := preload("res://tests/unit/ai/duel_harness.gd")
const DT: float = Duel.DT
const NET_Z: float = -GameRules.GOAL_LINE_Z   # the killers (team 1) defend -Z
const SECS: float = 6.0
# The 1-3's high man rides their carrier a stride or two inside their line.
const LINE_SLACK_M: float = 4.0
const ATTACKERS: Array[int] = [1, 2, 3, 4, 5]


func _at(x: float, depth: float) -> Vector3:
	return Vector3(x, 0.0, NET_Z + depth)


# `carrier_at` is the killer who starts with the puck; `seats` the killers'
# lobby seats, his first.
func _kill(carrier_at: Vector3, seats: Array[int]) -> Dictionary:
	var duel := Duel.new()
	duel.team_size = 5
	var attackers: Array[Vector3] = [carrier_at + Vector3(1.5, 0.0, 2.5), _at(-1.5, 3.0),
			_at(-9.0, 8.0), _at(6.0, 17.0), _at(-6.0, 17.0)]
	for i: int in attackers.size():
		duel.add_skater(ATTACKERS[i], 0, attackers[i], BotSkillProfile.hard())
		duel.positions[ATTACKERS[i]] = i
	var spawns: Array[Vector3] = [carrier_at, _at(-2.0, 3.0), _at(1.0, 7.0), _at(2.0, 3.0)]
	for i: int in seats.size():
		duel.add_skater(50 + i, 1, spawns[i], BotSkillProfile.hard())
		duel.positions[50 + i] = seats[i]
	duel.start(50)

	var out_s: float = -1.0
	var theirs_first: bool = false
	var deep_ticks: int = 0
	var deepest_m: float = -INF
	for t: int in int(SECS / DT):
		duel.step()
		if out_s < 0.0:
			if ATTACKERS.has(duel.carrier_id):
				theirs_first = true
			if duel.puck_pos.z > -GameRules.BLUE_LINE_Z:
				out_s = float(t) * DT
		deepest_m = maxf(deepest_m, duel.puck_pos.z)
		for i: int in seats.size():
			if duel.skater_pos(50 + i).z > GameRules.BLUE_LINE_Z + LINE_SLACK_M:
				deep_ticks += 1
				break
	return {"out_s": out_s, "theirs_first": theirs_first, "deep_ticks": deep_ticks,
			"deepest_m": deepest_m}


func _assert_cleared(label: String, r: Dictionary) -> void:
	gut.p("  %s: out at %.1f s, deepest z %.1f, theirs first %s, %d ticks a killer was in their zone"
			% [label, r.out_s, r.deepest_m, r.theirs_first, r.deep_ticks])
	assert_gte(float(r.out_s), 0.0, "%s: the puck leaves our zone" % label)
	assert_false(bool(r.theirs_first), "%s: before they have it" % label)
	assert_eq(int(r.deep_ticks), 0, "%s: no killer follows it into their zone" % label)


func test_a_pressured_killer_in_his_corner_clears_it() -> void:
	_assert_cleared("corner, a defenseman", _kill(_at(9.0, 2.5), [3, 4, 0, 1]))


func test_a_killer_alone_up_high_clears_it() -> void:
	_assert_cleared("high, a forward", _kill(_at(3.0, 14.0), [0, 3, 4, 1]))


func test_a_free_killer_in_the_neutral_zone_skates_to_centre_and_dumps_it_in() -> void:
	var duel := Duel.new()
	duel.team_size = 5
	var attackers: Array[Vector3] = [Vector3(0.0, 0.0, 12.0), Vector3(-7.0, 0.0, 10.0),
			Vector3(7.0, 0.0, 10.0), Vector3(-4.0, 0.0, 18.0), Vector3(4.0, 0.0, 18.0)]
	for i: int in attackers.size():
		duel.add_skater(ATTACKERS[i], 0, attackers[i], BotSkillProfile.hard())
		duel.positions[ATTACKERS[i]] = i
	var spawns: Array[Vector3] = [Vector3(2.0, 0.0, -6.0), Vector3(-5.0, 0.0, -9.0),
			Vector3(5.0, 0.0, -10.0), Vector3(-6.0, 0.0, -5.0)]
	var seats: Array[int] = [0, 3, 4, 1]
	for i: int in seats.size():
		duel.add_skater(50 + i, 1, spawns[i], BotSkillProfile.hard())
		duel.positions[50 + i] = seats[i]
	duel.start(50)

	var released_z: float = NAN
	var deepest_m: float = -INF
	var mates_up_ticks: int = 0
	var stripped: bool = false
	for _t: int in int(SECS / DT):
		duel.step()
		if is_nan(released_z) and duel.carrier_id != 50:
			released_z = duel.puck_pos.z
			stripped = ATTACKERS.has(duel.carrier_id)
		deepest_m = maxf(deepest_m, duel.puck_pos.z)
		if not is_nan(released_z):
			continue
		for i: int in range(1, seats.size()):
			if duel.skater_pos(50 + i).z > 0.0:
				mates_up_ticks += 1
				break
	gut.p("  free in the neutral zone: released at z %.1f, deepest z %.1f, stripped %s, %d ticks a teammate was past centre before then"
			% [released_z, deepest_m, stripped, mates_up_ticks])
	assert_false(stripped, "he is not stripped of it")
	assert_gt(released_z, -LINE_SLACK_M, "he carries it to centre before it leaves his stick")
	assert_gt(deepest_m, GameRules.BLUE_LINE_Z, "and it goes into their zone")
	assert_eq(mates_up_ticks, 0, "his teammates in our half until it does")
