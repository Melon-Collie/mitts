extends GutTest

# AIHopRead: how long a hopping puck takes to settle, and when a man leaves it
# alone until it does.

const SELF_ID := 1
const OPP_ID := 11
const REACH: float = 1.6
const FAR := Vector3(-12.0, 0.0, 10.0)
const REST: float = GameRules.PUCK_COLLISION_HALF_HEIGHT
var _team_map := {SELF_ID: 0, OPP_ID: 1}


func _snap(puck_pos: Vector3, puck_vel: Vector3, opp_pos: Vector3) -> WorldSnapshot:
	var s := WorldSnapshot.new()
	s.puck_state = PuckNetworkState.new()
	s.puck_state.position = puck_pos
	s.puck_state.velocity = puck_vel
	s.puck_state.carrier_peer_id = -1
	s.real_puck_carrier_peer_id = -1
	s.skater_states[SELF_ID] = SkaterNetworkState.new()
	var opp := SkaterNetworkState.new()
	opp.position = opp_pos
	s.skater_states[OPP_ID] = opp
	return s


func _waits(s: WorldSnapshot) -> bool:
	return AIHopRead.waits(s, SELF_ID, 0, _team_map, {}, REACH)


# A puck rising at the speed that peaks it at `hop`, a metre ahead of him.
func _hopping(hop: float, pace: float = 1.0) -> WorldSnapshot:
	return _snap(Vector3(0.0, REST, -1.0),
			Vector3(pace, sqrt(2.0 * GameRules.GRAVITY_M_S2 * hop), 0.0), FAR)


func test_it_settles_when_the_hosts_puck_does() -> void:
	for vy: float in [1.2, 1.8, 2.5, -1.5]:
		var pos := Vector3(0.0, REST + (0.1 if vy < 0.0 else 0.0), 0.0)
		var vel := Vector3(4.0, vy, 0.0)
		var read: float = AIHopRead.settles_in(pos, vel, 4.0, 1.0)
		assert_gt(read, 0.0)
		var room: float = AIFeedReception.BOBBLE_LOAD - PuckReceptionRules.reception_load(
				Vector3(4.0, 0.0, 0.0), Vector3.ZERO, 0.0, 22.0, 8.0)
		var t: float = 0.0
		while PuckReceptionRules.hop_load(PuckReceptionRules.hop_height(pos, vel),
				AIHopRead.CATCH_CEILING_M) >= room:
			var step: Transform3D = AITrajectory.step_puck_3d(pos, vel, 1.0 / 90.0)
			pos = step.origin
			vel = step.basis.x
			t += 1.0 / 90.0
		assert_almost_eq(read, t, 0.03, "launched at %.1f" % vy)


func test_the_height_is_the_hosts() -> void:
	var pos := Vector3(0.0, REST, 0.0)
	var vel := Vector3(4.0, 2.5, 0.0)
	var at := pos
	var v := vel
	for i: int in range(1, 70):
		var step: Transform3D = AITrajectory.step_puck_3d(at, v, 1.0 / 90.0)
		at = step.origin
		v = step.basis.x
		assert_almost_eq(AIHopRead.height_at(pos, vel, i / 90.0), at.y - REST, 0.03)


func test_a_flat_puck_or_a_low_hop_is_held_now() -> void:
	assert_eq(AIHopRead.settles_in(Vector3(0.0, REST, 0.0), Vector3(5.0, 0.0, 0.0), 5.0, 1.0), 0.0)
	assert_eq(AIHopRead.settles_in(Vector3(0.0, REST, 0.0), Vector3(5.0, 0.6, 0.0), 5.0, 1.0), 0.0)


func test_a_puck_too_hard_to_hold_flat_is_not_waited_on() -> void:
	assert_eq(AIHopRead.settles_in(Vector3(0.0, REST, 0.0), Vector3(27.0, 1.5, 0.0), 27.0, 1.0), 0.0)


func test_he_leaves_a_live_puck_alone_until_it_settles() -> void:
	assert_true(_waits(_hopping(0.08)))
	assert_false(_waits(_hopping(0.0)), "a flat one he takes")


func test_he_knocks_down_one_that_would_take_longer_to_settle() -> void:
	assert_false(_waits(_hopping(0.5)))


func test_he_does_not_wait_on_one_going_by_him() -> void:
	assert_false(_waits(_hopping(0.08, 9.0)))


func test_he_does_not_wait_with_a_stick_on_the_way() -> void:
	var s: WorldSnapshot = _hopping(0.08)
	s.skater_states[OPP_ID].position = Vector3(1.0, 0.0, -2.0)
	assert_false(_waits(s))


func test_the_blade_waits_clear_of_the_puck_on_his_side() -> void:
	var at: Vector3 = AIHopRead.hold_off_point(Vector3.ZERO, Vector3(0.0, 0.1, -1.4))
	assert_gt(at.distance_to(Vector3(0.0, 0.0, -1.4)), PuckController.PICKUP_RADIUS)
	assert_lt(at.z, 0.0)
	assert_almost_eq(AIHopRead.hold_off_point(Vector3.ZERO, Vector3(0.0, 0.0, -0.4)).length(),
			0.0, 0.001, "never behind him")
