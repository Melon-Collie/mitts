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


const MAX_TURN: float = deg_to_rad(AIBotMechanics.CARRY_PROTECT_MAX_TURN_DEG)


func test_a_hold_is_the_carry_handle_swung_off_the_presented_line() -> void:
	var presented: Vector3 = AICarrierField.puck_pos_at(CARRIER, NET)
	assert_eq(AICarrierRolledKeep.hold_puck(CARRIER, NET, 0.0), presented)
	var forward := Vector2(presented.x - CARRIER.x, presented.z - CARRIER.z)
	for turn: float in [-MAX_TURN, 0.5 * MAX_TURN]:
		var held: Vector3 = AICarrierRolledKeep.hold_puck(CARRIER, NET, turn) - CARRIER
		assert_almost_eq(forward.angle_to(Vector2(held.x, held.z)), turn, 1e-4)
		assert_almost_eq(held.length(), forward.length(), 1e-4, "at the carry-handle's length")


func test_a_hold_stays_off_the_boards_and_in_front_of_the_goal_line() -> void:
	var at_wall := Vector3(-GameRules.INNER_HALF_WIDTH + 0.3, 0.0, -10.0)
	for turn: float in [-MAX_TURN, MAX_TURN]:
		var held: Vector3 = AICarrierRolledKeep.hold_puck(at_wall, NET, turn)
		assert_gte(AICarrySpace.board_gap_m(held),
				AIBotMechanics.CARRY_BLADE_WALL_MARGIN_M - 1e-4)
	var low := Vector3(-6.0, 0.0, NET.z + 0.6)
	for turn: float in [-MAX_TURN, MAX_TURN]:
		assert_gte(AICarrierRolledKeep.hold_puck(low, NET, turn).z,
				NET.z + AIStationSearch.GOAL_LINE_BUFFER_M - 1e-4)


func test_the_holds_read_swing_no_further_than_the_protect_aim() -> void:
	for share: float in AICarrierRolledKeep.HOLD_SHARES:
		assert_lte(absf(share), 1.0)
