extends GutTest

# TwoBoneIK — analytical 2-bone IK for arm rendering. Given shoulder, hand,
# bone lengths, and a pole hint, places the elbow such that both bones are
# the right length and the elbow bends in the pole direction.

const UPPER: float = 0.33
const FOREARM: float = 0.37
const TOTAL: float = UPPER + FOREARM  # 0.70 — matches rom_backhand_reach_max

# ── Straight arm ──────────────────────────────────────────────────────────

func test_fully_extended_arm_places_elbow_on_axis() -> void:
	# Hand at max reach: arm is a straight line, elbow sits at upper_len
	# along the shoulder→hand direction.
	var shoulder := Vector3.ZERO
	var hand := Vector3(TOTAL, 0.0, 0.0)
	var elbow: Vector3 = TwoBoneIK.solve_elbow(
			shoulder, hand, UPPER, FOREARM, Vector3.DOWN)
	assert_almost_eq(elbow.x, UPPER, 0.001, "elbow at upper_len along axis")
	assert_almost_eq(elbow.y, 0.0, 0.001, "no perpendicular offset when fully extended")
	assert_almost_eq(elbow.z, 0.0, 0.001)

# ── Bent arm ──────────────────────────────────────────────────────────────

func test_bent_arm_elbow_offset_in_pole_direction() -> void:
	# Hand closer than max reach along +X. Pole hint is -Y (down), so the
	# elbow should sit below the SH line.
	var shoulder := Vector3.ZERO
	var d: float = 0.5  # between |U−F| = 0.04 and U+F = 0.70
	var hand := Vector3(d, 0.0, 0.0)
	var elbow: Vector3 = TwoBoneIK.solve_elbow(
			shoulder, hand, UPPER, FOREARM, Vector3.DOWN)

	# Analytical expectation.
	var foot_t: float = (UPPER * UPPER - FOREARM * FOREARM + d * d) / (2.0 * d)
	var h: float = sqrt(UPPER * UPPER - foot_t * foot_t)

	assert_almost_eq(elbow.x, foot_t, 0.001, "elbow X matches foot_t along axis")
	assert_almost_eq(elbow.y, -h, 0.001, "elbow Y is -h (pole is -Y)")
	assert_almost_eq(elbow.z, 0.0, 0.001, "no Z offset")

	# Bone-length invariants.
	var shoulder_to_elbow: float = shoulder.distance_to(elbow)
	var elbow_to_hand: float = elbow.distance_to(hand)
	assert_almost_eq(shoulder_to_elbow, UPPER, 0.001, "|shoulder − elbow| = upper_len")
	assert_almost_eq(elbow_to_hand, FOREARM, 0.001, "|elbow − hand| = forearm_len")

# ── Degenerate: hand at shoulder ─────────────────────────────────────────

func test_hand_coincides_with_shoulder_returns_shoulder() -> void:
	# Graceful fallback; no direction is defined.
	var shoulder := Vector3(1.0, 2.0, 3.0)
	var hand: Vector3 = shoulder
	var elbow: Vector3 = TwoBoneIK.solve_elbow(
			shoulder, hand, UPPER, FOREARM, Vector3.DOWN)
	assert_eq(elbow, shoulder, "degenerate case returns shoulder position")

# ── Pole direction controls elbow side ───────────────────────────────────

func test_flipping_pole_flips_elbow() -> void:
	# Same shoulder/hand with pole along +Y vs -Y should produce elbows
	# mirrored across the SH axis.
	var shoulder := Vector3.ZERO
	var hand := Vector3(0.5, 0.0, 0.0)
	var down_elbow: Vector3 = TwoBoneIK.solve_elbow(
			shoulder, hand, UPPER, FOREARM, Vector3.DOWN)
	var up_elbow: Vector3 = TwoBoneIK.solve_elbow(
			shoulder, hand, UPPER, FOREARM, Vector3.UP)
	assert_almost_eq(down_elbow.x, up_elbow.x, 0.001, "X matches (both on the SH axis)")
	assert_almost_eq(down_elbow.y, -up_elbow.y, 0.001, "Y flips with pole")
	assert_almost_eq(down_elbow.z, up_elbow.z, 0.001)

func test_pole_not_perpendicular_to_axis_is_projected() -> void:
	# Pole = (1, -1, 0) has an along-axis component. After projection only
	# the perpendicular part matters → equivalent to passing (0, -1, 0).
	var shoulder := Vector3.ZERO
	var hand := Vector3(0.5, 0.0, 0.0)
	var skewed_elbow: Vector3 = TwoBoneIK.solve_elbow(
			shoulder, hand, UPPER, FOREARM, Vector3(1.0, -1.0, 0.0))
	var clean_elbow: Vector3 = TwoBoneIK.solve_elbow(
			shoulder, hand, UPPER, FOREARM, Vector3.DOWN)
	assert_almost_eq(skewed_elbow.x, clean_elbow.x, 0.001)
	assert_almost_eq(skewed_elbow.y, clean_elbow.y, 0.001)
	assert_almost_eq(skewed_elbow.z, clean_elbow.z, 0.001)

# ── Pole parallel to axis falls back gracefully ──────────────────────────

func test_pole_parallel_to_axis_uses_fallback() -> void:
	# Shoulder→hand along +X, pole also along +X. After projection pole is
	# zero; the solver should substitute a stable fallback so elbow is
	# still defined (not NaN, on a unit sphere slice perpendicular to axis).
	var shoulder := Vector3.ZERO
	var hand := Vector3(0.5, 0.0, 0.0)
	var elbow: Vector3 = TwoBoneIK.solve_elbow(
			shoulder, hand, UPPER, FOREARM, Vector3(1.0, 0.0, 0.0))
	# Expect finite result with expected bone lengths.
	var shoulder_to_elbow: float = shoulder.distance_to(elbow)
	var elbow_to_hand: float = elbow.distance_to(hand)
	assert_almost_eq(shoulder_to_elbow, UPPER, 0.001, "bone length preserved via fallback")
	assert_almost_eq(elbow_to_hand, FOREARM, 0.001)

# ── Unreachable hand clamps gracefully ───────────────────────────────────

func test_hand_beyond_max_reach_does_not_crash() -> void:
	# Hand placed at 1.5 × total reach. Solver should not return NaN; it
	# should produce an elbow on the SH line (arm stretched).
	var shoulder := Vector3.ZERO
	var hand := Vector3(TOTAL * 1.5, 0.0, 0.0)
	var elbow: Vector3 = TwoBoneIK.solve_elbow(
			shoulder, hand, UPPER, FOREARM, Vector3.DOWN)
	# Elbow on the axis (h collapsed to 0 because d_clamped = TOTAL, foot_t = UPPER).
	assert_almost_eq(elbow.y, 0.0, 0.001, "elbow collapses onto SH line at max reach")
	assert_almost_eq(elbow.x, UPPER, 0.001, "elbow at upper_len along axis when stretched")


# ── solve_elbow_hanging ──────────────────────────────────────────────────────

func test_a_hanging_elbow_stays_out_of_the_chest_and_ribs() -> void:
	# Hand out in front and below: a "down" pole puts this elbow behind the shoulder.
	var shoulder := Vector3(-0.23, 1.3, 0.0)
	var hand := Vector3(-0.42, 0.9, -0.5)
	var e: Vector3 = TwoBoneIK.solve_elbow_hanging(shoulder, hand, 0.38, 0.38,
			Vector3.FORWARD, Vector3.LEFT)
	assert_almost_eq(e.distance_to(shoulder), 0.38, 0.001)
	assert_almost_eq(e.distance_to(hand), 0.38, 0.001)
	assert_lte(e.z, shoulder.z + 0.001, "not behind the shoulder (he faces -Z)")
	assert_lte(e.x, shoulder.x + 0.001, "not inside it (outward is -X here)")
	# The pole solve it replaced folds into the chest once the hand is held close,
	# as the ready glove was (0.21 m in front of the shoulder).
	var close := Vector3(-0.42, 0.9, -0.21)
	var pole: Vector3 = TwoBoneIK.solve_elbow(shoulder, close, 0.38, 0.38, Vector3.DOWN)
	assert_gt(pole.z, shoulder.z, "down projects to down-and-behind")
	var hung: Vector3 = TwoBoneIK.solve_elbow_hanging(shoulder, close, 0.38, 0.38,
			Vector3.FORWARD, Vector3.LEFT)
	assert_lte(hung.z, shoulder.z + 0.001, "hanging keeps it out of the chest")


func test_a_hanging_elbow_hangs_as_low_as_it_may() -> void:
	# Hand straight out in front at shoulder height: the elbow drops below.
	var shoulder := Vector3.ZERO
	var e: Vector3 = TwoBoneIK.solve_elbow_hanging(shoulder, Vector3(0.0, 0.0, -0.5),
			0.38, 0.38, Vector3.FORWARD, Vector3.RIGHT)
	assert_lt(e.y, -0.2)


func test_a_hanging_elbow_goes_back_only_beside_the_trunk() -> void:
	# A low hand in front: hanging back is right once the elbow is clear of the
	# trunk's side, and forbidden within it.
	var shoulder := Vector3(0.23, 0.64, 0.0)
	var hand := Vector3(0.40, 0.40, -0.20)
	var free: Vector3 = TwoBoneIK.solve_elbow_hanging(shoulder, hand, 0.38, 0.38,
			Vector3.FORWARD, Vector3.RIGHT, 0.11)
	assert_gt(free.z, shoulder.z, "back past the shoulder")
	assert_gte(free.x - shoulder.x, 0.11 - 0.001, "but out beside the trunk")
	var boxed: Vector3 = TwoBoneIK.solve_elbow_hanging(shoulder, hand, 0.38, 0.38,
			Vector3.FORWARD, Vector3.RIGHT)
	assert_lte(boxed.z, shoulder.z + 0.001, "with no clearance it may never go back")


func test_a_forearm_limit_raises_the_elbow_only_as_far_as_it_needs() -> void:
	# A hand held high in front: hanging lays the forearm near flat, so the limit
	# lifts the elbow until the forearm drops to the hand within it.
	var shoulder := Vector3(0.31, 1.06, 0.0)
	var hand := Vector3(0.30, 0.68, -0.47)
	var limit: float = deg_to_rad(60.0)
	var hung: Vector3 = TwoBoneIK.solve_elbow_hanging(shoulder, hand, 0.38, 0.38,
			Vector3.FORWARD, Vector3.RIGHT, 0.11)
	assert_gt((hand - hung).angle_to(Vector3.DOWN), limit, "hanging, the forearm lies flatter")
	var held: Vector3 = TwoBoneIK.solve_elbow_hanging(shoulder, hand, 0.38, 0.38,
			Vector3.FORWARD, Vector3.RIGHT, 0.11, limit)
	assert_lte((hand - held).angle_to(Vector3.DOWN), limit + 0.001, "the limit holds")
	assert_gt(held.y, hung.y, "by raising the elbow")
	# A low hand whose hanging forearm is already within the limit is untouched.
	var low := Vector3(0.46, 0.65, -0.35)
	var s2 := Vector3(0.23, 1.17, -0.21)
	assert_eq(TwoBoneIK.solve_elbow_hanging(s2, low, 0.38, 0.38, Vector3.FORWARD,
			Vector3.RIGHT, 0.11, limit),
			TwoBoneIK.solve_elbow_hanging(s2, low, 0.38, 0.38, Vector3.FORWARD,
			Vector3.RIGHT, 0.11), "a hanging elbow that already allows it stays put")


# ── reach_root ───────────────────────────────────────────────────────────────

func test_the_girdle_gives_nothing_inside_the_working_length() -> void:
	var root: Vector3 = TwoBoneIK.reach_root(Vector3.ZERO, Vector3(0.5, 0.0, 0.0), 0.68, 0.06)
	assert_eq(root, Vector3.ZERO)


func test_the_girdle_gives_no_more_than_its_slack() -> void:
	var root: Vector3 = TwoBoneIK.reach_root(Vector3.ZERO, Vector3(0.9, 0.0, 0.0), 0.68, 0.06)
	assert_almost_eq(root.x, 0.06, 0.00001)


func test_the_girdle_gives_without_a_corner() -> void:
	# A hand drawn out through the working length and past the slack at a steady
	# speed: the shoulder's speed never steps by more than the knee allows.
	var step: float = 0.001
	var worst: float = 0.0
	var a: float = 0.0
	var b: float = 0.0
	for i: int in 200:
		var c: float = TwoBoneIK.reach_root(Vector3.ZERO,
				Vector3(0.6 + step * float(i), 0.0, 0.0), 0.68, 0.06).x
		if i >= 2:
			worst = maxf(worst, absf(c - 2.0 * b + a))
		a = b
		b = c
	assert_lt(worst, step * step / (2.0 * TwoBoneIK.REACH_KNEE_M) * 1.01,
			"the give's slope turns over the knee, not in one step")
