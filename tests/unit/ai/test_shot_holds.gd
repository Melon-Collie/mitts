extends GutTest

# AIShotHolds — where a bot holds the puck for a charged release and what each
# hold carries. World XZ offsets off the body; "ahead" is −Z and a right-hander's
# stick side is +X.

const AHEAD := Vector2(0.0, -1.0)
const RIGHT := Vector2(1.0, 0.0)

var _h := AIShotHolds.new()


# The pull's blade time, along the route the cursor walks (every test here faces
# AHEAD): BladeRoute to a hold in front of the body, the swing round to one
# behind, or the blade's travel if that is longer.
func _blade_s(k: int) -> float:
	var travel: float = _h.offset[k].distance_to(_h.origin) / _h.blade_speed
	if _h.offset[k].dot(AHEAD) < 0.0:
		return maxf(absf(_h.origin.angle_to(_h.offset[k])) / _h.arc_rate, travel)
	return BladeRoute.length(_h.origin, _h.offset[k], AHEAD) / _h.blade_speed


# The listed hold in the best-loaded pocket: the first, or the one after the
# puck where it sits.
func _pocket(h: AIShotHolds) -> int:
	for k: int in mini(h.count, 2):
		if h.offset[k].distance_to(h.pocket_offset()) < AIShotHolds.MIN_OFFSET_M:
			return k
	return -1


func test_the_puck_where_the_carry_left_it_is_the_first_hold() -> void:
	# Carried out front, shifted by the stickhandle: the shot from there needs no
	# pull and carries what the load gives there. Every other hold is a pull away.
	var carried := Vector2(0.3, -1.3)
	_h.solve_shot(AHEAD, carried, Vector2.ZERO, AHEAD)
	assert_eq(_h.origin, carried, "the pulls start where the puck is")
	assert_true(_h.sits)
	assert_eq(_h.offset[0], carried)
	assert_eq(_h.pull_s[0], 0.0)
	assert_almost_eq(_h.share[0], _h.share_at(carried, AHEAD, AHEAD), 0.0001)
	assert_gt(_h.count, 1)
	for k: int in range(1, _h.count):
		assert_gt(_h.offset[k].distance_to(carried), 0.1, "hold %d" % k)
		assert_gt(_h.pull_s[k], 0.0, "hold %d costs its pull" % k)


func test_no_facing_to_load_from_lists_no_hold_where_the_puck_sits() -> void:
	_h.solve_shot(AHEAD, Vector2(0.3, -1.3), Vector2.ZERO, Vector2.ZERO)
	assert_false(_h.sits)
	assert_gt(_h.count, 0)
	assert_almost_eq(_h.offset[0], _h.pocket_offset(), Vector2.ONE * 0.0001)


func test_the_pocket_comes_after_the_puck_where_it_sits() -> void:
	_h.solve_shot(AHEAD, AHEAD * 0.9, Vector2.ZERO, AHEAD)
	assert_almost_eq(_h.offset[1], _h.pocket_offset(), Vector2.ONE * 0.0001)
	assert_almost_eq(_h.share[1], _h.pocket_result.power_share, 0.001)


func test_a_puck_already_in_a_hold_is_listed_there_once() -> void:
	# Skating, so the hips stay on the travel and nothing waits for a turn.
	_h.solve_shot(AHEAD, AHEAD * 0.9, AHEAD * 6.0, AHEAD)
	var pocket: Vector2 = _h.offset[_pocket(_h)]
	_h.solve_shot(AHEAD, pocket, AHEAD * 6.0, AHEAD)
	assert_eq(_pocket(_h), 0, "the puck where it sits is the pocket")
	for k: int in range(1, _h.count):
		assert_gt(_h.offset[k].distance_to(pocket), 0.1, "hold %d is another spot" % k)


# #1034: the puck loaded beside a rusher's hip with a backchecker's stick coming
# onto that hip. The shot from where it sits is priced at the keep there, not at
# a snapshot's out in front that it would have to be carried to.
func test_a_puck_s_keep_where_it_sits_is_read_there() -> void:
	var h := AIShotHolds.new()
	var loaded: Vector2 = RIGHT * 0.9
	h.solve_shot(AHEAD, loaded, _RUSH, AHEAD)
	var men: Array[Vector3] = [Vector3(0.9, 0.0, 1.6)]
	var vels: Array[Vector3] = [Vector3(0.0, 0.0, _RUSH.y)]
	h.price_keep(Vector3.ZERO, _RUSH, AHEAD, AIBotMechanics.BOT_WRISTER_LOOKAHEAD_S, men, vels,
			_NO_CAPS)
	assert_eq(h.offset[0], loaded)
	assert_lt(h.keep[0], 0.5, "his stick is on the hip")
	var snap: int = _snap(h)
	assert_gte(snap, 0)
	assert_gt(h.keep[snap], h.keep[0], "out in front the body is between them")


# The listed hold at the carry's presented reach: the snapshot.
func _snap(h: AIShotHolds) -> int:
	for k: int in h.count:
		if absf(h.offset[k].length() - AIBotMechanics.CARRY_BLADE_AIM_FORWARD_M) < 0.001:
			return k
	return -1


func test_the_snapshot_is_out_in_front_on_the_forehand() -> void:
	for left: bool in [false, true]:
		var h := AIShotHolds.new()
		h.is_left_handed = left
		h.solve_shot(AHEAD, RIGHT * 0.9, AHEAD * 6.0, AHEAD)
		var k: int = _snap(h)
		assert_gte(k, 0, "lefty %s: listed" % left)
		assert_almost_eq(h.offset[k].normalized().angle_to(AHEAD),
				AIShotHolds.SNAP_FOREHAND_RAD * (1.0 if left else -1.0), 0.0001,
				"lefty %s: a third of the way round toward the stick side" % left)
		# The stick side: −X for a lefty facing up-ice, +X for a righty.
		assert_true(h.offset[k].x < 0.0 if left else h.offset[k].x > 0.0,
				"lefty %s: on his forehand" % left)


func test_the_snapshot_rides_the_shot_line_not_the_body() -> void:
	# The cursor resting on it turns the body: a spot that turned with the body
	# would walk the carrier round in a circle.
	_h.solve_shot(AHEAD, RIGHT * 0.9, AHEAD * 6.0, AHEAD)
	var before: Vector2 = _h.offset[_snap(_h)]
	_h.solve_shot(AHEAD, RIGHT * 0.9, AHEAD * 6.0, AHEAD.rotated(deg_to_rad(-25.0)))
	var k: int = _snap(_h)
	assert_gte(k, 0)
	assert_almost_eq(_h.offset[k], before, Vector2.ONE * 0.0001)


func test_a_puck_presented_out_front_shoots_in_stride_without_a_pull() -> void:
	# Skating with the puck where the carry presents it, a shot ahead leaves from
	# there at the share its load gives: no pull to a pocket first.
	var presented: Vector2 = _h.snap_dir(AHEAD) * AIBotMechanics.CARRY_BLADE_AIM_FORWARD_M
	_h.solve_shot(AHEAD, presented, AHEAD * 6.0, AHEAD)
	var k: int = _snap(_h)
	assert_gte(k, 0)
	assert_almost_eq(_h.pull_s[k], 0.0, 0.0001)
	assert_gt(_h.share[k], _h.unloaded_share, "the forehand diagonal loads it past the arms")
	assert_lt(_h.share[k], 1.0, "but less than the pocket's full load")


func test_a_forehand_pulled_beside_the_hip_waits_only_for_the_blade() -> void:
	# Standing, the cursor out to the side turns the body side-on, but the
	# forehand there is loaded before it moves: the press needs only the blade.
	_h.solve_shot(AHEAD, AHEAD * 0.9, Vector2.ZERO, AHEAD)
	var best: int = 0
	for k: int in _h.count:
		if _h.share[k] > _h.share[best]:
			best = k
	assert_almost_eq(_h.share[best], 1.0, 0.001)
	assert_almost_eq(_h.pull_s[best], _blade_s(best), 0.0001)


func test_a_pull_waits_for_the_turn_only_when_the_turn_loads_it() -> void:
	for a: float in [0.0, 45.0, 90.0, 135.0, 180.0, -45.0, -90.0, -135.0]:
		var aim: Vector2 = AHEAD.rotated(deg_to_rad(a))
		for v: Vector2 in [Vector2.ZERO, AHEAD * 6.0]:
			_h.solve_shot(aim, AHEAD * 0.9, v, AHEAD)
			for k: int in _h.count:
				assert_gte(_h.pull_s[k], _blade_s(k) - 0.0001)
				if _h.pull_s[k] > _blade_s(k) + 0.0001:
					assert_gt(_h.share[k], _h.share_at(_h.offset[k], aim, AHEAD),
							"aim %.0f°: the turn is only waited for when it buys load" % a)


func test_a_hold_behind_the_body_waits_for_the_swing_round() -> void:
	# Aimed 60° off ahead, one side reach sits behind the body: the cursor swings
	# the puck round to it at arc_rate, slower here than the blade's chord.
	var h := AIShotHolds.new()
	h.arc_rate = 2.0
	h.solve_shot(AHEAD.rotated(deg_to_rad(60.0)), RIGHT * 0.9, Vector2.ZERO, AHEAD)
	var behind: int = -1
	for k: int in h.count:
		# A side reach (the snapshot sits at the carry's reach, not the handling one).
		if h.offset[k].dot(AHEAD) < 0.0 and absf(h.offset[k].length() - h.handle_reach) < 0.001:
			behind = k
	assert_gte(behind, 0)
	var swing: float = absf(h.origin.angle_to(h.offset[behind])) / h.arc_rate
	assert_gt(swing, h.origin.distance_to(h.offset[behind]) / h.blade_speed)
	assert_gte(h.pull_s[behind], swing - 0.0001)


func test_the_swing_rate_defaults_to_the_state_machine_s() -> void:
	assert_eq(AIShotHolds.new().arc_rate, SkaterAgentStateMachine.MOUSE_ARC_RATE_RAD_S)
	assert_eq(RoleContext.new().self_arc_rate, SkaterAgentStateMachine.MOUSE_ARC_RATE_RAD_S)


func test_the_pocket_beside_the_hip_is_not_listed_twice() -> void:
	# Skating a shot ahead, the pocket IS a quarter-turn off the aim.
	_h.solve_shot(AHEAD, AHEAD * 0.9, AHEAD * 6.0, AHEAD)
	for a: int in _h.count:
		for b: int in range(a + 1, _h.count):
			assert_gt(_h.offset[a].distance_to(_h.offset[b]), 0.01, "holds %d and %d" % [a, b])


func _carry_holds() -> AIShotHolds:
	var h := AIShotHolds.new()
	h.facing_cfg = FacingRules.Config.new()
	h.facing_cfg.backhand_edge_rad = deg_to_rad(67.0)
	return h


func test_a_skating_carrier_lists_no_hold_past_its_backhand_stop() -> void:
	# A cursor past the carry's backhand stop pivots the hips onto the other line
	# (FacingRules), so a hold there would be priced on a body that is turning
	# round to skate backward.
	var h: AIShotHolds = _carry_holds()
	var fr := FacingRules.Result.new()
	for deg: int in range(-150, 151, 30):
		var aim: Vector2 = AHEAD.rotated(deg_to_rad(deg))
		h.solve_shot(aim, RIGHT * 0.9, AHEAD * 8.0, AHEAD)
		for k: int in h.count:
			FacingRules.solve(fr, AHEAD, h.offset[k].normalized(), AHEAD * 8.0, false, false,
					h.is_left_handed, h.facing_cfg)
			assert_false(fr.pivoting, "aim %d°, hold %d" % [deg, k])


func test_standing_still_keeps_the_reach_to_either_side() -> void:
	# No line to pivot off: the body turns to the cursor, so both side reaches stay.
	var h: AIShotHolds = _carry_holds()
	h.solve_shot(AHEAD, AHEAD * 0.9, Vector2.ZERO, AHEAD)
	var left_side: bool = false
	var right_side: bool = false
	for k: int in h.count:
		left_side = left_side or h.offset[k].x < -0.5
		right_side = right_side or h.offset[k].x > 0.5
	assert_true(left_side and right_side)


func test_a_pass_the_puck_already_carries_leaves_from_where_it_sits() -> void:
	# Beside the stick hip a feed ahead is loaded: the press finds the share
	# there at once, so that is where the feed is priced from, with no pull.
	_h.solve_pass(AHEAD, RIGHT * 1.3, AHEAD * 6.0, AHEAD, 0.9)
	assert_gte(_h.share_at(RIGHT * 1.3, AHEAD, AHEAD),
			0.9 - AIShotHolds.LOAD_READY_SHARE_SLACK, "the fixture's puck carries the feed")
	assert_eq(_h.pass_from, RIGHT * 1.3)
	assert_eq(_h.pass_pull_s, 0.0)
	assert_almost_eq(_h.pass_share, 0.9, 0.001, "capped at what the feed needs")


func test_a_pass_the_puck_cannot_carry_goes_to_the_pocket() -> void:
	# Straight out on the pass line the load is nothing: pull it to the pocket.
	_h.solve_pass(AHEAD, AHEAD * 0.9, AHEAD * 6.0, AHEAD, 0.9)
	assert_ne(_h.pass_offset, AHEAD * 0.9)
	assert_almost_eq(_h.pass_offset.length(), _h.handle_reach, 0.001)
	assert_eq(_h.pass_from, _h.pass_offset)
	assert_almost_eq(_h.pass_pull_s,
			_h.pull_time(AHEAD * 0.9, _h.pass_offset, AHEAD, AHEAD * 6.0), 0.0001)
	assert_almost_eq(_h.pass_share, 0.9, 0.001, "capped at what the feed needs")


# The press fires once the puck carries the priced share less the slack
# (SkaterAgentStateMachine._load_ready), so a feed is priced from where the
# puck sits exactly when that is already true.
func test_a_pass_is_priced_where_the_press_fires_it() -> void:
	for a: float in [0.0, 45.0, 90.0, 135.0, 180.0, -45.0, -90.0, -135.0]:
		var aim: Vector2 = AHEAD.rotated(deg_to_rad(a))
		for puck: Vector2 in [AHEAD * 0.9, RIGHT * 0.9, RIGHT * 1.3, -RIGHT * 0.9,
				(AHEAD + RIGHT).normalized() * 0.9]:
			for needed: float in [0.0, 0.5, 0.7, 0.9, 1.0]:
				_h.solve_pass(aim, puck, Vector2.ZERO, AHEAD, needed)
				var fires_now: bool = _h.share_at(puck, aim, AHEAD) \
						>= _h.pass_share - AIShotHolds.LOAD_READY_SHARE_SLACK
				var label := "aim %.0f°, puck %s, needs %.1f" % [a, str(puck), needed]
				assert_eq(_h.pass_pull_s == 0.0 and _h.pass_from == puck, fires_now, label)


func test_a_pass_waits_for_the_turn_only_when_the_turn_loads_it() -> void:
	for a: float in [0.0, 45.0, 90.0, 135.0, 180.0, -45.0, -90.0, -135.0]:
		var aim: Vector2 = AHEAD.rotated(deg_to_rad(a))
		_h.solve_pass(aim, AHEAD * 0.9, Vector2.ZERO, AHEAD, 1.0)
		var blade: float = _h.pull_time(AHEAD * 0.9, _h.pass_offset, AHEAD, Vector2.ZERO)
		assert_eq(_h.pass_wait(0.0), 0.0, "aim %.0f°: a feed nothing loads goes at once" % a)
		var full: float = _h.pass_wait(1.0)
		if _h.pass_from == _h.origin:
			continue
		assert_gte(full, blade - 0.0001)
		if full > blade + 0.0001:
			assert_lt(_h.share_at(_h.pass_offset, aim, AHEAD), _h.pass_share,
					"aim %.0f°: the turn is only waited for when it buys load" % a)


func test_a_kept_pass_the_puck_already_carries_is_read_from_where_it_sits() -> void:
	var reads: Array[Vector3] = []
	var lane := func(off: Vector2, pull_s: float) -> float:
		reads.append(Vector3(off.x, pull_s, off.y))
		return 1.0
	_h.solve_pass_kept(AHEAD, RIGHT * 1.3, AHEAD * 6.0, AHEAD, 0.9, Vector3.ZERO,
			AIBotMechanics.BOT_WRISTER_LOOKAHEAD_S, [] as Array[Vector3],
			[] as Array[Vector3], [], lane)
	assert_false(reads.is_empty())
	for r: Vector3 in reads:
		assert_eq(r, Vector3(1.3, 0.0, 0.0), "every lane is read from the puck, unpulled")
	assert_eq(_h.pass_keep_at, RIGHT * 1.3)
	assert_eq(_h.pass_keep_pull, 0.0)
	assert_eq(_h.pass_from, RIGHT * 1.3)
	assert_eq(_h.pass_pull_s, 0.0)


# ── price_keep: the odds the puck is still on the blade at the press ─────────

const _NO_CAPS: Array = []


func _keep_with(man: Vector3, puck_offset: Vector2) -> void:
	_h.solve_shot(AHEAD, puck_offset, Vector2.ZERO, AHEAD)
	var men: Array[Vector3] = [man]
	var vels: Array[Vector3] = [Vector3.ZERO]
	_h.price_keep(Vector3.ZERO, Vector2.ZERO, AHEAD, 0.135, men, vels, _NO_CAPS)


func _hold_toward(x_sign: float) -> int:
	for k: int in _h.count:
		if _h.offset[k].x * x_sign > 0.5:
			return k
	return -1


func test_nobody_near_keeps_every_hold() -> void:
	_h.solve_shot(AHEAD, RIGHT * 0.9, Vector2.ZERO, AHEAD)
	var none: Array[Vector3] = []
	_h.price_keep(Vector3.ZERO, Vector2.ZERO, AHEAD, 0.135, none, none, _NO_CAPS)
	for k: int in _h.count:
		assert_almost_eq(_h.keep[k], 1.0, 0.001)


func test_a_hold_beside_a_trailing_checker_keeps_less_than_the_far_side() -> void:
	_keep_with(Vector3(1.0, 0.0, 2.0), AHEAD * 0.9)
	var near: int = _hold_toward(1.0)
	var far: int = _hold_toward(-1.0)
	assert_gte(near, 0)
	assert_gte(far, 0)
	assert_lt(_h.keep[near], _h.keep[far], "his stick reaches the hold on his side")


# A rusher with a step on a backchecker who trails him on his forehand side at
# the same pace (#888's start): the pocket beside the hip is where the
# checker's momentum carries his stick, the snapshot out in front is not.
const _RUSH := Vector2(0.0, -8.5)
const _PRESENTED := Vector2(0.13, -1.2)


func _keep_on_the_rush(man: Vector3, man_vel: Vector3) -> AIShotHolds:
	var h := AIShotHolds.new()
	h.solve_shot(AHEAD, _PRESENTED, _RUSH, AHEAD)
	var men: Array[Vector3] = [man]
	var vels: Array[Vector3] = [man_vel]
	h.price_keep(Vector3.ZERO, _RUSH, AHEAD, AIBotMechanics.BOT_WRISTER_LOOKAHEAD_S, men, vels,
			_NO_CAPS)
	return h


func test_a_pace_matched_backchecker_reaches_the_pocket_on_his_side_before_the_snapshot() -> void:
	var h: AIShotHolds = _keep_on_the_rush(Vector3(0.8, 0.0, 2.5),
			Vector3(0.0, 0.0, _RUSH.y))
	var snap: int = _snap(h)
	var pocket: int = _pocket(h)
	assert_gte(snap, 0)
	assert_gte(pocket, 0)
	assert_gt(h.offset[pocket].x, 0.5, "the pocket is beside the hip on his side")
	assert_lt(h.keep[pocket], h.keep[snap], "his momentum keeps him level with the hip")


func test_a_backchecker_left_standing_reaches_neither() -> void:
	# The same spot behind, without the pace: the rusher skates out of his reach.
	var h: AIShotHolds = _keep_on_the_rush(Vector3(0.8, 0.0, 2.5), Vector3.ZERO)
	for k: int in h.count:
		assert_almost_eq(h.keep[k], 1.0, 0.001, "hold %d" % k)


func test_the_pocket_keeps_more_with_the_backchecker_on_the_far_side() -> void:
	var vel := Vector3(0.0, 0.0, _RUSH.y)
	var near: AIShotHolds = _keep_on_the_rush(Vector3(0.8, 0.0, 2.5), vel)
	var far: AIShotHolds = _keep_on_the_rush(Vector3(-0.8, 0.0, 2.5), vel)
	assert_gt(far.keep[_pocket(far)], near.keep[_pocket(near)],
			"the forehand pocket sits further off him")


# Fast hands and no charge keep the press inside a man's reaction, so neither
# end of the pull gives him time to close: only the route decides.
func _quick_pull_across(man: Vector3) -> AIShotHolds:
	var h := AIShotHolds.new()
	h.blade_speed = 40.0
	var facing: Vector2 = AHEAD.rotated(-0.2)   # the far side's hold is in front
	h.solve_shot(AHEAD, RIGHT * 0.9, Vector2.ZERO, facing)
	var men: Array[Vector3] = [man]
	var vels: Array[Vector3] = [Vector3.ZERO]
	h.price_keep(Vector3.ZERO, Vector2.ZERO, facing, 0.0, men, vels, _NO_CAPS)
	return h


func _across(h: AIShotHolds) -> int:
	for k: int in h.count:
		if h.offset[k].x < -0.5:
			return k
	return -1


# keep_for of a puck left where it is (no pull), the shared men.
func _keep_where_it_is(h: AIShotHolds, man: Vector3) -> float:
	var men: Array[Vector3] = [man]
	var vels: Array[Vector3] = [Vector3.ZERO]
	return h.keep_for(h.origin, 0.0, Vector3.ZERO, Vector2.ZERO, AHEAD.rotated(-0.2), 0.0,
			men, vels, _NO_CAPS)


func test_a_pull_round_the_front_spares_a_checker_behind() -> void:
	var man := Vector3(0.0, 0.0, 2.0)
	var h: AIShotHolds = _quick_pull_across(man)
	var across: int = _across(h)
	assert_gte(across, 0)
	assert_almost_eq(h.keep[across], _keep_where_it_is(h, man), 0.001,
			"the far side sits as far off him as the near one, and the route stays clear")


func test_a_pull_round_the_front_past_a_checker_ahead_reads_as_the_puck_parked_there() -> void:
	# His stick sweeps its reach faster than the puck crosses it, so the route is
	# worth no more than the puck sitting where it passes him closest: in front
	# of the skates, inside his reach.
	var ahead: float = 2.0
	var man := Vector3(0.0, 0.0, -ahead)
	var h: AIShotHolds = _quick_pull_across(man)
	var across: int = _across(h)
	assert_gte(across, 0)
	var parked: float = AICarrySpace.clearance_to_safety(
			ahead - BladeRoute.CLEAR_M - AICarrySpace.EVADE_STICK_REACH_M)
	assert_gt(_keep_where_it_is(h, man), parked + 0.1, "both ends sit further off him")
	assert_lte(h.keep[across], parked + 0.05)


func test_keep_for_reads_a_hold_as_price_keep_does() -> void:
	_keep_with(Vector3(1.0, 0.0, 2.0), AHEAD * 0.9)
	var men: Array[Vector3] = [Vector3(1.0, 0.0, 2.0)]
	var vels: Array[Vector3] = [Vector3.ZERO]
	for k: int in _h.count:
		assert_almost_eq(_h.keep_for(_h.offset[k], _h.pull_s[k], Vector3.ZERO, Vector2.ZERO,
				AHEAD, 0.135, men, vels, _NO_CAPS), _h.keep[k], 0.0001, "hold %d" % k)

