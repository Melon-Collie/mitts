extends GutTest

# AICarrierRolledKeep: the keep odds of a rolled move, with the puck presented
# and with it shielded. Team 0 attacks -Z; peer 1 carries, peer 2 defends.

const NET := Vector3(0.0, 0.0, -GameRules.GOAL_LINE_Z)
# A carrier angled off toward the wall by a defender riding goal-side of him.
const CARRIER := Vector3(-6.7, 0.0, -10.8)
const CARRIER_VEL := Vector3(-5.9, 0.0, -2.9)
const RIDER := Vector3(-4.3, 0.0, -13.6)
const RIDER_VEL := Vector3(-5.4, 0.0, -1.7)


func _ctx(protects: bool) -> RoleContext:
	var snap := WorldSnapshot.new()
	var c := SkaterNetworkState.new()
	c.position = CARRIER
	c.velocity = CARRIER_VEL
	c.facing = Vector2(CARRIER_VEL.x, CARRIER_VEL.z).normalized()
	snap.skater_states[1] = c
	var d := SkaterNetworkState.new()
	d.position = RIDER
	d.velocity = RIDER_VEL
	d.facing = Vector2(0.0, 1.0)
	snap.skater_states[2] = d
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = 1
	puck.position = CARRIER
	snap.puck_state = puck
	var ctx := RoleContext.new()
	ctx.snapshot = snap
	ctx.self_pos = CARRIER
	ctx.self_velocity = CARRIER_VEL
	ctx.team_id = 0
	ctx.peer_id = 1
	ctx.attacking_goal_pos = NET
	ctx.defending_goal_pos = -NET
	ctx.own_goal_dir = 1.0
	ctx.team_id_by_peer = {1: 0, 2: 1}
	ctx.protects_the_puck = protects
	return ctx


# The keep odds of every rolled move from the fixture, by AICarryRollout.Move.
func _keeps(protects: bool) -> Array[float]:
	var ctx: RoleContext = _ctx(protects)
	var field := AICarrierField.new()
	field.fill(ctx)
	var roll := AICarryRollout.new()
	roll.roll_all(CARRIER, CARRIER_VEL, Vector2(CARRIER_VEL.x, CARRIER_VEL.z).normalized(),
			Vector2(NET.x - CARRIER.x, NET.z - CARRIER.z), AISkaterCaps.new())
	var keep := AICarrierRolledKeep.new(field)
	var out: Array[float] = []
	for m: int in AICarryRollout.MOVE_COUNT:
		out.append(keep.along(ctx, roll, m, CARRIER, field.opponents))
	return out


func test_a_shield_never_costs_a_move_its_keep_odds() -> void:
	var presented: Array[float] = _keeps(false)
	var protected: Array[float] = _keeps(true)
	for m: int in AICarryRollout.MOVE_COUNT:
		assert_gte(protected[m], presented[m], "move %d" % m)


# Presented, the puck rides on the side the defender is on; shielded, moves
# that lose it there keep it.
func test_a_ridden_carrier_keeps_moves_shielded_that_he_loses_presented() -> void:
	var presented: Array[float] = _keeps(false)
	var protected: Array[float] = _keeps(true)
	var won: int = 0
	for m: int in AICarryRollout.MOVE_COUNT:
		if presented[m] <= 0.0 and protected[m] > 0.0:
			won += 1
	assert_gt(won, 0)


func _shield(body: Vector3, opp: Vector3) -> Vector3:
	var opps: Array[Vector3] = [opp]
	var vels: Array[Vector3] = [Vector3.ZERO]
	return AICarrierRolledKeep.shield_puck(body, NET, opps, vels, 0.0)


func test_the_shield_holds_the_puck_further_from_the_man_than_presented() -> void:
	var held: Vector3 = _shield(CARRIER, RIDER)
	var presented: Vector3 = AICarrierField.puck_pos_at(CARRIER, NET)
	assert_gt(held.distance_to(RIDER), presented.distance_to(RIDER))
	assert_almost_eq(held.distance_to(CARRIER), presented.distance_to(CARRIER), 1e-4,
			"at the carry-handle's length")


func test_the_shield_swings_no_further_than_the_protect_aim() -> void:
	# A man dead ahead asks for the puck straight behind; side-on is all the aim gives.
	var ahead: Vector3 = CARRIER + (NET - CARRIER).normalized() * 2.0
	var held: Vector3 = _shield(CARRIER, ahead) - CARRIER
	var forward: Vector3 = AICarrierField.puck_pos_at(CARRIER, NET) - CARRIER
	var swing: float = absf(Vector2(forward.x, forward.z).angle_to(Vector2(held.x, held.z)))
	assert_almost_eq(swing, deg_to_rad(AIBotMechanics.CARRY_PROTECT_MAX_TURN_DEG), 1e-4)


func test_the_shield_stays_off_the_boards_and_in_front_of_the_goal_line() -> void:
	var at_wall := Vector3(-GameRules.INNER_HALF_WIDTH + 0.3, 0.0, -10.0)
	var held: Vector3 = _shield(at_wall, at_wall + Vector3(2.0, 0.0, 0.0))
	assert_gte(AICarrySpace.board_gap_m(held), AIBotMechanics.CARRY_BLADE_WALL_MARGIN_M - 1e-4)
	var low := Vector3(-6.0, 0.0, NET.z + 0.6)
	held = _shield(low, low + Vector3(0.0, 0.0, 2.5))
	assert_gte(held.z, NET.z + AIStationSearch.GOAL_LINE_BUFFER_M - 1e-4)


func test_with_nobody_to_shield_from_the_puck_is_presented() -> void:
	var none: Array[Vector3] = []
	assert_eq(AICarrierRolledKeep.shield_puck(CARRIER, NET, none, none, 0.0),
			AICarrierField.puck_pos_at(CARRIER, NET))

