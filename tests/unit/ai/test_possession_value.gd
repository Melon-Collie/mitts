extends GutTest

# AIPossessionValue — what the puck at a spot is worth to the side attacking a
# net, in the shot field's odds: the shot or a drive in the zone, the best entry
# outside it, each raced against the defence.

const GOAL := Vector3(0.0, 0.0, -GameRules.GOAL_LINE_Z)

var _none: Array[Vector3] = []


func _read(defenders: Array[Vector3], goal: Vector3 = GOAL) -> AIPossessionValue:
	var v := AIPossessionValue.new()
	var vels: Array[Vector3] = []
	for _d: Vector3 in defenders:
		vels.append(Vector3.ZERO)
	v.fill(goal, defenders, vels, [])
	return v


func test_in_the_zone_it_is_at_least_the_shot() -> void:
	var v: AIPossessionValue = _read(_none)
	for spot: Vector3 in [Vector3(0, 0, -18), Vector3(-6, 0, -20), Vector3(8, 0, -12)]:
		assert_gte(v.at(spot), AIActionScoring.score_shoot_value(spot, GOAL, Vector3.INF, _none)
				- 1e-6, "%s" % spot)


func test_a_defender_on_the_drive_takes_it() -> void:
	# From the corner the shot is nothing: the spot is worth its drive in.
	var corner := Vector3(-10.0, 0.0, -22.0)
	var open: float = _read(_none).at(corner)
	assert_gt(open, 0.0, "an open drive from the corner is worth something")
	var home: Array[Vector3] = [Vector3(-4.5, 0.0, -24.4)]
	assert_lt(_read(home).at(corner), open, "a defender home first takes it away")


func test_closer_to_the_zone_is_worth_more() -> void:
	var v: AIPossessionValue = _read(_none)
	var prev: float = 0.0
	for z: float in [20.0, 10.0, 0.0, -5.0]:
		var here: float = v.at(Vector3(0.0, 0.0, z))
		assert_gt(here, prev, "the middle at z %.0f" % z)
		prev = here


func test_crossing_the_line_never_costs_the_puck_value() -> void:
	# A man just inside the line can still skate to any entry a man just outside
	# it would take, so stepping over the line on any lane never reads lower.
	# Inside it he also has his own drive at the net, which down a wall lane is
	# from a worse angle the deeper he starts: each spot inside is held against
	# the last one outside, not against the spot before it.
	var v: AIPossessionValue = _read(_none)
	for x: float in [0.0, -4.0, -9.0, -12.0]:
		var outside: float = 0.0
		for z: float in [-5.0, -7.0, -7.5]:
			var here: float = v.at(Vector3(x, 0.0, z))
			assert_gte(here, outside - 1e-6, "x %.0f, z %.0f" % [x, z])
			outside = here
		for z: float in [-8.0, -9.0, -10.0]:
			assert_gte(v.at(Vector3(x, 0.0, z)), outside - 1e-6, "x %.0f, z %.0f" % [x, z])


func test_a_body_on_his_stick_costs_him_the_puck_where_the_race_is_his() -> void:
	# Both defenders trail him to every entry, so neither takes the race; only
	# the one in reach of his skate takes the puck off it.
	var spot := Vector3(0.0, 0.0, 4.0)
	var on_him: Array[Vector3] = [Vector3(1.0, 0.0, 5.0)]
	var far_back: Array[Vector3] = [Vector3(1.0, 0.0, 16.0)]
	var open: float = _read(_none).at(spot)
	assert_almost_eq(_read(far_back).at(spot), open, 1e-6,
			"a man he out-skates to every entry costs him nothing")
	assert_lt(_read(on_him).at(spot), open * 0.8, "a body on his stick does")


func test_a_defender_who_gets_to_the_entries_first_shuts_them() -> void:
	var spot := Vector3(0.0, 0.0, 5.0)
	var open: float = _read(_none).at(spot)
	var line: Array[Vector3] = [Vector3(-10.0, 0, -9.0), Vector3(0.0, 0, -9.0), Vector3(10.0, 0, -9.0)]
	assert_lt(_read(line).at(spot), open * 0.5, "a defence standing up at its line")


func test_later_is_worth_less() -> void:
	var v: AIPossessionValue = _read(_none)
	var spot := Vector3(4.0, 0.0, -16.0)
	assert_lt(v.at(spot, 1.0), v.at(spot))


func test_both_ends_read_alike() -> void:
	var d: Array[Vector3] = [Vector3(3.0, 0, -10.0), Vector3(-5.0, 0, -18.0)]
	var mirrored: Array[Vector3] = [Vector3(-3.0, 0, 10.0), Vector3(5.0, 0, 18.0)]
	var ours: AIPossessionValue = _read(d)
	var theirs: AIPossessionValue = _read(mirrored, -GOAL)
	for spot: Vector3 in [Vector3(-8, 0, -20), Vector3(2, 0, 4), Vector3(9, 0, 15)]:
		assert_almost_eq(theirs.at(Vector3(-spot.x, 0.0, -spot.z)), ours.at(spot), 1e-4,
				"%s" % spot)


func test_a_man_skating_at_the_zone_is_worth_more_than_one_skating_away() -> void:
	var v: AIPossessionValue = _read(_none)
	var spot := Vector3(0.0, 0.0, 6.0)
	var standing: float = v.at(spot)
	assert_gt(v.at(spot, 0.0, Vector3(0.0, 0.0, -7.0)), standing, "skating at it")
	assert_lt(v.at(spot, 0.0, Vector3(0.0, 0.0, 7.0)), standing, "skating away")


# The side with the puck reading its own possession: a defender in front of the
# puck backing off toward his net is carried on no further than his stop takes,
# so a later read never shows more ice than that behind him. One behind the
# puck, or closing on it, keeps his momentum.
func test_a_defender_backing_off_ahead_of_the_puck_is_not_carried_on() -> void:
	var puck_z: float = -2.0
	var backing_off := Vector3(1.0, 0.0, -9.0)
	var chasing := Vector3(-3.0, 0.0, 4.0)
	var closing := Vector3(4.0, 0.0, -12.0)
	var defenders: Array[Vector3] = [backing_off, chasing, closing]
	var vels: Array[Vector3] = [Vector3(0.5, 0.0, -6.0), Vector3(0.0, 0.0, -7.0), Vector3(0.0, 0.0, 5.0)]
	var v := AIPossessionValue.new()
	v.fill(GOAL, defenders, vels, [])
	var carried: Vector3 = v._defence_at(2.0)[0]
	assert_almost_eq(carried.z, backing_off.z - 12.0, 0.01, "not this side's puck: carried on as he moves")
	v.read_from_puck(puck_z)
	var stop: float = vels[0].length_squared() / (2.0 * AIArrival.REVERSAL_BRAKE_DECEL_M_S2)
	var was: float = 0.0
	for t: float in [0.25, 0.5, 1.0, 2.0, 3.0]:
		var at: Vector3 = v._defence_at(t)[0]
		var gone: float = at.distance_to(backing_off)
		assert_lte(gone, stop + 1e-4, "%.2f s: no further than his stop takes" % t)
		assert_gte(gone, was - 1e-4, "%.2f s: and never back" % t)
		was = gone
		assert_almost_eq(v._defence_at(t)[1].z, chasing.z - 7.0 * t, 0.01, "%.2f s: behind the puck, he keeps coming" % t)
		assert_almost_eq(v._defence_at(t)[2].z, closing.z + 5.0 * t, 0.01, "%.2f s: closing on it, he keeps coming" % t)
	v.fill(GOAL, defenders, vels, [])
	assert_almost_eq(v._defence_at(2.0)[0].z, backing_off.z - 12.0, 0.01, "filled again: the rule is off until asked for")


func test_a_drive_is_worth_no_less_than_a_shot_it_passes() -> void:
	# He can let it go anywhere on the way in: the drive is never worth less than
	# the shot from a spot it passes, at the odds he keeps it and for the time it
	# takes to get there. Read at each row the shot field is measured at.
	var v: AIPossessionValue = _read(_none)
	for from: Vector3 in [Vector3(0.0, 0.0, -9.0), Vector3(0.0, 0.0, -14.0), Vector3(-7.0, 0.0, -12.0),
			Vector3(9.0, 0.0, -17.0)]:
		var drive: float = v._drive(from, 0.0)
		var end: Vector3 = from + (GOAL - from) * (1.0 - AIPossessionValue.DRIVE_MIN_NET_DIST_M
				/ from.distance_to(GOAL))
		for row_out: float in AIShotOdds.rows_out():
			var f: float = (from.z - GOAL.z - row_out) / (from.z - end.z)
			if f <= 0.0 or f >= 1.0:
				continue
			var passed: Vector3 = from.lerp(end, f)
			assert_gte(drive + 1e-6, v._shot(passed)
					* AIActionScoring.delay_discount(AIArrival.time_to_arrive(from, passed, Vector3.ZERO)),
					"from %s, passing %.1f m out" % [from, row_out])


func test_his_speed_carries_the_drive_in() -> void:
	var v: AIPossessionValue = _read(_none)
	var corner := Vector3(-10.0, 0.0, -22.0)
	# The drive itself: from the corner a skate back out to an entry can be worth
	# more than it, and his speed toward the net is no help to that.
	assert_gt(v._drive(corner, 0.0, Vector3(4.0, 0.0, -1.0)), v._drive(corner, 0.0),
			"already moving toward the net, he gets there sooner")


# Entries are priced only when a read could use them, bounded until then by
# their empty-ice worth. Both halves of that are held here: no defence raises an
# entry above the bound, and a lazy read — a body pushed on it included — reads
# what pricing every entry first reads.
func test_entries_priced_on_demand_read_as_priced_up_front() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var spots: Array[Vector3] = [Vector3(0, 0, 5), Vector3(-9, 0, -3), Vector3(6, 0, -9),
			Vector3(-12, 0, -12), Vector3(3, 0, -18), Vector3(10, 0, 12)]
	for trial: int in 40:
		var defenders: Array[Vector3] = []
		for _k: int in rng.randi_range(0, 5):
			defenders.append(Vector3(rng.randf_range(-12.0, 12.0), 0.0,
					rng.randf_range(-24.0, 20.0)))
		var body := Vector3(rng.randf_range(-10.0, 10.0), 0.0, rng.randf_range(-20.0, 10.0))
		var eager: AIPossessionValue = _read(defenders.duplicate())
		for i: int in eager._entry_spots.size():
			assert_lte(eager._worth(i), eager._open_worth[i] + 1e-6,
					"trial %d: a defence never raises entry %d" % [trial, i])
		# Cleared, or the lazy read takes the eager one's shared entries.
		AIPossessionValue._shared.clear()
		var lazy: AIPossessionValue = _read(defenders.duplicate())
		for spot: Vector3 in spots:
			assert_almost_eq(lazy.at(spot), eager.at(spot), 1e-6,
					"trial %d at %s" % [trial, spot])
		AIPossessionValue._shared.clear()
		lazy = _read(defenders.duplicate())
		lazy.push_defender(body, Vector3.ZERO, null)
		eager.push_defender(body, Vector3.ZERO, null)
		for spot: Vector3 in spots:
			assert_almost_eq(lazy.at(spot), eager.at(spot), 1e-6,
					"trial %d at %s, a body pushed" % [trial, spot])
		lazy.pop_defender()
		eager.pop_defender()


# Reads of the same defence share their entries' worths. Sharing must never
# change an answer: a read that takes them reads what one priced alone does, a
# different defence never takes them, and a read whose slot went to another
# defence prices its own again.
func test_reads_of_one_defence_share_entries_and_no_other_does() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var spots: Array[Vector3] = [Vector3(0, 0, 5), Vector3(-9, 0, -3), Vector3(10, 0, 12)]
	for trial: int in 20:
		var defenders: Array[Vector3] = []
		for _k: int in rng.randi_range(1, 5):
			defenders.append(Vector3(rng.randf_range(-12.0, 12.0), 0.0,
					rng.randf_range(-24.0, 20.0)))
		AIPossessionValue._shared.clear()
		var alone: Array[float] = []
		var fresh: AIPossessionValue = _read(defenders.duplicate())
		for spot: Vector3 in spots:
			alone.append(fresh.at(spot))
		AIPossessionValue._shared.clear()
		var first: AIPossessionValue = _read(defenders.duplicate())
		for i: int in first._entry_spots.size():
			first._worth(i)
		var second: AIPossessionValue = _read(defenders.duplicate())
		for j: int in spots.size():
			assert_almost_eq(second.at(spots[j]), alone[j], 1e-6,
					"trial %d: a shared read at %s" % [trial, spots[j]])
		assert_true(second._slot == first._slot, "trial %d: the same defence shares" % trial)
		var moved: Array[Vector3] = defenders.duplicate()
		moved[0] += Vector3(0.5, 0.0, 0.0)
		var other: AIPossessionValue = _read(moved)
		other._worth(0)
		assert_false(other._slot == first._slot, "trial %d: another defence does not" % trial)
		# Hand every slot to another defence; the first read prices its own again.
		for k: int in AIPossessionValue.SHARED_ENTRY_SLOTS:
			var evict: Array[Vector3] = [Vector3(float(k), 0.0, 30.0)]
			_read(evict)._worth(0)
		var again: AIPossessionValue = _read(defenders.duplicate())
		for j: int in spots.size():
			assert_almost_eq(again.at(spots[j]), alone[j], 1e-6,
					"trial %d: after eviction at %s" % [trial, spots[j]])
		first._entry_worth.fill(-1.0)
		for j: int in spots.size():
			assert_almost_eq(first.at(spots[j]), alone[j], 1e-6,
					"trial %d: a read whose slot was taken, at %s" % [trial, spots[j]])


# ── The defence's read of a man ──────────────────────────────────────────────

const OUR_NET := Vector3(0.0, 0.0, GameRules.GOAL_LINE_Z)    # the defence defends +Z
const OUR_KEEPER := Vector3(0.5, 0.0, GameRules.GOAL_LINE_Z - 0.6)


func _defence(defenders: Array[Vector3], caps: Array) -> AIPossessionValue:
	var v := AIPossessionValue.new()
	var vels: Array[Vector3] = []
	for _d: Vector3 in defenders:
		vels.append(Vector3.ZERO)
	v.fill(OUR_NET, defenders, vels, caps)
	return v


func test_a_feed_is_covered_by_the_defenders_real_build() -> void:
	# 2.0 m off the lane: inside the league blade's closing reach at this feed's
	# pace, but not saturated, so a long and a short stick both move it.
	var carrier := Vector3(0.0, 0.0, 8.0)
	var receiver := Vector3(0.0, 0.0, 22.0)
	var d: Array[Vector3] = [Vector3(2.0, 0.0, 15.0)]
	var league: float = _defence(d, []).threat_of_feed(carrier, receiver, Vector3.ZERO,
			OUR_KEEPER)
	var long_stick := AISkaterCaps.new()
	long_stick.stick_reach = 1.6
	long_stick.max_speed = 12.0
	var short_stick := AISkaterCaps.new()
	short_stick.stick_reach = 1.1
	short_stick.max_speed = 6.0
	assert_lt(_defence(d, [long_stick]).threat_of_feed(carrier, receiver, Vector3.ZERO,
			OUR_KEEPER), league, "a long-stick defender covers more of the feed")
	assert_gt(_defence(d, [short_stick]).threat_of_feed(carrier, receiver, Vector3.ZERO,
			OUR_KEEPER), league, "a short-stick defender concedes more of it")


func test_a_carrier_threatens_at_least_his_shot_and_his_possession() -> void:
	var none: Array[Vector3] = []
	var v: AIPossessionValue = _defence(none, [])
	var slot := Vector3(0.0, 0.0, 18.0)
	assert_gte(v.threat_of_carrier(slot, Vector3.ZERO, OUR_KEEPER), v.at(slot) - 1e-6)
	# His shot is one he carried there: the keeper tracked him (History.CARRIED).
	assert_gte(v.threat_of_carrier(slot, Vector3.ZERO, OUR_KEEPER),
			AIActionScoring.score_shoot_value(slot, OUR_NET, OUR_KEEPER, none, 0.0,
					AIShotOdds.Stance.UPRIGHT, AIBotMechanics.WRISTER_SHOT_SPEED_M_S, [], -1.0, NAN,
					false, AIShotOdds.History.CARRIED) - 1e-6)


func test_a_body_on_the_lane_takes_the_feed() -> void:
	var none: Array[Vector3] = []
	var v: AIPossessionValue = _defence(none, [])
	var carrier := Vector3(-8.0, 0.0, 20.0)
	var receiver := Vector3(3.0, 0.0, 21.0)
	var open: float = v.threat_of_feed(carrier, receiver, Vector3.ZERO, OUR_KEEPER)
	v.push_defender(Vector3(-2.5, 0.0, 20.5), Vector3.ZERO, null)
	var covered: float = v.threat_of_feed(carrier, receiver, Vector3.ZERO, OUR_KEEPER)
	v.pop_defender()
	assert_lt(covered, open * 0.5, "a stick in the lane")
	assert_almost_eq(v.threat_of_feed(carrier, receiver, Vector3.ZERO, OUR_KEEPER), open,
			1e-6, "and off again, the read is as it was")


# ── The continuation (docs/possession-floor-plan.md §2.2) ────────────────────

# A defence that wins every entry race: three men standing on the entries.
func _line() -> Array[Vector3]:
	return [Vector3(-10.0, 0, -9.0), Vector3(0.0, 0, -9.0), Vector3(10.0, 0, -9.0)]


func test_a_won_corner_with_the_defence_home_is_worth_the_floor() -> void:
	# Below their goal line beside the cage: no shot, no drive round it, and the
	# entries are theirs. Nobody near him, so he keeps it: the zone's floor.
	var d: Array[Vector3] = _line()
	d.append(Vector3(-3.0, 0.0, -20.0))
	d.append(Vector3(3.0, 0.0, -20.0))
	var corner := Vector3(-4.0, 0.0, -28.0)
	assert_almost_eq(_read(d).at(corner), AIPossessionFloor.FLOOR_THEIR_GOAL_LINE, 0.002)


func test_behind_our_net_with_the_entries_shut_it_is_worth_less_than_nothing() -> void:
	var v: float = _read(_line()).at(Vector3(0.0, 0.0, 28.5))
	assert_lt(v, 0.0)
	assert_almost_eq(v, AIPossessionFloor.FLOOR_OWN_GOAL_LINE, 0.002)


func test_a_man_on_his_puck_costs_him_the_continuation() -> void:
	var spot := Vector3(-9.0, 0.0, -18.0)
	var c: float = AIPossessionFloor.continuation(spot, GOAL)
	assert_almost_eq(_read(_none).base_at(spot), c, 1e-6, "kept on empty ice")
	var on_him: Array[Vector3] = [spot + Vector3(0.7, 0.0, 0.3), spot + Vector3(-0.5, 0.0, -0.6)]
	assert_lt(_read(on_him).base_at(spot), c * 0.5, "two men on the puck")


func test_a_defender_closing_shows_where_he_will_be() -> void:
	# Read later, a man closing on the spot is on it by then (closing slowly
	# enough to stop there: one charging through it overshoots it).
	var spot := Vector3(-9.0, 0.0, -18.0)
	var d: Array[Vector3] = [spot + Vector3(4.0, 0.0, 0.0)]
	var v := AIPossessionValue.new()
	var vels: Array[Vector3] = [Vector3(-2.5, 0.0, 0.0)]
	v.fill(GOAL, d, vels, [])
	assert_lt(v.base_at(spot, 1.0), v.base_at(spot), "he gets there")


# The other side's read of a puck it wins: a turnover.
func test_a_turnover_deep_in_their_end_costs_nothing_and_in_our_slot_the_most() -> void:
	var ours_on_our_line: Array[Vector3] = [Vector3(-10.0, 0, 9.0), Vector3(0.0, 0, 9.0),
			Vector3(10.0, 0, 9.0)]
	var theirs: AIPossessionValue = _read(ours_on_our_line, -GOAL)
	assert_lte(theirs.at(Vector3(-8.0, 0.0, -24.0)), 0.0, "deep in their own end")
	var their_view: AIPossessionValue = _read(_none, -GOAL)
	assert_gt(their_view.at(Vector3(0.0, 0.0, 20.0)), their_view.at(Vector3(-12.0, 0.0, 18.0)),
			"our slot against our wall")


func test_no_read_falls_below_the_least_value_nor_below_keeping_the_puck() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for trial: int in 40:
		var defenders: Array[Vector3] = []
		for _k: int in rng.randi_range(0, 5):
			defenders.append(Vector3(rng.randf_range(-12.0, 12.0), 0.0,
					rng.randf_range(-28.0, 28.0)))
		var v: AIPossessionValue = _read(defenders, GOAL if trial % 2 == 0 else -GOAL)
		for _s: int in 6:
			var spot := Vector3(rng.randf_range(-12.0, 12.0), 0.0, rng.randf_range(-29.0, 29.0))
			var start_s: float = rng.randf_range(0.0, 2.0)
			var read: float = v.at(spot, start_s)
			assert_gte(read, AIPossessionValue.LEAST_VALUE - 1e-9, "trial %d at %s" % [trial, spot])
			assert_gte(read, v.base_at(spot, start_s) - 1e-9, "trial %d at %s" % [trial, spot])


func test_waiting_never_costs_the_continuation() -> void:
	# The premium of a look goes stale; keeping the puck does not.
	var d: Array[Vector3] = _line()
	d.append(Vector3(-3.0, 0.0, -20.0))
	var v: AIPossessionValue = _read(d)
	var corner := Vector3(-4.0, 0.0, -28.0)
	assert_almost_eq(v.at(corner, 3.0), v.at(corner), 1e-6, "nothing but keeping it is on")
	var slot := Vector3(0.0, 0.0, -20.0)
	var open: AIPossessionValue = _read(_none)
	assert_gte(open.at(slot, 30.0), open.base_at(slot) - 1e-6,
			"a look long gone leaves the continuation")


func test_a_pushed_body_reads_as_one_in_the_defence() -> void:
	# A candidate pushed onto a read is a man on the ice for every part of it, the
	# entries a man in the zone could skate back out to included: a body goal-side
	# of a carrier deep in the zone shuts his way back in as well as his drive.
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for trial: int in 30:
		var defenders: Array[Vector3] = []
		for _k: int in rng.randi_range(0, 3):
			defenders.append(Vector3(rng.randf_range(-12.0, 12.0), 0.0,
					rng.randf_range(-28.0, 28.0)))
		var body := Vector3(rng.randf_range(-12.0, 12.0), 0.0, rng.randf_range(-28.0, 0.0))
		var spot := Vector3(rng.randf_range(-12.0, 12.0), 0.0, rng.randf_range(-28.0, 0.0))
		var pushed: AIPossessionValue = _read(defenders.duplicate())
		var before: float = pushed.at(spot)
		pushed.push_defender(body, Vector3.ZERO, null)
		var with_him: Array[Vector3] = defenders.duplicate()
		with_him.append(body)
		assert_almost_eq(pushed.at(spot), _read(with_him).at(spot), 1e-6,
				"trial %d: %s pushed, the man at %s" % [trial, body, spot])
		pushed.pop_defender()
		assert_almost_eq(pushed.at(spot), before, 1e-6, "trial %d: taken off again" % trial)


func test_a_body_never_raises_a_feeds_possession_and_its_bound_changes_nothing() -> void:
	# The cover search bounds every candidate's feed possession by the one with no
	# candidate on the ice: a defender added never raises it, so the bounded read
	# is the read.
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	for trial: int in 40:
		var defenders: Array[Vector3] = []
		var vels: Array[Vector3] = []
		for _k: int in rng.randi_range(0, 4):
			defenders.append(Vector3(rng.randf_range(-12.0, 12.0), 0.0,
					rng.randf_range(10.0, 28.0)))
			vels.append(Vector3(rng.randf_range(-4.0, 4.0), 0.0, rng.randf_range(-4.0, 4.0)))
		var v := AIPossessionValue.new()
		v.fill(OUR_NET, defenders, vels, [])
		var from := Vector3(rng.randf_range(-10.0, 10.0), 0.0, rng.randf_range(8.0, 20.0))
		var to := Vector3(rng.randf_range(-10.0, 10.0), 0.0, rng.randf_range(12.0, 25.0))
		var to_vel := Vector3(rng.randf_range(-5.0, 5.0), 0.0, rng.randf_range(-5.0, 5.0))
		var bound: float = v.feed_possession(from, to, to_vel)
		for _c: int in 6:
			var body := Vector3(rng.randf_range(-10.0, 10.0), 0.0, rng.randf_range(10.0, 26.0))
			v.push_defender(body, Vector3.ZERO, null)
			assert_lte(v.feed_possession(from, to, to_vel), bound + 1e-12,
					"trial %d: a body at %s raised the possession" % [trial, body])
			assert_eq(v.threat_of_feed(from, to, to_vel, OUR_KEEPER, bound),
					v.threat_of_feed(from, to, to_vel, OUR_KEEPER),
					"trial %d: the bound changed the read" % trial)
			v.pop_defender()


# ── A man up ────────────────────────────────────────────────────────────────

func test_a_man_up_keeps_a_pressured_puck_in_their_zone_for_less() -> void:
	var spot := Vector3(6.0, 0.0, -18.0)
	var on_him: Array[Vector3] = [spot + Vector3(1.2, 0.0, 0.0)]
	var vels: Array[Vector3] = [Vector3.ZERO]
	var even := AIPossessionValue.new()
	even.fill(GOAL, on_him, vels, [])
	var up := AIPossessionValue.new()
	up.fill(GOAL, on_him, vels, [], false, true)
	assert_lt(up.base_at(spot), even.base_at(spot), "a stick on him: the loss costs more")
	assert_lte(up.base_at(spot), up.base_ceiling(spot), "the ceiling still bounds it")


func test_a_man_up_reads_a_free_puck_and_the_ice_outside_their_zone_as_even() -> void:
	var far: Array[Vector3] = [Vector3(-11.0, 0.0, 25.0)]
	var vels: Array[Vector3] = [Vector3.ZERO]
	var even := AIPossessionValue.new()
	even.fill(GOAL, far, vels, [])
	var up := AIPossessionValue.new()
	up.fill(GOAL, far, vels, [], false, true)
	assert_almost_eq(up.base_at(Vector3(6.0, 0.0, -18.0)),
			even.base_at(Vector3(6.0, 0.0, -18.0)), 1e-9, "nobody near: nothing to lose")
	var on_him: Array[Vector3] = [Vector3(1.2, 0.0, 0.0)]
	even.fill(GOAL, on_him, vels, [])
	up.fill(GOAL, on_him, vels, [], false, true)
	assert_almost_eq(up.base_at(Vector3.ZERO), even.base_at(Vector3.ZERO), 1e-9,
			"centre ice")
