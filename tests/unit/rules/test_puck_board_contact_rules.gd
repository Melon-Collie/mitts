extends GutTest

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const ICE: float = GameRules.PUCK_COLLISION_HALF_HEIGHT
# Where the puck's edge meets the east boards.
const FACE_X: float = GameRules.INNER_HALF_WIDTH - GameRules.PUCK_COLLISION_RADIUS


func _from(short_of_face: float) -> Vector3:
	return Vector3(FACE_X - short_of_face, ICE, 0.0)


func test_a_square_hit_reads_its_whole_pace() -> void:
	var into: float = PuckBoardContactRules.into_boards_speed(
			_from(0.05), Vector3(20.0, 0.0, 0.0), DT)
	assert_almost_eq(into, 20.0, 1e-3)


func test_a_glancing_hit_reads_only_its_share_into_the_boards() -> void:
	var into: float = PuckBoardContactRules.into_boards_speed(
			_from(0.01), Vector3(3.0, 0.0, 25.0), DT)
	assert_almost_eq(into, 3.0, 1e-3)


func test_a_puck_short_of_the_boards_has_not_struck_them() -> void:
	assert_eq(PuckBoardContactRules.into_boards_speed(_from(1.0), Vector3(20.0, 0.0, 0.0), DT),
			PuckBoardContactRules.NO_CONTACT)


func test_a_hit_counts_however_little_of_the_tick_is_left_past_the_boards() -> void:
	# The carom resolves wherever in the tick the puck meets the boards, so the
	# cue must not depend on how far past them the rest of the tick would go.
	var step: float = 20.0 * DT
	for past_mm: float in [0.01, 0.1, 0.5, 1.0, 50.0]:
		var into: float = PuckBoardContactRules.into_boards_speed(
				_from(step - past_mm * 0.001), Vector3(20.0, 0.0, 0.0), DT)
		assert_almost_eq(into, 20.0, 1e-3, "%.2f mm past the boards" % past_mm)


func test_a_puck_sliding_along_the_boards_does_not_strike_them() -> void:
	for drift: float in [0.0, 1e-6, -1e-6]:
		assert_eq(PuckBoardContactRules.into_boards_speed(
				Vector3(FACE_X + drift, ICE, 0.0), Vector3(0.0, 0.0, 15.0), DT),
				PuckBoardContactRules.NO_CONTACT, "drift %s" % drift)


func test_a_settled_puck_does_not_strike_them() -> void:
	assert_eq(PuckBoardContactRules.into_boards_speed(_from(0.0), Vector3(0.6, 0.0, 0.0), DT),
			PuckBoardContactRules.NO_CONTACT)
