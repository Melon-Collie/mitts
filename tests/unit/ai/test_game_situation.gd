extends GutTest

# AIGameSituation (what the score and the clock change about a goal's worth) and
# the two places the bots read it: the carrier's turnover price and its compete
# against the period's horn.

const OPP_NET_Z: float = -GameRules.GOAL_LINE_Z
const TEAM_ID: int = 0


func _carrier_ctx(self_pos: Vector3) -> RoleContext:
	var snap := WorldSnapshot.new()
	var s := SkaterNetworkState.new()
	s.position = self_pos
	s.facing = Vector2(0.0, -1.0)
	snap.skater_states[1] = s
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = 1
	puck.position = self_pos
	snap.puck_state = puck
	var g := GoalieNetworkState.new()
	g.position_z = OPP_NET_Z + 1.3
	snap.goalie_states[1 - TEAM_ID] = g
	var ctx := RoleContext.new()
	ctx.snapshot = snap
	ctx.self_pos = self_pos
	ctx.team_id = TEAM_ID
	ctx.peer_id = 1
	ctx.attacking_goal_pos = Vector3(0.0, 0.0, OPP_NET_Z)
	ctx.defending_goal_pos = Vector3(0.0, 0.0, -OPP_NET_Z)
	ctx.own_goal_dir = 1.0
	ctx.team_id_by_peer = {1: TEAM_ID}
	return ctx


func _intent(ctx: RoleContext) -> int:
	var c := AIRoleCarrier.new()
	c.decide(ctx)
	return c.intended_action


# ─── the model ──────────────────────────────────────────────────────────────

func test_level_or_ahead_a_goal_against_costs_what_a_goal_for_gains() -> void:
	for diff: int in [0, 1, 3]:
		for each_side: float in [0.0, 0.05, 1.0, 5.0]:
			assert_eq(AIGameSituation.concede_weight(diff, each_side), 1.0,
					"diff %d, %.2f goals a side left" % [diff, each_side])


func test_with_no_clock_a_side_behind_plays_it_level() -> void:
	assert_eq(AIGameSituation.concede_weight(-2, INF), 1.0)


func test_behind_the_weight_falls_as_the_game_runs_out() -> void:
	for diff: int in [-1, -2, -4]:
		var last: float = 1.0
		for each_side: float in [8.0, 4.0, 2.0, 1.0, 0.5, 0.2, 0.05]:
			var w: float = AIGameSituation.concede_weight(diff, each_side)
			assert_lt(w, last, "diff %d at %.2f goals a side left" % [diff, each_side])
			last = w
		assert_gt(AIGameSituation.concede_weight(diff, 1.0), 0.0)
		assert_eq(AIGameSituation.concede_weight(diff, 0.0), 0.0,
				"at the horn another goal against changes nothing")


func test_a_goal_down_in_the_last_minute_a_goal_against_hardly_counts() -> void:
	# One goal a side every three minutes: 20 s is a ninth of a goal each.
	assert_lt(AIGameSituation.concede_weight(-1, 20.0 / 180.0), 0.15)
	# With a whole period to play it still counts for most of a goal for.
	assert_gt(AIGameSituation.concede_weight(-1, 240.0 / 180.0), 0.5)


func test_the_matchs_own_scoring_moves_the_rate_off_the_prior() -> void:
	var prior: float = AIGameSituation.PRIOR_GOALS_PER_S
	assert_almost_eq(AIGameSituation.scoring_rate(0, 0.0), prior, 1e-9)
	assert_gt(AIGameSituation.scoring_rate(12, 480.0), prior)
	assert_lt(AIGameSituation.scoring_rate(0, 480.0), prior)


func test_update_reads_each_side_by_its_own_deficit() -> void:
	var read := AIGameSituation.new()
	read.update(1, 3, 30.0, 690.0)
	assert_lt(read.concede_weight_by_team[0], 0.5, "two down with 30 s left")
	assert_eq(read.concede_weight_by_team[1], 1.0, "the side ahead")
	read.update(3, 3, 29.0, 691.0)
	assert_eq(read.concede_weight_by_team[0], 1.0, "level again")
	read.update(3, 4, INF, 720.0)
	assert_eq(read.concede_weight_by_team[0], 1.0, "overtime is read level")


func test_a_possession_pays_out_less_the_nearer_the_horn() -> void:
	assert_eq(AIGameSituation.payout_share(INF), 1.0)
	assert_eq(AIGameSituation.payout_share(0.0), 0.0)
	assert_gt(AIGameSituation.payout_share(60.0), 0.999)
	assert_lt(AIGameSituation.payout_share(1.0), AIGameSituation.payout_share(3.0))


# ─── behind, the carrier's turnover costs less ──────────────────────────────

func test_the_carriers_turnover_is_priced_at_the_concede_weight() -> void:
	var loss := Vector3(-4.0, 0.0, 20.0)
	var level := AIRoleCarrier.new()
	level.decide(_carrier_ctx(Vector3(-8.0, 0.0, -4.0)))
	var behind_ctx: RoleContext = _carrier_ctx(Vector3(-8.0, 0.0, -4.0))
	behind_ctx.concede_weight = 0.25
	var behind := AIRoleCarrier.new()
	behind.decide(behind_ctx)
	var full: float = level._field.turnover_cost(loss, 1.0)
	assert_gt(full, 0.0, "precondition: a loss in front of our net costs")
	assert_almost_eq(behind._field.turnover_cost(loss, 1.0), 0.25 * full, 1e-9)


# ─── the period's horn ──────────────────────────────────────────────────────

# Alone at the top of the circles against a set keeper: a shot under the bar.
func _long_shot_ctx() -> RoleContext:
	return _carrier_ctx(Vector3(0.0, 0.0, OPP_NET_Z + 17.0))


func test_with_time_on_the_clock_a_shot_under_the_bar_is_held() -> void:
	assert_eq(_intent(_long_shot_ctx()), AIRoleCarrier.INTENT_CARRY, "no clock")
	var ctx: RoleContext = _long_shot_ctx()
	ctx.period_left_s = 45.0
	assert_eq(_intent(ctx), AIRoleCarrier.INTENT_CARRY, "45 s left")


func test_with_seconds_left_he_carries_it_closer_first() -> void:
	var ctx: RoleContext = _long_shot_ctx()
	ctx.period_left_s = 4.0
	assert_eq(_intent(ctx), AIRoleCarrier.INTENT_CARRY)


func test_with_a_second_left_he_shoots_it() -> void:
	var ctx: RoleContext = _long_shot_ctx()
	ctx.period_left_s = 1.0
	assert_eq(_intent(ctx), AIRoleCarrier.INTENT_SHOOT)


func test_a_shot_that_cannot_cross_before_the_horn_is_not_taken() -> void:
	var ctx: RoleContext = _long_shot_ctx()
	ctx.period_left_s = 0.2
	assert_eq(_intent(ctx), AIRoleCarrier.INTENT_CARRY)
