extends GutTest

# AIStandUpRead — a defender meets a carrier about to skate into him with Ctrl
# held, when the contact is a beat away and, committed, it rocks him.

const CFG_REF: float = 1.35
const TRANSFER: float = 0.65


# The carrier skating +x at `speed` into a set defender `gap` metres of ice away
# (body edge to body edge).
func _meets(speed: float, gap: float, me_vel: Vector3 = Vector3.ZERO) -> bool:
	var man_pos := Vector3.ZERO
	var me_pos := Vector3(gap + AIPinThreatRead.TOUCHING_M, 0.0, 0.0)
	return AIStandUpRead.meets(me_pos, me_vel, 1.0, man_pos, Vector3(speed, 0.0, 0.0), 1.0,
			TRANSFER, CFG_REF)


func test_he_meets_a_carrier_a_beat_from_contact() -> void:
	assert_true(_meets(8.0, 8.0 * AIStandUpRead.MEET_S * 0.5))


func test_not_while_the_carrier_can_still_turn_away() -> void:
	assert_false(_meets(8.0, 8.0 * AIStandUpRead.MEET_S * 2.0))


func test_not_for_a_contact_that_would_not_rock_him() -> void:
	# The slowest carrier a timed check rocks, scanned on the resolver's own kick
	# and the drive's.
	var rocks_from: float = 0.0
	while SkaterCollisionRules.victim_kick(rocks_from, 1.0, 1.0, TRANSFER) \
			+ CheckDriveRules.kick_dv(
					GameRules.DEFAULT_SKATER_THRUST_M_S2, 1.0, 1.0) < CFG_REF:
		rocks_from += 0.01
	assert_false(_meets(0.9 * rocks_from, 0.01))
	assert_true(_meets(1.1 * rocks_from, 0.01))


func test_not_for_a_carrier_skating_away() -> void:
	assert_false(_meets(-8.0, 0.1))


func test_a_defender_backing_off_slower_than_him_still_meets_him() -> void:
	assert_true(_meets(9.0, 0.2, Vector3(4.0, 0.0, 0.0)), "closing at 5 m/s")


# ── What the shoulder costs the defender ─────────────────────────────────────

# The defender a body's width in front of a carrier skating +x at `speed`,
# facing `facing`.
func _rocks_me(speed: float, me_vel: Vector3, facing: Vector2 = Vector2(-1.0, 0.0)) -> float:
	return AIStandUpRead.rocks_me(Vector3(1.0, 0.0, 0.0), me_vel, facing, 1.0,
			Vector3.ZERO, Vector3(speed, 0.0, 0.0), 1.0, TRANSFER)


func test_a_set_defender_is_not_rocked_by_the_carrier_he_meets() -> void:
	assert_eq(_rocks_me(GameRules.DEFAULT_SKATER_MAX_SPEED_M_S, Vector3.ZERO), 0.0)


func test_a_defender_skating_into_him_at_speed_is_rocked_too() -> void:
	var wild: float = BodyBalanceRules.Config.new().checker_wild_speed
	assert_gt(_rocks_me(7.0, Vector3(-wild, 0.0, 0.0)), 0.0)
	assert_gte(_rocks_me(7.0, Vector3(-wild, 0.0, 0.0)), _rocks_me(7.0, Vector3(-5.0, 0.0, 0.0)),
			"the faster he skates in, the more of it is his")


func test_a_carrier_met_side_on_rocks_a_defender_it_would_not_square() -> void:
	# The same contact, taken square and taken across his facing: only the part
	# against the way he faces is his to lean into.
	assert_eq(_rocks_me(9.0, Vector3.ZERO), 0.0)
	assert_gt(_rocks_me(9.0, Vector3.ZERO, Vector2(0.0, 1.0)), 0.0)
