extends GutTest

# AIHopRead: how long a hopping puck takes to settle, and how high it is
# meanwhile, against the host's own puck step.

const REST: float = GameRules.PUCK_COLLISION_HALF_HEIGHT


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
