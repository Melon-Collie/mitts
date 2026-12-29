extends GutTest

# A feed's catch is kept through the receiver's first play, so the defender on
# the passer is on a receiver a stride away: a feed to a teammate beside the
# carrier is worth nothing, and one to a teammate clear of that defender is
# worth having. Whether he then makes it is the compete's choice against what
# keeping the puck is worth, which is not this read.
# Team 0 attacks -Z.

const GOAL := Vector3(0.0, 0.0, -GameRules.GOAL_LINE_Z)
const HIGH_SLOT := GOAL + Vector3(0.0, 0.0, 11.0)
const MATE_PEER: int = 2
const DEFENDER_AHEAD_M: float = 3.0


# The carrier in the high slot, their man DEFENDER_AHEAD_M in front of him and a
# teammate `beside_m` to his side.
func _decide(beside_m: float) -> AIRoleCarrier:
	var snap := WorldSnapshot.new()
	var bodies: Dictionary = {
		1: HIGH_SLOT,
		MATE_PEER: HIGH_SLOT + Vector3(beside_m, 0.0, 0.0),
		11: HIGH_SLOT + Vector3(0.0, 0.0, -DEFENDER_AHEAD_M),
	}
	var team_map: Dictionary = {}
	for pid: int in bodies:
		var s := SkaterNetworkState.new()
		s.position = bodies[pid]
		s.facing = Vector2(0.0, -1.0) if pid < 10 else Vector2(0.0, 1.0)
		snap.skater_states[pid] = s
		team_map[pid] = 0 if pid < 10 else 1
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = 1
	puck.position = HIGH_SLOT
	snap.puck_state = puck
	var g := GoalieNetworkState.new()
	g.position_x = 0.0
	g.position_z = GOAL.z + 1.2
	snap.goalie_states[1] = g
	var ctx := RoleContext.new()
	ctx.snapshot = snap
	ctx.self_pos = HIGH_SLOT
	ctx.team_id = 0
	ctx.peer_id = 1
	ctx.attacking_goal_pos = GOAL
	ctx.defending_goal_pos = Vector3(0.0, 0.0, GameRules.GOAL_LINE_Z)
	ctx.own_goal_dir = 1.0
	ctx.team_id_by_peer = team_map
	ctx.team_size = 5
	var carrier := AIRoleCarrier.new()
	carrier.decide(ctx)
	carrier.decide(ctx)
	return carrier


func test_a_teammate_a_stride_away_is_not_passed_to() -> void:
	# The ice the defender's stick covers from a standing start in the receiver's
	# first play alone (the flight and the settle give him more), and the spot
	# beside the carrier on its edge.
	var covered_m: float = AIBotMechanics.BLADE_REACH_M + 0.5 \
			* GameRules.DEFAULT_SKATER_THRUST_M_S2 * AICarrierPassSearch.FIRST_PLAY_S ** 2
	var edge_m: float = sqrt(covered_m ** 2 - DEFENDER_AHEAD_M ** 2)
	assert_gt(edge_m, 1.5, "precondition: the edge is the wider of the two spots")
	for beside_m: float in [1.5, edge_m]:
		var carrier: AIRoleCarrier = _decide(beside_m)
		assert_ne(carrier.intended_action, AIRoleCarrier.INTENT_PASS,
				"%.1f m beside him, under the same stick" % beside_m)


func test_a_feed_to_a_teammate_clear_of_the_defender_is_worth_having() -> void:
	var clear: AIRoleCarrier = _decide(6.0)
	assert_gt(clear.debug_pass_score, 0.0)
	assert_eq(clear.debug_pass_peer_id, MATE_PEER)
	assert_almost_eq(clear._pass.debug_completion.w, 1.0, 0.001,
			"his catch is out of the defender's reach")
	assert_gt(clear.debug_pass_score, _decide(1.5).debug_pass_score,
			"and worth more than the one under the stick")
