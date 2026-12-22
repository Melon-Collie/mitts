extends GutTest

# NetGeometry.held_off_the_goal_line: a push on a puck in front of a mouth
# keeps only what does not head for the line.

const LINE: float = GameRules.GOAL_LINE_Z


func test_a_push_at_the_line_from_in_front_of_the_mouth_loses_that_share() -> void:
	for end_sign: float in [1.0, -1.0]:
		var at := Vector3(0.3, 0.0, (LINE - 0.1) * end_sign)
		var dir := Vector3(0.6, 0.0, 0.8 * end_sign)
		assert_eq(NetGeometry.held_off_the_goal_line(at, dir), Vector3(0.6, 0.0, 0.0))
		assert_eq(NetGeometry.held_off_the_goal_line(at, Vector3(0.0, 0.0, end_sign)), Vector3.ZERO)


func test_a_push_away_from_the_line_is_kept_whole() -> void:
	for end_sign: float in [1.0, -1.0]:
		var at := Vector3(0.3, 0.0, (LINE - 0.1) * end_sign)
		var dir := Vector3(0.6, 0.0, -0.8 * end_sign)
		assert_eq(NetGeometry.held_off_the_goal_line(at, dir), dir)


func test_a_push_outside_the_posts_or_behind_the_line_is_kept_whole() -> void:
	var dir := Vector3(0.6, 0.0, 0.8)
	var wide := Vector3(GameRules.NET_HALF_WIDTH + 0.05, 0.0, LINE - 0.1)
	var behind := Vector3(0.3, 0.0, LINE + 0.1)
	assert_eq(NetGeometry.held_off_the_goal_line(wide, dir), dir)
	assert_eq(NetGeometry.held_off_the_goal_line(behind, dir), dir)
