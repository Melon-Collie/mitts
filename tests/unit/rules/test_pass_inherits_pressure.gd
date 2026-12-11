extends GutTest

# A feed's catch is kept through the receiver's first play, so the defender on
# the passer is on a receiver a stride away: the carrier keeps the puck from a
# teammate beside him and still moves it to one clear of that defender.
# Team 0 attacks -Z.

const GOAL := Vector3(0.0, 0.0, -GameRules.GOAL_LINE_Z)
const HIGH_SLOT := GOAL + Vector3(0.0, 0.0, 11.0)
const MATE_PEER: int = 2


# The carrier in the high slot, their man 3 m in front of him and a
# teammate `beside_m` to his side.
func _decide(beside_m: float) -> AIRoleCarrier:
	var snap := WorldSnapshot.new()
	var bodies: Dictionary = {
		1: HIGH_SLOT,
		MATE_PEER: HIGH_SLOT + Vector3(beside_m, 0.0, 0.0),
		11: HIGH_SLOT + Vector3(0.0, 0.0, -3.0),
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
	for beside_m: float in [1.5, 2.5]:
		var carrier: AIRoleCarrier = _decide(beside_m)
		assert_ne(carrier.intended_action, AIRoleCarrier.INTENT_PASS,
				"%.1f m beside him, under the same stick" % beside_m)


func test_a_teammate_clear_of_the_defender_is() -> void:
	var carrier: AIRoleCarrier = _decide(6.0)
	assert_eq(carrier.intended_action, AIRoleCarrier.INTENT_PASS)
	assert_eq(carrier.pass_target_peer_id, MATE_PEER)
