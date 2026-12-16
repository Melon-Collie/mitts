extends GutTest

# The bots' press (SkaterAgentStateMachine.apply_press): a coverer leaned on the
# man screening our goalie drives into him when the press moves him off the
# sightline; a screener with a defender on him digs in; a carrier skating into a
# man who stands him up puts the body into it; a coverer holds the man who
# skates off him, and a held bot engages to get out. Never from a step away,
# against a man who holds it, or on the beginner tier.

const Agent := preload("res://Scripts/ai/skater_agent_state_machine.gd")

const SELF_ID := 1
const MATE_ID := 2
const OPP_ID := 11
const OPP_MATE_ID := 12
var _team_map := {1: 0, 2: 0, 11: 1, 12: 1}
# Team 0 defends +z.
var _goal_z: float = GameRules.GOAL_LINE_Z
const TOUCHING_M: float = 2.0 * GameRules.OFFSIDE_LINE_SLACK

var sm: SkaterAgentStateMachine


func before_each() -> void:
	sm = Agent.new()
	sm.setup(SELF_ID, 0, TeamBrain.new(0, _team_map), _team_map, false)


func _state(pos: Vector3, facing: Vector2) -> SkaterNetworkState:
	var s := SkaterNetworkState.new()
	s.position = pos
	s.facing = facing
	return s


func _goalie(z: float) -> GoalieNetworkState:
	var g := GoalieNetworkState.new()
	g.position_x = 0.0
	g.position_z = z
	return g


# A point shot coming down the middle at our net; OPP screens our goalie a
# little off the line, facing the boards, and we are on his side, touching him.
func _screen_snap() -> WorldSnapshot:
	var s := WorldSnapshot.new()
	s.puck_state = PuckNetworkState.new()
	s.puck_state.position = Vector3(0.0, 0.02, _goal_z - 10.0)
	s.puck_state.carrier_peer_id = OPP_MATE_ID
	s.skater_states[OPP_MATE_ID] = _state(s.puck_state.position, Vector2(0.0, 1.0))
	s.skater_states[OPP_ID] = _state(Vector3(0.2, 0.85, _goal_z - 3.0), Vector2(1.0, 0.0))
	s.skater_states[SELF_ID] = _state(Vector3(0.2 - TOUCHING_M, 0.85, _goal_z - 3.0),
			Vector2(1.0, 0.0))
	s.goalie_states[0] = _goalie(_goal_z - 0.6)
	var cover := RoleDecision.new()
	cover.locked_man_pid = OPP_ID
	sm._cached_role_decision = cover
	return s


func test_a_coverer_leaned_on_a_screen_presses_him_off() -> void:
	var input := InputState.new()
	assert_true(sm.apply_press(input, _screen_snap()))
	assert_true(input.hit_held, "Ctrl: the drive")
	assert_almost_eq(input.move_vector.angle_to(Vector2(1.0, 0.0)), 0.0, 1e-3, "into him")


# A man engaged and set holds a press; the shove that opens a fresh one breaks
# him loose, so the bot presses him only with its drive in hand.
func test_a_set_man_is_pressed_only_with_a_shove_to_open_it() -> void:
	var s: WorldSnapshot = _screen_snap()
	var man: SkaterNetworkState = s.skater_states[OPP_ID]
	man.brake_intent = true
	man.hit_committed = true
	s.skater_states[SELF_ID].check_drive_phase = CheckDriveRules.Phase.SPENT
	var input := InputState.new()
	assert_false(sm.apply_press(input, s), "set, he does not move")
	assert_false(input.hit_held)
	s.skater_states[SELF_ID].check_drive_phase = CheckDriveRules.Phase.IDLE
	assert_true(sm.apply_press(input, s), "shoved first, he does")
	assert_true(input.hit_held)


func test_the_stance_holds_nothing() -> void:
	var s: WorldSnapshot = _screen_snap()
	var man: SkaterNetworkState = s.skater_states[OPP_ID]
	man.brake_intent = true
	man.stance_active = true
	s.skater_states[SELF_ID].check_drive_phase = CheckDriveRules.Phase.SPENT
	assert_true(sm.apply_press(InputState.new(), s), "braking in the stance is not engaged")


func test_no_press_from_a_step_away() -> void:
	var s: WorldSnapshot = _screen_snap()
	s.skater_states[SELF_ID].position.x -= AIPressRead.STEP_IN_M + 0.1
	assert_false(sm.apply_press(InputState.new(), s))


func test_no_press_on_the_beginner_tier() -> void:
	sm._check_aggression = 0.0
	assert_false(sm.apply_press(InputState.new(), _screen_snap()))


# Us in front of their goalie (they defend -z), a defender on our side.
func _screener_snap() -> WorldSnapshot:
	var s := WorldSnapshot.new()
	s.puck_state = PuckNetworkState.new()
	s.puck_state.position = Vector3(0.0, 0.02, -_goal_z + 10.0)
	s.puck_state.carrier_peer_id = MATE_ID
	s.skater_states[MATE_ID] = _state(s.puck_state.position, Vector2(0.0, -1.0))
	s.skater_states[SELF_ID] = _state(Vector3(0.0, 0.85, -_goal_z + 3.0), Vector2(0.0, 1.0))
	s.skater_states[OPP_ID] = _state(Vector3(-TOUCHING_M, 0.85, -_goal_z + 3.0), Vector2(1.0, 0.0))
	s.skater_states[OPP_ID].hit_committed = true
	s.goalie_states[1] = _goalie(-_goal_z + 0.6)
	return s


func test_a_screener_with_an_engaged_defender_on_him_digs_in() -> void:
	var input := InputState.new()
	assert_true(sm.apply_press(input, _screener_snap()))
	assert_true(input.hit_held and input.brake, "engaged, on the stop's edges")
	sm._protects_the_puck = false
	input = InputState.new()
	assert_false(sm.apply_press(input, _screener_snap()), "the beginner tier does not read it")
	assert_false(input.brake)


func test_a_screener_keeps_his_stick_for_a_tip_or_a_man_who_only_stands_there() -> void:
	var tipping := InputState.new()
	tipping.stick_lift_held = true
	assert_false(sm.apply_press(tipping, _screener_snap()), "Ctrl would take the stick off the ice")
	assert_false(tipping.hit_held)
	var s: WorldSnapshot = _screener_snap()
	s.skater_states[OPP_ID].hit_committed = false
	assert_false(sm.apply_press(InputState.new(), s), "nobody is pushing him")


func test_a_screener_on_the_move_does_not_dig_in() -> void:
	var s: WorldSnapshot = _screener_snap()
	s.skater_states[SELF_ID].velocity = Vector3(0.0, 0.0, 4.0)
	var input := InputState.new()
	assert_false(sm.apply_press(input, s), "at speed the brake is a stop, not an anchor")


# We carry up ice (-z is their net) into OPP standing square in front of us,
# touching, and skate straight at him.
func _drive_snap() -> WorldSnapshot:
	var s := WorldSnapshot.new()
	s.puck_state = PuckNetworkState.new()
	s.puck_state.position = Vector3(0.3, 0.02, -10.6)
	s.puck_state.carrier_peer_id = SELF_ID
	s.skater_states[SELF_ID] = _state(Vector3(0.0, 0.85, -10.0), Vector2(0.0, -1.0))
	s.skater_states[OPP_ID] = _state(Vector3(0.0, 0.85, -10.0 - TOUCHING_M), Vector2(0.0, 1.0))
	sm._state = Agent.State.CARRY
	return s


func _skating_at_him() -> InputState:
	var input := InputState.new()
	input.move_vector = Vector2(0.0, -1.0)
	return input


func test_a_carrier_stood_up_puts_his_body_into_it() -> void:
	var input: InputState = _skating_at_him()
	input.stance_held = true
	assert_true(sm.apply_press(input, _drive_snap()))
	assert_true(input.hit_held, "Ctrl, the carrier's brace")
	assert_false(input.stance_held, "the commit wins over the stance")
	assert_eq(input.move_vector, Vector2(0.0, -1.0), "his own skate, untouched")


func test_the_body_moves_the_pair_his_way_harder() -> void:
	var s: WorldSnapshot = _drive_snap()
	var me: SkaterNetworkState = s.skater_states[SELF_ID]
	var man: SkaterNetworkState = s.skater_states[OPP_ID]
	var at_him := Vector2(0.0, -1.0)
	assert_gt(AIPressRead.pair_accel(me, null, SkaterMovementRules.Posture.COMMIT, at_him,
			me.facing, man, null), AIPressRead.pair_accel(me, null,
			SkaterMovementRules.Posture.UPRIGHT, at_him, me.facing, man, null))


func test_a_carrier_skating_past_a_man_beside_him_does_not() -> void:
	var s: WorldSnapshot = _drive_snap()
	s.skater_states[OPP_ID].position = Vector3(-TOUCHING_M, 0.85, -10.0)
	var input: InputState = _skating_at_him()
	assert_false(sm.apply_press(input, s), "a man off his line is not in his way")
	assert_false(input.hit_held)


func test_a_carrier_a_step_off_him_does_not() -> void:
	var s: WorldSnapshot = _drive_snap()
	s.skater_states[OPP_ID].position.z -= AIPressRead.STEP_IN_M + 0.1
	assert_false(sm.apply_press(_skating_at_him(), s))


func test_a_carrier_winding_up_or_on_the_beginner_tier_does_not() -> void:
	var s: WorldSnapshot = _drive_snap()
	sm._state = Agent.State.SHOOT_PRESSED
	assert_false(sm.apply_press(_skating_at_him(), s), "a release has the body")
	s = _drive_snap()
	sm._protects_the_puck = false
	assert_false(sm.apply_press(_skating_at_him(), s), "the beginner tier does not read it")


# Our carrier in their end (they defend -z); our role holds the screen spot on
# his line, OPP stands on it, and we are right behind him, touching.
func _spot_snap() -> WorldSnapshot:
	var s := WorldSnapshot.new()
	s.puck_state = PuckNetworkState.new()
	s.puck_state.position = Vector3(0.0, 0.02, -_goal_z + 10.0)
	s.puck_state.carrier_peer_id = MATE_ID
	s.skater_states[MATE_ID] = _state(s.puck_state.position, Vector2(0.0, -1.0))
	var spot := Vector3(0.0, 0.0, -_goal_z + 3.5)
	s.skater_states[OPP_ID] = _state(Vector3(spot.x, 0.85, spot.z), Vector2(0.0, 1.0))
	s.skater_states[SELF_ID] = _state(Vector3(0.0, 0.85, spot.z + TOUCHING_M), Vector2(0.0, -1.0))
	s.goalie_states[1] = _goalie(-_goal_z + 0.6)
	var hold := RoleDecision.new()
	hold.battle_spot = spot
	sm._cached_role_decision = hold
	return s


func test_a_forward_drives_their_man_off_the_battle_spot() -> void:
	var input := InputState.new()
	assert_true(sm.apply_press(input, _spot_snap()))
	assert_true(input.hit_held, "Ctrl: the drive")
	assert_almost_eq(input.move_vector.angle_to(Vector2(0.0, -1.0)), 0.0, 1e-3, "into him")


func test_no_fight_for_the_spot_against_a_man_set_on_it() -> void:
	var s: WorldSnapshot = _spot_snap()
	var man: SkaterNetworkState = s.skater_states[OPP_ID]
	man.brake_intent = true
	man.hit_committed = true
	s.skater_states[SELF_ID].check_drive_phase = CheckDriveRules.Phase.SPENT
	var input := InputState.new()
	sm.apply_press(input, s)
	assert_false(input.hit_held and not input.brake,
			"set and braced, the press does not move him off it: no drive (a dig-in may hold)")


func test_no_fight_for_a_spot_he_is_not_on() -> void:
	var s: WorldSnapshot = _spot_snap()
	s.skater_states[OPP_ID].position.z += 2.0 * TOUCHING_M
	s.skater_states[SELF_ID].position.z -= 2.0 * TOUCHING_M
	var input := InputState.new()
	sm.apply_press(input, s)
	assert_false(input.hit_held, "we are nearer the spot than he is")


func test_no_fight_for_the_spot_with_the_puck_loose() -> void:
	# Our shot is away: the press would take his stick off the ice the rebound
	# comes to.
	var s: WorldSnapshot = _spot_snap()
	s.puck_state.carrier_peer_id = -1
	s.puck_state.position = Vector3(3.0, 0.02, -_goal_z + 6.0)
	var input := InputState.new()
	sm.apply_press(input, s)
	assert_false(input.hit_held and not input.brake, "no drive into him")


func test_a_man_on_the_spot_out_of_reach_is_skated_into() -> void:
	# He stands on our spot a metre off us: routed to the spot, his body would
	# hold us short of him, so we skate straight into him, no Ctrl until contact.
	var s: WorldSnapshot = _spot_snap()
	s.skater_states[SELF_ID].position.z += 1.0
	var input := InputState.new()
	sm.apply_press(input, s)
	assert_false(input.hit_held, "no Ctrl short of him")
	var to_him := Vector2(0.0, -1.0)
	assert_almost_eq(input.move_vector.angle_to(to_him), 0.0, 1e-3, "into him")


# ── The lean's grip ──────────────────────────────────────────────────────────

# Their puck at the point; OPP, the man we cover, stands in front of our net
# off the puck and we are beside him, touching.
func _cover_snap(man_intent: Vector2) -> WorldSnapshot:
	var s := WorldSnapshot.new()
	s.puck_state = PuckNetworkState.new()
	s.puck_state.position = Vector3(8.0, 0.02, _goal_z - 12.0)
	s.puck_state.carrier_peer_id = OPP_MATE_ID
	s.skater_states[OPP_MATE_ID] = _state(s.puck_state.position, Vector2(0.0, 1.0))
	s.skater_states[OPP_ID] = _state(Vector3(4.0, 0.85, _goal_z - 4.0), Vector2(0.0, -1.0))
	s.skater_states[OPP_ID].move_intent = man_intent
	s.skater_states[SELF_ID] = _state(Vector3(4.0 - TOUCHING_M, 0.85, _goal_z - 4.0),
			Vector2(1.0, 0.0))
	s.goalie_states[0] = _goalie(_goal_z - 0.6)
	var cover := RoleDecision.new()
	cover.locked_man_pid = OPP_ID
	sm._cached_role_decision = cover
	return s


# Off us and toward our net, from where _cover_snap stands the man.
const GOALWARD := Vector2(0.0, 1.0)


func test_a_coverer_holds_the_man_who_skates_off_him_toward_our_net() -> void:
	var input := InputState.new()
	assert_true(sm.apply_press(input, _cover_snap(GOALWARD)))
	assert_true(input.hit_held, "Ctrl: the lean")
	assert_almost_eq(input.move_vector.angle_to(Vector2(1.0, 0.0)), 0.0, 1e-3, "into him")


func test_no_hold_on_a_man_leaving_any_other_way() -> void:
	for outward: Vector2 in [Vector2(0.0, -1.0), Vector2(1.0, 0.0)]:
		var input := InputState.new()
		assert_false(sm.apply_press(input, _cover_snap(outward)), str(outward))
		assert_false(input.hit_held, "the stick stays down and he is followed")


func test_no_hold_on_a_man_who_stays_or_leans_back() -> void:
	assert_false(sm.apply_press(InputState.new(), _cover_snap(Vector2.ZERO)), "he is going nowhere")
	assert_false(sm.apply_press(InputState.new(), _cover_snap(Vector2(-1.0, 0.0))),
			"skating into us is not leaving")


func test_no_hold_on_an_engaged_man_or_with_the_stick_at_work() -> void:
	var s: WorldSnapshot = _cover_snap(GOALWARD)
	s.skater_states[OPP_ID].hit_committed = true
	assert_false(sm.apply_press(InputState.new(), s), "the grip does not hold an engaged man")
	var tying := InputState.new()
	tying.stick_lift_held = true
	assert_false(sm.apply_press(tying, _cover_snap(GOALWARD)), "the tie keeps the stick")
	assert_false(tying.hit_held)


func test_no_hold_with_the_puck_loose_or_ours_or_from_a_step_away() -> void:
	var loose: WorldSnapshot = _cover_snap(GOALWARD)
	loose.puck_state.carrier_peer_id = -1
	assert_false(sm.apply_press(InputState.new(), loose), "a loose puck wants the stick")
	var ours: WorldSnapshot = _cover_snap(GOALWARD)
	ours.puck_state.carrier_peer_id = MATE_ID
	ours.skater_states[MATE_ID] = _state(ours.puck_state.position, Vector2(0.0, -1.0))
	assert_false(sm.apply_press(InputState.new(), ours))
	var off: WorldSnapshot = _cover_snap(GOALWARD)
	off.skater_states[SELF_ID].position.x -= AIPressRead.STEP_IN_M + 0.1
	assert_false(sm.apply_press(InputState.new(), off))


func test_no_hold_on_the_beginner_tier() -> void:
	sm._check_aggression = 0.0
	assert_false(sm.apply_press(InputState.new(), _cover_snap(GOALWARD)))


# We are off the puck in neutral ice, skating across OPP, who leans on us with
# the button down.
func _held_snap() -> WorldSnapshot:
	var s := WorldSnapshot.new()
	s.puck_state = PuckNetworkState.new()
	s.puck_state.position = Vector3(-8.0, 0.02, 2.0)
	s.puck_state.carrier_peer_id = MATE_ID
	s.skater_states[MATE_ID] = _state(s.puck_state.position, Vector2(0.0, -1.0))
	s.skater_states[SELF_ID] = _state(Vector3(0.0, 0.85, 0.0), Vector2(0.0, -1.0))
	s.skater_states[OPP_ID] = _state(Vector3(-TOUCHING_M, 0.85, 0.0), Vector2(1.0, 0.0))
	s.skater_states[OPP_ID].hit_committed = true
	s.skater_states[OPP_ID].move_intent = Vector2(1.0, 0.0)
	sm._cached_role_decision = RoleDecision.new()
	return s


func _skating_off() -> InputState:
	var input := InputState.new()
	input.move_vector = Vector2(0.0, -1.0)
	return input


func test_a_held_bot_engages_to_get_out() -> void:
	var input: InputState = _skating_off()
	assert_true(sm.apply_press(input, _held_snap()))
	assert_true(input.hit_held, "Ctrl: out of the hold")
	assert_almost_eq(input.move_vector.angle_to(Vector2(0.0, -1.0)), 0.0, 1e-3, "still going his way")
	assert_false(input.brake)


func test_a_bot_nobody_holds_keeps_his_stick() -> void:
	var unengaged: WorldSnapshot = _held_snap()
	unengaged.skater_states[OPP_ID].hit_committed = false
	assert_false(sm.apply_press(_skating_off(), unengaged), "a man skating into him grips nothing")
	var idle: WorldSnapshot = _held_snap()
	idle.skater_states[OPP_ID].move_intent = Vector2.ZERO
	assert_false(sm.apply_press(_skating_off(), idle), "nor one who only stands there")
	assert_false(sm.apply_press(InputState.new(), _held_snap()), "going nowhere, he is not held")


func test_a_held_bot_keeps_his_stick_for_a_feed_or_a_tip() -> void:
	var s: WorldSnapshot = _held_snap()
	sm._cached_role_decision.is_one_timer_ready = true
	assert_false(sm.apply_press(_skating_off(), s))
	sm._cached_role_decision.is_one_timer_ready = false
	sm._cached_role_decision.tips_shot = true
	assert_false(sm.apply_press(_skating_off(), s))
	sm._cached_role_decision.tips_shot = false
	sm._protects_the_puck = false
	assert_false(sm.apply_press(_skating_off(), s), "the beginner tier does not read it")
