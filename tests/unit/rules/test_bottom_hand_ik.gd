extends GutTest

# BottomHandIK — the angle-based release, and where on the shaft the hand holds.
#
# Within release_angle_max        → on the stick (weight 0).
# release_angle_max → +band       → smoothstep toward the free hand's rest.
# Beyond release_angle_max + band → at rest (weight 1, one-handed look).

const RELEASE_DEG: float = 67.0
const BAND_DEG: float = 15.0


func _weight(backhand_angle_deg: float) -> float:
	var cfg := BottomHandIK.Config.new()
	cfg.backhand_angle = deg_to_rad(backhand_angle_deg)
	cfg.release_angle_max = deg_to_rad(RELEASE_DEG)
	cfg.release_angle_band = deg_to_rad(BAND_DEG)
	return BottomHandIK.release_weight(cfg)


# ── The release ───────────────────────────────────────────────────────────────

func test_inside_the_release_angle_the_hand_stays_on_the_stick() -> void:
	for deg: float in [-90.0, 0.0, 45.0, RELEASE_DEG]:
		assert_almost_eq(_weight(deg), 0.0, 1e-6, "%.0f deg: on the stick" % deg)


func test_past_the_band_the_hand_is_at_rest() -> void:
	for deg: float in [RELEASE_DEG + BAND_DEG, 120.0]:
		assert_almost_eq(_weight(deg), 1.0, 1e-6, "%.0f deg: at rest" % deg)


func test_inside_the_band_the_hand_is_part_way_off() -> void:
	var mid: float = _weight(RELEASE_DEG + BAND_DEG * 0.5)
	assert_gt(mid, 0.001, "mid band: off the stick some way")
	assert_lt(mid, 0.999, "mid band: not yet at rest")


func test_the_release_never_turns_back() -> void:
	var last: float = 0.0
	for i: int in 121:
		var w: float = _weight(float(i))
		assert_true(w >= last - 1e-6, "%d deg: monotone" % i)
		last = w


# ── Where on the shaft it can hold ────────────────────────────────────────────

# A shaft running straight down from a top hand level with the shoulder and 0.6 m
# out: the arm reaches 0.6 m of it and no further.
const _SHAFT_TOP := Vector3(0.0, 0.0, -0.6)
const _SHAFT_BLADE := Vector3(0.0, -1.2, -0.6)


func test_the_grip_slides_up_to_where_the_arm_reaches() -> void:
	var held: Vector2 = BottomHandIK.reachable_grip(Vector3.ZERO, _SHAFT_TOP, _SHAFT_BLADE,
			0.5, 0.75)
	assert_almost_eq(held.x, 0.375, 0.001, "0.45 m down the shaft is 0.75 m from the shoulder")
	assert_eq(held.y, 0.0, "and it still holds")


func test_the_grip_never_comes_up_into_the_top_glove() -> void:
	var held: Vector2 = BottomHandIK.reachable_grip(Vector3.ZERO, _SHAFT_TOP, _SHAFT_BLADE,
			0.0, 0.75, 0.14)
	assert_almost_eq(held.x * 1.2, 0.14, 0.001, "a grip wanted at the top hand stops a glove below it")
	assert_eq(held.y, 0.0, "which the arm reaches")


func test_an_arm_that_cannot_reach_past_the_top_glove_lets_go() -> void:
	var held: Vector2 = BottomHandIK.reachable_grip(Vector3.ZERO, _SHAFT_TOP, _SHAFT_BLADE,
			0.25, 0.61, 0.14)
	assert_almost_eq(held.x * 1.2, 0.14, 0.001, "the nearest it may hold is a glove down")
	assert_almost_eq(held.y, Vector2(0.6, 0.14).length() - 0.61, 0.001,
			"and it is that far past the arm's reach")
	var bare: Vector2 = BottomHandIK.reachable_grip(Vector3.ZERO, _SHAFT_TOP, _SHAFT_BLADE,
			0.25, 0.61)
	assert_eq(bare.y, 0.0, "without the glove's room it would hold on top of the other hand")


# ── The drawn grip eases into the limit ───────────────────────────────────────

const _BAND: float = 0.08


func _soft(grip: float, reach: float) -> float:
	return BottomHandIK.soft_reachable_grip(Vector3.ZERO, _SHAFT_TOP, _SHAFT_BLADE,
			grip, reach, 0.14, _BAND).x


func test_well_inside_reach_the_drawn_grip_is_the_preferred_one() -> void:
	assert_almost_eq(_soft(0.25, 1.2), 0.25, 1e-5)


func test_the_drawn_grip_never_reaches_past_the_arm() -> void:
	for k: int in 40:
		var reach: float = 0.62 + 0.01 * k
		var hard: float = BottomHandIK.reachable_grip(Vector3.ZERO, _SHAFT_TOP, _SHAFT_BLADE,
				0.5, reach, 0.14).x
		assert_lte(_soft(0.5, reach), hard + 1e-6, "reach %.2f" % reach)


# As the arm's reach closes on the preferred grip the hard limit turns a
# corner; the drawn grip's slope changes no faster through it than either side.
func test_the_drawn_grip_turns_no_corner_where_the_limit_begins() -> void:
	var step: float = 0.002
	var worst_turn: float = 0.0
	var prev_slope: float = NAN
	var reach: float = 0.75
	while reach < 0.95:
		var slope: float = (_soft(0.5, reach + step) - _soft(0.5, reach)) / step
		if not is_nan(prev_slope):
			worst_turn = maxf(worst_turn, absf(slope - prev_slope))
		prev_slope = slope
		reach += step
	# The hard grip reaches 0.5 at a reach of √0.72 ≈ 0.849 and goes flat: its
	# turn there is the whole of its slope just below.
	var hard_turn: float = absf((BottomHandIK.reachable_grip(Vector3.ZERO, _SHAFT_TOP,
			_SHAFT_BLADE, 0.5, 0.846, 0.14).x - BottomHandIK.reachable_grip(Vector3.ZERO,
			_SHAFT_TOP, _SHAFT_BLADE, 0.5, 0.844, 0.14).x) / step)
	assert_gt(hard_turn, 1.0, "the hard grip does turn a corner there")
	assert_lt(worst_turn, 0.25 * hard_turn, "the slope eases where the hard grip snaps")


# ── A posed stick brought to both hands ─────────────────────────────────────────

const REACH_M: float = 0.67
const SPACING_M: float = 0.12
const IN_BAND_M: float = 0.06
const SHOULDER := Vector3(-0.2, 1.3, 0.0)


# The top hand `ahead` metres in front of the shoulder line and the blade a
# stick's span on from it.
func _stick_ahead(ahead: float) -> Array[Vector3]:
	return [Vector3(0.2, 1.0, -ahead), Vector3(0.2, 0.1, -ahead - 1.0)]


func _come_in(ahead: float) -> Vector3:
	var stick: Array[Vector3] = _stick_ahead(ahead)
	return BottomHandIK.drawn_in(SHOULDER, stick[0], stick[1], REACH_M, SPACING_M, IN_BAND_M)


func test_a_stick_the_hand_can_hold_stays_where_it_was_posed() -> void:
	assert_eq(_come_in(0.0), Vector3.ZERO, "well inside the arm's reach")


func test_a_stick_carried_out_of_reach_comes_back_into_it() -> void:
	for ahead: float in [0.7, 0.9, 1.2]:
		var stick: Array[Vector3] = _stick_ahead(ahead)
		var come: Vector3 = _come_in(ahead)
		assert_almost_eq(come.y, 0.0, 1e-6, "it comes in across the ice, at the height posed")
		var held: Vector2 = BottomHandIK.reachable_grip(SHOULDER, stick[0] + come,
				stick[1] + come, 0.25, REACH_M, SPACING_M)
		assert_almost_eq(held.y, 0.0, 1e-5, "%.1f m ahead: the hand holds it" % ahead)


func test_the_stick_comes_in_with_no_step() -> void:
	var last: float = 0.0
	var last_step: float = 0.0
	for i: int in range(1, 200):
		var come: float = _come_in(i * 0.005).length()
		assert_gte(come, last - 1e-6, "further out never comes in less")
		assert_lt(absf((come - last) - last_step), 0.002, "nor does its rate jump (step %d)" % i)
		last_step = come - last
		last = come



# ── The grip a wrist can hold ─────────────────────────────────────────────────

const UPPER_M: float = 0.33
const FOREARM_M: float = 0.33
const OPEN_MIN: float = PI * 0.25
const WRIST_SPACING_M: float = 0.12
# Down and ahead of the shoulder, as a stick's butt points at it on the backhand.
const ALONG := Vector3(0.0, -0.6, -0.8)


# A stick lying on the line through the shoulder, its top hand `near` along it.
func _stick_from_the_shoulder(near: float) -> Array[Vector3]:
	var top: Vector3 = SHOULDER + ALONG * near
	return [top, top + ALONG * 1.3]


func _wrist_grip(stick: Array[Vector3], band: float = 0.0) -> float:
	return BottomHandIK.wrist_grip(SHOULDER, stick[0], stick[1], 0.25, UPPER_M, FOREARM_M,
			OPEN_MIN, WRIST_SPACING_M, band)


func test_a_grip_the_wrist_holds_is_left_where_it_was() -> void:
	var top: Vector3 = SHOULDER + Vector3(0.0, -0.25, -0.3)
	var blade: Vector3 = top + Vector3(0.9, -0.8, 0.0)
	assert_almost_eq(BottomHandIK.wrist_grip(SHOULDER, top, blade, 0.25, UPPER_M, FOREARM_M,
			OPEN_MIN, WRIST_SPACING_M, 0.0), 0.25, 1e-6, "a shaft across the arm")


func test_a_shaft_pointed_at_the_shoulder_draws_the_grip_up_it() -> void:
	var stick: Array[Vector3] = _stick_from_the_shoulder(0.25)
	var grip: float = _wrist_grip(stick)
	assert_lt(grip, 0.24, "slid up from the preferred grip")
	assert_gt(grip, WRIST_SPACING_M / 1.3, "short of the top hand's glove")
	assert_almost_eq(BottomHandIK.wrist_opening(SHOULDER, stick[0], stick[1] - stick[0], grip,
			UPPER_M, FOREARM_M), OPEN_MIN, deg_to_rad(1.5),
			"to where a bent elbow squares the forearm to the wrist's range")


func test_the_grip_never_slides_onto_the_top_hand() -> void:
	var grip: float = _wrist_grip(_stick_from_the_shoulder(0.45))
	assert_almost_eq(grip, WRIST_SPACING_M / 1.3, 1e-4,
			"a wrist no grip can hold stops a glove's spacing down")


func test_the_grip_slides_with_no_step() -> void:
	var last: float = _wrist_grip(_stick_from_the_shoulder(0.1), 0.08)
	var last_step: float = 0.0
	for i: int in range(1, 200):
		var grip: float = _wrist_grip(_stick_from_the_shoulder(0.1 + 0.002 * i), 0.08)
		assert_lte(grip, last + 1e-6, "further off never slides it back down (step %d)" % i)
		assert_lt(absf((grip - last) - last_step), 0.004, "nor does its rate jump (step %d)" % i)
		last_step = grip - last
		last = grip
