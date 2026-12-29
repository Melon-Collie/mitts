extends GutTest

# PuckCollisionRules.hit_velocity — a loose puck struck by a swung blade.

const PASSIVE_E: float = 0.4
const PASSIVE_RETAIN: float = 0.85
const HIT_E: float = 0.7
const GRIP: float = 0.25
const SWING_MIN: float = 1.5
const SWING_FULL: float = 4.0
const MAX_SPEED: float = 26.0


func _hit(puck: Vector3, swing: Vector3, body: Vector3 = Vector3.ZERO,
		max_speed: float = MAX_SPEED) -> Vector3:
	var closing: Vector3 = puck - swing
	# The shaft's face, squared to the X axis here, turned against the puck.
	var face := Vector3(1.0, 0.0, 0.0)
	if face.dot(closing) > 0.0:
		face = -face
	return PuckCollisionRules.hit_velocity(puck, swing, body, face,
			PASSIVE_E, PASSIVE_RETAIN, HIT_E, GRIP, SWING_MIN, SWING_FULL, max_speed)


func test_a_still_puck_leaves_along_the_swing() -> void:
	var out: Vector3 = _hit(Vector3.ZERO, Vector3(0.0, 0.0, -8.0))
	assert_almost_eq(out.x, 0.0, 0.001)
	assert_almost_eq(out.z, -8.0 * (1.0 + HIT_E), 0.001,
			"the blade's pace plus its rebound off the face")


func test_a_feed_into_the_swing_leaves_harder() -> void:
	var still: float = _hit(Vector3.ZERO, Vector3(0.0, 0.0, -8.0)).length()
	var fed: float = _hit(Vector3(0.0, 0.0, 10.0), Vector3(0.0, 0.0, -8.0)).length()
	assert_gt(fed, still)
	assert_almost_eq(fed, 8.0 + HIT_E * 18.0, 0.001)


func test_a_feed_across_the_swing_keeps_a_grip_of_its_pace() -> void:
	var out: Vector3 = _hit(Vector3(12.0, 0.0, 0.0), Vector3(0.0, 0.0, -8.0))
	assert_almost_eq(out.x, 12.0 * GRIP, 0.001)
	assert_lt(out.z, -8.0, "still driven along the swing")


func test_the_hit_adds_pace_only_up_to_its_ceiling() -> void:
	var out: Vector3 = _hit(Vector3(0.0, 0.0, 14.0), Vector3(0.0, 0.0, -10.0),
			Vector3.ZERO, 20.0)
	assert_almost_eq(out.length(), 20.0, 0.001)


func test_a_puck_faster_than_the_ceiling_keeps_at_most_its_own_pace() -> void:
	var out: Vector3 = _hit(Vector3(30.0, 0.0, 0.0), Vector3(-10.0, 0.0, 0.0),
			Vector3.ZERO, 20.0)
	assert_almost_eq(out.length(), 30.0, 0.001)


func test_a_held_blade_is_a_passive_bounce() -> void:
	var out: Vector3 = _hit(Vector3(10.0, 0.0, 4.0), Vector3.ZERO)
	assert_almost_eq(out.x, -10.0 * PASSIVE_E, 0.001)
	assert_almost_eq(out.z, 4.0 * PASSIVE_RETAIN, 0.001)


func test_skating_a_held_stick_through_a_still_puck_knocks_it_ahead() -> void:
	# The blade moves with the body and the hands are still: no swing, so the
	# shaft's face plays it, in the blade's frame.
	var body := Vector3(8.0, 0.0, 0.0)
	var out: Vector3 = _hit(Vector3.ZERO, body, body)
	assert_almost_eq(out.x, 8.0 * (1.0 + PASSIVE_E), 0.001)


func test_a_swing_the_puck_outruns_does_not_drive_it() -> void:
	# Swung the puck's way, slower than the puck: the face never meets it.
	var out: Vector3 = _hit(Vector3(0.0, 0.0, -12.0), Vector3(0.0, 0.0, -6.0))
	assert_lte(out.length(), 12.0, "no pace added")


func test_the_drive_comes_on_smoothly_with_the_swing() -> void:
	assert_eq(PuckCollisionRules.hit_drive(SWING_MIN, SWING_MIN, SWING_FULL), 0.0)
	assert_eq(PuckCollisionRules.hit_drive(SWING_FULL, SWING_MIN, SWING_FULL), 1.0)
	var mid: float = PuckCollisionRules.hit_drive(
			(SWING_MIN + SWING_FULL) * 0.5, SWING_MIN, SWING_FULL)
	assert_almost_eq(mid, 0.5, 0.001)
	var prev: float = -1.0
	for i: int in 12:
		var speed: float = float(i)
		var pace: float = _hit(Vector3.ZERO, Vector3(0.0, 0.0, -speed)).length()
		assert_gte(pace, prev, "a harder swing never hits softer")
		prev = pace
