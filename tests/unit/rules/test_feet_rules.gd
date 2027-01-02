extends GutTest

# FeetRules: the circle under a skater, and what a loose puck leaves it with.

const DT: float = 1.0 / 90.0
const TOP: float = 0.2
const ICE: float = GameRules.PUCK_COLLISION_HALF_HEIGHT
const REACH: float = FeetRules.RADIUS_M + GameRules.PUCK_COLLISION_RADIUS
const BLADE := Vector3(1.0, 0.0, -0.8)


func _share(from: Vector3, to: Vector3, body_vel: Vector3 = Vector3.ZERO) -> float:
	return FeetRules.contact_share(from, to, Vector3.ZERO, body_vel, DT, TOP)


func test_a_shot_that_crosses_him_in_one_tick_still_meets_him() -> void:
	var from := Vector3(-0.5, ICE, 0.0)
	var to := Vector3(0.5, ICE, 0.0)
	var share: float = _share(from, to)
	assert_almost_eq(from.lerp(to, share).x, -REACH, 0.001, "at the near side of the circle")
	assert_almost_eq(FeetRules.contact_normal(from, to, Vector3.ZERO, Vector3.ZERO, DT, share),
			Vector3.LEFT, Vector3.ONE * 0.001, "and comes off that side")


func test_a_puck_wide_or_over_or_leaving_misses() -> void:
	assert_eq(_share(Vector3(-0.5, ICE, 0.32), Vector3(0.5, ICE, 0.32)), -1.0, "wide")
	assert_eq(_share(Vector3(-0.5, 0.25, 0.0), Vector3(0.5, 0.25, 0.0)), -1.0, "over his boots")
	assert_eq(_share(Vector3(-0.35, ICE, 0.0), Vector3(-0.5, ICE, 0.0)), -1.0, "on its way out")


func test_skating_onto_a_still_puck_meets_it() -> void:
	var puck := Vector3(0.25, ICE, 0.0)
	var vel := Vector3(9.0, 0.0, 0.0)
	var share: float = _share(puck, puck, vel)
	assert_gte(share, 0.0)
	assert_almost_eq(FeetRules.contact_normal(puck, puck, Vector3.ZERO, vel, DT, share),
			Vector3.RIGHT, Vector3.ONE * 0.001)


func test_a_slow_puck_is_kicked_at_the_blade_with_his_own_pace() -> void:
	var at := Vector3(-REACH, ICE, 0.0)
	var body := Vector3(0.0, 0.0, -3.0)
	var out: Vector3 = FeetRules.exit_velocity(
			Vector3(5.0, 0.0, -3.0), body, Vector3.LEFT, at, BLADE, true) - body
	assert_almost_eq(out.length(), FeetRules.KICK_PACE_M_S, 0.001)
	assert_gt(out.normalized().dot((BLADE - Vector3(at.x, 0.0, at.z)).normalized()), 0.999)


func test_a_hard_puck_comes_off_him_slower() -> void:
	var out: Vector3 = FeetRules.exit_velocity(Vector3(25.0, 0.0, 0.0), Vector3.ZERO,
			Vector3.LEFT, Vector3(-REACH, ICE, 0.0), BLADE, true)
	assert_lt(out.x, 0.0, "back the way it came")
	assert_lt(out.length(), 25.0 * 0.35)


func test_a_man_without_his_stick_kicks_nothing() -> void:
	var out: Vector3 = FeetRules.exit_velocity(Vector3(5.0, 0.0, 0.0), Vector3.ZERO,
			Vector3.LEFT, Vector3(-REACH, ICE, 0.0), BLADE, false)
	assert_lt(out.x, 0.0)
	assert_almost_eq(out.z, 0.0, 0.001)


func test_the_outcome_never_jumps_with_pace() -> void:
	# A contact read 0.1 m/s apart on two machines leaves almost the same way.
	var last := Vector3.INF
	var pace: float = 4.0
	while pace < 20.0:
		var out: Vector3 = FeetRules.exit_velocity(Vector3(pace, 0.0, 0.0), Vector3.ZERO,
				Vector3.LEFT, Vector3(-REACH, ICE, 0.0), BLADE, true)
		if last != Vector3.INF:
			assert_lt((out - last).length(), 0.25, "at %.1f m/s" % pace)
		last = out
		pace += 0.1
